-- Mounts of Faerûn - Cheats (MNTT_MonturasTrucos), mod opcional de Monturas de Faerûn (el usuario, 2026-12-15: «separa el
-- botón en un mod opcional»). Da a todo el grupo el contenedor «Monturas: trucos» con el botón «Todas las monturas al
-- máximo»: el hechizo pone un estado de petición (stats; sin Lua no se puede llamar a una función del mod principal) y
-- aquí se llama a Mods.MNT_MonturasDeFaerun.TodasMaximo. Todo al registro, «[Monturas: trucos]».
local CONTENEDOR = "MNTT_Trucos"
local ESTADO = "MNTT_PEDIR_TODAS_MAXIMO"
local FALTA_PRINCIPAL = "h18bdc465g81f1g504cg9530g52a40c920559"   -- «Falta el mod Monturas de Faerûn.»

local function Aviso(formato, ...)
    Ext.Utils.Print("[Monturas: trucos] " .. string.format(formato, ...))
end

local function Principal()
    return Mods and Mods.MNT_MonturasDeFaerun
end

local function Id(guid)
    return string.sub(guid, -36)
end

local function Dar(guid)
    if Osi.IsSummon(guid) == 1 or Osi.HasSpell(guid, CONTENEDOR) == 1 then return end
    Osi.AddSpell(guid, CONTENEDOR, 0, 1)
    Aviso("contenedor dado a %s", guid)
    Ext.Timer.WaitFor(3500, function()
        local p = Principal()
        if p and p.PonerEnBarra then
            local ok, err = pcall(p.PonerEnBarra, guid, { CONTENEDOR })
            if not ok then Aviso("barra de %s: ERROR %s", guid, tostring(err)) end
        end
    end)
end

local function DarGrupo()
    for _, fila in ipairs(Osi.DB_PartyMembers:Get(nil) or {}) do
        pcall(Dar, fila[1])
    end
end

Ext.Osiris.RegisterListener("LevelGameplayStarted", 2, "after", function(_, _) DarGrupo() end)
Ext.Osiris.RegisterListener("CharacterJoinedParty", 1, "after", function(personaje) pcall(Dar, personaje) end)

Ext.Osiris.RegisterListener("StatusApplied", 4, "after", function(objeto, estado, _, _)
    if estado ~= ESTADO then return end
    pcall(Osi.RemoveStatus, objeto, estado)
    local p = Principal()
    if p == nil or p.TodasMaximo == nil then
        Aviso("botón «Todas las monturas al máximo» por %s: falta Monturas de Faerûn (o es anterior a la API)", objeto)
        local ok, texto = pcall(Ext.Loca.GetTranslatedString, FALTA_PRINCIPAL)
        pcall(Osi.OpenMessageBox, objeto, ok and texto ~= "" and texto or "Mounts of Faerûn is missing.")
        return
    end
    Aviso("botón «Todas las monturas al máximo» por %s", objeto)
    local ok, err = pcall(p.TodasMaximo, Id(objeto))
    if not ok then Aviso("ERROR en Todas las monturas al máximo: %s", tostring(err)) end
end)
