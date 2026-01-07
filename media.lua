local love = require("love")
if not love.image then error("could not load love.image") end

local Media = {}

local MediaState = {}

function MediaState:new(o)
    o = o or {}
    setmetatable(o, self)
    self.__index = self

    o:initialize()
    return o
end

function MediaState:initialize()
    if not self.media then
        error("Must provide media")
    end

    if self.media.type == "video" then
        self.videoState = love.graphics.newVideo(self.media.data)
    elseif self.media.type == "image" then
        self.imageState = love.graphics.newImage(self.media.data)
    end

    self:deactivate()
end

function MediaState:activate()
    self.active = true
    if self.media.type == "video" then
        self.videoState:rewind()
        self.videoState:play()
    end
end

function MediaState:deactivate()
    self.active = false
    if self.media.type == "video" then
        self.videoState:pause()
    end
end

function MediaState:draw()
    if not self.active then
        return
    end

    if self.media.type == "video" then
        love.graphics.draw(self.videoState, 0, 0)
    elseif self.media.type == "image" then
        love.graphics.draw(self.imageState, 0, 0)
    end
end

function MediaState:getDimensions()
    if self.media.type == "image" then
        return self.imageState:getDimensions()
    else
        return self.videoState:getDimensions()
    end
end

function MediaState:getWidth()
    if self.media.type == "image" then
        return self.imageState:getWidth()
    else
        return self.videoState:getWidth()
    end
end

function MediaState:getHeight()
    if self.media.type == "image" then
        return self.imageState:getHeight()
    else
        return self.videoState:getHeight()
    end
end

function MediaState:update(dt)
    if not self.active then
        return
    end

    if self.media.type == "video" and not self.videoState:isPlaying() then
        self.videoState:rewind()
        self.videoState:play()
    end
end

function Media:new(o)
    o = o or {}
    setmetatable(o, self)
    self.__index = self

    o:initialize()
    return o
end

function Media:initialize()
    if not self.filename then
        error("Must provide filename")
    end

    -- Extract extension from file
    local extension = string.match(self.filename, "%..+$")
    if extension == ".jpeg" or extension == ".png" or extension == ".jpg" then
        self.type = "image"
        self.data = love.image.newImageData(self.filename)
    elseif extension == ".ogv" or extension == ".ogx" then
        self.type = "video"
        self.data = love.video.newVideoStream(self.filename)
    end
end

function Media:newMediaState()
    return MediaState:new({ media = self })
end

return Media
