-- Monturas de Faerûn, servidor: cada montura se consigue en un momento de la historia (MOMENTS_HISTORIA.md; pas del mod
-- de proves, proves 202-213, l'usuari 2026-12-12). Momentos en CriaDatos.Momentos (cria.py). Formas:
-- - regalo: cuando el juego pone un flag (FlagSet; si es en un diálogo, 3 s después de acabar, para que salga el aviso
--   grande del objeto), el objeto va al inventario de quien lo ha hecho. Al cargar, si ya había pasado y no se dio, se
--   da. Lobo: el fin de la pelea contra los druidas de la sombra (el juego quita un flag y lo apunta en el diario) con
--   Plata vivo. Dragón: al cuerpo de Ansur, como botín; el esquelético si se leyó entero el libro de Thay.
-- - botin: en el inventario de un personaje del juego (se pone una vez, al entrar en su nivel).
-- - jaula: jaula con candado (tirada de 15) y un cachorro dentro; al abrirla el cachorro huye y quien la abre recibe
--   el cuerno.
-- Los objetos son los cuernos y los huevos de Cria.lua. Botones «Ir a …» (contenedor «Monturas: historia»).
-- Lua y no goals de Osiris: los goals de un mod solo se compilan en partida nueva (prueba 161). Todo al registro,
-- «[Monturas] Historia».
MNTHistoria = {}

local DISTANCIA_JAULA = 3.5   -- m: «Ir a» deja al jugador a esta distancia de la jaula (prueba 212)

local function Aviso(texto, ...)
    Ext.Utils.Print("[Monturas] Historia: " .. string.format(texto, ...))
end

local function Id(guid)
    return type(guid) == "string" and string.sub(guid, -36) or nil
end

Ext.Vars.RegisterModVariable(ModuleUUID, "MNTHistoria", {})

local function Estado()
    local h = Ext.Vars.GetModVariables(ModuleUUID).MNTHistoria
    if type(h) ~= "table" then h = {} end
    return h
end

local function GuardarEstado(h)
    Ext.Vars.GetModVariables(ModuleUUID).MNTHistoria = h
end

local function Anfitrion()
    local ok, p = pcall(Osi.GetHostCharacter)
    return ok and Id(p) or nil
end

local function Nivel()
    local ok, r = pcall(Osi.GetRegion, Anfitrion())
    return ok and r or nil
end

local function Flag(flag, objeto)
    local ok, v = pcall(Osi.GetFlag, flag, objeto or Anfitrion())
    return ok and v == 1
end

local MOMENTOS, POR_FLAG, POR_FIN = {}, {}, {}
for _, m in ipairs(CriaDatos.Momentos or {}) do
    MOMENTOS[m.clave] = m
    if m.flag then POR_FLAG[string.sub(m.flag, -36)] = m end
    if m.flagFin then POR_FIN[string.sub(m.flagFin, -36)] = m end
end

local function Diario(m)
    for _, fila in ipairs(Osi.DB_Players:Get(nil)) do
        local ok, v = pcall(Osi.QuestUpdateIsUnlocked, fila[1], m.diario, m.diarioPaso)
        if ok and v == 1 then return true end
    end
    return false
end

local function Pasado(m)
    if m.diario then return Diario(m) end
    return Flag(m.flag, m.flagDe)
end

-- El objeto del momento al inventario de alguien (o al botín de m.en)
local function Entregar(m, personaje, motivo)
    local h = Estado()
    if h[m.clave] then
        Aviso("%s (%s): ya se dio (%s); nada", m.clave, motivo, tostring(h[m.clave]))
        return
    end
    personaje = personaje or Anfitrion()
    local objeto = m.objeto
    if m.objetoAlt and m.flagAlt and Flag(m.flagAlt) then objeto = m.objetoAlt end
    local destino, aviso = personaje, 1
    if m.en then destino, aviso = m.en, 0 end
    local ok, err = pcall(Osi.TemplateAddTo, objeto, destino, 1, aviso)
    if not ok then
        Aviso("%s (%s): ERROR al dar %s a %s: %s", m.clave, motivo, objeto, tostring(destino), tostring(err))
        return
    end
    h[m.clave] = (destino == m.en and "en el botín de " or "dado a ") .. tostring(destino)
    GuardarEstado(h)
    Aviso("%s (%s): %s recibe %s%s", m.clave, motivo, tostring(destino), objeto,
        objeto == m.objetoAlt and (" (la variante del flag " .. tostring(m.flagAlt) .. ")") or "")
end

local function Regalo(m, quien, motivo)
    if m.vivo then
        local okD, muerto = pcall(Osi.IsDead, m.vivo)
        if okD and muerto == 1 then
            Aviso("%s (%s): %s está muerto: no hay montura", m.clave, motivo, m.vivo)
            return
        end
    end
    local personaje = Id(quien)
    local okJ, jugador = pcall(Osi.IsPlayer, personaje or "")
    if not (okJ and jugador == 1) then personaje = nil end
    Entregar(m, personaje, motivo)
end

local alAcabar = {}   -- [instancia de diálogo] = { { m, quien } }

Ext.Osiris.RegisterListener("FlagSet", 3, "after", function(flag, quien, dialogo)
    local m = POR_FLAG[Id(flag) or ""]
    if m == nil then return end
    Aviso("FlagSet %s (quien %s, diálogo %s): momento %s", tostring(flag), tostring(quien), tostring(dialogo), m.clave)
    local instancia = tonumber(dialogo)
    if instancia and instancia > 0 then
        alAcabar[instancia] = alAcabar[instancia] or {}
        table.insert(alAcabar[instancia], { m, quien })
        Aviso("%s: el objeto se entrega al acabar el diálogo %d", m.clave, instancia)
        return
    end
    Regalo(m, quien, "flag del juego")
end)

Ext.Osiris.RegisterListener("FlagCleared", 3, "after", function(flag, quien, _)
    local m = POR_FIN[Id(flag) or ""]
    if m == nil then return end
    Aviso("FlagCleared %s (quien %s): momento %s", tostring(flag), tostring(quien), m.clave)
    Regalo(m, quien, "fin de la pelea (flag quitado)")
end)

Ext.Osiris.RegisterListener("DialogEnded", 2, "after", function(dialogo, instancia)
    local lista = alAcabar[tonumber(instancia) or -1]
    if lista == nil then return end
    alAcabar[tonumber(instancia)] = nil
    for _, par in ipairs(lista) do
        Ext.Timer.WaitFor(3000, function() Regalo(par[1], par[2], "flag del juego, 3 s después del diálogo " .. tostring(dialogo)) end)
    end
end)

-- «Ir a»: la jaula, a DISTANCIA_JAULA de ella; un personaje u objeto (irA), a su lado; si no, el punto de los datos
local function PuntoIr(m)
    if m.forma == "jaula" then
        local x, y, z = m.x, m.y, m.z
        local dx, dz = (m.ix or x - 1) - m.x, (m.iz or z) - m.z
        local d = math.sqrt(dx * dx + dz * dz)
        if d < 0.01 then dx, dz, d = -1, 0, 1 end
        local lx, lz = x + dx / d * DISTANCIA_JAULA, z + dz / d * DISTANCIA_JAULA
        local okV, vx, vy, vz = pcall(Osi.FindValidPosition, lx, y, lz, 2, Anfitrion(), 1)
        if okV and type(vx) == "number" then lx, y, lz = vx, vy, vz end
        return lx, y, lz, "a " .. DISTANCIA_JAULA .. " m de la jaula"
    end
    if m.irA then
        local okI, esObjeto = pcall(Osi.IsItem, m.irA)
        local okC, esPersonaje = pcall(Osi.IsCharacter, m.irA)
        if (okI and esObjeto == 1) or (okC and esPersonaje == 1) then
            local okO, dueno = pcall(Osi.GetInventoryOwner, m.irA)
            local sitio = (okO and dueno and dueno ~= "") and dueno or m.irA
            local ok, x, y, z = pcall(Osi.GetPosition, sitio)
            if ok and type(x) == "number" then
                local okV, vx, vy, vz = pcall(Osi.FindValidPosition, x + 1.5, y, z, 3, Anfitrion(), 1)
                if okV and type(vx) == "number" then x, y, z = vx, vy, vz end
                return x, y, z, "junto a " .. tostring(sitio)
            end
        end
        local ok, x, y, z = pcall(Osi.GetPosition, m.irA)
        if ok and type(x) == "number" then return x, y, z, "trigger " .. m.irA end
        Aviso("%s: sin posición de %s: punto de los datos", m.clave, m.irA)
    end
    return m.ix or m.x, m.iy or m.y, m.iz or m.z, "datos"
end

local PonerCachorro

-- botín y jaula: se ponen una vez, al entrar en su nivel
local function Poner(m)
    local h = Estado()
    if h[m.clave] then return end
    if m.forma == "jaula" then
        local x, y, z = m.x, m.y, m.z
        local okJ, cuerpo = pcall(Osi.CreateAt, m.jaulaCuerpo, x, y, z, 0, 0, "")
        if okJ then h[m.clave .. "_cuerpo"] = Id(cuerpo) end
        local ok, puerta = pcall(Osi.CreateAt, m.jaula, x, y, z, 0, 0, "")
        puerta = ok and Id(puerta) or nil
        if puerta == nil then
            Aviso("%s: ERROR al poner la jaula en (%.1f, %.1f, %.1f)", m.clave, x, y, z)
            return
        end
        local okL = pcall(Osi.Lock, puerta, "NOKEY")
        h.jaulas = h.jaulas or {}
        h.jaulas[puerta] = m.clave
        h[m.clave] = "jaula " .. puerta
        h[m.clave .. "_objeto"] = puerta
        h[m.clave .. "_punto"] = { x, y, z }
        GuardarEstado(h)
        Aviso("%s: jaula %s (cuerpo %s) cerrada con candado (%s) en (%.1f, %.1f, %.1f) (%s)", m.clave, puerta,
            tostring(h[m.clave .. "_cuerpo"]), okL and "ok" or "ERROR", x, y, z, m.donde)
        PonerCachorro(m, x, y, z)
    elseif m.forma == "botin" then
        local okE, existe = pcall(Osi.Exists, m.npc)
        if not (okE and existe == 1) then
            Aviso("%s: %s no está en este nivel", m.clave, m.npc)
            return
        end
        local ok, err = pcall(Osi.TemplateAddTo, m.objeto, m.npc, 1, 0)
        if not ok then
            Aviso("%s: ERROR al poner %s en el botín de %s: %s", m.clave, m.objeto, m.npc, tostring(err))
            return
        end
        h[m.clave] = "en el botín de " .. m.npc
        GuardarEstado(h)
        local okD, muerto = pcall(Osi.IsDead, m.npc)
        Aviso("%s: %s en el botín de %s%s", m.clave, m.objeto, m.npc, okD and muerto == 1 and " (ya muerto)" or "")
    end
end

-- Cachorros de otra partida junto al nuestro (prueba 218: el del mod de pruebas, 1afd2070, puesto el 12-12 y guardado
-- en la partida): los personajes de la misma plantilla a 4 m del nuestro se borran (una vez por carga).
-- Prueba 219 (el usuario: «seguim amb dos dientes de sable a la gàbia, un més gran que l'altre»): el registre decía
-- «borrado» y en cada carga volvía a salir: CreateAt(…, 0, …) los crea permanentes y RequestDeleteTemporary solo borra
-- los temporales (no falla, no hace nada). Ahora RequestDelete, fuera de escena (SetOnStage 0) por si acaso, y 1 s
-- después se comprueba si sigue existiendo.
local function LimpiarCachorros(m)
    local h = Estado()
    local nuestro = h[m.clave .. "_cachorro"]
    if not m.cachorro or nuestro == nil or nuestro == "suelto" then return end
    local okP, x, y, z = pcall(Osi.GetPosition, nuestro)
    if not okP or x == nil then return end
    local plantilla = Id(m.cachorro)
    local ok, res = pcall(function()
        local l = {}
        for _, e in ipairs(Ext.Entity.GetAllEntitiesWithComponent("ServerCharacter")) do
            local uuid = e.Uuid and e.Uuid.EntityUuid
            local t = e.Transform and e.Transform.Transform.Translate
            local tpl = e.ServerCharacter.Template
            local raiz = tpl and (tpl.ParentTemplateId ~= "" and tpl.ParentTemplateId or tpl.Id)
            if uuid and uuid ~= Id(nuestro) and t and (t[1] - x) ^ 2 + (t[3] - z) ^ 2 < 16 and math.abs(t[2] - y) < 4
                and (raiz == plantilla or (tpl and tpl.Id == plantilla)) and Osi.IsPlayer(uuid) ~= 1 then
                local okS = pcall(Osi.SetOnStage, uuid, 0)
                local okB, errB = pcall(Osi.RequestDelete, uuid)
                l[#l + 1] = string.format("%s (%s): fuera de escena %s, RequestDelete %s", uuid, tpl and tpl.Name or "?",
                    okS and "ok" or "ERROR", okB and "ok" or ("ERROR " .. tostring(errB)))
                Ext.Timer.WaitFor(1000, function()
                    local okE, existe = pcall(Osi.ObjectExists, uuid)
                    local okO, escena = pcall(Osi.IsOnStage, uuid)
                    Aviso("%s: cachorro sobrante %s 1 s después: existe %s, en escena %s", m.clave, uuid,
                        okE and tostring(existe) or "?", okO and tostring(escena) or "?")
                end)
            end
        end
        return table.concat(l, ", ")
    end)
    Aviso("%s: cachorros de otra partida junto al nuestro (%s): {%s}", m.clave, tostring(nuestro),
        ok and res or ("ERROR " .. tostring(res)))
end

PonerCachorro = function(m, x, y, z)
    local h = Estado()
    if not m.cachorro or h[m.clave .. "_cachorro"] then return end
    local ok, c = pcall(Osi.CreateAt, m.cachorro, x, y, z, 0, 0, "")
    c = ok and Id(c) or nil
    if c == nil then
        Aviso("%s: ERROR al poner el cachorro en (%.1f, %.1f, %.1f)", m.clave, x, y, z)
        return
    end
    local okF = pcall(Osi.SetFaction, c, m.faccion)
    local okE = pcall(Osi.ApplyStatus, c, m.estadoCachorro, -1, 1)
    local okC = pcall(Osi.SetCanJoinCombat, c, 0)
    h[m.clave .. "_cachorro"] = c
    GuardarEstado(h)
    Aviso("%s: cachorro %s en la jaula: facción %s, estado %s, sin combate %s", m.clave, c, okF and "ok" or "ERROR",
        okE and "ok" or "ERROR", okC and "ok" or "ERROR")
    -- prueba 215: el usuario vio dos cachorros (uno más pequeño). Quién más hay a 4 m de la jaula (una vez, al ponerlo):
    -- en partidas usadas con el mod de pruebas antiguo (203-208), su cachorro y su jaula se quedaron guardados
    local okV, cerca = pcall(function()
        local l = {}
        for _, e in ipairs(Ext.Entity.GetAllEntitiesWithComponent("ServerCharacter")) do
            local t = e.Transform and e.Transform.Transform.Translate
            if t and (t[1] - x) ^ 2 + (t[3] - z) ^ 2 < 16 and math.abs(t[2] - y) < 4 then
                l[#l + 1] = string.format("%s (%s)", e.Uuid and e.Uuid.EntityUuid or "?",
                    e.ServerCharacter.Template and e.ServerCharacter.Template.Name or "?")
            end
        end
        return table.concat(l, ", ")
    end)
    Aviso("%s: personajes a 4 m de la jaula: {%s}", m.clave, okV and cerca or ("ERROR " .. tostring(cerca)))
    LimpiarCachorros(m)
end

local function SoltarCachorro(m, quien)
    local h = Estado()
    local c = h[m.clave .. "_cachorro"]
    if c == nil then return end
    local okC, cx, cy, cz = pcall(Osi.GetPosition, c)
    local okQ, qx, _, qz = pcall(Osi.GetPosition, quien)
    if not (okC and type(cx) == "number") then return end
    local dx, dz = 1, 0
    if okQ and type(qx) == "number" then
        dx, dz = cx - qx, cz - qz
        local d = math.sqrt(dx * dx + dz * dz)
        if d < 0.01 then dx, dz = 1, 0 else dx, dz = dx / d, dz / d end
    end
    local x, y, z = cx + dx * 15, cy, cz + dz * 15
    local okV, vx, vy, vz = pcall(Osi.FindValidPosition, x, y, z, 5, c, 1)
    if okV and type(vx) == "number" then x, y, z = vx, vy, vz end
    local okM = pcall(Osi.CharacterMoveToPosition, c, x, y, z, "Run", "")
    Aviso("%s: el cachorro %s sale de la jaula y huye hacia (%.1f, %.1f, %.1f): %s", m.clave, c, x, y, z, okM and "ok" or "ERROR")
    Ext.Timer.WaitFor(8000, function()
        pcall(Osi.SetOnStage, c, 0)
        local okD = pcall(Osi.RequestDelete, c)
        local hh = Estado(); hh[m.clave .. "_cachorro"] = nil; GuardarEstado(hh)
        Aviso("%s: el cachorro %s se va (borrado %s)", m.clave, c, okD and "ok" or "ERROR")
    end)
end

-- Con el jugador ya allí («Ir a»): la jaula y el cachorro en su punto; si no existen, se vuelven a poner
local function Revisar(m)
    if m.forma ~= "jaula" then return end
    local h = Estado()
    if type(h[m.clave]) ~= "string" then return end
    if h[m.clave .. "_cachorro"] == nil then PonerCachorro(m, m.x, m.y, m.z) end
    h = Estado()
    local rehacer = false
    for _, campo in ipairs({ "_objeto", "_cuerpo", "_cachorro" }) do
        local obj = h[m.clave .. campo]
        if obj then
            local okE, existe = pcall(Osi.Exists, obj)
            if not (okE and existe == 1) then
                Aviso("%s: revisión: %s %s ya no existe", m.clave, campo, obj)
                if campo == "_objeto" then rehacer = true end
            else
                local okP, ox, oy, oz = pcall(Osi.GetPosition, obj)
                if okP and type(ox) == "number" then
                    local d = math.sqrt((ox - m.x) ^ 2 + (oy - m.y) ^ 2 + (oz - m.z) ^ 2)
                    if d > 1.0 then
                        pcall(Osi.TeleportToPosition, obj, m.x, m.y, m.z, "", 0, 0, 0, 0, 1)
                        Aviso("%s: revisión: %s %s estaba a %.1f m de su punto: vuelve", m.clave, campo, obj, d)
                    end
                end
            end
        end
    end
    if rehacer then
        h[m.clave], h[m.clave .. "_objeto"], h[m.clave .. "_cuerpo"], h[m.clave .. "_punto"] = nil, nil, nil, nil
        if h.jaulas then for k, v in pairs(h.jaulas) do if v == m.clave then h.jaulas[k] = nil end end end
        GuardarEstado(h)
        Poner(m)
    end
end

-- jaula abierta: el cachorro huye y el cuerno, a quien la abre (el personaje del grupo más cercano)
Ext.Osiris.RegisterListener("Opened", 1, "after", function(objeto)
    local h = Estado()
    local clave = h.jaulas and h.jaulas[Id(objeto) or ""]
    if clave == nil then return end
    Aviso("jaula de %s abierta (%s)", clave, tostring(objeto))
    local m = MOMENTOS[clave]
    h.jaulas[Id(objeto)] = nil
    h[clave] = nil
    GuardarEstado(h)
    local cerca, mejor = nil, 1e9
    for _, fila in ipairs(Osi.DB_Players:Get(nil)) do
        local okD, d = pcall(Osi.GetDistanceTo, fila[1], objeto)
        if okD and type(d) == "number" and d < mejor then cerca, mejor = Id(fila[1]), d end
    end
    SoltarCachorro(m, cerca)
    Entregar(m, cerca, "jaula abierta")
end)

Ext.Osiris.RegisterListener("LevelGameplayStarted", 2, "after", function(nivel, _)
    Ext.Timer.WaitFor(2000, function()
        local h = Estado()
        for _, m in ipairs(CriaDatos.Momentos or {}) do
            if (m.forma == "botin" or m.forma == "jaula") and m.nivel == nivel then
                Poner(m)
                if m.forma == "jaula" then LimpiarCachorros(m) end
            elseif m.forma == "regalo" and (m.flag or m.diario) and (m.en == nil or m.nivel == nivel) and not h[m.clave] then
                if Pasado(m) then Regalo(m, nil, "al cargar (el momento ya había pasado)") end
            end
        end
        local resumen = {}
        for _, m in ipairs(CriaDatos.Momentos or {}) do
            resumen[#resumen + 1] = m.clave .. ": " .. tostring(Estado()[m.clave] or "pendiente")
        end
        Aviso("al cargar %s: %s", tostring(nivel), table.concat(resumen, "; "))
    end)
end)

-- Botón «Darme las pruebas contra Kagha»: los objetos del juego (como DEN_ShadowDruid_Debug_GiveKaghaLetter)
function MNTHistoria.DarPruebas(personaje, clave)
    local m = MOMENTOS[clave]
    for _, obj in ipairs(m.pruebas or {}) do
        local ok, err = pcall(Osi.ToInventory, obj, personaje, 1, 1, 0)
        Aviso("%s: prueba %s a %s: %s", clave, obj, personaje, ok and "ok" or ("ERROR " .. tostring(err)))
    end
end

-- Botones «Ir a …»: en otro nivel, el grupo viaja (TeleportPartiesToLevelWithMovie) y, al cargar, al sitio
local function Llevar(personaje, m, motivo)
    local x, y, z, de = PuntoIr(m)
    local ok, err = pcall(Osi.TeleportToPosition, personaje, x, y, z, "", 1, 1, 1, 0, 1)
    Aviso("%s: %s va a %s: (%.1f, %.1f, %.1f, %s) %s: %s", motivo, personaje, m.clave, x, y, z, de, tostring(m.donde),
        ok and "ok" or ("ERROR " .. tostring(err)))
    if ok then Ext.Timer.WaitFor(3000, function() Revisar(m) end) end
end

function MNTHistoria.IrA(personaje, clave)
    local m = MOMENTOS[clave]
    local aqui = Nivel()
    if m.nivel == aqui then
        Llevar(personaje, m, "prueba")
        return
    end
    local h = Estado()
    h.yendo = { clave = clave, personaje = personaje }
    GuardarEstado(h)
    local ok, err = pcall(Osi.TeleportPartiesToLevelWithMovie, m.nivel, "", "")
    Aviso("prueba: %s va a %s: de %s a %s (cambio de nivel): %s", personaje, clave, tostring(aqui), m.nivel,
        ok and "ok" or ("ERROR " .. tostring(err)))
    if not ok then
        h.yendo = nil
        GuardarEstado(h)
        pcall(Osi.OpenMessageBox, personaje, MNTTexto.T("viaje_error", tostring(m.nivel)))
    end
end

Ext.Osiris.RegisterListener("LevelGameplayStarted", 2, "after", function(nivel, _)
    local h = Estado()
    local y = h.yendo
    if type(y) ~= "table" then return end
    local m = MOMENTOS[y.clave]
    if m == nil or m.nivel ~= nivel then return end
    h.yendo = nil
    GuardarEstado(h)
    Ext.Timer.WaitFor(1500, function() Llevar(y.personaje or Anfitrion(), m, "llegada a " .. nivel) end)
end)
