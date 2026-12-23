-- Mounts of Faerûn, server: looking for items in the inventories of the party.
MNTInventory = {}

local GuidOf = MNTCommon.GuidOf

--- Item in the inventory of somebody (bags included): its uuid, or nil. filter(uuid, stats) → true when it will do
---@param holder GUIDSTRING?
---@param filter fun(uuid: GUIDSTRING, stats: string?): boolean?
---@param depth integer? bags already opened on the way
---@return GUIDSTRING? uuid
---@return string? stats
function MNTInventory.FindItemIn(holder, filter, depth)
    local entity = holder ~= nil and Ext.Entity.Get(holder) or nil
    local inventory = entity and entity.InventoryOwner and entity.InventoryOwner.PrimaryInventory
    local container = inventory and inventory.InventoryContainer
    for _, slot in pairs(container and container.Items or {}) do
        local item = slot.Item
        local uuid = item and item.Uuid and item.Uuid.EntityUuid
        local stats = item and item.Data and item.Data.StatsId
        if uuid then
            if filter(uuid, stats) then return uuid, stats end
            if (depth or 0) < 2 and Osi.IsContainer(uuid) == 1 then
                local foundUuid, foundStats = MNTInventory.FindItemIn(uuid, filter, (depth or 0) + 1)
                if foundUuid then return foundUuid, foundStats end
            end
        end
    end
    return nil
end

--- characters of the party, without the name in front of the GUID
---@return GUIDSTRING[] party
function MNTInventory.GetPartyIds()
    local party = MNTCommon.PartyMembers()
    for i, member in ipairs(party) do party[i] = GuidOf(member) end
    return party
end

--- First item of a template that somebody of the party carries.
---@param template GUIDSTRING
---@return GUIDSTRING? item
function MNTInventory.FindItemInParty(template)
    for _, member in ipairs(MNTInventory.GetPartyIds()) do
        local found = MNTInventory.FindItemIn(member, function(uuid) return GuidOf(Osi.GetTemplate(uuid)) == template end)
        if found then return found end
    end
    return nil
end
