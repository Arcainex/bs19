-- bs_weapons - condition, jams and cleaning, client side.
-- Rounds fired are counted from the clip going down, batched, and sent to the server, which owns the
-- condition value. A worn gun can jam: the shot does not leave, the gun is dead in the hand until it is
-- racked, and racking costs the chambered round. Nothing here runs while Weapons.Handling.enabled is false.
-- After cl_magazines: a magazine swap must not read as rounds fired.
-- There is no clear-jam key of its own. A jammed gun turns the SHIFT+R the player already uses for the
-- magazine check into the jam wheel (Weapons.JamMenu, called from cl_reload.lua's control loop).

Weapons = Weapons or {}

local H = Weapons.Handling or {}
local UNARMED = GetHashKey('WEAPON_UNARMED')

local weapon, condition = nil, nil
local clip, pending, sinceReport = nil, 0, 0
local grace = 0
local jammed, clearing, cleaning = false, false, false

local function on() return H.enabled == true end

local function notify(kind, message, duration)
    TriggerEvent('bs:ui:notify', { type = kind, message = message, duration = duration })
end

local function clamp(v, a, b) return math.max(a, math.min(b, v)) end

-- Animation: the first dict in the list that exists here, same idea as the magazine check.
local resolved, resolvedChecked = nil, false
local function resolveAnim()
    if resolvedChecked then return resolved end
    resolvedChecked = true
    for _, c in ipairs(H.anims or {}) do
        if c and c.dict and DoesAnimDictExist(c.dict) then
            if not HasAnimDictLoaded(c.dict) then RequestAnimDict(c.dict) end
            local waited = 0
            while not HasAnimDictLoaded(c.dict) and waited < 1200 do Wait(10); waited = waited + 10 end
            if HasAnimDictLoaded(c.dict) and GetAnimDuration(c.dict, c.clip) > 0 then resolved = c break end
        end
    end
    return resolved
end

local function playAnim(ms)
    local a = resolveAnim()
    if not a then return end
    TaskPlayAnim(PlayerPedId(), a.dict, a.clip, 3.0, 3.0, ms, a.flag or 48, 0.0, false, false, false)
end

--- 0-100 for the gun in hand, or nil when it is not known yet. Read by the weapon card.
function Weapons.Condition() return condition end
function Weapons.Jammed() return jammed end

local function suppressed(ped, w)
    local ok, has = pcall(function()
        return IsPedCurrentWeaponSilenced(ped)
    end)
    return ok and has == true
end

local function report(force)
    if pending <= 0 or not weapon then return end
    local now = GetGameTimer()
    if not force and now - sinceReport < (H.reportMs or 4000) then return end
    sinceReport = now
    TriggerServerEvent('bs:weapons:handling:report', weapon, pending, suppressed(PlayerPedId(), weapon))
    pending = 0
end

RegisterNetEvent('bs:weapons:handling:condition', function(w, value)
    if tonumber(w) ~= weapon then return end
    condition = clamp(tonumber(value) or 100.0, 0.0, 100.0)
end)

local function forget()
    weapon, condition, clip, pending, jammed = nil, nil, nil, 0, false
    grace = 0
end
AddEventHandler('bs:weapons:forgetAll', forget)
AddEventHandler('bs:hook:player:unloaded', forget)

-- Jamming

local function jamChance()
    if not condition then return 0.0 end
    local at = H.jamAt or 70.0
    if condition >= at or at <= 0 then return 0.0 end
    return (H.jamChanceMax or 0.05) * ((at - condition) / at)
end

local function jam()
    jammed = true
    notify('warn', L('hand.jammed'), 4000)
    PlaySoundFrontend(-1, 'Place_Prop_Fail', 'DLC_Dmod_Prop_Editor_Sounds', true)
end

local function clearJam()
    if not jammed or clearing then return end
    clearing = true
    local held = weapon
    local duration = H.clearMs or 1500
    if GetResourceState('bs_skills') == 'started' and exports.bs_skills:HasPerk('field_armourer') then
        duration = math.max(1, math.floor(duration * 0.7))
    end
    playAnim(duration)
    Wait(duration)
    if weapon ~= held or GetSelectedPedWeapon(PlayerPedId()) ~= held then
        clearing = false
        return
    end
    ClearPedTasks(PlayerPedId())

    -- Racking it throws out whatever was in the chamber
    if H.clearLosesRound ~= false and weapon then
        local ped = PlayerPedId()
        local _, inClip = GetAmmoInClip(ped, weapon)
        if inClip and inClip > 0 then
            SetAmmoInClip(ped, weapon, inClip - 1)
            clip = inClip - 1
        end
    end

    jammed = false
    grace = H.jamGraceShots or 3
    clearing = false
    notify('info', L('hand.cleared'), 2500)
end

-- Cleaning

RegisterNetEvent('bs:weapons:handling:cleaned', function(w, value, did, reason)
    if tonumber(w) == weapon then condition = tonumber(value) or condition end
    notify(did and 'success' or 'info', L(reason or (did and 'hand.cleaned' or 'hand.clean_nothing')), 3000)
end)

-- The field clean itself. Reached from /bs_cleanweapon and from the jam wheel; same timer, same
-- animation, same server event in both cases.
local function fieldClean()
    if not on() or cleaning or not weapon then return end
    local ped = PlayerPedId()
    if IsPedInAnyVehicle(ped, false) or IsPedRagdoll(ped) then return end
    local held = weapon
    cleaning = true
    CreateThread(function()
        local from = GetEntityCoords(ped)
        local anim = Weapons.MagazineWorkClip(held) or resolveAnim()
        if not anim then
            cleaning = false
            notify('warn', L('hand.clean_anim_missing'), 3000)
            return
        end
        -- Keep the upper-body handling motion running through the full cleaning timer.
        local flags = (anim.flag or 48) | 1
        TaskPlayAnim(ped, anim.dict, anim.clip, 4.0, -4.0, -1, flags, 0.0, false, false, false)
        local deadline = GetGameTimer() + 500
        while not IsEntityPlayingAnim(ped, anim.dict, anim.clip, 3) and GetGameTimer() < deadline do Wait(0) end
        if not IsEntityPlayingAnim(ped, anim.dict, anim.clip, 3) then
            StopAnimTask(ped, anim.dict, anim.clip, 2.0)
            cleaning = false
            notify('warn', L('hand.clean_anim_missing'), 3000)
            return
        end
        notify('info', L('hand.cleaning'), (H.cleanMs or 8000))
        local until_ = GetGameTimer() + (H.cleanMs or 8000)
        local moved = false
        while GetGameTimer() < until_ do
            Wait(200)
            if PlayerPedId() ~= ped or weapon ~= held or GetSelectedPedWeapon(ped) ~= held or IsEntityDead(ped)
                or #(GetEntityCoords(ped) - from) > 2.0 then moved = true break end
        end
        StopAnimTask(ped, anim.dict, anim.clip, 2.0)
        cleaning = false
        if moved then notify('warn', L('hand.clean_moved'), 3000) return end
        TriggerServerEvent('bs:weapons:handling:clean', weapon)
    end)
end

RegisterCommand(H.cleanCommand or 'bs_cleanweapon', function()
    -- Typed by hand with a jammed gun: rack it first. The jam wheel offers the clean itself.
    if jammed then return end
    fieldClean()
end, false)

-- The weapon maintenance wheel (Shift+R with handling enabled)

local menuOpen = false

local function conditionWord(c)
    return c > 80 and 'hand.cond_good' or c > 55 and 'hand.cond_worn'
        or c > 25 and 'hand.cond_poor' or 'hand.cond_gone'
end

--- Shift+R opens the maintenance wheel, including the ordinary magazine check.
--- Called from cl_reload.lua's control loop, which is the only place R is read.
--- @return boolean true when the press has been taken (never fall through to the magazine check)
function Weapons.JamMenu(ped, hash)
    if not on() then return false end
    if hash and weapon and hash ~= weapon then return false end
    if menuOpen or clearing or cleaning then return true end
    if IsNuiFocused() then return true end

    ped = ped or PlayerPedId()
    if IsEntityDead(ped) then return true end

    menuOpen = true

    CreateThread(function()
        local c = condition
        local cleanable = not IsPedInAnyVehicle(ped, false) and not IsPedRagdoll(ped)
            and (c == nil or c < (H.cleanTo or 92.0))

        local items = {
            {
                id = 'ammo', label = L('hand.check_ammo'), icon = 'magazine',
            },
            {
                id    = 'clear', disabled = not jammed,
                label = L('hand.menu_clear'),
                icon  = 'rack_slide',
                note  = H.clearLosesRound ~= false
                    and L('hand.menu_clear_note') or L('hand.menu_clear_free'),
            },
            {
                id    = 'inspect',
                label = L('hand.menu_inspect'),
                icon  = 'inspect',
                note  = L('hand.menu_inspect_note'),
            },
            {
                id       = 'clean',
                label    = L('hand.menu_clean'),
                icon     = 'clean_kit',
                disabled = not cleanable,
                note     = cleanable
                    and L('hand.menu_clean_note', { n = math.max(1, math.floor((H.cleanMs or 8000) / 1000)) })
                    or L('hand.menu_clean_no'),
            },
        }

        -- SHIFT+R is a tap, not a held key, so this wheel is clicked rather than released onto.
        local picked = BSB.Radial({ title = L('hand.menu_title'), items = items, hold = false })

        menuOpen = false

        if GetSelectedPedWeapon(ped) ~= hash then return end
        if picked == 'ammo' then
            Weapons.CheckMagazine(ped, hash)
        elseif picked == 'clear' and jammed then
            clearJam()

        elseif picked == 'clean' then
            fieldClean()

        elseif picked == 'inspect' then
            if c then
                notify(c > 55 and 'info' or 'warn',
                    L('hand.cond_line', { state = L(conditionWord(c)) }), 3000)
            else
                notify('info', L('hand.cond_unknown'), 3000)
            end
        end
    end)

    return true
end

-- Staff test commands
-- Jams are rare by design, so testing one by firing until it happens is not testing. This jams the gun
-- in your hands now. The condition itself lives on the server, so /bs_setcondition is in sv_handling.lua.

local staff = nil
local function isStaff()
    if staff ~= nil then return staff end
    local ok, info = pcall(BSB.Await, 'admin:whoami', 5000)
    if ok and type(info) == 'table' then staff = info.admin == true end
    return staff == true
end

RegisterCommand(H.jamCommand or 'bs_jam', function()
    if not isStaff() then notify('warn', L('hand.staff_only'), 3000) return end
    if not on() then notify('warn', L('hand.test_off'), 3000) return end
    if not weapon then notify('warn', L('hand.test_nogun'), 3000) return end
    if jammed then notify('info', L('hand.test_already'), 3000) return end
    grace = 0
    jam()
end, false)

TriggerEvent('chat:addSuggestion', '/' .. (H.jamCommand or 'bs_jam'),
    'Staff: jam the weapon in your hands right now (test)')

-- /bs_setcondition on the server asks which gun is in this ped's hands. Answering is harmless: the
-- server only listens while it is waiting for this player, and it alone decides the new value.
RegisterNetEvent('bs:weapons:handling:askHeld', function()
    local ped = PlayerPedId()
    local held = weapon or GetSelectedPedWeapon(ped)
    if not held or held == UNARMED then held = 0 end
    TriggerServerEvent('bs:weapons:handling:heldIs', held)
end)

-- The loop

CreateThread(function()
    while true do
        if not on() then
            Wait(2000)
        else
            Wait(0)
            local ped = PlayerPedId()
            local armed = GetSelectedPedWeapon(ped)

            if not ped or ped == 0 or IsPedDeadOrDying(ped, true) or not armed or armed == UNARMED then
                if weapon then report(true) end
                weapon, condition, clip, jammed = nil, nil, nil, false
                Wait(250)
            else
                if armed ~= weapon then
                    report(true)
                    weapon = armed
                    condition, jammed = nil, false
                    local _, c = GetAmmoInClip(ped, armed)
                    clip = c
                    grace = H.jamGraceShots or 3
                    TriggerServerEvent('bs:weapons:handling:ask', armed)
                end

                -- Two return values: the first is whether the call worked, the second is the count.
                local _, inClip = GetAmmoInClip(ped, armed)
                if clip and inClip and inClip < clip and not IsPedReloading(ped) then
                    local fired = clip - inClip
                    pending = pending + fired
                    if grace > 0 then
                        grace = math.max(0, grace - fired)
                    elseif not jammed and math.random() < jamChance() then
                        jam()
                    end
                end
                clip = inClip

                if jammed then
                    DisablePlayerFiring(PlayerId(), true)
                    DisableControlAction(0, 24, true)
                    DisableControlAction(0, 257, true)
                end

                report(false)
            end
        end
    end
end)
