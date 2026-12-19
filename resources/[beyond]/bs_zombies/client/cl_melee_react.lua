-- bs_zombies - melee hit reactions (phase 2a). Hangs on bs:z:meleeContact (cl_melee.lua).
-- Every hit flinches the walker by the side it was hit on; blunt hits stagger it, heavy blunt can knock it down.
-- The walker's owning client plays the reaction: the attacker plays it itself when it owns the walker (and
-- always on filler, which is local), otherwise the server forwards it to the owner. A remote clone is never
-- tasked here (tasking a clone can crash the game, and the owner's task sync would overwrite it anyway).
-- The attacker also gets a short local hit-stop. Stagger state: Zombies.IsStaggered(ped), the export
-- IsStaggered(ped) and the entity state bag bsZStagger (set by the server). Contract in MELEE_PHASE2 note.

local function M() return Zombies.Melee or {} end

local debugOn = false
local function dbg(fmt, ...)
    if debugOn then print(('[BS MELEE] ' .. fmt):format(...)) end
end

-- Weapon names by hash, for heavyBlunt (same source as cl_melee's class table)
local nameByHash = {}
for name in pairs(M().classes or {}) do nameByHash[GetHashKey(name)] = name end

local staggered = {}   -- [ped] = GetGameTimer() until which it counts as staggered on this client

local function entryOf(ped, id)
    local live = Zed and Zed.live
    if not live then return nil end
    if id and live[id] and live[id].ped == ped then return live[id] end
    for _, e in pairs(live) do
        if e.ped == ped then return e end
    end
    return nil
end

local function owned(ped)
    return DoesEntityExist(ped) and (not NetworkGetEntityIsNetworked(ped) or NetworkHasControlOfEntity(ped))
end

-- Which side of the walker faces the attacker, and the push direction (attacker -> walker, flat)
local function sideOf(ped, from)
    local at = GetEntityCoords(ped)
    local vx, vy = from.x - at.x, from.y - at.y
    local len = math.sqrt(vx * vx + vy * vy)
    if len < 0.01 then return 'front', 0.0, 0.0 end
    vx, vy = vx / len, vy / len
    local f = GetEntityForwardVector(ped)
    local dot = f.x * vx + f.y * vy
    local side
    if dot > 0.5 then side = 'front'
    elseif dot < -0.5 then side = 'back'
    else side = (f.y * vx - f.x * vy) > 0 and 'right' or 'left' end
    return side, -vx, -vy
end

-- Stagger state

local function markStagger(ped, entry, ms)
    local untilAt = GetGameTimer() + ms
    staggered[ped] = math.max(staggered[ped] or 0, untilAt)
    -- cl_execute reads entry.staggerUntil for takedown eligibility
    if entry then entry.staggerUntil = math.max(entry.staggerUntil or 0, untilAt) end
end

--- Is this walker staggered right now? Local mark first, then the server's state bag.
--- @return boolean staggered, integer|nil untilAt (local GetGameTimer; nil when only the state bag says so)
function Zombies.IsStaggered(ped)
    if not ped or ped == 0 or not DoesEntityExist(ped) then return false, nil end
    local now = GetGameTimer()
    local u = staggered[ped]
    if u and u > now then return true, u end
    local entry = entryOf(ped)
    if entry and (entry.staggerUntil or 0) > now then return true, entry.staggerUntil end
    if NetworkGetEntityIsNetworked(ped) then
        local st = Entity(ped).state
        if st and st.bsZStagger == true then return true, nil end
    end
    return false, nil
end
exports('IsStaggered', function(ped) return (Zombies.IsStaggered(ped)) end)
-- Side of the walker facing a point, and the flat push direction away from it (the shove uses it)
Zombies.MeleeSideOf = sideOf

-- Stamina: bs_core's bar (cl_needs.lua). Returns whether the player had breath before paying.

local staminaOn, staminaCheckedAt = true, -60000
local function staminaEnabled()
    local now = GetGameTimer()
    if now - staminaCheckedAt > 10000 then
        staminaCheckedAt = now
        local ok, v = pcall(function() return exports.bs_core:GetConfig('Stamina.enabled', true) end)
        staminaOn = not ok or v ~= false
    end
    return staminaOn
end

--- Pays a melee stamina cost (default Zombies.Melee.staminaCost) from bs_core's stamina bar.
--- @return boolean fresh  false when the player was already under tiredBelow before paying
--- @return number left    stamina after paying (100 when stamina is off)
function Zombies.MeleeStamina(cost)
    cost = tonumber(cost) or tonumber(M().staminaCost) or 0
    if GetResourceState('bs_core') ~= 'started' or not staminaEnabled() then return true, 100.0 end
    local ok, needs = pcall(function() return exports.bs_core:GetNeeds() end)
    local before = (ok and type(needs) == 'table' and tonumber(needs.stamina)) or 100.0
    local left = before
    if cost > 0 then
        local ok2, v = pcall(function() return exports.bs_core:AdjustStamina(-cost) end)
        left = (ok2 and tonumber(v)) or math.max(0.0, before - cost)
    end
    return before >= (tonumber(M().tiredBelow) or 4), left
end

-- Animation

local function loadDict(dict)
    if HasAnimDictLoaded(dict) then return true end
    RequestAnimDict(dict)
    local deadline = GetGameTimer() + 400
    while not HasAnimDictLoaded(dict) and GetGameTimer() < deadline do Wait(0) end
    return HasAnimDictLoaded(dict)
end

CreateThread(function()
    for _, set in pairs(M().reactClips or {}) do
        if type(set) == 'table' and set.dict then RequestAnimDict(set.dict) end
    end
end)

-- Push: a short, capped glide away from the attacker, never a physics force. Until 19 Dec this was
-- ApplyForceToEntity type 1 (an impulse) scaled by the ped's mass (a velocity change of 0.8 / 2.0 / 3.0 m/s) and
-- by time warp, fired in the same frame as the hit-stop (time scale 0.3); the knockdown one hit a ragdoll with an
-- upward part. Walkers flew. Now: at most pushMax metres over pushMs, owner only, once per walker at a time,
-- stopped by a wall, a ragdoll, death, a takedown or a lost owner. Each frame adds a step to where the walker is,
-- so its own clip (the stumble's step back) still plays on top.
local pushing = {}
local function push(ped, entry, dx, dy, dist, now)
    local cfg = M()
    dist = math.min(tonumber(dist) or 0.0, tonumber(cfg.pushMax) or 0.6)
    if dist <= 0.02 or pushing[ped] then return end
    if not owned(ped) or IsEntityDead(ped) or IsPedRagdoll(ped) or IsEntityAttached(ped) then return end
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.01 then return end
    dx, dy = dx / len, dy / len
    -- A wall or a car in the way shortens the push (chest-height ray, map + vehicles + objects)
    local c = GetEntityCoords(ped)
    local ray = StartExpensiveSynchronousShapeTestLosProbe(c.x, c.y, c.z + 0.2, c.x + dx * (dist + 0.35), c.y + dy * (dist + 0.35), c.z + 0.2, 1 + 2 + 16, ped, 7)
    local _, hit, at = GetShapeTestResult(ray)
    if (hit == true or hit == 1) and at then
        dist = math.min(dist, math.max(0.0, math.sqrt((at.x - c.x) ^ 2 + (at.y - c.y) ^ 2) - 0.35))
        if dist <= 0.02 then return end
    end
    local ms = math.max(0, math.floor(tonumber(cfg.pushMs) or 150))
    local function run()
        pushing[ped] = true
        local t0, done = GetGameTimer(), 0.0
        while done < dist do
            if ms > 0 then Wait(0) end
            if not DoesEntityExist(ped) or IsEntityDead(ped) or IsPedRagdoll(ped) or not owned(ped) then break end
            if entry and (entry.dying or (entry.takedownUntil or 0) > GetGameTimer()) then break end
            -- Ease out: most of the distance early, like a stumble
            local k = ms > 0 and math.min(1.0, (GetGameTimer() - t0) / ms) or 1.0
            local want = dist * (1.0 - (1.0 - k) * (1.0 - k))
            local step = want - done
            if step > 0.0 then
                local p = GetEntityCoords(ped)
                SetEntityCoordsNoOffset(ped, p.x + dx * step, p.y + dy * step, p.z, false, false, false)
                done = want
            end
            if k >= 1.0 then break end
        end
        pushing[ped] = nil
    end
    if now then run() else CreateThread(run) end
    return dist
end

-- Plays one reaction clip; returns its length in ms (0 when it could not play)
local function playClip(ped, kind, side)
    local set = (M().reactClips or {})[kind]
    if type(set) ~= 'table' or not set.dict then return 0 end
    local clip = set[side] or set.front
    if not clip or not loadDict(set.dict) then return 0 end
    if not owned(ped) or IsEntityDead(ped) or IsPedRagdoll(ped) then return 0 end
    -- Flinch: upper body, secondary, so the legs keep their drunk walk. Stagger: full body, the clip moves the root.
    local flag = kind == 'flinch' and 48 or 0
    TaskPlayAnim(ped, set.dict, clip, 8.0, -4.0, -1, flag, 0.0, false, false, false)
    return math.floor((GetAnimDuration(set.dict, clip) or 0.8) * 1000)
end

local function canReact(ped, entry)
    if not ped or ped == 0 or not DoesEntityExist(ped) or IsEntityDead(ped) then return false end
    if entry then
        if entry.dying or entry.crippled or (entry.def and entry.def.crawls) then return false end
        if (entry.takedownUntil or 0) > GetGameTimer() then return false end
    end
    return true
end

-- Knockdown: ragdoll only once no local melee action is running (cl_damage: ragdoll mid melee impact can crash)
local function knockdown(ped, entry, dx, dy)
    local cfg = M()
    CreateThread(function()
        local waited = 0
        while waited < 1500 and IsPedPerformingMeleeAction(PlayerPedId()) do Wait(50); waited = waited + 50 end
        Wait(100)
        if not canReact(ped, entry) or not owned(ped) then return end
        if IsPedRagdoll(ped) or not CanPedRagdoll(ped) then
            dbg('knockdown skipped: ped cannot ragdoll')
            return
        end
        local ms = math.max(300, math.floor(tonumber(cfg.knockdownMs) or 1800))
        if entry then entry.reactUntil = math.max(entry.reactUntil or 0, GetGameTimer() + ms) end
        -- The short step back first, on its feet; the ragdoll gets no force at all (a light ragdoll flew with one)
        local moved = push(ped, entry, dx, dy, tonumber(cfg.knockdownPush) or 0.4, true)
        if not canReact(ped, entry) or not owned(ped) or IsPedRagdoll(ped) then return end
        pcall(SetPedToRagdoll, ped, ms, ms + 400, 0, false, false, false)
        dbg('knockdown played ped=%d ms=%d push=%.2fm', ped, ms, tonumber(moved) or 0.0)
        -- Safety net (cl_takedown_pair.lua): once it has got up, it must stand on the surface, not in it
        if Zombies.GroundWatch then Zombies.GroundWatch(ped, 'knockdown', nil, entry, { ms + 1500, ms + 3500 }) end
    end)
end

--- Plays a reaction on a walker this client owns (or a filler). kind: 'flinch' | 'stagger' | 'down'.
--- side: 'front' | 'back' | 'left' | 'right'; dx, dy: flat push direction.
local function apply(ped, entry, kind, side, dx, dy)
    local cfg = M()
    if not canReact(ped, entry) or not owned(ped) then return false end
    if kind == 'down' then
        knockdown(ped, entry, dx, dy)
        return true
    end
    CreateThread(function()
        local ms = playClip(ped, kind, side)
        if ms <= 0 then return end
        local now = GetGameTimer()
        if kind == 'stagger' then
            local hold = math.min(ms, math.max(0, math.floor(tonumber(cfg.staggerHoldMaxMs) or 1400)))
            if entry then
                -- cl_ai skips its think for this walker until then; chasingSince cleared so it re-tasks right after
                entry.reactUntil = math.max(entry.reactUntil or 0, now + hold)
                entry.chasingSince = nil
                if cfg.staggerHoldsBite == true then entry.recoverUntil = math.max(entry.recoverUntil or 0, now + hold) end
            end
            local moved = push(ped, entry, dx, dy, tonumber(cfg.staggerPush) or 0.45)
            dbg('stagger played ped=%d side=%s clip=%dms hold=%dms push=%.2fm', ped, side, ms, hold, tonumber(moved) or 0.0)
            if Zombies.GroundWatch then Zombies.GroundWatch(ped, 'stagger', nil, entry, { hold + 200, hold + 1200 }) end
        else
            local moved = push(ped, entry, dx, dy, tonumber(cfg.flinchPush) or 0.2)
            dbg('flinch played ped=%d side=%s clip=%dms push=%.2fm', ped, side, ms, tonumber(moved) or 0.0)
        end
    end)
    return true
end

--- Reaction entry point for this file and the next melee pieces (shove).
--- Plays it here when this client owns the walker, otherwise asks the server to forward it to the owner.
--- The server forward only accepts a walker this player hurt in melee in the last ~2 s (sv_melee_react.lua).
function Zombies.MeleeReact(ped, kind, side, dx, dy, id, filler)
    local entry = (not filler) and entryOf(ped, id) or nil
    if not canReact(ped, entry) then return 'none' end
    if filler or owned(ped) then
        apply(ped, entry, kind, side, dx, dy)
        if not filler and entry and entry.id and (kind ~= 'flinch' or not NetworkGetEntityIsNetworked(ped)) then
            -- The server sets the state bag everyone reads and skips us when forwarding. A legacy (local) walker
            -- has a copy on every client, so even its flinch goes to the others.
            TriggerServerEvent('bs:z:meleeReact', entry.id, kind, side, dx, dy, true, debugOn)
        end
        return 'local'
    end
    if entry and entry.id then
        TriggerServerEvent('bs:z:meleeReact', entry.id, kind, side, dx, dy, false, debugOn)
        return 'forwarded'
    end
    return 'none'
end

-- Hit-stop (attacker only): local time scale dip, plus a small camera jolt

local stopUntil = 0
-- ms / scale / shake override the F1 values (takedowns use their own)
local function hitStop(msOverride, scaleOverride, shakeOverride)
    local cfg = M()
    local ms = math.floor(tonumber(msOverride) or tonumber(cfg.hitStopMs) or 50)
    local amp = tonumber(shakeOverride) or tonumber(cfg.hitShake) or 0.0
    local scale = tonumber(scaleOverride) or tonumber(cfg.hitStopScale) or 0.3
    if amp > 0.0 then ShakeGameplayCam('JOLT_SHAKE', math.min(1.0, amp)) end
    if ms <= 0 then return end
    -- The cinematic camera owns the time scale while it runs
    if GetResourceState('bs_cinecam') == 'started' then
        local ok, active = pcall(function() return exports.bs_cinecam:IsActive() end)
        if ok and active then return end
    end
    local now = GetGameTimer()
    local fresh = stopUntil <= now
    stopUntil = now + math.min(ms, 200)
    SetTimeScale(math.max(0.05, math.min(1.0, scale)))
    dbg('hit-stop %dms scale %.2f', ms, scale)
    if not fresh then return end
    CreateThread(function()
        while GetGameTimer() < stopUntil do Wait(0) end
        SetTimeScale(1.0)
    end)
end
--- Hit-stop on this screen only (phase 2b takedowns reuse it). All arguments optional.
Zombies.HitStop = hitStop

--- Plays a reaction on a walker this client owns (or a filler) without any server request, and marks it
--- staggered locally for staggerMs. For the shove, whose server event (bs:z:shove) sets the shared state.
--- @return boolean played
function Zombies.MeleeReactLocal(ped, kind, side, dx, dy, id, filler, staggerMs)
    local entry = (not filler) and entryOf(ped, id) or nil
    if not canReact(ped, entry) or not (filler or owned(ped)) then return false end
    if kind ~= 'flinch' then markStagger(ped, entry, math.max(0, math.floor(tonumber(staggerMs) or tonumber(M().staggerMs) or 1500))) end
    return apply(ped, entry, kind, side, dx, dy)
end

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and stopUntil > 0 then SetTimeScale(1.0) end
end)

-- Deciding the reaction for one contact

local function decide(hit, entry)
    local cfg = M()
    local cls = hit.weaponClass
    local kind = 'flinch'
    local down = false
    local tired = hit.tired == true and cfg.tiredNoStagger ~= false
    if cls == 'blunt' and cfg.staggerBlunt ~= false and not tired then
        kind = 'stagger'
        local typeId = entry and entry.typeId
        if cfg.knockdown ~= false and not hit.filler and not (typeId and (cfg.noKnockdownTypes or {})[typeId]) then
            local name = nameByHash[hit.weapon]
            if hit.heavy and cfg.knockdownHeavyAttack ~= false then
                down = true
            elseif name and (cfg.heavyBlunt or {})[name] and math.random() < (tonumber(cfg.knockdownChance) or 0.0) then
                down = true
            end
        end
    end
    return kind, down, tired
end

AddEventHandler('bs:z:meleeContact', function(hit)
    if type(hit) ~= 'table' or not hit.ent then return end
    local cfg = M()
    hitStop()
    if cfg.react == false then return end
    if hit.filler and cfg.fillerReact == false then return end
    local ped = hit.ent
    local entry = (not hit.filler) and entryOf(ped, hit.id) or nil
    if not canReact(ped, entry) then
        dbg('react skipped swing %s: walker dying, crawling or in a takedown', tostring(hit.swing))
        return
    end
    local kind, down, tired = decide(hit, entry)
    local side, dx, dy = sideOf(ped, GetEntityCoords(PlayerPedId()))
    if kind ~= 'flinch' then
        markStagger(ped, entry, math.max(0, math.floor(tonumber(cfg.staggerMs) or 1500)))
    end
    local path = Zombies.MeleeReact(ped, kind, side, dx, dy, hit.id, hit.filler)
    dbg('react swing %s %s %s class=%s kind=%s%s side=%s via=%s%s', tostring(hit.swing),
        hit.filler and 'filler' or 'walker', tostring(hit.id or ped), tostring(hit.weaponClass), kind,
        down and '+down' or '', side, path, tired and ' (tired: no stagger)' or '')
    if kind ~= 'flinch' then dbg('stagger walker %s for %dms', tostring(hit.id or ped), tonumber(cfg.staggerMs) or 1500) end
    if down then
        -- Sent only once our own swing has ended, so no client ragdolls it mid impact
        CreateThread(function()
            local waited = 0
            while waited < 1500 and IsPedPerformingMeleeAction(PlayerPedId()) do Wait(50); waited = waited + 50 end
            if not canReact(ped, entry) then return end
            local via = Zombies.MeleeReact(ped, 'down', side, dx, dy, hit.id, false)
            dbg('knockdown walker %s via=%s after %dms', tostring(hit.id or ped), via, waited)
        end)
    end
end)

-- The server forwards reactions for walkers this client owns
RegisterNetEvent('bs:z:meleeReactOwned', function(id, netId, kind, side, dx, dy, from)
    id = tonumber(id)
    if kind ~= 'flinch' and kind ~= 'stagger' and kind ~= 'down' then return end
    local entry = id and Zed and Zed.live and Zed.live[id]
    local ped = entry and entry.ped
    netId = tonumber(netId) or 0
    if (not ped or not DoesEntityExist(ped)) and netId > 0 and NetworkDoesNetworkIdExist(netId) then ped = NetToPed(netId) end
    if not ped or ped == 0 or not DoesEntityExist(ped) then return end
    if kind ~= 'flinch' then markStagger(ped, entry, math.max(0, math.floor(tonumber(M().staggerMs) or 1500))) end
    local ok = apply(ped, entry, kind, tostring(side or 'front'), tonumber(dx) or 0.0, tonumber(dy) or 0.0)
    dbg('react (owner) walker %s kind=%s side=%s from player %s %s', tostring(id), kind, tostring(side),
        tostring(from), ok and 'played' or 'not played (not ours any more or cannot react)')
end)

-- Server answer when /zmeleedebug is on
RegisterNetEvent('bs:z:meleeReactDbg', function(id, kind, verdict, owner)
    dbg('server react walker %s kind=%s -> %s (owner %s)', tostring(id), tostring(kind), tostring(verdict), tostring(owner))
end)

-- /zmeleedebug: the same toggle cl_melee.lua listens to
RegisterNetEvent('bs:z:meleeDebug', function() debugOn = not debugOn end)

-- Stale marks
CreateThread(function()
    while true do
        Wait(5000)
        local now = GetGameTimer()
        for ped, u in pairs(staggered) do
            if u < now or not DoesEntityExist(ped) then staggered[ped] = nil end
        end
    end
end)
