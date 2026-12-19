-- bs_zombies - phase 2b server: automatic takedowns on a killing melee blow, the owner forward of a two-clip
-- takedown, and the crawler stomp. The shove is in sv_melee_react.lua.
-- Automatic takedown: bs:z:dmg (sv_registry.lua) calls ZTakedown.TryAuto when a melee hit would kill. If the
-- checks pass, the death is held (the walker keeps its hp), the attacker is told to play the takedown
-- (bs:z:autoTakedown id token) and the kill lands when the clip reaches the blow (bs:z:hit 'execution' + token),
-- when the client cannot play it (bs:z:autoTakedownSkip), or after autoTimeoutMs, whichever comes first.
-- The walker is dead either way: the client only chooses when it falls, never whether.

ZTakedown = {}

local function M() return Zombies.Melee or {} end

local pending = {}   -- [walker id] = { src, token, weapon, untilAt }
local lastAuto = {}  -- [src] = GetGameTimer() of the last automatic takedown
local seq = 0

local function debugFor(src) return Registry.meleeDebug ~= nil and Registry.meleeDebug[src] == true end
local function tell(src, want, id, what, verdict)
    if want then TriggerClientEvent('bs:z:takedownDbg', src, id, what, verdict) end
end

local function liveXY(record)
    if record.ent and DoesEntityExist(record.ent) then
        local p = GetEntityCoords(record.ent)
        return p.x, p.y
    end
    return record.x or 0.0, record.y or 0.0
end

-- Walkers other than this one hunting near the player
local function crowd(at, id)
    local r = tonumber(M().autoCrowdRadius) or 2.5
    local n = 0
    for oid, rec in pairs(Registry.zombies) do
        if oid ~= id and not rec.dead and (rec.state == 'hunting' or rec.state == 'hunt' or rec.state == 'grab') then
            local x, y = liveXY(rec)
            if (x - at.x) ^ 2 + (y - at.y) ^ 2 <= r * r then n = n + 1 end
        end
    end
    return n
end

local function kill(id, p, why)
    local record = Registry.zombies[id]
    if not record or record.dead then return end
    Registry.ApplyHit(p.src, id, record, math.max(1, record.hp or 1), true, p.weapon)
    tell(p.src, debugFor(p.src), id, 'auto takedown', 'kill (' .. why .. ')')
end

--- Called by bs:z:dmg on a killing melee blow. Returns true when the death is now held for a takedown.
function ZTakedown.TryAuto(src, id, record, weapon)
    local cfg = M()
    if cfg.autoTakedown == false or not (Zombies.Execute and Zombies.Execute.enabled) then return false end
    local now = GetGameTimer()
    local def = (Zombies.Types or {})[record.typeId or 'walker'] or {}
    local why
    local sped = GetPlayerPed(src)
    if now < (lastAuto[src] or -1e9) + math.max(0, tonumber(cfg.autoCooldownMs) or 4000) then why = 'cooldown'
    elseif pending[id] then why = 'already pending'
    elseif record.crawler or def.crawls then why = 'crawler'
    elseif (cfg.autoSkipTypes or {})[record.typeId or ''] then why = 'type ' .. tostring(record.typeId)
    elseif record.grabBy or record.state == 'grab' then why = 'grabbing'
    elseif Player(src).state.bsDowned then why = 'player downed'
    elseif not sped or sped == 0 or GetVehiclePedIsIn(sped, false) ~= 0 then why = 'player not on foot'
    else
        local n = crowd(GetEntityCoords(sped), id)
        if n > math.max(0, math.floor(tonumber(cfg.autoCrowdMax) or 0)) then why = ('crowd %d'):format(n)
        elseif math.random() > (tonumber(cfg.autoChance) or 0.85) then why = 'chance' end
    end
    if why then
        tell(src, debugFor(src), id, 'auto takedown', 'normal death: ' .. why)
        return false
    end
    seq = seq + 1
    local token = seq
    local timeout = math.max(1500, math.floor(tonumber(cfg.autoTimeoutMs) or 5000))
    pending[id] = { src = src, token = token, weapon = weapon, untilAt = now + timeout }
    lastAuto[src] = now
    TriggerClientEvent('bs:z:autoTakedown', src, id, token)
    tell(src, debugFor(src), id, 'auto takedown', 'held for takedown token ' .. token)
    SetTimeout(timeout, function()
        local p = pending[id]
        if p and p.token == token then
            pending[id] = nil
            kill(id, p, 'timeout')
        end
    end)
    return true
end

--- Is a takedown holding this walker's death?
function ZTakedown.Pending(id)
    local p = pending[id]
    return p ~= nil and p.untilAt > GetGameTimer()
end

--- The blow of an automatic takedown landed (bs:z:hit 'execution' with its token). True when the token was ours.
function ZTakedown.Land(src, id, token, wantDbg)
    local p = pending[id]
    if not p or p.src ~= src or p.token ~= tonumber(token) then return false end
    pending[id] = nil
    kill(id, p, 'blow')
    tell(src, wantDbg, id, 'auto takedown', 'ok kill at the blow')
    return true
end

RegisterNetEvent('bs:z:autoTakedownSkip', function(id, token, why)
    local src = source
    id = tonumber(id)
    if not id then return end
    local p = pending[id]
    if not p or p.src ~= src or p.token ~= tonumber(token) then return end
    pending[id] = nil
    kill(id, p, 'client skipped: ' .. tostring(why):sub(1, 40))
end)

-- Two-clip takedown on a walker someone else owns: the attacker asks, the owner plays the walker's half

local allowedVictim = {}
local function buildAllowed()
    allowedVictim = {}
    for _, set in pairs((Zombies.Execute or {}).pairs or {}) do
        for _, list in pairs(set) do
            for _, p in ipairs(list) do
                if p.dict and p.victim then allowedVictim[p.dict .. '|' .. p.victim] = true end
            end
        end
    end
end
buildAllowed()
AddEventHandler('bs_config:changed:' .. GetCurrentResourceName(), buildAllowed)

local fwdGate = {}
RegisterNetEvent('bs:z:pairVictim', function(id, dict, clip, ox, oy, oz, h, length, token)
    local src = source
    id = tonumber(id)
    if not id or type(dict) ~= 'string' or type(clip) ~= 'string' or not allowedVictim[dict .. '|' .. clip] then return end
    local now = GetGameTimer()
    if (fwdGate[src] or 0) > now then return end
    fwdGate[src] = now + 500
    local p = pending[id]
    local allowed = (p and p.src == src and p.token == tonumber(token)) or Registry.TakedownPending(src, id)
    if not allowed then return end
    local record = Registry.TakedownCheck(src, id, 'execution')
    local live = record and record.ent
    if not live or not DoesEntityExist(live) then return end
    ox, oy, oz, h = tonumber(ox), tonumber(oy), tonumber(oz), tonumber(h)
    if not ox or not oy or not oz or not h then return end
    local at = GetEntityCoords(GetPlayerPed(src))
    if (ox - at.x) ^ 2 + (oy - at.y) ^ 2 > 9.0 or math.abs(oz - at.z) > 3.0 then return end
    local owner = NetworkGetEntityOwner(live)
    if not owner or owner <= 0 or owner == src then return end
    TriggerClientEvent('bs:z:pairVictimOwned', owner, id, NetworkGetNetworkIdFromEntity(live), dict, clip, ox, oy, oz, h,
        math.max(600, math.min(6000, math.floor(tonumber(length) or 2000))), src)
end)

-- Crawler stomp (the shove key on a crawler at your feet)

local stompGate = {}
RegisterNetEvent('bs:z:stomp', function(id, wantDbg)
    local src = source
    id = tonumber(id)
    local cfg = M()
    local want = wantDbg == true
    if not id or cfg.stomp == false then return end
    local now = GetGameTimer()
    if (stompGate[src] or 0) > now then return tell(src, want, id, 'stomp', 'refused: cooldown') end
    stompGate[src] = now + math.max(200, math.floor(tonumber(cfg.stompCooldownMs) or 900) - 150)
    local record, live, sped, x, y = Registry.TakedownCheck(src, id, 'stomp')
    if not record or not sped then return tell(src, want, id, 'stomp', 'refused: ' .. tostring(live)) end
    local def = (Zombies.Types or {})[record.typeId or 'walker'] or {}
    if not (record.crawler or def.crawls) then return tell(src, want, id, 'stomp', 'refused: not a crawler') end
    local at = GetEntityCoords(sped)
    local reach = (tonumber(cfg.stompRange) or 1.5) + 1.5
    if (x - at.x) ^ 2 + (y - at.y) ^ 2 > reach * reach then return tell(src, want, id, 'stomp', 'refused: range') end
    tell(src, want, id, 'stomp', 'ok kill')
    Registry.ApplyHit(src, id, record, math.max(1, record.hp or 1), true, 'stomp')
end)

AddEventHandler('playerDropped', function()
    local src = source
    lastAuto[src] = nil
    fwdGate[src] = nil
    stompGate[src] = nil
    if Registry.meleeDebug then Registry.meleeDebug[src] = nil end
    for id, p in pairs(pending) do
        if p.src == src then
            pending[id] = nil
            kill(id, p, 'attacker left')
        end
    end
end)
