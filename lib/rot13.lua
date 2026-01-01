local function rot13(s)
    local res = ""
    local offset = 13

    for i = 1, #s do
        local c = string.byte(s, i)
        if c >= string.byte("A") and c <= string.byte("Z") then
            c = (c - string.byte("A") + offset) % 26 + string.byte("A")
        elseif c >= string.byte("a") and c <= string.byte("z") then
            c = (c - string.byte("a") + offset) % 26 + string.byte("a")
        end

        res = res .. string.char(c)
        offset = offset + 1
    end
    return res
end

print(rot13("Chechen"))

return rot13
