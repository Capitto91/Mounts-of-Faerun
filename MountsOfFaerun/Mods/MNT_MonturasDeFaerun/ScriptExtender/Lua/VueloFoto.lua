-- Monturas de Faerûn, cliente: volar también en el modo foto (el usuario, 2026-12-14: «quan esta volant la montura i
-- entro en photo mode de cop passa a estar a terra en idle»).
-- El modo foto no retrata al personaje, sino una copia (componente PhotoModeDummy → personaje; personaje.HasDummy → copia)
-- con sus propias animaciones. El vuelo del mod es solo animación: el estado de volar pone una etiqueta (DynamicAnimationTag)
-- que cambia el juego de animaciones, y la copia no la recibe (hipótesis: el registro de aquí lo confirma o la descarta).
-- Por qué Lua: la copia solo existe en el cliente y los estados no llegan a ella.
-- Qué hace, solo si el personaje está volando: 1) pone la etiqueta en la copia y pide rehacer sus juegos de animaciones;
-- 2) si al cabo de 1 s la copia aún no tiene los mismos juegos que el personaje, se los copia. Nunca toca al personaje;
-- 3) prueba 232 (el usuario: «ara surt volant, pero en moviment … no deixa el pj quiet»): con el vuelo puesto, la deja
-- quieta: primero con la pausa del propio modo foto (AnimationPaused) y, si sigue moviéndose o cambia de postura, parando
-- el tiempo de la copia (TimeFactor). Cada intento se comprueba midiendo la postura que calcula el blueprint.
-- La copia desaparece al salir del modo foto. Sin sondeos: solo señales y esperas únicas.
local ETIQUETA = "2f05f704-1fbd-4b5a-9a2b-c90ba8736130"   -- la de MNT_VOLANDO y MNT_VOLANDO_DRAGON (vol_drac.ETIQUETA)
local ESTADOS = { MNT_VOLANDO = true, MNT_VOLANDO_DRAGON = true }
local enCurso = {}   -- copias ya tratadas en esta entrada al modo foto

local function Aviso(texto, ...)
    Ext.Utils.Print("[Monturas] Vuelo en modo foto: " .. string.format(texto, ...))
end

local function Protegido(que, f)
    return function(...)
        local ok, err = pcall(f, ...)
        if not ok then Aviso("ERROR en %s: %s", que, tostring(err)) end
    end
end

local function TieneEtiqueta(e)
    local c = e.DynamicAnimationTags
    for _, t in ipairs(c and c.Tags or {}) do
        if tostring(t.Tag) == ETIQUETA then return true, t.field_10 end
    end
    return false
end

local function EstadoDeVuelo(e)
    local c = e.StatusContainer
    for _, nombre in pairs(c and c.Statuses or {}) do
        if ESTADOS[tostring(nombre)] then return tostring(nombre) end
    end
end

-- Los juegos de animaciones cargados, en orden: { {Resource, Slot, Type, Dynamic}, ... }
local function Juegos(e)
    local lista = {}
    for _, j in ipairs(e.AnimationSet and e.AnimationSet.Entries or {}) do
        lista[#lista + 1] = { Resource = j.Resource, Slot = j.Slot, Type = j.Type, Dynamic = j.Dynamic }
    end
    return lista
end

local function Texto(lista)
    local t = {}
    for _, j in ipairs(lista) do
        t[#t + 1] = string.format("%s/%s/%s%s", tostring(j.Resource), tostring(j.Slot), tostring(j.Type), j.Dynamic and "*" or "")
    end
    return #t > 0 and table.concat(t, " ") or "ninguno"
end

-- ¿Le falta a la copia algún juego que el personaje sí tiene?
local function Faltan(original, copia)
    local hay = {}
    for _, j in ipairs(copia) do hay[tostring(j.Resource) .. "/" .. tostring(j.Slot)] = true end
    local faltan = {}
    for _, j in ipairs(original) do
        if not hay[tostring(j.Resource) .. "/" .. tostring(j.Slot)] then faltan[#faltan + 1] = j end
    end
    return faltan
end

local function PedirJuegos(copia)
    if not copia.AnimationSetUpdateRequest then copia:CreateComponent("AnimationSetUpdateRequest") end
end

local function Describir(cuando, personaje, copia)
    local postura = copia.DummyAnimationState and copia.DummyAnimationState.State
    Aviso("%s: etiqueta en el personaje %s, en la copia %s; postura de la foto %s (%s); copia la pose %s", cuando,
        tostring((TieneEtiqueta(personaje))), tostring((TieneEtiqueta(copia))), postura and tostring(postura.Pose) or "-",
        postura and tostring(postura.PhotoModeState) or "-", tostring(copia.DummyIsCopyingFullPose ~= nil))
    Aviso("%s: juegos del personaje: %s", cuando, Texto(Juegos(personaje)))
    Aviso("%s: juegos de la copia: %s", cuando, Texto(Juegos(copia)))
end

-- Dónde están el lomo de la montura, la mano y el codo del jinete en la copia (globales de blueprint_cap.DIAG_GENET)
local PUNTOS = { "MNT_DiagGenet_Esquena", "MNT_DiagGenet_Root_M", "MNT_DiagGenet_Wrist_R", "MNT_DiagGenet_Elbow_L" }
local function Postura(copia)
    local bp = copia.AnimationBlueprint
    local inst = bp and bp.Instance
    local plano = inst and (inst.Parent or bp.Blueprint)
    if not plano then return nil end
    local indice = {}
    for _, v in pairs(plano.Variables) do indice[tostring(v.Name)] = v.Index end
    local r = {}
    for _, nombre in ipairs(PUNTOS) do
        local k = indice[nombre]
        local v = k ~= nil and inst.Variables[k + 1]
        if type(v) == "userdata" then
            local ok, x = pcall(function() return v.Value end)
            if ok and x ~= nil then v = x end
        end
        if not v then return nil end
        for i = 1, 3 do r[#r + 1] = v[i] end
    end
    return r
end

-- Cuánto se ha movido el punto que más (m)
local function Diferencia(a, b)
    local peor = 0
    for i = 1, #a, 3 do
        local d = ((a[i] - b[i]) ^ 2 + (a[i + 1] - b[i + 1]) ^ 2 + (a[i + 2] - b[i + 2]) ^ 2) ^ 0.5
        if d > peor then peor = d end
    end
    return peor
end

local Viva
local QUIETA, OTRA_POSTURA = 0.003, 0.8   -- m: se mueve menos que esto = quieta; salta más que esto = otra postura

-- Mide la copia dos veces (0,4 s) y llama a f(movimiento, postura); sin medida, f(nil)
local function Medir(personaje, copia, f)
    local a = Postura(copia)
    Ext.Timer.WaitFor(400, Protegido("la medida", function()
        if not Viva(personaje, copia) then return end
        local b = Postura(copia)
        if a and b then f(Diferencia(a, b), b) else f(nil, nil) end
    end))
end

-- Parar el tiempo de la copia. Al elegir una pose en el menú del modo foto, el tiempo vuelve (si no, no cambiaría)
local function PararTiempo(personaje, copia)
    local tf = copia.TimeFactor or copia:CreateComponent("TimeFactor") or copia.TimeFactor
    tf.Value = 0
    local estado = copia.DummyAnimationState and copia.DummyAnimationState.State
    local pose = estado and tostring(estado.Pose)
    Ext.Entity.OnChange("DummyAnimationState", Protegido("el cambio de pose", function(e)
        if e ~= copia or not copia.TimeFactor or copia.TimeFactor.Value ~= 0 then return end
        if tostring(e.DummyAnimationState.State.Pose) == pose then return end
        copia.TimeFactor.Value = 1
        Aviso("pose elegida en el menú: el tiempo de la copia vuelve")
    end), copia)
    Ext.Timer.WaitFor(200, function()
        Medir(personaje, copia, function(mov)
            Aviso("copia con el tiempo parado: se mueve %s m en 0,4 s (%s)", mov and string.format("%.4f", mov) or "?",
                mov and (mov < QUIETA and "QUIETA" or "SIGUE MOVIÉNDOSE") or "sin medida")
        end)
    end)
end

local function DejarQuieta(personaje, copia)
    Medir(personaje, copia, function(mov, antes)
        Aviso("copia volando: se mueve %s m en 0,4 s", mov and string.format("%.4f", mov) or "?")
        if mov and mov < QUIETA then return Aviso("ya está quieta") end
        local c = copia.DummyAnimationState
        if not c or not antes then return PararTiempo(personaje, copia) end
        local previo = tostring(c.State.PhotoModeState)
        c.State.PhotoModeState = "AnimationPaused"
        copia:MarkChanged("DummyAnimationState")
        Ext.Timer.WaitFor(500, Protegido("la pausa", function()
            if not Viva(personaje, copia) then return end
            Medir(personaje, copia, function(mov2, ahora)
                local salto = ahora and Diferencia(antes, ahora)
                Aviso("pausa del modo foto: se mueve %s m en 0,4 s; respecto a antes, %s m", mov2 and string.format("%.4f", mov2) or "?",
                    salto and string.format("%.2f", salto) or "?")
                if mov2 and mov2 < QUIETA and salto < OTRA_POSTURA then return Aviso("copia QUIETA con la pausa del modo foto") end
                copia.DummyAnimationState.State.PhotoModeState = previo
                copia:MarkChanged("DummyAnimationState")
                Ext.Timer.WaitFor(500, Protegido("parar el tiempo", function()
                    if Viva(personaje, copia) then PararTiempo(personaje, copia) end
                end))
            end)
        end))
    end)
end

-- La copia sigue viva y es la de este personaje
Viva = function(personaje, copia)
    local ok, r = pcall(function()
        return personaje.HasDummy ~= nil and personaje.HasDummy.Entity == copia and copia.AnimationSet ~= nil
    end)
    return ok and r
end

local function Tratar(personaje)
    local copia = personaje and personaje.HasDummy and personaje.HasDummy.Entity
    if not copia then return end   -- aún no existe: lo retoma la señal de HasDummy
    local clave = tostring(copia)
    if enCurso[clave] then return end
    local etiqueta, campo = TieneEtiqueta(personaje)
    local estado = EstadoDeVuelo(personaje)
    enCurso[clave] = true
    if not etiqueta and not estado then   -- sin volar: solo se apunta cómo deja el juego la copia (para compararla)
        if copia.DummyAnimationState == nil and not personaje.StatusContainer then return end
        Ext.Timer.WaitFor(1500, Protegido("la copia normal", function()
            if not Viva(personaje, copia) then return end
            Medir(personaje, copia, function(mov)
                if not mov then return end   -- no es una montura
                local e = copia.DummyAnimationState and copia.DummyAnimationState.State
                Aviso("sin volar: la copia se mueve %.4f m en 0,4 s; postura %s (%s); factor de tiempo %s", mov,
                    e and tostring(e.Pose) or "-", e and tostring(e.PhotoModeState) or "-",
                    copia.TimeFactor and tostring(copia.TimeFactor.Value) or "-")
            end)
        end))
        return
    end
    Aviso("el personaje vuela (estado %s, etiqueta %s): se prepara su copia", tostring(estado), tostring(etiqueta))
    Describir("al entrar", personaje, copia)
    -- 1) la etiqueta del vuelo, como la pone el estado
    Protegido("la etiqueta", function()
        if TieneEtiqueta(copia) then return end
        local c = copia.DynamicAnimationTags or copia:CreateComponent("DynamicAnimationTags")
        c = c or copia.DynamicAnimationTags
        c.Tags[#c.Tags + 1] = { Tag = ETIQUETA, field_10 = campo or 0 }
        PedirJuegos(copia)
    end)()
    Ext.Timer.WaitFor(1000, Protegido("la comprobación", function()
        if not Viva(personaje, copia) then return Aviso("la copia ya no está (se ha salido del modo foto)") end
        Describir("1 s después", personaje, copia)
        local originales = Juegos(personaje)
        if #Faltan(originales, Juegos(copia)) == 0 then 
            Aviso("la copia tiene los juegos del vuelo con la etiqueta")
            return DejarQuieta(personaje, copia)
        end
        -- 2) los mismos juegos que el personaje, en el mismo orden (ya están cargados: los usa él)
        local entradas = copia.AnimationSet.Entries
        for i, j in ipairs(originales) do entradas[i] = j end
        for i = #entradas, #originales + 1, -1 do entradas[i] = nil end
        Aviso("con la etiqueta no basta: se copian los %d juegos del personaje", #originales)
        Ext.Timer.WaitFor(1000, Protegido("la comprobación final", function()
            if not Viva(personaje, copia) then return end
            Describir("tras copiar los juegos", personaje, copia)
            DejarQuieta(personaje, copia)
        end))
    end))
end

Ext.Entity.OnCreateDeferred("PhotoModeDummy", Protegido("la entrada al modo foto", function(e)
    Tratar(e.PhotoModeDummy and e.PhotoModeDummy.Entity)
end))

-- Las copias también se usan fuera del modo foto (cinemáticas): solo cuentan las de un personaje con PhotoModeDummy
Ext.Entity.OnCreateDeferred("HasDummy", Protegido("la creación de la copia", function(personaje)
    for _, e in ipairs(Ext.Entity.GetAllEntitiesWithComponent("PhotoModeDummy")) do
        if e.PhotoModeDummy.Entity == personaje then return Tratar(personaje) end
    end
end))

Ext.Entity.OnDestroyDeferred("HasDummy", function() enCurso = {} end)
