-- Mounts of Faerûn: texts for the player in the language of the game. Each text has its handle in the localisation
-- file (herramientas/textos_lua.py -> Data/TextData.lua); here it is asked for with Ext.Loca.GetTranslatedString.
-- Server and client. It writes nothing to the log: whoever shows the text already logs it.
MNTText = {}

--- Text for the player, in the language of the game.
---@param key string key of MNTTextData
---@param ... any values for its placeholders
---@return string text the key itself when the game gives no text for it (a build error: it shows up on screen)
function MNTText.Get(key, ...)
    local handle = MNTTextData.handles[key]
    local text = handle and Ext.Loca.GetTranslatedString(handle) or ""
    if text == "" then text = key end
    if select("#", ...) > 0 then
        -- guarded: the text comes from the localisation file, which a translation mod can replace with other placeholders
        local ok, formatted = MNTCommon.Try("text " .. tostring(key), string.format, text, ...)
        if ok then text = formatted end
    end
    return text
end
