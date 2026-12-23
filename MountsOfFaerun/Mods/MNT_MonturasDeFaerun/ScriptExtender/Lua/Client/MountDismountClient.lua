-- Mounts of Faerûn, client: climbing on and off the mount with an animation (Server/Mount/MountDismount.lua). Messages from the server:
--   { character, action, position, rotation }, right before the status is applied or removed: on the frame where the
--     new model shows (VisualChangedEvent with another resource) the client puts it in place and tells the server; when
--     climbing on, it also draws it tiny until "show";
--   { show, scale }: the animation has already started, the character is shown;
--   { place, position, rotation }: exact placement, the same one the server has just written;
--   { check, character, onStage }: is the hidden loose mount still being drawn?
-- Frame by frame (Ext.Events.Tick) only while the character is not shown: that is drawing, not polling. Everything
-- removes itself.
local HIDDEN_MAX = 1500      -- ms: whatever happens, the character is shown
local hidden = {}            -- [guid] = { scale }

local Log = MNTCommon.Logger("Climb on and off (client)", true)

local ReadProperty = MNTCommon.ReadProperty

--- Resource of the visual an entity is drawn with, to notice when it changes.
---@param entity EntityHandle?
---@return string resource "?" when there is none
local function VisualResourceOf(entity)
    local resource = ReadProperty(entity, "Visual", "Visual", "VisualResource")
    return tostring(ReadProperty(resource, "Guid") or ReadProperty(resource, "Template") or "?")
end

--- Puts an entity, and what is drawn of it, in an exact place.
---@param guid GUIDSTRING
---@param position vec3?
---@param rotation quat?
---@return string result for the log
local function MoveTo(guid, position, rotation)
    local entity = Ext.Entity.Get(guid)
    if entity == nil then return "not there" end
    if entity.Transform == nil or position == nil or rotation == nil then return "ERROR: no transform or no place in the message" end
    entity.Transform.Transform.Translate = position
    entity.Transform.Transform.RotationQuat = rotation
    local visual = entity.Visual and entity.Visual.Visual
    if visual then
        visual:SetWorldTranslate(position)
        visual:SetWorldRotate(rotation)
    end
    return "in place"
end

--- Changes the size of an entity and of what is drawn of it.
---@param entity EntityHandle
---@param scale number
local function SetScale(entity, scale)
    entity.Transform.Transform.Scale = { scale, scale, scale }
    local visual = entity.Visual and entity.Visual.Visual
    if visual then visual:SetWorldScale({ scale, scale, scale }) end
end

--- Draws the character tiny until the server says it can be shown (or HIDDEN_MAX ms go by).
---@param guid GUIDSTRING
---@return nil
local function HideUntilShown(guid)
    local entity = Ext.Entity.Get(guid)
    if entity == nil or entity.Transform == nil then return Log("%s: not hidden, the client has no entity for it", guid) end
    local scale = ReadProperty(entity, "Transform", "Transform", "Scale", 1)
    local hiddenState = { scale = type(scale) == "number" and scale > 0.1 and scale or 1 }
    hidden[guid] = hiddenState
    local startTime, id = Ext.Timer.MonotonicTime(), nil
    SetScale(entity, 0.01)
    id = Ext.Events.Tick:Subscribe(function()
        local elapsedMs = Ext.Timer.MonotonicTime() - startTime
        if hidden[guid] == hiddenState and not hiddenState.done and elapsedMs < HIDDEN_MAX then return SetScale(entity, 0.01) end
        -- the subscription goes first: whatever happens next, the character is not left tiny frame after frame
        Ext.Events.Tick:Unsubscribe(id --[[@as integer]])
        if hidden[guid] == hiddenState then hidden[guid] = nil end
        SetScale(entity, hiddenState.scale)
        Log("%s: shown after %d ms, scale %.2f%s", guid, math.floor(elapsedMs), hiddenState.scale,
            elapsedMs >= HIDDEN_MAX and " (timed out)" or "")
    end)
end

--- Waits for the new model of the character, puts it in place on that very frame and tells the server.
---@param message MNT.ClimbMessage
local function WatchModelChange(message)
    local entity = Ext.Entity.Get(message.character)
    if entity == nil then return end
    local startTime, before, done = Ext.Timer.MonotonicTime(), VisualResourceOf(entity), false
    local subscription = Ext.Entity.OnCreate("VisualChangedEvent", function()
        local current = VisualResourceOf(entity)
        if done or current == before then return end
        done = true
        local elapsedMs = math.floor(Ext.Timer.MonotonicTime() - startTime)
        if message.action == "climbOn" then HideUntilShown(message.character) end
        local result = MoveTo(message.character, message.position, message.rotation)
        MNTNet.MountDismount:SendToServer({ character = message.character, action = message.action, ms = elapsedMs })
        Log("%s, %s: new model after %d ms, %s", message.character, message.action, elapsedMs, result)
    end, entity)
    Ext.Timer.WaitFor(4500, function()
        if subscription then Ext.Entity.Unsubscribe(subscription) end
        if not done then
            Log("%s, %s: the model change was not seen (%s → %s)", message.character, message.action, before, VisualResourceOf(entity))
        end
    end)
end

MNTNet.MountDismount:SetHandler(function(message)   -- from Server/Mount/MountDismount.lua
    if message.place then
        MoveTo(message.place, message.position, message.rotation)
    elseif message.show then
        local hiddenState = hidden[message.show]
        if hiddenState then hiddenState.scale, hiddenState.done = message.scale, true end
    elseif message.check then
        local entity = Ext.Entity.Get(message.check)
        local visual = ReadProperty(entity, "Visual", "Visual")
        Log("loose mount %s with %s mounted: %s (on stage according to the server: %s)", message.check, message.character,
            entity == nil and "no longer on the client" or visual == nil and "no model" or "STILL BEING DRAWN", tostring(message.onStage))
        if visual then
            MNTNet.MountDismount:SendToServer({ stillVisible = true, looseMount = message.check, onStage = message.onStage })
        end
    elseif message.character then
        WatchModelChange(message)
        if message.action == "climbOff" then   -- without the end-of-transformation gesture (Client/Recovery.lua)
            MNTRecovery.SuppressGesture(message.character, message.group)
        end
    end
end)
