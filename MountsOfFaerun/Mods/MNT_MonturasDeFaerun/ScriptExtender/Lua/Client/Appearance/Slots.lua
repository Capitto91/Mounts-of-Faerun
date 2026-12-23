-- Mounts of Faerûn, client: slots of the visual of a mount seat (head, hair, beard… and the pieces of the mount).
MNTVisualSlots = {}

local ReadProperty = MNTCommon.ReadProperty

-- Options «no hair», «no beard», «no horns»...: they have no visual; they remove the default piece of that slot
-- (UUIDs of the game's CharacterCreationAppearanceVisual, the same list as Baldur's Emporium, Shared/Constantine.lua)
MNTVisualSlots.EMPTY_SLOTS = {
    ["06d99409-955b-474b-91ed-6fb8a69e3d3d"] = "Beard", ["8e460930-875f-4aac-b3f7-2506a677ff67"] = "Hair",
    ["927daf95-a6f4-4f72-9d59-f0bacdb4e1a1"] = "Horns", ["86cda8e4-5936-42bf-b9b8-7032e6a29ab4"] = "Horns",
    ["c84a4002-ec61-4f31-b9a3-e189ff819ebe"] = "Horns", ["6e3e9975-8219-46ba-b06a-b3f09858728f"] = "Horns",
    ["9599b33b-19d4-41b8-9935-a4635f53ea93"] = "Horns", ["8b05614b-b7bb-47c5-95cc-5c700fea443d"] = "Tail",
    ["1a9ccac6-1124-4fe0-a0be-71ae08957124"] = "Tail", ["649de804-dec5-4d18-8fdf-1e267501de75"] = "DragonbornJaw",
    ["c1560d58-ea91-4494-8229-e47414f98f33"] = "DragonbornJaw", ["e17110b7-9814-4af6-88e6-d57f85e59b8d"] = "DragonbornJaw",
    ["5bc32b4c-c0c8-4984-92fc-2da13891a3f0"] = "DragonbornJaw", ["6de34e19-e8c6-4c40-a564-325e6b2d6255"] = "DragonbornJaw",
    ["7c3cd61e-8222-41a3-b6f7-1783c71f6bcb"] = "DragonbornJaw", ["31a820d3-e84d-4abc-9980-c18037603dc4"] = "DragonbornJaw",
    ["8c8d326f-6ddf-4893-a9ce-097019c9d14d"] = "DragonbornJaw", ["19c974ca-bebb-413c-a2f0-774ad896a91d"] = "DragonbornChin",
    ["f3aa2552-6315-4c32-a5d5-c3e3ec10ceca"] = "DragonbornChin", ["0377d7e8-1601-4db3-9ce1-0aca47d71889"] = "DragonbornChin",
    ["1da225b4-234b-49af-a0e8-1c81258003bd"] = "DragonbornChin", ["3ebfbbcb-4ab2-4794-8ff5-9cad101ce2a6"] = "DragonbornChin",
    ["366777cf-8e7d-4f26-894a-63325721bb52"] = "DragonbornChin", ["60ae06cd-e6e8-416b-9688-f704b6ae02ca"] = "DragonbornChin",
    ["f7557970-80d3-4d10-9868-9fc5b1c190d6"] = "DragonbornChin",
}

--- Plain copy of the slots of a character visual.
---@param slots MNT.VisualSlot[]
---@return MNT.VisualSlot[] copy
function MNTVisualSlots.CopySlots(slots)
    local copy = {}
    for _, slot in ipairs(slots) do
        copy[#copy + 1] = { Slot = slot.Slot, Bone = slot.Bone, VisualResource = slot.VisualResource }
    end
    return copy
end

--- Puts the piece in the first slot with that name that has not been written yet (the visual's default one) or in a new one
---@param slots MNT.VisualSlot[]
---@param written table<MNT.VisualSlot, boolean>
---@param name string
---@param visual GUIDSTRING
---@param bone string?
function MNTVisualSlots.SetSlot(slots, written, name, visual, bone)
    for _, slot in ipairs(slots) do
        if slot.Slot == name and not written[slot] then
            slot.VisualResource = visual
            if bone ~= nil and bone ~= "" then slot.Bone = bone end
            written[slot] = true
            return
        end
    end
    local slot = { Slot = name, Bone = bone or "", VisualResource = visual }
    slots[#slots + 1] = slot
    written[slot] = true
end

--- Hair with its own skeleton (Shadowheart's): the seat gets this mount's copy of it (herramientas/cabells.py,
--- MNTMountData.Hair), with the bone chain of the combined skeleton; with the game's own visual the hair floated
---@param visual GUIDSTRING
---@param mountKey MNT.MountKey
---@return GUIDSTRING visual
function MNTVisualSlots.PickHair(visual, mountKey)
    local copies = MNTMountData.Hair and MNTMountData.Hair[visual]
    return copies and copies[mountKey] or visual
end

--- The slots without the ones of that name.
---@param slots MNT.VisualSlot[]
---@param name string
---@return MNT.VisualSlot[] kept
function MNTVisualSlots.RemoveSlot(slots, name)
    local kept = {}
    for _, slot in ipairs(slots) do
        if slot.Slot ~= name then kept[#kept + 1] = slot end
    end
    return kept
end

--- Names of a visual and of its objects, where the fragments of the hidden pieces are looked for.
---@param id GUIDSTRING?
---@return string description
local function DescribeVisual(id)
    local visual = id ~= nil and id ~= "" and Ext.Resource.Get(id, "Visual") or nil
    if visual == nil then return "" end
    local parts = {}
    for _, field in ipairs({ "Template", "SourceFile", "Name" }) do
        local value = ReadProperty(visual, field)
        if value ~= nil then parts[#parts + 1] = tostring(value) end
    end
    for _, object in ipairs(ReadProperty(visual, "Objects") or {}) do parts[#parts + 1] = tostring(object.ObjectID) end
    return table.concat(parts, " ")
end

--- Removes the slots of the pieces the server asks not to show.
---@param slots MNT.VisualSlot[]
---@param hiddenPieces string[]? fragments of the name of the piece's visual ("_Marfega", "_Armadura_")
---@param pieces string[] what has been done, for the log (it is added to)
---@return MNT.VisualSlot[] kept
function MNTVisualSlots.RemoveHiddenPieces(slots, hiddenPieces, pieces)
    if type(hiddenPieces) ~= "table" or #hiddenPieces == 0 then return slots end
    local kept, counts = {}, {}
    for _, slot in ipairs(slots) do
        local description, hidden = DescribeVisual(slot.VisualResource), nil
        for _, fragment in ipairs(hiddenPieces) do
            if description:find(fragment, 1, true) then hidden = fragment break end
        end
        if hidden then counts[hidden] = (counts[hidden] or 0) + 1 else kept[#kept + 1] = slot end
    end
    for _, fragment in ipairs(hiddenPieces) do
        pieces[#pieces + 1] = string.format("without %s (%d slots)", fragment, counts[fragment] or 0)
    end
    return kept
end
