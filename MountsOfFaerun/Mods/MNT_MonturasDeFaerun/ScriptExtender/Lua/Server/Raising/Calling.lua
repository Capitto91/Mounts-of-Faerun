-- Mounts of Faerûn, server: creating the creature and calling it. A single active mount for each character: the other ones
-- that character has out are stored, off stage.
MNTCalling = {}

local MOUNTS = MNTRaisingData.Mounts
local XP_THRESHOLDS = MNTRaisingData.XpThresholds
local Log = MNTCommon.Logger("Raising")
local GuidOf, StoryHas = MNTCommon.GuidOf, MNTCommon.StoryHas

MNTCalling.storeOnDismount = {}   ---@type table<GUIDSTRING, true?> [rider]: when dismounting, the mount does not come out (another one is being called)

--- Stores the other mounts a character has out: only one is active at a time.
---@param character GUIDSTRING
---@param exceptKey MNT.MountKey?
function MNTCalling.StoreOthers(character, exceptKey)
    for mountKey, savedMount in pairs(MNTRaising.savedMounts) do
        if mountKey ~= exceptKey and savedMount.dueno == character and savedMount.guid and not savedMount.fuera and not savedMount.campamento then
            if savedMount.montado == character then
                -- the character is riding another one: gets off, and that one does not come out
                MNTCalling.storeOnDismount[character] = true
                MNTMounting.Dismount(character)
                Log("%s calls %s: gets off %s, which stays stored", character, tostring(exceptKey), mountKey)
            elseif savedMount.montado == nil then
                Osi.SetOnStage(savedMount.guid, 0)
                Log("%s calls %s: %s (%s) is stored (a single active mount)", character, tostring(exceptKey), mountKey, savedMount.guid)
            end
            savedMount.fuera = true
        end
    end
end

--- Loose mount: it does not fight and nobody can hurt it; it "has a dialogue" so that the left click arrives as
--- DialogStartRequested
---@param guid GUIDSTRING
function MNTCalling.PrepareLooseMount(guid)
    Osi.SetCanJoinCombat(guid, 0)
    Osi.SetCanFight(guid, 0)
    Osi.SetHasDialog(guid, 1)
    -- an internal procedure of the game's story, not a public Osiris call: a game patch can remove it
    if StoryHas("PROC_SetInvulnerable", 2) then Osi.PROC_SetInvulnerable(guid, 1) end
end

--- Creates the young mount (level 1; dragons, and callers that pass startLevel, at that level) next to the character.
--- If it already existed it starts from scratch (what it carried goes to the character). It has to be born at its
--- final level, not at level 1 and raised later in the same call: the ApplyStatus of level 1 arrives later, ApplyLevel
--- does not see it yet and does not remove it, and the mount would keep ScaleMultiplier(0.5) (half its height)
---@param character GUIDSTRING
---@param mountKey MNT.MountKey
---@param reason string for the log
---@param startLevel integer?
---@return GUIDSTRING? guid nil when it could not be created
function MNTCalling.CreateMount(character, mountKey, reason, startLevel)
    local x, y, z = Osi.GetPosition(character)
    if x == nil then   -- before touching the previous one: nothing is lost if the new one cannot be placed
        Log("ERROR creating %s next to %s: the game does not know where the character is", mountKey, tostring(character))
        return nil
    end
    local previous = MNTRaising.savedMounts[mountKey]
    if previous then
        for piece, item in pairs(previous.equipo or {}) do
            Osi.ToInventory(item, character, 1, 1, 0)
            Log("the previous %s gives back %s (%s)", mountKey, piece, item)
        end
        if previous.montado then
            MNTCalling.storeOnDismount[previous.montado] = true
            MNTMounting.Dismount(previous.montado)
        end
        if previous.guid then Osi.RequestDelete(previous.guid) end
        Log("the previous %s (%s) goes away", mountKey, tostring(previous.guid))
    end
    MNTCalling.StoreOthers(character, mountKey)
    local validX, validY, validZ = Osi.FindValidPosition(x + 2, y, z, 3, character, 1)
    if type(validX) == "number" then x, y, z = validX - 2, validY, validZ end
    local guid = GuidOf(Osi.CreateAt(MOUNTS[mountKey].looseTemplate, x + 2, y, z, 0, 1, ""))
    if guid == nil then
        Log("ERROR creating %s next to %s (the game created nothing)", mountKey, character)
        return nil
    end
    MNTCalling.PrepareLooseMount(guid)
    -- dragons: adults (top level)
    local level = MOUNTS[mountKey].adult and #XP_THRESHOLDS or startLevel or 1
    MNTRaising.savedMounts[mountKey] = { guid = guid, nivel = level, xp = XP_THRESHOLDS[level], dueno = character, acariciado = false, equipo = {} }
    MNTRaising.ApplyLevel(guid, MNTRaising.savedMounts[mountKey])
    MNTRaising.Save()
    MNTRaising.BroadcastState()
    Log("%s receives %s, %s (%s): %s at (%.1f, %.1f, %.1f), level %d", character, mountKey, level > 1 and "adult" or "young",
        reason, guid, x + 2, y, z, level)
    return guid
end

-- It comes on foot (no need to teleport it): the character has it, it is out (not stored), nobody rides it and it is
-- closer than WALK_RANGE m. Otherwise it appears next to the character
local WALK_RANGE = 30
--- Whether a mount is near enough to walk to the character.
---@param character GUIDSTRING
---@param mountKey MNT.MountKey
---@return boolean onFoot
---@return number? distance
function MNTCalling.CanComeOnFoot(character, mountKey)
    local savedMount = MNTRaising.savedMounts[mountKey]
    if savedMount == nil or savedMount.guid == nil or savedMount.fuera or savedMount.montado or Osi.Exists(savedMount.guid) ~= 1 then
        return false, nil
    end
    local distance = Osi.GetDistanceTo(character, savedMount.guid)
    return type(distance) == "number" and distance < WALK_RANGE, distance
end

--- Calling: stores the other ones, brings it out if it was stored, and it comes (running when it is near; otherwise it
--- appears next to the character)
---@param character GUIDSTRING
---@param mountKey MNT.MountKey
---@param reason string for the log
---@return boolean exists false when there is no such raised mount
function MNTCalling.CallMount(character, mountKey, reason)
    local savedMount = MNTRaising.savedMounts[mountKey]
    if savedMount == nil or savedMount.guid == nil then return false end
    if savedMount.montado then
        local rider = savedMount.montado
        if MNTSeats.SeatOf(rider) ~= nil or MNTConversations.FindDismounting(rider) or Osi.SpeakerGetDialog(rider, 1) ~= nil then
            Log("%s calls %s (%s): it is already ridden by %s", character, mountKey, reason, rider)
            return true
        end
        -- marked as ridden, but the rider is on foot and in no dialog (a dialog whose end never arrived: a player lost
        -- the mount digging up a mound while riding): it is freed and comes as if it had been stored
        MNTConversations.Forget(rider)
        MNTRiderAbilities.RemoveAbilities(rider)
        savedMount.montado = nil
        savedMount.fuera = true
        Log("%s calls %s (%s): ERROR, it was still marked as ridden by %s, who is on foot and in no dialog; it is freed",
            character, mountKey, reason, rider)
    end
    local onFoot, distance = MNTCalling.CanComeOnFoot(character, mountKey)
    MNTCalling.StoreOthers(character, mountKey)
    savedMount.dueno = character
    local wasStored = savedMount.fuera
    if savedMount.campamento then Log("camp: %s leaves the camp (called)", mountKey) end
    savedMount.campamento = nil
    MNTCamp.walkingToCamp[savedMount.guid] = nil
    savedMount.fuera = false
    Osi.SetOnStage(savedMount.guid, 1)
    if onFoot then
        Osi.CharacterMoveTo(savedMount.guid, character, "Run", "")
        Log("%s calls %s (%s): it comes running (%.1f m)", character, mountKey, reason, distance)
    else
        local x, y, z = Osi.GetPosition(character)
        if x ~= nil then Osi.TeleportToPosition(savedMount.guid, x + 2, y, z, "", 0, 0, 0, 0, 1) end
        Log("%s calls %s (%s): %s (it was %s, %s m away)", character, mountKey, reason,
            x ~= nil and "it appears next to the character" or "ERROR, the game does not know where the character is; it stays where it was",
            wasStored and "stored" or "out", tostring(distance))
    end
    MNTRaising.Save()
    MNTRaising.BroadcastState()
    return true
end
