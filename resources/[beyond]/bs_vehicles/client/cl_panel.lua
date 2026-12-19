-- bs_vehicles - the vehicle dossier panel (html/vehicle.css, html/vehicle.js).
-- Presentation and plumbing only: every job this panel starts is the same function the text picker in
-- cl_scavenge.lua and the wheel in cl_radial.lua already called, with the same costs, timings and checks.
-- Vehicles.Parts.classicMenu = true puts the old text picker back.

VehPanel = {}

local function P() return Vehicles.Parts end
local function partsOn() return P().enabled == true end
local function classic() return P().classicMenu == true end

local open = false          -- the panel is up and holds NUI focus
local entity, plate = nil, nil
local busy = false          -- a timed job is running; the panel is hidden while it does

local ICON = {
    engine = 'car_engine', battery = 'battery', radiator = 'car_radiator', brakes = 'veh_brakes',
    tyres = 'tyre_set', transmission = 'car_engine', fuel_pump = 'fuel_pump',
    sparkplug = 'spark_plug', fueltank = 'fuel_tank',
}

local function notify(kind, message, duration)
    TriggerEvent('bs:ui:notify', { type = kind, message = message, duration = duration or 3200 })
end

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

-- A locale key if the language file carries one, the config text otherwise.
local function localised(key, fallback)
    local text = L(key)
    if text ~= key then return text end
    return fallback
end

local function levelOf(value, warn, fail)
    if value <= (fail or 10) then return 'gone' end
    if value <= (warn or 45) then return 'poor' end
    if value < 85 then return 'worn' end
    return 'good'
end

local function word(level)
    return level == 'gone' and L('cond.gone')
        or level == 'poor' and L('cond.poor')
        or level == 'worn' and L('cond.worn') or L('cond.good')
end

local function carried(item)
    if not item or not VehParts or not VehParts.carried then return nil end
    return VehParts.carried(item)
end

-- What a repair costs, and whether the player has it.
local function cost(def)
    local out = {}
    for _, need in ipairs((def and def.repair) or {}) do
        local have = carried(need.item) or 0
        out[#out + 1] = {
            label = Veh.ItemLabel(need.item),
            amount = need.amount or 1,
            have = have >= (need.amount or 1),
        }
    end
    return out
end

-- Inspection faults, field repairs and the workshop (Vehicles.Repairs, Vehicles.Workshop)

local function RC() return Vehicles.Repairs or {} end
local function repairsOn() return RC().enabled == true end
local function WS() return Vehicles.Workshop or {} end

local summary = nil         -- lines from the last repair, shown once on the next paint

local function chips(list)
    local out, all = {}, true
    for _, need in ipairs(list or {}) do
        local have = (carried(need.item) or 0) >= (need.amount or 1)
        if not have then all = false end
        out[#out + 1] = { label = Veh.ItemLabel(need.item), amount = need.amount or 1, have = have }
    end
    return out, all
end

local function patchInfo(rs, key)
    local p = rs and rs.patches and rs.patches[key]
    if type(p) ~= 'table' then return nil end
    return { left = tonumber(p.left) or 0, risk = math.floor((tonumber(p.risk) or 0) * 100 + 0.5),
             cap = tonumber(p.cap), field = p.field == true }
end

local function hoistedHere(rs)
    local s = rs and rs.shop
    return (s and s.up and not s.moving and s.atBay) and true or false
end

-- The roadside fix for one slot: what it takes, and whether it can be done now.
local function fieldInfo(kitKey, possible, rs, key)
    local F = RC().field or {}
    if F.enabled == false then return nil end
    local list = (F.kits or {})[kitKey]
    if not list then return nil end
    local need, have = chips(list)
    local any = (F.anyKit and F.anyKit ~= '') and F.anyKit or nil
    local anyHave = any and (carried(any) or 0) > 0 or false
    local wait = rs and rs.cooldowns and tonumber(rs.cooldowns[key]) or nil
    local blocked = patchInfo(rs, key) ~= nil or wait ~= nil
    return {
        need = need, any = any and Veh.ItemLabel(any) or nil, anyHave = anyHave, wait = wait,
        possible = possible and not blocked,
        can = (possible and not blocked and (have or anyHave)) and true or false,
    }
end

-- The workshop job for one slot.
local function shopInfo(jobKey, possible, rs)
    if not WS().enabled or not rs or not rs.shop then return nil end
    local job = (WS().jobs or {})[jobKey]
    if not job then return nil end
    local need, have = chips(job.cost)
    return {
        need = need, time = tonumber(job.time), possible = possible, job = jobKey,
        can = (possible and hoistedHere(rs) and rs.shop.tool and have) and true or false,
    }
end

local function fault(key, level, vars) return { text = L(key, vars), level = level or '' } end

local function wearFaults(part, value, gone)
    if gone then return { fault('rp.f.missing', 'bad') } end
    if value <= (part.fail or 0) then return { fault('rp.f.failed', 'bad') } end
    if value <= (part.warn or 50) then return { fault('rp.f.failing', 'warn') } end
    if value < 85 then return { fault('rp.f.worn') } end
    return {}
end

local function addPatchFault(row)
    if row.patch then
        row.faults[#row.faults + 1] = fault(row.patch.field and 'rp.f.field' or 'rp.f.patched', 'warn')
    end
end

local function decorateWear(row, part, value, gone, rs)
    row.faults = wearFaults(part, value, gone)
    row.patch = patchInfo(rs, part.id)
    addPatchFault(row)
    local cap = tonumber((RC().field or {}).cap) or 60
    row.field = fieldInfo(part.id, (not gone) and value < cap, rs, part.id)
    if row.field then row.can.field = row.field.can end
    -- With the workshop on, the full repair waits for a hoist; the roadside fixes do not.
    if WS().enabled and WS().fullRepairOnHoist ~= false and not hoistedHere(rs) and row.can.repair ~= nil then
        row.can.repair = false
        row.repairNote = L('rp.need_hoist_note')
    end
end

local function wheelsOf(vehicle)
    local n = GetVehicleNumberOfWheels(vehicle) or 4
    if n <= 2 then return { 0, 4 } end
    if n >= 6 then return { 0, 1, 2, 3, 4, 5 } end
    return { 0, 1, 4, 5 }
end

-- Engine block, bodywork, fuel tank and each wheel, read off the car itself.
local function nativeRows(rows, missing, rs, shopJobs)
    if not entity or not DoesEntityExist(entity) then return end
    local Fa = RC().faults or {}
    local smoke, dead = tonumber(Fa.engineSmoke) or 400, tonumber(Fa.engineDead) or 100

    local function finish(row)
        addPatchFault(row)
        row.can = {}
        if row.field then row.can.field = row.field.can end
        if row.shop then
            row.can.shop = row.shop.can
            if row.shop.possible then shopJobs[#shopJobs + 1] = row.shop.job end
        end
        rows[#rows + 1] = row
    end

    local eng = GetVehicleEngineHealth(entity)
    local engLevel = eng <= dead and 'gone' or eng < smoke and 'poor' or eng < 850 and 'worn' or 'good'
    local engFaults = {}
    if eng <= dead then engFaults[1] = fault('rp.f.seized', 'bad')
    elseif eng < smoke then engFaults[1] = fault('rp.f.smoking', 'warn')
    elseif eng < 850 then engFaults[1] = fault('rp.f.damaged') end
    finish({
        id = 'enginehp', label = L('rp.slot.enginehp'), icon = 'car_engine',
        value = clamp(math.floor(eng / 10), 0, 100), level = engLevel, state = word(engLevel),
        symptom = L('rp.sym.enginehp'), faults = engFaults, need = {},
        patch = patchInfo(rs, 'enginehp'),
        field = fieldInfo('enginehp', eng < smoke, rs, 'enginehp'),
        shop = shopInfo('enginehp', eng < 990, rs),
    })

    local body = GetVehicleBodyHealth(entity)
    local bodyLevel = body < (tonumber(Fa.bodyWrecked) or 400) and 'gone'
        or body < (tonumber(Fa.bodyDented) or 850) and 'poor' or body < 950 and 'worn' or 'good'
    local bodyFaults = {}
    if bodyLevel == 'gone' then bodyFaults[#bodyFaults + 1] = fault('rp.f.crumpled', 'bad')
    elseif bodyLevel == 'poor' then bodyFaults[#bodyFaults + 1] = fault('rp.f.dented', 'warn') end
    local doors = 0
    for door = 0, 5 do
        if GetIsDoorValid(entity, door) and IsVehicleDoorDamaged(entity, door) then doors = doors + 1 end
    end
    if doors > 0 then bodyFaults[#bodyFaults + 1] = fault('rp.f.doors', 'warn', { n = doors }) end
    if GetIsLeftVehicleHeadlightDamaged(entity) or GetIsRightVehicleHeadlightDamaged(entity) then
        bodyFaults[#bodyFaults + 1] = fault('rp.f.lights', 'warn')
    end
    finish({
        id = 'body', label = L('rp.slot.body'), icon = 'car_door',
        value = clamp(math.floor(body / 10), 0, 100), level = bodyLevel, state = word(bodyLevel),
        symptom = L('rp.sym.body'), faults = bodyFaults, need = {}, fieldNone = L('rp.shop_only_note'),
        shop = shopInfo('body', body < 990, rs),
    })

    if not missing.fueltank then
        local tank = GetVehiclePetrolTankHealth(entity)
        local leak = tonumber(Fa.tankLeak) or 900
        local tankLevel = tank <= 300 and 'gone' or tank < leak and 'poor' or tank < 980 and 'worn' or 'good'
        finish({
            id = 'tank', label = L('rp.slot.tank'), icon = 'fuel_tank',
            value = clamp(math.floor(tank / 10), 0, 100), level = tankLevel, state = word(tankLevel),
            symptom = L('rp.sym.tank'), need = {},
            faults = tank < leak and { fault('rp.f.leaking', 'bad') } or {},
            patch = patchInfo(rs, 'tank'),
            field = fieldInfo('tank', tank < leak, rs, 'tank'),
            shop = shopInfo('tank', tank < 990, rs),
        })
    end

    for _, idx in ipairs(wheelsOf(entity)) do
        local key = 'wheel:' .. idx
        local s = tonumber(rs and rs.tyres and rs.tyres[tostring(idx)]) or 0
        if s == 0 and IsVehicleTyreBurst(entity, idx, false) then s = 1 end
        local shredded = s == 1 and IsVehicleTyreBurst(entity, idx, true)
        local level = s >= 2 and 'gone' or s == 1 and 'poor' or 'good'
        local faults = {}
        if s >= 2 then faults[1] = fault('rp.f.wheel_gone', 'bad')
        elseif shredded then faults[1] = fault('rp.f.shredded', 'bad')
        elseif s == 1 then faults[1] = fault('rp.f.flat', 'warn') end
        finish({
            id = key, label = L('rp.wheel.' .. idx), icon = 'tyre_set',
            value = s >= 2 and 0 or s == 1 and (shredded and 5 or 25) or 100,
            missing = s >= 2, level = level, state = s >= 2 and L('radial.missing') or word(level),
            symptom = L('rp.sym.wheel'), faults = faults, need = {},
            patch = patchInfo(rs, key),
            field = fieldInfo('wheel', s == 1, rs, key),
            shop = shopInfo('wheel', s >= 1, rs),
        })
    end
end

-- The fitted-part definition (config_parts.lua) whose condition is this wearing part.
local function fittedFor(coreId)
    for id, def in pairs((partsOn() and P().fitted) or {}) do
        if def.core == coreId then return id, def end
    end
end

-- Building the payload

local function build(state, fit, rs)
    -- record.missing is a list of part ids on the client; the server keeps it keyed. Read either shape.
    local missing = {}
    if type(state.missing) == 'table' then
        for key, value in pairs(state.missing) do
            if type(value) == 'string' then missing[value] = true
            elseif value == true and type(key) == 'string' then missing[key] = true end
        end
    end

    local rows, total, counted = {}, 0.0, 0

    for _, part in ipairs(Vehicles.Parts) do
        local value = clamp(math.floor(tonumber(state.parts and state.parts[part.id]) or 100), 0, 100)
        local gone = missing[part.id] == true
        local fitId, fitDef = fittedFor(part.id)
        local fitRow = fit and fitId and fit.parts and fit.parts[fitId] or nil
        if fitRow and fitRow.removed then gone = true end
        if fitRow and not fitRow.removed then
            value = clamp(math.floor(tonumber(fitRow.condition) or value), 0, 100)
        end

        local level = gone and 'gone' or levelOf(value, part.warn, part.fail)
        if not gone then total, counted = total + value, counted + 1 end

        local row = {
            id = fitId or part.id,
            label = Veh.PartLabel(part),
            icon = ICON[part.id] or 'wrench',
            value = gone and 0 or value,
            missing = gone,
            level = level,
            state = gone and L('radial.missing') or word(level),
            symptom = localised('vp.sym.' .. part.id, part.symptom),
            wear = tonumber(part.wearPerKm),
            need = cost(part),
            can = {
                repair = (not gone) and value < 99,
                tempfix = (not gone) and value <= (part.fail or 0),
            },
        }
        if repairsOn() then decorateWear(row, part, value, gone, rs) end

        -- Pulling it out and bolting another one in is the parts feature; without it the part only wears and is fixed.
        if fitId and fitDef and fitRow then
            row.item = Veh.ItemLabel(fitDef.item)
            row.carried = carried(fitDef.item) or 0
            row.time = tonumber(fitDef.time)
            row.fitted = not fitRow.removed
            row.can.fit = fitRow.removed and row.carried > 0
            row.can.remove = (not fitRow.removed) and fitDef.removable ~= false
        elseif missing[part.id] then
            -- A world spawn that never had one: bs_world fits it from the bag (World.Fit).
            local def
            for _, m in ipairs(Vehicles.Missing or {}) do if m.id == part.id then def = m end end
            if def then
                row.id = 'world:' .. def.id
                row.item = Veh.ItemLabel(def.item)
                row.carried = carried(def.item) or 0
                row.fitted = false
                row.can.fit = row.carried > 0
            end
        end

        rows[#rows + 1] = row
    end

    -- Faults the game itself keeps: engine block, bodywork, tank, wheels.
    local shopJobs = {}
    if repairsOn() then nativeRows(rows, missing, rs, shopJobs) end

    -- The fuel pump is not in the wear list; it lives with the fitted parts.
    local pumpDef = (partsOn() and P().fitted or {}).fuel_pump
    local pumpRow = fit and fit.parts and fit.parts.fuel_pump
    if pumpDef and pumpRow then
        local gone = pumpRow.removed == true
        local value = clamp(math.floor(tonumber(pumpRow.condition) or 0), 0, 100)
        local level = gone and 'gone' or levelOf(value, pumpDef.warn, pumpDef.fail)
        local count = carried(pumpDef.item) or 0
        rows[#rows + 1] = {
            id = 'fuel_pump',
            label = VehParts.name('fuel_pump'),
            icon = ICON.fuel_pump,
            value = gone and 0 or value,
            missing = gone,
            level = level,
            state = gone and L('radial.missing') or word(level),
            symptom = localised('vp.sym.fuel_pump', nil),
            wear = tonumber(pumpDef.wearPerKm),
            item = Veh.ItemLabel(pumpDef.item),
            carried = count,
            time = tonumber(pumpDef.time),
            fitted = not gone,
            need = {},
            can = { fit = gone and count > 0, remove = (not gone) and pumpDef.removable ~= false },
        }
    end

    -- Spark plug and fuel tank: missing on world spawns, not part of the wear list either.
    for _, def in ipairs(Vehicles.Missing or {}) do
        local known = false
        for _, part in ipairs(Vehicles.Parts) do if part.id == def.id then known = true end end
        if not known and missing[def.id] then
            local count = carried(def.item) or 0
            rows[#rows + 1] = {
                id = 'world:' .. def.id,
                label = Veh.PartLabel(def),
                icon = ICON[def.id] or 'wrench',
                value = 0, missing = true, level = 'gone',
                state = L('radial.missing'),
                item = Veh.ItemLabel(def.item), carried = count, fitted = false,
                need = {}, can = { fit = count > 0 },
            }
        end
    end

    local upgrades = {}
    for _, id in ipairs((partsOn() and P().upgradeOrder) or {}) do
        local def = (P().upgrades or {})[id]
        if def then
            local on = fit and fit.upgrades and fit.upgrades[id] == true
            local count = carried(def.item) or 0
            upgrades[#upgrades + 1] = {
                id = id,
                label = VehParts.name(id),
                icon = id,
                fitted = on,
                carried = count,
                item = Veh.ItemLabel(def.item),
                time = tonumber(def.time),
                need = {},
                can = { fit = (not on) and count > 0, remove = on and def.removable ~= false },
            }
        end
    end

    local tags = {}
    tags[#tags + 1] = { text = state.locked and L('radial.locked') or L('common.unlocked'),
        level = state.locked and 'warn' or 'ok' }
    if state.wrecked or state.scrapped then
        tags[#tags + 1] = { text = L('vp.tag.wrecked'), level = 'bad' }
    end
    if not state.owned then
        tags[#tags + 1] = { text = L('vp.tag.unowned'), level = '' }
    elseif state.mine then
        tags[#tags + 1] = { text = L('vp.tag.yours'), level = 'ok' }
    else
        tags[#tags + 1] = { text = L('vp.tag.claimed'), level = 'warn' }
    end

    -- The workshop strip: the bay this car stands on, the hoist, and everything the hoist can do in one go.
    local shop = nil
    if repairsOn() and WS().enabled and rs and rs.shop then
        local s = rs.shop
        local lists = {}
        for _, job in ipairs(shopJobs) do lists[#lists + 1] = ((WS().jobs or {})[job] or {}).cost end
        local merged, order = {}, {}
        for _, list in ipairs(lists) do
            for _, c in ipairs(list or {}) do
                if not merged[c.item] then order[#order + 1] = c.item; merged[c.item] = 0 end
                merged[c.item] = merged[c.item] + (c.amount or 1)
            end
        end
        local sum = {}
        for _, item in ipairs(order) do sum[#sum + 1] = { item = item, amount = merged[item] } end
        local need, have = chips(sum)
        shop = {
            label = s.label, onBay = s.bay ~= nil, atBay = s.atBay == true, up = s.up == true,
            moving = s.moving == true, busy = s.busy == true, tool = s.tool == true,
            toolLabel = s.toolItem and Veh.ItemLabel(s.toolItem) or nil,
            canUp = (s.bay ~= nil and not s.up and not s.moving and not s.busy and s.atBay) and true or false,
            canDown = (s.up and not s.moving and s.atBay) and true or false,
            jobs = #shopJobs, allNeed = need,
            allCan = (#shopJobs > 0 and hoistedHere(rs) and s.tool and have) and true or false,
        }
    end

    local lines = summary
    summary = nil

    local overall = counted > 0 and (total / counted) or 0.0
    return {
        repairs = repairsOn(),
        shop = shop,
        summary = lines,
        action = 'vehiclePanel',
        plate = plate,
        model = Veh.ModelName(entity):upper(),
        partsOn = partsOn(),
        fuel = tonumber(state.fuel),
        overall = overall,
        overallLevel = levelOf(overall, 55, 20),
        tags = tags,
        parts = rows,
        upgrades = upgrades,
    }
end

-- Opening, refreshing and closing

local function close(silent)
    if not open then return end
    open, entity, plate = false, nil, nil
    SetNuiFocus(false, false)
    if not silent then SendNUIMessage({ action = 'vehiclePanelClose' }) end
    TriggerEvent('bs:ui:closed', 'vehiclepanel')
end

-- Reads the car again and repaints. Returns false when the car or the player moved out of reach.
local function refresh(focus)
    if not entity or not DoesEntityExist(entity) then
        close()
        return false
    end

    local state = Veh.State(entity)
    if not state then
        close()
        notify('warn', L('radial.unknown'))
        return false
    end
    plate = state.plate or plate

    local fit
    if partsOn() and VehParts and VehParts.stateOf then
        fit = VehParts.stateOf(entity)       -- notifies by itself when the server says no
    end

    -- Patches with their expiry, the wheels the server knows about, and the workshop bay (Vehicles.Repairs).
    local rs
    if repairsOn() then
        local result = BSB.Await('vehicles:repairs:state', 6000, plate)
        if result and result.ok then rs = result end
    end
    if not entity or not DoesEntityExist(entity) then
        close()
        return false
    end

    if focus then SetNuiFocus(true, true) end
    SendNUIMessage(build(state, fit, rs))
    return true
end

--- Shows the dossier for a vehicle. Returns false when it cannot (classic menu, or no plate to read).
function VehPanel.Open(vehicle)
    if classic() then return false end
    if not vehicle or not DoesEntityExist(vehicle) then return false end

    entity, plate = vehicle, Veh.Plate(vehicle)
    if not plate then
        entity = nil
        return false
    end

    open = true
    TriggerEvent('bs:ui:opened', 'vehiclepanel')
    if not refresh(true) then return false end
    return true
end

function VehPanel.IsOpen() return open end

-- Running a job: the panel steps aside so the progress bar and the animation are visible, then comes back.
local function run(fn)
    if busy then return end
    busy = true
    local vehicle, carPlate = entity, plate

    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'vehiclePanelHide' })

    CreateThread(function()
        local ok, err = pcall(fn, vehicle, carPlate)
        if not ok then
            print(('^1[BeyondSurvival]^7 (vehicles) dossier action failed: %s'):format(tostring(err)))
        end
        busy = false
        if open and entity == vehicle then refresh(true) end
    end)
end

-- A field or workshop repair: the server says how long and how, the pose and the progress bar show it,
-- and the server checks everything again before anything changes (vehicles:repairs:begin / finish).
local function repairJob(vehicle, carPlate, job, target)
    local begun = BSB.Await('vehicles:repairs:begin', 6000, carPlate, job, target)
    if not begun or not begun.ok then
        PlaySoundFrontend(-1, 'ERROR', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
        return notify('warn', (begun and begun.error) or L('pf.cant'))
    end

    local time = tonumber(begun.time) or 8000
    local ped = PlayerPedId()
    PlaySoundFrontend(-1, 'NAV_UP_DOWN', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
    local stop = Wear.PlayPose(vehicle, begun.pose or 'bonnet', time + 1500)
    local from = GetEntityCoords(ped)
    pcall(function() exports.bs_interactions:Progress(begun.label or L('rp.working'), time) end)

    local started, cancelled = GetGameTimer(), false
    local limit = tonumber(RC().cancelMove) or 1.5
    while GetGameTimer() - started < time do
        Wait(100)
        if not DoesEntityExist(vehicle) or #(GetEntityCoords(ped) - from) > limit
           or IsPedRagdoll(ped) or IsEntityDead(ped) or IsPedInAnyVehicle(ped, false) then
            cancelled = true
            break
        end
    end
    stop()
    if cancelled then
        pcall(function() exports.bs_interactions:CancelProgress() end)
        return notify('warn', L('common.stopped'))
    end

    local result = BSB.Await('vehicles:repairs:finish', 8000, carPlate, job, target)
    if not result or not result.ok then
        PlaySoundFrontend(-1, 'ERROR', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
        return notify('warn', (result and result.error) or L('pf.cant'))
    end

    if Veh.current and Veh.current.plate == carPlate and type(result.parts) == 'table' then
        Veh.current.parts = result.parts
    end
    if job == 'field' then
        PlaySoundFrontend(-1, 'PICK_UP', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
    else
        PlaySoundFrontend(-1, 'TIMER_STOP', 'HUD_MINI_GAME_SOUNDSET', true)
    end
    summary = type(result.summary) == 'table' and result.summary or nil
    notify('success', summary and table.concat(summary, '\n') or L('rp.done'), 7000)
end

local function hoistJob(vehicle, carPlate, up)
    local result = BSB.Await('vehicles:workshop:hoist', 6000, carPlate, up == true)
    if not result or not result.ok then
        PlaySoundFrontend(-1, 'ERROR', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
        return notify('warn', (result and result.error) or L('pf.cant'))
    end
    PlaySoundFrontend(-1, 'NAV_UP_DOWN', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
    local ms = tonumber(result.ms) or 4000
    pcall(function() exports.bs_interactions:Progress(L(up and 'ws.raising' or 'ws.lowering'), ms) end)
    Wait(ms + 500)
    PlaySoundFrontend(-1, 'TIMER_STOP', 'HUD_MINI_GAME_SOUNDSET', true)
end

RegisterNUICallback('vehPanelClose', function(_, cb)
    close(true)
    cb({ ok = true })
end)

RegisterNUICallback('vehPanelAction', function(data, cb)
    if not open or busy or type(data) ~= 'table' then return cb({ ok = false }) end

    local id, action = data.id, data.action
    if type(id) ~= 'string' or type(action) ~= 'string' then return cb({ ok = false }) end

    -- Looking closer is a re-read of the record: no cost, no timer.
    if action == 'inspect' then
        refresh(false)
        return cb({ ok = true })
    end

    local ped = PlayerPedId()
    if IsPedInAnyVehicle(ped, false) then
        return cb({ ok = false, error = L('pf.on_foot') })
    end

    local world = id:match('^world:(.+)$')

    if action == 'fit' and world then
        if not World then return cb({ ok = false, error = L('pf.cant') }) end
        run(function(vehicle) World.Fit(vehicle, world) end)
        return cb({ ok = true })
    end

    if action == 'fit' or action == 'remove' then
        if not partsOn() then return cb({ ok = false, error = L('pf.off') }) end
        if not VehParts or not VehParts.work then return cb({ ok = false, error = L('pf.cant') }) end
        local job = action == 'fit' and 'install' or 'remove'
        run(function(vehicle, carPlate) VehParts.work(vehicle, carPlate, job, id) end)
        return cb({ ok = true })
    end

    if action == 'repair' or action == 'tempfix' then
        if not VehRepair then return cb({ ok = false, error = L('pf.cant') }) end
        -- Only the wearing parts are repaired; a pulled part or an upgrade is fitted, not fixed.
        local def
        for _, part in ipairs(Vehicles.Parts) do if part.id == id then def = part end end
        if not def then return cb({ ok = false, error = L('srv.unknown_part') }) end
        local label = Veh.PartLabel(def)
        if action == 'repair' then
            run(function(vehicle, carPlate) VehRepair.part(vehicle, carPlate, id, label) end)
        else
            run(function(vehicle, carPlate) VehRepair.tempfix(vehicle, carPlate, id, label) end)
        end
        return cb({ ok = true })
    end

    -- Vehicles.Repairs: roadside fixes, workshop jobs and the hoist. All checked again on the server.
    if action == 'field' or action == 'shop' then
        if not repairsOn() then return cb({ ok = false, error = L('rp.off') }) end
        if #id > 16 then return cb({ ok = false }) end
        run(function(vehicle, carPlate) repairJob(vehicle, carPlate, action, id) end)
        return cb({ ok = true })
    end
    if action == 'hoist_up' or action == 'hoist_down' then
        if not repairsOn() or not WS().enabled then return cb({ ok = false, error = L('ws.off') }) end
        run(function(vehicle, carPlate) hoistJob(vehicle, carPlate, action == 'hoist_up') end)
        return cb({ ok = true })
    end

    cb({ ok = false })
end)

-- Anything else taking the screen closes the dossier, as every other panel does.
AddEventHandler('bs:ui:opened', function(what)
    if what ~= 'vehiclepanel' then close() end
end)

-- Walking away, getting in, or dying closes it too.
CreateThread(function()
    while true do
        Wait(700)
        if open and not busy then
            local ped = PlayerPedId()
            if not entity or not DoesEntityExist(entity) or IsEntityDead(ped)
               or #(GetEntityCoords(ped) - GetEntityCoords(entity)) > (Vehicles.Settings.lockRange or 8.0) + 2.0 then
                close()
            end
        end
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource == GetCurrentResourceName() and open then SetNuiFocus(false, false) end
end)

-- Inspection (Vehicles.Repairs): a short look at the car, then the condition screen.
-- The same car opens straight away for inspectKeep seconds afterwards, unless the look is asked for again.

local inspectedAt = {}      -- [plate] = GetGameTimer()
local inspecting = false

function VehPanel.Inspect(vehicle, force)
    if not repairsOn() or classic() or inspecting then return false end
    if not vehicle or not DoesEntityExist(vehicle) then return false end
    local carPlate = Veh.Plate(vehicle)
    if not carPlate then return false end
    local keep = (tonumber(RC().inspectKeep) or 120) * 1000
    local recent = inspectedAt[carPlate] and GetGameTimer() - inspectedAt[carPlate] < keep
    if not recent or force then
        inspecting = true
        local ok, result = pcall(Wear.Diagnose, vehicle)
        inspecting = false
        if not ok or not result then
            notify('warn', L('radial.cant_look'))
            return true
        end
        inspectedAt[carPlate] = GetGameTimer()
    end
    return VehPanel.Open(vehicle)
end

-- Putting a repair on the car. Health and wheels only change on the machine that owns the entity, so the
-- server sends this to the owner (and to the mechanic). Values are absolute, so a second copy does no harm.
RegisterNetEvent('bs:vehicles:repairs:apply', function(netId, data)
    if type(data) ~= 'table' or not NetworkDoesNetworkIdExist(netId) then return end
    local veh = NetworkGetEntityFromNetworkId(netId)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return end
    if not NetworkHasControlOfEntity(veh) then
        NetworkRequestControlOfEntity(veh)
        local waited = 0
        while not NetworkHasControlOfEntity(veh) and waited < 1000 do Wait(50); waited = waited + 50 end
        if not NetworkHasControlOfEntity(veh) then return end
    end
    -- A lost wheel only goes back on with the full fix, which resets everything; the server sent what to keep.
    if data.full then SetVehicleFixed(veh) end
    if tonumber(data.engine) then SetVehicleEngineHealth(veh, tonumber(data.engine) + 0.0) end
    if tonumber(data.body) then SetVehicleBodyHealth(veh, tonumber(data.body) + 0.0) end
    if data.deform then SetVehicleDeformationFixed(veh) end
    if tonumber(data.tank) then SetVehiclePetrolTankHealth(veh, tonumber(data.tank) + 0.0) end
    for _, idx in ipairs(type(data.fix) == 'table' and data.fix or {}) do
        local wheel = math.tointeger(tonumber(idx))
        if wheel then SetVehicleTyreFixed(veh, wheel) end
    end
    for _, idx in ipairs(type(data.burst) == 'table' and data.burst or {}) do
        local wheel = math.tointeger(tonumber(idx))
        if wheel then SetVehicleTyreBurst(veh, wheel, true, 1000.0) end
    end
end)

-- The hoist. The server writes Entity(veh).state.bsHoist = { x, y, z, h, lift, ms, up } and every client that
-- has the car streamed moves it the same way, frozen the whole time, so it never meets physics while it travels.
-- Lowered, it is set down at the exact spot it was raised from before it is let go, so it cannot be flung.

local hoisted = {}          -- [entity] = { bag, from, to, start, z, settled }

local function ease(t) return t * t * (3.0 - 2.0 * t) end

local function settle(veh, bag)
    if not DoesEntityExist(veh) then return end
    SetEntityCoordsNoOffset(veh, bag.x + 0.0, bag.y + 0.0, bag.z + 0.0, false, false, false)
    SetEntityHeading(veh, bag.h + 0.0)
    SetEntityVelocity(veh, 0.0, 0.0, 0.0)
    FreezeEntityPosition(veh, false)
    if NetworkHasControlOfEntity(veh) then SetVehicleOnGroundProperly(veh) end
end

local function validBag(bag)
    return type(bag) == 'table' and tonumber(bag.x) and tonumber(bag.y) and tonumber(bag.z)
        and tonumber(bag.h) and tonumber(bag.lift) and tonumber(bag.ms)
end

-- animate: the change was seen as it happened; otherwise (streamed in later) the car is put straight where it belongs.
local function track(veh, bag, animate)
    local h = hoisted[veh]
    if not validBag(bag) then
        if h then
            if not h.settled then settle(veh, h.bag) end
            hoisted[veh] = nil
        end
        return
    end
    if h and h.bag.up == bag.up then return end
    local top, ground = bag.z + bag.lift, bag.z
    local to = bag.up and top or ground
    local from = (h and h.z) or (bag.up and ground or top)
    if not animate and not h then from = to end
    hoisted[veh] = { bag = bag, from = from, to = to, start = GetGameTimer(), z = from, settled = false }
end

---@diagnostic disable-next-line: param-type-mismatch
AddStateBagChangeHandler('bsHoist', nil, function(bagName, _, value)
    if type(bagName) ~= 'string' then return end
    local veh = GetEntityFromStateBagName(bagName)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return end
    track(veh, value, true)
end)

-- Moving, holding, and keeping people out of a car on the hoist.
CreateThread(function()
    local lastHold = 0
    while true do
        if next(hoisted) == nil then
            Wait(500)
        else
            Wait(0)
            local now = GetGameTimer()
            local ped = PlayerPedId()
            local pedAt = GetEntityCoords(ped)
            local near = false
            local hold = now - lastHold > 1000
            if hold then lastHold = now end
            for veh, h in pairs(hoisted) do
                if not DoesEntityExist(veh) then
                    hoisted[veh] = nil
                elseif not h.settled then
                    local t = math.min(1.0, (now - h.start) / math.max(1, h.bag.ms))
                    local moving = t < 1.0
                    if moving or hold then
                        h.z = h.from + (h.to - h.from) * ease(t)
                        FreezeEntityPosition(veh, true)
                        SetEntityCoordsNoOffset(veh, h.bag.x + 0.0, h.bag.y + 0.0, h.z, false, false, false)
                        SetEntityHeading(veh, h.bag.h + 0.0)
                    end
                    if not moving and not h.bag.up then
                        settle(veh, h.bag)
                        h.settled = true
                    end
                    if #(pedAt - GetEntityCoords(veh)) < 6.0 then near = true end
                    if GetVehiclePedIsIn(ped, false) == veh then TaskLeaveVehicle(ped, veh, 16) end
                end
            end
            if near then
                DisableControlAction(0, 23, true)   -- enter vehicle
                DisableControlAction(0, 75, true)   -- exit vehicle
            end
        end
    end
end)

-- Cars that stream in already on a hoist, and cars whose bag went away while out of range.
CreateThread(function()
    while true do
        Wait(1000)
        local at = GetEntityCoords(PlayerPedId())
        for _, veh in ipairs(GetGamePool('CVehicle')) do
            if #(GetEntityCoords(veh) - at) < 120.0 then
                local bag = Entity(veh).state.bsHoist
                if bag and not hoisted[veh] then track(veh, bag, false)
                elseif not bag and hoisted[veh] then track(veh, nil, false) end
            end
        end
    end
end)

-- Bays: a marker on the ground, a blip, and an optional local prop (Vehicles.Workshop.prop).

local blips, props = {}, {}

local function clearBays()
    for _, blip in pairs(blips) do if DoesBlipExist(blip) then RemoveBlip(blip) end end
    for _, obj in pairs(props) do if DoesEntityExist(obj) then DeleteEntity(obj) end end
    blips, props = {}, {}
end

local function placeBays()
    clearBays()
    local W = WS()
    for _, bay in ipairs(W.bays or {}) do
        local x, y, z = tonumber(bay.x), tonumber(bay.y), tonumber(bay.z)
        if x and y and z then
            if W.blips ~= false then
                local blip = AddBlipForCoord(x, y, z)
                SetBlipSprite(blip, tonumber(W.blipSprite) or 446)
                SetBlipScale(blip, 0.7)
                SetBlipColour(blip, 47)
                SetBlipAsShortRange(blip, true)
                BeginTextCommandSetBlipName('STRING')
                AddTextComponentSubstringPlayerName(bay.label or L('ws.blip'))
                EndTextCommandSetBlipName(blip)
                blips[#blips + 1] = blip
            end
            if type(W.prop) == 'string' and W.prop ~= '' then
                local model = joaat(W.prop)
                if IsModelInCdimage(model) then
                    RequestModel(model)
                    local waited = 0
                    while not HasModelLoaded(model) and waited < 3000 do Wait(50); waited = waited + 50 end
                    if HasModelLoaded(model) then
                        local obj = CreateObjectNoOffset(model, x, y, z - 1.0, false, false, false)
                        FreezeEntityPosition(obj, true)
                        props[#props + 1] = obj
                        SetModelAsNoLongerNeeded(model)
                    end
                end
            end
        end
    end
end

CreateThread(function()
    local shown = false
    while true do
        local want = repairsOn() and WS().enabled == true
        if want ~= shown then
            shown = want
            if want then placeBays() else clearBays() end
        end
        local sleep = 2000
        if want and WS().marker ~= false then
            local at = GetEntityCoords(PlayerPedId())
            local radius = tonumber(WS().bayRadius) or 3.5
            for _, bay in ipairs(WS().bays or {}) do
                local x, y, z = tonumber(bay.x), tonumber(bay.y), tonumber(bay.z)
                if x and y and z and #(at - vector3(x, y, z)) < 30.0 then
                    sleep = 0
                    local d = radius * 2.0
                    ---@diagnostic disable-next-line: param-type-mismatch
                    DrawMarker(1, x, y, z - 0.98, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, d, d, 0.25, 224, 140, 70, 45, false, false, 2, false, nil, nil, false)
                end
            end
        end
        Wait(sleep)
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    clearBays()
    for veh, h in pairs(hoisted) do
        if DoesEntityExist(veh) and not h.settled then settle(veh, h.bag) end
    end
end)
