-- Mounts of Faerûn, server: the horns. The functions are in MNTRaising because the buttons of the data look for them there.

local MOUNTS = MNTRaisingData.Mounts
local Log = MNTCommon.Logger("Raising")
local GuidOf = MNTCommon.GuidOf

-- Horn: the first time, the mount arrives (young, or at its startLevel; dragons, as adults) and afterwards the horn calls it (dragons too).
-- The character plays the game's horn animation (CUST_PlayingHorn_01, which every playable body has; the horn in the
-- hand is an effect of the animation itself and it sounds at 1.9 s): standing, first the animation and the mount
-- arrives when it sounds (a single wait, not a poll); while riding, without the animation.
-- When the mount is near enough to walk to the character there is no horn animation, only a whistle, so that calling
-- it often is not tiresome: the whistle of the stable groom of the game's posthouse
-- (WYR_Posthouse_EquerryGroom_Whistle, 0.95 s)
local HORN_ANIMATION = "CUST_PlayingHorn_01_6a141d35-effe-4c7f-9585-bb153e4c1230"
local HORN_DELAY = 2000
local WHISTLE_SOUND = "WYR_Posthouse_EquerryGroom_Whistle"

--- What the horn does when it sounds: calls the mount, or brings it for the first time.
---@param character GUIDSTRING
---@param mountKey MNT.MountKey
local function UseHornNow(character, mountKey)
    local savedMount = MNTRaising.savedMounts[mountKey]
    if savedMount and savedMount.guid and Osi.Exists(savedMount.guid) == 1 then
        MNTCalling.CallMount(character, mountKey, "horn")
    elseif savedMount and savedMount.nivel then
        -- it stayed behind in another map: another one just like it (same level and equipment), not a new young one
        savedMount.dueno = character
        if MNTTravel.BringMount(mountKey, savedMount, "horn") then MNTCalling.CallMount(character, mountKey, "horn") end
    else
        MNTCalling.CreateMount(character, mountKey, "horn, first time", MOUNTS[mountKey].startLevel)
    end
end

--- The character sounds a horn.
---@param character GUIDSTRING
---@param mountKey MNT.MountKey
---@return nil
function MNTRaising.UseHorn(character, mountKey)
    local onFoot, distance = MNTCalling.CanComeOnFoot(character, mountKey)
    if onFoot then
        Osi.PlaySound(character, WHISTLE_SOUND)
        Log("%s calls %s (%.1f m away, it comes walking): only the whistle %s, no horn animation", character,
            mountKey, distance, WHISTLE_SOUND)
        return UseHornNow(character, mountKey)
    end
    if MNTSeats.SeatOf(character) ~= nil then
        Log("%s sounds the horn of %s while riding: no animation", character, mountKey)
        return UseHornNow(character, mountKey)
    end
    Osi.PlayAnimation(character, HORN_ANIMATION, "")
    Log("%s sounds the horn of %s: animation requested", character, mountKey)
    Ext.Timer.WaitFor(HORN_DELAY, function() UseHornNow(character, mountKey) end)
end

--- API: the horns that are missing (button "All the horns" of the optional mod): only the horns, nothing else. Sounding
--- one for the first time brings the young mount (dragons arrive as adults). Returns how many were given.
---@param character GUIDSTRING
---@return integer given
function MNTRaising.GiveHorns(character)
    local characterId = GuidOf(character)
    local given, alreadyHad = {}, {}
    local mountKeys = {}
    for mountKey in pairs(MOUNTS) do mountKeys[#mountKeys + 1] = mountKey end
    table.sort(mountKeys)
    for _, mountKey in ipairs(mountKeys) do
        local horn = MOUNTS[mountKey].horn
        if horn then
            if MNTInventory.FindItemIn(characterId, function(itemUuid) return GuidOf(Osi.GetTemplate(itemUuid)) == horn end) == nil then
                Osi.TemplateAddTo(horn, characterId, 1, 1)
                given[#given + 1] = mountKey
            else
                alreadyHad[#alreadyHad + 1] = mountKey
            end
        end
    end
    Log("all the horns: %s receives %s; already had %s", characterId, #given > 0 and table.concat(given, ", ") or "none",
        #alreadyHad > 0 and table.concat(alreadyHad, ", ") or "none")
    return #given
end
