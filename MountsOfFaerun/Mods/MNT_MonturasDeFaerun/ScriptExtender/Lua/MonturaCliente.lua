-- Monturas de Faerûn, cliente. El servidor (Montura.lua: botón «Montar» y al cargar partida) pide aquí que el visual de
-- personaje de una plaza de montura lleve el aspecto del personaje. Primero se reconoce el cuerpo del personaje por el
-- esqueleto de su visual (plantilla → visual de personaje → visual base → SkeletonResource; MonturasDatos.Genets) y se
-- toma el visual de la plaza que el servidor ha reservado para ese cuerpo; después se le copia cada pieza de creación de
-- personaje (cabeza, pelo, barba...) a su ranura, los colores de piel, pelo y ojos, los detalles (tatuajes, maquillaje,
-- mechas, canas) y las pecas y la edad; o, en los compañeros de origen, el aspecto del visual de su plantilla. Se
-- escribe solo el recurso del visual de la montura (como Baldur's Emporium con sus maniquíes, Client/Dummying.lua),
-- nunca el aspecto del personaje; la respuesta dice el cuerpo y la plaza, y el servidor pone el estado.

local CANAL = "MNT_Aspecto"            -- servidor → cliente: { personaje, plantilla, montura, plazas = { [cuerpo] = n } }
local CANAL_RESP = "MNT_AspectoResp"   -- cliente → servidor: { personaje, genet, plaza, texto }
local CAMPOS = { "ScalarParameters", "Vector3Parameters", "VectorParameters" }
local COLORES = { SkinColor = "CharacterCreationSkinColor", HairColor = "CharacterCreationHairColor",
    EyeColor = "CharacterCreationEyeColor" }
local originales = {}   -- [visual] = { Slots, Overrides }: el recurso tal como venía del banco
-- Opciones «sin pelo», «sin barba», «sin cuernos»...: no tienen visual; quitan la pieza por defecto de esa ranura
-- (UUID de CharacterCreationAppearanceVisual del juego, la misma lista que Baldur's Emporium, Shared/Constantine.lua)
local RANURAS_VACIAS = {
    ["06d99409-955b-474b-91ed-6fb8a69e3d3d"] = "Beard", ["8e460930-875f-4aac-b3f7-2506a677ff67"] = "Hair",
    ["927daf95-a6f4-4f72-9d59-f0bacdb4e1a1"] = "Horns", ["86cda8e4-5936-42bf-b9b8-7032e6a29ab4"] = "Horns",
    ["c84a4002-ec61-4f31-b9a3-e189ff819ebe"] = "Horns", ["6e3e9975-8219-46ba-b06a-b3f09858728f"] = "Horns",
    ["9599b33b-19d4-41b8-9935-a4635f53ea93"] = "Horns", ["8b05614b-b7bb-47c5-95cc-5c700fea443d"] = "Tail",
    ["1a9ccac6-1124-4fe0-a0be-71ae08957124"] = "Tail", ["649de804-dec5-4d18-8fdf-1e267501de75"] = "DragonbornJaw",
    ["c1560d58-ea91-4494-8229-e47414f98f33"] = "DragonbornJaw", ["e17110b7-9814-4af6-88e6-d57f85e59b8d"] = "DragonbornJaw",
    ["5bc32b4c-c0c8-4984-92fc-2da13891a3f0"] = "DragonbornJaw", ["6de34e19-e8c6-4c40-a564-325e6b2d6255"] = "DragonbornJaw",
    ["7c3cd61e-8222-41a3-b6f7-1783c71f6bcb"] = "DragonbornJaw", ["31a820d3-e84d-4abc-9980-c18037603dc4"] = "DragonbornJaw",
    ["8c8d326f-6ddf-4893-a9ce-097019c9d14d"] = "DragonbornJaw", ["19c974ca-bebb-413c-a2f0-774ad896a91d"] = "DragonbornChin",
    ["f3aa2552-6315-4c32-a5d5-c3e3ec10ceca"] = "DragonbornChin", ["0377d7e8-1601-4db3-9ce1-0aca47d71889"] = "DragonbornChin",
    ["1da225b4-234b-49af-a0e8-1c81258003bd"] = "DragonbornChin", ["3ebfbbcb-4ab2-4794-8ff5-9cad101ce2a6"] = "DragonbornChin",
    ["366777cf-8e7d-4f26-894a-63325721bb52"] = "DragonbornChin", ["60ae06cd-e6e8-416b-9688-f704b6ae02ca"] = "DragonbornChin",
    ["f7557970-80d3-4d10-9868-9fc5b1c190d6"] = "DragonbornChin",
}
-- Detalles de creación de personaje (cca.Elements): parámetros de material de cada tipo (MaterialTypeName del
-- CharacterCreationAppearanceMaterial). colour: colores; intensity: intensidad; metallic {nombre, escala}; glossy
-- {nombre, base, factor} (rugosidad = base - factor * brillo). Nombres del juego, como Baldur's Emporium.
local DETALLES = {
    Tattoo = { colour = { "TattooColor", "TattooColorG", "TattooColorB", "TattooColorA" }, intensity = { "TattooIntensity" } },
    Makeup = { colour = { "MakeupColor", "EyeMakeup", "Eye_Makeup" }, intensity = { "MakeupIntensity" },
        metallic = { "EyesMakeupMetalness", 1 }, glossy = { "MakeupRoughness", 0.8, 0.5 } },
    LipsMakeup = { colour = { "Lips_Makeup_Color", "LipsMakeupColor" }, intensity = { "LipsMakeupIntensity" },
        metallic = { "LipsMakeupMetalness", 0.75 }, glossy = { "LipsMakeupRoughness", 1, 0.7 } },
    HairHighlight = { colour = { "Highlight_Color" }, intensity = { "Highlight_Intensity" } },
    HairGraying = { colour = { "Hair_Graying_Color", "Beard_Graying_Color" }, intensity = { "Graying_Intensity", "Beard_Graying_Intensity" } },
    HornColor = { colour = { "NonSkinColor" } },
    HornTipColor = { colour = { "NonSkinTipColor" } },
}

local function CopiarRanuras(ranuras)
    local copia = {}
    for _, r in ipairs(ranuras) do
        copia[#copia + 1] = { Slot = r.Slot, Bone = r.Bone, VisualResource = r.VisualResource }
    end
    return copia
end

local function CopiarFilas(filas)
    local copia = {}
    for _, f in ipairs(filas) do
        copia[#copia + 1] = { Parameter = f.Parameter, Value = f.Value, Enabled = f.Enabled, Color = f.Color, Custom = f.Custom }
    end
    return copia
end

local function Original(id, conjunto)
    if originales[id] == nil then
        local o = { Slots = CopiarRanuras(conjunto.Slots), Overrides = {} }
        for _, c in ipairs(CAMPOS) do
            o.Overrides[c] = CopiarFilas(conjunto.MaterialOverrides[c])
        end
        originales[id] = o
    end
    return originales[id]
end

-- Pone la pieza en la primera ranura con ese nombre aún no escrita (la por defecto del visual) o en una nueva
local function PonerRanura(ranuras, escritas, nombre, visual, hueso)
    for _, r in ipairs(ranuras) do
        if r.Slot == nombre and not escritas[r] then
            r.VisualResource = visual
            if hueso ~= nil and hueso ~= "" then r.Bone = hueso end
            escritas[r] = true
            return
        end
    end
    local r = { Slot = nombre, Bone = hueso or "", VisualResource = visual }
    ranuras[#ranuras + 1] = r
    escritas[r] = true
end

-- Cabellos con esqueleto propio (los de Shadowheart): en la plaza va la copia de esta montura (herramientas/cabells.py,
-- MonturasDatos.Cabells), con la cadena de huesos del esqueleto combinado; con el del juego el pelo flotaba (188, 189)
local function Cabello(visual, montura)
    local c = MonturasDatos.Cabells and MonturasDatos.Cabells[visual]
    return c and c[montura] or visual
end

local function PonerFila(filas, campo, nombre, valor)
    for i, f in ipairs(filas) do
        if f.Parameter == nombre then
            filas[i] = { Parameter = nombre, Value = valor, Enabled = true, Color = campo == "Vector3Parameters", Custom = true }
            return
        end
    end
    filas[#filas + 1] = { Parameter = nombre, Value = valor, Enabled = true, Color = campo == "Vector3Parameters", Custom = true }
end

-- Colores propios de la montura: los materiales de las monturas (rothe, lobo, pantera, oso lechuza, huargo, alosaurio,
-- grifo) leen Color_01..03, los mismos que la ropa interior del visual de personaje (el del jinete). Encendidos en el
-- visual de la plaza (los de los compañeros, y los de elfos, semielfas y medianos por la plantilla de la raza) pintaban la
-- montura con sus colores: siempre apagados, para que cada montura salga con el suyo (investigación 2026-12-06)
local PROPIOS_MONTURA = { Color_01 = true, Color_02 = true, Color_03 = true }

-- Sangre y suciedad del juego (splatter: Blood/Dirt del personaje tras los combates; se lava con el descanso largo). Los
-- shaders CHAR_BASE de la silla, arnés, márfega, correas, armaduras y cuerpo de la montura las pintan como
-- máscara = [Blood >= umbral] x ruido^Armor_Blood_Sharpness (0,5 en sus materiales): sin textura virtual que reparta el
-- umbral, la sangre cubre la pieza casi entera. El usuario (2026-12-11, opción C): manchas suaves y repartidas, como en
-- las armaduras del juego: exponente más alto (el ruido, entre 0 y 1, queda en manchas). El mod de pruebas puede cambiar
-- los valores (Mods.MNT_MonturasDeFaerun.MonturaManchas) para escoger a ojo; no afecta a piel, pelo ni pelaje (sus
-- shaders no tienen estos parámetros).
MonturaManchas = { Armor_Blood_Sharpness = 4, Armor_Dirt_Sharpness = 4 }

local function ApagarPropios(filas)
    local n = 0
    for i, f in ipairs(filas.Vector3Parameters or {}) do
        if PROPIOS_MONTURA[f.Parameter] and f.Enabled then
            filas.Vector3Parameters[i] = { Parameter = f.Parameter, Value = f.Value, Enabled = false, Color = f.Color, Custom = f.Custom }
            n = n + 1
        end
    end
    local manchas = {}
    for nombre, valor in pairs(MonturaManchas or {}) do
        if type(valor) == "number" then
            filas.ScalarParameters = filas.ScalarParameters or {}
            PonerFila(filas.ScalarParameters, "ScalarParameters", nombre, valor)
            manchas[#manchas + 1] = nombre .. "=" .. tostring(valor)
        end
    end
    table.sort(manchas)
    Ext.Utils.Print("[Monturas] Manchas de sangre y suciedad en la montura: " .. (#manchas > 0 and table.concat(manchas, ", ") or "las del juego"))
    return n
end

local function SinRanura(ranuras, nombre)
    local quedan = {}
    for _, r in ipairs(ranuras) do
        if r.Slot ~= nombre then quedan[#quedan + 1] = r end
    end
    return quedan
end

-- Prueba 200: quita las ranuras de las piezas que el servidor pide no ver (datos.ocultar: trozos del nombre del visual
-- de la pieza, "_Marfega", "_Armadura_"). El nombre se busca en el recurso de la pieza (plantilla, archivo y objetos).
local function TextoVisual(id)
    local ok, v = pcall(Ext.Resource.Get, id, "Visual")
    if not ok or v == nil then return "" end
    local t = {}
    for _, campo in ipairs({ "Template", "SourceFile", "Name" }) do
        local okC, x = pcall(function() return v[campo] end)
        if okC and x ~= nil then t[#t + 1] = tostring(x) end
    end
    pcall(function() for _, o in ipairs(v.Objects) do t[#t + 1] = tostring(o.ObjectID) end end)
    return table.concat(t, " ")
end

local function SinPiezas(ranuras, ocultar, piezas)
    if type(ocultar) ~= "table" or #ocultar == 0 then return ranuras end
    local quedan, cuenta = {}, {}
    for _, r in ipairs(ranuras) do
        local texto, fuera = TextoVisual(r.VisualResource), nil
        for _, f in ipairs(ocultar) do
            if texto:find(f, 1, true) then fuera = f break end
        end
        if fuera then cuenta[fuera] = (cuenta[fuera] or 0) + 1 else quedan[#quedan + 1] = r end
    end
    for _, f in ipairs(ocultar) do
        piezas[#piezas + 1] = string.format("sin %s (%d ranuras)", f, cuenta[f] or 0)
    end
    return quedan
end

-- Parámetros activos de un preset de material (Ext.Resource "MaterialPreset"); devuelve el preset o nil
local function FilasPreset(filas, idPreset)
    local okP, preset = pcall(Ext.Resource.Get, idPreset, "MaterialPreset")
    if not okP or preset == nil then return nil, 0 end
    local n = 0
    for _, c in ipairs(CAMPOS) do
        for _, p in pairs(preset.Presets[c]) do
            if p.Enabled then
                PonerFila(filas[c], c, p.Parameter, p.Value)
                n = n + 1
            end
        end
    end
    return preset, n
end

-- sRGB → lineal (los colores de ColorDefinition están en sRGB; el canal 4 no se toca)
local function Lineal(color)
    local out = {}
    for i, c in ipairs(color) do
        out[i] = i == 4 and c or c ^ 2.2
    end
    return out
end

-- Un detalle de creación de personaje (tatuaje, maquillaje, mechas, canas, cuernos): su preset y sus colores
local function PonerDetalle(filas, el)
    local material = Ext.StaticData.Get(el.Material, "CharacterCreationAppearanceMaterial")
    if material == nil then return 0 end
    local preset, n = FilasPreset(filas, material.MaterialPresetUUID)
    local p = DETALLES[material.MaterialTypeName]
    if p == nil then return n end
    if preset == nil and material.MaterialTypeName == "Makeup" then
        for _, nombre in ipairs(p.intensity) do PonerFila(filas.ScalarParameters, "ScalarParameters", nombre, 0) end
        return n
    end
    local def = Ext.StaticData.Get(el.Color, "ColorDefinition")
    local rgb = def and { table.unpack(Lineal(def.Color), 1, 3) }
    if material.MaterialTypeName == "Tattoo" then
        -- cuatro canales: cada uno se enciende solo si el preset del tatuaje lo usa
        local canales = { 0, 0, 0, 0 }
        for _, v in pairs(preset and preset.Presets.VectorParameters or {}) do
            if v.Parameter == "TattooIntensity" then canales = v.Value end
        end
        local intensidad = {}
        for i, v in ipairs(canales) do
            intensidad[i] = v ~= 0 and el.ColorIntensity or 0
            if v ~= 0 and rgb then PonerFila(filas.Vector3Parameters, "Vector3Parameters", p.colour[i], rgb) end
        end
        PonerFila(filas.VectorParameters, "VectorParameters", p.intensity[1], intensidad)
        return n + 1
    end
    if rgb then
        for _, nombre in ipairs(p.colour) do PonerFila(filas.Vector3Parameters, "Vector3Parameters", nombre, rgb) end
    end
    for _, nombre in ipairs(p.intensity or {}) do PonerFila(filas.ScalarParameters, "ScalarParameters", nombre, el.ColorIntensity) end
    if p.metallic then PonerFila(filas.ScalarParameters, "ScalarParameters", p.metallic[1], el.MetallicTint * p.metallic[2]) end
    if p.glossy then PonerFila(filas.ScalarParameters, "ScalarParameters", p.glossy[1], p.glossy[2] - p.glossy[3] * el.GlossyTint) end
    return n + 1
end

-- Compañeros de origen (Shadowheart, Astarion, Wyll...): sin aspecto de creación de personaje, su cara y su pelo son las
-- ranuras de su visual de personaje (el de su plantilla original) y su piel, pelo y ojos, los presets y parámetros de
-- material de ese visual. Se copian al visual de la muntura (salvo el cuerpo, que es el de la muntura).
local function CopiarDePlantilla(datos, conjunto, o)
    local plantilla = nil
    for _, f in ipairs({ Ext.Template.GetRootTemplate, Ext.Template.GetTemplate }) do
        local okT, p = pcall(f, datos.plantilla)
        if okT and p ~= nil then plantilla = p break end
    end
    if plantilla == nil then return "sin aspecto de creación de personaje y sin plantilla " .. tostring(datos.plantilla) end
    local idVisual = plantilla.CharacterVisualResourceID
    local okR, origen = pcall(Ext.Resource.Get, idVisual, "CharacterVisual")
    if not okR or origen == nil then return "sin aspecto de creación de personaje y sin visual de plantilla " .. tostring(idVisual) end
    local fuente = origen.VisualSet
    local ranuras, escritas, piezas = CopiarRanuras(o.Slots), {}, {}
    for _, r in ipairs(fuente.Slots) do
        if r.Slot ~= "Body" and r.Slot ~= "" and r.VisualResource ~= "" then
            local v = Cabello(r.VisualResource, datos.montura)
            PonerRanura(ranuras, escritas, r.Slot, v, r.Bone)
            piezas[#piezas + 1] = tostring(r.Slot) .. (v ~= r.VisualResource and " (copia de la montura)" or "")
        end
    end
    ranuras = SinPiezas(ranuras, datos.ocultar, piezas)
    conjunto.Slots = ranuras
    local filas, n = {}, 0
    for _, c in ipairs(CAMPOS) do
        filas[c] = CopiarFilas(o.Overrides[c])
    end
    for _, preset in pairs(fuente.MaterialOverrides.MaterialPresets or {}) do
        local _, k = FilasPreset(filas, preset.MaterialPresetResource)
        n = n + k
    end
    for _, c in ipairs(CAMPOS) do
        for _, f in ipairs(fuente.MaterialOverrides[c]) do
            -- solo los encendidos (PonerFila los escribe encendidos)
            if f.Enabled then
                PonerFila(filas[c], c, f.Parameter, f.Value)
                n = n + 1
            end
        end
    end
    local apagados = ApagarPropios(filas)
    for _, c in ipairs(CAMPOS) do
        conjunto.MaterialOverrides[c] = filas[c]
    end
    return string.format("de la plantilla %s (visual %s): ranuras {%s}, %d en el visual, %d parámetros de material, %d colores de montura apagados",
        tostring(plantilla.Name), tostring(idVisual), table.concat(piezas, ", "), #ranuras, n, apagados)
end

local function Copiar(datos)
    local entidad = Ext.Entity.Get(datos.personaje)
    local cca = entidad and entidad.CharacterCreationAppearance
    local recurso = Ext.Resource.Get(datos.visual, "CharacterVisual")
    if recurso == nil then return "no se encuentra el visual de la muntura " .. tostring(datos.visual) end
    local conjunto = recurso.VisualSet
    local o = Original(datos.visual, conjunto)
    -- Sin aspecto de creación de personaje (como Baldur's Emporium: AdditionalChoices vacío): el de su plantilla
    if cca == nil or cca.AdditionalChoices == nil or #cca.AdditionalChoices == 0 then
        return CopiarDePlantilla(datos, conjunto, o)
    end
    -- Ranuras: las por defecto del visual y, encima, las piezas del personaje
    local ranuras, escritas, piezas = CopiarRanuras(o.Slots), {}, {}
    for _, id in pairs(cca.Visuals) do
        local compartida = Ext.StaticData.Get(id, "CharacterCreationSharedVisual")
        local entrada = compartida or Ext.StaticData.Get(id, "CharacterCreationAppearanceVisual")
        if RANURAS_VACIAS[id] ~= nil then
            ranuras = SinRanura(ranuras, RANURAS_VACIAS[id])
            piezas[#piezas + 1] = "sin " .. RANURAS_VACIAS[id]
        elseif entrada ~= nil then
            local v = Cabello(entrada.VisualResource, datos.montura)
            PonerRanura(ranuras, escritas, entrada.SlotName, v, compartida and compartida.BoneName or "")
            piezas[#piezas + 1] = tostring(entrada.SlotName) .. (v ~= entrada.VisualResource and " (copia de la montura)" or "")
        else
            piezas[#piezas + 1] = "? " .. tostring(id)
        end
    end
    ranuras = SinPiezas(ranuras, datos.ocultar, piezas)
    conjunto.Slots = ranuras
    -- Colores de piel, pelo y ojos: los parámetros activos de su preset de material
    local filas, colores = {}, 0
    for _, c in ipairs(CAMPOS) do
        filas[c] = CopiarFilas(o.Overrides[c])
    end
    for campo, tipo in pairs(COLORES) do
        local okE, entrada = pcall(Ext.StaticData.Get, cca[campo], tipo)
        if okE and entrada ~= nil then
            local _, n = FilasPreset(filas, entrada.MaterialPresetUUID)
            colores = colores + n
        end
    end
    -- Detalles (tatuajes, maquillaje...) y opciones adicionales (vitíligo, pecas, edad), como Baldur's Emporium
    local detalles, errores = 0, 0
    for _, el in pairs(cca.Elements) do
        local okD, n = pcall(PonerDetalle, filas, el)
        if okD then detalles = detalles + (n > 0 and 1 or 0) else errores = errores + 1 end
    end
    local extra = cca.AdditionalChoices
    if extra ~= nil and #extra >= 4 then
        PonerFila(filas.ScalarParameters, "ScalarParameters", "Vitiligo", extra[1])
        PonerFila(filas.ScalarParameters, "ScalarParameters", "VitiligoWeight", extra[1] > 0 and 1 or 0)
        PonerFila(filas.ScalarParameters, "ScalarParameters", "Freckles", extra[2])
        PonerFila(filas.ScalarParameters, "ScalarParameters", "Age_Weight", 0.5 * extra[3])
        PonerFila(filas.ScalarParameters, "ScalarParameters", "FrecklesWeight", 0.1 + 0.3 * extra[4])
    end
    local apagados = ApagarPropios(filas)
    for _, c in ipairs(CAMPOS) do
        conjunto.MaterialOverrides[c] = filas[c]
    end
    return string.format("piezas {%s}, %d ranuras en el visual, %d parámetros de color, %d detalles de %d%s, opciones %s, %d colores de montura apagados",
        table.concat(piezas, ", "), #ranuras, colores, detalles, #cca.Elements, errores > 0 and (" (" .. errores .. " con error)") or "",
        extra ~= nil and #extra >= 4 and table.concat({ extra[1], extra[2], extra[3], extra[4] }, "/") or "ninguna", apagados)
end

-- Plantilla del juego (raíz o de nivel)
local function Plantilla(id)
    for _, f in ipairs({ Ext.Template.GetRootTemplate, Ext.Template.GetTemplate }) do
        local ok, p = pcall(f, id)
        if ok and p ~= nil then return p end
    end
    return nil
end

-- Cuerpo de jinete del personaje (clave de MonturasDatos.Genets) por el esqueleto del visual base de su plantilla
-- original (si la plantilla no tiene visual propio, el de sus padres) y la forma del cuerpo (forma 1: fuerte; las razas
-- sin esqueleto fuerte propio usan el normal con forma 1). Alias: esqueleto normal cuyo cuerpo fuerte es esta variante
local function GenetDe(idPlantilla, forma)
    local p, idVisual, pasos = Plantilla(idPlantilla), nil, 0
    while p ~= nil and pasos < 10 do
        idVisual = p.CharacterVisualResourceID
        if idVisual ~= nil and idVisual ~= "" then break end
        p, pasos = Plantilla(p.ParentTemplateId), pasos + 1
    end
    if idVisual == nil or idVisual == "" then return nil, "sin visual de personaje en la plantilla " .. tostring(idPlantilla) end
    local cv = Ext.Resource.Get(idVisual, "CharacterVisual")
    local vb = cv and Ext.Resource.Get(cv.BaseVisual, "Visual")
    local esqueleto = vb and vb.SkeletonResource
    local fuerte, normal, alias = nil, nil, nil
    for clave, g in pairs(MonturasDatos.Genets) do
        if g.Esqueleto == esqueleto and g.Forma == 1 then fuerte = clave
        elseif g.Esqueleto == esqueleto then normal = clave
        elseif g.Alias == esqueleto then alias = clave end
    end
    if forma == 1 and (fuerte or alias) then return fuerte or alias end
    if normal then return normal end
    return nil, "cuerpo sin perfil de jinete (esqueleto " .. tostring(esqueleto) .. ", forma " .. tostring(forma) .. ")"
end

-- Diagnóstico de pisadas (pruebas 99-100: las pisadas de la montura no suenan). Al transformarse un personaje (se crea su
-- ShapeshiftState en el cliente) se anota qué plantilla usa el cliente y con qué pies (FootStepInfos: hueso y sonido
-- por FootID), la original y el tipo de pisada; y durante 20 s, cuántas marcas de paso le llegan de sus animaciones.
-- Solo lee. Sin sondeos: eventos de creación de componentes y un temporizador de una vez para cerrar el recuento.
local function Pies(p)
    if p == nil then return "sin plantilla" end
    local pies = {}
    local okF, lista = pcall(function() return p.FootStepInfos end)
    for i, f in ipairs(okF and lista or {}) do
        pies[#pies + 1] = string.format("%d=%s/%s", i - 1, tostring(f.FootBoneName), tostring(f.FootSoundEventName))
    end
    return string.format("%s (%s): %d pies {%s}", tostring(p.Name), tostring(p.Id), #pies, table.concat(pies, ", "))
end

-- un recuento por personaje (prueba 142: con uno solo, el del buey del Bosquet tapaba el del dragón)
local escuchaPasos = {}
local function ContarPasos(entidad, nombre)
    if escuchaPasos[nombre] ~= nil then return end
    local pasos, otros = {}, 0
    escuchaPasos[nombre] = Ext.Entity.OnCreate("AnimationTextKeyEvents", function(_, _, c)
        for e, lista in pairs(c.Events or {}) do
            if e == entidad then
                for _, ev in ipairs(lista) do
                    local clave = tostring(ev.TextKey)
                    if clave:lower():find("foot") then pasos[clave] = (pasos[clave] or 0) + 1 else otros = otros + 1 end
                end
            end
        end
    end)
    Ext.Timer.WaitFor(20000, function()
        pcall(Ext.Entity.Unsubscribe, escuchaPasos[nombre])
        escuchaPasos[nombre] = nil
        local t = {}
        for k, n in pairs(pasos) do t[#t + 1] = k .. " " .. n end
        Ext.Utils.Print(string.format("[Monturas] Pisadas %s: marcas de paso en 20 s {%s}, otras marcas %d", nombre,
            table.concat(t, ", "), otros))
    end)
end

Ext.Entity.OnCreate("ShapeshiftState", function(entidad)
    Ext.Timer.WaitFor(1000, function()
        local ok, err = pcall(function()
            local cc = entidad.ClientCharacter
            if cc == nil then return end
            local plantilla = cc.Template
            -- todas las transformaciones (son pocas): la plantilla del cliente lleva el nombre de la del jugador, no
            -- el de la plaza (prueba 99: con el filtro por «MNT_» no salía nada)
            local nombre = tostring(entidad.Uuid and entidad.Uuid.EntityUuid)
            local okS, tipo = pcall(function() return entidad.Data.StepsType end)
            Ext.Utils.Print(string.format("[Monturas] Pisadas %s: cliente con %s; original %s; StepsType %s", nombre,
                Pies(plantilla), Pies(cc.OriginalTemplate), okS and tostring(tipo) or "?"))
            ContarPasos(entidad, nombre)
        end)
        if not ok then Ext.Utils.Print("[Monturas] Pisadas: ERROR " .. tostring(err)) end
    end)
end)

-- prueba 156: un personaje baja de la montura al empezar un diálogo (Montura.lua, fundido a negro): avisa al servidor
-- cuando ya se ve a pie para quitar el fundido. Sin respuesta, el servidor lo quita a los 2,5 s.
-- prueba 157: en la 156 el fin de la transformación (OnDestroy ShapeshiftState) llegaba a los ~0 ms y el visual montado
-- aún se veía después: ahora solo vale el visual nuevo (OnCreate Visual, +150 ms para que se dibuje). Las otras señales
-- se apuntan al registro con sus ms (sin avisar al servidor) para saber cuál llega cuando ya se ve a pie; las
-- suscripciones se quitan a los 4 s
Ext.RegisterNetListener("MNT_Bajada", function(_, guid)
    local ok, err = pcall(function()
        local e = Ext.Entity.Get(guid)
        if e == nil then return end
        local t0, subs, hecho = Ext.Utils.MonotonicTime(), {}, false
        local function Ms() return math.floor(Ext.Utils.MonotonicTime() - t0) end
        local function Apuntar(senal)
            Ext.Utils.Print(string.format("[Monturas] Bajada para diálogo %s: %s a los %d ms (cliente)", guid, senal, Ms()))
        end
        local function Listo(senal)
            if hecho then return end
            hecho = true
            Ext.Net.PostMessageToServer("MNT_Bajada", Ext.Json.Stringify({ personaje = guid, senal = senal, ms = Ms() }))
        end
        subs[#subs + 1] = Ext.Entity.OnCreate("Visual", function()
            Apuntar("visual nuevo")
            Ext.Timer.WaitFor(150, function() Listo("visual nuevo") end)
        end, e)
        for _, c in ipairs({ "ShapeshiftState", "Visual", "AnimationBlueprint" }) do
            local okD, sub = pcall(Ext.Entity.OnDestroy, c, function() Apuntar("se destruye " .. c) end, e)
            if okD then subs[#subs + 1] = sub end
        end
        for _, c in ipairs({ "GameObjectVisual", "ClientCharacter" }) do
            local okC, sub = pcall(Ext.Entity.OnChange, c, function() Apuntar("cambia " .. c) end, e)
            if okC then subs[#subs + 1] = sub end
        end
        local okB, sub = pcall(Ext.Entity.OnCreate, "AnimationBlueprint", function() Apuntar("blueprint nuevo") end, e)
        if okB then subs[#subs + 1] = sub end
        Ext.Timer.WaitFor(4000, function()
            for _, s in ipairs(subs) do pcall(Ext.Entity.Unsubscribe, s) end
            if not hecho then Apuntar("sin visual nuevo en 4 s") end
        end)
    end)
    if not ok then Ext.Utils.Print("[Monturas] Bajada para diálogo: ERROR " .. tostring(err)) end
end)

-- prueba 144: marcas de paso de una criatura de prueba recién invocada (el servidor manda su guid)
Ext.RegisterNetListener("MNT_ContarPasos", function(_, guid)
    local ok, err = pcall(function()
        local e = Ext.Entity.Get(guid)
        if e ~= nil then
            Ext.Utils.Print(string.format("[Monturas] Pisadas %s: criatura de prueba, se cuentan 20 s", guid))
            ContarPasos(e, guid)
        end
    end)
    if not ok then Ext.Utils.Print("[Monturas] Pisadas: ERROR " .. tostring(err)) end
end)

-- prueba 164: variables del blueprint de la montura (blueprint_cap.py): rayos de pendiente, desnivel, giro del fotograma
-- e inclinación del jinete, y las del motor de giro e inclinación. Se leen al pulsar y una vez más a los 3 s (para
-- leerlas girando o subiendo una cuesta). AnimationBlueprint.Instance.Variables va por el índice de la variable.
-- prueba 166: también cada paso (inercia, pendiente y objetivo antes del suavizado)
local VARS_INCLINACION = { "MNT_InclinacioSuau", "MNT_InclinacioCadena1", "MNT_InclinacioCadena2", "MNT_DiagDavant", "MNT_DiagDarrere", "MNT_DiagDesnivell", "MNT_DiagGir", "MNT_DiagInercia",
    "MNT_DiagPendent", "MNT_DiagObjectiu", "MNT_InclinacioGenet",
    "SteeringSpeedCurrent", "MovementSpeedCurrent", "MovementTiltToAngle", "MovementTiltVector", "MovementAngleBendToA",
    "MovementAngleBendToB", "MNT_Cap_Head_M_Posicio",
    -- prueba 219: dónde pone el juego al jinete al final del blueprint (espacio del personaje; blueprint_cap.DIAG_GENET)
    "MNT_DiagGenet_Root_M", "MNT_DiagGenetGir_Root_M", "MNT_DiagGenet_Head_M", "MNT_DiagGenet_Elbow_L",
    "MNT_DiagGenet_Elbow_R", "MNT_DiagGenet_Wrist_L", "MNT_DiagGenet_Wrist_R", "MNT_DiagGenet_Knee_L", "MNT_DiagGenet_Knee_R",
    "MNT_DiagGenet_Ankle_L", "MNT_DiagGenet_Ankle_R", "MNT_DiagGenet_Esquena" }

local function TextoValor(v)
    if type(v) == "number" then return string.format("%.4f", v) end
    if type(v) == "table" or type(v) == "userdata" then
        local t = {}
        for i = 1, 4 do
            local ok, x = pcall(function() return v[i] end)
            if ok and type(x) == "number" then t[#t + 1] = string.format("%.4f", x) end
        end
        if #t == 0 then
            for _, k in ipairs({ "x", "y", "z", "w" }) do
                local ok, x = pcall(function() return v[k] end)
                if ok and type(x) == "number" then t[#t + 1] = string.format("%.4f", x) end
            end
        end
        if #t > 0 then return "(" .. table.concat(t, ", ") .. ")" end
        local ok, tipo = pcall(Ext.Types.GetObjectType, v)
        return tostring(v) .. (ok and tipo and (" <" .. tostring(tipo) .. ">") or "")
    end
    return tostring(v)
end

-- prueba 175: color de las corretges (pruebas 168-174: «blaves» aunque el material lleva Cloth_Primary marrón y
-- encendido). Solo lee: qué material aplica el juego a la malla de las corretges y qué colores de roba y cuero tiene al
-- dibujarse (AppliedMaterial.GetVector3). Recorre el visual y sus adjuntos (los de las ranuras del visual de personaje).
local function TextoColor(m, nombre)
    local ok, v = pcall(function() return m:GetVector3(nombre) end)
    return nombre .. "=" .. (ok and v ~= nil and TextoValor(v) or "-")
end

local function ColorCorretges(entidad, nombre)
    local hallados, objetos = {}, 0
    local function Recorrer(visual, profundidad)
        if visual == nil or profundidad > 4 then return end
        for _, desc in pairs(visual.ObjectDescs or {}) do
            objetos = objetos + 1
            local r = desc.Renderable
            local modelo = r and r.Model and tostring(r.Model.Name) or "?"
            -- prueba 180: también la sella (malla propia con material propio)
            if modelo:find("Corretges") or modelo:find("Sella") then
                local m = r.ActiveMaterial
                -- prueba 176: también los demás materiales aplicados (en la 175 había 2 y solo se leía el activo)
                local aplicados = {}
                pcall(function()
                    for i, am in ipairs(r.AppliedMaterials) do
                        aplicados[#aplicados + 1] = string.format("%d=%s", i, tostring(am.MaterialName))
                    end
                end)
                hallados[#hallados + 1] = m == nil and (modelo .. ": sin material activo") or string.format(
                    "%s (LOD %s): material %s; %s; %s; %s; aplicados {%s}", modelo, tostring(desc.LOD),
                    tostring(m.MaterialName), TextoColor(m, "Cloth_Primary"), TextoColor(m, "Cloth_Secondary"),
                    TextoColor(m, "Leather_Primary"), table.concat(aplicados, ", "))
            end
        end
        for _, a in pairs(visual.Attachments or {}) do Recorrer(a.Visual, profundidad + 1) end
    end
    Recorrer(entidad.Visual and entidad.Visual.Visual, 0)
    Ext.Utils.Print(string.format("[Monturas] Corretges y sella %s: %s", nombre, #hallados > 0 and table.concat(hallados, " | ")
        or ("ninguna malla de corretges ni sella en " .. objetos .. " objetos del visual")))
end

Ext.Entity.OnCreate("ShapeshiftState", function(entidad)
    Ext.Timer.WaitFor(3000, function()
        local ok, err = pcall(ColorCorretges, entidad, tostring(entidad.Uuid and entidad.Uuid.EntityUuid))
        if not ok then Ext.Utils.Print("[Monturas] Corretges: ERROR " .. tostring(err)) end
    end)
end)


local function LeerInclinacion(guid, momento)
    local ok, err = pcall(function()
        local e = Ext.Entity.Get(guid)
        local ab = e and e.AnimationBlueprint
        local inst = ab and ab.Instance
        if inst == nil then
            Ext.Utils.Print(string.format("[Monturas] Inclinación %s (%s): sin AnimationBlueprint.Instance (%s)", guid,
                momento, ab and "componente sin instancia" or "sin componente"))
            return
        end
        local bp = inst.Parent or ab.Blueprint
        local indice = {}
        for _, t in pairs(bp.Variables) do indice[t.Name] = t.Index end
        local partes = {}
        for _, nombre in ipairs(VARS_INCLINACION) do
            local k = indice[nombre]
            local texto = "?"
            if k ~= nil then
                local okv, v = pcall(function() return inst.Variables[k + 1] end)
                if okv and (type(v) == "userdata") then
                    local okx, x = pcall(function() return v.Value end)
                    if okx and x ~= nil then v = x end
                end
                texto = okv and TextoValor(v) or ("error " .. tostring(v))
            end
            partes[#partes + 1] = nombre .. "=" .. texto
        end
        Ext.Utils.Print(string.format("[Monturas] Inclinación %s (%s, %d variables): %s", guid, momento,
            #inst.Variables, table.concat(partes, "; ")))
    end)
    if not ok then Ext.Utils.Print("[Monturas] Inclinación: ERROR " .. tostring(err)) end
end

Ext.RegisterNetListener("MNT_Inclinacion", function(_, guid)
    LeerInclinacion(guid, "al pulsar")
    -- prueba 219: cada segundo; prueba 221: hasta los 12 s (en la 220, «no me deja mover durante los 6 s»: la animación
    -- del botón tarda en acabar)
    for s = 1, 12 do
        Ext.Timer.WaitFor(s * 1000, function() LeerInclinacion(guid, "a los " .. s .. " s") end)
    end
end)

Ext.RegisterNetListener(CANAL, function(_, carga)
    local t0 = Ext.Utils.MonotonicTime()   -- prueba 217: espera larga al cambiar de dragón (cuánto tarda el cliente)
    local okJ, datos = pcall(Ext.Json.Parse, carga)
    if not okJ or type(datos) ~= "table" then
        return
    end
    local okG, genet, motivo = pcall(GenetDe, datos.plantilla, datos.forma)
    local montura = MonturasDatos.Monturas[datos.montura or ""]
    local plaza = okG and genet and datos.plazas and datos.plazas[genet]
    local p = plaza and montura and montura.Genets[genet] and montura.Genets[genet].Plazas[plaza]
    local texto
    if p == nil then
        texto = not okG and ("ERROR " .. tostring(genet)) or genet == nil and motivo
            or ("sin plaza libre en " .. tostring(datos.montura) .. " para " .. tostring(genet))
    else
        datos.visual = p.Visual
        local ok, t = pcall(Copiar, datos)
        texto = ok and t or ("ERROR " .. tostring(t))
    end
    texto = string.format("%s (cliente: recibido a los %d ms, copia en %d ms)", tostring(texto), math.floor(t0),
        math.floor(Ext.Utils.MonotonicTime() - t0))
    Ext.Net.PostMessageToServer(CANAL_RESP, Ext.Json.Stringify({ personaje = datos.personaje, genet = p and genet or nil,
        plaza = p and plaza or nil, texto = texto }))
end)
