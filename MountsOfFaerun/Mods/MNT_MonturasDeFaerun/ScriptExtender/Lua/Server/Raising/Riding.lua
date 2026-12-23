-- Mounts of Faerûn, server: a raised mount while it is ridden: what happens on mounting, on dismounting and in combat.
MNTRiding = {}

local MOUNTS = MNTRaisingData.Mounts
local Log = MNTCommon.Logger("Raising")
local GuidOf, IsInCamp = MNTCommon.GuidOf, MNTCommon.IsInCamp

-- Armour (worn, or a mount that is not a raised one): 15 temporary hit points when entering combat while riding, until
-- the combat is left
Ext.Osiris.RegisterListener("EnteredCombat", 2, "after", function(character, _)
    local characterId = GuidOf(character)
    if MNTSaddlebags.open and Osi.IsPartyMember(characterId, 1) == 1 then MNTSaddlebags.ReturnBag("entering combat") end
    local seat = MNTSeats.SeatOf(characterId)
    if seat == nil then return end
    local hasArmour, raisedLabel = false, "not a raised mount"
    local isRaised = false
    for mountKey, savedMount in pairs(MNTRaising.savedMounts) do
        if savedMount.montado == characterId then
            isRaised = true
            raisedLabel = mountKey
            hasArmour = savedMount.nivel >= 4 and savedMount.equipo and savedMount.equipo.armadura ~= nil
        end
    end
    if not isRaised then hasArmour = true end
    if hasArmour then
        Osi.ApplyStatus(characterId, MNTRaisingData.ArmourStatus, -1, 1, characterId)
        Log("%s enters combat riding %s (%s) with armour: 15 temporary hit points", characterId, seat.mount, raisedLabel)
    end
end)

Ext.Osiris.RegisterListener("LeftCombat", 2, "after", function(character, _)
    if Osi.HasActiveStatus(character, MNTRaisingData.ArmourStatus) == 1 then
        Osi.RemoveStatus(character, MNTRaisingData.ArmourStatus)
        Log("%s leaves combat: the temporary hit points of the armour are removed", character)
    end
end)

--- Events from Mount/Mounting.lua: when mounting, the abilities (by level, or all of them); when dismounting, they are removed
--- and the mount comes out next to the character
---@param character GUIDSTRING
---@param mountedKey MNT.MountKey
---@param _ MNT.BodyKey
function MNTRiding.OnMounted(character, mountedKey, _)
    local characterId = GuidOf(character)
    local raisedKey, savedMount = nil, nil
    for candidateKey, candidate in pairs(MNTRaising.savedMounts) do
        if candidate.montado == characterId then raisedKey, savedMount = candidateKey, candidate end
    end
    if savedMount and raisedKey ~= mountedKey then
        -- the character mounts something else (button, API): the raised mount stops being ridden and stays stored
        savedMount.montado = nil
        savedMount.fuera = true
        savedMount = nil
    end
    if savedMount == nil then
        MNTCalling.StoreOthers(characterId, mountedKey)
        MNTRaising.Save()
        MNTRaising.BroadcastState()
    end
    if MOUNTS[mountedKey] then MNTRiderAbilities.GrantAbilities(characterId, mountedKey, savedMount) end
end

--- Takes the abilities away and brings the loose mount out (or leaves it stored, or in the camp).
---@param character GUIDSTRING
---@param mountedKey MNT.MountKey
---@param _ MNT.BodyKey
function MNTRiding.OnDismounted(character, mountedKey, _)
    local characterId = GuidOf(character)
    MNTRiderAbilities.RemoveAbilities(characterId)
    local store = MNTCalling.storeOnDismount[characterId]
    MNTCalling.storeOnDismount[characterId] = nil
    for mountKey, savedMount in pairs(MNTRaising.savedMounts) do
        if savedMount.montado == characterId then
            savedMount.montado = nil
            local entry = MNTRiderAbilities.FindResourceEntry(characterId)
            if entry then
                savedMount.recurso = entry.Amount
                Log("mount action of %s when dismounting: %s of %s (saved)", characterId, tostring(entry.Amount), tostring(entry.MaxAmount))
            end
            if store then
                savedMount.fuera = true
                Log("%s dismounts from %s: %s stays stored", characterId, tostring(mountedKey), savedMount.guid)
            else
                -- with a climbing-off animation: where the ridden mount was and facing the same way (Server/Mount/MountDismount.lua)
                local destination = MNTMountDismount.LooseMountDestination(characterId)
                if destination then
                    Osi.SetOnStage(savedMount.guid, 1)
                    MNTMountDismount.PlaceAt(savedMount.guid, destination)
                else
                    local x, y, z = Osi.GetPosition(characterId)
                    if x ~= nil then Osi.TeleportToPosition(savedMount.guid, x + 1.5, y, z, "", 0, 0, 0, 0, 1) end
                    Osi.SetOnStage(savedMount.guid, 1)
                end
                savedMount.fuera = false
                Log("%s dismounts from %s: %s comes out again %s", characterId, tostring(mountedKey), savedMount.guid,
                    destination and "where the ridden mount was" or "next to the character")
                -- in the camp (arrived riding, or a dialogue ended there): it stays in the camp
                if MNTCamp.campOnDismount[characterId] or IsInCamp(characterId) then
                    MNTCamp.PlaceInCamp(mountKey, savedMount, "dismount of " .. characterId .. " in the camp")
                end
            end
            MNTCamp.campOnDismount[characterId] = nil
            MNTRaising.Save()
            MNTRaising.BroadcastState()
        end
    end
end
