-- Monturas de Faerûn: registro de monturas y cuerpos (servidor y cliente). Lo cargan los dos Bootstrap después de
-- MonturasDatos.lua. Un paquete de monturas de otro mod (generado con las herramientas de este mod) llama, en su
-- BootstrapServer y en su BootstrapClient, a:
--   Mods.MNT_MonturasDeFaerun.RegistrarCuerpo(clave, { Nombre, Esqueleto, Forma, Alias, Grupo })
--   Mods.MNT_MonturasDeFaerun.RegistrarMontura(clave, { Nombre, Pedir, Boton, Genets = { [cuerpo] = { Plazas = {...} } } })
-- con el mismo formato que MonturasDatos (ver README.md). Al registrar se avisa a quien escuche (Montura.lua en el
-- servidor rehace sus índices).

MNTRegistro = { AlCambiar = {} }

local function Avisar()
    for _, f in ipairs(MNTRegistro.AlCambiar) do
        pcall(f)
    end
end

function MNTRegistro.RegistrarCuerpo(clave, datos)
    if type(clave) ~= "string" or type(datos) ~= "table" or type(datos.Esqueleto) ~= "string" then
        return false
    end
    MonturasDatos.Genets[clave] = datos
    Avisar()
    return true
end

function MNTRegistro.RegistrarMontura(clave, datos)
    if type(clave) ~= "string" or type(datos) ~= "table" or type(datos.Genets) ~= "table" or type(datos.Pedir) ~= "string" then
        return false
    end
    local actual = MonturasDatos.Monturas[clave]
    if actual ~= nil then
        -- misma montura: se añaden los cuerpos nuevos (p. ej. un paquete que añade cuerpos a una montura existente)
        for cuerpo, g in pairs(datos.Genets) do
            actual.Genets[cuerpo] = g
        end
    else
        MonturasDatos.Monturas[clave] = datos
    end
    Avisar()
    return true
end

Mods.MNT_MonturasDeFaerun.RegistrarCuerpo = MNTRegistro.RegistrarCuerpo
Mods.MNT_MonturasDeFaerun.RegistrarMontura = MNTRegistro.RegistrarMontura
