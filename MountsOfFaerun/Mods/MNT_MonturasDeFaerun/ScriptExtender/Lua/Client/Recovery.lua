-- Mounts of Faerûn, client: no "leaving wild shape" gesture when climbing off the mount. For the game, climbing off is
-- the end of a transformation: the body's animation blueprint then plays SPL_WildShape_Recover_01 (2.67 s) and nothing in
-- the status or in the rule removes it. Here, in memory and only while climbing off, that key holds half a second of the
-- character standing (Data/RecoveryData.lua). Lua because an animation set of the game cannot be changed for a moment in any
-- other way. Called by Client/MountDismountClient.lua; no polling.
MNTRecovery = {}

local SWAP_DURATION = 1500   -- ms with the key swapped: the body shows before ~100 ms and the gesture lasts 500
local originals, generation = {}, 0

local Log = MNTCommon.Logger("End of transformation", true)

--- Links of the default subset of an animation set (key → resource).
---@param animationSet GUIDSTRING
---@return table<GUIDSTRING, { ID: GUIDSTRING }>? animations
local function GetAnimations(animationSet)
    local setResource = Ext.Resource.Get(animationSet, "AnimationSet") --[[@as ResourceAnimationSetResource?]]
    local subSet = setResource and setResource.AnimationBank and setResource.AnimationBank.AnimationSubSets[""]
    return subSet and subSet.Animation
end

--- Makes a key of an animation set play another resource.
---@param animations table<GUIDSTRING, { ID: GUIDSTRING }>
---@param key GUIDSTRING
---@param resource GUIDSTRING
---@return boolean written
local function WriteLink(animations, key, resource)
    local link = animations[key]
    -- guarded: whether an existing link can be edited in place depends on the Script Extender version; if not, it is replaced
    local edited = link ~= nil and pcall(function() link.ID = resource end)
    if not edited or animations[key].ID ~= resource then
        -- guarded: the shape the Script Extender accepts for a new link (with or without `flags`) depends on its version
        local withFlags = pcall(function() animations[key] = { ID = resource, flags = {} } end)
        if not withFlags then animations[key] = { ID = resource } end
    end
    return animations[key] ~= nil and animations[key].ID == resource
end

-- All our own animations linked from the start, so that they are already loaded when they are needed
local function LinkAll()
    local linked, total = 0, 0
    for group, groupData in pairs(MNTRecoveryData.Groups) do
        total = total + 1
        local animations = GetAnimations("da29fce1-056a-4f86-b110-d61679c21238")   -- HUM_M_Base
        local resource = Ext.Resource.Get(groupData.Resource, "Animation")
        if animations ~= nil and resource ~= nil and WriteLink(animations, groupData.Key, groupData.Resource) then
            linked = linked + 1
        else
            Log("%s: ERROR linking: animation set %s, resource %s", group, animations and "found" or "missing", resource and "found" or "missing")
        end
    end
    Log("own animations linked in %d of %d bodies", linked, total)
end

--- Puts `resource` under the game's gesture key in every animation set that has it; nil puts the game's own back
---@param resource GUIDSTRING?
---@return integer count animation sets changed
---@return GUIDSTRING? failed last animation set that could not be changed
local function SwapGesture(resource)
    local count, failed = 0, nil
    for _, animationSet in ipairs(MNTRecoveryData.AnimationSets) do
        local animations = GetAnimations(animationSet)
        local link = animations and animations[MNTRecoveryData.Key]
        if link then
            originals[animationSet] = originals[animationSet] or tostring(link.ID)
            if WriteLink(animations, MNTRecoveryData.Key, resource or originals[animationSet]) then count = count + 1 else failed = animationSet end
        end
    end
    return count, failed
end

--- Replaces, for a moment, the "leaving wild shape" gesture by the character standing.
---@param guid GUIDSTRING
---@param group MNT.BodyGroup?
---@return nil
function MNTRecovery.SuppressGesture(guid, group)
    local groupData = MNTRecoveryData.Groups[group or ""]
    if groupData == nil then return Log("%s: no animation for the body %s", guid, tostring(group)) end
    generation = generation + 1
    local thisGeneration = generation
    local count, failed = SwapGesture(groupData.Resource)
    Log("%s climbs off (%s): the game's gesture, swapped in %d animation sets%s", guid, group, count, failed and ("; ERROR " .. failed) or "")
    Ext.Timer.WaitFor(SWAP_DURATION, function()
        if thisGeneration ~= generation then return end
        local restored, restoreFailed = SwapGesture(nil)
        Log("%s: the game's gesture, put back in %d%s", guid, restored, restoreFailed and ("; ERROR " .. restoreFailed) or "")
    end)
end

Ext.Events.SessionLoaded:Subscribe(LinkAll)
Ext.Events.ResetCompleted:Subscribe(LinkAll)
