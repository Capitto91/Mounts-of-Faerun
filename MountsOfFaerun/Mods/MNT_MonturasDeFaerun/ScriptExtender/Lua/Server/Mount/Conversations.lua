-- Mounts of Faerûn, server: whoever talks while riding gets off, and climbs back when the conversation ends.
MNTConversations = {}

local Log = MNTCommon.Logger("", true)
local GuidOf, IsInCamp, StoryFacts, StoryHas = MNTCommon.GuidOf, MNTCommon.IsInCamp, MNTCommon.StoryFacts, MNTCommon.StoryHas

-- Dialogs: the seat status does not carry SG_DropForNonMutingDialog (the game treats it as «cannot talk»: mounted
-- companions made no comments and joined no party conversations). Instead, in a real dialog (not an automated one:
-- comments are automated and are said while mounted) whoever is mounted climbs off when joining and climbs back onto
-- the same seat when it ends. No mount/dismount events for other mods; everything goes to the log.
MNTConversations.inDialog = {}   ---@type table<GUIDSTRING, MNT.DialogRider?> [GuidOf(guid)]: who is on foot while a dialog lasts
-- (key: only the GUID; cutscenes give «fd3db157-…» and StatusRemoved gives «Elves_…_fd3db157-…»: with the whole
-- key the entry was not found, it counted as a real dismount and the raised mount appeared next to the character)
-- The transformation takes a while to be undone in the client and the dialog camera is already in place, so the
-- character was seen mounted. Fade to black when joining the dialog; it is lifted after FADE_HOLD ms, or when the
-- dialog ends if that comes first
local FADE_HOLD = 2500                 -- ms in black
local FADE_OUT_SECONDS = 0.1           -- s until black
local FADE_IN_SECONDS = 0.4            -- s from black to the picture
local fades = {}                       -- [instance] = { id, actor }

-- Conversations. The seat status does not carry the group (never muted) and only the WAIT of the game is used: right before a
-- real conversation starts (QRY_DropMutingStatussesAndWait: the game has already decided to start it) whoever talks
-- while mounted loses the status and gets a muting fact with a dummy status (ON_FOOT_WAIT_STATUS); the game reserves
-- the speakers and does not start until that fact is gone. The game deletes it by itself when the transformation ends
-- (its ShapeshiftChanged rule drops every muting fact whose status is no longer active) and gives up waiting after
-- 3000 ms. Here it is only cleared, in case it is still there, when the conversation starts or when it turns out that
-- it never will (NO_DIALOG_TIMEOUT).
-- DB_Dialogs_DialogBlockRestoreMutingStatuses: the game does not mount the character again by itself; it is done here
-- when the dialog ends (DialogEnded), with the appearance copied again and without the wild shape sound.
local NULL_GUID = "00000000-0000-0000-0000-000000000000"
local ON_FOOT_WAIT_STATUS = "MNT_ESPERA_A_PIE" -- dummy status of the waiting fact (it does not exist in the stats)
local NO_DIALOG_TIMEOUT = 8000         -- ms: dismounted for a conversation that never started: climbs back onto the mount
local dismounting = {}                 -- [guid] = { mount, body, seat, status, dialog, startTime, waiting }

-- The facts and procedures below are internals of the game's own story (its muting and dialog goals), not public Osiris
-- calls: a game patch or a story mod can rename them or change their columns. That is why each one is used only after
-- asking the story whether it still has it (StoryHas, which writes to the log when it does not).

--- Deletes one row of a fact database of the game's story.
---@param database string
---@param row any[] one value per column
---@return boolean deleted false when the story no longer has that database
local function DeleteFact(database, row)
    if not StoryHas(database, #row) then return false end
    Osi[database]:Delete(table.unpack(row))
    return true
end

--- Writes one row to a fact database of the game's story, when the story still has it.
---@param database string
---@param ... any one value per column
local function WriteFact(database, ...)
    if StoryHas(database, select("#", ...)) then Osi[database](...) end
end

--- Forgets that a status mutes the character, so that it can talk again.
---@param guid GUIDSTRING
---@param status string
---@return integer removedCount
function MNTConversations.Unmute(guid, status)
    local removedCount = 0
    for _, row in ipairs(StoryFacts("DB_CurrentMutingStatuses", guid, status, nil)) do
        if DeleteFact("DB_CurrentMutingStatuses", row) then removedCount = removedCount + 1 end
    end
    if StoryHas("PROC_TryClearMuted", 1) then Osi.PROC_TryClearMuted(guid) end
    return removedCount
end

--- who is dismounting for a conversation: key of `dismounting` and its data (guids arrive with or without a name in front)
---@param guid GUIDSTRING?
---@return GUIDSTRING? key
---@return MNT.DismountingRider? entry
function MNTConversations.FindDismounting(guid)
    local id = GuidOf(guid)
    for key, entry in pairs(dismounting) do
        if key == guid or GuidOf(key) == id then return key, entry end
    end
    return nil, nil
end

--- deletes the waiting fact, in case the game has not deleted it already
---@param key GUIDSTRING
---@param reason string for the log
local function ReleaseWait(key, reason)
    local entry = dismounting[key]
    if not entry or not entry.waiting then return end
    entry.waiting = false
    local removedCount = MNTConversations.Unmute(key, ON_FOOT_WAIT_STATUS)
    Log("conversation %s: %s can start now (%s); %d waiting facts removed", tostring(entry.dialog), key, reason,
        removedCount)
end

--- A real conversation is about to start: whoever talks while riding gets off, and the game waits until the
--- transformation has ended.
---@param dialog string
---@param ... string speakers
local function BeforeConversation(dialog, ...)
    if dialog == nil or Osi.DialogIsAutomated(dialog) ~= 0 then return end
    local dismounted, blocked = {}, {}
    for i, speaker in ipairs({ ... }) do
        if i <= 6 and type(speaker) == "string" and speaker ~= "" and not speaker:find(NULL_GUID, 1, true)
            and not MNTConversations.FindDismounting(speaker) then
            local riding = MNTSeats.SeatOf(speaker)
            if riding then
                dismounting[speaker] = { mount = riding.mount, body = riding.body, seat = riding.seat,
                    status = riding.status, dialog = dialog, startTime = Ext.Timer.MonotonicTime(), waiting = true }
                WriteFact("DB_CurrentMutingStatuses", speaker, ON_FOOT_WAIT_STATUS, speaker)
                if #StoryFacts("DB_Dialogs_DialogBlockRestoreMutingStatuses", dialog, speaker) == 0 then
                    WriteFact("DB_Dialogs_DialogBlockRestoreMutingStatuses", dialog, speaker)
                    blocked[#blocked + 1] = speaker
                end
                Osi.RemoveStatus(speaker, riding.status)
                dismounted[#dismounted + 1] = speaker .. " (" .. riding.status .. ")"
            end
        end
    end
    if #dismounted == 0 then return end
    local existing = StoryFacts("DB_DropMutingStatussesDialog", dialog)
    local isNewDialog = #existing == 0
    if isNewDialog then WriteFact("DB_DropMutingStatussesDialog", dialog) end
    Log("conversation %s: before it starts %s dismounts; the game waits until the transformation has ended",
        tostring(dialog), table.concat(dismounted, ", "))
    Ext.Timer.WaitFor(NO_DIALOG_TIMEOUT, function()
        if isNewDialog then DeleteFact("DB_DropMutingStatussesDialog", { dialog }) end
        for _, speaker in ipairs(blocked) do
            DeleteFact("DB_Dialogs_DialogBlockRestoreMutingStatuses", { dialog, speaker })
        end
        for key, entry in pairs(dismounting) do
            if entry.dialog == dialog and Ext.Timer.MonotonicTime() - entry.startTime >= NO_DIALOG_TIMEOUT - 100 then
                ReleaseWait(key, "the conversation has not started")
                dismounting[key] = nil
                Log("conversation %s: not started after %d ms; %s climbs back onto %s", tostring(dialog),
                    NO_DIALOG_TIMEOUT, key, entry.mount)
                local returnEntry = { mount = entry.mount, body = entry.body, seat = entry.seat, dialog = dialog,
                    returning = true }
                MNTConversations.inDialog[GuidOf(key)] = returnEntry
                MNTMounting.RequestAppearance(key, entry.mount, { [entry.body] = entry.seat }, false)
                Ext.Timer.WaitFor(MNTMounting.CLIENT_TIMEOUT + 1000, function()
                    if MNTConversations.inDialog[GuidOf(key)] == returnEntry then MNTConversations.inDialog[GuidOf(key)] = nil end
                end)
            end
        end
    end)
end

-- An internal query of the game's story. Listening to one the story no longer has raises no error: the Script Extender
-- itself writes "Couldn't register Osiris subscriber … Symbol not found in story" to the log and the rest goes on.
Ext.Osiris.RegisterListener("QRY_DropMutingStatussesAndWait", 8, "before", BeforeConversation)

--- lifts the fade to black of a dialog (only once)
---@param instance integer
---@param reason string for the log
local function ClearDialogFade(instance, reason)
    local fade = fades[instance]
    if fade == nil then return end
    fades[instance] = nil
    Osi.ClearScreenFade(fade.actor, FADE_IN_SECONDS, fade.id, 0)
    Log("dialog %s: fade lifted (%s)", tostring(instance), reason)
end

--- Fallback: the character dismounts now, with a fade to black, while the conversation (instance) lasts; when it ends
--- the character climbs back onto the mount (DialogEnded), except in the camp
---@param dialog string
---@param instance integer
---@param actor GUIDSTRING
---@param reason string for the log
---@return boolean dismounted
local function DismountForDialog(dialog, instance, actor, reason)
    local riding = MNTSeats.SeatOf(actor)
    if not riding or MNTConversations.inDialog[GuidOf(actor)] or MNTConversations.FindDismounting(actor) then
        return false
    end
    MNTConversations.inDialog[GuidOf(actor)] = { mount = riding.mount, body = riding.body, seat = riding.seat, dialog = dialog,
        instance = instance }
    Log("dialog %s (instance %s): %s dismounts from %s (%s seat %d) while it lasts (%s)", tostring(dialog),
        tostring(instance), actor, riding.mount, riding.body, riding.seat, reason)
    local fade = fades[instance]
    if fade == nil then
        fade = { id = "MNT_Dialogo_" .. tostring(instance), actor = actor }
        fades[instance] = fade
        Osi.ScreenFadeTo(actor, FADE_OUT_SECONDS, 0, fade.id)
        Log("dialog %s: fade to black %s (requested)", tostring(instance), fade.id)
        Ext.Timer.WaitFor(FADE_HOLD, function() ClearDialogFade(instance, "hold time over") end)
    end
    Osi.RemoveStatus(actor, riding.status)
    return true
end

-- Cutscenes that start by themselves (riding along, a cutscene begins without having gone to talk to anyone, e.g. the
-- first night in the camp: the character appeared mounted in it). They are automated dialogs, which DialogActorJoined
-- skips so as not to dismount for every comment of a companion; only cutscenes have a timeline: when their
-- SyncedTimelineControl is created (server), the mounted players of that conversation dismount as in the fallback.

--- Players that take part in a dialogue.
---@param instance integer
---@return GUIDSTRING[] players
local function ListPlayersOf(instance)
    local players = {}
    if type(instance) ~= "number" then return players end
    local count = Osi.DialogGetNumberOfInvolvedPlayers(instance)
    for i = 1, (type(count) == "number" and count or 0) do
        local player = Osi.DialogGetInvolvedPlayer(instance, i)
        if player then players[#players + 1] = player end
    end
    return players
end

do
    -- guarded: subscribed while this file loads; a Script Extender without this component would otherwise lose the whole file
    local ok, err = pcall(Ext.Entity.OnCreateDeferred, "SyncedTimelineControl", function(entity)
        local control = entity.SyncedTimelineControl
        local instance = control and control.DialogInstanceId
        if instance == nil then return end
        local mounted = {}
        for _, player in ipairs(ListPlayersOf(instance)) do
            if MNTSeats.SeatOf(player) then mounted[#mounted + 1] = player end
        end
        if #mounted == 0 then return end
        local dismountedNow = {}
        for _, player in ipairs(mounted) do
            if DismountForDialog("cutscene", instance, player, "cutscene: its timeline has been created") then
                dismountedNow[#dismountedNow + 1] = player
            end
        end
        Log("cutscene (instance %s): mounted players %s; dismounting now %s", tostring(instance),
            table.concat(mounted, ", "),
            #dismountedNow > 0 and table.concat(dismountedNow, ", ") or "none (they were already dismounting)")
    end)
    Log("cutscenes that start by themselves: listener of SyncedTimelineControl %s",
        ok and "set" or ("FAILED: " .. tostring(err)))
end

Ext.Osiris.RegisterListener("DialogActorJoined", 4, "after", function(dialog, instance, actor, _)
    -- automated dialogs (comments, and cutscenes, which dismount through their timeline) are said while mounted
    if Osi.DialogIsAutomated(dialog) ~= 0 or MNTConversations.inDialog[GuidOf(actor)] then
        return
    end
    local key, entry = MNTConversations.FindDismounting(actor)
    if entry then
        ---@cast key GUIDSTRING it comes with the entry
        -- already dismounted before it started (BeforeConversation): only noted down to climb back when it ends
        ReleaseWait(key, "the conversation has already started")
        dismounting[key] = nil
        MNTConversations.inDialog[GuidOf(actor)] = { mount = entry.mount, body = entry.body, seat = entry.seat, dialog = dialog,
            instance = instance }
        Log("dialog %s (instance %s): %s dismounted from %s before it started (status %s); climbs back when it ends",
            tostring(dialog), tostring(instance), actor, entry.mount, entry.status)
        return
    end
    -- fallback (a conversation that did not go through the game's wait): dismounts now, with a fade to black
    DismountForDialog(dialog, instance, actor, "fallback")
end)

--- A dialog has ended: whoever got off for it climbs back onto the same seat (in the camp, stays on foot).
--- Behaviour dialogs (digging up a mound with a shovel: the game's __GLO_Shovel starts one with a timeline, so the
--- character gets off as in a cutscene) end with AutomatedDialogEnded and not with DialogEnded: both arrive here, and
--- an entry is handled only once (`returning`).
---@param dialog string
---@param instance integer
---@param eventName string for the log
local function OnDialogEnded(dialog, instance, eventName)
    ClearDialogFade(instance, "dialog ended")
    for actor, entry in pairs(MNTConversations.inDialog) do
        if entry.instance == instance and not entry.returning then
            Log("dialog %s (instance %s): %s", tostring(dialog), tostring(instance), eventName)
        end
        if entry.instance == instance and not entry.returning and IsInCamp(actor) then
            -- no mounting in the camp: the character stays standing and the mount appears there (Raising/Riding.lua)
            MNTConversations.inDialog[GuidOf(actor)] = nil
            Log("dialog %s (instance %s) ended in the camp: %s does not climb back onto %s; dismounted",
                tostring(dialog), tostring(instance), actor, entry.mount)
            MNTMounting.Emit("Dismounted", actor, entry.mount, entry.body)
        elseif entry.instance == instance and not entry.returning then
            entry.returning = true
            Log("dialog %s (instance %s) ended: %s climbs back onto %s (%s seat %d)", tostring(dialog),
                tostring(instance), actor, entry.mount, entry.body, entry.seat)
            MNTMounting.RequestAppearance(actor, entry.mount, { [entry.body] = entry.seat }, false)
            -- if the client does not answer, the entry is forgotten
            Ext.Timer.WaitFor(MNTMounting.CLIENT_TIMEOUT + 1000, function()
                if MNTConversations.inDialog[GuidOf(actor)] == entry then
                    MNTConversations.inDialog[GuidOf(actor)] = nil
                    Log("%s has not climbed back onto %s after the dialog", actor, entry.mount)
                end
            end)
        end
    end
end

Ext.Osiris.RegisterListener("DialogEnded", 2, "after", function(dialog, instance)
    OnDialogEnded(dialog, instance, "DialogEnded")
end)
Ext.Osiris.RegisterListener("AutomatedDialogEnded", 2, "after", function(dialog, instance)
    OnDialogEnded(dialog, instance, "AutomatedDialogEnded")
end)

--- Forgets that a character is on foot for a dialog (the horn frees a mount whose rider is on foot outside any dialog).
---@param guid GUIDSTRING
---@return boolean forgotten
function MNTConversations.Forget(guid)
    local id = GuidOf(guid)
    if id == nil or MNTConversations.inDialog[id] == nil then return false end
    MNTConversations.inDialog[id] = nil
    return true
end
