-- bs_pause - our ESC menu: takes over ESC/P (controls 200/199) while a character is loaded and no other menu has focus.

local open = false
local quietUntil = 0
local tabs = {}         -- [id] = def
local PAUSE_MENU = GetHashKey('FE_MENU_VERSION_SP_PAUSE')

local function send(p) SendNUIMessage(p) end
local function started(res) return GetResourceState(res) == 'started' end
local function now() return GetGameTimer() end

-- Character select: a countdown is running, and when this player last took or dealt damage.
local switching = false
local lastHurtAt, lastAttackAt = -1e9, -1e9
AddEventHandler('gameEventTriggered', function(name, args)
    if name ~= 'CEventNetworkEntityDamage' or type(args) ~= 'table' then return end
    local ped = PlayerPedId()
    if args[1] == ped then lastHurtAt = now()
    elseif args[2] == ped or (args[2] ~= 0 and args[2] == GetVehiclePedIsIn(ped, false)) then lastAttackAt = now() end
end)

-- Locale key or plain text.
local function T(v)
    if type(v) ~= 'string' then return '' end
    local t = L(v)
    return t ~= v and t or v
end

local function tabList()
    local out = {}
    for _, d in pairs(tabs) do
        out[#out + 1] = { id = d.id, label = T(d.label), icon = d.icon, order = d.order or 50, badge = d.badge }
    end
    table.sort(out, function(a, b) return a.order < b.order end)
    return out
end

-- Real key for a command, read from the game so player rebinds show up.
local function boundKey(cmd, fallback)
    local ok, s = pcall(GetControlInstructionalButton, 0, GetHashKey(cmd) | 0x80000000, true)
    if ok and type(s) == 'string' and s:sub(1, 2) == 't_' then return s:sub(3) end
    if ok and type(s) == 'string' and s:sub(1, 2) == 'b_' then return fallback end
    return fallback
end

local function keybinds()
    local out = {}
    for _, k in ipairs(Pause.Keybinds or {}) do
        out[#out + 1] = { label = T(k.label), key = boundKey(k.cmd, k.key) }
    end
    return out
end

-- Resources that add their own rows to the settings page (GetSettings / ApplySettings / PauseStrings exports).
local SETTING_OWNERS = { 'bs_interactions', 'bs_world', 'bs_zombies' }
local settingOwner = {}

local function playerSettings()
    local out = {}
    if started('bs_inventory') then
        local ok, s = pcall(function() return exports.bs_inventory:GetPlayerSettings() end)
        if ok and type(s) == 'table' then for k, v in pairs(s) do out[k] = v end end
    end
    -- Optional rows owned by other resources (look prompts and world grade).
    -- A resource that returns nothing has the feature off on this server, so its rows stay hidden.
    for i = 1, #SETTING_OWNERS do
        local res = SETTING_OWNERS[i]
        if started(res) then
            local ok, s = pcall(function() return exports[res]:GetSettings() end)
            if ok and type(s) == 'table' then
                for k, v in pairs(s) do out[k] = v; settingOwner[k] = res end
            end
        end
    end
    return out
end

-- Keys go back to the resource that supplied them; the rest stay with bs_inventory.
local function applyOwned(patch)
    local byRes
    for k, v in pairs(patch) do
        local res = settingOwner[k]
        if res then
            byRes = byRes or {}
            byRes[res] = byRes[res] or {}
            byRes[res][k] = v
            patch[k] = nil
        end
    end
    if not byRes then return end
    for res, part in pairs(byRes) do
        if started(res) then pcall(function() exports[res]:ApplySettings(part) end) end
    end
end

local function pauseStrings()
    local base = BSLocale.Dict(BSLocale.Lang())
    local out
    for i = 1, #SETTING_OWNERS do
        local res = SETTING_OWNERS[i]
        if started(res) then
            local ok, extra = pcall(function() return exports[res]:PauseStrings() end)
            if ok and type(extra) == 'table' and next(extra) then
                if not out then
                    out = {}
                    for k, v in pairs(base) do out[k] = v end
                end
                for k, v in pairs(extra) do out[k] = v end
            end
        end
    end
    return out or base
end

-- HUD styles and menu palettes from bs_ui, with VIP flags.
local function uiChoices()
    if not started('bs_ui') then return nil end
    local ok, v = pcall(function() return exports.bs_ui:UiChoices() end)
    return ok and v or nil
end

local function staticInfo()
    local rules, news = {}, {}
    for _, r in ipairs(Pause.Rules or {}) do rules[#rules + 1] = T(r) end
    for _, n in ipairs(Pause.News or {}) do news[#news + 1] = { date = n.date, title = T(n.title), text = T(n.text) } end
    return {
        rules = rules, news = news, discord = Pause.Settings.discord, website = Pause.Settings.website,
        devlog = Pause.Settings.devlog and Pause.Settings.devlogUrl or nil,
    }
end

local function setFocus(on)
    SetNuiFocus(on, on)
    SetNuiFocusKeepInput(false)
end

local function closeMenu(silent)
    if not open then return end
    open = false
    quietUntil = now() + 400
    setFocus(false)
    if Pause.Settings.blur then TriggerScreenblurFadeOut(200) end
    send({ action = 'close' })
    if not silent then TriggerEvent('bs:ui:closed', 'pause') end
end

local function openMenu()
    if open then return end
    open = true
    TriggerEvent('bs:ui:opened', 'pause')
    if Pause.Settings.blur then TriggerScreenblurFadeIn(250) end
    setFocus(true)
    send({
        action = 'open', strings = pauseStrings(), tabs = tabList(),
        settings = playerSettings(), presets = PausePresets.Get(), keybinds = keybinds(),
        info = staticInfo(), languages = BSLocale.Languages, native = BSLocale.Native,
        choices = uiChoices(), gamepad = (function() local ok, v = pcall(function() return exports.bs_ui:GamepadEnabled() end) return ok and v == true end)(),
    })
    CreateThread(function()
        local info = BSB.Await('pause:info', 5000)
        if open and info then send({ action = 'serverInfo', info = info }) end
    end)
end

local function openVanilla(component)
    closeMenu()
    quietUntil = now() + 800
    CreateThread(function()
        Wait(50)
        pcall(ActivateFrontendMenu, PAUSE_MENU, false, component or -1)
    end)
end

local function canOpen()
    if not Pause.Settings.enabled or open then return false end
    if now() < quietUntil then return false end
    if not exports.bs_core:IsLoaded() then return false end
    if IsNuiFocused() or IsPauseMenuActive() then return false end
    if LocalPlayer.state.bs_tutorial then return false end
    return true
end

-- Loaded state, polled slowly so the frame loop below does not call an export every frame.
local loaded = false
CreateThread(function()
    while true do
        loaded = exports.bs_core:IsLoaded() == true
        Wait(500)
    end
end)

-- Pad navigation: NUI focus does not stop controller input, so the pad's game actions are switched off while
-- the menu is up and the pad was the last device used. Keyboard and mouse are already held by the focus.
local PAD_FOOT = { 0, 1, 2, 3, 4, 5, 6, 12, 13, 14, 15, 16, 17, 21, 22, 23, 24, 25, 26, 30, 31, 32, 33, 34, 35, 36, 37,
    44, 45, 47, 58, 140, 141, 142, 143, 257, 263, 264 }
local PAD_VEH = { 59, 60, 63, 64, 68, 69, 70, 71, 72, 73, 74, 75, 76, 80, 85, 86, 99, 100 }
local padNav, padCheckAt = false, 0
local function blockPadGame()
    local t = GetGameTimer()
    if t >= padCheckAt then
        padCheckAt = t + 500
        local ok, v = pcall(function() return exports.bs_ui:GamepadEnabled() end)
        padNav = ok and v == true
    end
    if not padNav or IsUsingKeyboard(0) then return end
    for i = 1, #PAD_FOOT do DisableControlAction(0, PAD_FOOT[i], true) end
    if IsPedInAnyVehicle(PlayerPedId(), false) then
        for i = 1, #PAD_VEH do DisableControlAction(0, PAD_VEH[i], true) end
    end
end

-- ESC / P takeover.
CreateThread(function()
    while true do
        if Pause.Settings.enabled and loaded and not LocalPlayer.state.bs_tutorial then
            if IsPauseMenuActive() then
                quietUntil = now() + 500
                Wait(100)
            else
                DisableControlAction(0, 200, true)
                DisableControlAction(0, 199, true)
                -- A shot that misses deals no damage, so it is caught here for the character select rule.
                if IsPedShooting(PlayerPedId()) then lastAttackAt = now() end
                if IsDisabledControlJustReleased(0, 200) or IsDisabledControlJustReleased(0, 199) then
                    if canOpen() then openMenu() end
                end
                if open then blockPadGame() end
                Wait(0)
            end
        else
            Wait(250)
        end
    end
end)

-- One menu at a time.
AddEventHandler('bs:ui:opened', function(what) if what ~= 'pause' and open then closeMenu() end end)
AddEventHandler('bs:ui:closed', function() quietUntil = math.max(quietUntil, now() + 350) end)
AddEventHandler('bs:ui:requestClose', function(who) if who ~= 'pause' and open then closeMenu() end end)
AddEventHandler('bs:ui:panic', function() open = true; closeMenu(true) end)
AddEventHandler('bs:hook:player:unloaded', function() closeMenu(true) end)

-- NUI

RegisterNUICallback('close', function(_, cb) cb({}); closeMenu() end)

RegisterNUICallback('map', function(_, cb) cb({}); openVanilla(4) end)
RegisterNUICallback('gta', function(_, cb) cb({}); openVanilla(-1) end)
-- Character select (server/sv_main.lua has the rules). The page shows who you leave and why you can or cannot;
-- confirming asks the server, which answers with a countdown or the reason.

local function switchText(key, vars) return BSLocale.T(BSLocale.Lang(), key, vars) end
local function switchNotify(key, vars)
    TriggerEvent(exports.bs_core:GetEvents().UiNotify, { type = 'error', message = switchText(key, vars) })
end

-- The client's own view of the fight, sent along as ages in ms. The server takes whichever is stricter.
local function switchFacts()
    local t = now()
    local inMove = false
    if started('bs_parkour') then
        local ok, v = pcall(function() return exports.bs_parkour:IsInMove() end)
        inMove = ok and v == true
    end
    return { hurtAgo = t - lastHurtAt, attackAgo = t - lastAttackAt, parkour = inMove }
end

local function whereAmI()
    local c = GetEntityCoords(PlayerPedId())
    local label = GetLabelText(GetNameOfZone(c.x, c.y, c.z)) or ''
    local streetHash = GetStreetNameAtCoord(c.x, c.y, c.z)
    local name = streetHash and streetHash ~= 0 and GetStreetNameFromHashKey(streetHash) or ''
    return ((label ~= '' and label ~= 'NULL') and label or nil), (name ~= '' and name or nil)
end

RegisterNUICallback('switchInfo', function(_, cb)
    local zone, street = whereAmI()
    local res = BSB.Await('pause:switchCheck', 4000, switchFacts())
    local reason
    if type(res) ~= 'table' then reason = switchText('p.change_char_busy')
    elseif res.reason then reason = switchText(res.reason, res.vars) end
    cb({
        name = exports.bs_core:GetData('name'), zone = zone, street = street,
        ok = type(res) == 'table' and res.ok == true, reason = reason,
        countdown = type(res) == 'table' and tonumber(res.countdown) or 0,
        staff = type(res) == 'table' and res.staff == true,
    })
end)

RegisterNUICallback('switchChar', function(_, cb)
    cb({})
    closeMenu()
    if switching then return end
    TriggerServerEvent('bs:pause:switchRequest', switchFacts())
end)

local function switchFail(key, vars)
    switching = false
    if started('bs_interactions') then pcall(function() exports.bs_interactions:CancelProgress() end) end
    if IsScreenFadedOut() or IsScreenFadingOut() then DoScreenFadeIn(300) end
    if key then switchNotify(key, vars) end
end

RegisterNetEvent('bs:pause:switchCancel', function(key, vars) switchFail(key or 'p.sw_failed', vars) end)

RegisterNetEvent('bs:pause:switchStart', function(ms, drift)
    if switching then return end
    switching = true
    ms, drift = math.max(0, tonumber(ms) or 0), math.max(0.5, tonumber(drift) or 1.5)
    CreateThread(function()
        local t0 = now()
        if ms > 0 then
            local start = GetEntityCoords(PlayerPedId())
            local hurtAt = lastHurtAt
            if started('bs_interactions') then
                pcall(function() exports.bs_interactions:Progress(switchText('p.sw_countdown'), ms) end)
            else
                TriggerEvent(exports.bs_core:GetEvents().UiNotify, { type = 'info', message = switchText('p.sw_countdown') })
            end
            while now() - t0 < ms do
                Wait(100)
                if not switching then return end
                local ped = PlayerPedId()
                local why
                if IsEntityDead(ped) then why = 'p.sw_dead'
                elseif #(GetEntityCoords(ped) - start) > drift then why = 'p.sw_moved'
                elseif lastHurtAt ~= hurtAt then why = 'p.sw_hurt_now'
                elseif lastAttackAt > t0 then why = 'p.sw_attack_now' end
                if why then
                    TriggerServerEvent('bs:pause:switchAbort')
                    return switchFail(why)
                end
            end
        end
        -- Same order as before: position first, so the save is where you stand and not one heartbeat old.
        TriggerEvent('bs:core:flushPosition')
        DoScreenFadeOut(400)
        local waited = 0
        while not IsScreenFadedOut() and waited < 1000 do Wait(20); waited = waited + 20 end
        TriggerServerEvent('bs:pause:switchCommit', switchFacts())
        -- No answer: give the screen back instead of leaving the player in the dark.
        local sent = now()
        while switching and now() - sent < 8000 do Wait(100) end
        if switching then switchFail('p.sw_failed') end
    end)
end)

-- The server accepted; bs_core unloads next (every resource's unload handler runs) and opens the survivor screen.
-- These are the bits no single resource owns.
RegisterNetEvent('bs:pause:switchDone', function()
    switching = false
    local ped = PlayerPedId()
    if started('bs_interactions') then pcall(function() exports.bs_interactions:CancelProgress() end) end
    TriggerEvent('bs:ui:requestClose', 'pause')
    ClearPedTasksImmediately(ped)  -- emote, scenario, seat, and out of a vehicle
    SetCurrentPedWeapon(ped, GetHashKey('WEAPON_UNARMED'), true)
    SetPedMotionBlur(ped, false)
    ClearTimecycleModifier()
    ClearExtraTimecycleModifier()
    AnimpostfxStopAll()
    StopGameplayCamShaking(true)
    SetNuiFocus(false, false)
end)

RegisterNUICallback('quit', function(_, cb) cb({}); closeMenu(); TriggerServerEvent('bs:pause:quit') end)

RegisterNUICallback('settings', function(data, cb)
    if type(data) == 'table' and type(data.patch) == 'table' then applyOwned(data.patch) end
    if started('bs_inventory') and type(data) == 'table' and type(data.patch) == 'table' and next(data.patch) then
        local ok, err = pcall(function() exports.bs_inventory:ApplyPlayerSettings(data.patch) end)
        if not ok then print(('^3[bs_pause] settings apply failed: %s^7'):format(tostring(err))) end
    end
    cb({ settings = playerSettings() })
    -- A language change reloads the strings.
    if type(data) == 'table' and type(data.patch) == 'table' and data.patch.language then
        CreateThread(function()
            Wait(600)
            if open then send({ action = 'strings', strings = pauseStrings(), tabs = tabList(), keybinds = keybinds(), info = staticInfo() }) end
        end)
    end
end)

RegisterNUICallback('fix', function(data, cb)
    cb({})
    local name = type(data) == 'table' and data.name or nil
    if name == 'refreshtextures' then
        closeMenu()
        pcall(function() exports.bs_core:RefreshTextures() end)
        return
    end
    if started('bs_inventory') then pcall(function() exports.bs_inventory:RunSettingsAction(name) end) end
end)

RegisterNUICallback('presets', function(data, cb)
    local ok, err = pcall(PausePresets.Set, type(data) == 'table' and data.patch or nil)
    if not ok then print(('^3[bs_pause] preset apply failed: %s^7'):format(tostring(err))) end
    cb({ presets = PausePresets.Get() })
end)

RegisterNUICallback('tab', function(data, cb)
    cb({})
    local def = tabs[type(data) == 'table' and data.id or '']
    if not def then return end
    if def.closeMenu ~= false then closeMenu() end
    if def.event then TriggerEvent(def.event, def.id) end
    if type(def.onSelect) == 'function' or type(def.onSelect) == 'table' then pcall(def.onSelect, def.id) end
end)

-- Exports for other resources

local function refreshTabs() if open then send({ action = 'tabs', tabs = tabList() }) end end

--- def = { id, label (locale key of the calling resource is not visible here, so pass translated text), icon, order, event, closeMenu, badge, onSelect }
exports('AddPauseTab', function(def)
    if type(def) ~= 'table' or type(def.id) ~= 'string' or def.id == '' then return false end
    tabs[def.id] = {
        id = def.id:sub(1, 32), label = tostring(def.label or def.id):sub(1, 40), icon = def.icon and tostring(def.icon):sub(1, 16) or nil,
        order = tonumber(def.order) or 50, event = type(def.event) == 'string' and def.event or nil,
        closeMenu = def.closeMenu, badge = def.badge and tostring(def.badge):sub(1, 12) or nil,
        onSelect = def.onSelect, owner = GetInvokingResource(),
    }
    refreshTabs()
    return true
end)

exports('RemovePauseTab', function(id) tabs[tostring(id)] = nil; refreshTabs() end)
exports('SetPauseTabBadge', function(id, badge)
    local d = tabs[tostring(id)]
    if d then d.badge = badge and tostring(badge):sub(1, 12) or nil; refreshTabs() end
end)
exports('IsPauseOpen', function() return open end)
exports('OpenPause', function() if canOpen() then openMenu() end end)
exports('ClosePause', function() closeMenu() end)

-- Tabs vanish with the resource that added them.
AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then
        if open then setFocus(false); TriggerScreenblurFadeOut(0) end
        return
    end
    local changed = false
    for id, d in pairs(tabs) do if d.owner == res then tabs[id] = nil; changed = true end end
    if changed then refreshTabs() end
end)
