-- Cross-resource bridge. Other resources include this file in their manifest (shared_scripts { '@bs_core/shared/sh_bridge.lua' }) so handlers live in their own Lua state; functions cannot cross an export boundary.
-- Server: BSB.RegisterCallback('my:thing', function(src, a, b) return { ok = true } end)
-- Client: local result = BSB.Await('my:thing', 5000, a, b)
-- A request is broadcast, the owning resource answers and the rest stay silent, so an unknown name times out instead of erroring.

BSB = BSB or {}

local REQUEST  = 'bs:callback:request'
local RESPONSE = 'bs:callback:response'

-- Server asking one specific client:
-- Server: local result = BSB.AwaitClient(targetSrc, 'my:thing', 5000, a, b)
-- Client: BSB.RegisterClientCallback('my:thing', function(a, b) return { ok = true } end)
-- Uses the same event names as bs_core's own client callbacks (CallbackClientReq/CallbackClientRes), so nothing on the wire changed.
local CLIENT_REQUEST  = 'bs:callback:clientRequest'
local CLIENT_RESPONSE = 'bs:callback:clientResponse'

if IsDuplicityVersion() then
    -- server
    local handlers = {}

    -- SecureEvent: a net event that is checked before its handler runs. Rules and examples: docs/SECURE_EVENTS_AND_STATS.md.
    -- BSB.SecureEvent('my:thing', { rateLimit = 500, params = { { 'netid', entity = 'vehicle', name = 'veh' }, { 'amount', max = 50 } }, near = { param = 'veh', range = 6.0 } },
    --     function(src, player, vehNetId, amount) ... end)
    local RESOURCE = GetCurrentResourceName()
    local IN_CORE  = RESOURCE == 'bs_core'
    local secureRate = {} -- [src][name] = GetGameTimer() of the last call let through

    -- Who is calling: loaded, dead, allowed, player. Inside bs_core the player is the live object, elsewhere a plain copy.
    local function secureContext(src, permission)
        if IN_CORE and BS and BS.Secure then return BS.Secure.Context(src, permission) end
        local ok, ctx = pcall(function() return exports.bs_core:SecureContext(src, permission) end)
        return ok and ctx or nil
    end

    local function secureRecord(name, owner, src, kind, reason, ms)
        if IN_CORE and BS and BS.Secure then return BS.Secure.Record(name, owner, src, kind, reason, ms) end
        pcall(function() exports.bs_core:SecureRecord(name, owner, src, kind, reason, ms) end)
    end

    local function finite(n)
        return type(n) == 'number' and n == n and n ~= math.huge and n ~= -math.huge
    end

    local ENTITY_TYPES = { ped = 1, vehicle = 2, object = 3 }

    -- Entries in a table, nested ones included; stops counting once past the limit.
    local function tableSize(t, limit, depth)
        local n = 0
        for _, v in pairs(t) do
            n = n + 1
            if type(v) == 'table' then
                if depth >= 6 then return limit + 1 end
                n = n + tableSize(v, limit - n, depth + 1)
            end
            if n > limit then return n end
        end
        return n
    end

    -- Each check returns ok, cleaned value, world position (when the value has one).
    local checks = {}

    function checks.int(v, rule)
        if not finite(v) then return false end
        local i = math.tointeger(v)
        if not i then return false end
        if (rule.min and i < rule.min) or (rule.max and i > rule.max) then return false end
        return true, i
    end

    function checks.number(v, rule)
        if not finite(v) then return false end
        if (rule.min and v < rule.min) or (rule.max and v > rule.max) then return false end
        return true, v
    end

    function checks.amount(v, rule)
        if not finite(v) then return false end
        local i = math.tointeger(v)
        if not i or i < 1 or i > (rule.max or 1000000) then return false end
        return true, i
    end

    function checks.string(v, rule)
        if type(v) ~= 'string' then return false end
        if #v > (rule.max or 128) or #v < (rule.min or 0) then return false end
        return true, v
    end

    function checks.bool(v)
        if type(v) ~= 'boolean' then return false end
        return true, v
    end

    function checks.enum(v, rule)
        for _, allowed in ipairs(rule.values or {}) do
            if allowed == v then return true, v end
        end
        return false
    end

    function checks.netid(v, rule)
        if not finite(v) then return false end
        local id = math.tointeger(v)
        if not id or id <= 0 or id > 65535 then return false end
        local entity = NetworkGetEntityFromNetworkId(id)
        if not entity or entity == 0 or not DoesEntityExist(entity) then return false end
        if rule.entity == 'player' then
            if GetEntityType(entity) ~= 1 or not IsPedAPlayer(entity) then return false end
        elseif rule.entity and GetEntityType(entity) ~= ENTITY_TYPES[rule.entity] then
            return false
        end
        return true, rule.resolve and entity or id, GetEntityCoords(entity)
    end

    function checks.vector(v, rule)
        local kind = type(v)
        if kind ~= 'vector3' and kind ~= 'table' then return false end
        local x, y, z = v.x, v.y, v.z
        if not (finite(x) and finite(y) and finite(z)) then return false end
        local limit = rule.maxAbs or 20000.0
        if math.abs(x) > limit or math.abs(y) > limit or math.abs(z) > limit then return false end
        local out = vector3(x + 0.0, y + 0.0, z + 0.0)
        return true, out, out
    end

    function checks.table(v, rule)
        if type(v) ~= 'table' then return false end
        local limit = rule.max or 64
        if tableSize(v, limit, 1) > limit then return false end
        return true, v
    end

    -- Copies the rules once at registration so a typo fails at startup, not on the first call.
    local function secureRules(rules, who)
        if rules ~= nil and type(rules) ~= 'table' then
            return error(who .. ': rules must be a table', 3)
        end
        local out = {}
        for k, v in pairs(rules or {}) do out[k] = v end

        if rules and rules.params ~= nil then
            if type(rules.params) ~= 'table' then return error(who .. ': rules.params must be a list', 3) end
            local params = {}
            for i, spec in ipairs(rules.params) do
                if type(spec) == 'string' then spec = { type = spec } end
                if type(spec) ~= 'table' then return error(('%s: parameter #%d is not a rule'):format(who, i), 3) end
                local copy = {}
                for k, v in pairs(spec) do copy[k] = v end
                copy.type = copy.type or copy[1]
                if not checks[copy.type] then
                    return error(('%s: unknown parameter type "%s" (#%d)'):format(who, tostring(copy.type), i), 3)
                end
                params[i] = copy
            end
            out.params = params
        end
        return out
    end

    -- Runs every rule. Returns ok, reason, context, cleaned arguments, their count.
    local function secureCheck(name, rules, src, args)
        local ctx = secureContext(src, rules.permission)
        if not ctx then return false, 'not_loaded' end
        if not ctx.loaded and not rules.allowUnloaded then return false, 'not_loaded', ctx end
        if ctx.dead and not rules.allowDead then return false, 'dead', ctx end

        local wait = tonumber(rules.rateLimit)
        if wait and wait > 0 then
            local now = GetGameTimer()
            local mine = secureRate[src]
            if not mine then mine = {}; secureRate[src] = mine end
            local last = mine[name]
            if last and now - last < wait then return false, 'rate', ctx end
            mine[name] = now
        end

        local out, count, spots = args, args.n, {}
        if rules.params then
            out, count = {}, #rules.params
            for i, rule in ipairs(rules.params) do
                local value = args[i]
                if value == nil then
                    if not rule.optional then return false, ('param:%d:%s'):format(i, rule.type), ctx end
                    out[i] = rule.default
                else
                    local ok, clean, spot = checks[rule.type](value, rule)
                    if not ok then return false, ('param:%d:%s'):format(i, rule.type), ctx end
                    out[i] = clean
                    if spot then
                        spots[i] = spot
                        if rule.name then spots[rule.name] = spot end
                    end
                end
            end
        end

        local near = rules.near
        if near then
            local target, range = nil, rules.range
            if type(near) == 'vector3' then
                target = near
            elseif type(near) == 'table' then
                range = near.range or range
                if near.param ~= nil then
                    target = spots[near.param]
                elseif near.coords then
                    target = near.coords
                elseif near.x then
                    target = near
                end
            end
            local ped = GetPlayerPed(src)
            if not target or not target.x or not ped or ped == 0 then return false, 'far', ctx end
            local at = GetEntityCoords(ped)
            local dx, dy, dz = at.x - target.x, at.y - target.y, at.z - (target.z or at.z)
            if math.sqrt(dx * dx + dy * dy + dz * dz) > (tonumber(range) or 10.0) then return false, 'far', ctx end
        end

        if rules.permission and not ctx.allowed then return false, 'permission', ctx end

        return true, nil, ctx, out, count
    end

    local function shortReason(text, limit)
        text = tostring(text)
        if #text > limit then text = text:sub(1, limit) end
        return text
    end

    -- handler(source, player, ...checked arguments). Returning false, reason counts as a refusal.
    -- owner is only a label for the Event Monitor; leave it out.
    function BSB.SecureEvent(name, rules, handler, owner)
        if type(name) ~= 'string' or name == '' or (type(handler) ~= 'function' and type(handler) ~= 'table') then
            return error('BSB.SecureEvent(name:string, rules:table, handler:function)', 2)
        end
        rules = secureRules(rules, 'BSB.SecureEvent')
        owner = type(owner) == 'string' and owner or RESOURCE

        RegisterNetEvent(name, function(...)
            local src = tonumber(source)
            -- Client events only: a server-side TriggerEvent has no player behind it.
            if not src or src <= 0 then return end

            local args = table.pack(...)
            local started = GetGameTimer()
            local ok, reason, ctx, out, count = secureCheck(name, rules, src, args)
            if not ok then
                return secureRecord(name, owner, src, 'refused', reason, GetGameTimer() - started)
            end

            local res = table.pack(pcall(handler, src, ctx.player, table.unpack(out, 1, count)))
            local ms = GetGameTimer() - started
            if not res[1] then
                print(('^1[%s]^7 secure event "%s" errored: %s'):format(owner, name, tostring(res[2])))
                return secureRecord(name, owner, src, 'error', shortReason(res[2], 200), ms)
            end
            if res[2] == false then
                return secureRecord(name, owner, src, 'refused', 'handler:' .. shortReason(res[3] or 'refused', 80), ms)
            end
            secureRecord(name, owner, src, 'ok', nil, ms)
        end)
        return true
    end

    -- Same checks around a callback. The handler keeps its usual shape: fn(source, ...checked arguments).
    local function secureCallback(name, rules, fn)
        rules = secureRules(rules, 'BSB.RegisterCallback')
        local label = 'cb:' .. name
        return function(src, ...)
            local started = GetGameTimer()
            local ok, reason, _, out, count = secureCheck(label, rules, src, table.pack(...))
            if not ok then
                secureRecord(label, RESOURCE, src, 'refused', reason, GetGameTimer() - started)
                return { ok = false, refused = reason }
            end

            local res = table.pack(pcall(fn, src, table.unpack(out, 1, count)))
            local ms = GetGameTimer() - started
            if not res[1] then
                secureRecord(label, RESOURCE, src, 'error', shortReason(res[2], 200), ms)
                -- Handed on so the caller is answered the way an unwrapped callback error is.
                return error(res[2], 0)
            end
            if res[2] == false then
                secureRecord(label, RESOURCE, src, 'refused', 'handler:' .. shortReason(res[3] or 'refused', 80), ms)
            else
                secureRecord(label, RESOURCE, src, 'ok', nil, ms)
            end
            return table.unpack(res, 2, res.n)
        end
    end

    -- fn(source, ...) to any. Return values are sent back to the caller.
    -- Optional third argument: SecureEvent rules. A refused call answers { ok = false, refused = reason }.
    function BSB.RegisterCallback(name, fn, rules)
        if type(name) ~= 'string' or type(fn) ~= 'function' then
            return error('BSB.RegisterCallback(name:string, fn:function)', 2)
        end
        if rules ~= nil then fn = secureCallback(name, rules, fn) end
        handlers[name] = fn
    end

    -- Rate limit on bs:callback:request, checked after the "is this ours" test so a flood aimed at one resource
    local requestRate = {} -- [src] = { at = GetGameTimer() window start, n = count }
    local RATE_WINDOW_MS = 1000
    local RATE_MAX       = 40

    local function underRequestLimit(src)
        local now = GetGameTimer()
        local rec = requestRate[src]
        if not rec or (now - rec.at) >= RATE_WINDOW_MS then
            requestRate[src] = { at = now, n = 1 }
            return true
        end
        rec.n = rec.n + 1
        return rec.n <= RATE_MAX
    end

    RegisterNetEvent(REQUEST, function(name, token, ...)
        local handler = handlers[name]
        -- Not ours. Staying silent is deliberate: another resource owns it.
        if not handler then return end

        local src = source
        if not underRequestLimit(src) then return end

        local args = table.pack(...)

        CreateThread(function()
            local results = table.pack(pcall(handler, src, table.unpack(args, 1, args.n)))
            if not results[1] then
                print(('^1[BeyondSurvival]^7 callback "%s" errored: %s'):format(name, tostring(results[2])))
                return TriggerClientEvent(RESPONSE, src, token, nil)
            end
            TriggerClientEvent(RESPONSE, src, token, table.unpack(results, 2, results.n))
        end)
    end)

    AddEventHandler('playerDropped', function()
        requestRate[source] = nil
        secureRate[source] = nil
    end)

    local pendingClient   = {}
    local clientSequence  = 0

    -- Calls a callback registered on one specific client (BSB.RegisterClientCallback) and yields until it answers
    function BSB.AwaitClient(target, name, timeoutMs, ...)
        clientSequence = clientSequence + 1
        local token = ('s%d'):format(clientSequence)
        local done, response = false, nil

        pendingClient[token] = function(...)
            response = table.pack(...)
            done = true
        end

        TriggerClientEvent(CLIENT_REQUEST, target, name, token, ...)

        local waited = 0
        timeoutMs = timeoutMs or 10000
        while not done and waited < timeoutMs do
            Wait(10)
            waited = waited + 10
        end
        pendingClient[token] = nil

        if not done then
            print(('^3[BeyondSurvival]^7 client callback "%s" timed out for %s'):format(name, tostring(target)))
            return nil
        end
        return table.unpack(response, 1, response.n)
    end

    RegisterNetEvent(CLIENT_RESPONSE, function(token, ...)
        local resolve = pendingClient[token]
        if resolve then resolve(...) end
    end)

    -- Command wrapper (ACE check, pcall, chat suggestion). It lives in this shared file because a handler function cannot cross an export boundary, so it could not live in bs_core.
    -- BSB.RegisterCommand('kick', 'bs.superadmin', 'Kick a player', { { name = 'id', help = 'server id' } }, function(src, args, raw, player) ... end)
    -- New commands should use this instead of a raw RegisterCommand.
    function BSB.RegisterCommand(name, ace, help, args, handler)
        if type(name) ~= 'string' or type(handler) ~= 'function' then
            return error('BSB.RegisterCommand(name:string, ace, help, args, handler:function)', 2)
        end

        RegisterCommand(name, function(src, rawArgs, raw)
            if src > 0 and ace and not IsPlayerAceAllowed(src, ace) then
                return TriggerClientEvent('bs:ui:notify', src, {
                    type = 'error', title = exports.bs_core:Tr(src, 'core.denied_title'), message = exports.bs_core:Tr(src, 'core.denied_msg')
                })
            end

            local ok, err = pcall(handler, src, rawArgs, raw)
            if not ok then
                print(('^1[%s]^7 /%s failed: %s'):format(GetCurrentResourceName(), name, tostring(err)))
            end
        end, false)

        TriggerEvent('chat:addSuggestion', '/' .. name, help or '', args or {})
    end
else
    -- client
    local pending  = {}
    local sequence = 0

    -- Blocks the calling thread until the owning resource answers, or the timeout elapses (returns nil).
    function BSB.Await(name, timeout, ...)
        sequence = sequence + 1
        -- Tokens carry the resource name: the response event reaches every resource and tokens numbered from 1 would collide.
        local token = ('%s:%d'):format(GetCurrentResourceName(), sequence)

        local done, response = false, nil
        pending[token] = function(...)
            response = table.pack(...)
            done = true
        end

        TriggerServerEvent(REQUEST, name, token, ...)

        local waited = 0
        timeout = timeout or 10000
        while not done and waited < timeout do
            Wait(5)
            waited = waited + 5
        end
        pending[token] = nil

        if not done then
            print(('^3[BeyondSurvival]^7 callback "%s" timed out after %dms'):format(name, timeout))
            return nil
        end
        return table.unpack(response, 1, response.n)
    end

    -- Registers a callback the server may invoke on this client via BSB.AwaitClient.
    local clientHandlers = {}
    function BSB.RegisterClientCallback(name, fn)
        if type(name) ~= 'string' or type(fn) ~= 'function' then
            return error('BSB.RegisterClientCallback(name:string, fn:function)', 2)
        end
        clientHandlers[name] = fn
    end

    RegisterNetEvent(CLIENT_REQUEST, function(name, token, ...)
        local handler = clientHandlers[name]
        if not handler then return end -- another resource owns this name

        local results = table.pack(pcall(handler, ...))
        if not results[1] then
            print(('^1[BeyondSurvival]^7 client callback "%s" errored: %s'):format(name, tostring(results[2])))
            return TriggerServerEvent(CLIENT_RESPONSE, token, nil)
        end
        TriggerServerEvent(CLIENT_RESPONSE, token, table.unpack(results, 2, results.n))
    end)

    RegisterNetEvent(RESPONSE, function(token, ...)
        local resolve = pending[token]
        if resolve then resolve(...) end
    end)

    -- BSB.Radial: blocking radial wheel that waits in the caller's resource. exports.bs_radial:Open(spec) blocks, but a Wait inside an export runs in the callee's runtime and throws, leaving the wheel open and NUI focus held. bs_radial hands out a token and answers Poll; this spins on it.
    -- local picked = BSB.Radial({ title = 'BOOT', items = { ... } })
    -- Returns the slice id, or nil if cancelled, timed out or the wheel resource is not running.

    -- @param spec table  same shape bs_radial:Open takes
    -- @param timeout number|nil  ms; defaults to 30 seconds
    -- @return string|nil
    function BSB.Radial(spec, timeout)
        if GetResourceState('bs_radial') ~= 'started' then return nil end

        local ok, token = pcall(function()
            return exports.bs_radial:Begin(spec)
        end)

        if not ok or not token then return nil end

        timeout = timeout or 30000
        local waited = 0

        while waited < timeout do
            Wait(20)
            waited = waited + 20

            local answered, answer = pcall(function()
                return exports.bs_radial:Poll(token)
            end)

            if not answered then break end
            if answer and answer.done then return answer.id end
        end

        -- Our timeout, not the wheel's. Take it down rather than leave the player on a dead menu.
        pcall(function() exports.bs_radial:Abandon(token) end)
        return nil
    end
end
