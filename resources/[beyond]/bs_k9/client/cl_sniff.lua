-- bs_k9 - sniffing caches. While the dog follows you on foot this asks the server every few seconds whether there is
-- a cache near the DOG. The server decides and only then sends that one cache's position. The dog runs to it and
-- points; a ground marker and an ALT option appear for you only.
local C = K9
local S = C.Sniff
local marked = {}      -- [id] = { at = vector3, untilAt = GetGameTimer() deadline }
local lastAsk, busy, lastSync = 0, false, -15000

local function zoneId(id) return 'k9cache:' .. id end

local function ground(x, y, z)
    local found, gz = GetGroundZFor_3dCoord(x, y, z + 3.0, false)
    return vector3(x, y, found and gz or z)
end

local function unmark(id)
    marked[id] = nil
    if GetResourceState('bs_interactions') == 'started' then
        pcall(function() exports.bs_interactions:RemoveZone(zoneId(id)) end)
    end
end

local function mark(c)
    local at = ground(c.x, c.y, c.z)
    marked[c.id] = { at = at, untilAt = GetGameTimer() + (tonumber(c.expiresIn) or S.revealMinutes * 60) * 1000 }
    if GetResourceState('bs_interactions') == 'started' then
        exports.bs_interactions:AddZone(zoneId(c.id), at, S.openRange, {
            { labelKey = 'k9.cache_dig', event = 'bs:k9:dig', icon = 'hand', args = { id = c.id },
              filters = { onFoot = true, playerStateFalse = 'bsCuffed' } },
        })
    end
end

-- The dog goes to the spot and points at the ground.
local function show(c)
    local dog = BSK9.Dog()
    local s = BSK9.state
    if not dog or not s then return end
    if not BSK9.Claim('sniff', 14000) then return end
    local at = ground(c.x, c.y, c.z)
    BSK9.Notify(L('k9.sniff_found', { name = s.name or '' }), 'success', 4500)
    ClearPedTasks(dog)
    TaskFollowNavMeshToCoord(dog, at.x, at.y, at.z, 2.0, 12000, 1.2, 0, 0.0)
    CreateThread(function()
        local untilAt = GetGameTimer() + 12000
        while GetGameTimer() < untilAt do
            Wait(250)
            local d = BSK9.Dog()
            if not d or BSK9.Layer() ~= 'sniff' then return end
            if #(GetEntityCoords(d) - at) < 2.2 then break end
        end
        local d = BSK9.Dog()
        if d and BSK9.Layer() == 'sniff' then
            TaskTurnPedToFaceCoord(d, at.x, at.y, at.z, 600)
            Wait(600)
            BSK9Anim.Play(d, s.model, 'pointLow', false, 2500)
            BSK9Anim.Bark(d, s.model)
            Wait(2500)
        end
        BSK9.Release('sniff')
    end)
end

CreateThread(function()
    while true do
        Wait(1000)
        if C.enabled and S.enabled and not busy and BSK9.Idle() and GetGameTimer() - lastAsk >= S.interval then
            lastAsk = GetGameTimer(); busy = true
            local r = BSB.Await('k9:sniff', 6000)
            busy = false
            if r and r.ok and r.found and r.id and not marked[r.id] then
                mark(r); show(r)
            end
        end
        local now = GetGameTimer()
        for id, m in pairs(marked) do if now > m.untilAt then unmark(id) end end
    end
end)

-- Marker, drawn only near a marked cache.
CreateThread(function()
    while true do
        local delay = 1000
        if next(marked) then
            local me = GetEntityCoords(PlayerPedId())
            for id, m in pairs(marked) do
                local d = #(me - m.at)
                -- Found from further than collision streams: snap the spot to the ground again once close.
                if not m.grounded and d < 60.0 then
                    local found, gz = GetGroundZFor_3dCoord(m.at.x, m.at.y, m.at.z + 3.0, false)
                    if found then
                        m.grounded = true
                        if math.abs(gz - m.at.z) > 0.3 then
                            local keep = m.untilAt
                            mark({ id = id, x = m.at.x, y = m.at.y, z = gz })
                            marked[id].untilAt, marked[id].grounded = keep, true
                            m = marked[id]
                        end
                    end
                end
                if d < S.markerRange then
                    delay = 0
                    DrawMarker(27, m.at.x, m.at.y, m.at.z + 0.05, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.1, 1.1, 1.0,
                        196, 160, 92, 150, false, false, 2, false, nil, nil, false)
                end
            end
        end
        Wait(delay)
    end
end)

AddEventHandler('bs:k9:dig', function(payload)
    local id = payload and payload.args and payload.args.id
    if type(id) ~= 'string' or not marked[id] or busy then return end
    CreateThread(function()
        busy = true
        local r = BSK9.Action('k9:cacheStart', id)
        if r.ok then
            local ok, done = pcall(function()
                return exports.bs_interactions:RunSearch(L('k9.cache_digging'), r.duration, { pose = 'kneel' })
            end)
            if ok and done and not IsEntityDead(PlayerPedId()) then
                local o = BSK9.Action('k9:cacheOpen', id)
                if o.ok then unmark(id) end
            end
        end
        busy = false
    end)
end)

-- Re-draw what the server says is still marked for this character (rejoin, resource restart).
AddEventHandler('bs:k9:changed', function(s)
    if not s then for id in pairs(marked) do unmark(id) end; return end
    if not C.enabled or GetGameTimer() - lastSync < 15000 then return end
    lastSync = GetGameTimer()
    CreateThread(function()
        local r = BSB.Await('k9:revealed', 6000)
        if r and r.ok then for _, c in ipairs(r.caches or {}) do if not marked[c.id] then mark(c) end end end
    end)
end)
AddEventHandler('onResourceStop', function(res) if res == GetCurrentResourceName() then for id in pairs(marked) do unmark(id) end end end)

function BSK9SniffDebug()
    local out = {}
    for id, m in pairs(marked) do out[#out + 1] = ('%s %.0fm %ds'):format(id, #(GetEntityCoords(PlayerPedId()) - m.at), math.floor((m.untilAt - GetGameTimer()) / 1000)) end
    return { lastAsk = lastAsk, marked = out }
end
