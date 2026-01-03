local OUTLINE_CANVAS = love.graphics.newCanvas()
local canvasMap = {}

local outlineShader = love.graphics.newShader([[
    const float EPSILON = 0.001;
    uniform int radius;
    uniform vec2 step_size;
    uniform vec3 outline_color;

    vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
    {
        vec4 output_color = vec4(0);
        float max_alpha = 0.0;
        for (int dy = -radius; dy <= radius; dy++) {
            for (int dx = -radius; dx <= radius; dx++) {
                if (dx*dx + dy*dy >= radius*radius) {
                    continue;
                }
                float cur_alpha = Texel(
                    tex,
                    texture_coords + vec2(float(dx),float(dy))*step_size
                ).a;
                if (max_alpha < cur_alpha) {
                    max_alpha = cur_alpha;
                }
            }
        }
        if (max_alpha > EPSILON) {
            output_color += vec4(outline_color, 1.0);
        }
        vec4 texture_color = Texel(tex, texture_coords);
        output_color.xyz += texture_color.xyz * texture_color.a;
        return output_color * color;
    }
]])

local function outline(color, radius, ...)
    local outerCanvas = love.graphics.getCanvas()
    local sx, sy, wh, wv, wz
    if outerCanvas then
        sx, sy = outerCanvas:getDimensions()
        wh, wv, wz = outerCanvas:getWrap()
    else
        sx, sy = love.graphics.getDimensions()
        wh, wv, wz = "clampzero", "clampzero", "clampzero"
    end
    local ss = string.format("%q:%q:%q:%q:%q", sx, sy, wh, wv, wz)
    local canvas = canvasMap[ss]
    if not canvas then
        canvas = love.graphics.newCanvas(sx, sy)
        print(wh, wv, wz)
        canvas:setWrap(wh, wv, wz)
        canvasMap[ss] = canvas
    end

    outlineShader:send("radius", radius)
    outlineShader:send("outline_color", color)
    outlineShader:send("step_size", { 1 / canvas:getWidth(), 1 / canvas:getHeight() })

    local drawcalls = { ... }
    for _, f in ipairs(drawcalls) do
        love.graphics.setCanvas(canvas)
        love.graphics.clear()
        f()
        love.graphics.setCanvas(outerCanvas)
        -- Lol
        love.graphics.setColor(1, 1, 1)
        love.graphics.setShader(outlineShader)
        love.graphics.push()
        love.graphics.origin()
        love.graphics.draw(canvas)
        love.graphics.pop()
        love.graphics.setShader()
    end
end

return outline
