-- Mounts of Faerûn, server: mounts in the camp ("Send to camp"). Only one stays there at a time, the last one sent
-- (savedMount.campamento); the previous one is stored. It leaves like the companions that are sent to camp
-- (_GLO_Shared_Origins: PROC_DisappearOutOfSight(…, "Walk", 0, event) and, when the EntityEvent comes, to the camp spot):
-- it walks away, disappears out of sight and comes out next to the chest of the active camp (DB_Camp_UserCampChest of the
-- owner; failing that, the campfire of DB_ActiveCamp/DB_Camp). Nobody mounts in the camp (the game's IN_CAMP tag): a rider
-- who arrives there (TeleportedToCamp) gets off without animation and the mount stays.
MNTCamp = {}

local Log = MNTCommon.Logger("Raising")
local GuidOf, IsInCamp, StoryFacts, StoryHas = MNTCommon.GuidOf, MNTCommon.IsInCamp, MNTCommon.StoryFacts, MNTCommon.StoryHas

local CAMP_EVENT = "MNT_AlCampamento"
MNTCamp.walkingToCamp = {}    ---@type table<GUIDSTRING, MNT.MountKey?> [guid of the mount], while it walks away
MNTCamp.campOnDismount = {}   ---@type table<GUIDSTRING, true?> [rider]: when dismounting (arrival at the camp), the mount stays there

--- Next to the chest of the active camp (the owner's) or, failing that, to the campfire; nil when neither is found
---@param owner GUIDSTRING?
---@return number? x
---@return number? y
---@return number? z
---@return string? anchor what it is next to, for the log
local function FindCampSpot(owner)
    local anchor = nil
    local userId = owner ~= nil and Osi.GetReservedUserID(owner) or nil
    for _, row in ipairs(StoryFacts("DB_Camp_UserCampChest", nil, nil)) do
        if anchor == nil or (userId ~= nil and row[1] == userId) then anchor = row[2] end
    end
    local anchorKind = "chest"
    if anchor == nil then
        anchorKind = "campfire"
        local activeCamp = StoryFacts("DB_ActiveCamp", nil)[1]
        for _, row in ipairs(activeCamp and StoryFacts("DB_Camp", activeCamp[1], nil, nil, nil) or {}) do anchor = row[2] end
    end
    if anchor == nil then return nil end
    local x, y, z = Osi.GetPosition(anchor)
    if type(x) ~= "number" then return nil end
    return x, y, z, anchorKind .. " " .. tostring(anchor)
end

--- Puts savedMount in the camp (it has just arrived, or directly); the one that was there is stored
---@param mountKey MNT.MountKey
---@param savedMount MNT.SavedMount
---@param reason string for the log
function MNTCamp.PlaceInCamp(mountKey, savedMount, reason)
    for otherKey, otherMount in pairs(MNTRaising.savedMounts) do
        if otherKey ~= mountKey and otherMount.campamento then
            otherMount.campamento = nil
            if otherMount.guid and not otherMount.montado then Osi.SetOnStage(otherMount.guid, 0) end
            otherMount.fuera = true
            Log("camp: %s (%s) is stored; %s is there now", otherKey, tostring(otherMount.guid), mountKey)
        end
    end
    savedMount.campamento = true
    savedMount.fuera = false
    local x, y, z, anchor = FindCampSpot(savedMount.dueno)
    if x then
        local validX, validY, validZ = Osi.FindValidPosition(x + 2.5, y, z, 5, savedMount.guid, 1)
        if type(validX) == "number" then x, y, z = validX, validY, validZ else x = x + 2.5 end
        Osi.TeleportToPosition(savedMount.guid, x, y, z, "", 0, 0, 0, 0, 1)
    end
    Osi.SetOnStage(savedMount.guid, 1)
    Log("camp: %s (%s) in the camp (%s): %s", mountKey, tostring(savedMount.guid), reason,
        x and string.format("next to %s, (%.1f, %.1f, %.1f)", anchor, x, y, z) or "NO SPOT (neither chest nor campfire): it stays where it is")
    MNTRaising.Save()
    MNTRaising.BroadcastState()
end

--- Menu option "Send to camp": it walks away (like a companion) and, once out of sight, comes out in the camp. When it
--- is already in the camp, it goes straight next to the chest.
---@param character GUIDSTRING
---@param mountKey MNT.MountKey
---@param savedMount MNT.SavedMount
function MNTRaising.menuOptions.camp(character, mountKey, savedMount)
    if savedMount.montado then
        Log("camp: %s is ridden by %s; it is not sent", mountKey, savedMount.montado)
        MNTRaising.ShowMessage(character, MNTText.Get("dismount_first"))
        return
    end
    savedMount.dueno = character
    if IsInCamp(character) or IsInCamp(savedMount.guid) then
        MNTCamp.PlaceInCamp(mountKey, savedMount, "sent while in the camp")
        return
    end
    -- an internal procedure of the game's story (the one that sends companions to camp), not a public Osiris call:
    -- when a game patch removes it, the mount goes directly
    if not StoryHas("PROC_DisappearOutOfSight", 4) then
        Log("camp: %s sends %s (%s) to the camp: directly, it cannot walk away", character, mountKey, savedMount.guid)
        MNTCamp.PlaceInCamp(mountKey, savedMount, "could not walk away")
        return
    end
    MNTCamp.walkingToCamp[savedMount.guid] = mountKey
    Osi.PROC_DisappearOutOfSight(savedMount.guid, "Walk", 0, CAMP_EVENT)
    Log("camp: %s sends %s (%s) to the camp: it walks away (PROC_DisappearOutOfSight)", character, mountKey,
        savedMount.guid)
end

Ext.Osiris.RegisterListener("EntityEvent", 2, "after", function(object, event)
    if event ~= CAMP_EVENT then return end
    local guid = GuidOf(object)
    local mountKey = MNTCamp.walkingToCamp[guid]
    MNTCamp.walkingToCamp[guid] = nil
    local savedMount = mountKey and MNTRaising.savedMounts[mountKey]
    if savedMount == nil or savedMount.guid ~= guid then
        Log("camp: %s has gone out of sight, but it is no longer going to the camp", tostring(object))
        return
    end
    MNTCamp.PlaceInCamp(mountKey, savedMount, "arrives walking")
end)

-- When the game cancels the walking away (combat, it cannot move…), it goes directly. An internal procedure of the
-- game's story: listening to one the story no longer has raises no error (the Script Extender itself writes "Symbol not
-- found in story" to the log).
Ext.Osiris.RegisterListener("PROC_DisappearOutOfSightToCancelled", 1, "after", function(object)
    local guid = GuidOf(object)
    local mountKey = MNTCamp.walkingToCamp[guid]
    if mountKey == nil then return end
    MNTCamp.walkingToCamp[guid] = nil
    local savedMount = MNTRaising.savedMounts[mountKey]
    if savedMount and savedMount.guid == guid then MNTCamp.PlaceInCamp(mountKey, savedMount, "the game cancelled the walking away") end
end)

-- Arrival at the camp (long rest or travel): a rider gets off without animation and the mount stays there
-- (OnDismounted); otherwise, the mount that is in the camp is put next to the chest of the active camp (it may have
-- changed)
Ext.Osiris.RegisterListener("TeleportedToCamp", 1, "after", function(character)
    local characterId = GuidOf(character)
    if characterId == nil or Osi.IsPlayer(characterId) ~= 1 then return end
    local seat = MNTSeats.SeatOf(characterId)
    if seat ~= nil then
        MNTCamp.campOnDismount[characterId] = true
        local dismounted = MNTMounting.Dismount(characterId)
        Log("camp: %s arrives riding %s: gets off without animation (%s); the mount stays in the camp", characterId,
            tostring(seat.mount), tostring(dismounted))
        return
    end
    for mountKey, savedMount in pairs(MNTRaising.savedMounts) do
        if savedMount.campamento and savedMount.guid and Osi.Exists(savedMount.guid) == 1 then
            MNTCamp.PlaceInCamp(mountKey, savedMount, "arrival of " .. characterId .. " at the camp")
        end
    end
end)
