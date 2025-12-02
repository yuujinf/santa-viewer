local Media = {}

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
    print(self.filename)
    print(extension)
    if extension == ".jpeg" or extension == ".png" or extension == ".jpg" then
        self.type = "image"
        self.data = love.graphics.newImage(self.filename)
    elseif extension == ".ogv" then
        self.type = "video"
        self.data = love.video.newVideoStream(self.filename)
    end
end

return Media
