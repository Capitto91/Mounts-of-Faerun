-- Mounts of Faerûn - Cheats (MNTT_MonturasTrucos), optional mod of Mounts of Faerûn (the buttons live in a separate mod
-- so that the main one has no cheats). Gives the whole party the "Mounts: cheats" container with "Maximum level", "All
-- horns", "Food for mounts" and "Mount equipment" (the horns button was "All mounts maxed" before and keeps its
-- identifiers): the spell applies a request status (stats; without Lua a function of the main mod cannot be called)
-- and here Mods.MNT_MonturasDeFaerun.GiveHorns is called. Everything goes to the log, "[Mounts: cheats]".
local CONTAINER_SPELL = "MNTT_Trucos"
local ALL_HORNS_REQUEST_STATUS = "MNTT_PEDIR_TODAS_MAXIMO"
local MAIN_MOD_MISSING_TEXT = "h18bdc465g81f1g504cg9530g52a40c920559"   -- "Mounts of Faerûn is missing."

--- Writes to the log of the Script Extender.
---@param format string pattern of string.format
---@param ... any
local function Log(format, ...)
    Ext.Utils.Print("[Mounts: cheats] " .. string.format(format, ...))
end

--- Public API of Mounts of Faerûn.
---@return table? mainMod nil when the mod is missing
local function GetMainMod()
    return Mods and Mods.MNT_MonturasDeFaerun
end

--- GUID without the name in front.
---@param guid GUIDSTRING
---@return GUIDSTRING id
local function GuidOf(guid)
    return string.sub(guid, -36)
end

--- Gives a character the container of the mod and puts it on the hotbar.
---@param guid GUIDSTRING
local function GiveContainer(guid)
    if Osi.IsSummon(guid) == 1 or Osi.HasSpell(guid, CONTAINER_SPELL) == 1 then return end
    Osi.AddSpell(guid, CONTAINER_SPELL, 0, 1)
    Log("container given to %s", guid)
    Ext.Timer.WaitFor(3500, function()
        local mainMod = GetMainMod()
        if mainMod and mainMod.AddToHotbar then
            local ok, err = pcall(mainMod.AddToHotbar, guid, { CONTAINER_SPELL })   -- guarded: code of another mod (the main mod's API)
            if not ok then Log("hotbar of %s: ERROR %s", guid, tostring(err)) end
        end
    end)
end

--- Gives the container to the whole party.
local function GiveToParty()
    for _, row in ipairs(Osi.DB_PartyMembers:Get(nil) or {}) do
        GiveContainer(row[1])
    end
end

Ext.Osiris.RegisterListener("LevelGameplayStarted", 2, "after", function(_, _) GiveToParty() end)
Ext.Osiris.RegisterListener("CharacterJoinedParty", 1, "after", function(character) GiveContainer(character) end)

-- Button → function of the main mod's API (name of the button and what the result counts, for the log).
-- "Maximum level": the mounts the player already has, raised to the maximum level.
local API_BUTTONS = {
    [ALL_HORNS_REQUEST_STATUS] = { "GiveHorns", "All horns", "new horns" },
    MNTT_PEDIR_NIVEL_MAXIMO = { "MaxOutMounts", "Maximum level", "mounts raised to the maximum" },
}

-- "Food for mounts" and "Mount equipment": 500 pieces of meat and 500 pieces of fruit, to raise the creatures the
-- normal way, and the three pieces of equipment (saddle, bedroll and armour); items into the inventory of whoever
-- presses the button. Sausage (RawMeat, 0.1 kg; "sausage" is in the carnivore diet of Experience.lua) and apple (0.09 kg;
-- "food" and "apple", herbivore diet): about 95 kg in total; pork meat weighs 1 kg. The pieces, with the templates of
-- MNTRaisingData of the main mod.
local FOOD = {
    { "CONS_FOOD_Sausage", "3c35d25a-0d61-4071-b35b-9359f52c2d46", 500 },
    { "CONS_FOOD_Fruit_Apple", "e8bbe73a-e1dc-4d2e-910f-318db7aee382", 500 },
}
local EQUIPMENT_FIELDS = { "Saddle", "Bedroll", "Armour" }

--- Gives several items to a character.
---@param character GUIDSTRING
---@param items { [1]: string, [2]: GUIDSTRING, [3]: integer }[] name for the log, template and amount
---@return string summary for the log
local function GiveItems(character, items)
    local given = {}
    for _, entry in ipairs(items) do
        Osi.TemplateAddTo(entry[2], character, entry[3], 1)
        given[#given + 1] = string.format("%d × %s (%s)", entry[3], entry[1], entry[2])
    end
    return table.concat(given, "; ")
end

local LOCAL_BUTTONS = {
    MNTT_PEDIR_COMIDA = { "Food for mounts", function(character)
        return GiveItems(character, FOOD)
    end },
    MNTT_PEDIR_PIEZAS = { "Mount equipment", function(character, mainMod)
        local items = {}
        for _, fieldName in ipairs(EQUIPMENT_FIELDS) do
            local template = mainMod.MNTRaisingData and mainMod.MNTRaisingData[fieldName]
            if template == nil then return "ERROR: the main mod has no MNTRaisingData." .. fieldName end
            items[#items + 1] = { fieldName, template, 1 }
        end
        return GiveItems(character, items)
    end },
}

Ext.Osiris.RegisterListener("StatusApplied", 4, "after", function(target, status, _, _)
    local localButton = LOCAL_BUTTONS[status]
    if localButton == nil then return end
    Osi.RemoveStatus(target, status)
    Log("button '%s' by %s: %s", localButton[1], target, localButton[2](target, GetMainMod() or {}))
end)

Ext.Osiris.RegisterListener("StatusApplied", 4, "after", function(target, status, _, _)
    local apiButton = API_BUTTONS[status]
    if apiButton == nil then return end
    Osi.RemoveStatus(target, status)
    local mainMod = GetMainMod()
    if mainMod == nil or mainMod[apiButton[1]] == nil then
        Log("button '%s' by %s: Mounts of Faerûn is missing (or is older than %s)", apiButton[2], target, apiButton[1])
        local text = Ext.Loca.GetTranslatedString(MAIN_MOD_MISSING_TEXT)
        Osi.OpenMessageBox(target, text ~= nil and text ~= "" and text or "Mounts of Faerûn is missing.")
        return
    end
    local ok, count = pcall(mainMod[apiButton[1]], GuidOf(target))   -- guarded: code of another mod (the main mod's API)
    Log("button '%s' by %s: %s", apiButton[2], target, ok and (tostring(count) .. " " .. apiButton[3]) or ("ERROR " .. tostring(count)))
end)
