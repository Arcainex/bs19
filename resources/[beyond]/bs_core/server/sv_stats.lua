-- bs_core - custom stats. A resource registers a stat once; the core stores it, drains it, saves it and tells the owning client.
-- Player stats live in character metadata (metadata.stats). Vehicle stats are keyed by plate in bs_vehicle_stats.
-- Examples: docs/SECURE_EVENTS_AND_STATS.md.

BS.Stats = {}
local Stats = BS.Stats

local defs = {}          -- [id] = definition
local vehicles = {}      -- [plate] = { [id] = value }
local dirtyPlates = {}   -- [plate] = true, waiting for the next write
local entities = {}      -- [plate] = vehicle handle last seen for that plate
local lastScan = {}      -- [plate] = GetGameTimer() of the last world scan
local storeReady = false

local function cfg() return Config.Stats or {} end

local function cleanPlate(plate)
    if type(plate) ~= 'string' then return nil end
    plate = plate:gsub('%s+', ''):upper()
    if plate == '' or #plate > 12 then return nil end
    return plate
end

local function finite(n) return type(n) == 'number' and n == n and n ~= math.huge and n ~= -math.huge end

-- Definitions

local function publish()
    local out = {}
    for id, def in pairs(defs) do
        out[id] = {
            id = id, scope = def.scope, default = def.default, min = def.min, max = def.max,
            lowAt = def.lowAt, resource = def.resource, gauge = def.gauge, order = def.order,
        }
    end
    GlobalState.bsStatDefs = out
end

--- def = { scope = 'player'|'vehicle', default, min, max, drain (per minute; negative gains), lowAt, lowEvent,
---         drainWhen = 'engine'|'always' (vehicles), gauge = { labelKey, label, color, icon, inverted, hideAtZero } }
function Stats.Register(id, def, resource)
    if type(id) ~= 'string' or not id:match('^[%w_]+$') or #id > 32 then return false, 'bad id' end
    if type(def) ~= 'table' then return false, 'bad definition' end
    local scope = def.scope or 'player'
    if scope ~= 'player' and scope ~= 'vehicle' then return false, 'bad scope' end

    local min = finite(def.min) and def.min or 0.0
    local max = finite(def.max) and def.max or 100.0
    if max <= min then return false, 'max must be above min' end

    local gauge
    if type(def.gauge) == 'table' then
        local g = def.gauge
        gauge = {
            labelKey   = type(g.labelKey) == 'string' and g.labelKey or nil,
            label      = type(g.label) == 'string' and g.label or nil,
            color      = type(g.color) == 'string' and g.color or '#c9a35a',
            icon       = type(g.icon) == 'string' and g.icon or 'info',
            inverted   = g.inverted == true,
            hideAtZero = g.hideAtZero == true,
        }
    end

    defs[id] = {
        id        = id,
        scope     = scope,
        min       = min + 0.0,
        max       = max + 0.0,
        default   = BS.Util.Clamp(finite(def.default) and def.default or max, min, max) + 0.0,
        drain     = finite(def.drain) and def.drain or 0.0,
        lowAt     = finite(def.lowAt) and def.lowAt or nil,
        lowEvent  = type(def.lowEvent) == 'string' and def.lowEvent or nil,
        drainWhen = def.drainWhen == 'always' and 'always' or 'engine',
        order     = finite(def.order) and def.order or 100,
        gauge     = gauge,
        resource  = resource or GetCurrentResourceName(),
    }
    publish()
    return true
end

function Stats.Defs() return defs end

-- Crossing the low mark, either way. target is a server id (player) or a plate (vehicle).
local function crossed(def, target, old, value)
    local at = def.lowAt
    if not at then return end
    local low
    if old > at and value <= at then low = true
    elseif old <= at and value > at then low = false
    else return end

    BS.Emit(low and 'stat:low' or 'stat:recovered', def.id, def.scope, target, value)
    if low and def.lowEvent then TriggerEvent(def.lowEvent, target, value, def.id) end
    if def.scope == 'player' then
        TriggerClientEvent('bs:stats:low', target, def.id, value, low)
    end
end

-- Player scope

local function playerValues(player)
    local meta = player.metadata
    if type(meta.stats) ~= 'table' then meta.stats = {} end
    return meta.stats
end

local function getPlayer(player, def)
    local v = playerValues(player)[def.id]
    if not finite(v) then return def.default end
    return BS.Util.Clamp(v, def.min, def.max)
end

local function setPlayer(player, def, value)
    value = BS.Util.Clamp(value, def.min, def.max) + 0.0
    local old = getPlayer(player, def)
    if value == old then return value end
    playerValues(player)[def.id] = value
    player.dirty = true
    TriggerClientEvent('bs:stats:set', player.source, def.id, value)
    crossed(def, player.source, old, value)
    return value
end

-- Vehicle scope

local function plateOf(entity)
    if not entity or entity == 0 or not DoesEntityExist(entity) or GetEntityType(entity) ~= 2 then return nil end
    return cleanPlate(GetVehicleNumberPlateText(entity))
end

local function vehicleEntity(plate, scan)
    local known = entities[plate]
    if known then
        if plateOf(known) == plate then return known end
        entities[plate] = nil
    end
    if not scan then return nil end

    -- A world scan is not free: at most one every ten seconds per plate.
    local now = GetGameTimer()
    if lastScan[plate] and now - lastScan[plate] < 10000 then return nil end
    lastScan[plate] = now
    for _, veh in ipairs(GetAllVehicles()) do
        if plateOf(veh) == plate then
            entities[plate] = veh
            return veh
        end
    end
    return nil
end

local function pushVehicle(plate, entity)
    entity = entity or vehicleEntity(plate, true)
    if not entity then return end
    local copy = {}
    for id, v in pairs(vehicles[plate] or {}) do copy[id] = v end
    Entity(entity).state:set('bsStats', copy, true)
end

local function getVehicle(plate, def)
    local v = vehicles[plate] and vehicles[plate][def.id]
    if not finite(v) then return def.default end
    return BS.Util.Clamp(v, def.min, def.max)
end

local function setVehicle(plate, def, value)
    value = BS.Util.Clamp(value, def.min, def.max) + 0.0
    local old = getVehicle(plate, def)
    if value == old then return value end
    vehicles[plate] = vehicles[plate] or {}
    vehicles[plate][def.id] = value
    dirtyPlates[plate] = true
    pushVehicle(plate)
    crossed(def, plate, old, value)
    return value
end

-- Public surface. target: server id for a player stat; plate or vehicle handle for a vehicle stat.

local function resolve(target, id)
    local def = defs[id]
    if not def then return nil end
    if def.scope == 'player' then
        local player = BS.Players[tonumber(target) or -1]
        if not player then return nil end
        return def, player
    end
    local plate = type(target) == 'number' and plateOf(target) or cleanPlate(target)
    if not plate then return nil end
    if type(target) == 'number' then entities[plate] = target end
    return def, plate
end

function Stats.Get(target, id)
    local def, owner = resolve(target, id)
    if not def then return nil end
    if def.scope == 'player' then return getPlayer(owner, def) end
    return getVehicle(owner, def)
end

function Stats.Set(target, id, value)
    value = tonumber(value)
    local def, owner = resolve(target, id)
    if not def or not finite(value) then return nil end
    if def.scope == 'player' then return setPlayer(owner, def, value) end
    return setVehicle(owner, def, value)
end

function Stats.Add(target, id, delta)
    delta = tonumber(delta)
    local def, owner = resolve(target, id)
    if not def or not finite(delta) then return nil end
    if def.scope == 'player' then return setPlayer(owner, def, getPlayer(owner, def) + delta) end
    return setVehicle(owner, def, getVehicle(owner, def) + delta)
end

--- Every stat of one scope for a target: { [id] = value }.
function Stats.All(target, scope)
    local out = {}
    for id, def in pairs(defs) do
        if def.scope == (scope or 'player') then out[id] = Stats.Get(target, id) end
    end
    return out
end

exports('RegisterStat', function(id, def)
    local ok, err = Stats.Register(id, def, GetInvokingResource() or GetCurrentResourceName())
    if not ok then BS.Log.warn('stats', ('RegisterStat(%s) refused: %s'):format(tostring(id), tostring(err))) end
    return ok, err
end)
exports('GetStat', Stats.Get)
exports('SetStat', Stats.Set)
exports('AddStat', Stats.Add)
exports('GetStats', Stats.All)
exports('GetStatDefs', function() return GlobalState.bsStatDefs or {} end)

-- A client sitting in a vehicle asks for its stats once; this also tells the drain loop the vehicle is in the world.
BSB.SecureEvent('bs:stats:vehicleSeen', {
    rateLimit = 1000,
    allowDead = true,
    params    = { { 'netid', entity = 'vehicle', name = 'veh', resolve = true } },
    near      = { param = 'veh', range = 60.0 },
}, function(_, _, veh)
    local plate = plateOf(veh)
    if not plate then return false, 'no plate' end
    entities[plate] = veh
    pushVehicle(plate, veh)
end)

-- Drain

CreateThread(function()
    while true do
        local tick = math.max(5, tonumber(cfg().tickSeconds) or 30)
        Wait(tick * 1000)

        if cfg().enabled ~= false and next(defs) then
            local share = tick / 60.0

            for src, player in pairs(BS.Players) do
                if cfg().drainWhenDead or not BS.Secure.IsDead(src) then
                    for _, def in pairs(defs) do
                        if def.scope == 'player' and def.drain ~= 0 then
                            setPlayer(player, def, getPlayer(player, def) - def.drain * share)
                        end
                    end
                end
            end

            for plate, veh in pairs(entities) do
                if plateOf(veh) ~= plate then
                    entities[plate] = nil
                else
                    local running = GetIsVehicleEngineRunning(veh)
                    for _, def in pairs(defs) do
                        if def.scope == 'vehicle' and def.drain ~= 0 and (running or def.drainWhen == 'always') then
                            setVehicle(plate, def, getVehicle(plate, def) - def.drain * share)
                        end
                    end
                end
            end
        end
    end
end)

-- Vehicle store

local function saveVehicles()
    if not storeReady then return end
    for plate in pairs(dirtyPlates) do
        dirtyPlates[plate] = nil
        BS.DB.Update(
            'INSERT INTO `bs_vehicle_stats` (`plate`, `stats`) VALUES (?, ?) ON DUPLICATE KEY UPDATE `stats` = VALUES(`stats`)',
            { plate, BS.Util.Encode(vehicles[plate] or {}) })
    end
end

BS.On('core:ready', function()
    local rows, err = BS.DB.Query('SELECT `plate`, `stats` FROM `bs_vehicle_stats`', {})
    if not rows then
        BS.Log.warn('stats', ('vehicle stats are memory-only this session: %s'):format(tostring(err)))
        return
    end
    for _, row in ipairs(rows) do
        local plate = cleanPlate(row.plate)
        local stored = BS.Util.Decode(row.stats, {})
        if plate and type(stored) == 'table' then
            -- Anything set before the store was read wins.
            local live = vehicles[plate] or {}
            for id, v in pairs(stored) do
                if live[id] == nil and finite(v) then live[id] = v end
            end
            vehicles[plate] = live
        end
    end
    storeReady = true
end)

CreateThread(function()
    while true do
        Wait(math.max(15, tonumber(cfg().saveSeconds) or 120) * 1000)
        saveVehicles()
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource == GetCurrentResourceName() then saveVehicles() end
end)

AddEventHandler('txAdmin:events:serverShuttingDown', saveVehicles)

-- Staff: /setstat <stat> <value> [server id or plate]
BSB.RegisterCommand('setstat', 'bs.admin', L('core.stat_cmd_help'), {
    { name = 'stat', help = L('core.stat_cmd_stat') },
    { name = 'value', help = L('core.stat_cmd_value') },
    { name = 'target', help = L('core.stat_cmd_target') },
}, function(src, args)
    local id, value = tostring(args[1] or ''), tonumber(args[2])
    local def = defs[id]
    local target = args[3]
    if def and def.scope == 'player' then target = tonumber(target) or src end
    local result = def and value and target and Stats.Set(target, id, value) or nil
    local text = result and Lp(src, 'core.stat_cmd_done', { stat = id, value = ('%.1f'):format(result) })
        or Lp(src, 'core.stat_cmd_fail')
    if src == 0 then return print(text) end
    TriggerClientEvent(BS.Events.UiNotify, src, { type = result and 'success' or 'error', message = text })
end)
