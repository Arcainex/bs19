-- bs_interactions - look prompts.
-- Interactions.promptMode: 'both' = one available option shows "[E] Label", several keep the ALT menu;
-- 'prompts' = everything is look-and-press (several options open the menu on the key press); 'alt' = this file does nothing.
-- Options, permissions and distances come from the same search the ALT dot uses (Target.Resolve).

local S = Interactions.Settings
local P = Interactions.Prompt or {}
local KVP = 'bs_interactions_prefs_v1'

local Prefs = { lookPrompts = P.playerDefault ~= false }

do
    local ok, saved = pcall(json.decode, GetResourceKvpString(KVP) or '')
    if ok and type(saved) == 'table' and type(saved.lookPrompts) == 'boolean' then
        Prefs.lookPrompts = saved.lookPrompts
    end
end

local function mode()
    local m = Interactions.promptMode
    if m == 'alt' or m == 'prompts' then return m end
    return 'both'
end

local function applyPrefs(patch)
    if type(patch) ~= 'table' or type(patch.lookPrompts) ~= 'boolean' then return false end
    if patch.lookPrompts == Prefs.lookPrompts then return false end
    Prefs.lookPrompts = patch.lookPrompts
    SetResourceKvp(KVP, json.encode(Prefs))
    return true
end

-- Same shape as the other per-player settings exports. The row disappears while the server runs ALT only.
exports('GetSettings', function()
    if mode() == 'alt' then return {} end
    return { lookPrompts = Prefs.lookPrompts }
end)
exports('ApplySettings', function(patch)
    if mode() == 'alt' then return false end
    return applyPrefs(patch)
end)
exports('PauseStrings', function()
    return { ['set.lookPrompts'] = L('prompt.setting'), ['st.d_lookPrompts'] = L('prompt.setting_desc') }
end)

RegisterCommand('lookprompts', function()
    if mode() == 'alt' then return end
    applyPrefs({ lookPrompts = not Prefs.lookPrompts })
    TriggerEvent('bs:ui:notify', {
        type = 'info', title = L('interact.title'),
        message = L(Prefs.lookPrompts and 'prompt.on' or 'prompt.off'), duration = 3000,
    })
end, false)

local current = nil     -- { entity, options } behind the prompt on screen
local atX, atY = nil, nil   -- last screen position sent for the world anchor
local shownSig = nil
local lastScan = 0
local holdUntil = 0

local function hide()
    current = nil
    atX, atY = nil, nil
    if shownSig then
        shownSig = nil
        SendNUIMessage({ action = 'prompt', visible = false })
    end
end

local function anchor()
    return P.anchor == 'world' and 'world' or 'screen'
end

-- The point the prompt hangs from: the top of the object, so it clears a backpack on the road and a
-- van alike, plus a little lift. Falls back to the entity centre when the model has no dimensions yet.
local function topOf(entity)
    local at = GetEntityCoords(entity)
    local ok, lo, hi = pcall(function()
        local a, b = GetModelDimensions(GetEntityModel(entity))
        return a, b
    end)
    local lift = tonumber(P.worldLift) or 0.12
    if ok and hi and hi.z then
        local height = hi.z - ((lo and lo.z) or 0.0)
        -- GetEntityCoords is the base for most objects and the middle for peds; half the height from
        -- the centre covers both well enough for a label.
        return vector3(at.x, at.y, at.z + math.max(0.0, height * 0.5) + lift)
    end
    return vector3(at.x, at.y, at.z + 0.5 + lift)
end

-- Follows the object on screen. Sends only when it has actually moved, so standing still costs nothing.
local function follow()
    local c = current
    if not c or not c.entity or not DoesEntityExist(c.entity) then return end

    local me = GetEntityCoords(PlayerPedId())
    local at = topOf(c.entity)
    local max = tonumber(P.worldMaxDist) or 12.0
    if max > 0 and #(at - me) > max then
        if atX then
            atX, atY = nil, nil
            SendNUIMessage({ action = 'promptAt', visible = false })
        end
        return
    end

    local onScreen, sx, sy = GetScreenCoordFromWorldCoord(at.x, at.y, at.z)
    if not onScreen then
        if atX then
            atX, atY = nil, nil
            SendNUIMessage({ action = 'promptAt', visible = false })
        end
        return
    end

    -- A twelfth of a percent of the screen: below that the move is invisible and not worth a message.
    if atX and math.abs(sx - atX) < 0.0008 and math.abs(sy - atY) < 0.0008 then return end
    atX, atY = sx, sy
    SendNUIMessage({ action = 'promptAt', visible = true, x = sx * 100.0, y = sy * 100.0 })
end

-- Hidden wherever the ALT dot is hidden, plus: in a vehicle, NUI focus, pause menu, ALT held, menu open.
local function available()
    if Target.active or Target.latched then return false end
    if IsNuiFocused() or IsPauseMenuActive() then return false end
    if IsDisabledControlPressed(0, S.targetKey) or IsControlPressed(0, S.targetKey) then return false end
    local ped = PlayerPedId()
    if IsPedInAnyVehicle(ped, false) then return false end
    if IsEntityDead(ped) or IsPedFatallyInjured(ped) then return false end
    if GetResourceState('bs_medical') == 'started' then
        local okDown, down = pcall(function() return exports.bs_medical:IsDowned() end)
        if okDown and down then return false end
    end
    local ok, isBlocked = pcall(Target.Blocked)
    return ok and not isBlocked
end

local function refresh(m)
    if not available() then return hide() end

    local ok, entity, options = pcall(Target.Resolve)
    if not ok or type(options) ~= 'table' or #options == 0 then return hide() end
    if m == 'both' and #options ~= 1 then return hide() end

    local first = options[1]
    local label, icon, hint
    if #options == 1 then
        label, icon, hint = Registry.Label(first), first.icon, first.hint
    else
        label, hint = L('prompt.interact'), L('prompt.more', { n = #options })
    end

    current = { entity = entity, options = options }

    local sig = tostring(label) .. '|' .. tostring(icon) .. '|' .. tostring(hint)
    if sig ~= shownSig then
        shownSig = sig
        SendNUIMessage({
            action = 'prompt', visible = true, anchor = anchor(),
            key = P.keyLabel or 'E', label = label, icon = icon, hint = hint,
        })
        atX, atY = nil, nil
    end
end

local function press()
    local c = current
    hide()
    holdUntil = GetGameTimer() + 500
    if not c then return end

    if #c.options == 1 then
        if c.entity and not DoesEntityExist(c.entity) then return end
        Target.entity = c.entity
        Target.options = c.options
        Target.index = 1
        Target.active = true
        Target.Run(1)
    else
        -- Several options: hand over to the existing menu, held open without ALT.
        Target.latchedAt = GetGameTimer()
        Target.latched = true
    end
end

CreateThread(function()
    while true do
        local m = mode()
        if m == 'alt' or not Prefs.lookPrompts then
            hide()
            Wait(1000)
        else
            local interval = P.scanInterval or 200
            local now = GetGameTimer()
            if now >= holdUntil and now - lastScan >= interval then
                lastScan = now
                refresh(m)
            end

            if current then
                if anchor() == 'world' then follow() end
                if IsNuiFocused() then
                    hide()
                elseif IsControlJustPressed(0, S.interactKey) then
                    -- The state can change between two scans: check again on the press itself.
                    if available() then press() else hide() end
                end
                Wait(0)
            else
                Wait(interval)
            end
        end
    end
end)

AddEventHandler('bs:hook:player:unloaded', hide)
