-- Parkour v3 input, perks, carry weight, falls and zombie chases.
-- Space near an obstacle and the move key (Mouse 4 by default) both pick the obstacle move,
-- with coyote time and an input buffer. The move key alone, while sprinting, is the slide.

local S, T = Parkour.Settings, Parkour.Tuning
local P3 = Parkour.Pk3 or {}

local PERKS = {
    'pk_basics', 'pk_advanced', 'pk_high_reach', 'pk_long_slide', 'pk_wall_runner', 'pk_double_wall', 'pk_cat_balance',
    'pk_spring_heels', 'pk_steady_breath', 'pk_iron_grip', 'pk_soft_landing', 'pk_pack_mule', 'pk_second_wind',
    'pk_marathon', 'pk_cat_landing', 'pk_quick_recovery', 'pk_breakaway', 'pk_adrenaline', 'pk_shake_off',
    'pk_low_profile', 'pk_ghost_runner', 'pk_escape_artist',
}

local function refreshPerks()
    if GetResourceState('bs_skills') ~= 'started' then return end
    local out = {}
    for _, id in ipairs(PERKS) do
        local ok, v = pcall(function() return exports.bs_skills:HasPerk(id) end)
        out[id] = ok and v == true or nil
    end
    PK.perks = out
    local ok, lvl = pcall(function() return exports.bs_skills:GetSkillLevel('parkour') end)
    PK.level = ok and tonumber(lvl) or 0
end
AddEventHandler('bs:skills:changed', refreshPerks)
CreateThread(function() while true do refreshPerks() Wait(10000) end end)

-- Weight comes down with the inventory state
RegisterNetEvent('bs:inventory:state', function(payload)
    if type(payload) ~= 'table' or type(payload.player) ~= 'table' then return end
    local w, m = tonumber(payload.player.weight) or 0, tonumber(payload.player.maxWeight) or 40
    PK.weight = m > 0 and w / m or 0.0
end)

function PK.Limits()
    local high = PK.Advanced() and PK.Allowed('climbHigh')
    return {
        stepMin = P3.autoStep and (P3.stepMin or 0.3) or 0.45,
        stepMax = P3.autoStep and (P3.stepMax or 0.5) or 0.45,
        vault = T.vaultMax,
        vaultDepth = P3.vaultDepth or 1.0,
        maxDrop = P3.vaultMaxDrop or 2.5,
        climb = T.climbMax,
        climbHigh = high and (T.climbHighMax + (PK.Has('pk_high_reach') and 0.6 or 0.0)) or T.climbMax,
        bonnetMin = P3.bonnetMin or 0.6,
        bonnetMax = P3.bonnetMax or 1.25,
        bonnetDepth = P3.bonnetDepth or 3.2,
        Stairs = P3.Stairs,
    }
end

local function blocked(ped)
    if IsPedInAnyVehicle(ped, true) or IsPedSwimming(ped) or IsPedRagdoll(ped) or IsEntityDead(ped) then return true end
    if IsPedCuffed(ped) or IsPlayerFreeAiming(PlayerId()) or IsPedInCover(ped, false) then return true end
    -- GTA is already climbing or vaulting: it owns the ped. No move, auto step or task may start on top
    -- of a running climb (a second climb task restarts it from mid-air, which reads as a jump onto the top).
    if IsPedClimbing(ped) or IsPedVaulting(ped) then return true end
    if GetResourceState('bs_medical') == 'started' then
        local ok, down = pcall(function() return exports.bs_medical:IsDowned() end)
        if ok and down then return true end
    end
    if GetResourceState('bs_inventory') == 'started' then
        local ok, open = pcall(function() return exports.bs_inventory:IsOpen() end)
        if ok and open then return true end
    end
    return false
end

-- Detect kind -> the move it uses for permission, cooldown and XP
local MOVE_OF = { vault = 'vault', climb = 'climb', climbHigh = 'climbHigh', bonnet = 'bonnet', native = 'climb', step = 'step' }

local function usable(kind)
    local m = MOVE_OF[kind]
    return m ~= nil and PK.Allowed(m) and PK.Ready(m)
end

local function run(kind, info)
    if P3.useNative and kind ~= 'step' then kind = 'native' end
    -- vault and climb use GTA's own climb (real clips with IK) unless own clips are switched on
    if (kind == 'vault' or kind == 'climb') and not P3.ownVaultClimb then kind = 'native' end
    if kind == 'vault' then return PK.Start('vault', PK3.Vault, info)
    elseif kind == 'climb' then return PK.Start('climb', PK3.Climb, info, 'climb')
    elseif kind == 'climbHigh' then return PK.Start('climbHigh', PK3.Climb, info, 'climbHigh')
    elseif kind == 'bonnet' then return PK.Start('bonnet', PK3.Bonnet, info)
    elseif kind == 'step' then return PK.Start('step', PK3.Step, info)
    elseif kind == 'native' then return PK.Start('climb', PK3.NativeMove, 'climb', info) end
    return false
end

-- Does this obstacle end up as GTA's own climb on this build? (no own clip for it). Cached a few seconds,
-- the probe asks every 50 ms.
local nativeCache = {}
local function goesNative(kind)
    if P3.useNative or kind == 'native' then return true end
    if (kind == 'vault' or kind == 'climb') and not P3.ownVaultClimb then return true end
    local c, now = nativeCache[kind], GetGameTimer()
    if c and now - c.at < 5000 then return c.v end
    local ok, how = pcall(PK3.Plan, MOVE_OF[kind] or kind)
    local v = ok and how == 'native'
    nativeCache[kind] = { v = v, at = now }
    return v
end

-- Last obstacle seen (Cand) and last tall wall seen (Wall), with the time they were seen
local Cand, Wall, PressAt, GroundAt, JumpAt = nil, nil, nil, 0, nil
local KeyHold = nil      -- move key pressed while a native obstacle was still too far for GTA's climb

-- How far in front of the face the ped is now (metres, along the face normal)
local function faceDist(ped, info)
    return Detect.Dot2(GetEntityCoords(ped) - info.wall, info.normal)
end

-- Still in front of the face (not already past it) and close enough
local function ahead(ped, info)
    local s = faceDist(ped, info)
    return s > 0.05 and s < (P3.reachMax or 1.9) + 0.4
end

-- A native candidate is only handed to TaskClimb from about where GTA's own climb would start it. The
-- probe reads obstacles up to ~2 m out; a climb task given from there has to bridge the gap to the

local function inNativeReach(ped, c)
    return faceDist(ped, c.info) <= (P3.nativeFireDist or 1.1)
end

-- Space with a native candidate: 'jump' (default) leaves Space to GTA's own jump, which climbs or vaults
-- the obstacle itself exactly as in the base game; 'task' takes Space and gives TaskClimb once in reach.
local function leaveSpaceToGta(ped, c)
    if not c.native then return false end
    if (P3.nativeSpace or 'jump') ~= 'task' then return true end
    return not inNativeReach(ped, c)
end

local function fresh(ped, c)
    return c and GetGameTimer() - c.at <= (P3.coyoteMs or 150) and ahead(ped, c.info)
end

local function fire(c)
    if not c then return false end
    Cand, PressAt = nil, nil
    return run(c.kind, c.info)
end

-- GTA started a climb or vault itself (Space was left to its jump) with a parkour obstacle just read:
-- the move is that climb. It is only watched - no task, no position - and pays XP like any other move.
local LastSeen = nil
local function adoptNativeClimb(ped)
    if P3.adoptNative == false or PK.busy or not S.enabled then return end
    if not (IsPedClimbing(ped) or IsPedVaulting(ped)) then return end
    local c = LastSeen
    LastSeen = nil
    if not c or not c.native or GetGameTimer() - c.at > (P3.adoptMs or 600) then return end
    local m = MOVE_OF[c.kind]
    if m == nil or m == 'step' or not usable(c.kind) then return end
    Cand, PressAt, KeyHold = nil, nil, nil
    PK.Start(m, PK3.NativeMove, m, c.info, true)
end

-- Probe: reads the obstacle ahead while on foot, plus a moment after leaving the ground
CreateThread(function()
    while true do
        local sleep = 250
        local ped = PlayerPedId()
        if LastSeen then
            if GetGameTimer() - LastSeen.at > (P3.adoptMs or 600) then LastSeen = nil
            else
                adoptNativeClimb(ped)
                if LastSeen then sleep = 50 end  -- keep looking closely while a fresh read can be adopted
            end
        end
        if S.enabled and IsPedOnFoot(ped) and not PK.busy and not blocked(ped) then
            sleep = P3.probeMs or 50
            local now = GetGameTimer()
            local air = IsPedFalling(ped) or IsPedJumping(ped) or IsPedInParachuteFreeFall(ped)
            if not air then GroundAt, JumpAt = now, nil
            elseif IsPedJumping(ped) and not JumpAt then JumpAt = now end
            local window = not air or now - GroundAt <= (P3.coyoteMs or 150) or (JumpAt and now - JumpAt <= (P3.jumpWindowMs or 300))
            if window then
                local speed = GetEntitySpeed(ped)
                local reach = math.max(1.0, math.min(P3.reachMax or 1.9, (P3.reachBase or 1.0) + speed * (P3.reachPerSpeed or 0.12)))
                local info = Detect.Front(ped, reach, PK.Limits())
                local t = GetGameTimer()
                if S.debug then
                    local k = info and info.kind or 'none'
                    if k ~= PK.lastRead then
                        PK.lastRead = k
                        if info then
                            print(('^5[bs_parkour] reads %s: height %.2f dist %.2f edge %s top %.2f stand %s land %s -> move %s^7')
                                :format(k, info.height or -1.0, info.dist or -1.0, tostring(info.edge),
                                    info.top or -1.0, tostring(info.stand ~= nil), tostring(info.land ~= nil),
                                    tostring(MOVE_OF[k])))
                        end
                    end
                end
                if info and not PK.busy then
                    if info.kind == 'stairs' or info.kind == 'blocked' then
                        Cand, Wall, PressAt = nil, nil, nil
                    elseif info.kind == 'wall' then
                        Cand = nil
                        Wall = { info = info, at = t }
                    elseif info.kind == 'step' then
                        if P3.autoStep and not air and speed > 1.0 and info.dist < 0.65 and usable('step') then run('step', info) end
                    elseif usable(info.kind) then
                        Cand = { kind = info.kind, info = info, at = t, native = goesNative(info.kind) }
                        LastSeen = Cand
                    end
                end
                -- buffered press: Space a moment before the obstacle was read. Not for a native obstacle:
                -- that Space already went to GTA's own jump, and the jump climbs it (or not) by itself.
                ---@type table|nil
                local c = Cand
                if c and PressAt and t - PressAt <= (P3.bufferMs or 120) + (P3.probeMs or 50) and fresh(ped, c)
                   and not c.native then fire(c) end
                -- move key pressed a little early on a native obstacle: fire once GTA's own reach is met
                if KeyHold and t - KeyHold > (P3.nativeHoldMs or 600) then KeyHold = nil end
                c = Cand
                if c and KeyHold and fresh(ped, c) and c.native and not air and inNativeReach(ped, c) then
                    KeyHold = nil
                    fire(c)
                end
            end
        end
        Wait(sleep)
    end
end)

-- Space: takes over the jump only while a move is ready, otherwise the jump is left alone
CreateThread(function()
    while true do
        local sleep = 200
        if S.enabled and S.contextJump then
            local ped = PlayerPedId()
            if IsPedOnFoot(ped) and not PK.busy then
                sleep = 0
                ---@type table|nil
                local c = Cand
                local live = c ~= nil and fresh(ped, c)
                if c and live and not leaveSpaceToGta(ped, c) then
                    DisableControlAction(0, 22, true)
                    if IsDisabledControlJustPressed(0, 22) then fire(c) end
                elseif IsControlJustPressed(0, 22) then
                    PressAt = GetGameTimer()
                    PK.rollPressedAt = PressAt
                    PK.spaceAt = PressAt      -- the wall grab watches the jump this press starts (cl_pk3_ledge)
                    if c and live then
                        PK.Trace(MOVE_OF[c.kind], 'LEFT TO GTA', ('Space went to the game\'s own jump, face %.2f m ahead')
                            :format(faceDist(ped, c.info)))
                    end
                end
            end
        end
        Wait(sleep)
    end
end)

-- Move key: obstacle move when one is ready, wall bounce on a tall wall (advanced), else the sprint slide
local function moveKey()
    if not S.enabled then return end
    local ped = PlayerPedId()
    PK.keyAt = GetGameTimer()
    if PK.busy then return end
    if IsPedFalling(ped) or IsPedJumping(ped) then
        PK.rollPressedAt = GetGameTimer()
        return
    end
    if blocked(ped) then return end
    ---@type table|nil
    local c = Cand
    if c and S.moveKeyObstacles ~= false and fresh(ped, c) and c.kind ~= 'step' then
        -- a native obstacle still out of GTA's own climb reach: wait for it instead of tasking from afar
        if c.native and not inNativeReach(ped, c) then
            KeyHold = GetGameTimer()
            PK.Trace(MOVE_OF[c.kind], 'held', ('face %.2f m ahead, TaskClimb waits until %.2f m')
                :format(faceDist(ped, c.info), P3.nativeFireDist or 1.1))
            return
        end
        fire(c)
        return
    end
    local sprinting = IsPedSprinting(ped) or IsPedRunning(ped)
    if not sprinting then return end
    if fresh(ped, Wall) and Wall.info.dist <= 1.6 and PK.Allowed('walljump') and PK.Ready('walljump') then
        local w = Wall
        Wall = nil
        PK.Start('walljump', PK.WallUp, w.info)
        return
    end
    if PK.Allowed('slide') and PK.Ready('slide') and IsPedSprinting(ped) then
        PK.Start('slide', PK.Slide)
    end
end
-- Same command name as v1, so players keep their Mouse 4 (or custom) binding
RegisterCommand('+bsparkourmove', moveKey, false)
RegisterCommand('-bsparkourmove', function() end, false)
RegisterKeyMapping('+bsparkourmove', 'Parkour: slide / vault / climb', S.moveKeyDevice or 'MOUSE_BUTTON', S.moveKey or 'MOUSE_EXTRABTN1')

-- Admin dev check (server command parkouranims): which clips load, optionally play one in place
RegisterNetEvent('bs:parkour:animcheck', function(kind)
    local rows = PK.AnimReport()
    print('^3[bs_parkour] animation check^7')
    for _, r in ipairs(rows) do
        print(('%-10s %-40s %-32s %s'):format(r.kind, r.dict, r.clip,
            not r.exists and '^1no dict^7' or not r.loaded and '^1not loaded^7' or r.length <= 0 and '^1no clip^7' or ('^2ok %.2fs^7'):format(r.length)))
    end
    if type(kind) == 'string' then PK.DebugPlay(kind) end
    TriggerEvent('bs:ui:notify', { type = 'info', message = 'Parkour animation check printed to F8.', duration = 3000 })
end)

-- Startup animation report (Parkour.Pk3.StartupCheck). Console only, printed once delayMs after the
-- resource starts, and never again: a dictionary that does not load used to be invisible until a player
-- pressed Space at an obstacle and the move quietly became GTA's own climb. Every dict an enabled move
-- can ask for is requested with a timeout and anything that does not arrive is printed with the moves
-- that own it, followed by any move that has nothing left to play.
-- It reports only. PK3.Plan probes the move resolver without filling its cache, and nothing here ever
-- releases a dict, so a slow or failed load in this thread cannot change what a move does afterwards.
CreateThread(function()
    local C = P3.StartupCheck or {}
    if C.enabled == false then return end
    Wait(C.delayMs or 15000)

    local owners, order = {}, {}
    local function want(dict, kind)
        if type(dict) ~= 'string' then return end
        if not owners[dict] then owners[dict] = {} order[#order + 1] = dict end
        for _, k in ipairs(owners[dict]) do if k == kind then return end end
        owners[dict][#owners[dict] + 1] = kind
    end
    for kind, m in pairs(Parkour.Moves or {}) do
        if m.enabled and PK3.Implemented[kind] then
            -- an optional pack that is not installed is a choice, not a fault, so it is not asked for here
            for _, pack in ipairs(Parkour.CustomAnims or {}) do
                if pack.clips and pack.clips[kind] and not pack.optional then want(pack.dict, kind) end
            end
            for _, a in ipairs(Parkour.Anims[kind] or {}) do want(a.dict, kind) end
            for _, cands in ipairs(PK3.SlotsFor(kind) or {}) do
                for _, a in ipairs(cands) do want(a.dict, kind) end
            end
        end
    end

    local failed = {}
    for _, dict in ipairs(order) do
        local ok = DoesAnimDictExist(dict)
        if ok then
            RequestAnimDict(dict)
            local by = GetGameTimer() + (C.timeoutMs or 5000)
            while not HasAnimDictLoaded(dict) and GetGameTimer() < by do Wait(50) end
            ok = HasAnimDictLoaded(dict)
        end
        if not ok then failed[#failed + 1] = ('%s  (used by %s)'):format(dict, table.concat(owners[dict], ', ')) end
    end

    local silent = {}
    for kind in pairs(Parkour.Moves or {}) do
        local how, why = PK3.Plan(kind)
        if how == 'none' or how == 'dead' then silent[#silent + 1] = ('%s: %s'):format(kind, why) end
    end
    table.sort(silent)

    if #failed > 0 then
        print(('^1[bs_parkour] %d animation dictionary/ies did not load within %d ms:^7'):format(#failed, C.timeoutMs or 5000))
        for _, lineText in ipairs(failed) do print('^1  ' .. lineText .. '^7') end
    end
    if #silent > 0 then
        print(('^1[bs_parkour] %d move(s) have nothing to play:^7'):format(#silent))
        for _, lineText in ipairs(silent) do print('^1  ' .. lineText .. '^7') end
        print('^1[bs_parkour] run /pkcliptest for the full picture, or switch those moves off in Parkour.Moves.^7')
    end
    if #failed == 0 and #silent == 0 and C.quietWhenOk ~= true then
        print(('^2[bs_parkour] %d animation dictionaries loaded, every enabled move has something to play.^7'):format(#order))
    end
end)

-- No shooting mid-move, a short shake after
CreateThread(function()
    local shaking = false
    while true do
        local now = GetGameTimer()
        if PK.busy and S.noFireDuringMove then
            DisablePlayerFiring(PlayerId(), true)
            DisableControlAction(0, 24, true)
            DisableControlAction(0, 25, true)
            DisableControlAction(0, 257, true)
            Wait(0)
        elseif now < PK.penaltyUntil then
            if not shaking and IsPlayerFreeAiming(PlayerId()) then
                ShakeGameplayCam('HAND_SHAKE', S.aimPenaltyShake or 0.35)
                shaking = true
            end
            Wait(0)
        else
            if shaking then StopGameplayCamShaking(true) shaking = false end
            Wait(150)
        end
    end
end)

-- Falls: passive damage reduction from the skill, and a roll when timed (or always with Cat landing)
function PK.FallReduction()
    local r = math.min(S.fallReduceMax or 0.5, (PK.level or 0) * (S.fallReducePerLevel or 0))
    if PK.Has('pk_soft_landing') then r = r + 0.15 end
    return math.min(0.9, r)
end

CreateThread(function()
    local falling, topZ, guarded = false, 0.0, false
    while true do
        local ped = PlayerPedId()
        local sleep = 100
        if S.enabled and not IsPedInAnyVehicle(ped, false) then
            local z = GetEntityCoords(ped).z
            local inAir = IsPedFalling(ped) or (IsPedJumping(ped) and GetEntityVelocity(ped).z < -2.0)
            if inAir and not PK.busy then
                sleep = 0
                if not falling then falling, topZ = true, z end
                topZ = math.max(topZ, z)
                local drop = topZ - z
                local vz = GetEntityVelocity(ped).z
                if IsDisabledControlJustPressed(0, 22) or IsControlJustPressed(0, 22) then PK.rollPressedAt = GetGameTimer() end
                -- Take over the landing just before impact, then apply our own damage
                if not guarded and drop > S.fallSafeHeight * 0.6 and vz < -5.0 and GetEntityHeightAboveGround(ped) < 2.2
                   and not GetPlayerInvincible(PlayerId()) then
                    SetEntityInvincible(ped, true)
                    guarded, PK.fallGuard = true, true
                end
            elseif falling then
                falling = false
                PK.airRuns = 0
                local drop = topZ - z
                if guarded then
                    Wait(60)
                    SetEntityInvincible(ped, false)
                    guarded, PK.fallGuard = false, nil
                    if not IsEntityInWater(ped) then
                        local maxRoll = PK.Has('pk_cat_landing') and 12.0 or S.rollMaxHeight
                        local timed = PK.rollPressedAt and GetGameTimer() - PK.rollPressedAt <= (S.rollWindowMs or 450) + 200
                        local roll = PK.Allowed('roll') and drop >= S.rollMinHeight and drop <= maxRoll
                                     and (timed or PK.Has('pk_cat_landing'))
                        local dmg = math.max(0.0, drop - S.fallSafeHeight) * S.fallHpPerMetre * (1.0 - PK.FallReduction())
                        if roll then
                            dmg = dmg * 0.25
                            PK.Start('roll', PK.Roll)
                        end
                        if dmg >= 1.0 then ApplyDamageToPed(ped, math.floor(dmg), false) end
                    end
                end
                PK.rollPressedAt = nil
            end
        else
            if guarded then SetEntityInvincible(ped, false) guarded, PK.fallGuard = false, nil end
            falling = false
        end
        Wait(sleep)
    end
end)

-- Second wind: a landed big move gives a little stamina back
AddEventHandler('bs:parkour:moved', function(kind)
    if PK.Has('pk_second_wind') and (Parkour.Moves[kind] or {}).stamina and Parkour.Moves[kind].stamina > 0 then
        pcall(function() exports.bs_core:AdjustStamina(5) end)
    end
end)

-- Chases: a walker close for a few seconds is a chase; losing every walker breaks it
CreateThread(function()
    local nearSince, lostSince, chaseFrom = nil, nil, nil
    while true do
        Wait(1000)
        if S.enabled and S.escapeEnabled and PK.Has('pk_basics') and GetResourceState('bs_zombies') == 'started' then
            local ped = PlayerPedId()
            local me = GetEntityCoords(ped)
            local close, any = false, false
            local lost = S.lostRange * (PK.Has('pk_escape_artist') and 0.75 or 1.0)
            for _, z in ipairs(GetGamePool('CPed')) do
                if z ~= ped and not IsPedAPlayer(z) and not IsEntityDead(z) then
                    local d = #(GetEntityCoords(z) - me)
                    if d <= lost then
                        local ok, walker = pcall(function() return exports.bs_zombies:IsWalkerPed(z) end)
                        if ok and walker then
                            any = true
                            if d <= S.chaseRange then close = true break end
                        end
                    end
                end
            end
            local now = GetGameTimer()
            if IsEntityDead(ped) then
                nearSince, lostSince, PK.chasing = nil, nil, false
            elseif not PK.chasing then
                if close then
                    nearSince = nearSince or now
                    if now - nearSince >= S.chaseMinSeconds * 1000 then
                        PK.chasing, chaseFrom, lostSince = true, me, nil
                        TriggerServerEvent('bs:parkour:chase')
                    end
                else nearSince = nil end
            else
                if any then lostSince = nil
                else
                    lostSince = lostSince or now
                    local need = S.lostSeconds * 1000 * (PK.Has('pk_escape_artist') and 0.7 or 1.0)
                    if now - lostSince >= need then
                        PK.chasing, nearSince = false, nil
                        if chaseFrom and #(me - chaseFrom) >= S.escapeMinDistance then
                            TriggerServerEvent('bs:parkour:escape')
                        end
                    end
                end
            end
        else
            PK.chasing = false
        end
    end
end)

-- Reads for other resources (zombies can skip grabs while this is true)
exports('IsInMove', function() return PK.busy end)
exports('CurrentMove', function() return PK.move end)
exports('IsChased', function() return PK.chasing end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    PK.Cleanup(PK.busy or PK.colOff)
end)

-- Watchdog: a move past its time limit, or a parkour clip still playing with no move running, is cancelled
CreateThread(function()
    local strayed = 0
    while true do
        Wait(250)
        local ped = PlayerPedId()
        local now = GetGameTimer()
        if PK.busy then
            strayed = 0
            local max = math.max((PK.MaxMs or {})[PK.move or ''] or 4000, PK.expectMs or 0)
            if PK.startedAt and now - PK.startedAt > max then
                print(('^3[bs_parkour] %s ran %d ms, cancelled^7'):format(tostring(PK.move), now - PK.startedAt))
                PK.Cleanup(true)
            end
        elseif now > (PK.debugUntil or 0) then
            local stray = false
            for _, a in ipairs(PK.KnownClips()) do
                if IsEntityPlayingAnim(ped, a.dict, a.clip, 3) then stray = true StopAnimTask(ped, a.dict, a.clip, 3.0) end
            end
            local st = LocalPlayer.state.bsParkour
            if PK.frozen or PK.colOff or (type(st) == 'table' and st.active) then stray = true end
            strayed = stray and strayed + 1 or 0
            -- give a normal blend out a moment before forcing it
            if strayed >= 3 then
                print('^3[bs_parkour] leftover parkour state cleared^7')
                PK.Cleanup(true)
                strayed = 0
            end
        end
    end
end)

-- Last-resort animation watchdog (Parkour.Pk3.Guard). It runs all the time, not only around a move:
-- an obstacle move can hand the ped back and leave it stuck a moment later, so nothing may be running.
-- A ped with no animation on it (bind pose, the move's own clip stopped, or a skeleton that does not move
-- at all) past the threshold is put back under the engine's control by PK3.Repair. Outside a move the
-- threshold is longer and anything that legitimately holds a pose - an emote, prone, a seat, the pause
-- menu, a cutscene, another resource's freeze - is left alone.
CreateThread(function()
    local G = P3.Guard or {}
    local since, lastFix = {}, 0
    -- anything that legitimately holds a still pose outside a move
    local function holding()
        if GetResourceState('bs_emotes') ~= 'started' then return false end
        local ok, v = pcall(function()
            return exports.bs_emotes:IsEmoting() or exports.bs_emotes:IsProne() or exports.bs_emotes:IsSitting()
        end)
        return ok and v == true
    end
    while true do
        local ped = PlayerPedId()
        local now = GetGameTimer()
        local watch = PK.busy or (PK.endedAt and now - PK.endedAt < (G.afterMoveMs or 3000)) or now < (PK.debugUntil or 0)
        local sleep = watch and (G.sampleMs or 50) or (G.idleSampleMs or 250)
        local usable = G.enabled ~= false and not PK.testing
                       and not IsPedRagdoll(ped) and not IsEntityDead(ped)
                       and not IsPedInAnyVehicle(ped, true) and not IsPedSwimming(ped)
                       and not IsEntityPositionFrozen(ped) and not IsPauseMenuActive()
                       and not IsPlayerSwitchInProgress() and not IsCutsceneActive()
        if usable and (watch or G.alwaysOn ~= false) and (watch or not holding()) then
            local why, test = PK3.DeadPose(ped, now, G)
            if why then
                since[test] = since[test] or now
                local need
                if test == 'frozen' then need = watch and (G.frozenMs or 700) or (G.idleFrozenMs or 1600)
                else need = watch and (G.tposeMs or 400) or (G.idleTposeMs or 700) end
                if now - since[test] >= need and now - lastFix >= (G.cooldownMs or 1500) then
                    since, lastFix = {}, now
                    local clip = PK3.lastClip or 'none'
                    -- a clip that showed this during its own move is not used again this session
                    if watch and PK.busy and PK3.clip and PK3.lastClip and now >= (PK.debugUntil or 0) then
                        PK3.bad[PK3.lastClip] = true
                    end
                    if PK.busy or PK.colOff or PK.frozen then PK.Cleanup(true) end
                    SetEntityCollision(ped, true, true)
                    local how = PK3.Repair(ped)
                    PK.debugUntil = 0
                    print(('^1[bs_parkour] %s for %d ms (move %s, last clip %s), %s^7')
                        :format(why, need, tostring(PK.move or 'none'), clip, how))
                    if G.notify ~= false then
                        TriggerEvent('bs:ui:notify', { type = 'warn', message = L('pk.pose_fixed'), duration = 2500 })
                    end
                end
            else
                since = {}
            end
        else
            since = {}
        end
        Wait(sleep)
    end
end)

-- Emergency: /parkourreset puts the ped back to normal at once
RegisterCommand('parkourreset', function()
    local ped = PlayerPedId()
    PK.Cleanup(true)
    if PK.fallGuard then SetEntityInvincible(ped, false) PK.fallGuard = nil end
    SetEntityCollision(ped, true, true)
    ClearPedTasksImmediately(ped)
    PK.airRuns, PK.rollPressedAt, PK.keyAt = 0, nil, nil
    Cand, Wall, PressAt, KeyHold, LastSeen = nil, nil, nil, nil, nil
    TriggerEvent('bs:ui:notify', { type = 'info', message = L('pk.reset'), duration = 2500 })
end, false)

-- /pkdebug (admin, sent by the server): one F8 line per move saying whether GTA moved the ped (NATIVE),
-- our clip and the script did (CLIP+CARRY / CARRY), or the ped was rescued (RESCUE). See PK.Trace.
RegisterNetEvent('bs:parkour:trace', function()
    PK.trace = not PK.trace
    print(('^5[bs_parkour] move trace %s^7'):format(PK.trace and 'on' or 'off'))
    TriggerEvent('bs:ui:notify', { type = 'info', message = L(PK.trace and 'pk.trace_on' or 'pk.trace_off'), duration = 2500 })
end)

-- Start clean (bs_emotes skips its double-tap stumble while a move is active)
LocalPlayer.state:set('bsParkour', { active = false }, true)

-- Debug menu (bs_fpdebug)
exports('DebugData', function()
    local rows, kinds, bad = PK.AnimReport(), {}, {}
    for k in pairs(Parkour.Anims) do kinds[#kinds + 1] = k end
    table.sort(kinds)
    for _, set in ipairs(PK3.DebugSets()) do kinds[#kinds + 1] = set.id end
    for _, r in ipairs(rows) do
        if not r.exists or not r.loaded or r.length <= 0 then bad[#bad + 1] = r.kind .. ' ' .. r.dict .. '/' .. r.clip end
    end
    return { kinds = kinds, failed = bad }
end)

local function debugClip(kind)
    for _, set in ipairs(PK3.DebugSets()) do
        if set.id == kind then return PK3.Resolve(set.cands) end
    end
    return PK.AnimFor(kind) or nil
end

function PK.DebugPlay(kind)
    if PK.busy then return false end
    local ped = PlayerPedId()
    local a = debugClip(kind)
    if not a then return false end
    ClearPedTasks(ped)
    PK.debugUntil = GetGameTimer() + 3500
    TaskPlayAnim(ped, a.dict, a.clip, 6.0, 3.0, 3000, 0, 0.0, false, false, false)
    print(('[bs_parkour] playing %s: %s / %s'):format(kind, a.dict, a.clip))
    return true
end
exports('DebugPlay', function(kind) return PK.DebugPlay(kind) end)
