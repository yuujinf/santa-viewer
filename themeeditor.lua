local Layout = require("lib.layout")
local Scene = require("lib.scene")

local THEME = "2025theme"

local ThemeEditor = Scene.newScene()

local Theme = require("theme")
local WB = require("wrappingbackground")

local presenterFont = love.graphics.newFont(24)

function ThemeEditor:initialize(params)
    self.scroll = 0
    self.leftPanelVisible = true

    self.currentParticipant = nil
    self.hover = nil

    self.cx = 0
    self.cy = 0

    self:loadTheme(THEME)
    self.theme:save(THEME)
    self:rebuildLayout()
end

function ThemeEditor:rebuildLayout()
    self.screenW, self.screenH = love.graphics.getDimensions()

    local b = Layout.newBuilder()
    self.layout = b:with(Layout.newItem {
        sizing = Layout.rectSizing(self.screenW, self.screenH),
        padding = Layout.padding(10),
        direction = "h",
        childGap = 10,
    }, function()
        b:with(Layout.newItem({
            id = "leftPanel",
            sizing = {
                width = Layout.percentSizing(0.2),
                height = "grow",
            },
            drawer = function(l)
                if self.leftPanelVisible then
                    self:drawLeftPanel(l.rect)
                end
            end,
        }))
    end)
    self.layout:rebuildLayout()
    self.leftPanelRect = self.layout:getById("leftPanel").absRect
end

function ThemeEditor:loadTheme(themeName)
    self.theme = Theme.load(themeName)

    assert(self.theme.bg, "Must have bg")
    if self.theme.spec.bgMode == "fill" then
        self.bgBack = WB:new({
            image = self.theme.bg,
            mode = self.theme.spec.bgMode,
        })
        self.bg = WB:new({
            image = self.theme.main,
            mode = "wrap",
        })
        self.bg:setWrap(false)
    else
        self.bg = WB:new({
            image = self.theme.main,
            mode = "wrap",
        })
    end

    self.bg:setTint(1)

    self:rebuildLayout()
end

function ThemeEditor:saveTheme(destination)
    self.theme:save(destination)
end

function ThemeEditor:mousemoved(x, y, dx, dy, istouch)
    if self.leftPanelVisible then
        local rx, ry =
            x - (self.leftPanelRect.x + 5),
            y
            - (self.leftPanelRect.y + 5)
            - (
                self.scroll
                * (self.leftPanelRect.h - 10 - #self.theme.participantList * presenterFont:getHeight())
            )

        if rx >= 0 and rx <= self.leftPanelRect.w then
            self.hover = math.floor(ry / presenterFont:getHeight()) + 1
        else
            self.hover = nil
        end
    end

    self.bg:mousemoved(x, y, dx, dy, istouch)

    if self.layout:mousemoved(x, y, dx, dy, istouch) then return end
end

function ThemeEditor:mousepressed(x, y, button, istouch, presses)
    if button == 1 then
        if self.leftPanelRect:contains({ x, y }) then
            self.currentParticipant = self.hover
        elseif self.currentParticipant then
            local ptc = self.theme.participantList[self.currentParticipant].value
            ptc.xPos, ptc.yPos = self.bg:screenToCanvasCoords(x, y)
            ptc.xPos, ptc.yPos = math.floor((ptc.xPos + 1) / 2) * 2, math.floor((ptc.yPos + 1) / 2) * 2
        end
    end

    self.bg:mousepressed(x, y, button, istouch, presses)
    if self.layout:mousepressed(x, y, button, istouch, presses) then return end
end

function ThemeEditor:mousereleased(x, y, button, istouch, presses)
    self.bg:mousereleased(x, y, button, istouch, presses)
    if self.layout:mousereleased(x, y, button, istouch, presses) then return end
end

function ThemeEditor:keypressed(key, scancode, isrepeat)
    if scancode == "s" and love.keyboard.isDown("lctrl") then
        self:saveTheme(THEME)
    end
    self.bg:keypressed(key, scancode, isrepeat)
    if self.layout:keypressed(key, scancode, isrepeat) then return end
end

function ThemeEditor:wheelmoved(dx, dy)
    if not self.leftPanelRect:contains({ love.mouse.getPosition() }) or dy == 0 then
        self.bg:wheelmoved(dx, dy)
        return
    end

    self.scroll = math.max(0, math.min(1, self.scroll + -0.05 * dy))
    if self.layout:wheelmoved(dx, dy) then return end
end

function ThemeEditor:scrollItemPosition(i)
    local y = self.scroll * (self.leftPanelRect.h - 10 - #self.theme.participantList * presenterFont:getHeight())
    y = y + (i - 1) * presenterFont:getHeight()
    return y
end

function ThemeEditor:draw()
    if self.theme.spec.bgMode == "fill" then
        self.bgBack:draw()
    end
    local extCanvas = self.bg.extCanvas
    love.graphics.setCanvas(extCanvas)
    love.graphics.clear()
    love.graphics.setColor(1, 1, 1)

    if self.currentParticipant then
        local pt = self.theme.participantList[self.currentParticipant]
        local name = pt.name
        local ptc = pt.value
        for dy = -1, 1 do
            for dx = -1, 1 do
                love.graphics.push()
                love.graphics.translate(
                    dx * extCanvas:getWidth(),
                    dy * extCanvas:getHeight()
                )
                -- draw interior elements here
                love.graphics.setLineWidth(10)
                love.graphics.setColor({ 0, 0, 0 })
                love.graphics.circle("line", ptc.xPos, ptc.yPos, 130)
                love.graphics.setColor(self.theme:getColor(ptc.color))
                love.graphics.circle("line", ptc.xPos, ptc.yPos, 120)
                love.graphics.setLineWidth(1)
                love.graphics.line(ptc.xPos - 120, ptc.yPos, ptc.xPos + 120, ptc.yPos)
                love.graphics.line(ptc.xPos, ptc.yPos - 120, ptc.xPos, ptc.yPos + 120)
                love.graphics.pop()
            end
        end
    end

    love.graphics.setCanvas()
    self.bg:draw()
    self.layout:draw()
end

function ThemeEditor:drawLeftPanel(rect)
    love.graphics.push("all")
    love.graphics.setColor(0, 0, 0, 1)
    love.graphics.rectangle("fill", 0, 0, rect.w, rect.h)
    love.graphics.translate(5, 5)
    love.graphics.setScissor(15, 15, rect.w - 10, rect.h - 10)
    love.graphics.setFont(presenterFont)
    love.graphics.setColor(1, 1, 1)
    love.graphics.translate(0,
        self.scroll * (rect.h - 10 - #self.theme.participantList * presenterFont:getHeight()))
    for i, ps in ipairs(self.theme.participantList) do
        local name = ps.name
        local sp = self.theme.spec.participants[name]
        if sp and sp.fancyName ~= "" then
            name = self.theme.spec.participants[name].fancyName
        end

        if i == self.currentParticipant then
            love.graphics.setColor(0.5, 0.5, 1, 0.50)
            love.graphics.rectangle("fill", 0, 0, rect.w - 10, presenterFont:getHeight())
        elseif i == self.hover then
            love.graphics.setColor(1, 1, 1, 0.50)
            love.graphics.rectangle("fill", 0, 0, rect.w - 10, presenterFont:getHeight())
        end

        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.print(name)
        love.graphics.translate(0, presenterFont:getHeight())
    end
    love.graphics.pop()
end

return ThemeEditor
