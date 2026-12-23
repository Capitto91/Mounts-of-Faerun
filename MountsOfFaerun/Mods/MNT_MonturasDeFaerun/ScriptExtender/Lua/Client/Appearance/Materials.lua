-- Mounts of Faerûn, client: material parameters of the visual of a mount seat: the skin, hair and eye colours of the
-- rider, the details (tattoos, make-up, highlights, greying), and the mount's own colours and stains.
MNTMaterials = {}

MNTMaterials.MATERIAL_FIELDS = { "ScalarParameters", "Vector3Parameters", "VectorParameters" }
MNTMaterials.COLOUR_TYPES = { SkinColor = "CharacterCreationSkinColor", HairColor = "CharacterCreationHairColor",
    EyeColor = "CharacterCreationEyeColor" }
-- Character creation details (the Elements of the appearance): material parameters of each kind (MaterialTypeName of
-- the CharacterCreationAppearanceMaterial). colour: colours; intensity: intensity; metallic {name, scale}; glossy
-- {name, base, factor} (roughness = base - factor * gloss). Names of the game, as in Baldur's Emporium.
local DETAIL_PARAMETERS = {
    Tattoo = { colour = { "TattooColor", "TattooColorG", "TattooColorB", "TattooColorA" }, intensity = { "TattooIntensity" } },
    Makeup = { colour = { "MakeupColor", "EyeMakeup", "Eye_Makeup" }, intensity = { "MakeupIntensity" },
        metallic = { "EyesMakeupMetalness", 1 }, glossy = { "MakeupRoughness", 0.8, 0.5 } },
    LipsMakeup = { colour = { "Lips_Makeup_Color", "LipsMakeupColor" }, intensity = { "LipsMakeupIntensity" },
        metallic = { "LipsMakeupMetalness", 0.75 }, glossy = { "LipsMakeupRoughness", 1, 0.7 } },
    HairHighlight = { colour = { "Highlight_Color" }, intensity = { "Highlight_Intensity" } },
    HairGraying = { colour = { "Hair_Graying_Color", "Beard_Graying_Color" },
        intensity = { "Graying_Intensity", "Beard_Graying_Intensity" } },
    HornColor = { colour = { "NonSkinColor" } },
    HornTipColor = { colour = { "NonSkinTipColor" } },
}

--- Plain copy of some material parameters.
---@param rows MNT.MaterialRow[]
---@return MNT.MaterialRow[] copy
function MNTMaterials.CopyRows(rows)
    local copy = {}
    for _, row in ipairs(rows) do
        copy[#copy + 1] = { Parameter = row.Parameter, Value = row.Value, Enabled = row.Enabled, Color = row.Color,
            Custom = row.Custom }
    end
    return copy
end

--- Sets a material parameter, whether or not it was there.
---@param rows MNT.MaterialRow[]
---@param field string kind of parameter
---@param name string
---@param value any number or vector
function MNTMaterials.SetRow(rows, field, name, value)
    for i, row in ipairs(rows) do
        if row.Parameter == name then
            rows[i] = { Parameter = name, Value = value, Enabled = true, Color = field == "Vector3Parameters", Custom = true }
            return
        end
    end
    rows[#rows + 1] = { Parameter = name, Value = value, Enabled = true, Color = field == "Vector3Parameters", Custom = true }
end

-- The mount's own colours: the materials of the mounts (rothe, wolf, panther, owlbear, worg, allosaurus, griffon) read
-- Color_01..03, the same ones as the underwear of the character visual (the rider's). When enabled in the seat's visual
-- (the companions' ones, and those of elves, half-elves and halflings through the template of the race) they painted
-- the mount with their colours: always disabled, so that every mount keeps its own
local MOUNT_OWN_COLOURS = { Color_01 = true, Color_02 = true, Color_03 = true }

-- Blood and dirt of the game (splatter: Blood/Dirt of the character after fights; a long rest washes it off). The
-- CHAR_BASE shaders of the saddle, harness, bedroll, straps, armours and body of the mount paint them as
-- mask = [Blood >= threshold] x noise^Armor_Blood_Sharpness (0.5 in their materials): with no virtual texture to spread
-- the threshold, blood covers nearly the whole piece. Wanted: soft, scattered stains as in the armours of the game, so
-- a higher exponent (the noise, between 0 and 1, is left as stains); skin, hair and fur are not affected (their shaders
-- lack these parameters).
local MOUNT_STAINS = { Armor_Blood_Sharpness = 4, Armor_Dirt_Sharpness = 4 }

--- Switches off the colours that would paint the mount and sets how sharp its blood and dirt stains are.
---@param overrides MNT.MaterialOverrides
---@return integer disabledCount
function MNTMaterials.DisableOwnColours(overrides)
    local disabledCount = 0
    for i, row in ipairs(overrides.Vector3Parameters or {}) do
        if MOUNT_OWN_COLOURS[row.Parameter] and row.Enabled then
            overrides.Vector3Parameters[i] = { Parameter = row.Parameter, Value = row.Value, Enabled = false,
                Color = row.Color, Custom = row.Custom }
            disabledCount = disabledCount + 1
        end
    end
    overrides.ScalarParameters = overrides.ScalarParameters or {}
    for name, value in pairs(MOUNT_STAINS) do
        MNTMaterials.SetRow(overrides.ScalarParameters, "ScalarParameters", name, value)
    end
    return disabledCount
end

--- Enabled parameters of a material preset (Ext.Resource "MaterialPreset"); returns the preset or nil
---@param overrides MNT.MaterialOverrides
---@param presetId GUIDSTRING?
---@return ResourceMaterialPresetResource? preset
---@return integer count parameters applied
function MNTMaterials.ApplyPreset(overrides, presetId)
    local preset = presetId ~= nil and presetId ~= "" and Ext.Resource.Get(presetId, "MaterialPreset") --[[@as ResourceMaterialPresetResource?]] or nil
    if preset == nil then return nil, 0 end
    local count = 0
    for _, field in ipairs(MNTMaterials.MATERIAL_FIELDS) do
        for _, parameter in pairs(preset.Presets[field]) do
            if parameter.Enabled then
                MNTMaterials.SetRow(overrides[field], field, parameter.Parameter, parameter.Value)
                count = count + 1
            end
        end
    end
    return preset, count
end

--- sRGB → linear (the colours of ColorDefinition are in sRGB; channel 4 is left as it is)
---@param colour number[]
---@return number[] linear
local function ToLinear(colour)
    local linear = {}
    for i, channel in ipairs(colour) do
        linear[i] = i == 4 and channel or channel ^ 2.2
    end
    return linear
end

--- One character creation detail (tattoo, make-up, highlights, greying, horns): its preset and its colours
---@param overrides MNT.MaterialOverrides
---@param element CharacterCreationAppearanceMaterialSetting
---@return integer count parameters applied
function MNTMaterials.ApplyDetail(overrides, element)
    local material = Ext.StaticData.Get(element.Material, "CharacterCreationAppearanceMaterial") --[[@as ResourceCharacterCreationAppearanceMaterial?]]
    if material == nil then return 0 end
    local preset, count = MNTMaterials.ApplyPreset(overrides, material.MaterialPresetUUID)
    local parameters = DETAIL_PARAMETERS[material.MaterialTypeName]
    if parameters == nil then return count end
    if preset == nil and material.MaterialTypeName == "Makeup" then
        for _, name in ipairs(parameters.intensity) do MNTMaterials.SetRow(overrides.ScalarParameters, "ScalarParameters", name, 0) end
        return count
    end
    local definition = Ext.StaticData.Get(element.Color, "ColorDefinition") --[[@as { Color: number[] }?]]
    local rgb = definition and { table.unpack(ToLinear(definition.Color), 1, 3) }
    if material.MaterialTypeName == "Tattoo" then
        -- four channels: each one is switched on only when the tattoo's preset uses it
        local channels = { 0, 0, 0, 0 }
        for _, parameter in pairs(preset and preset.Presets.VectorParameters or {}) do
            if parameter.Parameter == "TattooIntensity" then channels = parameter.Value end
        end
        local intensities = {}
        for i, channel in ipairs(channels) do
            intensities[i] = channel ~= 0 and element.ColorIntensity or 0
            if channel ~= 0 and rgb then
                MNTMaterials.SetRow(overrides.Vector3Parameters, "Vector3Parameters", parameters.colour[i], rgb)
            end
        end
        MNTMaterials.SetRow(overrides.VectorParameters, "VectorParameters", parameters.intensity[1], intensities)
        return count + 1
    end
    if rgb then
        for _, name in ipairs(parameters.colour) do MNTMaterials.SetRow(overrides.Vector3Parameters, "Vector3Parameters", name, rgb) end
    end
    for _, name in ipairs(parameters.intensity or {}) do
        MNTMaterials.SetRow(overrides.ScalarParameters, "ScalarParameters", name, element.ColorIntensity)
    end
    if parameters.metallic then
        MNTMaterials.SetRow(overrides.ScalarParameters, "ScalarParameters", parameters.metallic[1],
            element.MetallicTint * parameters.metallic[2])
    end
    if parameters.glossy then
        MNTMaterials.SetRow(overrides.ScalarParameters, "ScalarParameters", parameters.glossy[1],
            parameters.glossy[2] - parameters.glossy[3] * element.GlossyTint)
    end
    return count + 1
end
