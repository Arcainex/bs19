-- bs_k9 - strays at the safezones. The server rolls which spots have a dog (GlobalState.bsK9Strays); each client makes
-- its own local, non-networked stray at a spot it is near. Feeding one only asks the server: it checks the spot, the
-- distance, the safezone and the meat, takes the meat and spawns the real (networked) dog.
local C = K9
local local_ = {}      -- [spotId] = { ped, model }
local feeding = false

local function loadModel(model)
    local hash = joaat(model)
    if not IsModelInCdimage(hash) then return nil end
    RequestModel(hash)
    local untilAt = GetGameTimer() + 3000
    while not HasModelLoaded(hash) and GetGameTimer() < untilAt do Wait(20) end
    return HasModelLoaded(hash) and hash or nil
end

local function despawn(id)
    local s = local_[id]; local_[id] = nil
    if not s then return end
    if GetResourceState('bs_interactions') == 'started' then pcall(function() exports.bs_interactions:RemoveEntity(s.ped) end) end
    if DoesEntityExist(s.ped) then DeleteEntity(s.ped) end
end

local function spawn(id, info)
    local hash = loadModel(info.model)
    if not hash then return end
    local found, gz = GetGroundZFor_3dCoord(info.x, info.y, info.z + 3.0, false)
    local ped = CreatePed(28, hash, info.x, info.y, found and gz or info.z, math.random(0, 359) + 0.0, false, false)
    SetModelAsNoLongerNeeded(hash)
    if not ped or ped == 0 then return end
    SetEntityAsMissionEntity(ped, true, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedFleeAttributes(ped, 0, false)
    SetEntityInvincible(ped, true)
    TaskWanderInArea(ped, info.x, info.y, found and gz or info.z, 4.0, 2.0, 6.0)
    local_[id] = { ped = ped, model = info.model }
    if GetResourceState('bs_interactions') == 'started' then
        exports.bs_interactions:AddEntity(ped, {
            { labelKey = 'k9.adopt', event = 'bs:k9:feed', icon = 'hand', distance = 3.0, args = { spot = id },
              filters = { onFoot = true, playerStateFalse = 'bsCuffed' } },
        }, { raycastOnly = false })
    end
end

CreateThread(function()
    while true do
        Wait(1500)
        local list = C.enabled and GlobalState.bsK9Strays or nil
        local me = GetEntityCoords(PlayerPedId())
        for id in pairs(local_) do
            local info = list and list[id]
            if not info or #(me - vector3(info.x, info.y, info.z)) > C.Adopt.streamRange + 20.0 or not DoesEntityExist(local_[id].ped) then
                if not (feeding == id) then despawn(id) end
            end
        end
        if list and exports.bs_core:IsLoaded() then
            for id, info in pairs(list) do
                if not local_[id] and type(info) == 'table' and info.x and #(me - vector3(info.x, info.y, info.z)) <= C.Adopt.streamRange then
                    spawn(id, info)
                end
            end
        end
    end
end)

AddEventHandler('bs:k9:feed', function(payload)
    local id = payload and payload.args and payload.args.spot
    local s = id and local_[id]
    if not s or feeding then return end
    if BSK9.state and BSK9.state.dog then BSK9.Notify(L('k9.have_one'), 'warn'); return end
    CreateThread(function()
        feeding = id
        local ped = s.ped
        ClearPedTasks(ped)
        TaskTurnPedToFaceEntity(ped, PlayerPedId(), 1500)
        SetTimeout(800, function() if DoesEntityExist(ped) then BSK9Anim.Play(ped, s.model, 'sit', true) end end)
        local ok, done = pcall(function()
            return exports.bs_interactions:RunSearch(L('k9.feeding'), C.Adopt.feedTime, { pose = 'kneel', entity = ped })
        end)
        if ok and done and not IsEntityDead(PlayerPedId()) then
            local r = BSK9.Action('k9:adopt', id)
            if r.ok then
                BSK9.Notify(L('k9.adopted', { name = r.name or '' }), 'success', 6000)
                PlaySoundFrontend(-1, 'PICK_UP', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
            end
        else
            BSK9.Notify(L('k9.feed_stopped'), 'info')
        end
        feeding = false
        if local_[id] and DoesEntityExist(local_[id].ped) then
            local p = local_[id].ped
            local at = GetEntityCoords(p)
            ClearPedTasks(p)
            TaskWanderInArea(p, at.x, at.y, at.z, 4.0, 2.0, 6.0)
        end
    end)
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for id in pairs(local_) do despawn(id) end
end)

function BSK9StrayDebug()
    local out = {}
    for id, s in pairs(local_) do out[#out + 1] = ('%s %s exists=%s'):format(id, s.model, tostring(DoesEntityExist(s.ped))) end
    return out
end
