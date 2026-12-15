-- Monturas de Faerûn, servidor: montar y desmontar. Se pide con los estados de petición MNT_PEDIR_<MONTURA> y
-- MNT_PEDIR_DESMONTAR (los aplican los botones del contenedor «Monturas» y cualquier conjuro u objeto de otro mod) o
-- con la API de abajo.
-- Montar: el personaje se transforma (estado POLYMORPHED de una plaza: plantilla de la montura con su cuerpo de jinete).
-- Antes, el cliente (MonturaCliente.lua) reconoce el cuerpo del personaje por su esqueleto y copia su aspecto al visual
-- de la plaza; al responder, aquí se pone el estado. Cada cuerpo de cada montura tiene varias plazas (una por personaje
-- montado a la vez): se elige la primera que no lleve otro personaje del grupo. Desmontar: stats (quita todos los
-- estados). Al cargar partida el visual vuelve por defecto: a quien siga montado se le vuelve a copiar el aspecto y se
-- le quita y se le vuelve a poner el estado. Del aspecto del personaje solo se LEE: nunca escribirlo (en las pruebas
-- de Pruebas Umbra, RemoveCustomVisualOvirride borró las piezas de creación de personaje originales).
-- API para otros mods (README.md): Mods.MNT_MonturasDeFaerun.Montar(personaje, montura[, ocultar]), .Desmontar(personaje),
-- .PlazaDe(personaje), .Monturas(), .CuerposDe(montura), .Suscribir("Montado"|"Desmontado", funcion) y el registro de
-- paquetes (Registro.lua).

local CANAL = "MNT_Aspecto"            -- servidor → cliente: { personaje, plantilla, montura, plazas = { [cuerpo] = n } }
local CANAL_RESP = "MNT_AspectoResp"   -- cliente → servidor: { personaje, genet, plaza, texto }
local CANAL_PASOS = "MNT_ContarPasos"  -- servidor → cliente: guid de una criatura de prueba recién invocada (prueba 144)
local CANAL_INCLINACION = "MNT_Inclinacion"  -- servidor → cliente: guid del que pulsa «Prueba: inclinación» (prueba 164)
local CANAL_MENU = "MNT_MenuPrueba"   -- servidor → cliente: guid del rothe de «Prueba: menú de la montura» (prueba 190)
local rotheMenu = nil                 -- el rothe de esa prueba (uno solo: el anterior se borra)
local ESPERA_CLIENTE = 3000            -- ms: sin respuesta del cliente, no se monta (el cuerpo lo reconoce el cliente)
local ESPERA_REPONER = 300             -- ms entre quitar y volver a poner el estado al rehacer el visual
local ESPERA_INFORME = 2000
local esperando = {}                   -- [guid] = { montura, rehacer }
-- Prueba 200: piezas de la montura que no se ven, por personaje (trozos del nombre del visual de la pieza: "_Marfega",
-- "_Armadura_"). Las pide otro mod con Montar(personaje, montura, ocultar) (el de proves: las que la cría no lleva).
-- Van en la partida (PersistentVars) para rehacer igual el visual al cargar o al volver de un diálogo.
PersistentVars = PersistentVars or {}
local function Ocultas()
    PersistentVars.Ocultas = PersistentVars.Ocultas or {}
    return PersistentVars.Ocultas
end
local rehaciendo = {}                  -- [guid] = true mientras se rehace el visual (sin avisos de montar/desmontar)
local PLAZA_DE_ESTADO = {}             -- [estado] = { montura, genet, n }
local MONTURA_DE_PEDIR = {}            -- [estado de petición] = montura
local MONTURA_DE_BOTON = {}            -- [botón] = montura (registro)
local suscriptores = { Montado = {}, Desmontado = {} }
-- Diálogos (el usuario, 2026-12-06: los compañeros montados no comentaban; «farem B»): el estado de plaza ya no lleva
-- SG_DropForNonMutingDialog (el juego lo trata como «no puede hablar»: sin comentarios ni conversaciones de grupo). En
-- su lugar, en un diálogo de verdad (no automático: los comentarios lo son y se dicen montado) quien va montado baja al
-- unirse y vuelve a subir a la misma plaza al acabar. Sin avisos de montar/desmontar a otros mods; todo al registro.
local enDialogo = {}                   -- [guid] = { montura, genet, n, dialogo, instancia, volviendo }
-- Prueba 156 (155, el usuario: «al hablar desmonta, pero el diálogo no lo ve a tiempo y se ve al personaje montado»): la
-- transformación tarda en deshacerse en el cliente y la cámara del diálogo ya está puesta. Fundido a negro al unirse al
-- diálogo; se quita cuando el cliente avisa de que ya se ve a pie (CANAL_BAJADA) o, como mucho, a los ESPERA_BAJADA ms
local CANAL_BAJADA = "MNT_Bajada"      -- servidor → cliente: guid que baja para un diálogo; cliente → servidor: ya se ve a pie
local ESPERA_BAJADA = 2500
local FUNDIDO = 0.1                    -- s hasta el negro
local ACLARADO = 0.4                   -- s del negro a la imagen
local fundidos = {}                    -- [instancia] = { id, actor, pendientes = { [guid] = true }, t0 }

-- Índices de MonturasDatos (se rehacen cuando otro mod registra monturas o cuerpos)
local function Indexar()
    PLAZA_DE_ESTADO, MONTURA_DE_PEDIR, MONTURA_DE_BOTON = {}, {}, {}
    for clau_m, m in pairs(MonturasDatos.Monturas) do
        MONTURA_DE_PEDIR[m.Pedir] = clau_m
        if m.Boton then MONTURA_DE_BOTON[m.Boton] = clau_m end
        for clau_g, g in pairs(m.Genets) do
            for n, p in ipairs(g.Plazas) do
                PLAZA_DE_ESTADO[p.Estado] = { montura = clau_m, genet = clau_g, n = n }
            end
        end
    end
end
Indexar()
table.insert(MNTRegistro.AlCambiar, Indexar)

-- Con la hora en ms (el usuario, 2026-12-13: «quan canvies o desmontes d'un drac hi ha un temps d'espera llarg»: ver en
-- qué paso se va el tiempo)
local function Aviso(texto, ...)
    Ext.Utils.Print(string.format("[Monturas] [%d ms] ", math.floor(Ext.Utils.MonotonicTime())) .. string.format(texto, ...))
end

-- Avisa a los suscriptores de otros mods (los errores de un suscriptor no paran a los demás)
local function Emitir(evento, ...)
    for _, f in ipairs(suscriptores[evento]) do
        local ok, err = pcall(f, ...)
        if not ok then Aviso("error en un suscriptor de %s: %s", evento, tostring(err)) end
    end
end

local function Id(guid)
    return type(guid) == "string" and string.sub(guid, -36) or nil
end

local function Campo(f)
    local ok, v = pcall(f)
    return ok and tostring(v) or "?"
end

-- Plaza que ocupa el personaje: { montura, genet, n, estado } o nil
local function PlazaDe(guid)
    for estado, p in pairs(PLAZA_DE_ESTADO) do
        local ok, tiene = pcall(Osi.HasActiveStatus, guid, estado)
        if ok and tiene == 1 then
            return { montura = p.montura, genet = p.genet, n = p.n, estado = estado }
        end
    end
    return nil
end

-- Personajes del grupo (DB_Players)
local function Grupo()
    local lista = {}
    local ok, filas = pcall(function() return Osi.DB_Players:Get(nil) end)
    if ok and type(filas) == "table" then
        for _, f in ipairs(filas) do
            table.insert(lista, f[1])
        end
    end
    return lista
end

-- Para cada cuerpo de la montura, la primera plaza que no lleve otro personaje del grupo
local function PlazasLibres(guid, clau_m)
    local usadas = {}
    for _, j in ipairs(Grupo()) do
        if Id(j) ~= Id(guid) then
            local p = PlazaDe(j)
            if p and p.montura == clau_m then usadas[p.genet .. "/" .. p.n] = true end
        end
    end
    local libres = {}
    for clau_g, g in pairs(MonturasDatos.Monturas[clau_m].Genets) do
        for n = 1, #g.Plazas do
            if not usadas[clau_g .. "/" .. n] then
                libres[clau_g] = n
                break
            end
        end
    end
    return libres
end

local function Informe(guid, motivo, estado)
    local e = Ext.Entity.Get(guid)
    -- pisadas: tipo de pisada (StepsType) y stats del personaje, solo leídos (prueba 92: las pisadas del rothe no suenan
    -- como las suyas; el rothe es Hooves)
    Aviso("%s %s: estado %s %s, plantilla %s, visual %s, transformado %s, cuerpo %s, raza %s, pisadas %s (stats %s)", motivo,
        guid, estado,
        Campo(function() return Osi.HasActiveStatus(guid, estado) end), Campo(function() return Osi.GetTemplate(guid) end),
        Campo(function() return e.GameObjectVisual.RootTemplateId end), Campo(function() return e.ShapeshiftState ~= nil end),
        Campo(function() return e.CharacterCreationStats.BodyType end), Campo(function() return e.CharacterCreationStats.Race end),
        Campo(function() return e.Data.StepsType end), Campo(function() return e.Data.StatsId end))
end

-- Pide al cliente que reconozca el cuerpo y copie el aspecto; al responder se pone (o se rehace) el estado
-- Forma del cuerpo de creación de personaje (1: fuerte; 0 o nil si no tiene, p. ej. un PNJ)
local function FormaDe(guid)
    local ok, f = pcall(function() return Ext.Entity.Get(guid).CharacterCreationStats.BodyShape end)
    return ok and f or nil
end

local function PedirAspecto(guid, clau_m, plazas, rehacer)
    esperando[guid] = { montura = clau_m, rehacer = rehacer }
    -- a tots els clients (prueba 107: al cargar, un compañero que no se controlaba no tiene usuario asignado y
    -- PostMessageToClient no llegaba: «el cliente no ha respondido»). Cada cliente copia el aspecto; el servidor solo
    -- atiende la primera respuesta (esperando)
    local ok, err = pcall(Ext.Net.BroadcastMessage, CANAL, Ext.Json.Stringify({ personaje = guid, montura = clau_m,
        plazas = plazas, plantilla = Id(select(2, pcall(Osi.GetTemplate, guid))), forma = FormaDe(guid),
        ocultar = Ocultas()[guid] }))
    if not ok then
        esperando[guid] = nil
        Aviso("%s: no se ha podido avisar al cliente (%s)", guid, tostring(err))
        return
    end
    Ext.Timer.WaitFor(ESPERA_CLIENTE, function()
        if esperando[guid] ~= nil then
            esperando[guid] = nil
            Aviso("%s: el cliente no ha respondido; no se monta", guid)
        end
    end)
end

local function Montar(guid, clau_m, ocultar)
    if MonturasDatos.Monturas[clau_m] == nil then
        Aviso("montura desconocida: %s", tostring(clau_m))
        return false
    end
    local actual = PlazaDe(guid)
    if actual and actual.montura == clau_m then
        Aviso("%s ya va montado en %s", guid, clau_m)
        return false
    end
    if actual then
        pcall(Osi.RemoveStatus, guid, actual.estado)
    end
    Ocultas()[guid] = type(ocultar) == "table" and #ocultar > 0 and ocultar or nil
    if Ocultas()[guid] then
        Aviso("%s monta en %s sin estas piezas: {%s}", guid, clau_m, table.concat(ocultar, ", "))
    end
    PedirAspecto(guid, clau_m, PlazasLibres(guid, clau_m), false)
    return true
end

local function Desmontar(guid)
    local p = PlazaDe(guid)
    if p then
        pcall(Osi.RemoveStatus, guid, p.estado)
    end
    return p ~= nil
end

Ext.RegisterNetListener(CANAL_RESP, function(_, carga, _)
    local ok, d = pcall(Ext.Json.Parse, carga)
    if not ok or type(d) ~= "table" or d.personaje == nil then
        return
    end
    local e = esperando[d.personaje]
    if e == nil then
        return
    end
    esperando[d.personaje] = nil
    local genet = MonturasDatos.Monturas[e.montura].Genets[d.genet or ""]
    local plaza = genet and genet.Plazas[d.plaza or 0]
    if plaza == nil then
        Aviso("%s: %s", d.personaje, tostring(d.texto))
        pcall(Osi.OpenMessageBox, d.personaje, MNTTexto.T("sin_cuerpo"))
        return
    end
    Aviso("%s: %s %s plaza %d: %s; %s", d.personaje, e.montura, d.genet, d.plaza, tostring(d.texto),
        e.rehacer and "se rehace el visual" or "se pone el estado")
    if e.rehacer then
        rehaciendo[d.personaje] = true
        pcall(Osi.RemoveStatus, d.personaje, plaza.Estado)
        Ext.Timer.WaitFor(ESPERA_REPONER, function()
            pcall(Osi.ApplyStatus, d.personaje, plaza.Estado, -1, 1, d.personaje)
            Ext.Timer.WaitFor(ESPERA_REPONER, function() rehaciendo[d.personaje] = nil end)
        end)
    else
        pcall(Osi.ApplyStatus, d.personaje, plaza.Estado, -1, 1, d.personaje)
    end
end)

-- Contenedores «Monturas» y «Monturas: pruebas» (solo si hay criaturas nuevas antes de ser montura; si no, nil) para
-- todo el grupo (no para invocaciones) y a la barra de acciones. Los retirados (el usuario, 2026-12-11: «Monturas:
-- obsoletos» y «Monturas: pruebas» con sus botones) se quitan de las partidas guardadas.
local function DarContenedor(guid)
    if Osi.IsSummon(guid) == 1 then
        return
    end
    local quitados = {}
    for _, c in ipairs(MonturasDatos.Retirados or {}) do
        if Osi.HasSpell(guid, c) == 1 then
            pcall(Osi.RemoveSpell, guid, c, 0)
            table.insert(quitados, c)
        end
    end
    if #quitados > 0 then
        Aviso("contenedores y botones retirados quitados a %s: %s", guid, table.concat(quitados, ", "))
    end
    local dados = {}
    -- «Monturas» (Montar, Desmontar, armas de prueba) ya no se da (el usuario, 2026-12-15: «treu tots els altres botons de
    -- prova»): está en Retirados; sus hechizos siguen para otros mods
    for _, c in ipairs({ MonturasDatos.Pruebas }) do
        if c ~= nil and Osi.HasSpell(guid, c) ~= 1 then
            Osi.AddSpell(guid, c, 0, 1)
            table.insert(dados, c)
        end
    end
    if #dados == 0 then
        return
    end
    Aviso("contenedores dados a %s: %s", guid, table.concat(dados, ", "))
    Ext.Timer.WaitFor(3000, function() MNTBarra.Poner(guid, dados) end)
end

Ext.Osiris.RegisterListener("CharacterJoinedParty", 1, "after", function(personaje)
    pcall(DarContenedor, personaje)
end)

-- Al cargar partida o cambiar de nivel: el contenedor a todo el grupo y rehacer el visual de quien siga montado
Ext.Osiris.RegisterListener("LevelGameplayStarted", 2, "after", function(_, _)
    for _, j in ipairs(Grupo()) do
        pcall(DarContenedor, j)
        local p = PlazaDe(j)
        if p then
            Aviso("%s sigue montado en %s al cargar; se le vuelve a copiar el aspecto", j, p.montura)
            PedirAspecto(j, p.montura, { [p.genet] = p.n }, true)
        end
    end
end)

-- Conversaciones, prueba 191. Registro de la 190 (el usuario: «Parlar amb un npc no fa desapareixer la montura a la
-- conversa. Quan surts de la conversa si que estas desmuntat»): con SG_DropForNonMutingDialog en el estado de plaza y
-- los hechos DB_CurrentMutingStatuses borrados al montar, QRY_HasMutingStatusAndCache del juego (cada vez que mira si
-- el personaje puede hablar) apunta un intento ficticio (DB_AttemptingMutingStatuses con "SG_DropForNonMutingDialog_Dummy")
-- que no se borra mientras dura el estado. Ese hecho (1) lo deja mudo otra vez y (2) bloquea la retirada que el juego
-- pide antes de la conversación (DB_MutingStatuses_RemovalRequested espera a que no haya intentos): a los 3 s el juego
-- se rinde y empieza con el personaje montado; al volver a montar tras el diálogo el intento ficticio se borra, la
-- retirada pendiente se cumple y lo desmonta.
-- Ahora el estado de plaza NO lleva el grupo (nunca mudo, como antes de la 190) y del juego solo se usa la ESPERA: justo
-- antes de empezar una conversación de verdad (QRY_DropMutingStatussesAndWait: el juego ya ha decidido empezarla) a
-- quien habla montado se le quita el estado y se le pone un hecho de mudo con un estado ficticio (ESPERA_A_PIE); el
-- juego reserva a los que hablan y no empieza hasta que ese hecho desaparece. Se borra cuando el cliente avisa de que
-- ya se ve a pie (CANAL_BAJADA) o, como mucho, a los ESPERA_BAJADA ms (el juego se rinde a los 3000).
-- DB_Dialogs_DialogBlockRestoreMutingStatuses: el juego no lo vuelve a montar él; se hace aquí al acabar (DialogEnded),
-- con el aspecto copiado de nuevo y sin el sonido de la forma salvaje.
local NULO = "00000000-0000-0000-0000-000000000000"
local ESPERA_A_PIE = "MNT_ESPERA_A_PIE" -- estado ficticio del hecho de espera (no existe en stats)
local GRUPO_MUDO = "SG_DropForNonMutingDialog"
local INTENTO_FICTICIO = "SG_DropForNonMutingDialog_Dummy"
local ESPERA_SIN_DIALOGO = 8000        -- ms: bajó para una conversación que no ha llegado a empezar: vuelve a subir
local bajando = {}                     -- [guid] = { montura, genet, n, estado, dialogo, t0, esperando }

local function Filas(db, ...)
    local args = table.pack(...)
    local ok, filas = pcall(function() return Osi[db]:Get(table.unpack(args, 1, args.n)) end)
    return (ok and type(filas) == "table") and filas or {}
end

local function Borrar(db, fila)
    return pcall(function() Osi[db]:Delete(table.unpack(fila)) end)
end

local function Desenmudecer(guid, estado)
    local n = 0
    for _, f in ipairs(Filas("DB_CurrentMutingStatuses", guid, estado, nil)) do
        if Borrar("DB_CurrentMutingStatuses", f) then n = n + 1 end
    end
    pcall(Osi.PROC_TryClearMuted, guid)
    return n
end

-- quién está bajando para una conversación: clave de `bajando` y sus datos (los guid llegan con o sin nombre delante)
local function BajandoDe(guid)
    local id = Id(guid)
    for clave, b in pairs(bajando) do
        if clave == guid or Id(clave) == id then return clave, b end
    end
    return nil, nil
end

-- borra el hecho de espera: el juego empieza la conversación
local function SoltarEspera(clave, motivo)
    local b = bajando[clave]
    if not b or not b.esperando then return end
    b.esperando = false
    local n = Desenmudecer(clave, ESPERA_A_PIE)
    Aviso("conversación %s: %s ya puede empezar (%s) a los %d ms; %d hechos de espera quitados", tostring(b.dialogo),
        clave, motivo, math.floor(Ext.Utils.MonotonicTime() - b.t0), n)
end

-- restos de la 190 en una partida guardada (intento ficticio, retirada pendiente, hechos de mudo de estados MNT_): sin
-- ellos el personaje no queda mudo ni lo desmonta una retirada antigua. No se toca a quien lleve un estado del grupo
-- de verdad (forma salvaje…): eso es del juego.
local function LimpiarRestos(guid)
    local okG, conGrupo = pcall(Osi.HasAppliedStatusWithGroup, guid, GRUPO_MUDO)
    if okG and conGrupo == 1 then return 0, "lleva un estado del grupo" end
    local n = 0
    for _, f in ipairs(Filas("DB_MutingStatuses_RemovalRequested", nil, guid)) do
        if Borrar("DB_MutingStatuses_RemovalRequested", f) then n = n + 1 end
    end
    for _, f in ipairs(Filas("DB_AttemptingMutingStatuses", guid, INTENTO_FICTICIO, nil)) do
        if Borrar("DB_AttemptingMutingStatuses", f) then n = n + 1 end
    end
    for _, f in ipairs(Filas("DB_CurrentMutingStatuses", guid, nil, nil)) do
        if tostring(f[2]):sub(1, 4) == "MNT_" and Borrar("DB_CurrentMutingStatuses", f) then n = n + 1 end
    end
    pcall(Osi.PROC_TryClearMuted, guid)
    return n, okG and "sin estados del grupo" or "no se ha podido mirar el grupo"
end

Ext.Osiris.RegisterListener("LevelGameplayStarted", 2, "after", function(_, _)
    for _, j in ipairs(Grupo()) do
        local n, motivo = LimpiarRestos(j)
        if n > 0 then Aviso("%s: %d restos de mudo de la 190 quitados al cargar (%s)", j, n, motivo) end
    end
end)

local function AntesDeConversacion(dialogo, ...)
    local okA, auto = pcall(Osi.DialogIsAutomated, dialogo)
    if not okA or auto ~= 0 then return end
    local nuevos, errores, bloqueos = {}, {}, {}
    local function Hacer(que, f, ...)
        local ok, err = pcall(f, ...)
        if not ok then errores[#errores + 1] = que .. ": " .. tostring(err) end
    end
    for i, h in ipairs({ ... }) do
        if i <= 6 and type(h) == "string" and h ~= "" and not h:find(NULO, 1, true) and not BajandoDe(h) then
            local p = PlazaDe(h)
            if p then
                bajando[h] = { montura = p.montura, genet = p.genet, n = p.n, estado = p.estado, dialogo = dialogo,
                    t0 = Ext.Utils.MonotonicTime(), esperando = true }
                Hacer("hecho de espera", function() Osi.DB_CurrentMutingStatuses(h, ESPERA_A_PIE, h) end)
                if #Filas("DB_Dialogs_DialogBlockRestoreMutingStatuses", dialogo, h) == 0 then
                    Hacer("sin restaurar", function() Osi.DB_Dialogs_DialogBlockRestoreMutingStatuses(dialogo, h) end)
                    bloqueos[#bloqueos + 1] = h
                end
                Hacer("aviso al cliente", Ext.Net.BroadcastMessage, CANAL_BAJADA, Id(h))
                Hacer("quitar el estado", Osi.RemoveStatus, h, p.estado)
                nuevos[#nuevos + 1] = h .. " (" .. p.estado .. ")"
            end
        end
    end
    if #nuevos == 0 then return end
    local ya = Filas("DB_DropMutingStatussesDialog", dialogo)
    local nuevoDialogo = #ya == 0
    if nuevoDialogo then Hacer("diálogo que baja", function() Osi.DB_DropMutingStatussesDialog(dialogo) end) end
    Aviso("conversación %s: antes de empezar baja %s; el juego espera a que se vea a pie%s", tostring(dialogo),
        table.concat(nuevos, ", "), #errores > 0 and ("; ERRORES: " .. table.concat(errores, " | ")) or "")
    Ext.Timer.WaitFor(ESPERA_BAJADA, function()
        for clave, b in pairs(bajando) do
            if b.dialogo == dialogo then SoltarEspera(clave, "tiempo agotado") end
        end
    end)
    Ext.Timer.WaitFor(ESPERA_SIN_DIALOGO, function()
        if nuevoDialogo then pcall(function() Osi.DB_DropMutingStatussesDialog:Delete(dialogo) end) end
        for _, h in ipairs(bloqueos) do
            pcall(function() Osi.DB_Dialogs_DialogBlockRestoreMutingStatuses:Delete(dialogo, h) end)
        end
        for clave, b in pairs(bajando) do
            if b.dialogo == dialogo and Ext.Utils.MonotonicTime() - b.t0 >= ESPERA_SIN_DIALOGO - 100 then
                SoltarEspera(clave, "la conversación no ha empezado")
                bajando[clave] = nil
                Aviso("conversación %s: no ha empezado en %d ms; %s vuelve a subir a %s", tostring(dialogo),
                    ESPERA_SIN_DIALOGO, clave, b.montura)
                local d = { montura = b.montura, genet = b.genet, n = b.n, dialogo = dialogo, volviendo = true }
                enDialogo[clave] = d
                PedirAspecto(clave, b.montura, { [b.genet] = b.n }, false)
                Ext.Timer.WaitFor(ESPERA_CLIENTE + 1000, function()
                    if enDialogo[clave] == d then enDialogo[clave] = nil end
                end)
            end
        end
    end)
end

do
    local ok, err = pcall(Ext.Osiris.RegisterListener, "QRY_DropMutingStatussesAndWait", 8, "before", AntesDeConversacion)
    Aviso("conversaciones: escucha de QRY_DropMutingStatussesAndWait %s", ok and "puesta" or ("FALLIDA: " .. tostring(err)))
end

-- quita el fundido a negro de un diálogo (una sola vez)
local function AclararDialogo(instancia, motivo)
    local f = fundidos[instancia]
    if f == nil then return end
    fundidos[instancia] = nil
    local ok, err = pcall(Osi.ClearScreenFade, f.actor, ACLARADO, f.id, 0)
    Aviso("diálogo %s: fundido quitado (%s) a los %d ms%s", tostring(instancia), motivo,
        math.floor(Ext.Utils.MonotonicTime() - f.t0), ok and "" or (": ERROR " .. tostring(err)))
end

Ext.Osiris.RegisterListener("DialogActorJoined", 4, "after", function(dialogo, instancia, actor, _)
    local ok, auto = pcall(Osi.DialogIsAutomated, dialogo)
    if not ok or auto ~= 0 or enDialogo[actor] then
        return
    end
    local clave, b = BajandoDe(actor)
    if b then
        -- ya bajó antes de empezar (AntesDeConversacion): solo se apunta para volver a subir al acabar
        SoltarEspera(clave, "la conversación ya ha empezado")
        bajando[clave] = nil
        enDialogo[actor] = { montura = b.montura, genet = b.genet, n = b.n, dialogo = dialogo, instancia = instancia }
        Aviso("diálogo %s (instancia %s): %s bajó de %s %d ms antes de empezar (estado %s: %s); volverá a subir al acabar",
            tostring(dialogo), tostring(instancia), actor, b.montura, math.floor(Ext.Utils.MonotonicTime() - b.t0),
            b.estado, Campo(function() return Osi.HasActiveStatus(actor, b.estado) end))
        return
    end
    -- reserva (conversación que no ha pasado por la espera del juego): baja ahora, con fundido a negro
    local p = PlazaDe(actor)
    if not p then
        return
    end
    enDialogo[actor] = { montura = p.montura, genet = p.genet, n = p.n, dialogo = dialogo, instancia = instancia }
    Aviso("diálogo %s (instancia %s): %s baja de %s (%s plaza %d) mientras dura", tostring(dialogo), tostring(instancia),
        actor, p.montura, p.genet, p.n)
    local f = fundidos[instancia]
    if f == nil then
        f = { id = "MNT_Dialogo_" .. tostring(instancia), actor = actor, pendientes = {}, t0 = Ext.Utils.MonotonicTime() }
        fundidos[instancia] = f
        local okF, errF = pcall(Osi.ScreenFadeTo, actor, FUNDIDO, 0, f.id)
        Aviso("diálogo %s: fundido a negro %s (%s)", tostring(instancia), f.id, okF and "sí" or tostring(errF))
        Ext.Timer.WaitFor(ESPERA_BAJADA, function() AclararDialogo(instancia, "tiempo agotado") end)
    end
    f.pendientes[Id(actor)] = true
    pcall(Ext.Net.BroadcastMessage, CANAL_BAJADA, Id(actor))
    pcall(Osi.RemoveStatus, actor, p.estado)
end)

Ext.RegisterNetListener(CANAL_BAJADA, function(_, carga, _)
    local ok, d = pcall(Ext.Json.Parse, carga)
    if not ok or type(d) ~= "table" then return end
    local clave = BajandoDe(d.personaje)
    if clave then
        SoltarEspera(clave, string.format("el cliente ya lo ve a pie: %s, %s ms en el cliente", tostring(d.senal), tostring(d.ms)))
    end
    for instancia, f in pairs(fundidos) do
        if f.pendientes[d.personaje] then
            f.pendientes[d.personaje] = nil
            Aviso("diálogo %s: el cliente ya ve a pie a %s (%s, %s ms en el cliente)", tostring(instancia),
                tostring(d.personaje), tostring(d.senal), tostring(d.ms))
            if next(f.pendientes) == nil then AclararDialogo(instancia, "todos a pie") end
        end
    end
end)

Ext.Osiris.RegisterListener("DialogEnded", 2, "after", function(dialogo, instancia)
    AclararDialogo(instancia, "diálogo acabado")
    for actor, d in pairs(enDialogo) do
        if d.instancia == instancia and not d.volviendo then
            d.volviendo = true
            Aviso("diálogo %s (instancia %s) acabado: %s vuelve a subir a %s (%s plaza %d)", tostring(dialogo),
                tostring(instancia), actor, d.montura, d.genet, d.n)
            PedirAspecto(actor, d.montura, { [d.genet] = d.n }, false)
            -- si el cliente no responde (PedirAspecto lo apunta), se olvida
            Ext.Timer.WaitFor(ESPERA_CLIENTE + 1000, function()
                if enDialogo[actor] == d then
                    enDialogo[actor] = nil
                    Aviso("%s no ha vuelto a subir a %s tras el diálogo", actor, d.montura)
                end
            end)
        end
    end
end)

Ext.Osiris.RegisterListener("StatusApplied", 4, "after", function(objeto, estado, _, _)
    if MONTURA_DE_PEDIR[estado] then
        -- petición de montar (botón o conjuro/objeto de otro mod): se atiende y se quita
        pcall(Osi.RemoveStatus, objeto, estado)
        Aviso("petición de montar %s para %s", MONTURA_DE_PEDIR[estado], objeto)
        Montar(objeto, MONTURA_DE_PEDIR[estado])
    elseif estado == MonturasDatos.PruebaHablar then
        -- prueba 155: ¿el juego lo tiene por mudo? (etiqueta MUTED; DB_CurrentMutingStatuses) y una frase del juego:
        -- con voz propia si puede hablar, solo el texto si no (PROC_PlayCantUseItemAD lo elige)
        pcall(Osi.RemoveStatus, objeto, estado)
        local mudo = Campo(function() return Osi.IsTagged(objeto, "150ee63f-4d47-4951-b944-a853d8beb9a8") end)
        local db = Campo(function() return #Osi.DB_CurrentMutingStatuses:Get(objeto, nil, nil) end)
        local p = PlazaDe(objeto)
        Aviso("prueba 155: %s, montado %s, MUTED %s, estados que enmudecen %s; dice una frase",
            objeto, p and (p.montura .. " " .. p.genet .. " plaza " .. p.n) or "no", mudo, db)
        pcall(Osi.PROC_PlayCantUseItemAD, objeto)
    elseif estado == MonturasDatos.PruebaInclinacion then
        -- prueba 164: el cliente lee las variables del blueprint (pendiente, giro, inclinación) y las escribe
        pcall(Osi.RemoveStatus, objeto, estado)
        local p = PlazaDe(objeto)
        Aviso("prueba 164: %s pide la inclinación del jinete (montado %s)", objeto,
            p and (p.montura .. " " .. p.genet .. " plaza " .. p.n) or "no")
        pcall(Ext.Net.BroadcastMessage, CANAL_INCLINACION, Id(objeto))
    elseif estado == MonturasDatos.PruebaMenu then
        -- prueba 190: un rothe del juego a 3 m que no lucha, no habla y nadie hiere; el cliente (MenuMontura.lua)
        -- apunta cómo es el menú del botón derecho sobre él y prueba de añadirle una opción
        pcall(Osi.RemoveStatus, objeto, estado)
        if rotheMenu ~= nil then
            pcall(Osi.RequestDelete, rotheMenu)
        end
        local x, y, z = Osi.GetPosition(objeto)
        local ok, criatura = pcall(Osi.CreateAt, MonturasDatos.RotheSuelto, x + 3, y, z, 0, 1, "")
        rotheMenu = ok and criatura and Id(criatura) or nil
        if rotheMenu == nil then
            Aviso("prueba 190: ERROR al crear el rothe junto a %s (%s)", objeto, tostring(criatura))
            return
        end
        for nombre, f in pairs({ combate = function() Osi.SetCanJoinCombat(rotheMenu, 0) end,
                                 luchar = function() Osi.SetCanFight(rotheMenu, 0) end,
                                 invulnerable = function() Osi.PROC_SetInvulnerable(rotheMenu, 1) end,
                                 dialogo = function() Osi.SetHasDialog(rotheMenu, 0) end }) do
            local okP, err = pcall(f)
            if not okP then
                Aviso("prueba 190: preparar el rothe (%s): ERROR %s", nombre, tostring(err))
            end
        end
        Aviso("prueba 190: %s pide el rothe del menú: %s en (%.1f, %.1f, %.1f)", objeto, rotheMenu, x + 3, y, z)
        pcall(Ext.Net.BroadcastMessage, CANAL_MENU, rotheMenu)
    elseif estado == MonturasDatos.PedirDesmontar then
        pcall(Osi.RemoveStatus, objeto, estado)
        -- con su animación de bajar (SubirBajar.lua); si no toca (combate, volando…), como siempre
        local okB, baja = pcall(MNTSubirBajar.Bajar, objeto)
        if okB and baja then
            Aviso("petición de desmontar para %s: con animación", objeto)
        else
            if not okB then Aviso("%s: bajar con animación ERROR %s", objeto, tostring(baja)) end
            Aviso("petición de desmontar para %s: %s", objeto, tostring(Desmontar(objeto)))
        end
    elseif estado ~= "" and estado == MonturasDatos.SerDragon then
        -- prueba 150: el personaje es el dragón de prueba (sin jinete); en el cliente, sus marcas de paso en 20 s
        Aviso("prueba 150: %s se convierte en el dragón de prueba (%s, plantilla %s)", objeto, estado,
            tostring(select(2, pcall(Osi.GetTemplate, objeto))))
        Ext.Timer.WaitFor(ESPERA_INFORME, function() pcall(Ext.Net.BroadcastMessage, CANAL_PASOS, Id(objeto)) end)
    elseif PLAZA_DE_ESTADO[estado] then
        local p = PLAZA_DE_ESTADO[estado]
        -- por si una partida guardada con la 190 aún lo apunta como «estado que enmudece»: fuera, para que pueda comentar
        local n = Desenmudecer(objeto, estado)
        if n > 0 then Aviso("%s: %d hechos de mudo quitados al montar (%s)", objeto, n, estado) end
        if enDialogo[objeto] then
            enDialogo[objeto] = nil
            Aviso("%s ha vuelto a subir a %s tras el diálogo", objeto, p.montura)
        elseif not rehaciendo[objeto] then
            Emitir("Montado", objeto, p.montura, p.genet)
        end
        Ext.Timer.WaitFor(ESPERA_INFORME, function() Informe(objeto, "montar", estado) end)
        -- (las habilidades de la criatura ya no las da el estado de plaza: Cria.lua, por nivel, al aviso Montado)
    end
end)

-- registro de las habilidades de las monturas (prueba 190): quién, sobre quién y qué
local HABILIDAD = {}
for m, lista in pairs(MonturasDatos.Habilidades or {}) do
    for _, c in ipairs(lista) do HABILIDAD[c] = m end
end
Ext.Osiris.RegisterListener("UsingSpellOnTarget", 6, "after", function(lanzador, objetivo, conjuro, _, _, _)
    if HABILIDAD[conjuro] then
        local p = PlazaDe(lanzador)
        Aviso("habilidad: %s (montado en %s) usa %s sobre %s; la animación es la de la montura", lanzador,
            p and p.montura or "nada", conjuro, objetivo)
    end
end)
Ext.Osiris.RegisterListener("UsingSpellAtPosition", 8, "after", function(lanzador, x, y, z, conjuro, _, _, _)
    if HABILIDAD[conjuro] then
        local p = PlazaDe(lanzador)
        Aviso("habilidad: %s (montado en %s) usa %s en el punto %.1f %.1f %.1f", lanzador, p and p.montura or "nada",
            conjuro, x, y, z)
    end
end)
Ext.Osiris.RegisterListener("CastedSpell", 5, "after", function(lanzador, conjuro, _, _, _)
    if HABILIDAD[conjuro] then Aviso("habilidad: %s ha terminado %s", lanzador, conjuro) end
end)

Ext.Osiris.RegisterListener("StatusRemoved", 4, "after", function(objeto, estado, _, _)
    if estado ~= "" and estado == MonturasDatos.SerDragon then
        Aviso("prueba 150: %s deja de ser el dragón de prueba", objeto)
    elseif PLAZA_DE_ESTADO[estado] then
        local p = PLAZA_DE_ESTADO[estado]
        if not rehaciendo[objeto] and not enDialogo[objeto] and not BajandoDe(objeto) then
            Emitir("Desmontado", objeto, p.montura, p.genet)
        end
        Ext.Timer.WaitFor(ESPERA_INFORME, function() Informe(objeto, "desmontar", estado) end)
    end
end)

-- Armas y conjuros para probar las animaciones montado (botón «Armas y conjuros de prueba»). Plantillas: el
-- RootTemplate de las entradas de stats WPN_*/ARM_Shield del juego.
local EQUIPO = {
    { "Espada larga", "1865323f-b428-4791-a0a9-578841e57463" }, { "Estoque", "7061f489-4b13-4982-aa09-cf0ad961e75f" },
    { "Daga", "569b0f3d-abcd-4b01-aaf0-979091288163" }, { "Cimitarra", "868217db-9dcb-414c-bb88-e321ab3e0349" },
    { "Mandoble", "ecfb9f69-5bc3-402e-acd8-c91d57e28403" }, { "Gran hacha", "d5712e24-ce9e-42ce-8fad-6e049b62c28c" },
    { "Maza de guerra", "5487ceb4-b009-46ae-8ed6-cd3baaf0a18d" }, { "Guja", "99f3b2d9-e03d-4cd5-9a67-5435a95682da" },
    { "Alabarda", "f928a70d-5b23-4605-9cae-5342f9ed206e" }, { "Bastón", "96e2abaf-78ff-4dcb-a6a3-a5f0c348bd9f" },
    { "Lanza", "9f0f1c0e-012d-44e1-9b29-86c64d2bf675" }, { "Jabalina", "0a7adc8d-b561-4f81-a8f2-ec07b5d54955" },
    { "Arco corto", "c5403c1d-f372-43e1-927a-9189e9e3545d" }, { "Arco largo", "86e3d864-309c-4c17-ba38-877ce487d481" },
    { "Ballesta ligera", "43b7fbf5-7f6e-4e9e-bce7-c679eea44593" }, { "Ballesta de mano", "a5d843ab-c3af-4e60-a925-bb2e15828938" },
    { "Ballesta pesada", "04622e3d-5b3f-4f2c-a0db-513a717d911f" }, { "Escudo", "d2af60ea-1b72-4d25-a188-6d8bc4fe255b" },
}
local CONJUROS_PRUEBA = { "Projectile_FireBolt", "Projectile_RayOfFrost", "Projectile_EldritchBlast", "Target_ShockingGrasp",
    "Target_SacredFlame", "Target_Guidance", "Projectile_MagicMissile", "Zone_BurningHands", "Zone_Thunderwave",
    "Projectile_ChromaticOrb", "Projectile_GuidingBolt", "Target_CureWounds", "Target_HealingWord", "Target_HoldPerson" }

local function DarEquipo(guid)
    local armas, conjuros, fallos = 0, 0, {}
    for _, a in ipairs(EQUIPO) do
        if pcall(Osi.TemplateAddTo, a[2], guid, 1, 0) then armas = armas + 1 else table.insert(fallos, a[1]) end
    end
    for _, c in ipairs(CONJUROS_PRUEBA) do
        if Osi.HasSpell(guid, c) ~= 1 then
            if pcall(Osi.AddSpell, guid, c, 0, 1) then conjuros = conjuros + 1 else table.insert(fallos, c) end
        end
    end
    Aviso("equipo de prueba para %s: %d armas, %d conjuros nuevos%s", guid, armas, conjuros,
        #fallos > 0 and (", fallos: " .. table.concat(fallos, ", ")) or "")
end

Ext.Osiris.RegisterListener("CastedSpell", 5, "after", function(lanzador, conjuro, _, _, _)
    if conjuro == MonturasDatos.Equipo then
        DarEquipo(lanzador)
    elseif MonturasDatos.Invocar and MonturasDatos.Invocar[conjuro] then
        -- botón de prueba (Summon en los stats; aquí solo el registro)
        Aviso("prueba: %s invoca la criatura de prueba %s (%s) donde ha señalado; la anterior, si había, se va",
            lanzador, MonturasDatos.Invocar[conjuro], conjuro)
        -- en el cliente, las marcas de paso de la criatura en los 20 s siguientes (prueba 144)
        local prefijo = "MNT_" .. MonturasDatos.Invocar[conjuro] .. "_Criatura"
        Ext.Timer.WaitFor(3000, function()
            local ok, err = pcall(function()
                for _, e in ipairs(Ext.Entity.GetAllEntitiesWithComponent("ServerCharacter")) do
                    local guid = e.Uuid and e.Uuid.EntityUuid
                    local pl = guid and Osi.GetTemplate(guid) or ""
                    if string.sub(pl, 1, #prefijo) == prefijo then
                        Aviso("prueba: criatura %s (%s), se cuentan sus pisadas", guid, pl)
                        Ext.Net.BroadcastMessage(CANAL_PASOS, guid)
                    end
                end
            end)
            if not ok then Aviso("prueba: pisadas de la criatura: ERROR %s", tostring(err)) end
        end)
    elseif MonturasDatos.Prueba and MonturasDatos.Prueba[conjuro] then
        -- prueba 150: botones de prueba del dragón (los de montar piden la montura con su estado de petición)
        Aviso("prueba 150: %s usa «%s» (%s)", lanzador, MonturasDatos.Prueba[conjuro], conjuro)
    elseif string.find(conjuro, "^Projectile_Fly") then
        -- vuelo de una criatura de prueba (prueba 140, grifo: UnlockSpell(Projectile_Fly) en sus stats)
        local plantilla = Osi.GetTemplate(lanzador) or ""
        if string.find(plantilla, "^MNT_.*_Criatura") then
            Aviso("prueba: la criatura %s (%s) vuela con %s (animaciones Fly_01 del cuerpo y de las alas)",
                lanzador, plantilla, conjuro)
        else
            -- montado (prueba 153: el vuelo del grifo, que da su estado de montura con UnlockSpell)
            local p = PlazaDe(lanzador)
            if p then
                Aviso("%s vuela montado en %s (%s, plaza %s %d)", lanzador, p.montura, conjuro, p.genet, p.n)
            end
        end
    end
end)

-- API para otros mods (README.md)
local function Monturas()
    local lista = {}
    for clau_m, m in pairs(MonturasDatos.Monturas) do lista[#lista + 1] = { clave = clau_m, nombre = m.Nombre, pedir = m.Pedir } end
    return lista
end

local function CuerposDe(clau_m)
    local lista = {}
    local m = MonturasDatos.Monturas[clau_m]
    for clau_g, _ in pairs(m and m.Genets or {}) do lista[#lista + 1] = clau_g end
    return lista
end

local function Suscribir(evento, funcion)
    if suscriptores[evento] == nil or type(funcion) ~= "function" then return false end
    table.insert(suscriptores[evento], funcion)
    return true
end

Mods.MNT_MonturasDeFaerun.Montar = Montar
Mods.MNT_MonturasDeFaerun.Desmontar = Desmontar
Mods.MNT_MonturasDeFaerun.PlazaDe = PlazaDe
Mods.MNT_MonturasDeFaerun.Monturas = Monturas
Mods.MNT_MonturasDeFaerun.CuerposDe = CuerposDe
Mods.MNT_MonturasDeFaerun.Suscribir = Suscribir

-- Pruebas de la API desde la consola del Script Extender (personaje del anfitrión):
--   !mnt_api              monturas y cuerpos, y suscribe un aviso de prueba a Montado/Desmontado
--   !mnt_montar <montura> / !mnt_desmontar
local probando = false
Ext.RegisterConsoleCommand("mnt_api", function()
    for _, m in ipairs(Monturas()) do
        Aviso("API: montura %s (%s), petición %s, cuerpos {%s}", m.clave, m.nombre, m.pedir, table.concat(CuerposDe(m.clave), ", "))
    end
    if not probando then
        probando = true
        Suscribir("Montado", function(p, m, g) Aviso("API: aviso Montado %s %s %s", p, m, g) end)
        Suscribir("Desmontado", function(p, m, g) Aviso("API: aviso Desmontado %s %s %s", p, m, g) end)
        Aviso("API: suscritos los avisos de prueba")
    end
end)
Ext.RegisterConsoleCommand("mnt_montar", function(_, montura)
    Aviso("API: Montar -> %s", tostring(Montar(Osi.GetHostCharacter(), montura or "Rothe")))
end)
Ext.RegisterConsoleCommand("mnt_desmontar", function()
    Aviso("API: Desmontar -> %s", tostring(Desmontar(Osi.GetHostCharacter())))
end)
