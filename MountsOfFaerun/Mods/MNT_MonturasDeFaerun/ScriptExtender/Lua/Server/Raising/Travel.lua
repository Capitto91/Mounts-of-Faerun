-- Mounts of Faerûn, server: changing maps. The creature cannot travel (it belongs to the level where it was created), so
-- what it carries goes with its owner and another one just like it comes out in the new map.
MNTTravel = {}

local MOUNTS = MNTRaisingData.Mounts
local Log = MNTCommon.Logger("Raising")
local GuidOf = MNTCommon.GuidOf

-- Changing maps (see BringMount): when the level is left, what each mount carries moves to its owner, who travels with
-- the party
Ext.Osiris.RegisterListener("LevelUnloading", 1, "before", function(gameLevel)
    MNTSaddlebags.ReturnBag("leaving the level")
    for mountKey, savedMount in pairs(MNTRaising.savedMounts) do
        if savedMount.guid and savedMount.dueno and Osi.Exists(savedMount.guid) == 1 and Osi.Exists(savedMount.dueno) == 1 then
            for _, carriedItem in ipairs(MNTEquipment.ListCarriedItems(savedMount)) do
                if Osi.Exists(carriedItem[2]) == 1 then
                    Osi.ToInventory(carriedItem[2], savedMount.dueno, 1, 0, 0)
                    Log("travel: leaving the level %s: %s (%s) of %s moves to %s", tostring(gameLevel), carriedItem[1],
                        carriedItem[2], mountKey, savedMount.dueno)
                end
            end
        end
    end
end)

--- Changing maps. The mount is a character created with CreateAt and it stays in the level (map) where it was born: in
--- the new map Exists gives 0. If its saved data were dropped then, the horn would give another young one of level 1
--- and the equipment and the saddlebags would stay behind (players reported the level going back to 1). Instead, when
--- the level is left (LevelUnloading) what it carries moves to the owner, and here another one just like it (same
--- level, experience, equipment and saddlebags) comes out next to the owner: off stage if it is ridden or stored; the
--- one in the camp, stored. The old one stays in that map and is deleted if it is seen again (DeleteStaleMounts). A
--- piece that did not arrive is replaced by a new one; if the saddlebags did not arrive, the log says so (what they
--- held is recovered when going back to that map).
---@param mountKey MNT.MountKey
---@param savedMount MNT.SavedMount
---@param reason string for the log
---@return GUIDSTRING? guid
function MNTTravel.BringMount(mountKey, savedMount, reason)
    local previousGuid = savedMount.guid
    local owner = savedMount.dueno
    if owner == nil or Osi.Exists(owner) ~= 1 then owner = MNTInventory.GetPartyIds()[1] end
    local x, y, z
    if owner ~= nil then x, y, z = Osi.GetPosition(owner) end
    if x == nil then
        Log("travel: %s (%s): nobody of the party to bring it next to", mountKey, tostring(previousGuid))
        return nil
    end
    local validX, validY, validZ = Osi.FindValidPosition(x + 2, y, z, 3, owner, 1)
    if type(validX) == "number" then x, y, z = validX - 2, validY, validZ end
    local guid = GuidOf(Osi.CreateAt(MOUNTS[mountKey].looseTemplate, x + 2, y, z, 0, 0, ""))
    if guid == nil then
        Log("travel: ERROR bringing %s next to %s (the game created nothing)", mountKey, owner)
        return nil
    end
    savedMount.guid = guid
    savedMount.dueno = owner
    if savedMount.campamento then
        savedMount.campamento = nil
        savedMount.fuera = true
    end
    MNTCalling.PrepareLooseMount(guid)
    if savedMount.montado or savedMount.fuera then Osi.SetOnStage(guid, 0) end
    savedMount.equipo = savedMount.equipo or {}
    local lost = {}
    if savedMount.bolsa and not MNTSaddlebags.BagExists(savedMount) then
        lost[#lost + 1] = "saddlebags " .. savedMount.bolsa
        savedMount.bolsa = nil
    end
    MNTEquipment.CollectItems(mountKey, savedMount, reason)
    for _, piece in ipairs(MNTEquipment.PIECE_ORDER) do
        local item = savedMount.equipo[piece]
        if item and Osi.Exists(item) ~= 1 then
            lost[#lost + 1] = piece .. " " .. item
            savedMount.equipo[piece] = nil
            MNTEquipment.CreatePiece(mountKey, savedMount, piece, "travel")
        end
    end
    if savedMount.equipo.petate and not MNTSaddlebags.BagExists(savedMount) then MNTSaddlebags.CreateBag(mountKey, savedMount) end
    MNTRaising.ApplyLevel(guid, savedMount)
    MNTEquipment.ApplyAppearance(mountKey, savedMount)
    MNTRaising.Save()
    MNTRaising.BroadcastState()
    Log("travel (%s): %s goes from %s to %s next to %s, level %d, %d experience%s%s; did not arrive: {%s}", reason, mountKey,
        tostring(previousGuid), guid, owner, savedMount.nivel, savedMount.xp or 0,
        savedMount.montado and (", ridden by " .. savedMount.montado) or "", savedMount.fuera and ", stored" or "",
        table.concat(lost, ", "))
    return guid
end

-- Stale mounts in this map: a raised one (loose template) that is not the one of its saved data. BringMount leaves
-- them behind (and so did earlier versions, which dropped the data when changing maps, so the horn gave another one).
-- The saddlebags and pieces they hold go to the owner (in case they did not move when leaving) and they are deleted.
-- Done when the level starts, before bringing the missing ones.
local KEY_OF_LOOSE_TEMPLATE, MOUNT_ITEM_KINDS = {}, {}
for mountKey, mount in pairs(MOUNTS) do
    if mount.looseTemplate then KEY_OF_LOOSE_TEMPLATE[mount.looseTemplate] = mountKey end
end
for kind, template in pairs({ saddlebags = MNTRaisingData.Saddlebags, sella = MNTRaisingData.Saddle, petate = MNTRaisingData.Bedroll,
                              armadura = MNTRaisingData.Armour }) do
    MOUNT_ITEM_KINDS[template] = kind
end

--- Deletes the stale mounts of this map and gives what they hold to the owner.
function MNTTravel.DeleteStaleMounts()
    local stale = {}
    for _, entity in ipairs(Ext.Entity.GetAllEntitiesWithComponent("ServerCharacter")) do
        local guid = entity.Uuid and entity.Uuid.EntityUuid
        local template = guid and Osi.GetTemplate(guid) or nil
        local mountKey = KEY_OF_LOOSE_TEMPLATE[GuidOf(template) or ""]
        if mountKey and not (MNTRaising.savedMounts[mountKey] and MNTRaising.savedMounts[mountKey].guid == guid) then stale[#stale + 1] = { guid, mountKey } end
    end
    for _, staleMount in ipairs(stale) do
        local staleGuid, mountKey = staleMount[1], staleMount[2]
        local savedMount = MNTRaising.savedMounts[mountKey]
        local owner = savedMount and savedMount.dueno or MNTInventory.GetPartyIds()[1]
        local items = {}
        MNTInventory.FindItemIn(staleGuid, function(itemUuid)
            local kind = MOUNT_ITEM_KINDS[GuidOf(Osi.GetTemplate(itemUuid)) or ""]
            if kind then items[#items + 1] = { kind, itemUuid } end
            return false
        end, 2)
        local given = {}
        for _, item in ipairs(items) do
            if owner then Osi.ToInventory(item[2], owner, 1, 1, 0) end
            given[#given + 1] = string.format("%s %s%s", item[1], item[2], owner and "" or " ERROR (nobody to give it to)")
        end
        Osi.RequestDelete(staleGuid)
        Log("travel: stale %s (%s) in this map (the one of the saved data is %s): deleted; given to %s: {%s}", mountKey, staleGuid,
            tostring(savedMount and savedMount.guid), tostring(owner), table.concat(given, ", "))
    end
end
