-- Mounts of Faerûn: flight (the griffon with the armour, and the dragons). The mechanics are stats (cria.py: MNT_Volar,
-- MNT_Aterrar, MNT_EN_TIERRA, MNT_VOLANDO). Here, only two things the stats cannot do:
-- 1) the log of every change (who, which status and why);
-- 2) Land takes the hotbar slot of Fly (and the other way round), and the flight to a point takes the next one.
-- The dragons have their own set (FLIGHT.Dragon: MNT_Volar_Dragon, MNT_VOLANDO_DRAGON...), with the animations of the
-- skeletal dragon and the flight animation set, and without the game's flight to a point (they fly with their own,
-- MNT_<Dragon>_Target_Fly_Dragon: otherwise they had two identical abilities); the rest is the same.
local FLIGHT = MNTRaisingData.Flight
local VARIANTS = { { GroundedStatus = FLIGHT.GroundedStatus, FlyingStatus = FLIGHT.FlyingStatus, FlySpell = FLIGHT.FlySpell, LandSpell = FLIGHT.LandSpell, FlyToPointSpell = FLIGHT.FlyToPointSpell, label = "" },
                   { GroundedStatus = FLIGHT.Dragon.GroundedStatus, FlyingStatus = FLIGHT.Dragon.FlyingStatus, FlySpell = FLIGHT.Dragon.FlySpell, LandSpell = FLIGHT.Dragon.LandSpell,
                     label = " (dragon)" } }

--- The variant (griffon or dragon) a flight status belongs to, and whether it is the flying one
---@param status string
---@return MNT.FlightVariant? variant
---@return boolean? isFlying
local function FindVariant(status)
    for _, variant in ipairs(VARIANTS) do
        if status == variant.FlyingStatus then return variant, true end
        if status == variant.GroundedStatus then return variant, false end
    end
end

local Log = MNTCommon.Logger("Flight")
local GuidOf = MNTCommon.GuidOf

Ext.Osiris.RegisterListener("StatusApplied", 4, "after", function(target, status, cause, _)
    local variant, isFlying = FindVariant(status)
    if not variant then return end
    local character = GuidOf(target)
    Log("%s%s: %s (cause %s)", isFlying and "TAKES OFF" or "on the ground", variant.label, character, tostring(cause))
    -- the UnlockSpell of the status reaches the spellbook a moment later: a single wait, not polling
    Ext.Timer.WaitFor(400, function()
        if isFlying then
            MNTHotbar.Replace(character, variant.FlySpell, variant.LandSpell)
            if variant.FlyToPointSpell then MNTHotbar.Add(character, { variant.FlyToPointSpell }) end
        else
            MNTHotbar.Replace(character, variant.LandSpell, variant.FlySpell)
        end
    end)
end)

Ext.Osiris.RegisterListener("StatusRemoved", 4, "after", function(target, status, cause, _)
    if not FindVariant(status) then return end
    Log("%s removed from %s (cause %s)", status, GuidOf(target), tostring(cause))
end)
