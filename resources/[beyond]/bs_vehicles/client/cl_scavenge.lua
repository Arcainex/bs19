-- bs_vehicles - fitted parts and upgrades (client). See config/config_parts.lua.
-- The server owns what is fitted; this file shows it, runs the fit/remove work, and applies what the wear model
-- in cl_parts.lua does not already do: a car with no engine or fuel pump, armour, the ram bar, running hot, turbo lag.

local function P() return Vehicles.Parts end
local function S() return P().settings or {} end
local function on() return P().enabled == true end

local WHEELS = { 0, 1, 4, 5 }

local current = nil         -- what is fitted to the car we are in: { plate, parts = { [id] = { condition, removed } }, upgrades }
local powerMult = 1.0       -- read by cl_parts.lua every frame
local heat = 0.0            -- 0..1, local to the driver
local stalledUntil = 0
local turbo = false

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

local function safe(fn, ...)
    if type(fn) ~= 'function' then return end
    pcall(fn, ...)
end

local function notify(kind, message, duration)
    TriggerEvent('bs:ui:notify', { type = kind, message = message, duration = duration or 3200 })
end

local function partName(id) return L('pf.name.' .. id) end

-- Hooks for cl_parts.lua and cl_fuel.lua. Both answer 1.0 unless the feature is on and the car's state is known.

function VehPartsPowerMult()
    if not on() or not current then return 1.0 end
    return powerMult
end

function VehPartsFuelMult()
    if not on() or not current then return 1.0 end
    local mult = 1.0

    local pump, def = current.parts.fuel_pump, (P().fitted or {}).fuel_pump
    if pump and def and not pump.removed then
        local warn, fail = def.warn or 45, def.fail or 10
        if pump.condition < warn then
            local t = clamp((warn - pump.condition) / math.max(1, warn - fail), 0.0, 1.0)
            mult = mult * (1.0 + ((def.drainMax or 1.6) - 1.0) * t)
        end
    end

    local aux = (P().upgrades or {}).aux_fuel_tank
    if aux and current.upgrades.aux_fuel_tank then
        mult = mult / (1.0 + math.max(0.0, tonumber(aux.capacity) or 0.5))
    end

    return mult
end

-- State of the car we drive

-- The server may know a part to be worse than the copy cl_parts.lua took on entry (first roll of a scavenged car).
local function syncCore(core)
    local wear = Wear and Wear.Current and Wear.Current()
    if not wear or type(core) ~= 'table' then return end
    for _, def in pairs(P().fitted or {}) do
        local value = def.core and def.core ~= 'battery' and tonumber(core[def.core])
        if value and value < (tonumber(wear[def.core]) or 100.0) then wear[def.core] = value end
    end
end

local function isTurbo(vehicle)
    local T = P().turbo
    if not T or T.enabled == false then return false end
    local model = GetEntityModel(vehicle)
    for _, name in ipairs(T.models or {}) do
        if model == joaat(name) then return true end
    end
    return false
end

local fetching = false
local function fetch(plate)
    if fetching or not plate then return end
    fetching = true
    CreateThread(function()
        local result = BSB.Await('vehicles:parts:state', 6000, plate)
        fetching = false
        if result and result.ok and result.vehicle and Veh.current and Veh.current.plate == plate then
            current = result.vehicle
            syncCore(result.core)
        end
    end)
end

AddEventHandler('bs:vehicles:entered', function(record, vehicle)
    current, powerMult, heat, stalledUntil = nil, 1.0, 0.0, 0
    turbo = vehicle and vehicle ~= 0 and DoesEntityExist(vehicle) and isTurbo(vehicle) or false
    if on() and record and record.plate then fetch(record.plate) end
end)

AddEventHandler('bs:vehicles:left', function()
    current, powerMult, heat = nil, 1.0, 0.0
end)

RegisterNetEvent('bs:vehicles:parts:pump', function(plate, value)
    if current and current.plate == plate and current.parts.fuel_pump and tonumber(value) then
        current.parts.fuel_pump.condition = tonumber(value)
    end
end)

RegisterNetEvent('bs:vehicles:fieldPatchExpired', function(plate, changes, gaveWay)
    if type(changes) ~= 'table' or not Veh.current or Veh.current.plate ~= plate then return end
    -- A field repair that failed early (Vehicles.Repairs.field.failChance) says so; the wheel, engine block or
    -- tank it covered is put back on the entity by bs:vehicles:repairs:apply (cl_panel.lua).
    if gaveWay then
        PlaySoundFrontend(-1, 'CHECKPOINT_MISSED', 'HUD_MINI_GAME_SOUNDSET', true)
        notify('danger', L('rp.gave_way'), 5000)
        if next(changes) == nil then return end
    elseif next(changes) == nil then
        notify('warn', L('veh.field_patch_expired'), 4500)
        return
    end
    for id, value in pairs(changes) do
        if type(value) == 'number' then Veh.current.parts[id] = value end
    end
    if Wear and Wear.Apply then Wear.Apply(changes) end
    if current and current.plate == plate then
        for id, def in pairs(P().fitted or {}) do
            if def.core and current.parts[id] and type(changes[def.core]) == 'number' then
                current.parts[id].condition = changes[def.core]
            end
        end
    end
    if not gaveWay then notify('warn', L('veh.field_patch_expired'), 4500) end
end)

-- Driving

CreateThread(function()
    local dead, toldDead = nil, false      -- vehicle we made undriveable
    local tyresDone = false
    local lastBody, lastEngine, lastForward = nil, nil, 0.0
    local lastPos, metres, lastSend = nil, 0.0, 0
    local warned = false
    local liftAt, rampFrom = nil, nil
    local lastTick, nextFetch = GetGameTimer(), 0

    local function release()
        if dead and DoesEntityExist(dead) then safe(SetVehicleUndriveable, dead, false) end
        dead, toldDead = nil, false
    end

    while true do
        local ped = PlayerPedId()
        local vehicle = GetVehiclePedIsIn(ped, false)
        local driving = vehicle ~= 0 and GetPedInVehicleSeat(vehicle, -1) == ped

        -- Switched on while already at the wheel
        if on() and driving and not current and Veh.current and Veh.current.plate and GetGameTimer() > nextFetch then
            nextFetch = GetGameTimer() + 5000
            turbo = isTurbo(vehicle)
            fetch(Veh.current.plate)
        end

        if not (on() and current and driving) then
            release()
            tyresDone, lastBody, lastEngine, lastPos, metres = false, nil, nil, nil, 0.0
            warned, liftAt, rampFrom, powerMult = false, nil, nil, 1.0
            lastTick = GetGameTimer()
            Wait(600)
            goto continue
        end

        Wait(100)
        if not DoesEntityExist(vehicle) or not current then goto continue end

        do
            local now = GetGameTimer()
            local dt = clamp((now - lastTick) / 1000.0, 0.0, 1.0)
            lastTick = now

            local parts, ups = current.parts, current.upgrades
            local fitted, upgrades = P().fitted or {}, P().upgrades or {}

            -- No engine, no fuel pump, or boiled over: it does not run
            local engine, pump = parts.engine, parts.fuel_pump
            local noEngine = engine and (engine.removed or engine.condition <= ((fitted.engine or {}).stallAt or 0))
            local noPump = pump and (pump.removed or pump.condition <= 0)
            local boiled = now < stalledUntil

            if noEngine or noPump or boiled then
                safe(SetVehicleEngineOn, vehicle, false, true, true)
                safe(SetVehicleUndriveable, vehicle, true)
                dead = vehicle
                if not toldDead and not boiled then
                    toldDead = true
                    notify('danger', L(noEngine and 'pf.no_engine' or 'pf.no_pump'), 4200)
                end
            elseif dead then
                release()
                safe(SetVehicleEngineOn, vehicle, true, false, false)
            end

            -- No tyres: it sits on its rims
            if parts.tyres and parts.tyres.removed and not tyresDone then
                tyresDone = true
                for _, idx in ipairs(WHEELS) do safe(SetVehicleTyreBurst, vehicle, idx, true, 1000.0) end
            end

            -- Armour plates and ram bar: part of each hit is handed back
            local body, engineHp = GetVehicleBodyHealth(vehicle), GetVehicleEngineHealth(vehicle)
            if lastBody and (ups.armour_plates or ups.ram_bar) then
                local drop = lastBody - body
                if drop > 0.5 then
                    local frontal = lastForward > 3.0 and HasEntityCollidedWithAnything(vehicle)
                    local armour, ram = upgrades.armour_plates or {}, upgrades.ram_bar or {}
                    local through, engineThrough = 1.0, 1.0
                    if ups.armour_plates then
                        through = through * clamp(tonumber(armour.bodyDamage) or 0.6, 0.0, 1.0)
                        engineThrough = engineThrough * clamp(tonumber(armour.engineDamage) or 0.6, 0.0, 1.0)
                    end
                    if ups.ram_bar and frontal then
                        local front = clamp(tonumber(ram.frontDamage) or 0.5, 0.0, 1.0)
                        through, engineThrough = through * front, engineThrough * front
                    end

                    if through < 1.0 then
                        body = math.min(1000.0, body + drop * (1.0 - through))
                        safe(SetVehicleBodyHealth, vehicle, body)
                    end
                    -- The engine only when it was hurt in the same hit, so a cooking engine is not protected
                    local engineDrop = lastEngine and (lastEngine - engineHp) or 0.0
                    if engineThrough < 1.0 and engineDrop > 0.5 and engineHp > 0.0 then
                        engineHp = math.min(1000.0, engineHp + engineDrop * (1.0 - engineThrough))
                        safe(SetVehicleEngineHealth, vehicle, engineHp)
                    end
                end
            end
            lastBody, lastEngine = body, engineHp
            lastForward = GetEntitySpeedVector(vehicle, true).y

            -- Running hot
            local heatMult = 1.0
            local O = P().overheat
            if O and O.enabled ~= false then
                local wear = Wear and Wear.Current and Wear.Current()
                local radiator = parts.radiator and parts.radiator.removed and 0.0
                    or (wear and tonumber(wear.radiator)) or (parts.radiator and parts.radiator.condition) or 100.0
                local below, hard = tonumber(O.radiatorBelow) or 50, clamp(tonumber(O.hardRpm) or 0.75, 0.0, 0.99)
                local rpm = GetIsVehicleEngineRunning(vehicle) and (GetVehicleCurrentRpm(vehicle) or 0.0) or 0.0

                if radiator < below and rpm > hard then
                    local load = (rpm - hard) / (1.0 - hard)
                    local lack = 1.0 - radiator / math.max(1.0, below)
                    heat = heat + (tonumber(O.heatPerSec) or 0.035) * load * (0.35 + 0.65 * lack) * dt
                else
                    heat = heat - (tonumber(O.coolPerSec) or 0.03) * (0.5 + 0.5 * radiator / 100.0) * dt
                end
                heat = clamp(heat, 0.0, 1.0)

                local warnAt, lossAt = tonumber(O.warnAt) or 0.70, tonumber(O.powerLossAt) or 0.85
                if heat >= warnAt and not warned then
                    warned = true
                    notify('warn', L('pf.hot'), 4200)
                elseif heat < warnAt - 0.15 then
                    warned = false
                end

                if heat >= 1.0 then
                    stalledUntil = now + (tonumber(O.stallMs) or 6000)
                    heat = math.max(0.0, lossAt - 0.05)
                    notify('danger', L('pf.boiled'), 4800)
                elseif heat >= lossAt then
                    local t = (heat - lossAt) / math.max(0.01, 1.0 - lossAt)
                    heatMult = 1.0 - (1.0 - clamp(tonumber(O.powerFloor) or 0.55, 0.1, 1.0)) * t
                end

                if heat >= warnAt then safe(SetVehicleEngineTemperature, vehicle, 95.0 + heat * 45.0) end
            end

            -- Turbo lag: power returns on a ramp after lifting off
            local lagMult = 1.0
            local T = P().turbo
            if turbo and T and T.enabled ~= false then
                if IsControlPressed(0, 71) then
                    if liftAt and now - liftAt >= (tonumber(T.liftMs) or 600) then rampFrom = now end
                    liftAt = nil
                    if rampFrom then
                        local t = (now - rampFrom) / math.max(100, tonumber(T.rampMs) or 1100)
                        if t >= 1.0 then
                            rampFrom = nil
                        else
                            local floor = clamp(tonumber(T.floor) or 0.65, 0.1, 1.0)
                            lagMult = floor + (1.0 - floor) * t
                        end
                    end
                else
                    liftAt = liftAt or now
                    rampFrom = nil
                end
            end

            powerMult = heatMult * lagMult

            -- Distance, for the server's wear pass
            local at = GetEntityCoords(vehicle)
            if lastPos then
                local step = #(at - lastPos)
                if step < 200.0 then metres = metres + step end
            end
            lastPos = at
            if now - lastSend >= (tonumber(S().reportInterval) or 10000) then
                lastSend = now
                if metres > 1.0 then
                    TriggerServerEvent('bs:vehicles:parts:distance', current.plate, metres + 0.0)
                end
                metres = 0.0
            end
        end

        ::continue::
    end
end)

-- Lift kit and wheels, on every vehicle streamed in (state bag bsUpgrades, set by the server)

local shown = {}    -- [vehicle] = { base = suspension height before, lift = bool, wheels = { type, index } }

local function dress(vehicle, want)
    local have = shown[vehicle]
    if not have then
        if not next(want) then return end
        have = { base = GetVehicleSuspensionHeight(vehicle) or 0.0 }
        shown[vehicle] = have
    end
    local upgrades = P().upgrades or {}

    -- Suspension height is not synced: every client sets it for itself
    local lift = upgrades.lift_kit
    if want.lift_kit and lift then
        local target = have.base - (tonumber(lift.raise) or 0.08)
        if math.abs((GetVehicleSuspensionHeight(vehicle) or 0.0) - target) > 0.004 then
            safe(SetVehicleSuspensionHeight, vehicle, target)
        end
        have.lift = true
    elseif have.lift then
        safe(SetVehicleSuspensionHeight, vehicle, have.base)
        have.lift = false
    end

    -- Wheels are a mod, synced by the game from whoever controls the vehicle
    local wheels = upgrades.offroad_wheels
    if NetworkHasControlOfEntity(vehicle) and not IsThisModelABike(GetEntityModel(vehicle)) then
        if want.offroad_wheels and wheels then
            local wheelType = math.floor(tonumber(wheels.wheelType) or 4)
            if not have.wheels then
                have.wheels = { type = GetVehicleWheelType(vehicle), index = GetVehicleMod(vehicle, 23) }
            end
            if GetVehicleWheelType(vehicle) ~= wheelType then
                SetVehicleModKit(vehicle, 0)
                SetVehicleWheelType(vehicle, wheelType)
                SetVehicleMod(vehicle, 23, math.floor(tonumber(wheels.wheelIndex) or 0), false)
            end
        elseif have.wheels then
            SetVehicleModKit(vehicle, 0)
            SetVehicleWheelType(vehicle, have.wheels.type or 0)
            SetVehicleMod(vehicle, 23, have.wheels.index or -1, false)
            have.wheels = nil
        end
    end

    if not have.lift and not have.wheels and not next(want) then shown[vehicle] = nil end
end

local none = {}

CreateThread(function()
    while true do
        Wait(1500)
        local active = on()

        if active or next(shown) then
            local seen = {}
            for _, vehicle in ipairs(GetGamePool('CVehicle')) do
                seen[vehicle] = true
                local state = active and Entity(vehicle).state.bsUpgrades or nil
                local want = type(state) == 'table' and state or none
                if next(want) or shown[vehicle] then
                    local ok, err = pcall(dress, vehicle, want)
                    if not ok then
                        shown[vehicle] = nil
                        print(('^1[BeyondSurvival]^7 (vehicles) upgrade visuals failed: %s'):format(tostring(err)))
                    end
                end
            end
            for vehicle in pairs(shown) do
                if not seen[vehicle] then shown[vehicle] = nil end
            end
        end
    end
end)

-- On foot: inspect, fit, remove

local busy = false

local function carried(item)
    if GetResourceState('bs_inventory') ~= 'started' then return 0 end
    local ok, count = pcall(function() return exports.bs_inventory:CountLocal(item) end)
    return ok and tonumber(count) or 0
end

local function text(x, y, scale, message, r, g, b)
    SetTextFont(4)
    SetTextScale(scale, scale)
    SetTextColour(r or 255, g or 255, b or 255, 235)
    SetTextCentre(true)
    SetTextOutline()
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(message)
    EndTextCommandDisplayText(x, y)
end

-- A short list in the middle of the screen: arrows, Enter, Backspace. Returns the chosen id or nil.
local function choose(title, options)
    if #options == 0 then return nil end
    if #options == 1 then return options[1].id end

    local index = 1
    local giveUp = GetGameTimer() + 25000
    local ped = PlayerPedId()
    local from = GetEntityCoords(ped)

    while GetGameTimer() < giveUp do
        Wait(0)
        for _, control in ipairs({ 172, 173, 176, 177, 191, 194, 201, 202, 24, 25, 140, 141, 142 }) do
            DisableControlAction(0, control, true)
        end

        local top = 0.80 - #options * 0.028
        DrawRect(0.5, top + (#options + 2) * 0.014, 0.24, (#options + 2.4) * 0.028, 10, 10, 10, 170)
        text(0.5, top - 0.004, 0.40, title, 230, 200, 120)
        for i, option in ipairs(options) do
            local chosen = i == index
            text(0.5, top + i * 0.028, 0.36, (chosen and '> ' or '') .. option.label .. (chosen and ' <' or ''),
                chosen and 255 or 190, chosen and 255 or 190, chosen and 255 or 190)
        end
        text(0.5, top + (#options + 1) * 0.028 + 0.004, 0.28, L('pf.choose_hint'), 160, 160, 160)

        if IsDisabledControlJustPressed(0, 172) then index = index > 1 and index - 1 or #options end
        if IsDisabledControlJustPressed(0, 173) then index = index < #options and index + 1 or 1 end
        if IsDisabledControlJustPressed(0, 191) or IsDisabledControlJustPressed(0, 201) then return options[index].id end
        if IsDisabledControlJustPressed(0, 177) or IsDisabledControlJustPressed(0, 202) then return nil end
        if IsPedInAnyVehicle(ped, false) or IsEntityDead(ped) or #(GetEntityCoords(ped) - from) > 2.0 then return nil end
    end
    return nil
end

local function defOf(id)
    return (P().fitted or {})[id] or (P().upgrades or {})[id]
end

local function stateOf(vehicle)
    local plate = Veh.Plate(vehicle)
    if not plate then return nil end
    local result = BSB.Await('vehicles:parts:state', 6000, plate)
    if not result or not result.ok or not result.vehicle then
        notify('warn', (result and result.error) or L('pf.cant'))
        return nil
    end
    return result.vehicle, plate
end

local function condWord(value, warn, fail)
    return value <= fail and L('cond.gone') or value <= warn and L('cond.poor')
        or value < 85 and L('cond.worn') or L('cond.good')
end

local function inspect(vehicle)
    local state = stateOf(vehicle)
    if not state then return end

    local lines = {}
    for _, id in ipairs(P().fittedOrder or {}) do
        local part, def = state.parts[id], (P().fitted or {})[id]
        if part and def then
            if part.removed then
                lines[#lines + 1] = ('%s: %s'):format(partName(id), L('radial.missing'))
            else
                local warn, fail = def.warn or 45, def.fail or 10
                for _, core in ipairs(Vehicles.Parts) do
                    if core.id == def.core then warn, fail = core.warn or warn, core.fail or fail end
                end
                local value = math.floor(part.condition or 0)
                lines[#lines + 1] = ('%s %d%% (%s)'):format(partName(id), value, condWord(value, warn, fail))
            end
        end
    end

    local fittedUps = {}
    for _, id in ipairs(P().upgradeOrder or {}) do
        if state.upgrades[id] then fittedUps[#fittedUps + 1] = partName(id) end
    end
    lines[#lines + 1] = ('%s: %s'):format(L('pf.upgrades'), #fittedUps > 0 and table.concat(fittedUps, ', ') or L('pf.none'))

    notify('info', table.concat(lines, '  |  '), 11000)
end

-- The timed work, between the server's begin and finish.
local function work(vehicle, plate, action, id)
    local begun = BSB.Await('vehicles:parts:begin', 6000, plate, action, id)
    if not begun or not begun.ok then
        return notify('warn', (begun and begun.error) or L('pf.cant'))
    end

    local def = defOf(id) or {}
    local time = tonumber(begun.time) or tonumber(def.time) or 8000
    local ped = PlayerPedId()
    local from = GetEntityCoords(ped)
    local underBonnet = (P().fitted or {})[id] ~= nil and id ~= 'tyres'
    if underBonnet then SetVehicleDoorOpen(vehicle, 4, false, false) end

    local dict = 'mini@repair'
    if not HasAnimDictLoaded(dict) then RequestAnimDict(dict) end
    local waited = 0
    while not HasAnimDictLoaded(dict) and waited < 1500 do Wait(10); waited = waited + 10 end
    if HasAnimDictLoaded(dict) then
        TaskPlayAnim(ped, dict, 'fixing_a_ped', 4.0, -4.0, time, 1, 0.0, false, false, false)
    end
    pcall(function()
        exports.bs_interactions:Progress(L(action == 'install' and 'pf.fitting' or 'pf.removing', { part = partName(id) }), time)
    end)

    local started, cancelled = GetGameTimer(), false
    local limit = tonumber(S().cancelMove) or 1.5
    while GetGameTimer() - started < time do
        Wait(100)
        if not DoesEntityExist(vehicle) or #(GetEntityCoords(ped) - from) > limit
           or IsPedRagdoll(ped) or IsEntityDead(ped) or IsPedInAnyVehicle(ped, false) or not on() then
            cancelled = true
            break
        end
    end

    ClearPedTasks(ped)
    if underBonnet and DoesEntityExist(vehicle) then SetVehicleDoorShut(vehicle, 4, false) end
    if cancelled then
        pcall(function() exports.bs_interactions:CancelProgress() end)
        return notify('warn', L('common.stopped'))
    end

    local result = BSB.Await('vehicles:parts:finish', 8000, plate, action, id)
    if not result or not result.ok then
        return notify('warn', (result and result.error) or L('pf.cant'))
    end

    -- Tyres are visible: on or off the rims straight away when this client can
    if id == 'tyres' and DoesEntityExist(vehicle) then
        if not NetworkHasControlOfEntity(vehicle) then NetworkRequestControlOfEntity(vehicle) end
        for _, idx in ipairs(WHEELS) do
            if action == 'install' then
                safe(SetVehicleTyreFixed, vehicle, idx)
            else
                safe(SetVehicleTyreBurst, vehicle, idx, true, 1000.0)
            end
        end
    end

    notify('success', L(action == 'install' and 'pf.fitted' or 'pf.removed', { part = partName(id) }), 3200)
end

local function fit(vehicle)
    local state, plate = stateOf(vehicle)
    if not state then return end

    local options = {}
    for _, id in ipairs(P().fittedOrder or {}) do
        local def = (P().fitted or {})[id]
        if def and state.parts[id] and state.parts[id].removed and carried(def.item) > 0 then
            options[#options + 1] = { id = id, label = partName(id) }
        end
    end
    for _, id in ipairs(P().upgradeOrder or {}) do
        local def = (P().upgrades or {})[id]
        if def and not state.upgrades[id] and carried(def.item) > 0 then
            options[#options + 1] = { id = id, label = partName(id) }
        end
    end
    if #options == 0 then return notify('info', L('pf.nothing_to_fit')) end

    local id = choose(L('pf.choose_fit'), options)
    if id then work(vehicle, plate, 'install', id) end
end

local function strip(vehicle)
    local state, plate = stateOf(vehicle)
    if not state then return end

    local options = {}
    for _, id in ipairs(P().fittedOrder or {}) do
        local def = (P().fitted or {})[id]
        if def and def.removable ~= false and state.parts[id] and not state.parts[id].removed then
            options[#options + 1] = { id = id, label = ('%s  %d%%'):format(partName(id), math.floor(state.parts[id].condition or 0)) }
        end
    end
    for _, id in ipairs(P().upgradeOrder or {}) do
        local def = (P().upgrades or {})[id]
        if def and def.removable ~= false and state.upgrades[id] then
            options[#options + 1] = { id = id, label = partName(id) }
        end
    end
    if #options == 0 then return notify('info', L('pf.nothing_to_remove')) end

    -- Always asked, even with one choice: pulling a part is not something to do by accident
    options[#options + 1] = { id = false, label = L('pf.leave') }
    local id = choose(L('pf.choose_remove'), options)
    if id then work(vehicle, plate, 'remove', id) end
end

-- The jobs above, for the dossier panel in cl_panel.lua. It draws the parts and calls these; nothing about
-- what they cost, how long they take or what the server checks changes.
VehParts = {
    stateOf = stateOf,
    work    = work,
    carried = carried,
    defOf   = defOf,
    name    = partName,
    inspect = inspect,
    fit     = fit,
    strip   = strip,
}

-- One dot entry instead of three. The alt menu already carries the lock, boot, fuel, condition and wheel
-- rows; three more for parts buried the lot. This asks which job first, then runs the same code as before.
-- With Vehicles.Parts.classicMenu off (the default) the dossier panel opens instead of this text picker.
local function partsMenu(vehicle)
    -- Vehicles.Repairs: a short look at the car first (skipped when it was just inspected), then the dossier.
    if P().classicMenu ~= true and VehPanel and VehPanel.Inspect and VehPanel.Inspect(vehicle) then return end
    if P().classicMenu ~= true and VehPanel and VehPanel.Open and VehPanel.Open(vehicle) then return end

    local pick = choose(L('pf.menu'), {
        { id = 'inspect', label = L('pf.inspect') },
        { id = 'fit', label = L('pf.fit') },
        { id = 'remove', label = L('pf.remove') },
        { id = 'condition', label = L('target.look') },
        { id = 'basic', label = L('target.fit') },
    })
    if pick == 'inspect' then inspect(vehicle)
    elseif pick == 'fit' then fit(vehicle)
    elseif pick == 'remove' then strip(vehicle)
    -- The two older jobs, which left the car dot so it would stop carrying two sets of mechanic rows
    elseif pick == 'condition' then TriggerEvent('bs:vehicles:dot:diagnose', { entity = vehicle })
    elseif pick == 'basic' then TriggerEvent('bs:vehicles:dot:fit', { entity = vehicle }) end
end

local function handler(fn)
    return function(payload)
        if busy or not on() then return end
        if not payload or not payload.entity or not DoesEntityExist(payload.entity) then return end
        if IsPedInAnyVehicle(PlayerPedId(), false) then return end

        busy = true
        local ok, err = pcall(fn, payload.entity)
        busy = false
        if not ok then
            print(('^1[BeyondSurvival]^7 (vehicles) parts option failed: %s'):format(tostring(err)))
        end
    end
end

-- Inspecting is what the dossier panel is: it opens there unless the classic text menu is asked for.
AddEventHandler('bs:vehicles:parts:dotInspect', handler(function(vehicle)
    if P().classicMenu ~= true and VehPanel and VehPanel.Inspect and VehPanel.Inspect(vehicle) then return end
    if P().classicMenu ~= true and VehPanel and VehPanel.Open and VehPanel.Open(vehicle) then return end
    inspect(vehicle)
end))
AddEventHandler('bs:vehicles:parts:dotFit', handler(fit))
AddEventHandler('bs:vehicles:parts:dotRemove', handler(strip))
AddEventHandler('bs:vehicles:parts:dotMenu', handler(partsMenu))

CreateThread(function()
    local waited = 0
    while GetResourceState('bs_interactions') ~= 'started' and waited < 30 do
        Wait(1000)
        waited = waited + 1
    end
    if GetResourceState('bs_interactions') ~= 'started' then return end

    -- Nothing is added to the dot until the feature is switched on, so a server that leaves it off sees no change.
    -- Switched off again later, the options stay listed but do nothing.
    while not on() do Wait(2000) end

    -- The older condition and basic-fit rows on the car dot watch this flag and step aside while the
    -- parts feature is up, because their jobs are offered inside the parts menu instead.
    CreateThread(function()
        local flag = nil
        while true do
            local want = on() and true or false
            if want ~= flag then
                flag = want
                LocalPlayer.state:set('bsVehParts', want, false)
            end
            Wait(2000)
        end
    end)

    local range = math.min(tonumber(S().range) or 4.5, 3.5)
    pcall(function()
        exports.bs_interactions:AddType('vehicle', {
            {
                label = L('pf.menu'), labelKey = 'pf.menu',
                icon  = 'wrench',
                event = 'bs:vehicles:parts:dotMenu',
                filters = { onFoot = true, maxDistance = range },
            },
        })
    end)
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for vehicle, have in pairs(shown) do
        if DoesEntityExist(vehicle) and have.lift then safe(SetVehicleSuspensionHeight, vehicle, have.base) end
    end
end)
