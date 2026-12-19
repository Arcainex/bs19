-- bs_zombies - aimed melee finisher: hold aim (RMB) and attack a walker in front of you. Only on a walker that
-- is staggered or at low health (Zombies.Melee.finisherNeedsOpening / finisherLowHealth), checked again by the
-- server. Plays the same paired takedown as cl_execute (cl_takedown_pair.lua): front or rear pair by where you stand.

local F = Zombies.Finisher
if not F then return end
local function M() return Zombies.Melee or {} end

local nextAt = 0
local busy = false
local refused = {}
local MELEE = GetHashKey('GROUP_MELEE')
local UNARMED = GetHashKey('GROUP_UNARMED')

local debugOn = false
local function dbg(fmt, ...)
    if debugOn then print(('[BS MELEE] ' .. fmt):format(...)) end
end
RegisterNetEvent('bs:z:meleeDebug', function() debugOn = not debugOn end)

-- Can this weapon finish at all?
local function weaponOk(weapon)
    if not weapon or weapon == 0 then return false end
    local group = GetWeapontypeGroup(weapon)
    if group == UNARMED then return M().finisherFists ~= false end
    return group == MELEE
end

-- Staggered, or at or under finisherLowHealth of its max health (server hp from the zHp / zMhp state bags)
local function eligible(entry)
    local cfg = M()
    if cfg.finisherNeedsOpening == false then return true, 'any' end
    local ped = entry.ped
    if Zombies.IsStaggered and Zombies.IsStaggered(ped) then return true, 'staggered' end
    if (entry.staggerUntil or 0) > GetGameTimer() then return true, 'staggered' end
    if NetworkGetEntityIsNetworked(ped) then
        local st = Entity(ped).state
        local hp, mhp = tonumber(st and st.zHp), tonumber(st and st.zMhp)
        if hp and mhp and mhp > 0 and hp / mhp <= (tonumber(cfg.finisherLowHealth) or 0.35) then return true, 'low health' end
    end
    return false, nil
end

-- Nearest eligible live walker in front of us within range.
local function target(player)
    if not Zed or not Zed.live then return nil end
    local at = GetEntityCoords(player)
    local fwd = GetEntityForwardVector(player)
    local best, bestDist, bestWhy
    for _, entry in pairs(Zed.live) do
        local ped = entry.ped
        if not entry.dying and ped and DoesEntityExist(ped) and not IsEntityDead(ped)
           and not IsPedRagdoll(ped) and not (entry.def and entry.def.crawls) and not entry.crippled then
            local to = GetEntityCoords(ped) - at
            local d = #to
            if d <= (F.range or 1.6) and d > 0.05 and (not bestDist or d < bestDist) then
                local dot = (to.x * fwd.x + to.y * fwd.y) / d
                if dot >= (F.frontDot or 0.5) then
                    local ok, why = eligible(entry)
                    if ok then best, bestDist, bestWhy = entry, d, why end
                end
            end
        end
    end
    return best, bestWhy
end

local function finish(entry, why)
    busy = true
    refused[entry.id] = nil
    Crumb('finisher', 'id=%s', tostring(entry and entry.id))
    if (F.stamina or 0) > 0 and Zombies.MeleeStamina then Zombies.MeleeStamina(F.stamina) end
    dbg('finisher walker %s (%s)', tostring(entry.id), tostring(why))
    -- Judged when it starts (a stagger can run out before the blow lands); refused -> bs:z:takedownRefused
    TriggerServerEvent('bs:z:takedownStart', entry.id, 'finisher')
    local hp = (entry.def and entry.def.health) or 220
    local function kill()
        if refused[entry.id] or not Zombies.CanTakedownNow() then return end
        -- Server-authoritative: sv_registry re-checks stagger or health before it accepts
        TriggerServerEvent('bs:z:hit', entry.id, hp * 10, true, 'finisher', nil, debugOn)
    end
    local ok, played, failWhy = pcall(Zombies.PlayPairTakedown, entry, {
        source = 'finisher', onHit = kill,
        refused = function() return refused[entry.id] == true end,
    })
    if not ok then
        print(('[BS ZOMBIES] finisher failed: %s'):format(tostring(played)))
        ClearPedTasks(PlayerPedId())
        if Zombies.TakedownCam then Zombies.TakedownCam.End(0) end
        entry.pairHoldUntil = nil
        entry.takedownUntil = nil
        if Zombies.TakedownAbort then Zombies.TakedownAbort(entry, 'finisher-error') end
    elseif not played then
        -- No pair that lines up (too far, no control, misaligned): the walker dies the normal way, never a displaced pair
        dbg('finisher walker %s: no pair (%s), normal kill', tostring(entry.id), tostring(failWhy))
        kill()
    end
    busy = false
end

RegisterNetEvent('bs:z:takedownRefused', function(id)
    id = tonumber(id)
    if id then refused[id] = true end
end)

CreateThread(function()
    while true do
        local wait = 200
        if F.enabled and not busy and Zed and not (Zombies.TakedownBusy and Zombies.TakedownBusy()) then
            local player = PlayerPedId()
            local _, weapon = GetCurrentPedWeapon(player, true)
            local aiming = IsPlayerFreeAiming(PlayerId()) or IsControlPressed(0, 25)

            if weaponOk(weapon) and aiming and not IsEntityDead(player) and not IsPedInAnyVehicle(player, false)
               and not IsPedRagdoll(player) and Zombies.CanTakedownNow and Zombies.CanTakedownNow() then
                wait = 0
                local entry, why = target(player)
                if entry then
                    -- Swallow the normal swing only while a finisher is really on offer
                    DisableControlAction(0, 24, true)
                    DisableControlAction(0, 140, true)
                    DisableControlAction(0, 141, true)
                    DisableControlAction(0, 142, true)
                    if IsDisabledControlJustPressed(0, 24) and GetGameTimer() >= nextAt then
                        nextAt = GetGameTimer() + (F.cooldown or 1500)
                        CreateThread(function() finish(entry, why) end)
                    end
                end
            end
        end
        Wait(wait)
    end
end)
