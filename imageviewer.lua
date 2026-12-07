local Media = require("media")
local Layout = require("lib.layout")

local ImageViewer = {}

local FIT_MARGIN = 20

function ImageViewer:new(o)
    o = o or {}
    setmetatable(o, self)
    self.__index = self

    o:initialize()
    return o
end

function ImageViewer:initialize()
    if self.filename then
        self:setMedia(self.filename)
    end

    self.offsetX = 0
    self.offsetY = 0

    self.dragging = false
    self.mouseOriginX = 0
    self.mouseOriginY = 0
    self.curOffsetX = 0
    self.curOffsetY = 0

    self.scaleLevel = 0
    self.scaleFactor = 1

    self:hideMedia()
end

function ImageViewer:loadMedia(filename)
    self:setMedia(Media:new { filename = filename })
end

function ImageViewer:setMedia(m)
    self.media = m
    print(self.media.newMediaState)
    self.mediaState = self.media:newMediaState()
    local w, h = self:getMediaDimensions()
    if w < 1920 and h < 1080 then
        print(w, h)
    end

    self.offsetX = 0
    self.offsetY = 0

    self.dragging = false
    self.mouseOriginX = 0
    self.mouseOriginY = 0
    self.curOffsetX = 0
    self.curOffsetY = 0

    self.scaleLevel = 0
    self.scaleFactor = 1
    self.zoomMode = "normal"
end

function ImageViewer:hideMedia()
    self.hide = true
    if self.media then
        self.mediaState:deactivate()
    end
end

function ImageViewer:unhideMedia()
    self.hide = false
    if self.media then
        self.mediaState:activate()
    end
end

function ImageViewer:clearMedia()
    self.media = nil
end

function ImageViewer:getMediaDimensions()
    if not self.media then
        return
    end

    return self.mediaState:getDimensions()
end

function ImageViewer:getMediaWidth()
    if not self.media then
        return
    end

    return self.mediaState:getWidth()
end

function ImageViewer:getMediaHeight()
    if not self.media then
        return
    end

    return self.mediaState:getHeight()
end

function ImageViewer:draw()
    if not self.media then
        return
    end

    local sw, sh = love.graphics.getDimensions()
    local xx, yy = math.floor(sw / 2 + self.offsetX + self.curOffsetX),
        math.floor(sh / 2 + self.offsetY + self.curOffsetY)
    xx, yy = xx + math.floor(-self:getMediaWidth() * self.scaleFactor / 2),
        yy + math.floor(-self:getMediaHeight() * self.scaleFactor / 2)
    love.graphics.setColor(0, 0, 0)
    love.graphics.rectangle("fill",
        xx - 10, yy - 10,
        self:getMediaWidth() * self.scaleFactor + 20,
        self:getMediaHeight() * self.scaleFactor + 20)

    love.graphics.push()
    love.graphics.translate(
        math.floor(sw / 2 + self.offsetX + self.curOffsetX),
        math.floor(sh / 2 + self.offsetY + self.curOffsetY)
    )
    love.graphics.scale(self.scaleFactor)
    love.graphics.translate(math.floor(-self:getMediaWidth() / 2), math.floor(-self:getMediaHeight() / 2))

    -- Draw background rectangle
    if self.hide then
        love.graphics.setColor(1, 0, 0)
        love.graphics.rectangle("fill", 0, 0, self:getMediaDimensions())
    else
        love.graphics.setColor(1, 1, 1)
        self.mediaState:draw()
    end
    love.graphics.pop()
end

function ImageViewer:mousemoved(x, y, dx, dy, istouch)
    if not self.media then
        return
    end
    if self.dragging and love.mouse.isDown(1) then
        self.curOffsetX, self.curOffsetY = x - self.mouseOriginX, y - self.mouseOriginY
    end
end

function ImageViewer:mousepressed(x, y, button, istouch, presses)
    if not self.media then
        return
    end
    if button == 1 then
        self.dragging = true
        self.mouseOriginX = x
        self.mouseOriginY = y
        self.curOffsetX = 0
        self.curOffsetY = 0
    end
end

function ImageViewer:mousereleased(x, y, button, istouch, presses)
    if not self.media then
        return
    end
    if button == 1 then
        self.dragging = false
        self.offsetX = self.offsetX + self.curOffsetX
        self.offsetY = self.offsetY + self.curOffsetY
        self.curOffsetX = 0
        self.curOffsetY = 0
    end
end

function ImageViewer:wheelmoved(dx, dy)
    if not self.media then
        return
    end

    local oldLevel, oldFactor = self.scaleLevel, self.scaleFactor
    if self.zoomMode == "fit" then
        if dy < 0 then
            self.scaleLevel = math.floor(math.log(self.scaleFactor, 2))
        elseif dy > 0 then
            self.scaleLevel = math.ceil(math.log(self.scaleFactor, 2))
        else
            return
        end
        self.scaleFactor = 2 ^ self.scaleLevel
        self.zoomMode = "normal"

        self.scaleFactor = 2 ^ self.scaleLevel

        local delta = self.scaleFactor / oldFactor

        -- Adjust the offset position based on zoom
        local mx, my = love.mouse.getPosition()
        local sx, sy = love.graphics.getDimensions()
        mx, my = mx - sx / 2, my - sy / 2

        local ddx, ddy = (self.offsetX - mx), (self.offsetY - my)
        self.offsetX = self.offsetX + ddx * (delta - 1)
        self.offsetY = self.offsetY + ddy * (delta - 1)

        return
    end
    if dy < 0 then
        self.scaleLevel = self.scaleLevel - 1
    elseif dy > 0 then
        self.scaleLevel = self.scaleLevel + 1
    end

    if oldLevel == oldFactor then
        return
    end

    self.scaleFactor = 2 ^ self.scaleLevel

    local delta = self.scaleFactor / oldFactor

    -- Adjust the offset position based on zoom
    local mx, my = love.mouse.getPosition()
    local sx, sy = love.graphics.getDimensions()
    mx, my = mx - sx / 2, my - sy / 2

    local ddx, ddy = (self.offsetX - mx), (self.offsetY - my)
    self.offsetX = self.offsetX + ddx * (delta - 1)
    self.offsetY = self.offsetY + ddy * (delta - 1)
end

function ImageViewer:update(dt)
    if self.media then
        self.mediaState:update(dt)
    end
end

function ImageViewer:zoomToFit()
    if not self.media then return end
    self.offsetX = 0
    self.offsetY = 0

    self.dragging = false
    self.mouseOriginX = 0
    self.mouseOriginY = 0
    self.curOffsetX = 0
    self.curOffsetY = 0

    local sw, sh = love.graphics.getDimensions()
    self.scaleFactor =
        math.min((sw - FIT_MARGIN * 2) / self:getMediaWidth(), (sh - FIT_MARGIN * 2) / self:getMediaHeight())

    self.zoomMode = "fit"
end

function ImageViewer:moveToSide(rect)
    if not self.media then return end
    local sw, sh = love.graphics.getDimensions()
    local cx = math.floor(rect.x + rect.w / 2)
    local cy = math.floor(rect.y + rect.h / 2)
    self.offsetX = rect.x - math.floor((sw - rect.w) / 2)
    self.offsetY = rect.y - math.floor((sh - rect.h) / 2)
    self.scaleFactor =
        math.min(rect.w / self:getMediaWidth(), rect.h / self:getMediaHeight())
end

return ImageViewer
