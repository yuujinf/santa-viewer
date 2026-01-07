local love = require("love")
love.image = require("love.image")
love.video = require("love.video")
love.graphics = require("love.graphics")
local Media = require("media")

local done = false

while not done do
    local ch = love.thread.getChannel('imageReq')
    local v = ch:demand()
    if v.type == "fetch" then
        local media = {}
        for j, it in ipairs(v.items) do
            media[j] = Media:new { filename = it.path }
        end

        love.thread.getChannel('imageResp'):push {
            subIndex = v.subIndex,
            media = media,
        }
    elseif v.type == "done" then
        break
    end
end

print("work done")
