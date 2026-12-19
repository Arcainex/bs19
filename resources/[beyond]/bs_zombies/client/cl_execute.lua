-- BeyondSurvival - zombies: takedowns. ALT menu "Take down" on a walker that is down, staggered, or has not
-- noticed you standing behind it (Zombies.Melee.takedownMenu), and the automatic takedown the server asks for on
-- a killing melee blow (bs:z:autoTakedown, Zombies.Melee.autoTakedown). Standing walkers get a paired two-body
-- clip (cl_takedown_pair.lua), walkers on the ground a stomp or ground strike. The server owns the kill.

local E = Zombies.Execute
local function M() return Zombies.Melee or {} end
local nextExecute = 0
local busy = false
local refused = {}      -- [id] = true once the server said no to the current attempt
local offered = {}      -- [ped] = id we put a "Take down" option on

local debugOn = false
local function dbg(fmt, ...)
    if debugOn then print(('[BS MELEE] ' .. fmt):format(...)) end
end
RegisterNetEvent('bs:z:meleeDebug', function() debugOn = not debugOn end)

-- Takedowns need a living, standing player: not dead, downed, ragdolled, carrying or being carried
local function canTakedown()
    local ped = PlayerPedId()
    if IsEntityDead(ped) or GetEntityHealth(ped) <= 0 or IsPedRagdoll(ped) then return false end
    if LocalPlayer.state.bsDowned then return false end
    if IsEntityAttached(ped) or IsPedInAnyVehicle(ped, false) then return false end
    if GetResourceState('bs_medical') == 'started' then
        local ok, v = pcall(function() return exports.bs_medical:IsDowned() end)
        if ok and v then return false end
        ok, v = pcall(function() return exports.bs_medical:IsCarrying() end)
        if ok and v then return false end
    end
    return true
end
Zombies.CanTakedownNow = canTakedown
function Zombies.TakedownBusy() return busy end

local function isCrawler(entry)
    return entry.crippled == true or (entry.def ~= nil and entry.def.crawls == true)
end

-- Why this walker can be taken down right now: 'down', 'stagger', 'behind', or nil.
local function reasonFor(entry, at)
    local zed = entry.ped
    if entry.dying or not zed or not DoesEntityExist(zed) or IsEntityDead(zed) then return nil end
    if isCrawler(entry) or IsPedRagdoll(zed) or IsPedGettingUp(zed) then return 'down' end
    if (entry.staggerUntil or 0) > GetGameTimer() then return 'stagger' end
    if Zombies.IsStaggered and Zombies.IsStaggered(zed) then return 'stagger' end
    if E.onlyUnaware and (entry.state == 'hunting' or entry.state == 'hunt' or entry.state == 'grab') then return nil end
    if Zombies.TakedownBehind(zed, at) then return 'behind' end
    return nil
end

local function entryByPed(ped)
    if not Zed or not Zed.live or not ped then return nil end
    for _, entry in pairs(Zed.live) do
        if entry.ped == ped then return entry end
    end
end

local function sendKill(entry, token)
    if refused[entry.id] or not canTakedown() then return end
    -- Reported like any other kill, so the server owns the death and everybody sees the same body
    TriggerServerEvent('bs:z:hit', entry.id, (entry.def and entry.def.health or 220) * 10, true, 'execution', token, debugOn)
end

-- Walker on the ground: one stomp or ground strike for the weapon in hand, the kill at stompHitAt
local function playGround(entry)
    local player = PlayerPedId()
    local set = Zombies.TakedownSet(player)
    local anim = Zombies.GroundClip(set, player, entry.ped)
    if not anim then sendKill(entry); return end
    local length = math.max(500, math.min(3000, Zombies.TakedownClipMs(anim.dict, anim.clip)))
    if anim.clip:find('on_spot', 1, true) then
        -- The angled clips already strike toward the body; the on-the-spot one needs us to face it
        local zAt, at = GetEntityCoords(entry.ped), GetEntityCoords(player)
        SetEntityHeading(player, GetHeadingFromVector_2d(zAt.x - at.x, zAt.y - at.y))
    end
    TaskPlayAnim(player, anim.dict, anim.clip, 8.0, -8.0, length, 0, 0.0, false, false, false)
    dbg('takedown ground walker %s clip=%s/%s', tostring(entry.id), anim.dict, anim.clip)
    local started, sent = GetGameTimer(), false
    while GetGameTimer() - started < length do
        Wait(0)
        if refused[entry.id] or not canTakedown() then break end
        if not sent and GetGameTimer() - started >= length * (tonumber(M().stompHitAt) or 0.45) then
            sent = true
            if DoesEntityExist(entry.ped) then
                TriggerEvent('bs:z:localImpact', entry.id, true, true, GetPedBoneCoords(entry.ped, 31086, 0.0, 0.0, 0.0), entry.ped)
            end
            if Zombies.Growl then Zombies.Growl(entry, 'death'); entry.deathGrowled = true end
            sendKill(entry)
        end
    end
    if refused[entry.id] or not sent then StopAnimTask(player, anim.dict, anim.clip, 4.0) end
end

local function run(entry, reason)
    if reason == 'down' then return playGround(entry) end
    local way = (reason == 'behind' and M().takedownStealth ~= false) and 'stealth' or nil
    local ok, why = Zombies.PlayPairTakedown(entry, {
        source = 'menu', way = way,
        onHit = function() sendKill(entry) end,
        refused = function() return refused[entry.id] == true end,
    })
    if not ok then
        -- Nothing moved: the walker just dies the normal way
        dbg('takedown menu walker %s: no pair (%s), normal kill', tostring(entry.id), tostring(why))
        sendKill(entry)
    end
end

--- Starts an ALT menu takedown on this walker. Returns true if it started.
local function takedown(entry)
    if busy or not E.enabled or M().takedownMenu == false or not entry then return false end
    local now = GetGameTimer()
    if now < nextExecute or not canTakedown() then return false end
    local player = PlayerPedId()
    local at = GetEntityCoords(player)
    local reason = reasonFor(entry, at)
    if not reason then return false end
    if #(GetEntityCoords(entry.ped) - at) > (E.range or 2.0) + 0.3 then return false end

    busy = true
    nextExecute = now + (E.cooldown or 1200)
    refused[entry.id] = nil
    entry.takedownUntil = now + 6000
    Crumb('execute', 'id=%s %s', tostring(entry.id), reason)

    -- Knocked over by anything: the server only knows about melee staggers, so say so first
    if reason == 'down' and not isCrawler(entry) then TriggerServerEvent('bs:z:staggered', entry.id) end
    -- The server judges the takedown now, not when the hit lands
    TriggerServerEvent('bs:z:takedownStart', entry.id)

    LocalPlayer.state:set('bsTakedown', true, false)
    CreateThread(function()
        local ok, err = pcall(run, entry, reason)
        if not ok then
            print(('[BS ZOMBIES] takedown failed: %s'):format(tostring(err)))
            ClearPedTasks(PlayerPedId())
            if Zombies.TakedownCam then Zombies.TakedownCam.End(0) end
            -- The walker's clip stops too, and it is put back on the surface if the clip left it under
            if Zombies.TakedownAbort then Zombies.TakedownAbort(entry, 'takedown-error') end
        end
        entry.takedownUntil = nil
        entry.pairHoldUntil = nil
        LocalPlayer.state:set('bsTakedown', false, false)
        busy = false
    end)
    return true
end

Zombies.Takedown = takedown

exports('Takedown', function(ped)
    return takedown(entryByPed(ped)) == true
end)

exports('CanTakedown', function(ped)
    local entry = entryByPed(ped)
    return entry ~= nil and not busy and canTakedown() and reasonFor(entry, GetEntityCoords(PlayerPedId())) ~= nil
end)

RegisterNetEvent('bs:z:takedownRefused', function(id)
    id = tonumber(id)
    if id then refused[id] = true end
end)

-- Server verdict on a takedown, finisher, stomp or shove (only sent while /zmeleedebug is on)
RegisterNetEvent('bs:z:takedownDbg', function(id, what, verdict)
    dbg('server %s walker %s -> %s', tostring(what), tostring(id), tostring(verdict))
end)

-- Automatic takedown: the server decided this killing blow plays a takedown and holds the death for it
RegisterNetEvent('bs:z:autoTakedown', function(id, token)
    id = tonumber(id)
    if not id then return end
    local entry = Zed and Zed.live and Zed.live[id]
    local function skip(why)
        dbg('auto takedown walker %s skipped here: %s (normal death)', tostring(id), why)
        TriggerServerEvent('bs:z:autoTakedownSkip', id, token, why)
    end
    if not entry or not entry.ped or not DoesEntityExist(entry.ped) then return skip('walker not here') end
    if busy then return skip('busy') end
    if not canTakedown() then return skip('player cannot') end
    if IsPedRagdoll(entry.ped) or IsPedGettingUp(entry.ped) or isCrawler(entry) then return skip('walker on the ground') end
    busy = true
    refused[id] = nil
    CreateThread(function()
        -- Our own swing ends first (no scene over a running melee action)
        local waited = 0
        while waited < 600 and IsPedPerformingMeleeAction(PlayerPedId()) do Wait(25); waited = waited + 25 end
        local ok, played, why = pcall(Zombies.PlayPairTakedown, entry, {
            source = 'auto', token = token,
            onHit = function()
                TriggerServerEvent('bs:z:hit', id, (entry.def and entry.def.health or 220) * 10, true, 'execution', token, debugOn)
            end,
        })
        if not ok then
            print(('[BS ZOMBIES] auto takedown failed: %s'):format(tostring(played)))
            ClearPedTasks(PlayerPedId())
            if Zombies.TakedownCam then Zombies.TakedownCam.End(0) end
            entry.pairHoldUntil = nil
            entry.takedownUntil = nil
            if Zombies.TakedownAbort then Zombies.TakedownAbort(entry, 'auto-error') end
            skip('error')
        elseif not played then
            skip(tostring(why))
        end
        LocalPlayer.state:set('bsTakedown', false, false)
        busy = false
    end)
end)

-- A fighting hit staggered or floored this walker (old bs_fighting event, kept for custom fighting scripts)
AddEventHandler('bs:zombies:fightReact', function(ped, kind)
    if kind ~= 'stumble' and kind ~= 'stagger' and kind ~= 'down' and kind ~= 'throw' then return end
    local entry = entryByPed(ped)
    if not entry then return end
    local now = GetGameTimer()
    entry.staggerUntil = now + (kind == 'stumble' and 450 or E.staggerWindow or 3000)
    -- cl_attack holds its swings until it has stood up again
    entry.recoverUntil = math.max(entry.recoverUntil or 0, now + (kind == 'stumble' and 450 or kind == 'stagger' and 900 or 600))
    TriggerServerEvent('bs:z:staggered', entry.id)
end)

-- The ALT menu option

AddEventHandler('bs:zombies:takedown', function(payload)
    local ped = payload and payload.entity
    local id = payload and payload.args and tonumber(payload.args.id)
    local entry = id and Zed and Zed.live[id]
    if not entry or entry.ped ~= ped then entry = entryByPed(ped) end
    takedown(entry)
end)

local function option(id)
    return { {
        label    = L('zed.takedown_opt'),
        labelKey = 'zed.takedown_opt',
        icon     = 'fist',
        distance = E.range or 2.0,
        event    = 'bs:zombies:takedown',
        args     = { id = id },
    } }
end

CreateThread(function()
    while true do
        local wait = 500
        if E.enabled and Zed and Zed.live and GetResourceState('bs_interactions') == 'started' then
            local want = {}
            if not busy and M().takedownMenu ~= false and canTakedown() then
                local at = GetEntityCoords(PlayerPedId())
                for _, entry in pairs(Zed.live) do
                    local ped = entry.ped
                    if ped and DoesEntityExist(ped) and #(GetEntityCoords(ped) - at) <= 6.0 and reasonFor(entry, at) then
                        want[ped] = entry.id
                    end
                end
            end
            for ped, id in pairs(want) do
                wait = 250
                if offered[ped] ~= id then
                    if pcall(function() exports.bs_interactions:AddEntity(ped, option(id)) end) then offered[ped] = id end
                end
            end
            for ped, id in pairs(offered) do
                if not want[ped] then
                    offered[ped] = nil
                    -- A dead walker's body carries cl_combat's loot options by now: leave those alone
                    local entry = Zed.live[id]
                    if DoesEntityExist(ped) and not IsEntityDead(ped) and not (Zed.netRemoved and Zed.netRemoved[id])
                       and not (entry and entry.dying) then
                        pcall(function() exports.bs_interactions:RemoveEntity(ped) end)
                    end
                end
            end
        end
        Wait(wait)
    end
end)

-- Dev check: every takedown pair, ground strike and shove clip, ok or missing on this client
RegisterCommand('ztakedownanims', function()
    local checked, missing = 0, 0
    local load, ms = Zombies.TakedownLoadDict, Zombies.TakedownClipMs
    local function one(dict, clip)
        local ok = load(dict) and ms(dict, clip) > 0
        return ok, ok and ms(dict, clip) or 0
    end
    local sets = {}
    for name in pairs(E.pairs or {}) do sets[#sets + 1] = name end
    table.sort(sets)
    for _, set in ipairs(sets) do
        for _, way in ipairs({ 'front', 'rear', 'stealth' }) do
            for _, p in ipairs((E.pairs[set] or {})[way] or {}) do
                checked = checked + 1
                local okP, lenP = one(p.dict, p.plyr)
                local okV, lenV = one(p.dict, p.victim)
                local good = okP and okV
                if not good then missing = missing + 1 end
                local hit, from = 0.0, '-'
                if good then hit, from = Zombies.TakedownHitPhase(p) end
                print(('[takedown] %s  %-7s %-7s %s  %s (%dms) / %s (%dms)  hit %.2f %s'):format(good and 'ok  ' or 'MISS',
                    set, way, p.dict, p.plyr, lenP, p.victim, lenV, hit, from))
            end
        end
    end
    for set, g in pairs(E.ground or {}) do
        for _, key in ipairs({ '0', '90', '-90', '180', 'spot' }) do
            if g[key] then
                checked = checked + 1
                local ok, len = one(g.dict, g[key])
                if not ok then missing = missing + 1 end
                print(('[takedown] %s  ground  %-7s %s / %s %s'):format(ok and 'ok  ' or 'MISS', set, g.dict, g[key], ok and (len .. 'ms') or ''))
            end
        end
    end
    local sc = E.shoveClip or {}
    for _, key in ipairs({ 'still', 'running' }) do
        if sc[key] then
            checked = checked + 1
            local ok, len = one(sc.dict, sc[key])
            if not ok then missing = missing + 1 end
            print(('[takedown] %s  shove   %s / %s %s'):format(ok and 'ok  ' or 'MISS', sc.dict, sc[key], ok and (len .. 'ms') or ''))
        end
    end
    print(('[takedown] %d checked, %d missing. Camera: %s'):format(checked, missing,
        Zombies.TakedownCam and Zombies.TakedownCam.Mode() or '?'))
end, false)
