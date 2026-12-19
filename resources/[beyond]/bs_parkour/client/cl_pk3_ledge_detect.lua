-- Ledge reading for the hang, shimmy, wall grab and wall run. Pure geometry: every function takes the ray it
-- casts as an argument (ray(a, b) -> hitPos, hitNormal or nil), so tests/parkour_wallgrab can run it against a
-- fake world. Nothing here touches the ped or calls a native at load time.

Ledge = {}

local function cfg() return (Parkour.Pk3 or {}).Ledge or {} end
Ledge.Cfg = cfg

local function dot2(a, b) return a.x * b.x + a.y * b.y end
local function flat(v)
    local l = math.sqrt(v.x * v.x + v.y * v.y)
    if l < 0.001 then return vector3(0.0, 1.0, 0.0) end
    return vector3(v.x / l, v.y / l, 0.0)
end
local function heading(dir)
    -- same convention as GetHeadingFromVector_2d: 0 = north (+y), counter-clockwise
    return (math.deg(math.atan(-dir.x, dir.y)) + 360.0) % 360.0
end
Ledge.Dot2, Ledge.Flat, Ledge.Heading = dot2, flat, heading

-- Right-hand side of a body facing `face` (flat): x = right in the ped's own frame
local function rightOf(face) return vector3(face.y, -face.x, 0.0) end
Ledge.RightOf = rightOf

-- Reads a hangable ledge in front of `origin` (the ped origin, about 1 m above the feet) along `fwd`.
-- band = { faceHeights = {..}, reach, minUp, maxUp }: the face is looked for at those heights above the origin,
-- and the top of the ledge must be between origin.z + minUp and origin.z + maxUp.
-- Returns L = { edge, normal, top, anchor, heading, stand, dist } or nil, reason.
--   edge    point on the lip (top of the face) straight ahead
--   normal  flat, out of the face
--   anchor  where the ped origin hangs: hangOff out from the face, hangDrop under the top
--   stand   standing spot on top for the climb up, nil if there is no room
function Ledge.Find(origin, fwd, band, ray)
    local C = cfg()
    fwd = flat(fwd)
    local reach = band.reach or C.reach or 0.95
    -- 1) the face
    local face, n, dist
    for _, h in ipairs(band.faceHeights or { 0.2, 0.6 }) do
        local a = vector3(origin.x, origin.y, origin.z + h)
        local p, nn = ray(a, a + fwd * reach)
        if p and nn and math.abs(nn.z) < 0.55 then
            local d = dot2(p - a, fwd)
            if not dist or d < dist then face, n, dist = p, nn, d end
        end
    end
    if not face then return nil, 'no face' end
    n = flat(n)
    if dot2(fwd, n) > -0.5 then return nil, 'not facing' end
    local faceXY = vector3(face.x, face.y, 0.0)

    -- 2) the top: first surface from above, just behind the face
    local hiZ = origin.z + (band.maxUp or 1.5) + 0.4
    local loZ = origin.z + (band.minUp or 0.4) - 0.2
    local top
    for _, depth in ipairs({ 0.12, 0.25 }) do
        local at = faceXY - n * depth
        local p, nn = ray(vector3(at.x, at.y, hiZ), vector3(at.x, at.y, loZ))
        if p and nn and nn.z > 0.7 then
            if not top or p.z > top then top = p.z end
        elseif p then
            return nil, 'no flat top'          -- a slope or a ceiling: nothing to hold
        end
    end
    if not top then return nil, 'no top' end
    if top > origin.z + (band.maxUp or 1.5) then return nil, 'too high' end
    if top < origin.z + (band.minUp or 0.4) then return nil, 'too low' end

    -- 3) the lip: the face must go right up to the top (not a top far behind, like a sloped roof)
    local lipA = vector3(origin.x, origin.y, top - 0.15)
    local lip = ray(lipA, lipA + fwd * (reach + 0.35))
    if not lip then return nil, 'no lip' end
    local edge = vector3(lip.x, lip.y, top)
    -- room for the hands: nothing just over the lip
    local handA = vector3(edge.x + n.x * 0.3, edge.y + n.y * 0.3, top + 0.12)
    if ray(handA, vector3(edge.x - n.x * 0.15, edge.y - n.y * 0.15, top + 0.12)) then return nil, 'no hand room' end

    -- 4) where the body hangs, and the ground under it (feet too close to it = a climb, not a hang)
    local hangOff, hangDrop = C.hangOff or 0.34, C.hangDrop or 1.05
    local anchor = vector3(edge.x + n.x * hangOff, edge.y + n.y * hangOff, top - hangDrop)
    local g = ray(vector3(anchor.x, anchor.y, top - 0.3), vector3(anchor.x, anchor.y, anchor.z - 2.5))
    if g and g.z > anchor.z - (C.groundClear or 0.95) then return nil, 'ground under the hang' end

    -- 5) standing spot on top, with headroom
    local stand
    local sd = C.standDepth or 0.45
    local sa = vector3(edge.x - n.x * sd, edge.y - n.y * sd, 0.0)
    local sp, sn = ray(vector3(sa.x, sa.y, top + 1.0), vector3(sa.x, sa.y, top - 0.3))
    if sp and sn and sn.z > 0.7 and math.abs(sp.z - top) < 0.3
       and not ray(vector3(sp.x, sp.y, sp.z + 0.1), vector3(sp.x, sp.y, sp.z + 1.8)) then
        stand = vector3(sp.x, sp.y, sp.z)
        -- a ray that starts inside a wall does not see it, so also look across the top from the lip at
        -- knee and chest height: a wall standing on the top means there is no room to climb onto it
        for _, h in ipairs({ 0.5, 1.3 }) do
            local a = vector3(edge.x + n.x * 0.1, edge.y + n.y * 0.1, top + h)
            if ray(a, vector3(sa.x - n.x * 0.3, sa.y - n.y * 0.3, top + h)) then stand = nil break end
        end
    end

    return {
        edge = edge, normal = n, top = top, anchor = anchor, heading = heading(-n),
        stand = stand, dist = dist,
    }
end

-- The band used to read the ledge again from a hang position (shimmy) or to grab from the air
function Ledge.HangBand()
    local C = cfg()
    local d = C.hangDrop or 1.05
    return { faceHeights = { d - 0.25, d - 0.5 }, reach = (C.hangOff or 0.34) + 0.55, minUp = d - 0.3, maxUp = d + 0.3 }
end

function Ledge.AirBand()
    local C = cfg()
    return { faceHeights = { 0.25, 0.7, 1.1 }, reach = C.reach or 0.95, minUp = C.airMinUp or 0.45, maxUp = C.airMaxUp or 1.55 }
end

-- Wall grab: a wall whose top is above what the climbs take (climbHigh, from the ground) and at most hangMax.
-- feetOff = how far the origin is above the ground at the jump (about 1 m).
function Ledge.WallBand(feetOff, climbHigh, hangMax)
    local C = cfg()
    return { faceHeights = { -0.3, 0.3, 0.9 }, reach = C.grabReach or 1.7,
             minUp = climbHigh - feetOff, maxUp = hangMax - feetOff }
end

-- Wall run: a wall beside the body, running along it. Returns { side = 1 right / -1 left, normal, tangent, hit }
-- or nil, reason. Needs the wall at waist and head height, and still there a stride ahead.
function Ledge.SideWall(origin, fwd, ray)
    local C = cfg()
    fwd = flat(fwd)
    local right = rightOf(fwd)
    local reach = C.wallRunReach or 1.1
    local best, why
    for _, side in ipairs({ 1, -1 }) do
        local dir = right * side
        local a = vector3(origin.x, origin.y, origin.z + 0.2)
        local p, nn = ray(a, a + dir * reach)
        if not p or not nn or math.abs(nn.z) > 0.3 then why = why or 'no wall'
        else
            local n = flat(nn)
            if math.abs(dot2(fwd, n)) > (C.wallRunParallel or 0.5) then why = 'not along the wall'
            else
                local hi = vector3(origin.x, origin.y, origin.z + 1.0)
                local ahead = a + fwd * 1.2
                local hp = ray(hi, hi + dir * (reach + 0.2))
                local ap, an = ray(ahead, ahead + dir * (reach + 0.4))
                if not hp then why = 'wall too low'
                elseif not ap or not an or dot2(flat(an), n) < 0.85 then why = 'wall ends'
                else
                    local d = dot2(p - a, dir)
                    if not best or d < best.dist then
                        local t = flat(fwd - n * dot2(fwd, n))
                        best = { side = side, normal = n, tangent = t, hit = p, dist = d }
                    end
                end
            end
        end
    end
    if best then return best end
    return nil, why or 'no wall'
end

-- One shimmy step: where the ledge continues `step` metres to the side (dir = 1 right, -1 left, as seen
-- by the hanging ped). nil, reason at an inside corner, an outside corner, the end of the ledge or a step.
function Ledge.Follow(L, dir, step, ray)
    local C = cfg()
    local face = vector3(-L.normal.x, -L.normal.y, 0.0)
    local side = rightOf(face) * dir
    -- a wall beside the body: inside corner
    local body = vector3(L.anchor.x, L.anchor.y, L.anchor.z + 0.5)
    if ray(body, body + side * (step + (C.sideRoom or 0.3))) then return nil, 'corner' end
    local o = L.anchor + side * step
    local nl, why = Ledge.Find(vector3(o.x, o.y, L.anchor.z), face, Ledge.HangBand(), ray)
    if not nl then return nil, why == 'no face' and 'end' or why end
    if math.abs(nl.top - L.top) > (C.maxStepZ or 0.25) then return nil, 'step' end
    if dot2(nl.normal, L.normal) < math.cos(math.rad(C.maxTurnDeg or 35)) then return nil, 'corner' end
    return nl
end
