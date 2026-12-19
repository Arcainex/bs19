-- Standing NPCs (traders, trainers, camp NPCs) put on the ground they were placed over.
--   exports.bs_core:SettlePedOnGround(ped, x, y, z, opts) -> ok, groundZ   (blocks, call it from a thread)
--   exports.bs_core:NpcGroundGap(ped) -> metres from the ped's root to the surface under it (about 1.0 when standing)
-- z is the authored feet height. The surface is searched from z + rise down to z - drop, so a ped on an upper floor
-- or a ymap platform is never dragged to the terrain below it. opts: rise, drop, timeout, settle, freeze, tag.
-- A ped tagged with opts.tag shows up in /npcground.

local G = Config.NpcGround or {}

local function num(v, d) v = tonumber(v); if v == nil then return d end; return v end

-- First solid surface going down through the band: map, buildings and objects (ymap props, built floors) all count.
local function probe(x, y, z, rise, drop, ignore)
    local top, bottom = z + rise, z - drop
    local handle = StartShapeTestLosProbe(x, y, top, x, y, bottom, 1 + 16, ignore or 0, 7)
    local deadline = GetGameTimer() + 500
    while GetGameTimer() < deadline do
        local state, hit, pos = GetShapeTestResult(handle)
        if state ~= 1 then
            if (hit == true or hit == 1) and pos and pos.z <= top and pos.z >= bottom then return pos.z end
            break
        end
        Wait(0)
    end
    local ok, gz = GetGroundZFor_3dCoord(x, y, top, false)
    if ok and gz <= top and gz >= bottom then return gz end
    return nil
end

local function SettlePedOnGround(ped, x, y, z, opts)
    opts = type(opts) == 'table' and opts or {}
    if not ped or not DoesEntityExist(ped) then return false end
    x, y, z = x + 0.0, y + 0.0, z + 0.0
    local rise = num(opts.rise, num(G.probeRise, 2.0))
    local drop = num(opts.drop, num(G.probeDrop, 4.0))
    local timeout = num(opts.timeout, num(G.collisionTimeoutMs, 5000))
    local settle = num(opts.settle, num(G.settleMs, 1500))
    local freeze = opts.freeze ~= false

    if opts.tag then
        local st = Entity(ped).state
        if st then st:set('bsCampNpc', tostring(opts.tag), false) end
    end

    -- Hold it still where it was created until the collision under it has streamed in.
    FreezeEntityPosition(ped, true)
    local deadline = GetGameTimer() + timeout
    repeat
        if not DoesEntityExist(ped) then return false end
        RequestCollisionAtCoord(x, y, z)
        if HasCollisionLoadedAroundEntity(ped) then break end
        Wait(100)
    until GetGameTimer() > deadline
    if not DoesEntityExist(ped) or not HasCollisionLoadedAroundEntity(ped) then return false end

    local gz = probe(x, y, z, rise, drop, ped)
    if not gz then return false end

    -- Feet on the surface, then let the capsule come to rest on it before freezing.
    SetEntityCoords(ped, x, y, gz, false, false, false, false)
    FreezeEntityPosition(ped, false)
    local still, ends = 0, GetGameTimer() + settle
    while GetGameTimer() < ends and still < 3 do
        Wait(100)
        if not DoesEntityExist(ped) then return false end
        local v = GetEntityVelocity(ped)
        if not IsPedFalling(ped) and math.abs(v.z) < 0.05 then still = still + 1 else still = 0 end
    end
    if not DoesEntityExist(ped) then return false end
    local c = GetEntityCoords(ped)
    if c.z < gz - 0.5 or c.z > gz + 2.0 then
        -- fell through or got thrown: put it back on the surface found
        SetEntityCoords(ped, x, y, gz, false, false, false, false)
    end
    if freeze then FreezeEntityPosition(ped, true) end

    local st = Entity(ped).state
    if st then st:set('bsGroundZ', gz, false) end
    return true, gz
end
exports('SettlePedOnGround', SettlePedOnGround)

local function NpcGroundGap(ped)
    if not ped or not DoesEntityExist(ped) then return nil end
    local c = GetEntityCoords(ped)
    local gz = probe(c.x, c.y, c.z, 0.2, 30.0, ped)
    return gz and (c.z - gz) or nil, gz
end
exports('NpcGroundGap', NpcGroundGap)

-- /npcground (admin, server side checks the ace): every tagged NPC near you with its height over the surface.
local function draw3d(x, y, z, text)
    local on, sx, sy = World3dToScreen2d(x, y, z)
    if not on then return end
    SetTextScale(0.32, 0.32); SetTextFont(4); SetTextCentre(true); SetTextOutline()
    SetTextColour(255, 255, 255, 230)
    BeginTextCommandDisplayText('STRING'); AddTextComponentSubstringPlayerName(text); EndTextCommandDisplayText(sx, sy)
end

RegisterNetEvent('bs:core:npcground', function(radius)
    radius = num(radius, num(G.debugRadius, 80.0))
    local stand, tol = num(G.standHeight, 1.0), num(G.tolerance, 0.25)
    local me = GetEntityCoords(PlayerPedId())
    local rows = {}
    for _, ped in ipairs(GetGamePool('CPed')) do
        local st = Entity(ped).state
        local tag = st and st.bsCampNpc
        if tag then
            local d = #(GetEntityCoords(ped) - me)
            if d <= radius then
                local gap = NpcGroundGap(ped)
                local verdict = not gap and 'NO SURFACE'
                    or gap > stand + tol and ('FLOATING +%.2f'):format(gap - stand)
                    or gap < stand - tol and ('SUNK %.2f'):format(gap - stand)
                    or 'on ground'
                rows[#rows + 1] = { ped = ped, tag = tag, d = d, gap = gap, verdict = verdict, seated = st.bsGroundZ ~= nil }
            end
        end
    end
    table.sort(rows, function(a, b) return a.d < b.d end)
    local function say(t) TriggerEvent('chat:addMessage', { args = { '^3[npcground]', t } }) end
    say(('%d camp NPC(s) within %.0f m. Standing = root %.2f m (+/- %.2f) over the surface.'):format(#rows, radius, stand, tol))
    for _, r in ipairs(rows) do
        local line = ('%s  %.1f m away  root %s m over surface  %s  %s'):format(r.tag, r.d,
            r.gap and ('%.2f'):format(r.gap) or '?', r.verdict, r.seated and 'seated' or 'NOT SEATED (waiting for collision)')
        say(line); print('[npcground] ' .. line)
    end
    -- labels over their heads for a while, so one screenshot shows it
    local ends = GetGameTimer() + num(G.debugLabelMs, 15000)
    CreateThread(function()
        while GetGameTimer() < ends do
            for _, r in ipairs(rows) do
                if DoesEntityExist(r.ped) then
                    local c = GetEntityCoords(r.ped)
                    draw3d(c.x, c.y, c.z + 1.15, ('%s  %s  %s'):format(r.tag, r.gap and ('%.2f m'):format(r.gap) or '?', r.verdict))
                end
            end
            Wait(0)
        end
    end)
end)
