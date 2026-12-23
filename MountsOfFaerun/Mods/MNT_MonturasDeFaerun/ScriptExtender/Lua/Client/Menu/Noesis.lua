-- Mounts of Faerûn, client: reading the interface (Noesis) to find elements in it.
MNTNoesis = {}

local ReadProperty = MNTCommon.ReadProperty

--- A value as text, cut when it is long.
---@param value any
---@param maxLength integer?
---@return string text
function MNTNoesis.Shorten(value, maxLength)
    local text = tostring(value)
    maxLength = maxLength or 70
    if #text > maxLength then text = text:sub(1, maxLength) .. "…" end
    return text
end

--- Type of a Noesis object, for the log and to tell what it is.
---@param object any
---@return string typeName
function MNTNoesis.GetTypeName(object)
    if object == nil then return "nil" end
    return tostring(ReadProperty(object, "Type"))
end

--- Children of a Noesis element (40 at most).
---@param element any
---@return any[] children
local function GetChildren(element)
    local children = {}
    for _, accessor in ipairs({ { "VisualChildrenCount", "VisualChild" }, { "ChildrenCount", "Child" } }) do
        local count = ReadProperty(element, accessor[1])
        if type(count) == "number" and count > 0 then
            for i = 1, math.min(count, 40) do
                -- guarded: a method of a Noesis object; the element may expire while the tree is being walked
                local ok, child = pcall(function() return element[accessor[2]](element, i) end)
                if ok and child ~= nil then table.insert(children, child) end
            end
            return children
        end
    end
    return children
end

--- Finds an element by name starting from another one (breadth first, with a depth limit)
---@param start any
---@param name string
---@param maxDepth integer? 12 when it is not given
---@return any element nil when it is not found
function MNTNoesis.FindByName(start, name, maxDepth)
    local queue, i = { { start, 0 } }, 1
    while i <= #queue and i < 6000 do
        local element, depth = queue[i][1], queue[i][2]
        i = i + 1
        if tostring(ReadProperty(element, "Name")) == name then return element end
        if depth < (maxDepth or 12) then
            for _, child in ipairs(GetChildren(element)) do table.insert(queue, { child, depth + 1 }) end
        end
    end
    return nil
end
