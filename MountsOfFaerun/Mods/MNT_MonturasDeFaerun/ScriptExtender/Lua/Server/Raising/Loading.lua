-- Mounts of Faerûn, server: a game is loaded or the level changes: the saved mounts are read and put as they were.

local MOUNTS = MNTRaisingData.Mounts
local Log = MNTCommon.Logger("Raising")
local GuidOf = MNTCommon.GuidOf

-- subscribed on the first load, as before: after Server/Mount/MountDismount.lua, whose subscribers go first
local subscribed = false
Ext.Osiris.RegisterListener("LevelGameplayStarted", 2, "after", function(_, _)
    if not subscribed then
        subscribed = MNTMounting.Subscribe("Mounted", MNTRiding.OnMounted) and MNTMounting.Subscribe("Dismounted", MNTRiding.OnDismounted)
        Log("events Mounted and Dismounted: %s", subscribed and "subscribed" or "NOT subscribed")
    end
    local saved = Ext.Vars.GetModVariables(ModuleUUID).MNTCria
    MNTRaising.savedMounts = type(saved) == "table" and type(saved.monturas) == "table" and saved.monturas or {}
    MNTRaising.savedEggs = type(saved) == "table" and type(saved.huevos) == "table" and saved.huevos or {}
    MNTRaisingAnimations.arrivalHandlers = {}
    Ext.Timer.WaitFor(1500, function()
        MNTTravel.DeleteStaleMounts()
        for mountKey, savedMount in pairs(MNTRaising.savedMounts) do
            local exists = savedMount.guid ~= nil and Osi.Exists(savedMount.guid) == 1
            local brought = false
            if not exists then
                brought = MNTTravel.BringMount(mountKey, savedMount, "new map") ~= nil
            end
            if not brought and not exists then
                Log("loading: %s (%s) is not in this map and could not be brought; the horn will try again", mountKey,
                    tostring(savedMount.guid))
            else
                savedMount.equipo = savedMount.equipo or {}
                local seat = savedMount.montado and MNTSeats.SeatOf(savedMount.montado)
                if savedMount.montado and not seat then
                    MNTRiderAbilities.RemoveAbilities(savedMount.montado)
                    savedMount.montado = nil
                    savedMount.fuera = false
                    Osi.SetOnStage(savedMount.guid, 1)
                elseif savedMount.montado then
                    Osi.SetOnStage(savedMount.guid, 0)
                    MNTRiderAbilities.GrantAbilities(savedMount.montado, mountKey, savedMount)
                elseif savedMount.fuera then
                    Osi.SetOnStage(savedMount.guid, 0)
                end
                if not brought then
                    MNTCalling.PrepareLooseMount(savedMount.guid)
                    if MNTSaddlebags.BagExists(savedMount) and GuidOf(Osi.GetInventoryOwner(savedMount.bolsa)) ~= savedMount.guid then
                        MNTSaddlebags.open = { bag = savedMount.bolsa, mount = savedMount.guid, openedAt = 0 }
                        MNTSaddlebags.ReturnBag("loading the game")
                    end
                    MNTEquipment.CollectItems(mountKey, savedMount, "loading the game")
                    MNTRaising.ApplyLevel(savedMount.guid, savedMount)
                    MNTEquipment.ApplyAppearance(mountKey, savedMount)
                end
                Log("loading: %s (%s) level %d, %d experience%s%s%s", mountKey, savedMount.guid, savedMount.nivel, savedMount.xp,
                    savedMount.montado and (", ridden by " .. savedMount.montado) or "", savedMount.fuera and ", stored" or "",
                    brought and ", brought from another map" or "")
            end
        end
        -- riders of mounts that are not raised ones (button, API): their abilities
        for _, member in ipairs(MNTInventory.GetPartyIds()) do
            local seat = MNTSeats.SeatOf(member)
            local isRaised = false
            for _, savedMount in pairs(MNTRaising.savedMounts) do if savedMount.montado == member then isRaised = true end end
            if seat and not isRaised and MOUNTS[seat.mount] then MNTRiderAbilities.GrantAbilities(member, seat.mount, nil) end
        end
        local eggList = {}
        for mountKey, savedEgg in pairs(MNTRaising.savedEggs) do eggList[#eggList + 1] = mountKey .. (savedEgg.listo and " (ready)" or "") end
        if #eggList > 0 then Log("loading: eggs %s", table.concat(eggList, ", ")) end
        MNTRaising.Save()
        MNTRaising.BroadcastState()
    end)
end)
