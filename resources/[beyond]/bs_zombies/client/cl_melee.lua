-- bs_zombies - melee contact detector
-- GTA plays its own swing; this file only watches where the weapon goes. While the player is in a melee action
-- the weapon's long axis (or forearm-to-fist for bare hands) is swept frame to frame against the bone capsules of
-- nearby walkers, networked and filler alike, through one path. The first contact is the hit: blood, sound and the
-- damage report fire at that moment, and bs:z:meleeContact is raised locally for reactions (see MELEE_PHASE1 note).
-- Zombies.Melee.contact = false falls back to the old swing-start cone, also through this one path.

local function M() return Zombies.Melee or {} end
local D = Zombies.Damage or {}

local BONE_NECK, BONE_HEAD = 39317, 31086
local BONE_R_FORE, BONE_R_HAND = 28252, 57005
local BONE_L_FORE, BONE_L_HAND = 61163, 18905

-- Target capsules: bone a, bone b, radius (m), region. Head is neck -> head, pushed past the head bone to the crown.
local CAPSULES = {
    { BONE_NECK, BONE_HEAD, 0.12, 'head', 0.10 },
    { 24818, 11816, 0.20, 'torso' },          -- spine3 -> pelvis
    { 24818, BONE_NECK, 0.14, 'torso' },      -- upper chest -> neck
    { 45509, 61163, 0.07, 'arm' },  { 61163, 18905, 0.06, 'arm' },
    { 40269, 28252, 0.07, 'arm' },  { 28252, 57005, 0.06, 'arm' },
    { 58271, 63931, 0.10, 'leg' },  { 63931, 14201, 0.07, 'leg' },
    { 51826, 36864, 0.10, 'leg' },  { 36864, 52301, 0.07, 'leg' },
}
-- The bone a hit is credited to, per capsule (the far end is where a blow on that piece lands)
local CAPSULE_BONE = { BONE_HEAD, 24817, 24818, 45509, 61163, 40269, 28252, 58271, 63931, 51826, 36864 }

-- Weapon names by hash, for the class lookup. Classes are read live from Zombies.Melee.classes (F1).
local nameByHash = {}
local function addName(name) nameByHash[GetHashKey(name)] = name end
for name in pairs(Zombies.WeaponBaseDamage or {}) do addName(name) end
for name in pairs(M().classes or {}) do addName(name) end
addName('WEAPON_UNARMED')
local UNARMED = GetHashKey('WEAPON_UNARMED')

local function weaponClass(hash)
    local name = nameByHash[hash]
    local cls = name and (M().classes or {})[name]
    if cls == 'blade' or cls == 'blunt' or cls == 'fists' then return cls end
    if hash == UNARMED or hash == 0 then return 'fists' end
    return 'blunt'
end
Zombies.MeleeWeaponClass = weaponClass

-- Geometry

-- Closest points between segments p1-q1 and p2-q2 (Ericson, Real-Time Collision Detection 5.1.9).
-- Returns distance, point on the first, point on the second.
local function segSeg(p1, q1, p2, q2)
    local d1 = q1 - p1
    local d2 = q2 - p2
    local r = p1 - p2
    local a = d1.x * d1.x + d1.y * d1.y + d1.z * d1.z
    local e = d2.x * d2.x + d2.y * d2.y + d2.z * d2.z
    local f = d2.x * r.x + d2.y * r.y + d2.z * r.z
    local s, t
    if a <= 1e-8 and e <= 1e-8 then
        return #(p1 - p2), p1, p2
    end
    if a <= 1e-8 then
        s, t = 0.0, math.max(0.0, math.min(1.0, f / e))
    else
        local c = d1.x * r.x + d1.y * r.y + d1.z * r.z
        if e <= 1e-8 then
            t, s = 0.0, math.max(0.0, math.min(1.0, -c / a))
        else
            local b = d1.x * d2.x + d1.y * d2.y + d1.z * d2.z
            local denom = a * e - b * b
            s = denom > 1e-8 and math.max(0.0, math.min(1.0, (b * f - c * e) / denom)) or 0.0
            t = (b * s + f) / e
            if t < 0.0 then
                t, s = 0.0, math.max(0.0, math.min(1.0, -c / a))
            elseif t > 1.0 then
                t, s = 1.0, math.max(0.0, math.min(1.0, (b - c) / a))
            end
        end
    end
    local c1 = p1 + d1 * s
    local c2 = p2 + d2 * t
    return #(c1 - c2), c1, c2
end

local bounds = {}

-- The attacking segments this frame: { a, b } pairs in world space, and the thickness around them
local function attackSegments(me, hash)
    local cfg = M()
    if weaponClass(hash) ~= 'fists' then
        local obj = GetCurrentPedWeaponEntityIndex(me, 0)
        if obj and obj ~= 0 and DoesEntityExist(obj) then
            local model = GetEntityModel(obj)
            local box = bounds[model]
            if not box then
                local low, high = GetModelDimensions(model)
                box = { low = low, high = high }
                bounds[model] = box
            end
            local low, high = box.low, box.high
            local cx, cy, cz = (low.x + high.x) * 0.5, (low.y + high.y) * 0.5, (low.z + high.z) * 0.5
            local sx, sy, sz = high.x - low.x, high.y - low.y, high.z - low.z
            local a, b
            if sx >= sy and sx >= sz then
                a = GetOffsetFromEntityInWorldCoords(obj, low.x, cy, cz); b = GetOffsetFromEntityInWorldCoords(obj, high.x, cy, cz)
            elseif sy >= sz then
                a = GetOffsetFromEntityInWorldCoords(obj, cx, low.y, cz); b = GetOffsetFromEntityInWorldCoords(obj, cx, high.y, cz)
            else
                a = GetOffsetFromEntityInWorldCoords(obj, cx, cy, low.z); b = GetOffsetFromEntityInWorldCoords(obj, cx, cy, high.z)
            end
            return { { a, b } }, tonumber(cfg.weaponRadius) or 0.08
        end
    end
    -- Bare hands (and a weapon whose object is not there): forearm to just past the knuckles, both arms
    local segs = {}
    for _, pair in ipairs({ { BONE_R_FORE, BONE_R_HAND }, { BONE_L_FORE, BONE_L_HAND } }) do
        local a = GetPedBoneCoords(me, pair[1], 0.0, 0.0, 0.0)
        local h = GetPedBoneCoords(me, pair[2], 0.0, 0.0, 0.0)
        local v = h - a
        local len = #v
        local b = len > 0.01 and (h + v / len * 0.09) or h
        segs[#segs + 1] = { a, b }
    end
    return segs, tonumber(cfg.fistRadius) or 0.09
end

-- Targets

-- Every walker near the player this frame, networked and filler, as { ped, id | nil, filler }
local function candidates(at, range)
    local list = {}
    local r2 = range * range
    for _, entry in pairs((Zed and Zed.live) or {}) do
        local ped = entry.ped
        if ped and not entry.dying and DoesEntityExist(ped) and not IsEntityDead(ped) then
            local p = GetEntityCoords(ped)
            local dx, dy, dz = p.x - at.x, p.y - at.y, p.z - at.z
            if dx * dx + dy * dy + dz * dz <= r2 then list[#list + 1] = { ped = ped, id = entry.id } end
        end
    end
    if Zed and Zed.FillerNear then
        for _, ped in ipairs(Zed.FillerNear(at, range)) do list[#list + 1] = { ped = ped, filler = true } end
    end
    return list
end

-- Best contact of these attack segments on one target, or nil. Returns capsule index, contact point.
local function touch(ped, segs, radius)
    local bestI, bestPen, bestPoint
    for i = 1, #CAPSULES do
        local c = CAPSULES[i]
        local a = GetPedBoneCoords(ped, c[1], 0.0, 0.0, 0.0)
        local b = GetPedBoneCoords(ped, c[2], 0.0, 0.0, 0.0)
        if c[5] then
            local v = b - a
            local len = #v
            if len > 0.01 then b = b + v / len * c[5] end
        end
        for j = 1, #segs do
            local d, onWeapon, onBody = segSeg(segs[j][1], segs[j][2], a, b)
            local pen = d - (c[3] + radius)
            if pen <= 0.0 and (not bestPen or pen < bestPen) then
                bestI, bestPen, bestPoint = i, pen, (onWeapon + onBody) * 0.5
            end
        end
    end
    return bestI, bestPoint
end

-- Reporting: one path for both kinds of walker

local swingTired = false   -- set at swing start from the stamina bar (beginSwing)

local function hitWalker(target, region, headshot, hash, pos, dir, bone, heavy, swingNo)
    local me = PlayerPedId()
    local dist = #(GetEntityCoords(me) - pos)
    local netId = 0
    if NetworkGetEntityIsNetworked(target.ped) then netId = NetworkGetNetworkIdFromEntity(target.ped) end
    -- The engine's own melee damage flag would otherwise make cl_damage's gunfire fallback credit a later missed shot here
    ClearEntityLastDamageEntity(target.ped)
    if target.filler then
        if not (Zed.FillerMeleeHit and Zed.FillerMeleeHit(target.ped,
            { region = region, headshot = headshot, weapon = hash, dist = dist })) then return false end
        TriggerEvent('bs:z:localImpact', nil, headshot, true, pos, target.ped)
    else
        if not Zombies.ReportHit then return false end
        Zombies.ReportHit(target.id, region, headshot, hash, dist, pos)
    end

    TriggerEvent('bs:z:meleeContact', {
        ent = target.ped, id = target.id, netId = netId, filler = target.filler == true,
        bone = bone, region = region, headshot = headshot,
        pos = pos, dir = dir, weapon = hash, weaponClass = weaponClass(hash),
        heavy = heavy == true, swing = swingNo, at = GetGameTimer(),
        tired = swingTired,   -- phase 2a: the swing started under Zombies.Melee.tiredBelow stamina
    })
    return true
end

-- Old behaviour (contact = false): nearest walker in the cone at swing start, chest-height hit, one per swing
local function coneSwing(swingNo, heavy)
    local me = PlayerPedId()
    local at = GetEntityCoords(me)
    local fwd = GetEntityForwardVector(me)
    local range = D.meleeRange or 2.4
    local cosHalf = math.cos(math.rad(D.meleeHalfAngle or 60.0))
    local best, bestD
    for _, t in ipairs(candidates(at, range)) do
        local v = GetEntityCoords(t.ped) - at
        local d = #v
        if d > 0.01 and (v.x / d) * fwd.x + (v.y / d) * fwd.y > cosHalf and (not bestD or d < bestD) then
            best, bestD = t, d
        end
    end
    if not best then return end
    local aim = GetEntityCoords(best.ped) + vector3(0.0, 0.0, 0.45)
    local region, headshot = 'torso', false
    if Zombies.RegionForImpact then region, headshot = Zombies.RegionForImpact(best.ped, aim) end
    hitWalker(best, region, headshot, GetSelectedPedWeapon(me), aim, fwd, 24818, heavy, swingNo)
end

-- The swing

local ATTACK_KEYS = { 24, 140, 141, 142, 257, 263, 264 }
local HEAVY_KEYS = { 141 }

local function pressed(keys)
    for i = 1, #keys do
        if IsControlJustPressed(0, keys[i]) or IsDisabledControlJustPressed(0, keys[i]) then return true end
    end
    return false
end
local function held(keys)
    for i = 1, #keys do
        if IsControlPressed(0, keys[i]) or IsDisabledControlPressed(0, keys[i]) then return true end
    end
    return false
end

local swing = { n = 0, active = false, at = 0, hit = {}, hits = 0, prev = nil, prevRoot = nil, prevAt = 0, heavy = false }
local debugOn = false
local debugLast = nil

local function beginSwing()
    swing.n = swing.n + 1
    swing.active, swing.at, swing.hit, swing.hits = true, GetGameTimer(), {}, 0
    swing.prev, swing.prevRoot, swing.prevAt = nil, nil, 0
    swing.heavy = held(HEAVY_KEYS)
    -- Every swing (and combo blow) costs stamina; out of breath it still lands but cannot stagger (cl_melee_react.lua)
    local fresh, left = true, nil
    if Zombies.MeleeStamina then fresh, left = Zombies.MeleeStamina() end
    swingTired = not fresh
    if debugOn then
        print(('[BS MELEE] swing %d stamina left %.0f%s'):format(swing.n, tonumber(left) or 100.0,
            swingTired and ' (tired: this swing cannot stagger)' or ''))
    end
    if M().contact == false then
        swing.active = false
        coneSwing(swing.n, swing.heavy)
    end
end

local function lerp(a, b, t) return a + (b - a) * t end

local function sample(me, now)
    local cfg = M()
    local hash = GetSelectedPedWeapon(me)
    local segs, radius = attackSegments(me, hash)
    local root = GetEntityCoords(me)

    local prev, prevRoot = swing.prev, swing.prevRoot
    local dt = (now - (swing.prevAt or now)) / 1000.0
    swing.prev, swing.prevRoot, swing.prevAt = segs, root, now
    if debugOn then debugLast = { segs = segs, radius = radius, at = now } end

    if now - swing.at < (tonumber(cfg.contactDelayMs) or 60) then return end
    if not prev or #prev ~= #segs or dt <= 0.0 then return end

    -- Speed of the weapon relative to the player: a weapon at rest against a walker is not a hit
    local speed, motion = 0.0, nil
    for i = 1, #segs do
        for k = 1, 2 do
            local v = (segs[i][k] - root) - (prev[i][k] - prevRoot)
            local s = #v / dt
            if s > speed then speed, motion = s, segs[i][k] - prev[i][k] end
        end
    end
    if speed < (tonumber(cfg.minTipSpeed) or 1.2) then return end

    -- Re-acquired every frame: GTA's lunge carries the player a metre or more during the swing
    local list = candidates(root, tonumber(cfg.candidateRange) or 3.5)
    if #list == 0 then return end

    -- In-between positions, so a fast swing at a low frame rate cannot pass through a walker between frames
    local steps = math.max(1, math.floor(tonumber(cfg.sweepSteps) or 3))
    local swept = {}
    for s = 1, steps do
        local t = s / steps
        for i = 1, #segs do
            swept[#swept + 1] = { lerp(prev[i][1], segs[i][1], t), lerp(prev[i][2], segs[i][2], t) }
        end
    end

    local maxTargets = math.max(1, math.floor(tonumber(cfg.maxTargetsPerSwing) or 1))
    for _, target in ipairs(list) do
        if swing.hits >= maxTargets then return end
        if not swing.hit[target.ped] then
            local ci, point = touch(target.ped, swept, radius)
            if ci and HasEntityClearLosToEntity(me, target.ped, 17) then
                local region = CAPSULES[ci][4]
                local headshot = region == 'head'
                local dir = motion and #motion > 0.001 and (motion / #motion) or GetEntityForwardVector(me)
                swing.hit[target.ped] = true
                if hitWalker(target, region, headshot, hash, point, dir, CAPSULE_BONE[ci], swing.heavy, swing.n) then
                    swing.hits = swing.hits + 1
                    if debugOn then
                        print(('[BS MELEE] swing %d hit %s %s region=%s speed=%.1fm/s class=%s'):format(swing.n,
                            target.filler and 'filler' or 'walker', tostring(target.id or target.ped), region, speed,
                            weaponClass(hash)))
                    end
                end
            end
        end
    end
end

CreateThread(function()
    local was = false
    while true do
        local me = PlayerPedId()
        local inAction = IsPedPerformingMeleeAction(me)
        if not inAction and not was then
            swing.active = false
            -- Short idle poll: a quick jab can connect ~150 ms into the swing
            Wait(30)
        else
            Wait(0)
            local now = GetGameTimer()
            if inAction and not was then
                beginSwing()
            elseif inAction and pressed(ATTACK_KEYS) and now - swing.at > (tonumber(M().comboGapMs) or 280) then
                -- GTA chains combo blows inside one melee action: a fresh press is a fresh swing
                beginSwing()
            end
            if not inAction or now - swing.at > (tonumber(M().contactWindowMs) or 900) then swing.active = false end
            if swing.active then sample(me, now) end
        end
        was = inAction
    end
end)

-- Staff debug (/zmeleedebug, checked on the server): draws the weapon segment and prints each contact to F8
RegisterNetEvent('bs:z:meleeDebug', function()
    debugOn = not debugOn
    TriggerEvent('bs:ui:notify', { type = 'info', message = L(debugOn and 'zed.melee_debug_on' or 'zed.melee_debug_off'), duration = 2500 })
    if not debugOn then return end
    CreateThread(function()
        while debugOn do
            Wait(0)
            local d = debugLast
            if d and GetGameTimer() - d.at < 1500 then
                for _, s in ipairs(d.segs) do
                    DrawLine(s[1].x, s[1].y, s[1].z, s[2].x, s[2].y, s[2].z, 255, 60, 40, 255)
                end
            end
            local at = GetEntityCoords(PlayerPedId())
            for _, t in ipairs(candidates(at, tonumber(M().candidateRange) or 3.5)) do
                for i = 1, #CAPSULES do
                    local c = CAPSULES[i]
                    local a = GetPedBoneCoords(t.ped, c[1], 0.0, 0.0, 0.0)
                    local b = GetPedBoneCoords(t.ped, c[2], 0.0, 0.0, 0.0)
                    local g = c[4] == 'head' and 40 or 200
                    DrawLine(a.x, a.y, a.z, b.x, b.y, b.z, 255, g, 40, 160)
                end
            end
        end
    end)
end)
