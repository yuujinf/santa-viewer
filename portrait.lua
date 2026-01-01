local Portrait = {}

function Portrait:new(o)
    o = o or {}
    setmetatable(o, self)
    self.__index = self

    o:initialize()
    return o
end

function Portrait:initialize()
    self.image = self.image or love.graphics.newImage(self.filename)

    self.image:setWrap("repeat", "repeat", "repeat")
    self.shader = love.graphics.newShader([[
        const float EPSILON = 0.001;
        const float SCALE = 2;
        uniform Image im;
        uniform vec2 imDims;
        uniform vec2 offset;
        uniform vec2 p;

        vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
        {
            vec2 uv = ((screen_coords-offset));
            float dist = distance(vec2(0,0), uv.xy);
            vec4 tx = Texel(im, (uv/SCALE+p)/imDims);
            return tx * color;
        }
    ]])

    self.shader:send("im", self.image)
    self.shader:send("imDims", { self.image:getDimensions() })
end

function Portrait:draw(x, y, px, py, r)
    love.graphics.setColor(0, 0, 0)
    love.graphics.circle("fill", x, y, r + 5)
    love.graphics.setColor(1, 1, 1)
    self.shader:send("offset", { x, y })
    self.shader:send("p", { px, py })
    love.graphics.setShader(self.shader)
    love.graphics.circle("fill", x, y, r)
    love.graphics.setShader()
end

return Portrait
