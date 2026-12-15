-- Monturas de Faerûn, cliente: subir y bajar con animación (SubirBajar.lua, prueba 235). Avisos del servidor:
--   { personaje, que, sitio, giro }, justo antes de poner o quitar el estado: en el fotograma en que se ve el modelo nuevo
--     (VisualChangedEvent con otro recurso) lo pone en su sitio y avisa; al subir, además, lo dibuja minúsculo hasta «mostrar»;
--   { mostrar, escala, ms }: la animación ya ha empezado, se enseña (y se apunta por dónde va el jinete, en instantes fijos);
--   { poner, sitio, giro }: sitio exacto, el mismo que el servidor acaba de escribir;
--   { mirar, personaje, escena }: ¿se sigue dibujando la suelta escondida?
-- Por fotogramas (Ext.Events.Tick) solo mientras no se enseña: es dibujo, no una comprobación. Todo se quita solo.
local CANAL = "MNT_SubirBajar"
local OCULTO_MAX = 1500      -- ms: pase lo que pase, se enseña
local MEDIDAS = { 50, 300, 700, 1200, 1800, 2500, 3300, 4500, 6000 }   -- ms desde que se enseña
local ocultos = {}           -- [guid] = { escala }

local function Escribir(texto, ...)
    Ext.Utils.Print(string.format("[Monturas] [%d ms] Subir y bajar (cliente): ", math.floor(Ext.Utils.MonotonicTime()))
        .. string.format(texto, ...))
end

local function Prop(o, ...)
    for _, n in ipairs({ ... }) do
        local ok, v = pcall(function() return o[n] end)
        if not ok or v == nil then return nil end
        o = v
    end
    return o
end

local function Recurso(e)
    local r = Prop(e, "Visual", "Visual", "VisualResource")
    return tostring(Prop(r, "Guid") or Prop(r, "Template") or "?")
end

local function Poner(guid, sitio, giro)
    local e = Ext.Entity.Get(guid)
    if e == nil then return "no está" end
    local ok, err = pcall(function()
        e.Transform.Transform.Translate = sitio
        e.Transform.Transform.RotationQuat = giro
        local v = e.Visual and e.Visual.Visual
        if v then
            v:SetWorldTranslate(sitio)
            v:SetWorldRotate(giro)
        end
    end)
    return ok and "en su sitio" or "ERROR " .. tostring(err)
end

local function Tamano(e, n)
    e.Transform.Transform.Scale = { n, n, n }
    local v = e.Visual and e.Visual.Visual
    if v then v:SetWorldScale({ n, n, n }) end
end

local function Ocultar(guid)
    local e = Ext.Entity.Get(guid)
    local escala = Prop(e, "Transform", "Transform", "Scale", 1)
    local o = { escala = type(escala) == "number" and escala > 0.1 and escala or 1 }
    ocultos[guid] = o
    local t0, id = Ext.Utils.MonotonicTime(), nil
    pcall(Tamano, e, 0.01)
    id = Ext.Events.Tick:Subscribe(function()
        local ms = Ext.Utils.MonotonicTime() - t0
        local ok, err = true, nil
        if ocultos[guid] == o and not o.fin and ms < OCULTO_MAX then ok, err = pcall(Tamano, e, 0.01) else o.fin = true end
        if o.fin or not ok then
            Ext.Events.Tick:Unsubscribe(id)
            pcall(Tamano, e, o.escala)
            if ocultos[guid] == o then ocultos[guid] = nil end
            Escribir("%s: se enseña a los %d ms, tamaño %.2f%s", guid, math.floor(ms), o.escala, err and (" ERROR " .. tostring(err)) or
                ms >= OCULTO_MAX and " (tiempo agotado)" or "")
        end
    end)
end

-- Centro de cada pieza dibujada respecto al sitio del personaje: dice si el jinete se mueve de verdad con la animación
local function Piezas(guid)
    local e = Ext.Entity.Get(guid)
    local t = {}
    local ok, err = pcall(function()
        local s = e.Transform.Transform.Translate
        for i, a in ipairs(e.Visual.Visual.Attachments) do
            local v = a.Visual
            local n = tostring(Prop(v, "VisualResource", "SourceFile") or i):match("([^/\\]+)%.%w+$") or tostring(i)
            local o = v and v.ObjectDescs and v.ObjectDescs[1]
            local c = o and o.Renderable.WorldBound
            if c then
                t[#t + 1] = string.format("%s %.2f/%.2f/%.2f", n, (c.Min[1] + c.Max[1]) / 2 - s[1], (c.Min[2] + c.Max[2]) / 2 - s[2],
                    (c.Min[3] + c.Max[3]) / 2 - s[3])
            end
        end
    end)
    return (ok and "" or "ERROR " .. tostring(err) .. " ") .. table.concat(t, ", ")
end

local function Cambio(d)
    local e = Ext.Entity.Get(d.personaje)
    if e == nil then return end
    local t0, antes, sub, hecho = Ext.Utils.MonotonicTime(), Recurso(e), nil, false
    local ok, res = pcall(Ext.Entity.OnCreate, "VisualChangedEvent", function()
        local ahora = Recurso(e)
        if hecho or ahora == antes then return end
        hecho = true
        local ms = math.floor(Ext.Utils.MonotonicTime() - t0)
        if d.que == "subir" then Ocultar(d.personaje) end
        local como = Poner(d.personaje, d.sitio, d.giro)
        Ext.Net.PostMessageToServer(CANAL, Ext.Json.Stringify({ personaje = d.personaje, que = d.que, ms = ms }))
        Escribir("%s, %s: modelo nuevo a los %d ms, %s", d.personaje, d.que, ms, como)
    end, e)
    if ok then sub = res else Escribir("VisualChangedEvent: ERROR %s", tostring(res)) end
    Ext.Timer.WaitFor(4500, function()
        if sub then pcall(Ext.Entity.Unsubscribe, sub) end
        if not hecho then Escribir("%s, %s: no se ha visto el cambio de modelo (%s → %s)", d.personaje, d.que, antes, Recurso(e)) end
    end)
end

Ext.RegisterNetListener(CANAL, function(_, carga)
    local ok, err = pcall(function()
        local d = Ext.Json.Parse(carga)
        if d.poner then
            Poner(d.poner, d.sitio, d.giro)
        elseif d.mostrar then
            local o = ocultos[d.mostrar]
            if o then o.escala, o.fin = d.escala, true end
            for _, ms in ipairs(d.ms and MEDIDAS or {}) do
                if ms < d.ms + 600 then
                    Ext.Timer.WaitFor(ms, function() Escribir("%s subiendo, a los %d ms: %s", d.mostrar, ms, Piezas(d.mostrar)) end)
                end
            end
        elseif d.mirar then
            local e = Ext.Entity.Get(d.mirar)
            local v = Prop(e, "Visual", "Visual")
            Escribir("suelta %s con %s montado: %s (en escena según el servidor: %s)", d.mirar, d.personaje,
                e == nil and "ya no está en el cliente" or v == nil and "sin modelo" or "SE SIGUE DIBUJANDO", tostring(d.escena))
            if v then
                Ext.Net.PostMessageToServer(CANAL, Ext.Json.Stringify({ seVe = true, suelta = d.mirar, escena = d.escena }))
            end
        elseif d.personaje then
            Cambio(d)
            if d.que == "bajar" then   -- sin el gesto de fin de transformación (Recuperar.lua, 238)
                local bien, mal = pcall(function() Recuperar.Bajar(d.personaje, d.grupo) end)
                if not bien then Escribir("Recuperar: ERROR %s", tostring(mal)) end
            end
        end
    end)
    if not ok then Escribir("ERROR %s", tostring(err)) end
end)
