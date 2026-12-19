
-- bs_multichar - walk-to-swap state machine for the survivor screen. Pure Lua: every game call goes through the
-- `api` table, so tests/survivor_screen/lineup.lua runs it headless with stub peds and tasks (cl_lineup.lua
-- passes the real natives).
--
-- Marks: 0 is the front mark, 1..n the back marks. Each actor (one survivor's preview ped) is assigned one mark.
-- Picking survivor j swaps two assignments: j takes the front mark, whoever held it takes j's old mark. Nobody
-- else is re-tasked. A walking actor that gets a new mark is simply re-tasked, so it turns where it stands.
--
-- Passing: the two survivors of a swap walk the same line in opposite directions. Each one goes round a side
-- point (`passOffset` metres off the middle of its line, the two on opposite sides), so they pass shoulder to
-- shoulder instead of meeting head on. The side is the one with more room from the survivors standing still.
-- The one stepping back starts first; the picked one follows `staggerMs` later, so they never mirror each other.
--
-- Interactions: on a swap where both survivors start from standing, `interactions.chance` of the time they share
-- a short moment. A solo one (nod, wave, hello, "after you", a glance) plays on the upper body as they pass and
-- never slows the walk. A paired one (fist bump, high five, handshake) has both stop at their side points, which
-- are placed `dist` apart, turn to face each other, play the matched pair, and walk on. Once both are there the
-- stop lasts at most `interactions.maxMs`; a partner that does not turn up within `waitMs` cancels it. The same
-- interaction never comes twice in a row. Picking again cancels it at once.
--
-- Actor states: 'posed' (standing on its mark), 'queued' (staggered start), 'walking', 'meeting' (at the side
-- point waiting for the partner), 'interacting' (paired clip), 'turning' (arrived, facing the mark's heading).
--
-- api (required):
--   now() -> ms                         exists(ped) -> bool
--   pos(ped) -> x, y, z                 heading(ped) -> deg
--   go(ped, mark, method, via, heading) -> bool
--                                       method 'route' (a smooth curve through `via`), 'nav', 'straight' or 'final'
--                                       (the last metre: stop on the mark facing `heading`); false when refused.
--                                       `heading` is nil on a leg that does not end on the mark.
--   face(ped, heading)                  start turning to a heading
--   snap(ped, mark, heading, fade, why) place on the mark (no walk). fade = true when the screen is showing a walk
--                                       that failed: the native side fades the survivor out and back in.
--   pose(actor)                         play the actor's pose (cl_lineup decides which)
--   release(ped)                        stop the pose and any interaction, unfreeze, ready to walk
--   settle(ped)                         freeze in place once posed
-- api (optional):
--   rand() -> [0,1)                     turnStep(ped, heading)  nudge a stalled turn the rest of the way
--   speed(ped) -> m/s                   arrival waits for the walker to stop (no speed = counted as stopped)
--   gesture(actor, inter, other)        solo interaction while walking
--   pair(a, b, inter, ms) -> bool       paired interaction; false when it cannot play
--   quiet(ped)                          stop a solo gesture on a walker that is not re-tasked

LineupCore = {}
LineupCore.__index = LineupCore

local function dist2d(ax, ay, bx, by)
    local dx, dy = ax - bx, ay - by
    return math.sqrt(dx * dx + dy * dy)
end

local function angleDiff(a, b)
    local d = (a - b) % 360.0
    if d > 180.0 then d = 360.0 - d end
    return d
end

-- GTA heading (0 = +y, counter-clockwise) of the direction from a to b.
local function headingTo(ax, ay, bx, by)
    return math.deg(math.atan(-(bx - ax), by - ay)) % 360.0
end

-- Distance from point p to the segment a-b.
local function segDist(px, py, ax, ay, bx, by)
    local vx, vy = bx - ax, by - ay
    local len2 = vx * vx + vy * vy
    local t = 0.0
    if len2 > 0 then t = math.max(0.0, math.min(1.0, ((px - ax) * vx + (py - ay) * vy) / len2)) end
    return dist2d(px, py, ax + vx * t, ay + vy * t)
end

LineupCore.headingTo = headingTo
LineupCore.angleDiff = angleDiff

-- Smooth walk line from (x, y) to mark m that passes through the side point `via` halfway (a quadratic curve,
-- control point 2*via - (start + end)/2), sampled into `n` points after the start, the last one being m. A point
-- route through these has no corner at the side point, so the gait never breaks. n is clamped to 2..7 (the game
-- takes 8 route points).
function LineupCore.curve(x, y, via, m, n)
    n = math.max(2, math.min(7, math.floor(tonumber(n) or 4)))
    local cx, cy = 2 * via.x - (x + m.x) * 0.5, 2 * via.y - (y + m.y) * 0.5
    local out = {}
    for i = 1, n do
        local t = i / n
        local u = 1 - t
        out[i] = { x = u * u * x + 2 * u * t * cx + t * t * m.x, y = u * u * y + 2 * u * t * cy + t * t * m.y, z = m.z }
    end
    out[n] = { x = m.x, y = m.y, z = m.z }
    return out
end

-- cfg: Multichar.Walk (enabled, arriveRadius, maxMs, stuckMs, turnMs, navmesh, passOffset, passMinDist,
-- staggerMs, viaRadius, interactions). Missing pass/stagger/interaction keys mean off. marks[0..n] = { x, y, z, h }.
function LineupCore.new(api, cfg, marks)
    local self = setmetatable({}, LineupCore)
    self.api = api
    self.cfg = cfg or {}
    self.marks = marks or {}
    self.actors = {}      -- key -> actor
    self.occupant = {}    -- mark -> key
    self.meet = nil       -- the interaction of the current swap
    self.lastInter = nil  -- id of the last one played (never twice in a row)
    return self
end

function LineupCore:rand()
    return self.api.rand and self.api.rand() or math.random()
end

function LineupCore:markHeading(mark)
    local m = self.marks[mark]
    local h = m and m.h or 0.0
    if mark == 0 and self.frontHeading then h = self.frontHeading() end
    return h % 360.0
end

-- Adds an actor already standing on its mark (the scene builds every ped in place, no walk on open).
function LineupCore:add(key, ped, mark, data)
    local a = { key = key, ped = ped, mark = mark, state = 'posed', data = data }
    self.actors[key] = a
    self.occupant[mark] = key
    return a
end

function LineupCore:remove(key)
    local a = self.actors[key]
    if not a then return end
    if self.occupant[a.mark] == key then self.occupant[a.mark] = nil end
    self.actors[key] = nil
end

function LineupCore:front()
    local key = self.occupant[0]
    return key and self.actors[key] or nil
end

function LineupCore:moving(ped)
    for _, a in pairs(self.actors) do
        if a.ped == ped then return a.state ~= 'posed' end
    end
    return false
end

function LineupCore:busy()
    for _, a in pairs(self.actors) do
        if a.state ~= 'posed' then return true end
    end
    return false
end

-- Placed on the mark without a walk. Only 'settle' (leaving, MOTION OFF) and 'disabled' (walk off) are meant to be
-- instant; every other reason is a walk that failed while the screen shows it, so the survivor is faded.
function LineupCore:snap(a, reason)
    local api = self.api
    a.state = 'posed'
    a.snapReason = reason
    a.via, a.pairLeg, a.target, a.nearAt = nil, nil, nil, nil
    if api.exists(a.ped) then
        local fade = reason ~= 'settle' and reason ~= 'disabled'
        api.snap(a.ped, self.marks[a.mark], self:markHeading(a.mark), fade, reason)
        api.pose(a)
        api.settle(a.ped)
    end
end

-- Posed on the mark: the pose plays and the survivor is held in place.
function LineupCore:posed(a)
    a.state = 'posed'
    a.nearAt = nil
    self.api.pose(a)
    self.api.settle(a.ped)
end

-- On the mark and stopped. Already facing (the 'final' leg turns the survivor as it stops): posed at once, no
-- second turn task. Otherwise a turn on the spot to the mark's heading.
function LineupCore:arrive(a)
    a.via, a.pairLeg, a.target, a.nearAt = nil, nil, nil, nil
    local want = self:markHeading(a.mark)
    if angleDiff(self.api.heading(a.ped), want) <= 12.0 then return self:posed(a) end
    a.state = 'turning'
    a.turnAt = self.api.now()
    self.api.face(a.ped, want)
end

-- The side point for a walk from (x, y) to mark m: `off` metres to one side of the middle of the line.
-- side +1 is the walker's right. nil when the walk is too short to bother.
function LineupCore:sidePoint(x, y, m, side, off)
    local dx, dy = m.x - x, m.y - y
    local d = math.sqrt(dx * dx + dy * dy)
    if not off or off <= 0 or d < (self.cfg.passMinDist or 1.2) then return nil end
    return { x = x + dx * 0.5 + side * off * dy / d, y = y + dy * 0.5 - side * off * dx / d }
end

-- Least room left between the path (x, y) -> via -> m and every survivor standing still (not in `skip`).
function LineupCore:clearance(x, y, via, m, skip)
    local best = math.huge
    for _, o in pairs(self.actors) do
        if not skip[o] and o.state == 'posed' and self.api.exists(o.ped) then
            local ox, oy = self.api.pos(o.ped)
            best = math.min(best, segDist(ox, oy, x, y, via.x, via.y), segDist(ox, oy, via.x, via.y, m.x, m.y))
        end
    end
    return best
end

-- Picks the side for actor a walking to mark m (partner b, if any, takes the mirrored side): the one with more
-- room from the survivors standing still; the walker's right on a tie.
function LineupCore:chooseSide(a, m, off, b)
    local x, y = self.api.pos(a.ped)
    local skip = { [a] = true }
    if b then skip[b] = true end
    local r, l = self:sidePoint(x, y, m, 1, off), self:sidePoint(x, y, m, -1, off)
    if not r then return 1 end
    return self:clearance(x, y, l, m, skip) > self:clearance(x, y, r, m, skip) + 0.05 and -1 or 1
end

-- Starts the walk of a queued or routed actor. Fallback chain: route -> nav -> straight -> placed.
function LineupCore:start(a)
    local api, cfg = self.api, self.cfg
    local m = self.marks[a.mark]
    local x, y = api.pos(a.ped)
    local target = m
    if a.pairLeg then target = { x = a.via.x, y = a.via.y, z = m.z, h = m.h } end
    local chain
    if a.via and not a.pairLeg then
        chain = cfg.navmesh == false and { 'route', 'straight' } or { 'route', 'nav', 'straight' }
    else
        chain = cfg.navmesh == false and { 'straight' } or { 'nav', 'straight' }
    end
    -- A leg that ends on the mark asks the task to stop facing the mark's heading (no separate turn after it).
    local heading = (not a.pairLeg) and self:markHeading(a.mark) or nil
    local method
    for _, mth in ipairs(chain) do
        if api.go(a.ped, target, mth, mth == 'route' and a.via or nil, heading) then method = mth; break end
    end
    if not method then
        if a.pairLeg then
            -- The paired stop cannot be reached: no interaction, plain walk to the mark.
            a.pairLeg, a.via = nil, nil
            self:dropMeet()
            return self:route(a)
        end
        return self:snap(a, 'no task')
    end
    local now = api.now()
    a.state, a.method, a.target, a.nearAt = 'walking', method, target, nil
    a.startedAt, a.progressAt, a.bestDist = now, now, dist2d(x, y, target.x, target.y)
end

-- Sends an actor to its (new) mark: walks when it can, snaps when it cannot.
-- opts: via (side point), pairLeg (stop at the side point for a paired interaction), delay (ms before starting).
function LineupCore:route(a, opts)
    opts = opts or {}
    local api, cfg = self.api, self.cfg
    local m = self.marks[a.mark]
    if not m then return end
    a.via, a.pairLeg, a.target = nil, nil, nil
    if not api.exists(a.ped) then a.state = 'posed'; return end
    if cfg.enabled == false then return self:snap(a, 'disabled') end

    local x, y = api.pos(a.ped)
    local d = dist2d(x, y, m.x, m.y)
    api.release(a.ped)
    if d <= (cfg.arriveRadius or 0.3) then return self:arrive(a) end

    a.via = opts.via
    a.pairLeg = (opts.pairLeg and opts.via ~= nil) or nil
    if (opts.delay or 0) > 0 then
        a.state, a.startAt = 'queued', api.now() + opts.delay
        return
    end
    return self:start(a)
end

-- Interactions ------------------------------------------------------------------------------------------------

-- Random entry from the enabled list, never the last one played (unless it is the only one). `pairOk` false keeps
-- to solo ones.
function LineupCore:pickInteraction(pairOk)
    local I = self.cfg.interactions
    if not I or I.enabled == false or type(I.list) ~= 'table' then return nil end
    local pool, fallback = {}, {}
    for _, it in ipairs(I.list) do
        if it.enabled ~= false and (pairOk or it.kind ~= 'pair') then
            fallback[#fallback + 1] = it
            if it.id ~= self.lastInter then pool[#pool + 1] = it end
        end
    end
    if #pool == 0 then pool = fallback end
    if #pool == 0 then return nil end
    return pool[math.min(#pool, math.floor(self:rand() * #pool) + 1)]
end

-- Ends the current interaction. Actors stopped for it (not listed in `except`) walk on to their marks.
function LineupCore:dropMeet(except)
    local meet = self.meet
    self.meet = nil
    if not meet then return end
    for _, key in ipairs({ meet.a, meet.b }) do
        local x = self.actors[key]
        if x and not (except and except[key]) then
            if x.state == 'meeting' or x.state == 'interacting' or x.pairLeg then
                self:route(x)
            elseif x.state == 'walking' and self.api.quiet then
                self.api.quiet(x.ped)
            end
        end
    end
end

-- Plans the walks of a swap: a = the picked survivor (to the front), f = the one stepping back (may be nil).
function LineupCore:planSwap(a, f, bothStanding)
    local api, cfg = self.api, self.cfg
    local I = cfg.interactions
    local stagger = tonumber(cfg.staggerMs) or 0
    local off = tonumber(cfg.passOffset) or 0
    local inter
    if f and bothStanding and cfg.enabled ~= false and I and I.enabled ~= false
       and api.exists(a.ped) and api.exists(f.ped) and self:rand() < (tonumber(I.chance) or 0) then
        local ax, ay = api.pos(a.ped)
        local m = self.marks[a.mark]
        inter = self:pickInteraction(dist2d(ax, ay, m.x, m.y) >= (cfg.passMinDist or 1.2))
    end
    if inter and inter.kind == 'pair' then off = (tonumber(inter.dist) or 1.0) * 0.5 end

    local viaA, viaF
    if off > 0 and api.exists(a.ped) then
        local ma = self.marks[a.mark]
        local side = self:chooseSide(a, ma, off, f)
        local ax, ay = api.pos(a.ped)
        viaA = self:sidePoint(ax, ay, ma, side, off)
        if f and api.exists(f.ped) then
            -- f walks the same line the other way: the same side of its own walk is the other side of the line.
            local fx, fy = api.pos(f.ped)
            viaF = self:sidePoint(fx, fy, self.marks[f.mark], side, off)
        end
    end
    if inter and inter.kind == 'pair' and not (viaA and viaF) then inter = nil end
    if inter then
        self.lastInter = inter.id
        self.meet = { a = a.key, b = f.key, inter = inter, kind = inter.kind, minD = math.huge }
    end
    local pair = inter ~= nil and inter.kind == 'pair'
    if f then self:route(f, { via = viaF, pairLeg = pair }) end
    self:route(a, { via = viaA, pairLeg = pair, delay = f and stagger or 0 })
end

-- Picks survivor `key` for the front mark. Returns the keys that were re-tasked (empty when nothing moves), or
-- nil when the key has no actor and the caller must rebuild instead.
function LineupCore:select(key)
    local a = self.actors[key]
    if not a then return nil end
    if a.mark == 0 then return {} end

    local freed = a.mark
    local fkey = self.occupant[0]
    local f = fkey and self.actors[fkey] or nil
    local bothStanding = a.state == 'posed' and f ~= nil and f.state == 'posed'

    -- A new pick ends any interaction at once; whoever it held and is not re-tasked below walks on.
    local except = { [key] = true }
    if fkey ~= nil then except[fkey] = true end
    self:dropMeet(except)

    a.mark = 0
    self.occupant[0] = key
    a.data = a.data or {}
    a.data.tryPose = nil
    if f then
        f.mark = freed
        self.occupant[freed] = fkey
        f.data = f.data or {}
        f.data.tryPose = nil   -- an unsaved pose never follows a survivor off the front mark
    else
        self.occupant[freed] = nil
    end

    self:planSwap(a, f, bothStanding)
    local moved = { key }
    if f then moved[#moved + 1] = fkey end
    return moved
end

-- One step of the interaction (solo trigger, paired meeting and clip).
function LineupCore:tickMeet(now)
    local meet = self.meet
    if not meet then return end
    local A, B = self.actors[meet.a], self.actors[meet.b]
    if not A or not B or A.state == 'posed' or B.state == 'posed' then return self:dropMeet() end
    local api, I = self.api, self.cfg.interactions or {}

    if meet.kind ~= 'pair' then
        if A.state ~= 'walking' or B.state ~= 'walking' then return end
        local ax, ay = api.pos(A.ped)
        local bx, by = api.pos(B.ped)
        local d = dist2d(ax, ay, bx, by)
        -- As they come close, or the moment they start to move apart again.
        if d <= (tonumber(I.meetDist) or 1.1) or d > meet.minD + 0.15 then
            local who, other = A, B
            local w = meet.inter.who
            if w == 'front' or (w ~= 'picked' and self:rand() < 0.5) then who, other = B, A end
            if api.gesture then api.gesture(who, meet.inter, other) end
            meet.played = true
            self.meet = nil
            return
        end
        meet.minD = math.min(meet.minD, d)
        return
    end

    if A.state == 'meeting' and B.state == 'meeting' then
        meet.bothAt = meet.bothAt or now
        local faceMs = tonumber(I.faceMs) or 350
        local ok = now - meet.bothAt >= faceMs
        if not ok then
            local ax, ay = api.pos(A.ped)
            local bx, by = api.pos(B.ped)
            ok = angleDiff(api.heading(A.ped), headingTo(ax, ay, bx, by)) <= 15.0
                 and angleDiff(api.heading(B.ped), headingTo(bx, by, ax, ay)) <= 15.0
        end
        if ok then
            local ms = math.min(tonumber(meet.inter.ms) or 1150, (tonumber(I.maxMs) or 1500) - (now - meet.bothAt))
            if ms < 400 or not (api.pair and api.pair(A, B, meet.inter, ms)) then return self:dropMeet() end
            A.state, B.state = 'interacting', 'interacting'
            meet.untilAt = now + ms
        end
    elseif A.state == 'interacting' or B.state == 'interacting' then
        if now >= (meet.untilAt or 0) then return self:dropMeet() end
    elseif meet.firstAt and now - meet.firstAt >= (tonumber(I.waitMs) or 1000) then
        -- One is waiting at its side point and the other has not turned up: walk on without it.
        return self:dropMeet()
    end
end

-- The end of a walk to the mark. Two parts:
--   * `approachRadius` metres out (still walking), the route / navmesh walk hands over once to the 'final' leg: one
--     task that slows down, stops on the mark and turns to the mark's heading as it stops. The walk is never cut
--     off by a separate turn task while the feet are still moving (that cut was the shuffle on arrival).
--   * Inside `arriveRadius` the walker counts as arrived once it has stopped (speed under `stopSpeed`), or after
--     `settleMs` there in any case.
-- Returns true when the walker is inside arriveRadius (the stuck and time checks then wait for it to stop).
function LineupCore:approach(a, x, y, m, now)
    local api, cfg = self.api, self.cfg
    local d = dist2d(x, y, m.x, m.y)
    local radius = cfg.arriveRadius or 0.3
    local hand = tonumber(cfg.approachRadius) or 0
    if d > radius then
        a.nearAt = nil
        if hand > radius and d <= hand and a.method ~= 'final' and a.method ~= 'straight'
           and api.go(a.ped, m, 'final', nil, self:markHeading(a.mark)) then
            a.method, a.target = 'final', m
            a.progressAt, a.bestDist = now, d
        end
        return false
    end
    a.nearAt = a.nearAt or now
    local stopped = not api.speed or api.speed(a.ped) <= (tonumber(cfg.stopSpeed) or 0.3)
    if stopped or now - a.nearAt >= (tonumber(cfg.settleMs) or 600) then self:arrive(a) end
    return true
end

-- One step of every walk. Call every frame while busy().
function LineupCore:tick()
    local api, cfg = self.api, self.cfg
    local now = api.now()
    for _, a in pairs(self.actors) do
        if a.state ~= 'posed' then
            if not api.exists(a.ped) then
                a.state = 'posed'
            elseif a.state == 'queued' then
                if now >= a.startAt then self:start(a) end
            elseif (a.state == 'meeting' or a.state == 'interacting') and not self.meet then
                self:route(a)   -- never left standing at a side point once the interaction is gone
            elseif a.state == 'walking' then
                local m = self.marks[a.mark]
                local t = a.target or m
                local x, y = api.pos(a.ped)
                local d = dist2d(x, y, t.x, t.y)
                if a.pairLeg and d <= (cfg.viaRadius or 0.25) then
                    -- At the side point of a paired interaction: turn to the partner and wait for it.
                    local meet = self.meet
                    if meet then
                        a.state, a.meetAt = 'meeting', now
                        meet.firstAt = meet.firstAt or now
                        local other = self.actors[meet.a == a.key and meet.b or meet.a]
                        local o = other and (other.via or other.target)
                        if o then api.face(a.ped, headingTo(x, y, o.x, o.y)) end
                    else
                        self:route(a)
                    end
                elseif not a.pairLeg and self:approach(a, x, y, m, now) then
                    -- handed over to the last-metre leg, or arrived (see approach)
                elseif now - a.startedAt >= (cfg.maxMs or 6000) then
                    if a.pairLeg then self:dropMeet() else self:snap(a, 'time cap') end
                elseif d < a.bestDist - 0.08 then
                    a.bestDist, a.progressAt = d, now
                elseif now - a.progressAt >= (cfg.stuckMs or 1500) then
                    -- No progress: route -> navmesh -> straight line -> placed. A paired leg just drops the stop.
                    local nextMethod
                    if a.method == 'route' and cfg.navmesh ~= false then nextMethod = 'nav'
                    elseif a.method ~= 'straight' then nextMethod = 'straight' end
                    if a.pairLeg then
                        self:dropMeet()
                    elseif nextMethod and api.go(a.ped, m, nextMethod, nil, self:markHeading(a.mark)) then
                        a.method, a.target = nextMethod, m
                        a.progressAt, a.bestDist = now, dist2d(x, y, m.x, m.y)
                    else
                        self:snap(a, 'stuck')
                    end
                end
            elseif a.state == 'turning' then
                local want = self:markHeading(a.mark)
                local diff = angleDiff(api.heading(a.ped), want)
                local turnMs = cfg.turnMs or 900
                if diff <= 12.0 or now - a.turnAt >= turnMs then
                    self:posed(a)
                elseif now - a.turnAt >= turnMs * 0.5 and api.turnStep then
                    -- A turn task that stalls is helped round instead of ending off its heading.
                    api.turnStep(a.ped, want)
                end
            end
        end
    end
    self:tickMeet(now)
end

-- Puts every actor on its mark at once (leaving the screen, motion turned off mid-walk).
function LineupCore:settleAll()
    self.meet = nil
    for _, a in pairs(self.actors) do
        if a.state ~= 'posed' then self:snap(a, 'settle') end
    end
end
