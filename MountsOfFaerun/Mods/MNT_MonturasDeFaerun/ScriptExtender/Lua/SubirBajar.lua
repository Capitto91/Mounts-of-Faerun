-- Monturas de Faerûn, servidor: subir y bajar con animación (prueba 235, aprobada: «235 ha anat be»; el usuario, 2026-12-14: «no puja
-- naturalment. Es teletransporta al llom», «deixa una copia del drac», «Sense fundido»).
-- Las animaciones son de la transformación (personaje y montura en un modelo; herramientas/muntar_desmuntar.py): empiezan
-- (subir) o acaban (bajar) con el personaje de pie junto a la montura. Sin fundido a negro.
-- Subir (Cria.lua): va a su izquierda → aspecto y estado de siempre (Montura.lua) → en cuanto el cliente ve el modelo nuevo lo pone en el
--   sitio exacto de la suelta y lo dibuja minúsculo → se pide la animación → ya empezada, se enseña y la suelta se esconde.
--   Antes se veía primero sentado en el lomo, y a 1-2 m, porque TeleportToPosition busca un sitio libre y el suyo lo ocupaba la suelta.
-- Bajar (Montura.lua): hace la animación; ya de pie, la suelta sale en el mismo sitio, se quita el estado y, en cuanto el cliente ve el
--   cuerpo, lo pone donde acaba la animación (y sin el gesto de salir de la forma salvaje: Recuperar.lua, en el cliente).
-- Sin animación (como antes): en combate, volando, en un diálogo, al cargar, al llamar a otra montura y al montar sin
-- montura suelta (botones «Montar», API). Lua porque ningún estado POLYMORPHED lleva animación de entrada ni de salida, y
-- hay que mover al personaje en el instante del cambio. Sin sondeos: avisos y temporizadores de una sola vez. Registro: «Subir y bajar».
MNTSubirBajar = {}

local MNT = "b1d5726c-0c83-4a57-b5d5-cd029359af84"
local CANAL = "MNT_SubirBajar"          -- con SubirBajarCliente.lua
local AYUDANTE = "06f96d65-0ee5-4ed5-a30a-92a3bfe3f708"   -- objeto invisible del juego, para girar hacia un punto
local ESPERA_GIRO = 350        -- ms girándose junto a la montura
local ESPERA_MONTAR = 4500     -- ms: sin el aviso Montado, se deshace (el cliente no responde en 3000)
local ESPERA_VISTO = 500       -- ms del estado puesto (o quitado) a seguir sin la señal del cliente
local ESPERA_ANIM = 50         -- ms del modelo nuevo a pedir la animación
local ESPERA_MOSTRAR = 150     -- ms de la animación pedida a enseñar al personaje (la mezcla con el reposo sentado no se ve)
local ESCONDER = 60            -- ms de enseñarlo a esconder la suelta
local MIRAR_SUELTA = 500       -- ms de esconderla a comprobar, una vez, que no se ve
local ANTES_DEL_FINAL = 400    -- ms que quedan de animación (de pie y quieto) cuando se quita el estado
local SALE_SUELTA = 250        -- ms antes de quitar el estado: la suelta ya está en su sitio
local enCurso = {}             -- [guid] = { que = "subir"|"bajar", clave, suelta, … }
local yendo = {}               -- [evento de llegada] = función que sigue
PersistentVars = PersistentVars or {}

local function Aviso(texto, ...)
    Ext.Utils.Print(string.format("[Monturas] [%d ms] Subir y bajar: ", math.floor(Ext.Utils.MonotonicTime()))
        .. string.format(texto, ...))
end

local function Id(guid) return type(guid) == "string" and string.sub(guid, -36) or nil end
local function M() return Mods and Mods.MNT_MonturasDeFaerun end

-- Dónde está y hacia dónde mira (horizontal, unitario). Los modelos del juego miran hacia -Z
local function Sitio(guid)
    local x, y, z = Osi.GetPosition(guid)
    local q = Ext.Entity.Get(guid).Transform.Transform.RotationQuat
    local m = Ext.Math.QuatToMat3(q)
    local fx, fz = -m[7], -m[9]
    local l = math.sqrt(fx * fx + fz * fz)
    if l < 0.01 then return nil end
    return { x = x, y = y, z = z, fx = fx / l, fz = fz / l, q = { q[1], q[2], q[3], q[4] } }
end

-- Del espacio de la montura (t = { x, z, fx, fz }) al mundo, con la montura en s
local function AlMundo(s, t)
    local function Girar(x, z) return x * -s.fz + z * -s.fx, x * s.fx + z * -s.fz end
    local dx, dz = Girar(t[1], t[2])
    local fx, fz = Girar(t[3], t[4])
    local a = math.atan(-fx, -fz)
    return { x = s.x + dx, y = s.y, z = s.z + dz, fx = fx, fz = fz, q = { 0, math.sin(a / 2), 0, math.cos(a / 2) } }
end

local function Texto(s)
    return s and string.format("(%.2f, %.2f, %.2f) mirando a (%.2f, %.2f)", s.x, s.y, s.z, s.fx, s.fz) or "?"
end

local function Donde(guid)
    local ok, s = pcall(Sitio, guid)
    return ok and Texto(s) or "?"
end

local function Distancia(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end

local function Es(guid, funcion)
    local ok, v = pcall(funcion, guid)
    return ok and v == 1
end

local function Cliente(t) pcall(Ext.Net.BroadcastMessage, CANAL, Ext.Json.Stringify(t)) end

-- Posición y giro exactos (TeleportToPosition busca un sitio libre y aparta 1-2 m): en el servidor y en el cliente
local function Poner(guid, s)
    local ok, err = pcall(function()
        local e = Ext.Entity.Get(guid)
        e.Transform.Transform.Translate = { s.x, s.y, s.z }
        e.Transform.Transform.RotationQuat = s.q
        e:Replicate("Transform")
    end)
    if not ok then Aviso("%s: escribir la posición: ERROR %s", guid, tostring(err)) end
    Cliente({ poner = guid, sitio = { s.x, s.y, s.z }, giro = s.q })
end

local function Girarse(guid, s)
    pcall(function()
        local a = Osi.CreateAt(AYUDANTE, s.x + s.fx * 10, s.y, s.z + s.fz * 10, 1, 0, "")
        Osi.SteerTo(guid, a, 0)
        Ext.Timer.WaitFor(1000, function() pcall(Osi.RequestDeleteTemporary, a) end)
    end)
end

-- Altura del suelo en un punto: la más cercana a la de la montura
local function EnElSuelo(s)
    local ok, alturas = pcall(Ext.Level.GetHeightsAt, s.x, s.z)
    local mejor = nil
    for _, y in ipairs(ok and alturas or {}) do
        if math.abs(y - s.y) < 1 and (mejor == nil or math.abs(y - s.y) < math.abs(mejor - s.y)) then mejor = y end
    end
    s.y = mejor or s.y
    return s
end

local function Escala(guid)
    local ok, n = pcall(function() return Ext.Entity.Get(guid).Transform.Transform.Scale[1] end)
    return ok and type(n) == "number" and n > 0.1 and n or 1
end

local function Volando(p)
    local V = M().CriaDatos.Vuelo
    return Osi.HasActiveStatus(p, V.Volando) == 1 or Osi.HasActiveStatus(p, V.Dragon.Volando) == 1
end

-- Cuerpo (Cria.lua, por la raza) → grupo de animaciones, para saber hacia dónde ir antes de montar
local GRUPO = { HUM_M = "HUM_M", HUM_F = "HUM_F", HUM_MS = "HUM_MS", HUM_FS = "HUM_FS", HRC_M = "HUM_MS", DGB_M = "HUM_MS",
                HRC_F = "HUM_FS", DGB_F = "HUM_FS", DWR_M = "DWR_M", DWR_F = "DWR_F", GNO_M = "GNO_M", GNO_F = "GNO_F",
                HFL_M = "GNO_M", HFL_F = "GNO_F", ELF_M = "HUM_M", ELF_F = "HUM_F", HEL_M = "HUM_M", HEL_F = "HUM_F",
                TIF_M = "HUM_M", TIF_F = "HUM_F", GTY_M = "HUM_M", GTY_F = "HUM_F" }
local function GrupoDe(p, cuerpo)
    local g = GRUPO[cuerpo]
    local ok, forma = pcall(function() return Ext.Entity.Get(p).CharacterCreationStats.BodyShape end)
    if ok and forma == 1 then g = ({ HUM_M = "HUM_MS", HUM_F = "HUM_FS" })[g] or g end
    return g
end

-- La montura suelta que lleva este personaje (dato guardado de Monturas de Faerûn); nil si montó sin ella
local function SueltaDe(p, clave)
    local ok, d = pcall(function() return Ext.Vars.GetModVariables(MNT).MNTCria.monturas[clave] end)
    return ok and d and d.montado == p and d.guid or nil
end

-- Fuera de escena; una comprobación después (en la 232 el dragón se seguía viendo)
local function Esconder(p, suelta)
    local ok, err = pcall(Osi.SetOnStage, suelta, 0)
    Aviso("%s: la suelta %s, fuera de escena: %s", p, suelta, ok and "ok" or ("ERROR " .. tostring(err)))
    Ext.Timer.WaitFor(MIRAR_SUELTA, function()
        if M().PlazaDe(p) == nil then return end
        local _, escena = pcall(Osi.IsOnStage, suelta)
        Cliente({ mirar = suelta, personaje = p, escena = tostring(escena) })
    end)
end

-- Las que se hicieron invisibles (en la partida, por si se guarda montado) vuelven a verse al desmontar, baje como baje
local function Devolver()
    for suelta in pairs(PersistentVars.SubirInvisibles or {}) do
        pcall(Osi.SetVisible, suelta, 1)
        Aviso("la suelta %s vuelve a ser visible", suelta)
    end
    PersistentVars.SubirInvisibles = nil
end

local function Sacar(suelta, s)
    Devolver()
    Poner(suelta, s)
    pcall(Osi.SetOnStage, suelta, 1)
    Poner(suelta, s)
end

-- Subir: el estado ya está puesto y el cliente ya ve el modelo nuevo (o no ha contestado)
local function Empezar(p, e, como)
    if enCurso[p] ~= e or e.empezado or not e.montado or not e.visto then return end
    e.empezado = true
    Poner(p, e.montura)
    Ext.Timer.WaitFor(ESPERA_ANIM, function()
        if enCurso[p] ~= e then return end
        local ok, err = pcall(Osi.PlayAnimation, p, M().SubirBajarDatos.Subir, "")
        Aviso("%s sube a %s (%s, %s, %d ms; %s): animación %s; está en %s, la suelta en %s", p, e.clave, e.grupo, e.a.forma, e.a.subir.ms,
            como, ok and "pedida" or ("ERROR " .. tostring(err)), Donde(p), Texto(e.montura))
        Ext.Timer.WaitFor(ESPERA_MOSTRAR, function()
            Cliente({ mostrar = p, escala = Escala(p), ms = e.a.subir.ms })
            Ext.Timer.WaitFor(ESCONDER, function() Esconder(p, e.suelta) end)
        end)
        Ext.Timer.WaitFor(e.a.subir.ms, function()
            if enCurso[p] == e then enCurso[p] = nil end
            Aviso("%s: fin de subir a %s; está en %s", p, e.clave, Donde(p))
        end)
    end)
end

-- Subir a la montura suelta `suelta`. montar(): pide el aspecto y el estado (sin esconder la suelta); deshacer(): si no se
-- llega a montar. false si no toca animación (Cria.lua sigue como siempre)
local function Subir(personaje, clave, suelta, cuerpo, montar, deshacer)
    local p = Id(personaje)
    if enCurso[p] then
        Aviso("%s ya está a medio %s: se espera", p, enCurso[p].que)
        return true
    end
    local datos = M().SubirBajarDatos.Monturas[clave]
    local grupo = datos and (datos[GrupoDe(p, cuerpo) or ""] or datos.HUM_M)
    local motivo = datos == nil and "montura sin animaciones" or Es(p, Osi.IsInCombat) and "en combate"
        or M().PlazaDe(p) and "va en otra montura" or nil
    local okS, s = pcall(Sitio, suelta)
    if motivo == nil and (not okS or s == nil) then motivo = "no se sabe cómo está la montura: " .. tostring(s) end
    if motivo then
        Aviso("%s sube a %s sin animación (%s)", p, clave, motivo)
        return false
    end
    local e = { que = "subir", clave = clave, suelta = Id(suelta), montura = s }
    enCurso[p] = e
    local meta = AlMundo(s, grupo.subir.terreno)
    local dist = Osi.GetDistanceToPosition(p, meta.x, meta.y, meta.z) or 0
    Aviso("%s sube a %s (cuerpo %s, %s): montura en %s; va a %s, a %.1f m", p, clave, tostring(cuerpo), grupo.forma,
        Texto(s), Texto(meta), dist)
    local llegado = false
    local function Llegar(como)
        if llegado or enCurso[p] ~= e then return end
        llegado = true
        local okA, ahora = pcall(Sitio, e.suelta)   -- por si la suelta se ha movido mientras venía
        if okA and ahora then e.montura = ahora end
        meta = AlMundo(e.montura, grupo.subir.terreno)
        local okD, queda = pcall(Osi.GetDistanceToPosition, p, meta.x, meta.y, meta.z)
        Aviso("%s junto a %s (%s; a %s m del punto)", p, clave, como, okD and string.format("%.2f", queda) or "?")
        Girarse(p, meta)
        Ext.Timer.WaitFor(ESPERA_GIRO, function()
            if enCurso[p] ~= e then return end
            -- el último palmo, para que no salte al cambiar el modelo
            local okP, aqui = pcall(Sitio, p)
            if okP and aqui and Distancia(aqui, meta) < 1 then
                meta.y = aqui.y
                Poner(p, meta)
            end
            Cliente({ personaje = p, que = "subir", sitio = { e.montura.x, e.montura.y, e.montura.z }, giro = e.montura.q })
            montar()
            Ext.Timer.WaitFor(ESPERA_MONTAR, function()
                if enCurso[p] ~= e or e.montado then return end
                enCurso[p] = nil
                Aviso("%s no ha llegado a montar en %s: se deshace", p, clave)
                Cliente({ mostrar = p, escala = Escala(p) })
                deshacer()
            end)
        end)
    end
    if dist < 0.25 then
        Llegar("ya estaba")
        return true
    end
    local x, y, z = meta.x, meta.y, meta.z
    local okV, vx, vy, vz = pcall(Osi.FindValidPosition, x, y, z, 2, p, 1)
    if okV and type(vx) == "number" then x, y, z = vx, vy, vz end
    local evento = "MNT_SubirBajar_" .. p .. "_" .. math.floor(Ext.Utils.MonotonicTime())
    yendo[evento] = function()
        yendo[evento] = nil
        Llegar("ha llegado")
    end
    pcall(Osi.CharacterMoveToPosition, p, x, y, z, "Run", evento)
    Ext.Timer.WaitFor(math.floor(dist * 400) + 1500, function()   -- si no llega el aviso, una sola vez
        yendo[evento] = nil
        Llegar("tiempo agotado")
    end)
    return true
end

-- Bajar: el cliente ya ve el cuerpo del personaje (o no ha contestado)
local function APie(p, e, como)
    if enCurso[p] ~= e or e.apie or not e.quitado then return end
    e.apie = true
    Poner(p, e.pie)
    enCurso[p] = nil
    Aviso("%s ha bajado de %s (%s): está en %s; la suelta, en %s", p, e.clave, como, Donde(p), e.suelta and Donde(e.suelta) or "-")
end

-- Bajar con animación; false si no toca (Montura.lua quita el estado como siempre)
local function Bajar(personaje)
    local p = Id(personaje)
    if enCurso[p] then
        Aviso("%s ya está a medio %s: se espera", p, enCurso[p].que)
        return true
    end
    local plaza = M().PlazaDe(p)
    if plaza == nil then return false end
    local genet = M().MonturasDatos.Genets[plaza.genet]
    local grupo = genet and genet.Grupo
    local datos = M().SubirBajarDatos
    local a = datos.Monturas[plaza.montura] and datos.Monturas[plaza.montura][grupo or ""]
    local motivo = a == nil and "sin animaciones para " .. tostring(plaza.genet) or Es(p, Osi.IsInCombat) and "en combate"
        or Volando(p) and "volando" or nil
    local okS, s = pcall(Sitio, p)
    if motivo == nil and (not okS or s == nil) then motivo = "no se sabe cómo está: " .. tostring(s) end
    if motivo then
        Aviso("%s baja de %s sin animación (%s)", p, plaza.montura, motivo)
        return false
    end
    local e = { que = "bajar", clave = plaza.montura, suelta = SueltaDe(p, plaza.montura), montura = s }
    enCurso[p] = e
    local ok, err = pcall(Osi.PlayAnimation, p, datos.Bajar, "")
    Aviso("%s baja de %s (%s, %s, %d ms): animación %s; está en %s; suelta %s", p, plaza.montura, grupo, a.forma, a.bajar.ms,
        ok and "pedida" or ("ERROR " .. tostring(err)), Texto(s), tostring(e.suelta))
    Ext.Timer.WaitFor(a.bajar.ms - datos.MargenFinal - ANTES_DEL_FINAL - SALE_SUELTA, function()
        if enCurso[p] ~= e then return end
        local ahora = M().PlazaDe(p)
        if ahora == nil or ahora.estado ~= plaza.estado then
            enCurso[p] = nil
            Aviso("%s ya no va en %s: no hay que bajarlo", p, plaza.montura)
            return
        end
        local okT, t = pcall(Sitio, p)
        if okT and t then e.montura = t end
        e.pie = EnElSuelo(AlMundo(e.montura, a.bajar.terreno))
        if e.suelta then Sacar(e.suelta, e.montura) end
        Ext.Timer.WaitFor(SALE_SUELTA, function()
            if enCurso[p] ~= e then return end
            Aviso("%s: se quita el estado de %s; montura en %s, suelta en %s, personaje a %s", p, plaza.montura, Texto(e.montura),
                e.suelta and Donde(e.suelta) or "-", Texto(e.pie))
            Cliente({ personaje = p, que = "bajar", grupo = grupo, sitio = { e.pie.x, e.pie.y, e.pie.z }, giro = e.pie.q })
            if not M().Desmontar(p) then Aviso("%s: no llevaba el estado de plaza", p) end
            Ext.Timer.WaitFor(3000, function()   -- pase lo que pase, no se queda a medias
                if enCurso[p] == e then
                    enCurso[p] = nil
                    Aviso("%s: sin el aviso Desmontado; se deja", p)
                end
            end)
        end)
    end)
    return true
end

-- Dónde tiene que salir la montura suelta de quien baja con animación (Cria.lua, AlDesmontar); nil si baja sin ella
local function Destino(personaje)
    local e = enCurso[Id(personaje)]
    return e and e.que == "bajar" and e.pie and e.montura or nil
end

local function Colocar(guid, s)
    s.q = s.q or AlMundo({ x = 0, y = 0, z = 0, fx = 0, fz = -1 }, { 0, 0, s.fx, s.fz }).q
    Poner(guid, s)
end

Ext.RegisterNetListener(CANAL, function(_, carga)
    local ok, m = pcall(Ext.Json.Parse, carga)
    if not ok or type(m) ~= "table" then return end
    if m.seVe then
        -- el cliente sigue dibujando la suelta con su jinete montado: se esconde también su imagen
        Aviso("la suelta %s se sigue viendo (en escena: %s): se hace invisible", m.suelta, tostring(m.escena))
        pcall(Osi.SetOnStage, m.suelta, 0)
        pcall(Osi.SetVisible, m.suelta, 0)
        PersistentVars.SubirInvisibles = PersistentVars.SubirInvisibles or {}
        PersistentVars.SubirInvisibles[m.suelta] = true
        return
    end
    local e = enCurso[m.personaje]
    if e == nil or e.que ~= m.que or e.visto then return end
    e.visto = true
    local como = string.format("el cliente ve el modelo nuevo a los %s ms", tostring(m.ms))
    if e.que == "subir" then Empezar(m.personaje, e, como) else APie(m.personaje, e, como) end
end)

Ext.Osiris.RegisterListener("EntityEvent", 2, "after", function(_, evento)
    local f = yendo[evento]
    if f then f() end
end)

local function AlMontar(personaje, montura, genet)
    local p = Id(personaje)
    local e = enCurso[p]
    if e == nil or e.que ~= "subir" or e.clave ~= montura then return end
    e.montado = true
    e.grupo = M().MonturasDatos.Genets[genet].Grupo
    e.a = M().SubirBajarDatos.Monturas[montura][e.grupo]
    if e.visto then return Empezar(p, e, "modelo visto antes del aviso") end
    Ext.Timer.WaitFor(ESPERA_VISTO, function()
        e.visto = true
        Empezar(p, e, "sin señal del cliente")
    end)
end

local function AlDesmontar(personaje)
    local p = Id(personaje)
    Devolver()
    local e = enCurso[p]
    if e == nil or e.que ~= "bajar" or e.pie == nil then return end
    e.quitado = true
    if e.visto then return APie(p, e, "cuerpo visto antes del aviso") end
    Ext.Timer.WaitFor(ESPERA_VISTO, function() APie(p, e, "sin señal del cliente") end)
end

MNTSubirBajar.Subir, MNTSubirBajar.Bajar, MNTSubirBajar.Destino, MNTSubirBajar.Colocar = Subir, Bajar, Destino, Colocar
M().Suscribir("Montado", AlMontar)
M().Suscribir("Desmontado", AlDesmontar)

-- Al cargar o cambiar de nivel no queda nada a medias
Ext.Osiris.RegisterListener("LevelGameplayStarted", 2, "after", function(_, _)
    enCurso, yendo = {}, {}
    Devolver()
end)
