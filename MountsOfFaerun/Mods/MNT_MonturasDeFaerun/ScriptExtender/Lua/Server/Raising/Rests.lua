-- Mounts of Faerûn, server: what a short rest and a long rest change (mount action, petting, eggs).

local Log = MNTCommon.Logger("Raising")
local GuidOf = MNTCommon.GuidOf

Ext.Osiris.RegisterListener("ShortRested", 1, "after", function(character)
    for _, savedMount in pairs(MNTRaising.savedMounts) do
        if savedMount.recurso ~= nil and (savedMount.dueno == GuidOf(character) or savedMount.montado == GuidOf(character)) then
            savedMount.recurso = nil
            MNTRaising.Save()
            Log("short rest of %s: the saved mount action is forgotten (it comes back full)", character)
        end
    end
end)

Ext.Osiris.RegisterListener("LongRestFinished", 0, "after", function()
    for _, savedMount in pairs(MNTRaising.savedMounts) do savedMount.acariciado = false; savedMount.recurso = nil end
    local readyEggs = {}
    for mountKey, savedEgg in pairs(MNTRaising.savedEggs) do
        if not savedEgg.listo then
            savedEgg.listo = true
            readyEggs[#readyEggs + 1] = mountKey
        end
    end
    MNTRaising.Save()
    Log("long rest: petting gives experience again; eggs ready: %s",
        #readyEggs > 0 and table.concat(readyEggs, ", ") or "no new one")
    if #readyEggs > 0 then
        local host = GuidOf(Osi.GetHostCharacter())
        Ext.Timer.WaitFor(2000, function()
            MNTRaising.ShowMessage(host, MNTText.Get(#readyEggs == 1 and "egg_ready" or "eggs_ready"))
        end)
    end
end)
