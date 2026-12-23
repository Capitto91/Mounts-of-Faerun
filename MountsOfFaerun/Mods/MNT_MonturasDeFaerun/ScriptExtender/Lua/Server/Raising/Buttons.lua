-- Mounts of Faerûn, server: items that act through a request status (horns and eggs).

local MOUNTS = MNTRaisingData.Mounts
local Log = MNTCommon.Logger("Raising")
local GuidOf = MNTCommon.GuidOf

-- Request statuses of the horns and the eggs
local BUTTON_ACTIONS = {}
for mountKey, mount in pairs(MOUNTS) do
    BUTTON_ACTIONS[mount.hornStatus] = function(character) MNTRaising.UseHorn(character, mountKey) end
    if mount.openEggStatus then BUTTON_ACTIONS[mount.openEggStatus] = function(character) MNTRaising.OpenEgg(character, mountKey) end end
end

Ext.Osiris.RegisterListener("StatusApplied", 4, "after", function(object, status, _, _)
    local action = BUTTON_ACTIONS[status]
    if action == nil then return end
    Osi.RemoveStatus(object, status)
    Log("item %s used by %s", status, object)
    action(GuidOf(object))
end)
