-- Monturas de Faerûn, cliente: sin el gesto de «salir de la forma salvaje» al bajar (prueba 238). Para el juego, bajar es acabar una
-- transformación: el programa de animación del cuerpo hace entonces SPL_WildShape_Recover_01 (2,67 s) y nada en el estado ni en la regla
-- lo quita. Aquí, en memoria y solo mientras se baja, esa clave lleva medio segundo del personaje de pie (RecuperarDatos.lua). Lua
-- porque un juego de animaciones del juego no se puede cambiar un momento de otra forma. Lo llama SubirBajarCliente.lua; sin sondeos.
Recuperar = {}

local DURA = 1500            -- ms con la clave cambiada: el cuerpo sale antes de ~100 ms y el gesto dura 500
local originales, turno = {}, 0

local function Aviso(texto, ...)
    Ext.Utils.Print(string.format("[Monturas] [%d ms] Fin de transformación: ", math.floor(Ext.Utils.MonotonicTime())) .. string.format(texto, ...))
end

local function Animaciones(juego)
    local j = Ext.Resource.Get(juego, "AnimationSet")
    local sub = j and j.AnimationBank.AnimationSubSets[""]
    return sub and sub.Animation
end

local function Escribir(anims, clave, recurso)
    local x = anims[clave]
    if x then pcall(function() x.ID = recurso end) end
    if not anims[clave] or anims[clave].ID ~= recurso then
        if not pcall(function() anims[clave] = { ID = recurso, flags = {} } end) then anims[clave] = { ID = recurso } end
    end
    return anims[clave] ~= nil and anims[clave].ID == recurso
end

-- Todas las animaciones propias enlazadas desde el principio, para que ya estén cargadas cuando hacen falta
local function Enlazar()
    local bien, total = 0, 0
    for g, d in pairs(RecuperarDatos.Grupos) do
        total = total + 1
        local ok, hecho = pcall(function()
            return Ext.Resource.Get(d.Recurso, "Animation") ~= nil and Escribir(Animaciones("da29fce1-056a-4f86-b110-d61679c21238"), d.Clave, d.Recurso)
        end)
        if ok and hecho then bien = bien + 1 else Aviso("%s: ERROR al enlazar: %s", g, tostring(hecho)) end
    end
    Aviso("animaciones propias enlazadas en %d de %d cuerpos", bien, total)
end

local function Cambiar(recurso)
    local n, fallo = 0, nil
    for _, juego in ipairs(RecuperarDatos.Juegos) do
        local ok, err = pcall(function()
            local anims = Animaciones(juego)
            local x = anims and anims[RecuperarDatos.Clave]
            if not x then return end
            originales[juego] = originales[juego] or tostring(x.ID)
            if Escribir(anims, RecuperarDatos.Clave, recurso or originales[juego]) then n = n + 1 else fallo = juego end
        end)
        if not ok then fallo = tostring(err) end
    end
    return n, fallo
end

function Recuperar.Bajar(guid, grupo)
    local d = RecuperarDatos.Grupos[grupo or ""]
    if d == nil then return Aviso("%s: sin animación para el cuerpo %s", guid, tostring(grupo)) end
    turno = turno + 1
    local este = turno
    local n, fallo = Cambiar(d.Recurso)
    Aviso("%s baja (%s): el gesto del juego, cambiado en %d juegos de animación%s", guid, grupo, n, fallo and ("; ERROR " .. fallo) or "")
    Ext.Timer.WaitFor(DURA, function()
        if este ~= turno then return end
        local m, mal = Cambiar(nil)
        Aviso("%s: el gesto del juego, devuelto en %d%s", guid, m, mal and ("; ERROR " .. mal) or "")
    end)
end

Ext.Events.SessionLoaded:Subscribe(Enlazar)
Ext.Events.ResetCompleted:Subscribe(Enlazar)
