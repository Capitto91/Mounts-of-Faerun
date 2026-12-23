-- Mounts of Faerûn, client: the options of the menu over a raised mount ("Feed, Pet, Saddlebags, Mount, Send to camp" and the
-- foldable block "Equip"), as data the interface can show. Each one tells the server when it is clicked
-- (Server/Raising/RaisingMenu.lua).
MNTMenuOptions = {}

local Log = MNTCommon.Logger("Menu")

-- texts: keys of MNTText (Shared/Text.lua), in the language of the game when the menu opens
local MENU_OPTIONS = { { "feed", "option_feed" }, { "pet", "option_pet" }, { "saddlebags", "option_saddlebags" },
                   { "mount", "option_mount" }, { "camp", "option_camp" } }
-- foldable block "Equip" (MNT_MenuPlantillas.xaml: MNT_Equipar and MNT_Equipo); the text says whether it wears the piece
local PIECES = { { "sella", "put_sella", "remove_sella" }, { "petate", "put_petate", "remove_petate" },
                 { "armadura", "put_armadura", "remove_armadura" } }   -- piece ids: they are written into saved games, they stay
MNTMenuOptions.raisedMounts = {}        ---@type table<GUIDSTRING, MNT.MenuMountState> title (level and experience) and pieces of each one
MNTMenuOptions.currentMount = nil       ---@type GUIDSTRING? the mount of the opening in progress
MNTMenuOptions.currentHasOptions = false   -- the opening in progress is over a raised mount: with options

-- Data types (registering them again does not fail). Their property names (Label, OptionKey, Press, Options, Title,
-- EquipmentOptions, HasEquipment, EquipLabel) are bound from MNT_MenuPlantillas.xaml: they change only together with that file
for typeName, properties in pairs({
    MNT_MenuOption = { Label = { Type = "String", Notify = true }, OptionKey = { Type = "String", Notify = true },
                       Press = { Type = "Command" } },
    MNT_MenuCtx = { Options = { Type = "Collection" }, Title = { Type = "String", Notify = true },
                    EquipmentOptions = { Type = "Collection" }, HasEquipment = { Type = "Bool", Notify = true },
                    EquipLabel = { Type = "String", Notify = true } } }) do
    if Ext.UI.RegisterType == nil then Log("cannot register %s: this Script Extender has no Ext.UI.RegisterType", typeName) break end
    Ext.UI.RegisterType(typeName, properties)
end

--- Creates an object of one of the types above.
---@param typeName string
---@return any object nil when it cannot be created
local function Instantiate(typeName)
    -- guarded: the type name (plain, or with the extender namespace in front) depends on its version; the wrong one raises an error
    local ok, object = pcall(Ext.UI.Instantiate, typeName)
    if ok and object ~= nil then return object end
    local okPrefixed, prefixedObject = pcall(Ext.UI.Instantiate, "se::" .. typeName)   -- guarded: see above
    if okPrefixed and prefixedObject ~= nil then return prefixedObject end
    Log("cannot instantiate %s: %s / %s", typeName, tostring(object), tostring(prefixedObject))
    return nil
end

--- Data of the options (empty when hasOptions is false): built every time, never kept
---@param hasOptions boolean
---@return MNT.MenuContext? context
function MNTMenuOptions.BuildContext(hasOptions)
    local context = Instantiate("MNT_MenuCtx")
    if context == nil then return nil end
    local mountState = hasOptions and MNTMenuOptions.currentMount and MNTMenuOptions.raisedMounts[MNTMenuOptions.currentMount] or nil
    context.Title = mountState and mountState.title or ""
    context.HasEquipment = mountState ~= nil
    context.EquipLabel = MNTText.Get("option_equip")
    local mount = MNTMenuOptions.currentMount
    --- Adds an option to a collection; clicking it sends payload to the server.
    ---@param key string
    ---@param text string
    ---@param payload MNT.MenuMessage
    ---@param collection MNT.MenuOption[]
    ---@return nil
    local function AddOption(key, text, payload, collection)
        local option = Instantiate("MNT_MenuOption")
        if option == nil then return end
        option.OptionKey = key
        option.Label = text
        local ok, err = pcall(function()   -- guarded: a Noesis command object; without the handler the option would do nothing, so it is logged
            option.Press:SetHandler(function()
                Log("option '%s' CLICKED (mount %s)", text, tostring(mount))
                MNTNet.MenuOption:SendToServer(payload)
            end)
        end)
        if not ok then Log("option %s: cannot set the command handler: %s", key, tostring(err)) end
        collection[#collection + 1] = option
    end
    if mountState ~= nil then
        local equipmentOptions = context.EquipmentOptions
        for _, piece in ipairs(PIECES) do
            local isWorn = mountState.equipment and mountState.equipment[piece[1]]
            local text = MNTText.Get(isWorn and piece[3] or piece[2])
            AddOption(piece[1], text, { option = "equip", piece = piece[1], text = text, mount = mount }, equipmentOptions)
        end
    end
    if hasOptions then
        for _, menuOption in ipairs(MENU_OPTIONS) do
            AddOption(menuOption[1], MNTText.Get(menuOption[2]),
                { option = menuOption[1], text = MNTText.Get(menuOption[2]), mount = mount }, context.Options)
        end
    end
    return context
end
