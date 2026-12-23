-- Mounts of Faerûn (server and client): own petting and feeding animations for the small bodies (gnome, dwarf,
-- halfling; with the game's ones they barely make a gesture and the animation ends abruptly). They are the human ones
-- moved to the skeleton of each body (herramientas/anim_cuerpos.py and gr2_retarget; AnimationBank resources of the
-- mod, data in Data/BodyAnimationData.lua).
-- Why Lua: Osi.PlayAnimation(character, "name_<MapKey>") looks the key (MapKey) up in the animation sets of the
-- waterfall of the character's visual (AnimationWaterfall; every call of the game's goals does it this way: 52 out of
-- 52 are keys of a set, none is a resource). A set of the game cannot be extended from a mod without replacing it whole
-- (thousands of keys; it would clash with any other mod or patch), and the waterfall belongs to the game's base visual.
-- So each new key is linked into the first set of the body's waterfall (GNO_M_Base…), in memory, as the mod BG3
-- Animation Framework does (AnimationSet:AddLink). Done on the server and on the client, when the save is loaded and
-- before each animation (no polling). Everything goes to the log, under the name "BodyAnimations".
MNTBodyAnimations = {}

local ready = {}      -- [body] = true when its keys are linked and its resources exist

local Log = MNTCommon.Logger("BodyAnimations (" .. (Ext.IsServer() and "server" or "client") .. ")")

--- Links the keys of the body into its animation set; true if all of them are in place (and their resources exist).
--- Once linked, it only checks that they are still there (the game could reload the resources).
---@param body MNT.BodyKey
---@return boolean linked
function MNTBodyAnimations.Link(body)
    local bodyData = MNTBodyAnimationData and MNTBodyAnimationData[body]
    if not bodyData then return false end
    --- Links every animation key of the body in its animation set.
    ---@return { linkedCount: integer, newLinks: string[] }|string result the links, or a text that says why they could not be made
    local function LinkKeys()
        local animationSet = Ext.Resource.Get(bodyData.animationSet, "AnimationSet") --[[@as ResourceAnimationSetResource?]]
        if not animationSet then return "cannot find the animation set " .. bodyData.animationSet end
        local subSet = animationSet.AnimationBank and animationSet.AnimationBank.AnimationSubSets[""]
        if not subSet then return "the animation set " .. bodyData.animationSet .. " has no default subset" end
        local newLinks, linkedCount = {}, 0
        for name, animation in pairs(bodyData.animations) do
            if not Ext.Resource.Get(animation.resource, "Animation") then
                return "cannot find the resource " .. animation.resource .. " (" .. name .. "): is the mod's animation bank missing?"
            end
            local current = subSet.Animation[animation.key]
            if not current or current.ID ~= animation.resource then
                -- guarded: the shape the Script Extender accepts for a new link (with or without `flags`) depends on its version
                local accepted = pcall(function() subSet.Animation[animation.key] = { ID = animation.resource, flags = {} --[[@as any]] } end)
                if not accepted then subSet.Animation[animation.key] = { ID = animation.resource } --[[@as any]] end
                table.insert(newLinks, name)
            end
            local linked = subSet.Animation[animation.key]
            if not linked or linked.ID ~= animation.resource then return "could not link " .. name end
            linkedCount = linkedCount + 1
        end
        return { linkedCount = linkedCount, newLinks = newLinks }
    end
    local result = LinkKeys()
    if type(result) == "table" then
        if #result.newLinks > 0 or not ready[body] then
            Log("%s: %d keys in the animation set %s (linked now: %s)", body, result.linkedCount, bodyData.animationSet,
                #result.newLinks > 0 and table.concat(result.newLinks, ", ") or "none, they were already there")
        end
        ready[body] = true
        return true
    end
    Log("%s: ERROR %s", body, tostring(result))
    ready[body] = false
    return false
end

--- Links the animations of every body and logs how many are ready.
---@param reason string for the log
function MNTBodyAnimations.LinkAll(reason)
    local readyCount, total = 0, 0
    for body in pairs(MNTBodyAnimationData or {}) do
        total = total + 1
        if MNTBodyAnimations.Link(body) then readyCount = readyCount + 1 end
    end
    Log("%s: %d of %d bodies with their animations", reason, readyCount, total)
end

Ext.Events.SessionLoaded:Subscribe(function() MNTBodyAnimations.LinkAll("save loaded") end)
Ext.Events.ResetCompleted:Subscribe(function() MNTBodyAnimations.LinkAll("reset") end)
