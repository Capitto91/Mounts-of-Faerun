-- Mounts of Faerûn, server: API for other mods (README.md): Mods.MNT_MonturasDeFaerun.Mount(character, mount[,
-- hiddenPieces]), .Dismount(character), .SeatOf(character), .Mounts(), .BodiesOf(mount), .Subscribe("Mounted"|"Dismounted",
-- callback) and the registry of mount packs (Shared/Registry.lua). The old Spanish names still work: see the end of this file.

--- Every mount there is, also the ones other mods have registered.
---@return MNT.MountRow[] rows
local function Mounts()
    local list = {}
    for mountKey, mount in pairs(MNTMountData.Mounts) do
        list[#list + 1] = { key = mountKey, name = mount.Name, requestStatus = mount.RequestStatus }
    end
    return list
end

--- Rider bodies a mount accepts.
---@param mountKey MNT.MountKey
---@return MNT.BodyKey[] bodies
local function BodiesOf(mountKey)
    local list = {}
    local mount = MNTMountData.Mounts[mountKey]
    for bodyKey, _ in pairs(mount and mount.Bodies or {}) do list[#list + 1] = bodyKey end
    return list
end


Mods.MNT_MonturasDeFaerun.Mount = MNTMounting.Mount
Mods.MNT_MonturasDeFaerun.Dismount = MNTMounting.Dismount
Mods.MNT_MonturasDeFaerun.SeatOf = MNTSeats.SeatOf
Mods.MNT_MonturasDeFaerun.Mounts = Mounts
Mods.MNT_MonturasDeFaerun.BodiesOf = BodiesOf
Mods.MNT_MonturasDeFaerun.Subscribe = MNTMounting.Subscribe

-- Deprecated names: the Spanish API from before the code was translated. Other mods may still call it, so every old
-- name keeps working; results carry the old field names next to the new ones.
-- The old event names reach the same subscriber lists, so Subscribe and Suscribir take both spellings.
MNTMounting.subscribers.Montado, MNTMounting.subscribers.Desmontado = MNTMounting.subscribers.Mounted, MNTMounting.subscribers.Dismounted

---@deprecated use Mount
Mods.MNT_MonturasDeFaerun.Montar = MNTMounting.Mount
---@deprecated use Dismount
Mods.MNT_MonturasDeFaerun.Desmontar = MNTMounting.Dismount
---@deprecated use BodiesOf
Mods.MNT_MonturasDeFaerun.CuerposDe = BodiesOf
---@deprecated use Subscribe
Mods.MNT_MonturasDeFaerun.Suscribir = MNTMounting.Subscribe

--- Old name of SeatOf. The result also carries the old field names: montura, genet, n, estado.
---@deprecated use SeatOf
---@param character GUIDSTRING character to look up
---@return table? occupied nil when the character is not mounted
Mods.MNT_MonturasDeFaerun.PlazaDe = function(character)
    local occupied = MNTSeats.SeatOf(character) --[[@as table?]]
    if occupied == nil then return nil end
    occupied.montura, occupied.genet, occupied.n, occupied.estado =
        occupied.mount, occupied.body, occupied.seat, occupied.status
    return occupied
end

--- Old name of Mounts. Every row also carries the old field names: clave, nombre, pedir.
---@deprecated use Mounts
---@return table[] rows one row for each mount
Mods.MNT_MonturasDeFaerun.Monturas = function()
    local rows = Mounts() --[[@as table[] ]]
    for _, row in ipairs(rows) do
        row.clave, row.nombre, row.pedir = row.key, row.name, row.requestStatus
    end
    return rows
end
