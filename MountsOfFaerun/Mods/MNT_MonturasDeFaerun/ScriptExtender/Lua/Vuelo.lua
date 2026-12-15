-- Monturas de Faerûn: vuelo (fase 1; el usuario, 2026-12-12: grifo con la armadura y dragones). Mecánica de stats (cria.py:
-- MNT_Volar, MNT_Aterrar, MNT_EN_TIERRA, MNT_VOLANDO). Aquí, solo dos cosas que los stats no pueden hacer:
-- 1) el registro de cada cambio (quién, qué estado, movimiento, salto y vuelo a un punto);
-- 2) que Aterrar ocupe la casilla de Volar en la barra (y al revés), y el vuelo a un punto la de al lado.
-- Los dragones (fase 2) tienen los suyos (V.Dragon: MNT_Volar_Dragon, MNT_VOLANDO_DRAGON...), con las animaciones del
-- dragón esqueleto y el juego de animaciones de vuelo, y sin el vuelo a un punto del juego (vuelan con el suyo,
-- MNT_<Dragón>_Target_Fly_Dragon: prueba 216, eran dos habilidades iguales); el resto es igual.
local V = CriaDatos.Vuelo
local PARES = { { Tierra = V.Tierra, Volando = V.Volando, Volar = V.Volar, Aterrar = V.Aterrar, Punto = V.Punto, nombre = "" },
                { Tierra = V.Dragon.Tierra, Volando = V.Dragon.Volando, Volar = V.Dragon.Volar, Aterrar = V.Dragon.Aterrar,
                  nombre = " (dragón)" } }
local DE_VUELO_FIJOS = { [V.Punto] = true, ["Projectile_Jump"] = true }
for _, P in ipairs(PARES) do DE_VUELO_FIJOS[P.Volar] = true; DE_VUELO_FIJOS[P.Aterrar] = true end
-- también el vuelo propio de los dragones (MNT_DragonRojo_Target_Fly_Dragon, MNT_DragonMuertoViviente_Target_Fly_Dragon_Skeletal;
-- el patrón con $ dejaba fuera el del esqueleto: prueba 217)
local DE_VUELO = setmetatable({}, { __index = function(_, h)
    return DE_VUELO_FIJOS[h] or (type(h) == "string" and string.find(h, "_Target_Fly_Dragon", 1, true) ~= nil) or nil
end })

-- El par (grifo o dragón) de un estado de vuelo, y si es el de volar
local function ParDe(estado)
    for _, P in ipairs(PARES) do
        if estado == P.Volando then return P, true end
        if estado == P.Tierra then return P, false end
    end
end

local function Aviso(texto, ...)
    Ext.Utils.Print("[Monturas] Vuelo: " .. string.format(texto, ...))
end

local function Id(x)
    return x and (string.match(x, "%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$") or x) or nil
end

-- Movimiento (actual/máximo) y si tiene el recurso que deja el salto en gris
local function Estado(personaje)
    local ok, texto = pcall(function()
        local e = Ext.Entity.Get(personaje)
        local mov, sin = "-", "no"
        for uuid, lista in pairs(e.ActionResources.Resources) do
            local def = Ext.StaticData.Get(uuid, "ActionResource")
            if def and def.Name == "Movement" then
                mov = string.format("%.1f/%.1f", lista[1].Amount, lista[1].MaxAmount)
            elseif def and def.Name == V.SinSalto then
                sin = string.format("%s/%s", tostring(lista[1].Amount), tostring(lista[1].MaxAmount))
            end
        end
        local libro = {}
        for _, s in pairs(e.SpellBook.Spells) do
            local p = s.Id.Prototype
            if DE_VUELO[p] then libro[#libro + 1] = p end
        end
        table.sort(libro)
        return string.format("movimiento %s; recurso %s: %s; en el libro {%s}", mov, V.SinSalto, sin, table.concat(libro, ", "))
    end)
    return ok and texto or ("? " .. tostring(texto))
end

Ext.Osiris.RegisterListener("StatusApplied", 4, "after", function(objeto, estado, causa, _)
    local P, vuela = ParDe(estado)
    if not P then return end
    local p = Id(objeto)
    Aviso("%s%s: %s (causa %s); %s", vuela and "DESPEGA" or "en tierra", P.nombre, p, tostring(causa), Estado(p))
    -- el UnlockSpell del estado llega al libro de conjuros un momento después: una sola espera, no un sondeo
    Ext.Timer.WaitFor(400, function()
        if vuela then
            MNTBarra.Cambiar(p, P.Volar, P.Aterrar)
            if P.Punto then MNTBarra.Poner(p, { P.Punto }) end
        else
            MNTBarra.Cambiar(p, P.Aterrar, P.Volar)
        end
        Aviso("%s%s, 0,4 s después: %s", vuela and "volando" or "en tierra", P.nombre, Estado(p))
    end)
end)

Ext.Osiris.RegisterListener("StatusRemoved", 4, "after", function(objeto, estado, causa, _)
    if not ParDe(estado) then return end
    Aviso("se quita %s a %s (causa %s)", estado, Id(objeto), tostring(causa))
end)

-- Cada intento de saltar o volar a un punto mientras vuela, y los dos hechizos
Ext.Osiris.RegisterListener("CastedSpell", 5, "after", function(quien, hechizo, _, _, _)
    if DE_VUELO[hechizo] then
        local p = Id(quien)
        local vuela = false
        for _, P in ipairs(PARES) do
            local okV, v = pcall(Osi.HasActiveStatus, p, P.Volando)
            if okV and v == 1 then vuela = true end
        end
        Aviso("%s lanza %s (%s); %s", p, hechizo, vuela and "volando" or "en tierra", Estado(p))
    end
end)
