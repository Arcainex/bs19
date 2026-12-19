-- bs_core - SecureEvent support: who is calling (for the checks in shared/sh_bridge.lua) and the call log behind the F1 Event Monitor.

BS.Secure = {}
local S = BS.Secure

local function cfg() return Config.Secure or {} end

-- Player context

local function isDead(src)
    local state = Player(src).state
    local downed = state.bsDowned
    return state.bsDead == true or (downed ~= nil and downed ~= false)
end

S.IsDead = isDead

--- 'admin', 'superadmin', an ace name, or a list of those (any one is enough).
function S.HasPermission(player, permission)
    if type(permission) == 'table' then
        for _, one in ipairs(permission) do
            if S.HasPermission(player, one) then return true end
        end
        return false
    end
    if permission == 'admin' then return player:IsAdmin() end
    if permission == 'superadmin' then return player:IsSuperAdmin() end
    if type(permission) == 'string' then return IsPlayerAceAllowed(player.source, permission) end
    return false
end

function S.Context(src, permission)
    src = tonumber(src)
    local player = src and BS.Players[src]
    if not player then return { loaded = false, dead = false, allowed = false } end
    return {
        loaded  = true,
        dead    = isDead(src),
        allowed = permission == nil or S.HasPermission(player, permission),
        player  = player,
    }
end

-- Other resources get a plain copy: the live object cannot cross an export.
exports('SecureContext', function(src, permission)
    local ctx = S.Context(src, permission)
    local p = ctx.player
    if p then
        ctx.player = {
            source = p.source, charId = p.charId, userId = p.userId, identifier = p.identifier,
            name = p.name, firstName = p.firstName, lastName = p.lastName,
            classId = p.classId, level = p.level, role = p:GetRole(), admin = p:IsAdmin(),
        }
    end
    return ctx
end)

-- Call log (ring buffer)

local buffer, head, size = {}, 0, 0
local sequence = 0
local lastRefusal = {} -- [player|event|reason] = entry still in the buffer
local totals = { calls = 0, refused = 0, errors = 0 }

local function bufferSize()
    return math.max(50, math.min(5000, math.floor(tonumber(cfg().bufferSize) or 500)))
end

local function reset()
    buffer, head, lastRefusal = {}, 0, {}
    size = bufferSize()
end

--- kind: 'ok' | 'refused' | 'error'
function S.Record(event, resource, src, kind, reason, ms)
    local c = cfg()
    src = tonumber(src) or 0

    totals.calls = totals.calls + 1
    if kind == 'refused' then totals.refused = totals.refused + 1
    elseif kind == 'error' then totals.errors = totals.errors + 1 end

    if kind == 'refused' and c.printRefusals then
        print(('^3[BS CORE]^7 %s refused for %d: %s'):format(tostring(event), src, tostring(reason)))
    end

    if c.monitor == false then return end
    if kind == 'ok' and c.logCalls == false then return end
    if size ~= bufferSize() then reset() end

    local now = os.time()
    local key
    if kind == 'refused' then
        key = ('%d|%s|%s'):format(src, tostring(event), tostring(reason))
        local prev = lastRefusal[key]
        if prev and now - prev.at <= (tonumber(c.collapseSeconds) or 30) then
            sequence = sequence + 1
            prev.count, prev.at, prev.ms, prev.seq = prev.count + 1, now, ms or 0, sequence

            local flagAt = tonumber(c.guardFlagAt) or 0
            if flagAt > 0 and prev.count == flagAt and GetResourceState('bs_guard') == 'started' then
                pcall(function()
                    exports.bs_guard:Flag(src, 'secureevent',
                        ('%s refused %d times: %s'):format(tostring(event), prev.count, tostring(reason)),
                        tonumber(c.guardConfidence) or 40)
                end)
            end
            return
        end
    end

    head = head % size + 1
    local old = buffer[head]
    if old and old.key and lastRefusal[old.key] == old then lastRefusal[old.key] = nil end

    local player = BS.Players[src]
    sequence = sequence + 1
    local entry = {
        seq      = sequence,
        at       = now,
        event    = tostring(event),
        resource = tostring(resource or '?'),
        src      = src,
        name     = player and player.name or GetPlayerName(src) or '?',
        charId   = player and player.charId or nil,
        kind     = kind,
        reason   = reason,
        ms       = ms or 0,
        count    = 1,
        key      = key,
    }
    buffer[head] = entry
    if key then lastRefusal[key] = entry end
end

exports('SecureRecord', function(event, resource, src, kind, reason, ms)
    if type(event) ~= 'string' then return end
    if kind ~= 'ok' and kind ~= 'refused' and kind ~= 'error' then return end
    S.Record(event, GetInvokingResource() or resource, src, kind, reason and tostring(reason) or nil, tonumber(ms) or 0)
end)

local function contains(text, needle)
    return tostring(text):lower():find(needle, 1, true) ~= nil
end

--- Newest first. filter = { event = text, player = text or id, refusals = bool, limit = n }
function S.Snapshot(filter)
    filter = type(filter) == 'table' and filter or {}
    local event  = type(filter.event) == 'string' and filter.event ~= '' and filter.event:lower():sub(1, 64) or nil
    local player = filter.player ~= nil and tostring(filter.player) ~= '' and tostring(filter.player):lower():sub(1, 64) or nil
    local refusals = filter.refusals == true
    local limit = math.max(1, math.min(tonumber(cfg().monitorRows) or 200, tonumber(filter.limit) or 1000))

    local rows = {}
    for _, e in pairs(buffer) do
        if (not refusals or e.kind ~= 'ok')
            and (not event or contains(e.event, event) or contains(e.resource, event))
            and (not player or contains(e.name, player) or tostring(e.src) == player) then
            rows[#rows + 1] = e
        end
    end
    table.sort(rows, function(a, b) return a.seq > b.seq end)

    local out = {}
    for i = 1, math.min(#rows, limit) do
        local e = rows[i]
        out[i] = {
            seq = e.seq, at = e.at, event = e.event, resource = e.resource, src = e.src, name = e.name,
            charId = e.charId, kind = e.kind, reason = e.reason, ms = e.ms, count = e.count,
        }
    end
    return {
        rows = out, matched = #rows, size = size ~= 0 and size or bufferSize(),
        totals = { calls = totals.calls, refused = totals.refused, errors = totals.errors },
        monitor = cfg().monitor ~= false, logCalls = cfg().logCalls ~= false,
    }
end

function S.Clear()
    reset()
    totals = { calls = 0, refused = 0, errors = 0 }
end

exports('SecureLog', function(filter) return S.Snapshot(filter) end)

-- Registration for resources that do not include the bridge. The handler then runs through an export call, so prefer BSB.SecureEvent.
exports('SecureEvent', function(name, rules, handler)
    return BSB.SecureEvent(name, rules, handler, GetInvokingResource())
end)

-- F1 console page (bs_config asks, and has already checked the caller is staff).
exports('ConfigExt', function(src, action, payload)
    if GetInvokingResource() ~= 'bs_config' then return { ok = false } end
    if action == 'events.get' then
        return { ok = true, data = S.Snapshot(payload) }
    elseif action == 'events.clear' then
        S.Clear()
        return { ok = true, data = S.Snapshot(payload) }
    end
    return { ok = false }
end)
