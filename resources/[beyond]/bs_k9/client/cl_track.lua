-- bs_k9 - tracking wounded wildlife. When you hit a bs_jobs animal (bsAnimal state bag) and it gets away, the dog
-- takes the scent and runs ahead toward it, waiting for you when it gets too far ahead, and points when it is close.
-- Only animals you hurt, and only for K9.Track.timeout seconds after your last hit. Nothing here grants anything:
-- the animal is already streamed to you, the dog just shows you the way.
local C = K9
local T = C.Track
local wounded = {}     -- [ped] = last hit (GetGameTimer)
local target, startedAt, pointedAt = nil, 0, 0
local goal, goalPace = nil, 0
local status = 'idle'

AddEventHandler('gameEventTriggered', function(name, args)
    if name ~= 'CEventNetworkEntityDamage' or not C.enabled or not T.enabled then return end
    local victim, attacker = args[1], args[2]
    if attacker ~= PlayerPedId() or not victim or victim == 0 or not DoesEntityExist(victim) then return end
    if not IsEntityAPed(victim) or IsPedAPlayer(victim) then return end
    local st = NetworkGetEntityIsNetworked(victim) and Entity(victim).state or nil
    if not (st and st.bsAnimal) then return end
    if IsEntityDead(victim) then wounded[victim] = nil; return end
    wounded[victim] = GetGameTimer()
end)

local function stop(why)
    if target then BSK9.Release('track') end
    target, status, goal = nil, why or 'idle', nil
end

local function candidate(me)
    local now = GetGameTimer()
    local best, bestAt
    for ped, at in pairs(wounded) do
        if not DoesEntityExist(ped) or IsEntityDead(ped) or now - at > T.timeout * 1000 then wounded[ped] = nil
        else
            local d = #(GetEntityCoords(ped) - GetEntityCoords(me))
            if d >= T.minDistance and d <= T.range and (not bestAt or at > bestAt) then best, bestAt = ped, at end
        end
    end
    return best
end

CreateThread(function()
    while true do
        local delay = 1000
        if C.enabled and T.enabled then
            local dog = BSK9.Dog()
            local s = BSK9.state
            local me = PlayerPedId()
            if not dog or not s or s.command ~= 'follow' or IsPedInAnyVehicle(me, false) then
                if target then stop('paused') end
            else
                if not target then
                    local pick = candidate(me)
                    if pick and BSK9.Claim('track', 1500) then
                        target, startedAt, status = pick, GetGameTimer(), 'leading'
                        BSK9.Notify(L('k9.track_start', { name = s.name or '' }), 'info', 3500)
                    end
                end
                if target then
                    delay = 500
                    local hitAt = wounded[target]
                    if not DoesEntityExist(target) or IsEntityDead(target) then
                        wounded[target] = nil; stop('dead')
                    elseif not hitAt or GetGameTimer() - hitAt > T.timeout * 1000 then
                        stop('lost'); BSK9.Notify(L('k9.track_lost'), 'info', 3000)
                    elseif #(GetEntityCoords(target) - GetEntityCoords(me)) > T.range then
                        stop('lost'); BSK9.Notify(L('k9.track_lost'), 'info', 3000)
                    elseif BSK9.Layer() == 'alert' then
                        -- a bark has it for a moment; pick the trail up again after
                    elseif BSK9.Claim('track', 1500) then
                        local animalAt = GetEntityCoords(target)
                        local dogAt = GetEntityCoords(dog)
                        local ahead = #(dogAt - GetEntityCoords(me))
                        local close = #(dogAt - animalAt)
                        local pace = math.max(2.0, BSK9Move.PaceOf(me))
                        if close <= T.found then
                            status = 'found'
                            if GetGameTimer() - pointedAt > 4000 then
                                pointedAt = GetGameTimer()
                                ClearPedTasks(dog)
                                TaskTurnPedToFaceCoord(dog, animalAt.x, animalAt.y, animalAt.z, 800)
                                local model = s.model
                                SetTimeout(700, function()
                                    local d2 = BSK9.Dog()
                                    if d2 then BSK9Anim.Play(d2, model, 'pointAhead', false, 2500); BSK9Anim.Bark(d2, model) end
                                end)
                            end
                        elseif ahead > T.lead then
                            -- Too far ahead of you: wait, facing the trail.
                            status = 'waiting'
                            if GetScriptTaskStatus(dog, joaat('SCRIPT_TASK_STAND_STILL')) == 7 then
                                ClearPedTasks(dog); TaskStandStill(dog, -1)
                                TaskTurnPedToFaceCoord(dog, animalAt.x, animalAt.y, animalAt.z, 800)
                            end
                        else
                            -- Re-path only when the animal has moved on or the task ended, so it runs instead of
                            -- stuttering on a fresh path every half second.
                            local running = GetScriptTaskStatus(dog, joaat('SCRIPT_TASK_FOLLOW_NAV_MESH_TO_COORD')) ~= 7
                            if status ~= 'leading' or not running or not goal or #(goal - animalAt) > 4.0 or goalPace ~= pace then
                                TaskFollowNavMeshToCoord(dog, animalAt.x, animalAt.y, animalAt.z, pace, -1, 2.0, 0, 0.0)
                                goal, goalPace = animalAt, pace
                            end
                            status = 'leading'
                        end
                    end
                end
            end
        else
            if target then stop('off') end
        end
        Wait(delay)
    end
end)

function BSK9TrackDebug()
    local n = 0
    for _ in pairs(wounded) do n = n + 1 end
    return { status = status, target = target, wounded = n, since = target and GetGameTimer() - startedAt or 0 }
end
