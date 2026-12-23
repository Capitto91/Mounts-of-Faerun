-- Mounts of Faerûn, server: mounts that are raised. The heart of it: what is saved, the levels and the state sent to the
-- menu. The data of each mount is in Data/RaisingData.lua (made by cria.py). The rest of this folder:
--   Abilities (what the rider can do)   Animations (petting, feeding…)      Experience (pet, feed, defeat enemies)
--   Equipment (saddle, bedroll, armour) Saddlebags                          Calling (bringing it, one active at a time)
--   Camp   Travel (changing maps)       Horns   Eggs   Rests                RaisingMenu (the option clicked; mounting)
--   Riding (on mounting and dismounting)   Buttons   Loading (a game is loaded)   Maxed (API of the Cheats mod)
-- - Each mount is unique (one for each key: one rothe, one wolf…): savedMounts[key] = { guid, nivel, xp, dueno,
--   acariciado, montado, equipo = { piece = item }, bolsa, bolsaLimite, recurso, fuera, campamento }. Kept in Ext.Vars
--   (MNTCria): those field names are written into saved games and must not be renamed.
-- - Level 1: half the size (MNT_CRIA_NIVEL_1), cannot be ridden. Thresholds of experience 0/100/400/800.
-- - A single active mount for each character: calling another one (horn, egg) stores the one that was out (off stage,
--   keeping its data).
-- Lua because none of this can be done with stats (creating and saving the creature, the menu, the experience).
-- Everything goes to the log, under "[Mounts] Raising".
MNTRaising = {}

local XP_THRESHOLDS = MNTRaisingData.XpThresholds
local Log = MNTCommon.Logger("Raising")
local GuidOf = MNTCommon.GuidOf

MNTRaising.savedMounts = {}   ---@type table<MNT.MountKey, MNT.SavedMount> saved: its field names stay as they are
MNTRaising.savedEggs = {}     ---@type table<MNT.MountKey, MNT.SavedEgg> saved as well
-- What each option of the right-click menu does (filled in by the files that handle them)
MNTRaising.menuOptions = {}   ---@type table<string, fun(character: GUIDSTRING, mountKey: MNT.MountKey, savedMount: MNT.SavedMount, message: MNT.MenuMessage?)>

--- Message box for the player.
---@param character GUIDSTRING
---@param text string at most 100 characters: longer ones can hang the game
function MNTRaising.ShowMessage(character, text)
    Osi.OpenMessageBox(character, text)
end

Ext.Vars.RegisterModVariable(ModuleUUID, "MNTCria", {})

--- Writes the mounts and the eggs into the saved game.
function MNTRaising.Save()
    Ext.Vars.GetModVariables(ModuleUUID).MNTCria = { monturas = MNTRaising.savedMounts, huevos = MNTRaising.savedEggs }
end

--- Level that corresponds to some experience.
---@param experience integer
---@return integer level
function MNTRaising.GetLevelForXp(experience)
    local level = 1
    for i, threshold in ipairs(XP_THRESHOLDS) do
        if experience >= threshold then level = i end
    end
    return level
end

--- The raised mount that is this creature.
---@param guid GUIDSTRING?
---@return MNT.MountKey? mountKey
---@return MNT.SavedMount? savedMount
function MNTRaising.FindByGuid(guid)
    local id = GuidOf(guid)
    for mountKey, savedMount in pairs(MNTRaising.savedMounts) do
        if savedMount.guid == id then return mountKey, savedMount end
    end
    return nil, nil
end

--- Title of the menu: name, level and experience.
---@param mountKey MNT.MountKey
---@param savedMount MNT.SavedMount
---@return string title
local function BuildTitle(mountKey, savedMount)
    local name = MNTText.Get("name_" .. mountKey)
    if savedMount.nivel >= #XP_THRESHOLDS then
        return MNTText.Get("title_max", name, savedMount.nivel)
    end
    return MNTText.Get("title", name, savedMount.nivel, savedMount.xp - XP_THRESHOLDS[savedMount.nivel],
        XP_THRESHOLDS[savedMount.nivel + 1] - XP_THRESHOLDS[savedMount.nivel])
end

-- Which mounts are out and their title, to every client (the menu only shows over them)
function MNTRaising.BroadcastState()
    local state = {}
    for mountKey, savedMount in pairs(MNTRaising.savedMounts) do
        if savedMount.guid and not savedMount.fuera then
            local equipment = {}
            for piece, item in pairs(savedMount.equipo or {}) do equipment[piece] = item ~= nil end
            state[savedMount.guid] = { title = BuildTitle(mountKey, savedMount), equipment = equipment }
        end
    end
    MNTNet.RaisingState:Broadcast(state)
end

--- Gives the creature the size and the game level of its raising level.
---@param guid GUIDSTRING
---@param savedMount MNT.SavedMount
---@return nil
function MNTRaising.ApplyLevel(guid, savedMount)
    for i, status in ipairs(MNTRaisingData.LevelStatuses) do
        if i == savedMount.nivel then
            if Osi.HasActiveStatus(guid, status) ~= 1 then Osi.ApplyStatus(guid, status, -1, 1, guid) end
        elseif Osi.HasActiveStatus(guid, status) == 1 then
            Osi.RemoveStatus(guid, status)
        end
    end
    local entity = Ext.Entity.Get(guid)
    if entity == nil then return Log("game level of %s: ERROR, the server has no entity for it", guid) end
    if entity.EocLevel ~= nil and entity.EocLevel.Level ~= savedMount.nivel then
        entity.EocLevel.Level = savedMount.nivel
        entity:Replicate("EocLevel")
    end
    if entity.AvailableLevel ~= nil and entity.AvailableLevel.Level ~= savedMount.nivel then
        entity.AvailableLevel.Level = savedMount.nivel
        entity:Replicate("AvailableLevel")
    end
end
