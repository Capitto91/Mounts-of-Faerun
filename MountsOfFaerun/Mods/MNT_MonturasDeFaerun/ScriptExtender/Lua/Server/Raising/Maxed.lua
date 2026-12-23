-- Mounts of Faerûn, server: everything at the top level. API for the optional mod "Mounts of Faerûn - Cheats"
-- (MonturasTrucos, MNTT_): every mount maxed out, its container spells put into the hotbar, the horns and the top level.

local MOUNTS = MNTRaisingData.Mounts
local XP_THRESHOLDS = MNTRaisingData.XpThresholds
local Log = MNTCommon.Logger("Raising")
local GuidOf = MNTCommon.GuidOf

--- The mount a character has out, if any.
---@param character GUIDSTRING
---@return MNT.MountKey? mountKey
---@return MNT.SavedMount? savedMount
local function FindActiveMount(character)
    for mountKey, savedMount in pairs(MNTRaising.savedMounts) do
        if savedMount.dueno == character and savedMount.guid and not savedMount.fuera then return mountKey, savedMount end
    end
    return nil, nil
end

--- Cheats mod, button "Top level": every mount the player already has goes to the top level, as if it had gained the
--- experience (GainXp: effect, rider abilities when it is being ridden). Returns how many were raised; when the player
--- has none, the message box "no_mount".
---@param character GUIDSTRING
---@return integer raised
function MNTRaising.MaxOutMounts(character)
    local raised, summary = 0, {}
    for mountKey, savedMount in pairs(MNTRaising.savedMounts) do
        if savedMount.nivel < #XP_THRESHOLDS then
            MNTExperience.GainXp(mountKey, XP_THRESHOLDS[#XP_THRESHOLDS], "button 'top level'")
            raised = raised + 1
        end
        summary[#summary + 1] = string.format("%s level %d", mountKey, savedMount.nivel)
    end
    table.sort(summary)
    Log("top level (%s): %d raised; {%s}", character, raised, table.concat(summary, ", "))
    if #summary == 0 then MNTRaising.ShowMessage(character, MNTText.Get("no_mount")) end
    return raised
end

--- Button "All maxed": for each mount, the one the player already has (otherwise a new one), top level, saddle, bedroll
--- and armour (new pieces; dragons take none) and its horn if it is not carried. A single active one: the one that was
--- out stays out (otherwise the last one); the rest are stored with their equipment. It is refused while riding
--- (calling other mounts would make the rider get off).
---@param character GUIDSTRING
function MNTRaising.GiveAllMaxed(character)
    if MNTSeats.SeatOf(character) ~= nil then
        Log("all maxed: %s is riding; refused", character)
        MNTRaising.ShowMessage(character, MNTText.Get("dismount_first"))
        return
    end
    local activeKey = FindActiveMount(character)
    local mountKeys = {}
    for mountKey in pairs(MOUNTS) do mountKeys[#mountKeys + 1] = mountKey end
    table.sort(mountKeys)
    local summary = {}
    for _, mountKey in ipairs(mountKeys) do
        local savedMount = MNTRaising.savedMounts[mountKey]
        if savedMount and savedMount.nivel and (savedMount.guid == nil or Osi.Exists(savedMount.guid) ~= 1) then
            savedMount.dueno = character
            MNTTravel.BringMount(mountKey, savedMount, "button 'all maxed'")
        end
        if savedMount == nil or savedMount.guid == nil or Osi.Exists(savedMount.guid) ~= 1 then
            MNTCalling.CreateMount(character, mountKey, "button 'all maxed'", #XP_THRESHOLDS)
            savedMount = MNTRaising.savedMounts[mountKey]
        end
        if savedMount and savedMount.guid then
            savedMount.dueno = character
            savedMount.nivel = #XP_THRESHOLDS
            savedMount.xp = XP_THRESHOLDS[#XP_THRESHOLDS]
            MNTRaising.ApplyLevel(savedMount.guid, savedMount)
            savedMount.equipo = savedMount.equipo or {}
            if not MOUNTS[mountKey].adult then
                for _, piece in ipairs(MNTEquipment.PIECE_ORDER) do
                    if not savedMount.equipo[piece] then MNTEquipment.CreatePiece(mountKey, savedMount, piece) end
                end
            end
            MNTEquipment.ApplyAppearance(mountKey, savedMount)
            local pieces = {}
            for _, piece in ipairs(MNTEquipment.PIECE_ORDER) do if savedMount.equipo[piece] then pieces[#pieces + 1] = piece end end
            summary[#summary + 1] = string.format("%s level %d {%s}", mountKey, savedMount.nivel, table.concat(pieces, ", "))
        else
            summary[#summary + 1] = mountKey .. " ERROR (not created)"
        end
        if MNTInventory.FindItemIn(character, function(itemUuid) return GuidOf(Osi.GetTemplate(itemUuid)) == MOUNTS[mountKey].horn end) == nil then
            Osi.TemplateAddTo(MOUNTS[mountKey].horn, character, 1, 1)
            Log("all maxed: %s receives the horn of %s", character, mountKey)
        end
    end
    activeKey = activeKey or mountKeys[#mountKeys]
    MNTCalling.CallMount(character, activeKey, "button 'all maxed'")
    MNTRaising.Save()
    MNTRaising.BroadcastState()
    Log("all maxed (%s): %s; active %s", character, table.concat(summary, "; "), activeKey)
end

--- Public API: every mount, at the top level and with its equipment.
---@param character GUIDSTRING
---@return nil
Mods.MNT_MonturasDeFaerun.GiveAllMaxed = function(character) return MNTRaising.GiveAllMaxed(character) end
--- Public API: puts spells in the first free slots of the hotbar.
---@param character GUIDSTRING
---@param spells string[]
---@return nil
Mods.MNT_MonturasDeFaerun.AddToHotbar = function(character, spells) return MNTHotbar.Add(character, spells) end
--- Public API: the horns the character lacks.
---@param character GUIDSTRING
---@return integer given
Mods.MNT_MonturasDeFaerun.GiveHorns = function(character) return MNTRaising.GiveHorns(character) end
--- Public API: raises to the top level the mounts the player already has.
---@param character GUIDSTRING
---@return integer raised
Mods.MNT_MonturasDeFaerun.MaxOutMounts = function(character) return MNTRaising.MaxOutMounts(character) end

-- Deprecated names of the public API: they keep working for the mods that already call them
---@deprecated use GiveAllMaxed
Mods.MNT_MonturasDeFaerun.TodasMaximo = Mods.MNT_MonturasDeFaerun.GiveAllMaxed
---@deprecated use AddToHotbar
Mods.MNT_MonturasDeFaerun.PonerEnBarra = Mods.MNT_MonturasDeFaerun.AddToHotbar
---@deprecated use GiveHorns
Mods.MNT_MonturasDeFaerun.DarCuernos = Mods.MNT_MonturasDeFaerun.GiveHorns
---@deprecated use MaxOutMounts
Mods.MNT_MonturasDeFaerun.NivelMaximo = Mods.MNT_MonturasDeFaerun.MaxOutMounts
-- Data that the Cheats mod of earlier versions read straight from the old global table (only what it used)
---@deprecated use MNTRaisingData
Mods.MNT_MonturasDeFaerun.CriaDatos = { Silla = MNTRaisingData.Saddle, Petate = MNTRaisingData.Bedroll, Armadura = MNTRaisingData.Armour }
