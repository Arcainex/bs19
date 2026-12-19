-- bs_world - apocalypse colour grade.
--
-- Owned by the client, start to finish. The player's own switch (ESC settings, or /worldgrade) decides
-- whether the grade is on their screen; World.Grade.enabled is only the default for a player who has
-- never chosen. Nothing on the server - not the config switch, not the clock, not forced or synced
-- weather - can turn it off for a player who switched it on. World.Grade.playerToggle = false is the one
-- exception and exists so the server can pin the look for everyone.
--
-- Rendering lives in the EXTRA timecycle slot. The main slot belongs to other camera effects, the cinematic
-- camera, the downed and needs effects and the player's own filter (bs_ui), so it is left alone. The extra
-- slot is shared with blur (bs_medical), drug effects (bs_drugs) and the drone static (bs_gadgets), and
-- bs_ui's filter clears it outright every time it reapplies itself. So the grade re-asserts the modifier
-- and its strength on every tick: it stands aside while another script's modifier is in the slot and takes
-- the slot straight back the moment it is empty again. The old code only ever claimed an empty slot and
-- never put itself back, which is why the grade disappeared for good after anything else touched the slot.
--
-- data/apoc_timecycle.xml is a streamed timecycle file and the client reads it on connect only. A client
-- that does not have it has no bs_apoc modifier, and SetExtraTimecycleModifier fails silently - the
-- symptom being a setting that does literally nothing. The modifier family is therefore probed once;
-- if it is not registered the grade falls back to a stock GTA modifier (World.Grade.fallback), which
-- needs no streamed file. /gradedebug reports which source is live.

local KVP = 'bs_world_prefs_v1'

-- nil = this player has never chosen, so the server default applies.
local Prefs = { worldGrade = nil }

do
    local ok, saved = pcall(json.decode, GetResourceKvpString(KVP) or '')
    if ok and type(saved) == 'table' and type(saved.worldGrade) == 'boolean' then
        Prefs.worldGrade = saved.worldGrade
    end
end

local function cfg() return World.Grade or {} end
local function clamp01(v) return math.max(0.0, math.min(1.0, (tonumber(v) or 0.0) + 0.0)) end

-- The server's default for a player who has not chosen.
local function serverDefault() return cfg().enabled == true end
-- The server pins the grade to its own default and the player's switch is taken away.
local function locked() return cfg().playerToggle == false end
-- Whether this player may change it. Note it does NOT depend on World.Grade.enabled: the row has to be
-- there for a player to switch the grade ON while the server default is off.
local function changeable() return not locked() end

-- What belongs on this player's screen right now.
local function gradeOn()
    if locked() then return serverDefault() end
    if type(Prefs.worldGrade) ~= 'boolean' then return serverDefault() end
    return Prefs.worldGrade
end

local function applyPrefs(patch)
    if type(patch) ~= 'table' or type(patch.worldGrade) ~= 'boolean' then return false end
    if patch.worldGrade == Prefs.worldGrade then return false end
    Prefs.worldGrade = patch.worldGrade
    SetResourceKvp(KVP, json.encode({ worldGrade = Prefs.worldGrade }))
    return true
end

-- Same shape as the other per-player settings exports. The row only disappears when the server has
-- taken the choice away (playerToggle = false).
exports('GetSettings', function()
    if not changeable() then return {} end
    return { worldGrade = gradeOn() }
end)
exports('ApplySettings', function(patch)
    if not changeable() then return false end
    return applyPrefs(patch)
end)
exports('PauseStrings', function()
    return { ['set.worldGrade'] = L('grade.setting'), ['st.d_worldGrade'] = L('grade.setting_desc') }
end)

RegisterCommand('worldgrade', function()
    if not changeable() then return end
    applyPrefs({ worldGrade = not gradeOn() })
    TriggerEvent('bs:ui:notify', {
        type = 'info', message = L(gradeOn() and 'grade.on' or 'grade.off'), duration = 3000,
    })
end, false)

local function isNight()
    local c = cfg()
    local h = GetClockHours()
    local from, to = c.nightStart or 21, c.nightEnd or 5
    if from > to then return h >= from or h < to end
    return h >= from and h < to
end

-- The extra slot

-- Taken from globals once, so a build missing one of them degrades to "cannot render" with a printed
-- reason instead of erroring inside the thread and killing the grade silently.
local function nat(fn) return type(fn) == 'function' and fn or nil end
local SetX = nat(SetExtraTimecycleModifier)
local ClrX = nat(ClearExtraTimecycleModifier)
local IdxX = nat(GetExtraTimecycleModifierIndex)
local StrX = nat(SetExtraTimecycleModifierStrength)

local function slotIndex() return IdxX and IdxX() or -1 end

-- The streamed file carries each look in ten steps (bs_apoc_1 .. bs_apoc_10), so the step is the
-- strength when the custom file is in use.
local LEVELS = 10

-- Resolving what can actually be put on screen

-- source = { kind = 'steps', night = bool }   custom streamed file, night family present or not
--          { kind = 'single', name = string } one stock modifier, strength does the work
--          false                              nothing can render
local source = nil
local resolvedAt = nil      -- game time the probe ran, for /gradedebug
local probeLog = {}         -- [name] = true/false, what the probe found

-- Does the game know this modifier? Set it, read the slot back, clear the slot again.
-- -1 means the name is unknown, which is the only way to tell: setting an unknown modifier is silent.
local function probe(name)
    if not (SetX and IdxX) then return false end
    SetX(name)
    local found = IdxX() ~= -1
    if ClrX then ClrX() end
    probeLog[name] = found
    return found
end

-- Runs once, and only while the slot is free so the probe never stomps another script's effect.
local function resolve()
    if source ~= nil then return source end
    if not (SetX and IdxX) then
        source = false
        print('^1[BeyondSurvival]^7 (world) this client has no extra timecycle natives - the grade cannot render')
        return source
    end
    if slotIndex() ~= -1 then return nil end     -- busy, try again on the next tick

    local c = cfg()
    local day = c.modifier or 'bs_apoc'
    local night = c.nightModifier or 'bs_apoc_night'

    if probe(('%s_%d'):format(day, LEVELS)) then
        source = { kind = 'steps', night = probe(('%s_%d'):format(night, LEVELS)) }
        resolvedAt = GetGameTimer()
        if not source.night then
            print(('^3[BeyondSurvival]^7 (world) grade: "%s" is registered but "%s" is not - '
                .. 'the day look is used at night as well'):format(day, night))
        end
        return source
    end

    print(('^3[BeyondSurvival]^7 (world) grade: "%s_%d" is not registered, so data/apoc_timecycle.xml '
        .. 'never reached this client (a streamed timecycle file is read on connect only). '
        .. 'Falling back to a stock modifier - /gradedebug for the live state.'):format(day, LEVELS))

    for _, name in ipairs(c.fallback or {}) do
        if probe(name) then
            source = { kind = 'single', name = name }
            resolvedAt = GetGameTimer()
            print(('^3[BeyondSurvival]^7 (world) grade falls back to the stock modifier "%s"'):format(name))
            return source
        end
    end

    source = false
    print('^1[BeyondSurvival]^7 (world) grade: no modifier resolved at all, not even a stock one - '
        .. 'nothing will render. /gradedebug for the list that was tried.')
    return source
end

-- Putting it on screen

local held = nil        -- { name, index } while the slot is ours
local shown = 0.0       -- strength on screen now, eased towards the target
local shownNight = nil  -- which family is on screen, so dusk and dawn fade out and back in

local function release()
    if held and ClrX and slotIndex() == held.index then ClrX() end
    held = nil
end

-- Sets, or re-asserts, the modifier and its strength. The strength has to go on every tick: the slot is
-- engine state and a faded-out drug effect or a cleared filter leaves its own value (often 0.0) behind,
-- which renders the grade as nothing at all.
local function put(name, strength)
    if not SetX then return false end
    if not (held and held.name == name) then
        SetX(name)
        local index = slotIndex()
        if index == -1 then
            -- Registered when it was probed and gone now: re-probe rather than spin on a dead name.
            held, source = nil, nil
            return false
        end
        held = { name = name, index = index }
    end
    if StrX then StrX(strength) end
    return true
end

-- Target strength for right now, 0 when the grade is off for this player.
local function target()
    if not gradeOn() then return 0.0, false end
    local c = cfg()
    local strength = clamp01(c.strength or 0.6)
    local nightMult = tonumber(c.nightDarkness) or 0.0
    local night = nightMult > 0.0 and isNight()
    if night then strength = clamp01(strength * nightMult) end
    return strength, night
end

CreateThread(function()
    while true do
        local interval = math.max(50, tonumber(cfg().checkInterval) or 250)
        Wait(interval)

        local want, night = target()

        -- Dusk and dawn: fade the current family out before the other one comes in.
        if shown > 0.0 and shownNight ~= nil and shownNight ~= night then want = 0.0 end

        local fadeMs = tonumber(cfg().fadeMs) or 1500
        local step = fadeMs > 0 and (interval / fadeMs) or 1.0
        if shown < want then shown = math.min(want, shown + step)
        elseif shown > want then shown = math.max(want, shown - step) end

        if shown <= 0.0005 then
            shown = 0.0
            release()
            -- Nothing on screen, so the family is free to change.
            shownNight = gradeOn() and night or nil
        else
            if shownNight == nil then shownNight = night end

            local index = slotIndex()
            if held and index ~= held.index then held = nil end   -- taken from us

            if held or index == -1 then
                local src = resolve()
                if src then
                    local slotStrength = clamp01(cfg().slotStrength or 1.0)
                    if src.kind == 'steps' then
                        local base = (shownNight and src.night)
                            and (cfg().nightModifier or 'bs_apoc_night')
                            or (cfg().modifier or 'bs_apoc')
                        local level = math.max(1, math.min(LEVELS, math.floor(shown * LEVELS + 0.5)))
                        put(('%s_%d'):format(base, level), slotStrength)
                    else
                        put(src.name, clamp01(shown * slotStrength))
                    end
                end
            else
                -- Another script's modifier is in the slot. Stand aside, keep the eased strength, and
                -- take the slot back on the tick after it is cleared.
                held = nil
            end
        end
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    release()
end)

exports('IsGradeActive', function() return held ~= nil and slotIndex() == held.index end)

-- Diagnostics

-- /gradedebug - staff only. Prints the live state to F8: what the player's switch says, what the server
-- default is, which modifier source resolved and why, what is in the slot right now, and the clock and
-- weather. This is the command to run when the grade "does nothing": it says whether the streamed file
-- registered, which modifier is set and at what strength.
RegisterCommand('gradedebug', function()
    local ok, who = pcall(BSB.Await, 'admin:whoami', 5000)
    if not (ok and type(who) == 'table' and who.admin) then
        TriggerEvent('bs:ui:notify', { type = 'error', message = L('grade.debug_denied'), duration = 3000 })
        return
    end

    local c = cfg()
    local want, night = target()
    local index = slotIndex()

    local srcText
    if source == nil then
        srcText = 'not probed yet (the slot has been busy on every tick so far)'
    elseif source == false then
        srcText = 'NONE - nothing can render'
    elseif source.kind == 'steps' then
        srcText = ('streamed file data/apoc_timecycle.xml (%s_1..%d, %s)'):format(
            c.modifier or 'bs_apoc', LEVELS, source.night and 'night family present' or 'NO night family')
    else
        srcText = ('stock fallback modifier "%s" - the streamed file did NOT register'):format(source.name)
    end

    local probes = {}
    for name, found in pairs(probeLog) do probes[#probes + 1] = ('%s=%s'):format(name, found and 'yes' or 'NO') end
    table.sort(probes)

    local weather = 'unknown'
    pcall(function() weather = tostring(GetPrevWeatherTypeHashName()) end)

    print('^2[BS WORLD] grade debug^7')
    print(('  player switch     : %s'):format(type(Prefs.worldGrade) == 'boolean'
        and tostring(Prefs.worldGrade) or 'never chosen (the server default applies)'))
    print(('  server default    : enabled=%s playerToggle=%s -> on for me: %s'):format(
        tostring(c.enabled), tostring(c.playerToggle ~= false), tostring(gradeOn())))
    print(('  strength          : strength=%s nightDarkness=%s slotStrength=%s -> target=%.3f on screen=%.3f'):format(
        tostring(c.strength), tostring(c.nightDarkness), tostring(c.slotStrength), want, shown))
    print(('  clock / weather   : %02d:%02d night=%s weather=%s (the grade reads neither)'):format(
        GetClockHours(), GetClockMinutes(), tostring(night), weather))
    print(('  render source     : %s'):format(srcText))
    print(('  probes            : %s'):format(#probes > 0 and table.concat(probes, ', ') or 'none run'))
    print(('  fallback list     : %s'):format(table.concat(c.fallback or {}, ', ')))
    print(('  extra slot        : index=%d ours=%s modifier=%s'):format(
        index, tostring(held ~= nil and index == held.index), held and held.name or 'none'))
    print(('  main slot         : index=%d (the player filter and downed effects - never us)'):format(
        GetTimecycleModifierIndex and GetTimecycleModifierIndex() or -1))
    print(('  natives           : set=%s clear=%s index=%s strength=%s'):format(
        tostring(SetX ~= nil), tostring(ClrX ~= nil), tostring(IdxX ~= nil), tostring(StrX ~= nil)))
    print(('  resolved at       : %s'):format(resolvedAt and (resolvedAt .. 'ms') or 'never'))

    TriggerEvent('bs:ui:notify', { type = 'info', message = L('grade.debug_printed'), duration = 4000 })
end, false)
