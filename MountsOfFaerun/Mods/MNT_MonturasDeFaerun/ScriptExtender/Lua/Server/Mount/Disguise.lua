-- Mounts of Faerûn, server: disguises (Disguise Self, the Hat of Disguise, Alter Self…: statuses of the group SG_Disguise).
-- A disguise is a transformation like the seat of a mount (both POLYMORPHED), and the two do not mix (a player, 2026-12-20):
-- disguised, the character could not mount; disguising while mounted replaced the mount and it became invisible.
-- Mounting removes the disguise first; disguising while mounted dismounts (the disguise is kept, not blocked: the spell
-- slot is already spent). Lua because the game's disguise statuses cannot know about the mount without overriding them.
MNTDisguise = {}

local Log = MNTCommon.Logger("disguise", true)

local DISGUISE_GROUP = "SG_Disguise"
local SETTLE_DELAY = 300   -- ms for the character's own body to come back before the client reads it (as REAPPLY_DELAY)

--- Tells whether the character wears a disguise.
---@param character GUIDSTRING
---@return boolean disguised
function MNTDisguise.IsDisguised(character)
    return Osi.HasActiveStatusWithGroup(character, DISGUISE_GROUP) == 1
end

--- Removes the disguise, if there is one, and then goes on (at once when there is none).
---@param character GUIDSTRING
---@param reason string what is being done, for the log
---@param continuation fun()
function MNTDisguise.RemoveThen(character, reason, continuation)
    if not MNTDisguise.IsDisguised(character) then
        continuation()
        return
    end
    Log("%s is disguised: the disguise is removed before %s", character, reason)
    Osi.RemoveStatusesWithGroup(character, DISGUISE_GROUP, character)
    Ext.Timer.WaitFor(SETTLE_DELAY, function()
        Log("%s: disguise still on after removing it: %s", character, tostring(MNTDisguise.IsDisguised(character)))
        continuation()
    end)
end

-- Disguising while mounted: dismount (without the climbing off animation: the disguise has already changed the body)
Ext.Osiris.RegisterListener("StatusApplied", 4, "after", function(object, status, _, _)
    if MNTSeats.byStatus[status] or not MNTDisguise.IsDisguised(object) then return end
    local riding = MNTSeats.SeatOf(object)
    if riding == nil then return end
    Log("%s gets %s while riding %s: dismounts to keep the disguise", object, status, riding.mount)
    MNTMounting.Dismount(object)
    Ext.Timer.WaitFor(SETTLE_DELAY, function()
        Log("%s after dismounting: still mounted %s, disguise %s, %s active %s", object,
            tostring(MNTSeats.SeatOf(object) ~= nil), tostring(MNTDisguise.IsDisguised(object)), status,
            tostring(Osi.HasActiveStatus(object, status) == 1))
    end)
end)
