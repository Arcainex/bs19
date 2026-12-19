-- bs_zombies - shove and stomp (phase 2b). One remappable key (default middle mouse button, FiveM key bindings >
-- "Shove walker / stomp crawler"): a crawler at your feet gets stomped dead (server-checked, bs:z:stomp); otherwise
-- the walker in front of you is pushed off and staggered, no damage (server-checked, bs:z:shove, which sets the
-- shared stagger state and forwards the stumble to the walker's owner). Costs Zombies.Melee.shoveStaminaCost.

local function M() return Zombies.Melee or {} end
local function E() return Zombies.Execute or {} end

local debugOn = false
local function dbg(fmt, ...)
    if debugOn then print(('[BS MELEE] ' .. fmt):format(...)) end
end
RegisterNetEvent('bs:z:meleeDebug', function() debugOn = not debugOn end)

local nextShove, nextStomp, busy = 0, 0, false

local function canAct()
    local ped = PlayerPedId()
    if IsEntityDead(ped) or GetEntityHealth(ped) <= 0 or IsPedRagdoll(ped) or IsPedInAnyVehicle(ped, false) then return false end
    if IsPedSwimming(ped) or IsPedFalling(ped) or IsPedClimbing(ped) or IsEntityAttached(ped) then return false end
    if LocalPlayer.state.bsDowned or LocalPlayer.state.bsTakedown then return false end
    if Zombies.TakedownBusy and Zombies.TakedownBusy() then return false end
    if IsNuiFocused() or IsPauseMenuActive() then return false end
    return true
end

local function crawling(entry)
    if entry.crippled or (entry.def and entry.def.crawls) then return true end
    local ped = entry.ped
    if NetworkGetEntityIsNetworked(ped) then
        local st = Entity(ped).state
        if st and st.zCrawl == true then return true end
    end
    return false
end

-- Nearest walker matching want(entry) within range and in front (dot >= minDot)
local function nearest(range, minDot, want)
    if not Zed or not Zed.live then return nil end
    local player = PlayerPedId()
    local at = GetEntityCoords(player)
    local fwd = GetEntityForwardVector(player)
    local best, bestD
    for _, entry in pairs(Zed.live) do
        local ped = entry.ped
        if not entry.dying and ped and DoesEntityExist(ped) and not IsEntityDead(ped) and want(entry) then
            local to = GetEntityCoords(ped) - at
            local d = math.sqrt(to.x * to.x + to.y * to.y)
            if d <= range and math.abs(to.z) < 2.0 and (not bestD or d < bestD) then
                local dot = d > 0.05 and (to.x * fwd.x + to.y * fwd.y) / d or 1.0
                if dot >= minDot then best, bestD = entry, d end
            end
        end
    end
    return best
end

local function loadDict(dict)
    if Zombies.TakedownLoadDict then return Zombies.TakedownLoadDict(dict) end
    RequestAnimDict(dict)
    local t = GetGameTimer() + 600
    while not HasAnimDictLoaded(dict) and GetGameTimer() < t do Wait(0) end
    return HasAnimDictLoaded(dict)
end

-- Stomp: angled ground strike for the weapon in hand, the kill at stompHitAt through the server
local function stomp(entry)
    local cfg = M()
    local player = PlayerPedId()
    local set = Zombies.TakedownSet and Zombies.TakedownSet(player) or 'fists'
    local anim = Zombies.GroundClip and Zombies.GroundClip(set, player, entry.ped)
    if not anim then return end
    if Zombies.MeleeStamina then Zombies.MeleeStamina(cfg.staminaCost) end
    local ms = Zombies.TakedownClipMs and Zombies.TakedownClipMs(anim.dict, anim.clip) or 1200
    local length = math.max(500, math.min(3000, ms))
    if anim.clip:find('on_spot', 1, true) then
        local zAt, at = GetEntityCoords(entry.ped), GetEntityCoords(player)
        SetEntityHeading(player, GetHeadingFromVector_2d(zAt.x - at.x, zAt.y - at.y))
    end
    TaskPlayAnim(player, anim.dict, anim.clip, 8.0, -8.0, length, 0, 0.0, false, false, false)
    dbg('stomp walker %s clip=%s/%s', tostring(entry.id), anim.dict, anim.clip)
    local t0 = GetGameTimer()
    while GetGameTimer() - t0 < length * (tonumber(cfg.stompHitAt) or 0.45) do
        Wait(0)
        if not DoesEntityExist(entry.ped) or entry.dying or IsEntityDead(PlayerPedId()) then return end
    end
    TriggerEvent('bs:z:localImpact', entry.id, true, true, GetPedBoneCoords(entry.ped, 31086, 0.0, 0.0, 0.0), entry.ped)
    if Zombies.HitStop then Zombies.HitStop() end
    if Zombies.Growl then Zombies.Growl(entry, 'death'); entry.deathGrowled = true end
    TriggerServerEvent('bs:z:stomp', entry.id, debugOn)
end

local function canActAfter()
    local ped = PlayerPedId()
    return not IsEntityDead(ped) and not IsPedRagdoll(ped) and not LocalPlayer.state.bsDowned
end

-- Shove: push clip on the player; at shoveHitMs the walker in front staggers (no damage)
local function shove()
    local cfg = M()
    local player = PlayerPedId()
    local fresh = true
    if Zombies.MeleeStamina then fresh = Zombies.MeleeStamina(tonumber(cfg.shoveStaminaCost) or 8) end
    local sc = E().shoveClip or {}
    local running = IsPedRunning(player) or IsPedSprinting(player)
    local clip = running and sc.running or sc.still
    if sc.dict and clip and loadDict(sc.dict) then
        -- Upper body so you keep your footing and can back off while you push
        TaskPlayAnim(player, sc.dict, clip, 8.0, -8.0, -1, 48, 0.0, false, false, false)
    end
    Wait(math.max(0, math.floor(tonumber(cfg.shoveHitMs) or 220)))
    if not canActAfter() then return end
    local entry = nearest(tonumber(cfg.shoveRange) or 1.7, 0.35, function(e) return not crawling(e) end)
    if not entry then
        dbg('shove: nobody in front')
        return
    end
    local ped = entry.ped
    local side, dx, dy = 'front', 0.0, 0.0
    if Zombies.MeleeSideOf then side, dx, dy = Zombies.MeleeSideOf(ped, GetEntityCoords(player)) end
    local tired = not fresh and cfg.tiredNoStagger ~= false
    local kind = (tired or (cfg.shoveFlinchTypes or {})[entry.typeId or '']) and 'flinch' or 'stagger'
    local applied = false
    if Zombies.MeleeReactLocal then
        applied = Zombies.MeleeReactLocal(ped, kind, side, dx, dy, entry.id, false, tonumber(cfg.shoveStaggerMs) or 1200) == true
    end
    TriggerServerEvent('bs:z:shove', entry.id, kind, side, dx, dy, applied, debugOn)
    dbg('shove walker %s kind=%s side=%s via=%s%s', tostring(entry.id), kind, side, applied and 'local' or 'server',
        tired and ' (tired: flinch only)' or '')
end

local function press()
    local cfg = M()
    if busy or not canAct() then return end
    local now = GetGameTimer()
    if cfg.stomp ~= false and now >= nextStomp then
        local crawler = nearest(tonumber(cfg.stompRange) or 1.5, -1.0, crawling)
        if crawler then
            busy = true
            nextStomp = now + math.max(200, math.floor(tonumber(cfg.stompCooldownMs) or 900))
            CreateThread(function()
                local ok, err = pcall(stomp, crawler)
                if not ok then print(('[BS ZOMBIES] stomp failed: %s'):format(tostring(err))) end
                busy = false
            end)
            return
        end
    end
    if cfg.shove == false or now < nextShove then return end
    busy = true
    nextShove = now + math.max(300, math.floor(tonumber(cfg.shoveCooldownMs) or 1200))
    CreateThread(function()
        local ok, err = pcall(shove)
        if not ok then print(('[BS ZOMBIES] shove failed: %s'):format(tostring(err))) end
        busy = false
    end)
end

RegisterCommand('+bs_shove', press, false)
RegisterCommand('-bs_shove', function() end, false)
RegisterKeyMapping('+bs_shove', L('zed.key_shove'), M().shoveKeyDevice or 'MOUSE_BUTTON', M().shoveKey or 'MOUSE_MIDDLE')
