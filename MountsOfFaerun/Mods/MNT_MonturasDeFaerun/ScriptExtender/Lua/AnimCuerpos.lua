-- Monturas de Faerûn (servidor y cliente; del mod de proves): animaciones propias de acariciar y dar de comer para los cuerpos pequeños
-- (gnomo, enano, mediano; el usuario: «amb prou feines fa un gest, l'animació acaba de cop»). Son las del humano pasadas
-- al esqueleto de cada cuerpo (herramientas/anim_cuerpos.py y gr2_retarget; recursos AnimationBank del mod, datos en
-- AnimCuerposDatos.lua).
-- Por qué con Lua: Osi.PlayAnimation(personaje, "nombre_<MapKey>") busca la clave (MapKey) en los juegos de animación
-- de la cascada del visual del personaje (AnimationWaterfall; así lo hacen todas las llamadas de los goals del juego:
-- 52 de 52 son claves de un juego, ninguna un recurso). Un juego del juego no se puede ampliar desde un mod sin
-- sustituirlo entero (miles de claves; chocaría con cualquier otro mod o parche), y la cascada es del visual base del
-- juego. Por eso se enlaza cada clave nueva en el primer juego de la cascada del cuerpo (GNO_M_Base…), en memoria, como
-- hace el mod BG3 Animation Framework (AnimationSet:AddLink). Se hace en el servidor y en el cliente, al cargar la
-- partida y antes de cada animación (sin sondeos). Todo al registro, «[Monturas] AnimCuerpos».
MNTAnimCuerpos = {}

local listo = {}      -- [cuerpo] = true cuando sus claves están enlazadas y sus recursos existen

local function Aviso(texto, ...)
    Ext.Utils.Print("[Monturas] AnimCuerpos (" .. (Ext.IsServer() and "servidor" or "cliente") .. "): "
        .. string.format(texto, ...))
end

-- Enlaza las claves del cuerpo en su juego; true si quedan todas (y sus recursos existen). Una vez enlazadas, solo
-- comprueba que siguen (el juego podría recargar los recursos).
function MNTAnimCuerpos.Enlazar(cuerpo)
    local d = MNTAnimCuerposDatos and MNTAnimCuerposDatos[cuerpo]
    if not d then return false end
    local ok, res = pcall(function()
        local juego = Ext.Resource.Get(d.juego, "AnimationSet")
        if not juego then return "no se encuentra el juego de animación " .. d.juego end
        local sub = juego.AnimationBank.AnimationSubSets[""]
        if not sub then return "el juego " .. d.juego .. " no tiene el subconjunto por defecto" end
        local nuevas, hechas = {}, 0
        for nombre, a in pairs(d.anims) do
            if not Ext.Resource.Get(a.recurso, "Animation") then
                return "no se encuentra el recurso " .. a.recurso .. " (" .. nombre .. "): ¿falta el banco del mod?"
            end
            local actual = sub.Animation[a.clave]
            if not actual or actual.ID ~= a.recurso then
                local okE = pcall(function() sub.Animation[a.clave] = { ID = a.recurso, flags = {} } end)
                if not okE then sub.Animation[a.clave] = { ID = a.recurso } end
                table.insert(nuevas, nombre)
            end
            local x = sub.Animation[a.clave]
            if not x or x.ID ~= a.recurso then return "no se ha podido enlazar " .. nombre end
            hechas = hechas + 1
        end
        return { hechas = hechas, nuevas = nuevas }
    end)
    if ok and type(res) == "table" then
        if #res.nuevas > 0 or not listo[cuerpo] then
            Aviso("%s: %d claves en el juego %s (enlazadas ahora: %s)", cuerpo, res.hechas, d.juego,
                #res.nuevas > 0 and table.concat(res.nuevas, ", ") or "ninguna, ya estaban")
        end
        listo[cuerpo] = true
        return true
    end
    Aviso("%s: ERROR %s", cuerpo, tostring(res))
    listo[cuerpo] = false
    return false
end

function MNTAnimCuerpos.EnlazarTodos(motivo)
    local n, total = 0, 0
    for cuerpo in pairs(MNTAnimCuerposDatos or {}) do
        total = total + 1
        if MNTAnimCuerpos.Enlazar(cuerpo) then n = n + 1 end
    end
    Aviso("%s: %d de %d cuerpos con sus animaciones", motivo, n, total)
end

Ext.Events.SessionLoaded:Subscribe(function() MNTAnimCuerpos.EnlazarTodos("partida cargada") end)
Ext.Events.ResetCompleted:Subscribe(function() MNTAnimCuerpos.EnlazarTodos("reset") end)
