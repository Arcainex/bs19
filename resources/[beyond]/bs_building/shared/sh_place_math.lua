-- bs_building placement maths: snap choice with hysteresis, smoothing of the preview ghost, rotation steps and
-- the short reason shown at a blocked ghost. No natives here, so tests/building_fluidity runs it headless.
Building = Building or {}
Building.PlaceMath = Building.PlaceMath or {}
local M = Building.PlaceMath

-- Fallbacks when the config leaves a value out. The live values are Building.Settings.place* (config_building.lua).
M.Defaults = {
    acquire = 2.6,       -- metres: a free socket this close to the crosshair is taken
    release = 3.2,       -- metres: a held socket is only let go beyond this
    switchMargin = 0.45, -- metres: another socket must be this much closer before the ghost jumps to it
    posRate = 22.0,      -- 1/s: how fast the ghost glides to its spot (0 = no smoothing)
    rotRate = 18.0,      -- 1/s: same for the heading
    jump = 4.0,          -- metres: further than this the ghost goes straight there instead of gliding
}

local function cfgOf(cfg, k)
    local v = cfg and tonumber(cfg[k])
    if v == nil then v = M.Defaults[k] end
    return v
end

-- Two sockets are the same slot when they sit on the same spot.
function M.SameSocket(a, b)
    if not a or not b then return false end
    return math.abs(a.x - b.x) < 0.15 and math.abs(a.y - b.y) < 0.15 and math.abs(a.z - b.z) < 0.2
end

-- Distance used to rank sockets. Height counts a little less, so a socket right above the crosshair still wins.
-- A ray through an open frame hits the scenery behind it. Measure the
-- crosshair against the middle of the opening, stopping at the first hit.
function M.DoorDistance(cam, aim, frame)
    local x, y, z = aim.x - cam.x, aim.y - cam.y, aim.z - cam.z
    local len = math.sqrt(x*x + y*y + z*z)
    if len < 0.01 then return math.huge end
    local dx, dy, dz = frame.x - cam.x, frame.y - cam.y, frame.z + 1.05 - cam.z
    local along = (dx*x + dy*y + dz*z) / len
    if along <= 0 or along > len + 0.45 then return math.huge end
    local t = along / len
    local miss = math.sqrt((dx-x*t)^2 + (dy-y*t)^2 + (dz-z*t)^2)
    if miss > 1.35 then return math.huge end
    return miss + along * 0.02
end

function M.SocketDistance(aim, s)
    local dz = (aim.z - s.z) * 0.6
    return math.sqrt((aim.x - s.x) ^ 2 + (aim.y - s.y) ^ 2 + dz * dz)
end

-- cands: free sockets as { socket = s, distance = d }. held: the socket the ghost sat on last frame, or nil.
-- Keeps the held socket until it is out of release range or another one is clearly closer, so the ghost does not
-- flicker between two neighbouring slots. Returns the chosen socket or nil (free placing).
function M.PickSnap(cands, held, cfg)
    local acquire, release, margin = cfgOf(cfg, 'acquire'), cfgOf(cfg, 'release'), cfgOf(cfg, 'switchMargin')
    local best, bestD = nil, math.huge
    for _, c in ipairs(cands or {}) do
        if c.distance < bestD then best, bestD = c.socket, c.distance end
    end
    if held then
        local heldNow, heldD = nil, nil
        for _, c in ipairs(cands or {}) do
            if M.SameSocket(c.socket, held) then heldNow, heldD = c.socket, c.distance; break end
        end
        if heldNow and heldD <= release then
            if best and bestD + margin < heldD then return best end
            return heldNow
        end
    end
    if best and bestD <= acquire then return best end
    return nil
end

-- Closest sockets first, without duplicates on the same spot, at most max of them. For the snap markers.
function M.VisibleSockets(cands, max)
    local out = {}
    for _, c in ipairs(cands or {}) do
        if #out >= (max or 6) then break end
        local dup = false
        for _, s in ipairs(out) do
            if M.SameSocket(s, c.socket) then dup = true; break end
        end
        if not dup then out[#out + 1] = c.socket end
    end
    return out
end

-- Share of the way to travel this frame for an exponential glide at rate per second.
function M.Alpha(rate, dt)
    if not rate or rate <= 0 then return 1.0 end
    return 1.0 - math.exp(-rate * math.max(0.0, dt or 0.0))
end

-- Next shown position. cur may be nil (first frame). Returns x, y, z.
function M.Approach(cur, target, dt, cfg)
    if not cur then return target.x, target.y, target.z end
    local dx, dy, dz = target.x - cur.x, target.y - cur.y, target.z - cur.z
    local d = math.sqrt(dx * dx + dy * dy + dz * dz)
    if d > cfgOf(cfg, 'jump') or d < 0.002 then return target.x, target.y, target.z end
    local a = M.Alpha(cfgOf(cfg, 'posRate'), dt)
    return cur.x + dx * a, cur.y + dy * a, cur.z + dz * a
end

-- Signed shortest turn from a to b, degrees in (-180, 180].
function M.AngleDelta(a, b)
    local d = (b - a) % 360.0
    if d > 180.0 then d = d - 360.0 end
    return d
end

-- Next shown heading, always the short way round.
function M.ApproachAngle(cur, target, dt, cfg)
    if not cur then return target % 360.0 end
    local d = M.AngleDelta(cur, target)
    if math.abs(d) < 0.05 then return target % 360.0 end
    return (cur + d * M.Alpha(cfgOf(cfg, 'rotRate'), dt)) % 360.0
end

local HALF_TURN = { wall = true, doorway = true, door = true, gate = true }

-- Degrees per wheel notch. Snapped structure pieces turn in quarter (or half, for walls and doors) turns;
-- anything placed freely turns in step, or fineStep while the fine key is held.
function M.RotStep(snapKind, snapOn, fine, step, fineStep)
    if snapKind and snapOn then return HALF_TURN[snapKind] and 180 or 90 end
    if fine then return tonumber(fineStep) or 1 end
    return tonumber(step) or 15
end

-- Heading of a snapped piece: the socket's, turned by the player's rotation rounded to the snap step, so a turn
-- made while placing freely (15 degree steps) never leaves a snapped wall a little off its socket.
function M.SnapHeading(socketH, rotOff, snapKind)
    local step = M.RotStep(snapKind, true, false)
    return (socketH + math.floor((rotOff or 0) / step + 0.5) * step) % 360
end

-- Reason code (a build.err.* locale key, from the client checks or the server's build:check) -> short reason
-- shown at the ghost. Unknown codes read "Blocked"; the full sentence stays in the placement panel.
M.Short = {
    ['build.err.far'] = 'far',
    ['build.err.support'] = 'support',
    ['build.err.attach'] = 'attach',
    ['build.err.attach_aim'] = 'attach_aim',
    ['build.err.attach_full'] = 'occupied',
    ['build.err.no_ground'] = 'ground',
    ['build.err.clip'] = 'overlap',
    ['build.err.occupied'] = 'occupied',
    ['build.err.loot'] = 'loot',
    ['build.err.materials'] = 'materials',
    ['build.err.missing'] = 'materials',
    ['build.err.cap'] = 'limit',
    ['build.err.player_cap'] = 'limit',
    ['build.err.limit'] = 'limit',
    ['build.err.home_cap'] = 'limit',
    ['build.err.safezone'] = 'safezone',
    ['build.err.safezone_storage'] = 'safezone',
    ['build.err.blocked_zone'] = 'zone',
    ['build.err.not_allowed_zone'] = 'zone',
    ['build.err.territory'] = 'zone',
    ['build.err.other_claim'] = 'claimed',
    ['build.err.home_other'] = 'claimed',
    ['build.err.flag_overlap'] = 'flag',
    ['build.err.no_perm'] = 'perm',
    ['build.err.no_faction'] = 'faction',
    ['build.err.vanilla_safezone'] = 'faction',
    ['build.err.hammer'] = 'hammer',
    ['build.err.vending_off'] = 'off',
    ['build.err.wires_off'] = 'off',
    ['build.err.disabled'] = 'off',
    ['build.err.home_overlap'] = 'claimed',
    ['build.err.home_in_flag'] = 'flag',
    ['build.err.home_limit'] = 'limit',
    ['build.err.home_need_kit'] = 'materials',
    ['build.err.home_not_building'] = 'zone',
    ['build.checking'] = 'checking',
}

function M.ShortKey(code)
    return 'build.short.' .. (M.Short[code] or 'blocked')
end

-- 'pending' while the server has not answered yet (neutral tint), 'ok', or 'blocked'.
function M.State(code)
    if code == nil then return 'ok' end
    if code == 'build.checking' then return 'pending' end
    return 'blocked'
end

-- Snap sockets ---------------------------------------------------------------------------------------------
-- Where a ghost of snap kind gKind (width gw, depth gdp, height gh) can sit on a placed host of kind hKind
-- (rw, rdp, rh), in the host's own frame: { x, y, z, dh } with dh the heading added to the host's. The client
-- turns them into world positions; sizes come from the real models, so pieces of different sizes line up.
M.EDGE = { wall = true, doorway = true }
local FLAT = { foundation = true, floor = true }
local DECK = { floor = true, roof = true, walkway = true }

-- n evenly spaced slots of a piece `size` long along a side `len` long, centred on the side.
local function slots(len, size)
    local n = math.max(1, math.floor(len / math.max(0.5, size) + 0.35))
    local step, out = len / n, {}
    for i = 1, n do out[i] = -len / 2 + step * (i - 0.5) end
    return out
end

function M.LocalSockets(hKind, rw, rdp, rh, gKind, gw, gdp, gh)
    local out = {}
    if not hKind or not gKind then return out end
    local function add(x, y, z, dh) out[#out + 1] = { x = x, y = y, z = z, dh = dh or 0 } end
    if FLAT[hKind] then
        if FLAT[gKind] then
            -- edge to edge on all four sides, tops flush (a floor beside a foundation sits at its top);
            -- a smaller piece gets one slot per length of it along the side
            local z = rh - gh
            for _, o in ipairs(slots(rdp, gdp)) do add(rw / 2 + gw / 2, o, z); add(-(rw / 2 + gw / 2), o, z) end
            for _, o in ipairs(slots(rw, gw)) do add(o, rdp / 2 + gdp / 2, z); add(o, -(rdp / 2 + gdp / 2), z) end
        elseif M.EDGE[gKind] or gKind == 'gate' then
            -- walls stand on the top edges, facing out or in (the wheel turns them 180)
            for _, o in ipairs(slots(rw, gw)) do add(o, rdp / 2, rh, 0); add(o, -rdp / 2, rh, 180) end
            for _, o in ipairs(slots(rdp, gw)) do add(rw / 2, o, rh, 90); add(-rw / 2, o, rh, 270) end
        elseif gKind == 'stairs' then
            add(0, 0, rh)
        end
    elseif M.EDGE[hKind] then
        if M.EDGE[gKind] then
            add(0, 0, rh)                                                -- stacked: second storey
            add(rw / 2 + gw / 2, 0, 0); add(-(rw / 2 + gw / 2), 0, 0)    -- in line
            -- corners: a wall turned 90 degrees whose end meets this wall's end, on either side
            add(rw / 2, gw / 2, 0, 90); add(rw / 2, -gw / 2, 0, 90)
            add(-rw / 2, gw / 2, 0, 90); add(-rw / 2, -gw / 2, 0, 90)
        elseif DECK[gKind] then
            add(0, gdp / 2, rh); add(0, -gdp / 2, rh)
        elseif gKind == 'door' and hKind == 'doorway' then
            add(0, 0, 0)
        elseif gKind == 'gate' then
            add(rw / 2 + gw / 2, 0, 0); add(-(rw / 2 + gw / 2), 0, 0)
        end
    elseif hKind == 'walkway' and gKind == 'walkway' then
        add(rw / 2 + gw / 2, 0, 0); add(-(rw / 2 + gw / 2), 0, 0)
    elseif hKind == 'gate' and (gKind == 'gate' or M.EDGE[gKind]) then
        add(rw / 2 + gw / 2, 0, 0); add(-(rw / 2 + gw / 2), 0, 0)
    end
    return out
end

-- Host-frame socket to world: rotate by the host heading (degrees, counter-clockwise like GTA) and add its origin.
function M.ToWorld(host, l)
    local a = math.rad(host.h or 0)
    local c, s = math.cos(a), math.sin(a)
    return { x = host.x + l.x * c - l.y * s, y = host.y + l.x * s + l.y * c, z = host.z + l.z, h = ((host.h or 0) + (l.dh or 0)) % 360 }
end

-- Two pieces of the same kind on one spot (the "already built here" rule, client and server alike).
function M.SameSpot(a, b, radius)
    local r = tonumber(radius) or 0.35
    return math.abs(a.x - b.x) < r and math.abs(a.y - b.y) < r and math.abs(a.z - b.z) < r + 0.1
end

-- Placement tolerance -----------------------------------------------------------------------------------------
-- The map overlap test box for a piece of size w x dp x ht: every side pulled in by `margin` metres (at least 20%
-- of the piece, as before), the bottom lifted by `lift` so the ground and a floor under it never count, the top
-- pulled in by `margin` too. flat = a piece laid flat (roof sheets): a thin box just above its bottom.
-- Returns width, depth, height and the box centre height above the piece origin.
function M.ClipBox(w, dp, ht, margin, lift, flat)
    margin = math.max(0.0, tonumber(margin) or 0.12)
    lift = math.max(0.0, tonumber(lift) or 0.3)
    local bw = math.max(0.05, math.min(w * 0.8, w - 2 * margin))
    local bd = math.max(0.05, math.min(dp * 0.8, dp - 2 * margin))
    if flat then return bw, bd, 0.1, lift + 0.05 end
    local bh = math.max(0.1, math.min(ht * 0.7, ht - margin) - lift)
    return bw, bd, bh, lift + bh / 2
end

-- Icons -------------------------------------------------------------------------------------------------------
-- The icon name the build menus draw for a piece (html/app.js BUILD_ICONS). An `icon` in the piece definition
-- wins; then what the piece does; then its snap kind; then words in its id; then its category's icon.
local ID_ICONS = {
    { 'window', 'window' }, { 'doorway', 'doorway' }, { 'door', 'door' }, { 'gate', 'gate' }, { 'foundation', 'foundation' },
    { 'floor', 'floor' }, { 'stairs', 'stairs' }, { 'steps', 'stairs' }, { 'column', 'pillar' }, { 'pillar', 'pillar' },
    { 'roof', 'roof' }, { 'walkway', 'walkway' }, { 'ladder', 'ladder' }, { 'mesh', 'fence' }, { 'fence', 'fence' },
    { 'barricade', 'barricade' }, { 'tyre', 'barricade' }, { 'spike', 'spikes' }, { 'tower', 'tower' }, { 'scaffold', 'scaffold' },
    { 'shelf', 'shelf' }, { 'crate', 'crate' }, { 'chair', 'chair' }, { 'table', 'table' }, { 'couch', 'couch' }, { 'bench', 'workbench' },
    { 'lamp', 'light' }, { 'light', 'light' }, { 'plating', 'plate' }, { 'gutter', 'pipe' }, { 'pipe', 'pipe' }, { 'border', 'wall' },
    { 'wall', 'wall' }, { 'pylon', 'pylon' }, { 'junction', 'junction' }, { 'generator', 'generator' },
}
local SNAP_ICONS = { foundation = 'foundation', floor = 'floor', wall = 'wall', doorway = 'doorframe', door = 'door', gate = 'gate',
                     roof = 'roof', stairs = 'stairs', walkway = 'walkway' }
local CAT_ICONS = { structure = 'house', openings = 'door', defense = 'shield', storage = 'box', power = 'power', furniture = 'bed',
                    utility = 'wrench', claim = 'flag' }

function M.PieceIcon(id, d)
    id = tostring(id or ''):lower()
    d = d or {}
    if type(d.icon) == 'string' and d.icon ~= '' then return d.icon end
    if d.flag then return 'flag' end
    if d.home then return 'lock' end
    if d.vending then return 'vending' end
    if d.generator then return 'generator' end
    if d.node then return id:find('pylon', 1, true) and 'pylon' or 'junction' end
    if d.light then return id:find('flood', 1, true) and 'floodlight' or 'light' end
    if d.respawn then
        if id:find('tent', 1, true) then return 'tent' end
        if id:find('bag', 1, true) or id:find('matress', 1, true) or id:find('mattress', 1, true) then return 'sleepbag' end
        return 'bed'
    end
    if d.rain then return 'water' end
    if d.fire then return 'campfire' end
    if d.spikes then return 'spikes' end
    if d.station then return 'workbench' end
    if d.storage then
        if id:find('shelf', 1, true) then return 'shelf' end
        if id:find('large', 1, true) or id:find('crate', 1, true) then return 'crate' end
        return 'storage'
    end
    -- the wood kit's doorway and window walls are walls with an opening, the plywood one is two posts
    if d.snap == 'doorway' and id:find('doorway', 1, true) and id ~= 'wall_doorway' then return 'doorway' end
    if id:find('window', 1, true) then return 'window' end
    if d.snap and SNAP_ICONS[d.snap] then return SNAP_ICONS[d.snap] end
    for _, pair in ipairs(ID_ICONS) do
        if id:find(pair[1], 1, true) then return pair[2] end
    end
    return CAT_ICONS[d.cat or ''] or 'house'
end

return M
