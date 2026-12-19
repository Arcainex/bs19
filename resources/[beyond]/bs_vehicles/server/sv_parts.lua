-- bs_vehicles - fitted parts and upgrades (server). See config/config_parts.lua.
-- The engine, tyres, radiator and battery keep living in the vehicle record (sv_main); this file adds what the record
-- has no room for: which of them have been pulled out, the fuel pump, and the bolt-on upgrades.
-- One row per vehicle in bs_vehicle_parts, keyed by the record id so a plate change does not lose it.

local R = VehReg

local Secure = (BSB and BSB.SecureEvent) or function(name, rules, fn)
    exports.bs_core:SecureEvent(name, rules, fn)
end

local function P() return Vehicles.Parts end
local function S() return P().settings or {} end
local function on() return P().enabled == true end

local Fit = {}          -- [vehicleId] = { removed = {}, extra = {}, upgrades = {} }
local fitDirty = {}     -- [vehicleId] = true
local odo = {}          -- [vehicleId] = { km, src, plate } since the last wear pass
local lastReport = {}   -- [src] = GetGameTimer() of the last accepted distance report
local pending = {}      -- [src] = { plate, action, id, at, time }

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

-- Storage

CreateThread(function()
    local ok, err = pcall(function()
        exports.oxmysql:query_async([[
            CREATE TABLE IF NOT EXISTS `bs_vehicle_parts` (
                `vehicle_id` INT NOT NULL,
                `data` LONGTEXT NOT NULL,
                `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
                PRIMARY KEY (`vehicle_id`)
            )
        ]])
        -- Rows whose vehicle was scrapped or cleaned up while the server was down
        exports.oxmysql:query_async(
            'DELETE FROM `bs_vehicle_parts` WHERE `vehicle_id` NOT IN (SELECT `id` FROM `bs_vehicles`)')
    end)
    if not ok then
        print(('^1[BeyondSurvival]^7 (vehicles) bs_vehicle_parts could not be prepared: %s'):format(tostring(err)))
    end
end)

local function saveFit(id)
    local fit = Fit[id]
    if not fit then return end
    fitDirty[id] = nil
    exports.oxmysql:execute_async([[
        INSERT INTO `bs_vehicle_parts` (`vehicle_id`, `data`) VALUES (?, ?)
        ON DUPLICATE KEY UPDATE `data` = VALUES(`data`)
    ]], { id, json.encode(fit) })
end

local function roll()
    local lo = clamp(math.floor(tonumber(S().scavengeMin) or 25), 0, 100)
    local hi = clamp(math.floor(tonumber(S().scavengeMax) or 80), lo, 100)
    return math.random(lo, hi) + 0.0
end

local function keyed(t)
    local out = {}
    if type(t) ~= 'table' then return out end
    for k, v in pairs(t) do
        if type(k) == 'string' then out[k] = v end
    end
    return out
end

-- The fitted state of a vehicle. First sight rolls the scavenged condition and writes the row.
local function fitOf(record)
    if not record or not record.id then return nil end
    if Fit[record.id] then return Fit[record.id] end

    local row = exports.oxmysql:single_async(
        'SELECT `data` FROM `bs_vehicle_parts` WHERE `vehicle_id` = ?', { record.id })
    if Fit[record.id] then return Fit[record.id] end    -- someone else loaded it while we waited

    local fit
    if row and row.data then
        local ok, data = pcall(json.decode, row.data)
        data = ok and type(data) == 'table' and data or {}
        fit = { removed = keyed(data.removed), extra = keyed(data.extra), upgrades = keyed(data.upgrades) }
        if not tonumber(fit.extra.fuel_pump) then fit.extra.fuel_pump = fit.removed.fuel_pump and 0.0 or roll() end
        Fit[record.id] = fit
        return fit
    end

    fit = { removed = {}, extra = { fuel_pump = roll() }, upgrades = {} }
    if S().scavengeCore ~= false and not record.owner then
        for _, def in pairs(P().fitted or {}) do
            if def.core and def.core ~= 'battery' then
                local rolled = roll()
                if rolled < (tonumber(record.parts[def.core]) or 100.0) then record.parts[def.core] = rolled end
            end
        end
        R.touch(record.plate)
    end
    Fit[record.id] = fit
    saveFit(record.id)
    return fit
end

-- Reading

local function defOf(id)
    local def = (P().fitted or {})[id]
    if def then return def, 'part' end
    def = (P().upgrades or {})[id]
    if def then return def, 'upgrade' end
end

local function present(record, fit, id, kind)
    if kind == 'upgrade' then return fit.upgrades[id] == true end
    if id == 'battery' then return not record.missing.battery end
    return not fit.removed[id]
end

local function conditionOf(record, fit, id, def)
    if def.core then return tonumber(record.parts[def.core]) or 100.0 end
    return tonumber(fit.extra[id]) or 0.0
end

-- Plain data for the client.
local function snapshot(record, fit)
    local parts, upgrades = {}, {}
    for id, def in pairs(P().fitted or {}) do
        local there = present(record, fit, id, 'part')
        parts[id] = { condition = there and conditionOf(record, fit, id, def) or 0.0, removed = not there }
    end
    for id in pairs(P().upgrades or {}) do
        if fit.upgrades[id] then upgrades[id] = true end
    end
    return { plate = record.plate, parts = parts, upgrades = upgrades }
end

-- The vehicle with this plate within radius of the caller (or the one they sit in).
local function entityNear(src, plate, radius)
    local want = R.clean(plate)
    local ped = GetPlayerPed(src)
    if not want or not ped or ped == 0 then return nil end
    local from = GetEntityCoords(ped)
    local inside = GetVehiclePedIsIn(ped, false)
    for _, veh in ipairs(GetAllVehicles()) do
        if R.clean(GetVehicleNumberPlateText(veh)) == want then
            if veh == inside or #(GetEntityCoords(veh) - from) <= radius then return veh end
        end
    end
    return nil
end

-- What everybody nearby needs to draw: lift kit and wheels. false clears it.
local function pushState(veh, fit)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return end
    local shown = {}
    for id in pairs(fit.upgrades) do shown[id] = true end
    Entity(veh).state:set('bsUpgrades', next(shown) and shown or false, true)
end

-- Roof rack: extra boot room (called from the vehicles:trunk callback in sv_main).
function VehPartsTrunkBonus(record)
    if not on() or not record then return 0, 0.0 end
    local fit = fitOf(record)
    local def = (P().upgrades or {}).roof_rack
    if not fit or not def or not fit.upgrades.roof_rack then return 0, 0.0 end
    return math.max(0, math.floor(tonumber(def.trunkSlots) or 0)), math.max(0.0, tonumber(def.trunkWeight) or 0.0)
end

-- Fitting and removing

-- Everything that must hold both when the work starts and when it ends.
local function check(src, plate, action, id)
    if not on() then return nil, 'pf.off' end
    local veh = entityNear(src, plate, tonumber(S().range) or 4.5)
    if not veh then return nil, 'srv.not_at' end
    if GetVehiclePedIsIn(GetPlayerPed(src), false) ~= 0 then return nil, 'pf.on_foot' end
    local atWheel = GetPedInVehicleSeat(veh, -1)
    if atWheel and atWheel ~= 0 then return nil, 'pf.occupied' end

    local record = R.get(plate)
    if not record then return nil, 'srv.unknown' end
    if record.scrapped or record.wreckedAt then return nil, 'srv.nothing_fit' end
    if record.locked and not R.hasKey(record, R.charIdOf(src)) then return nil, 'srv.locked' end

    local def, kind = defOf(id)
    if not def then return nil, 'srv.unknown_part' end
    local fit = fitOf(record)
    if not fit then return nil, 'srv.unknown' end
    local there = present(record, fit, id, kind)

    if action == 'install' then
        if there then return nil, 'pf.slot_taken' end
        if exports.bs_inventory:CountItem(src, def.item) < 1 then
            return nil, 'pf.need_item', { item = VehItemName(src, def.item) }
        end
    else
        if not there then return nil, 'pf.not_fitted' end
        if def.removable == false then return nil, 'pf.fixed' end
        if id == 'roof_rack' then
            local ok, loaded = pcall(function() return exports.bs_inventory:ContainerHasItems('veh:' .. record.plate) end)
            if ok and loaded == true then return nil, 'pf.rack_loaded' end
        end
    end

    return { veh = veh, record = record, fit = fit, def = def, kind = kind }
end

-- The carried item in the best condition: slot, condition.
local function bestSlot(src, item)
    local slot, best
    for _, e in ipairs(exports.bs_inventory:ItemMetaList(src, item) or {}) do
        local cond = clamp(tonumber(e.metadata and e.metadata.condition) or tonumber(S().newCondition) or 100.0, 0.0, 100.0)
        if not best or cond > best then slot, best = e.slot, cond end
    end
    return slot, best
end

local function install(src, ctx, id)
    local record, fit, def = ctx.record, ctx.fit, ctx.def

    if ctx.kind == 'upgrade' then
        if not exports.bs_inventory:RemoveItem(src, def.item, 1) then return false, 'pf.need_item' end
        fit.upgrades[id] = true
        return true
    end

    if id == 'battery' then
        local slot, meta
        if VehBatteryBestSlot then slot, meta = VehBatteryBestSlot(src) end
        if slot then
            if not exports.bs_inventory:RemoveSlot(src, slot, def.item) then return false, 'pf.need_item' end
        elseif not exports.bs_inventory:RemoveItem(src, def.item, 1) then
            return false, 'pf.need_item'
        end
        record.missing.battery = nil
        record.parts.batteryCap = meta and tonumber(meta.cap) or 100.0
        record.parts.battery = meta and tonumber(meta.charge) or 100.0
        if VehClearFieldPatch then VehClearFieldPatch(record, 'battery') end
        return true
    end

    local slot, cond = bestSlot(src, def.item)
    if not slot or not exports.bs_inventory:RemoveSlot(src, slot, def.item) then return false, 'pf.need_item' end
    fit.removed[id] = nil
    if def.core then
        record.parts[def.core] = cond
        if VehClearFieldPatch then VehClearFieldPatch(record, def.core) end
        if id == 'tyres' then record.tyres = {} end
    else
        fit.extra[id] = cond
    end
    return true
end

local function remove(src, ctx, id)
    local record, fit, def = ctx.record, ctx.fit, ctx.def

    local meta
    if ctx.kind == 'upgrade' then
        meta = nil
    elseif id == 'battery' then
        meta = { charge = tonumber(record.parts.battery) or 100.0, cap = tonumber(record.parts.batteryCap) or 100.0 }
    else
        meta = { condition = math.floor(conditionOf(record, fit, id, def)) }
    end

    if exports.bs_inventory:GiveItem(src, def.item, 1, meta) == false then return false, 'pf.no_room' end

    if ctx.kind == 'upgrade' then
        fit.upgrades[id] = nil
    elseif id == 'battery' then
        record.missing.battery = true
        if VehClearFieldPatch then VehClearFieldPatch(record, 'battery') end
    else
        fit.removed[id] = true
        if def.core then
            record.parts[def.core] = 0.0
            if VehClearFieldPatch then VehClearFieldPatch(record, def.core) end
        else fit.extra[id] = 0.0 end
    end
    return true
end

local function fail(src, key, vars)
    return { ok = false, error = Lp(src, key or 'srv.unknown', vars) }
end

local plateRule = { 'string', max = 16 }
local workRules = {
    rateLimit = 400,
    params = { plateRule, { 'enum', values = { 'install', 'remove' } }, { 'string', max = 32 } },
}

BSB.RegisterCallback('vehicles:parts:state', function(src, plate)
    if not on() then return { ok = false } end
    local veh = entityNear(src, plate, (tonumber(S().range) or 4.5) + 2.0)
    if not veh then return fail(src, 'srv.not_at') end
    local record = R.get(plate)
    if not record then return fail(src, 'srv.unknown') end
    local fit = fitOf(record)
    if not fit then return fail(src, 'srv.unknown') end
    pushState(veh, fit)
    return { ok = true, vehicle = snapshot(record, fit), core = record.parts }
end, { rateLimit = 300, params = { plateRule } })

BSB.RegisterCallback('vehicles:parts:begin', function(src, plate, action, id)
    local ctx, key, vars = check(src, plate, action, id)
    if not ctx then pending[src] = nil return fail(src, key, vars) end
    local time = math.max(1000, math.floor(tonumber(ctx.def.time) or 8000))
    pending[src] = { plate = R.clean(plate), action = action, id = id, at = GetGameTimer(), time = time }
    return { ok = true, time = time }
end, workRules)

BSB.RegisterCallback('vehicles:parts:finish', function(src, plate, action, id)
    local job = pending[src]
    pending[src] = nil
    if not job or job.plate ~= R.clean(plate) or job.action ~= action or job.id ~= id then
        return fail(src, 'pf.not_started')
    end
    -- The work has to have taken its time, and not have been left lying for later
    local elapsed = GetGameTimer() - job.at
    if elapsed < job.time - 600 or elapsed > job.time + 20000 then return fail(src, 'pf.not_started') end

    local ctx, key, vars = check(src, plate, action, id)
    if not ctx then return fail(src, key, vars) end

    local done, why
    if action == 'install' then done, why = install(src, ctx, id) else done, why = remove(src, ctx, id) end
    if not done then return fail(src, why, { item = VehItemName(src, ctx.def.item) }) end

    saveFit(ctx.record.id)
    R.touch(ctx.record.plate)
    R.save(ctx.record)
    pushState(ctx.veh, ctx.fit)
    if action == 'install' and VehRepaired then VehRepaired(src) end

    return { ok = true, vehicle = snapshot(ctx.record, ctx.fit), core = ctx.record.parts }
end, workRules)

-- Wear from distance
-- Engine, tyres and radiator already wear through the driver's report in sv_main. The fuel pump wears here.

Secure('bs:vehicles:parts:distance', {
    rateLimit = 3000,
    params = { plateRule, { 'number', min = 0, max = 20000 } },
}, function(src, _, plate, metres)
    if not on() then return true end
    local want = R.clean(plate)
    local ped = GetPlayerPed(src)
    local veh = ped and ped ~= 0 and GetVehiclePedIsIn(ped, false) or 0
    if not want or veh == 0 or GetPedInVehicleSeat(veh, -1) ~= ped
       or R.clean(GetVehicleNumberPlateText(veh)) ~= want then
        return false, 'not driving'
    end

    local record = R.registry[want]
    if not record or not record.id then return true end

    -- No more ground than the time since the last report allows
    local nowMs = GetGameTimer()
    local since = lastReport[src] and (nowMs - lastReport[src]) or (tonumber(S().reportInterval) or 10000)
    lastReport[src] = nowMs
    local limit = (tonumber(S().maxSpeed) or 75.0) * math.min(60.0, since / 1000.0) + 20.0
    metres = math.min(tonumber(metres) or 0.0, limit)
    if metres <= 0 then return true end

    local entry = odo[record.id] or { km = 0.0 }
    entry.km = entry.km + metres / 1000.0
    entry.src, entry.plate = src, record.plate
    odo[record.id] = entry
    return true
end)

CreateThread(function()
    while true do
        Wait(math.max(5000, tonumber(S().wearInterval) or 30000))

        if on() then
            local def = (P().fitted or {}).fuel_pump
            for id, entry in pairs(odo) do
                odo[id] = nil
                local fit = Fit[id]
                if fit and def and not fit.removed.fuel_pump and entry.km > 0 then
                    local before = tonumber(fit.extra.fuel_pump) or 0.0
                    local after = math.max(0.0, before - entry.km * (tonumber(def.wearPerKm) or 0.0))
                    if after < before then
                        fit.extra.fuel_pump = after
                        fitDirty[id] = true
                        if entry.src and GetPlayerPing(entry.src) > 0 then
                            TriggerClientEvent('bs:vehicles:parts:pump', entry.src, entry.plate, after)
                        end
                    end
                end
            end
        else
            odo = {}
        end

        for id in pairs(fitDirty) do saveFit(id) end
    end
end)

AddEventHandler('playerDropped', function()
    pending[source] = nil
    lastReport[source] = nil
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for id in pairs(fitDirty) do saveFit(id) end
end)

-- Repairs: inspection faults, field repairs and the workshop hoist (Vehicles.Repairs, Vehicles.Workshop)
-- Sits in this file because the manifest names its scripts one by one. It builds on the vehicle record (sv_main)
-- and on record.parts._fieldPatches, the store the rough fix (vehicles:tempfix) already uses for its expiry.
-- A patch made here also carries a risk of giving way early while the car is driven, and a cap.

local function RC() return Vehicles.Repairs or {} end
local function FC() return RC().field or {} end
local function W() return Vehicles.Workshop or {} end
local function repairsOn() return RC().enabled == true end
local function nowSec() return (R.now and R.now()) or os.time() end

-- Pure arithmetic, apart from everything else so tests/vehicle_repairs can check it without a game.
VehRepairMath = {}

--- Where a field repair leaves a wearing part: never above the cap, never below where it started.
--- nil when the part already sits at or above the cap (a roadside fix cannot do better).
function VehRepairMath.fieldTarget(current, cap, gain)
    current = clamp(tonumber(current) or 0.0, 0.0, 100.0)
    cap = clamp(tonumber(cap) or 60.0, 1.0, 100.0)
    gain = math.max(1.0, tonumber(gain) or 30.0)
    if current >= cap then return nil end
    return math.min(cap, current + gain)
end

--- A game health value (engine block, tank, body) lifted to `to`; nil when it already reads that or better.
function VehRepairMath.nativeTarget(current, to)
    current, to = tonumber(current) or 1000.0, tonumber(to) or 1000.0
    if current >= to then return nil end
    return to
end

function VehRepairMath.expiresAt(now, minutes)
    return now + math.max(60, math.floor((tonumber(minutes) or 30) * 60))
end

function VehRepairMath.remaining(now, expiresAt)
    return math.max(0, math.floor((tonumber(expiresAt) or 0) - now))
end

--- Driving time is banked; each full `every` seconds is one roll against `chance`.
--- Returns the new bank and true when the repair gave way. `roll` returns 0..1.
function VehRepairMath.reliabilityTick(bank, seconds, every, chance, roll)
    bank = (tonumber(bank) or 0) + math.max(0, tonumber(seconds) or 0)
    every = math.max(5, tonumber(every) or 90)
    chance = clamp(tonumber(chance) or 0, 0, 1)
    while bank >= every do
        bank = bank - every
        if chance > 0 and roll() < chance then return bank, true end
    end
    return bank, false
end

--- Workshop time for one or several jobs; several at once are cheaper by `mult`.
function VehRepairMath.jobTime(times, mult)
    local sum = 0
    for _, t in ipairs(times) do sum = sum + (tonumber(t) or 0) end
    if #times > 1 then sum = sum * clamp(tonumber(mult) or 1.0, 0.1, 1.0) end
    return math.max(1000, math.floor(sum))
end

--- Several cost lists as one, first-seen item order kept.
function VehRepairMath.sumCosts(lists)
    local total, order = {}, {}
    for _, list in ipairs(lists) do
        for _, c in ipairs(list or {}) do
            if c.item then
                if not total[c.item] then order[#order + 1] = c.item; total[c.item] = 0 end
                total[c.item] = total[c.item] + math.max(1, math.floor(tonumber(c.amount) or 1))
            end
        end
    end
    local out = {}
    for _, item in ipairs(order) do out[#out + 1] = { item = item, amount = total[item] } end
    return out
end

--- 0..1000 game health as a whole percentage.
function VehRepairMath.pct(hp) return math.floor(clamp(tonumber(hp) or 0, 0, 1000) / 10) end

local M = VehRepairMath

-- Workshop bays

local bays = {}             -- [bayId] = { plate, veh, up, moving, ground = { x, y, z, h } }
local repairPending = {}    -- [src] = { plate, job, target, at, time }
local repairCooldown = {}   -- [plate] = { [key] = os.time() of the last field repair }

local function bayById(id)
    for _, bay in ipairs(W().bays or {}) do if bay.id == id then return bay end end
end

local function bayPos(bay) return vector3((tonumber(bay.x) or 0) + 0.0, (tonumber(bay.y) or 0) + 0.0, (tonumber(bay.z) or 0) + 0.0) end

local function bayAt(coords)
    local best, bestDist
    local radius = tonumber(W().bayRadius) or 3.5
    for _, bay in ipairs(W().bays or {}) do
        local d = #(coords - bayPos(bay))
        if d <= radius and (not bestDist or d < bestDist) then best, bestDist = bay, d end
    end
    return best
end

local function hoistOf(plate)
    for id, h in pairs(bays) do if h.plate == plate then return id, h end end
end

-- The bay holding this car raised and still, or nil.
local function onHoist(plate)
    if not W().enabled then return nil end
    local id, h = hoistOf(plate)
    if h and h.up and not h.moving and h.veh and DoesEntityExist(h.veh) then return id, h end
end

local function playerAtBay(src, bayId)
    local bay = bayById(bayId)
    local ped = GetPlayerPed(src)
    if not bay or not ped or ped == 0 then return false end
    return #(GetEntityCoords(ped) - bayPos(bay)) <= (tonumber(W().workRange) or 7.0)
end

local function hasTool(src)
    local tool = W().tool
    if not tool or tool == '' then return true end
    return (exports.bs_inventory:CountItem(src, tool) or 0) > 0
end

--- Called by vehicles:repair and vehicles:repairAll in sv_main: with the workshop on, a full repair needs a hoist.
function VehWorkshopFullRepairGate(src, record)
    if not repairsOn() or not W().enabled or W().fullRepairOnHoist == false then return true end
    local id = onHoist(record.plate)
    if not id or not playerAtBay(src, id) then return false, Lp(src, 'ws.need_hoist') end
    if not hasTool(src) then return false, Lp(src, 'ws.need_tool', { item = VehItemName(src, W().tool) }) end
    return true
end

-- Reading the car

local WHEEL_IDS = { 0, 1, 2, 3, 4, 5 }

local function native(fn, veh, fallback)
    if type(fn) ~= 'function' or not veh then return fallback end
    local ok, value = pcall(fn, veh)
    value = ok and tonumber(value) or nil
    return value or fallback
end

-- 0 fine, 1 burst, 2 gone: the record (which the driver reports) and the entity, whichever is worse.
local function wheelState(record, veh, idx)
    local stored = tonumber(record.tyres[tostring(idx)]) or 0
    if stored == 0 and veh and type(IsVehicleTyreBurst) == 'function' then
        local ok, burst = pcall(IsVehicleTyreBurst, veh, idx, false)
        if ok and burst then stored = 1 end
    end
    return stored
end

local function readState(record, veh)
    local st = {
        engine = native(GetVehicleEngineHealth, veh, tonumber(record.engine) or 1000.0),
        body   = native(GetVehicleBodyHealth, veh, tonumber(record.body) or 1000.0),
        tank   = native(GetVehiclePetrolTankHealth, veh, tonumber(record.tank) or 1000.0),
        wheels = {},
    }
    for _, idx in ipairs(WHEEL_IDS) do st.wheels[idx] = wheelState(record, veh, idx) end
    return st
end

local function patchesOf(record) return record.parts and record.parts._fieldPatches end
local function patchOf(record, key) local p = patchesOf(record); return p and p[key] end

local function addPatch(record, key, baseline)
    local F = FC()
    record.parts._fieldPatches = record.parts._fieldPatches or {}
    record.parts._fieldPatches[key] = {
        baseline = baseline,
        expiresAt = M.expiresAt(nowSec(), F.minutes),
        kind = 'field',
        failChance = clamp(tonumber(F.failChance) or 0, 0, 1),
        cap = tonumber(F.cap) or 60,
        driven = 0,
    }
end

-- A part pulled out with the parts feature is fitted, not repaired.
local function removedCore(record, coreId)
    if not on() then return false end
    local fit = fitOf(record)
    if not fit then return false end
    for id, def in pairs(P().fitted or {}) do
        if def.core == coreId and fit.removed[id] then return true end
    end
    return false
end

local function entityOf(plate)
    for _, veh in ipairs(GetAllVehicles() --[[@as table]]) do
        if R.clean(GetVehicleNumberPlateText(veh)) == plate then return veh end
    end
end

-- The entity's owner is the one machine that can change its health and wheels; the mechanic gets it too.
local function push(veh, data, also)
    if not veh or veh == 0 or not DoesEntityExist(veh) or next(data) == nil then return end
    local netId = NetworkGetNetworkIdFromEntity(veh)
    local sent = {}
    for _, target in ipairs({ NetworkGetEntityOwner(veh) or -1, also or -1 }) do
        if target and target > 0 and not sent[target] then
            sent[target] = true
            TriggerClientEvent('bs:vehicles:repairs:apply', target, netId, data)
        end
    end
end

--- Called from expireFieldPatches in sv_main when a field repair on a wheel, the engine block or the tank runs out.
function VehRepairsRevert(record, key, patch)
    if type(key) ~= 'string' then return false end
    local idx = tonumber(key:match('^wheel:(%d)$') or '')
    if idx then
        local back = math.max(tonumber(record.tyres[tostring(idx)]) or 0, tonumber(patch.baseline) or 1)
        record.tyres[tostring(idx)] = back >= 1 and back or nil
        push(entityOf(record.plate), { burst = { idx } }, R.driver and R.driver[record.plate])
        return true
    end
    if key == 'enginehp' or key == 'tank' then
        local veh = entityOf(record.plate)
        local field = key == 'enginehp' and 'engine' or 'tank'
        local fn = key == 'enginehp' and GetVehicleEngineHealth or GetVehiclePetrolTankHealth
        local live = native(fn, veh, tonumber(record[field]) or 1000.0)
        local back = math.min(live, tonumber(patch.baseline) or 1000.0)
        record[field] = back
        push(veh, { [field] = back }, R.driver and R.driver[record.plate])
        return true
    end
    return false
end

-- What it is called, in the player's language

local function slotName(src, t)
    if t.kind == 'part' then return VehPartName(src, t.def) end
    if t.kind == 'wheel' then return Lp(src, 'rp.wheel.' .. t.idx) end
    return Lp(src, 'rp.slot.' .. t.kind)
end

local function parseTarget(target)
    if type(target) ~= 'string' or #target > 16 then return nil end
    local idx = target:match('^wheel:(%d)$')
    if idx then
        idx = tonumber(idx)
        if idx > 5 then return nil end
        return { kind = 'wheel', idx = idx, key = target }
    end
    if target == 'enginehp' or target == 'tank' or target == 'body' or target == 'all' then
        return { kind = target, key = target }
    end
    local def = R.partById and R.partById(target)
    if def then return { kind = 'part', id = def.id, key = def.id, def = def } end
end

-- Costs

local function missingFrom(src, list)
    for _, c in ipairs(list or {}) do
        if (exports.bs_inventory:CountItem(src, c.item) or 0) < (c.amount or 1) then return c end
    end
end

-- The listed supplies when all are carried, otherwise one anyKit, otherwise nil and the first thing missing.
local function fieldCost(src, list)
    local missing = missingFrom(src, list)
    if not missing then return list end
    local any = FC().anyKit
    if any and any ~= '' and (exports.bs_inventory:CountItem(src, any) or 0) > 0 then
        return { { item = any, amount = 1 } }
    end
    return nil, missing
end

local function take(src, list)
    for _, c in ipairs(list) do
        if not exports.bs_inventory:RemoveItem(src, c.item, c.amount or 1) then return false end
    end
    return true
end

-- Plans: what a job will do, checked before it starts and again when it ends

local function planField(src, ctx, t)
    local F, faults = FC(), RC().faults or {}
    if F.enabled == false then return nil, 'rp.field_off' end
    local record, st = ctx.record, ctx.state
    if t.kind == 'body' or t.kind == 'all' then return nil, 'rp.shop_only' end
    if patchOf(record, t.key) then return nil, 'rp.already' end

    local last = repairCooldown[record.plate] and repairCooldown[record.plate][t.key]
    local cooldown = tonumber(F.cooldown) or 60
    if last and nowSec() - last < cooldown then
        return nil, 'rp.wait', { s = cooldown - (nowSec() - last) }
    end

    local kits = F.kits or {}
    local list = kits[t.kind == 'part' and t.id or t.kind]
    if not list then return nil, 'rp.no_field' end

    local plan = { time = math.max(1000, math.floor(tonumber(F.time) or 9000)), cost = list, field = true }

    if t.kind == 'part' then
        if removedCore(record, t.id) then return nil, 'pf.not_fitted' end
        local from = tonumber(record.parts[t.id]) or 100.0
        local to = M.fieldTarget(from, F.cap, F.gain)
        if not to then return nil, 'rp.field_enough', { cap = math.floor(tonumber(F.cap) or 60) } end
        plan.pose = t.id == 'tyres' and 'wheel' or (t.id == 'brakes' or t.id == 'transmission') and 'under' or 'bonnet'
        plan.apply = function()
            record.parts[t.id] = to
            addPatch(record, t.key, from)
            return { Lp(src, 'rp.sum.part', { part = slotName(src, t), from = math.floor(from), to = math.floor(to) }) }, {}
        end
    elseif t.kind == 'wheel' then
        local state = st.wheels[t.idx] or 0
        if state >= 2 then return nil, 'rp.wheel_gone' end
        if state < 1 then return nil, 'rp.nothing' end
        plan.pose = 'wheel'
        plan.apply = function()
            record.tyres[tostring(t.idx)] = nil
            addPatch(record, t.key, 1)
            return { Lp(src, 'rp.sum.wheel', { wheel = slotName(src, t) }) }, { fix = { t.idx } }
        end
    elseif t.kind == 'enginehp' or t.kind == 'tank' then
        local isEngine = t.kind == 'enginehp'
        local current = isEngine and st.engine or st.tank
        local line = isEngine and (tonumber(faults.engineSmoke) or 400) or (tonumber(faults.tankLeak) or 900)
        local to = M.nativeTarget(current, isEngine and F.engineHp or F.tankHp)
        if current >= line or not to then return nil, 'rp.nothing' end
        plan.pose = isEngine and 'bonnet' or 'under'
        plan.apply = function()
            local field = isEngine and 'engine' or 'tank'
            record[field] = to
            addPatch(record, t.key, current)
            return { Lp(src, 'rp.sum.part', { part = slotName(src, t), from = M.pct(current), to = M.pct(to) }) },
                   { [field] = to }
        end
    end
    return plan
end

local function planShop(src, ctx, t)
    local Wc = W()
    if not Wc.enabled then return nil, 'ws.off' end
    local record, st = ctx.record, ctx.state
    -- The wearing parts keep their own full repair (Repair in the dossier), which the hoist unlocks.
    if t.kind == 'part' then return nil, 'rp.use_repair' end
    local bayId = onHoist(record.plate)
    if not bayId or not playerAtBay(src, bayId) then return nil, 'ws.need_hoist' end
    if not hasTool(src) then return nil, 'ws.need_tool', { item = VehItemName(src, Wc.tool) } end

    local jobs, subs = Wc.jobs or {}, {}
    local function want(kind, idx)
        local job = jobs[kind]
        if job then subs[#subs + 1] = { kind = kind, idx = idx, job = job } end
    end
    local function consider(kind, idx)
        if kind == 'body' and st.body < 990 then want('body')
        elseif kind == 'enginehp' and st.engine < 990 then want('enginehp')
        elseif kind == 'tank' and st.tank < 990 then want('tank')
        elseif kind == 'wheel' and (st.wheels[idx] or 0) >= 1 then want('wheel', idx) end
    end
    if t.kind == 'all' then
        consider('body'); consider('enginehp'); consider('tank')
        for _, idx in ipairs(WHEEL_IDS) do consider('wheel', idx) end
    else
        consider(t.kind, t.idx)
    end
    if #subs == 0 then return nil, 'rp.nothing' end

    local times, costs = {}, {}
    for _, s in ipairs(subs) do
        times[#times + 1] = s.job.time
        costs[#costs + 1] = s.job.cost
    end

    local plan = { time = M.jobTime(times, Wc.allTimeMult), cost = M.sumCosts(costs), pose = 'overhead' }
    plan.apply = function()
        local lines, data, full = {}, {}, false
        for _, s in ipairs(subs) do
            if s.kind == 'body' then
                lines[#lines + 1] = Lp(src, 'rp.sum.part', { part = Lp(src, 'rp.slot.body'), from = M.pct(st.body), to = 100 })
                record.body, data.body, data.deform = 1000.0, 1000.0, true
            elseif s.kind == 'enginehp' then
                lines[#lines + 1] = Lp(src, 'rp.sum.part', { part = Lp(src, 'rp.slot.enginehp'), from = M.pct(st.engine), to = 100 })
                record.engine, data.engine = 1000.0, 1000.0
                VehClearFieldPatch(record, 'enginehp')
            elseif s.kind == 'tank' then
                lines[#lines + 1] = Lp(src, 'rp.sum.part', { part = Lp(src, 'rp.slot.tank'), from = M.pct(st.tank), to = 100 })
                record.tank, data.tank = 1000.0, 1000.0
                VehClearFieldPatch(record, 'tank')
            elseif s.kind == 'wheel' then
                local name = Lp(src, 'rp.wheel.' .. s.idx)
                lines[#lines + 1] = Lp(src, (st.wheels[s.idx] or 0) >= 2 and 'rp.sum.wheel_new' or 'rp.sum.wheel_fixed', { wheel = name })
                if (st.wheels[s.idx] or 0) >= 2 then full = true end
                record.tyres[tostring(s.idx)] = nil
                data.fix = data.fix or {}
                data.fix[#data.fix + 1] = s.idx
                VehClearFieldPatch(record, 'wheel:' .. s.idx)
            end
        end
        -- A wheel that came off only goes back on with the game's full fix, which resets everything else too:
        -- the numbers that should stay go along so the client puts them back straight after.
        if full then
            data.full = true
            data.engine = data.engine or st.engine
            data.body = data.body or st.body
            data.tank = data.tank or st.tank
            local burst = {}
            for _, idx in ipairs(WHEEL_IDS) do
                if (tonumber(record.tyres[tostring(idx)]) or 0) >= 1 then burst[#burst + 1] = idx end
            end
            if #burst > 0 then data.burst = burst end
        end
        return lines, data
    end
    return plan
end

-- Everything that must hold both when a repair starts and when it ends.
local function repairContext(src, plate, job, target)
    if not repairsOn() then return nil, 'rp.off' end
    if job ~= 'field' and job ~= 'shop' then return nil, 'srv.unknown' end
    local t = parseTarget(target)
    if not t then return nil, 'srv.unknown_part' end

    local veh = entityNear(src, plate, (tonumber(RC().range) or 4.5) + 2.0)
    if not veh then return nil, 'srv.not_at' end
    if GetVehiclePedIsIn(GetPlayerPed(src), false) ~= 0 then return nil, 'pf.on_foot' end
    local atWheel = GetPedInVehicleSeat(veh, -1)
    if atWheel and atWheel ~= 0 then return nil, 'pf.occupied' end

    local record = R.get(plate)
    if not record then return nil, 'srv.unknown' end
    if record.scrapped or record.wreckedAt then return nil, 'srv.nothing_fit' end
    if record.locked and not R.hasKey(record, R.charIdOf(src)) then return nil, 'srv.locked' end
    if R.expire then R.expire(record) end

    local ctx = { veh = veh, record = record, state = readState(record, veh), target = t, job = job }
    local plan, key, vars
    if job == 'field' then plan, key, vars = planField(src, ctx, t) else plan, key, vars = planShop(src, ctx, t) end
    if not plan then return nil, key, vars end
    ctx.plan = plan

    -- What the player hands over, resolved now so a missing item is said before any animation.
    local cost, missing
    if plan.field then cost, missing = fieldCost(src, plan.cost)
    else
        missing = missingFrom(src, plan.cost)
        cost = not missing and plan.cost or nil
    end
    if not cost then
        local need = missing or { item = '', amount = 1 }
        return nil, 'srv.need_items', { n = need.amount or 1, item = VehItemName(src, need.item) }
    end
    ctx.cost = cost
    return ctx
end

local repairRules = {
    rateLimit = 400,
    params = { plateRule, { 'enum', values = { 'field', 'shop' } }, { 'string', max = 16 } },
}

BSB.RegisterCallback('vehicles:repairs:begin', function(src, plate, job, target)
    local ctx, key, vars = repairContext(src, plate, job, target)
    if not ctx then repairPending[src] = nil return fail(src, key, vars) end
    local time = ctx.plan.time
    repairPending[src] = { plate = R.clean(plate), job = job, target = target, at = GetGameTimer(), time = time }
    return {
        ok = true, time = time, pose = ctx.plan.pose,
        label = Lp(src, job == 'field' and 'rp.doing_field' or 'rp.doing_shop', { part = slotName(src, ctx.target) }),
    }
end, repairRules)

BSB.RegisterCallback('vehicles:repairs:finish', function(src, plate, job, target)
    local pend = repairPending[src]
    repairPending[src] = nil
    if not pend or pend.plate ~= R.clean(plate) or pend.job ~= job or pend.target ~= target then
        return fail(src, 'pf.not_started')
    end
    local elapsed = GetGameTimer() - pend.at
    if elapsed < pend.time - 600 or elapsed > pend.time + 20000 then return fail(src, 'pf.not_started') end

    local ctx, key, vars = repairContext(src, plate, job, target)
    if not ctx then return fail(src, key, vars) end
    if not take(src, ctx.cost) then return fail(src, 'srv.need_items', { n = 1, item = VehItemName(src, ctx.cost[1].item) }) end

    local lines, data = ctx.plan.apply()
    local record = ctx.record
    if ctx.plan.field then
        local F = FC()
        repairCooldown[record.plate] = repairCooldown[record.plate] or {}
        repairCooldown[record.plate][ctx.target.key] = nowSec()
        lines[#lines + 1] = Lp(src, 'rp.sum.field', {
            min = math.floor(tonumber(F.minutes) or 30),
            cap = math.floor(tonumber(F.cap) or 60),
            risk = math.floor(clamp(tonumber(F.failChance) or 0, 0, 1) * 100 + 0.5),
        })
    end
    local used = {}
    for _, c in ipairs(ctx.cost) do used[#used + 1] = ('%s x%d'):format(VehItemName(src, c.item), c.amount or 1) end
    lines[#lines + 1] = Lp(src, 'rp.sum.used', { items = table.concat(used, ', ') })

    R.touch(record.plate)
    R.save(record)
    push(ctx.veh, data or {}, src)
    if VehRepaired then VehRepaired(src) end

    return { ok = true, summary = lines, parts = record.parts, tyres = record.tyres, field = ctx.plan.field == true }
end, repairRules)

-- The dossier's second read: patches with their expiry, the wheels the server knows about, and the workshop.
BSB.RegisterCallback('vehicles:repairs:state', function(src, plate)
    if not repairsOn() then return { ok = false } end
    local veh = entityNear(src, plate, (tonumber(RC().range) or 4.5) + 4.0)
    if not veh then return fail(src, 'srv.not_at') end
    local record = R.get(plate)
    if not record then return fail(src, 'srv.unknown') end
    if R.expire then R.expire(record) end

    local patches = {}
    for key, p in pairs(patchesOf(record) or {}) do
        if type(p) == 'table' then
            patches[key] = {
                left = M.remaining(nowSec(), p.expiresAt),
                risk = tonumber(p.failChance) or 0,
                cap = tonumber(p.cap),
                field = p.kind == 'field',
            }
        end
    end

    local shop
    if W().enabled then
        local id, h = hoistOf(record.plate)
        local here = (id and bayById(id)) or bayAt(GetEntityCoords(veh))
        local holder = here and bays[here.id]
        shop = {
            bay = here and here.id or nil,
            label = here and here.label or nil,
            up = (h and h.up) or false,
            moving = (h and h.moving) or false,
            atBay = here and playerAtBay(src, here.id) or false,
            busy = (holder and holder.plate ~= record.plate) or false,
            tool = hasTool(src),
            toolItem = W().tool,
            fullOnHoist = W().fullRepairOnHoist ~= false,
        }
    end

    local cooldowns = {}
    local F = FC()
    for key, at in pairs(repairCooldown[record.plate] or {}) do
        local left = (tonumber(F.cooldown) or 60) - (nowSec() - at)
        if left > 0 then cooldowns[key] = left end
    end

    return { ok = true, patches = patches, tyres = record.tyres, shop = shop, cooldowns = cooldowns }
end, { rateLimit = 250, params = { plateRule } })

-- Raising and lowering. The server owns the bay and writes the state bag; every client that has the car
-- streamed moves it the same way (cl_panel.lua), frozen, so it never meets physics while it travels.
BSB.RegisterCallback('vehicles:workshop:hoist', function(src, plate, up)
    if not repairsOn() or not W().enabled then return fail(src, 'ws.off') end
    local veh = entityNear(src, plate, tonumber(W().workRange) or 7.0)
    if not veh then return fail(src, 'srv.not_at') end
    if GetVehiclePedIsIn(GetPlayerPed(src), false) ~= 0 then return fail(src, 'pf.on_foot') end
    for seat = -1, 6 do
        local ped = GetPedInVehicleSeat(veh, seat)
        if ped and ped ~= 0 then return fail(src, 'ws.occupied') end
    end
    local record = R.get(plate)
    if not record then return fail(src, 'srv.unknown') end
    if record.locked and not R.hasKey(record, R.charIdOf(src)) then return fail(src, 'srv.locked') end

    local ms = math.max(1000, math.floor(tonumber(W().raiseMs) or 4000))
    local lift = clamp(tonumber(W().lift) or 1.7, 0.5, 2.5)
    local id, h = hoistOf(record.plate)

    if up then
        if h then return fail(src, h.moving and 'ws.moving' or 'ws.already_up') end
        local at = GetEntityCoords(veh)
        local bay = bayAt(at)
        if not bay then return fail(src, 'ws.no_bay') end
        local other = bays[bay.id]
        if other and other.veh and DoesEntityExist(other.veh) then return fail(src, 'ws.bay_busy') end
        if not playerAtBay(src, bay.id) then return fail(src, 'srv.not_at') end
        local heading = GetEntityHeading(veh)
        local entry = { plate = record.plate, veh = veh, up = false, moving = true,
                        ground = { x = at.x, y = at.y, z = at.z, h = heading } }
        bays[bay.id] = entry
        Entity(veh).state:set('bsHoist', { bay = bay.id, x = at.x, y = at.y, z = at.z, h = heading,
                                           lift = lift, ms = ms, up = true }, true)
        SetTimeout(ms + 300, function()
            if bays[bay.id] == entry then entry.up, entry.moving = true, false end
        end)
        return { ok = true, up = true, ms = ms }
    end

    if not h then return fail(src, 'ws.not_up') end
    if h.moving then return fail(src, 'ws.moving') end
    if not playerAtBay(src, id) then return fail(src, 'srv.not_at') end
    h.up, h.moving = false, true
    local g = h.ground
    Entity(veh).state:set('bsHoist', { bay = id, x = g.x, y = g.y, z = g.z, h = g.h, lift = lift, ms = ms, up = false }, true)
    SetTimeout(ms + 1500, function()
        if bays[id] == h then bays[id] = nil end
        if DoesEntityExist(veh) then Entity(veh).state:set('bsHoist', nil, true) end
    end)
    return { ok = true, up = false, ms = ms }
end, { rateLimit = 800, params = { plateRule, { 'bool' } } })

-- A field repair can give way early while the car is driven (Vehicles.Repairs.field.failChance).
local function drivingPlate(src, plate)
    local ped = GetPlayerPed(src)
    local veh = ped and ped ~= 0 and GetVehiclePedIsIn(ped, false) or 0
    return veh ~= 0 and GetPedInVehicleSeat(veh, -1) == ped and R.clean(GetVehicleNumberPlateText(veh)) == plate
end

function VehRepairsReliabilityPass(seconds, roll)
    if not repairsOn() then return 0 end
    local broke = 0
    for plate, record in pairs(R.registry) do
        local patches = patchesOf(record)
        local src = R.driver and R.driver[plate]
        if type(patches) == 'table' and src and drivingPlate(src, plate) then
            local gave = false
            for _, patch in pairs(patches) do
                if type(patch) == 'table' and patch.kind == 'field' and (tonumber(patch.failChance) or 0) > 0 then
                    local bank, failed = M.reliabilityTick(patch.driven, seconds, FC().checkEvery, patch.failChance, roll or math.random)
                    patch.driven = bank
                    if failed then patch.expiresAt, patch.gaveWay, gave = 0, true, true end
                end
            end
            if gave then
                broke = broke + 1
                R.touch(plate)
                if R.expire then R.expire(record) end
            end
        end
    end
    return broke
end

CreateThread(function()
    local last = os.time()
    while true do
        Wait(15000)
        local t = os.time()
        VehRepairsReliabilityPass(math.min(60, t - last))
        last = t

        -- A car that left its bay, or stopped existing, frees it.
        for id, h in pairs(bays) do
            if not h.veh or not DoesEntityExist(h.veh) then
                bays[id] = nil
            elseif not h.moving then
                local g = h.ground
                local at = GetEntityCoords(h.veh)
                if h.up == false and #(at - vector3(g.x, g.y, g.z)) > 4.0 then bays[id] = nil end
            end
        end
    end
end)

-- Staff: print a workshop bay row for where you stand.
RegisterCommand('bs_workshop_here', function(src)
    if src == 0 then return print('^3[BS VEHICLES]^7 run this in-game, not from the console.') end
    if not IsPlayerAceAllowed(src, 'bs.admin') then return end
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return end
    local at = GetEntityCoords(ped)
    print(("^5[BS VEHICLES]^7 { id = 'name_me', label = 'Name me', x = %.1f, y = %.1f, z = %.1f },"):format(at.x, at.y, at.z))
    TriggerClientEvent('bs:ui:notify', src, { type = 'info', message = Lp(src, 'ws.printed'), duration = 3000 })
end, false)

AddEventHandler('playerDropped', function() repairPending[source] = nil end)

-- A restart must not leave cars hanging in the air: lower every bag this resource wrote.
AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for _, h in pairs(bays) do
        if h.veh and DoesEntityExist(h.veh) then Entity(h.veh).state:set('bsHoist', nil, true) end
    end
end)

exports('WorkshopBays', function() return W().bays or {} end)
