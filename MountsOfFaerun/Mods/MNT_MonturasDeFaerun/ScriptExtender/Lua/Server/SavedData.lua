-- Mounts of Faerûn, server: two small tables that the climb on and off code keeps in the saved game, as mod variables
-- (Ext.Vars). Their names are the ones the saved games already carry, so they stay in Spanish:
--   Ocultas: [rider] = pieces of the mount that are not shown (Server/Mount/Mounting.lua);
--   SubirInvisibles: [loose mount] = true, made invisible while its rider is mounted (Server/Mount/MountDismount.lua).
-- Games saved with version 270 or older keep them in PersistentVars, which the Script Extender has deprecated: the first
-- read moves them here and empties the old place.
MNTSavedData = {}

local Log = MNTCommon.Logger("Saved data", true)

---@alias MNT.SavedDataName "Ocultas"|"SubirInvisibles"
local NAMES = { "Ocultas", "SubirInvisibles" }
for _, name in ipairs(NAMES) do
    Ext.Vars.RegisterModVariable(ModuleUUID, name, {})
end

---@type table? the deprecated table of this mod: only games saved with version 270 or older bring something in it
PersistentVars = PersistentVars

--- Moves a table from PersistentVars (a game saved with an older version) to its mod variable, once.
---@param name MNT.SavedDataName
---@param modVars table the mod variables of this mod
local function MoveFromOldPlace(name, modVars)
    if PersistentVars == nil or PersistentVars[name] == nil then return end
    if modVars[name] == nil then
        modVars[name] = PersistentVars[name]
        Log("%s moved from PersistentVars to a mod variable (a game saved with an older version)", name)
    end
    PersistentVars[name] = nil
    if next(PersistentVars) == nil then PersistentVars = nil end
end

--- A table kept in the saved game. Changing the table it returns is not saved: Write it back.
---@param name MNT.SavedDataName
---@return table value an empty table when there is nothing saved
function MNTSavedData.Read(name)
    local modVars = Ext.Vars.GetModVariables(ModuleUUID)
    MoveFromOldPlace(name, modVars)
    return modVars[name] or {}
end

--- Writes a table into the saved game (the whole table: the Script Extender only notices a new value).
---@param name MNT.SavedDataName
---@param value table
function MNTSavedData.Write(name, value)
    Ext.Vars.GetModVariables(ModuleUUID)[name] = value
end
