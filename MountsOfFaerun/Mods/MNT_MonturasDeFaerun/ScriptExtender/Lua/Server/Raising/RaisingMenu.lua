-- Mounts of Faerûn, server: the option clicked in the right-click menu of a raised mount (Client/Menu/MountMenu.lua): Feed,
-- Pet, Saddlebags, Mount, Send to camp and Equip. Each one is in MNTRaising.menuOptions, put there by the file that deals
-- with it; here, "Mount", which is also the left click.

local MOUNTS = MNTRaisingData.Mounts
local Log = MNTCommon.Logger("Raising")
local GuidOf, IsInCamp = MNTCommon.GuidOf, MNTCommon.IsInCamp

--- Menu option "Mount" and left click.
---@param character GUIDSTRING
---@param mountKey MNT.MountKey
---@param savedMount MNT.SavedMount
---@return nil
function MNTRaising.menuOptions.mount(character, mountKey, savedMount)
    if IsInCamp(character) then
        Log("mount: %s is in the camp; mounting is refused there", character)
        MNTRaising.ShowMessage(character, MNTText.Get("no_mounting_in_camp"))
        return
    end
    local isAdult = MOUNTS[mountKey].adult   -- dragons: adults, and they take no saddle
    if savedMount.nivel < 2 and not isAdult then
        MNTRaising.ShowMessage(character, MNTText.Get("too_young"))
        return
    end
    if not isAdult and not (savedMount.equipo and savedMount.equipo.sella) then
        MNTRaising.ShowMessage(character, MNTText.Get("saddle_first"))
        return
    end
    MNTSaddlebags.ReturnBag("mounting")
    --- staysOnStage: with its climbing animation (Server/Mount/MountDismount.lua) the loose mount is hidden when the ridden one comes out
    ---@param staysOnStage boolean
    local function FinishMounting(staysOnStage)
        MNTCalling.StoreOthers(character, mountKey)
        savedMount.fuera = false
        if not staysOnStage then Osi.SetOnStage(savedMount.guid, 0) end
        savedMount.montado = character
        savedMount.dueno = character
        MNTRaising.Save()
        -- the ridden mount carries every piece: it is told which ones must not show (those the raised mount lacks)
        local hiddenParts = {}
        savedMount.equipo = savedMount.equipo or {}
        if not savedMount.equipo.petate then hiddenParts[#hiddenParts + 1] = "_Marfega" end
        if not savedMount.equipo.armadura then
            hiddenParts[#hiddenParts + 1] = "_Armadura_"
            -- the game's own armour (the "Armor" mesh of the wolf, the bear and the boar: MNT_<mount>_<body>_Armor.GR2):
            -- like the loose mount, only with the armour piece, so that it looks the same ridden and loose
            hiddenParts[#hiddenParts + 1] = "_Armor."
        end
        local result = MNTMounting.Mount(character, mountKey, hiddenParts)
        Log("%s mounts %s (%s): %s; pieces that do not show: {%s}", character, mountKey, savedMount.guid, tostring(result),
            table.concat(hiddenParts, ", "))
        if result == false then
            savedMount.montado = nil
            Osi.SetOnStage(savedMount.guid, 1)
            MNTRaising.Save()
        end
        MNTRaising.BroadcastState()
    end
    --- The character did not get to mount: the loose mount is back as it was.
    local function UndoMounting()
        if savedMount.montado == character then savedMount.montado = nil end
        Osi.SetOnStage(savedMount.guid, 1)
        MNTRaising.Save()
        MNTRaising.BroadcastState()
    end
    local climbing = MNTMountDismount.ClimbOn(character, mountKey, savedMount.guid, MNTRaisingAnimations.GetBodyOf(character),
        function() FinishMounting(true) end, UndoMounting)
    if not climbing then
        MNTRaisingAnimations.GoAndPlay(character, savedMount.guid, "mount", function() FinishMounting(false) end)
    end
end

--- Character a player is controlling.
---@param userId integer as the network channel gives it
---@return GUIDSTRING? character
local function GetCharacterOfUser(userId)
    return GuidOf(Osi.GetCurrentCharacter((userId & 0xffff0000) | 0x0001)) or GuidOf(Osi.GetHostCharacter())
end

MNTNet.MenuOption:SetHandler(function(message, userId)   -- from Client/Menu/MenuOptions.lua
    local character = GetCharacterOfUser(userId)
    local mountKey, savedMount = MNTRaising.FindByGuid(message.mount)
    Log("option '%s' chosen by %s over %s (%s)", tostring(message.option), tostring(character), tostring(message.mount),
        savedMount and string.format("%s, level %d, %d experience", mountKey, savedMount.nivel, savedMount.xp) or "not a raised mount")
    if character == nil or savedMount == nil or MNTRaising.menuOptions[message.option] == nil then return end
    MNTRaising.menuOptions[message.option](character, mountKey, savedMount, message)
end)

-- Left click over the mount: mount it (or the message box that says why not)
Ext.Osiris.RegisterListener("DialogStartRequested", 2, "before", function(npc, player)
    local mountKey, savedMount = MNTRaising.FindByGuid(npc)
    if savedMount == nil then return end
    local character = GuidOf(player)
    Log("left click: %s over %s (%s, level %d)", character, savedMount.guid, mountKey, savedMount.nivel)
    MNTRaising.menuOptions.mount(character, mountKey, savedMount)
end)
