local smoothstep = require("lib.smoothstep")
local Layout = require("lib.layout")
local colorFromHex = require("lib.colorFromHex")
local posfmod = require("lib.posfmod")

local AABB = require("lib.aabb")
local outline = require("lib.outline")

local Presentation = require("presentation")
local ImageViewer = require("imageviewer")
local Theme = require("theme")
local WB = require("wrappingbackground")

local Presenter = {}

local presenterFont = love.graphics.newFont(MAIN_FONT, 32)
local bubbleFont = love.graphics.newFont(MAIN_FONT, 32)

local senderFontA = love.graphics.newFont(MAIN_FONT, 64)
local senderFontB = love.graphics.newFont(MAIN_FONT, 64)

local sentColor = colorFromHex("648fff")
local recvColor = colorFromHex("dc267f")

local SLIDESHOW_RATE = 1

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
    self.currentItem = 1

    self.scroll = 0
    self.leftPanelVisible = false

    self.participantStates = {}
    self.creditsList = {}
    self.creditsPos = 1

    self.slideshowActive = false
    self.slideshowTimer = 0

    self.showAll = false

    self.moveAnim = nil

    for _, p in ipairs(self.theme.participantList) do
        local ps = {
            image = nil,
            recipient = nil,
            sender = nil,

        }
        self.participantStates[p.name] = ps
        table.insert(self.creditsList, p.name)
    end

    table.sort(self.creditsList, function(a, b)
        if a == "stygianskies" then
            return true
        end
        if b == "stygianskies" then
            return false
        end
        if a == "smugdotpng" then
            return true
        end
        if b == "smugdotpng" then
            return false
        end

        return string.lower(self.theme:getName(a)) < string.lower(self.theme:getName(b))
    end)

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

    self.mode = "explore"
    self.prevMode = nil

    self.hoverParticipant = nil

    self:rebuildLayout()
    self:updateImageViewer()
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
            b:with(Layout.newItem {
                id = "imageSideViewRect",
                sizing = {
                    width = "grow",
                    height = "grow",
                },
            }, function()
                b:with(Layout.newItem {
                    id = "leftPanel",
                    sizing = {
                        width = Layout.percentSizing(0.3),
                        height = "grow",
                    },
                    drawer = function(l)
                        if self.leftPanelVisible then
                            self:drawLeftPanel(l.rect)
                        end
                    end,
                })
            end)
            b:with(Layout.newItem {
                sizing = {
                    width = Layout.percentSizing(0.35),
                    height = "grow",
                },
                direction = "v",
            }, function()
                b:with(Layout.newItem {
                    id = "rightTop",
                    sizing = {
                        width = "grow",
                        height = Layout.percentSizing(0.18),
                    }
                })
                b:with(Layout.newItem {
                    id = "imageSideArea",
                    sizing = {
                        width = "grow",
                        height = "grow",
                    },
                })
                b:with(Layout.newItem {
                    id = "rightBot",
                    sizing = {
                        width = "grow",
                        height = Layout.percentSizing(0.18),
                    }
                })
            end)
        end
    )

    self.layout:rebuildLayout()
    self.leftPanelRect = self.layout:getById("leftPanel").absRect
    self.imageSideRect = self.layout:getById("imageSideArea").absRect
    self.imageSideLeftRect = self.layout:getById("imageSideViewRect").absRect
    self.imageSideLeftCX = self.imageSideLeftRect.x + math.floor(self.imageSideLeftRect.w / 2)
    self.imageSideLeftCY = self.imageSideLeftRect.y + math.floor(self.imageSideLeftRect.h / 2)

    self.rightTop = self.layout:getById("rightTop").absRect
    self.rightBot = self.layout:getById("rightBot").absRect
end

function Presenter:setMode(mode)
    self.mode = mode

    if self.mode == "image" then
        self.imageViewer:zoomToFit()
    elseif self.mode == "side" then
        self:moveMediaToSide()
        self:updateCurrentHighlight()
    elseif self.mode == "credits" then
        self.creditsPos = 1
        self:highlightPerson(self.creditsList[self.creditsPos], true)
    end

    self:rebuildLayout()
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
    self.imageViewer:moveToSide(AABB:new(
        self.imageSideRect.x + 20, self.imageSideRect.y + 20,
        self.imageSideRect.w - 40, self.imageSideRect.h - 40))
end

function Presenter:highlightPerson(p, center)
    local p = self.theme.spec.participants[p]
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
    print(self.bg.canvas:getDimensions())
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
            print(dy, dx, cx, cy, bbx, bby, dist)
            if bestDist == nil or bestDist > dist then
                bestDist, bx, by = dist, bbx, bby
            end
        end
    end
    print(cx, cy, bx, by, bestDist)
    self.moveAnim = {
        ax = cx,
        ay = cy,
        bx = bx,
        by = by,
        t = 0,
        duration = 0.25
    }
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

function Presenter:updateImageViewer()
    local mediaFilename = self.presentation.submissions[self.currentSub].items[self.currentItem].path
    -- FIXME: This is a blocking operation, and is slow on large images. Fix it in the future to use
    -- threads to do the file load asynchronously
    self.imageViewer:setMedia(mediaFilename)
    if self.mode == "side" then
        self:moveMediaToSide()
    elseif self.mode == "image" then
        self.imageViewer:zoomToFit()
    end
    if not self.participantStates[self.presentation.submissions[self.currentSub].recipient].image then
        self.imageViewer:hideMedia()
    else
        self.imageViewer:unhideMedia()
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
    self.currentItem = self.currentItem + 1
    if self.currentItem <= self.presentation:numberOfItems(self.currentSub) then
        return
    end

    self.currentItem = 1
    local s = self.currentSub + 1
    if s > self.presentation:numberOfSubmissions() then
        s = 1
    end
    self:setSubmission(s)
end

function Presenter:prev()
    self.currentItem = self.currentItem - 1
    if self.currentItem >= 1 then
        return
    end

    local s = self.currentSub - 1
    if s < 1 then
        s = self.presentation:numberOfSubmissions()
    end
    self:setSubmission(s)
    self.currentItem = self.presentation:numberOfItems(self.currentSub)
end

function Presenter:setSubmission(i)
    self.currentSub = i
    local newScroll = (self.leftPanelRect.h - presenterFont:getHeight()) / 2
        - presenterFont:getHeight() * (self.currentSub - 1)

    self.scroll = newScroll / (self.leftPanelRect.h - 10 - #self.presentation.participants * presenterFont:getHeight())
    self.scroll = math.max(0, math.min(1, self.scroll))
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
    if not self.participantStates[rc].image then
        self.imageViewer:unhideMedia()
        self.participantStates[rc].image = true
    elseif
        self.currentItem == self.presentation:numberOfItems(self.currentSub)
    then
        if self.mode ~= "side" then
            self:setMode("side")
            return
        end
        if
            not self.participantStates[rc].recipient
        then
            self.participantStates[rc].recipient = true
        elseif
            not self.participantStates[rc].sender
        then
            self.participantStates[rc].sender = true
        else
            self:setMode("image")
            self:next()
            self:updateImageViewer()
            local rc = self.presentation.submissions[self.currentSub].recipient
            if self.participantStates[rc].image and self.participantStates[rc].sender and self.participantStates[rc].recipient then
                self:setMode("side")
            end
        end
    else
        self:next()
        self:updateImageViewer()
    end

    if self.mode == "side" then
        self:updateCurrentHighlight()
    end
end

function Presenter:mousemoved(x, y, dx, dy, istouch)
    if self.mode ~= "image" then
        self.bg:mousemoved(x, y, dx, dy, istouch)

        self.hoverParticipant = self:participantAt(x, y)
        return
    end

    self.imageViewer:mousemoved(x, y, dx, dy, istouch)

    if self.leftPanelVisible then
        local rx, ry =
            x - (self.leftPanelRect.x + 5),
            y
            - (self.leftPanelRect.y + 5)
            - (
                self.scroll
                * (self.leftPanelRect.h - 10 - #self.presentation.participants * presenterFont:getHeight())
            )

        if rx >= 0 and rx <= self.leftPanelRect.w then
            self.hover = math.floor(ry / presenterFont:getHeight()) + 1
        else
            self.hover = nil
        end
    end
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
                self:updateImageViewer()

                self:setMode("side")
                self:highlightPerson(self.hoverParticipant.name)
            end
        end
        return
    end
    if self.hover and self.leftPanelVisible then
        self:setSubmission(self.hover)
        self.currentItem = 1

        self:updateImageViewer()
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
    if not self.leftPanelRect:contains({ love.mouse.getPosition() }) or dy == 0 then
        self.imageViewer:wheelmoved(dx, dy)
        return
    end

    self.scroll = math.max(0, math.min(1, self.scroll + -0.05 * dy))
end

function Presenter:scrollItemPosition(i)
    local y = self.scroll * (self.leftPanelRect.h - 10 - #self.presentation.participants * presenterFont:getHeight())
    y = y + (i - 1) * presenterFont:getHeight()
    return y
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
    if scancode == "m" then
        self:setMode("side")
    end
    if scancode == "c" then
        self:setMode("credits")
    end
    if not self.slideshowActive and scancode == "v" then
        self:setMode("side")
        self.slideshowActive = true
        self.slideshowTimer = 0
        return
    end
    if self.slideshowActive and scancode == "v" then
        self.slideshowActive = false
        return
    end

    if self.mode == "credits" then
        if key == "right" then
            if self.creditsPos == #self.creditsList then
                self:setMode("explore")
                return
            end
            self.creditsPos = self.creditsPos + 1
            self:highlightPerson(self.creditsList[self.creditsPos], true)
        else
            self.creditsPos = math.max(self.creditsPos - 1, 1)
            self:highlightPerson(self.creditsList[self.creditsPos], true)
        end
        return
    end
    if self.mode ~= "image" then
        if key == "lshift" then
            self.showAll = not self.showAll
        end
        if scancode == "0" then
            self.bg:zoomToFit()
        elseif key == "space" or key == "right" and self.mode == "explore" then
            self:setMode("image")
            for i, p in ipairs(self.presentation.submissions) do
                if not self.participantStates[p.recipient].image then
                    self:setSubmission(i)
                    self.currentItem = 1
                    self:updateImageViewer()
                    break
                end
            end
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
        -- self.imageViewer:unhideMedia()
        -- if not self.participantStates[rc].image then
        --     self.participantStates[rc].image = true
        -- elseif not self.participantStates[rc].recipient then
        --     self.participantStates[rc].recipient = true
        -- elseif not self.participantStates[rc].sender then
        --     self.participantStates[rc].sender = true
        -- end
    elseif scancode == "1" and self.participantStates[rc] then
        self.participantStates[rc].recipient = true
    elseif scancode == "2" and self.participantStates[rc] then
        self.participantStates[rc].sender = true
    elseif scancode == "3" and self.participantStates[rc] then
        self.participantStates[rc].sender = true
        self.participantStates[rc].recipient = true
    elseif key == "left" then
        self:prev()
        self:updateImageViewer()
    elseif scancode == "0" then
        self.imageViewer:zoomToFit()
    elseif key == "tab" then
        self.leftPanelVisible = not self.leftPanelVisible
    elseif scancode == "a" and self.participantStates[rc] and self.participantStates[rc].recipient then
        -- Jump to the recipient's gift
        local sub = self.presentation.submissions[self.currentSub]
        self:setSubmission(self.presentation:findSubIndexBySender(sub.recipient))
        self.currentItem = 1
        self:updateImageViewer()
    elseif scancode == "d" and self.participantStates[rc] and self.participantStates[rc].sender then
        -- Jump to the sender's gift
        local sub = self.presentation.submissions[self.currentSub]
        self:setSubmission(self.presentation:findSubIndexByRecipient(sub.sender))
        self.currentItem = 1
        self:updateImageViewer()
    end
end

function Presenter:update(dt)
    -- if self.theme.spec.bgMode ~= "fill" then
    --     self.bg.offsetX = self.bg.offsetX - 48 * dt
    --     self.bg.offsetY = self.bg.offsetY + 24 * dt

    --     self.bg.offsetX = math.fmod(self.bg.offsetX, self.bg.canvas:getWidth())
    --     self.bg.offsetY = math.fmod(self.bg.offsetY, self.bg.canvas:getHeight())
    -- end
    if self.slideshowActive then
        self.slideshowTimer = self.slideshowTimer + dt
        while self.slideshowTimer > SLIDESHOW_RATE do
            self.slideshowTimer = self.slideshowTimer - SLIDESHOW_RATE
            self:advance()
        end
    end

    if self.moveAnim then
        self.moveAnim.t = self.moveAnim.t + dt
        if self.moveAnim.t >= self.moveAnim.duration then
            if self.bg.mode == "wrap" then
                self.bg.offsetX = math.fmod(self.bg.offsetX, self.bg.canvas:getWidth())
                self.bg.offsetY = math.fmod(self.bg.offsetY, self.bg.canvas:getHeight())
                if self.bg.offsetX < 0 then self.bg.offsetX = self.bg.offsetX + self.bg.canvas:getWidth() end
                if self.bg.offsetY < 0 then self.bg.offsetY = self.bg.offsetY + self.bg.canvas:getHeight() end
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

function Presenter:draw()
    if self.theme.spec.bgMode == "fill" then
        self.bgBack:draw()
    end
    love.graphics.setCanvas(self.bg.extCanvas)
    love.graphics.clear()
    love.graphics.setCanvas()

    if self.mode ~= "image" then
        -- Draw theme circles
        love.graphics.setCanvas(self.bg.extCanvas)
        love.graphics.setColor({ 1, 1, 1 })
        love.graphics.setLineWidth(5)
        love.graphics.rectangle("line", 0, 0, love.graphics.getDimensions())
        if self.showAll then
            for i, p in ipairs(self.theme.participantList) do
                local ps = self.participantStates[p.name]
                if ps.image and ps.recipient and ps.sender then
                    local sender = self.presentation:findSubByRecipient(p.name).sender
                    outline({ 0, 0, 0 }, 5, function()
                        self.bg:doWrapped(
                            function()
                                -- Draw participant bubbles
                                self:drawParticipantBubble(p.name)
                            end,
                            function()
                                -- Draw participant bubbles
                                self:drawParticipantBubble(sender)
                            end,
                            function()
                                -- Draw arrow
                                self:drawParticipantArrow(sender)
                            end)
                    end)
                end
            end
        end

        -- When in side mode, draw the current submission's arrow if that
        -- information is known
        if self.mode == "side" then
            local currentSub = self.presentation.submissions[self.currentSub]
            local partState = self.participantStates[currentSub.recipient]
            outline({ 0, 0, 0 }, 5, function()
                self.bg:doWrapped(function()
                        if partState.sender then
                            self:drawParticipantBubble(currentSub.sender)
                        end
                        if partState.recipient then
                            self:drawParticipantBubble(currentSub.recipient)
                        end
                    end,
                    function()
                        if partState.sender and partState.recipient then
                            self:drawParticipantArrow(currentSub.sender)
                        end
                    end)
            end)
        end

        if self.mode == "credits" then
            local currentP = self.creditsList[self.creditsPos]
            local pd = self.theme.spec.participants[currentP]
            outline({ 0, 0, 0 }, 5, function()
                self.bg:doWrapped(function()
                    self:drawCreditsBubble(currentP, nil)
                end)
            end)

            local name = self.theme:getName(currentP)
            local w = 500
            self.bg:doWrapped(function()
                love.graphics.setColor(0, 0, 0)
                love.graphics.rectangle("fill",
                    pd.xPos - w / 2,
                    pd.yPos + 100,
                    w,
                    100
                )

                love.graphics.setColor(1, 1, 1)
                love.graphics.setFont(senderFontA)
                love.graphics.print(name, pd.xPos - senderFontA:getWidth(name) / 2, pd.yPos + 100)
                self:drawPrevSantas(currentP, pd.xPos, pd.yPos + 100 + senderFontA:getHeight())
            end)
        end

        if self.mode ~= "credits" and self.hoverParticipant then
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

        self.bg:draw()

        if self.mode == "side" then
            self.imageViewer:draw()
        end
    else
        if self.mode == "image" then
            self.bg:setTint(0.5)
        else
            self.bg:setTint(0)
        end
        self.bg:draw()

        self.imageViewer:draw()
    end

    if self.mode ~= "explore" then
        -- Draw sender and recipient
        local rc = self.presentation.submissions[self.currentSub].recipient
        if self.participantStates[rc].image then
            local w, h = love.graphics.getDimensions()
            if self.participantStates[rc].recipient then
                love.graphics.setColor(0, 0, 0)
                love.graphics.rectangle("fill",
                    self.rightTop.x, self.rightTop.y, self.rightTop.w, self.rightTop.h)

                local name = self.theme:getName(self.presentation.submissions[self.currentSub].recipient)

                local w1, w2 = senderFontA:getWidth("RECIPIENT"), senderFontB:getWidth(name)
                love.graphics.setColor(1, 1, 1)
                love.graphics.setFont(senderFontA)
                love.graphics.print("RECIPIENT",
                    self.rightTop.x + math.floor((self.rightTop.w - w1) / 2),
                    self.rightTop.y)

                love.graphics.setFont(senderFontB)
                love.graphics.print(name,
                    self.rightTop.x + math.floor((self.rightTop.w - w2) / 2),
                    self.rightTop.y + senderFontA:getHeight())

                self:drawPrevSantas(self.presentation.submissions[self.currentSub].recipient,
                    self.rightTop.x + math.floor(self.rightTop.w / 2),
                    self.rightTop.y + senderFontA:getHeight() + senderFontB:getHeight() + 10)
            end

            if self.participantStates[rc].sender then
                love.graphics.setColor(0, 0, 0)
                love.graphics.rectangle("fill",
                    self.rightBot.x, self.rightBot.y, self.rightBot.w, self.rightBot.h)

                local name = self.presentation.submissions[self.currentSub].sender
                local sp = self.theme.spec.participants[name]
                if sp and sp.fancyName ~= "" then
                    name = self.theme.spec.participants[name].fancyName
                end

                local w1, w2 = senderFontA:getWidth("SENDER"), senderFontB:getWidth(name)
                love.graphics.setColor(1, 1, 1)
                love.graphics.setFont(senderFontA)
                love.graphics.print("SENDER",
                    self.rightBot.x + math.floor((self.rightBot.w - w1) / 2),
                    self.rightBot.y)

                love.graphics.setFont(senderFontB)
                love.graphics.print(name,
                    self.rightBot.x + math.floor((self.rightBot.w - w2) / 2),
                    self.rightBot.y + senderFontA:getHeight())
                self:drawPrevSantas(self.presentation.submissions[self.currentSub].sender,
                    self.rightBot.x + math.floor(self.rightBot.w / 2),
                    self.rightBot.y + senderFontA:getHeight() + senderFontB:getHeight() + 10)
            end
        end
    end
    self.layout:draw()

    -- self.layout:drawDebugRects()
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

        local p1x, p1y = ps.line.rx + 20 * (nnx / 2 - ndx), ps.line.ry + 20 * (nny / 2 - ndy)
        local p2x, p2y = ps.line.rx + 20 * (-nnx / 2 - ndx), ps.line.ry + 20 * (-nny / 2 - ndy)
        love.graphics.line(ps.line.rx, ps.line.ry, p1x, p1y)
        love.graphics.line(ps.line.rx, ps.line.ry, p2x, p2y)

        love.graphics.circle("fill", ps.line.sx, ps.line.sy, 5 / 2)
        love.graphics.circle("fill", ps.line.rx, ps.line.ry, 5 / 2)
        love.graphics.circle("fill", p1x, p1y, 5 / 2)
        love.graphics.circle("fill", p2x, p2y, 5 / 2)
    end
end

function Presenter:drawLeftPanel(rect)
    love.graphics.push("all")
    love.graphics.setColor(0, 0, 0, 1)
    love.graphics.rectangle("fill", 0, 0, rect.w, rect.h)
    love.graphics.translate(5, 5)
    love.graphics.setScissor(15, 15, rect.w - 10, rect.h - 10)
    love.graphics.setFont(presenterFont)
    love.graphics.setColor(1, 1, 1)
    love.graphics.translate(0, self.scroll * (rect.h - 10 - #self.presentation.submissions * presenterFont:getHeight()))
    for i, sub in ipairs(self.presentation.submissions) do
        local rc = sub.recipient
        if i == self.currentSub then
            love.graphics.setColor(0.5, 0.5, 1, 0.50)
            love.graphics.rectangle("fill", 0, 0, rect.w - 10, presenterFont:getHeight())
        elseif i == self.hover then
            love.graphics.setColor(1, 1, 1, 0.50)
            love.graphics.rectangle("fill", 0, 0, rect.w - 10, presenterFont:getHeight())
        end
        local name = rc
        local sp = self.theme.spec.participants[rc]
        if sp and sp.fancyName ~= "" then
            name = self.theme.spec.participants[name].fancyName
        end
        if not self.participantStates[rc] then
            love.graphics.setColor(0.5, 0.5, 0.5)
        else
            love.graphics.setColor(1, 1, 1)
        end
        love.graphics.print(name)

        if self.participantStates[rc].recipient then
            love.graphics.setColor(recvColor)
            love.graphics.circle("fill", rect.w - 40, (presenterFont:getHeight()) / 2, 10)
        end

        local thisPersonsSub = self.presentation:findSubBySender(rc)
        if thisPersonsSub and self.participantStates[thisPersonsSub.recipient] and self.participantStates[thisPersonsSub.recipient].sender then
            love.graphics.setColor(sentColor)
            love.graphics.circle("fill", rect.w - 60, (presenterFont:getHeight()) / 2, 10)
        end

        love.graphics.translate(0, presenterFont:getHeight())
    end
    love.graphics.pop()
end

return Presenter
