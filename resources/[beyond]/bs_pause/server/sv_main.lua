-- bs_pause server: the Server tab numbers and the Quit button.

local startedAt = os.time()

BSB.RegisterCallback('pause:info', function(src)
    return {
        online = #GetPlayers(),
        max    = GetConvarInt('sv_maxclients', 32),
        name   = GetConvar('sv_projectName', GetConvar('sv_hostname', 'BeyondSurvival')),
        uptime = os.time() - startedAt,
    }
end)

-- Leaving from the menu. playerDropped saves the character like any other disconnect.
RegisterNetEvent('bs:pause:quit', function()
    local src = source
    if GetPlayerName(src) then DropPlayer(src, 'Left from the pause menu. See you soon.') end
end)

-- Character select. Every way back to the survivor screen comes through here: the ESC menu, /logout and the raw
-- logout event (bs_core hands both to RequestCharacterSelect). The rules are checked here, the client only runs the
-- countdown, and the logout itself is bs_core's LogoutToSelect, the same save every other path uses.

local function started(res) return GetResourceState(res) == 'started' end
local function now() return GetGameTimer() end
local function cfg() return Pause.Switch or {} end

local tickets = {}     -- [src] = { at, ms, pos, bypass } while a countdown runs
local attemptAt = {}   -- [src] = earliest time of the next attempt
local lastHurt = {}    -- [src] = time a health or armour drop was last seen from here
local lastHealth = {}  -- [src] = health + armour at the last look

local function isStaff(src)
    if IsPlayerAceAllowed(src, 'bs.admin') then return true end
    if not started('bs_admin') then return false end
    local ok, admin = pcall(function() return exports.bs_admin:IsAdmin(src) end)
    return ok and admin == true
end

-- Damage seen from the server, once a second. Healing only goes up, so any drop counts.
CreateThread(function()
    while true do
        Wait(1000)
        local t = now()
        for _, id in ipairs(GetPlayers()) do
            local src = tonumber(id) or 0
            local ped = GetPlayerPed(src)
            if src > 0 and ped ~= 0 then
                local hp = GetEntityHealth(ped) + GetPedArmour(ped)
                local prev = lastHealth[src]
                if prev and hp < prev - 1 then lastHurt[src] = t end
                lastHealth[src] = hp
            end
        end
    end
end)

local function ageOf(v)
    v = tonumber(v)
    if not v or v ~= v or v < 0 then return nil end
    return v
end

-- nil when leaving is allowed, otherwise a locale key and its values.
-- facts are the client's own ages (ms since it was last hurt or attacked, parkour move). They can only make the answer stricter.
local function blocked(src, facts)
    local c = cfg()
    local ped = GetPlayerPed(src)
    if not exports.bs_core:GetPlayer(src) or not ped or ped == 0 then return 'p.sw_busy' end
    if c.rules == false then return nil end
    facts = type(facts) == 'table' and facts or {}

    if started('bs_medical') then
        local ok, down = pcall(function() return exports.bs_medical:IsDowned(src) end)
        if ok and down then return 'p.change_char_downed' end
    end
    if GetEntityHealth(ped) <= 0 then return 'p.sw_dead' end

    local t = now()
    local hurtWin = math.max(0, tonumber(c.hurtWindow) or 0) * 1000
    if hurtWin > 0 then
        local ago = t - (lastHurt[src] or -1e12)
        local mine = ageOf(facts.hurtAgo)
        if mine and mine < ago then ago = mine end
        if ago < hurtWin then return 'p.sw_hurt', { s = math.ceil((hurtWin - ago) / 1000) } end
    end
    local atkWin = math.max(0, tonumber(c.attackWindow) or 0) * 1000
    local atk = ageOf(facts.attackAgo)
    if atkWin > 0 and atk and atk < atkWin then return 'p.sw_attack', { s = math.ceil((atkWin - atk) / 1000) } end
    if facts.parkour == true then return 'p.sw_parkour' end

    local veh = GetVehiclePedIsIn(ped, false)
    if veh and veh ~= 0 then
        local v = GetEntityVelocity(veh)
        if math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z) > (tonumber(c.maxSpeed) or 2.0) then return 'p.sw_vehicle' end
    end

    if started('bs_inventory') then
        if c.blockTrade ~= false then
            local ok, v = pcall(function() return exports.bs_inventory:IsTrading(src) end)
            if ok and v then return 'p.sw_trade' end
        end
        if c.blockContainer ~= false then
            local ok, v = pcall(function() return exports.bs_inventory:OpenContainerKey(src) end)
            if ok and v then return 'p.sw_container' end
        end
    end

    local radius = tonumber(c.huntRadius) or 0
    if radius > 0 and started('bs_zombies') then
        local p = GetEntityCoords(ped)
        local ok, v = pcall(function() return exports.bs_zombies:HuntingNear(p.x, p.y, p.z, radius) end)
        if ok and v then return 'p.sw_hunted' end
    end
    return nil
end

local function countdownMs(bypass)
    if bypass then return 0 end
    return math.max(0, math.floor((tonumber(cfg().countdown) or 0) * 1000))
end

local function staffBypass(src) return cfg().staffBypass ~= false and isStaff(src) end

-- What the confirmation page shows. Does not start anything and does not use up the attempt cooldown.
BSB.RegisterCallback('pause:switchCheck', function(src, facts)
    local bypass = staffBypass(src)
    local key, vars
    if bypass then
        if not exports.bs_core:GetPlayer(src) then key = 'p.sw_busy' end
    else
        key, vars = blocked(src, facts)
    end
    return { ok = key == nil, reason = key, vars = vars, countdown = countdownMs(bypass) / 1000, staff = bypass }
end)

local function refuse(src, key, vars) TriggerClientEvent('bs:pause:switchCancel', src, key, vars) end

-- Starts the countdown on the client or refuses with the reason. Returns true once the request is dealt with here.
local function request(src, facts)
    src = tonumber(src)
    if not src or src <= 0 then return false end
    if not exports.bs_core:GetPlayer(src) or tickets[src] then return true end
    local t = now()
    if (attemptAt[src] or 0) > t then refuse(src, 'p.change_char_busy'); return true end
    attemptAt[src] = t + math.max(1, tonumber(cfg().cooldown) or 5) * 1000

    local bypass = staffBypass(src)
    if not bypass then
        local key, vars = blocked(src, facts)
        if key then refuse(src, key, vars); return true end
    end
    local ms = countdownMs(bypass)
    tickets[src] = { at = t, ms = ms, pos = GetEntityCoords(GetPlayerPed(src)), bypass = bypass }
    TriggerClientEvent('bs:pause:switchStart', src, ms, tonumber(cfg().cancelMove) or 1.5)
    return true
end

exports('RequestCharacterSelect', function(src) return request(src, nil) end)

RegisterNetEvent('bs:pause:switchRequest', function(facts) request(source, facts) end)
RegisterNetEvent('bs:pause:switchAbort', function() tickets[source] = nil end)

local function drifted(src, tk)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return true end
    -- A little more room than the client gets: the server sees the ped a moment late.
    return #(GetEntityCoords(ped) - tk.pos) > (tonumber(cfg().cancelMove) or 1.5) + 1.5
end

-- The countdown is watched from here too, so a client that ignores its own checks still gets stopped.
CreateThread(function()
    while true do
        Wait(1000)
        for src, tk in pairs(tickets) do
            if not tk.bypass then
                local key, vars = blocked(src, nil)
                if not key and drifted(src, tk) then key = 'p.sw_moved' end
                if not key and now() - tk.at > tk.ms + 20000 then key = 'p.sw_failed' end
                if key then tickets[src] = nil; refuse(src, key, vars) end
            end
        end
    end
end)

-- The client finished its countdown, flushed its position and faded out.
RegisterNetEvent('bs:pause:switchCommit', function(facts)
    local src = source
    local tk = tickets[src]
    if not tk then return refuse(src, 'p.sw_failed') end
    tickets[src] = nil
    local t = now()
    if t - tk.at < tk.ms - 750 or t - tk.at > tk.ms + 20000 then return refuse(src, 'p.sw_failed') end
    if not tk.bypass then
        local key, vars = blocked(src, facts)
        if not key and drifted(src, tk) then key = 'p.sw_moved' end
        if key then return refuse(src, key, vars) end
    end
    TriggerClientEvent('bs:pause:switchDone', src)
    exports.bs_core:LogoutToSelect(src, 'logout')
end)

local function forget(src) tickets[src], attemptAt[src], lastHurt[src], lastHealth[src] = nil, nil, nil, nil end
AddEventHandler('playerDropped', function() forget(source) end)
-- A new survivor starts with their own health; the old one's numbers must not read as damage.
AddEventHandler('bs:hook:player:unloaded', function(p) if p and p.source then tickets[p.source], lastHealth[p.source] = nil, nil end end)
AddEventHandler('bs:hook:player:loaded', function(p) if p and p.source then lastHealth[p.source], lastHurt[p.source] = nil, nil end end)
