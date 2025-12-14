local function posfmod(x, m)
    local v = math.fmod(x, m)
    if v < 0 then return v + m else return v end
end

return posfmod
