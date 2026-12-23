-- Mounts of Faerûn, server: the eggs. After a long rest a message box tells the player (Rests.lua); using the egg then
-- brings the young mount, gives the horn and the egg goes away.

local MOUNTS = MNTRaisingData.Mounts
local Log = MNTCommon.Logger("Raising")
local GuidOf = MNTCommon.GuidOf

-- Eggs: TemplateAddedTo notes that the party has it; after a long rest it is ready; using it when ready brings the
-- young mount and gives the horn, and the egg goes away
local KEY_OF_EGG = {}
for mountKey, mount in pairs(MOUNTS) do
    if mount.egg then KEY_OF_EGG[mount.egg] = mountKey end
end

--- Whether an egg that has just entered an inventory is now carried by the party. The story also puts eggs on characters
--- outside the party (Nere), and those must not count until somebody of the party takes them.
---@param holder GUIDSTRING? who or what received it
---@param eggTemplate GUIDSTRING template of the egg
---@return boolean carriedByParty
local function IsEggWithParty(holder, eggTemplate)
    local holderId = GuidOf(holder)
    for _, member in ipairs(MNTInventory.GetPartyIds()) do
        if member == holderId then return true end
    end
    -- inside a backpack that somebody of the party carries
    return MNTInventory.FindItemInParty(eggTemplate) ~= nil
end

Ext.Osiris.RegisterListener("TemplateAddedTo", 4, "after", function(template, item, holder, _)
    local mountKey = KEY_OF_EGG[GuidOf(template) or ""]
    if mountKey == nil then return end
    if not IsEggWithParty(holder, MOUNTS[mountKey].egg) then
        Log("egg of %s (%s) in the inventory of %s, who is not in the party: not counted yet",
            mountKey, tostring(item), tostring(holder))
        return
    end
    if MNTRaising.savedEggs[mountKey] == nil then
        MNTRaising.savedEggs[mountKey] = { listo = false }
        MNTRaising.Save()
    end
    Log("egg of %s (%s) in the inventory of %s: %s", mountKey, tostring(item), tostring(holder),
        MNTRaising.savedEggs[mountKey].listo and "ready" or "it will hatch after a long rest")
end)

--- The character uses an egg: the young mount is born, when a long rest has gone by.
---@param character GUIDSTRING
---@param mountKey MNT.MountKey
function MNTRaising.OpenEgg(character, mountKey)
    local savedEgg = MNTRaising.savedEggs[mountKey]
    if savedEgg == nil then
        MNTRaising.savedEggs[mountKey] = { listo = false }
        MNTRaising.Save()
        savedEgg = MNTRaising.savedEggs[mountKey]
    end
    if not savedEgg.listo then
        Log("%s tries to open the egg of %s: not yet (a long rest is needed)", character, mountKey)
        MNTRaising.ShowMessage(character, MNTText.Get("egg_not_ready"))
        return
    end
    local egg = MNTInventory.FindItemIn(character, function(itemUuid) return GuidOf(Osi.GetTemplate(itemUuid)) == MOUNTS[mountKey].egg end)
    local guid = MNTCalling.CreateMount(character, mountKey, "egg")
    if guid == nil then
        MNTRaising.ShowMessage(character, MNTText.Get("egg_error"))
        return
    end
    Osi.TemplateAddTo(MOUNTS[mountKey].horn, character, 1, 1)
    if egg then Osi.TemplateRemoveFrom(MOUNTS[mountKey].egg, Osi.GetInventoryOwner(egg) or character, 1) end
    MNTRaising.savedEggs[mountKey] = nil
    MNTRaising.Save()
    Osi.PlayEffect(guid, MNTRaisingData.LevelUpEffect, "Dummy_Root", 1.0)
    Log("%s opens the egg of %s: %s is born; horn given; egg %s", character, mountKey, guid,
        egg and "removed" or "ERROR not found")
end
