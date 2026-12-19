-- Faction flags on the client: the flag prop, plus blip, edge ring and entering notice for your own faction's flags.
local Flags = {}
local Props = {}
local Blips = {}
local Inside = {}
local Grounded = {}
local flagOptions = {}
local S = FactionBases.Settings

-- The pole has no collision, so its actions live in a zone at the foot of the pole.
local function registerBase(id, x, y, footZ)
    if flagOptions[id] and GetResourceState('bs_interactions') == 'started' then
        local up = tonumber(S.flagUseHeight) or 0.7
        local radius = tonumber(S.flagUseRadius) or 2.2
        exports.bs_interactions:AddZone('bs_flag_' .. id, vector3(x, y, footZ + up), radius, flagOptions[id])
    end
end

local function notify(kind, msg) TriggerEvent('bs:ui:notify', { type = kind, message = msg, duration = 5000 }) end

local function remove(id)
    flagOptions[id], Grounded[id] = nil, nil
    if GetResourceState('bs_interactions') == 'started' then exports.bs_interactions:RemoveZone('bs_flag_' .. id) end
    local p = Props[id]
    if p and DoesEntityExist(p) then
        DeleteEntity(p)
    end
    Props[id] = nil
    for _, b in ipairs(Blips[id] or {}) do RemoveBlip(b) end
    Blips[id] = nil
end

local function addBlips(flag)
    local safe = flag.kind == 'safezone'
    local area = AddBlipForRadius(flag.x, flag.y, flag.z, (flag.radius or 50.0) + 0.0)
    SetBlipColour(area, safe and 2 or 47); SetBlipAlpha(area, 90)
    local pin = AddBlipForCoord(flag.x, flag.y, flag.z)
    SetBlipSprite(pin, safe and 40 or 38); SetBlipColour(pin, safe and 2 or 47); SetBlipScale(pin, 0.85); SetBlipAsShortRange(pin, false)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(L(safe and 'fb.blip_safezone' or 'fb.blip_outpost'))
    EndTextCommandSetBlipName(pin)
    Blips[flag.id] = { area, pin }
end

local function spawn(flag)
    remove(flag.id)
    if flag.mine then addBlips(flag) end
    -- A bare pole when the game has one: bs_factions flies the faction's own cloth from it.
    local hash
    for _, m in ipairs(S.flagPoleModels or {}) do if IsModelInCdimage(GetHashKey(m)) then hash = GetHashKey(m); break end end
    hash = hash or GetHashKey(S.flagModel)
    if not IsModelInCdimage(hash) then return end
    RequestModel(hash)
    local untilAt = GetGameTimer() + 5000
    while not HasModelLoaded(hash) and GetGameTimer() < untilAt do Wait(0) end
    if not HasModelLoaded(hash) then return end
    -- flag.z is where the pole stands; lift by the model's bottom so the pivot never sinks it
    local mn = GetModelDimensions(hash)
    local object = CreateObjectNoOffset(hash, flag.x, flag.y, flag.z - mn.z, false, false, false)
    if not object or object==0 or not DoesEntityExist(object)then SetModelAsNoLongerNeeded(hash);return end
    SetEntityAsMissionEntity(object,true,true)
    SetEntityCollision(object,false,false)
    Entity(object).state:set('bsProtected',true,false)
    SetEntityHeading(object, flag.heading or 0.0); FreezeEntityPosition(object, true)
    SetModelAsNoLongerNeeded(hash)
    Props[flag.id] = object
    Grounded[flag.id] = nil
    do
        -- The pole has collision disabled. Offer the actions at its foot.
        local opts = { { label = L('fb.i_status'), icon = 'flag', event = 'bs:factionBases:flagStatus', args = { id = flag.id } } }
        if flag.mine then
            -- the server says which removal modes are switched on, and checks the choice again
            if flag.rmDecay ~= false then
                opts[#opts + 1] = { label = L('fb.i_remove_decay'), icon = 'hand', event = 'bs:factionBases:pickup', args = { id = flag.id, mode = 'decay' } }
            end
            if flag.rmAll == true then
                opts[#opts + 1] = { label = L('fb.i_remove_all'), icon = 'trash', event = 'bs:factionBases:pickup', args = { id = flag.id, mode = 'all' } }
            end
        elseif flag.kind == 'outpost' then
            opts[#opts + 1] = { label = L('fb.i_reclaim'), icon = 'warning', event = 'bs:factionBases:reclaim', args = { id = flag.id } }
        end
        flagOptions[flag.id] = opts
        registerBase(flag.id, flag.x, flag.y, flag.z)
    end
end

local lastKey
local function sync(list)
    local key = json.encode(list or {})
    if key == lastKey then return end -- the 30 s refresh is usually a no-op
    lastKey = key
    for id in pairs(Props) do remove(id) end
    for id in pairs(Blips) do remove(id) end
    Flags = list or {}
    for _, flag in ipairs(Flags) do spawn(flag) end -- server sets flag.mine
end
RegisterNetEvent('bs:factionBases:sync', function(list) CreateThread(function() sync(list) end) end)

-- For bs_factions banners: where each flag stands and which faction owns it.
exports('FlagList', function()
    local out = {}
    for _, f in ipairs(Flags) do
        out[#out + 1] = { id = f.id, factionId = f.factionId, entity = Props[f.id], x = f.x, y = f.y, z = f.z, heading = f.heading }
    end
    return out
end)

AddEventHandler('bs:factionBases:flagStatus', function()
    CreateThread(function()
        local r = BSB.Await('factionBases:status', 6000)
        if r and r.nearby then
            notify('info', L('fb.flag_info', { kind = L('fb.kind_' .. tostring(r.nearby.kind)), r = math.floor(r.nearby.radius or 0) }))
        end
    end)
end)
local function argsOf(data) return (data and data.args) or data or {} end

AddEventHandler('bs:factionBases:reclaim', function(data)
    local id = argsOf(data).id
    CreateThread(function()
        local r = BSB.Await('factionBases:reclaim', 8000, id)
        if r and r.error then notify('warn', r.error) elseif r and r.ok then notify('success', L('fb.reclaim_started')) end
    end)
end)
-- Leader removes the flag. decay = the base falls apart slowly, all = it comes down now.
-- Either way part of the materials go into a salvage crate at the flag. The first press only explains.
local confirmAt = {}
AddEventHandler('bs:factionBases:pickup', function(data)
    local a = argsOf(data)
    local id, mode = a.id, a.mode == 'all' and 'all' or 'decay'
    if not id then return end
    CreateThread(function()
        local key = id .. mode
        if not confirmAt[key] or GetGameTimer() > confirmAt[key] then
            local info = BSB.Await('factionBases:flagPieces', 6000, id)
            if info and info.error then return notify('warn', info.error) end
            confirmAt[key] = GetGameTimer() + 8000
            notify('info', L(mode == 'all' and 'fb.remove_all_ask' or 'fb.remove_decay_ask',
                { n = info and info.n or 0, pct = info and info.pct or 0, h = info and info.hours or 0 }))
            return
        end
        confirmAt[key] = nil
        local r = BSB.Await('factionBases:pickupFlag', 8000, id, mode)
        if r and r.error then notify('warn', r.error)
        elseif r and r.ok then
            -- the server reports the mode it used, which is not always the one that was asked for
            local used = (r.mode == 'all' or r.mode == 'decay') and r.mode or mode
            notify('success', L(used == 'all' and 'fb.removed_all' or 'fb.removed_decay', { n = r.n or 0 }))
        end
    end)
end)

-- Where the pole's foot belongs: the first solid surface just under the spot the leader planted it on.
-- A ray takes map geometry and objects, so a built floor counts as well as the terrain, and the search is
-- clamped to flagSeatDrop/flagSeatRise so a flag on an upper floor or on a slope is never dragged down to
-- the ground far below it. Returns nil when nothing solid is in that band: then the planted height stands.
local function seatZ(flag, obj)
    local rise = math.max(0.0, tonumber(S.flagSeatRise) or 1.0)
    local drop = math.max(0.0, tonumber(S.flagSeatDrop) or 1.5)
    if drop <= 0.0 then return nil end
    local top, bottom = flag.z + rise, flag.z - drop
    local probe = StartShapeTestLosProbe(flag.x, flag.y, top, flag.x, flag.y, bottom, 1 + 16, obj, 4)
    local tries = 0
    while tries <= 60 do
        local state, hit, pos = GetShapeTestResult(probe)
        if state ~= 1 then
            -- the hit flag comes back as a boolean on some builds and as 0/1 on others
            if (hit == true or hit == 1) and pos and pos.z <= top and pos.z >= bottom then return pos.z end
            break
        end
        tries = tries + 1
        Wait(0)
    end
    local ok, gz = GetGroundZFor_3dCoord(flag.x, flag.y, top, false)
    if ok and gz <= top and gz >= bottom then return gz end
    return nil
end

-- Re-seat flags on their surface once collision is loaded nearby
CreateThread(function()
    while true do
        Wait(2000)
        local me = GetEntityCoords(PlayerPedId())
        for _, flag in ipairs(Flags) do
            local obj = Props[flag.id]
            if obj and DoesEntityExist(obj) and not Grounded[flag.id] and #(me - vector3(flag.x, flag.y, flag.z)) < 80.0 then
                RequestCollisionAtCoord(flag.x, flag.y, flag.z)
                if HasCollisionLoadedAroundEntity(obj) then
                    local z = seatZ(flag, obj) or (flag.z + 0.0)
                    local mn = GetModelDimensions(GetEntityModel(obj))
                    SetEntityCoordsNoOffset(obj, flag.x, flag.y, z - mn.z, false, false, false)
                    Grounded[flag.id] = z
                    registerBase(flag.id, flag.x, flag.y, z)
                end
            end
        end
    end
end)

-- Diagnostic for the flag use point: prints to F8 what the client thinks about every flag near you.
RegisterCommand('flagseat', function()
    local me = GetEntityCoords(PlayerPedId())
    local up = tonumber(S.flagUseHeight) or 0.7
    local radius = tonumber(S.flagUseRadius) or 2.2
    print(('^3[flagseat]^7 you are at %.2f %.2f %.2f, use point %.2f m up, reach %.2f m'):format(me.x, me.y, me.z, up, radius))
    local n = 0
    for _, flag in ipairs(Flags) do
        if #(me - vector3(flag.x, flag.y, flag.z)) < 120.0 then
            n = n + 1
            local seated = Grounded[flag.id]
            local obj = Props[flag.id]
            local objZ = (obj and DoesEntityExist(obj)) and GetEntityCoords(obj).z or nil
            local zone = vector3(flag.x, flag.y, (seated or flag.z) + up)
            print(('^3[flagseat]^7 flag #%s %s: planted z %.2f, seated %s, prop z %s, use point %.2f, you are %.2f m from it (%s)')
                :format(tostring(flag.id), tostring(flag.kind), flag.z, seated and ('%.2f'):format(seated) or 'not yet',
                    objZ and ('%.2f'):format(objZ) or 'no prop', zone.z, #(me - zone), #(me - zone) <= radius and 'in reach' or 'out of reach'))
        end
    end
    if n == 0 then print('^3[flagseat]^7 no flag within 120 m (safezone flags of other factions are never sent to you)') end
end, false)

local function refresh()
    local r = BSB.Await('factionBases:status', 8000)
    if r and r.ok then sync(r.flags) end
end

-- Faction changes have no event, so ask again now and then.
CreateThread(function()
    Wait(1200)
    while true do
        refresh()
        Wait(30000)
    end
end)

-- Entering notice and edge ring, own safezone flags only.
CreateThread(function()
    while true do
        local sleep = 1000
        local me = GetEntityCoords(PlayerPedId())
        for _, flag in ipairs(Flags) do
            if flag.mine and flag.kind == 'safezone' then
                local r = (flag.radius or 50.0) + 0.0
                local d = #(vector2(me.x, me.y) - vector2(flag.x, flag.y))
                local inside = d <= r
                if inside ~= (Inside[flag.id] or false) then
                    Inside[flag.id] = inside
                    notify(inside and 'success' or 'info', L(inside and 'fb.enter_safezone' or 'fb.leave_safezone'))
                end
                if S.edgeMarker and math.abs(d - r) < 40.0 then
                    sleep = 0
                    DrawMarker(1, flag.x, flag.y, flag.z - 2.0, 0, 0, 0, 0, 0, 0, r * 2.0, r * 2.0, 4.0, 90, 200, 120, 40, false, false, 2, false, nil, nil, false)
                end
            end
        end
        Wait(sleep)
    end
end)

AddEventHandler('onClientResourceStart', function(name)
    if name == 'bs_interactions' then
        for _, flag in ipairs(Flags) do registerBase(flag.id, flag.x, flag.y, Grounded[flag.id] or flag.z) end
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name == GetCurrentResourceName() then for id in pairs(Props) do remove(id) end; for id in pairs(Blips) do remove(id) end end
end)
