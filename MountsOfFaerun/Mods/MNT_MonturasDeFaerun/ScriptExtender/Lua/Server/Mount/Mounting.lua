-- Mounts of Faerûn, server: mounting and dismounting. It is requested with the request statuses MNT_PEDIR_<MOUNT> and
-- MNT_PEDIR_DESMONTAR (applied by any spell or item of this or another mod) or through the API (Api.lua).
-- Mounting: the character is transformed (the status of a seat: Seats.lua). Before that, the client
-- (Client/Appearance/Appearance.lua) recognises the character's body by its skeleton and copies its appearance onto the
-- seat's visual; when it answers, the status is applied here. Dismounting: done by the stats (removes every status).
-- When a game is loaded the visual goes back to its default: whoever is still mounted gets the appearance copied again
-- and the status removed and applied again (MountLoading.lua). The character's appearance is only READ: never write it
-- (RemoveCustomVisualOvirride erased the original character creation pieces when it was tried).
MNTMounting = {}

local Log = MNTCommon.Logger("", true)
local GuidOf, IsInCamp, Try = MNTCommon.GuidOf, MNTCommon.IsInCamp, MNTCommon.Try

MNTMounting.CLIENT_TIMEOUT = 3000            -- ms the client gets to answer; after them Conversations.lua forgets a return to the mount
local REAPPLY_DELAY = 300              -- ms between removing the status and applying it again when the visual is redone
local pendingRequests = {}             -- [guid] = { mount, redoVisual }
-- Pieces of the mount that are not shown, by character (fragments of the name of the piece's visual: "_Marfega",
-- "_Armadura_"). Mount(character, mount, hiddenPieces) asks for them (Raising/RaisingMenu.lua: the ones the raised mount does not wear).
-- They are kept in the saved game (MNTSavedData, "Ocultas") to redo the visual the same way after loading or after a dialog.
local redoingVisual = {}   ---@type table<GUIDSTRING, true?> while the visual is being redone (no mount/dismount events)
MNTMounting.subscribers = { Mounted = {}, Dismounted = {} }

--- Calls back every time somebody mounts or dismounts (this mod's own files and, through the API, other mods).
---@param event "Mounted"|"Dismounted"
---@param callback fun(character: GUIDSTRING, mount: MNT.MountKey, body: MNT.BodyKey)
---@return boolean subscribed false when there is no such event
function MNTMounting.Subscribe(event, callback)
    if MNTMounting.subscribers[event] == nil or type(callback) ~= "function" then return false end
    table.insert(MNTMounting.subscribers[event], callback)
    return true
end

--- Tells the subscribers of other mods (an error in one subscriber does not stop the others)
---@param event "Mounted"|"Dismounted"
---@param ... any
function MNTMounting.Emit(event, ...)
    for _, callback in ipairs(MNTMounting.subscribers[event]) do
        Try("a subscriber of " .. event, callback, ...)   -- guarded: code of another mod, registered through the API
    end
end

--- Body shape from character creation (1: strong; 0 or nil when there is none, e.g. an NPC)
---@param guid GUIDSTRING?
---@return integer? bodyShape
local function BodyShapeOf(guid)
    local entity = guid ~= nil and Ext.Entity.Get(guid) or nil
    local creationStats = entity and entity.CharacterCreationStats
    return creationStats and creationStats.BodyShape or nil
end

--- Asks the client to recognise the body and copy the appearance; when it answers, the status is applied (or redone)
---@param guid GUIDSTRING
---@param mountKey MNT.MountKey
---@param seats table<MNT.BodyKey, integer> seat to use for each body
---@param redoVisual boolean the character is already mounted: the status is removed and applied again
function MNTMounting.RequestAppearance(guid, mountKey, seats, redoVisual)
    pendingRequests[guid] = { mount = mountKey, redoVisual = redoVisual }
    -- the hidden pieces are kept by the bare GUID (Mount); after loading the character comes with its full name
    -- ("Elves_Female_High_Player_<GUID>"): looked up by the full one only, the mount came back with every piece
    local savedHiddenPieces = MNTSavedData.Read("Ocultas")
    local hiddenPieces = savedHiddenPieces[GuidOf(guid) or guid] or savedHiddenPieces[guid]
    -- to every client (after loading, a companion that was not being controlled has no user assigned and
    -- a message to one client did not reach anyone: the client never answered). Every client copies the appearance;
    -- the server only handles the first answer (pendingRequests)
    MNTNet.Appearance:Broadcast({ character = guid, mount = mountKey, seats = seats,
        template = GuidOf(Osi.GetTemplate(guid)), bodyShape = BodyShapeOf(guid),
        hiddenPieces = hiddenPieces })
end

--- Mounts a character (public API). The client has to answer first, so the status arrives a moment later.
---@param guid GUIDSTRING
---@param mountKey MNT.MountKey
---@param hiddenPieces string[]? fragments of the names of the pieces that must not show
---@return boolean requested
function MNTMounting.Mount(guid, mountKey, hiddenPieces)
    if MNTMountData.Mounts[mountKey] == nil then
        Log("unknown mount: %s", tostring(mountKey))
        return false
    end
    local current = MNTSeats.SeatOf(guid)
    if current and current.mount == mountKey then
        Log("%s is already riding %s", guid, mountKey)
        return false
    end
    if current then
        Osi.RemoveStatus(guid, current.status)
    end
    local savedHiddenPieces = MNTSavedData.Read("Ocultas")
    local key = GuidOf(guid) or guid
    savedHiddenPieces[guid] = nil   -- a full name saved by an older version
    savedHiddenPieces[key] = type(hiddenPieces) == "table" and #hiddenPieces > 0 and hiddenPieces or nil
    MNTSavedData.Write("Ocultas", savedHiddenPieces)
    if savedHiddenPieces[key] then
        Log("%s mounts %s without these pieces: {%s}", guid, mountKey, table.concat(hiddenPieces, ", "))
    end
    -- a disguise is a transformation too: it goes first, so the client reads the character's own body (Disguise.lua)
    MNTDisguise.RemoveThen(guid, "mounting " .. mountKey, function()
        MNTMounting.RequestAppearance(guid, mountKey, MNTSeats.FindFreeSeats(guid, mountKey), false)
    end)
    return true
end

--- Dismounts a character at once, without animation (public API).
---@param guid GUIDSTRING?
---@return boolean wasMounted
function MNTMounting.Dismount(guid)
    local riding = MNTSeats.SeatOf(guid)
    if riding then
        Osi.RemoveStatus(guid, riding.status)
    end
    return riding ~= nil
end

MNTNet.AppearanceReply:SetHandler(function(reply)   -- from Client/Appearance/Appearance.lua
    if reply.character == nil then
        return
    end
    local request = pendingRequests[reply.character]
    if request == nil then
        return
    end
    pendingRequests[reply.character] = nil
    local body = MNTMountData.Mounts[request.mount].Bodies[reply.body or ""]
    local seat = body and body.Seats[reply.seat or 0]
    if seat == nil then
        Log("%s: %s", reply.character, tostring(reply.text))
        Osi.OpenMessageBox(reply.character, MNTText.Get(reply.taken and "seat_taken" or "body_unavailable"))
        return
    end
    Log("%s: %s %s seat %d: %s; %s", reply.character, request.mount, reply.body, reply.seat, tostring(reply.text),
        request.redoVisual and "the visual is redone" or "the status is applied")
    if request.redoVisual then
        redoingVisual[reply.character] = true
        Osi.RemoveStatus(reply.character, seat.Status)
        Ext.Timer.WaitFor(REAPPLY_DELAY, function()
            Osi.ApplyStatus(reply.character, seat.Status, -1, 1, reply.character)
            Ext.Timer.WaitFor(REAPPLY_DELAY, function() redoingVisual[reply.character] = nil end)
        end)
    else
        Osi.ApplyStatus(reply.character, seat.Status, -1, 1, reply.character)
    end
end)

Ext.Osiris.RegisterListener("StatusApplied", 4, "after", function(object, status, _, _)
    if MNTSeats.mountByRequest[status] then
        -- request to mount (a button, or a spell or item of another mod): handled and removed
        Osi.RemoveStatus(object, status)
        if IsInCamp(object) then
            Log("request to mount %s for %s: the character is in the camp; not mounting",
                MNTSeats.mountByRequest[status], object)
            Osi.OpenMessageBox(object, MNTText.Get("no_mounting_in_camp"))
            return
        end
        Log("request to mount %s for %s", MNTSeats.mountByRequest[status], object)
        MNTMounting.Mount(object, MNTSeats.mountByRequest[status])
    elseif status == MNTMountData.DismountRequestStatus then
        Osi.RemoveStatus(object, status)
        -- with its climbing off animation (Server/Mount/MountDismount.lua); when that is not possible (combat, flying…), the plain way
        if MNTMountDismount.ClimbOff(object) then
            Log("request to dismount for %s: with animation", object)
        else
            Log("request to dismount for %s: %s", object, tostring(MNTMounting.Dismount(object)))
        end
    elseif MNTSeats.byStatus[status] then
        local entry = MNTSeats.byStatus[status]
        Log("%s is on %s (%s)", object, entry.mount, status)
        if MNTConversations.inDialog[GuidOf(object)] then
            MNTConversations.inDialog[GuidOf(object)] = nil
            Log("%s has climbed back onto %s after the dialog", object, entry.mount)
        elseif not redoingVisual[object] then
            MNTMounting.Emit("Mounted", object, entry.mount, entry.body)
        end
        -- the creature's abilities are given by Raising/Riding.lua, by level, when Mounted is emitted
    end
end)

Ext.Osiris.RegisterListener("StatusRemoved", 4, "after", function(object, status, _, _)
    if MNTSeats.byStatus[status] then
        local entry = MNTSeats.byStatus[status]
        Log("%s is off %s (%s removed)", object, entry.mount, status)
        if not redoingVisual[object] and not MNTConversations.inDialog[GuidOf(object)] and not MNTConversations.FindDismounting(object) then
            MNTMounting.Emit("Dismounted", object, entry.mount, entry.body)
        end
    end
end)
