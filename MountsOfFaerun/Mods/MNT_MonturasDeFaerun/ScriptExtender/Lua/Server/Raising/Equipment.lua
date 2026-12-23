-- Mounts of Faerûn, server: the pieces a mount wears (saddle from level 2, bedroll from level 3, armour from level 4; each
-- one over the previous ones), their look and the things it carries inside.
MNTEquipment = {}

local MOUNTS = MNTRaisingData.Mounts
local Log = MNTCommon.Logger("Raising")
local GuidOf = MNTCommon.GuidOf

-- The piece ids "sella", "petate" and "armadura" are written into saved games (keys of savedMount.equipo): they stay
MNTEquipment.PIECE_ORDER = { "sella", "petate", "armadura" }
local PIECES = {
    sella = { template = MNTRaisingData.Saddle, level = 2, textKey = "piece_sella" },
    petate = { template = MNTRaisingData.Bedroll, level = 3, textKey = "piece_petate" },
    armadura = { template = MNTRaisingData.Armour, level = 4, textKey = "piece_armadura" },
}

--- Appearance according to the pieces it wears (every raised mount: solta_aspectes.py)
---@param mountKey MNT.MountKey
---@param savedMount MNT.SavedMount
function MNTEquipment.ApplyAppearance(mountKey, savedMount)
    local appearances = MOUNTS[mountKey].appearances
    if appearances == nil or savedMount.guid == nil then return end
    local savedEquipment = savedMount.equipo or {}
    local code = savedEquipment.sella and (savedEquipment.petate and (savedEquipment.armadura and "SPA" or "SP") or "S") or nil
    local wanted = code and appearances[code] or nil
    for _, status in pairs(appearances) do
        if status ~= wanted and Osi.HasActiveStatus(savedMount.guid, status) == 1 then Osi.RemoveStatus(savedMount.guid, status) end
    end
    if wanted and Osi.HasActiveStatus(savedMount.guid, wanted) ~= 1 then
        Osi.ApplyStatus(savedMount.guid, wanted, -1, 1, savedMount.guid)
        Log("%s (%s): appearance %s (%s): requested", savedMount.guid, mountKey, code, wanted)
    end
end

--- appearance status → key of its mount
---@type table<string, MNT.MountKey>
local MOUNT_OF_APPEARANCE = {}
for mountKey, mount in pairs(MOUNTS) do
    for _, status in pairs(mount.appearances or {}) do MOUNT_OF_APPEARANCE[status] = mountKey end
end

-- The look is a transformation: applied to a mount that is off stage (ridden or stored, e.g. one brought from another
-- map), it showed the creature again, without the menu, and calling another mount did not send it away (test 289).
-- When the look arrives on a mount that has to be off stage, it is taken off stage again.
Ext.Osiris.RegisterListener("StatusApplied", 4, "after", function(object, status, _, _)
    local mountKey = MOUNT_OF_APPEARANCE[status]
    if mountKey == nil then return end
    local savedMount = MNTRaising.savedMounts and MNTRaising.savedMounts[mountKey]
    local guid = GuidOf(object)
    if savedMount == nil or savedMount.guid ~= guid then return end
    if not (savedMount.montado or savedMount.fuera) then return end
    local onStageBefore = Osi.IsOnStage(guid)
    Osi.SetOnStage(guid, 0)
    Log("%s (%s): look %s arrived while %s: on stage %s, now %s", guid, mountKey, status,
        savedMount.montado and ("ridden by " .. savedMount.montado) or "stored", tostring(onStageBefore),
        tostring(Osi.IsOnStage(guid)))
end)

-- What a mount carries inside: the bag of the saddlebags and the pieces it wears ({ label, item })
---@param savedMount MNT.SavedMount
---@return { [1]: string, [2]: GUIDSTRING }[] carried
function MNTEquipment.ListCarriedItems(savedMount)
    local carried = {}
    if savedMount.bolsa then carried[#carried + 1] = { "saddlebags", savedMount.bolsa } end
    for _, piece in ipairs(MNTEquipment.PIECE_ORDER) do
        if savedMount.equipo and savedMount.equipo[piece] then carried[#carried + 1] = { piece, savedMount.equipo[piece] } end
    end
    return carried
end

--- Creates a new piece of equipment and puts it on the mount.
---@param mountKey MNT.MountKey
---@param savedMount MNT.SavedMount
---@param piece MNT.Piece
---@param reason string? for the log
function MNTEquipment.CreatePiece(mountKey, savedMount, piece, reason)
    reason = reason or "all maxed"
    local x, y, z = Osi.GetPosition(savedMount.guid)
    local item = x ~= nil and GuidOf(Osi.CreateAt(PIECES[piece].template, x, y, z, 0, 0, "")) or nil
    if item == nil then
        Log("%s: %s is not created for %s (mount at %s)", reason, piece, mountKey, tostring(x))
        return
    end
    Osi.ToInventory(item, savedMount.guid, 1, 0, 0)
    Log("%s: new %s (%s) for %s", reason, piece, item, mountKey)
    savedMount.equipo[piece] = item
    if piece == "petate" then MNTSaddlebags.CreateBag(mountKey, savedMount) end
end

--- What the mount carries but is not in its inventory (it is in the owner's after changing maps, or the bag was open
--- when loading) goes back to it
---@param mountKey MNT.MountKey
---@param savedMount MNT.SavedMount
---@param reason string for the log
function MNTEquipment.CollectItems(mountKey, savedMount, reason)
    for _, carriedItem in ipairs(MNTEquipment.ListCarriedItems(savedMount)) do
        local holder = Osi.Exists(carriedItem[2]) == 1 and Osi.GetInventoryOwner(carriedItem[2]) or nil
        if Osi.Exists(carriedItem[2]) == 1 and GuidOf(holder) ~= savedMount.guid then
            Osi.ToInventory(carriedItem[2], savedMount.guid, 1, 0, 0)
            Log("travel: %s (%s) of %s goes back to the mount from %s (%s)", carriedItem[1], carriedItem[2], mountKey, tostring(holder), reason)
        end
    end
end

--- Menu option "Equip": puts on the piece, or takes it off when it is already worn.
---@param character GUIDSTRING
---@param mountKey MNT.MountKey
---@param savedMount MNT.SavedMount
---@param message MNT.MenuMessage
function MNTRaising.menuOptions.equip(character, mountKey, savedMount, message)
    local pieceInfo = PIECES[message.piece]
    if pieceInfo == nil then return end
    if MOUNTS[mountKey].adult then
        MNTRaising.ShowMessage(character, MNTText.Get("dragon_no_equipment"))
        return
    end
    savedMount.equipo = savedMount.equipo or {}
    local fitted = savedMount.equipo[message.piece]
    local position = 0
    for i, piece in ipairs(MNTEquipment.PIECE_ORDER) do if piece == message.piece then position = i end end
    if fitted then
        for i = #MNTEquipment.PIECE_ORDER, position + 1, -1 do
            if savedMount.equipo[MNTEquipment.PIECE_ORDER[i]] then
                MNTRaising.ShowMessage(character, MNTText.Get("remove_first", MNTText.Get(PIECES[MNTEquipment.PIECE_ORDER[i]].textKey)))
                return
            end
        end
        Osi.ToInventory(fitted, character, 1, 1, 0)
        Log("%s takes %s (%s) off %s", character, message.piece, fitted, mountKey)
        savedMount.equipo[message.piece] = nil
        if message.piece == "petate" then MNTSaddlebags.ReturnBag("removing the bedroll") end
    else
        for i = 1, position - 1 do
            if not savedMount.equipo[MNTEquipment.PIECE_ORDER[i]] then
                MNTRaising.ShowMessage(character, MNTText.Get("put_first", MNTText.Get(PIECES[MNTEquipment.PIECE_ORDER[i]].textKey)))
                return
            end
        end
        if savedMount.nivel < pieceInfo.level then
            MNTRaising.ShowMessage(character, MNTText.Get("level_required", MNTText.Get(pieceInfo.textKey), pieceInfo.level))
            return
        end
        local item = MNTInventory.FindItemInParty(pieceInfo.template)
        if item == nil then
            MNTRaising.ShowMessage(character, MNTText.Get("not_carried", MNTText.Get(pieceInfo.textKey)))
            return
        end
        Osi.ToInventory(item, savedMount.guid, 1, 0, 0)
        Log("%s puts %s (%s) on %s", character, message.piece, item, mountKey)
        savedMount.equipo[message.piece] = item
        if message.piece == "petate" then MNTSaddlebags.CreateBag(mountKey, savedMount) end
    end
    MNTEquipment.ApplyAppearance(mountKey, savedMount)
    MNTRaising.Save()
    MNTRaising.BroadcastState()
end
