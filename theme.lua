local Theme = {}

local json = require("lib.json")

local colorFromHex = require("lib.colorFromHex")

COLORS = {
    red = colorFromHex("fa4141"),
    red2 = colorFromHex("f28585"),
    yellow = colorFromHex("fdbb2e"),
    green = colorFromHex("9bdc70"),
    green2 = colorFromHex("bcdda6"),
    cyan = colorFromHex("4bdafa"),
    blue = colorFromHex("5074ea"),
    blue2 = colorFromHex("8fa4ea"),
    purple = colorFromHex("c76ceb"),
}

function Theme:new(o)
    o = o or {}
    setmetatable(o, self)
    self.__index = self

    o:initialize()
    return o
end

function Theme:initialize()
    if self.themeName then self:loadTheme(self.themeName) end
end

function Theme:loadTheme(name)
    local path = "themes/" .. name

    self.avatars = {}
    self.bg = love.graphics.newImage(path .. "/" .. "bg.png") or nil
    self.main = love.graphics.newImage(path .. "/" .. "participants.png") or nil

    local avDir = love.filesystem.getDirectoryItems(path .. "/" .. "avatars")
    for _, a in ipairs(avDir) do
        local newAv = love.graphics.newImage(avDir .. "/" .. a)
        if newAv then
            local basename = string.match(a, "(.+)-.+")
            self.avatars[basename] = newAv
        end
    end

    local data = love.filesystem.read(path .. "/" .. "spec.json")
    self.spec = json.decode(data)

    self.participantList = {}

    for k, v in pairs(self.spec.participants) do
        table.insert(self.participantList, {
            name = k,
            value = v,
        })

        v.xPos = v.xPos or 0
        v.yPos = v.yPos or 0
        v.radius = v.radius or 40
        v.fancyName = v.fancyName or name
    end

    local posData = love.filesystem.read(path .. "/" .. "positions.json")
    if posData then
        local positions = json.decode(posData)
        for k, v in pairs(self.spec.participants) do
            v.xPos = positions[k].x
            v.yPos = positions[k].y
        end
    end


    table.sort(self.participantList, function(a, b)
        return a.name < b.name
    end)
end

function Theme:save(destination)
    local path = "themes/" .. destination .. "/spec.json"
    print("saving to", path)
    local data = json.encode(self.spec)
    love.filesystem.write(path, data)

    local posPath = "themes/" .. destination .. "/positions.json"
    local posData = {}
    for k, v in pairs(self.spec.participants) do
        posData[k] = { x = v.xPos, y = v.yPos }
    end
    love.filesystem.write(posPath, json.encode(posData))
end

function Theme:getColor(colorName)
    local col = COLORS[colorName]
    if col then return col end
    return { 1, 1, 1 }
end

function Theme.load(name)
    return Theme:new({ themeName = name })
end

function Theme:getName(name)
    return self.spec.participants[name].fancyName or name
end

return Theme
