-- bs_k9 - owner client. Keeps the dog body set up, drives it, and offers its orders on F5 and ALT.
-- Layers, highest first: a short "action" (bark, point at a cache) > tracking a wounded animal > follow / stay.
-- A layer claims the dog for a time; when nothing holds it, the movement layer re-issues the standing order.
---@class BSK9State
---@field ok boolean
---@field dog boolean
---@field net integer
---@field token integer
---@field name string
---@field model string
---@field anims string
---@field status string
---@field command string
---@field health number
---@field max number
---@field downLeft number|nil
---@field recallIn number|nil
---@field row table|nil
---@class BSK9
---@field state BSK9State|nil
BSK9 = { state = nil }
local K = BSK9
local C = K9
local acting, wheelBusy = false, false
local trackedNet, setupToken = nil, nil
local issued = '' -- which standing order was last issued: '' (none), 'wait', 'stay' or 'follow'
local layer = { name = nil, untilAt = 0, prio = 0 }
local PRIO = { alert = 3, sniff = 2, track = 1 }

local function notify(text, kind, ms) TriggerEvent('bs:ui:notify', { type = kind or 'info', message = text, duration = ms or 4500 }) end
BSK9.Notify = notify

local function entity(net)
    if not net then return nil end
    local p = NetworkGetEntityFromNetworkId(net)
    if p ~= 0 and DoesEntityExist(p) then return p end
end

-- The dog body, only if it is ours and we control it.
function BSK9.Dog()
    local s = K.state
    if not s or not s.dog or s.status ~= 'alive' then return nil end
    local ped = entity(s.net)
    if not ped or not NetworkHasControlOfEntity(ped) then return nil end
    return ped
end

-- Claim the dog for `ms`. A higher layer may take it from a lower one; equal or lower must wait.
function BSK9.Claim(name, ms)
    local now = GetGameTimer()
    if layer.name and now < layer.untilAt and (PRIO[name] or 0) < layer.prio then return false end
    if layer.name and layer.name ~= name and now < layer.untilAt and (PRIO[name] or 0) == layer.prio then return false end
    layer.name, layer.untilAt, layer.prio = name, now + ms, PRIO[name] or 0
    return true
end
function BSK9.Release(name)
    if layer.name == name then layer.name, layer.untilAt, layer.prio = nil, 0, 0; issued = ''; BSK9Move.Release() end
end
function BSK9.Layer() return layer.name and GetGameTimer() < layer.untilAt and layer.name or nil end
-- Free for an idle job (sniffing): following on foot and nothing else holds it.
function BSK9.Idle()
    return K.Dog() and not K.Layer() and K.state.command == 'follow' and not IsPedInAnyVehicle(PlayerPedId(), false)
end

local function action(route, ...)
    if acting then return { ok = false, error = L('k9.wait') } end
    acting = true
    local ok, result = pcall(BSB.Await, route, 15000, ...)
    acting = false
    if not ok or not result then result = { ok = false, error = L('k9.no_answer') } end
    if not result.ok and result.error then notify(result.error, 'warn') end
    return result
end
BSK9.Action = action

-- State and setup ------------------------------------------------------------------------------------

RegisterNetEvent('bs:k9:state', function(data)
    local prev = K.state
    K.state = type(data) == 'table' and data or nil
    if not K.state or not K.state.dog or (prev and prev.command ~= K.state.command) then issued = '' end
    if not K.state or not K.state.dog then K.Release(layer.name or ''); BSK9Move.Reset() end
    TriggerEvent('bs:k9:changed', K.state)
end)

RegisterNetEvent('bs:k9:setup', function(net, token, hp, max, model)
    setupToken = token
    CreateThread(function()
        local untilAt = GetGameTimer() + 6000
        local ped = entity(net)
        while not ped and GetGameTimer() < untilAt do Wait(50); ped = entity(net) end
        if not ped then return end
        NetworkRequestControlOfEntity(ped)
        local deadline = GetGameTimer() + 2500
        while not NetworkHasControlOfEntity(ped) and GetGameTimer() < deadline do NetworkRequestControlOfEntity(ped); Wait(25) end
        if not NetworkHasControlOfEntity(ped) or setupToken ~= token then return end
        SetNetworkIdCanMigrate(net, false)
        -- Snap to the ground: the server spawned it at your height.
        local at = GetEntityCoords(ped)
        local found, gz = GetGroundZFor_3dCoord(at.x, at.y, at.z + 2.0, false)
        if found then SetEntityCoordsNoOffset(ped, at.x, at.y, gz, false, false, false) end
        SetEntityMaxHealth(ped, max)
        SetEntityHealth(ped, math.max(C.Health.downAt + 1, math.min(max, hp)))
        SetPedRelationshipGroupHash(ped, GetPedRelationshipGroupHash(PlayerPedId()))
        SetBlockingOfNonTemporaryEvents(ped, true)
        SetPedFleeAttributes(ped, 0, false)
        SetPedCombatAttributes(ped, 46, true)
        SetPedCanRagdoll(ped, true)
        SetPedKeepTask(ped, true)
        issued = ''; BSK9Move.Reset()
        TriggerServerEvent('bs:k9:ready', net, token)
    end)
end)

RegisterNetEvent('bs:k9:damage', function(net, amount)
    local ped = entity(net)
    if not ped or not NetworkHasControlOfEntity(ped) or IsEntityDead(ped) then return end
    SetEntityHealth(ped, math.max(0, GetEntityHealth(ped) - math.floor(tonumber(amount) or 0)))
end)

RegisterNetEvent('bs:k9:fallen', function(net, how)
    local ped = entity(net)
    K.Release(layer.name or '')
    -- Down: it lies where it fell. A dead ped keeps its pose; the server swaps in a fresh body on a revive.
    if ped and NetworkHasControlOfEntity(ped) and not IsEntityDead(ped) then SetEntityHealth(ped, 0) end
    if how == 'down' then PlaySoundFrontend(-1, 'CHECKPOINT_MISSED', 'HUD_MINI_GAME_SOUNDSET', true) end
end)

RegisterNetEvent('bs:k9:leaving', function(net)
    local ped = entity(net)
    if not ped or not NetworkHasControlOfEntity(ped) then return end
    K.Release(layer.name or '')
    local me = PlayerPedId()
    local away = GetOffsetFromEntityInWorldCoords(me, 0.0, -40.0, 0.0)
    ClearPedTasks(ped)
    TaskFollowNavMeshToCoord(ped, away.x, away.y, away.z, 2.0, -1, 1.0, 0, 0.0)
end)

RegisterNetEvent('bs:k9:print', function(line) print('^5[bs_k9]^7 ' .. tostring(line)) end)

-- Vitals, once a second.
CreateThread(function()
    while true do
        Wait(1000)
        local s = K.state
        if s and s.dog and s.status == 'alive' then
            local ped = entity(s.net)
            if ped and NetworkHasControlOfEntity(ped) then
                TriggerServerEvent('bs:k9:vitals', s.net, GetEntityHealth(ped), IsEntityDead(ped) or IsPedDeadOrDying(ped, true))
            end
        end
    end
end)

-- Driving it ----------------------------------------------------------------------------------------

local function bringClose(ped, me)
    local p = GetOffsetFromEntityInWorldCoords(me, 0.0, -4.0, 0.0)
    local found, gz = GetGroundZFor_3dCoord(p.x, p.y, p.z + 2.0, false)
    SetEntityCoordsNoOffset(ped, p.x, p.y, found and gz or p.z, false, false, false)
    issued = ''
end

CreateThread(function()
    while true do
        local delay = 750
        local s = K.state
        if C.enabled and s and s.dog and s.status == 'alive' then
            local ped = entity(s.net)
            if ped and not NetworkHasControlOfEntity(ped) then NetworkRequestControlOfEntity(ped); delay = 250
            elseif ped then
                if trackedNet ~= s.net then trackedNet = s.net; issued = ''; BSK9Move.Reset() end
                local me = PlayerPedId()
                if K.Layer() then delay = 250
                elseif IsPedInAnyVehicle(me, false) then
                    -- No riding along in v1: it waits where you got in. Leash on the server sends it home if you drive off.
                    if issued ~= 'wait' then ClearPedTasks(ped); TaskStandStill(ped, -1); issued = 'wait' end
                elseif s.command == 'stay' then
                    if issued ~= 'stay' then BSK9Move.StartStay(ped, s.model); issued = 'stay' else BSK9Move.Stay(ped, s.model) end
                    delay = 400
                else
                    if #(GetEntityCoords(ped) - GetEntityCoords(me)) > C.Follow.teleport then bringClose(ped, me) end
                    if issued ~= 'follow' then BSK9Move.StartFollow(ped, me); issued = 'follow'
                    else BSK9Move.FollowTick(ped, me) end
                    delay = 250
                end
            end
        end
        Wait(delay)
    end
end)

-- Orders ---------------------------------------------------------------------------------------------

local function revive()
    local result = action('k9:reviveStart')
    if not result.ok then return end
    local body = K.state and entity(K.state.net)
    local ok, done = pcall(function()
        return exports.bs_interactions:RunSearch(L('k9.reviving'), result.duration, { pose = 'kneel', entity = body })
    end)
    if not ok or not done or IsEntityDead(PlayerPedId()) then notify(L('k9.revive_stopped'), 'warn'); return end
    local fin = action('k9:reviveFinish')
    if fin.ok then notify(L('k9.revived', { name = fin.name or '' }), 'success') end
end

local function order(command)
    local r = action('k9:command', command)
    if r.ok then PlaySoundFrontend(-1, 'NAV_UP_DOWN', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true) end
end

local function run(choice)
    if choice == 'follow' or choice == 'stay' then order(choice)
    elseif choice == 'recall' then local r = action('k9:recall'); if r.ok then notify(L('k9.recalled', { name = r.name or '' })) end
    elseif choice == 'dismiss' then local r = action('k9:dismiss'); if r.ok then notify(L('k9.dismissed')) end
    elseif choice == 'revive' then revive() end
end
BSK9.Run = run

local function openWheel()
    if wheelBusy or acting or not C.enabled or not exports.bs_core:IsLoaded() then return end
    wheelBusy = true
    local s = BSB.Await('k9:state', 7000)
    if not s or not s.ok then wheelBusy = false; notify(L('k9.off'), 'warn'); return end
    K.state = s
    local out = s.dog
    local alive = out and s.status == 'alive'
    local down = out and s.status == 'down'
    local hasDog = out or (s.row and s.row.status == 'alive')
    local title = out and s.name or (s.row and s.row.status == 'alive' and s.row.name) or L('k9.title')
    local note
    if alive then note = L('k9.note_health', { n = math.floor(math.max(0, (s.health or 0) - C.Health.downAt) / math.max(1, (s.max or C.Health.max) - C.Health.downAt) * 100) })
    elseif down then note = L('k9.note_down', { n = s.downLeft or 0 })
    elseif s.row and s.row.status == 'dead' and (s.row.adoptIn or 0) > 0 then note = L('k9.note_mourning', { n = math.ceil(s.row.adoptIn / 60) })
    elseif not hasDog then note = L('k9.note_adopt') end
    local items = {
        { id = 'follow',  label = L('k9.o_follow'),  icon = 'dog_follow',  disabled = not alive or s.command == 'follow' },
        { id = 'stay',    label = L('k9.o_stay'),    icon = 'dog_stay',    disabled = not alive or s.command == 'stay' },
        { id = 'revive',  label = L('k9.o_revive'),  icon = 'dog_revive', disabled = not down, note = down and note or nil },
        out and { id = 'dismiss', label = L('k9.o_dismiss'), icon = 'close', disabled = not alive }
            or { id = 'recall', label = L('k9.o_recall'), icon = 'dog_recall', disabled = not hasDog or (s.recallIn or 0) > 0,
                 note = (s.recallIn or 0) > 0 and L('k9.note_recall', { n = s.recallIn }) or note },
    }
    local ok, choice = pcall(function() return BSB.Radial({ title = title:upper(), blur = false, hold = false, items = items }) end)
    wheelBusy = false
    if ok and choice then run(choice) end
end
AddEventHandler('bs:k9:openWheel', function() CreateThread(openWheel) end)

exports('Enabled', function() return C.enabled == true end)
exports('HasDog', function() return K.state ~= nil and K.state.dog == true end)

-- ALT on your own dog ---------------------------------------------------------------------------------
local registered, regKey
local function clearTarget()
    if registered and GetResourceState('bs_interactions') == 'started' then
        pcall(function() exports.bs_interactions:RemoveEntity(registered) end)
    end
    registered, regKey = nil, nil
end
local function refreshTarget()
    if GetResourceState('bs_interactions') ~= 'started' then registered, regKey = nil, nil; return end
    local s = K.state
    local ped = C.enabled and s and s.dog and entity(s.net) or nil
    if not ped or not s then clearTarget(); return end
    local key = ('%d:%s:%s'):format(ped, s.status, s.command)
    if key == regKey then return end
    clearTarget()
    local function opt(labelKey, event)
        return { labelKey = labelKey, event = event, icon = 'hand', distance = 3.0,
                 filters = { onFoot = true, stateTrue = 'bsK9', playerStateFalse = 'bsCuffed' } }
    end
    local options
    if s.status == 'alive' then
        options = { s.command == 'stay' and opt('k9.o_follow', 'bs:k9:alt:follow') or opt('k9.o_stay', 'bs:k9:alt:stay'),
                    opt('k9.o_dismiss', 'bs:k9:alt:dismiss') }
    else
        options = { opt('k9.o_revive', 'bs:k9:alt:revive') }
    end
    if exports.bs_interactions:AddEntity(ped, options, { raycastOnly = true }) then registered, regKey = ped, key end
end
local function mine(payload)
    local s = K.state
    local ped = s and s.dog and entity(s.net)
    if not ped or not payload or payload.entity ~= ped then return false end
    return #(GetEntityCoords(PlayerPedId()) - GetEntityCoords(ped)) <= 3.5
end
for _, name in ipairs({ 'follow', 'stay', 'dismiss', 'revive' }) do
    AddEventHandler('bs:k9:alt:' .. name, function(payload) if mine(payload) then CreateThread(function() run(name) end) end end)
end
CreateThread(function()
    while true do Wait(K.state and K.state.dog and 750 or 2000); refreshTarget() end
end)

-- Lifecycle ---------------------------------------------------------------------------------------------
AddEventHandler('bs:hook:player:spawned', function()
    CreateThread(function()
        Wait(1500)
        if not C.enabled then return end
        local s = BSB.Await('k9:state', 7000)
        if s and s.ok then K.state = s; TriggerEvent('bs:k9:changed', s) end
    end)
end)
AddEventHandler('bs:hook:player:unloaded', function() K.state = nil; clearTarget(); TriggerEvent('bs:k9:changed', nil) end)
AddEventHandler('onResourceStop', function(res) if res == GetCurrentResourceName() then clearTarget() end end)
AddEventHandler('onClientResourceStart', function(res) if res == 'bs_interactions' then registered, regKey = nil, nil end end)
