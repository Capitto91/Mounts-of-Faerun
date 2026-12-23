-- Mounts of Faerûn, server: climbing on and off the mount with an animation, with no fade to black.
-- The animations belong to the transformation (character and mount in one model; herramientas/muntar_desmuntar.py):
-- they start (climbing on) or end (climbing off) with the character standing next to the mount.
-- Climbing on (Raising/RaisingMenu.lua): the character walks to the mount's left → the usual appearance and status
--   (Mounting.lua) → as
--   soon as the client sees the new model, it puts it exactly where the loose mount stands and draws it tiny → the
--   animation is requested → once it has started, the character is shown and the loose mount is hidden.
--   Otherwise the character is first seen sitting on the mount's back, and 1-2 m away, because TeleportToPosition looks
--   for a free spot and the loose mount stands on the right one.
-- Climbing off (Mounting.lua): the animation plays; once the character is standing, the loose mount comes out on the same
--   spot, the status is removed and, as soon as the client sees the character's body, it puts it where the animation
--   ends (and without the "leaving wild shape" gesture: Client/Recovery.lua, on the client).
-- No animation (plain mounting and dismounting): in combat, flying, in a dialogue, on load, when calling another mount
-- and when mounting without a loose mount (the "Mount" buttons, the API). Lua because no POLYMORPHED status has an entry
-- or exit animation, and the character has to be moved at the very moment of the change. No polling: events and
-- one-shot timers. Log: "Climb on and off".
MNTMountDismount = {}

local HELPER_TEMPLATE = "06f96d65-0ee5-4ed5-a30a-92a3bfe3f708"   -- invisible object of the game, used to turn towards a point
local TURN_WAIT = 350             -- ms turning next to the mount
local MOUNT_TIMEOUT = 4500        -- ms: without the Mounted event the climb is undone
local SEEN_TIMEOUT = 500          -- ms from the status applied (or removed) to going on without the client's signal
local ANIMATION_DELAY = 50        -- ms from the new model to requesting the animation
local SHOW_DELAY = 150            -- ms from the animation requested to showing the character (the blend with the seated rest pose is not seen)
local HIDE_DELAY = 60             -- ms from showing the character to hiding the loose mount
local LOOSE_CHECK_DELAY = 500     -- ms from hiding the loose mount to checking, once, that it is not seen
local BEFORE_END = 400            -- ms of animation left (standing still) when the status is removed
local LOOSE_MOUNT_LEAD = 250      -- ms before removing the status: the loose mount is already in place
local inProgress = {}             -- [guid] = { action = "climbOn"|"climbOff", mountKey, looseMount, … }
local arrivalHandlers = {}        -- [arrival event] = function that carries on

local Log = MNTCommon.Logger("Climb on and off", true)
local GuidOf = MNTCommon.GuidOf

--- Where it stands and where it faces (horizontal, unit length). The game's models face -Z
---@param guid GUIDSTRING?
---@return MNT.Placement? placement nil when it is not in this level
local function GetPlacement(guid)
    local entity = guid ~= nil and Ext.Entity.Get(guid) or nil
    if entity == nil or entity.Transform == nil then return nil end
    local x, y, z = Osi.GetPosition(guid)
    if x == nil then return nil end
    local rotation = entity.Transform.Transform.RotationQuat
    local matrix = Ext.Math.QuatToMat3(rotation)
    local forwardX, forwardZ = -matrix[7], -matrix[9]
    local length = math.sqrt(forwardX * forwardX + forwardZ * forwardZ)
    if length < 0.01 then return nil end
    return { x = x, y = y, z = z, forwardX = forwardX / length, forwardZ = forwardZ / length,
             rotation = { rotation[1], rotation[2], rotation[3], rotation[4] } }
end

--- From the mount's space (ground = { x, z, forwardX, forwardZ }) to the world, with the mount standing at `origin`
---@param origin MNT.Facing
---@param ground number[]
---@return MNT.Placement placement
local function ToWorld(origin, ground)
    --- Turns a horizontal vector from the mount's space to the world.
    ---@param x number
    ---@param z number
    ---@return number worldX
    ---@return number worldZ
    local function Rotate(x, z) return x * -origin.forwardZ + z * -origin.forwardX, x * origin.forwardX + z * -origin.forwardZ end
    local offsetX, offsetZ = Rotate(ground[1], ground[2])
    local forwardX, forwardZ = Rotate(ground[3], ground[4])
    local angle = math.atan(-forwardX, -forwardZ)
    return { x = origin.x + offsetX, y = origin.y, z = origin.z + offsetZ, forwardX = forwardX, forwardZ = forwardZ,
             rotation = { 0, math.sin(angle / 2), 0, math.cos(angle / 2) } }
end

--- A placement in words, for the log.
---@param placement MNT.Placement?
---@return string description
local function DescribePlacement(placement)
    return placement and string.format("(%.2f, %.2f, %.2f) facing (%.2f, %.2f)", placement.x, placement.y, placement.z,
        placement.forwardX, placement.forwardZ) or "?"
end

--- Where somebody stands, in words, for the log.
---@param guid GUIDSTRING?
---@return string description
local function DescribeWhere(guid)
    return DescribePlacement(GetPlacement(guid))
end

--- Distance between two placements, whatever their height.
---@param first MNT.Placement
---@param second MNT.Placement
---@return number metres
local function HorizontalDistance(first, second) return math.sqrt((first.x - second.x) ^ 2 + (first.z - second.z) ^ 2) end

--- Asks the game a yes-or-no question about somebody.
---@param guid GUIDSTRING?
---@param query fun(guid: GUIDSTRING): integer? Osiris query that answers 1 for yes
---@return boolean
local function IsTrue(guid, query)
    return guid ~= nil and query(guid) == 1
end

--- Sends a message to Client/MountDismountClient.lua on every client.
---@param message MNT.ClimbMessage
local function SendToClients(message) MNTNet.MountDismount:Broadcast(message) end

--- Exact position and rotation (TeleportToPosition looks for a free spot and moves it 1-2 m away): on the server and on
--- the client
---@param guid GUIDSTRING?
---@param placement MNT.Placement
local function SetPlacement(guid, placement)
    local entity = guid ~= nil and Ext.Entity.Get(guid) or nil
    if entity == nil or entity.Transform == nil then
        Log("%s: writing the position: ERROR, the server has no entity or no transform for it", tostring(guid))
    else
        entity.Transform.Transform.Translate = { placement.x, placement.y, placement.z }
        entity.Transform.Transform.RotationQuat = placement.rotation
        entity:Replicate("Transform")
    end
    SendToClients({ place = guid, position = { placement.x, placement.y, placement.z }, rotation = placement.rotation })
end

--- Turns to face the same way as the placement: steers towards a helper created 10 m ahead of it
---@param guid GUIDSTRING
---@param placement MNT.Placement
---@return nil
local function TurnToFacing(guid, placement)
    local helper = Osi.CreateAt(HELPER_TEMPLATE, placement.x + placement.forwardX * 10, placement.y,
        placement.z + placement.forwardZ * 10, 1, 0, "")
    if helper == nil then return Log("%s: the game did not create the helper to turn towards; it does not turn", guid) end
    Osi.SteerTo(guid, helper, 0)
    Ext.Timer.WaitFor(1000, function() Osi.RequestDeleteTemporary(helper) end)
end

--- Height of the ground at a point: the one closest to the mount's height
---@param placement MNT.Placement changed in place
---@return MNT.Placement placement the same one
local function SnapToGround(placement)
    local heights = Ext.Level.GetHeightsAt(placement.x, placement.z)
    local best = nil
    for _, y in ipairs(heights or {}) do
        if math.abs(y - placement.y) < 1 and (best == nil or math.abs(y - placement.y) < math.abs(best - placement.y)) then best = y end
    end
    placement.y = best or placement.y
    return placement
end

--- Size the character is drawn at, so that it can be given back.
---@param guid GUIDSTRING?
---@return number scale 1 when it is unknown
local function GetScale(guid)
    local entity = guid ~= nil and Ext.Entity.Get(guid) or nil
    local scale = entity and entity.Transform and entity.Transform.Transform.Scale[1]
    return type(scale) == "number" and scale > 0.1 and scale or 1
end

--- Whether the ridden mount is in the air.
---@param rider GUIDSTRING
---@return boolean flying
local function IsFlying(rider)
    local flight = MNTRaisingData.Flight
    return Osi.HasActiveStatus(rider, flight.FlyingStatus) == 1 or Osi.HasActiveStatus(rider, flight.Dragon.FlyingStatus) == 1
end

-- Body (Raising/Animations.lua, from the race) → animation group, to know where to walk to before mounting
local GROUP_OF_BODY = { HUM_M = "HUM_M", HUM_F = "HUM_F", HUM_MS = "HUM_MS", HUM_FS = "HUM_FS", HRC_M = "HUM_MS", DGB_M = "HUM_MS",
                        HRC_F = "HUM_FS", DGB_F = "HUM_FS", DWR_M = "DWR_M", DWR_F = "DWR_F", GNO_M = "GNO_M", GNO_F = "GNO_F",
                        HFL_M = "GNO_M", HFL_F = "GNO_F", ELF_M = "HUM_M", ELF_F = "HUM_F", HEL_M = "HUM_M", HEL_F = "HUM_F",
                        TIF_M = "HUM_M", TIF_F = "HUM_F", GTY_M = "HUM_M", GTY_F = "HUM_F" }
--- Animation group of a character, also when it has the strong body shape.
---@param rider GUIDSTRING?
---@param body MNT.BodyKey
---@return MNT.BodyGroup? group
local function GroupOf(rider, body)
    local group = GROUP_OF_BODY[body]
    local entity = rider ~= nil and Ext.Entity.Get(rider) or nil
    local creationStats = entity and entity.CharacterCreationStats
    if creationStats and creationStats.BodyShape == 1 then group = ({ HUM_M = "HUM_MS", HUM_F = "HUM_FS" })[group] or group end
    return group
end

--- The loose mount this character rides (saved data of Mounts of Faerûn); nil when the character mounted without one
---@param rider GUIDSTRING
---@param mountKey MNT.MountKey
---@return GUIDSTRING? looseMount
local function LooseMountOf(rider, mountKey)
    local raisingState = Ext.Vars.GetModVariables(ModuleUUID).MNTCria
    local savedMount = raisingState and raisingState.monturas and raisingState.monturas[mountKey]
    return savedMount and savedMount.montado == rider and savedMount.guid or nil
end

--- Off stage; checked once afterwards (the dragon has been seen to stay visible)
---@param rider GUIDSTRING
---@param looseMount GUIDSTRING
local function HideLooseMount(rider, looseMount)
    Osi.SetOnStage(looseMount, 0)
    Log("%s: loose mount %s taken off stage: on stage now %s", rider, looseMount, tostring(Osi.IsOnStage(looseMount)))
    Ext.Timer.WaitFor(LOOSE_CHECK_DELAY, function()
        if MNTSeats.SeatOf(rider) == nil then return end
        local onStage = Osi.IsOnStage(looseMount)
        SendToClients({ check = looseMount, character = rider, onStage = tostring(onStage) })
    end)
end

-- The loose mounts made invisible (kept in the saved game, in case it is saved while mounted) are visible again on
-- dismounting, whichever way the rider gets off
local function RestoreVisibility()
    local invisible = MNTSavedData.Read("SubirInvisibles")
    if next(invisible) == nil then return end
    for looseMount in pairs(invisible) do
        Osi.SetVisible(looseMount, 1)
        Log("loose mount %s is visible again", looseMount)
    end
    MNTSavedData.Write("SubirInvisibles", {})
end

--- Puts the loose mount in place and shows it: placed before and after, because coming on stage can move it.
---@param looseMount GUIDSTRING
---@param placement MNT.Placement
local function BringOut(looseMount, placement)
    RestoreVisibility()
    SetPlacement(looseMount, placement)
    Osi.SetOnStage(looseMount, 1)
    SetPlacement(looseMount, placement)
end

--- Climbing on: the status is already applied and the client already sees the new model (or has not answered)
---@param rider GUIDSTRING
---@param climb MNT.Climb
---@param how string for the log: how it is known that the client sees the new model
local function StartClimbOn(rider, climb, how)
    if inProgress[rider] ~= climb or climb.started or not climb.mounted or not climb.seen then return end
    climb.started = true
    SetPlacement(rider, climb.mountPlacement)
    Ext.Timer.WaitFor(ANIMATION_DELAY, function()
        if inProgress[rider] ~= climb then return end
        Osi.PlayAnimation(rider, MNTMountDismountData.ClimbOn, "")
        Log("%s climbs on %s (%s, %s, %d ms; %s): animation requested; character at %s, loose mount at %s", rider, climb.mountKey,
            climb.group, climb.animation.style, climb.animation.climbOn.ms, how, DescribeWhere(rider),
            DescribePlacement(climb.mountPlacement))
        Ext.Timer.WaitFor(SHOW_DELAY, function()
            SendToClients({ show = rider, scale = GetScale(rider) })
            Ext.Timer.WaitFor(HIDE_DELAY, function() HideLooseMount(rider, climb.looseMount) end)
        end)
        Ext.Timer.WaitFor(climb.animation.climbOn.ms, function()
            if inProgress[rider] == climb then inProgress[rider] = nil end
            Log("%s: end of climbing on %s; character at %s", rider, climb.mountKey, DescribeWhere(rider))
        end)
    end)
end

--- Climbs on the loose mount `looseMount`. requestMount(): asks for the appearance and the status (without hiding the
--- loose mount); undoMount(): when the character does not get to mount. false when no animation applies (RaisingMenu.lua goes
--- on as usual)
---@param character GUIDSTRING
---@param mountKey MNT.MountKey
---@param looseMount GUIDSTRING
---@param body MNT.BodyKey
---@param requestMount fun()
---@param undoMount fun()
---@return boolean climbing
local function ClimbOn(character, mountKey, looseMount, body, requestMount, undoMount)
    local rider = GuidOf(character)
    if inProgress[rider] then
        Log("%s is already in the middle of %s: waiting", rider, inProgress[rider].action)
        return true
    end
    local mountAnimations = MNTMountDismountData.Mounts[mountKey]
    local animation = mountAnimations and (mountAnimations[GroupOf(rider, body) or ""] or mountAnimations.HUM_M)
    local reason = mountAnimations == nil and "mount without animations" or IsTrue(rider, Osi.IsInCombat) and "in combat"
        or MNTSeats.SeatOf(rider) and "already on another mount" or nil
    local mountPlacement = GetPlacement(looseMount)
    if reason == nil and mountPlacement == nil then reason = "the mount's placement is unknown" end
    if reason then
        Log("%s climbs on %s without animation (%s)", rider, mountKey, reason)
        return false
    end
    local climb = { action = "climbOn", mountKey = mountKey, looseMount = GuidOf(looseMount), mountPlacement = mountPlacement }
    inProgress[rider] = climb
    local target = ToWorld(mountPlacement, animation.climbOn.ground)
    local distance = Osi.GetDistanceToPosition(rider, target.x, target.y, target.z) or 0
    Log("%s climbs on %s (body %s, %s): mount at %s; walks to %s, %.1f m away", rider, mountKey, tostring(body), animation.style,
        DescribePlacement(mountPlacement), DescribePlacement(target), distance)
    local arrived = false
    --- The character is next to the mount: turns, takes the exact spot and asks to mount.
    ---@param how string for the log
    local function Arrive(how)
        if arrived or inProgress[rider] ~= climb then return end
        arrived = true
        local current = GetPlacement(climb.looseMount)   -- in case the loose mount moved while the character was coming
        if current then climb.mountPlacement = current end
        target = ToWorld(climb.mountPlacement, animation.climbOn.ground)
        local remaining = Osi.GetDistanceToPosition(rider, target.x, target.y, target.z)
        Log("%s next to %s (%s; %s m from the spot)", rider, mountKey, how, remaining and string.format("%.2f", remaining) or "?")
        TurnToFacing(rider, target)
        Ext.Timer.WaitFor(TURN_WAIT, function()
            if inProgress[rider] ~= climb then return end
            -- the last hand span, so that the character does not jump when the model changes
            local here = GetPlacement(rider)
            if here and HorizontalDistance(here, target) < 1 then
                target.y = here.y
                SetPlacement(rider, target)
            end
            SendToClients({ character = rider, action = "climbOn",
                            position = { climb.mountPlacement.x, climb.mountPlacement.y, climb.mountPlacement.z },
                            rotation = climb.mountPlacement.rotation })
            requestMount()
            Ext.Timer.WaitFor(MOUNT_TIMEOUT, function()
                if inProgress[rider] ~= climb or climb.mounted then return end
                inProgress[rider] = nil
                Log("%s did not get to mount %s: undone", rider, mountKey)
                SendToClients({ show = rider, scale = GetScale(rider) })
                undoMount()
            end)
        end)
    end
    if distance < 0.25 then
        Arrive("already there")
        return true
    end
    local x, y, z = target.x, target.y, target.z
    local validX, validY, validZ = Osi.FindValidPosition(x, y, z, 2, rider, 1)
    if type(validX) == "number" then x, y, z = validX, validY, validZ end
    local arrivalEvent = "MNT_SubirBajar_" .. rider .. "_" .. math.floor(Ext.Timer.MonotonicTime())
    arrivalHandlers[arrivalEvent] = function()
        arrivalHandlers[arrivalEvent] = nil
        Arrive("arrived")
    end
    Osi.CharacterMoveToPosition(rider, x, y, z, "Run", arrivalEvent)
    Ext.Timer.WaitFor(math.floor(distance * 400) + 1500, function()   -- in case the arrival event never comes; one shot
        arrivalHandlers[arrivalEvent] = nil
        Arrive("timed out")
    end)
    return true
end

--- Climbing off: the client already sees the character's body (or has not answered)
---@param rider GUIDSTRING
---@param climb MNT.Climb
---@param how string for the log: how it is known that the client sees the body
local function FinishClimbOff(rider, climb, how)
    if inProgress[rider] ~= climb or climb.onFoot or not climb.statusRemoved then return end
    climb.onFoot = true
    SetPlacement(rider, climb.standingPlacement)
    inProgress[rider] = nil
    Log("%s has climbed off %s (%s): character at %s; loose mount at %s", rider, climb.mountKey, how, DescribeWhere(rider),
        climb.looseMount and DescribeWhere(climb.looseMount) or "-")
end

--- Climbs off with an animation; false when none applies (Mounting.lua removes the status as usual)
---@param character GUIDSTRING
---@return boolean climbing
local function ClimbOff(character)
    local rider = GuidOf(character)
    if inProgress[rider] then
        Log("%s is already in the middle of %s: waiting", rider, inProgress[rider].action)
        return true
    end
    local seat = MNTSeats.SeatOf(rider)
    if seat == nil then return false end
    local bodyData = MNTMountData.Bodies[seat.body]
    local group = bodyData and bodyData.Group
    local climbData = MNTMountDismountData
    local animation = climbData.Mounts[seat.mount] and climbData.Mounts[seat.mount][group or ""]
    local reason = animation == nil and "no animations for " .. tostring(seat.body) or IsTrue(rider, Osi.IsInCombat) and "in combat"
        or IsFlying(rider) and "flying" or nil
    local placement = GetPlacement(rider)
    if reason == nil and placement == nil then reason = "the rider's placement is unknown" end
    if reason then
        Log("%s climbs off %s without animation (%s)", rider, seat.mount, reason)
        return false
    end
    local climb = { action = "climbOff", mountKey = seat.mount, looseMount = LooseMountOf(rider, seat.mount), mountPlacement = placement }
    inProgress[rider] = climb
    Osi.PlayAnimation(rider, climbData.ClimbOff, "")
    Log("%s climbs off %s (%s, %s, %d ms): animation requested; character at %s; loose mount %s", rider, seat.mount, group,
        animation.style, animation.climbOff.ms, DescribePlacement(placement), tostring(climb.looseMount))
    Ext.Timer.WaitFor(animation.climbOff.ms - climbData.EndMargin - BEFORE_END - LOOSE_MOUNT_LEAD, function()
        if inProgress[rider] ~= climb then return end
        local currentSeat = MNTSeats.SeatOf(rider)
        if currentSeat == nil or currentSeat.status ~= seat.status then
            inProgress[rider] = nil
            Log("%s is no longer on %s: nothing to climb off", rider, seat.mount)
            return
        end
        local current = GetPlacement(rider)
        if current then climb.mountPlacement = current end
        climb.standingPlacement = SnapToGround(ToWorld(climb.mountPlacement, animation.climbOff.ground))
        if climb.looseMount then BringOut(climb.looseMount, climb.mountPlacement) end
        Ext.Timer.WaitFor(LOOSE_MOUNT_LEAD, function()
            if inProgress[rider] ~= climb then return end
            Log("%s: removing the status of %s; mount at %s, loose mount at %s, character to %s", rider, seat.mount,
                DescribePlacement(climb.mountPlacement), climb.looseMount and DescribeWhere(climb.looseMount) or "-",
                DescribePlacement(climb.standingPlacement))
            SendToClients({ character = rider, action = "climbOff", group = group,
                            position = { climb.standingPlacement.x, climb.standingPlacement.y, climb.standingPlacement.z },
                            rotation = climb.standingPlacement.rotation })
            if not MNTMounting.Dismount(rider) then Log("%s: the character did not have the seat status", rider) end
            Ext.Timer.WaitFor(3000, function()   -- whatever happens, the climb is not left halfway
                if inProgress[rider] == climb then
                    inProgress[rider] = nil
                    Log("%s: no Dismounted event; left as it is", rider)
                end
            end)
        end)
    end)
    return true
end

--- Where the loose mount of whoever climbs off with an animation has to come out (Raising/Riding.lua, on dismounting); nil when
--- the character gets off without it
---@param character GUIDSTRING
---@return MNT.Placement? destination
local function GetLooseMountDestination(character)
    local climb = inProgress[GuidOf(character)]
    return climb and climb.action == "climbOff" and climb.standingPlacement and climb.mountPlacement or nil
end

--- Puts somebody at an exact placement; a placement without rotation faces where it says.
---@param guid GUIDSTRING
---@param placement MNT.Placement|MNT.Facing
local function PlaceAt(guid, placement)
    placement.rotation = placement.rotation
        or ToWorld({ x = 0, y = 0, z = 0, forwardX = 0, forwardZ = -1 }, { 0, 0, placement.forwardX, placement.forwardZ }).rotation
    SetPlacement(guid, placement)
end

MNTNet.MountDismount:SetHandler(function(message)   -- from Client/MountDismountClient.lua
    if message.stillVisible then
        -- the client keeps drawing the loose mount while its rider is mounted: its image is hidden as well
        Log("loose mount %s is still drawn (on stage: %s): made invisible", message.looseMount, tostring(message.onStage))
        Osi.SetOnStage(message.looseMount, 0)
        Osi.SetVisible(message.looseMount, 0)
        local invisible = MNTSavedData.Read("SubirInvisibles")
        invisible[message.looseMount] = true
        MNTSavedData.Write("SubirInvisibles", invisible)
        return
    end
    local climb = inProgress[message.character]
    if climb == nil or climb.action ~= message.action or climb.seen then return end
    climb.seen = true
    local how = string.format("the client sees the new model after %s ms", tostring(message.ms))
    if climb.action == "climbOn" then StartClimbOn(message.character, climb, how) else FinishClimbOff(message.character, climb, how) end
end)

Ext.Osiris.RegisterListener("EntityEvent", 2, "after", function(_, event)
    local handler = arrivalHandlers[event]
    if handler then handler() end
end)

--- The character carries the status: the animation starts as soon as the client has seen the new model.
---@param character GUIDSTRING
---@param mountKey MNT.MountKey
---@param body MNT.BodyKey
---@return nil
local function OnMounted(character, mountKey, body)
    local rider = GuidOf(character)
    local climb = inProgress[rider]
    if climb == nil or climb.action ~= "climbOn" or climb.mountKey ~= mountKey then return end
    climb.mounted = true
    climb.group = MNTMountData.Bodies[body].Group
    climb.animation = MNTMountDismountData.Mounts[mountKey][climb.group]
    if climb.seen then return StartClimbOn(rider, climb, "model seen before the event") end
    Ext.Timer.WaitFor(SEEN_TIMEOUT, function()
        climb.seen = true
        StartClimbOn(rider, climb, "no signal from the client")
    end)
end

--- The status is gone: the character is put on foot as soon as the client has seen its body.
---@param character GUIDSTRING
---@return nil
local function OnDismounted(character)
    local rider = GuidOf(character)
    RestoreVisibility()
    local climb = inProgress[rider]
    if climb == nil or climb.action ~= "climbOff" or climb.standingPlacement == nil then return end
    climb.statusRemoved = true
    if climb.seen then return FinishClimbOff(rider, climb, "body seen before the event") end
    Ext.Timer.WaitFor(SEEN_TIMEOUT, function() FinishClimbOff(rider, climb, "no signal from the client") end)
end

MNTMountDismount.ClimbOn, MNTMountDismount.ClimbOff, MNTMountDismount.LooseMountDestination, MNTMountDismount.PlaceAt =
    ClimbOn, ClimbOff, GetLooseMountDestination, PlaceAt
MNTMounting.Subscribe("Mounted", OnMounted)
MNTMounting.Subscribe("Dismounted", OnDismounted)

-- On load or on a level change nothing is left halfway
Ext.Osiris.RegisterListener("LevelGameplayStarted", 2, "after", function(_, _)
    inProgress, arrivalHandlers = {}, {}
    RestoreVisibility()
end)
