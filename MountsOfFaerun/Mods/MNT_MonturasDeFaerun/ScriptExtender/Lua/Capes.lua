-- Monturas de Faerûn, servidor y cliente: registro de las monturas con «dos capas» (herramientas/capes.py; pruebas 236-241; con la 243,
-- todas las monturas y cuerpos, también volando). Las acciones son las animaciones del juego y el programa de animación pone encima la
-- montura y las piernas; con el arma desenfundada, la guardia del juego sobre nuestras animaciones (D59). Aquí solo se lee lo que marca
-- ese programa, para el registro:
--   Pes: cuánto «juego» hay en el jinete (1 = acción del juego, 0 = animación nuestra); Llop: lo mismo en la montura;
--   Guarda: cuánta guardia del juego lleva encima el jinete (1 = arma desenfundada sobre una animación nuestra);
--   Tronc: peso del giro del tronco (0,5; 1 con arco o ballesta); puntas de la rienda: distancia entre las dos (~4 cm).
-- Al subir (a los 3 y 6 s) y en cada acción de quien va montado. Monturas sin capas: nada. Sin sondeos: avisos y temporizadores de una vez.
local CANAL = "MNT_Capes_Leer"
local LECTURAS = { 400, 800, 1200, 1800, 2600 }   -- ms después de una acción

local function Aviso(texto, ...)
    Ext.Utils.Print(string.format("[Monturas] [%d ms] Capas (%s): ", math.floor(Ext.Utils.MonotonicTime()), Ext.IsServer() and "servidor" or "cliente")
        .. string.format(texto, ...))
end

if Ext.IsServer() then
    local function M() return Mods and Mods.MNT_MonturasDeFaerun end
    local function Leer(guid, que, lecturas)
        pcall(Ext.Net.BroadcastMessage, CANAL, Ext.Json.Stringify({ guid = guid, que = que, lecturas = lecturas }))
    end
    Ext.Osiris.RegisterListener("UsingSpell", 5, "after", function(lanzador, hechizo, _, _, _)
        local guid = string.sub(lanzador, -36)
        local ok, plaza = pcall(function() return M().PlazaDe(guid) end)
        if ok and plaza then Leer(guid, hechizo, LECTURAS) end
    end)
    M().Suscribir("Montado", function(personaje, montura, _)
        Leer(string.sub(personaje, -36), "recién montado en " .. tostring(montura), { 3000, 6000 })
    end)
else
    local function Valor(inst, t)
        local v = inst.Variables[t.Index + 1]
        if type(v) == "userdata" then v = v.Value end
        return v
    end
    local function Leer(guid)
        local e = Ext.Entity.Get(guid)
        local ab = e and e.AnimationBlueprint
        local inst = ab and ab.Instance
        if inst == nil then return nil end
        local partes, puntas = {}, {}
        for _, t in pairs((inst.Parent or ab.Blueprint).Variables) do
            if t.Name == "MNT_CapesPes" or t.Name == "MNT_CapesLlop" or t.Name == "MNT_CapesTronc" or t.Name == "MNT_CapesGuarda" then
                partes[#partes + 1] = string.format("%s=%.5f", string.sub(t.Name, 10), tonumber(Valor(inst, t)) or -1)
            elseif t.Name == "MNT_Capes_MNT_Regna_E_07" or t.Name == "MNT_Capes_MNT_Regna_D_07" then
                puntas[#puntas + 1] = Valor(inst, t)
            end
        end
        if #partes == 0 then return nil end
        local a, b = puntas[1], puntas[2]
        if a and b then
            local dx, dy, dz = a[1] - b[1], a[2] - b[2], a[3] - b[3]
            partes[#partes + 1] = string.format("puntas rienda a %.0f cm", 100 * math.sqrt(dx * dx + dy * dy + dz * dz))
        end
        return table.concat(partes, " ")
    end
    Ext.RegisterNetListener(CANAL, function(_, carga)
        local ok, d = pcall(Ext.Json.Parse, carga)
        if not ok or type(d) ~= "table" then return end
        local lineas, n, nulas = {}, #d.lecturas, 0
        for _, ms in ipairs(d.lecturas) do
            Ext.Timer.WaitFor(ms, function()
                local bien, t = pcall(Leer, d.guid)
                if bien and t == nil then nulas = nulas + 1 end
                lineas[#lineas + 1] = ms .. " ms: " .. (bien and tostring(t) or ("ERROR " .. tostring(t)))
                if #lineas == n and nulas < n then Aviso("%s %s: %s", d.guid, d.que, table.concat(lineas, "; ")) end
            end)
        end
    end)
end
