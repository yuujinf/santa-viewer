local WrappingBackground = {}

function WrappingBackground:new(o)
    o = o or {}
    setmetatable(o, self)
    self.__index = self

    o:initialize()
    return o
end

function WrappingBackground:initialize()
    self.image = self.image or love.graphics.newImage(self.filename)
    self.canvas = love.graphics.newCanvas(self.image:getDimensions())
    self.extCanvas = love.graphics.newCanvas(self.image:getDimensions())
    self.extraCanvases = {}
    self.canvasMap = {}

    self.image:setWrap("repeat", "repeat", "repeat")
    self.canvas:setWrap("repeat", "repeat", "repeat")
    self.extCanvas:setWrap("repeat", "repeat", "repeat")

    self.dragging = false
    self.mouseOriginX = 0
    self.mouseOriginY = 0
    self.offsetX = 0
    self.offsetY = 0
    self.curOffsetX = 0
    self.curOffsetY = 0

    self.scaleLevel = 0
    self.scaleFactor = 1

    if self.mode == "fill" then
        local sw, sh = love.graphics.getDimensions()
        self.scaleFactor = math.min(
            sw / self.image:getWidth(),
            sh / self.image:getHeight())
    end
    self.mode = self.mode or "wrap"
    self:setWrap(self.mode == "wrap")

    self.shader = love.graphics.newShader([[
        /* for some arcane reason this epsilon is necessary */
        const float EPSILON = 0.001;

        uniform float tint;

        uniform Image wrapIm;
        uniform vec2 canvasDims;
        uniform vec2 offset;
        uniform vec2 currentOffset;
        uniform float zoom;
        uniform float blinder;

        vec3 hsv2rgb(vec3 c)
        {
            vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
            vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
            return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
        }

        vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
        {
            screen_coords += EPSILON;
            vec2 uv = (((screen_coords - offset -currentOffset) - love_ScreenSize.xy/2)/canvasDims);
            uv = (uv/zoom+0.5);
            vec4 texturecolor = Texel(wrapIm, uv);
            float lvl = fract(uv.x+uv.y);
            lvl = 1-mix(lvl,1.5-lvl,1-step(lvl,0.5));
            float st = step(blinder, lvl);
            return mix(texturecolor, vec4(0), st) * color * vec4(tint,tint,tint,1.0);
        }
    ]])
    self.shader:send("canvasDims", { self.canvas:getDimensions() })
    self.shader:send("offset", { 0, 0 })
    self.shader:send("currentOffset", { 0, 0 })
    self.shader:send("zoom", self.scaleFactor)
    self.shader:send("tint", 0.5)
    self.shader:send("blinder", 1)
end

function WrappingBackground:zoomToFit()
    local sw, sh = love.graphics.getDimensions()
    self.offsetX = 0
    self.offsetY = 0
    self.curOffsetX = 0
    self.curOffsetY = 0
    -- self.scaleFactor = math.min(
    --     sw / self.image:getWidth(),
    --     sh / self.image:getHeight())
end

function WrappingBackground:screenToCanvasCoords(sx, sy)
    local px, py =
        (sx - self.offsetX - self.curOffsetX -
            love.graphics.getWidth() / 2) / self.scaleFactor - self.canvas:getWidth() / 2,
        (sy - self.offsetY - self.curOffsetY - love.graphics.getHeight() / 2) / self.scaleFactor -
        self.canvas:getHeight() / 2
    if self.mode == "wrap" then
        px, py = math.fmod(px, self.canvas:getWidth()), math.fmod(py, self.canvas:getHeight())
    end
    if px < 0 then px = px + self.canvas:getWidth() end
    if py < 0 then py = py + self.canvas:getHeight() end

    return px, py
end

function WrappingBackground:mousemoved(x, y, dx, dy, istouch)
    if self.dragging and love.mouse.isDown(2) then
        self.curOffsetX, self.curOffsetY = x - self.mouseOriginX, y - self.mouseOriginY
    end
end

function WrappingBackground:mousepressed(x, y, button, istouch, presses)
    if button == 2 then
        self.dragging = true
        self.mouseOriginX = x
        self.mouseOriginY = y
        self.curOffsetX = 0
        self.curOffsetY = 0
    end
end

function WrappingBackground:mousereleased(x, y, button, istouch, presses)
    if button == 2 then
        self.dragging = false
        self.offsetX = self.offsetX + self.curOffsetX
        self.offsetY = self.offsetY + self.curOffsetY
        self.curOffsetX = 0
        self.curOffsetY = 0
    end
end

function WrappingBackground:keypressed(key, scancode, isrepeat)
end

function WrappingBackground:wheelmoved(dx, dy)
    return
    -- TODO: copy the math from imageviewer over here
    -- local oldLevel, oldFactor = self.scaleLevel, self.scaleFactor
    -- if dy < 0 then
    --     self.scaleLevel = self.scaleLevel - 1
    -- elseif dy > 0 then
    --     self.scaleLevel = self.scaleLevel + 1
    -- end
    -- self.scaleFactor = 2 ^ self.scaleLevel

    -- local delta = self.scaleFactor / oldFactor

    -- local mx, my = self:screenToCanvasCoords(love.mouse.getPosition())
    -- local ddx, ddy = self.offsetX - mx, self.offsetY - my
    -- self.offsetX = self.offsetX + ddx * (delta - 1)
    -- self.offsetY = self.offsetY + ddy * (delta - 1)

    -- self.shader:send("zoom", self.scaleFactor)
end

function WrappingBackground:update(dt)
    -- self.scene:update(dt)
end

function WrappingBackground:draw()
    love.graphics.setCanvas(self.canvas)
    love.graphics.clear()
    love.graphics.setColor(1, 1, 1)
    love.graphics.setLineWidth(1)
    love.graphics.draw(self.image, 0, 0)
    love.graphics.setCanvas()
    self.shader:send("offset", { self.offsetX, self.offsetY })
    self.shader:send("currentOffset", { self.curOffsetX, self.curOffsetY })
    love.graphics.setShader(self.shader)
    self.shader:send("wrapIm", self.canvas)
    love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
    self.shader:send("tint", 1)
    self.shader:send("wrapIm", self.extCanvas)
    love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())

    for _, cv in ipairs(self.extraCanvases) do
        if cv.enabled then
            self.shader:send("wrapIm", cv.canvas)
            love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
        end
    end

    love.graphics.setShader()
end

function WrappingBackground:setTint(tint)
    self.shader:send("tint", tint)
end

function WrappingBackground:setWrap(wrap)
    if wrap then
        self.canvas:setWrap("repeat", "repeat", "repeat")
        self.extCanvas:setWrap("repeat", "repeat", "repeat")
    else
        self.canvas:setWrap("clampzero", "clampzero", "clampzero")
        self.extCanvas:setWrap("clampzero", "clampzero", "clampzero")
    end
end

function WrappingBackground:doWrapped(...)
    local fs = { ... }
    if self.mode == "fill" then
        for _, f in ipairs(fs) do
            f()
        end
        return
    end

    for _, f in ipairs(fs) do
        for dy = -1, 1 do
            for dx = -1, 1 do
                love.graphics.push()
                love.graphics.translate(
                    dx * self.extCanvas:getWidth(),
                    dy * self.extCanvas:getHeight()
                )
                -- draw interior elements here
                f()
                love.graphics.pop()
            end
        end
    end
end

function WrappingBackground:newExtraCanvas(name, enabled)
    local c = love.graphics.newCanvas(self.image:getDimensions())
    c:setWrap(self.canvas:getWrap())
    local cc = love.graphics.getCanvas()
    love.graphics.setCanvas(c)
    love.graphics.clear()
    love.graphics.setCanvas(cc)
    table.insert(self.extraCanvases, {
        canvas = c,
        enabled = enabled,
    })
    self.canvasMap[name] = #self.extraCanvases
end

function WrappingBackground:getCanvas(name)
    local c = self.canvasMap[name]
    if c then
        return self.extraCanvases[c].canvas
    end
end

function WrappingBackground:setEnabled(name, enabled)
    self.extraCanvases[self.canvasMap[name]].enabled = enabled
end

return WrappingBackground
