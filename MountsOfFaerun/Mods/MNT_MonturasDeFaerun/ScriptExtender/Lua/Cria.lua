-- Monturas de Faerûn, servidor: monturas que se crían (pas del mod de proves al principal, l'usuari 2026-12-12; el
-- disseny i les proves 193-213 són al mod de proves, Crianza.lua). Datos de cada montura en CriaDatos.lua (cria.py).
-- - Cada montura es única (una por clave: un rothe, un lobo…): datos[clave] = { guid, nivel, xp, dueno, acariciado,
--   montado, equipo = { pieza = objeto }, bolsa, bolsaLimite, recurso, fuera }. En Ext.Vars (MNTCria).
-- - Nivel 1: la mitad de grande (MNT_CRIA_NIVEL_1), no se monta; experiencia acariciando (10, una vez por descanso
--   largo) y con comida que le guste (5). Nivel 2 o más: acariciar 5, comida 2, enemigo derrotado montado 5.
--   Umbrales 0/100/400/800. Al subir: estado con texto encima y el efecto del juego.
-- - Menú del botón derecho (MenuMontura.lua, cliente; MNT_MenuOpcion): Alimentar, Acariciar, Alforjas, Montar y Equipar
--   (silla nivel 2, petate nivel 3, armadura nivel 4; acumulativas). Clic izquierdo: montar.
-- - Habilidades del jinete por nivel (un estado por casilla, CriaDatos.Monturas[m].habilidades), «Paso de montura» y
--   «Acción de montura» (MNT_CRIA_PASO_n). Montar sin cría (botones «Montar» del contenedor, API de otros mods, cuerno
--   de dragón): todas, como nivel 4 con la armadura.
-- - Una sola montura activa (l'usuari, 2026-12-12: «que només es pugui tenir una muntura activa alhora»): por personaje;
--   llamar a otra (cuerno, silbar, recibir) guarda la que estaba fuera (fuera de escena, con sus datos).
-- - Cuerno: la primera vez llega la montura joven; después, la llama. Dragones (D54, el usuario 2026-12-13: «Ha de ser
--   igual als altres»): lo mismo, pero llegan adultos (nivel 4), sin equipo (no llevan silla) y se montan con el menú.
-- - Huevos: tras un descanso largo, una ventana avisa; usarlo trae la montura joven, da el cuerno y el huevo se va.
-- Lua porque nada de esto se puede hacer con stats (crear y guardar la criatura, el menú, la experiencia). Todo al
-- registro, «[Monturas] Cría».
MNTCria = {}

local CANAL_ESTADO = "MNT_CriaEstado"   -- servidor → clientes: { [guid] = { t = título, e = { pieza = true } } }
local CANAL_OPCION = "MNT_MenuOpcion"   -- cliente → servidor: { opcion, montura, pieza }
local M = CriaDatos.Monturas
local UMBRAL = CriaDatos.Umbral
local GANA = { [1] = { acariciar = 10, comida = 5, enemigo = 0 }, [2] = { acariciar = 5, comida = 2, enemigo = 5 } }
local CERCA = 2.5                        -- m: más lejos, el personaje va hasta la montura
local FEMENINO = "3806477c-65a7-4100-9f92-be4c12c4fa4f"
local SALTO = { { "CMBT_Skill_JumpFlight_01_Cast_f49c1788-7819-481f-9b83-2344d708e682", 600 },
                { "CMBT_Skill_JumpFlight_01_Ascend_8ee67630-f1c7-441d-aaf6-fa4633c890da", 600 },
                { "CMBT_Skill_JumpFlight_01_Descend_ac61dc44-d236-4d19-920c-31ab9dd5a993", 530 } }
-- Animaciones por grupo de cuerpo (prova 197 del mod de proves) y propias de los cuerpos pequeños (AnimCuerpos.lua)
local LOOT = { { "UTIL_Loot_01_ab7b2bab-e9be-4462-9771-aa17f93a14ac", 900 },
               { "UTIL_Loot_01_ab7b2bab-e9be-4462-9771-aa17f93a14ac", 900 } }
local GRUPO_ANIM = { HUM_M = "M", HUM_MS = "M", HUM_FS = "M", HRC_M = "M", HRC_F = "M", DGB_M = "M", HUM_F = "F",
                     DGB_F = "DGB_F", DWR_M = "DWR_M", DWR_F = "DWR_F", HFL_M = "HFL_M", HFL_F = "HFL_F",
                     GNO_F = "GNO_F", GNO_M = "GNO_M" }
local GRUPO_RESERVA = { DWR_M = "DWR", DWR_F = "DWR", HFL_M = "PEQ", HFL_F = "PEQ", GNO_F = "PEQ", GNO_M = "GNO_M" }
local function Propia(cuerpo, nombre)
    local a = MNTAnimCuerposDatos[cuerpo].anims[nombre]
    return { { a.nombre, a.ms } }
end
local function Propias(t, m, f)
    for _, c in ipairs({ "GNO_M", "DWR_M", "HFL_M" }) do t[c] = Propia(c, m) end
    for _, c in ipairs({ "GNO_F", "DWR_F", "HFL_F" }) do t[c] = Propia(c, f) end
    return t
end
local PERRO = { { "CUST_WRLD_PettingDog_01_16643fb5-0e32-4438-a6ba-07c1ea9b4cd8", 9700 } }
local ANIM = {
    acariciar_cria = Propias({ M = PERRO, F = PERRO, DGB_F = PERRO,
                       reserva = { DWR = { { "UTIL_Inspect_01_b24211b9-76ab-4ba8-a134-00c75657f65e", 2000 } }, PEQ = LOOT, GNO_M = LOOT },
                       criatura = { "IDLE_Random_Peace_03_1c364663-4698-4f11-a39a-85833e4d0d75", 0 } }, "PettingDog", "PettingDog"),
    acariciar = Propias({ M = { { "UTIL_Animal_Petting_01_High_e7b810df-cc67-46a3-b2dc-f87bcdd2c896", 5970 } },
                  F = { { "CUST_PettingOx_01_504cd5df-a26e-4813-a4e2-f048734bfe30", 17900 } },
                  DGB_F = { { "UTIL_Animal_Petting_01_High_e7b810df-cc67-46a3-b2dc-f87bcdd2c896", 5970 } },
                  reserva = { DWR = { { "UTIL_Inspect_01_b24211b9-76ab-4ba8-a134-00c75657f65e", 2000 } }, PEQ = LOOT, GNO_M = LOOT },
                  criatura = { "IDLE_Random_Peace_03_1c364663-4698-4f11-a39a-85833e4d0d75", 0 } }, "Petting_High", "PettingOx"),
    alimentar = Propias({ M = { { "CUST_Barricade_Give_01_1a30749f-a2fa-46d5-b161-eeac5472d4c6", 4430 } },
                  F = { { "CUST_Drop_Cargo_01_99c77bb0-525d-450a-90cb-92e86a69a545", 8000 } },
                  DGB_F = { { "CUST_Drop_Cargo_01_99c77bb0-525d-450a-90cb-92e86a69a545", 8000 } },
                  reserva = { DWR = LOOT, PEQ = LOOT,
                              GNO_M = { { "CUST_DropItem_01_a61ba17e-affb-47af-a915-90e1f3f07439", 3670 } } },
                  -- UTIL_Eat_01: la tienen todas las de cría salvo las de pantera (prueba 218: 6d0eb490 era
                  -- CUST_EatingFromTrough, solo jabalí y rothe); dientes de sable y grifo, en CRIATURA_PROPIA
                  criatura = { "UTIL_Eat_01_88e837ec-7a04-44d2-b1ce-35d083c5390a", 2000 } }, "Barricade_Give", "Drop_Cargo"),
    montar = { todos = SALTO },
    alforjas = { todos = { LOOT[1] } },
}
-- Comida que le gusta: palabras del nombre de stats (en minúsculas)
local HERBIVORO = { "vegetable", "fruit", "berry", "berries", "bread", "walnut", "nut", "horseradish", "honey", "apple",
                    "carrot", "potato", "zucchini", "cabbage", "melon", "pear", "grape", "corn", "mushroom", "fung",
                    "shroom", "cheese", "onion", "garlic", "lettuce", "pepper", "tomato", "pumpkin", "kiwi", "lemon",
                    "orange", "banana", "goodberry", "mint", "porridge", "pastry", "tart", "cookie", "scone", "bagel",
                    "baguette", "bun", "loaf", "salad", "fries", "soup_vegetable", "soup_pumpkin", "soup_tomato",
                    "soup_onion", "soup_peas", "soup_mushroom" }
local CARNIVORO = { "meat", "chicken", "beef", "hamster", "cormorant", "haggis", "pudding", "neogi", "egg", "salmon",
                    "fish", "ham", "sausage", "boar", "rat", "bacon", "steak", "crab", "jerky", "pork", "pig", "turkey",
                    "seafood", "shrimp", "beholder", "roast", "goat", "dinner", "stew", "paella", "ration" }
local GUSTOS = { herbivoro = HERBIVORO, carnivoro = CARNIVORO, omnivoro = {} }
for _, p in ipairs(HERBIVORO) do table.insert(GUSTOS.omnivoro, p) end
for _, p in ipairs(CARNIVORO) do table.insert(GUSTOS.omnivoro, p) end
-- textos para el jugador: claves de MNTTexto (Textos.lua, herramientas/textos_lua.py)
local NO_LE_GUSTA = { herbivoro = "come_herbivoro", carnivoro = "come_carnivoro", omnivoro = "come_omnivoro" }
local ORDEN = { "sella", "petate", "armadura" }
local PIEZAS = {
    sella = { plantilla = CriaDatos.Silla, nivel = 2, nombre = "pieza_sella" },
    petate = { plantilla = CriaDatos.Petate, nivel = 3, nombre = "pieza_petate" },
    armadura = { plantilla = CriaDatos.Armadura, nivel = 4, nombre = "pieza_armadura" },
}

local datos = {}        -- [clave] = { guid, nivel, xp, dueno, … }
local huevos = {}       -- [clave] = { listo = bool }
local yendo = {}        -- [evento de llegada] = función que sigue
local guardarAlBajar = {}   -- [jinete] = true: al desmontar, la montura no sale (se llama a otra)
local bolsaFuera = nil  -- { bolsa, montura, t0 } mientras las alforjas están abiertas fuera de la montura

local function Aviso(texto, ...)
    Ext.Utils.Print("[Monturas] Cría: " .. string.format(texto, ...))
end

local function Id(guid)
    return type(guid) == "string" and string.sub(guid, -36) or nil
end

local function Ventana(personaje, texto)
    pcall(Osi.OpenMessageBox, personaje, texto)
end

Ext.Vars.RegisterModVariable(ModuleUUID, "MNTCria", {})

local function Guardar()
    Ext.Vars.GetModVariables(ModuleUUID).MNTCria = { monturas = datos, huevos = huevos }
end

local function Api()
    return Mods and Mods.MNT_MonturasDeFaerun
end

local function NivelDe(xp)
    local n = 1
    for i, u in ipairs(UMBRAL) do
        if xp >= u then n = i end
    end
    return n
end

local function PorGuid(guid)
    local id = Id(guid)
    for clave, d in pairs(datos) do
        if d.guid == id then return clave, d end
    end
    return nil, nil
end

local function Titulo(clave, d)
    local nombre = MNTTextosDatos.handles["nombre_" .. clave] and MNTTexto.T("nombre_" .. clave) or M[clave].nombre
    if d.nivel >= #UMBRAL then
        return MNTTexto.T("titulo_max", nombre, d.nivel)
    end
    return MNTTexto.T("titulo", nombre, d.nivel, d.xp - UMBRAL[d.nivel], UMBRAL[d.nivel + 1] - UMBRAL[d.nivel])
end

-- Qué monturas hay fuera y su título, a todos los clientes (el menú solo sale sobre ellas)
local function Difundir()
    local lista = {}
    for clave, d in pairs(datos) do
        if d.guid and not d.fuera then
            local e = {}
            for pieza, objeto in pairs(d.equipo or {}) do e[pieza] = objeto ~= nil end
            lista[d.guid] = { t = Titulo(clave, d), e = e }
        end
    end
    pcall(Ext.Net.BroadcastMessage, CANAL_ESTADO, Ext.Json.Stringify(lista))
end

local function PonerNivel(guid, d)
    for i, estado in ipairs(CriaDatos.Niveles) do
        if i == d.nivel then
            if Osi.HasActiveStatus(guid, estado) ~= 1 then pcall(Osi.ApplyStatus, guid, estado, -1, 1, guid) end
        elseif Osi.HasActiveStatus(guid, estado) == 1 then
            pcall(Osi.RemoveStatus, guid, estado)
        end
    end
    local ok, err = pcall(function()
        local e = Ext.Entity.Get(guid)
        if e.EocLevel ~= nil and e.EocLevel.Level ~= d.nivel then
            e.EocLevel.Level = d.nivel
            e:Replicate("EocLevel")
        end
        if e.AvailableLevel ~= nil and e.AvailableLevel.Level ~= d.nivel then
            e.AvailableLevel.Level = d.nivel
            e:Replicate("AvailableLevel")
        end
    end)
    if not ok then Aviso("nivel del juego de %s: ERROR %s", guid, tostring(err)) end
end

-- Aspecto según las piezas puestas (todas las monturas de cría: solta_aspectes.py)
local function PonerAspecto(clave, d)
    local asp = M[clave].aspectos
    if asp == nil or d.guid == nil then return end
    local e = d.equipo or {}
    local k = e.sella and (e.petate and (e.armadura and "SPA" or "SP") or "S") or nil
    local quiere = k and asp[k] or nil
    for _, estado in pairs(asp) do
        if estado ~= quiere and Osi.HasActiveStatus(d.guid, estado) == 1 then pcall(Osi.RemoveStatus, d.guid, estado) end
    end
    if quiere and Osi.HasActiveStatus(d.guid, quiere) ~= 1 then
        local ok, err = pcall(Osi.ApplyStatus, d.guid, quiere, -1, 1, d.guid)
        Aviso("%s (%s): aspecto %s (%s): %s", d.guid, clave, k, quiere, ok and "ok" or ("ERROR " .. tostring(err)))
    end
end

-- «Acción de montura» de un personaje (entrada de ActionResources o nil)
local function EntradaRecurso(personaje)
    local ok, r = pcall(function()
        for uuid, lista in pairs(Ext.Entity.Get(personaje).ActionResources.Resources) do
            local def = Ext.StaticData.Get(uuid, "ActionResource")
            if def and def.Name == CriaDatos.Recurso then return lista[1] end
        end
    end)
    return ok and r or nil
end

local function RecursoTexto(personaje)
    local r = EntradaRecurso(personaje)
    return r and string.format("%s/%s", tostring(r.Amount), tostring(r.MaxAmount)) or "-"
end

-- Al volver a montar, lo que quedaba (d.recurso), para que montar y desmontar no la recargue (prueba 200: a los 2,5 s se
-- vuelve a mirar por si el juego la ha llenado otra vez)
local function ReponerRecurso(jinete, d)
    if d == nil or d.recurso == nil then return end
    local guardado = d.recurso
    local function Bajar(cuando)
        local r = EntradaRecurso(jinete)
        if r == nil then
            Aviso("acción de montura de %s (%s): no se encuentra para reponer %s", jinete, cuando, tostring(guardado))
            return
        end
        if r.Amount > guardado then
            local antes = r.Amount
            r.Amount = math.min(guardado, r.MaxAmount)
            pcall(function() Ext.Entity.Get(jinete):Replicate("ActionResources") end)
            Aviso("acción de montura de %s (%s): %s → %s de %s", jinete, cuando, tostring(antes), tostring(r.Amount), tostring(r.MaxAmount))
        else
            Aviso("acción de montura de %s (%s): %s de %s (bien)", jinete, cuando, tostring(r.Amount), tostring(r.MaxAmount))
        end
    end
    Ext.Timer.WaitFor(800, function() Bajar("al montar") end)
    Ext.Timer.WaitFor(3300, function() Bajar("2,5 s después") end)
end

local function TodosLosEstados()
    local t = {}
    for _, m in pairs(M) do
        for _, h in ipairs(m.habilidades) do t[#t + 1] = h.estado end
    end
    for _, p in ipairs(CriaDatos.Pasos) do t[#t + 1] = p.estado end
    return t
end
local ESTADOS_JINETE = TodosLosEstados()

local function QuitarHabilidades(jinete)
    local quitados = {}
    for _, e in ipairs(ESTADOS_JINETE) do
        if Osi.HasActiveStatus(jinete, e) == 1 then
            pcall(Osi.RemoveStatus, jinete, e)
            quitados[#quitados + 1] = e
        end
    end
    if Osi.HasActiveStatus(jinete, CriaDatos.EstadoArmadura) == 1 then pcall(Osi.RemoveStatus, jinete, CriaDatos.EstadoArmadura) end
    if #quitados > 0 then Aviso("%s: fuera las habilidades de montura (%s)", jinete, table.concat(quitados, ", ")) end
end

-- Habilidades del jinete: por el nivel de la cría (d) o, sin cría (nil), todas (nivel 4 con la armadura)
local function PonerHabilidades(jinete, clave, d)
    local nivel = d and d.nivel or 4
    local armadura = d == nil or (d.equipo and d.equipo.armadura)
    local nuevas, estados = {}, {}
    for _, h in ipairs(M[clave].habilidades) do
        if nivel >= h.nivel and (not h.armadura or armadura) then
            if Osi.HasActiveStatus(jinete, h.estado) ~= 1 then
                local ok = pcall(Osi.ApplyStatus, jinete, h.estado, -1, 1, jinete)
                estados[#estados + 1] = h.estado .. (ok and "" or " (ERROR)")
                for _, x in ipairs(h.hechizos) do nuevas[#nuevas + 1] = x end
                if h.vuela then nuevas[#nuevas + 1] = h.volar or CriaDatos.Vuelo.Volar end
            end
        elseif Osi.HasActiveStatus(jinete, h.estado) == 1 then
            pcall(Osi.RemoveStatus, jinete, h.estado)
        end
    end
    for _, p in ipairs(CriaDatos.Pasos) do
        if nivel >= p.nivel and nivel <= p.hasta then
            if Osi.HasActiveStatus(jinete, p.estado) ~= 1 then
                local ok = pcall(Osi.ApplyStatus, jinete, p.estado, -1, 1, jinete)
                estados[#estados + 1] = p.estado .. (ok and "" or " (ERROR)")
            end
        elseif Osi.HasActiveStatus(jinete, p.estado) == 1 then
            pcall(Osi.RemoveStatus, jinete, p.estado)
        end
    end
    Aviso("%s en %s: habilidades de nivel %d%s%s%s", jinete, clave, nivel, d and "" or " (sin cría: todas)",
        #nuevas > 0 and (": nuevas " .. table.concat(nuevas, ", ")) or "",
        #estados > 0 and ("; estados " .. table.concat(estados, ", ")) or "")
    if #nuevas > 0 then
        Ext.Timer.WaitFor(1500, function() pcall(MNTBarra.Poner, jinete, nuevas) end)
    end
    if #estados > 0 then ReponerRecurso(jinete, d) end
end

local function Ganar(clave, cuanto, motivo)
    local d = datos[clave]
    if d == nil or cuanto <= 0 then return 0 end
    local antes = d.xp
    d.xp = math.min(d.xp + cuanto, UMBRAL[#UMBRAL])
    local nivel = NivelDe(d.xp)
    Aviso("%s (%s): +%d de experiencia por %s → %d (nivel %d)", tostring(d.guid), clave, d.xp - antes, motivo, d.xp, nivel)
    if nivel ~= d.nivel then
        d.nivel = nivel
        if d.guid then
            PonerNivel(d.guid, d)
            -- montada, la criatura está fuera de escena: el texto y el efecto, sobre el jinete (que es la montura que
            -- se ve; prueba 218: «si pujes de nivell sobre la montura, no hi ha cap efecte visual»)
            local quien = d.montado or d.guid
            pcall(Osi.ApplyStatus, quien, CriaDatos.EstadoSube, 6.0, 1, quien)
            local okFx, errFx = pcall(Osi.PlayEffect, quien, CriaDatos.EfectoSube, "Dummy_Root", 1.0)
            Aviso("%s (%s) SUBE AL NIVEL %d (efecto sobre %s: %s)", d.guid, clave, nivel,
                d.montado and ("el jinete " .. tostring(d.montado)) or "la montura", okFx and "ok" or tostring(errFx))
        end
        if d.montado then PonerHabilidades(d.montado, clave, d) end
    end
    Guardar()
    Difundir()
    return d.xp - antes
end

-- Cuerpo del personaje (prova 197): por las etiquetas de raza, el sexo (FEMALE) y la forma fuerte
local RAZAS = { HUMAN = "HUM", ELF = "HUM", DROW = "HUM", HALFELF = "HUM", TIEFLING = "HUM", GITHYANKI = "HUM",
                HALFORC = "HRC", DRAGONBORN = "DGB", DWARF = "DWR", GNOME = "GNO", HALFLING = "HFL" }
local function CuerpoDe(personaje)
    local raza = nil
    pcall(function()
        for _, t in pairs(Ext.Entity.Get(personaje).Tag.Tags) do
            local okN, nombre = pcall(function() return Ext.StaticData.Get(t, "Tag").Name end)
            if okN and nombre then
                local n = string.upper(nombre):gsub("^REALLY_", "")
                if RAZAS[n] and (raza == nil or raza == "HUM") then raza = RAZAS[n] end
            end
        end
    end)
    local okT, mujer = pcall(Osi.IsTagged, personaje, FEMENINO)
    local sexo = (okT and mujer == 1) and "F" or "M"
    local okF, forma = pcall(function() return Ext.Entity.Get(personaje).CharacterCreationStats.BodyShape end)
    local fuerte = okF and forma == 1 and (raza == "HUM" or raza == nil)
    return (raza or "HUM") .. "_" .. sexo .. (fuerte and "S" or "")
end

local function AnimacionDe(a, cuerpo)
    if a.todos then return a.todos, "todos" end
    local g = GRUPO_ANIM[cuerpo]
    local r = GRUPO_RESERVA[cuerpo]
    if r and a.reserva and not MNTAnimCuerpos.Enlazar(cuerpo) then
        return a.reserva[r], r .. " (reserva: animaciones propias sin enlazar)"
    end
    return g and a[g] or nil, g or "sin grupo"
end

-- Animaciones de la montura propias de una criatura (en lugar de a.criatura): [clave][anim] = { {animación, ms}, … }.
-- Alosaurio (el usuario, 2026-12-13: «no té animació quan l'acaricies. Posa-li alguna, i posa-li el so que fa quan surt
-- de sigil»): el dilofosaure no tiene IDLE_Random_Peace_03; su salida de sigilo en paz (STAT_Sneak_Peace_01_End, lleva
-- la voz Awake de la plantilla) y después su reposo aleatorio IDLE_Random_Peace_01 (claves de su juego DILOPHOSAURUS)
local ALO = { { "STAT_Sneak_Peace_01_End_fc43a390-269b-4207-a7fc-fc6b015eeb11", 1400 },
              { "IDLE_Random_Peace_01_b5d99946-0646-4bdd-88a0-9604872a0dd9", 0 } }
-- las de pantera (dientes de sable, grifo) no tienen ninguna animación de comer: su reposo aleatorio
local PANTERA_COME = { { "IDLE_Random_Peace_03_1c364663-4698-4f11-a39a-85833e4d0d75", 0 } }
local CRIATURA_PROPIA = { Alosaurio = { acariciar = ALO, acariciar_cria = ALO },
                          DientesDeSable = { alimentar = PANTERA_COME }, Grifo = { alimentar = PANTERA_COME } }

-- Ir hasta la montura (si está lejos), mirarla y hacer la animación; después, siguiente()
local function IrYHacer(personaje, montura, anim, siguiente)
    local function Hacer()
        pcall(Osi.SteerTo, personaje, montura, 0)
        local a = ANIM[anim]
        local cuerpo = CuerpoDe(personaje)
        local lista, grupo = AnimacionDe(a, cuerpo)
        lista = lista or {}
        if #lista == 0 then Aviso("%s: %s sin animación para el cuerpo %s", personaje, anim, cuerpo) end
        local espera = 0
        for i, paso in ipairs(lista) do
            Ext.Timer.WaitFor(math.max(espera, 1), function()
                local ok, err = pcall(Osi.PlayAnimation, personaje, paso[1], "")
                Aviso("%s: animación %s %d/%d (%s/%s, %s): %s", personaje, anim, i, #lista, cuerpo, tostring(grupo),
                    paso[1], ok and "pedida" or ("ERROR " .. tostring(err)))
            end)
            espera = espera + paso[2]
        end
        local claveM = PorGuid(montura)
        local propia = claveM and CRIATURA_PROPIA[claveM] and CRIATURA_PROPIA[claveM][anim]
        if propia then
            local t = math.max(a.criatura and a.criatura[2] or 0, 1)   -- la misma espera que a.criatura
            for i, paso in ipairs(propia) do
                Ext.Timer.WaitFor(t, function()
                    if i == 1 then pcall(Osi.SteerTo, montura, personaje, 0) end
                    local ok = pcall(Osi.PlayAnimation, montura, paso[1], "")
                    Aviso("%s: animación propia de %s %d/%d (%s): %s", montura, claveM, i, #propia, paso[1], ok and "pedida" or "ERROR")
                end)
                t = t + paso[2]
            end
        elseif a.criatura then
            Ext.Timer.WaitFor(math.max(a.criatura[2], 1), function()
                pcall(Osi.SteerTo, montura, personaje, 0)
                local ok = pcall(Osi.PlayAnimation, montura, a.criatura[1], "")
                Aviso("%s: animación de la montura (%s): %s", montura, a.criatura[1], ok and "pedida" or "ERROR")
            end)
        end
        Ext.Timer.WaitFor(anim == "montar" and espera or 600, siguiente)
    end
    local okD, dist = pcall(Osi.GetDistanceTo, personaje, montura)
    if not okD or type(dist) ~= "number" or dist <= CERCA then
        Hacer()
        return
    end
    local evento = "MNT_Cria_Llega_" .. tostring(Ext.Utils.MonotonicTime())
    local hecho = false
    local function Una()
        if hecho then return end
        hecho = true
        yendo[evento] = nil
        Hacer()
    end
    yendo[evento] = Una
    Aviso("%s va hasta %s (%.1f m)", personaje, montura, dist)
    pcall(Osi.CharacterMoveTo, personaje, montura, "Run", evento)
    Ext.Timer.WaitFor(math.floor(dist * 400) + 2000, Una)   -- si no llega el aviso de llegada, una sola vez
end

Ext.Osiris.RegisterListener("EntityEvent", 2, "after", function(_, evento)
    local f = yendo[evento]
    if f then f() end
end)

-- Objeto en el inventario de alguien (con las bolsas): uuid o nil. filtro(uuid, stats) → true si sirve
local function BuscarEn(holder, filtro, prof)
    local ok, items = pcall(function()
        return Ext.Entity.Get(holder).InventoryOwner.PrimaryInventory.InventoryContainer.Items
    end)
    for _, v in pairs((ok and items) or {}) do
        local okI, uuid, stats = pcall(function() return v.Item.Uuid.EntityUuid, v.Item.Data.StatsId end)
        if okI and uuid then
            if filtro(uuid, stats) then return uuid, stats end
            if (prof or 0) < 2 and Osi.IsContainer(uuid) == 1 then
                local u, s = BuscarEn(uuid, filtro, (prof or 0) + 1)
                if u then return u, s end
            end
        end
    end
    return nil
end

local function Grupo()
    local lista = {}
    local ok, filas = pcall(function() return Osi.DB_Players:Get(nil) end)
    for _, f in ipairs(ok and filas or {}) do lista[#lista + 1] = Id(f[1]) end
    return lista
end

local function BuscarEnElGrupo(plantilla)
    for _, j in ipairs(Grupo()) do
        local u = BuscarEn(j, function(uuid) return Id(Osi.GetTemplate(uuid)) == plantilla end)
        if u then return u end
    end
    return nil
end

local OPCIONES = {}

function OPCIONES.acariciar(personaje, clave, d)
    IrYHacer(personaje, d.guid, d.nivel <= 1 and "acariciar_cria" or "acariciar", function()
        if d.acariciado then
            Aviso("%s acaricia otra vez a %s: sin experiencia hasta el próximo descanso largo", personaje, clave)
            return
        end
        d.acariciado = true
        Ganar(clave, GANA[math.min(d.nivel, 2)].acariciar, "acariciar")
    end)
end

function OPCIONES.alimentar(personaje, clave, d)
    local dieta = M[clave].dieta
    local hayComida = false
    local vistas = {}
    local uuid, stats = BuscarEn(personaje, function(u, s)
        if not s then return false end
        local okS, cat = pcall(function() return Ext.Stats.Get(s).ObjectCategory end)
        cat = okS and tostring(cat) or ""
        local n = string.lower(s)
        -- prueba 215: la carne del juego es «RawMeat» (sin «Food») y parte de la comida no tiene categoría
        -- (OBJ_FOOD_Ham hereda de OBJ_RawFoodIngredient): también vale «food» en el nombre de stats
        local esComida = cat:find("Food") or cat:find("RawMeat") or n:find("food", 1, true)
        if not esComida or cat:find("Rotten") or n:find("rotten", 1, true) or n:find("spoiled", 1, true) then return false end
        hayComida = true
        vistas[#vistas + 1] = s
        for _, palabra in ipairs(GUSTOS[dieta]) do
            if n:find(palabra, 1, true) then return true end
        end
        return false
    end)
    if uuid == nil then
        Aviso("%s no tiene comida que le guste a %s (%s; comida que lleva: {%s})", personaje, clave, dieta, table.concat(vistas, ", "))
        Ventana(personaje, MNTTexto.T(hayComida and NO_LE_GUSTA[dieta] or "sin_comida"))
        return
    end
    IrYHacer(personaje, d.guid, "alimentar", function()
        local plantilla = Osi.GetTemplate(uuid)
        local okO, dueno = pcall(Osi.GetInventoryOwner, uuid)
        local ok, err = pcall(Osi.TemplateRemoveFrom, plantilla, okO and dueno or personaje, 1)
        Aviso("%s da %s (%s) a %s: %s", personaje, stats, uuid, clave, ok and "quitado" or ("ERROR " .. tostring(err)))
        Ganar(clave, GANA[math.min(d.nivel, 2)].comida, "comida " .. tostring(stats))
    end)
end

-- Alforjas (prueba 200): una bolsa propia (CriaDatos.Alforjas) en el inventario de la montura; Alforjas la pasa un
-- momento al jinete y la abre con Use; al cerrarla vuelve a la montura
local function ExisteBolsa(d)
    if d.bolsa == nil then return false end
    local ok, e = pcall(Osi.Exists, d.bolsa)
    return ok and e == 1
end

local function CrearBolsa(clave, d)
    if ExisteBolsa(d) then return d.bolsa end
    local x, y, z = Osi.GetPosition(d.guid)
    local okC, bolsa = pcall(Osi.CreateAt, CriaDatos.Alforjas, x, y, z, 0, 0, "")
    if not okC or bolsa == nil then
        Aviso("alforjas: no se crea la bolsa de %s: %s", clave, tostring(bolsa))
        return nil
    end
    bolsa = Id(bolsa)
    local okI = pcall(Osi.ToInventory, bolsa, d.guid, 1, 0, 0)
    d.bolsa = bolsa
    Guardar()
    Aviso("alforjas: bolsa %s creada para %s, a su inventario: %s", bolsa, clave, okI and "ok" or "ERROR")
    return bolsa
end

local function AmpliarBolsa(bolsa, d)
    local ok, err = pcall(function()
        local datosInv = Ext.Entity.Get(bolsa).InventoryOwner.PrimaryInventory.InventoryData
        local antes = datosInv.SlotLimit
        if d.bolsaLimite == nil or d.bolsaLimite > 65535 then d.bolsaLimite = 65535 end
        if antes ~= d.bolsaLimite then
            datosInv.SlotLimit = d.bolsaLimite
            Ext.Entity.Get(bolsa).InventoryOwner.PrimaryInventory:Replicate("InventoryData")
        end
        Aviso("alforjas: capacidad de la bolsa %s: %s -> %s", bolsa, tostring(antes), tostring(datosInv.SlotLimit))
    end)
    if not ok then Aviso("alforjas: no se cambia la capacidad de %s: %s", bolsa, tostring(err)) end
end

local function GuardarBolsa(motivo)
    if bolsaFuera == nil then return end
    local b = bolsaFuera
    bolsaFuera = nil
    pcall(Osi.SetVisible, b.bolsa, 1)
    local ok, err = pcall(Osi.ToInventory, b.bolsa, b.montura, 1, 0, 0)
    Aviso("alforjas: la bolsa %s vuelve a %s por %s: %s", b.bolsa, b.montura, motivo, ok and "ok" or ("ERROR " .. tostring(err)))
end

function OPCIONES.alforjas(personaje, clave, d)
    if M[clave].adulta then
        Ventana(personaje, MNTTexto.T("dragon_sin_alforjas"))
        return
    elseif d.nivel < 3 then
        Ventana(personaje, MNTTexto.T("alforjas_nivel"))
        return
    elseif not (d.equipo and d.equipo.petate) then
        Ventana(personaje, MNTTexto.T("alforjas_petate"))
        return
    end
    local okC, enCombate = pcall(Osi.IsInCombat, personaje)
    if okC and enCombate == 1 then
        Ventana(personaje, MNTTexto.T("alforjas_combate"))
        return
    end
    GuardarBolsa("abrir otra vez")
    local bolsa = CrearBolsa(clave, d)
    if bolsa == nil then
        Ventana(personaje, MNTTexto.T("alforjas_error"))
        return
    end
    AmpliarBolsa(bolsa, d)
    IrYHacer(personaje, d.guid, "alforjas", function()
        local okM, errM = pcall(Osi.ToInventory, bolsa, personaje, 1, 0, 0)
        bolsaFuera = { bolsa = bolsa, montura = d.guid, t0 = Ext.Utils.MonotonicTime() }
        Aviso("alforjas: la bolsa %s de %s pasa a %s: %s", bolsa, clave, personaje, okM and "ok" or ("ERROR " .. tostring(errM)))
        Ext.Timer.WaitFor(300, function()
            local okU, errU = pcall(Osi.Use, personaje, bolsa, 1, 1, "MNT_Alforjas")
            Aviso("alforjas: Use(%s, %s): %s", personaje, bolsa, okU and "pedido" or ("ERROR " .. tostring(errU)))
        end)
    end)
end

Ext.Osiris.RegisterListener("Closed", 1, "after", function(objeto)
    -- un Closed antes de 1,3 s del Use (llega al abrir) no la devuelve
    if bolsaFuera and Id(objeto) == bolsaFuera.bolsa then
        local ms = Ext.Utils.MonotonicTime() - bolsaFuera.t0
        if ms < 1300 then
            Aviso("alforjas: Closed de la bolsa a los %d ms (al abrir): se queda", ms)
        else
            GuardarBolsa(string.format("cerrar la ventana (a los %d ms)", ms))
        end
    end
end)
Ext.Osiris.RegisterListener("LevelUnloading", 1, "before", function(_) GuardarBolsa("cambiar de nivel") end)

-- Una sola montura activa por personaje: guarda (fuera de escena) las demás que tenga fuera, salvo «salvo»
local function GuardarOtras(personaje, salvo)
    for clave, d in pairs(datos) do
        if clave ~= salvo and d.dueno == personaje and d.guid and not d.fuera then
            if d.montado == personaje then
                -- va montado en otra: baja y esa no sale
                guardarAlBajar[personaje] = true
                local api = Api()
                if api then pcall(api.Desmontar, personaje) end
                Aviso("%s llama a %s: baja de %s, que se queda guardada", personaje, tostring(salvo), clave)
            elseif d.montado == nil then
                pcall(Osi.SetOnStage, d.guid, 0)
                Aviso("%s llama a %s: %s (%s) se guarda (una sola montura activa)", personaje, tostring(salvo), clave, d.guid)
            end
            d.fuera = true
        end
    end
end

-- Rothe suelto: no lucha y nadie lo hiere; «tiene diálogo» para que el clic izquierdo llegue como DialogStartRequested
local function Preparar(guid)
    for nombre, f in pairs({ combate = function() Osi.SetCanJoinCombat(guid, 0) end,
                             luchar = function() Osi.SetCanFight(guid, 0) end,
                             invulnerable = function() Osi.PROC_SetInvulnerable(guid, 1) end,
                             dialogo = function() Osi.SetHasDialog(guid, 1) end }) do
        local ok, err = pcall(f)
        if not ok then Aviso("preparar %s (%s): ERROR %s", guid, nombre, tostring(err)) end
    end
end

function OPCIONES.montar(personaje, clave, d)
    local adulta = M[clave].adulta   -- dragones: adultos y sin silla
    if d.nivel < 2 and not adulta then
        Ventana(personaje, MNTTexto.T("muy_joven"))
        return
    end
    if not adulta and not (d.equipo and d.equipo.sella) then
        Ventana(personaje, MNTTexto.T("silla_primero"))
        return
    end
    local api = Api()
    if api == nil or api.Montar == nil then
        Aviso("montar: no está la API de Monturas")
        return
    end
    GuardarBolsa("montar")
    -- enEscena: con su animación de subir (SubirBajar.lua) la suelta se esconde cuando sale la montada
    local function Subir(enEscena)
        GuardarOtras(personaje, clave)
        d.fuera = false
        if not enEscena then pcall(Osi.SetOnStage, d.guid, 0) end
        d.montado = personaje
        d.dueno = personaje
        Guardar()
        -- la montura montada lleva todas las piezas: se dice cuáles no se ven (las que la cría no lleva)
        local ocultar = {}
        d.equipo = d.equipo or {}
        if not d.equipo.petate then ocultar[#ocultar + 1] = "_Marfega" end
        if not d.equipo.armadura then
            ocultar[#ocultar + 1] = "_Armadura_"
            -- la armadura del juego (malla «Armor» de lobo, oso y jabalí: MNT_<m>_<g>_Armor.GR2): como la suelta, solo
            -- con armadura (prueba 218: «s'ha de veure idèntic a quan no hi estic muntat»)
            ocultar[#ocultar + 1] = "_Armor."
        end
        local ok, res = pcall(api.Montar, personaje, clave, ocultar)
        Aviso("%s monta en %s (%s): %s; piezas que no se ven: {%s}", personaje, clave, d.guid,
            ok and tostring(res) or ("ERROR " .. tostring(res)), table.concat(ocultar, ", "))
        if not ok or res == false then
            d.montado = nil
            pcall(Osi.SetOnStage, d.guid, 1)
            Guardar()
        end
        Difundir()
    end
    local function Deshacer()
        if d.montado == personaje then d.montado = nil end
        pcall(Osi.SetOnStage, d.guid, 1)
        Guardar()
        Difundir()
    end
    local okS, sube = pcall(MNTSubirBajar.Subir, personaje, clave, d.guid, CuerpoDe(personaje), function() Subir(true) end, Deshacer)
    if not okS then Aviso("%s: subir con animación ERROR %s", personaje, tostring(sube)) end
    if not (okS and sube) then
        IrYHacer(personaje, d.guid, "montar", function() Subir(false) end)
    end
end

function OPCIONES.equipar(personaje, clave, d, m)
    local pieza = PIEZAS[m.pieza]
    if pieza == nil then return end
    if M[clave].adulta then
        Ventana(personaje, MNTTexto.T("dragon_sin_equipo"))
        return
    end
    d.equipo = d.equipo or {}
    local puesto = d.equipo[m.pieza]
    local pos = 0
    for i, p in ipairs(ORDEN) do if p == m.pieza then pos = i end end
    if puesto then
        for i = #ORDEN, pos + 1, -1 do
            if d.equipo[ORDEN[i]] then
                Ventana(personaje, MNTTexto.T("quitar_primero", MNTTexto.T(PIEZAS[ORDEN[i]].nombre)))
                return
            end
        end
        local ok, err = pcall(Osi.ToInventory, puesto, personaje, 1, 1, 0)
        Aviso("%s quita %s (%s) a %s: %s", personaje, m.pieza, puesto, clave, ok and "ok" or ("ERROR " .. tostring(err)))
        if ok then
            d.equipo[m.pieza] = nil
            if m.pieza == "petate" then GuardarBolsa("quitar el petate") end
        end
    else
        for i = 1, pos - 1 do
            if not d.equipo[ORDEN[i]] then
                Ventana(personaje, MNTTexto.T("poner_primero", MNTTexto.T(PIEZAS[ORDEN[i]].nombre)))
                return
            end
        end
        if d.nivel < pieza.nivel then
            Ventana(personaje, MNTTexto.T("falta_nivel", MNTTexto.T(pieza.nombre), pieza.nivel))
            return
        end
        local objeto = BuscarEnElGrupo(pieza.plantilla)
        if objeto == nil then
            Ventana(personaje, MNTTexto.T("no_llevais", MNTTexto.T(pieza.nombre)))
            return
        end
        local ok, err = pcall(Osi.ToInventory, objeto, d.guid, 1, 0, 0)
        Aviso("%s pone %s (%s) a %s: %s", personaje, m.pieza, objeto, clave, ok and "ok" or ("ERROR " .. tostring(err)))
        if ok then
            d.equipo[m.pieza] = objeto
            if m.pieza == "petate" then CrearBolsa(clave, d) end
        end
    end
    PonerAspecto(clave, d)
    Guardar()
    Difundir()
end

local function PersonajeDe(usuario)
    local ok, p = pcall(Osi.GetCurrentCharacter, (usuario & 0xffff0000) | 0x0001)
    if ok and p then return Id(p) end
    ok, p = pcall(Osi.GetHostCharacter)
    return ok and Id(p) or nil
end

Ext.RegisterNetListener(CANAL_OPCION, function(_, carga, usuario)
    local ok, m = pcall(Ext.Json.Parse, carga)
    if not ok or type(m) ~= "table" then return end
    local personaje = PersonajeDe(usuario)
    local clave, d = PorGuid(m.montura)
    Aviso("opción «%s» de %s sobre %s (%s)", tostring(m.opcion), tostring(personaje), tostring(m.montura),
        d and string.format("%s, nivel %d, %d de experiencia", clave, d.nivel, d.xp) or "no es una montura de cría")
    if personaje == nil or d == nil or OPCIONES[m.opcion] == nil then return end
    local okO, err = pcall(OPCIONES[m.opcion], personaje, clave, d, m)
    if not okO then Aviso("ERROR en %s: %s", m.opcion, tostring(err)) end
end)

-- Crea la montura joven (nivel 1) junto al personaje. Si ya existía, empieza de cero (lo que llevaba, al personaje)
local function Nueva(personaje, clave, motivo)
    local viejo = datos[clave]
    if viejo then
        for pieza, objeto in pairs(viejo.equipo or {}) do
            local ok = pcall(Osi.ToInventory, objeto, personaje, 1, 1, 0)
            Aviso("%s anterior devuelve %s (%s): %s", clave, pieza, objeto, tostring(ok))
        end
        local api = Api()
        if viejo.montado and api then
            guardarAlBajar[viejo.montado] = true
            pcall(api.Desmontar, viejo.montado)
        end
        if viejo.guid then pcall(Osi.RequestDelete, viejo.guid) end
        Aviso("%s anterior (%s) se va", clave, tostring(viejo.guid))
    end
    GuardarOtras(personaje, clave)
    local x, y, z = Osi.GetPosition(personaje)
    local okV, vx, vy, vz = pcall(Osi.FindValidPosition, x + 2, y, z, 3, personaje, 1)
    if okV and type(vx) == "number" then x, y, z = vx - 2, vy, vz end
    local ok, criatura = pcall(Osi.CreateAt, M[clave].suelta, x + 2, y, z, 0, 1, "")
    local guid = ok and Id(criatura) or nil
    if guid == nil then
        Aviso("ERROR al crear %s junto a %s (%s)", clave, personaje, tostring(criatura))
        return nil
    end
    Preparar(guid)
    -- dragones: adultos (nivel máximo)
    local nivel = M[clave].adulta and #UMBRAL or 1
    datos[clave] = { guid = guid, nivel = nivel, xp = UMBRAL[nivel], dueno = personaje, acariciado = false, equipo = {} }
    PonerNivel(guid, datos[clave])
    Guardar()
    Difundir()
    Aviso("%s recibe %s %s (%s): %s en (%.1f, %.1f, %.1f), nivel %d", personaje, clave, nivel > 1 and "adulto" or "joven",
        motivo, guid, x + 2, y, z, nivel)
    return guid
end

-- Viene por su pie (no hace falta teletransportarla): la tienes, está fuera (no guardada), nadie la monta y está a menos
-- de CERCA m. Si no, aparece al lado
local CERCA = 30
local function VienePorSuPie(personaje, clave)
    local d = datos[clave]
    if d == nil or d.guid == nil or d.fuera or d.montado or Osi.Exists(d.guid) ~= 1 then
        return false, nil
    end
    local okD, dist = pcall(Osi.GetDistanceTo, personaje, d.guid)
    return okD and type(dist) == "number" and dist < CERCA, dist
end

-- Llamar: guarda las otras, la saca si estaba guardada y viene (corriendo si está cerca; si no, aparece al lado)
local function Llamar(personaje, clave, motivo)
    local d = datos[clave]
    if d == nil or d.guid == nil then return false end
    if d.montado then
        Aviso("%s llama a %s (%s): ya va montada por %s", personaje, clave, motivo, d.montado)
        return true
    end
    local aPie, dist = VienePorSuPie(personaje, clave)
    GuardarOtras(personaje, clave)
    d.dueno = personaje
    local estabaFuera = d.fuera
    d.fuera = false
    pcall(Osi.SetOnStage, d.guid, 1)
    if aPie then
        pcall(Osi.CharacterMoveTo, d.guid, personaje, "Run", "")
        Aviso("%s llama a %s (%s): viene corriendo (%.1f m)", personaje, clave, motivo, dist)
    else
        local x, y, z = Osi.GetPosition(personaje)
        pcall(Osi.TeleportToPosition, d.guid, x + 2, y, z, "", 0, 0, 0, 0, 1)
        Aviso("%s llama a %s (%s): aparece al lado (estaba %s, a %s m)", personaje, clave, motivo,
            estabaFuera and "guardada" or "fuera", tostring(dist))
    end
    Guardar()
    Difundir()
    return true
end

-- Cuerno: la primera vez llega la montura (joven; los dragones, adultos) y después la llama (D54: los dragones igual).
-- El usuario, 2026-12-13: «el corn hauria de fer l'animació de tocar el corn i que sortís el corn». La del juego
-- (CUST_PlayingHorn_01, todos los cuerpos jugables; el cuerno en la mano es un efecto de la propia animación y suena a
-- 1,9 s): a pie, primero la animación y la montura llega cuando suena (una sola espera, no un sondeo); montado, sin ella.
-- Después de la 221 (el usuario: «Si la montura s'ha de teletransportar cap a tu, aleshores es farà l'animació del corn.
-- Si està a prop i ve cap a tu caminant, es reproduirà només el soroll d'un xiulet i prou. (Perquè no sigui tan pesat
-- anar cridant la montura)»): si viene por su pie, solo el silbido del mozo de cuadras de la casa de postas del juego
-- (WYR_Posthouse_EquerryGroom_Whistle, 0,95 s; banco de cinemática sin precarga: comprobar que suena fuera de la escena)
local ANIM_CUERNO = "CUST_PlayingHorn_01_6a141d35-effe-4c7f-9585-bb153e4c1230"
local ESPERA_CUERNO = 2000
local SILBIDO = "WYR_Posthouse_EquerryGroom_Whistle"
local TocarAhora
function MNTCria.Tocar(personaje, clave)
    local aPie, dist = VienePorSuPie(personaje, clave)
    if aPie then
        local okS, errS = pcall(Osi.PlaySound, personaje, SILBIDO)
        Aviso("%s llama a %s (a %.1f m, viene por su pie): solo el silbido %s (%s), sin animación del cuerno", personaje,
            clave, dist, SILBIDO, okS and "ok" or ("ERROR " .. tostring(errS)))
        return TocarAhora(personaje, clave)
    end
    local api = Api()
    local okP, plaza = pcall(function() return api and api.PlazaDe and api.PlazaDe(personaje) end)
    if okP and plaza ~= nil then
        Aviso("%s toca el cuerno de %s montado: sin animación", personaje, clave)
        return TocarAhora(personaje, clave)
    end
    local ok, err = pcall(Osi.PlayAnimation, personaje, ANIM_CUERNO, "")
    Aviso("%s toca el cuerno de %s: animación %s", personaje, clave, ok and "ok" or ("ERROR " .. tostring(err)))
    if not ok then return TocarAhora(personaje, clave) end
    Ext.Timer.WaitFor(ESPERA_CUERNO, function() TocarAhora(personaje, clave) end)
end

TocarAhora = function(personaje, clave)
    if datos[clave] and datos[clave].guid and Osi.Exists(datos[clave].guid) == 1 then
        Llamar(personaje, clave, "cuerno")
    else
        Nueva(personaje, clave, "cuerno, primera vez")
    end
end

-- Huevos: TemplateAddedTo apunta que lo tiene; tras un descanso largo, listo; usarlo listo: la joven, el cuerno y fuera
local CLAVE_DE_HUEVO = {}
for clave, m in pairs(M) do
    if m.huevo then CLAVE_DE_HUEVO[m.huevo] = clave end
end

Ext.Osiris.RegisterListener("TemplateAddedTo", 4, "after", function(plantilla, objeto, dueno, _)
    local clave = CLAVE_DE_HUEVO[Id(plantilla) or ""]
    if clave == nil then return end
    if huevos[clave] == nil then
        huevos[clave] = { listo = false }
        Guardar()
    end
    Aviso("huevo de %s (%s) en el inventario de %s: %s", clave, tostring(objeto), tostring(dueno),
        huevos[clave].listo and "ya listo" or "nacerá tras un descanso largo")
end)

function MNTCria.AbrirHuevo(personaje, clave)
    local h = huevos[clave]
    if h == nil then
        huevos[clave] = { listo = false }
        Guardar()
        h = huevos[clave]
    end
    if not h.listo then
        Aviso("%s intenta abrir el huevo de %s: aún no (falta un descanso largo)", personaje, clave)
        Ventana(personaje, MNTTexto.T("huevo_no_listo"))
        return
    end
    local huevo = BuscarEn(personaje, function(u) return Id(Osi.GetTemplate(u)) == M[clave].huevo end)
    local guid = Nueva(personaje, clave, "huevo")
    if guid == nil then
        Ventana(personaje, MNTTexto.T("huevo_error"))
        return
    end
    local okC, errC = pcall(Osi.TemplateAddTo, M[clave].cuerno, personaje, 1, 1)
    local okH, errH = false, "no encontrado"
    if huevo then
        local okO, dueno = pcall(Osi.GetInventoryOwner, huevo)
        okH, errH = pcall(Osi.TemplateRemoveFrom, M[clave].huevo, okO and dueno or personaje, 1)
    end
    huevos[clave] = nil
    Guardar()
    pcall(Osi.PlayEffect, guid, CriaDatos.EfectoSube, "Dummy_Root", 1.0)
    Aviso("%s abre el huevo de %s: nace %s; cuerno %s; huevo %s", personaje, clave, guid,
        okC and "dado" or ("ERROR " .. tostring(errC)), okH and "quitado" or ("ERROR " .. tostring(errH)))
end

-- Botones de prueba
function MNTCria.Recibir(personaje, clave)
    local guid = Nueva(personaje, clave, "botón de prueba")
    -- dragones: también el cuerno (en la historia, al final del acto 3), si no lo lleva
    if guid and M[clave].adulta and BuscarEn(personaje, function(u) return Id(Osi.GetTemplate(u)) == M[clave].cuerno end) == nil then
        local ok, err = pcall(Osi.TemplateAddTo, M[clave].cuerno, personaje, 1, 1)
        Aviso("%s recibe el cuerno de %s (botón de prueba): %s", personaje, clave, ok and "ok" or ("ERROR " .. tostring(err)))
    end
end

local function Activa(personaje)
    for clave, d in pairs(datos) do
        if d.dueno == personaje and d.guid and not d.fuera then return clave, d end
    end
    return nil, nil
end

function MNTCria.Silbar(personaje)
    local clave = Activa(personaje)
    if clave == nil then
        for c, d in pairs(datos) do
            if d.dueno == personaje and d.guid then clave = c break end
        end
    end
    if clave == nil then
        Ventana(personaje, MNTTexto.T("sin_montura"))
        return
    end
    Llamar(personaje, clave, "silbar")
end

function MNTCria.MasXP(personaje)
    local clave = Activa(personaje)
    if clave == nil then
        Ventana(personaje, MNTTexto.T("sin_activa"))
        return
    end
    Ganar(clave, 100, "botón de prueba")
end

function MNTCria.Huevos(personaje)
    for clave, m in pairs(M) do
        if m.huevo then
            local ok, err = pcall(Osi.TemplateAddTo, m.huevo, personaje, 1, 1)
            Aviso("prueba: %s recibe el huevo de %s: %s", personaje, clave, ok and "ok" or ("ERROR " .. tostring(err)))
        end
    end
end

-- Botón de prueba «Todas al máximo» (l'usuari, 2026-12-15: «que em doni tots els corns de les montures a nivell màxim i
-- totes equipades»): por montura, la que ya tiene (si no, una nueva), nivel máximo, silla, petate y armadura (piezas
-- nuevas; los dragones no llevan) y su cuerno si no lo lleva. Una sola activa: queda fuera la que lo estaba (si no, la
-- última); las demás, guardadas con su equipo. Montado no se hace (llamar a otras le haría bajar).
local function PiezaNueva(clave, d, pieza)
    local x, y, z = Osi.GetPosition(d.guid)
    local okC, objeto = pcall(Osi.CreateAt, PIEZAS[pieza].plantilla, x, y, z, 0, 0, "")
    objeto = okC and Id(objeto) or nil
    if objeto == nil then
        Aviso("todas al máximo: no se crea %s para %s: %s", pieza, clave, tostring(objeto))
        return
    end
    local ok, err = pcall(Osi.ToInventory, objeto, d.guid, 1, 0, 0)
    Aviso("todas al máximo: %s (%s) a %s: %s", pieza, objeto, clave, ok and "ok" or ("ERROR " .. tostring(err)))
    if not ok then return end
    d.equipo[pieza] = objeto
    if pieza == "petate" then CrearBolsa(clave, d) end
end

function MNTCria.TodasMaximo(personaje)
    local api = Api()
    local okP, plaza = pcall(function() return api and api.PlazaDe and api.PlazaDe(personaje) end)
    if okP and plaza ~= nil then
        Aviso("todas al máximo: %s va montado; no se hace", personaje)
        Ventana(personaje, MNTTexto.T("baja_primero"))
        return
    end
    local activa = Activa(personaje)
    local claves = {}
    for clave in pairs(M) do claves[#claves + 1] = clave end
    table.sort(claves)
    local resumen = {}
    for _, clave in ipairs(claves) do
        local d = datos[clave]
        if d == nil or d.guid == nil or Osi.Exists(d.guid) ~= 1 then
            Nueva(personaje, clave, "botón «todas al máximo»")
            d = datos[clave]
        end
        if d and d.guid then
            d.dueno = personaje
            d.nivel = #UMBRAL
            d.xp = UMBRAL[#UMBRAL]
            PonerNivel(d.guid, d)
            d.equipo = d.equipo or {}
            if not M[clave].adulta then
                for _, pieza in ipairs(ORDEN) do
                    if not d.equipo[pieza] then PiezaNueva(clave, d, pieza) end
                end
            end
            PonerAspecto(clave, d)
            local e = {}
            for _, pieza in ipairs(ORDEN) do if d.equipo[pieza] then e[#e + 1] = pieza end end
            resumen[#resumen + 1] = string.format("%s nivel %d {%s}", clave, d.nivel, table.concat(e, ", "))
        else
            resumen[#resumen + 1] = clave .. " ERROR (no se crea)"
        end
        if BuscarEn(personaje, function(u) return Id(Osi.GetTemplate(u)) == M[clave].cuerno end) == nil then
            local ok, err = pcall(Osi.TemplateAddTo, M[clave].cuerno, personaje, 1, 1)
            Aviso("todas al máximo: %s recibe el cuerno de %s: %s", personaje, clave, ok and "ok" or ("ERROR " .. tostring(err)))
        end
    end
    activa = activa or claves[#claves]
    Llamar(personaje, activa, "botón «todas al máximo»")
    Guardar()
    Difundir()
    Aviso("todas al máximo (%s): %s; activa %s", personaje, table.concat(resumen, "; "), activa)
end

-- Enemigo derrotado por quien la monta (nivel 2 o más)
Ext.Osiris.RegisterListener("KilledBy", 4, "after", function(victima, dueno, atacante, _)
    for clave, d in pairs(datos) do
        if d.montado and (Id(atacante) == d.montado or Id(dueno) == d.montado) and d.nivel >= 2 then
            local okP, aliado = pcall(Osi.IsPartyMember, victima, 1)
            if okP and aliado == 1 then return end
            Ganar(clave, GANA[2].enemigo, "enemigo derrotado (" .. tostring(victima) .. ")")
            return
        end
    end
end)

-- Armadura (puesta, o montura sin cría): 15 PV temporales al entrar en combate montado, hasta salir
Ext.Osiris.RegisterListener("EnteredCombat", 2, "after", function(personaje, _)
    local p = Id(personaje)
    if bolsaFuera and Osi.IsPartyMember(p, 1) == 1 then GuardarBolsa("entrar en combate") end
    local api = Api()
    local plaza = api and api.PlazaDe and api.PlazaDe(p)
    if plaza == nil then return end
    local conArmadura, de = false, "sin cría"
    local cria = false
    for clave, d in pairs(datos) do
        if d.montado == p then
            cria = true
            de = clave
            conArmadura = d.nivel >= 4 and d.equipo and d.equipo.armadura ~= nil
        end
    end
    if not cria then conArmadura = true end
    if conArmadura then
        pcall(Osi.ApplyStatus, p, CriaDatos.EstadoArmadura, -1, 1, p)
        Aviso("%s entra en combate montado en %s (%s) con armadura: 15 PV temporales", p, plaza.montura, de)
    end
end)

Ext.Osiris.RegisterListener("LeftCombat", 2, "after", function(personaje, _)
    if Osi.HasActiveStatus(personaje, CriaDatos.EstadoArmadura) == 1 then
        pcall(Osi.RemoveStatus, personaje, CriaDatos.EstadoArmadura)
        Aviso("%s sale del combate: fuera los PV temporales de la armadura", personaje)
    end
end)

Ext.Osiris.RegisterListener("ShortRested", 1, "after", function(personaje)
    for _, d in pairs(datos) do
        if d.recurso ~= nil and (d.dueno == Id(personaje) or d.montado == Id(personaje)) then
            d.recurso = nil
            Guardar()
            Aviso("descanso corto de %s: la acción de montura guardada se olvida (vuelve llena)", personaje)
        end
    end
end)

Ext.Osiris.RegisterListener("LongRestFinished", 0, "after", function()
    for _, d in pairs(datos) do d.acariciado = false; d.recurso = nil end
    local listos = {}
    for clave, h in pairs(huevos) do
        if not h.listo then
            h.listo = true
            listos[#listos + 1] = clave
        end
    end
    Guardar()
    Aviso("descanso largo: ya se pueden volver a acariciar; huevos listos: %s",
        #listos > 0 and table.concat(listos, ", ") or "ninguno nuevo")
    if #listos > 0 then
        local host = Id(Osi.GetHostCharacter())
        Ext.Timer.WaitFor(2000, function()
            Ventana(host, MNTTexto.T(#listos == 1 and "huevo_listo" or "huevos_listos"))
        end)
    end
end)

-- Clic izquierdo sobre la montura: montar (o la ventana de por qué no)
Ext.Osiris.RegisterListener("DialogStartRequested", 2, "before", function(npc, jugador)
    local clave, d = PorGuid(npc)
    if d == nil then return end
    local personaje = Id(jugador)
    Aviso("clic izquierdo: %s sobre %s (%s, nivel %d)", personaje, d.guid, clave, d.nivel)
    local ok, err = pcall(OPCIONES.montar, personaje, clave, d)
    if not ok then Aviso("clic izquierdo: montar ERROR %s", tostring(err)) end
end)

-- Avisos de Montura.lua: al montar, las habilidades (por nivel o todas); al desmontar, fuera y la montura sale al lado
local function AlMontar(personaje, montura, _)
    local p = Id(personaje)
    local clave, d = nil, nil
    for c, x in pairs(datos) do
        if x.montado == p then clave, d = c, x end
    end
    if d and clave ~= montura then
        -- monta otra cosa (botón, API): la cría deja de ir montada y se queda guardada
        d.montado = nil
        d.fuera = true
        d = nil
    end
    if d == nil then
        GuardarOtras(p, montura)
        Guardar()
        Difundir()
    end
    if M[montura] then PonerHabilidades(p, montura, d) end
end

local function AlDesmontar(personaje, montura, _)
    local p = Id(personaje)
    QuitarHabilidades(p)
    local guardar = guardarAlBajar[p]
    guardarAlBajar[p] = nil
    for clave, d in pairs(datos) do
        if d.montado == p then
            d.montado = nil
            local r = EntradaRecurso(p)
            if r then
                d.recurso = r.Amount
                Aviso("acción de montura de %s al desmontar: %s de %s (se guarda)", p, tostring(r.Amount), tostring(r.MaxAmount))
            end
            if guardar then
                d.fuera = true
                Aviso("%s desmonta de %s: %s se queda guardada", p, tostring(montura), d.guid)
            else
                -- con animación de bajar: donde estaba la montada y mirando igual (SubirBajar.lua)
                local destino = MNTSubirBajar.Destino(p)
                if destino then
                    pcall(Osi.SetOnStage, d.guid, 1)
                    MNTSubirBajar.Colocar(d.guid, destino)
                else
                    local x, y, z = Osi.GetPosition(p)
                    pcall(Osi.TeleportToPosition, d.guid, x + 1.5, y, z, "", 0, 0, 0, 0, 1)
                    pcall(Osi.SetOnStage, d.guid, 1)
                end
                d.fuera = false
                Aviso("%s desmonta de %s: %s vuelve a salir %s", p, tostring(montura), d.guid,
                    destino and "donde estaba la montada" or "a su lado")
            end
            Guardar()
            Difundir()
        end
    end
end

-- Registro de las habilidades de montura: quién, cuál y cuánta Acción de montura le queda
local HECHIZOS = {}
for clave, m in pairs(M) do
    for _, h in ipairs(m.habilidades) do
        for _, x in ipairs(h.hechizos) do HECHIZOS[x] = clave end
    end
end
Ext.Osiris.RegisterListener("CastedSpell", 5, "after", function(lanzador, hechizo, tipo, _, _)
    if HECHIZOS[hechizo] then
        Aviso("habilidad: %s lanza %s (%s, de %s); acción de montura %s", tostring(lanzador), hechizo, tostring(tipo),
            HECHIZOS[hechizo], RecursoTexto(lanzador))
    end
end)

-- Contenedor de prueba «Monturas: cría (pruebas)» para todo el grupo. Los retirados (el usuario, 2026-12-13: «Llamar
-- montura» y «Monturas: historia») se quitan de las partidas guardadas
local function DarContenedores(guid)
    if Osi.IsSummon(guid) == 1 then return end
    for _, c in ipairs(CriaDatos.Retirados or {}) do
        if Osi.HasSpell(guid, c) == 1 then
            local ok = pcall(Osi.RemoveSpell, guid, c, 0)
            Aviso("contenedor retirado quitado a %s: %s (%s)", guid, c, ok and "ok" or "ERROR")
        end
    end
    local dados = {}
    for _, c in ipairs(CriaDatos.Contenedores) do
        if Osi.HasSpell(guid, c) ~= 1 then
            Osi.AddSpell(guid, c, 0, 1)
            dados[#dados + 1] = c
        end
    end
    if #dados == 0 then return end
    Aviso("contenedores dados a %s: %s", guid, table.concat(dados, ", "))
    Ext.Timer.WaitFor(3500, function() MNTBarra.Poner(guid, dados) end)
end

Ext.Osiris.RegisterListener("CharacterJoinedParty", 1, "after", function(personaje)
    pcall(DarContenedores, personaje)
end)

-- Botones (estados de petición): cría, historia, cuerno y huevo
local ACCIONES = {}
for clave, m in pairs(M) do
    ACCIONES[m.tocar] = function(p) MNTCria.Tocar(p, clave) end
    if m.abrir then ACCIONES[m.abrir] = function(p) MNTCria.AbrirHuevo(p, clave) end end
end
local NOMBRE_BOTON = {}
local function Acciones()
    for _, b in ipairs(CriaDatos.Botones) do
        NOMBRE_BOTON[b.estado] = b.nombre
        ACCIONES[b.estado] = function(p)
            local f = MNTCria[b.accion] or (MNTHistoria and MNTHistoria[b.accion])
            if f == nil then
                Aviso("botón %s: acción %s desconocida", b.estado, b.accion)
                return
            end
            f(p, b.arg ~= "" and b.arg or nil)
        end
    end
end
Acciones()

Ext.Osiris.RegisterListener("StatusApplied", 4, "after", function(objeto, estado, _, _)
    local accion = ACCIONES[estado]
    if accion == nil then return end
    pcall(Osi.RemoveStatus, objeto, estado)
    Aviso("botón %s (%s) por %s", estado, tostring(NOMBRE_BOTON[estado] or "objeto"), objeto)
    local ok, err = pcall(accion, Id(objeto))
    if not ok then Aviso("ERROR en %s: %s", estado, tostring(err)) end
end)

local suscrito = false
Ext.Osiris.RegisterListener("LevelGameplayStarted", 2, "after", function(_, _)
    if not suscrito then
        local api = Api()
        suscrito = api ~= nil and api.Suscribir("Montado", AlMontar) == true and api.Suscribir("Desmontado", AlDesmontar) == true
        Aviso("avisos Montado y Desmontado: %s", suscrito and "suscritos" or "NO")
    end
    local v = Ext.Vars.GetModVariables(ModuleUUID).MNTCria
    datos = type(v) == "table" and type(v.monturas) == "table" and v.monturas or {}
    huevos = type(v) == "table" and type(v.huevos) == "table" and v.huevos or {}
    yendo = {}
    for _, j in ipairs(Grupo()) do pcall(DarContenedores, j) end
    Ext.Timer.WaitFor(1500, function()
        local api = Api()
        for clave, d in pairs(datos) do
            local okE, existe = pcall(Osi.Exists, d.guid or "")
            if M[clave] == nil or not okE or existe ~= 1 then
                datos[clave] = nil
                Aviso("al cargar: %s (%s) ya no está", clave, tostring(d.guid))
            else
                d.equipo = d.equipo or {}
                local plaza = d.montado and api and api.PlazaDe and api.PlazaDe(d.montado)
                if d.montado and not plaza then
                    QuitarHabilidades(d.montado)
                    d.montado = nil
                    d.fuera = false
                    pcall(Osi.SetOnStage, d.guid, 1)
                elseif d.montado then
                    pcall(Osi.SetOnStage, d.guid, 0)
                    PonerHabilidades(d.montado, clave, d)
                elseif d.fuera then
                    pcall(Osi.SetOnStage, d.guid, 0)
                end
                Preparar(d.guid)
                if ExisteBolsa(d) and Id(select(2, pcall(Osi.GetInventoryOwner, d.bolsa))) ~= d.guid then
                    bolsaFuera = { bolsa = d.bolsa, montura = d.guid, t0 = 0 }
                    GuardarBolsa("cargar la partida")
                end
                PonerNivel(d.guid, d)
                PonerAspecto(clave, d)
                Aviso("al cargar: %s (%s) nivel %d, %d de experiencia%s%s", clave, d.guid, d.nivel, d.xp,
                    d.montado and (", montada por " .. d.montado) or "", d.fuera and ", guardada" or "")
            end
        end
        -- montados sin cría (botón, API, dragón): sus habilidades
        for _, j in ipairs(Grupo()) do
            local plaza = api and api.PlazaDe and api.PlazaDe(j)
            local deCria = false
            for _, d in pairs(datos) do if d.montado == j then deCria = true end end
            if plaza and not deCria and M[plaza.montura] then PonerHabilidades(j, plaza.montura, nil) end
        end
        local h = {}
        for clave, x in pairs(huevos) do h[#h + 1] = clave .. (x.listo and " (listo)" or "") end
        if #h > 0 then Aviso("al cargar: huevos %s", table.concat(h, ", ")) end
        Guardar()
        Difundir()
    end)
end)

-- API para el mod opcional «Mounts of Faerûn - Cheats» (MonturasTrucos, MNTT_; el usuario, 2026-12-15: «separa el botón
-- en un mod opcional»): todas las monturas al máximo y poner sus contenedores en la barra
Mods.MNT_MonturasDeFaerun.TodasMaximo = function(personaje) return MNTCria.TodasMaximo(personaje) end
Mods.MNT_MonturasDeFaerun.PonerEnBarra = function(personaje, hechizos) return MNTBarra.Poner(personaje, hechizos) end
