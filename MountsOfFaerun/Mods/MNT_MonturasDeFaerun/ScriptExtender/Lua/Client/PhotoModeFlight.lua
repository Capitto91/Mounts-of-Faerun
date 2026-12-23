-- Mounts of Faerûn, client: flying in photo mode too (without this, a flying mount suddenly stands on the ground in
-- idle when photo mode is entered).
-- Photo mode does not picture the character but a copy (component PhotoModeDummy → character; character.HasDummy → copy)
-- with its own animations. The mod's flight is only animation: the flying status sets a tag (DynamicAnimationTag) that
-- changes the animation set, and the copy does not get it.
-- Why Lua: the copy only exists on the client and statuses do not reach it.
-- What it does, only if the character is flying: 1) sets the tag on the copy and asks to rebuild its animation sets
-- (1 s later the log says whether the copy has the same sets as the character). It never touches the
-- character; 2) with the flight in place the copy kept moving, so it is held still: first with photo mode's own pause
-- (AnimationPaused) and, if it keeps moving or changes pose, by stopping the copy's time (TimeFactor). Each attempt is
-- checked by measuring the pose the blueprint computes.
-- The copy disappears when photo mode is left. No polling: only signals and single waits.
local FLIGHT_TAG = "2f05f704-1fbd-4b5a-9a2b-c90ba8736130"   -- the one of MNT_VOLANDO and MNT_VOLANDO_DRAGON (vol_drac.ETIQUETA)
local FLYING_STATUSES = { MNT_VOLANDO = true, MNT_VOLANDO_DRAGON = true }
local handledCopies = {}   -- copies already handled in this entry into photo mode

local Log = MNTCommon.Logger("Flight in photo mode")

--- Whether an entity carries the tag that changes its animations to the flying ones.
---@param entity EntityHandle
---@return boolean hasTag
---@return integer? tagField second field of the tag, to copy it as it is
local function HasFlightTag(entity)
    local tagsComponent = entity.DynamicAnimationTags
    for _, tagEntry in ipairs(tagsComponent and tagsComponent.Tags or {}) do
        if tostring(tagEntry.Tag) == FLIGHT_TAG then return true, tagEntry.field_10 end
    end
    return false
end

--- Flying status of a character, if it carries one.
---@param entity EntityHandle
---@return string? status
local function FindFlyingStatus(entity)
    local statusContainer = entity.StatusContainer
    for _, statusName in pairs(statusContainer and statusContainer.Statuses or {}) do
        if FLYING_STATUSES[tostring(statusName)] then return tostring(statusName) end
    end
end

--- The loaded animation sets, in order: { {Resource, Slot, Type, Dynamic}, ... }
---@param entity EntityHandle
---@return MNT.AnimationSetEntry[] sets
local function GetAnimationSets(entity)
    local sets = {}
    for _, entry in ipairs(entity.AnimationSet and entity.AnimationSet.Entries or {}) do
        sets[#sets + 1] = { Resource = entry.Resource, Slot = entry.Slot, Type = entry.Type, Dynamic = entry.Dynamic }
    end
    return sets
end

--- Is the copy missing any set that the character does have?
---@param originalSets MNT.AnimationSetEntry[]
---@param copySets MNT.AnimationSetEntry[]
---@return MNT.AnimationSetEntry[] missing
local function FindMissingSets(originalSets, copySets)
    local present = {}
    for _, entry in ipairs(copySets) do present[tostring(entry.Resource) .. "/" .. tostring(entry.Slot)] = true end
    local missing = {}
    for _, entry in ipairs(originalSets) do
        if not present[tostring(entry.Resource) .. "/" .. tostring(entry.Slot)] then missing[#missing + 1] = entry end
    end
    return missing
end

--- Asks the game to rebuild the animation sets of the copy.
---@param copy EntityHandle
local function RequestSetUpdate(copy)
    if not copy.AnimationSetUpdateRequest then copy:CreateComponent("AnimationSetUpdateRequest") end
end

-- Where the mount's back, the rider's hand and the rider's elbow are in the copy (blueprint globals of
-- blueprint_cap.DIAG_GENET)
local PROBE_VARIABLES = { "MNT_DiagGenet_Esquena", "MNT_DiagGenet_Root_M", "MNT_DiagGenet_Wrist_R", "MNT_DiagGenet_Elbow_L" }
--- Reads those points of the copy.
---@param copy EntityHandle
---@return number[]? coordinates x, y, z of each point; nil when the copy is not a mount
local function ReadPose(copy)
    local blueprintComponent = copy.AnimationBlueprint
    local instance = blueprintComponent and blueprintComponent.Instance
    ---@cast blueprintComponent AnimationBlueprintComponent only read when it has an instance
    local blueprint = instance and (instance.Parent or blueprintComponent.Blueprint)
    if not blueprint then return nil end
    ---@cast instance GnGenomeBlueprintInstance the blueprint was read from it
    local indexByName = {}
    for _, variable in pairs(blueprint.Variables) do indexByName[tostring(variable.Name)] = variable.Index end
    local coordinates = {}
    for _, variableName in ipairs(PROBE_VARIABLES) do
        local index = indexByName[variableName]
        local value = index ~= nil and instance.Variables[index + 1] ---@type any
        if type(value) == "userdata" and value.Value ~= nil then value = value.Value end
        if not value then return nil end
        for i = 1, 3 do coordinates[#coordinates + 1] = value[i] end
    end
    return coordinates
end

--- How far the point that moved the most has moved (m)
---@param firstPose number[]
---@param secondPose number[]
---@return number metres
local function MeasureDisplacement(firstPose, secondPose)
    local largest = 0
    for i = 1, #firstPose, 3 do
        local distance = ((firstPose[i] - secondPose[i]) ^ 2 + (firstPose[i + 1] - secondPose[i + 1]) ^ 2 + (firstPose[i + 2] - secondPose[i + 2]) ^ 2) ^ 0.5
        if distance > largest then largest = distance end
    end
    return largest
end

local IsCopyAlive
local STILL_LIMIT, POSE_JUMP_LIMIT = 0.003, 0.8   -- m: moving less than this = at rest; jumping more than this = another pose

--- Measures the copy twice (0.4 s apart) and calls callback(movement, pose); without a measure, callback(nil)
---@param character EntityHandle
---@param copy EntityHandle
---@param callback fun(movement: number?, pose: number[]?)
local function MeasureMovement(character, copy, callback)
    local firstPose = ReadPose(copy)
    Ext.Timer.WaitFor(400, function()
        if not IsCopyAlive(character, copy) then return end
        local secondPose = ReadPose(copy)
        if firstPose and secondPose then callback(MeasureDisplacement(firstPose, secondPose), secondPose) else callback(nil, nil) end
    end)
end

--- Stops the copy's time. When a pose is chosen in the photo mode menu, time runs again (otherwise the pose would not change)
---@param copy EntityHandle
local function StopTime(copy)
    local timeFactor = copy.TimeFactor or copy:CreateComponent("TimeFactor") or copy.TimeFactor
    timeFactor.Value = 0
    local dummyState = copy.DummyAnimationState and copy.DummyAnimationState.State
    local pose = dummyState and tostring(dummyState.Pose)
    -- The Script Extender has no change events for DummyAnimationState ("No replication events are available"): without
    -- the event, the copy stays stopped until photo mode is left
    -- guarded: the Script Extender (v33) has no change events for this component and raises an error; kept for a version that has them
    local subscribed, subscribeError = pcall(Ext.Entity.OnChange, "DummyAnimationState", function(entity)
        if entity ~= copy or not copy.TimeFactor or copy.TimeFactor.Value ~= 0 then return end
        if tostring(entity.DummyAnimationState.State.Pose) == pose then return end
        copy.TimeFactor.Value = 1
        Log("pose chosen in the menu: the copy's time runs again")
    end, copy)
    if not subscribed then Log("no pose change event (%s): the copy stays stopped until photo mode is left", tostring(subscribeError)) end
end

--- Keeps the flying copy at rest: first with the pause of photo mode and, when that is not enough, stopping its time.
---@param character EntityHandle
---@param copy EntityHandle
local function HoldStill(character, copy)
    MeasureMovement(character, copy, function(movement, poseBefore)
        Log("flying copy: it moves %s m in 0.4 s", movement and string.format("%.4f", movement) or "?")
        if movement and movement < STILL_LIMIT then return Log("it is already at rest") end
        local dummyAnimation = copy.DummyAnimationState
        if not dummyAnimation or not poseBefore then return StopTime(copy) end
        local previousState = tostring(dummyAnimation.State.PhotoModeState)
        dummyAnimation.State.PhotoModeState = "AnimationPaused"
        copy:MarkChanged("DummyAnimationState")
        Ext.Timer.WaitFor(500, function()
            if not IsCopyAlive(character, copy) then return end
            MeasureMovement(character, copy, function(pausedMovement, poseNow)
                local jump = poseNow and MeasureDisplacement(poseBefore, poseNow)
                Log("photo mode pause: it moves %s m in 0.4 s; compared with before, %s m", pausedMovement and string.format("%.4f", pausedMovement) or "?",
                    jump and string.format("%.2f", jump) or "?")
                if pausedMovement and pausedMovement < STILL_LIMIT and jump < POSE_JUMP_LIMIT then return Log("copy AT REST with the photo mode pause") end
                copy.DummyAnimationState.State.PhotoModeState = previousState
                copy:MarkChanged("DummyAnimationState")
                Ext.Timer.WaitFor(500, function()
                    if IsCopyAlive(character, copy) then StopTime(copy) end
                end)
            end)
        end)
    end)
end

--- The copy is still alive and it is this character's copy
---@param character EntityHandle
---@param copy EntityHandle
---@return boolean alive
IsCopyAlive = function(character, copy)
    -- guarded: the copy is destroyed when the player leaves photo mode, and reading a destroyed entity raises an error
    local ok, alive = pcall(function()
        return character.HasDummy ~= nil and character.HasDummy.Entity == copy and copy.AnimationSet ~= nil
    end)
    return ok and alive
end

--- Gives the photo mode copy of a flying character its flying animations and holds it still.
---@param character EntityHandle?
local function PrepareCopy(character)
    local copy = character and character.HasDummy and character.HasDummy.Entity
    if not copy then return end   -- it does not exist yet: the HasDummy signal picks it up
    ---@cast character EntityHandle it has a copy, so it exists
    local copyKey = tostring(copy)
    if handledCopies[copyKey] then return end
    local hasTag, tagField = HasFlightTag(character)
    local flyingStatus = FindFlyingStatus(character)
    handledCopies[copyKey] = true
    if not hasTag and not flyingStatus then return end
    Log("the character is flying (status %s, tag %s): its copy is prepared", tostring(flyingStatus), tostring(hasTag))
    -- 1) the flight tag, as the status sets it
    -- guarded: creates and writes a component on the game's photo-mode copy; if the game refuses, the check below still runs
    MNTCommon.Try("the tag", function()
        if HasFlightTag(copy) then return end
        local newTags = copy.DynamicAnimationTags or copy:CreateComponent("DynamicAnimationTags")
        newTags = newTags or copy.DynamicAnimationTags
        newTags.Tags[#newTags.Tags + 1] = { Tag = FLIGHT_TAG, field_10 = tagField or 0 }
        RequestSetUpdate(copy)
    end)
    Ext.Timer.WaitFor(1000, function()
        if not IsCopyAlive(character, copy) then return Log("the copy is gone (photo mode was left)") end
        local missingSets = FindMissingSets(GetAnimationSets(character), GetAnimationSets(copy))
        if #missingSets > 0 then
            return Log("ERROR: the copy lacks %d animation sets of the flying character: it is left as the game shows it", #missingSets)
        end
        Log("the copy has the flight animation sets")
        -- 2) held still
        HoldStill(character, copy)
    end)
end

Ext.Entity.OnCreateDeferred("PhotoModeDummy", function(dummy)
    PrepareCopy(dummy.PhotoModeDummy and dummy.PhotoModeDummy.Entity)
end)

-- Copies are also used outside photo mode (cinematics): only those of a character with a PhotoModeDummy count
Ext.Entity.OnCreateDeferred("HasDummy", function(character)
    for _, dummy in ipairs(Ext.Entity.GetAllEntitiesWithComponent("PhotoModeDummy")) do
        if dummy.PhotoModeDummy.Entity == character then return PrepareCopy(character) end
    end
end)

Ext.Entity.OnDestroyDeferred("HasDummy", function() handledCopies = {} end)
