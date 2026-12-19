-- bs_zombies - melee hit reactions, server side (phase 2a). The attacker's client asks for a reaction on a
-- walker it hurt in melee; this checks it, keeps the stagger state (record.staggerUntil, the state bag
-- bsZStagger) and forwards the reaction to the client that owns the walker ped. Damage stays in bs:z:dmg.


ZMeleeReact = {}

local function M() return Zombies.Melee or {} end

-- Weapon class by hash string, the same keys bs:z:dmg uses (tostring of GetHashKey)
local classByHash = {}
local function buildClasses()
    classByHash = {}
    for name, cls in pairs(M().classes or {}) do classByHash[tostring(GetHashKey(name))] = cls end
    classByHash[tostring(GetHashKey('WEAPON_UNARMED'))] = 'fists'
end
buildClasses()
local function classOf(weapon)
    return classByHash[tostring(weapon)] or 'blunt'
end

local recent = {}      -- [src] = { [id] = { at, weapon } }: last bs:z:dmg per walker from this player
local gate = {}        -- [src] = { at, n }: reaction requests per second
local WINDOW_MS = 2000 -- a reaction must follow a server-seen hit this closely (the knockdown waits for the swing to end)

-- A second listener on bs:z:dmg (sv_registry.lua applies the damage); this one only notes who hit what
RegisterNetEvent('bs:z:dmg', function(id, _, _, weapon)
    local src = source
    id = tonumber(id)
    if not id then return end
    local per = recent[src]
    if not per then per = {}; recent[src] = per end
    per[id] = { at = GetGameTimer(), weapon = weapon }
end)

local function walkerXY(record)
    local live = record.ent and DoesEntityExist(record.ent) and record.ent or nil
    if live then
        local p = GetEntityCoords(live)
        return p.x, p.y, live
    end
    return record.x, record.y, nil
end

local tokens = {}
--- Marks a walker staggered for ms: record.staggerUntil (takedown/finisher checks read it) and the state bag.
function ZMeleeReact.SetStaggered(id, ms)
    id = tonumber(id) or -1
    local record = Registry.zombies[id]
    if not record then return false end
    ms = math.max(0, math.floor(tonumber(ms) or tonumber(M().staggerMs) or 1500))
    local untilAt = GetGameTimer() + ms
    record.staggerUntil = math.max(record.staggerUntil or 0, untilAt)
    local ent = record.ent
    if ent and DoesEntityExist(ent) then
        Entity(ent).state:set('bsZStagger', true, true)
        local token = (tokens[id] or 0) + 1
        tokens[id] = token
        SetTimeout(ms + 50, function()
            if tokens[id] ~= token then return end
            tokens[id] = nil
            if DoesEntityExist(ent) and (record.staggerUntil or 0) <= GetGameTimer() then
                Entity(ent).state:set('bsZStagger', false, true)
            end
        end)
    end
    return true
end

function ZMeleeReact.IsStaggered(id)
    local record = Registry.zombies[tonumber(id) or -1]
    return record ~= nil and (record.staggerUntil or 0) > GetGameTimer()
end

exports('IsStaggered', ZMeleeReact.IsStaggered)
exports('SetStaggered', ZMeleeReact.SetStaggered)

--- Sends a reaction to whoever plays it: the owner of a networked walker, or every nearby client for a
--- legacy (non-networked) walker. skip = a client that already played it.
function ZMeleeReact.Forward(id, kind, side, dx, dy, from, skip)
    local record = Registry.zombies[id]
    if not record then return nil end
    local x, y, live = walkerXY(record)
    if live then
        local owner = NetworkGetEntityOwner(live)
        if owner and owner > 0 and owner ~= skip then
            TriggerClientEvent('bs:z:meleeReactOwned', owner, id, NetworkGetNetworkIdFromEntity(live), kind, side, dx, dy, from)
        end
        return owner
    end
    for _, p in ipairs(GetPlayers()) do
        local pid = tonumber(p)
        if pid and pid ~= skip then
            local ped = GetPlayerPed(pid)
            if ped and ped ~= 0 then
                local at = GetEntityCoords(ped)
                if (at.x - x) ^ 2 + (at.y - y) ^ 2 < 80.0 * 80.0 then
                    TriggerClientEvent('bs:z:meleeReactOwned', pid, id, 0, kind, side, dx, dy, from)
                end
            end
        end
    end
    return 'nearby'
end

local SIDES = { front = true, back = true, left = true, right = true }

-- applied: the attacker owns the walker and already played it (only the stagger state is needed here)
RegisterNetEvent('bs:z:meleeReact', function(id, kind, side, dx, dy, applied, wantDbg)
    local src = source
    id = tonumber(id)
    local function answer(verdict, owner)
        if wantDbg == true then TriggerClientEvent('bs:z:meleeReactDbg', src, id, kind, verdict, owner) end
    end
    local cfg = M()
    if not id or cfg.react == false then return end
    if kind ~= 'flinch' and kind ~= 'stagger' and kind ~= 'down' then return end
    if not SIDES[side] then side = 'front' end
    dx, dy = tonumber(dx) or 0.0, tonumber(dy) or 0.0
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 1.0 then dx, dy = dx / len, dy / len end

    local now = GetGameTimer()
    local g = gate[src]
    if not g or now - g.at >= 1000 then g = { at = now, n = 0 }; gate[src] = g end
    g.n = g.n + 1
    if g.n > 8 then return answer('refused: rate') end

    local record = Registry.zombies[id]
    if not record then return answer('refused: no walker') end
    local hit = recent[src] and recent[src][id]
    if not hit or now - hit.at > WINDOW_MS then return answer('refused: no recent melee hit from you') end

    local sped = GetPlayerPed(src)
    if not sped or sped == 0 then return end
    local x, y = walkerXY(record)
    local at = GetEntityCoords(sped)
    local D = Zombies.Damage or {}
    local reach = (D.meleeRange or 2.4) + (D.meleeServerSlack or 4.0)
    if (x - at.x) ^ 2 + (y - at.y) ^ 2 > reach * reach then return answer('refused: range') end

    -- The server's own rules: only blunt staggers or knocks down, and only types allowed to go down
    if kind ~= 'flinch' and (classOf(hit.weapon) ~= 'blunt' or cfg.staggerBlunt == false) then kind = 'flinch' end
    if kind == 'down' and (cfg.knockdown == false or (cfg.noKnockdownTypes or {})[record.typeId or '']) then kind = 'stagger' end

    if kind ~= 'flinch' then ZMeleeReact.SetStaggered(id, cfg.staggerMs) end
    local owner = ZMeleeReact.Forward(id, kind, side, dx, dy, src, applied == true and src or nil)
    answer('ok ' .. kind, owner)
end)

-- Shove (phase 2b, client/cl_shove.lua): no damage, so it has its own door instead of bs:z:meleeReact.
-- kind from the client can only be a downgrade (a tired shove only flinches); applied = the shover owns the
-- walker and already played it.
local shoveGate = {}
RegisterNetEvent('bs:z:shove', function(id, kind, side, dx, dy, applied, wantDbg)
    local src = source
    id = tonumber(id)
    local cfg = M()
    local function answer(verdict)
        if wantDbg == true then TriggerClientEvent('bs:z:takedownDbg', src, id, 'shove', verdict) end
    end
    if not id or cfg.shove == false then return end
    local now = GetGameTimer()
    if (shoveGate[src] or 0) > now then return answer('refused: cooldown') end
    shoveGate[src] = now + math.max(200, math.floor(tonumber(cfg.shoveCooldownMs) or 1200) - 200)
    local record = Registry.zombies[id]
    if not record then return answer('refused: no walker') end
    local def = (Zombies.Types or {})[record.typeId or 'walker'] or {}
    if record.crawler or def.crawls then return answer('refused: crawler') end
    local sped = GetPlayerPed(src)
    if not sped or sped == 0 then return end
    local x, y = walkerXY(record)
    local at = GetEntityCoords(sped)
    local reach = (tonumber(cfg.shoveRange) or 1.7) + ((Zombies.Damage or {}).meleeServerSlack or 4.0)
    if (x - at.x) ^ 2 + (y - at.y) ^ 2 > reach * reach then return answer('refused: range') end
    if not SIDES[side] then side = 'front' end
    dx, dy = tonumber(dx) or 0.0, tonumber(dy) or 0.0
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 1.0 then dx, dy = dx / len, dy / len end
    local k = 'stagger'
    if kind == 'flinch' or (cfg.shoveFlinchTypes or {})[record.typeId or ''] then k = 'flinch' end
    if k == 'stagger' then ZMeleeReact.SetStaggered(id, cfg.shoveStaggerMs or 1200) end
    local owner = ZMeleeReact.Forward(id, k, side, dx, dy, src, applied == true and src or nil)
    answer(('ok %s (owner %s)'):format(k, tostring(owner)))
end)

-- Live F1 edits can change the class table
AddEventHandler('bs_config:changed:' .. GetCurrentResourceName(), function() buildClasses() end)

AddEventHandler('playerDropped', function()
    recent[source] = nil
    gate[source] = nil
    shoveGate[source] = nil
end)

-- Old per-walker hit notes go
CreateThread(function()
    while true do
        Wait(30000)
        local now = GetGameTimer()
        for src, per in pairs(recent) do
            for id, h in pairs(per) do
                if now - h.at > WINDOW_MS or not Registry.zombies[id] then per[id] = nil end
            end
            if next(per) == nil then recent[src] = nil end
        end
    end
end)
