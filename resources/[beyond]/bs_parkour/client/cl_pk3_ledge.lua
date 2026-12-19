-- Ledge hang, climb up, let go and shimmy (release idea 8). Built on base game clips only, listed and checked

--   * a move whose clip does not load refuses to start; nothing here ever calls TaskClimb
--   * the catch is physics (velocity towards the hang spot), the climb up is the clip's root motion, with a
--     physics finish only when the clip did not lift the body. A position is set in exactly two places:
--     the shimmy slide of the held body along the edge, and a rescue for a body left inside the wall
--   * every exit goes through PK.End / PK.Cleanup, which unfreeze the body and give ragdoll back

local T = Parkour.Tuning
local function C() return Ledge.Cfg() end
-- the locale function is the global L; inside this file L is also the name of the ledge being held
local function L_(key, vars) return L(key, vars) end

local function ray(a, b) return Detect.Ray(a, b, PlayerPedId()) end
Ledge.WorldRay = ray

-- First clip of a list that loads and exists, skipping clips banned this session (T-pose)
local function pick(list)
    for _, a in ipairs(list or {}) do
        if not PK3.bad[a.dict .. '/' .. a.clip] and PK.LoadDict(a.dict) and GetAnimDuration(a.dict, a.clip) > 0.0 then return a end
    end
    return nil
end
Ledge.Pick = pick

-- Clip slots each move needs (all required). Used by the plan, the startup check and /pkcliptest.
local SLOTS = {
    ledge  = { { 'hangClips', 'hang' }, { 'climbClips', 'climb up' } },
    shimmy = { { 'shimmyClips', 'shimmy' } },
    wallgrab = { { 'runUpClips', 'run up' }, { 'hangClips', 'hang' } },
    wallrun = { { 'wallRunClips', 'wall run' } },
}
Ledge.Slots = SLOTS

function PK3.LedgeSlots(kind)
    local s = SLOTS[kind]
    if not s then return nil end
    local out = {}
    for _, slot in ipairs(s) do out[#out + 1] = C()[slot[1]] or {} end
    return out
end

-- Verdict for PK3.Plan. Never fills a cache and never plays anything.
function PK3.LedgePlan(kind)
    local s = SLOTS[kind]
    if not s then return nil end
    local names = {}
    for _, slot in ipairs(s) do
        local a = pick(C()[slot[1]])
        if not a then return 'none', ('no %s clip in Parkour.Pk3.Ledge.%s loads, the move refuses to start'):format(slot[2], slot[1]) end
        names[#names + 1] = a.dict .. '/' .. a.clip
    end
    return 'clip', table.concat(names, ' + ')
end

function PK3.LedgeDebugSets()
    local out = {}
    for kind, s in pairs(SLOTS) do
        for _, slot in ipairs(s) do
            out[#out + 1] = { id = 'ledge_' .. slot[1], move = kind, cands = C()[slot[1]] or {} }
        end
    end
    return out
end

-- Plays a clip and waits for the engine to confirm it. Marks it as the move's clip for the guard and watchdog.
local function play(ped, a, flag, blendIn)
    TaskPlayAnim(ped, a.dict, a.clip, blendIn or 8.0, -4.0, -1, a.flag or flag or 1, 0.0, false, false, false)
    local by = GetGameTimer() + ((Parkour.Pk3 or {}).confirmMs or 250)
    while PK.Live() and not IsEntityPlayingAnim(ped, a.dict, a.clip, 3) and GetGameTimer() < by do Wait(0) end
    if not PK.Live() then return false end
    if not IsEntityPlayingAnim(ped, a.dict, a.clip, 3) then StopAnimTask(ped, a.dict, a.clip, 4.0) return false end
    PK3.clip = a
    PK3.lastClip = a.dict .. '/' .. a.clip
    PK3.MarkUsed(a)
    return true
end
Ledge.Play = play

-- After a clip starts, the body must really have taken it. A clip caught in a T-pose is banned for the session.
local function poseOk(ped, a)
    local by = GetGameTimer() + ((Parkour.Pk3 or {}).poseCheckMs or 160)
    while PK.Live() and GetGameTimer() < by do Wait(0) end
    if not PK.Live() then return false end
    if PK3.IsTPose(ped) then
        local key = a.dict .. '/' .. a.clip
        PK3.bad[key] = true
        print(('^1[bs_parkour] T-pose on %s, clip banned for this session^7'):format(key))
        StopAnimTask(ped, a.dict, a.clip, 8.0)
        return false
    end
    return true
end
Ledge.PoseOk = poseOk

local function freeze(ped, on)
    FreezeEntityPosition(ped, on)
    PK.frozen = on or nil
end
Ledge.Freeze = freeze

-- Report a move for XP without ending the thread's move (shimmy, the wall grab before its hang)
function PK.Report(kind, from)
    local to = GetEntityCoords(PlayerPedId())
    PK.last[kind] = GetGameTimer()
    from = from or to
    TriggerServerEvent('bs:parkour:move', kind, { from.x, from.y, from.z }, { to.x, to.y, to.z })
    TriggerEvent('bs:parkour:moved', kind)
end

-- Something that must end any hang or run at once: death, ragdoll, a vehicle, a hit
local function interrupted(ped, hp)
    if IsEntityDead(ped) or IsPedRagdoll(ped) or IsPedInAnyVehicle(ped, true) then return 'interrupted' end
    if GetEntityHealth(ped) < hp then return 'hit' end
    return nil
end
Ledge.Interrupted = interrupted

-- Let go: unfreeze, ragdoll back, clip out, a small push off the wall. GTA's fall takes over.
local function letGo(ped, L)
    if PK.frozen then freeze(ped, false) end
    if PK.ragdoll ~= nil then SetPedCanRagdoll(ped, PK.ragdoll) PK.ragdoll = nil end
    if PK3.clip then StopAnimTask(ped, PK3.clip.dict, PK3.clip.clip, 2.0) PK3.clip = nil end
    SetEntityCollision(ped, true, true)
    local push = C().dropPush or 1.2
    if L then SetEntityVelocity(ped, L.normal.x * push, L.normal.y * push, -0.5) end
end
Ledge.LetGo = letGo

-- Physics glide to a point: velocity every frame, never a position. true = within catchTol at the end.
local function glide(ped, target, ms, wantH)
    local c = C()
    local t0 = GetGameTimer()
    local startH = GetEntityHeading(ped)
    while PK.Live() do
        local el = GetGameTimer() - t0
        local p = GetEntityCoords(ped)
        local d = target - p
        if #d <= 0.06 then break end
        local left = (ms - el) / 1000.0
        if left <= 0.0 then break end
        local v = d / math.max(0.05, left)
        local sp = #v
        local cap = c.glideMaxSpeed or 7.0
        if sp > cap then v = v * (cap / sp) end
        SetEntityVelocity(ped, v.x, v.y, v.z)
        if wantH then
            local dh = ((wantH - startH + 540.0) % 360.0) - 180.0
            SetEntityHeading(ped, startH + dh * math.min(1.0, el / math.max(1, ms)))
        end
        Wait(0)
    end
    if not PK.Live() then return false end
    return #(target - GetEntityCoords(ped)) <= (c.catchTol or 0.3)
end
Ledge.Glide = glide

-- Climb up from the hang. The clip's own root motion lifts the body over the edge (climbFlag lets the
-- animation drive it with collision off). If the clip has not lifted the body a quarter of the way by
-- assistAt, the rest is finished by velocity along the edge path. true = standing on top.
local function climbUp(ped, L, from)
    local c = C()
    local a = pick(c.climbClips)
    if not a or not L.stand then return false, a and 'no room on top' or 'no climb clip' end
    if not PK.Spend('ledge', T.ledgeClimbCost or 8) then return false, 'winded' end
    freeze(ped, false)
    local startZ = GetEntityCoords(ped).z
    local goalZ = L.stand.z + 1.0   -- the ped origin when standing on top
    if not play(ped, a, c.climbFlag or 1538, 4.0) then
        freeze(ped, true)
        return false, 'climb clip did not start'
    end
    if not poseOk(ped, a) then freeze(ped, true) return false, 'T-pose' end
    PK.committed = true
    local dur = math.max(400, math.floor(GetAnimDuration(a.dict, a.clip) * 1000 * PK.Slow()))
    if PK.Slow() > 1.0 then SetEntityAnimSpeed(ped, a.dict, a.clip, 1.0 / PK.Slow()) end
    PK.expectMs = (GetGameTimer() - PK.startedAt) + dur + (c.climbPadMs or 500) + 1500
    local t0 = GetGameTimer()
    local assisting = false
    local hp = GetEntityHealth(ped)
    local w1 = vector3(L.edge.x + L.normal.x * 0.05, L.edge.y + L.normal.y * 0.05, L.top + 1.15)
    local w2 = vector3(L.stand.x, L.stand.y, goalZ)
    while PK.Live() do
        local el = GetGameTimer() - t0
        local p = GetEntityCoords(ped)
        if interrupted(ped, hp) then break end
        if not assisting and c.assist ~= false and el >= dur * (c.assistAt or 0.45)
           and p.z - startZ < (goalZ - startZ) * 0.25 then
            assisting = true
            SetEntityCollision(ped, false, true)
            PK.Trace('ledge', 'CLIP+PHYSICS', ('%s/%s lifted only %.2f m by %d%%, finishing by velocity')
                :format(a.dict, a.clip, p.z - startZ, math.floor((c.assistAt or 0.45) * 100)))
        end
        if assisting then
            local tgt = (p.z < L.top + 0.9) and w1 or w2
            local d = tgt - p
            if tgt == w2 and #d < 0.15 then break end
            local v = d * 6.0
            local sp = #v
            if sp > 4.0 then v = v * (4.0 / sp) end
            SetEntityVelocity(ped, v.x, v.y, v.z)
        elseif el >= dur or GetEntityAnimCurrentTime(ped, a.dict, a.clip) >= 0.98 then
            break
        end
        if el > dur + (c.climbPadMs or 500) + 1200 then break end
        Wait(0)
    end
    if not PK.Live() then return false, 'cancelled' end
    SetEntityCollision(ped, true, true)
    local p = GetEntityCoords(ped)
    local up = p.z >= L.top + 0.5
    -- a body that ended inside the wall (below the top but already behind the face) is genuinely stuck:
    -- the only position rescue in this file puts it on the standing spot
    if not up and Ledge.Dot2(p - L.edge, L.normal) < -0.05 and p.z > L.top - 1.2 then
        SetEntityCoordsNoOffset(ped, w2.x, w2.y, w2.z, false, false, false)
        PK.Trace('ledge', 'RESCUE', ('climb ended inside the wall, put on the standing spot (%.2f m)'):format(#(w2 - p)))
        up = true
    end
    PK.Trace('ledge', assisting and 'CLIP+PHYSICS' or 'CLIP (root motion)', ('%s/%s rose %.2f m, %s')
        :format(a.dict, a.clip, p.z - startZ, up and 'on top' or 'did not make it'))
    return up, up and nil or 'clip did not lift the body'
end
Ledge.ClimbUp = climbUp

-- The hang itself: hold, drain stamina, read input. Called by the thread that owns the move, with the body
-- already caught at L.anchor (frozen) and PK.Begin('ledge') done. Ends the move in every branch.
function PK3.HangLoop(L, from, paid)
    local ped = PlayerPedId()
    local c = C()
    local hang = pick(c.hangClips)
    if not hang or not play(ped, hang, 1, 4.0) then
        letGo(ped, L)
        PK.Trace('ledge', 'DECLINED', 'no hang clip would play, let go')
        return PK.End('ledge', false, from, true)
    end
    if not poseOk(ped, hang) then
        letGo(ped, L)
        return PK.End('ledge', false, from, true)
    end
    PK.committed = true
    -- paid = the wall grab already charged for getting here
    if not paid and not PK.Spend('ledge') then letGo(ped, L) return PK.End('ledge', false, from, true) end
    TriggerEvent('bs:ui:notify', { type = 'info', message = L_('pk.hang_help'), duration = 3500 })

    local t0 = GetGameTimer()
    local hp = GetEntityHealth(ped)
    local keyAt0 = PK.keyAt or 0
    local drainAcc, lastT = 0.0, t0
    local shimmyOn = PK.Allowed('shimmy')
    local moving, target, nextL, shimmied, shimmyFrom = false, nil, nil, 0.0, nil
    local shimmyClip, stopWhy, nextProbe = nil, nil, 0
    local maxMs = (c.hangMaxSeconds or 30) * 1000

    -- letting go pays the ledge XP only after a real hang (xpHoldMs)
    local function finish(ok)
        return ok or GetGameTimer() - t0 >= (c.xpHoldMs or 1500)
    end

    while PK.Live() do
        local now = GetGameTimer()
        local dt = (now - lastT) / 1000.0
        lastT = now
        PK.expectMs = (now - PK.startedAt) + 4000      -- the watchdog follows the hang, not a fixed length
        for _, k in ipairs({ 22, 32, 33, 34, 35, 36, 21, 44 }) do DisableControlAction(0, k, true) end

        local why = interrupted(ped, hp)
        if why then
            letGo(ped, L)
            PK.Trace('ledge', 'DECLINED', why .. ' while hanging, let go')
            return PK.End('ledge', false, from, true)
        end

        -- stamina: Iron grip drains 40% less
        local drain = (T.ledgeDrainPerSec or 3.0) * (PK.Has('pk_iron_grip') and 0.6 or 1.0)
        drainAcc = drainAcc + drain * dt
        if drainAcc >= 1.0 then
            local n = math.floor(drainAcc)
            drainAcc = drainAcc - n
            pcall(function() exports.bs_core:AdjustStamina(-n) end)
        end
        if (drain > 0 and PK.Stamina() <= 0.5) or (maxMs > 0 and now - t0 > maxMs) then
            letGo(ped, L)
            TriggerEvent('bs:ui:notify', { type = 'warn', message = L_('pk.lost_grip'), duration = 2500 })
            return PK.End('ledge', finish(false), from, false)
        end

        -- let go: S, Ctrl or the move key
        if IsDisabledControlJustPressed(0, 33) or IsDisabledControlJustPressed(0, 36) or (PK.keyAt or 0) > keyAt0 then
            letGo(ped, L)
            PK.Trace('ledge', 'LET GO', ('held %d ms'):format(now - t0))
            return PK.End('ledge', finish(false), from, false)
        end

        -- climb up: Space or W
        if not moving and (IsDisabledControlJustPressed(0, 22) or IsDisabledControlJustPressed(0, 32)) then
            local ok, cwhy = climbUp(ped, L, from)
            if not PK.Live() then return end
            if ok then return PK.End('ledge', true, from) end
            if cwhy == 'clip did not lift the body' or cwhy == 'T-pose' or cwhy == 'cancelled' then
                letGo(ped, L)
                return PK.End('ledge', false, from, true)
            end
            if cwhy == 'no room on top' then
                TriggerEvent('bs:ui:notify', { type = 'warn', message = L_('pk.no_room'), duration = 2000 })
            end
            -- still hanging (winded, no room, clip would not start): back to the hang clip
            freeze(ped, true)
            if not IsEntityPlayingAnim(ped, hang.dict, hang.clip, 3) then play(ped, hang, 1, 4.0) end
        end

        -- shimmy: A / D. The edge is read again every shimmyProbe metres; corners, ends and steps stop it.
        local dir = (IsDisabledControlPressed(0, 35) and 1 or 0) - (IsDisabledControlPressed(0, 34) and 1 or 0)
        if shimmyOn and dir ~= 0 then
            if not target and now >= nextProbe then
                local nl, fwhy = Ledge.Follow(L, dir, c.shimmyProbe or 0.25, ray)
                if nl then
                    target, nextL, stopWhy = nl.anchor, nl, nil
                    shimmyFrom = shimmyFrom or GetEntityCoords(ped)
                else
                    nextProbe = now + 150   -- blocked: do not cast the rays every frame
                    if stopWhy ~= fwhy then
                        stopWhy = fwhy
                        PK.Trace('shimmy', 'STOP', tostring(fwhy))
                    end
                    -- stopped at a corner or the end with the key still held: hang, do not shuffle in place
                    if moving then moving = false play(ped, hang, 1, 4.0) end
                end
            end
            if target then
                if not moving then
                    shimmyClip = pick(c.shimmyClips)
                    if not shimmyClip or not play(ped, shimmyClip, 1, 4.0) then
                        target, nextL, shimmyOn = nil, nil, false
                        PK.Trace('shimmy', 'DECLINED', 'no shimmy clip would play, shimmy off for this hang')
                    else
                        moving = true
                    end
                end
            end
            if moving and target then
                -- the held body is slid along the edge (frozen, so nothing else moves it)
                local speed = (c.shimmySpeed or 0.85) * (PK.Has('pk_cat_balance') and 2.0 or 1.0) / PK.Slow()
                local p = GetEntityCoords(ped)
                local d = target - p
                local len = #d
                local stepLen = speed * dt
                if len <= stepLen then
                    SetEntityCoordsNoOffset(ped, target.x, target.y, target.z, true, true, false)
                    shimmied = shimmied + Ledge.Dot2(target - p, target - p) ^ 0.5
                    L, target, nextL = nextL, nil, nil
                else
                    local q = p + d * (stepLen / len)
                    SetEntityCoordsNoOffset(ped, q.x, q.y, q.z, true, true, false)
                    shimmied = shimmied + stepLen
                end
                local dh = ((L.heading - GetEntityHeading(ped) + 540.0) % 360.0) - 180.0
                SetEntityHeading(ped, GetEntityHeading(ped) + dh * math.min(1.0, dt * 8.0))
                if shimmied >= (c.shimmyXpEvery or 1.0) and PK.Ready('shimmy') then
                    PK.Report('shimmy', shimmyFrom)
                    shimmied, shimmyFrom = 0.0, GetEntityCoords(ped)
                end
            end
        elseif moving then
            -- key released: finish the short step already started, then back to the hang clip
            if target then
                local p = GetEntityCoords(ped)
                local d = target - p
                if #d > 0.02 then
                    local stepLen = math.min(#d, (c.shimmySpeed or 0.85) * dt)
                    local q = p + d * (stepLen / #d)
                    SetEntityCoordsNoOffset(ped, q.x, q.y, q.z, true, true, false)
                else
                    L, target, nextL = nextL, nil, nil
                end
            else
                moving = false
                play(ped, hang, 1, 4.0)
            end
        end
        Wait(0)
    end
end

-- Catch a ledge from the air: glide to the hang spot, freeze there, then the hang loop.
function PK3.LedgeGrab(L)
    local ped = PlayerPedId()
    if not PK.CanAfford('ledge') then return end
    if not pick(C().hangClips) then
        PK.Trace('ledge', 'DECLINED', 'no hang clip loads')
        return
    end
    PK.Begin('ledge')
    local from = GetEntityCoords(ped)
    local hang = pick(C().hangClips)
    -- the hang clip starts during the catch so the arms are up when the hands meet the edge
    if hang then play(ped, hang, 1, 6.0) end
    local caught = glide(ped, L.anchor, C().glideMs or 220, L.heading)
    if not PK.Live() then return end
    if not caught then
        letGo(ped, L)
        PK.Trace('ledge', 'DECLINED', ('missed the catch by %.2f m'):format(#(L.anchor - GetEntityCoords(ped))))
        return PK.End('ledge', false, from, true)
    end
    SetEntityVelocity(ped, 0.0, 0.0, 0.0)
    freeze(ped, true)
    SetEntityHeading(ped, L.heading)
    PK.Trace('ledge', 'CATCH (physics)', ('glided to the hang spot, %.2f m off'):format(#(L.anchor - GetEntityCoords(ped))))
    return PK3.HangLoop(L, from)
end

-- Wall grab: Space at a wall too tall to climb. The body runs up the face (run-up clip, velocity towards the
-- hang spot), catches the top, then hangs - or pulls straight up while Space is still held (or when ledge
-- hangs are switched off and there is room on top).
function PK3.WallGrab(L)
    local ped = PlayerPedId()
    local c = C()
    if not PK.CanAfford('wallgrab') then return end
    local runUp = pick(c.runUpClips)
    local canHang = PK.Allowed('ledge') and pick(c.hangClips) ~= nil
    local canClimb = L.stand ~= nil and pick(c.climbClips) ~= nil
    if not runUp or not (canHang or canClimb) then
        PK.Trace('wallgrab', 'DECLINED', not runUp and 'no run-up clip loads' or 'nothing to do at the top (ledge off and no room to climb)')
        return
    end
    PK.Begin('wallgrab')
    local from = GetEntityCoords(ped)
    if not play(ped, runUp, 1, 8.0) then
        PK.Trace('wallgrab', 'DECLINED', 'run-up clip did not start')
        return PK.End('wallgrab', false, from, true)
    end
    if not poseOk(ped, runUp) then return PK.End('wallgrab', false, from, true) end
    if not PK.Spend('wallgrab') then
        StopAnimTask(ped, runUp.dict, runUp.clip, 4.0)
        return PK.End('wallgrab', false, from, true)
    end
    PK.committed = true
    local ms = math.floor((c.grabMs or 520) * PK.Slow())
    PK.expectMs = (GetGameTimer() - PK.startedAt) + ms + 1500
    local caught = glide(ped, L.anchor, ms, L.heading)
    if not PK.Live() then return end
    if not caught then
        letGo(ped, L)
        PK.Trace('wallgrab', 'DECLINED', ('the run up ended %.2f m short of the top'):format(#(L.anchor - GetEntityCoords(ped))))
        return PK.End('wallgrab', false, from, true)
    end
    SetEntityVelocity(ped, 0.0, 0.0, 0.0)
    freeze(ped, true)
    SetEntityHeading(ped, L.heading)
    PK.Report('wallgrab', from)
    PK.Trace('wallgrab', 'CATCH (physics)', ('ran %.2f m up the wall'):format(GetEntityCoords(ped).z - from.z))
    local hold = IsControlPressed(0, 22) or IsDisabledControlPressed(0, 22)
    if canClimb and (hold or not canHang) then
        PK.Begin('ledge')
        local ok, why = climbUp(ped, L, from)
        if not PK.Live() then return end
        if ok then return PK.End('ledge', true, from) end
        if not canHang or why == 'clip did not lift the body' or why == 'T-pose' then
            letGo(ped, L)
            return PK.End('ledge', false, from, true)
        end
        freeze(ped, true)
    end
    PK.Begin('ledge')
    return PK3.HangLoop(L, from, true)
end

-- Wall run: a short run along a wall beside the body, from a sprint jump. Physics only: velocity along the
-- wall with a lift that fades into a fall. Ends on its own after wallRunSeconds (Wall runner: +40%), when the
-- wall ends, something blocks the way or the feet find ground; Space or the move key jumps off the wall.
-- Double wall: one more run before touching the ground.
function PK3.WallRun(w)
    local ped = PlayerPedId()
    local c = C()
    if not PK.CanAfford('wallrun') then return end
    local clip = pick(c.wallRunClips)
    if not clip then PK.Trace('wallrun', 'DECLINED', 'no wall run clip loads') return end
    PK.Begin('wallrun')
    local from = GetEntityCoords(ped)
    if not play(ped, clip, 1, 8.0) then
        PK.Trace('wallrun', 'DECLINED', 'wall run clip did not start')
        return PK.End('wallrun', false, from, true)
    end
    if not poseOk(ped, clip) then return PK.End('wallrun', false, from, true) end
    if not PK.Spend('wallrun') then
        StopAnimTask(ped, clip.dict, clip.clip, 3.0)
        return PK.End('wallrun', false, from, true)
    end
    PK.committed = true
    PK.airRuns = (PK.airRuns or 0) + 1
    local dur = (T.wallRunSeconds or 0.9) * 1000 * (PK.Has('pk_wall_runner') and 1.4 or 1.0)
    local speed = (T.wallRunSpeed or 7.5) / PK.Slow()
    PK.expectMs = (GetGameTimer() - PK.startedAt) + math.floor(dur) + 1500
    local n, t = w.normal, w.tangent
    local wantH = GetHeadingFromVector_2d(t.x, t.y)
    local hp, keyAt0, t0 = GetEntityHealth(ped), PK.keyAt or 0, GetGameTimer()
    local reach = (c.wallRunReach or 1.1) + 0.3
    local why, jump = 'time', false
    while PK.Live() do
        local el = GetGameTimer() - t0
        if el >= dur then break end
        if interrupted(ped, hp) then why = 'interrupted' break end
        DisableControlAction(0, 22, true)
        if el > 120 and (IsDisabledControlJustPressed(0, 22) or (PK.keyAt or 0) > keyAt0) then jump = true break end
        local p = GetEntityCoords(ped)
        -- the wall is still beside us (gentle curves are followed)
        local a = vector3(p.x, p.y, p.z + 0.2)
        local hit, hn = ray(a, a - n * reach)
        if not hit or not hn then why = 'wall ended' break end
        local nn = Ledge.Flat(hn)
        if Ledge.Dot2(nn, n) < 0.85 then why = 'wall turned' break end
        n = nn
        local tt = Ledge.Flat(t - n * Ledge.Dot2(t, n))
        t = tt
        -- something in the way, or the feet found ground
        local chest = vector3(p.x, p.y, p.z + 0.3)
        if ray(chest, chest + t * 0.8) then why = 'blocked' break end
        if el > 150 and GetEntityHeightAboveGround(ped) < 1.1 then why = 'landed' break end
        local k = el / dur
        local vz = (c.wallRunLift or 2.6) + ((c.wallRunEndVz or -1.6) - (c.wallRunLift or 2.6)) * k
        local stick = c.wallRunStick or 0.6
        SetEntityVelocity(ped, t.x * speed - n.x * stick, t.y * speed - n.y * stick, vz)
        local dh = ((wantH - GetEntityHeading(ped) + 540.0) % 360.0) - 180.0
        SetEntityHeading(ped, GetEntityHeading(ped) + dh * 0.25)
        if not IsEntityPlayingAnim(ped, clip.dict, clip.clip, 3) then
            TaskPlayAnim(ped, clip.dict, clip.clip, 8.0, -4.0, -1, clip.flag or 1, 0.0, false, false, false)
        end
        Wait(0)
    end
    if not PK.Live() then return end
    local ran = GetGameTimer() - t0
    StopAnimTask(ped, clip.dict, clip.clip, 3.0)
    PK3.clip = nil
    if jump then
        local spring = PK.Has('pk_spring_heels') and (T.springHeelsMult or 1.25) or 1.0
        local push = (T.wallJumpPush or 6.5) * 0.8 * spring
        local lift = (T.wallJumpLift or 6.0) * 0.8 * spring / PK.Slow()
        SetEntityVelocity(ped, n.x * push + t.x * speed * 0.5, n.y * push + t.y * speed * 0.5, lift)
        why = 'jumped off'
    end
    local moved = #(vector3(GetEntityCoords(ped).x - from.x, GetEntityCoords(ped).y - from.y, 0.0))
    local ok = why ~= 'interrupted' and ran >= (c.wallRunMinMs or 350) and moved >= 1.2
    PK.Trace('wallrun', 'PHYSICS', ('ran %d ms, %.2f m along the wall, ended: %s%s'):format(ran, moved, why, ok and '' or ' (no XP)'))
    PK.End('wallrun', ok, from, why == 'interrupted')
end

-- A wall run may start now: switched on, off cooldown (Double wall: the second run of a jump skips it),
-- and runs left before touching the ground (1, or 2 with Double wall)
local function canWallRun()
    if not PK.Allowed('wallrun') then return false end
    local runs, max = PK.airRuns or 0, PK.Has('pk_double_wall') and 2 or 1
    if runs >= max then return false end
    return PK.Ready('wallrun') or (runs == 1 and PK.Has('pk_double_wall'))
end

-- Run direction: where the body is going if it is moving, else where it faces
local function runDir(ped)
    local v = GetEntityVelocity(ped)
    if v.x * v.x + v.y * v.y > 4.0 then return vector3(v.x, v.y, 0.0) end
    return GetEntityForwardVector(ped)
end

function Ledge.RunCandidate(ped)
    return Ledge.SideWall(GetEntityCoords(ped), runDir(ped), ray)
end

-- Wall grab candidate at the start of a jump: a tall wall ahead within reach
function Ledge.WallCandidate(ped)
    local o = GetEntityCoords(ped)
    local feet = Detect.Feet(ped)
    local lim = PK.Limits()
    local hangMax = (T.hangMax or 4.2) + (PK.Has('pk_high_reach') and 0.6 or 0.0)
    local band = Ledge.WallBand(o.z - feet, math.max(lim.climbHigh or 3.2, lim.climb or 2.4), hangMax)
    return Ledge.Find(o, GetEntityForwardVector(ped), band, ray)
end

-- Is there a ledge at hand height ahead, right now? (from the air)
function Ledge.AirCandidate(ped)
    local o = GetEntityCoords(ped)
    return Ledge.Find(o, GetEntityForwardVector(ped), Ledge.AirBand(), ray)
end

local function airborne(ped)
    return IsPedFalling(ped) or IsPedJumping(ped) or IsEntityInAir(ped)
end

-- Air input: Space (grabOnSpace), the move key (grabOnMoveKey) or nothing (autoGrab) near a ledge at hand height
-- Never in the first airMinMs of a jump: Space at a climbable wall is GTA's own jump and climb, and the
-- frame that press lands in must not also start a catch.
CreateThread(function()
    local lastKey, airSince, grabTried = 0, nil, false
    while true do
        local sleep = 120
        local ped = PlayerPedId()
        local now = GetGameTimer()
        local inAir = IsPedOnFoot(ped) and airborne(ped)
        if not inAir then
            airSince, grabTried = nil, false
            if IsPedOnFoot(ped) and not PK.busy then PK.airRuns = 0 end   -- feet on the ground: wall runs reset
        elseif not airSince then airSince = now end
        -- Space just pressed on the ground: watch every frame for the jump it starts (wall grab)
        if now - (PK.spaceAt or 0) < 500 then sleep = 0 end
        -- Jump start, once per jump. Wall grab: the jump Space started, at a wall too tall to climb, arriving
        -- at speed. Wall run on jump (wallRunOnJump): a sprint jump beside a wall.
        if inAir and not grabTried and not PK.busy and Parkour.Settings.enabled and IsPedJumping(ped)
           and now - airSince < 300 and not IsPedClimbing(ped) and not IsPedVaulting(ped) then
            local spaced = now - (PK.spaceAt or 0) <= (C().grabWindowMs or 350) + (now - airSince)
            if spaced then
                grabTried = true
                local started = false
                if PK.Allowed('wallgrab') and PK.Ready('wallgrab') and GetEntitySpeed(ped) >= (C().grabMinSpeed or 2.5) then
                    local L = Ledge.WallCandidate(ped)
                    if L then started = PK.Start('wallgrab', PK3.WallGrab, L) end
                end
                if not started and C().wallRunOnJump and GetEntitySpeed(ped) >= 5.0 and canWallRun() then
                    local w = Ledge.RunCandidate(ped)
                    if w then PK.Start('wallrun', PK3.WallRun, w) end
                end
            end
        end
        if Parkour.Settings.enabled and not PK.busy and inAir and GetGameTimer() - airSince >= (C().airMinMs or 150)
           and not IsPedClimbing(ped) and not IsPedVaulting(ped) and not IsPedRagdoll(ped) then
            sleep = 0
            local c = C()
            local want, key = false, false
            if c.grabOnSpace ~= false and (IsControlJustPressed(0, 22) or IsDisabledControlJustPressed(0, 22)) then want = true end
            if (PK.keyAt or 0) > lastKey and GetGameTimer() - (PK.keyAt or 0) < 200 then
                key = true
                if c.grabOnMoveKey ~= false then want = true end
            end
            if c.autoGrab and GetEntityVelocity(ped).z < -1.0 then want = true end
            local started = false
            -- a ledge at hand height first, then a wall beside the body (move key only)
            if want and PK.Allowed('ledge') and PK.Ready('ledge') then
                local L = Ledge.AirCandidate(ped)
                if L then started = PK.Start('ledge', PK3.LedgeGrab, L) end
            end
            if not started and key and canWallRun() then
                local w = Ledge.RunCandidate(ped)
                if w then PK.Start('wallrun', PK3.WallRun, w) end
            end
        end
        lastKey = math.max(lastKey, PK.keyAt or 0)
        Wait(sleep)
    end
end)
