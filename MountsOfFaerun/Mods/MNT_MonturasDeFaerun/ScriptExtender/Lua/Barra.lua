-- Monturas de Faerûn: pone el contenedor «Monturas» en la barra de acciones del personaje, en las primeras casillas libres de la
-- primera barra, para no tener que arrastrarlos. Componente HotbarContainer del Script Extender (Containers →
-- "DefaultBarContainer" → barras con Elements {Slot, SpellId}); el SpellId se copia del libro de conjuros (SpellBook).
-- Lo llama Montura.lua al dar el contenedor; a mano: !mnt_barra (pone el contenedor) y !mnt_barra info.
MNTBarra = {}

local CONTENEDOR = "DefaultBarContainer"

local function Aviso(texto, ...)
    Ext.Utils.Print("[Monturas] Barra: " .. string.format(texto, ...))
end

-- SpellId del conjuro en el libro de conjuros del personaje (nil si aún no está).
local function IdDelLibro(entidad, hechizo)
    for _, s in pairs(entidad.SpellBook.Spells) do
        if s.Id.Prototype == hechizo then
            return s.Id
        end
    end
    return nil
end

local function Barras(entidad)
    local hb = entidad.HotbarContainer
    if hb == nil then
        return nil, "el personaje no tiene HotbarContainer"
    end
    local barras = hb.Containers[CONTENEDOR]
    if barras == nil then
        return nil, "no hay " .. CONTENEDOR
    end
    return barras
end

function MNTBarra.Poner(personaje, hechizos)
    local ok, err = pcall(function()
        local entidad = Ext.Entity.Get(personaje)
        local barras, motivo = Barras(entidad)
        if barras == nil then
            Aviso("no se puede (%s)", motivo)
            return
        end
        local ya, usadas = {}, {}
        for _, barra in pairs(barras) do
            for _, el in pairs(barra.Elements) do
                if el.SpellId ~= nil and el.SpellId.Prototype ~= "" then
                    ya[el.SpellId.Prototype] = true
                end
            end
        end
        local barra = barras[1]
        for _, el in pairs(barra.Elements) do
            usadas[el.Slot] = true
        end
        local puestos, faltan = {}, {}
        local casilla = 0
        for _, hechizo in ipairs(hechizos) do
            if not ya[hechizo] then
                local id = IdDelLibro(entidad, hechizo)
                if id == nil then
                    table.insert(faltan, hechizo)
                else
                    while usadas[casilla] do
                        casilla = casilla + 1
                    end
                    barra.Elements[#barra.Elements + 1] = {
                        Slot = casilla, IsNew = false, Passive = "",
                        SpellId = { Prototype = id.Prototype, OriginatorPrototype = id.OriginatorPrototype,
                                    ProgressionSource = id.ProgressionSource, Source = id.Source, SourceType = id.SourceType },
                    }
                    usadas[casilla] = true
                    table.insert(puestos, hechizo .. "→" .. casilla)
                end
            end
        end
        if #puestos > 0 then
            entidad:Replicate("HotbarContainer")
        end
        Aviso("puestos {%s}; sin estar en el libro de conjuros {%s}", table.concat(puestos, ", "), table.concat(faltan, ", "))
    end)
    if not ok then
        Aviso("ERROR: %s", tostring(err))
    end
end

-- Vuelo (Vuelo.lua): «de» en la barra se cambia por «a» en la misma casilla; si no está, «a» a la primera libre
function MNTBarra.Cambiar(personaje, de, a)
    local ok, err = pcall(function()
        local entidad = Ext.Entity.Get(personaje)
        local barras, motivo = Barras(entidad)
        if barras == nil then
            Aviso("cambiar %s → %s: no se puede (%s)", de, a, motivo)
            return
        end
        local id = IdDelLibro(entidad, a)
        if id == nil then
            Aviso("cambiar %s → %s: %s aún no está en el libro de conjuros", de, a, a)
            return
        end
        for i, barra in pairs(barras) do
            for _, el in pairs(barra.Elements) do
                if el.SpellId ~= nil and el.SpellId.Prototype == de then
                    el.SpellId = { Prototype = id.Prototype, OriginatorPrototype = id.OriginatorPrototype,
                                   ProgressionSource = id.ProgressionSource, Source = id.Source, SourceType = id.SourceType }
                    entidad:Replicate("HotbarContainer")
                    Aviso("cambiar: %s → %s en la barra %s, casilla %s", de, a, tostring(i), tostring(el.Slot))
                    return
                end
            end
        end
        Aviso("cambiar: %s no está en la barra; %s a la primera casilla libre", de, a)
        MNTBarra.Poner(personaje, { a })
    end)
    if not ok then
        Aviso("ERROR al cambiar %s → %s: %s", de, a, tostring(err))
    end
end

local function Info(personaje)
    local ok, err = pcall(function()
        local entidad = Ext.Entity.Get(personaje)
        local hb = entidad.HotbarContainer
        if hb == nil then
            Aviso("sin HotbarContainer")
            return
        end
        Aviso("contenedor activo: %s", tostring(hb.ActiveContainer))
        for nombre, barras in pairs(hb.Containers) do
            for i, barra in pairs(barras) do
                local elementos = {}
                for _, el in pairs(barra.Elements) do
                    table.insert(elementos, tostring(el.Slot) .. ":" .. tostring(el.SpellId and el.SpellId.Prototype or "?"))
                end
                Aviso("%s[%s] índice %s: %d elementos {%s}", tostring(nombre), tostring(i), tostring(barra.Index),
                    #elementos, table.concat(elementos, ", "))
            end
        end
    end)
    if not ok then
        Aviso("ERROR: %s", tostring(err))
    end
end

Ext.RegisterConsoleCommand("mnt_barra", function(_, que)
    local personaje = Osi.GetHostCharacter()
    if que == "info" then
        Info(personaje)
    else
        MNTBarra.Poner(personaje, { MonturasDatos.Contenedor })
    end
end)
