-- Mounts of Faerûn, server: the saddlebags. A bag of its own (MNTRaisingData.Saddlebags) in the inventory of the mount; the
-- menu option moves it to the character for a moment and opens it with Use; when it is closed it goes back to the mount.
MNTSaddlebags = {}

local MOUNTS = MNTRaisingData.Mounts
local Log = MNTCommon.Logger("Raising")
local GuidOf = MNTCommon.GuidOf

MNTSaddlebags.open = nil   ---@type { bag: GUIDSTRING, mount: GUIDSTRING, openedAt: integer }? while the bag is out of the mount

--- Whether the mount already has its bag.
---@param savedMount MNT.SavedMount
---@return boolean exists
function MNTSaddlebags.BagExists(savedMount)
    return savedMount.bolsa ~= nil and Osi.Exists(savedMount.bolsa) == 1
end

--- Creates the bag of the mount when it has none.
---@param mountKey MNT.MountKey
---@param savedMount MNT.SavedMount
---@return GUIDSTRING? bag
function MNTSaddlebags.CreateBag(mountKey, savedMount)
    if MNTSaddlebags.BagExists(savedMount) then return savedMount.bolsa end
    local x, y, z = Osi.GetPosition(savedMount.guid)
    local bag = x ~= nil and GuidOf(Osi.CreateAt(MNTRaisingData.Saddlebags, x, y, z, 0, 0, "")) or nil
    if bag == nil then
        Log("saddlebags: the bag of %s is not created (mount at %s)", mountKey, tostring(x))
        return nil
    end
    Osi.ToInventory(bag, savedMount.guid, 1, 0, 0)
    savedMount.bolsa = bag
    MNTRaising.Save()
    Log("saddlebags: bag %s created for %s, into its inventory", bag, mountKey)
    return bag
end

--- Gives the bag as many slots as the game allows.
---@param bag GUIDSTRING
---@param savedMount MNT.SavedMount
---@return nil
local function EnlargeBag(bag, savedMount)
    local entity = Ext.Entity.Get(bag)
    local inventory = entity and entity.InventoryOwner and entity.InventoryOwner.PrimaryInventory
    local inventoryData = inventory and inventory.InventoryData
    ---@cast inventory EntityHandle only used when it has its data
    if inventoryData == nil then return Log("saddlebags: the capacity of %s is not changed: the bag has no inventory yet", bag) end
    local before = inventoryData.SlotLimit
    if savedMount.bolsaLimite == nil or savedMount.bolsaLimite > 65535 then savedMount.bolsaLimite = 65535 end
    if before ~= savedMount.bolsaLimite then
        inventoryData.SlotLimit = savedMount.bolsaLimite
        inventory:Replicate("InventoryData")
    end
    Log("saddlebags: capacity of the bag %s: %s -> %s", bag, tostring(before), tostring(inventoryData.SlotLimit))
end

--- Puts the open saddlebags back on their mount.
---@param reason string for the log
function MNTSaddlebags.ReturnBag(reason)
    local opened = MNTSaddlebags.open
    if opened == nil then return end
    MNTSaddlebags.open = nil
    Osi.SetVisible(opened.bag, 1)
    Osi.ToInventory(opened.bag, opened.mount, 1, 0, 0)
    Log("saddlebags: the bag %s goes back to %s (reason: %s)", opened.bag, opened.mount, reason)
end

--- Menu option "Saddlebags".
---@param character GUIDSTRING
---@param mountKey MNT.MountKey
---@param savedMount MNT.SavedMount
function MNTRaising.menuOptions.saddlebags(character, mountKey, savedMount)
    if MOUNTS[mountKey].adult then
        MNTRaising.ShowMessage(character, MNTText.Get("dragon_no_saddlebags"))
        return
    elseif savedMount.nivel < 3 then
        MNTRaising.ShowMessage(character, MNTText.Get("saddlebags_level"))
        return
    elseif not (savedMount.equipo and savedMount.equipo.petate) then
        MNTRaising.ShowMessage(character, MNTText.Get("saddlebags_bedroll"))
        return
    end
    if Osi.IsInCombat(character) == 1 then
        MNTRaising.ShowMessage(character, MNTText.Get("saddlebags_combat"))
        return
    end
    MNTSaddlebags.ReturnBag("opening them again")
    local bag = MNTSaddlebags.CreateBag(mountKey, savedMount)
    if bag == nil then
        MNTRaising.ShowMessage(character, MNTText.Get("saddlebags_error"))
        return
    end
    EnlargeBag(bag, savedMount)
    MNTRaisingAnimations.GoAndPlay(character, savedMount.guid, "saddlebags", function()
        Osi.ToInventory(bag, character, 1, 0, 0)
        MNTSaddlebags.open = { bag = bag, mount = savedMount.guid, openedAt = Ext.Timer.MonotonicTime() }
        Log("saddlebags: the bag %s of %s moves to %s", bag, mountKey, character)
        Ext.Timer.WaitFor(300, function()
            Osi.Use(character, bag, 1, 1, "MNT_Alforjas")
            Log("saddlebags: Use(%s, %s): requested", character, bag)
        end)
    end)
end

Ext.Osiris.RegisterListener("Closed", 1, "after", function(item)
    -- a Closed that comes less than 1.3 s after the Use (it arrives when the bag opens) does not send it back
    local opened = MNTSaddlebags.open
    if opened and GuidOf(item) == opened.bag then
        local elapsed = Ext.Timer.MonotonicTime() - opened.openedAt
        if elapsed < 1300 then
            Log("saddlebags: Closed of the bag after %d ms (it is opening): it stays", elapsed)
        else
            MNTSaddlebags.ReturnBag(string.format("closing the window (after %d ms)", elapsed))
        end
    end
end)
