-- Monturas de Faerûn, cliente: menú del botón derecho sobre la montura (del mod de proves, pruebas 191-200; sobre las
-- monturas de cría de Cria.lua, que manda por MNT_CriaEstado cuáles son y su título: nivel y experiencia).
-- El usuario quiere «Alimentar, Acariciar, Alforjas, Montar» en el menú del botón derecho al pulsar sobre la montura,
-- como «Saquear» en un cuerpo, y sin objeto. Prueba 190 (registro 11-53-15): al abrirse (ContextMenuOpening) el menú
-- aún está vacío (el juego genera sus opciones después) y las referencias de Noesis no duran hasta un temporizador.
-- Ahora las opciones las pone un XAML propio (Mods/MNT_MonturasDeFaerun/GUI/Pages/WorldContextMenu.xaml, que el juego carga
-- porque GUI/StateMachines/Keyboard.xaml y Controller.xaml del mod reemplazan su estado PlayerWorldContext: copia del del juego con un
-- ItemsControl «MNT_Opciones» debajo de las opciones del juego, que lee Opciones del Tag del menú) y este fichero:
--   1) al abrirse el menú del mundo pone en su Tag un MNT_MenuCtx con las cuatro opciones (solo si lo que hay bajo el
--      cursor es el rothe de la prueba, o si no se puede saber qué hay);
--   2) cada opción avisa al servidor al pulsarla (Cria.lua);
--   3) apunta en el registro cómo es el menú ya abierto (evento Opened y, por si no llega, una sola vez a los 250 ms
--      buscándolo de nuevo desde la raíz): opciones del juego, sus datos y el árbol.
-- Patrón de los tipos y las órdenes: el de la ventana de la Umbra (CapturasVentana.lua). Sin referencias guardadas.

local CANAL = "MNT_CriaEstado"        -- servidor → cliente: { [guid] = título } de las monturas de cría
local CANAL_OPCION = "MNT_MenuOpcion" -- cliente → servidor: opción pulsada
local APERTURAS = 1                   -- aperturas del menú que se apuntan con detalle (la primera de la sesión)
-- textos: claves de MNTTexto (Textos.lua), en el idioma del juego al abrir el menú
local OPCIONES = { { "alimentar", "op_alimentar" }, { "acariciar", "op_acariciar" }, { "alforjas", "op_alforjas" },
                   { "montar", "op_montar" } }
-- prueba 195: bloque plegable «Equipar» (WorldContextMenu.xaml: MNT_Equipar y MNT_Equipo); texto según si ya la lleva
local PIEZAS = { { "sella", "poner_sella", "quitar_sella" }, { "petate", "poner_petate", "quitar_petate" },
                 { "armadura", "poner_armadura", "quitar_armadura" } }
local pendientes = 0
local monturas = {}                   -- [guid] = { t = título del menú (nivel y experiencia), e = { pieza = true } }
local monturaAhora = nil              -- la montura de la apertura en curso
local primeraVez = true
local gancho = nil
local apuntar = false                 -- la apertura en curso aún no se ha puesto (ni apuntado) ya abierta
local conOpcionesAhora = false        -- la apertura en curso es sobre el rothe: con opciones
local detalle = false                 -- la apertura en curso se apunta con todo detalle (las primeras APERTURAS)
local ganchoAbierto = false           -- ya se escucha el Opened del menú

local function Aviso(texto, ...)
    Ext.Utils.Print("[Monturas] Menú: " .. string.format(texto, ...))
end

local function Id(guid)
    return type(guid) == "string" and string.sub(guid, -36) or nil
end

local function Corto(v, n)
    local t = tostring(v)
    n = n or 70
    if #t > n then t = t:sub(1, n) .. "…" end
    return t
end

local function Prop(obj, nombre)
    local ok, v = pcall(function() return obj[nombre] end)
    if ok then return v end
    return nil
end

local function Tipo(obj)
    if obj == nil then return "nil" end
    return tostring(Prop(obj, "Type"))
end

-- «clave=valor; …» de todas las propiedades de un objeto de Noesis (en trozos: el registro corta las líneas largas)
local function Volcar(titulo, obj, filtro)
    if obj == nil then
        Aviso("%s: nil", titulo)
        return nil
    end
    local ok, props = pcall(function() return obj:GetAllProperties() end)
    if not ok or type(props) ~= "table" then
        Aviso("%s (%s): sin propiedades (%s)", titulo, Tipo(obj), Corto(props, 120))
        return nil
    end
    local partes = {}
    for k, v in pairs(props) do
        if filtro == nil or filtro(tostring(k)) then
            table.insert(partes, tostring(k) .. "=" .. Corto(v))
        end
    end
    table.sort(partes)
    local linea, n = "", 0
    for _, p in ipairs(partes) do
        if #linea + #p > 700 then
            n = n + 1
            Aviso("%s (%s) [%d]: %s", titulo, Tipo(obj), n, linea)
            linea = ""
        end
        linea = linea .. (linea ~= "" and "; " or "") .. p
    end
    Aviso("%s (%s) [%d, %d propiedades]: %s", titulo, Tipo(obj), n + 1, #partes, linea)
    return props
end

local function Contar(c)
    for _, f in ipairs({ function() return #c end, function() return c.Count end, function() return c:Count() end }) do
        local ok, n = pcall(f)
        if ok and type(n) == "number" then return n end
    end
    return nil
end

local function Hijos(elemento)
    local hijos = {}
    for _, par in ipairs({ { "VisualChildrenCount", "VisualChild" }, { "ChildrenCount", "Child" } }) do
        local ok, n = pcall(function() return elemento[par[1]] end)
        if ok and type(n) == "number" and n > 0 then
            for i = 1, math.min(n, 40) do
                local okH, hijo = pcall(function() return elemento[par[2]](elemento, i) end)
                if okH and hijo ~= nil then table.insert(hijos, hijo) end
            end
            return hijos
        end
    end
    return hijos
end

-- Busca por nombre desde un elemento (anchura, con tope)
local function Buscar(desde, nombre, tope)
    local cola, i = { { desde, 0 } }, 1
    while i <= #cola and i < 6000 do
        local e, prof = cola[i][1], cola[i][2]
        i = i + 1
        if tostring(Prop(e, "Name")) == nombre then return e end
        if prof < (tope or 12) then
            for _, h in ipairs(Hijos(e)) do table.insert(cola, { h, prof + 1 }) end
        end
    end
    return nil
end

local lineasArbol = 0
local function Arbol(obj, nivel, ruta)
    if obj == nil or nivel > 12 or lineasArbol > 120 then return end
    lineasArbol = lineasArbol + 1
    local tipo, nombre = Tipo(obj), Prop(obj, "Name")
    local linea = string.rep(" ", nivel) .. tipo .. (nombre and nombre ~= "" and (" «" .. tostring(nombre) .. "»") or "")
    if tipo:find("MenuItem") or tipo:find("Button") then
        linea = linea .. " Header=" .. Corto(Prop(obj, "Header"), 40) .. " DataContext=" .. Tipo(Prop(obj, "DataContext"))
    elseif tipo:find("TextBlock") then
        linea = linea .. " Text=" .. Corto(Prop(obj, "Text"), 40)
    end
    Aviso("árbol %s %s", ruta, linea)
    for i, hijo in ipairs(Hijos(obj)) do Arbol(hijo, nivel + 1, ruta .. "." .. i) end
end

-- Tipos de datos (registrarlos otra vez no falla)
for nombre, props in pairs({
    MNT_MenuOpcion = { Texto = { Type = "String", Notify = true }, Clave = { Type = "String", Notify = true },
                       Pulsar = { Type = "Command" } },
    MNT_MenuCtx = { Opciones = { Type = "Collection" }, Titulo = { Type = "String", Notify = true },
                    Equipo = { Type = "Collection" }, HayEquipo = { Type = "Bool", Notify = true },
                    TextoEquipar = { Type = "String", Notify = true } } }) do
    local ok, err = pcall(Ext.UI.RegisterType, nombre, props)
    if not ok then Aviso("no se puede registrar %s: %s", nombre, tostring(err)) end
end

local function Instanciar(tipo)
    local ok, objeto = pcall(Ext.UI.Instantiate, tipo)
    if ok and objeto ~= nil then return objeto end
    local ok2, objeto2 = pcall(Ext.UI.Instantiate, "se::" .. tipo)
    if ok2 and objeto2 ~= nil then return objeto2 end
    Aviso("no se puede instanciar %s: %s / %s", tipo, tostring(objeto), tostring(objeto2))
    return nil
end

-- Datos de las opciones (vacío si conOpciones es falso): se construyen cada vez, no se guardan
local function Contexto(conOpciones)
    local ctx = Instanciar("MNT_MenuCtx")
    if ctx == nil then return nil end
    local datos = conOpciones and monturaAhora and monturas[monturaAhora] or nil
    ctx.Titulo = datos and datos.t or ""
    ctx.HayEquipo = datos ~= nil
    ctx.TextoEquipar = MNTTexto.T("op_equipar")
    local montura = monturaAhora
    local function Opcion(clave, texto, carga, col)
        local op = Instanciar("MNT_MenuOpcion")
        if op == nil then return end
        op.Clave = clave
        op.Texto = texto
        local okH, err = pcall(function()
            op.Pulsar:SetHandler(function()
                Aviso("PULSADA la opción «%s» (montura %s)", texto, tostring(montura))
                Ext.Net.PostMessageToServer(CANAL_OPCION, Ext.Json.Stringify(carga))
            end)
        end)
        if not okH then Aviso("opción %s: no se puede poner la orden: %s", clave, tostring(err)) end
        col[#col + 1] = op
    end
    if datos ~= nil then
        local equipo = ctx.Equipo
        for _, p in ipairs(PIEZAS) do
            local lleva = datos.e and datos.e[p[1]]
            local texto = MNTTexto.T(lleva and p[3] or p[2])
            Opcion(p[1], texto, { opcion = "equipar", pieza = p[1], texto = texto, montura = montura }, equipo)
        end
    end
    if conOpciones then
        for _, o in ipairs(OPCIONES) do
            Opcion(o[1], MNTTexto.T(o[2]), { opcion = o[1], texto = MNTTexto.T(o[2]), montura = montura }, ctx.Opciones)
        end
    end
    return ctx
end

-- Qué hay bajo el cursor (varias formas: no se sabe cuál da el Script Extender instalado). Devuelve el uuid o nil.
local function BajoElCursor()
    local uuid = nil
    local okP, ph = pcall(function() return Ext.UI.GetPickingHelper(1) end)
    if not okP or ph == nil then
        Aviso("cursor: sin GetPickingHelper (%s)", Corto(ph, 120))
        return nil
    end
    local function Entidad(nombre, f)
        local ok, e = pcall(f)
        if not ok then
            Aviso("cursor: %s: ERROR %s", nombre, Corto(e, 100))
            return
        end
        if e == nil then
            if detalle then Aviso("cursor: %s: nil", nombre) end
            return
        end
        local okU, u = pcall(function() return e.Uuid.EntityUuid end)
        local okN, n = pcall(function() return e.DisplayName.Name:Get() end)
        if detalle then
            Aviso("cursor: %s: %s uuid %s nombre %s", nombre, Corto(e, 40), okU and tostring(u) or "?", okN and tostring(n) or "?")
        end
        if okU and u and uuid == nil then uuid = tostring(u) end
    end
    Entidad("Inner.Inner[1].Character", function() return ph.Inner.Inner[1].Character end)
    Entidad("Inner.Inner[1].GameObject", function() return ph.Inner.Inner[1].GameObject end)
    Entidad("Inner.Inner[1].Item", function() return ph.Inner.Inner[1].Item end)
    Entidad("Inner.Inner[2].Character", function() return ph.Inner.Inner[2].Character end)
    return uuid
end

-- El menú del mundo buscado desde la raíz (para el temporizador: las referencias no duran)
local function MenuDesdeRaiz()
    local okR, raiz = pcall(Ext.UI.GetRoot)
    if not okR or raiz == nil then return nil, nil, nil end
    local widget = Buscar(raiz, "WorldContextMenu", 8)
    if widget == nil then return nil, nil, nil end
    local objeto = Buscar(widget, "WorldContextEntity", 4)
    return widget, objeto, objeto and Prop(objeto, "ContextMenu") or nil
end

-- Menú ya abierto: opciones del juego, sus datos, el ItemsControl propio y el árbol
-- Prueba 191, 1a ronda (el usuario: «surten a tot el que cliques amb boto dret»): el ItemsControl propio no recibía el
-- Tag por el enlace y se le ponía a mano un contexto CON opciones, que se quedaba para siempre (un valor puesto a mano
-- sustituye el enlace), y tras 4 aperturas ya no se miraba qué había bajo el cursor. Ahora se le pone el contexto de
-- cada apertura (con o sin opciones), en todas.
local function PonerOpciones(menu, como)
    -- prueba 193: el bloque con el título y las opciones (antes, solo el ItemsControl MNT_Opciones)
    local propio = Buscar(menu, "MNT_Bloque", 12)
    if propio == nil then
        Aviso("XAML propio: NO está MNT_Bloque en el menú (%s)", como)
        return
    end
    local ctx = Contexto(conOpcionesAhora)
    local okS, err = pcall(function() propio.DataContext = ctx end)
    -- el plegable «Equipar», cerrado en cada apertura
    local plegable = Buscar(menu, "MNT_Equipar", 14)
    if plegable ~= nil then pcall(function() plegable.IsChecked = false end) end
    if detalle or not okS then
        Aviso("XAML propio (%s): opciones puestas: %s %s (%s)", como, tostring(okS), Corto(err or "", 100),
            conOpcionesAhora and ("4 opciones, título " .. tostring(ctx and ctx.Titulo)) or "ninguna")
    end
end

local function ApuntarAbierto(menu, como)
    if not apuntar then return end
    apuntar = false
    if menu == nil then
        Aviso("menú ya abierto (%s): no se encuentra", como)
        return
    end
    PonerOpciones(menu, como)
    if not detalle then return end
    Aviso("--- menú ya abierto (%s): %s", como, Tipo(menu))
    Volcar("menú abierto", menu, function(k)
        return k:find("Item") or k:find("Tag") or k:find("DataContext") or k:find("IsOpen") or k:find("Generated")
            or k:find("Placement") or k:find("Actual")
    end)
    for _, nombre in ipairs({ "Items", "ItemsSource" }) do
        local c = Prop(menu, nombre)
        local n = c ~= nil and Contar(c) or nil
        Aviso("menú.%s: %s, %s elementos", nombre, Tipo(c), tostring(n))
        if n and n > 0 then
            for i = 1, math.min(n, 8) do
                local okE, e = pcall(function() return c[i] end)
                if okE and e ~= nil then
                    Volcar(string.format("menú.%s[%d]", nombre, i), e)
                    local dc = Prop(e, "DataContext")
                    if dc ~= nil then Volcar(string.format("menú.%s[%d].DataContext", nombre, i), dc) end
                end
            end
        end
    end
    lineasArbol = 0
    local okA, err = pcall(Arbol, menu, 0, "menú")
    if not okA then Aviso("árbol: ERROR %s", tostring(err)) end
end

local function AlAbrir(_, args)
    local fuente = Prop(args, "Source")
    local tipo = Tipo(fuente)
    if tipo ~= "ls.LSEntityObject" then
        if pendientes > 0 then Aviso("se abre un menú de %s (no es del mundo)", tipo) end
        return
    end
    detalle = pendientes > 0
    if detalle then pendientes = pendientes - 1 end
    local bajo = BajoElCursor()
    -- solo sobre una montura de cría; si no se sabe qué hay bajo el cursor, sin opciones
    monturaAhora = bajo ~= nil and monturas[Id(bajo)] ~= nil and Id(bajo) or nil
    local esRothe = monturaAhora ~= nil
    conOpcionesAhora = esRothe
    if esRothe or detalle then
        Aviso("menú del mundo sobre %s → %s%s", tostring(bajo), esRothe and ("montura: " .. monturas[monturaAhora].t)
            or "sin opciones", detalle and string.format(" (detalle: quedan %d)", pendientes) or "")
    end
    local menu = Prop(fuente, "ContextMenu")
    if not detalle then
        apuntar = true
        local okT = pcall(function() menu.Tag = Contexto(esRothe) end)
        if not okT then Aviso("Tag del menú: ERROR") end
        if not ganchoAbierto then
            local okO = pcall(function()
                return menu:Subscribe("Opened", function(m, _) ApuntarAbierto(m, "evento Opened") end)
            end)
            ganchoAbierto = okO
        end
        Ext.Timer.WaitFor(250, function()
            if not apuntar then return end
            pcall(function()
                local _, _, m = MenuDesdeRaiz()
                ApuntarAbierto(m, "a los 250 ms")
            end)
        end)
        return
    end
    -- datos del juego: el DataContext del LSEntityObject y, por el widget, los del jugador
    Volcar("LSEntityObject.DataContext", Prop(fuente, "DataContext"))
    local widget = MenuDesdeRaiz()
    if widget ~= nil then
        local okU, ui = pcall(function() return widget.DataContext.CurrentPlayer.UIData.WorldContextMenu end)
        Volcar("widget…UIData.WorldContextMenu", okU and ui or nil)
        local okJ, jug = pcall(function() return widget.DataContext.CurrentPlayer end)
        Volcar("widget.DataContext.CurrentPlayer (Target/Context)", okJ and jug or nil, function(k)
            return k:find("Target") or k:find("Context") or k:find("Action")
        end)
    else
        Aviso("no se encuentra el widget WorldContextMenu desde la raíz")
    end
    -- las opciones: al Tag del menú (el XAML propio las lee de ahí)
    local ctx = Contexto(esRothe)
    local okT, errT = pcall(function() menu.Tag = ctx end)
    Aviso("Tag del menú puesto: %s %s; ahora Tag = %s (%s opciones)", tostring(okT), Corto(errT or "", 120),
        Tipo(Prop(menu, "Tag")), tostring(ctx and Contar(ctx.Opciones)))
    -- ya abierto: evento Opened (una sola escucha) y, por si no llega, una vez a los 250 ms
    apuntar = true
    if not ganchoAbierto then
        local okO, idO = pcall(function()
            return menu:Subscribe("Opened", function(m, _) ApuntarAbierto(m, "evento Opened") end)
        end)
        ganchoAbierto = okO
        Aviso("escucha de Opened: %s %s", tostring(okO), Corto(idO, 100))
    end
    Ext.Timer.WaitFor(250, function()
        if not apuntar then return end
        local okM, err = pcall(function()
            local _, _, m = MenuDesdeRaiz()
            ApuntarAbierto(m, "a los 250 ms, buscado desde la raíz")
        end)
        if not okM then Aviso("menú abierto: ERROR %s", tostring(err)) end
    end)
end

local function Instalar()
    if gancho ~= nil then return end
    local ok, id = pcall(function() return Ext.UI.GetRoot():Subscribe("ContextMenuOpening", AlAbrir) end)
    if ok then
        gancho = id
    else
        Aviso("no se puede escuchar la apertura del menú: %s", tostring(id))
    end
end

Ext.RegisterNetListener(CANAL, function(_, carga)
    local ok, lista = pcall(Ext.Json.Parse, carga)
    if not ok or type(lista) ~= "table" then return end
    monturas = {}
    local n = 0
    for guid, d in pairs(lista) do
        if type(d) == "table" then
            monturas[Id(guid)] = { t = tostring(d.t), e = type(d.e) == "table" and d.e or {} }
            n = n + 1
            local lleva = {}
            for pieza, si in pairs(monturas[Id(guid)].e) do if si then lleva[#lleva + 1] = pieza end end
            Aviso("montura de cría %s: %s (lleva: %s)", guid, tostring(d.t), #lleva > 0 and table.concat(lleva, ", ") or "nada")
        end
    end
    -- la primera vez, la próxima apertura con detalle (comprobar que el menú sigue igual)
    if primeraVez and n > 0 then
        primeraVez = false
        pendientes = APERTURAS
    end
    -- la raíz de Noesis, desde un contexto diferido (el SE avisa: desde el global se puede colgar)
    if n > 0 then
        if Ext.UI.Defer then Ext.UI.Defer(Instalar) else Instalar() end
    end
end)

Ext.Events.GameStateChanged:Subscribe(function(e)
    if e.FromState == Ext.Enums.ClientGameState.Running then
        gancho = nil          -- la raíz de la interfaz cambia: se vuelve a escuchar al pulsar el botón
        ganchoAbierto = false
    end
end)
