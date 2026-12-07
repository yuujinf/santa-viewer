local MediaManager = {}

local Media = require("media")

MAX_AGE = 50

-- Initializes the media manager and starts its preloader thread.
function MediaManager:initialize()
    self.fetcherThread = love.thread.newThread("workers/imagePreLoader.lua")
    self.fetchedMedia = {}
    self.fetcherThread:start()
end

-- Kills the preloader thread. Must be called when the program closes.
function MediaManager:quit()
    love.thread.getChannel("imageReq"):supply({
        type = "done",
    })
    self.fetcherThread:wait()
end

-- Handles completed image requests.
function MediaManager:handleResp()
    while true do
        local top = love.thread.getChannel('imageResp'):pop()
        if top == nil then return end

        self.fetchedMedia[top.subIdx].status = "ready"
        self.fetchedMedia[top.subIdx].media = top.media
        local medias = top.media
        for i = 1, #medias do
            setmetatable(medias[i], Media)
            Media.__index = Media
        end
        self.fetchedMedia[top.subIdx].media = medias
        self:moveToTop(top.subIdx)

        print(string.format("loaded submission %d", top.subIdx))
    end
end

-- Moves the given submission index to the top, and increases the age of all other submissions.
-- Submissions older than MAX_AGE will be pruned.
function MediaManager:moveToTop(subIdx)
    local oldMedia = {}
    for idx, fm in pairs(self.fetchedMedia) do
        if idx == subIdx then
            fm.age = 0
        elseif fm.status == "ready" then
            fm.age = fm.age + 1
            if fm.age > MAX_AGE then
                table.insert(oldMedia, idx)
            end
        end
    end

    for oldIdx in ipairs(oldMedia) do
        oldMedia[oldIdx] = nil
    end
end

-- Loads all media files for the given submission. This will block the main thread, so this may
-- cause a stutter for large files.
function MediaManager:getMediaBlocking(subIdx, items)
    if self.fetchedMedia[subIdx] ~= nil then
        if self.fetchedMedia[subIdx].status == "ready" then
            self:moveToTop(subIdx)
            return self.fetchedMedia[subIdx].media
        else
            error("Attempted to do a blocking load after a threaded load")
            return
        end
    end

    local m = {
        status = "ready",
        age = 0,
        media = {}
    }
    for j, it in ipairs(items) do
        m.media[j] = Media:new { filename = it.path }
    end
    self.fetchedMedia[subIdx] = m
    self:moveToTop(subIdx)
    return m.media
end

-- Initiates a threaded request for the given submission's media files.
function MediaManager:requestMediaThreaded(subIdx, items, reload)
    if self.fetchedMedia[subIdx] ~= nil then
        if self.fetchedMedia[subIdx].status == "loading" then
            return
        elseif self.fetchedMedia[subIdx].status == "ready" and not reload then
            return
        end
    end

    love.thread.getChannel('imageReq'):push {
        type = "fetch",
        subIdx = subIdx,
        items = items,
    }

    self.fetchedMedia[subIdx] = {
        status = "loading",
        media = {}
    }
end

-- Gets the status of the given submission's media files in the media manager. This will return
-- three possible values: 'notLoaded' if the submission isn't loaded, 'loading' if it's in the process
-- of loading, and 'ready' if it's loaded.
function MediaManager:getMediaStatus(subIdx)
    if self.fetchedMedia[subIdx] == nil then
        return "notLoaded"
    else
        return self.fetchedMedia[subIdx].status
    end
end

-- If the given submission's media files are loaded, this function will retrieve them. This function
-- MUST be called after you call MediaManager:getMediaStatus.
function MediaManager:getMediaThreaded(subIdx)
    if self.fetchedMedia[subIdx] == nil then
        error("Attempted to get threaded media when it doesn't exist! Call MediaManager:getMediaStatus first")
        return
    end
    if self.fetchedMedia[subIdx].status ~= "ready" then
        error("Attempted to get fetched media when it's not ready. Call MediaManager:getMediaStatus first")
        return
    end
    return self.fetchedMedia[subIdx].media
end

MediaManager:initialize()

return MediaManager
