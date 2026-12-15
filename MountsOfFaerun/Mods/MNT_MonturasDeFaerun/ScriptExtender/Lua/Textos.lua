-- Monturas de Faerûn: textos para el jugador en el idioma del juego (l'usuari, 2026-12-15: «Tradueix els textos a
-- l'anglès»). Cada texto tiene su handle en el .loca (herramientas/textos_lua.py → TextosDatos.lua); aquí se pide con
-- Ext.Loca.GetTranslatedString. Si el juego no lo da (handle desconocido), el texto castellano de TextosDatos.lua.
-- Servidor y cliente. Sin registro propio: lo que se enseña ya lo apunta quien llama.
MNTTexto = {}

function MNTTexto.T(clave, ...)
    local d = MNTTextosDatos
    local h = d.handles[clave]
    local s = nil
    if h then
        local ok, r = pcall(Ext.Loca.GetTranslatedString, h)
        if ok and type(r) == "string" and r ~= "" then s = r end
    end
    s = s or d.es[clave] or clave
    if select("#", ...) > 0 then
        local ok, r = pcall(string.format, s, ...)
        if ok then s = r end
    end
    return s
end
