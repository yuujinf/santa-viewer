local smoothstep = require("lib.smoothstep")
local Layout = require("lib.layout")
local colorFromHex = require("lib.colorFromHex")
local posfmod = require("lib.posfmod")

local AABB = require("lib.aabb")
local outline = require("lib.outline")
local Portrait = require("portrait")

local Presentation = require("presentation")
local ImageViewer = require("imageviewer")
local Theme = require("theme")
local WB = require("wrappingbackground")

local Media = require("media")

local Presenter = {}

local presenterFont = love.graphics.newFont(MAIN_FONT, 24)
local bubbleFont = love.graphics.newFont(MAIN_FONT, 24)

local senderFontA = love.graphics.newFont(MAIN_FONT, 48)
local senderFontB = love.graphics.newFont(MAIN_FONT, 48)

local creditsFont = love.graphics.newFont(MAIN_FONT, 64)
local titleFont = love.graphics.newFont(MAIN_FONT, 96)

local sentColor = colorFromHex("648fff")
local recvColor = colorFromHex("dc267f")

local music = love.sound.newSoundData("assets/super_treadmill.ogg")
local musicSrc = love.audio.newSource(music)
musicSrc:setVolume(1)
musicSrc:setPitch(1)

local musicBPM = 153
local musicOffset = 0.042
local lastBeat = musicOffset
local currentTick = 0
local tickLength = ((60 / musicBPM) / 2)
local musicStart = 0

local function inBeatRange(beatS, beatD)
    return currentTick >= 2 * beatS and currentTick < 2 * beatD
end

local function interpolate(beatS, beatD, t)
    local a = musicOffset + 2 * beatS * tickLength
    local b = musicOffset + 2 * beatD * tickLength
    return (t - a) / (b - a)
end

local SLIDESHOW_RATE = (60 / musicBPM) / 4

local MAX_SCROLL_SPEED = 400

local PREFETCH_RADIUS = 8

local vignetteShader = love.graphics.newShader([[
    const float M = distance(vec2(0.5,0.5),vec2(0,0));
    vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
    {
        vec2 uv = screen_coords/love_ScreenSize.xy;
        float d = distance(uv, vec2(0.5,0.5))/M;

        return vec4(vec3(0.0), pow(d,5));
    }
]])

-- main section starts: beat 80
-- B section: beat 144
-- slow breakdown (play animations here): 208-239
-- anim should end at 272
-- arrow animation: 288-352
--
-- 4 animations (gobb, shawk, brick, gremlin) will play for 8 bits each
-- One animation (kirigamium) will play over 4 beats
-- accounting for the extra beats added by the animations (36), all other images
-- must be played within the remaining 208-36 = 156 beats
--
--
-- maybe reduce the length of each animation to 4? means we are left with 172 beats
-- which might be a little tight

local assLogo = love.graphics.newImage("assets/2025/logo.png")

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

    self.participantStates = {}
    self.creditsList = {}
    self.creditsPos = 1

    self.slideshowActive = false
    self.arrowsActive = false
    self.currentArrow = 0

    self.showAll = false

    self.godmode = false
    self.portrait = Portrait:new { image = self.theme.main }

    self.moveAnim = nil

    self.bg:newExtraCanvas("cold")
    self.bg:newExtraCanvas("hot", true)

    -- Image prefetcher
    self.fetcherThread = love.thread.newThread("workers/imagePreLoader.lua")
    self.fetchedMedia = {}
    self.fetcherThread:start()

    for _, p in ipairs(self.theme.participantList) do
        local ps = {
            image = true,
            recipient = true,
            sender = true,

        }
        self.participantStates[p.name] = ps
        table.insert(self.creditsList, p.name)
    end

    for i, s in ipairs(self.presentation.submissions) do
        self.fetchedMedia[i] = {
            status = "unloaded",
            media = nil,
        }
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

    for i = 1, 7 do
        local fract = math.ceil(113 * (8 - i) / 8)
        self.bg:newExtraCanvas("cold" .. i)
        self:arrowsUpTo(fract, self.bg:getCanvas("cold" .. i))
    end

    self.cycleParticipantList = {}
    local cycs = self.presentation:getCycles()
    for i, cyc in ipairs(cycs) do
        for _, p in ipairs(cyc) do
            table.insert(self.cycleParticipantList, {
                participant = p,
                cycle = i,
            })
        end
    end

    -- self:arrowsUpTo(113)
    -- self:drawCycle("kenchicku")

    self.mode = "explore"
    self.prevMode = nil

    self.hoverParticipant = nil

    self.slideshowOrdering = {
        "yummygoods",
        "oedone",
        "csabre",
        "burningcore",
        "jafa",
        "thanzenn",
        "misterm",
        "ekusupanshon",
        "kirigamium",
        "jayofthedamned",
        "gobbocks",
        "butterblast",
        "iceberg",
        "daydada",
        "dipsheet",
        "takanoart",
        "electrogremlin",
        "safershawk",
        "joecruely",
        "anastimafilia",
        "maniacalfork",
        "spellsx",
        "squishmeister",
        "tenmazen",
        "pivko",
        "fof",
        "sixes",
        "nagatoast",
        "hitthat5050",
        "rem",
        "nagatomunch",
        "juicyjuicy",
        "thebreadguardian",
        "brick",
        "mrloading",
        "orewapika",
        "vlacksr",
        "chubilewd",
        "lambdaz",
        "natto",
        "globuleart",
        "meehow",
        "snooptogg",
        "hijinks",
        "floopynoodles",
        "rottonluck",
        "squishyfishy",
        "cielgoat",
        "natsuumaki",
        "usagirin",
        "sauteedloin",
        "bighammy",
        "fefero",
        "breadmuncha",
        "mimeticflesh",
        "belchwhore",
        "daviel",
        "evveses",
        "veryfilthything",
        "caravanofnoobs",
        "53hank",
        "feedtrick",
        "buttersita",
        "fujishino",
        "tdookus",
        "nopercentmilk",
        "princessofsmut",
        "meatpedal",
        "tomokotrash",
        "buttybutter",
        "foreigner",
        "katsutacle",
        "requinn",
        "bludkus",
        "seatbelt",
        "keroochub",
        "skeefs",
        "beltbuster",
        "alliend",
        "kageyragey",
        "alphavitus",
        "hooliganfreak",
        "toasty54",
        "porfirik",
        "vbone",
        "misskatt",
        "cjx4",
        "shadboy1945",
        "wingstair",
        "ruzzung",
        "imosoup",
        "takamoom",
        "kumamomo",
        "ramenwarwok",
        "beetleskull",
        "volpeartick",
        "tortugon",
        "smorepie",
        "waifudekai",
        "nikoi",
        "artisticlamppost",
        "funkinthetrunk",
        "chompeek",
        "crowbotx",
        "bulumblebee",
        "massgrave",
        "tsuyuki",
        "polaris",
        "spiritlander",
        "radicalsquidward",
        "poison",
        "kenchicku",
        "yuujinf",
    }

    self.inverseSlideshowOrdering = {}

    for i, rc in ipairs(self.slideshowOrdering) do
        local idx = self.presentation:findSubIndexByRecipient(rc)
        self.slideshowOrdering[i] = idx
        self.inverseSlideshowOrdering[idx] = i
    end

    self:rebuildLayout()
    self:updateImageViewer()

    self.events = {
        self:multiEvent(0,
            {
                startBeat = 0,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(-400, creditsFont, "* WARNING *")
                        self:drawCreditsLine(-300, creditsFont,
                            "The following video contains rapidly flashing images and graphics which",
                            "may cause discomfort and/or seizures for those with photosensitive epilepsy.",
                            "Viewer discretion is advised.")
                    end
                end
            },
            {
                startBeat = 8,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        local cc = love.graphics.getCanvas()
                        love.graphics.setCanvas(self.creditsCanvas)
                        love.graphics.clear()
                        love.graphics.setCanvas(cc)
                    end
                end
            },
            {
                startBeat = 16,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(-300, titleFont, "Architecture Secret Santa 2025 Compilation")
                    end
                end
            },
            {
                startBeat = 20,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(300, creditsFont, "organized by StygianSkies and Smugdotpng")
                    end
                end
            },
            {
                startBeat = 24,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(400, creditsFont, "and hosted by Yuujin F")
                    end
                end
            },
            {
                startBeat = 28,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        local cc = love.graphics.getCanvas()
                        love.graphics.setCanvas(self.creditsCanvas)
                        love.graphics.clear()
                        love.graphics.setCanvas(cc)
                    end
                end
            }
        ),
        -- Blinder event
        {
            startBeat = 32,
            length = 16,
            blinderLevel = 0,
            onTick = function(s, tick)
                local t = (tick - 64) % 16
                if t % 3 ~= 2 and t < 13 then
                    s.blinderLevel = s.blinderLevel + 1
                    self.bg.shader:send("blinder", s.blinderLevel / 18)
                end
            end
        },
        self:multiEvent(48,
            {
                startBeat = 0,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(-200, creditsFont, "This is a collaboration involving 113 artists.")
                    end
                end
            },
            {
                startBeat = 4,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(0, creditsFont, "Each artist has submitted a fats-themed idea...")
                    end
                end
            },
            {
                startBeat = 8,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(200, creditsFont, "and have each received one to work on in secret.")
                    end
                end
            },
            {
                startBeat = 12,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        local cc = love.graphics.getCanvas()
                        love.graphics.setCanvas(self.creditsCanvas)
                        love.graphics.clear()
                        love.graphics.setCanvas(cc)
                    end
                end
            },
            {
                startBeat = 16,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(-200, creditsFont,
                            "These 113 artists have each created a total of 168 images*")
                        self:drawCreditsLine(400, senderFontA,
                            "* Paid content will not appear in this compilation *")
                    end
                end
            },
            {
                startBeat = 20,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(0, creditsFont, "...featuring 137 unique characters.")
                    end
                end
            },
            {
                startBeat = 24,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(200, creditsFont, "Let's check out all their hard work!")
                    end
                end
            },
            {
                startBeat = 28,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        local cc = love.graphics.getCanvas()
                        love.graphics.setCanvas(self.creditsCanvas)
                        love.graphics.clear()
                        love.graphics.setCanvas(cc)
                    end
                end
            }
        ),
        self:showParticipantEvent("yummygoods", 80),
        "oedone",
        "csabre",
        "burningcore",
        "jafa",
        "thanzenn",
        "misterm",
        "ekusupanshon",
        "kirigamium",
        "jayofthedamned",
        "gobbocks",
        "butterblast",
        "iceberg",
        "daydada",
        "dipsheet",
        "takanoart",
        "electrogremlin",
        "safershawk",
        "joecruely",
        "anastimafilia",
        "maniacalfork",
        "spellsx",
        "squishmeister",
        "tenmazen",
        "pivko",
        "fof",
        "sixes",
        "nagatoast",
        "hitthat5050",
        "rem",
        "nagatomunch",
        "juicyjuicy",
        "thebreadguardian",
        "brick",
        "mrloading",
        "orewapika",
        "vlacksr",
        "chubilewd",
        "lambdaz",
        "natto",
        "globuleart",
        "meehow",
        "snooptogg",
        "hijinks",
        "floopynoodles",
        "rottonluck",
        "squishyfishy",
        "cielgoat",
        "natsuumaki",
        "usagirin",
        "sauteedloin",
        "bighammy",
        "fefero",
        "breadmuncha",
        "mimeticflesh",
        "belchwhore",
        "daviel",
        "evveses",
        "veryfilthything",
        "caravanofnoobs",
        "53hank",
        "feedtrick",
        "buttersita",
        self:panParticipantEvent("fujishino", 4, "v"),
        "tdookus",
        "nopercentmilk",
        "princessofsmut",
        "meatpedal",
        "tomokotrash",
        "buttybutter",
        "foreigner",
        "katsutacle",
        "requinn",
        "bludkus",
        "seatbelt",
        "keroochub",
        "skeefs",
        "beltbuster",
        "alliend",
        "kageyragey",
        "alphavitus",
        "hooliganfreak",
        "toasty54",
        "porfirik",
        "vbone",
        "misskatt",
        "cjx4",
        "shadboy1945",
        "wingstair",
        "ruzzung",
        self:panParticipantEvent("imosoup", 4, "h"),
        "takamoom",
        "kumamomo",
        "ramenwarwok",
        "beetleskull",
        "volpeartick",
        "tortugon",
        "smorepie",
        -- self:holdParticipantEvent("waifudekai", 2),
        -- self:holdParticipantEvent("nikoi", 2),
        -- self:holdParticipantEvent("artisticlamppost", 2),
        {
            startBeat = 200,
            length = 6,
            onTick = function(s, tick)
                local t = tick - s.startBeat * 2
                if t == 0 then
                    if self.mode ~= "image" then
                        self:setMode("image")
                    end
                    self:setSubmission(self.presentation:findSubIndexByRecipient("waifudekai"))
                    self.currentItem = 1
                    self:updateImageViewer()
                    self:moveMediaToCenter()
                    self:rebuildLayout()
                elseif t == 3 then
                    if self.mode ~= "image" then
                        self:setMode("image")
                    end
                    self:setSubmission(self.presentation:findSubIndexByRecipient("nikoi"))
                    self.currentItem = 1
                    self:updateImageViewer()
                    self:moveMediaToCenter()
                    self:rebuildLayout()
                elseif t == 7 then
                    if self.mode ~= "image" then
                        self:setMode("image")
                    end
                    self:setSubmission(self.presentation:findSubIndexByRecipient("artisticlamppost"))
                    self.currentItem = 1
                    self:updateImageViewer()
                    self:moveMediaToCenter()
                    self:rebuildLayout()
                end
            end
        },
        {
            startBeat = 207,
            length = 1,
            onBeat = function(s, beat)
                self:setMode("explore")
            end
        },

        self:holdParticipantEvent("funkinthetrunk", 8, 208),
        self:holdParticipantEvent("chompeek", 8),
        self:holdParticipantEvent("crowbotx", 8),
        self:holdParticipantEvent("bulumblebee", 8),
        self:holdParticipantEvent("massgrave", 4),
        "tsuyuki",
        "polaris",
        "spiritlander",
        "radicalsquidward",
        "poison",
        "kenchicku",
        "yuujinf",
        {
            startBeat = 272,
            length = 1,
            onBeat = function(s, beat)
                self:setMode("explore")
                self.oldOffsetX, self.oldOffsetY = self.bg.offsetX, self.bg.offsetY
            end,
        },
        self:multiEvent(280,
            {
                startBeat = 0,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(-100, creditsFont,
                            "Now... let's see what all these matchups look like on this board.")
                    end
                end
            },
            {
                startBeat = 4,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(100, senderFontA, "(This will look terrible)")
                    end
                end
            },
            {
                startBeat = 8,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        local cc = love.graphics.getCanvas()
                        love.graphics.setCanvas(self.creditsCanvas)
                        love.graphics.clear()
                        love.graphics.setCanvas(cc)
                    end
                end
            },
            {
                startBeat = 40,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(0, creditsFont, "Disgusted yet?")
                    end
                end
            },
            {
                startBeat = 48,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        local cc = love.graphics.getCanvas()
                        love.graphics.setCanvas(self.creditsCanvas)
                        love.graphics.clear()
                        love.graphics.setCanvas(cc)
                    end
                end
            },
            {
                startBeat = 56,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(0, creditsFont, "I sure am.")
                    end
                end
            },
            {
                startBeat = 64,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        local cc = love.graphics.getCanvas()
                        love.graphics.setCanvas(self.creditsCanvas)
                        love.graphics.clear()
                        love.graphics.setCanvas(cc)
                    end
                end
            },
            {
                startBeat = 65,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(0, creditsFont, "Oh, I think it's done.")
                    end
                end
            }
        ),
        {
            startBeat = 350,
            length = 1,
            onBeat = function(s, beat)
                local cc = love.graphics.getCanvas()
                love.graphics.setCanvas(self.creditsCanvas)
                love.graphics.clear()
                love.graphics.setCanvas(self.bg:getCanvas("cold"))
                love.graphics.clear()
                love.graphics.setCanvas(cc)
            end
        },
        {
            startBeat = 352,
            length = 1,
            onBeat = function(s, beat)
                self:drawCycle(1)
            end
        },
        {
            startBeat = 360,
            length = 1,
            onBeat = function(s, beat)
                self:drawCycle(2)
            end
        },
        {
            startBeat = 368,
            length = 1,
            onBeat = function(s, beat)
                self:drawCycle(3)
            end
        },
        {
            startBeat = 375,
            length = 1,
            onBeat = function(s, beat)
                local cc = love.graphics.getCanvas()
                love.graphics.setCanvas(self.bg:getCanvas("cold"))
                love.graphics.clear()
                love.graphics.setCanvas(cc)
            end
        },
        {
            startBeat = 384,
            length = 8,
            blinderLevel = 0,
            onTick = function(s, tick)
                local t = (tick - 384 * 2) % 16
                if t ~= 2 and t ~= 5 and t ~= 8 and t ~= 11 and t < 13 then
                    s.blinderLevel = s.blinderLevel + 1
                    if s.blinderLevel > 9 then
                        return
                    end
                    if s.blinderLevel == 2 then
                        self.bg:setEnabled("cold", false)
                    elseif s.blinderLevel > 2 then
                        self.bg:setEnabled("cold" .. (s.blinderLevel - 2), false)
                    end
                    if s.blinderLevel >= 2 and s.blinderLevel <= 8 then
                        self.bg:setEnabled("cold" .. (s.blinderLevel - 1), true)
                    end
                end
            end
        },
        {
            startBeat = 390,
            length = 1,
            onBeat = function(s, beat)
                self.showAll = false
                self.bg:setEnabled("cold", self.showAll)
            end,
        },
        self:multiEvent(392,
            {
                startBeat = 0,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(-300, creditsFont,
                            "Thanks, once again, to all who have participated in this event.")
                    end
                end
            },
            {
                startBeat = 4,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(-100, creditsFont,
                            "Without your contributions, this thing wouldn't be as spectacular as it is.")
                    end
                end
            },
            {
                startBeat = 8,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(100, creditsFont, "You've all nailed it!")
                    end
                end
            },
            {
                startBeat = 12,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(300, creditsFont, "I can't wait to see what we'll do in 2026!")
                    end
                end
            },
            {
                startBeat = 16,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        local cc = love.graphics.getCanvas()
                        love.graphics.setCanvas(self.creditsCanvas)
                        love.graphics.clear()
                        love.graphics.setCanvas(cc)

                        self:drawCreditsLine(-200, creditsFont,
                            "StygianSkies has done an amazing job at managing this event",
                            "at a scale I couldn't have imagined years ago.")
                    end
                end
            },
            {
                startBeat = 20,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(0, creditsFont,
                            "Smug has also been helpful in getting lots more artists",
                            "on board, including several Japanese ones.")
                    end
                end
            },
            {
                startBeat = 24,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(200, creditsFont, "Without their efforts, this event would not be possible.")
                    end
                end
            },
            {
                startBeat = 28,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        local cc = love.graphics.getCanvas()
                        love.graphics.setCanvas(self.creditsCanvas)
                        love.graphics.clear()
                        love.graphics.setCanvas(cc)
                    end
                end
            },
            {
                startBeat = 32,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(-200, creditsFont,
                            "I, Yuujin F, have been responsible for all this other useless stuff.")
                    end
                end
            },
            {
                startBeat = 36,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(0, creditsFont,
                            "All visuals have been created by me using LOVE 2D and Kdenlive.")
                    end
                end
            },
            {
                startBeat = 40,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(200, creditsFont,
                            "The song used is 'Super Treadmill In-Game Theme' by Dave Cowen.")
                    end
                end
            },
            {
                startBeat = 44,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        local cc = love.graphics.getCanvas()
                        love.graphics.setCanvas(self.creditsCanvas)
                        love.graphics.clear()
                        love.graphics.setCanvas(cc)
                    end
                end
            },
            {
                startBeat = 48,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(-200, creditsFont,
                            "If anyone at Nitrome happens to be watching this...")
                    end
                end
            },
            {
                startBeat = 52,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(0, creditsFont,
                            "...uhh...")
                    end
                end
            },
            {
                startBeat = 56,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(200, creditsFont, "...sorry for desecrating your work.")
                    end
                end
            },
            {
                startBeat = 63,
                onBeat = function(s, beat)
                    if beat == s.startBeat then
                        self:drawCreditsLine(300, senderFontA, "Hire me tho")
                    end
                end
            }
        )
    }

    for i, _ in ipairs(self.events) do
        if type(self.events[i]) == "string" then
            self.events[i] = self:showParticipantEvent(self.events[i])
        end
    end

    for i, ev in ipairs(self.events) do
        if ev.startBeat == nil then
            if i == 1 then error("Must have a start beat") end
            ev.startBeat = self.events[i - 1].startBeat + self.events[i - 1].length
        end
        if ev.type == "showParticipant" or ev.type == "holdParticipant" or ev.type == "panParticipant" then
            print(ev.participant, ev.startBeat)
        elseif ev.startBeat == 200 then
            print("waifudekai", 200)
            print("nikoi", 201.5)
            print("lamp", 203.5)
        else
            print(ev.startBeat)
        end
    end

    self.currentEvent = 1

    self.scrollSpeed = 0

    self.creditsCanvas = love.graphics.newCanvas()

    self:prefetch()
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
            if self.mode == "side" then
                b:with(Layout.newItem {
                    id = "imageSideViewRect",
                    sizing = {
                        width = "grow",
                        height = "grow",
                    },
                }, function()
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
            elseif self.mode == "image" then
                local curSub = self.presentation.submissions[self.currentSub]
                b:with(Layout.newItem {
                    id = "imageSideViewRect",
                    sizing = {
                        width = "grow",
                        height = "grow",
                    },
                    childGap = 10,
                }, function()
                    b:with(Layout.newItem {
                        id = "left",
                        sizing = {
                            width = Layout.percentSizing(0.2),
                            height = "grow",
                        },
                        direction = "v",
                        alignment = {
                            h = "center",
                            v = "begin",
                        },
                        padding = Layout.padding(10),
                    }, function()
                        b:with(Layout.newItem {
                        }, function()
                            b:with(Layout.newTextItem {
                                font = senderFontA,
                                content = "RECIPIENT",
                                color = { 1, 1, 1 },
                                outline = {
                                    color = { 0, 0, 0 },
                                    radius = 5,
                                }
                            })
                        end)
                        -- b:with(Layout.newTextItem {
                        --     font = senderFontB,
                        --     content = self.theme:getName(curSub.recipient),
                        --     color = { 1, 1, 1 },
                        -- })
                        self:buildCreditsWindow(curSub.recipient, b)
                    end)
                    b:with(Layout.newItem {
                        id = "center",
                        sizing = {
                            width = "grow",
                            height = "grow",
                        },
                    })
                    b:with(Layout.newItem {
                        id = "right",
                        sizing = {
                            width = Layout.percentSizing(0.2),
                            height = "grow",
                        },
                        direction = "v",
                        alignment = {
                            h = "center",
                            v = "end",
                        },
                        padding = Layout.padding(10),
                    }, function()
                        self:buildCreditsWindow(curSub.sender, b)
                        b:with(Layout.newItem {
                            -- backgroundColor = { 0, 0, 0 },
                        }, function()
                            b:with(Layout.newTextItem {
                                font = senderFontA,
                                content = "SENDER",
                                color = { 1, 1, 1 },
                                outline = {
                                    color = { 0, 0, 0 },
                                    radius = 5,
                                }
                            })
                        end)
                        -- b:with(Layout.newTextItem {
                        --     font = senderFontB,
                        --     content = self.theme:getName(curSub.sender),
                        --     color = { 1, 1, 1 },
                        -- })
                    end)
                end)
            end
        end
    )

    self.layout:rebuildLayout()

    if self.mode == "side" then
        self.imageSideRect = self.layout:getById("imageSideArea").absRect
        self.imageSideLeftRect = self.layout:getById("imageSideViewRect").absRect
        self.imageSideLeftCX = self.imageSideLeftRect.x + math.floor(self.imageSideLeftRect.w / 2)
        self.imageSideLeftCY = self.imageSideLeftRect.y + math.floor(self.imageSideLeftRect.h / 2)

        self.rightTop = self.layout:getById("rightTop").absRect
        self.rightBot = self.layout:getById("rightBot").absRect
    elseif self.mode == "image" then
        self.centerRect = self.layout:getById("center").absRect
        self.leftRect = self.layout:getById("left").absRect
        self.rightRect = self.layout:getById("right").absRect
    end
end

function Presenter:setMode(mode)
    self.mode = mode

    if self.mode == "image" then
        self.imageViewer:zoomToFit()
    elseif self.mode == "side" then
    elseif self.mode == "credits" then
        self.creditsPos = 1
        self:highlightPerson(self.creditsList[self.creditsPos], true)
        self.creditsLayout = self:buildCreditsWindow(self.creditsList[self.creditsPos])
    end

    self:rebuildLayout()
    if self.mode == "side" then
        self:moveMediaToSide()
        self:updateCurrentHighlight()
    elseif self.mode == "image" then
        self:moveMediaToCenter()
    end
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

function Presenter:moveMediaToCenter()
    local aw = 40
    self.imageViewer:moveToSide(AABB:new(
        self.centerRect.x - aw / 2, self.centerRect.y + 20,
        self.centerRect.w + aw, self.centerRect.h - 40))
end

function Presenter:arrowsUpTo(n, canvas)
    local cc = love.graphics.getCanvas()
    canvas = canvas or self.bg:getCanvas("cold")
    love.graphics.setCanvas(canvas)
    love.graphics.clear()
    for i = 1, n do
        local sub = self.presentation.submissions[i]
        outline({ 0, 0, 0 }, 5, function()
            self.bg:doWrapped(
                function()
                    -- Draw participant bubbles
                    self:drawParticipantBubble(sub.recipient)
                end,
                function()
                    -- Draw participant bubbles
                    self:drawParticipantBubble(sub.sender)
                end,
                function()
                    -- Draw arrow
                    self:drawParticipantArrow(sub.sender)
                end)
        end)
    end
    love.graphics.setCanvas(cc)
end

function Presenter:drawCycle(index)
    local cc = love.graphics.getCanvas()
    love.graphics.setCanvas(self.bg:getCanvas("cold"))
    love.graphics.clear()
    for i, cp in ipairs(self.cycleParticipantList) do
        if cp.cycle == index then
            local sub = self.presentation:findSubByRecipient(cp.participant)
            local col = "red"
            if cp.cycle == 2 then
                col = "green"
            elseif cp.cycle == 3 then
                col = "blue"
            end
            if i % 2 == 1 then
                col = col .. "2"
            end
            outline({ 0, 0, 0 }, 5, function()
                self.bg:doWrapped(
                    function()
                        -- Draw participant bubbles
                        self:drawParticipantBubble(sub.recipient, col)
                    end,
                    function()
                        -- Draw participant bubbles
                        self:drawParticipantBubble(sub.sender, col)
                    end,
                    function()
                        -- Draw arrow
                        self:drawParticipantArrow(sub.sender, col)
                    end)
            end)
        end
    end
    love.graphics.setCanvas(cc)
end

function Presenter:highlightPerson(p, center)
    p = self.theme.spec.participants[p]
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
            if bestDist == nil or bestDist > dist then
                bestDist, bx, by = dist, bbx, bby
            end
        end
    end
    self.moveAnim = {
        ax = cx,
        ay = cy,
        bx = bx,
        by = by,
        t = 0,
        duration = tickLength / (musicSrc:getPitch() * 2)
    }
    local cw, ch = self.theme.main:getDimensions()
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
    if self.fetchedMedia[self.inverseSlideshowOrdering[self.currentSub]].status ~= "loaded" then
        self.imageViewer:clearMedia()
        return
    end

    print(self.presentation.submissions[self.currentSub].recipient)
    print(self.fetchedMedia[self.inverseSlideshowOrdering[self.currentSub]].status)

    self.imageViewer:setMedia(self
        .fetchedMedia[self.inverseSlideshowOrdering[self.currentSub]]
        .media[self.currentItem])
    if self.mode == "side" then
        self:moveMediaToSide()
    elseif self.mode == "image" then
        -- self.imageViewer:zoomToFit()
        self:moveMediaToCenter()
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
    local rc = self.presentation.submissions[s].recipient
    local ps = self.participantStates[rc]
    if not ps.image or not ps.recipient or not ps.sender then
        self.currentItem = self.currentItem + 1
        return
    end
    self:setSubmission(s)
    self.currentItem = self.presentation:numberOfItems(self.currentSub)
end

function Presenter:setSubmission(i)
    self.currentSub = i
    self:prefetch()
end

function Presenter:prefetch()
    local i = self.inverseSlideshowOrdering[self.currentSub]

    local sub = self.presentation.submissions[self.slideshowOrdering[i]]
    if self.fetchedMedia[i].status == "unloaded" then
        love.thread.getChannel('imageReq'):push {
            type = "fetch",
            subIndex = i,
            items = sub.items,
        }
        self.fetchedMedia[i].status = "fetching"
    else
        self.fetchedMedia[i].status = "reloaded"
    end

    local r = 1
    local sgn = 1
    while r <= PREFETCH_RADIUS do
        local j = (i + r * sgn - 1) % self.presentation:numberOfSubmissions() + 1
        if j < 1 then j = j + self.presentation:numberOfSubmissions() end
        local sub = self.presentation.submissions[self.slideshowOrdering[j]]
        if self.fetchedMedia[j].status == "unloaded" then
            love.thread.getChannel('imageReq'):push {
                type = "fetch",
                subIndex = self.slideshowOrdering[j],
                items = sub.items,
            }
            self.fetchedMedia[j].status = "fetching"
        else
            self.fetchedMedia[j].status = "reloaded"
        end
        if sgn > 0 then
            sgn = -sgn
        else
            sgn = -sgn
            r = r + 1
        end
    end

    for s, fm in ipairs(self.fetchedMedia) do
        if fm.status == "loaded" then
            fm.status = "unloaded"
            fm.media = nil
        elseif fm.status == "reloaded" then
            fm.status = "loaded"
        end
    end
end

function Presenter:handleMediaResp(resp)
    local st = self.fetchedMedia[self.inverseSlideshowOrdering[resp.subIndex]]
    print("loaded", self.presentation.submissions[resp.subIndex].recipient)
    st.status = "loaded"
    st.media = resp.media
    for _, m in ipairs(st.media) do
        setmetatable(m, Media)
        Media.__index = Media
    end

    if resp.subIndex == self.currentSub then
        self:updateImageViewer()
        if self.mode == "image" then
            self:moveMediaToCenter()
        end
        self:rebuildLayout()
    end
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
        -- if self.mode ~= "side" then
        --     self:setMode("side")
        --     return
        -- end
        if
            not self.participantStates[rc].recipient
        then
            self.participantStates[rc].recipient = true
        elseif
            not self.participantStates[rc].sender
        then
            self.participantStates[rc].sender = true
        else
            -- self:setMode("image")
            self:next()
            self:updateImageViewer()
            -- local rc = self.presentation.submissions[self.currentSub].recipient
            -- if self.participantStates[rc].image and self.participantStates[rc].sender and self.participantStates[rc].recipient then
            --     self:setMode("side")
            -- end
        end
    else
        self:next()
        self:updateImageViewer()
    end

    if self.mode == "side" then
        self:updateCurrentHighlight()
    end

    self:rebuildLayout()
end

function Presenter:showParticipantEvent(recipient, startBeat)
    local sb = self.presentation:findSubByRecipient(recipient)
    return {
        type = "showParticipant",
        participant = recipient,
        startBeat = startBeat,
        length = #sb.items,
        onBeat = function(s, beat)
            if beat == s.startBeat then
                if self.mode ~= "image" then
                    self:setMode("image")
                end
                self:setSubmission(self.presentation:findSubIndexByRecipient(recipient))
                self.currentItem = 1
                self:updateImageViewer()
                self:moveMediaToCenter()
                self:rebuildLayout()
            else
                self:advance()
                self:rebuildLayout()
            end
        end
    }
end

function Presenter:holdParticipantEvent(recipient, length, startBeat)
    local sb = self.presentation:findSubByRecipient(recipient)
    return {
        type = "holdParticipant",
        participant = recipient,
        startBeat = startBeat,
        length = length,
        onBeat = function(s, beat)
            if beat == s.startBeat then
                if self.mode ~= "image" then
                    self:setMode("image")
                end
                self:setSubmission(self.presentation:findSubIndexByRecipient(recipient))
                self.currentItem = 1
                self:updateImageViewer()
                self:moveMediaToCenter()
                self:rebuildLayout()
            end
        end
    }
end

function Presenter:panParticipantEvent(recipient, length, axis, startBeat)
    local sb = self.presentation:findSubByRecipient(recipient)
    return {
        type = "panParticipant",
        participant = recipient,
        startBeat = startBeat,
        length = length,
        axis = axis,
        onBeat = function(s, beat)
            if beat == s.startBeat then
                self:setSubmission(self.presentation:findSubIndexByRecipient(recipient))
                self.currentItem = 1
                self:updateImageViewer()

                local sw, sh = love.graphics.getDimensions()

                local aw = 40
                local rc = AABB:new(
                    self.centerRect.x - aw / 2, self.centerRect.y + 20,
                    self.centerRect.w + aw, self.centerRect.h - 40)

                local cx = math.floor(rc.x + rc.w / 2)
                local cy = math.floor(rc.y + rc.h / 2)
                self.imageViewer.offsetX = rc.x - math.floor((sw - rc.w) / 2)
                self.imageViewer.offsetY = rc.y - math.floor((sh - rc.h) / 2)

                if s.axis == "h" then
                    self.imageViewer.scaleFactor = rc.h / self.imageViewer:getMediaHeight()
                else
                    self.imageViewer.scaleFactor = rc.w / self.imageViewer:getMediaWidth()
                end

                self:rebuildLayout()
            end
        end,
        update = function(s, dt)
        end,
    }
end

function Presenter:multiEvent(startBeat, ...)
    local ev = {
        startBeat = startBeat,
        type = "multi",
        events = { ... },
        length = 0,
        onBeat = function(s, beat)
            for _, ev in ipairs(s.events) do
                if ev.onBeat then
                    ev:onBeat(beat - s.startBeat)
                end
            end
        end,
        update = function(s, dt)
            for _, ev in ipairs(s.events) do
                if ev.update then
                    ev:update(dt)
                end
            end
        end
    }
    for _, e in ipairs(ev.events) do
        ev.length = math.max(ev.length, e.startBeat + 1)
    end
    return ev
end

function Presenter:drawCreditsLine(h, font, ...)
    local sw, sh = self.creditsCanvas:getDimensions()

    local cc = love.graphics.getCanvas()

    love.graphics.setCanvas(self.creditsCanvas)
    love.graphics.setFont(font)
    love.graphics.setColor(1, 1, 1)
    local lns = { ... }
    outline({ 0, 0, 0 }, 10, function()
        for i, ln in ipairs(lns) do
            local w = font:getWidth(ln)
            love.graphics.print(ln, (sw - w) / 2, sh / 2 + h + (i - 3 / 2) * font:getHeight())
        end
    end)

    love.graphics.setCanvas(cc)
end

function Presenter:mousemoved(x, y, dx, dy, istouch)
    if self.mode ~= "image" then
        self.bg:mousemoved(x, y, dx, dy, istouch)

        self.hoverParticipant = self:participantAt(x, y)
        return
    end

    self.imageViewer:mousemoved(x, y, dx, dy, istouch)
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
    self.scroll = math.max(0, math.min(1, self.scroll + -0.05 * dy))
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
    if scancode == "j" then
        if not self.godmode then
            self.godmode = true
            self.showAll = true
            self.bg:setEnabled("cold", self.showAll)
            currentTick = musicStart * 2
            musicSrc:seek(tickLength * 2 * musicStart)
            lastBeat = musicOffset + tickLength * 2 * musicStart
            love.audio.play(musicSrc)
            self.arrowsActive = true
            self.currentArrow = 0
            self.everythingArrow = 1

            self:processTick()
        else
            self.godmode = false
            love.audio.stop(musicSrc)
        end
    end
    if scancode == "k" then
        self.arrowsActive = true
        self.currentArrow = 0
    end
    if not self.slideshowActive and scancode == "v" then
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
            self.creditsLayout = self:buildCreditsWindow(self.creditsList[self.creditsPos])
        elseif key == "left" then
            self.creditsPos = math.max(self.creditsPos - 1, 1)
            self:highlightPerson(self.creditsList[self.creditsPos], true)
            self.creditsLayout = self:buildCreditsWindow(self.creditsList[self.creditsPos])
        end
        return
    end
    if self.mode ~= "image" then
        if key == "lshift" then
            self.showAll = not self.showAll
            self.bg:setEnabled("cold", self.showAll)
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
    if (dt > (1 / 50)) then
        print(dt * 60)
    end
    local top = love.thread.getChannel('imageResp'):pop()
    if top then
        self:handleMediaResp(top)
    end

    if self.godmode and self.currentEvent <= #self.events then
        while musicSrc:tell() > lastBeat + tickLength do
            currentTick = currentTick + 1
            lastBeat = lastBeat + tickLength

            self:processTick()
        end
    end

    if self.godmode then
        -- Logo scroll speed
        if inBeatRange(48, 64) then
            local a = tickLength * 2 * 48
            local b = tickLength * 2 * 64
            local t = smoothstep(interpolate(48, 64, musicSrc:tell()))
            self.scrollSpeed = MAX_SCROLL_SPEED * t
        elseif inBeatRange(64, 272) then
            self.scrollSpeed = MAX_SCROLL_SPEED
        end

        -- Background tint
        if inBeatRange(72, 80) then
            local a = tickLength * 2 * 72
            local b = tickLength * 2 * 80
            local t = smoothstep(interpolate(72, 80, musicSrc:tell()))
            self.bg:setTint(1 - t * 0.5)
        elseif inBeatRange(80, 272) then
            self.bg:setTint(0.5)
        elseif inBeatRange(272, 280) then
            local a = tickLength * 2 * 280
            local b = tickLength * 2 * 272
            local t = smoothstep(1 - interpolate(272, 280, musicSrc:tell()))
            self.bg:setTint(1 - t * 0.5)
        elseif inBeatRange(392, 456) then
            local t = smoothstep(interpolate(392, 456, musicSrc:tell()))
            self.bg:setTint(1 - t)
        else
            self.bg:setTint(1)
        end

        if inBeatRange(48, 272) then
            self.bg.offsetX = posfmod(self.bg.offsetX - self.scrollSpeed * dt, self.bg.canvas:getWidth())
            self.bg.offsetY = posfmod(self.bg.offsetY + self.scrollSpeed / 2 * dt, self.bg.canvas:getHeight())
        elseif inBeatRange(272, 280) then
            local a = tickLength * 2 * 272
            local b = tickLength * 2 * 280
            local t = interpolate(272, 280, musicSrc:tell())
            t = 1 - (1 - t) * (1 - t)

            self.bg.offsetX = self.oldOffsetX * (1 - t)
            self.bg.offsetY = self.oldOffsetY * (1 - t) + self.bg.image:getHeight() * t
        elseif inBeatRange(352, 376) then
            local tm = posfmod(musicSrc:tell() - tickLength * 2 * 352 - musicOffset, tickLength * 16) / (tickLength * 16)
            tm = smoothstep(tm)
            self.bg.offsetX, self.bg.offsetY =
                -self.bg.image:getWidth() * tm * self.bg.scaleFactor,
                self.bg.image:getHeight() * tm * self.bg.scaleFactor
        else
            self.bg.offsetX, self.bg.offsetY = 0, 0
        end

        if inBeatRange(376, 384) then
            local t = math.min(1, interpolate(376, 384, musicSrc:tell()))
            local lim = math.ceil(t * 113)

            local cc = love.graphics.getCanvas()
            love.graphics.setCanvas(self.bg:getCanvas("cold"))
            while self.everythingArrow <= lim do
                local sub = self.presentation.submissions[self.everythingArrow]
                outline({ 0, 0, 0 }, 5, function()
                    self.bg:doWrapped(
                        function()
                            -- Draw participant bubbles
                            self:drawParticipantBubble(sub.recipient)
                        end,
                        function()
                            -- Draw participant bubbles
                            self:drawParticipantBubble(sub.sender)
                        end,
                        function()
                            -- Draw arrow
                            self:drawParticipantArrow(sub.sender)
                        end)
                end)
                self.everythingArrow = self.everythingArrow + 1
            end

            love.graphics.setCanvas(cc)
        end

        if inBeatRange(372, 376) then
            local t = smoothstep(math.max(0, math.min(1, interpolate(372, 376, musicSrc:tell()))))
            self.bg.scaleFactor = math.sqrt(1 + t * 2)
            self.bg.shader:send("zoom", self.bg.scaleFactor)
        elseif inBeatRange(376, 384) then
            local t = smoothstep(math.max(0, math.min(1, 1 - interpolate(376, 384, musicSrc:tell()))))
            self.bg.scaleFactor = math.sqrt(1 + t * 2)
            self.bg.shader:send("zoom", self.bg.scaleFactor)
        end
    end

    -- while musicSrc:tell() > lastBeat + 60 / musicBPM do
    --     self:next()
    --     self:updateImageViewer()
    --     lastBeat = lastBeat + 60 / musicBPM
    -- end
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
                self.bg.offsetX = posfmod(self.moveAnim.bx, self.bg.canvas:getWidth())
                self.bg.offsetY = posfmod(self.moveAnim.by, self.bg.canvas:getHeight())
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

function Presenter:processTick()
    if currentTick % 2 == 0 then
        local beat = math.floor(currentTick / 2)

        local ev = self.events[self.currentEvent]
        while beat >= ev.startBeat + ev.length do
            self.currentEvent = self.currentEvent + 1
            if self.currentEvent > #self.events then goto continue end
            ev = self.events[self.currentEvent]
        end

        if beat < ev.startBeat then goto continue end
        if ev.onBeat then
            ev:onBeat(beat)
        end
    end
    ::continue::

    if self.currentEvent <= #self.events then
        local ev = self.events[self.currentEvent]
        if currentTick >= ev.startBeat * 2 and ev.onTick then
            ev:onTick(currentTick)
        end
    end

    local arrowD = currentTick - 2 * 288
    if self.arrowsActive and arrowD >= 0 and arrowD <= 112 then
        self.currentArrow = self.currentArrow + 1
        local cp = self.cycleParticipantList[self.currentArrow]
        local sub = self.presentation:findSubByRecipient(cp.participant)
        local cc = love.graphics.getCanvas()
        local col = "red"
        if cp.cycle == 2 then
            col = "green"
        elseif cp.cycle == 3 then
            col = "blue"
        end
        if self.currentArrow % 2 == 1 then
            col = col .. "2"
        end
        love.graphics.setCanvas(self.bg:getCanvas("cold"))
        outline({ 0, 0, 0 }, 5, function()
            self.bg:doWrapped(
                function()
                    -- Draw participant bubbles
                    self:drawParticipantBubble(sub.recipient, col)
                end,
                function()
                    -- Draw participant bubbles
                    self:drawParticipantBubble(sub.sender, col)
                end,
                function()
                    -- Draw arrow
                    self:drawParticipantArrow(sub.sender, col)
                end)
        end)

        love.graphics.setCanvas(cc)


        -- self:highlightPerson(sub.recipient, true)
    end
end

function Presenter:quit()
    love.thread.getChannel("imageReq"):supply({
        type = "done",
    })
    self.fetcherThread:wait()
end

function Presenter:draw()
    if self.theme.spec.bgMode == "fill" then
        self.bgBack:draw()
    end
    love.graphics.setCanvas(self.bg:getCanvas("hot"))
    love.graphics.clear()
    love.graphics.setCanvas()

    if self.mode ~= "image" then
        -- Draw theme circles
        love.graphics.setCanvas(self.bg:getCanvas("hot"))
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
                love.graphics.push()
                love.graphics.translate(
                    pd.xPos - math.floor(self.creditsLayout.absRect.w / 2),
                    pd.yPos + 100
                )
                self.creditsLayout:draw()
                love.graphics.pop()
                -- love.graphics.setColor(0, 0, 0)
                -- love.graphics.rectangle("fill",
                --     pd.xPos - w / 2,
                --     pd.yPos + 100,
                --     w,
                --     100
                -- )

                -- love.graphics.setColor(1, 1, 1)
                -- love.graphics.setFont(senderFontA)
                -- love.graphics.print(name, pd.xPos - senderFontA:getWidth(name) / 2, pd.yPos + 100)
                -- self:drawPrevSantas(currentP, pd.xPos, pd.yPos + 100 + senderFontA:getHeight())
            end)
        end

        if self.godmode then
            if currentTick >= 2 * 288 and currentTick < 2 * 288 + 113 then
                local sub = self.presentation:findSubByRecipient(self.cycleParticipantList[self.currentArrow]
                    .participant)
                local a = musicOffset + tickLength * currentTick
                local t = (musicSrc:tell() - a) / tickLength
                t = 1 - (1 - t) * (1 - t) * (1 - t)
                outline({ 0, 0, 0 }, 5, function()
                    self.bg:doWrapped(
                        function()
                            -- Draw participant bubbles
                            self:drawParticipantBubble(sub.recipient, { 1, 1, 1 })
                        end,
                        function()
                            -- Draw participant bubbles
                            self:drawParticipantBubble(sub.sender, { 1, 1, 1 })
                        end,
                        function()
                            -- Draw arrow
                            self:drawParticipantArrow(sub.sender, { 1, 1, 1 })
                        end,
                        function()
                            self:drawInterpolatedBubble(sub.sender, t, { 1, 1, 1 })
                        end)
                end)
            end
        end

        if self.mode ~= "credits" and not self.godmode and self.hoverParticipant then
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


        if self.godmode then
            if inBeatRange(0, 16) then
                local b = tickLength * 2 * 16
                local t = musicSrc:tell() / b
                t = 1 - (1 - t) * (1 - t)
                local sw, sh = love.graphics.getDimensions()
                local ay = math.floor((sh - assLogo:getHeight()) / 2)
                local by = sh
                love.graphics.draw(assLogo,
                    math.floor((sw - assLogo:getWidth()) / 2),
                    math.floor(ay * t + by * (1 - t))
                )
            elseif inBeatRange(16, 48) then
                local sw, sh = love.graphics.getDimensions()
                love.graphics.draw(assLogo,
                    math.floor((sw - assLogo:getWidth()) / 2),
                    math.floor(math.floor((sh - assLogo:getHeight()) / 2))
                )
            end

            if currentTick >= 2 * 32 then
                self.bg:draw()
            end
        else
            self.bg:draw()
        end

        love.graphics.setShader(vignetteShader)
        love.graphics.setColor(1, 1, 1)
        love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
        love.graphics.setShader()

        if self.mode == "side" then
            self.imageViewer:draw()
        end
    else
        if not self.godmode then
            if self.mode == "image" then
                self.bg:setTint(0.5)
            else
                self.bg:setTint(0)
            end
        end
        self.bg:draw()
        love.graphics.setShader(vignetteShader)
        love.graphics.setColor(1, 1, 1)
        love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
        love.graphics.setShader()

        if self.godmode and self.currentEvent <= #self.events then
            love.graphics.push()
            local ev = self.events[self.currentEvent]
            if ev.type == "panParticipant" then
                local a = tickLength * 2 * ev.startBeat + 0.07
                local b = tickLength * 2 * (ev.startBeat + ev.length)
                local t = smoothstep((musicSrc:tell() - a) / (b - a))


                if ev.axis == "h" then
                    local aw = 40
                    local cw = self.centerRect.w + aw
                    local rw = self.imageViewer:getMediaWidth() * self.imageViewer.scaleFactor
                    love.graphics.translate((rw - cw) * (0.5 - t), 0)
                else
                    local ch = self.centerRect.h - 40
                    local rh = self.imageViewer:getMediaHeight() * self.imageViewer.scaleFactor
                    love.graphics.translate(0, (rh - ch) * (0.5 - t))
                end
            end
            self.imageViewer:draw()
            love.graphics.pop()
        else
            self.imageViewer:draw()
        end

        do
            local sb = self.presentation.submissions[self.currentSub]
            local sd, rc = self.theme.spec.participants[sb.sender], self.theme.spec.participants[sb.recipient]
            self.portrait:draw(
                math.floor(self.leftRect.x + self.leftRect.w / 2),
                math.floor(self.leftRect.y + self.leftRect.h / 2),
                rc.xPos, rc.yPos, 120
            )

            self.portrait:draw(
                math.floor(self.rightRect.x + self.rightRect.w / 2),
                math.floor(self.rightRect.y + self.rightRect.h / 2),
                sd.xPos, sd.yPos, 120
            )
        end
    end

    if self.mode == "side" then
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

    if self.godmode then
        love.graphics.draw(self.creditsCanvas)
    end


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

function Presenter:drawInterpolatedBubble(sender, t, color, hideText)
    local ln = self.participantStates[sender].line
    love.graphics.setLineWidth(5)

    local s = 1 - t

    local xx, yy = ln.sx * s + ln.rx * t, ln.sy * s + ln.ry * t

    love.graphics.setColor(self.theme:getColor(color or sender.color))
    love.graphics.circle("line", xx, yy, (1 + 2 * s * s) * (self.theme.spec.radius + 10))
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

function Presenter:buildCreditsWindow(p, b)
    local sp = self.theme.spec.participants[p]
    local ot = {
        color = { 0, 0, 0 },
        radius = 5,
    }
    b = b or Layout.newBuilder()
    local w = b:with(Layout.newItem {
        direction = "v",
        padding = Layout.padding(10),
        childGap = 5,
        backgroundColor = { 0, 0, 0, 0.5 },
        alignment = {
            h = "center",
            v = "center",
        }
    }, function()
        b:with(Layout.newTextItem {
            font = senderFontA,
            content = sp.fancyName,
            color = { 1, 1, 1 },
            outline = ot,
        })
        b:with(Layout.newItem {
            sizing = {
                width = Layout.fitSizing(300),
                height = Layout.fixedSizing(50),
            },
            drawer = function(l)
                self:drawPrevSantas(p, math.floor(l.rect.w / 2), 0)
            end
        })

        for k, v in pairs(sp.socials) do
            if v ~= "" then
                b:with(Layout.newTextItem {
                    font = bubbleFont,
                    content = string.format("%s: %s", k, v),
                    color = { 1, 1, 1 },
                    outline = ot,
                })
            end
        end
    end)
    w:rebuildLayout()
    return w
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

        local spoke1x, spoke1y = 20 * (nnx / 2 - ndx), 20 * (nny / 2 - ndy)
        local spoke2x, spoke2y = 20 * (-nnx / 2 - ndx), 20 * (-nny / 2 - ndy)
        local off = 0
        while off < D do
            local bx, by = ps.line.rx - ndx * off, ps.line.ry - ndy * off
            love.graphics.line(bx, by, bx + spoke1x, by + spoke1y)
            love.graphics.line(bx, by, bx + spoke2x, by + spoke2y)
            love.graphics.circle("fill", bx + spoke1x, by + spoke1y, 5 / 2)
            love.graphics.circle("fill", bx + spoke2x, by + spoke2y, 5 / 2)

            off = off + 50
        end

        love.graphics.circle("fill", ps.line.sx, ps.line.sy, 5 / 2)
        love.graphics.circle("fill", ps.line.rx, ps.line.ry, 5 / 2)
    end
end

return Presenter
