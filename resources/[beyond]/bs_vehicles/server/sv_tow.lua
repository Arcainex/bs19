-- bs_vehicles - tow rope (server).
-- The server owns the list of ropes: who tied it and the two network ids. Clients only draw what is in the list.
-- A rope goes away when it is untied, when either end no longer exists, when the ends drift too far apart,
-- when its owner leaves, or when the resource stops.

local function T() return Vehicles.TowRope or {} end

local Ropes = {}        -- [id] = { id, owner, a, b, length, misses }
local nextId = 0

local Secure = (BSB and BSB.SecureEvent) or function(name, rules, fn)
    exports.bs_core:SecureEvent(name, rules, fn)
end

local function say(src, kind, key, vars)
    TriggerClientEvent('bs:ui:notify', src, { type = kind, message = Lp(src, key, vars), duration = 3500 })
end

local function entityOf(netId)
    local ok, ent = pcall(NetworkGetEntityFromNetworkId, netId)
    if not ok or not ent or ent == 0 or not DoesEntityExist(ent) then return nil end
    return ent
end

local function allowedType(ent)
    local kind = GetEntityType(ent)
    if kind == 2 then return true end
    if kind == 3 then return T().allowObjects ~= false end
    if kind == 1 then
        local state = Entity(ent).state
        return state.bsZombie ~= nil or state.bsZombieDead == true
    end
    return false
end

local function ropesOn(netId)
    local n = 0
    for _, r in pairs(Ropes) do if r.a == netId or r.b == netId then n = n + 1 end end
    return n
end

local function ropesOf(src)
    local n = 0
    for _, r in pairs(Ropes) do if r.owner == src then n = n + 1 end end
    return n
end

-- Entity(veh).state.bsTowRope drives the "detach" option on the ALT dot.
local function flag(netId, on)
    local ent = entityOf(netId)
    if not ent then return end
    local state = Entity(ent).state
    state:set('bsTowRope', on and true or false, true)
    if GetEntityType(ent) == 1 and (state.bsZombie ~= nil or state.bsZombieDead == true) then
        state:set('bsTowReleasedAt', on and 0 or GetGameTimer(), true)
    end
end

local function wire(r) return { id = r.id, owner = r.owner, a = r.a, b = r.b, length = r.length } end

local function remove(id, reason)
    local r = Ropes[id]
    if not r then return end
    Ropes[id] = nil
    if ropesOn(r.a) == 0 then flag(r.a, false) end
    if ropesOn(r.b) == 0 then flag(r.b, false) end
    TriggerClientEvent('bs:vehicles:tow:remove', -1, id)
    if reason and r.owner and GetPlayerName(r.owner) then say(r.owner, 'warn', 'tow.' .. reason) end
end

-- Item use (bs_inventory fires data.useEvent on the server). The client works out what the player is facing.
AddEventHandler('bs:vehicles:towRope:use', function(src)
    if type(src) ~= 'number' or T().enabled == false then return end
    TriggerClientEvent('bs:vehicles:tow:useItem', src)
end)

Secure('bs:vehicles:tow:attach', {
    rateLimit = 1500,
    params = { { 'int', min = 1, max = 65535 }, { 'int', min = 1, max = 65535 } },
}, function(src, _, a, b)
    local c = T()
    if c.enabled == false then return false, 'disabled' end
    if a == b then say(src, 'warn', 'tow.same') return false, 'same entity' end

    local ea, eb = entityOf(a), entityOf(b)
    if not ea or not eb or not allowedType(ea) or not allowedType(eb) then
        say(src, 'warn', 'tow.invalid')
        return false, 'bad entity'
    end

    local maxLen = c.maxLength or 12.0
    -- Positions are entity origins, the player stands at a bumper: allow for half a long vehicle.
    local slack = c.originSlack or 6.0
    local at = GetEntityCoords(GetPlayerPed(src))
    local ca, cb = GetEntityCoords(ea), GetEntityCoords(eb)
    if #(at - cb) > (c.attachRange or 4.0) + slack
       or #(at - ca) > maxLen + (c.attachRange or 4.0) + slack
       or #(ca - cb) > maxLen + slack then
        say(src, 'warn', 'tow.too_far')
        return false, 'too far'
    end

    if ropesOf(src) >= (c.maxPerPlayer or 2) then say(src, 'warn', 'tow.limit') return false, 'player limit' end
    if ropesOn(a) >= (c.maxPerEntity or 2) or ropesOn(b) >= (c.maxPerEntity or 2) then
        say(src, 'warn', 'tow.entity_limit')
        return false, 'entity limit'
    end
    for _, r in pairs(Ropes) do
        if (r.a == a and r.b == b) or (r.a == b and r.b == a) then
            say(src, 'warn', 'tow.entity_limit')
            return false, 'duplicate'
        end
    end

    local item = c.item or 'tow_rope'
    if (exports.bs_inventory:CountItem(src, item) or 0) < 1 then
        say(src, 'warn', 'tow.no_item')
        return false, 'no item'
    end
    if c.consume ~= false and not exports.bs_inventory:RemoveItem(src, item, 1, true) then
        say(src, 'warn', 'tow.no_item')
        return false, 'remove failed'
    end

    nextId = nextId + 1
    local r = { id = nextId, owner = src, a = a, b = b, ea = ea, eb = eb, length = maxLen, misses = 0 }
    Ropes[r.id] = r
    flag(a, true)
    flag(b, true)
    TriggerClientEvent('bs:vehicles:tow:add', -1, wire(r))
    say(src, 'success', 'tow.attached')
end)

-- netId 0 = the caller's newest rope (item used with nothing in front of them).
Secure('bs:vehicles:tow:detach', {
    rateLimit = 1000,
    params = { { 'int', min = 0, max = 65535 } },
}, function(src, _, netId)
    local c = T()
    local pick = nil

    if netId > 0 then
        local ent = entityOf(netId)
        if not ent then return false, 'bad entity' end
        if #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(ent)) > (c.attachRange or 4.0) + (c.originSlack or 6.0) then
            say(src, 'warn', 'tow.too_far')
            return false, 'too far'
        end
        for _, r in pairs(Ropes) do
            if r.a == netId or r.b == netId then
                if r.owner == src then pick = r break end
                if c.anyoneCanDetach ~= false and (not pick or r.id > pick.id) then pick = r end
            end
        end
        if not pick then say(src, 'warn', 'tow.not_yours') return false, 'not allowed' end
    else
        for _, r in pairs(Ropes) do
            if r.owner == src and (not pick or r.id > pick.id) then pick = r end
        end
        if not pick then say(src, 'info', 'tow.nothing') return false, 'no rope' end
    end

    remove(pick.id)
    if c.consume ~= false and c.returnOnDetach ~= false then
        pcall(function() exports.bs_inventory:GiveItem(src, c.item or 'tow_rope', 1) end)
    end
    say(src, 'info', 'tow.detached')
end)

-- A client that just loaded asks for the list.
Secure('bs:vehicles:tow:request', { rateLimit = 3000, allowDead = true }, function(src)
    local list = {}
    for _, r in pairs(Ropes) do list[#list + 1] = wire(r) end
    TriggerClientEvent('bs:vehicles:tow:list', src, list)
end)

CreateThread(function()
    while true do
        Wait(T().checkInterval or 1000)
        -- Never shorter than what attach accepts, so a longer rope set in the console does not snap on tying.
        local breakAt = math.max(T().breakDistance or 22.0, (T().maxLength or 12.0) + (T().originSlack or 6.0) + 4.0)
        for id, r in pairs(Ropes) do
            local ea, eb = entityOf(r.a), entityOf(r.b)
            -- A network id is handed out again after its entity is deleted: the rope belongs to the original two only.
            if ea ~= r.ea then ea = nil end
            if eb ~= r.eb then eb = nil end
            if not ea or not eb then
                -- A few misses in a row, so one bad tick does not cut a rope.
                r.misses = r.misses + 1
                if r.misses >= 3 then remove(id, 'gone') end
            else
                r.misses = 0
                if #(GetEntityCoords(ea) - GetEntityCoords(eb)) > breakAt then remove(id, 'snapped') end
            end
        end
    end
end)

AddEventHandler('playerDropped', function()
    local src = source
    for id, r in pairs(Ropes) do
        if r.owner == src then remove(id) end
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for _, r in pairs(Ropes) do
        flag(r.a, false)
        flag(r.b, false)
    end
    Ropes = {}
end)
