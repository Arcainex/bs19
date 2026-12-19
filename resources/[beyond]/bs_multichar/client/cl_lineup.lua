-- bs_multichar - the survivor lineup: one preview ped per survivor, walk to swap and saved poses.
-- The state machine is cl_lineup_core.lua; this file gives it the real natives and owns the peds.

-- building: the generation of a build in progress (false when none); buildSig: the survivor list it is for. A pick
-- that arrives while a build for the same list is running waits for it (Lineup.WaitReady) instead of rebuilding.
Lineup = { core = nil, gen = 0, ready = false, sig = nil, building = false, buildSig = nil, snapGen = {} }

local function walkCfg()
    local w = Multichar.Walk or {}
    local sel = Multichar.Selection or {}
    -- Players who turned motion off on the screen get the survivor placed, not walked.
    local motionOff = sel.reducedMotion or GetResourceKvpInt('selectorMotionOff') == 1
    local I = w.interactions or {}
    return {
        enabled = w.enabled ~= false and not motionOff,
        speed = math.max(0.5, math.min(2.0, tonumber(w.speed) or 1.0)),
        arriveRadius = tonumber(w.arriveRadius) or 0.25,
        maxMs = math.max(1500, math.min(15000, tonumber(w.maxMs) or 7000)),
        stuckMs = math.max(800, tonumber(w.stuckMs) or 2200),
        turnMs = math.max(200, tonumber(w.turnMs) or 1100),
        navmesh = w.navmesh ~= false,
        passOffset = math.max(0.0, math.min(1.5, tonumber(w.passOffset) or 0.45)),
        passMinDist = tonumber(w.passMinDist) or 1.2,
        staggerMs = math.max(0, math.min(1500, tonumber(w.staggerMs) or 300)),
        viaRadius = tonumber(w.viaRadius) or 0.25,
        -- Fluidity (19 Dec): curve samples, the last-metre leg, arrival on a stop, turn rate, failed-walk fade.
        curvePoints = math.max(2, math.min(7, math.floor(tonumber(w.curvePoints) or 4))),
        approachRadius = math.max(0.0, math.min(2.5, tonumber(w.approachRadius) or 0.9)),
        slideDist = math.max(0.0, math.min(1.0, tonumber(w.slideDist) or 0.4)),
        stopSpeed = math.max(0.05, math.min(1.0, tonumber(w.stopSpeed) or 0.3)),
        settleMs = math.max(100, math.min(2000, tonumber(w.settleMs) or 600)),
        turnRate = math.max(30.0, math.min(720.0, tonumber(w.turnRate) or 150.0)),
        releaseBlend = math.max(1.0, math.min(16.0, tonumber(w.releaseBlend) or 4.0)),
        fadeMs = math.max(0, math.min(1000, tonumber(w.fadeMs) or 220)),
        interactions = {
            enabled = I.enabled ~= false and not motionOff,
            chance = math.max(0.0, math.min(1.0, tonumber(I.chance) or 0.7)),
            maxMs = math.max(600, math.min(1500, tonumber(I.maxMs) or 1500)),
            waitMs = math.max(200, math.min(1500, tonumber(I.waitMs) or 1000)),
            faceMs = math.max(0, math.min(800, tonumber(I.faceMs) or 350)),
            meetDist = tonumber(I.meetDist) or 1.1,
            list = I.list or {},
        },
    }
end

-- Interaction clips ------------------------------------------------------------------------------------------

local function sexOf(actor)
    local c = actor and actor.data and actor.data.char
    return (c and c.gender == 'female') and 'f' or 'm'
end

-- Solo: { dict, clip } for this survivor (female variant when there is one). nil for a glance (no clip).
local function soloClip(inter, actor)
    local c = inter.clips
    if not c then return nil end
    return c[sexOf(actor)] or c.m
end

-- Paired: dict and the clip for each side. Variant 'm_m', 'f_f' or 'f_m' (the female takes the first role),
-- else 'any' (picked survivor first).
local function pairClips(inter, A, B)
    local v = inter.pair or {}
    local sa, sb = sexOf(A), sexOf(B)
    local key = sa == sb and (sa .. '_' .. sb) or 'f_m'
    local e = v[key]
    if e then
        if key == 'f_m' and sa == 'm' then return e.dict, e.b, e.a end
        return e.dict, e.a, e.b
    end
    e = v.any
    if e then return e.dict, e.a, e.b end
    return nil
end

local function interDicts()
    local out, seen = {}, {}
    local function add(d) if d and not seen[d] then seen[d] = true; out[#out + 1] = d end end
    for _, it in ipairs(((Multichar.Walk or {}).interactions or {}).list or {}) do
        for _, c in pairs(it.clips or {}) do add(c[1]) end
        for _, e in pairs(it.pair or {}) do add(e.dict) end
    end
    return out
end

-- Warm-up before the lineup counts as ready (first-switch fix, 19 Dec). On a cold login nothing the first swap
-- uses was in memory: interaction dicts were only requested (the first pair always refused), pose dicts loaded on
-- demand, the walk anims of a body that had not walked yet, and the navmesh and collision round the back marks of
-- an outdoor scene that had only just streamed. Everything is requested here and waited for, up to
-- Multichar.Walk.preload.ms in total, so the first swap runs on exactly the same footing as the tenth.
local function preloadList(actors)
    local P = (Multichar.Walk or {}).preload or {}
    local out, seen = {}, {}
    local function add(d) if type(d) == 'string' and d ~= '' and not seen[d] then seen[d] = true; out[#out + 1] = d end end
    for _, d in ipairs(type(P.dicts) == 'table' and P.dicts or {}) do add(d) end
    if (((Multichar.Walk or {}).interactions or {}).enabled) ~= false then
        for _, d in ipairs(interDicts()) do add(d) end
    end
    if MulticharPoses.Enabled() then
        for _, a in pairs(actors) do
            local c = a.data and a.data.char
            local pose = MulticharPoses.Resolve(c and c.pose)
            if pose then add(pose.dict) end
        end
        local def = MulticharPoses.Resolve(nil)
        if def then add(def.dict) end
    end
    return out
end

local navRequested = false
local function warmUp(core, live)
    local P = (Multichar.Walk or {}).preload or {}
    if P.enabled == false then return end
    local untilAt = GetGameTimer() + math.max(0, math.min(6000, tonumber(P.ms) or 2500))
    local dicts = preloadList(core.actors)
    for _, d in ipairs(dicts) do RequestAnimDict(d) end
    local m0 = core.marks[0]
    -- The navmesh is only waited for outdoors (the shell under the map has none worth waiting on) and for at most
    -- preload.navMs: it is used by the paired stop and the stuck fallback, not by the plain curved walk.
    local wantNav = P.navmesh ~= false and walkCfg().navmesh and m0 ~= nil and Scene.outdoor == true
    local navUntil = GetGameTimer() + math.max(0, math.min(4000, tonumber(P.navMs) or 1500))
    if wantNav then
        AddNavmeshRequiredRegion(m0.x, m0.y, 30.0)
        navRequested = true
    end
    for _, m in pairs(core.marks) do RequestCollisionAtCoord(m.x, m.y, m.z) end
    local function navReady()
        if not wantNav or not m0 or GetGameTimer() >= navUntil then return true end
        return IsNavmeshLoadedInArea(m0.x - 4.0, m0.y - 4.0, m0.z - 3.0, m0.x + 4.0, m0.y + 4.0, m0.z + 3.0)
    end
    local function done()
        for _, d in ipairs(dicts) do if not HasAnimDictLoaded(d) then return false end end
        return navReady()
    end
    while live() and not done() and GetGameTimer() < untilAt do Wait(0) end
    if live() and not done() then
        local missing = {}
        for _, d in ipairs(dicts) do if not HasAnimDictLoaded(d) then missing[#missing + 1] = d end end
        print(('^3[BeyondSurvival]^7 (multichar) survivor screen warm-up timed out (missing: %s)')
            :format(#missing > 0 and table.concat(missing, ', ') or 'none'))
    end
end

local function stopInteraction(actor)
    if actor.inter and DoesEntityExist(actor.ped) then
        StopAnimTask(actor.ped, actor.inter.dict, actor.inter.clip, 4.0)
    end
    actor.inter = nil
end

local function signature(characters)
    local ids = {}
    for i, c in ipairs(characters or {}) do ids[i] = tostring(c.id) end
    return table.concat(ids, ',')
end

local function computeMarks()
    local at = Multichar.Scene.ped
    local rad = math.rad(Scene.cameraHeading or 0)
    local h = at.h or 180.0
    local marks = { [0] = { x = at.x, y = at.y, z = at.z, h = h } }
    for n, off in ipairs((Multichar.Walk or {}).marks or {}) do
        local ox, oy = tonumber(off.x) or 0.0, tonumber(off.y) or 0.0
        marks[n] = { x = at.x + ox * math.cos(rad) - oy * math.sin(rad),
                     y = at.y + ox * math.sin(rad) + oy * math.cos(rad), z = at.z, h = h }
    end
    return marks
end

-- Poses

local function loadDict(dict, ms)
    if HasAnimDictLoaded(dict) then return true end
    RequestAnimDict(dict)
    local untilAt = GetGameTimer() + (ms or 1500)
    while not HasAnimDictLoaded(dict) and GetGameTimer() < untilAt do Wait(10) end
    return HasAnimDictLoaded(dict)
end

-- walking = true when the survivor is about to walk: the pose blends out under the first steps (`releaseBlend`)
-- and nothing is cut. ClearPedSecondaryTask right after StopAnimTask killed the blend of an upper-body pose, so
-- crossed arms snapped straight down on the first step; it now only runs when the survivor leaves the lineup.
local function stopPose(actor, walking)
    local ped = actor.ped
    if actor.anim and DoesEntityExist(ped) then
        StopAnimTask(ped, actor.anim.dict, actor.anim.clip, walking and walkCfg().releaseBlend or 3.0)
    end
    actor.anim = nil
    if not walking and DoesEntityExist(ped) then ClearPedSecondaryTask(ped) end
end

local function holster(actor, pose)
    local ped, char = actor.ped, actor.data and actor.data.char or {}
    local P = Multichar.Poses or {}
    if P.holsterWeapon ~= false and pose.id ~= MulticharPoses.DefaultId() then
        SetCurrentPedWeapon(ped, `WEAPON_UNARMED`, true)
    elseif char.lastWeapon and Multichar.Settings.showLastWeapon and HasPedGotWeapon(ped, char.lastWeapon, false) then
        SetCurrentPedWeapon(ped, char.lastWeapon, true)
    end
end

-- Plays the survivor's pose (the one being tried, else the saved one). A clip the game cannot play falls back to
-- the default pose, and a default that cannot play leaves the plain standing idle: never a T-pose.
function Lineup.PlayPose(actor, restart)
    if not actor or not DoesEntityExist(actor.ped) or not MulticharPoses.Enabled() then return end
    local data = actor.data or {}
    local pose = MulticharPoses.Resolve(data.tryPose or (data.char and data.char.pose))
    if not pose then return end
    actor.poseToken = (actor.poseToken or 0) + 1
    local token, ped = actor.poseToken, actor.ped
    CreateThread(function()
        local chosen = pose
        if not loadDict(chosen.dict) or GetAnimDuration(chosen.dict, chosen.clip) <= 0.0 then
            print(('^3[BeyondSurvival]^7 (multichar) pose "%s" would not play (%s/%s)'):format(chosen.id, chosen.dict, chosen.clip))
            chosen = MulticharPoses.Resolve(nil)
            if not chosen or chosen.id == pose.id or not loadDict(chosen.dict)
               or GetAnimDuration(chosen.dict, chosen.clip) <= 0.0 then return end
        end
        if actor.poseToken ~= token or actor.state ~= 'posed' or not DoesEntityExist(ped) then return end
        holster(actor, chosen)
        -- The previous pose blends out under the new one (an arms pose must not stay on top of a new stance).
        if actor.anim then StopAnimTask(ped, actor.anim.dict, actor.anim.clip, restart and 8.0 or 3.0) end
        -- Upper-body poses go on top of the standing idle (49 = loop + upper body + secondary); stances are full body.
        TaskPlayAnim(ped, chosen.dict, chosen.clip, restart and 8.0 or 3.0, -3.0, -1, chosen.upper and 49 or 1, 0.0, false, false, false)
        actor.anim = { dict = chosen.dict, clip = chosen.clip }
    end)
end

-- The api the state machine drives.
local api = {
    now = GetGameTimer,
    exists = function(ped) return ped ~= nil and DoesEntityExist(ped) end,
    pos = function(ped) local c = GetEntityCoords(ped); return c.x, c.y, c.z end,
    heading = function(ped) return GetEntityHeading(ped) end,
    -- One task per leg, given once (never re-issued per frame). heading nil = no final heading (40000 is the
    -- game's "don't care" value).
    go = function(ped, m, method, via, heading)
        local cfg = walkCfg()
        local h = heading or 40000.0
        if method == 'route' then
            -- A smooth curve through the side point (LineupCore.curve), so the two survivors pass side by side and
            -- the gait never breaks at a corner. The last metre is handed to the 'final' leg by the state machine.
            if not via then return false end
            local p = GetEntityCoords(ped)
            TaskFlushRoute()
            for _, pt in ipairs(LineupCore.curve(p.x, p.y, via, m, cfg.curvePoints)) do
                TaskExtendRoute(pt.x, pt.y, m.z)
            end
            TaskFollowPointRoute(ped, cfg.speed, 0)
        elseif method == 'nav' then
            TaskFollowNavMeshToCoord(ped, m.x, m.y, m.z, cfg.speed, cfg.maxMs, cfg.arriveRadius * 0.5, 0, h)
        else
            -- 'straight' and 'final': slows down, stops on the point, turns to the heading as it stops and slides the
            -- last few centimetres (`slideDist`) instead of shuffling onto the mark.
            TaskGoStraightToCoord(ped, m.x, m.y, m.z, cfg.speed, cfg.maxMs, h, heading and cfg.slideDist or 0.0)
        end
        return true
    end,
    speed = function(ped) return GetEntitySpeed(ped) end,
    face = function(ped, heading) TaskAchieveHeading(ped, heading, walkCfg().turnMs) end,
    -- Finishes a turn the task left short at `turnRate` degrees a second (frame-time based), not a fixed step a
    -- frame (4 degrees a frame was 240 degrees a second at 60 fps: a visible spin).
    turnStep = function(ped, want)
        local h = GetEntityHeading(ped)
        local d = ((want - h + 540.0) % 360.0) - 180.0
        local step = walkCfg().turnRate * GetFrameTime()
        SetEntityHeading(ped, h + math.max(-step, math.min(step, d)))
    end,
    -- fade = a walk that failed while the screen shows it: the survivor fades out, is placed, and fades back in
    -- (Multichar.Walk.fadeMs). Instant otherwise (leaving, MOTION OFF, walk switched off).
    snap = function(ped, m, heading, fade, why)
        local function place()
            ClearPedTasksImmediately(ped)
            SetEntityCoordsNoOffset(ped, m.x, m.y, m.z, false, false, false)
            SetEntityHeading(ped, heading)
        end
        local ms = walkCfg().fadeMs
        if not fade then return place() end
        print(('^3[BeyondSurvival]^7 (multichar) survivor placed on the mark instead of walking (%s)'):format(tostring(why)))
        if ms <= 0 then return place() end
        Lineup.snapGen[ped] = (Lineup.snapGen[ped] or 0) + 1
        local token = Lineup.snapGen[ped]
        CreateThread(function()
            local half = ms * 0.5
            local start = GetGameTimer()
            while DoesEntityExist(ped) and Lineup.snapGen[ped] == token do
                local t = (GetGameTimer() - start) / half
                if t >= 1.0 then break end
                SetEntityAlpha(ped, math.floor(255 * (1.0 - t)), false)
                Wait(0)
            end
            if not DoesEntityExist(ped) then return end
            -- Picked again during the fade: that walk owns the survivor now, just show it.
            if Lineup.snapGen[ped] ~= token then ResetEntityAlpha(ped); return end
            place()
            -- The pose the state machine started before the fade was cut by the placement: play it again.
            for _, a in pairs(Lineup.core and Lineup.core.actors or {}) do
                if a.ped == ped and a.state == 'posed' then Lineup.PlayPose(a, true) end
            end
            FreezeEntityPosition(ped, true)
            start = GetGameTimer()
            while DoesEntityExist(ped) and Lineup.snapGen[ped] == token do
                local t = (GetGameTimer() - start) / half
                if t >= 1.0 then break end
                SetEntityAlpha(ped, math.floor(255 * t), false)
                Wait(0)
            end
            if DoesEntityExist(ped) then ResetEntityAlpha(ped) end
        end)
    end,
    pose = function(actor) Lineup.PlayPose(actor) end,
    release = function(ped)
        for _, a in pairs(Lineup.core and Lineup.core.actors or {}) do
            if a.ped == ped then a.poseToken = (a.poseToken or 0) + 1; stopPose(a, true); stopInteraction(a) end
        end
        -- A placement fade still running on this survivor is cancelled: the new walk shows it at once.
        if Lineup.snapGen[ped] then
            Lineup.snapGen[ped] = Lineup.snapGen[ped] + 1
            ResetEntityAlpha(ped)
        end
        -- Off before the walk task starts, not on the next frame of the walk thread: the survivors never touch
        -- and never sidestep each other (the side points keep them apart). Collision with the world stays on.
        Lineup.NoCollide()
        SetPedSteersAroundPeds(ped, false)
        FreezeEntityPosition(ped, false)
    end,
    settle = function(ped) FreezeEntityPosition(ped, true) end,
    rand = math.random,
    -- Solo interaction while walking: an upper-body gesture (48 = upper body + keep walking) and a glance at the
    -- other survivor, who glances back. Skipped when its dict is not streamed yet (never waits).
    gesture = function(actor, inter, other)
        local ms = tonumber(inter.lookMs) or 1800
        if DoesEntityExist(other.ped) then TaskLookAtEntity(actor.ped, other.ped, ms, 2048, 3) end
        if DoesEntityExist(other.ped) then TaskLookAtEntity(other.ped, actor.ped, ms, 2048, 3) end
        local c = soloClip(inter, actor)
        if not c or not HasAnimDictLoaded(c[1]) or GetAnimDuration(c[1], c[2]) <= 0.0 then return end
        TaskPlayAnim(actor.ped, c[1], c[2], 4.0, -4.0, -1, 48, 0.0, false, false, false)
        actor.inter = { dict = c[1], clip = c[2] }
    end,
    -- Paired interaction: both face each other exactly (the turn already got them close) and play the matched
    -- clips together for `ms`. False when the clips are not streamed or not playable (the walk just goes on).
    pair = function(A, B, inter, ms)
        local dict, clipA, clipB = pairClips(inter, A, B)
        if type(dict) ~= 'string' or type(clipA) ~= 'string' or type(clipB) ~= 'string' then return false end
        if not HasAnimDictLoaded(dict) then RequestAnimDict(dict) return false end
        if GetAnimDuration(dict, clipA) <= 0.0 or GetAnimDuration(dict, clipB) <= 0.0 then return false end
        local pa, pb = GetEntityCoords(A.ped), GetEntityCoords(B.ped)
        SetEntityHeading(A.ped, LineupCore.headingTo(pa.x, pa.y, pb.x, pb.y))
        SetEntityHeading(B.ped, LineupCore.headingTo(pb.x, pb.y, pa.x, pa.y))
        TaskPlayAnim(A.ped, dict, clipA, 6.0, -4.0, ms, 0, 0.0, false, false, false)
        TaskPlayAnim(B.ped, dict, clipB, 6.0, -4.0, ms, 0, 0.0, false, false, false)
        A.inter = { dict = dict, clip = clipA }
        B.inter = { dict = dict, clip = clipB }
        return true
    end,
    quiet = function(ped)
        for _, a in pairs(Lineup.core and Lineup.core.actors or {}) do
            if a.ped == ped then stopInteraction(a) end
        end
    end,
}

-- No collision between any two lineup peds, both ways, and none with the hidden player ped.
function Lineup.NoCollide()
    local core = Lineup.core
    if not core then return end
    local player = PlayerPedId()
    for _, a in pairs(core.actors) do
        if DoesEntityExist(a.ped) then
            SetEntityNoCollisionEntity(a.ped, player, true)
            for _, b in pairs(core.actors) do
                if b ~= a and DoesEntityExist(b.ped) then SetEntityNoCollisionEntity(a.ped, b.ped, true) end
            end
        end
    end
end

function Lineup.Owns(ped)
    if not Lineup.core then return false end
    for _, a in pairs(Lineup.core.actors) do if a.ped == ped then return true end end
    return false
end

function Lineup.Moving(ped)
    return Lineup.core ~= nil and Lineup.core:moving(ped)
end

-- Peds

local function prepareActor(ped, char)
    SetEntityCollision(ped, true, true)
    FreezeEntityPosition(ped, true)
    SetPedCanRagdoll(ped, false)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetEntityInvincible(ped, true)
    SetPedAoBlobRendering(ped, false)
    SetEntityLodDist(ped, 1000)
    if Multichar.Settings.showLastWeapon and char.lastWeapon then
        GiveWeaponToPed(ped, char.lastWeapon, 1, false, true)
        SetCurrentPedWeapon(ped, char.lastWeapon, true)
    end
end

local function place(ped, m)
    SetEntityCoordsNoOffset(ped, m.x, m.y, m.z, false, false, false)
    SetEntityHeading(ped, m.h or 180.0)
end

-- Removes every survivor ped except the preview ped (Scene.Destroy owns that one). A preview ped caught mid-walk
-- is placed on the front mark first, so the creator or a rebuild never starts from a survivor halfway across.
function Lineup.Clear()
    Lineup.gen = Lineup.gen + 1
    Lineup.ready, Lineup.sig = false, nil
    Lineup.building, Lineup.buildSig = false, nil
    if navRequested then RemoveNavmeshRequiredRegions(); navRequested = false end
    local core = Lineup.core
    Lineup.core = nil
    if not core then return end
    for _, a in pairs(core.actors) do
        if Lineup.snapGen[a.ped] then
            Lineup.snapGen[a.ped] = nil
            if DoesEntityExist(a.ped) then ResetEntityAlpha(a.ped) end
        end
    end
    for _, a in pairs(core.actors) do
        a.poseToken = (a.poseToken or 0) + 1
        if a.ped == Scene.ped then
            if DoesEntityExist(a.ped) and a.state ~= 'posed' then
                local m = core.marks[0]
                api.snap(a.ped, m, core:markHeading(0))
                FreezeEntityPosition(a.ped, true)
            end
            -- The creator gets the preview ped back in its plain stance, not in the last survivor's pose or a
            -- half-played interaction.
            stopInteraction(a)
            stopPose(a)
            if DoesEntityExist(a.ped) then SetPedSteersAroundPeds(a.ped, true) end
        elseif DoesEntityExist(a.ped) then
            DeleteEntity(a.ped)
        end
    end
end

-- Builds the lineup around the preview ped already standing on the front mark (Scene.SpawnPed + Scene.Dress).
-- current() turns false when the scene closes or a newer build starts; the build stops there.
function Lineup.Build(characters, selected, current)
    Lineup.Clear()
    local gen = Lineup.gen
    Lineup.building, Lineup.buildSig = gen, signature(characters)
    local function live() return current() and gen == Lineup.gen end
    local char = characters and characters[selected]
    if not char or not Scene.ped or not DoesEntityExist(Scene.ped) then Lineup.building = false; return end

    local marks = computeMarks()
    local core = LineupCore.new(api, walkCfg(), marks)
    core.frontHeading = function() return (marks[0].h or 180.0) + (Scene.rotation or 0.0) end
    Lineup.core = core

    local front = core:add(selected, Scene.ped, 0, { char = char })
    local at = GetEntityCoords(Scene.ped)
    if (at.x - marks[0].x) ^ 2 + (at.y - marks[0].y) ^ 2 > 0.25 then api.snap(Scene.ped, marks[0], core:markHeading(0)) end
    SetEntityCollision(Scene.ped, true, true)
    FreezeEntityPosition(Scene.ped, true)
    Lineup.PlayPose(front)

    local n = 0
    for i, c in ipairs(characters) do
        if i ~= selected and marks[n + 1] then
            local ped = Scene.MakePortraitPed(c, live)
            if not ped then if not live() then return end
            else
                if not live() then DeleteEntity(ped); return end
                n = n + 1
                prepareActor(ped, c)
                place(ped, marks[n])
                Lineup.PlayPose(core:add(i, ped, n, { char = c }))
            end
        end
    end
    if not live() then return end
    Lineup.NoCollide()
    -- Ready only once everything the first swap uses is in memory (see warmUp). Picks made meanwhile wait in
    -- Lineup.WaitReady and then walk, exactly like later ones.
    warmUp(core, live)
    if live() then
        Lineup.ready = true
        Lineup.sig = signature(characters)
        Lineup.building = false
    end
end

-- Called by Scene.BuildSet before its build thread starts: a pick in the frames before Lineup.Build runs already
-- knows a build for this list is coming.
function Lineup.Pending(characters)
    Lineup.building, Lineup.buildSig = Lineup.gen, signature(characters)
end

-- Waits (in the caller's thread) for a lineup build of this same survivor list to finish. `still()` false stops
-- the wait (a newer pick, the screen closed). True when the lineup is ready.
function Lineup.WaitReady(characters, still)
    if Lineup.ready or not Lineup.building or Lineup.buildSig ~= signature(characters) then return Lineup.ready end
    local P = (Multichar.Walk or {}).preload or {}
    local untilAt = GetGameTimer() + math.max(0, math.min(6000, tonumber(P.ms) or 2500)) + 3000
    while not Lineup.ready and Lineup.building and Lineup.buildSig == signature(characters)
          and still() and GetGameTimer() < untilAt do
        Wait(0)
    end
    return Lineup.ready
end

-- True when picking `index` can be a walk: the lineup is complete, built for this same list of survivors, the
-- picked survivor has a ped and the front ped is still the preview ped.
function Lineup.CanSwap(characters, index)
    local core = Lineup.core
    if not Lineup.ready or not core or not Scene.active then return false end
    if Lineup.sig ~= signature(characters) then return false end
    local a = core.actors[index]
    local f = core:front()
    return a ~= nil and DoesEntityExist(a.ped) and f ~= nil and f.ped == Scene.ped and DoesEntityExist(f.ped)
end

-- Walk to swap. Returns false when the caller has to rebuild (no ped for that survivor).
function Lineup.Select(characters, index)
    local core = Lineup.core
    if not core then return false end
    core.cfg = walkCfg()
    local a = core.actors[index]
    if not a then return false end
    a.data = a.data or {}
    a.data.char = characters[index] or a.data.char
    local moved = core:select(index)
    if moved == nil then return false end
    Scene.SetCurrent(a.ped, a.data.char)
    return true
end

-- Places everyone on their mark at once (MOTION OFF turned on mid-walk).
function Lineup.SettleAll()
    local core = Lineup.core
    if not core then return end
    for _, a in pairs(core.actors) do stopInteraction(a) end
    core.cfg = walkCfg()
    core:settleAll()
end

-- Try a pose on the survivor on the front mark (not saved). Mid-walk, it plays on arrival.
function Lineup.TryPose(index, poseId)
    local core = Lineup.core
    local a = core and core.actors[index]
    if not a or a.mark ~= 0 or not MulticharPoses.Valid(poseId) then return false end
    a.data = a.data or {}
    a.data.tryPose = poseId
    if a.state == 'posed' then Lineup.PlayPose(a, true) end
    return true
end

-- The saved pose changed (server confirmed): it becomes the survivor's pose and the trial ends.
function Lineup.SetSavedPose(index, poseId)
    local core = Lineup.core
    local a = core and core.actors[index]
    if not a then return end
    a.data = a.data or {}
    if a.data.char then a.data.char.pose = poseId end
    a.data.tryPose = nil
end

-- Walks run every frame. Collision between the lineup peds is re-applied every frame while anyone moves (every
-- pair, both ways, the standing ones included), so a walker never pushes or snags on another survivor.
CreateThread(function()
    while true do
        local core = Lineup.core
        if core and core:busy() then
            Lineup.NoCollide()
            core:tick()
            Wait(0)
        else
            Wait(100)
        end
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource == GetCurrentResourceName() then Lineup.Clear() end
end)
