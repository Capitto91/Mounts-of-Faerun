-- Mounts of Faerûn: registry of mounts and bodies (server and client). Both Bootstrap files load it after
-- Data/MountData.lua. A mount pack of another mod (built with this mod's tools) calls, in its BootstrapServer and in its
-- BootstrapClient:
--   Mods.MNT_MonturasDeFaerun.RegisterBody(key, { Name, Skeleton, BodyShape, Alias, Group })
--   Mods.MNT_MonturasDeFaerun.RegisterMount(key, { Name, RequestStatus, Button, Bodies = { [body] = { Seats = {...} } } })
-- in the same format as MNTMountData (see README.md). Whoever listens is told about each registration
-- (Server/Mount/Seats.lua rebuilds its indexes).

MNTRegistry = { OnChange = {} }

--- Tells every listener that a mount or a body has been registered.
local function NotifyListeners()
    for _, listener in ipairs(MNTRegistry.OnChange) do
        listener()
    end
end

--- Adds a body (a race and sex the rider can have) so that its riders are recognised.
---@param key string identifier of the body
---@param body table same fields as an entry of MNTMountData.Bodies
---@return boolean registered false when the data is not valid
function MNTRegistry.RegisterBody(key, body)
    if type(key) ~= "string" or type(body) ~= "table" or type(body.Skeleton) ~= "string" then
        return false
    end
    MNTMountData.Bodies[key] = body
    NotifyListeners()
    return true
end

--- Adds a mount, or more bodies to one that already exists.
---@param key string identifier of the mount
---@param mount table same fields as an entry of MNTMountData.Mounts
---@return boolean registered false when the data is not valid
function MNTRegistry.RegisterMount(key, mount)
    if type(key) ~= "string" or type(mount) ~= "table" or type(mount.Bodies) ~= "table" or type(mount.RequestStatus) ~= "string" then
        return false
    end
    local registered = MNTMountData.Mounts[key]
    if registered ~= nil then
        -- same mount: the new bodies are added (for example, a pack that adds bodies to an existing mount)
        for bodyKey, seats in pairs(mount.Bodies) do
            registered.Bodies[bodyKey] = seats
        end
    else
        MNTMountData.Mounts[key] = mount
    end
    NotifyListeners()
    return true
end

Mods.MNT_MonturasDeFaerun.RegisterBody = MNTRegistry.RegisterBody
Mods.MNT_MonturasDeFaerun.RegisterMount = MNTRegistry.RegisterMount

-- Deprecated names of the public API (Spanish, used before the code was translated). They take the data with the old
-- field names and keep working so that mount packs made for earlier versions still load.
local OLD_BODY_FIELDS = { Nombre = "Name", Esqueleto = "Skeleton", Forma = "BodyShape", Grupo = "Group" }
local OLD_MOUNT_FIELDS = { Nombre = "Name", Pedir = "RequestStatus", Boton = "Button", Genets = "Bodies" }
local OLD_SEAT_FIELDS = { Estado = "Status", Plantilla = "Template" }

--- Copy of a table in which the fields with an old name carry the new one (the others are kept as they are).
---@param source table data written with the old field names
---@param newNames table<string, string> new name of each old field
---@return table renamed
local function WithNewFieldNames(source, newNames)
    local renamed = {}
    for field, value in pairs(source) do
        renamed[newNames[field] or field] = value
    end
    return renamed
end

--- Old name of RegisterBody; takes the old field names.
---@deprecated use RegisterBody
---@param key string identifier of the body
---@param body table data of the body
---@return boolean registered false when the data is not valid
Mods.MNT_MonturasDeFaerun.RegistrarCuerpo = function(key, body)
    if type(body) ~= "table" then return false end
    return MNTRegistry.RegisterBody(key, WithNewFieldNames(body, OLD_BODY_FIELDS))
end

--- Old name of RegisterMount; takes the old field names.
---@deprecated use RegisterMount
---@param key string identifier of the mount
---@param mount table data of the mount
---@return boolean registered false when the data is not valid
Mods.MNT_MonturasDeFaerun.RegistrarMontura = function(key, mount)
    if type(mount) ~= "table" then return false end
    local renamedMount = WithNewFieldNames(mount, OLD_MOUNT_FIELDS)
    if type(renamedMount.Bodies) == "table" then
        local bodies = {}
        for bodyKey, body in pairs(renamedMount.Bodies) do
            local seats = {}
            for index, seat in ipairs(type(body) == "table" and (body.Seats or body.Plazas) or {}) do
                seats[index] = WithNewFieldNames(seat, OLD_SEAT_FIELDS)
            end
            bodies[bodyKey] = { Seats = seats }
        end
        renamedMount.Bodies = bodies
    end
    return MNTRegistry.RegisterMount(key, renamedMount)
end
