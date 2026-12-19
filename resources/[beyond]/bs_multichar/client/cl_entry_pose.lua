-- bs_multichar - the survivor's saved pose, played for a moment when they enter the world.
-- Never blocks control: any movement, combat or vehicle input ends it at once, and it only starts on foot.

MulticharEntry = {}

local armed = nil      -- { pose = id, at = ms }
local running = 0
local playing = nil    -- { ped, dict, clip } while the pose is on the player

local function stopPlaying()
    local p = playing
    playing = nil
    if p and DoesEntityExist(p.ped) and IsEntityPlayingAnim(p.ped, p.dict, p.clip, 3) then
        StopAnimTask(p.ped, p.dict, p.clip, 4.0)
    end
end

function MulticharEntry.Arm(poseId)
    armed = { pose = poseId, at = GetGameTimer() }
end

function MulticharEntry.Disarm()
    armed = nil
end

-- Inputs that mean "I want to play now": move, sprint, jump, attack, aim, enter, cover, duck, weapon wheel.
local CANCEL = { 21, 22, 23, 24, 25, 32, 33, 34, 35, 36, 37, 44, 140, 141, 142, 143, 257 }

local function wantsControl()
    for _, c in ipairs(CANCEL) do
        if IsControlPressed(0, c) or IsDisabledControlPressed(0, c) then return true end
    end
    -- Gamepad sticks.
    return math.abs(GetControlNormal(0, 30)) > 0.2 or math.abs(GetControlNormal(0, 31)) > 0.2
end

local function canPose(ped)
    return DoesEntityExist(ped) and not IsEntityDead(ped) and not IsPedInAnyVehicle(ped, true)
        and not IsPedRagdoll(ped) and not IsPedFalling(ped) and not IsPedSwimming(ped)
        and not IsPedGettingIntoAVehicle(ped) and not IsPedClimbing(ped) and IsEntityVisible(ped)
end

local function run(poseId)
    local P = Multichar.Poses or {}
    if P.entryEnabled == false or not MulticharPoses.Enabled() then return end
    local pose = MulticharPoses.Resolve(poseId)
    if not pose then return end
    running = running + 1
    local token = running

    -- The core owns the spawn: wait for its fade-in and for the ped to be free before doing anything.
    local untilAt = GetGameTimer() + 20000
    while GetGameTimer() < untilAt do
        local ped = PlayerPedId()
        if token ~= running then return end
        if IsScreenFadedIn() and not IsPlayerSwitchInProgress() and not IsEntityPositionFrozen(ped)
           and HasCollisionLoadedAroundEntity(ped) and canPose(ped) then break end
        Wait(100)
    end
    if GetGameTimer() >= untilAt then return end
    Wait(math.max(0, math.min(3000, tonumber(P.entryDelayMs) or 400)))

    local ped = PlayerPedId()
    if token ~= running or not canPose(ped) or wantsControl() then return end

    RequestAnimDict(pose.dict)
    local loadBy = GetGameTimer() + 1500
    while not HasAnimDictLoaded(pose.dict) and GetGameTimer() < loadBy do Wait(10) end
    -- A clip the game cannot find is skipped, never played: no T-pose on arrival.
    if not HasAnimDictLoaded(pose.dict) or GetAnimDuration(pose.dict, pose.clip) <= 0.0 then return end
    if token ~= running or not canPose(ped) or wantsControl() then RemoveAnimDict(pose.dict); return end

    local ms = math.max(800, math.min(10000, tonumber(P.entryMs) or 3500))
    -- Upper-body poses play over whatever the legs do; stances are full body and end on the first input below.
    TaskPlayAnim(ped, pose.dict, pose.clip, 4.0, -4.0, ms, pose.upper and 49 or 1, 0.0, false, false, false)
    playing = { ped = ped, dict = pose.dict, clip = pose.clip }
    local stopAt = GetGameTimer() + ms
    while GetGameTimer() < stopAt do
        Wait(0)
        if token ~= running or PlayerPedId() ~= ped or not canPose(ped) or wantsControl() then break end
    end
    stopPlaying()
    RemoveAnimDict(pose.dict)
end

-- bs_core's hook when the chosen survivor is in the world. Only a survivor picked on this screen gets the pose,
-- and only within a minute of picking (a stale arm from a failed join never fires later).
AddEventHandler('bs:hook:player:loaded', function()
    local a = armed
    armed = nil
    if not a or GetGameTimer() - a.at > 60000 then return end
    CreateThread(function() run(a.pose) end)
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    running = running + 1
    stopPlaying()
end)
