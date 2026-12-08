local ImageViewer = {}

local Media = require("media")
local Layout = require("lib.layout")
local AABB = require("lib.aabb")

local FIT_MARGIN = 20

function ImageViewer:new(o)
    o = o or {}
    setmetatable(o, self)
    self.__index = self

    o:initialize()
    return o
end

function ImageViewer:initialize()
    self.mediaList = nil
    self.mediaStates = nil

    self.status = "notLoaded"
    self.offsetX = 0
    self.offsetY = 0

    self.dragging = false
    self.mouseOriginX = 0
    self.mouseOriginY = 0
    self.curOffsetX = 0
    self.curOffsetY = 0

    self.scaleLevel = 0
    self.scaleFactor = 1

    self.currentItem = nil

    self.refRect = AABB:new(0, 0, love.graphics.getDimensions())

    self:hideMedia()
end

function ImageViewer:setMediaList(mediaList)
    self.mediaList = mediaList
    self.mediaStates = {}

    for i, media in ipairs(self.mediaList) do
        table.insert(self.mediaStates, media:newMediaState())
        self.mediaStates[i]:deactivate()
    end

    print(self.mediaList)
    self.currentItem = 1
    self.status = "ready"

    self:fitInRect()
end

function ImageViewer:hideMedia()
    self.hide = true
end

function ImageViewer:showMedia()
    self.hide = false
    self:setItem(1)
end

function ImageViewer:setItem(i)
    self.currentItem = i
    for j, media in ipairs(self.mediaStates) do
        if i == j then
            media:activate()
        else
            media:deactivate()
        end
    end

    self:fitInRect()
end

function ImageViewer:clearMedia()
    self.mediaList = nil
    self.mediaStates = nil
    self.status = "notLoaded"
end

function ImageViewer:getCurrentMediaDimensions()
    if not self.mediaList then
        return
    end

    return self.mediaStates[self.currentItem]:getDimensions()
end

function ImageViewer:getCurrentMediaWidth()
    if not self.mediaList then
        return
    end

    return self.mediaStates[self.currentItem]:getWidth()
end

function ImageViewer:getCurrentMediaHeight()
    if not self.mediaList then
        return
    end

    return self.mediaStates[self.currentItem]:getHeight()
end

function ImageViewer:draw()
    if self.status ~= "ready" then return end
    local cms = self.mediaStates[self.currentItem]

    local sw, sh = love.graphics.getDimensions()
    local xx, yy = math.floor(sw / 2 + self.offsetX + self.curOffsetX),
        math.floor(sh / 2 + self.offsetY + self.curOffsetY)
    xx, yy = xx + math.floor(-cms:getWidth() * self.scaleFactor / 2),
        yy + math.floor(-cms:getHeight() * self.scaleFactor / 2)
    love.graphics.setColor(0, 0, 0)
    love.graphics.rectangle("fill",
        xx - 10, yy - 10,
        cms:getWidth() * self.scaleFactor + 20,
        cms:getHeight() * self.scaleFactor + 20)

    love.graphics.push()
    love.graphics.translate(
        math.floor(sw / 2 + self.offsetX + self.curOffsetX),
        math.floor(sh / 2 + self.offsetY + self.curOffsetY)
    )
    love.graphics.scale(self.scaleFactor)
    love.graphics.translate(math.floor(-cms:getWidth() / 2), math.floor(-cms:getHeight() / 2))

    -- Draw background rectangle
    if self.hide then
        love.graphics.setColor(1, 0, 0)
        love.graphics.rectangle("fill", 0, 0, cms:getDimensions())
    else
        love.graphics.setColor(1, 1, 1)
        cms:draw()
    end
    love.graphics.pop()
end

function ImageViewer:mousemoved(x, y, dx, dy, istouch)
    if self.status ~= "ready" then return end

    if self.dragging and love.mouse.isDown(1) then
        self.curOffsetX, self.curOffsetY = x - self.mouseOriginX, y - self.mouseOriginY
    end
end

function ImageViewer:mousepressed(x, y, button, istouch, presses)
    if self.status ~= "ready" then return end

    if button == 1 then
        self.dragging = true
        self.mouseOriginX = x
        self.mouseOriginY = y
        self.curOffsetX = 0
        self.curOffsetY = 0
    end
end

function ImageViewer:mousereleased(x, y, button, istouch, presses)
    if self.status ~= "ready" then return end

    if button == 1 then
        self.dragging = false
        self.offsetX = self.offsetX + self.curOffsetX
        self.offsetY = self.offsetY + self.curOffsetY
        self.curOffsetX = 0
        self.curOffsetY = 0
    end
end

function ImageViewer:wheelmoved(dx, dy)
    if self.status ~= "ready" then
        print("not ready")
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
    if self.status ~= "ready" then return end
    local cms = self.mediaStates[self.currentItem]

    cms:update(dt)
end

function ImageViewer:zoomToFit()
    if self.status ~= "ready" then return end
    local cms = self.mediaStates[self.currentItem]

    self.offsetX = 0
    self.offsetY = 0

    self.dragging = false
    self.mouseOriginX = 0
    self.mouseOriginY = 0
    self.curOffsetX = 0
    self.curOffsetY = 0

    local sw, sh = love.graphics.getDimensions()
    self.scaleFactor =
        math.min((sw - FIT_MARGIN * 2) / cms:getWidth(), (sh - FIT_MARGIN * 2) / cms:getHeight())

    self.zoomMode = "fit"
end

function ImageViewer:fitInRect(rect)
    if self.status ~= "ready" then return end
    local cms = self.mediaStates[self.currentItem]

    if rect ~= nil then self.refRect = rect end

    local sw, sh = love.graphics.getDimensions()
    local cx = math.floor(self.refRect.x + self.refRect.w / 2)
    local cy = math.floor(self.refRect.y + self.refRect.h / 2)
    self.offsetX = self.refRect.x - math.floor((sw - self.refRect.w) / 2)
    self.offsetY = self.refRect.y - math.floor((sh - self.refRect.h) / 2)
    self.scaleFactor =
        math.min(self.refRect.w / cms:getWidth(), self.refRect.h / cms:getHeight())
end

return ImageViewer
