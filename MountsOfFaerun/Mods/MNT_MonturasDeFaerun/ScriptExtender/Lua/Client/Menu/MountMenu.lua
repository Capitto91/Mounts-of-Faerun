-- Mounts of Faerûn, client: right-click menu over a loose raised mount (Server/Raising/Raising.lua sends through
-- MNT_RaisingState which they are and their title: level and experience).
-- The options "Feed, Pet, Saddlebags, Mount" appear in the world context menu when the player right-clicks the mount,
-- like "Loot" over a body, and with no item involved. When the menu starts opening (ContextMenuOpening) it is still
-- empty (the game generates its options afterwards): they are filled when its Opened event arrives.
-- The options come from a menu template of the mod, "MNT_MenuMontura" (a copy of the game's BaseContextMenu with a
-- block "MNT_Bloque" under the game's options), kept in an invisible page of the mod
-- (GUI/Pages/MNT_MenuPlantillas.xaml, a substate of PlayerUIsHolder with ModType="Extend": it replaces nothing), and
-- from these files, which:
--   1) when the world menu opens OVER A RAISED MOUNT, give it that template (MenuTemplate.lua) and, once open, set the
--      DataContext of MNT_Bloque (an MNT_MenuCtx with the options: MenuOptions.lua); over anything else they give the menu
--      back the template it had (kept in the Tag of the mod's page). The Tag of the menu is not touched (Custom Smart
--      Containers uses it). Replacing the game's PlayerWorldContext state and its WorldContextMenu.xaml page instead would
--      clash with Enhanced World Tooltips (the last one loaded wins), Custom Smart Containers (its option, in every world
--      menu) and Better Context Menu (its look). A template placed in GUI/Library is not found from Lua;
--   2) tell the server which option is clicked.
-- No references are kept.

local Log = MNTCommon.Logger("Menu")
local Shorten = MNTNoesis.Shorten
local GetTypeName = MNTNoesis.GetTypeName
local FindByName = MNTNoesis.FindByName
local GuidOf, ReadProperty, WriteProperty = MNTCommon.GuidOf, MNTCommon.ReadProperty, MNTCommon.WriteProperty

local openingSubscription = nil
local awaitingOpened = false                 -- the opening in progress has not been filled yet
local isOpenedSubscribed = false           -- the Opened event of the menu is already listened to

--- What is under the cursor (several ways: which one the installed Script Extender gives is unknown): uuid or nil
---@return GUIDSTRING? uuid
local function FindUnderCursor()
    local uuid = nil
    local pickingHelper = Ext.UI.GetPickingHelper and Ext.UI.GetPickingHelper(1) or nil
    if pickingHelper == nil then
        Log("cursor: no GetPickingHelper")
        return nil
    end
    --- Looks at one of the fields of the picking helper; the first entity found is the one that counts.
    ---@param label string for the log
    ---@param getter fun(): EntityHandle?
    local function TryEntity(label, getter)
        local ok, entity = pcall(getter)   -- guarded: the shape of the picking helper changes with the Script Extender version; a field it lacks raises an error
        if not ok then
            Log("cursor: %s: ERROR %s", label, Shorten(entity, 100))
            return
        end
        if entity == nil then return end
        local entityUuid = entity.Uuid and entity.Uuid.EntityUuid
        if entityUuid and uuid == nil then uuid = tostring(entityUuid) end
    end
    TryEntity("Inner.Inner[1].Character", function() return pickingHelper.Inner.Inner[1].Character end)
    TryEntity("Inner.Inner[1].GameObject", function() return pickingHelper.Inner.Inner[1].GameObject end)
    TryEntity("Inner.Inner[1].Item", function() return pickingHelper.Inner.Inner[1].Item end)
    TryEntity("Inner.Inner[2].Character", function() return pickingHelper.Inner.Inner[2].Character end)
    return uuid
end

--- Menu already open: the game's options, their data, the mod's own block and the tree.
--- The context is set by hand at every opening (with or without options), never only once: a value set by hand
--- replaces the binding and stays for ever, so a context WITH options left there would show the options over
--- everything the player right-clicks.
---@param menu any
---@param how string for the log
local function FillOptions(menu, how)
    -- MNT_Bloque (title and options) only exists with the mod's template. Without a mount this point is only
    -- reached when the game's template could not be given back: the block is emptied and nothing extra shows
    local ownBlock = FindByName(menu, "MNT_Bloque", 12)
    if ownBlock == nil then
        Log("own XAML: MNT_Bloque is NOT in the menu (%s)", how)
        return
    end
    local context = MNTMenuOptions.BuildContext(MNTMenuOptions.currentHasOptions)
    local ok, err = WriteProperty(ownBlock, "DataContext", context)
    -- the "Equip" fold, closed at every opening
    local equipFold = FindByName(menu, "MNT_Equipar", 14)
    if equipFold ~= nil then
        local okFold, errFold = WriteProperty(equipFold, "IsChecked", false)
        if not okFold then Log("own XAML (%s): the equip fold stays open: %s", how, Shorten(errFold, 100)) end
    end
    if not ok then
        Log("own XAML (%s): options set: %s %s (%s)", how, tostring(ok), Shorten(err or "", 100),
            MNTMenuOptions.currentHasOptions and ("with options, title " .. tostring(context and context.Title)) or "none")
    end
end

--- Fills the menu, once for each opening.
---@param menu any
---@param how string for the log
local function HandleOpened(menu, how)
    if not awaitingOpened then return end
    awaitingOpened = false
    if menu == nil then
        Log("menu already open (%s): not found", how)
        return
    end
    FillOptions(menu, how)
end

--- Listens to the Opened event of the menu, only once.
---@param menu any
local function SubscribeOpened(menu)
    if isOpenedSubscribed then return end
    local ok, subscriptionId = pcall(function()   -- guarded: a method of a Noesis object; if it fails the menu gets no options and the log has to say why
        return menu:Subscribe("Opened", function(openedMenu, _) HandleOpened(openedMenu, "Opened event") end)
    end)
    isOpenedSubscribed = ok
    if not ok then Log("listening to Opened: %s %s", tostring(ok), Shorten(subscriptionId, 100)) end
end

--- A context menu is about to open: gives the world menu the template it needs.
---@param _ any
---@param args any Noesis event arguments
---@return nil
local function OnMenuOpening(_, args)
    local source = ReadProperty(args, "Source")
    local typeName = GetTypeName(source)
    if typeName ~= "ls.LSEntityObject" then return end
    local underCursor = FindUnderCursor()
    -- only over a raised mount; when what is under the cursor is not known, without options
    MNTMenuOptions.currentMount = underCursor ~= nil and MNTMenuOptions.raisedMounts[GuidOf(underCursor)] ~= nil and GuidOf(underCursor) or nil
    local isRaisedMount = MNTMenuOptions.currentMount ~= nil
    MNTMenuOptions.currentHasOptions = isRaisedMount
    local menu = ReadProperty(source, "ContextMenu")
    if menu == nil then
        Log("world menu over %s: no ContextMenu", tostring(underCursor))
        return
    end
    SubscribeOpened(menu)
    if not isRaisedMount then
        -- something else: the menu as without the mod; if the template cannot be given back, the block is emptied when it opens
        awaitingOpened = not MNTMenuTemplate.RestoreTemplate(menu)
        return
    end
    -- the mount: the mod's template, keeping first the one the menu carries (the options, when it opens: FillOptions)
    local page = MNTMenuTemplate.FindPage()
    local template, templateError = MNTMenuTemplate.FindOwnTemplate(page)
    local outcome = "ERROR " .. tostring(templateError)
    if template ~= nil then
        local isSame, isApplied = MNTMenuTemplate.IsOwnTemplate(menu, template)
        if isSame then
            outcome = "already set"
        else
            -- with leftovers of the mod's template nothing is kept: the mod's one could be kept as if it were the game's
            local okKept, keepError = GetTypeName(ReadProperty(page, "Tag")) == "ControlTemplate", "leftovers of the mod's template"
            if not isApplied then okKept, keepError = MNTMenuTemplate.KeepTemplate(menu, page) end
            local okSet, setError = MNTMenuTemplate.SetTemplate(menu, template)
            outcome = (okSet and "set" or ("ERROR " .. Shorten(setError, 100))) .. "; the game's one, "
                .. (okKept and "kept" or ("NOT kept: " .. tostring(keepError)))
        end
        MNTMenuTemplate.ownTemplateMayBeSet = true
    end
    Log("world menu over %s → mount: %s; own template: %s", tostring(underCursor), MNTMenuOptions.raisedMounts[MNTMenuOptions.currentMount].title,
        outcome)
    awaitingOpened = true   -- the options are set when the menu's Opened event arrives (HandleOpened)
end

--- Starts listening to the menus that open, once for each interface root.
---@return nil
local function InstallHook()
    if openingSubscription ~= nil then return end
    local root = Ext.UI.GetRoot()
    if root == nil then return Log("cannot listen for the menu opening: the interface has no root yet") end
    -- guarded: a method of a Noesis object; if it fails the mount gets no menu and the log has to say why
    local ok, id = pcall(function() return root:Subscribe("ContextMenuOpening", OnMenuOpening) end)
    if ok then
        openingSubscription = id
    else
        Log("cannot listen for the menu opening: %s", tostring(id))
    end
end

MNTNet.RaisingState:SetHandler(function(state)   -- from Server/Raising/Raising.lua
    MNTMenuOptions.raisedMounts = {}
    local count = 0
    for guid, mountState in pairs(state) do
        if type(mountState) == "table" then
            MNTMenuOptions.raisedMounts[GuidOf(guid)] = { title = tostring(mountState.title), equipment = type(mountState.equipment) == "table" and mountState.equipment or {} }
            count = count + 1
            local worn = {}
            for piece, isWorn in pairs(MNTMenuOptions.raisedMounts[GuidOf(guid)].equipment) do if isWorn then worn[#worn + 1] = piece end end
            Log("raised mount %s: %s (wears: %s)", guid, tostring(mountState.title), #worn > 0 and table.concat(worn, ", ") or "nothing")
        end
    end
    -- the Noesis root, from a deferred context (the Script Extender warns that from the global one the game can hang)
    if count > 0 then
        if Ext.UI.Defer then Ext.UI.Defer(InstallHook) else InstallHook() end
    end
end)

Ext.Events.GameStateChanged:Subscribe(function(event)
    if event.FromState == Ext.Enums.ClientGameState.Running then
        openingSubscription = nil          -- the root of the interface changes: the hook is installed again with the next state message
        isOpenedSubscribed = false
        MNTMenuTemplate.ownTemplateMayBeSet = true    -- whether the interface is rebuilt is not known: it is looked at when the menu opens
    end
end)
