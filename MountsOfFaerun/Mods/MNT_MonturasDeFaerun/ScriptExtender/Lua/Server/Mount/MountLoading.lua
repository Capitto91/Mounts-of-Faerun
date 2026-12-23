-- Mounts of Faerûn, server: a game is loaded, or the level changes: whoever is still mounted gets the visual redone.

local Log = MNTCommon.Logger("", true)
local PartyMembers = MNTCommon.PartyMembers

-- The seat's visual goes back to its default when a game is loaded: the appearance is copied again
Ext.Osiris.RegisterListener("LevelGameplayStarted", 2, "after", function(_, _)
    for _, member in ipairs(PartyMembers()) do
        local riding = MNTSeats.SeatOf(member)
        if riding then
            Log("%s is still mounted on %s after loading; the appearance is copied again", member, riding.mount)
            MNTMounting.RequestAppearance(member, riding.mount, { [riding.body] = riding.seat }, true)
        end
    end
end)
