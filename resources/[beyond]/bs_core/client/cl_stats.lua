-- Client mirror of the custom stats (server/sv_stats.lua). Read-only: values come from the server.
-- exports.bs_core:GetStatGauges() is what a HUD draws.

local values = {}         -- player stats: [id] = value
local currentVehicle = 0
local lastAsk = 0

local function defs() return GlobalState.bsStatDefs or {} end

local function clamp(v, def)
    if type(v) ~= 'number' or v ~= v then return def.default end
    if v < def.min then return def.min end
    if v > def.max then return def.max end
    return v
end

local function refreshGauges()
    TriggerEvent('bs:stats:gauges')
end

-- Values

RegisterNetEvent('bs:stats:set', function(id, value)
    if type(id) ~= 'string' or type(value) ~= 'number' then return end
    values[id] = value
    BS.Emit('stat:changed', id, value)
end)

RegisterNetEvent('bs:stats:low', function(id, value, low)
    BS.Emit(low and 'stat:low' or 'stat:recovered', id, value)
end)

BS.On('player:loaded', function(data)
    local saved = type(data) == 'table' and type(data.metadata) == 'table' and data.metadata.stats
    values = {}
    if type(saved) == 'table' then
        for id, v in pairs(saved) do
            if type(v) == 'number' then values[id] = v end
        end
    end
    refreshGauges()
end)

BS.On('player:unloaded', function() values = {} end)

local function vehicleValues(veh)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return nil end
    local bag = Entity(veh).state.bsStats
    return type(bag) == 'table' and bag or nil
end

local function getStat(id, veh)
    local def = defs()[id]
    if not def then return nil end
    if def.scope == 'player' then return clamp(values[id], def) end
    local bag = vehicleValues(veh or currentVehicle)
    return clamp(bag and bag[id], def)
end

-- Gauge labels come from the locale files of the resource that registered the stat.

local dicts = {}

local function dict(resource, lang)
    local key = resource .. ':' .. lang
    if dicts[key] ~= nil then return dicts[key] end
    local found = false
    local src = LoadResourceFile(resource, ('locales/%s.lua'):format(lang))
    if src then
        local fn = load(src, ('@%s/locales/%s.lua'):format(resource, lang), 't', {})
        local ok, res = pcall(fn or error)
        if ok and type(res) == 'table' then found = res end
    end
    dicts[key] = found
    return found
end

local function gaugeLabel(def)
    local g = def.gauge
    if g.labelKey and def.resource then
        for _, lang in ipairs({ BSLocale.Lang(), 'en' }) do
            local d = dict(def.resource, lang)
            if d and d[g.labelKey] then return d[g.labelKey] end
        end
    end
    return g.label or def.id
end

--- Gauges to draw right now, in order. Vehicle gauges are listed only while the player is in a vehicle.
--- Each: { key, id, scope, label, color, icon, value, min, max, percent, critical, inverted, hideAtZero }
local function gauges()
    local out = {}
    for id, def in pairs(defs()) do
        if def.gauge and (def.scope == 'player' or currentVehicle ~= 0) then
            local value = getStat(id)
            local span = def.max - def.min
            out[#out + 1] = {
                key        = 'stat_' .. id,
                id         = id,
                scope      = def.scope,
                order      = def.order or 100,
                label      = gaugeLabel(def),
                color      = def.gauge.color,
                icon       = def.gauge.icon,
                inverted   = def.gauge.inverted,
                hideAtZero = def.gauge.hideAtZero,
                value      = value,
                min        = def.min,
                max        = def.max,
                percent    = (value - def.min) / span * 100.0,
                critical   = def.lowAt and (def.lowAt - def.min) / span * 100.0 or nil,
            }
        end
    end
    table.sort(out, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.id < b.id
    end)
    return out
end

exports('GetStat', getStat)
exports('GetStatDefs', defs)
exports('GetStatGauges', gauges)

-- Keeping up with changes

AddStateBagChangeHandler('bsStatDefs', 'global', function() SetTimeout(0, refreshGauges) end)
BSLocale.OnChange(function() refreshGauges() end)

local function hasVehicleStats()
    for _, def in pairs(defs()) do
        if def.scope == 'vehicle' then return true end
    end
    return false
end

CreateThread(function()
    while true do
        Wait(1000)
        local veh = BS.IsLoaded() and GetVehiclePedIsIn(PlayerPedId(), false) or 0
        if veh ~= currentVehicle then
            currentVehicle = veh
            lastAsk = 0
            refreshGauges()
        end

        -- No stats on this vehicle yet: ask the server for them (it also starts draining them).
        if veh ~= 0 and not vehicleValues(veh) and hasVehicleStats() and NetworkGetEntityIsNetworked(veh) then
            local now = GetGameTimer()
            if now - lastAsk > 5000 then
                lastAsk = now
                TriggerServerEvent('bs:stats:vehicleSeen', NetworkGetNetworkIdFromEntity(veh))
            end
        end
    end
end)
