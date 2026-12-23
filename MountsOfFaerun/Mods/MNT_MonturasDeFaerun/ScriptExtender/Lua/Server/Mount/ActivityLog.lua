-- Mounts of Faerûn, server: log of the mounts' abilities (who, whom and what).

local Log = MNTCommon.Logger("", true)

-- log of the mounts' abilities: who, whom and what
local MOUNT_BY_ABILITY = {}
for mountKey, spells in pairs(MNTMountData.Abilities or {}) do
    for _, spell in ipairs(spells) do MOUNT_BY_ABILITY[spell] = mountKey end
end
Ext.Osiris.RegisterListener("UsingSpellOnTarget", 6, "after", function(caster, target, spell, _, _, _)
    if MOUNT_BY_ABILITY[spell] then
        local riding = MNTSeats.SeatOf(caster)
        Log("ability: %s (mounted on %s) uses %s on %s; the animation is the mount's", caster,
            riding and riding.mount or "nothing", spell, target)
    end
end)
Ext.Osiris.RegisterListener("UsingSpellAtPosition", 8, "after", function(caster, x, y, z, spell, _, _, _)
    if MOUNT_BY_ABILITY[spell] then
        local riding = MNTSeats.SeatOf(caster)
        Log("ability: %s (mounted on %s) uses %s at the point %.1f %.1f %.1f", caster, riding and riding.mount or "nothing",
            spell, x, y, z)
    end
end)

-- the end of a mount ability, and the griffon's flight to a point (its mount status gives it with UnlockSpell)
Ext.Osiris.RegisterListener("CastedSpell", 5, "after", function(caster, spell, _, _, _)
    if MOUNT_BY_ABILITY[spell] then
        Log("ability: %s has finished %s", caster, spell)
    elseif string.find(spell, "^Projectile_Fly") then
        local riding = MNTSeats.SeatOf(caster)
        if riding then
            Log("%s flies mounted on %s (%s, seat %s %d)", caster, riding.mount, spell, riding.body, riding.seat)
        end
    end
end)
