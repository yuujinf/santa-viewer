local Presentation = {}
local rot13 = require("lib.rot13")

function Presentation:new(o)
    o = o or {}
    setmetatable(o, self)
    self.__index = self

    o:initialize()
    return o
end

function Presentation:initialize()
    assert(self.projectName, "Must provide project name")
    self:loadPresentation(self.projectName)
end

function Presentation:loadPresentation(pn)
    local path = "projects/" .. pn

    self.submissions = {}
    self.participants = {}
    self.avatars = {}


    -- Maps senders to their corresponding submission
    -- TODO: self.sendMap[sender] returns the submission indices of ALL submissions that sender has made.
    -- self.recvMap[recp] returns the submission indices of ALL submissions that particular recipient has gotten.
    -- Check API for all places where 'findSUbIndexBySender' and 'findSubIndexByRecipient' are used.
    self.sendMap = {}
    self.recvMap = {}

    local directories = love.filesystem.getDirectoryItems(path)
    table.sort(directories)

    -- find and remove avatars directory
    for i = #directories, 1, -1 do
        if directories[i] == "avatars" then
            table.remove(directories, i)
        end
    end

    -- handle loading avatars separately here
    local imcount = 1
    for i, f in ipairs(directories) do
        local sub = {}
        sub.recipient = string.gsub(f, "%d+-", "")
        local subDirs = { "" }
        sub.items = {}
        while #subDirs > 0 do
            local d = table.remove(subDirs, 1)
            local entries = love.filesystem.getDirectoryItems(path .. "/" .. f .. d)
            table.sort(entries)

            for j, e in ipairs(entries) do
                local info = love.filesystem.getInfo(path .. "/" .. f .. d .. "/" .. e)
                if info.type == "directory" then
                    -- table.insert(subDirs, d .. "/" .. e)
                else
                    if d == "" then
                        local sender = string.match(e, "(%w+)-")
                        if sub.sender ~= nil and sub.sender ~= sender then
                            error("Submission with multiple senders")
                        end
                        sub.sender = sender
                    end
                    table.insert(sub.items, {
                        path = path .. "/" .. f .. d .. "/" .. e
                    })
                    imcount = imcount + 1
                end
            end
        end

        table.insert(self.submissions, sub)
        table.insert(self.participants, sub.recipient)
        self.sendMap[sub.sender] = i
        self.recvMap[sub.recipient] = i
    end
end

function Presentation.load(projectName)
    return Presentation:new({ projectName = projectName })
end

function Presentation:getMedia(subIdx, itemIdx)
    return self.submissions[subIdx].items[itemIdx]
end

function Presentation:numberOfSubmissions()
    return #self.submissions
end

function Presentation:numberOfItems(subIdx)
    return #self.submissions[subIdx].items
end

function Presentation:findSubBySender(sender)
    return self.submissions[self.sendMap[sender]]
end

function Presentation:findSubByRecipient(recv)
    return self.submissions[self.recvMap[recv]]
end

function Presentation:findSubIndexBySender(sender)
    return self.sendMap[sender]
end

function Presentation:findSubIndexByRecipient(recv)
    return self.recvMap[recv]
end

function Presentation:printCycles()
    local visited = {}
    for i, p in ipairs(self.participants) do
        if visited[i] == nil then
            print("!CYCLE!")
            visited[i] = true
            print(self.participants[i])

            local head = self.sendMap[self.participants[i]]
            while head ~= i do
                if head == nil or visited[head] then break end
                visited[head] = true
                print(self.participants[head])
                head = self.sendMap[self.participants[head]]
            end
            print("")
        end
    end
end

function Presentation:getCycles()
    local visited = {}
    local cycs = {}
    for i, p in ipairs(self.participants) do
        if visited[i] == nil then
            visited[i] = true
            local cyc = { self.participants[i] }
            local head = self.sendMap[self.participants[i]]
            while head ~= i do
                if head == nil or visited[head] then break end
                visited[head] = true
                table.insert(cyc, self.participants[head])
                head = self.sendMap[self.participants[head]]
            end
            table.insert(cycs, cyc)
        end
    end

    return cycs
end

function Presentation:printMatchups()
    for i, s in pairs(self.submissions) do
        print(string.format("%d,%s,%s,%d", i, s.recipient, s.sender, #s.items))
    end
end

return Presentation
