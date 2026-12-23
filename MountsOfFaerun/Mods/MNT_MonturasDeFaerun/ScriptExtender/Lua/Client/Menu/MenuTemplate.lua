-- Mounts of Faerûn, client: the look of the world menu. Over a raised mount it carries the mod's template; over anything else,
-- the one it had.
MNTMenuTemplate = {}

local Log = MNTCommon.Logger("Menu")
local Shorten = MNTNoesis.Shorten
local GetTypeName = MNTNoesis.GetTypeName
local FindByName = MNTNoesis.FindByName
local ReadProperty, WriteProperty = MNTCommon.ReadProperty, MNTCommon.WriteProperty

local TEMPLATE_NAME = "MNT_MenuMontura"   -- menu template over the mount (resource of the page MNT_MenuPlantillas.xaml)
MNTMenuTemplate.ownTemplateMayBeSet = true          -- the world menu may carry the mod's template (unknown at the start: it is looked at)

-- The mod's template is used only over the mount. Noesis references do not last between events: the template and the
-- menu are looked up every time.

local PAGE_NAME = "MNT_MenuPlantillas"   -- invisible page that holds the template (GUI/Pages/MNT_MenuPlantillas.xaml)
--- The mod's page, where the template is kept.
---@return any page
function MNTMenuTemplate.FindPage()
    local root = Ext.UI.GetRoot()
    return root ~= nil and FindByName(root, PAGE_NAME, 10) or nil
end

--- The mod's template, from the resources of its page (when it is missing Noesis returns an UnsetValue, which is not
--- nil: the type is looked at). A template placed in GUI/Library is not found this way.
---@param page any
---@return any template
---@return string? reason why there is none
function MNTMenuTemplate.FindOwnTemplate(page)
    if page == nil then return nil, "missing page " .. PAGE_NAME end
    -- guarded: a method of a Noesis object, found a moment ago and possibly expired
    local ok, resource = pcall(function() return page:Resource(TEMPLATE_NAME, true) end)
    if ok and resource ~= nil and GetTypeName(resource) == "ControlTemplate" then return resource end
    return nil, "cannot find " .. TEMPLATE_NAME .. ": " .. (ok and GetTypeName(resource) or Shorten(resource, 80))
end

--- Does the menu carry the mod's template? Two signs: it is the same one (by its address) and it is already applied (it
--- has MNT_Bloque; that may be left over when the game's one was given back and the menu has not been drawn again)
---@param menu any
---@param ownTemplate any
---@return boolean isSame
---@return boolean isApplied
function MNTMenuTemplate.IsOwnTemplate(menu, ownTemplate)
    local current = ReadProperty(menu, "Template")
    local isSame = current ~= nil and ownTemplate ~= nil and tostring(current) == tostring(ownTemplate)
    return isSame, FindByName(menu, "MNT_Bloque", 12) ~= nil
end

--- Gives the menu another template.
---@param menu any
---@param template any
---@return boolean ok
---@return string? problem
function MNTMenuTemplate.SetTemplate(menu, template)
    local ok, err = WriteProperty(menu, "Template", template)
    -- guarded: second way of writing the same Noesis property, for the Script Extender versions where the first one is refused
    if not ok then ok, err = pcall(function() menu:SetProperty("Template", template) end) end
    return ok, err
end

--- Keeps the template the menu carries (the game's one or another mod's: Better Context Menu, Custom Smart Containers)
--- before setting the mod's one. In the Tag of the mod's page, not in Lua: Noesis references do not last between events.
---@param menu any
---@param page any
---@return boolean kept
---@return string? detail for the log
function MNTMenuTemplate.KeepTemplate(menu, page)
    local current = ReadProperty(menu, "Template")
    if current == nil or GetTypeName(current) ~= "ControlTemplate" then return false, "the menu gives " .. GetTypeName(current) end
    local ok, err = WriteProperty(page, "Tag", current)
    if not ok then return false, Shorten(err, 100) end
    local readBack = ReadProperty(page, "Tag")
    return GetTypeName(readBack) == "ControlTemplate", "read back: " .. GetTypeName(readBack)
end

--- Leaves the menu as it was without this mod: the kept template (looking for it in the style of the menu or by the key
--- BaseContextMenu does not find it). Only when it opens over something else, never when it closes: Closed arrives
--- before the command of the clicked button, and removing the template there would leave the click without effect. The
--- Tag of the menu is not touched (Custom Smart Containers uses it). Returns whether the mod's template is gone.
---@param menu any
---@return boolean isGone
function MNTMenuTemplate.RestoreTemplate(menu)
    if not MNTMenuTemplate.ownTemplateMayBeSet then return true end
    local page = MNTMenuTemplate.FindPage()
    local isSame, isApplied = MNTMenuTemplate.IsOwnTemplate(menu, (MNTMenuTemplate.FindOwnTemplate(page)))
    if not isSame and not isApplied then
        MNTMenuTemplate.ownTemplateMayBeSet = false
        return true
    end
    local original = page ~= nil and ReadProperty(page, "Tag") or nil
    ---@type boolean, string?
    local ok, err = false, "none was kept (" .. GetTypeName(original) .. ")"
    if original ~= nil and GetTypeName(original) == "ControlTemplate" then ok, err = MNTMenuTemplate.SetTemplate(menu, original) end
    if ok then MNTMenuTemplate.ownTemplateMayBeSet = false end
    Log("game template given back: %s", ok and "fine" or ("ERROR " .. Shorten(err, 120) .. "; the block is emptied"))
    return ok
end
