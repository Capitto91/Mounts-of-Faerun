-- Mounts of Faerûn, server: the character walks up to the mount and both play an animation (petting, feeding, jumping on,
-- opening the saddlebags). Each body has its own, by group; the small ones have animations of the mod
-- (Shared/BodyAnimations.lua).
MNTRaisingAnimations = {}

local Log = MNTCommon.Logger("Raising")

local NEAR_DISTANCE = 2.5                        -- m: farther away, the character walks up to the mount first
local FEMALE_TAG = "3806477c-65a7-4100-9f92-be4c12c4fa4f"
local JUMP_ANIMATION = { { "CMBT_Skill_JumpFlight_01_Cast_f49c1788-7819-481f-9b83-2344d708e682", 600 },
                { "CMBT_Skill_JumpFlight_01_Ascend_8ee67630-f1c7-441d-aaf6-fa4633c890da", 600 },
                { "CMBT_Skill_JumpFlight_01_Descend_ac61dc44-d236-4d19-920c-31ab9dd5a993", 530 } }
local LOOT_ANIMATION = { "UTIL_Loot_01_ab7b2bab-e9be-4462-9771-aa17f93a14ac", 900 }
local ANIMATION_GROUP = { HUM_M = "M", HUM_MS = "M", HUM_FS = "M", HRC_M = "M", HRC_F = "M", DGB_M = "M", HUM_F = "F",
                     DGB_F = "DGB_F", DWR_M = "DWR_M", DWR_F = "DWR_F", HFL_M = "HFL_M", HFL_F = "HFL_F",
                     GNO_F = "GNO_F", GNO_M = "GNO_M" }
--- The mod's own animation of a small body, as the only step of an animation.
---@param body MNT.BodyKey
---@param animationName string
---@return MNT.AnimationStep[] steps
local function OwnAnimation(body, animationName)
    local animation = MNTBodyAnimationData[body].animations[animationName]
    return { { animation.name, animation.ms } }
end
--- Adds to a set of animations the own ones of every small body.
---@param animations table changed in place
---@param maleName string
---@param femaleName string
---@return table animations the same table
local function AddOwnAnimations(animations, maleName, femaleName)
    for _, body in ipairs({ "GNO_M", "DWR_M", "HFL_M" }) do animations[body] = OwnAnimation(body, maleName) end
    for _, body in ipairs({ "GNO_F", "DWR_F", "HFL_F" }) do animations[body] = OwnAnimation(body, femaleName) end
    return animations
end
local PET_DOG_ANIMATION = { { "CUST_WRLD_PettingDog_01_16643fb5-0e32-4438-a6ba-07c1ea9b4cd8", 9700 } }
local ANIMATIONS = {
    petCub = AddOwnAnimations({ M = PET_DOG_ANIMATION, F = PET_DOG_ANIMATION, DGB_F = PET_DOG_ANIMATION,
                       creature = { "IDLE_Random_Peace_03_1c364663-4698-4f11-a39a-85833e4d0d75", 0 } }, "PettingDog", "PettingDog"),
    pet = AddOwnAnimations({ M = { { "UTIL_Animal_Petting_01_High_e7b810df-cc67-46a3-b2dc-f87bcdd2c896", 5970 } },
                  F = { { "CUST_PettingOx_01_504cd5df-a26e-4813-a4e2-f048734bfe30", 17900 } },
                  DGB_F = { { "UTIL_Animal_Petting_01_High_e7b810df-cc67-46a3-b2dc-f87bcdd2c896", 5970 } },
                  creature = { "IDLE_Random_Peace_03_1c364663-4698-4f11-a39a-85833e4d0d75", 0 } }, "Petting_High", "PettingOx"),
    feed = AddOwnAnimations({ M = { { "CUST_Barricade_Give_01_1a30749f-a2fa-46d5-b161-eeac5472d4c6", 4430 } },
                  F = { { "CUST_Drop_Cargo_01_99c77bb0-525d-450a-90cb-92e86a69a545", 8000 } },
                  DGB_F = { { "CUST_Drop_Cargo_01_99c77bb0-525d-450a-90cb-92e86a69a545", 8000 } },
                  -- UTIL_Eat_01: every raised mount has it except the panther-based ones; the sabre-tooth and the
                  -- griffin are in CREATURE_OWN_ANIMATIONS
                  creature = { "UTIL_Eat_01_88e837ec-7a04-44d2-b1ce-35d083c5390a", 2000 } }, "Barricade_Give", "Drop_Cargo"),
    mount = { all = JUMP_ANIMATION },
    saddlebags = { all = { LOOT_ANIMATION } },
}

MNTRaisingAnimations.arrivalHandlers = {}   ---@type table<string, fun()> [arrival event] = function that carries on

-- Body of the character: from the race tags, the sex (FEMALE) and the strong body shape
local RACE_CODES = { HUMAN = "HUM", ELF = "HUM", DROW = "HUM", HALFELF = "HUM", TIEFLING = "HUM", GITHYANKI = "HUM",
                HALFORC = "HRC", DRAGONBORN = "DGB", DWARF = "DWR", GNOME = "GNO", HALFLING = "HFL" }
--- Body of a character, to choose its animations.
---@param character GUIDSTRING?
---@return MNT.BodyKey body "HUM_M" when nothing is known
function MNTRaisingAnimations.GetBodyOf(character)
    local race = nil
    local entity = character ~= nil and Ext.Entity.Get(character) or nil
    if entity == nil then return "HUM_M" end
    for _, tagUuid in pairs(entity.Tag and entity.Tag.Tags or {}) do
        local tag = Ext.StaticData.Get(tagUuid, "Tag") --[[@as ResourceTag?]]
        if tag and tag.Name then
            local tagName = string.upper(tag.Name):gsub("^REALLY_", "")
            if RACE_CODES[tagName] and (race == nil or race == "HUM") then race = RACE_CODES[tagName] end
        end
    end
    local sex = Osi.IsTagged(character, FEMALE_TAG) == 1 and "F" or "M"
    local creation = entity.CharacterCreationStats
    local isStrong = creation ~= nil and creation.BodyShape == 1 and (race == "HUM" or race == nil)
    return (race or "HUM") .. "_" .. sex .. (isStrong and "S" or "")
end

--- Steps of an animation for a body.
---@param animation table entry of ANIMATIONS
---@param body MNT.BodyKey
---@return MNT.AnimationStep[]? steps
---@return string group for the log
local function PickAnimation(animation, body)
    if animation.all then return animation.all, "all" end
    -- a small body plays the mod's own keys: they are linked again first, in case the game reloaded its animation sets
    -- (Shared/BodyAnimations.lua logs an ERROR if they cannot be linked)
    if MNTBodyAnimationData[body] then MNTBodyAnimations.Link(body) end
    local group = ANIMATION_GROUP[body]
    return group and animation[group] or nil, group or "no group"
end

-- Mount animations of one particular creature (instead of animation.creature): [mount key][animation id] =
-- { { animation, ms }, … }. Allosaurus: the dilophosaurus has no IDLE_Random_Peace_03, so when it is petted it plays
-- its leaving-stealth animation (STAT_Sneak_Peace_01_End, which carries the Awake voice of the template) and then its
-- random idle IDLE_Random_Peace_01 (keys of its DILOPHOSAURUS animation set)
local ALLOSAURUS_PET = { { "STAT_Sneak_Peace_01_End_fc43a390-269b-4207-a7fc-fc6b015eeb11", 1400 },
              { "IDLE_Random_Peace_01_b5d99946-0646-4bdd-88a0-9604872a0dd9", 0 } }
-- the panther-based ones (sabre-tooth, griffin) have no eating animation at all: their random idle
local PANTHER_EAT = { { "IDLE_Random_Peace_03_1c364663-4698-4f11-a39a-85833e4d0d75", 0 } }
local CREATURE_OWN_ANIMATIONS = { Alosaurio = { pet = ALLOSAURUS_PET, petCub = ALLOSAURUS_PET },
                          DientesDeSable = { feed = PANTHER_EAT }, Grifo = { feed = PANTHER_EAT } }

--- Walk up to the mount (when it is far away), face it and play the animation; afterwards, onDone()
---@param character GUIDSTRING
---@param mountGuid GUIDSTRING
---@param animationId "petCub"|"pet"|"feed"|"mount"|"saddlebags"
---@param onDone fun()
function MNTRaisingAnimations.GoAndPlay(character, mountGuid, animationId, onDone)
    --- Faces the mount and plays the animations of both.
    local function Play()
        Osi.SteerTo(character, mountGuid, 0)
        local animation = ANIMATIONS[animationId]
        local body = MNTRaisingAnimations.GetBodyOf(character)
        local steps, group = PickAnimation(animation, body)
        steps = steps or {}
        if #steps == 0 then Log("%s: %s has no animation for the body %s", character, animationId, body) end
        local delay = 0
        for i, step in ipairs(steps) do
            Ext.Timer.WaitFor(math.max(delay, 1), function()
                Osi.PlayAnimation(character, step[1], "")
                Log("%s: animation %s %d/%d (%s/%s, %s): requested", character, animationId, i, #steps, body, tostring(group), step[1])
            end)
            delay = delay + step[2]
        end
        local mountKey = MNTRaising.FindByGuid(mountGuid)
        local ownSteps = mountKey and CREATURE_OWN_ANIMATIONS[mountKey] and CREATURE_OWN_ANIMATIONS[mountKey][animationId]
        if ownSteps then
            local creatureDelay = math.max(animation.creature and animation.creature[2] or 0, 1)   -- the same wait as animation.creature
            for i, step in ipairs(ownSteps) do
                Ext.Timer.WaitFor(creatureDelay, function()
                    if i == 1 then Osi.SteerTo(mountGuid, character, 0) end
                    Osi.PlayAnimation(mountGuid, step[1], "")
                    Log("%s: own animation of %s %d/%d (%s): requested", mountGuid, mountKey, i, #ownSteps, step[1])
                end)
                creatureDelay = creatureDelay + step[2]
            end
        elseif animation.creature then
            Ext.Timer.WaitFor(math.max(animation.creature[2], 1), function()
                Osi.SteerTo(mountGuid, character, 0)
                Osi.PlayAnimation(mountGuid, animation.creature[1], "")
                Log("%s: animation of the mount (%s): requested", mountGuid, animation.creature[1])
            end)
        end
        Ext.Timer.WaitFor(animationId == "mount" and delay or 600, onDone)
    end
    local distance = Osi.GetDistanceTo(character, mountGuid)
    if type(distance) ~= "number" or distance <= NEAR_DISTANCE then
        Play()
        return
    end
    local arrivalEvent = "MNT_Cria_Llega_" .. tostring(Ext.Timer.MonotonicTime())
    local done = false
    --- Carries on once, whether the character arrives or the time runs out.
    local function PlayOnce()
        if done then return end
        done = true
        MNTRaisingAnimations.arrivalHandlers[arrivalEvent] = nil
        Play()
    end
    MNTRaisingAnimations.arrivalHandlers[arrivalEvent] = PlayOnce
    Log("%s walks up to %s (%.1f m)", character, mountGuid, distance)
    Osi.CharacterMoveTo(character, mountGuid, "Run", arrivalEvent)
    Ext.Timer.WaitFor(math.floor(distance * 400) + 2000, PlayOnce)   -- in case the arrival event never comes; only once
end

Ext.Osiris.RegisterListener("EntityEvent", 2, "after", function(_, event)
    local handler = MNTRaisingAnimations.arrivalHandlers[event]
    if handler then handler() end
end)
