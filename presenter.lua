local Presenter = {}

local smoothstep = require("lib.smoothstep")
local Layout = require("lib.layout")
local colorFromHex = require("lib.colorFromHex")
local posfmod = require("lib.posfmod")

local AABB = require("lib.aabb")
local outline = require("lib.outline")
local Portrait = require("portrait")

local Presentation = require("presentation")
local ImageViewer = require("imageviewer")
local Theme = require("theme")
local WB = require("wrappingbackground")

local Media = require("media")
local MediaManager = require("mediamanager")

local presenterFont = love.graphics.newFont(MAIN_FONT, 24)
local bubbleFont = love.graphics.newFont(MAIN_FONT, 24)

local senderFontA = love.graphics.newFont(MAIN_FONT, 48)
local senderFontB = love.graphics.newFont(MAIN_FONT, 48)

local creditsFont = love.graphics.newFont(MAIN_FONT, 64)
local titleFont = love.graphics.newFont(MAIN_FONT, 96)

local sentColor = colorFromHex("648fff")
local recvColor = colorFromHex("dc267f")

local vignetteShader = love.graphics.newShader([[
    const float M = distance(vec2(0.5,0.5),vec2(0,0));
    vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
    {
        vec2 uv = screen_coords/love_ScreenSize.xy;
        float d = distance(uv, vec2(0.5,0.5))/M;

        return vec4(vec3(0.0), pow(d,5));
    }
]])

PREFETCH_RADIUS = 1

function Presenter:new(o)
    o = o or {}
    setmetatable(o, self)
    self.__index = self

    o:initialize()
    return o
end

function Presenter:initialize()
    self.imageViewer = ImageViewer:new()
    self.presentation = self.presentation or (self.projectName and Presentation.load(self.projectName))
    self.theme = self.theme or (self.themeName and Theme.load(self.themeName)) or Theme.nullTheme

    if self.theme.spec.bgMode == "fill" then
        self.bgBack = WB:new({
            image = self.theme.bg,
            mode = "fill",
        })
        self.bg = WB:new({
            image = self.theme.main,
            mode = "fill",
        })
    else
        self.bg = WB:new({
            image = self.theme.main,
            mode = "wrap",
        })
    end

    self.bg:setTint(1)

    self.currentSub = 1

    self.scroll = 0

    self.participantStates = {}

    self.arrowsActive = false
    self.currentArrow = 0

    self.showAll = false
    self.portrait = Portrait:new { image = self.theme.main }

    self.moveAnim = nil

    self.bg:newExtraCanvas("cold")
    self.bg:newExtraCanvas("hot", true)

    for _, p in ipairs(self.theme.participantList) do
        local ps = {
            image = false,
            recipient = false,
            sender = false,

        }
        self.participantStates[p.name] = ps
    end

    for _, s in ipairs(self.presentation.submissions) do
        self.participantStates[s.sender].line = self:generateParticipantLine(s.sender, s.recipient)
    end

    for i, p in ipairs(self.theme.participantList) do
        if not self.participantStates[p.name].line then
            local next = i + 1
            if next > #self.theme.participantList then
                next = 1
            end
            self.participantStates[p.name].line = self:generateParticipantLine(
                p.name,
                self.theme.participantList[next].name)
        end
    end

    for i = 1, 7 do
        local fract = math.ceil(113 * (8 - i) / 8)
        self.bg:newExtraCanvas("cold" .. i)
        self:arrowsUpTo(fract, self.bg:getCanvas("cold" .. i))
    end

    self.cycleParticipantList = {}
    local cycs = self.presentation:getCycles()
    for i, cyc in ipairs(cycs) do
        for _, p in ipairs(cyc) do
            table.insert(self.cycleParticipantList, {
                participant = p,
                cycle = i,
            })
        end
    end

    self.mode = "explore"
    self.prevMode = nil

    self.hoverParticipant = nil

    self:rebuildLayout()

    self:prefetch()

    self:setSubmission(1)
end

function Presenter:rebuildLayout()
    self.screenW, self.screenH = love.graphics.getDimensions()
    local b = Layout.newBuilder()
    self.layout = b:with(
        Layout.newItem({
            sizing = Layout.rectSizing(self.screenW, self.screenH),
            padding = Layout.padding(40),
            childGap = 10,
        }),
        function()
            if self.mode == "image" then
                local curSub = self.presentation.submissions[self.currentSub]
                local ps = self.participantStates[curSub.recipient]
                b:with(Layout.newItem {
                    id = "imageSideViewRect",
                    sizing = {
                        width = "grow",
                        height = "grow",
                    },
                    childGap = 10,
                }, function()
                    b:with(Layout.newItem {
                        id = "left",
                        sizing = {
                            width = Layout.percentSizing(0.2),
                            height = "grow",
                        },
                        direction = "v",
                        alignment = {
                            h = "center",
                            v = "begin",
                        },
                        padding = Layout.padding(10),
                    }, function()
                        if ps.recipient then
                            b:with(Layout.newTextItem {
                                font = senderFontA,
                                content = "RECIPIENT",
                                color = { 1, 1, 1 },
                                outline = {
                                    color = { 0, 0, 0 },
                                    radius = 5,
                                }
                            })
                            self:buildCreditsWindow(curSub.recipient, b)
                        end
                    end)
                    b:with(Layout.newItem {
                        id = "center",
                        sizing = {
                            width = "grow",
                            height = "grow",
                        },
                    })
                    b:with(Layout.newItem {
                        id = "right",
                        sizing = {
                            width = Layout.percentSizing(0.2),
                            height = "grow",
                        },
                        direction = "v",
                        alignment = {
                            h = "center",
                            v = "end",
                        },
                        padding = Layout.padding(10),
                    }, function()
                        if ps.sender then
                            self:buildCreditsWindow(curSub.sender, b)
                            b:with(Layout.newTextItem {
                                font = senderFontA,
                                content = "SENDER",
                                color = { 1, 1, 1 },
                                outline = {
                                    color = { 0, 0, 0 },
                                    radius = 5,
                                }
                            })
                        end
                    end)
                end)
            end
        end
    )

    self.layout:rebuildLayout()

    if self.mode == "image" then
        self.centerRect = self.layout:getById("center").absRect
        self.leftRect = self.layout:getById("left").absRect
        self.rightRect = self.layout:getById("right").absRect
    end
end

function Presenter:setMode(mode)
    self.mode = mode

    if self.mode == "image" then
        self.imageViewer:zoomToFit()
    end

    self:rebuildLayout()
    if self.mode == "image" then
        self:moveMediaToCenter()
    end
end

function Presenter:toggleSide()
    if self.mode == "image" then
        self:setMode(self.prevMode)
    else
        self.prevMode = self.mode
        self:setMode("image")
    end
end

function Presenter:moveMediaToSide()
    self.imageViewer:fitInRect(AABB:new(
        self.imageSideRect.x + 20, self.imageSideRect.y + 20,
        self.imageSideRect.w - 40, self.imageSideRect.h - 40))
end

function Presenter:moveMediaToCenter()
    local aw = 80
    self.imageViewer:fitInRect(AABB:new(
        self.centerRect.x - aw / 2, self.centerRect.y + 20,
        self.centerRect.w + aw, self.centerRect.h - 40))
end

function Presenter:arrowsUpTo(n, canvas)
    local cc = love.graphics.getCanvas()
    canvas = canvas or self.bg:getCanvas("cold")
    love.graphics.setCanvas(canvas)
    love.graphics.clear()
    for i = 1, n do
        local sub = self.presentation.submissions[i]
        outline({ 0, 0, 0 }, 5, function()
            self.bg:doWrapped(
                function()
                    -- Draw participant bubbles
                    self:drawParticipantBubble(sub.recipient)
                end,
                function()
                    -- Draw participant bubbles
                    self:drawParticipantBubble(sub.sender)
                end,
                function()
                    -- Draw arrow
                    self:drawParticipantArrow(sub.sender)
                end)
        end)
    end
    love.graphics.setCanvas(cc)
end

function Presenter:drawCycle(index)
    local cc = love.graphics.getCanvas()
    love.graphics.setCanvas(self.bg:getCanvas("cold"))
    love.graphics.clear()
    for i, cp in ipairs(self.cycleParticipantList) do
        if cp.cycle == index then
            local sub = self.presentation:findSubByRecipient(cp.participant)
            local col = "red"
            if cp.cycle == 2 then
                col = "green"
            elseif cp.cycle == 3 then
                col = "blue"
            end
            if i % 2 == 1 then
                col = col .. "2"
            end
            outline({ 0, 0, 0 }, 5, function()
                self.bg:doWrapped(
                    function()
                        -- Draw participant bubbles
                        self:drawParticipantBubble(sub.recipient, col)
                    end,
                    function()
                        -- Draw participant bubbles
                        self:drawParticipantBubble(sub.sender, col)
                    end,
                    function()
                        -- Draw arrow
                        self:drawParticipantArrow(sub.sender, col)
                    end)
            end)
        end
    end
    love.graphics.setCanvas(cc)
end

function Presenter:highlightPerson(p, center)
    p = self.theme.spec.participants[p]
    local sw, sh = love.graphics.getDimensions()
    self.bg.scaleFactor = 1
    self.bg.scaleLevel = 0
    local cw, ch = self.theme.main:getDimensions()

    local cx, cy = p.xPos, p.yPos

    if not center then
        self:moveBoardTo(
            -cx - cw / 2 + (self.imageSideLeftCX - sw / 2),
            -cy - ch / 2 + (self.imageSideLeftCY - sh / 2)
        )
    else
        self:moveBoardTo(
            -cx - cw / 2,
            -cy - ch / 2)
    end
end

function Presenter:highlightPair(sender)
    local sw, sh = love.graphics.getDimensions()
    self.bg.scaleFactor = 1
    self.bg.scaleLevel = 0
    local cw, ch = self.theme.main:getDimensions()

    local ps = self.participantStates[sender]
    local cx, cy =
        (ps.line.sx + ps.line.rx) / 2, (ps.line.sy + ps.line.ry) / 2

    self:moveBoardTo(
        -cx - cw / 2 + (self.imageSideLeftCX - sw / 2),
        -cy - ch / 2 + (self.imageSideLeftCY - sh / 2)
    )
end

function Presenter:moveBoardTo(x, y)
    local cx, cy = self.bg.offsetX, self.bg.offsetY
    if self.moveAnim then
        local t = smoothstep(self.moveAnim.t / self.moveAnim.duration)
        cx, cy =
            self.moveAnim.ax * (1 - t) + self.moveAnim.bx * t,
            self.moveAnim.ay * (1 - t) + self.moveAnim.by * t
    end
    if self.bg.mode == "wrap" then
        cx, cy = posfmod(cx, self.bg.canvas:getWidth()), posfmod(cy, self.bg.canvas:getHeight())
        x, y = posfmod(x, self.bg.canvas:getWidth()), posfmod(y, self.bg.canvas:getHeight())
    end
    local bestDist, bx, by
    for dy = -1, 1 do
        for dx = -1, 1 do
            local bbx, bby = x + dx * self.bg.canvas:getWidth(), y + dy * self.bg.canvas:getHeight()
            local dist = (bbx - cx) * (bbx - cx) + (bby - cy) * (bby - cy)
            if bestDist == nil or bestDist > dist then
                bestDist, bx, by = dist, bbx, bby
            end
        end
    end
    local cw, ch = self.theme.main:getDimensions()
    -- self.bg.offsetX, self.bg.offsetY = x, y
end

function Presenter:updateCurrentHighlight()
    local curSub = self.presentation.submissions[self.currentSub]
    local revealedSender = self.participantStates[curSub.recipient].sender
    local revealedRecipient = self.participantStates[curSub.recipient].recipient

    if revealedRecipient and revealedSender then
        self:highlightPair(curSub.sender)
    elseif revealedRecipient then
        self:highlightPerson(curSub.recipient)
    elseif revealedSender then
        self:highlightPerson(curSub.sender)
    end
end

function Presenter:participantAt(x, y)
    local sx, sy = self.bg:screenToCanvasCoords(x, y)
    local closest, closestDist = nil, nil
    for i, p in ipairs(self.theme.participantList) do
        local dx, dy = p.value.xPos - sx, p.value.yPos - sy
        local dist = math.sqrt(dx * dx + dy * dy)
        if closestDist == nil or closestDist > dist then
            closest, closestDist = p, dist
        end
    end

    if closestDist < 40 then
        return closest
    end
end

function Presenter:next()
    if self.imageViewer.status ~= "ready" then return end

    if self.imageViewer.currentItem < #self.imageViewer.mediaStates then
        self.imageViewer:setItem(self.imageViewer.currentItem + 1)
        return
    end

    local s = self.currentSub + 1
    if s > self.presentation:numberOfSubmissions() then
        s = 1
    end

    self:setSubmission(s)
end

function Presenter:prev()
    -- self.currentItem = self.currentItem - 1
    -- if self.currentItem >= 1 then
    --     return
    -- end

    local s = self.currentSub - 1
    if s < 1 then
        s = self.presentation:numberOfSubmissions()
    end
    local rc = self.presentation.submissions[s].recipient
    local ps = self.participantStates[rc]
    -- if not ps.image or not ps.recipient or not ps.sender then
    --     self.currentItem = self.currentItem + 1
    --     return
    -- end
    self:setSubmission(s)
    -- self.currentItem = self.presentation:numberOfItems(self.currentSub)
end

function Presenter:setSubmission(i)
    self.currentSub = i
    self:prefetch()

    print("set sub to ", i)

    if MediaManager:getMediaStatus(self.currentSub) == "ready" then
        print("sub is ready")
        self.imageViewer:setMediaList(MediaManager:getMediaThreaded(self.currentSub))
    else
        print("sub is loading")
        self.imageViewer.status = "loading"
    end

    local rc = self.presentation.submissions[i].recipient
    local ps = self.participantStates[rc]
    if not ps.image or not ps.recipient or not ps.sender then
        self.imageViewer:hideMedia()
    else
        self.imageViewer:showMedia()
    end
end

function Presenter:prefetch()
    local i = self.currentSub

    do
        local sub = self.presentation.submissions[i]
        if MediaManager:getMediaStatus(i) == "notLoaded" then
            MediaManager:requestMediaThreaded(i, sub.items)
        end
    end

    local r = 1
    local sgn = 1
    while r <= PREFETCH_RADIUS do
        local j = (i + r * sgn - 1) % self.presentation:numberOfSubmissions() + 1
        if j < 1 then j = j + self.presentation:numberOfSubmissions() end
        local sub = self.presentation.submissions[j]

        if MediaManager:getMediaStatus(j) == "notLoaded" then
            MediaManager:requestMediaThreaded(j, sub.items)
        end

        if sgn > 0 then
            sgn = -sgn
        else
            sgn = -sgn
            r = r + 1
        end
    end
end

function Presenter:generateParticipantLine(sender, recipient)
    local ln = {
        sx = self.theme.spec.participants[sender].xPos,
        sy = self.theme.spec.participants[sender].yPos,
        rx = 0,
        ry = 0
    }

    local brx = self.theme.spec.participants[recipient].xPos
    local bry = self.theme.spec.participants[recipient].yPos

    if self.theme.mode == "fill" then
        ln.rx = brx
        ln.ry = bry

        return ln
    end

    local dist = nil
    for dy = -1, 1 do
        for dx = -1, 1 do
            local rrx = (brx + dx * self.theme.main:getWidth())
            local rry = (bry + dy * self.theme.main:getHeight())
            local curDist = (ln.sx - rrx) * (ln.sx - rrx) + (ln.sy - rry) * (ln.sy - rry)
            if dist == nil or dist > curDist then
                ln.rx = rrx
                ln.ry = rry
                dist = curDist
            end
        end
    end

    return ln
end

function Presenter:advance()
    local rc = self.presentation.submissions[self.currentSub].recipient
    if self.imageViewer.hide then
        self.imageViewer:showMedia()
        self.participantStates[rc].image = true
    elseif
        self.imageViewer.currentItem == self.presentation:numberOfItems(self.currentSub)
    then
        if
            not self.participantStates[rc].recipient
        then
            self.participantStates[rc].recipient = true
        elseif
            not self.participantStates[rc].sender
        then
            self.participantStates[rc].sender = true
        else
            self:next()
        end
    else
        self:next()
    end

    self:rebuildLayout()
end

function Presenter:mousemoved(x, y, dx, dy, istouch)
    if self.mode ~= "image" then
        self.bg:mousemoved(x, y, dx, dy, istouch)

        self.hoverParticipant = self:participantAt(x, y)
        return
    end

    self.imageViewer:mousemoved(x, y, dx, dy, istouch)
end

function Presenter:mousepressed(x, y, button, istouch, presses)
    if self.mode ~= "image" then
        self.bg:mousepressed(x, y, button, istouch, presses)

        self.hoverParticipant = self:participantAt(x, y)
        if self.hoverParticipant and button == 1 then
            local idx = self.presentation:findSubIndexByRecipient(self.hoverParticipant.name)
            if idx then
                self:setSubmission(idx)
                self.currentItem = 1

                self:highlightPerson(self.hoverParticipant.name)
            end
        end
        return
    end
    self.imageViewer:mousepressed(x, y, button, istouch, presses)
end

function Presenter:mousereleased(x, y, button, istouch, presses)
    if self.mode ~= "image" then
        self.bg:mousereleased(x, y, button, istouch, presses)
        return
    end
    self.imageViewer:mousereleased(x, y, button, istouch, presses)
end

function Presenter:wheelmoved(dx, dy)
    if self.mode ~= "image" then
        self.bg:wheelmoved(dx, dy)
        return
    end
    self.scroll = math.max(0, math.min(1, self.scroll + -0.05 * dy))
end

function Presenter:keypressed(key, scancode, isrepeat)
    if scancode == "7" then
        if self.mode ~= "image" then
            self:setMode("image")
            self.imageViewer:zoomToFit()
        elseif self.mode == "image" then
            self:setMode("explore")
        end
    end
    if scancode == "b" then
        self:setMode("explore")
    end
    if scancode == "n" then
        self:setMode("image")
    end
    if scancode == "k" then
        self.arrowsActive = true
        self.currentArrow = 0
    end

    if self.mode ~= "image" then
        if key == "lshift" then
            self.showAll = not self.showAll
            self.bg:setEnabled("cold", self.showAll)
        end
        if scancode == "0" then
            self.bg:zoomToFit()
        elseif key == "space" or key == "right" and self.mode == "explore" then
            self:setMode("image")
            for i, p in ipairs(self.presentation.submissions) do
                if not self.participantStates[p.recipient].image then
                    self:setSubmission(i)
                    self.currentItem = 1
                    break
                end
            end

            self:moveMediaToCenter()
            return
        end
    end
    if self.mode == "explore" then
        return
    end
    local rc = self.presentation.submissions[self.currentSub].recipient
    if key == "right" then
        self:advance()
    elseif key == "space" then
        self.imageViewer:showMedia()
        print(self.participantStates[rc].image)
        if not self.participantStates[rc].image then
            self.participantStates[rc].image = true
        elseif not self.participantStates[rc].recipient then
            self.participantStates[rc].recipient = true
        elseif not self.participantStates[rc].sender then
            self.participantStates[rc].sender = true
        end
        self:rebuildLayout()
    elseif scancode == "1" and self.participantStates[rc] then
        self.participantStates[rc].recipient = true
    elseif scancode == "2" and self.participantStates[rc] then
        self.participantStates[rc].sender = true
    elseif scancode == "3" and self.participantStates[rc] then
        self.participantStates[rc].sender = true
        self.participantStates[rc].recipient = true
    elseif key == "left" then
        self:prev()
    elseif scancode == "0" then
        self.imageViewer:zoomToFit()
    elseif scancode == "a" and self.participantStates[rc] and self.participantStates[rc].recipient then
        -- Jump to the recipient's gift
        local sub = self.presentation.submissions[self.currentSub]
        self:setSubmission(self.presentation:findSubIndexBySender(sub.recipient))
        self.currentItem = 1
    elseif scancode == "d" and self.participantStates[rc] and self.participantStates[rc].sender then
        -- Jump to the sender's gift
        local sub = self.presentation.submissions[self.currentSub]
        self:setSubmission(self.presentation:findSubIndexByRecipient(sub.sender))
        self.currentItem = 1
    end
end

function Presenter:update(dt)
    if (dt > (1 / 50)) then
        print(dt * 60)
    end

    MediaManager:handleResp()

    if self.imageViewer.status == "loading" and MediaManager:getMediaStatus(self.currentSub) == "ready" then
        print("loaded sub")
        self.imageViewer:setMediaList(MediaManager:getMediaThreaded(self.currentSub))
    end


    if self.moveAnim then
        self.moveAnim.t = self.moveAnim.t + dt
        if self.moveAnim.t >= self.moveAnim.duration then
            if self.bg.mode == "wrap" then
                self.bg.offsetX = posfmod(self.moveAnim.bx, self.bg.canvas:getWidth())
                self.bg.offsetY = posfmod(self.moveAnim.by, self.bg.canvas:getHeight())
            end
            self.moveAnim = nil
        else
            local t = smoothstep(self.moveAnim.t / self.moveAnim.duration)
            self.bg.offsetX, self.bg.offsetY =
                self.moveAnim.ax * (1 - t) + self.moveAnim.bx * t,
                self.moveAnim.ay * (1 - t) + self.moveAnim.by * t
        end
    end

    self.imageViewer:update(dt)
end

function Presenter:quit()
    MediaManager:quit()
end

function Presenter:draw()
    if self.theme.spec.bgMode == "fill" then
        self.bgBack:draw()
    end
    love.graphics.setCanvas(self.bg:getCanvas("hot"))
    love.graphics.clear()
    love.graphics.setCanvas()

    if self.mode ~= "image" then
        -- Draw theme circles
        love.graphics.setCanvas(self.bg:getCanvas("hot"))

        if self.hoverParticipant then
            outline({ 0, 0, 0 }, 5, function()
                self.bg:doWrapped(function()
                    self:drawParticipantBubble(self.hoverParticipant.name)
                end)

                -- Attempt to draw a path from the hovered participant's gift to its recipient
                local thisParticipantsSub = self.presentation:findSubBySender(self.hoverParticipant.name)
                if thisParticipantsSub then
                    local partState = self.participantStates[thisParticipantsSub.recipient]
                    if partState.image and partState.sender and partState.recipient then
                        self.bg:doWrapped(function()
                                self:drawParticipantBubble(thisParticipantsSub.recipient, { 1, 1, 1 })
                            end,
                            function()
                                self:drawParticipantArrow(self.hoverParticipant.name, { 1, 1, 1 })
                            end)
                    end
                end

                -- Attempt to draw a path from the hovered participant's Secret Santa to that
                -- participant.
                local thisParticipantsGift = self.presentation:findSubByRecipient(self.hoverParticipant.name)
                if thisParticipantsGift then
                    local partState = self.participantStates[self.hoverParticipant.name]
                    if partState.image and partState.sender and partState.recipient then
                        self.bg:doWrapped(function()
                                self:drawParticipantBubble(thisParticipantsGift.sender, { 1, 1, 1 })
                            end,
                            function()
                                self:drawParticipantArrow(thisParticipantsGift.sender, { 1, 1, 1 })
                            end)
                    end
                end
            end)
        end

        love.graphics.setCanvas()
        -- Draw background
        if self.mode == "image" then
            self.bg:setTint(0.5)
        else
            self.bg:setTint(1)
        end
        self.bg:draw()

        -- Draw vignette shader
        love.graphics.setShader(vignetteShader)
        love.graphics.setColor(1, 1, 1)
        love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
        love.graphics.setShader()
    else
        if self.mode == "image" then
            self.bg:setTint(0.5)
        else
            self.bg:setTint(1)
        end
        self.bg:draw()
        love.graphics.setShader(vignetteShader)
        love.graphics.setColor(1, 1, 1)
        love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
        love.graphics.setShader()

        self.imageViewer:draw()

        do
            -- Draw the bubbles for the santa and santee's portrait.
            local sb = self.presentation.submissions[self.currentSub]
            local sd, rc = self.theme.spec.participants[sb.sender], self.theme.spec.participants[sb.recipient]
            self.portrait:draw(
                math.floor(self.leftRect.x + self.leftRect.w / 2),
                math.floor(self.leftRect.y + self.leftRect.h / 2),
                rc.xPos, rc.yPos, 120
            )

            self.portrait:draw(
                math.floor(self.rightRect.x + self.rightRect.w / 2),
                math.floor(self.rightRect.y + self.rightRect.h / 2),
                sd.xPos, sd.yPos, 120
            )
        end
    end

    self.layout:draw()
end

function Presenter:drawParticipantBubble(p, color, hideText)
    local name = p
    local sp = self.theme.spec.participants[p]
    if sp and sp.fancyName ~= "" then
        name = self.theme.spec.participants[name].fancyName
    end
    p = self.theme.spec.participants[p]
    love.graphics.setLineWidth(5)

    love.graphics.setColor(self.theme:getColor(color or p.color))
    love.graphics.circle("line", p.xPos, p.yPos, self.theme.spec.radius)

    if not hideText then
        love.graphics.setFont(bubbleFont)
        love.graphics.print(name, p.xPos + self.theme.spec.radius + 15, p.yPos - bubbleFont:getHeight() / 2)
    end
end

function Presenter:drawInterpolatedBubble(sender, t, color, hideText)
    local ln = self.participantStates[sender].line
    love.graphics.setLineWidth(5)

    local s = 1 - t

    local xx, yy = ln.sx * s + ln.rx * t, ln.sy * s + ln.ry * t

    love.graphics.setColor(self.theme:getColor(color or sender.color))
    love.graphics.circle("line", xx, yy, (1 + 2 * s * s) * (self.theme.spec.radius + 10))
end

function Presenter:drawCreditsBubble(p, color)
    local name = p
    local sp = self.theme.spec.participants[p]
    if sp and sp.fancyName ~= "" then
        name = self.theme.spec.participants[name].fancyName
    end
    p = self.theme.spec.participants[p]
    love.graphics.setLineWidth(5)

    love.graphics.setColor(self.theme:getColor(color or p.color))
    love.graphics.circle("line", p.xPos, p.yPos, 2 * self.theme.spec.radius)
end

function Presenter:drawPrevSantas(p, x, y)
    local pd = self.theme.spec.participants[p]
    if #pd.previousSantas == 0 then
        love.graphics.setColor(COLORS.green)
        love.graphics.circle("fill", x, y + 10, 20)
        return
    end

    love.graphics.setFont(bubbleFont)
    if #pd.previousSantas == 1 then
        love.graphics.setColor({ 1, 1, 1 })
        love.graphics.print(pd.previousSantas[1], x - bubbleFont:getWidth(pd.previousSantas[1]) / 2, y)
        return
    end

    local w = (#pd.previousSantas - 1) * 100

    love.graphics.setColor(#pd.previousSantas == 3 and COLORS.yellow or { 1, 1, 1 })
    for i, s in ipairs(pd.previousSantas) do
        local xx = x - w / 2 + 100 * (i - 1)
        love.graphics.print(s, xx - bubbleFont:getWidth(s) / 2, y)
    end
end

function Presenter:buildCreditsWindow(p, b)
    local sp = self.theme.spec.participants[p]
    local ot = {
        color = { 0, 0, 0 },
        radius = 5,
    }
    b = b or Layout.newBuilder()
    local w = b:with(Layout.newItem {
        direction = "v",
        padding = Layout.padding(10),
        childGap = 5,
        backgroundColor = { 0, 0, 0, 0.5 },
        alignment = {
            h = "center",
            v = "center",
        }
    }, function()
        b:with(Layout.newTextItem {
            font = senderFontA,
            content = sp.fancyName,
            color = { 1, 1, 1 },
            outline = ot,
        })
        b:with(Layout.newItem {
            sizing = {
                width = Layout.fitSizing(300),
                height = Layout.fixedSizing(50),
            },
            drawer = function(l)
                self:drawPrevSantas(p, math.floor(l.rect.w / 2), 0)
            end
        })

        for k, v in pairs(sp.socials) do
            if v ~= "" then
                b:with(Layout.newTextItem {
                    font = bubbleFont,
                    content = string.format("%s: %s", k, v),
                    color = { 1, 1, 1 },
                    outline = ot,
                })
            end
        end
    end)
    w:rebuildLayout()
    return w
end

function Presenter:drawParticipantArrow(p, color)
    local ps = self.participantStates[p]
    p = self.theme.spec.participants[p]
    if ps and ps.line then
        love.graphics.setLineWidth(5)
        love.graphics.setColor(self.theme:getColor(color or p.color))
        love.graphics.line(ps.line.sx, ps.line.sy, ps.line.rx, ps.line.ry)

        local dx, dy = ps.line.rx - ps.line.sx, ps.line.ry - ps.line.sy
        local D = math.sqrt(dx * dx + dy * dy)
        local ndx, ndy = dx / D, dy / D
        local nnx, nny = ndy, -ndx

        local spoke1x, spoke1y = 20 * (nnx / 2 - ndx), 20 * (nny / 2 - ndy)
        local spoke2x, spoke2y = 20 * (-nnx / 2 - ndx), 20 * (-nny / 2 - ndy)
        local off = 0
        while off < D do
            local bx, by = ps.line.rx - ndx * off, ps.line.ry - ndy * off
            love.graphics.line(bx, by, bx + spoke1x, by + spoke1y)
            love.graphics.line(bx, by, bx + spoke2x, by + spoke2y)
            love.graphics.circle("fill", bx + spoke1x, by + spoke1y, 5 / 2)
            love.graphics.circle("fill", bx + spoke2x, by + spoke2y, 5 / 2)

            off = off + 50
        end

        love.graphics.circle("fill", ps.line.sx, ps.line.sy, 5 / 2)
        love.graphics.circle("fill", ps.line.rx, ps.line.ry, 5 / 2)
    end
end

return Presenter
