-- Mounts of Faerûn, server and client: functions that several files use. Loaded first.
MNTCommon = {}

--- GUID without the name in front ("Elves_…_fd3db157-…" -> "fd3db157-…")
---@generic T: string?
---@param guid T GUID, with or without the name in front
---@return T id nil when it is not a text
function MNTCommon.GuidOf(guid)
    return type(guid) == "string" and string.sub(guid, -36) or nil
end

--- Log function with its own prefix: Logger("Story") writes "[Mounts] Story: …"; with withTime, the time in ms in
--- front ("[Mounts] [123 ms] Story: …")
---@param prefix string? nil or empty: no prefix of its own
---@param withTime boolean?
---@return fun(text: any, ...: any) log text is a string.format pattern when there are more arguments
function MNTCommon.Logger(prefix, withTime)
    local heading = prefix ~= nil and prefix ~= "" and (prefix .. ": ") or ""
    return function(text, ...)
        local line = select("#", ...) > 0 and string.format(text, ...) or tostring(text)
        if withTime then
            Ext.Utils.Print(string.format("[Mounts] [%d ms] ", math.floor(Ext.Timer.MonotonicTime())) .. heading .. line)
        else
            Ext.Utils.Print("[Mounts] " .. heading .. line)
        end
    end
end

local Log = MNTCommon.Logger("")

--- Calls action with protection and, when it fails, writes it to the log (never silently). Returns what pcall returns.
---@param what string name of the action, for the log
---@param action function
---@return boolean ok
---@return any ... what the action returns, or the error
function MNTCommon.Try(what, action, ...)
    -- guarded: this is the helper every justified guard of the mod goes through
    local results = table.pack(pcall(action, ...))
    if not results[1] then Log("ERROR in %s: %s", tostring(what), tostring(results[2])) end
    return table.unpack(results, 1, results.n)
end

--- Characters of the party (DB_Players; server only)
---@return GUIDSTRING[] members with the name in front, as the game gives them
function MNTCommon.PartyMembers()
    local members = {}
    for _, row in ipairs(Osi.DB_Players:Get(nil)) do members[#members + 1] = row[1] end
    return members
end

--- Reads a property (or a chain of them) of an engine or interface object whose shape is not known beforehand.
---@param object any engine object (Noesis element, visual, component…), or nil
---@param ... string|integer property names, read one inside the other
---@return any value nil when any step is missing
function MNTCommon.ReadProperty(object, ...)
    for _, name in ipairs({ ... }) do
        if object == nil then return nil end
        -- guarded: engine objects raise an error for a property their type lacks, and interface ones expire between events
        local ok, value = pcall(function() return object[name] end)
        if not ok then return nil end
        object = value
    end
    return object
end

--- Tells whether the game's story has an Osiris symbol (procedure, query or fact database) that takes this many
--- arguments, and writes it to the log when it does not. The procedures and facts of the story's own goals are not
--- public calls: a game patch or a story mod can rename them or change their columns, and using one that is not there
--- raises an error. To be asked right before the call, never while the Lua files load: the story is not loaded yet
--- and no name is known. Server only.
---@param name string name of the symbol, like "PROC_SetInvulnerable"
---@param argumentCount integer number of arguments of the call, or of columns of the database
---@return boolean exists
function MNTCommon.StoryHas(name, argumentCount)
    -- nil when the story has no symbol with that name. The Script Extender's type definitions describe the symbols as
    -- plain functions and leave out their properties, which exist (FunctionProxy.inl) and were read in the game
    local symbol = Osi[name] --[[@as MNT.OsirisSymbol?]]
    if symbol ~= nil then
        for _, arity in ipairs(symbol.InputArities) do
            if arity == argumentCount then return true end
        end
    end
    Log("ERROR: the game's story has no %s with %d arguments", name, argumentCount)
    return false
end

--- Rows of a fact database of the game's own story (its internal goals, not the public Osiris calls).
---@param database string name of the database, like "DB_ActiveCamp"
---@param ... any one value per column; nil matches anything
---@return table[] rows empty when there are none or the database is not there
function MNTCommon.StoryFacts(database, ...)
    local columns = table.pack(...)
    if not MNTCommon.StoryHas(database, columns.n) then return {} end
    return Osi[database]:Get(table.unpack(columns, 1, columns.n))
end

--- Writes a property of an interface (Noesis) object.
---@param object any Noesis object
---@param name string property name
---@param value any value to write
---@return boolean written
---@return string? problem what the interface answered when it was not written
function MNTCommon.WriteProperty(object, name, value)
    -- guarded: Noesis rejects a value of another type, and the object may have expired since it was found
    local ok, problem = pcall(function() object[name] = value end)
    return ok, not ok and tostring(problem) or nil
end

-- Mounting is not allowed in the camp: the IN_CAMP tag that the game sets on arrival (GLO_Camp)
local IN_CAMP_TAG = "7fe47378-d9dc-48b4-b7be-53efbfbdca20"
--- Tells whether a character is in the camp.
---@param guid GUIDSTRING?
---@return boolean inCamp false when there is no character
function MNTCommon.IsInCamp(guid)
    if guid == nil then return false end
    return Osi.IsTagged(guid, IN_CAMP_TAG) == 1
end

--- Seat status that an entity carries, from its status list (StatusContainer: one read instead of asking the game for
--- each seat status). seatsByStatus: [status] = seat data. Returns the status and its data; nil when it carries none;
--- and false as third value when the entity has no status list (then it is not known).
---@param guid GUIDSTRING?
---@param seatsByStatus table<string, MNT.SeatEntry>
---@return string? status
---@return MNT.SeatEntry? seat
---@return boolean known false when the entity has no status list
function MNTCommon.SeatStatusOf(guid, seatsByStatus)
    local id = MNTCommon.GuidOf(guid)
    local entity = id and Ext.Entity.Get(id) or nil
    local container = entity and entity.StatusContainer
    if container == nil or container.Statuses == nil then return nil, nil, false end
    for _, statusName in pairs(container.Statuses) do
        local seat = seatsByStatus[tostring(statusName)]
        if seat then return tostring(statusName), seat, true end
    end
    return nil, nil, true
end
