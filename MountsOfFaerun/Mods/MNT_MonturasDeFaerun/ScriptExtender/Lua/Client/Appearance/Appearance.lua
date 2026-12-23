-- Mounts of Faerûn, client. The server (Server/Mount/Mounting.lua: when mounting and when a game is loaded) asks here for
-- the character visual of a mount seat to carry the character's appearance. First the character's body is recognised by
-- the skeleton of its visual (template → character visual → base visual → SkeletonResource; MNTMountData.Bodies) and
-- the visual of the seat the server has reserved for that body is taken; then every character creation piece (head,
-- hair, beard...) is copied to its slot (Slots.lua), with the skin, hair and eye colours, the details and the freckles and
-- age (Materials.lua); or, for origin companions, the appearance of the visual of their template. Only the resource of the
-- mount's visual is written (as Baldur's Emporium does with its mannequins, Client/Dummying.lua), never the character's
-- appearance; the answer names the body and the seat, and the server applies the status.

local originals = {}   ---@type table<GUIDSTRING, MNT.OriginalVisual> [visual]: the resource as it came from the bank

--- The visual as it came from the bank, remembered the first time, because every rider writes over it.
---@param id GUIDSTRING
---@param visualSet ResourceVisualSet
---@return MNT.OriginalVisual original
local function KeepOriginal(id, visualSet)
    if originals[id] == nil then
        local original = { Slots = MNTVisualSlots.CopySlots(visualSet.Slots), Overrides = {} }
        for _, field in ipairs(MNTMaterials.MATERIAL_FIELDS) do
            original.Overrides[field] = MNTMaterials.CopyRows(visualSet.MaterialOverrides[field])
        end
        originals[id] = original
    end
    return originals[id]
end

--- Origin companions (Shadowheart, Astarion, Wyll...): they have no character creation appearance; their face and hair
--- are the slots of their character visual (the one of their original template) and their skin, hair and eyes are the
--- presets and material parameters of that visual. They are copied to the mount's visual (except the body, which is the
--- mount's).
---@param request MNT.AppearanceRequest
---@param visualSet ResourceVisualSet
---@param original MNT.OriginalVisual
---@return string result for the log
local function CopyFromTemplate(request, visualSet, original)
    local template = nil ---@type CharacterTemplate?
    if request.template ~= nil and request.template ~= "" then
        template = (Ext.Template.GetRootTemplate(request.template) or Ext.Template.GetTemplate(request.template)) --[[@as CharacterTemplate?]]
    end
    if template == nil then return "no character creation appearance and no template " .. tostring(request.template) end
    local visualId = template.CharacterVisualResourceID
    local source = visualId ~= nil and visualId ~= "" and Ext.Resource.Get(visualId, "CharacterVisual") --[[@as ResourceCharacterVisualResource?]] or nil
    if source == nil then return "no character creation appearance and no template visual " .. tostring(visualId) end
    local sourceSet = source.VisualSet
    local slots, written, pieces = MNTVisualSlots.CopySlots(original.Slots), {}, {}
    for _, slot in ipairs(sourceSet.Slots) do
        if slot.Slot ~= "Body" and slot.Slot ~= "" and slot.VisualResource ~= "" then
            local visual = MNTVisualSlots.PickHair(slot.VisualResource, request.mount)
            MNTVisualSlots.SetSlot(slots, written, slot.Slot, visual, slot.Bone)
            pieces[#pieces + 1] = tostring(slot.Slot) .. (visual ~= slot.VisualResource and " (the mount's copy)" or "")
        end
    end
    slots = MNTVisualSlots.RemoveHiddenPieces(slots, request.hiddenPieces, pieces)
    visualSet.Slots = slots
    local overrides, count = {}, 0
    for _, field in ipairs(MNTMaterials.MATERIAL_FIELDS) do
        overrides[field] = MNTMaterials.CopyRows(original.Overrides[field])
    end
    for _, preset in pairs(sourceSet.MaterialOverrides.MaterialPresets or {}) do
        local _, added = MNTMaterials.ApplyPreset(overrides, preset.MaterialPresetResource)
        count = count + added
    end
    for _, field in ipairs(MNTMaterials.MATERIAL_FIELDS) do
        for _, row in ipairs(sourceSet.MaterialOverrides[field]) do
            -- only the enabled ones (SetRow writes them enabled)
            if row.Enabled then
                MNTMaterials.SetRow(overrides[field], field, row.Parameter, row.Value)
                count = count + 1
            end
        end
    end
    local disabledCount = MNTMaterials.DisableOwnColours(overrides)
    for _, field in ipairs(MNTMaterials.MATERIAL_FIELDS) do
        visualSet.MaterialOverrides[field] = overrides[field]
    end
    return string.format(
        "from the template %s (visual %s): slots {%s}, %d in the visual, %d material parameters, %d mount colours disabled",
        tostring(template.Name), tostring(visualId), table.concat(pieces, ", "), #slots, count, disabledCount)
end

--- Writes the look of the character onto the visual of the seat.
---@param request MNT.AppearanceRequest
---@return string result for the log
local function CopyAppearance(request)
    local entity = Ext.Entity.Get(request.character)
    local appearance = entity and entity.CharacterCreationAppearance
    local resource = Ext.Resource.Get(request.visual, "CharacterVisual") --[[@as ResourceCharacterVisualResource?]]
    if resource == nil then return "the mount's visual was not found: " .. tostring(request.visual) end
    local visualSet = resource.VisualSet
    local original = KeepOriginal(request.visual, visualSet)
    -- No character creation appearance (as in Baldur's Emporium: AdditionalChoices empty): the one of the template
    if appearance == nil or appearance.AdditionalChoices == nil or #appearance.AdditionalChoices == 0 then
        return CopyFromTemplate(request, visualSet, original)
    end
    -- Slots: the visual's default ones and, over them, the character's pieces
    local slots, written, pieces = MNTVisualSlots.CopySlots(original.Slots), {}, {}
    for _, id in pairs(appearance.Visuals) do
        local sharedVisual = Ext.StaticData.Get(id, "CharacterCreationSharedVisual") --[[@as ResourceCharacterCreationSharedVisual?]]
        local entry = sharedVisual or Ext.StaticData.Get(id, "CharacterCreationAppearanceVisual") --[[@as ResourceCharacterCreationAppearanceVisual?]]
        if MNTVisualSlots.EMPTY_SLOTS[id] ~= nil then
            slots = MNTVisualSlots.RemoveSlot(slots, MNTVisualSlots.EMPTY_SLOTS[id])
            pieces[#pieces + 1] = "without " .. MNTVisualSlots.EMPTY_SLOTS[id]
        elseif entry ~= nil then
            local visual = MNTVisualSlots.PickHair(entry.VisualResource, request.mount)
            MNTVisualSlots.SetSlot(slots, written, entry.SlotName, visual, sharedVisual and sharedVisual.BoneName or "")
            pieces[#pieces + 1] = tostring(entry.SlotName) .. (visual ~= entry.VisualResource and " (the mount's copy)" or "")
        else
            pieces[#pieces + 1] = "? " .. tostring(id)
        end
    end
    slots = MNTVisualSlots.RemoveHiddenPieces(slots, request.hiddenPieces, pieces)
    visualSet.Slots = slots
    -- Skin, hair and eye colours: the enabled parameters of their material preset
    local overrides, colourCount = {}, 0
    for _, field in ipairs(MNTMaterials.MATERIAL_FIELDS) do
        overrides[field] = MNTMaterials.CopyRows(original.Overrides[field])
    end
    for field, dataType in pairs(MNTMaterials.COLOUR_TYPES) do
        local entry = appearance[field] ~= nil and Ext.StaticData.Get(appearance[field], dataType) --[[@as ResourceCharacterCreationColor?]] or nil
        if entry ~= nil then
            local _, count = MNTMaterials.ApplyPreset(overrides, entry.MaterialPresetUUID)
            colourCount = colourCount + count
        end
    end
    -- Details (tattoos, make-up...) and additional choices (vitiligo, freckles, age), as in Baldur's Emporium
    local detailCount, errorCount = 0, 0
    for _, element in pairs(appearance.Elements) do
        -- guarded: tattoos, make-up and horns added by other mods may lack data; one broken detail must not lose the other ones
        local detailOk, count = pcall(MNTMaterials.ApplyDetail, overrides, element)
        if detailOk then detailCount = detailCount + (count > 0 and 1 or 0) else errorCount = errorCount + 1 end
    end
    local choices = appearance.AdditionalChoices
    if choices ~= nil and #choices >= 4 then
        MNTMaterials.SetRow(overrides.ScalarParameters, "ScalarParameters", "Vitiligo", choices[1])
        MNTMaterials.SetRow(overrides.ScalarParameters, "ScalarParameters", "VitiligoWeight", choices[1] > 0 and 1 or 0)
        MNTMaterials.SetRow(overrides.ScalarParameters, "ScalarParameters", "Freckles", choices[2])
        MNTMaterials.SetRow(overrides.ScalarParameters, "ScalarParameters", "Age_Weight", 0.5 * choices[3])
        MNTMaterials.SetRow(overrides.ScalarParameters, "ScalarParameters", "FrecklesWeight", 0.1 + 0.3 * choices[4])
    end
    local disabledCount = MNTMaterials.DisableOwnColours(overrides)
    for _, field in ipairs(MNTMaterials.MATERIAL_FIELDS) do
        visualSet.MaterialOverrides[field] = overrides[field]
    end
    return string.format(
        "pieces {%s}, %d slots in the visual, %d colour parameters, %d details of %d%s, choices %s, %d mount colours disabled",
        table.concat(pieces, ", "), #slots, colourCount, detailCount, #appearance.Elements,
        errorCount > 0 and (" (" .. errorCount .. " with an error)") or "",
        choices ~= nil and #choices >= 4 and table.concat({ choices[1], choices[2], choices[3], choices[4] }, "/") or "none",
        disabledCount)
end

--- Template of the game (root template or level template)
---@param id GUIDSTRING?
---@return CharacterTemplate? template
local function FindTemplate(id)
    if id == nil or id == "" then return nil end
    return (Ext.Template.GetRootTemplate(id) or Ext.Template.GetTemplate(id)) --[[@as CharacterTemplate?]]
end

--- Rider body of the character (key of MNTMountData.Bodies) from the skeleton of the base visual of its original
--- template (when the template has no visual of its own, the one of its parents) and the body shape (shape 1: strong;
--- races without a strong skeleton of their own use the normal one with shape 1). Alias: normal skeleton whose strong
--- body is this variant
---@param templateId GUIDSTRING?
---@param bodyShape integer?
---@return MNT.BodyKey? body
---@return string? reason why there is none
local function BodyOf(templateId, bodyShape)
    local template, visualId, steps = FindTemplate(templateId), nil, 0
    while template ~= nil and steps < 10 do
        visualId = template.CharacterVisualResourceID
        if visualId ~= nil and visualId ~= "" then break end
        template, steps = FindTemplate(template.ParentTemplateId), steps + 1
    end
    if visualId == nil or visualId == "" then return nil, "no character visual in the template " .. tostring(templateId) end
    local characterVisual = Ext.Resource.Get(visualId, "CharacterVisual") --[[@as ResourceCharacterVisualResource?]]
    local baseVisual = characterVisual and Ext.Resource.Get(characterVisual.BaseVisual, "Visual") --[[@as ResourceVisualResource?]]
    local skeleton = baseVisual and baseVisual.SkeletonResource
    local strong, normal, alias = nil, nil, nil
    for key, body in pairs(MNTMountData.Bodies) do
        if body.Skeleton == skeleton and body.BodyShape == 1 then strong = key
        elseif body.Skeleton == skeleton then normal = key
        elseif body.Alias == skeleton then alias = key end
    end
    if bodyShape == 1 and (strong or alias) then return strong or alias end
    if normal then return normal end
    return nil, "body without a rider profile (skeleton " .. tostring(skeleton) .. ", shape " .. tostring(bodyShape) .. ")"
end

MNTNet.Appearance:SetHandler(function(request)   -- from Server/Mount/Mounting.lua
    -- guarded: reads templates and visuals of the character's race, which may come from another mod; the server waits for an answer either way
    local bodyOk, body, reason = pcall(BodyOf, request.template, request.bodyShape)
    local mount = MNTMountData.Mounts[request.mount or ""]
    local seatNumber = bodyOk and body and request.seats and request.seats[body]
    local seat = seatNumber and mount and mount.Bodies[body] and mount.Bodies[body].Seats[seatNumber]
    local text
    local taken = bodyOk and body ~= nil and mount ~= nil and mount.Bodies[body] ~= nil and seat == nil
    if seat == nil then
        text = not bodyOk and ("ERROR " .. tostring(body)) or body == nil and reason
            or ("no free seat in " .. tostring(request.mount) .. " for " .. tostring(body)
                .. (taken and ": another character with the same body is riding it" or ""))
    else
        ---@cast seat MNT.Seat
        request.visual = seat.Visual
        -- guarded: rewrites the mount's visual resource with the character's look (other mods' heads, hair, colours); the answer must go back
        local ok, result = pcall(CopyAppearance, request)
        text = ok and result or ("ERROR " .. tostring(result))
    end
    MNTNet.AppearanceReply:SendToServer({ character = request.character, body = seat and body or nil,
        seat = seat and seatNumber or nil, taken = taken or nil, text = tostring(text) })
end)
