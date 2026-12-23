-- Mounts of Faerûn, server: what riding gives to the character. Abilities by level (one status for each hotbar slot,
-- MNTRaisingData.Mounts[key].abilities), "Mount step" and "Mount action" (MNT_CRIA_PASO_n). Mounting without raising (the
-- API for other mods): every ability, as level 4 with the armour.
MNTRiderAbilities = {}

local MOUNTS = MNTRaisingData.Mounts
local Log = MNTCommon.Logger("Raising")

--- "Mount action" of a character (its entry in ActionResources, or nil)
---@param character GUIDSTRING?
---@return ActionResourceEntry? entry
function MNTRiderAbilities.FindResourceEntry(character)
    local entity = character ~= nil and Ext.Entity.Get(character) or nil
    local resources = entity and entity.ActionResources
    for resourceUuid, entries in pairs(resources and resources.Resources or {}) do
        local definition = Ext.StaticData.Get(resourceUuid, "ActionResource") --[[@as ResourceActionResource?]]
        if definition and definition.Name == MNTRaisingData.Resource then return entries[1] end
    end
    return nil
end

--- Mount action left, for the log.
---@param character GUIDSTRING?
---@return string description
local function DescribeResource(character)
    local entry = MNTRiderAbilities.FindResourceEntry(character)
    return entry and string.format("%s/%s", tostring(entry.Amount), tostring(entry.MaxAmount)) or "-"
end

--- When mounting again, the rider gets back what was left (savedMount.recurso), so that dismounting and mounting does
--- not refill it
---@param rider GUIDSTRING
---@param savedMount MNT.SavedMount?
local function RestoreResource(rider, savedMount)
    if savedMount == nil or savedMount.recurso == nil then return end
    local savedAmount = savedMount.recurso
    --- Lowers the mount action to the saved amount, when the rider has more.
    ---@param when string for the log
    local function LowerAmount(when)
        local entry = MNTRiderAbilities.FindResourceEntry(rider)
        if entry == nil then
            Log("mount action of %s (%s): not found, cannot restore %s", rider, when, tostring(savedAmount))
            return
        end
        if entry.Amount > savedAmount then
            local before = entry.Amount
            entry.Amount = math.min(savedAmount, entry.MaxAmount)
            Ext.Entity.Get(rider):Replicate("ActionResources")   -- the entity exists: its resource entry was just read
            Log("mount action of %s (%s): %s → %s of %s", rider, when, tostring(before), tostring(entry.Amount), tostring(entry.MaxAmount))
        else
            Log("mount action of %s (%s): %s of %s (fine)", rider, when, tostring(entry.Amount), tostring(entry.MaxAmount))
        end
    end
    Ext.Timer.WaitFor(800, function() LowerAmount("when mounting") end)
end

--- Every status that gives abilities to a rider, to know which ones to remove.
---@return string[] statuses
local function CollectRiderStatuses()
    local statuses = {}
    for _, mount in pairs(MOUNTS) do
        for _, ability in ipairs(mount.abilities) do statuses[#statuses + 1] = ability.status end
    end
    for _, stage in ipairs(MNTRaisingData.Stages) do statuses[#statuses + 1] = stage.status end
    return statuses
end
local RIDER_STATUSES = CollectRiderStatuses()

--- Takes away from a character everything riding gave it.
---@param rider GUIDSTRING
function MNTRiderAbilities.RemoveAbilities(rider)
    local removed = {}
    for _, status in ipairs(RIDER_STATUSES) do
        if Osi.HasActiveStatus(rider, status) == 1 then
            Osi.RemoveStatus(rider, status)
            removed[#removed + 1] = status
        end
    end
    if Osi.HasActiveStatus(rider, MNTRaisingData.ArmourStatus) == 1 then Osi.RemoveStatus(rider, MNTRaisingData.ArmourStatus) end
    if #removed > 0 then Log("%s: mount abilities removed (%s)", rider, table.concat(removed, ", ")) end
end

--- Rider abilities: by the level of the raised mount (savedMount) or, when it is not a raised one (nil), all of them
--- (as level 4 with the armour)
---@param rider GUIDSTRING
---@param mountKey MNT.MountKey
---@param savedMount MNT.SavedMount?
function MNTRiderAbilities.GrantAbilities(rider, mountKey, savedMount)
    local level = savedMount and savedMount.nivel or 4
    local hasArmour = savedMount == nil or (savedMount.equipo and savedMount.equipo.armadura)
    local newSpells, newStatuses = {}, {}
    for _, ability in ipairs(MOUNTS[mountKey].abilities) do
        if level >= ability.level and (not ability.needsArmour or hasArmour) then
            if Osi.HasActiveStatus(rider, ability.status) ~= 1 then
                Osi.ApplyStatus(rider, ability.status, -1, 1, rider)
                newStatuses[#newStatuses + 1] = ability.status
                for _, spell in ipairs(ability.spells) do newSpells[#newSpells + 1] = spell end
                if ability.flies then newSpells[#newSpells + 1] = ability.flySpell or MNTRaisingData.Flight.FlySpell end
            end
        elseif Osi.HasActiveStatus(rider, ability.status) == 1 then
            Osi.RemoveStatus(rider, ability.status)
        end
    end
    for _, stage in ipairs(MNTRaisingData.Stages) do
        if level >= stage.level and level <= stage.upTo then
            if Osi.HasActiveStatus(rider, stage.status) ~= 1 then
                Osi.ApplyStatus(rider, stage.status, -1, 1, rider)
                newStatuses[#newStatuses + 1] = stage.status
            end
        elseif Osi.HasActiveStatus(rider, stage.status) == 1 then
            Osi.RemoveStatus(rider, stage.status)
        end
    end
    Log("%s on %s: abilities of level %d%s%s%s", rider, mountKey, level, savedMount and "" or " (not a raised mount: all)",
        #newSpells > 0 and (": new " .. table.concat(newSpells, ", ")) or "",
        #newStatuses > 0 and ("; statuses " .. table.concat(newStatuses, ", ")) or "")
    if #newSpells > 0 then
        Ext.Timer.WaitFor(1500, function() MNTHotbar.Add(rider, newSpells) end)
    end
    if #newStatuses > 0 then RestoreResource(rider, savedMount) end
end

-- Log of the mount abilities: who casts, which one and how much Mount action is left
local SPELL_MOUNT = {}
for mountKey, mount in pairs(MOUNTS) do
    for _, ability in ipairs(mount.abilities) do
        for _, spell in ipairs(ability.spells) do SPELL_MOUNT[spell] = mountKey end
    end
end
Ext.Osiris.RegisterListener("CastedSpell", 5, "after", function(caster, spell, spellType, _, _)
    if SPELL_MOUNT[spell] then
        Log("ability: %s casts %s (%s, of %s); mount action %s", tostring(caster), spell, tostring(spellType),
            SPELL_MOUNT[spell], DescribeResource(caster))
    end
end)
