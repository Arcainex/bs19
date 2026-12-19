-- bs_k9 - hidden caches. Nothing about a cache leaves the server until a dog has found it for that character,
-- and then only that cache, only to that player. The loot is rolled here from bs_economy when the cache is first
-- opened (never at load time: bs_economy starts after a lot of things) and handed out through a normal
-- bs_inventory container, the same path bs_stash uses.

local C = K9
local S = C.Sniff
local state = {}       -- [cacheId] = { filledAt, openedAt }
local revealed = {}    -- [charId] = { [cacheId] = expiresAt }
local cooldown = {}    -- [charId] = { [cacheId] = untilAt }
local lastSniff = {}   -- [src] = GetGameTimer()
local opening = {}     -- [src] = { id, at }

local function err(text) return { ok = false, error = text } end
local function charOf(src) local p = exports.bs_core:GetPlayer(src); return p and p.charId or nil end
local function containerFor(id) return 'k9cache:' .. id end
local function dist2D(a, b) local dx, dy = a.x - b.x, a.y - b.y; return math.sqrt(dx * dx + dy * dy) end
local function closeTo(a, b, range) return dist2D(a, b) <= range and math.abs((a.z or 0) - (b.z or 0)) <= C.CacheHeightWindow end

local function stateOf(id)
    local s = state[id]
    if not s then s = {}; state[id] = s end
    -- Opened long enough ago: the cache has refilled and can be found again.
    if s.openedAt and os.time() - s.openedAt >= S.respawnMinutes * 60 then s.openedAt, s.filledAt = nil, nil end
    return s
end

local function revealedFor(charId, id)
    local list = revealed[charId]
    local untilAt = list and list[id]
    if untilAt and untilAt > os.time() then return true end
    if list then list[id] = nil end
    return false
end

local function onCooldown(charId, id)
    local list = cooldown[charId]
    return list and (list[id] or 0) > os.time()
end

-- Sniff: called by the owner's client every few seconds while the dog follows on foot. The search centre is the
-- dog's own server-side position, so a client cannot point it at the other side of the map.
BSB.RegisterCallback('k9:sniff', function(src)
    if not K9S.allowed(src) or not S.enabled then return { ok = true, found = false } end
    local now = GetGameTimer()
    if now - (lastSniff[src] or 0) < S.interval - 500 then return { ok = true, found = false } end
    lastSniff[src] = now
    local d = K9S.dogs[src]
    if not d or d.status ~= 'alive' or d.command ~= 'follow' or not d.ped or not DoesEntityExist(d.ped) then
        return { ok = true, found = false }
    end
    local charId = charOf(src); if not charId then return { ok = true, found = false } end
    if GetVehiclePedIsIn(GetPlayerPed(src), false) ~= 0 then return { ok = true, found = false } end
    local at = GetEntityCoords(d.ped)
    local best, bestD
    for _, c in ipairs(C.Caches) do
        local s = stateOf(c.id)
        if not s.openedAt and not revealedFor(charId, c.id) and not onCooldown(charId, c.id) and closeTo(at, c.coords, S.range) then
            local dd = dist2D(at, c.coords)
            if not bestD or dd < bestD then best, bestD = c, dd end
        end
    end
    if not best then return { ok = true, found = false } end
    revealed[charId] = revealed[charId] or {}
    revealed[charId][best.id] = os.time() + S.revealMinutes * 60
    return { ok = true, found = true, id = best.id, x = best.coords.x, y = best.coords.y, z = best.coords.z,
             expiresIn = S.revealMinutes * 60 }
end)

-- What this character already has marked (after a reconnect or a resource restart on the client).
BSB.RegisterCallback('k9:revealed', function(src)
    local charId = charOf(src)
    local out = {}
    if charId and K9S.allowed(src) then
        for id, untilAt in pairs(revealed[charId] or {}) do
            local c = C.CacheById(id)
            if c and untilAt > os.time() then
                out[#out + 1] = { id = id, x = c.coords.x, y = c.coords.y, z = c.coords.z, expiresIn = untilAt - os.time() }
            end
        end
    end
    return { ok = true, caches = out }
end)

local function fill(c)
    local cid = containerFor(c.id)
    exports.bs_inventory:RegisterContainer(cid, { size = S.size, maxWeight = S.maxWeight, label = Lp(nil, 'k9.cache_label') })
    -- Whatever was left in it from before (a restart) is cleared; a refilled cache starts fresh.
    pcall(function() exports.bs_inventory:ContainerTakeAll(cid) end)
    if GetResourceState('bs_economy') ~= 'started' then
        print(('[bs_k9] cache %s: bs_economy is not running, the cache stays empty'):format(c.id))
        return
    end
    local items = {}
    for _ = 1, 2 do
        local ok, rolled = pcall(function() return exports.bs_economy:RollLoot(c.loot) end)
        items = ok and type(rolled) == 'table' and rolled or {}
        if not ok then print(('[bs_k9] cache %s: RollLoot(%s) failed: %s'):format(c.id, tostring(c.loot), tostring(rolled))) end
        if #items > 0 then break end
    end
    for _, it in ipairs(items) do
        if type(it.item) == 'string' then exports.bs_inventory:ContainerGive(cid, it.item, math.max(1, tonumber(it.amount) or 1)) end
    end
end

local function canOpen(src, id)
    if not K9S.allowed(src) then return nil, Lp(src, 'k9.off') end
    local charId = charOf(src)
    local c = type(id) == 'string' and C.CacheById(id)
    if not charId or not c or not revealedFor(charId, id) then return nil, Lp(src, 'k9.cache_none') end
    local me = GetPlayerPed(src)
    if GetVehiclePedIsIn(me, false) ~= 0 then return nil, Lp(src, 'k9.on_foot') end
    if not closeTo(GetEntityCoords(me), c.coords, S.openRange + 1.5) then return nil, Lp(src, 'k9.too_far') end
    return c, charId
end

BSB.RegisterCallback('k9:cacheStart', function(src, id)
    local c, why = canOpen(src, id)
    if not c then return err(why) end
    opening[src] = { id = id, at = GetGameTimer() }
    return { ok = true, duration = S.openTime }
end)

BSB.RegisterCallback('k9:cacheOpen', function(src, id)
    local o = opening[src]; opening[src] = nil
    local c, charId = canOpen(src, id)
    if not c then return err(charId) end
    if not o or o.id ~= id or GetGameTimer() - o.at < S.openTime - 150 then return err(Lp(src, 'k9.failed')) end
    local s = stateOf(c.id)
    if not s.filledAt then fill(c); s.filledAt = os.time() end
    s.openedAt = s.openedAt or os.time()
    cooldown[charId] = cooldown[charId] or {}
    cooldown[charId][c.id] = os.time() + S.playerCooldownMinutes * 60
    local cid = containerFor(c.id)
    exports.bs_inventory:RegisterContainer(cid, { size = S.size, maxWeight = S.maxWeight, label = Lp(src, 'k9.cache_label') }, src)
    TriggerClientEvent('bs:inventory:openContainer', src, cid)
    return { ok = true }
end)

AddEventHandler('playerDropped', function() lastSniff[source] = nil; opening[source] = nil end)

-- /k9probe caches: distances and states, for admins only (sv_main.lua checks that before calling this).
function K9S.cacheProbe(src)
    local out = {}
    local charId = charOf(src)
    local me = GetEntityCoords(GetPlayerPed(src))
    for _, c in ipairs(C.Caches) do
        local s = stateOf(c.id)
        out[#out + 1] = { id = c.id, d = math.floor(dist2D(me, c.coords)), loot = c.loot,
            open = s.openedAt and (S.respawnMinutes * 60 - (os.time() - s.openedAt)) or false,
            revealed = charId and revealedFor(charId, c.id) or false, cooldown = charId and onCooldown(charId, c.id) or false }
    end
    table.sort(out, function(a, b) return a.d < b.d end)
    return out
end
