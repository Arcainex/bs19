-- bs_k9 - server. Owns adoption, the dog row per character, the networked dog body, its health and death.
-- Nothing a client says grants an item or a dog: every callback re-checks the item, the distance and the state here.

local C = K9
local dogs = {}        -- [src] = { charId, row, ped, net, token, ready, status, command, downUntil, hp, ... }
local rows = {}        -- [charId] = row from bs_k9_dogs (nil = never loaded, false = no dog)
local busy = {}        -- [src] = true while a callback runs for that player
local recallAt = {}    -- [src] = os.time() when the next recall is allowed
local revives = {}     -- [src] = { at, duration }
local strays = {}      -- [spotId] = { model, x, y, z } for spots that have a dog in them right now
local tokenSeq = 0

K9S = { dogs = dogs }  -- shared with sv_caches.lua

local function err(text) return { ok = false, error = text } end
local function player(src) return exports.bs_core:GetPlayer(src) end
local function charOf(src) local p = player(src); return p and p.charId or nil end
local function notify(src, kind, text, ms) TriggerClientEvent('bs:ui:notify', src, { type = kind, message = text, duration = ms or 4500 }) end

local function isAdmin(src)
    if GetResourceState('bs_admin') ~= 'started' then return IsPlayerAceAllowed(src, 'bs.admin') end
    local ok, r = pcall(function() return exports.bs_admin:IsAdmin(src) end)
    return ok and r == true
end
K9S.isAdmin = isAdmin

local function allowed(src) return C.enabled == true and player(src) ~= nil end
K9S.allowed = allowed

local function restrained(src)
    local st = Player(src).state
    return st.bsCuffed or st.bsCarriedBy or st.bsRestrained or st.bsDowned or st.bsDead
end

-- Database -------------------------------------------------------------------------------------------
-- 050_k9.sql in bs_core creates this too; creating it here as well means a server that skipped the migration
-- still works (same pattern as bs_medical / bs_config).
CreateThread(function()
    exports.oxmysql:query_async([[
        CREATE TABLE IF NOT EXISTS `bs_k9_dogs` (
            `character_id` INT UNSIGNED NOT NULL,
            `name`         VARCHAR(32) NOT NULL,
            `model`        VARCHAR(32) NOT NULL,
            `health`       SMALLINT UNSIGNED NOT NULL DEFAULT 300,
            `status`       VARCHAR(8) NOT NULL DEFAULT 'alive',
            `is_out`       TINYINT(1) NOT NULL DEFAULT 0,
            `died_at`      INT UNSIGNED NULL DEFAULT NULL,
            `adopted_at`   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            `updated_at`   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            PRIMARY KEY (`character_id`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
    ]], {})
end)

local function loadRow(charId)
    if rows[charId] ~= nil then return rows[charId] or nil end
    local r = exports.oxmysql:single_async('SELECT * FROM `bs_k9_dogs` WHERE `character_id` = ? LIMIT 1', { charId })
    rows[charId] = r or false
    return r
end

local function saveRow(row)
    if not row then return false end
    local ok = exports.oxmysql:update_async([[
        INSERT INTO `bs_k9_dogs` (`character_id`, `name`, `model`, `health`, `status`, `is_out`, `died_at`)
        VALUES (?, ?, ?, ?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE `name` = VALUES(`name`), `model` = VALUES(`model`), `health` = VALUES(`health`),
            `status` = VALUES(`status`), `is_out` = VALUES(`is_out`), `died_at` = VALUES(`died_at`)
    ]], { row.character_id, row.name, row.model, math.floor(row.health or C.Health.max), row.status,
          -- is_out comes back from the database as 0/1, and 0 is truthy in Lua.
          (row.is_out == true or tonumber(row.is_out) == 1) and 1 or 0, row.died_at })
    rows[row.character_id] = row
    return ok ~= nil
end

local function isOut(row) return row and (row.is_out == true or tonumber(row.is_out) == 1) end

-- Public view of a dog for its owner's client.
local function public(src)
    local d = dogs[src]
    if not d then
        local charId = charOf(src)
        local row = charId and loadRow(charId)
        return { dog = false, row = row and { name = row.name, model = row.model, status = row.status,
            adoptIn = row.status == 'dead' and math.max(0, (tonumber(row.died_at) or 0) + C.Adopt.deathCooldown - os.time()) or 0 } or nil,
            recallIn = math.max(0, (recallAt[src] or 0) - os.time()) }
    end
    return { dog = true, net = d.net, token = d.token, name = d.row.name, model = d.row.model,
             anims = C.ModelEntry(d.row.model).anims, status = d.status, command = d.command,
             health = d.hp or d.row.health, max = C.Health.max,
             downLeft = d.status == 'down' and math.max(0, (d.downUntil or 0) - os.time()) or nil,
             recallIn = math.max(0, (recallAt[src] or 0) - os.time()) }
end
local function push(src) TriggerClientEvent('bs:k9:state', src, public(src)) end
K9S.push = push

-- The dog body -----------------------------------------------------------------------------------------

local function deleteBody(d)
    if d and d.ped and DoesEntityExist(d.ped) then DeleteEntity(d.ped) end
    if d then d.ped, d.net = nil, nil end
end

-- Spawns the body for a row. `at` is {x,y,z,h}. Returns the dog record or nil.
local function spawnBody(src, row, at, hp)
    local ped = CreatePed(28, joaat(row.model), at.x, at.y, at.z, at.h or 0.0, true, true)
    local deadline = GetGameTimer() + 2500
    while ped ~= 0 and not DoesEntityExist(ped) and GetGameTimer() < deadline do Wait(25) end
    if ped == 0 or not DoesEntityExist(ped) then return nil end
    SetEntityRoutingBucket(ped, GetPlayerRoutingBucket(src))
    SetEntityOrphanMode(ped, 2)
    tokenSeq = tokenSeq + 1
    local d = { charId = row.character_id, row = row, ped = ped, net = NetworkGetNetworkIdFromEntity(ped),
                token = tokenSeq, ready = false, status = 'alive', command = 'follow', hp = hp or row.health, bites = {} }
    Entity(ped).state:set('bsK9', { owner = src, charId = row.character_id, name = row.name }, true)
    -- bs_world never purges it and bs_zombies never deletes it as a corpse.
    Entity(ped).state:set('bsProtected', true, true)
    dogs[src] = d
    -- Health and tasks are set on the owning client (FXServer has no ped setters that stick).
    TriggerClientEvent('bs:k9:setup', src, d.net, d.token, math.floor(d.hp or C.Health.max), C.Health.max, row.model)
    local untilAt = GetGameTimer() + 6000
    while dogs[src] == d and not d.ready and GetGameTimer() < untilAt do Wait(50) end
    if not d.ready then
        print(('[bs_k9] dog for character %s did not report ready; keeping the body anyway'):format(row.character_id))
    end
    return d
end

-- Behind the player, a few metres out, so it runs in.
local function arrivalPoint(src, dist)
    local me = GetPlayerPed(src)
    local p, h = GetEntityCoords(me), GetEntityHeading(me)
    local r = math.rad(h)
    local fx, fy = -math.sin(r), math.cos(r)
    dist = dist or 6.0
    return { x = p.x - fx * dist, y = p.y - fy * dist, z = p.z, h = h }
end

local function remove(src, save, out)
    local d = dogs[src]; if not d then return end
    if save then
        if d.ped and DoesEntityExist(d.ped) and d.status == 'alive' then
            local hp = GetEntityHealth(d.ped)
            if hp > 0 then d.row.health = math.min(C.Health.max, hp) end
        end
        d.row.is_out = out == true
        saveRow(d.row)
    end
    deleteBody(d)
    dogs[src] = nil
    revives[src] = nil
    push(src)
end
K9S.remove = remove

local function die(src, d)
    d.status = 'dead'
    d.row.status = 'dead'; d.row.died_at = os.time(); d.row.is_out = false; d.row.health = 0
    saveRow(d.row)
    notify(src, 'error', Lp(src, 'k9.died', { name = d.row.name }), 7000)
    TriggerClientEvent('bs:k9:fallen', src, d.net, 'dead')
    local body = d.ped
    dogs[src] = nil; revives[src] = nil
    push(src)
    -- Leave the body a moment so the death reads, then clear it.
    SetTimeout(15000, function() if body and DoesEntityExist(body) then DeleteEntity(body) end end)
end

local function goDown(src, d)
    if d.status ~= 'alive' then return end
    d.status = 'down'; d.downUntil = os.time() + C.Health.downSeconds
    notify(src, 'warn', Lp(src, 'k9.down', { name = d.row.name, n = C.Health.downSeconds }), 7000)
    TriggerClientEvent('bs:k9:fallen', src, d.net, 'down')
    push(src)
end

-- Guard: one action at a time per player, never from a downed or restrained player.
local function guarded(src, fn)
    if not allowed(src) then return err(Lp(src, 'k9.off')) end
    if busy[src] then return err(Lp(src, 'k9.wait')) end
    if restrained(src) then return err(Lp(src, 'k9.cant_now')) end
    busy[src] = true
    local ok, result = pcall(fn)
    busy[src] = nil
    if not ok then print('[bs_k9] ' .. tostring(result)); return err(Lp(src, 'k9.failed')) end
    return result
end

local function dist2D(a, b) local dx, dy = a.x - b.x, a.y - b.y; return math.sqrt(dx * dx + dy * dy) end

-- Strays -------------------------------------------------------------------------------------------

local function publishStrays()
    local out = {}
    for id, s in pairs(strays) do out[id] = s end
    GlobalState.bsK9Strays = C.enabled and out or {}
end

local function rollStrays(force)
    for k in pairs(strays) do strays[k] = nil end
    if C.enabled then
        for _, spot in ipairs(C.StraySpots) do
            local at = C.SpotCoords(spot)
            if at and (force or math.random() < (tonumber(C.Adopt.strayChance) or 0.6)) then
                local m = C.Models[math.random(1, #C.Models)]
                strays[spot.id] = { model = m.model, x = at.x, y = at.y, z = at.z }
            end
        end
    end
    publishStrays()
end
K9S.rollStrays = rollStrays

CreateThread(function()
    Wait(2000)
    rollStrays(false)
    while true do
        Wait(math.max(1, tonumber(C.Adopt.strayRollMinutes) or 20) * 60000)
        rollStrays(false)
    end
end)

local function inSafeZone(at)
    if GetResourceState('bs_zombies') ~= 'started' then return false end
    local ok, inside = pcall(function() return exports.bs_zombies:InSafeZone(at.x, at.y, 0.0) end)
    return ok and inside == true
end

BSB.RegisterCallback('k9:adopt', function(src, spotId)
    return guarded(src, function()
        local charId = charOf(src)
        if not charId then return err(Lp(src, 'k9.failed')) end
        local stray = type(spotId) == 'string' and strays[spotId]
        if not stray then return err(Lp(src, 'k9.stray_gone')) end
        if dogs[src] then return err(Lp(src, 'k9.have_one')) end
        local row = loadRow(charId)
        if row and row.status ~= 'dead' then return err(Lp(src, 'k9.have_one')) end
        if row and row.status == 'dead' then
            local left = (tonumber(row.died_at) or 0) + C.Adopt.deathCooldown - os.time()
            if left > 0 then return err(Lp(src, 'k9.mourning', { n = math.ceil(left / 60) })) end
        end
        local me = GetPlayerPed(src)
        if GetVehiclePedIsIn(me, false) ~= 0 then return err(Lp(src, 'k9.on_foot')) end
        local at = GetEntityCoords(me)
        if dist2D(at, stray) > C.Adopt.range + 2.0 then return err(Lp(src, 'k9.too_far')) end
        if C.Adopt.requireSafezone and not inSafeZone(at) then return err(Lp(src, 'k9.need_safezone')) end
        local need = math.max(1, math.floor(tonumber(C.Adopt.amount) or 1))
        if (tonumber(exports.bs_inventory:CountItem(src, C.Adopt.item)) or 0) < need then
            return err(Lp(src, 'k9.need_food'))
        end
        -- Claim the stray before the item leaves, so two players cannot both get it.
        strays[spotId] = nil; publishStrays()
        if not exports.bs_inventory:RemoveItem(src, C.Adopt.item, need) then
            strays[spotId] = stray; publishStrays()
            return err(Lp(src, 'k9.need_food'))
        end
        local newRow = { character_id = charId, name = C.Names[math.random(1, #C.Names)], model = stray.model,
                         health = C.Health.max, status = 'alive', is_out = true, died_at = nil }
        saveRow(newRow)
        local d = spawnBody(src, newRow, { x = stray.x, y = stray.y, z = at.z, h = 0.0 }, C.Health.max)
        if not d then return err(Lp(src, 'k9.failed')) end
        recallAt[src] = os.time() + C.Follow.recallCooldown
        push(src)
        print(('[bs_k9] %s (char %s) adopted a %s at %s'):format(GetPlayerName(src) or src, charId, stray.model, spotId))
        return { ok = true, name = newRow.name }
    end)
end)

-- Recall / dismiss / orders ------------------------------------------------------------------------

local function recall(src, silent)
    local charId = charOf(src)
    local row = charId and loadRow(charId)
    if not row or row.status == 'dead' then return err(Lp(src, 'k9.no_dog')) end
    if dogs[src] then return err(Lp(src, 'k9.already_out')) end
    if os.time() < (recallAt[src] or 0) then return err(Lp(src, 'k9.recall_wait', { n = recallAt[src] - os.time() })) end
    local me = GetPlayerPed(src)
    if not silent and GetVehiclePedIsIn(me, false) ~= 0 then return err(Lp(src, 'k9.on_foot')) end
    local d = spawnBody(src, row, arrivalPoint(src, 7.0), math.max(C.Health.reviveHealth, tonumber(row.health) or C.Health.max))
    if not d then return err(Lp(src, 'k9.failed')) end
    row.is_out = true; saveRow(row)
    recallAt[src] = os.time() + C.Follow.recallCooldown
    push(src)
    return { ok = true, name = row.name }
end

BSB.RegisterCallback('k9:state', function(src)
    if not allowed(src) then return { ok = false, enabled = false } end
    local s = public(src); s.ok = true; s.enabled = true
    return s
end)
BSB.RegisterCallback('k9:recall', function(src) return guarded(src, function() return recall(src, false) end) end)
BSB.RegisterCallback('k9:dismiss', function(src)
    return guarded(src, function()
        local d = dogs[src]
        if not d then return err(Lp(src, 'k9.no_dog_out')) end
        if d.status ~= 'alive' then return err(Lp(src, 'k9.is_down')) end
        TriggerClientEvent('bs:k9:leaving', src, d.net)
        Wait(1800)
        if dogs[src] == d then remove(src, true, false) end
        return { ok = true }
    end)
end)
local ORDERS = { follow = true, stay = true }
BSB.RegisterCallback('k9:command', function(src, command)
    if not allowed(src) then return err(Lp(src, 'k9.off')) end
    local d = dogs[src]
    if not d or d.status ~= 'alive' then return err(Lp(src, 'k9.no_dog_out')) end
    if not ORDERS[command] then return err(Lp(src, 'k9.failed')) end
    d.command = command
    push(src)
    return { ok = true }
end)

-- Revive -------------------------------------------------------------------------------------------

BSB.RegisterCallback('k9:reviveStart', function(src)
    return guarded(src, function()
        local d = dogs[src]
        if not d or d.status ~= 'down' then return err(Lp(src, 'k9.not_down')) end
        if os.time() >= (d.downUntil or 0) then return err(Lp(src, 'k9.too_late')) end
        if not d.ped or not DoesEntityExist(d.ped) then return err(Lp(src, 'k9.failed')) end
        if #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(d.ped)) > C.Health.reviveRange + 1.0 then return err(Lp(src, 'k9.too_far')) end
        if (tonumber(exports.bs_inventory:CountItem(src, C.Health.reviveItem)) or 0) < 1 then return err(Lp(src, 'k9.need_medkit')) end
        revives[src] = { at = GetGameTimer(), duration = C.Health.reviveTime, token = d.token }
        return { ok = true, duration = C.Health.reviveTime }
    end)
end)
BSB.RegisterCallback('k9:reviveFinish', function(src)
    return guarded(src, function()
        local r = revives[src]; revives[src] = nil
        local d = dogs[src]
        if not r or not d or d.token ~= r.token or d.status ~= 'down' then return err(Lp(src, 'k9.not_down')) end
        if GetGameTimer() - r.at < r.duration - 150 then return err(Lp(src, 'k9.failed')) end
        if os.time() >= (d.downUntil or 0) then return err(Lp(src, 'k9.too_late')) end
        if not d.ped or not DoesEntityExist(d.ped) then return err(Lp(src, 'k9.failed')) end
        local bodyAt = GetEntityCoords(d.ped)
        if #(GetEntityCoords(GetPlayerPed(src)) - bodyAt) > C.Health.reviveRange + 1.0 then return err(Lp(src, 'k9.too_far')) end
        if not exports.bs_inventory:RemoveItem(src, C.Health.reviveItem, 1) then return err(Lp(src, 'k9.need_medkit')) end
        -- A dead ped cannot be brought back reliably on the client; a fresh body in the same spot can.
        local row = d.row
        deleteBody(d); dogs[src] = nil
        row.health = C.Health.reviveHealth; row.status = 'alive'; row.is_out = true
        saveRow(row)
        local fresh = spawnBody(src, row, { x = bodyAt.x, y = bodyAt.y, z = bodyAt.z, h = 0.0 }, C.Health.reviveHealth)
        if not fresh then return err(Lp(src, 'k9.failed')) end
        push(src)
        return { ok = true, name = row.name }
    end)
end)

-- Reports from the owning client ------------------------------------------------------------------

RegisterNetEvent('bs:k9:ready', function(net, token)
    local d = dogs[source]
    if d and d.token == token and d.net == tonumber(net) then d.ready = true end
end)

RegisterNetEvent('bs:k9:vitals', function(net, hp, dead)
    local src = source
    local d = dogs[src]; hp = tonumber(hp)
    if not d or d.net ~= tonumber(net) or not hp or hp ~= hp or hp < 0 or hp > 10000 then return end
    d.reportedHp, d.reportedAt = math.floor(hp), GetGameTimer()
    -- A client can only ever report its own dog as worse off, never better: trusted one way.
    if dead == true then d.reportedDead = true end
end)

-- Main loop: health, bites, leash, down timer --------------------------------------------------------

local function walkersNear(at, range)
    local out = {}
    for _, ped in ipairs(GetAllPeds()) do
        local st = Entity(ped).state
        if st.bsZombie and not st.bsZombieDead and GetEntityHealth(ped) > 0 then
            if #(GetEntityCoords(ped) - at) <= range then out[#out + 1] = ped end
        end
    end
    return out
end

CreateThread(function()
    local tick = 0
    while true do
        Wait(1000); tick = tick + 1
        for src, d in pairs(dogs) do
            if not busy[src] then
                if not allowed(src) or not GetPlayerName(src) then remove(src, true, isOut(d.row))
                elseif d.status == 'alive' then
                    if not d.ped or not DoesEntityExist(d.ped) then
                        remove(src, true, true)
                    else
                        local hp = GetEntityHealth(d.ped)
                        if d.ready then d.hp = hp end
                        local downAt = tonumber(C.Health.downAt) or 100
                        if d.ready and (d.reportedDead or (hp > 0 and hp <= downAt) or (hp == 0 and d.reportedHp == 0)) then
                            goDown(src, d)
                        else
                            -- Walkers on top of the dog hurt it. They do not hunt it (see config), they only bite
                            -- when the fight comes to it.
                            local at = GetEntityCoords(d.ped)
                            local now = GetGameTimer()
                            for _, z in ipairs(walkersNear(at, C.Health.biteRange)) do
                                if now - (d.bites[z] or 0) >= C.Health.biteInterval then
                                    d.bites[z] = now
                                    TriggerClientEvent('bs:k9:damage', src, d.net, C.Health.biteDamage)
                                end
                            end
                            if tick % 30 == 0 then for z in pairs(d.bites) do if not DoesEntityExist(z) then d.bites[z] = nil end end end
                            -- Too far from its owner (fast travel, a long drive): it goes home and can be recalled.
                            if #(GetEntityCoords(GetPlayerPed(src)) - at) > C.Follow.leash then
                                notify(src, 'info', Lp(src, 'k9.went_home', { name = d.row.name }))
                                remove(src, true, false)
                            elseif tick % 60 == 0 then
                                d.row.health = math.min(C.Health.max, math.max(1, hp)); saveRow(d.row)
                            end
                        end
                    end
                elseif d.status == 'down' then
                    if os.time() >= (d.downUntil or 0) then die(src, d) end
                end
            end
        end
    end
end)

-- Lifecycle ------------------------------------------------------------------------------------------

AddEventHandler('bs:hook:player:spawned', function(p)
    if not p or not C.enabled then return end
    local src = p.source
    CreateThread(function()
        Wait(4000)
        if not C.Follow.autoRecall or dogs[src] then return end
        local charId = charOf(src)
        local row = charId and loadRow(charId)
        if row and row.status == 'alive' and isOut(row) then
            recallAt[src] = 0
            recall(src, true)
        end
        push(src)
    end)
end)

local function leaving(src)
    local d = dogs[src]
    if d and d.status == 'down' then die(src, d) else remove(src, true, true) end
    busy[src], recallAt[src], revives[src] = nil, nil, nil
end
AddEventHandler('bs:hook:player:unloaded', function(p) if p then leaving(p.source); rows[p.charId or -1] = nil end end)
AddEventHandler('playerDropped', function() leaving(source) end)
AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for src in pairs(dogs) do remove(src, true, true) end
    GlobalState.bsK9Strays = {}
end)
AddEventHandler('bs_config:changed:bs_k9', function()
    if not C.enabled then for src in pairs(dogs) do remove(src, true, true) end end
    -- Switched on after the boot roll (which found it off): roll now instead of waiting a whole interval.
    if C.enabled and next(strays) == nil then rollStrays(false) else publishStrays() end
end)

-- Exports for other resources (read only).
exports('GetDog', function(src)
    local d = dogs[tonumber(src)]
    if not d then return false end
    return { net = d.net, name = d.row.name, model = d.row.model, status = d.status, command = d.command }
end)

-- /k9probe: the server half. The command lives on the client (cl_probe.lua); this decides who may see it.
RegisterNetEvent('bs:k9:probe', function(mode)
    local src = source
    if not isAdmin(src) then notify(src, 'error', Lp(src, 'k9.admin_only')); return end
    mode = type(mode) == 'string' and mode or ''
    if mode == 'strays' then rollStrays(true) end
    local d = dogs[src]
    local charId = charOf(src)
    local row = charId and loadRow(charId)
    local out = {
        enabled = C.enabled, charId = charId, row = row or false,
        dog = d and { net = d.net, token = d.token, ready = d.ready, status = d.status, command = d.command,
            serverHp = d.ped and DoesEntityExist(d.ped) and GetEntityHealth(d.ped) or -1, reportedHp = d.reportedHp,
            owner = d.ped and DoesEntityExist(d.ped) and NetworkGetEntityOwner(d.ped) or -1,
            downLeft = d.downUntil and (d.downUntil - os.time()) or nil } or false,
        recallIn = math.max(0, (recallAt[src] or 0) - os.time()),
        strays = strays,
        caches = K9S.cacheProbe and K9S.cacheProbe(src) or {},
    }
    TriggerClientEvent('bs:k9:probe', src, mode, json.encode(out))
end)

-- /k9cachehere: prints a ready K9.Caches line for where the admin is standing.
RegisterCommand('k9cachehere', function(src)
    if src <= 0 or not isAdmin(src) then return end
    local p = GetEntityCoords(GetPlayerPed(src))
    local line = ("    { id = 'cache_%d', coords = vector3(%.1f, %.1f, %.1f), loot = 'urban' },"):format(os.time() % 100000, p.x, p.y, p.z)
    print('[bs_k9] ' .. line)
    TriggerClientEvent('bs:k9:print', src, line)
end, false)

exports.bs_core:RegisterModule('k9', { side = 'server', version = '0.1.0' })
