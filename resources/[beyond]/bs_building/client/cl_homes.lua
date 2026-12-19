-- Homes, client side: the claim check needs the map interior and door props, and the map doors inside a
-- locked home stay shut until an authorised player operates the lock.

local H = Building.Homes
local Homes = {}
local Mine = {}
Building.HomeMine = Mine

-- Door detection. The model name is the cheap test; plenty of interior doors are not named 'door' or
-- 'gate', so an object that fails it is asked about by position: the door system knows every map door.
local doorModel = {}
local doorAt = {}

local function namedDoor(obj)
    local model = GetEntityModel(obj)
    local known = doorModel[model]
    if known == nil then
        local name = tostring(GetEntityArchetypeName(obj) or ''):lower()
        known = name:find('door', 1, true) ~= nil or name:find('gate', 1, true) ~= nil
        doorModel[model] = known
    end
    return known
end

-- The door system id of this object, or false when it does not know it. Cached per model and spot:
-- registration is per door, not per model.
local function systemDoor(obj)
    local model = GetEntityModel(obj)
    local at = GetEntityCoords(obj)
    local key = ('%s|%d|%d|%d'):format(model, math.floor(at.x), math.floor(at.y), math.floor(at.z))
    local known = doorAt[key]
    if known == nil then
        local found, hash = DoorSystemFindExistingDoor(at.x, at.y, at.z, model)
        known = ((found == true or found == 1) and hash) or false
        doorAt[key] = known
    end
    return known
end

local function isDoor(obj)
    if namedDoor(obj) then return true end
    return systemDoor(obj) ~= false
end

-- Map objects near a point: props made by scripts (base pieces included) are mission entities.
local function objectsNear(pos, range)
    local out = {}
    for _, obj in ipairs(GetGamePool('CObject')) do
        if not IsEntityAMissionEntity(obj) and #(GetEntityCoords(obj) - pos) <= range then out[#out + 1] = obj end
    end
    return out
end

local function doorNear(pos, range)
    for _, obj in ipairs(objectsNear(pos, range)) do
        if isDoor(obj) then return true end
    end
    return false
end

-- Adds what the server cannot see to a claim request.
function Building.PlaceAt(d, t)
    if d and d.home then
        local int = GetInteriorFromEntity(PlayerPedId())
        if int == 0 then int = GetInteriorAtCoords(t.x, t.y, t.z) end
        t.int = int
        t.door = doorNear(vector3(t.x, t.y, t.z), tonumber(H.doorRange) or 2.5)
    end
    return t
end

local function refresh()
    local res = BSB.Await('build:homes', 8000)
    if not res or not res.ok then return end
    Homes = res.homes or {}
    for k in pairs(Mine) do Mine[k] = nil end
    for _, h in ipairs(Homes) do if h.m then Mine[h.id] = true end end
end

RegisterNetEvent('bs:building:homes', function() CreateThread(refresh) end)
-- Joining or leaving a faction or squad changes which homes are mine: ask again instead of waiting a minute.
RegisterNetEvent('bs:factions:sync', function() CreateThread(refresh) end)
RegisterNetEvent('bs:squad:sync', function() CreateThread(refresh) end)

CreateThread(function()
    while not exports.bs_core:IsLoaded() do Wait(500) end
    while true do
        refresh()
        Wait(60000)
    end
end)

AddEventHandler('bs:building:act:homeLock', function(payload)
    local id = payload and payload.args and payload.args.id
    if not id then return end
    CreateThread(function() BSB.Await('build:home:lock', 6000, id) end)
end)

-- Holding doors shut. A frozen door still swings on its hinge, so the locking is done by the door
-- system: every door of the home is taken over, shut and locked, and handed back when it opens up.
local held = {}   -- [door object] = { hash = door system id, added = true when we registered it }

local function shut(obj)
    local h = held[obj]
    if not h then
        local hash = systemDoor(obj)
        local added = false
        if not hash then
            local at = GetEntityCoords(obj)
            hash = GetHashKey(('bs_home_door_%d_%d_%d'):format(math.floor(at.x * 10), math.floor(at.y * 10), math.floor(at.z * 10)))
            AddDoorToSystem(hash, GetEntityModel(obj), at.x, at.y, at.z, false, false, false)
            added = true
        end
        h = { hash = hash, added = added }
        held[obj] = h
        FreezeEntityPosition(obj, true)
    end
    -- re-asserted every pass: the engine keeps putting a door back the way the map wants it
    DoorSystemSetDoorState(h.hash, 1, false, true)
    DoorSystemSetOpenRatio(h.hash, 0.0, false, true)
end

local function release(obj)
    local h = held[obj]
    held[obj] = nil
    if h then
        DoorSystemSetDoorState(h.hash, 0, false, true)
        if h.added then RemoveDoorFromSystem(h.hash) end
    end
    if DoesEntityExist(obj) then FreezeEntityPosition(obj, false) end
end

CreateThread(function()
    while true do
        local wait = 2500
        local me = GetEntityCoords(PlayerPedId())
        local near = {}
        for _, h in ipairs(Homes) do
            -- Membership grants permission to operate the lock. The door state is shared by everyone.
            if h.l then
                local c = vector3(h.x, h.y, h.z)
                if #(me - c) <= h.r + 40.0 then near[#near + 1] = { c = c, r = h.r } end
            end
        end
        local want = {}
        if #near > 0 then
            wait = 1000
            -- every door of the home, not just the first one found
            for _, obj in ipairs(GetGamePool('CObject')) do
                if not IsEntityAMissionEntity(obj) then
                    local at = GetEntityCoords(obj)
                    for _, h in ipairs(near) do
                        if #(at - h.c) <= h.r then
                            if isDoor(obj) then want[obj] = true end
                            break
                        end
                    end
                end
            end
        end
        for obj in pairs(held) do
            if not want[obj] or not DoesEntityExist(obj) then release(obj) end
        end
        for obj in pairs(want) do shut(obj) end
        Wait(wait)
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for obj in pairs(held) do release(obj) end
end)
