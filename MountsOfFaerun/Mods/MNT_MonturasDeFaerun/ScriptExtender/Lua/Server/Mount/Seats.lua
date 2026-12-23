-- Mounts of Faerûn, server: the seats. Every body of every mount has one (a POLYMORPHED status: the mount's template with the
-- rider's body). The seat's visual is shared: two characters with the same body cannot ride the same mount at once; with
-- raising, every mount is unique and it cannot happen. Here: which seat somebody occupies and which ones are free.
MNTSeats = {}

local GuidOf, PartyMembers = MNTCommon.GuidOf, MNTCommon.PartyMembers

MNTSeats.byStatus = {}   ---@type table<string, MNT.SeatEntry> [seat status]
MNTSeats.mountByRequest = {}   ---@type table<string, MNT.MountKey> [request status]

-- Indexes of MNTMountData (rebuilt when another mod registers mounts or bodies)
local function BuildIndexes()
    MNTSeats.byStatus, MNTSeats.mountByRequest = {}, {}
    for mountKey, mount in pairs(MNTMountData.Mounts) do
        MNTSeats.mountByRequest[mount.RequestStatus] = mountKey
        for bodyKey, body in pairs(mount.Bodies) do
            for seatNumber, seat in ipairs(body.Seats) do
                MNTSeats.byStatus[seat.Status] = { mount = mountKey, body = bodyKey, seat = seatNumber }
            end
        end
    end
end
BuildIndexes()
table.insert(MNTRegistry.OnChange, BuildIndexes)

--- Seat found the slow way: asking the game status by status (one question per seat status of every mount, about 390)
---@param guid GUIDSTRING
---@return string? status
---@return MNT.SeatEntry? seat
local function AskSeatStatus(guid)
    for status, entry in pairs(MNTSeats.byStatus) do
        if Osi.HasActiveStatus(guid, status) == 1 then return status, entry end
    end
    return nil, nil
end

--- Seat the character occupies: { mount, body, seat, status } or nil. Reads the character's status list in one go
--- (MNTCommon.SeatStatusOf). Without a list (NPCs and objects in dialogs, sometimes a party member right after loading),
--- one question first: every seat status (ours and those of other mods, see README) puts the marker on and takes it off,
--- so without the marker nobody is mounted; with it, the seat is looked for status by status.
---@param guid GUIDSTRING?
---@return MNT.OccupiedSeat? occupied
function MNTSeats.SeatOf(guid)
    if guid == nil then return nil end
    local status, entry, hasList = MNTCommon.SeatStatusOf(guid, MNTSeats.byStatus)
    if not hasList and Osi.HasActiveStatus(guid, MNTMountData.MarkerStatus) == 1 then
        status, entry = AskSeatStatus(guid)
    end
    if status == nil or entry == nil then return nil end
    return { mount = entry.mount, body = entry.body, seat = entry.seat, status = status }
end

--- For each body of the mount, the first seat that no other party member occupies
---@param guid GUIDSTRING
---@param mountKey MNT.MountKey
---@return table<MNT.BodyKey, integer> freeSeats
function MNTSeats.FindFreeSeats(guid, mountKey)
    local takenSeats = {}
    for _, member in ipairs(PartyMembers()) do
        if GuidOf(member) ~= GuidOf(guid) then
            local riding = MNTSeats.SeatOf(member)
            if riding and riding.mount == mountKey then takenSeats[riding.body .. "/" .. riding.seat] = true end
        end
    end
    local freeSeats = {}
    for bodyKey, body in pairs(MNTMountData.Mounts[mountKey].Bodies) do
        for seatNumber = 1, #body.Seats do
            if not takenSeats[bodyKey .. "/" .. seatNumber] then
                freeSeats[bodyKey] = seatNumber
                break
            end
        end
    end
    return freeSeats
end
