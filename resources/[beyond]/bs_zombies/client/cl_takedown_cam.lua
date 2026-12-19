-- bs_zombies - takedown camera (phase 2b). Per player, ESC > Settings > Takedown camera: 'punch' (default, a short
-- shake and push-in at the blow), 'killcam' (a cinematic side angle for the whole move) or 'off'. F1 > Melee feel >
-- Takedown camera (Zombies.Melee.takedownCam) can force the kill-cam for everyone or switch it off; a player who
-- picked Off always keeps Off. A scripted camera is never left on: it is dropped at the end of the move, on any
-- cancel, on death, on unload, on resource stop, and by a watchdog.

local KVP = 'bs_zombies:tdcam'
local MODES = { punch = true, killcam = true, off = true }
local pref = 'punch'
do
    local v = GetResourceKvpString(KVP)
    if v and MODES[v] then pref = v end
end

local function M() return Zombies.Melee or {} end

local function serverRule()
    local r = M().takedownCam
    if r == 'force' or r == 'disable' then return r end
    return 'player'
end

--- What this player gets right now: 'punch' | 'killcam' | 'off'
local function mode()
    if pref == 'off' then return 'off' end
    local rule = serverRule()
    if rule == 'force' then return 'killcam' end
    if rule == 'disable' and pref == 'killcam' then return 'punch' end
    return pref
end

-- Another script camera already owns the view: never fight it
local function canScript()
    if GetRenderingCam() ~= -1 then return false end
    for _, res in ipairs({ 'bs_cinecam' }) do
        if GetResourceState(res) == 'started' then
            local ok, active = pcall(function() return exports[res]:IsActive() end)
            if ok and active then return false end
        end
    end
    return true
end

local cam, camKind, camUntil = nil, nil, 0

local function stopCam(blendMs)
    if not cam then return end
    local blend = tonumber(blendMs) or 300
    RenderScriptCams(false, blend > 0, math.max(0, blend), true, false)
    if DoesCamExist(cam) then DestroyCam(cam, false) end
    cam, camKind, camUntil = nil, nil, 0
end

-- First clear spot on either side of the pair, slightly behind the player so both faces read
local function sideSpot(mid, dirX, dirY, dist, up, player)
    for _, s in ipairs({ 1.0, -1.0 }) do
        local px, py = -dirY * s, dirX * s
        local x = mid.x + px * dist * 0.9 - dirX * dist * 0.35
        local y = mid.y + py * dist * 0.9 - dirY * dist * 0.35
        local z = mid.z + up
        local ray = StartExpensiveSynchronousShapeTestLosProbe(mid.x, mid.y, mid.z + 0.2, x, y, z, 17, player, 0)
        local _, hit = GetShapeTestResult(ray)
        if hit == 0 or hit == false then return vector3(x, y, z) end
    end
    return nil
end

local TC = {}

--- Mode in force for this player (for /zmeleedebug)
function TC.Mode() return mode() end

--- Start of a takedown. Returns the mode actually used ('killcam' falls back to 'punch' when no clear angle).
function TC.Begin(player, zed, durationMs)
    stopCam(0)
    local m = mode()
    if m ~= 'killcam' then return m end
    if not canScript() or not DoesEntityExist(zed) then return 'punch' end
    local cfg = M()
    local a, b = GetEntityCoords(player), GetEntityCoords(zed)
    local mid = (a + b) / 2.0
    local dx, dy = b.x - a.x, b.y - a.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.05 then dx, dy, len = 0.0, 1.0, 1.0 end
    dx, dy = dx / len, dy / len
    local at = sideSpot(mid, dx, dy, tonumber(cfg.killCamDistance) or 2.4, tonumber(cfg.killCamHeight) or 0.45, player)
    if not at then return 'punch' end
    cam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', at.x, at.y, at.z, 0.0, 0.0, 0.0,
        tonumber(cfg.killCamFov) or 50.0, false, 2)
    PointCamAtCoord(cam, mid.x, mid.y, mid.z + 0.1)
    SetCamActive(cam, true)
    RenderScriptCams(true, true, 250, true, false)
    camKind = 'killcam'
    camUntil = GetGameTimer() + math.max(500, math.floor(tonumber(durationMs) or 2000)) + 1500
    return 'killcam'
end

-- Punch: shake, plus a short push-in in third person (first person has no camera to push: shake only)
local function punch()
    local cfg = M()
    local shake = tonumber(cfg.camPunchShake) or 0.25
    if shake > 0 then ShakeGameplayCam('SMALL_EXPLOSION_SHAKE', math.min(1.0, shake)) end
    local fov = tonumber(cfg.camPunchFov) or 6.0
    if fov <= 0 or cam or GetFollowPedCamViewMode() == 4 or not canScript() then return end
    local ms = math.max(60, math.floor(tonumber(cfg.camPunchMs) or 160))
    local p, r, f = GetGameplayCamCoord(), GetGameplayCamRot(2), GetGameplayCamFov()
    cam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', p.x, p.y, p.z, r.x, r.y, r.z, f, true, 2)
    RenderScriptCams(true, false, 0, true, false)
    camKind = 'punch'
    camUntil = GetGameTimer() + ms + 1500
    local mine = cam
    CreateThread(function()
        local t0 = GetGameTimer()
        while cam == mine and GetGameTimer() - t0 < ms do
            local k = (GetGameTimer() - t0) / ms
            SetCamFov(mine, f - fov * math.sin(k * math.pi * 0.5))
            Wait(0)
        end
        if cam == mine then stopCam(220) end
    end)
end

--- The blow lands
function TC.Impact()
    local m = mode()
    if m == 'off' then return end
    if cam and camKind == 'killcam' then
        local shake = tonumber(M().camPunchShake) or 0.25
        if shake > 0 then ShakeCam(cam, 'SMALL_EXPLOSION_SHAKE', math.min(1.0, shake)) end
        return
    end
    punch()
end

--- End of the move or any cancel
function TC.End(blendMs)
    if camKind == 'punch' then return end -- the punch ends itself a moment later
    stopCam(blendMs)
end

Zombies.TakedownCam = TC

-- Watchdog: no scripted camera outlives its move, a death or an unload
CreateThread(function()
    while true do
        Wait(250)
        if cam then
            local ped = PlayerPedId()
            if GetGameTimer() > camUntil or IsEntityDead(ped) or LocalPlayer.state.bsDowned then stopCam(0) end
        end
    end
end)
AddEventHandler('bs:hook:player:unloaded', function() stopCam(0) end)
AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and cam then
        RenderScriptCams(false, false, 0, true, false)
        if DoesCamExist(cam) then DestroyCam(cam, false) end
        cam = nil
    end
end)

-- ESC > Settings row (bs_pause SETTING_OWNERS: GetSettings / ApplySettings / PauseStrings)
exports('GetSettings', function() return { takedownCam = pref } end)
exports('ApplySettings', function(patch)
    if type(patch) ~= 'table' or not MODES[patch.takedownCam] or patch.takedownCam == pref then return false end
    pref = patch.takedownCam
    SetResourceKvp(KVP, pref)
    if pref == 'off' then stopCam(0) end
    return true
end)
exports('PauseStrings', function()
    return {
        ['set.takedownCam'] = L('zed.tdcam_setting'),
        ['st.d_takedownCam'] = L('zed.tdcam_desc'),
        ['zcam.punch'] = L('zed.tdcam_punch'),
        ['zcam.killcam'] = L('zed.tdcam_killcam'),
    }
end)
