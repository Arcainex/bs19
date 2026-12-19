-- bs_building placing: ghost preview, Rust style sockets for structure pieces, free placing for the rest.
-- One ghost glides to its spot (no recreate, no stutter), snap points show around it and hold with hysteresis,
-- the cost panel shows what you carry against what it needs, and a blocked ghost says why, in place.
-- The client only previews: the server checks everything again on place.

local S = Building.Settings
local P = Building.Pieces
local K = Building.Keys
local PM = Building.PlaceMath

local Place = { active = false }
Building.Place = Place

-- Sockets: where a ghost of piece g (id, tier) can sit relative to a placed piece r. Sizes come from the real
-- models; the geometry is Building.PlaceMath.LocalSockets (shared, tested headless).
local function socketsOf(r, gId, gTier)
    local out = {}
    local rd, gd = P[r.p], P[gId]
    if not rd or not gd or not rd.snap or not gd.snap then return out end
    local rw, rdp, rh = Building.SizeOf(r.p, r.t)
    local gw, gdp, gh = Building.SizeOf(gId, gTier)
    for _, l in ipairs(PM.LocalSockets(rd.snap, rw, rdp, rh, gd.snap, gw, gdp, gh)) do
        local s = PM.ToWorld(r, l)
        s.host = r.id
        out[#out + 1] = s
    end
    return out
end

-- Door frames near a point, for a door that has no free frame to snap into: none, all holding a door, or free.
local function doorFrames(at, range)
    local frames, free = 0, 0
    for _, r in pairs(World.pieces) do
        local rd = P[r.p]
        if rd and rd.snap == 'doorway' and math.abs(at.x - r.x) < range and math.abs(at.y - r.y) < range and math.abs(at.z - r.z) < range then
            frames = frames + 1
            local hasDoor = false
            for _, o in pairs(World.pieces) do
                local od = P[o.p]
                if od and od.snap == 'door' and PM.SameSpot(o, r, 0.4) then hasDoor = true break end
            end
            if not hasDoor then free = free + 1 end
        end
    end
    return frames, free
end

-- Free sockets near the crosshair, closest first, as { socket, distance }. Only pieces within 20 m of the
-- crosshair are read, and "is this slot taken" runs against those few instead of every streamed piece.
local function snapCandidates(gId, gTier, aim, range)
    local kind = P[gId] and P[gId].snap
    local cam = kind == 'door' and GetGameplayCamCoord()
    local near = {}
    for _, r in pairs(World.pieces) do
        local dx, dy, dz = aim.x - r.x, aim.y - r.y, aim.z - r.z
        if dx * dx + dy * dy + dz * dz < 400.0 then near[#near + 1] = r end
    end
    local function taken(s)
        for _, o in ipairs(near) do
            local od = P[o.p]
            if od and od.snap == kind and PM.SameSpot(o, s, S.placeSameSpot) then return true end
        end
        return false
    end
    local out = {}
    for _, r in ipairs(near) do
        local dx, dy, dz = aim.x - r.x, aim.y - r.y, aim.z - r.z
        if r.b ~= nil and dx * dx + dy * dy + dz * dz < 256.0
            and (not cam or (r.b and P[r.p] and P[r.p].snap == 'doorway')) then
            for _, s in ipairs(socketsOf(r, gId, gTier)) do
                local d = cam and PM.DoorDistance(cam, aim, s) or PM.SocketDistance(aim, s)
                if d < range and not taken(s) then out[#out + 1] = { socket = s, distance = d } end
            end
        end
    end
    table.sort(out, function(a, b) return a.distance < b.distance end)
    return out
end

-- (nil texture dictionary is what DrawMarker takes for no texture)
---@diagnostic disable: param-type-mismatch
-- Small arrows over the free snap points; the one the ghost holds is bigger, green and ringed on the floor.
local function drawSnapMarkers(sockets, selected)
    for _, socket in ipairs(sockets) do
        local active = PM.SameSocket(selected, socket)
        local size = active and 0.3 or 0.18
        DrawMarker(2, socket.x, socket.y, socket.z + 0.22, 0, 0, 0, 0, 180.0, 0,
            size, size, size, active and 110 or 224, active and 220 or 140,
            active and 130 or 70, active and 190 or 110, false, true, 2, false, nil, nil, false)
        if active then
            DrawMarker(25, socket.x, socket.y, socket.z + 0.03, 0, 0, 0, 0, 0, 0,
                0.55, 0.55, 0.55, 110, 220, 130, 150, false, false, 2, false, nil, nil, false)
        end
    end
end
---@diagnostic enable: param-type-mismatch

local function camDir()
    local rot = GetGameplayCamRot(2)
    local rx, rz = math.rad(rot.x), math.rad(rot.z)
    return vector3(-math.sin(rz) * math.cos(rx), math.cos(rz) * math.cos(rx), math.sin(rx))
end

-- What the crosshair hits (world and objects), ignoring the ghost. Returns point, hit, normal, entity.
local function aimPoint(ignore)
    local cam = GetGameplayCamCoord()
    local to = cam + camDir() * (S.placeDistance + 6.0)
    local h = StartExpensiveSynchronousShapeTestLosProbe(cam.x, cam.y, cam.z, to.x, to.y, to.z, 1 | 16, ignore, 4)
    local _, hit, at, normal, ent = GetShapeTestResult(h)
    if hit == 1 then return at, true, normal, ent end
    return to, false, vector3(0.0, 0.0, 1.0), 0
end

-- Ground under a point, for foundations
local function groundAt(p)
    local ok, z = GetGroundZFor_3dCoord(p.x, p.y, p.z + 2.0, false)
    if ok then return z end
    return nil
end

-- Lootable world props (bins, lockers...) from bs_interactions, read once.
local lootModels
local function loadLootModels()
    lootModels = {}
    local src = LoadResourceFile('bs_interactions', 'config/config_containers.lua')
    if not src then return end
    local env = { vector3 = vector3, pairs = pairs, ipairs = ipairs, GetHashKey = GetHashKey, joaat = joaat, tostring = tostring, table = table, math = math }
    local fn = load(src, '@containers', 't', env)
    if not fn or not pcall(fn) or type(env.Containers) ~= 'table' then return end
    for _, t in pairs(env.Containers.Types or {}) do
        for _, m in ipairs(t.models or {}) do lootModels[#lootModels + 1] = GetHashKey(m) end
    end
end

local function nearLoot(at)
    if not lootModels then loadLootModels() end
    for _, hash in ipairs(lootModels) do
        if GetClosestObjectOfType(at.x, at.y, at.z, S.lootPadding, hash, false, false, false) ~= 0 then return true end
    end
    return false
end

local function ours(ent)
    if ent == 0 then return false end
    return Building.PieceOfEntity(ent) ~= nil
end

-- Box test: does the piece cut into map geometry or a map prop? Started here and read on a later frame,
-- so the placing loop never stops to wait for it. Our own pieces never block. The box is the piece pulled in
-- by placeClipMargin on every side and lifted placeClipLift off its bottom (Building.PlaceMath.ClipBox), so
-- touching a kerb, a wall or the ground is fine and only a real overlap blocks.
local function clipStart(gId, tier, x, y, z, h, ghost)
    local d = P[gId]
    local w, dp, ht = Building.SizeOf(gId, tier)
    local bw, bd, bh, cz = PM.ClipBox(w, dp, ht, S.placeClipMargin, S.placeClipLift, d.pitch and d.pitch > 45)
    return StartShapeTestBox(x, y, z + cz, bw, bd, bh, 0.0, 0.0, h, 2, 1 | 16, ghost, 4)
end

local function hint(state) SendNUIMessage({ action = 'hint', state = state }) end

local COLORS = { ok = { 90, 230, 120 }, blocked = { 230, 70, 60 }, pending = { 235, 220, 195 } }

-- Bounding box of the ghost in the state colour
local function drawBox(ent, col)
    local mn, mx = Building.Dims(GetEntityModel(ent))
    local c = {}
    for i, v in ipairs({ { mn.x, mn.y, mn.z }, { mx.x, mn.y, mn.z }, { mx.x, mx.y, mn.z }, { mn.x, mx.y, mn.z },
                         { mn.x, mn.y, mx.z }, { mx.x, mn.y, mx.z }, { mx.x, mx.y, mx.z }, { mn.x, mx.y, mx.z } }) do
        c[i] = GetOffsetFromEntityInWorldCoords(ent, v[1], v[2], v[3])
    end
    local e = { { 1, 2 }, { 2, 3 }, { 3, 4 }, { 4, 1 }, { 5, 6 }, { 6, 7 }, { 7, 8 }, { 8, 5 }, { 1, 5 }, { 2, 6 }, { 3, 7 }, { 4, 8 } }
    for _, p in ipairs(e) do
        local a, bb = c[p[1]], c[p[2]]
        DrawLine(a.x, a.y, a.z, bb.x, bb.y, bb.z, col[1], col[2], col[3], 220)
    end
end

local function tint(ents, col)
    for _, e in ipairs(ents) do
        if SetEntityDrawOutline then
            SetEntityDrawOutline(e, true)
            SetEntityDrawOutlineColor(col[1], col[2], col[3], 200)
        end
    end
end

-- The short reason over a blocked ghost, drawn by the game (no NUI message per frame).
local function drawReason(x, y, z, text, col)
    SetDrawOrigin(x, y, z, 0)
    SetTextFont(4)
    SetTextScale(0.0, 0.36)
    SetTextCentre(true)
    SetTextOutline()
    SetTextColour(col[1], col[2], col[3], 240)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(0.0, 0.0)
    ClearDrawOrigin()
end

local function makeGhost(pieceId, tier, at)
    local hash = Building.ModelFor(pieceId, tier)
    if not Building.LoadModel(hash) then return nil end
    local list = {}
    local parts = Building.PartOffsets(pieceId, tier)
    local n = (parts and #parts) or 1
    for i = 1, n do
        local g = Building.CreatePiece(hash, at, P[pieceId])
        if not g then
            for _, obj in ipairs(list) do DeleteEntity(obj) end
            SetModelAsNoLongerNeeded(hash)
            return nil
        end
        SetEntityAlpha(g, 170, false)
        SetEntityCollision(g, false, false)
        FreezeEntityPosition(g, true)
        list[i] = g
    end
    SetModelAsNoLongerNeeded(hash)
    return list
end

local function dropGhost(list)
    for _, g in ipairs(list or {}) do
        if SetEntityDrawOutline then SetEntityDrawOutline(g, false) end
        if DoesEntityExist(g) then DeleteEntity(g) end
    end
end

local function alignGhost(list, pieceId, tier, pos, h)
    local d = P[pieceId]
    local parts = Building.PartOffsets(pieceId, tier)
    for i, g in ipairs(list) do
        local pt = parts and parts[i]
        if pt then
            local ox, oy = Building.Rotate(pt.x or 0, pt.y or 0, h)
            Building.Align(g, pos.x + ox, pos.y + oy, pos.z + (pt.z or 0), h, d.pitch)
        else
            Building.Align(g, pos.x, pos.y, pos.z, h, d.pitch)
        end
    end
end

-- Short hammer swing after an instant place
local function swing(ms, ent)
    if not ms or ms <= 0 then return end
    CreateThread(function() Building.HammerWork(nil, ms, ent, true) end)
end

local function dist3(a, b)
    local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- Controls the placing loop owns, built once instead of every frame.
local BLOCKED = { K.place, K.cancel, K.rotL, K.rotR, 16, 17, 37, 140, 141, 142, K.raise, K.lower, K.reset, 44, 81, 82, 99, 100,
                  K.npLeft, K.npRight, K.npUp, K.npDown }
local ARROWS = { K.left, K.right, K.up, K.down }

-- Place a piece. opts.bar = the bottom bar stays up and can swap the piece while placing.
function Building.StartPlacing(pieceId, opts)
    local d = P[pieceId]
    if not d then return { ok = false } end
    if Place.active then Place.want = pieceId; return { ok = true } end
    opts = opts or {}
    Place.active, Place.want, Place.bar = true, nil, opts.bar == true
    -- Each run owns a generation: a run that was stopped and replaced (F2 while placing) cleans up only its own
    -- ghost and never switches off the run that took its place.
    Place.gen = (Place.gen or 0) + 1
    local myGen = Place.gen
    local function mine() return Place.gen == myGen end
    CreateThread(function()
        local tier = Building.BaseTier(d)
        local ped = PlayerPedId()
        local ghosts = makeGhost(pieceId, tier, GetEntityCoords(ped))
        if not ghosts then
            if mine() then
                Place.active, Place.want = false, nil
                hint(nil)
                if Place.bar then Place.bar = false; TriggerEvent('bs:building:placeEnded') end
                Building.Notify('error', L('build.err.place_error'))
            end
            return
        end

        local smooth = { posRate = tonumber(S.placeSmoothing) or 22.0, rotRate = tonumber(S.placeTurnSmoothing) or 18.0 }
        local snapCfg = { acquire = S.placeSnapAcquire, release = S.placeSnapRelease, switchMargin = S.placeSnapSwitch }
        local markerMax = tonumber(S.placeSnapMarkers) or 6
        local markerRange = tonumber(S.placeSnapMarkerRange) or 4.0
        local candRange = math.max(markerRange, tonumber(S.placeSnapRelease) or 3.2) + 0.1
        local checkMs = math.max(100, tonumber(S.placeCheckMs) or 250)

        local snapOn, rotOff, lift, nudge = true, 0.0, 0.0, vector3(0.0, 0.0, 0.0)
        local pos, heading, valid = nil, 0.0, false
        local shown, shownH = nil, nil
        local held, cands, candAt, candT, candFor = nil, nil, nil, 0, nil
        local clipJob, clipT, lootT, lootAt = nil, 0, 0, nil
        -- server view of the spot: nil = not asked yet (neutral "checking"), true / false with the reason
        local lastCheck, lastPos, checkSeq, gotSeq = 0, nil, 0, 0
        local serverOk, serverErr, serverCode, checkedAt = nil, nil, nil, nil
        local costs, free, lastCost, payInstant, pool = nil, false, 0, nil, nil
        local ghostTop = select(3, Building.SizeOf(pieceId, tier))
        local pendingId, pendingHash, pendingUntil = nil, 0, 0
        local lastHintJson = nil
        local frameAt, frameT, frameN, frameFree = nil, 0, 0, 0

        local function switch(newId)
            if not P[newId] then return end
            local newTier = Building.BaseTier(P[newId])
            -- the new ghost appears where the old one is, then the old one goes: no gap, no flash at your feet
            local at = shown and vector3(shown.x, shown.y, shown.z) or GetEntityCoords(PlayerPedId())
            local fresh = makeGhost(newId, newTier, at)
            if not fresh then return end
            dropGhost(ghosts)
            ghosts = fresh
            pieceId, d, tier = newId, P[newId], newTier
            ghostTop = select(3, Building.SizeOf(pieceId, tier))
            lift, nudge = 0.0, vector3(0.0, 0.0, 0.0)
            held, cands, candAt = nil, nil, nil
            lastPos, serverOk, serverErr, serverCode, checkedAt = nil, nil, nil, nil, nil
            gotSeq = checkSeq
            costs, lastCost = nil, 0
            Place.clip, Place.loot, clipJob = false, false, nil
        end

        -- The bar and the catalogue swap pieces while you place: stream the model first, keep the old ghost meanwhile.
        local function requestSwitch(newId)
            local nd = P[newId]
            if not nd or newId == pieceId then pendingId = nil return end
            pendingId = newId
            pendingHash = Building.ModelFor(newId, Building.BaseTier(nd))
            RequestModel(pendingHash)
            pendingUntil = GetGameTimer() + 5000
        end

        -- The loop runs protected: whatever goes wrong in one piece's path, the ghost, the panel and the
        -- placing flag are always released below, so the build menu keeps working afterwards.
        local function run()
        while Place.active and mine() do
            Wait(0)
            if not Place.active or not mine() then break end
            if IsControlJustPressed(0, K.cancel) or IsDisabledControlJustPressed(0, K.cancel)
                or IsControlJustPressed(0, K.back) or IsDisabledControlJustPressed(0, K.back)
                or IsDisabledControlJustPressed(0, 200) or IsControlJustPressed(0, 200) then break end
            local now, dt = GetGameTimer(), GetFrameTime()
            if Place.want then requestSwitch(Place.want); Place.want = nil end
            if pendingId and (HasModelLoaded(pendingHash) or now > pendingUntil) then
                local id = pendingId
                pendingId = nil
                switch(id)
            end
            for _, obj in ipairs(ghosts) do
                if not DoesEntityExist(obj) then error('placement preview disappeared') end
            end
            if #ghosts == 0 then break end
            local ghost = ghosts[1]
            for _, c in ipairs(BLOCKED) do DisableControlAction(0, c, true) end
            if not Place.bar then for _, c in ipairs(ARROWS) do DisableControlAction(0, c, true) end end

            local snaps = d.snap ~= nil
            local fine = IsControlPressed(0, K.fine) or IsDisabledControlPressed(0, K.fine)
            -- quarter / half turns while sitting on a snap point, free steps otherwise (wood kit pieces can do both)
            local stepRot = PM.RotStep(d.snap, snaps and snapOn and held ~= nil, fine, S.placeRotateStep, S.placeRotateFine)
            if IsDisabledControlJustPressed(0, K.rotL) or IsDisabledControlJustPressed(0, 16) then rotOff = rotOff + stepRot end
            if IsDisabledControlJustPressed(0, K.rotR) or IsDisabledControlJustPressed(0, 17) then rotOff = rotOff - stepRot end
            -- a door only ever goes into a door frame, so its snap cannot be switched off
            if IsControlJustPressed(0, K.snap) and d.snap ~= 'door' then snapOn = not snapOn; held = nil end
            if d.snap == 'door' then snapOn = true end
            local step = fine and 0.01 or 0.05
            if IsDisabledControlPressed(0, K.raise) then lift = math.min(3.0, lift + step * 0.5) end
            if IsDisabledControlPressed(0, K.lower) then lift = math.max(-1.5, lift - step * 0.5) end
            if IsDisabledControlJustPressed(0, K.reset) then lift, nudge, rotOff = 0.0, vector3(0.0, 0.0, 0.0), 0.0 end
            local nx, ny = 0.0, 0.0
            local function pressed(c) return IsDisabledControlJustPressed(0, c) end
            if pressed(K.npLeft) or (not Place.bar and pressed(K.left)) then nx = -step end
            if pressed(K.npRight) or (not Place.bar and pressed(K.right)) then nx = step end
            if pressed(K.npUp) or (not Place.bar and pressed(K.up)) then ny = step end
            if pressed(K.npDown) or (not Place.bar and pressed(K.down)) then ny = -step end
            if nx ~= 0.0 or ny ~= 0.0 then nudge = nudge + vector3(nx, ny, 0.0) end

            local aim, hit = aimPoint(ghost)
            -- Snap: candidates refresh when the crosshair moves or every 150 ms; the choice holds with hysteresis.
            local s, markers = nil, nil
            if snaps and snapOn then
                if not candAt or candFor ~= pieceId or now - candT > 150 or #(aim - candAt) > 0.08 then
                    cands, candAt, candT, candFor = snapCandidates(pieceId, tier, aim, candRange), aim, now, pieceId
                end
                s = PM.PickSnap(cands, held, snapCfg)
                if markerMax > 0 then
                    local inRange = {}
                    for _, c in ipairs(cands or {}) do if c.distance <= markerRange then inRange[#inRange + 1] = c end end
                    markers = PM.VisibleSockets(inRange, markerMax)
                end
            end
            held = s
            local camH = GetGameplayCamRot(2).z
            local h
            if s then
                pos = vector3(s.x, s.y, s.z); h = PM.SnapHeading(s.h, rotOff, d.snap)
            else
                h = (camH + rotOff) % 360
                -- nudge is relative to where you look
                local ox, oy = Building.Rotate(nudge.x, nudge.y, camH)
                if snapOn or snaps then
                    pos = aim + vector3(ox, oy, lift)
                else
                    -- surface snap off: the piece floats at the height you set, from your feet
                    local feet = GetEntityCoords(PlayerPedId()) - vector3(0.0, 0.0, 1.0)
                    pos = vector3(aim.x + ox, aim.y + oy, feet.z + lift)
                end
            end
            heading = h
            -- The ghost glides to the target; checks and the place request always use the target itself.
            local sx, sy, sz = PM.Approach(shown, pos, dt, smooth)
            if shown then shown.x, shown.y, shown.z = sx, sy, sz else shown = { x = sx, y = sy, z = sz } end
            shownH = PM.ApproachAngle(shownH, h, dt, smooth)
            alignGhost(ghosts, pieceId, tier, vector3(sx, sy, sz), shownH)

            -- Local rules every frame (codes are build.err.* locale keys, the same ones the server uses)
            local me = GetEntityCoords(PlayerPedId())
            local whyCode, whyText = nil, nil
            local needSup = type(d.support) == 'table' and S.needSupport ~= false
            if #(me - pos) > S.placeDistance then whyCode = 'build.err.far'
            elseif d.snap == 'door' and not s then
                -- a door only goes into a door frame: say whether there is none, none free, or one to aim at
                if not frameAt or now - frameT > 300 or #(frameAt - aim) > 0.5 then
                    frameAt, frameT = aim, now
                    frameN, frameFree = doorFrames(aim, 12.0)
                end
                whyCode = frameN == 0 and 'build.err.attach' or (frameFree == 0 and 'build.err.attach_full') or 'build.err.attach_aim'
            elseif snaps and d.snap ~= 'foundation' and d.snap ~= 'gate' and needSup and not s then
                whyCode = 'build.err.support'
            elseif d.snap == 'foundation' and not s and not hit then whyCode = 'build.err.no_ground'
            elseif d.snap == 'foundation' and not s then
                local gz = groundAt(pos)
                if not gz or pos.z - gz > 1.2 then whyCode = 'build.err.no_ground' end
            end

            -- Map overlap: an async box test, read back on a later frame
            local needClip = not whyCode and not s and not d.flag and not d.home
            if clipJob then
                local status, cHit, _, _, cEnt = GetShapeTestResult(clipJob)
                if status ~= 1 then
                    Place.clip = needClip and cHit == 1 and not ours(cEnt) or false
                    clipJob = nil
                elseif now - clipT > 500 then clipJob = nil end
            end
            if not needClip then Place.clip = false
            elseif not clipJob and now - clipT > 120 then
                clipT = now
                clipJob = clipStart(pieceId, tier, pos.x, pos.y, pos.z, h, ghost)
            end
            -- Loot spots: claim kits are exempt (most enterable buildings hold a lootable prop)
            if now - lootT > 400 and (not lootAt or #(lootAt - pos) > 0.3) then
                lootT, lootAt = now, pos
                Place.loot = not d.home and nearLoot(pos) or false
            end

            -- The server's rules, a few times a second while the spot moves and every 2 s while it stands still
            if now - lastCheck > checkMs and (not lastPos or #(lastPos - pos) > 0.15 or now - lastCheck > 2000) then
                lastCheck, lastPos = now, pos
                checkSeq = checkSeq + 1
                local my, p0, id0 = checkSeq, pos, pieceId
                CreateThread(function()
                    local ok, r = pcall(BSB.Await, 'build:check', 4000, id0, Building.PlaceAt(P[id0], { x = p0.x, y = p0.y, z = p0.z }))
                    if not ok or type(r) ~= 'table' then r = nil end
                    if not mine() or pieceId ~= id0 or my <= gotSeq then return end
                    if not r then r = { ok = false, code = 'build.err.failed' } end
                    -- the newest answer always counts; an older one only while the ghost is still close to it
                    if my == checkSeq or (pos and dist3(p0, pos) < 0.6) then
                        gotSeq = my
                        serverOk, serverErr, serverCode, checkedAt = r.ok == true, r.error, r.code, p0
                    end
                end)
            end
            if now - lastCost > 2000 then
                lastCost = now
                local id0 = pieceId
                CreateThread(function()
                    local r = BSB.Await('build:costs', 4000, id0)
                    if r and r.ok and pieceId == id0 then costs, free, payInstant, pool = r.costs, r.free, r.instant, r.pool end
                end)
            end
            if not whyCode and Place.clip then whyCode = 'build.err.clip' end
            if not whyCode and Place.loot then whyCode = 'build.err.loot' end
            if not whyCode then
                if serverOk == nil or not checkedAt or dist3(checkedAt, pos) > 2.5 then whyCode = 'build.checking'
                elseif not serverOk then whyCode = serverCode or 'build.err.failed'; whyText = serverErr end
            end
            whyText = whyCode and (whyText or L(whyCode)) or nil
            local state = PM.State(whyCode)
            valid = state == 'ok'
            local col = COLORS[state]

            tint(ghosts, col)
            drawBox(ghost, col)
            if markers then drawSnapMarkers(markers, s) end
            if state == 'blocked' and S.placeReasonInWorld ~= false then
                drawReason(sx, sy, sz + (ghostTop or 1.0) + 0.35, L(PM.ShortKey(whyCode)), col)
            end
            if now - (Place.lastHint or 0) > 100 then
                Place.lastHint = now
                local tLabel = tier and L('tier.' .. tier) or nil
                local st = { label = Building.LabelOf({ p = pieceId, t = tier }), tier = tLabel, valid = valid, state = state,
                             reason = whyText, snap = snapOn, snaps = snaps, snapped = s ~= nil, costs = costs, free = free,
                             bar = Place.bar, lift = math.floor(lift * 100 + 0.5), step = stepRot,
                             pay = payInstant == nil and nil or (payInstant and 'place' or 'frame'), pool = pool }
                local js = json.encode(st)
                if js ~= lastHintJson then lastHintJson = js; hint(st) end
            end

            if IsDisabledControlJustPressed(0, K.place) then
                if state == 'pending' then
                    PlaySoundFrontend(-1, 'NAV_UP_DOWN', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
                elseif not valid then
                    Building.Notify('warn', whyText or L('build.err.failed'))
                    PlaySoundFrontend(-1, 'ERROR', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
                else
                    local res = BSB.Await('build:place', 8000, pieceId, Building.PlaceAt(d, { x = pos.x, y = pos.y, z = pos.z, h = heading }))
                    if res and res.ok then
                        PlaySoundFrontend(-1, 'PICK_UP', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
                        if d.flag then Building.Notify('success', L('build.flag_placed'))
                        elseif res.built then swing(res.swing, ghost)
                        else Building.Notify('success', L('build.frame_placed')) end
                        if d.flag or d.home then break end
                    else
                        Building.Notify('warn', res and res.error or L('build.err.failed'))
                    end
                    -- the spot (and what you carry) changed: ask again before the next one
                    gotSeq = checkSeq
                    lastPos, lastCost, serverOk, checkedAt, held, candAt = nil, 0, nil, nil, nil, nil
                end
            end
        end
        end
        local ok, err = pcall(run)
        if not ok then
            print(('^1[bs_building] placing %s stopped on an error: %s^7'):format(tostring(pieceId), tostring(err)))
            Building.Notify('error', L('build.err.place_error'))
        end
        dropGhost(ghosts)
        if not mine() then return end
        hint(nil)
        Place.clip, Place.loot = false, false
        Place.active, Place.want = false, nil
        if Place.bar then Place.bar = false; TriggerEvent('bs:building:placeEnded') end
    end)
    return { ok = true }
end
exports('StartPlacing', function(id) return Building.StartPlacing(id) end)
exports('IsPlacing', function() return Place.active end)
function Building.StopPlacing() Place.active = false end
