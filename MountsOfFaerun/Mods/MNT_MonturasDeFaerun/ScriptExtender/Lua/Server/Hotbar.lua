-- Mounts of Faerûn: puts the "Mounts" container on the character's action bar, in the first free slots of the first
-- bar, so that the player does not have to drag it. HotbarContainer component of the Script Extender (Containers →
-- "DefaultBarContainer" → bars with Elements {Slot, SpellId}); the SpellId is copied from the spellbook (SpellBook).
-- Called by the abilities of the mounts, by Flight.lua and by the cheats mod (AddToHotbar).
MNTHotbar = {}

local DEFAULT_CONTAINER = "DefaultBarContainer"

local Log = MNTCommon.Logger("Hotbar")

--- SpellId of the spell in the character's spellbook (nil when it is not there yet).
---@param entity EntityHandle
---@param spell string
---@return SpellId? id
local function FindSpellId(entity, spell)
    local spellBook = entity.SpellBook
    if spellBook == nil then return nil end
    for _, entry in pairs(spellBook.Spells) do
        if entry.Id.Prototype == spell then
            return entry.Id
        end
    end
    return nil
end

--- Bars of the character's default hotbar.
---@param entity EntityHandle?
---@return HotbarBar[]? bars
---@return string? reason why there are none
local function GetBars(entity)
    if entity == nil then
        return nil, "the character has no entity"
    end
    local hotbar = entity.HotbarContainer
    if hotbar == nil then
        return nil, "the character has no HotbarContainer"
    end
    local bars = hotbar.Containers[DEFAULT_CONTAINER]
    if bars == nil then
        return nil, "there is no " .. DEFAULT_CONTAINER
    end
    return bars
end

--- Puts the spells in the first free slots of the first bar, except the ones that are already on some bar.
---@param character GUIDSTRING?
---@param spells string[]
function MNTHotbar.Add(character, spells)
    local entity = character ~= nil and Ext.Entity.Get(character) or nil
    local bars, reason = GetBars(entity)
    local firstBar = bars and bars[1]
    if firstBar == nil then
        Log("cannot be done (%s)", reason or "the first bar is missing")
        return
    end
    ---@cast entity EntityHandle it has bars, so it exists
    local alreadyThere, usedSlots = {}, {}
    for _, bar in pairs(bars) do
        for _, element in pairs(bar.Elements) do
            if element.SpellId ~= nil and element.SpellId.Prototype ~= "" then
                alreadyThere[element.SpellId.Prototype] = true
            end
        end
    end
    for _, element in pairs(firstBar.Elements) do
        usedSlots[element.Slot] = true
    end
    local added, missing = {}, {}
    local slot = 0
    for _, spell in ipairs(spells) do
        if not alreadyThere[spell] then
            local id = FindSpellId(entity, spell)
            if id == nil then
                table.insert(missing, spell)
            else
                while usedSlots[slot] do
                    slot = slot + 1
                end
                firstBar.Elements[#firstBar.Elements + 1] = {
                    Slot = slot, IsNew = false, Passive = "",
                    SpellId = { Prototype = id.Prototype, OriginatorPrototype = id.OriginatorPrototype,
                                ProgressionSource = id.ProgressionSource, Source = id.Source, SourceType = id.SourceType },
                } --[[@as any]]
                usedSlots[slot] = true
                table.insert(added, spell .. "→" .. slot)
            end
        end
    end
    if #added > 0 then
        entity:Replicate("HotbarContainer")
    end
    Log("added {%s}; not in the spellbook {%s}", table.concat(added, ", "), table.concat(missing, ", "))
end

--- Flight (Server/Flight.lua): oldSpell on the hotbar is replaced by newSpell in the same slot; if it is not there, newSpell goes
--- to the first free slot
---@param character GUIDSTRING?
---@param oldSpell string
---@param newSpell string
function MNTHotbar.Replace(character, oldSpell, newSpell)
    local entity = character ~= nil and Ext.Entity.Get(character) or nil
    local bars, reason = GetBars(entity)
    if bars == nil then
        Log("replace %s → %s: cannot be done (%s)", oldSpell, newSpell, reason)
        return
    end
    ---@cast entity EntityHandle it has bars, so it exists
    local id = FindSpellId(entity, newSpell)
    if id == nil then
        Log("replace %s → %s: %s is not in the spellbook yet", oldSpell, newSpell, newSpell)
        return
    end
    for barIndex, bar in pairs(bars) do
        for _, element in pairs(bar.Elements) do
            if element.SpellId ~= nil and element.SpellId.Prototype == oldSpell then
                element.SpellId = { Prototype = id.Prototype, OriginatorPrototype = id.OriginatorPrototype,
                                    ProgressionSource = id.ProgressionSource, Source = id.Source, SourceType = id.SourceType }
                entity:Replicate("HotbarContainer")
                Log("replace: %s → %s on bar %s, slot %s", oldSpell, newSpell, tostring(barIndex), tostring(element.Slot))
                return
            end
        end
    end
    Log("replace: %s is not on the hotbar; %s goes to the first free slot", oldSpell, newSpell)
    MNTHotbar.Add(character, { newSpell })
end
