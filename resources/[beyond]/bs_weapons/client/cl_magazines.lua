-- bs_weapons - magazines as items, client side
-- R asks the server to swap magazines (double-tap R drops the old one), a magazine used from the bag is packed
-- round by round, the round counter is hidden and the bullet type on top sets the damage multiplier.
-- Nothing here runs while Weapons.Magazines.enabled is false.

local M = Weapons.MagSystem

local State = {}        -- [weapon name] = { total, cap, has, internal, runs, base }, as last told by the server
local Modified = {}     -- [weapon hash] = damage multiplier currently set
local busy = false      -- a reload is running
local working = false   -- packing or unloading a magazine
local pendingTap = nil  -- GetGameTimer() of a first R tap waiting for its second
local lastUsed = nil    -- { slot, item } of the magazine last used from the bag
local lastComplaintAt = 0

local function on()
    return Mags.On()
end

local function notify(kind, message, duration)
    TriggerEvent('bs:ui:notify', { type = kind, message = message, duration = duration or 2500 })
end

local function complain(message)
    local now = GetGameTimer()
    if now - lastComplaintAt < 1500 then return end
    lastComplaintAt = now
    notify('warn', message, 2200)
end

local function held()
    if not Weapons.HeldWeapon then return nil end
    return Weapons.HeldWeapon()
end

local function remember(name, view)
    if type(view) ~= 'table' then return end
    view.base = tonumber(view.total) or 0
    State[name] = view
end

-- Puts exactly `total` rounds in the gun, all of them in the magazine when the engine has the room.
local function setRounds(ped, hash, total)
    SetPedAmmo(ped, hash, total)
    local clip = math.min(total, GetMaxAmmoInClip(ped, hash, true) or total)
    SetAmmoInClip(ped, hash, clip)
end

-- Used by cl_reload.lua: true when R on this weapon belongs to the magazine system.
function Weapons.MagHandlesReload(hash)
    if not on() then return false end
    local name, current = held()
    return name ~= nil and current == hash and Mags.Managed(name)
end

local function fillWord(n, cap)
    return L('wp.mg_est_' .. Mags.Estimate(n, cap))
end

-- Used by cl_magcheck.lua: the look into the magazine, in words. Returns true when it spoke.
function Weapons.MagLook(hash, clip, max)
    if not Weapons.MagHandlesReload(hash) then return false end
    local name = held()
    local st = name and State[name]
    if st and st.has == false then
        notify('warn', L('wp.mg_none_in_gun'), 3000)
        return true
    end
    local cap = st and tonumber(st.cap) or 0
    if cap <= 0 then cap = max end
    notify(clip > 0 and 'info' or 'warn', L('wp.mg_look', { mag = fillWord(clip, cap) }), 3000)
    return true
end

-- Reload

local function holdFire(ms)
    local till = GetGameTimer() + ms
    while GetGameTimer() < till do
        DisablePlayerFiring(PlayerId(), true)
        Wait(0)
    end
end

local function reload(hash, fast)
    if busy or working then return end
    local name, current = held()
    if not name or current ~= hash then return end
    busy = true

    CreateThread(function()
        local ped = PlayerPedId()
        local result = BSB.Await('weapons:mag:reload', 8000, name, GetAmmoInPedWeapon(ped, hash) or 0, fast == true)

        if not result then
            complain(L('wp.reload_fail'))
        elseif not result.ok then
            complain(result.error or L('wp.reload_fail'))
        else
            ped = PlayerPedId()
            local total = result.view and tonumber(result.view.total) or 0
            remember(name, result.view)

            -- The new count goes on the ped at once, so no report can carry the old one; the magazine is seated below.
            SetAmmoInClip(ped, hash, 0)
            SetPedAmmo(ped, hash, total)

            if result.dropped then notify('info', L('wp.mg_dropped'), 1800) end
            if result.stowed then holdFire(M.reload.stowTime or 0) end

            local _, now = GetCurrentPedWeapon(ped, true)
            if now == hash then
                MakePedReload(ped)
                local till = GetGameTimer() + 4000
                Wait(250)
                while GetGameTimer() < till and IsPedReloading(ped) do
                    DisablePlayerFiring(PlayerId(), true)
                    Wait(0)
                end
                if result.empty and M.chamber.enabled then holdFire(M.chamber.emptyTime or 0) end
                _, now = GetCurrentPedWeapon(ped, true)
                if now == hash and (GetAmmoInPedWeapon(ped, hash) or 0) == total then setRounds(ped, hash, total) end
            end
        end

        busy = false
    end)
end

-- Called by cl_reload.lua on every R press it does not use itself.
function Weapons.MagReloadPress(ped, hash)
    if busy or working then return end
    local now = GetGameTimer()
    local window = M.reload.doubleTap or 260

    if pendingTap and now - pendingTap <= window then
        pendingTap = nil
        reload(hash, true)
        return
    end

    if not M.reload.fastEnabled then
        reload(hash, false)
        return
    end

    pendingTap = now
    SetTimeout(window, function()
        if pendingTap == now then
            pendingTap = nil
            reload(hash, false)
        end
    end)
end

-- The server found more rounds on the ped than on the weapon item.
RegisterNetEvent('bs:weapons:magSet', function(weapon, view)
    if not on() or busy or type(view) ~= 'table' then return end
    local name, hash = held()
    if not name or name ~= weapon then return end
    remember(name, view)
    setRounds(PlayerPedId(), hash, tonumber(view.total) or 0)
end)

-- Packing

local function workAnim()
    for _, a in ipairs(M.packing.anims or {}) do
        if DoesAnimDictExist(a.dict) then
            RequestAnimDict(a.dict)
            local till = GetGameTimer() + 1000
            while not HasAnimDictLoaded(a.dict) and GetGameTimer() < till do Wait(10) end
            if HasAnimDictLoaded(a.dict) then return a end
        end
    end
    return nil
end

-- Waits `ms` with the hands busy. False when the player moved, was hurt, or pressed the cancel control.
local function work(ms, origin, health)
    local till = GetGameTimer() + ms
    while GetGameTimer() < till do
        Wait(50)
        local ped = PlayerPedId()
        if IsEntityDead(ped) or IsPedRagdoll(ped) then return false end
        if #(GetEntityCoords(ped) - origin) > (M.packing.moveTolerance or 0.8) then return false end
        if M.packing.cancelOnDamage and GetEntityHealth(ped) < health then return false end
        if IsControlPressed(0, M.packing.cancelControl or 73)
            or IsDisabledControlPressed(0, M.packing.cancelControl or 73) then return false end
    end
    return true
end

local function unload(slot, item, count, origin, health)
    local time = math.max(400, (tonumber(count) or 1) * (M.packing.unloadRoundTime or 200))
    if not work(time, origin, health) then
        notify('warn', L('wp.mg_cancelled'), 1800)
        return
    end
    local result = BSB.Await('weapons:mag:unload', 6000, slot, item)
    if result and result.ok then
        notify('success', L('wp.mg_unloaded', { n = result.out or 0 }), 2800)
    else
        notify('warn', result and result.error or L('wp.reload_fail'), 2500)
    end
end

-- mode: 'pack' pushes loose rounds in until full, out of rounds or cancelled; 'unload' empties the magazine.
-- A magazine with nothing to pack into it is emptied instead.
local function useMagazine(slot, item, mode)
    if not on() or working or busy then
        if working or busy then complain(L('wp.mg_busy')) end
        return
    end
    if type(item) ~= 'string' or not Mags.MagItems[item] then return end
    working = true
    lastUsed = { slot = slot, item = item }

    CreateThread(function()
        local ped = PlayerPedId()
        if IsPedInAnyVehicle(ped, false) or IsPedSwimming(ped) or IsPedFalling(ped) or IsEntityDead(ped) then
            complain(L('wp.mg_busy'))
            working = false
            return
        end

        local origin, health = GetEntityCoords(ped), GetEntityHealth(ped)
        local anim = workAnim()
        if anim then
            TaskPlayAnim(ped, anim.dict, anim.clip, 4.0, -4.0, -1, anim.flag or 49, 0.0, false, false, false)
        end

        if mode == 'unload' then
            unload(slot, item, Mags.MagItems[item].cap, origin, health)
        else
            local packed, last, stop = 0, nil, nil
            while true do
                if not work(M.packing.roundTime or 450, origin, health) then stop = 'cancel' break end
                local result = BSB.Await('weapons:mag:pack', 5000, slot, item)
                if not result then stop = 'fail' break end
                last = result
                if not result.ok then break end
                packed = packed + 1
                if result.full then break end
            end

            if stop == 'cancel' then notify('warn', L('wp.mg_cancelled'), 1800) end

            if packed > 0 and last and last.cap then
                local n = tonumber(last.n) or 0
                local text = M.exactInBag and ('%d / %d'):format(n, last.cap) or fillWord(n, last.cap)
                notify('success', L('wp.mg_packed', { n = packed, mag = text }), 3000)
            elseif stop == 'fail' then
                notify('warn', L('wp.reload_fail'), 2500)
            elseif last and not last.ok then
                if last.none and (tonumber(last.n) or 0) > 0 then
                    -- Nothing to pack: the magazine is emptied instead.
                    notify('info', L('wp.mg_unloading'), 2000)
                    unload(slot, item, last.n, origin, health)
                else
                    notify('warn', last.error or L('wp.reload_fail'), 2500)
                end
            end
        end

        if anim then
            StopAnimTask(PlayerPedId(), anim.dict, anim.clip, 2.0)
            RemoveAnimDict(anim.dict)
        end
        working = false
    end)
end

-- Sent by bs_inventory when a magazine item is used.
RegisterNetEvent('bs:weapons:magUse', function(slot, item)
    useMagazine(slot, item, 'pack')
end)

-- Empties the magazine last used from the bag.
RegisterCommand('unloadmag', function()
    if not on() then return end
    if not lastUsed then
        notify('warn', L('wp.mg_use_first'), 2500)
        return
    end
    useMagazine(lastUsed.slot, lastUsed.item, 'unload')
end, false)

-- Weapon in hand: what the server knows about its magazine, and the multiplier of the round about to be fired.

local function bulletNow(st, ammo)
    local fired = math.max(0, (st.base or 0) - ammo)
    for _, run in ipairs(st.runs or {}) do
        local n = tonumber(run.n) or 0
        if fired < n then return run.t end
        fired = fired - n
    end
    return nil
end

local function setModifier(hash, value)
    if Modified[hash] == value or (value == 1.0 and Modified[hash] == nil) then return end
    SetWeaponDamageModifier(hash, value)
    Modified[hash] = value ~= 1.0 and value or nil
end

CreateThread(function()
    local lastName = nil
    while true do
        Wait(250)
        if on() then
            local name, hash = held()
            if name and Mags.Managed(name) then
                if name ~= lastName then
                    lastName = name
                    local reply = BSB.Await('weapons:mag:state', 4000, name)
                    if reply and reply.ok then remember(name, reply.view) end
                end
                local st = State[name]
                local kind = st and bulletNow(st, GetAmmoInPedWeapon(PlayerPedId(), hash) or 0)
                local bullet = kind and Mags.Bullet(kind)
                setModifier(hash, bullet and (tonumber(bullet.damage) or 1.0) + 0.0 or 1.0)
            else
                lastName = nil
            end
        elseif next(Modified) ~= nil then
            for hash in pairs(Modified) do SetWeaponDamageModifier(hash, 1.0) end
            Modified = {}
            lastName = nil
        end
    end
end)

-- No round count on screen while the system is on.
CreateThread(function()
    while true do
        if on() and M.hideCounter then
            local name = held()
            if name and Mags.Managed(name) then
                DisplayAmmoThisFrame(false)
                Wait(0)
            else
                Wait(400)
            end
        else
            Wait(1000)
        end
    end
end)
