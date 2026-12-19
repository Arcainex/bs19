-- bs_vehicles - tow rope (client).
-- Use the item to carry the rope; press E at each vehicle or prop to tie it.
-- The server decides; this file finds what the player faces and draws the ropes the server lists.

local function T() return Vehicles.TowRope or {} end

local Ropes = {}        -- [id] = { id, owner, a, b, length, handle }
local pending = nil     -- first end: { net, entity, at }
local carrying, coil, carryAt = false, nil, 0

local function notify(kind, key)
    TriggerEvent('bs:ui:notify', { type = kind, message = L(key), duration = 3200 })
end

local function usable(ent)
    if not ent or ent == 0 or not DoesEntityExist(ent) then return false end
    if IsEntityAVehicle(ent) then return true end
    if IsEntityAPed(ent) then
        local state = Entity(ent).state
        return state.bsZombie ~= nil or state.bsZombieDead == true
    end
    return IsEntityAnObject(ent) and T().allowObjects ~= false
end

-- The vehicle or prop in front of the player.
local function facing()
    local ped = PlayerPedId()
    local range = T().attachRange or 4.0
    local from = GetEntityCoords(ped)
    local to = GetOffsetFromEntityInWorldCoords(ped, 0.0, range, -0.3)
    local probe = StartShapeTestCapsule(from.x, from.y, from.z, to.x, to.y, to.z, 0.7, 2 | 4 | 16, ped, 7)
    local status, hit, _, _, ent = 1, false, nil, nil, 0
    local tries = 0
    repeat
        status, hit, _, _, ent = GetShapeTestResult(probe)
        if status == 1 then Wait(0) end
        tries = tries + 1
    until status ~= 1 or tries > 30
    if status == 2 and hit and hit ~= 0 and usable(ent) then return ent end

    return nil
end

local function putAway()
    pending, carrying, carryAt = nil, false, 0
    if coil and DoesEntityExist(coil) then
        SetEntityAsMissionEntity(coil, true, true)
        DeleteEntity(coil)
    end
    coil = nil
end

local function takeOut(ped)
    carrying, carryAt = true, GetGameTimer()
    local model = joaat(T().heldModel or 'prop_ld_rope_t')
    if not IsModelInCdimage(model) or not IsModelValid(model) then return end
    RequestModel(model)
    local deadline = GetGameTimer() + 1200
    while not HasModelLoaded(model) and GetGameTimer() < deadline do Wait(0) end
    if HasModelLoaded(model) then
        local at = GetEntityCoords(ped)
        coil = CreateObject(model, at.x, at.y, at.z, false, false, false)
        if coil and coil ~= 0 then
            SetEntityCollision(coil, false, false)
            AttachEntityToEntity(coil, ped, GetPedBoneIndex(ped, 57005),
                0.08, 0.02, -0.02, 0.0, 90.0, 45.0, true, true, false, true, 1, true)
        else
            coil = nil
        end
    end
    SetModelAsNoLongerNeeded(model)
end

local function ownRopes()
    local me, n = GetPlayerServerId(PlayerId()), 0
    for _, r in pairs(Ropes) do if r.owner == me then n = n + 1 end end
    return n
end

RegisterNetEvent('bs:vehicles:tow:useItem', function()
    if T().enabled == false then return end
    local ped = PlayerPedId()
    if IsPedInAnyVehicle(ped, false) then return notify('warn', 'tow.on_foot') end

    if carrying then putAway(); return notify('info', 'tow.cancelled') end
    if ownRopes() >= (T().maxPerPlayer or 2) then return notify('warn', 'tow.limit') end
    takeOut(ped)
    notify('info', 'tow.hold')
end)

-- A key press at a specific end is deliberate; the old nearest-car fallback
-- could quietly attach the wrong vehicle when two cars were parked together.
RegisterCommand('bstowattach', function()
    if not carrying then
        local ent = facing()
        if ent and Entity(ent).state.bsTowRope and NetworkGetEntityIsNetworked(ent) then
            TriggerServerEvent('bs:vehicles:tow:detach', NetworkGetNetworkIdFromEntity(ent))
        end
        return
    end
    local ped = PlayerPedId()
    if IsPedInAnyVehicle(ped, false) or IsPedDeadOrDying(ped, true) then
        putAway()
        return notify('info', 'tow.cancelled')
    end
    local ent = facing()
    if not ent then return notify('info', 'tow.nothing') end
    if not NetworkGetEntityIsNetworked(ent) then return notify('warn', 'tow.not_networked') end
    local net = NetworkGetNetworkIdFromEntity(ent)
    if Entity(ent).state.bsTowRope and not pending then
        putAway()
        TriggerServerEvent('bs:vehicles:tow:detach', net)
        return
    end
    if pending then
        if net == pending.net then return notify('warn', 'tow.same') end
        TriggerServerEvent('bs:vehicles:tow:attach', pending.net, net)
        putAway()
        return
    end
    pending = { net = net, entity = ent, at = GetGameTimer() }
    carryAt = pending.at
    notify('info', 'tow.first')
end, false)
RegisterKeyMapping('bstowattach', 'Attach held tow rope', 'keyboard', 'E')

-- The ALT dot option on a roped vehicle or prop.
AddEventHandler('bs:vehicles:tow:dotDetach', function(payload)
    local net = payload and payload.netId
    if not net or net == 0 then return end
    TriggerServerEvent('bs:vehicles:tow:detach', net)
end)

-- Drawing

local function entityFor(netId)
    if not NetworkDoesNetworkIdExist(netId) then return nil end
    local ent = NetworkGetEntityFromNetworkId(netId)
    if ent and ent ~= 0 and DoesEntityExist(ent) then return ent end
    return nil
end

-- Where the rope ties on: the bumper nearest the other end for a vehicle, the origin for a prop.
local function anchor(ent, toward)
    if IsEntityAPed(ent) then return GetPedBoneCoords(ent, 24818, 0.0, 0.0, 0.0) end
    if not IsEntityAVehicle(ent) then return GetEntityCoords(ent) end
    local min, max = GetModelDimensions(GetEntityModel(ent))
    local z = min.z + (T().hookHeight or 0.45)
    local front = GetOffsetFromEntityInWorldCoords(ent, 0.0, max.y - 0.1, z)
    local rear = GetOffsetFromEntityInWorldCoords(ent, 0.0, min.y + 0.1, z)
    if #(front - toward) <= #(rear - toward) then return front end
    return rear
end

local function drop(r)
    if r.handle then
        if DoesRopeExist(r.handle) then DeleteRope(r.handle) end
        r.handle = nil
    end
end

local function build(r, ea, eb)
    if not RopeAreTexturesLoaded() then
        RopeLoadTextures()      -- ready on a later pass
        return
    end

    local pb = anchor(eb, GetEntityCoords(ea))
    local pa = anchor(ea, pb)
    pb = anchor(eb, pa)

    local c = T()
    local maxLen = r.length or c.maxLength or 12.0
    local len = math.min(maxLen, math.max(c.minLength or 3.0, #(pa - pb) + (c.slack or 1.0)))

    local rope = AddRope(pa.x, pa.y, pa.z, 0.0, 0.0, 0.0, len, c.ropeType or 4, len, 0.5, 0.5,
        false, false, false, 1.0, false)
    if not rope or rope == 0 then return end
    AttachEntitiesToRope(rope, ea, eb, pa.x, pa.y, pa.z, pb.x, pb.y, pb.z, len, false, false, nil, nil)
    r.handle = rope
end

-- Only the endpoint owner can wake it reliably. Recheck while towing because
-- ownership can migrate and a different player may take the driver's seat.
local function prepareTowLoad(load, tug)
    if not NetworkHasControlOfEntity(load) then return end
    if not IsEntityAVehicle(tug) or GetPedInVehicleSeat(tug, -1) == 0 then return end
    if GetEntitySpeed(tug) < 0.25 and math.abs(GetVehicleThrottleOffset(tug)) < 0.1 then return end
    if IsEntityAVehicle(load) then
        if GetPedInVehicleSeat(load, -1) ~= 0 then return end
        if GetVehicleHandbrake(load) then SetVehicleHandbrake(load, false) end
    end
    ActivatePhysics(load)
end

local function clearAll()
    for _, r in pairs(Ropes) do drop(r) end
    Ropes = {}
end

RegisterNetEvent('bs:vehicles:tow:add', function(r)
    if type(r) ~= 'table' or not r.id then return end
    if Ropes[r.id] then drop(Ropes[r.id]) end
    Ropes[r.id] = { id = r.id, owner = r.owner, a = r.a, b = r.b, length = r.length }
end)

RegisterNetEvent('bs:vehicles:tow:remove', function(id)
    local r = Ropes[id]
    if not r then return end
    drop(r)
    Ropes[id] = nil
end)

RegisterNetEvent('bs:vehicles:tow:list', function(list)
    clearAll()
    for _, r in ipairs(type(list) == 'table' and list or {}) do
        if type(r) == 'table' and r.id then
            Ropes[r.id] = { id = r.id, owner = r.owner, a = r.a, b = r.b, length = r.length }
        end
    end
end)

CreateThread(function()
    local wasLoaded = false
    while true do
        Wait(500)

        local ok, loaded = pcall(function() return exports.bs_core:IsLoaded() end)
        loaded = ok and loaded == true
        if loaded and not wasLoaded then TriggerServerEvent('bs:vehicles:tow:request') end
        if not loaded and wasLoaded then clearAll(); putAway() end
        wasLoaded = loaded

        -- A rope only exists here while both ends are streamed in.
        for _, r in pairs(Ropes) do
            local ea, eb = entityFor(r.a), entityFor(r.b)
            if r.handle and (not ea or not eb or not DoesRopeExist(r.handle)) then drop(r) end
            if not r.handle and ea and eb then
                local built, err = pcall(build, r, ea, eb)
                if not built then print(('^1[BeyondSurvival]^7 (vehicles) tow rope failed: %s'):format(tostring(err))) end
            end
            if r.handle and ea and eb then
                prepareTowLoad(ea, eb)
                prepareTowLoad(eb, ea)
            end
        end

        -- First end tied, second not yet: give up when the player wanders off or takes too long.
        if carrying and (IsPedInAnyVehicle(PlayerPedId(), false) or IsPedDeadOrDying(PlayerPedId(), true)
            or GetGameTimer() - carryAt > (T().pendingTimeout or 60000)) then
            putAway()
            notify('info', 'tow.cancelled')
        elseif pending then
            local c = T()
            local gone = not DoesEntityExist(pending.entity)
            if gone
               or GetGameTimer() - pending.at > (c.pendingTimeout or 60000)
               or #(GetEntityCoords(PlayerPedId()) - GetEntityCoords(pending.entity)) > (c.maxLength or 12.0) + (c.originSlack or 6.0) then
                putAway()
                notify('info', 'tow.cancelled')
            end
        end
    end
end)

CreateThread(function()
    local waited = 0
    while GetResourceState('bs_interactions') ~= 'started' and waited < 30 do
        Wait(1000)
        waited = waited + 1
    end
    -- Registered even while the rope is switched off: the option only shows on a roped entity, and the switch is live.
    if GetResourceState('bs_interactions') ~= 'started' then return end

    local option = function()
        return { {
            label = L('tow.detach'), labelKey = 'tow.detach',
            icon  = 'unlock',
            event = 'bs:vehicles:tow:dotDetach',
            filters = { onFoot = true, maxDistance = 3.5, stateTrue = 'bsTowRope' },
        } }
    end
    pcall(function()
        exports.bs_interactions:AddType('vehicle', option())
        exports.bs_interactions:AddType('object', option())
    end)
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    clearAll()
    putAway()
    RopeUnloadTextures()
end)
