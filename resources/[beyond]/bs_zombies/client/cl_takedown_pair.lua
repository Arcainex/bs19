-- bs_zombies - paired takedowns (phase 2b). A player clip and a walker clip from the same GTA dict, locked
-- together. Default: one networked synchronised scene anchored at the player's feet (measured ground, not the
-- ped origin, which sits ~1 m up) with the player's heading, after taking control of the walker. The pair's start
-- spots come from GetAnimInitialOffsetPosition: a pair whose spots land far away (the clip carries a world offset,
-- the old "thrown across the map" bug) is refused before anything moves, and a scene whose bodies are not where
-- they should be a few frames in is stopped and replaced by the fallback: two TaskPlayAnimAdvanced clips on the
-- same origin, started on the same frame, the walker's half played by whoever owns it (through the server when
-- that is not us). The kill is sent at the blow; the walker then finishes its clip and goes limp, with no engine
-- death collapse on top (cl_combat's death handler waits for entry.pairHoldUntil). Used by cl_execute (ALT menu
-- and automatic takedowns) and cl_finisher.

local function E() return Zombies.Execute or {} end
local function M() return Zombies.Melee or {} end

local debugOn = false
local function dbg(fmt, ...)
    if debugOn then print(('[BS MELEE] ' .. fmt):format(...)) end
end
RegisterNetEvent('bs:z:meleeDebug', function() debugOn = not debugOn end)
function Zombies.MeleeDebugOn() return debugOn end

local MELEE, UNARMED = GetHashKey('GROUP_MELEE'), GetHashKey('GROUP_UNARMED')
local GUN_SET = {
    [GetHashKey('GROUP_PISTOL')] = 'pistol', [GetHashKey('GROUP_STUNGUN')] = 'pistol',
    [GetHashKey('GROUP_SMG')] = 'rifle', [GetHashKey('GROUP_RIFLE')] = 'rifle', [GetHashKey('GROUP_MG')] = 'rifle',
    [GetHashKey('GROUP_SNIPER')] = 'rifle', [GetHashKey('GROUP_SHOTGUN')] = 'shotgun',
}

local nameByHash = {}
local function buildNames()
    nameByHash = {}
    for name in pairs(M().classes or {}) do nameByHash[GetHashKey(name)] = name end
    for name in pairs(E().pairSetByWeapon or {}) do nameByHash[GetHashKey(name)] = name end
end
buildNames()

--- Pair set for what this ped holds: fists | knife | small | large | hatchet | machete | rifle | shotgun | pistol.
--- Second value 'holster' when a gun has to be put away first (takedownGuns = 'holster', or a gun with no pair).
function Zombies.TakedownSet(ped)
    local _, w = GetCurrentPedWeapon(ped, true)
    if not w or w == 0 then return 'fists', nil end
    local group = GetWeapontypeGroup(w)
    if group == UNARMED then return 'fists', nil end
    if group == MELEE then
        local name = nameByHash[w]
        local set = name and (E().pairSetByWeapon or {})[name]
        if set then return set, nil end
        local cls = (name and (M().classes or {})[name]) or 'blunt'
        return (E().pairSetByClass or {})[cls] or 'large', nil
    end
    local gun = GUN_SET[group]
    if gun and M().takedownGuns ~= 'holster' then return gun, nil end
    return 'fists', 'holster'
end

-- Animation helpers

local function loadDict(dict)
    if not dict or not DoesAnimDictExist(dict) then return false end
    if HasAnimDictLoaded(dict) then return true end
    RequestAnimDict(dict)
    local t = GetGameTimer() + 1000
    while not HasAnimDictLoaded(dict) and GetGameTimer() < t do Wait(0) end
    return HasAnimDictLoaded(dict)
end
Zombies.TakedownLoadDict = loadDict

local function clipMs(dict, clip)
    local d = GetAnimDuration(dict, clip) or 0.0
    return d > 0.0 and math.floor(d * 1000) or 0
end
Zombies.TakedownClipMs = clipMs

local function pairOk(p)
    return p and loadDict(p.dict) and clipMs(p.dict, p.plyr) > 0 and clipMs(p.dict, p.victim) > 0
end

--- A random pair that loads, for a set and a way ('front' | 'rear' | 'stealth'); falls back to the fists set
local function pickPair(set, way)
    local all = E().pairs or {}
    local function from(s, w)
        local list = all[s] and all[s][w]
        if type(list) ~= 'table' then return nil end
        local good = {}
        for _, p in ipairs(list) do if pairOk(p) then good[#good + 1] = p end end
        if #good == 0 then return nil end
        return good[math.random(1, #good)]
    end
    local p = from(set, way)
    if not p and way == 'stealth' then way = 'rear'; p = from(set, way) end
    if not p and set ~= 'fists' then set = 'fists'; p = from(set, way) end
    return p, set, way
end
Zombies.TakedownPickPair = pickPair

-- Moment of the blow: a clip tag when the clip has one, else the pair's hitAt, else the F1 default
local hitCache = {}
local function hitPhase(pair)
    local key = pair.dict .. '/' .. pair.victim
    local c = hitCache[key]
    if c then return c[1], c[2] end
    for _, tag in ipairs(E().hitTags or {}) do
        local ok, found, s = pcall(Citizen.InvokeNative, 0x07F1BE2BCCAA27A7, pair.dict, pair.victim, tag,
            Citizen.PointerValueFloat(), Citizen.PointerValueFloat(), Citizen.ReturnResultAnyway())
        if ok and found and type(s) == 'number' and s > 0.05 and s < 0.95 then
            hitCache[key] = { s, 'tag ' .. tag }
            return s, 'tag ' .. tag
        end
    end
    local v = tonumber(pair.hitAt)
    local out = { v or tonumber(M().takedownHitAt) or 0.45, v and 'hitAt' or 'default' }
    hitCache[key] = out
    return out[1], out[2]
end
Zombies.TakedownHitPhase = hitPhase

-- Positions

local function feet(ped)
    local p = GetEntityCoords(ped)
    local h = GetEntityHeightAboveGround(ped)
    if not h or h < 0.0 or h > 2.5 then h = 1.0 end
    return vector3(p.x, p.y, p.z - h)
end

local function flat(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

--- Is a point in the walker's rear arc?
function Zombies.TakedownBehind(zed, at)
    local zAt = GetEntityCoords(zed)
    local f = GetEntityForwardVector(zed)
    local tx, ty = at.x - zAt.x, at.y - zAt.y
    local len = math.sqrt(tx * tx + ty * ty)
    if len < 0.01 then return true end
    return (f.x * tx + f.y * ty) / len <= (E().behindDot or -0.1)
end

local function owned(ped)
    return DoesEntityExist(ped) and (not NetworkGetEntityIsNetworked(ped) or NetworkHasControlOfEntity(ped))
end

local function takeControl(ped, ms)
    if owned(ped) then return true end
    local t = GetGameTimer() + ms
    repeat
        NetworkRequestControlOfEntity(ped)
        Wait(0)
    until NetworkHasControlOfEntity(ped) or GetGameTimer() > t
    return NetworkHasControlOfEntity(ped)
end

-- Ground guard. A walker must never be left under the surface by a takedown, a melee hold or a reaction.
-- The surface is probed straight down from a little above the ped (map + objects, never vehicles), the same way
-- as bs_core SettlePedOnGround (client/cl_ground.lua). Probing from the root would miss the surface of a walker
-- whose root is already under it.

local function surfaceUnder(x, y, top, bottom, ignore)
    local handle = StartShapeTestLosProbe(x, y, top, x, y, bottom, 1 + 16, ignore or 0, 7)
    local deadline = GetGameTimer() + 300
    while GetGameTimer() < deadline do
        local state, hit, pos = GetShapeTestResult(handle)
        if state ~= 1 then
            if (hit == true or hit == 1) and pos and pos.z <= top and pos.z >= bottom then return pos.z end
            break
        end
        Wait(0)
    end
    local ok, gz = GetGroundZFor_3dCoord(x, y, top, false)
    if ok and gz <= top and gz >= bottom then return gz end
    return nil
end

local lifted = { total = 0, byTag = {} }

--- Puts a standing walker whose root is under the surface back on it. Owner only; blocks (call from a thread).
--- refFeetZ (optional): a feet height known to be right close by (the player's measured feet in a takedown); a
--- surface more than 1 m away from it is not trusted. Returns lifted, rootGap (root height over the surface), groundZ.
local function liftIfSunk(ped, tag, refFeetZ, entry, sunkBelow)
    local cfg = M()
    if cfg.groundGuard == false then return false end
    if not ped or not DoesEntityExist(ped) or IsEntityDead(ped) or not owned(ped) then return false end
    -- A body on the floor is low on purpose; it is checked again once it stands
    if IsPedRagdoll(ped) or IsPedGettingUp(ped) or IsEntityAttached(ped) or IsPedInAnyVehicle(ped, false) then return false end
    if entry and (entry.dying or entry.crippled or (entry.def and entry.def.crawls)) then return false end
    local c = GetEntityCoords(ped)
    local rise = tonumber(cfg.groundGuardRise) or 1.3
    local gz = surfaceUnder(c.x, c.y, c.z + rise, c.z - 3.0, ped)
    if not gz or not DoesEntityExist(ped) then return false end
    if refFeetZ and math.abs(gz - refFeetZ) > 1.0 then return false, c.z - gz, gz end
    local gap = c.z - gz
    -- Standing root is ~1.0 m over the surface. Under sunkBelow = sunk; a surface more than 1 m over the root is
    -- a ceiling or an overhang above a ped that is fine, never one it sank through
    if gap >= (sunkBelow or tonumber(cfg.groundGuardSunkBelow) or 0.55) or gap < -1.0 then return false, gap, gz end
    SetEntityCoordsNoOffset(ped, c.x, c.y, gz + (tonumber(cfg.groundGuardStand) or 1.0), false, false, false)
    SetEntityVelocity(ped, 0.0, 0.0, 0.0)
    lifted.total = lifted.total + 1
    tag = tostring(tag or '?')
    lifted.byTag[tag] = (lifted.byTag[tag] or 0) + 1
    if lifted.byTag[tag] == 1 then
        print(('[BS ZOMBIES] walker %s was under the ground after "%s" (root %.2f m over the surface at %.1f, %.1f) - lifted back on it. Logged once per cause; /zmeleedebug shows every one.')
            :format(tostring(entry and entry.id or ped), tag, gap, c.x, c.y))
    end
    dbg('ground guard: lifted walker %s after %s, root was %.2f m over the surface (z %.2f, ground %.2f), %d lifted so far',
        tostring(entry and entry.id or ped), tag, gap, c.z, gz, lifted.total)
    return true, gap, gz
end
Zombies.LiftIfSunk = liftIfSunk

-- Safety net: walkers just released from a melee hold or reaction are checked a few times on the owning client
local watch, watching = {}, false
local function holding(entry, now)
    return entry and ((entry.pairHoldUntil or 0) > now or (entry.takedownUntil or 0) > now)
end

--- Watch a walker released from a hold: lift it if it ends up under the surface. delays: ms after now to check
--- (default 250 and 1200). A check that lands while a takedown still holds the walker waits for the hold to end.
function Zombies.GroundWatch(ped, tag, refFeetZ, entry, delays)
    if M().groundGuard == false or not ped or ped == 0 then return end
    local now = GetGameTimer()
    local at = {}
    for i, d in ipairs(delays or { 250, 1200 }) do at[i] = now + math.max(0, math.floor(tonumber(d) or 0)) end
    watch[ped] = { entry = entry, tag = tag, ref = refFeetZ, at = at, i = 1 }
    if watching then return end
    watching = true
    CreateThread(function()
        while next(watch) do
            Wait(100)
            local t = GetGameTimer()
            local due = {}
            for p, w in pairs(watch) do
                if not DoesEntityExist(p) or IsEntityDead(p) or (w.entry and w.entry.dying) then
                    watch[p] = nil
                elseif holding(w.entry, t) then
                    w.at[w.i] = math.max(w.at[w.i], t + 250)
                elseif t >= w.at[w.i] then
                    due[#due + 1] = p
                end
            end
            for _, p in ipairs(due) do
                local w = watch[p]
                if w then
                    local ok, gap = pcall(liftIfSunk, p, w.tag, w.ref, w.entry)
                    if w.i == 1 or (ok and gap ~= nil) then
                        dbg('ground watch walker %s after %s, check %d: %s', tostring(w.entry and w.entry.id or p), tostring(w.tag),
                            w.i, (ok and gap ~= nil) and ('root %.2f m over the surface'):format(tonumber(gap) or 0) or 'skipped (down, not ours or no surface)')
                    end
                    w.i = w.i + 1
                    if not w.at[w.i] then watch[p] = nil end
                end
            end
        end
        watching = false
    end)
end

--- Ends a takedown that threw or was abandoned: walker clip stopped (owner only), holds released, ground checked.
function Zombies.TakedownAbort(entry, tag)
    if not entry then return end
    local zed = entry.ped
    if zed and DoesEntityExist(zed) and owned(zed) and not entry.dying then ClearPedTasks(zed) end
    entry.pairHoldUntil = nil
    entry.takedownUntil = nil
    entry.chasingSince = nil
    if zed then Zombies.GroundWatch(zed, tag or 'takedown-abort', nil, entry) end
end

-- Origin for a pair: the player keeps his spot, the walker goes to the victim clip's start spot.
-- Height: GetAnimInitialOffsetPosition gives where the ped's origin (root, ~1 m over the feet) is put at the start
-- of the clip. The player is standing correctly right now, so his clip must start at his current root height:
-- the origin is raised or lowered by whatever makes that true (originAuto). This settles the height convention
-- per clip instead of guessing it. Before 19 Dec the origin sat at the feet; a clip whose start sits at the origin
-- height put both roots ~1 m low, the walker sunk to the waist (kept so when the takedown ended without a kill).
local function plan(pair, player, zed)
    local f = feet(player)
    local root = GetEntityCoords(player)
    local z = GetEntityCoords(zed)
    local h = GetHeadingFromVector_2d(z.x - f.x, z.y - f.y)
    local oz = f.z
    local p0 = GetAnimInitialOffsetPosition(pair.dict, pair.plyr, f.x, f.y, oz, 0.0, 0.0, h, 0.0, 2)
    local maxOff = tonumber(M().takedownMaxOffset) or 2.5
    if not p0 or flat(p0, f) > maxOff or math.abs(p0.z - oz) > 2.0 then return nil, 'player clip offset' end
    local clipZ = p0.z - oz                  -- the player clip's start height over its origin
    if E().originAuto ~= false then oz = oz + (root.z - p0.z) end
    oz = oz + (tonumber(E().originZ) or 0.0)
    -- Shift the origin so the player's half starts exactly where he stands
    local o = vector3(f.x + (f.x - p0.x), f.y + (f.y - p0.y), oz)
    local v = GetAnimInitialOffsetPosition(pair.dict, pair.victim, o.x, o.y, o.z, 0.0, 0.0, h, 0.0, 2)
    local vr = GetAnimInitialOffsetRotation(pair.dict, pair.victim, o.x, o.y, o.z, 0.0, 0.0, h, 0.0, 2)
    if not v or math.abs(v.z - oz) > 2.0 then return nil, 'walker clip offset' end
    -- How far the bodies must travel to their start spots. Before 19 Dec (second report) the walker alone was
    -- dragged up to takedownMaxOffset (2.5 m) in 180 ms, ~14 m/s, and nothing checked that it got there. Now the
    -- walker may slide takedownMaxSlide, the player may step takedownPlayerMove toward it (the whole pair is moved
    -- with him, so both start spots stay matched), and anything further is refused: normal death instead.
    local d = flat(v, z)
    if d > maxOff then return nil, ('walker %.1fm from its start spot'):format(d) end
    local maxSlide = tonumber(M().takedownMaxSlide) or 0.8
    local maxMove = math.max(0.0, tonumber(M().takedownPlayerMove) or 0.6)
    local move = 0.0
    if d > maxSlide then
        move = math.min(maxMove, d - maxSlide)
        if d - move > maxSlide + 0.001 then
            return nil, ('walker %.2fm from its start spot (slide %.1f + step %.1f allowed)'):format(d, maxSlide, maxMove)
        end
        local k = move / d
        local sx, sy = (z.x - v.x) * k, (z.y - v.y) * k
        o = vector3(o.x + sx, o.y + sy, o.z)
        v = vector3(v.x + sx, v.y + sy, v.z)
    end
    -- The player's own start spot and heading, from the same origin (he is checked against it after the start)
    local pp = GetAnimInitialOffsetPosition(pair.dict, pair.plyr, o.x, o.y, o.z, 0.0, 0.0, h, 0.0, 2)
    local pr = GetAnimInitialOffsetRotation(pair.dict, pair.plyr, o.x, o.y, o.z, 0.0, 0.0, h, 0.0, 2)
    if not pp then return nil, 'player clip offset' end
    if flat(pp, f) > maxMove + 0.05 then return nil, ('player start spot %.2fm away'):format(flat(pp, f)) end
    -- The walker's start spot must not be under the surface there (a slope or a kerb between the two)
    local gz = surfaceUnder(v.x, v.y, v.z + (tonumber(M().groundGuardRise) or 1.3), v.z - 3.0, zed)
    if M().groundGuard ~= false and gz and v.z - gz < (tonumber(M().groundGuardSunkBelow) or 0.55) and v.z - gz >= -1.0 then
        return nil, ('walker start spot under the ground (root %.2f m over it)'):format(v.z - gz)
    end
    return { o = o, h = h, v = v, vh = (vr and vr.z) or h, pp = pp, ph = (pr and pr.z) or h, slide = flat(v, z), move = flat(pp, f),
        feetZ = f.z, rootZ = root.z, clipZ = clipZ, groundZ = gz }
end

-- Both bodies glide to their start spots over the same time (walker: owner only) instead of teleporting
local function slide(zed, player, pl, ms, mine)
    local from = GetEntityCoords(zed)
    local pFrom = GetEntityCoords(player)
    local fromH = GetEntityHeading(zed)
    local pFromH = GetEntityHeading(player)
    if pl.slide < 0.05 and pl.move < 0.05 then ms = 0 end
    local t0 = GetGameTimer()
    local function angleLerp(a, b, k)
        local d = ((b - a + 540.0) % 360.0) - 180.0
        return (a + d * k) % 360.0
    end
    while ms > 0 do
        local k = math.min(1.0, (GetGameTimer() - t0) / ms)
        if mine then
            SetEntityCoordsNoOffset(zed, from.x + (pl.v.x - from.x) * k, from.y + (pl.v.y - from.y) * k, from.z, false, false, false)
            SetEntityHeading(zed, angleLerp(fromH, pl.vh, k))
        end
        if pl.move >= 0.05 then
            SetEntityCoordsNoOffset(player, pFrom.x + (pl.pp.x - pFrom.x) * k, pFrom.y + (pl.pp.y - pFrom.y) * k, pFrom.z, false, false, false)
        end
        SetEntityHeading(player, angleLerp(pFromH, pl.ph, k))
        if k >= 1.0 then break end
        Wait(0)
    end
    if mine then
        SetEntityCoordsNoOffset(zed, pl.v.x, pl.v.y, from.z, false, false, false)
        SetEntityHeading(zed, pl.vh)
        SetEntityVelocity(zed, 0.0, 0.0, 0.0)
    end
    if pl.move >= 0.05 then SetEntityCoordsNoOffset(player, pl.pp.x, pl.pp.y, pFrom.z, false, false, false) end
    SetEntityHeading(player, pl.ph)
    SetEntityVelocity(player, 0.0, 0.0, 0.0)
end

-- Both bodies playing their own clip, each within tolerance of its planned start spot
local function aligned(player, zed, pair, pl, zedZ)
    local tol = tonumber(M().takedownAlignTolerance) or 0.35
    local pAt, zAt = GetEntityCoords(player), GetEntityCoords(zed)
    local pPlay = IsEntityPlayingAnim(player, pair.dict, pair.plyr, 3)
    local zPlay = IsEntityPlayingAnim(zed, pair.dict, pair.victim, 3)
    local pOff, zOff = flat(pAt, pl.pp), flat(zAt, pl.v)
    local pDz, zDz = math.abs(pAt.z - pl.rootZ), math.abs(zAt.z - (zedZ or pl.v.z))
    local ok = pPlay and zPlay and pOff <= tol and zOff <= tol and pDz <= 0.6 and zDz <= 0.6
    local info = ('player %s %.2fm/%.2fm up, walker %s %.2fm/%.2fm up, tolerance %.2fm'):format(pPlay and 'playing' or 'NOT playing',
        pOff, pDz, zPlay and 'playing' or 'NOT playing', zOff, zDz, tol)
    return ok, info
end

local BLOCK = { 21, 22, 23, 24, 25, 37, 44, 45, 140, 141, 142, 143, 257, 263, 264 }
local function blockControls()
    for i = 1, #BLOCK do DisableControlAction(0, BLOCK[i], true) end
end

-- The walker's half on the client that owns it (also the server's forward, see bs:z:pairVictimOwned)
local function playVictimAdvanced(zed, pair, o, h)
    local flags = (E().advancedFlags or {}).victim or 136194
    ClearPedTasks(zed)
    TaskPlayAnimAdvanced(zed, pair.dict, pair.victim, o.x, o.y, o.z, 0.0, 0.0, h, 8.0, -8.0, -1, flags, 0.0, 2, 0)
end

-- Limp end: ragdoll first, then death, so no engine death clip plays over the takedown's end pose
local function goLimp(zed)
    if not DoesEntityExist(zed) or IsEntityDead(zed) or not owned(zed) then return end
    local waited = 0
    while waited < 500 and IsPedPerformingMeleeAction(PlayerPedId()) do Wait(25); waited = waited + 25 end
    if not DoesEntityExist(zed) or IsEntityDead(zed) then return end
    -- A body ragdolled from under the surface drops through the map: lift it first (no-op when it stands right)
    -- Root under the surface only: the clip's end pose may lie on the floor, which is low on purpose
    liftIfSunk(zed, 'pair-kill', nil, nil, 0.0)
    if not DoesEntityExist(zed) or IsEntityDead(zed) then return end
    if CanPedRagdoll(zed) then pcall(SetPedToRagdoll, zed, 4000, 4000, 0, false, false, false) end
    Wait(0)
    if DoesEntityExist(zed) and not IsEntityDead(zed) then SetEntityHealth(zed, 0) end
end

local function canAct()
    local ped = PlayerPedId()
    if IsEntityDead(ped) or GetEntityHealth(ped) <= 0 then return false end
    if LocalPlayer.state.bsDowned then return false end
    return true
end

--- Plays a paired takedown on this walker. opts:
---   source  'menu' | 'auto' | 'finisher'           (debug and the server's checks)
---   way     'front' | 'rear' | 'stealth' | nil      (nil: rear when you stand behind it, else front)
---   onHit   function()                              sends the kill (called once, at the blow)
---   token   any                                     passed to the server with the owner forward
---   refused function() -> boolean                   true once the server said no (stop and let it go)
--- Returns true, method when it played; false, why when it could not start or the bodies did not line up (both
--- are put back where they stood; the caller then kills the walker the normal way). A walker another player
--- controls is refused unless takedownRemote is on.
function Zombies.PlayPairTakedown(entry, opts)
    opts = opts or {}
    local player, zed = PlayerPedId(), entry and entry.ped
    if not zed or not DoesEntityExist(zed) or IsEntityDead(zed) then return false, 'no walker' end
    if IsPedRagdoll(zed) or IsPedGettingUp(zed) then return false, 'walker on the ground' end

    local set, need = Zombies.TakedownSet(player)
    if need == 'holster' then
        if GetResourceState('bs_weapons') == 'started' then pcall(function() exports.bs_weapons:Holster() end) end
        local t = GetGameTimer() + 900
        while GetGameTimer() < t do
            local _, w = GetCurrentPedWeapon(player, true)
            if w == GetHashKey('WEAPON_UNARMED') then break end
            Wait(0)
        end
        local _, w = GetCurrentPedWeapon(player, true)
        if w ~= GetHashKey('WEAPON_UNARMED') then return false, 'could not holster' end
        set = 'fists'
    end
    local way = opts.way
    if not way then way = Zombies.TakedownBehind(zed, GetEntityCoords(player)) and 'rear' or 'front' end
    local pair
    pair, set, way = pickPair(set, way)
    if not pair then return false, 'no pair loads' end

    local cfg = M()
    local align = cfg.takedownAlign == 'advanced' and 'advanced' or 'scene'
    local mine = takeControl(zed, math.max(0, math.floor(tonumber(cfg.takedownControlMs) or 400)))
    if not mine then
        -- The walker's half would start a round trip late on another client and nobody could check where it
        -- stands: refused unless takedownRemote is on (the old path); the walker dies the normal way
        if cfg.takedownRemote ~= true then
            dbg('takedown %s walker %s refused: no control of the walker', tostring(opts.source), tostring(entry.id))
            return false, 'no control of the walker'
        end
        align = 'advanced-remote'
    end

    local now = GetGameTimer()
    -- Holds first: a hit reaction still running from the killing blow (its push, its stumble) stops at once
    entry.takedownUntil = now + 8000
    entry.reactUntil = math.max(entry.reactUntil or 0, now + 1000)
    if mine then
        -- The stumble clip of the blow that started this carries root motion: cut it and settle the walker before
        -- measuring (not ClearPedTasksImmediately: that strips the gait of a walker that survives a refusal)
        for _, rs in pairs(M().reactClips or {}) do
            if type(rs) == 'table' and rs.dict then
                for _, side in ipairs({ 'front', 'back', 'left', 'right' }) do
                    if rs[side] and IsEntityPlayingAnim(zed, rs.dict, rs[side], 3) then StopAnimTask(zed, rs.dict, rs[side], 1000.0) end
                end
            end
        end
        ClearPedTasks(zed)
        SetEntityVelocity(zed, 0.0, 0.0, 0.0)
        Wait(0)
    end

    local pl, why = plan(pair, player, zed)
    if not pl then
        dbg('takedown %s walker %s pair %s/%s refused: %s', tostring(opts.source), tostring(entry.id), pair.dict, pair.plyr, why)
        entry.takedownUntil = nil
        entry.chasingSince = nil
        return false, why
    end

    local length = math.max(600, math.min(6000, clipMs(pair.dict, pair.plyr)))
    local hitAt, hitFrom = hitPhase(pair)
    now = GetGameTimer()
    -- cl_ai / cl_attack / cl_melee_react leave it alone; cl_combat's death handler waits for pairHoldUntil
    entry.takedownUntil = now + length + 2500
    entry.pairHoldUntil = now + length + 2500
    entry.reactUntil = math.max(entry.reactUntil or 0, now + length + 500)
    LocalPlayer.state:set('bsTakedown', true, false)

    dbg('takedown slide walker %s: slide %.2fm, player step %.2fm, target z %.2f (walker z %.2f, ground at the spot %s), player root %.2f feet %.2f, clip start %.2f over origin, origin z %.2f',
        tostring(entry.id), pl.slide, pl.move, pl.v.z, GetEntityCoords(zed).z, pl.groundZ and ('%.2f'):format(pl.groundZ) or '?',
        pl.rootZ, pl.feetZ, pl.clipZ, pl.o.z)
    ClearPedTasks(player)
    slide(zed, player, pl, math.max(0, math.floor(tonumber(cfg.takedownSlideMs) or 180)), mine)
    local savedP = GetEntityCoords(player)   -- the player's start spot (where he was moved to)
    local zedZ = GetEntityCoords(zed).z      -- standing height after the slide (the slide keeps z)

    local camMode = Zombies.TakedownCam and Zombies.TakedownCam.Begin(player, zed, length) or 'off'

    -- Both bodies back where they were before the start, the walker on its feet, ready for another try or a normal death
    local function undo()
        ClearPedTasks(player)
        local pNow = GetEntityCoords(player)
        if flat(pNow, savedP) > 0.3 or math.abs(pNow.z - savedP.z) > 0.6 then SetEntityCoordsNoOffset(player, savedP.x, savedP.y, savedP.z, false, false, false) end
        if DoesEntityExist(zed) and owned(zed) then
            ClearPedTasks(zed)
            SetEntityCoordsNoOffset(zed, pl.v.x, pl.v.y, zedZ, false, false, false)
        end
    end

    -- Start: the scene, checked a few frames in; or the two matched clips, checked the same way
    local scene, localScene = nil, -1
    if align == 'scene' then
        local fl = E().sceneFlags or {}
        scene = NetworkCreateSynchronisedScene(pl.o.x, pl.o.y, pl.o.z, 0.0, 0.0, pl.h, 2, true, false, 1.0, 0.0, 1.0)
        NetworkAddPedToSynchronisedScene(player, scene, pair.dict, pair.plyr, 8.0, -8.0, fl.player or 4, 0, 1000.0, 0)
        NetworkAddPedToSynchronisedScene(zed, scene, pair.dict, pair.victim, 8.0, -8.0, fl.victim or 4, 0, 1000.0, 0)
        NetworkStartSynchronisedScene(scene)
        local t0, good = GetGameTimer(), false
        why = 'did not start'
        while GetGameTimer() - t0 < 500 do
            Wait(0)
            localScene = NetworkGetLocalSceneFromNetworkId(scene)
            if localScene ~= -1 and IsSynchronizedSceneRunning(localScene) and IsEntityPlayingAnim(player, pair.dict, pair.plyr, 3)
               and IsEntityPlayingAnim(zed, pair.dict, pair.victim, 3) then
                Wait(0)
                -- Both in the scene and each on its own start spot (before 19 Dec: only the player's clip was checked,
                -- 1.5 m was allowed and the walker counted as placed because the slide had already put it there)
                local info
                good, info = aligned(player, zed, pair, pl)
                if not good then why = 'scene: ' .. info end
                break
            end
        end
        if not good then
            if localScene ~= -1 and not why:find('scene:', 1, true) then why = 'scene: walker not in the scene' end
            NetworkStopSynchronisedScene(scene)
            scene, localScene = nil, -1
            undo()
            dbg('takedown scene failed (%s), two-clip fallback', tostring(why))
            align = 'advanced'
            Wait(0)
        end
    end
    if align ~= 'scene' then
        local flags = (E().advancedFlags or {}).player or 136192
        TaskPlayAnimAdvanced(player, pair.dict, pair.plyr, pl.o.x, pl.o.y, pl.o.z, 0.0, 0.0, pl.h, 8.0, -8.0, -1, flags, 0.0, 2, 0)
        if align == 'advanced' and owned(zed) then
            playVictimAdvanced(zed, pair, pl.o, pl.h)
            local t0, good, info = GetGameTimer(), false, 'clips did not start'
            while GetGameTimer() - t0 < 400 do
                Wait(0)
                if IsEntityPlayingAnim(player, pair.dict, pair.plyr, 3) and IsEntityPlayingAnim(zed, pair.dict, pair.victim, 3) then
                    Wait(0)
                    good, info = aligned(player, zed, pair, pl)
                    break
                end
            end
            if not good then
                -- Neither way lines the bodies up: no displaced pair, the walker dies the normal way
                undo()
                if Zombies.TakedownCam then Zombies.TakedownCam.End(0) end
                entry.pairHoldUntil = nil
                entry.takedownUntil = nil
                entry.chasingSince = nil
                if DoesEntityExist(zed) and not entry.dying then Zombies.GroundWatch(zed, 'pair-misaligned', pl.feetZ, entry, { 150, 900 }) end
                LocalPlayer.state:set('bsTakedown', false, false)
                dbg('takedown %s walker %s refused: two clips misaligned (%s), normal death', tostring(opts.source), tostring(entry.id), info)
                return false, 'misaligned: ' .. info
            end
        else
            align = 'advanced-remote'
            TriggerServerEvent('bs:z:pairVictim', entry.id, pair.dict, pair.victim, pl.o.x, pl.o.y, pl.o.z, pl.h, length, opts.token)
        end
    end

    dbg('takedown %s walker %s set=%s way=%s pair=%s/%s align=%s hit=%.2f (%s) cam=%s len=%dms', tostring(opts.source),
        tostring(entry.id), set, way, pair.dict, pair.plyr, align, hitAt, hitFrom, camMode, length)

    -- Run: the blow, then the end
    local started = GetGameTimer()
    local sent, cancelled = false, false
    local function phase()
        if localScene ~= -1 then return GetSynchronizedScenePhase(localScene) end
        if IsEntityPlayingAnim(player, pair.dict, pair.plyr, 3) then return GetEntityAnimCurrentTime(player, pair.dict, pair.plyr) end
        return (GetGameTimer() - started) / length
    end
    while true do
        Wait(0)
        blockControls()
        local t = GetGameTimer() - started
        if not canAct() then cancelled = true; break end
        if opts.refused and opts.refused() then break end
        local ph = phase()
        if not sent and (ph >= hitAt or t >= length * hitAt + 400) then
            sent = true
            if DoesEntityExist(zed) then
                TriggerEvent('bs:z:localImpact', entry.id, true, true, GetPedBoneCoords(zed, 31086, 0.0, 0.0, 0.0), zed)
                if Zombies.Growl and not entry.deathGrowled then Zombies.Growl(entry, 'death'); entry.deathGrowled = true end
            end
            if Zombies.HitStop then Zombies.HitStop(cfg.takedownHitStopMs or 90, cfg.takedownHitStopScale or 0.25, 0.0) end
            if Zombies.TakedownCam then Zombies.TakedownCam.Impact() end
            if opts.onHit then opts.onHit() end
            dbg('takedown blow walker %s at %.2f (%dms)', tostring(entry.id), ph, t)
        end
        if ph >= 0.98 or t >= length + 300 then break end
    end

    -- The server's death can trail the blow by a round trip: hold the end pose a moment for it
    if sent and not cancelled and not entry.dying then
        local t = GetGameTimer() + 1500
        while GetGameTimer() < t and not entry.dying and not (opts.refused and opts.refused()) do
            blockControls()
            Wait(0)
        end
    end

    if scene then NetworkStopSynchronisedScene(scene) end
    ClearPedTasks(player)
    if Zombies.TakedownCam then Zombies.TakedownCam.End(cancelled and 0 or 300) end
    if DoesEntityExist(zed) and owned(zed) then
        if entry.dying then
            goLimp(zed)
        else
            ClearPedTasks(zed)
        end
    end
    entry.pairHoldUntil = nil
    entry.takedownUntil = nil
    entry.chasingSince = nil
    if DoesEntityExist(zed) and not entry.dying then
        -- Ended without a kill (refused, cancelled, death not in yet): back on its feet on the surface
        local at = GetEntityCoords(zed)
        dbg('takedown release walker %s (%s%s): z %.2f, player feet %.2f, sent=%s', tostring(entry.id), tostring(opts.source),
            cancelled and ', cancelled' or '', at.z, pl.feetZ, tostring(sent))
        Zombies.GroundWatch(zed, 'pair-' .. tostring(opts.source or '?'), pl.feetZ, entry, { 150, 900 })
    end
    LocalPlayer.state:set('bsTakedown', false, false)
    if not sent and opts.onHit and not cancelled and not (opts.refused and opts.refused()) then opts.onHit() end
    return true, align
end

-- The server forwards the walker's half of a two-clip takedown to us because we own the walker
RegisterNetEvent('bs:z:pairVictimOwned', function(id, netId, dict, clip, ox, oy, oz, h, length, from)
    id = tonumber(id)
    local entry = id and Zed and Zed.live and Zed.live[id]
    local ped = entry and entry.ped
    netId = tonumber(netId) or 0
    if (not ped or not DoesEntityExist(ped)) and netId > 0 and NetworkDoesNetworkIdExist(netId) then ped = NetToPed(netId) end
    if not ped or ped == 0 or not DoesEntityExist(ped) or IsEntityDead(ped) or not owned(ped) then return end
    if type(dict) ~= 'string' or type(clip) ~= 'string' or not loadDict(dict) then return end
    length = math.max(600, math.min(6000, math.floor(tonumber(length) or 2000)))
    local now = GetGameTimer()
    if entry then
        entry.takedownUntil = now + length + 2500
        entry.pairHoldUntil = now + length + 2500
        entry.reactUntil = math.max(entry.reactUntil or 0, now + length + 500)
    end
    playVictimAdvanced(ped, { dict = dict, victim = clip }, vector3(tonumber(ox) or 0.0, tonumber(oy) or 0.0, tonumber(oz) or 0.0), tonumber(h) or 0.0)
    dbg('takedown (owner) walker %s from player %s: %s/%s', tostring(id), tostring(from), dict, clip)
    CreateThread(function()
        local t0 = GetGameTimer()
        while GetGameTimer() - t0 < length + 1500 do
            Wait(50)
            if not DoesEntityExist(ped) or IsEntityDead(ped) then break end
            if GetGameTimer() - t0 >= length and (not entry or entry.dying) then break end
        end
        if DoesEntityExist(ped) and owned(ped) then
            if entry and entry.dying then goLimp(ped) else ClearPedTasks(ped) end
        end
        if entry then entry.pairHoldUntil = nil; entry.takedownUntil = nil; entry.chasingSince = nil end
        if DoesEntityExist(ped) and not (entry and entry.dying) then
            dbg('takedown (owner) release walker %s: z %.2f', tostring(id), GetEntityCoords(ped).z)
            Zombies.GroundWatch(ped, 'pair-owner', nil, entry, { 150, 900 })
        end
    end)
end)

-- Ground strike / stomp clip by where the body lies around the player: 0 ahead, 90 right, -90 left, 180 behind
function Zombies.GroundClip(set, player, target)
    local ex = E()
    local g = (ex.ground or {})[(ex.groundBySet or {})[set] or set] or (ex.ground or {}).fists
    if not g or not loadDict(g.dict) then return nil end
    local at, to = GetEntityCoords(player), GetEntityCoords(target)
    local dx, dy = to.x - at.x, to.y - at.y
    local clip
    if dx * dx + dy * dy < 0.25 then
        clip = g.spot
    else
        local f = GetEntityForwardVector(player)
        local len = math.sqrt(dx * dx + dy * dy)
        local fwd = (f.x * dx + f.y * dy) / len
        local right = (f.x * dy - f.y * dx) / len * -1.0
        if fwd >= 0.707 then clip = g['0']
        elseif fwd <= -0.707 then clip = g['180']
        elseif right > 0 then clip = g['90']
        else clip = g['-90'] end
    end
    if not clip or clipMs(g.dict, clip) <= 0 then clip = g.spot end
    if not clip or clipMs(g.dict, clip) <= 0 then return nil end
    return { dict = g.dict, clip = clip }
end
