-- Homes: one enterable map building claimed with a door lock kit. Everything here is off unless Building.Homes.enabled.
-- The lock kit is a normal piece (it can be demolished or raided); the home record lives and dies with it.

local S = Building.Settings
local P = Building.Pieces
local H = Building.Homes
local Homes = {}      -- [id] = { id, type, owner, x, y, z, interior, radius, piece, locked, created, due }
local ready = false

local function on() return H.enabled == true and ready end
local function radiusOf(h) return tonumber(h.radius) or tonumber(H.radius) or 15.0 end
local function dist3(a, b)
    local dx, dy, dz = a.x - b.x, a.y - b.y, (a.z or 0) - (b.z or 0)
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end
local function squadOf(src)
    if GetResourceState('bs_factions') ~= 'started' then return nil end
    local ok, s = pcall(function() return exports.bs_factions:GetSquad(tonumber(src)) end)
    return ok and type(s) == 'table' and s.id ~= nil and s or nil
end
local function sync() TriggerClientEvent('bs:building:homes', -1) end

local function homeAt(at)
    if not on() or type(at) ~= 'table' or not at.x then return nil end
    for _, h in pairs(Homes) do
        if dist3(at, h) <= radiusOf(h) then return h end
    end
    return nil
end

local function isMember(src, h)
    if not src or not h then return false end
    local key
    if h.type == 'squad' then
        local sq = squadOf(src); key = sq and sq.id
    elseif h.type == 'faction' then
        key = Building.FactionOf(src)
    else
        key = Building.CharOf(src)
    end
    return key ~= nil and tostring(key) == h.owner
end

local function countOf(kind, owner)
    local n = 0
    owner = tostring(owner)
    for _, h in pairs(Homes) do if h.type == kind and h.owner == owner then n = n + 1 end end
    return n
end

local function pieceCount(h)
    local n = 0
    for _, r in ipairs(Store.near(h.x, h.y, h.z, radiusOf(h) + 5.0)) do
        local d = P[r.piece]
        if r.data and r.data.home == h.id and not (d and d.home) then n = n + 1 end
    end
    return n
end

function Building.HomeById(id) return on() and Homes[tonumber(id) or -1] or nil end
function Building.HomeOfPiece(r) return r and r.data and r.data.home and Building.HomeById(r.data.home) or nil end
function Building.HomeMember(src, h) return isMember(src, h) end
function Building.HomePieces(h) return pieceCount(h) end
function Building.HomePieceCap() return math.max(1, tonumber(H.pieceCap) or 60) end
function Building.FactionHomes(fac) return (on() and fac ~= nil) and countOf('faction', fac) or 0 end

-- Home covering this point and whether src belongs to it.
function Building.HomeRights(src, at)
    local h = homeAt(at)
    if not h then return nil, false end
    return h, isMember(src, h)
end

-- Pieces placed inside a home are shared with the group that owns it. The lock itself is for the squad
-- leader or a faction rank with the permission.
function Building.HomeShares(src, r, perm)
    local h = Building.HomeOfPiece(r)
    if not h or h.type == 'personal' or not isMember(src, h) then return false end
    local d = P[r.piece]
    if h.type == 'squad' then
        if d and d.home then local sq = squadOf(src); return sq ~= nil and sq.isLeader == true end
        return true
    end
    if d and d.home then return Building.Can(src, perm or 'demolish') end
    return perm == nil or Building.Can(src, perm)
end

-- Marks a freshly placed piece as part of the home it stands in.
function Building.HomeTag(src, r)
    if not src or not on() or not r or not r.data then return end
    local d = P[r.piece]
    if d and d.home then return end
    local h = homeAt(r)
    if h and isMember(src, h) then r.data.home = h.id; Store.save(r, true) end
end

-- Catalogue: which claim kits this player gets to see.
function Building.HomeListed(src, d, fac)
    if not on() then return false end
    if d.home == 'squad' then return squadOf(src) ~= nil end
    if d.home == 'faction' then return fac ~= nil end
    return true
end

local function outpostCap(fac)
    local ok, v = pcall(function() return exports.bs_faction_bases:IsVanilla(fac) end)
    if ok and v == true then return 1 end
    return tonumber(S.maxOutposts) or 2
end

-- at = { x, y, z, int, door }. int and door come from the client: the server cannot see map interiors.
function Building.HomeCanClaim(src, d, at)
    if not on() then return 'build.err.unknown' end
    local me = Building.CharOf(src)
    if not me then return 'build.err.failed' end
    local kind, key = d.home, nil
    if kind == 'squad' then
        local sq = squadOf(src)
        if not sq then return 'build.err.home_no_squad' end
        if not sq.isLeader then return 'build.err.home_squad_leader' end
        key = sq.id
    elseif kind == 'faction' then
        key = Building.FactionOf(src)
        if not key then return 'build.err.no_faction' end
        if not Building.Can(src, 'build') or Building.Sanctioned(src) then return 'build.err.no_perm' end
    else
        kind, key = 'personal', me
    end
    if Building.InSafeZone(at) then return 'build.err.safezone' end
    local zoneErr = Building.ZoneError(at)
    if zoneErr then return zoneErr end
    if Building.ClaimAt(at) then return 'build.err.home_in_flag' end
    local mine = tonumber(H.radius) or 15.0
    for _, h in pairs(Homes) do
        if dist3(at, h) < radiusOf(h) + mine then return 'build.err.home_overlap' end
    end
    if (tonumber(at.int) or 0) == 0 and at.door ~= true then return 'build.err.home_not_building' end
    if kind == 'personal' then
        if countOf(kind, key) >= (tonumber(H.maxPersonal) or 1) then return 'build.err.home_limit' end
    elseif kind == 'squad' then
        if countOf(kind, key) >= (tonumber(H.maxPerSquad) or 1) then return 'build.err.home_limit' end
    else
        local n = countOf(kind, key)
        for _, f in ipairs(Building.Flags(key)) do if f.kind ~= 'safezone' then n = n + 1 end end
        if n >= outpostCap(key) then return 'build.err.home_limit' end
    end
    return nil, kind, key
end

function Building.HomePlace(src, pieceId, pos, heading, free)
    local d = P[pieceId]
    local e, kind, key = Building.HomeCanClaim(src, d, pos)
    if e then return Building.Err(src, e) end
    local item = H.lockItem or 'home_lock_kit'
    local paid = false
    if not free or Building.Count(src, item) > 0 then
        local ok, took = pcall(function() return exports.bs_inventory:RemoveItem(src, item, 1) end)
        if not ok or not took then return Building.Err(src, 'build.err.home_need_kit') end
        paid = true
    end
    local me = Building.CharOf(src)
    local r = Building.InsertBuilt(src, pieceId, { x = pos.x, y = pos.y, z = pos.z }, heading, kind == 'faction' and key or nil, me, 'home')
    if not r then
        if paid then Building.Give(src, item, 1) end
        return Building.Err(src, 'build.err.failed')
    end
    local now = os.time()
    local days = tonumber(H.upkeepDays) or 0
    local due = days > 0 and now + math.floor(days * 86400) or 0
    local radius = tonumber(H.radius) or 15.0
    local locked = H.lockDefault ~= false
    local id = exports.oxmysql:insert_async(
        'INSERT INTO `bs_build_homes` (`owner_type`,`owner_id`,`x`,`y`,`z`,`interior`,`radius`,`piece_id`,`locked`,`created_at`,`upkeep_due`) VALUES (?,?,?,?,?,?,?,?,?,?,?)',
        { kind, tostring(key), pos.x, pos.y, pos.z, tonumber(pos.int) or 0, radius, r.id, locked and 1 or 0, now, due })
    if not id then
        Store.remove(r, 'admin')
        if paid then Building.Give(src, item, 1) end
        return Building.Err(src, 'build.err.failed')
    end
    Homes[id] = { id = id, type = kind, owner = tostring(key), x = pos.x, y = pos.y, z = pos.z, interior = tonumber(pos.int) or 0,
                  radius = radius, piece = r.id, locked = locked, created = now, due = due }
    r.data.home = id
    Store.save(r, true)
    Store.push(r)
    Store.log(src, 'home', ('claimed %s home #%d for %s'):format(kind, id, tostring(key)), pos)
    Building.NotifyKey(src, 'success', 'build.home_claimed')
    sync()
    return { ok = true, id = r.id, built = true, swing = S.placeHammerMs, home = id }
end

local function tellMembers(h, kind, key)
    for _, pid in ipairs(GetPlayers()) do
        pid = tonumber(pid)
        if isMember(pid, h) then Building.NotifyKey(pid, kind, key) end
    end
end

-- how: 'piece' (the lock was demolished or destroyed) or 'upkeep' (not paid: pieces are abandoned and decay).
local function drop(h, how)
    if not Homes[h.id] then return end
    if how == 'upkeep' then tellMembers(h, 'warn', 'build.home_lapsed') end
    Homes[h.id] = nil
    Store.x('DELETE FROM `bs_build_homes` WHERE `id` = ?', { h.id })
    local now = os.time()
    local hours = math.max(1, tonumber(S.abandonDecayHours) or 24)
    local n = 0
    for _, r in ipairs(Store.near(h.x, h.y, h.z, radiusOf(h) + 5.0)) do
        if r.data and r.data.home == h.id and Store.pieces[r.id] then
            local d = P[r.piece]
            if d and d.home then
                if how ~= 'piece' then Store.remove(r, 'decay') end
            else
                r.data.home = nil
                if how == 'upkeep' then
                    r.data.ab = { at = now, ends = now + hours * 3600, hp = r.health }
                    r.data.sleeper = nil
                    if d and d.generator then r.data.on = false end
                end
                n = n + 1
                Store.save(r, true)
                Store.push(r)
            end
        end
    end
    Building.PowerDirty()
    Store.log(nil, 'home', ('%s home #%d of %s ended (%s), %d pieces'):format(h.type, h.id, h.owner, how, n), h)
    sync()
end

AddEventHandler('bs:building:pieceRemoved', function(id, piece)
    local d = P[piece]
    if not d or not d.home then return end
    for _, h in pairs(Homes) do
        if h.piece == id then drop(h, 'piece') break end
    end
end)

-- Upkeep comes out of the storage boxes that were placed inside the home.
local function payUpkeep(h)
    local cost = type(H.upkeepCost) == 'table' and H.upkeepCost or {}
    if #cost == 0 then return true end
    local boxes = {}
    for _, r in ipairs(Store.near(h.x, h.y, h.z, radiusOf(h) + 5.0)) do
        local d = P[r.piece]
        if r.built and d and d.storage and not d.vending and r.data and r.data.home == h.id then
            local cid = 'build:' .. r.id
            pcall(function()
                exports.bs_inventory:RegisterContainer(cid, { width = d.storage.w, height = d.storage.h, maxWeight = d.storage.weight, label = L('piece.' .. r.piece) })
            end)
            boxes[#boxes + 1] = cid
        end
    end
    local function have(item)
        local n = 0
        for _, cid in ipairs(boxes) do
            local ok, c = pcall(function() return exports.bs_inventory:ContainerCount(cid, item) end)
            n = n + (ok and tonumber(c) or 0)
        end
        return n
    end
    for _, c in ipairs(cost) do if have(c.item) < (tonumber(c.amount) or 0) then return false end end
    for _, c in ipairs(cost) do
        local left = tonumber(c.amount) or 0
        for _, cid in ipairs(boxes) do
            if left <= 0 then break end
            local ok, n = pcall(function() return exports.bs_inventory:ContainerCount(cid, c.item) end)
            local want = math.min(left, ok and tonumber(n) or 0)
            if want > 0 then
                local okr, res = pcall(function() return exports.bs_inventory:ContainerRemove(cid, c.item, want) end)
                if okr and res then left = left - want end
            end
        end
    end
    return true
end

CreateThread(function()
    while not Store.ready do Wait(500) end
    Store.x([[CREATE TABLE IF NOT EXISTS `bs_build_homes` (
        `id` INT NOT NULL AUTO_INCREMENT,
        `owner_type` VARCHAR(16) NOT NULL,
        `owner_id` VARCHAR(64) NOT NULL,
        `x` DOUBLE NOT NULL, `y` DOUBLE NOT NULL, `z` DOUBLE NOT NULL,
        `interior` INT NOT NULL DEFAULT 0,
        `radius` FLOAT NOT NULL DEFAULT 15,
        `piece_id` INT NULL,
        `locked` TINYINT NOT NULL DEFAULT 1,
        `created_at` INT NOT NULL DEFAULT 0,
        `upkeep_due` INT NOT NULL DEFAULT 0,
        PRIMARY KEY (`id`),
        KEY `owner` (`owner_type`, `owner_id`)
    )]])
    for _, row in ipairs(Store.q('SELECT * FROM `bs_build_homes`')) do
        Homes[row.id] = { id = row.id, type = row.owner_type, owner = tostring(row.owner_id), x = row.x, y = row.y, z = row.z,
                          interior = row.interior, radius = row.radius, piece = row.piece_id,
                          locked = row.locked == 1 or row.locked == true, created = row.created_at, due = row.upkeep_due }
    end
    ready = true
    -- a home whose lock is gone (removed while the feature was off) ends here
    local gone = {}
    for _, h in pairs(Homes) do if not h.piece or not Store.pieces[h.piece] then gone[#gone + 1] = h end end
    for _, h in ipairs(gone) do drop(h, 'piece') end
    sync()
    while true do
        Wait(300000)
        if on() then
            local now = os.time()
            local days = tonumber(H.upkeepDays) or 0
            local list = {}
            for _, h in pairs(Homes) do list[#list + 1] = h end
            for _, h in ipairs(list) do
                if days <= 0 then
                    -- upkeep switched off
                elseif (tonumber(h.due) or 0) <= 0 then
                    h.due = now + math.floor(days * 86400)
                    Store.x('UPDATE `bs_build_homes` SET `upkeep_due` = ? WHERE `id` = ?', { h.due, h.id })
                elseif h.due <= now then
                    if payUpkeep(h) then
                        h.due = math.max(h.due, now - math.floor(days * 86400)) + math.floor(days * 86400)
                        Store.x('UPDATE `bs_build_homes` SET `upkeep_due` = ? WHERE `id` = ?', { h.due, h.id })
                        tellMembers(h, 'info', 'build.home_upkeep_paid')
                    else
                        drop(h, 'upkeep')
                    end
                end
            end
        end
    end
end)

-- Positions only: the client needs them to hold the doors shut. No owner names leave the server.
BSB.RegisterCallback('build:homes', function(src)
    local out = {}
    if on() then
        for _, h in pairs(Homes) do
            out[#out + 1] = { id = h.id, x = h.x, y = h.y, z = h.z, r = radiusOf(h), l = h.locked == true, m = isMember(src, h) }
        end
    end
    return { ok = true, homes = out }
end)

-- Owners lock and unlock the building's doors from the lock itself.
BSB.RegisterCallback('build:home:lock', function(src, id)
    local r = Store.pieces[tonumber(id) or -1]
    local h = Building.HomeOfPiece(r)
    if not h or not P[r.piece] or not P[r.piece].home then return { ok = false } end
    if not isMember(src, h) then return Building.Err(src, 'build.err.no_perm') end
    if not Building.Near(src, r, 4.0) then return Building.Err(src, 'build.err.far') end
    h.locked = not h.locked
    Store.x('UPDATE `bs_build_homes` SET `locked` = ? WHERE `id` = ?', { h.locked and 1 or 0, h.id })
    Building.NotifyKey(src, 'info', h.locked and 'build.home_locked' or 'build.home_unlocked')
    sync()
    return { ok = true, locked = h.locked }
end)

-- Home id at these coords, or nil. For other systems (walker spawning and pathing) to ask.
exports('IsInsideHome', function(coords, y, z)
    local at
    if type(coords) == 'number' then at = { x = coords, y = tonumber(y), z = tonumber(z) }
    elseif coords ~= nil then
        local ok, v = pcall(function() return { x = coords.x, y = coords.y, z = coords.z } end)
        at = ok and v or nil
    end
    if not at or not tonumber(at.x) or not tonumber(at.y) then return nil end
    at.z = tonumber(at.z) or 0.0
    local h = homeAt(at)
    return h and h.id or nil
end)

-- { id, type, locked, radius } of a home, nil when unknown.
exports('GetHome', function(id)
    local h = Building.HomeById(id)
    return h and { id = h.id, type = h.type, x = h.x, y = h.y, z = h.z, radius = radiusOf(h), locked = h.locked == true, interior = h.interior } or nil
end)
