-- bs_fpdebug - /slingtune: nudge the gun slung on your back with the numpad, watch it move in third
-- person, and print the numbers ready to paste into bs_weapons/config/config_onbody.lua.
-- Admin only; the gate is the one the menu and /gripprobe use (server-side, in sv_main.lua).
--
-- This resource stores no offsets of its own. Every change goes through the exports bs_weapons
-- publishes for exactly this job - SlingGet, SlingPreview, SlingClasses, SlingDebug - so the attach
-- that runs while tuning is the attach that runs in normal play, and the only state here is "what am
-- I previewing right now". Nothing is written anywhere: the tuned values leave this tool as a printed
-- Lua line that a human pastes into the config.
--
-- On /bs_onbody_tune (the staff command inside bs_weapons): it is left exactly as it is. Its `print`
-- and `reset` still work standalone from a chat box. What this replaces is its nudge-by-argument half,
-- which asked the owner to type a command per centimetre. Do not use both in one session: a nudge from
-- /bs_onbody_tune writes a live layer INSIDE bs_weapons that wins whenever a prop is rebuilt, while a
-- preview from here does not - so the two would quietly disagree. /bs_onbody_tune reset clears that
-- layer if it has been touched.

local S = (FPDebug or {}).SlingTune or {}
-- The config file is a shared_script and always loads first, but the draw loop reads these every frame,
-- so an empty table has to behave like a working one rather than become a nil index on screen.
S.step = S.step or {}
S.step.coarse = S.step.coarse or { pos = 0.010, rot = 5.0 }
S.step.fine = S.step.fine or { pos = 0.002, rot = 1.0 }
S.keys = S.keys or {}
S.bones = S.bones or { 'SKEL_Spine3', 'SKEL_Spine2', 'SKEL_Spine1', 'SKEL_Spine0' }
S.panel = S.panel or {}

local TAG = '^5[slingtune]'

-- The six numbers, in the order the panel shows them and the arrows walk them.
local AXES = {
    { kind = 'pos', axis = 'x' }, { kind = 'pos', axis = 'y' }, { kind = 'pos', axis = 'z' },
    { kind = 'rot', axis = 'x' }, { kind = 'rot', axis = 'y' }, { kind = 'rot', axis = 'z' },
}

local active = false       -- is the tuning mode up
local busy = false         -- a self-test is running; nudges would corrupt its measurement
local sel = 1              -- which of AXES is selected
local fine = false         -- fine step instead of coarse
local pos, rot             -- the transform being previewed
local bone, baseBone       -- the bone being previewed, and the one the config asked for
local boneAt = 1           -- index into S.bones
local group, model, slot = '', '', ''
local hash = 0
local packWorn = false

local function say(line) print(TAG .. '^7 ' .. line) end

local function notify(kind, key, vars)
    TriggerEvent('bs:ui:notify', { type = kind, message = L(key, vars), duration = 3500 })
end

local function copy3(v)
    v = type(v) == 'table' and v or {}
    return { x = tonumber(v.x) or 0.0, y = tonumber(v.y) or 0.0, z = tonumber(v.z) or 0.0 }
end

local function fmt(v, places) return ('%.' .. (places or 3) .. 'f'):format(tonumber(v) or 0.0) end

-- bs_weapons, behind pcall throughout: a tuner polling an export must not be able to take anything down.

local function slingGet()
    local ok, r = pcall(function() return exports.bs_weapons:SlingGet() end)
    if ok and type(r) == 'table' then return r end
    return nil
end

local function slingClasses()
    local ok, r = pcall(function() return exports.bs_weapons:SlingClasses() end)
    if ok and type(r) == 'table' then return r end
    return {}
end

--- Push what we are holding onto the prop. No prop is rebuilt, so this is fine every frame.
local function apply()
    pcall(function() return exports.bs_weapons:SlingPreview(pos, rot, bone) end)
end

--- Drop the preview: the configured offsets go back on the gun.
local function restore()
    pcall(function() return exports.bs_weapons:SlingPreview(nil, nil, nil) end)
end

--- Read the gun on our back into the working values. false plus a reason when there is nothing to tune.
local function grab()
    local info = slingGet()
    if not info then return false, 'no export' end
    if info.ok ~= true then return false, tostring(info.reason or 'nothing slung') end

    group, model, hash = info.class or '', info.model or '', info.hash or 0
    bone = info.bone or ''
    baseBone = bone
    pos, rot = copy3(info.pos), copy3(info.rot)
    packWorn = info.packWorn == true
    slot = (slingClasses()[group] or {}).slot or ''

    boneAt = 1
    for i, name in ipairs(S.bones or {}) do
        if name == bone then boneAt = i break end
    end
    return true
end

-- Printing for keeps

--- One perGroup entry, in the exact shape config_onbody.lua uses, indented to match it.
--- bone is only written out when it was changed here, because perGroup inherits the slot's bone.
local function fragment()
    local boneBit = (bone ~= baseBone and bone ~= '') and ("bone = '" .. bone .. "', ") or ''
    return ('                %s = { %spos = { x = %s, y = %s, z = %s }, rot = { x = %s, y = %s, z = %s } },')
        :format(group ~= '' and group or 'GROUP_?', boneBit,
            fmt(pos.x), fmt(pos.y), fmt(pos.z), fmt(rot.x, 1), fmt(rot.y, 1), fmt(rot.z, 1))
end

local function dump()
    if not pos or not rot then return end
    say(L('fpdbg.sling.paste_head', { slot = slot ~= '' and slot or '?' }))
    print(fragment())
    if packWorn then say(L('fpdbg.sling.paste_pack')) end
end

-- The axis self-test
-- This is the one thing in here that answers a question the code cannot: AttachEntityToEntity takes the
-- offset in the BONE's space, and which of the bone's local axes points out from the back rather than
-- across it can only be read off the running game. So: shift one local axis by a known amount, measure
-- where the prop actually went in the world, and say it back in words the owner can act on - relative to
-- his own forward and up, not raw world coordinates.

--- Our slung gun's prop. bs_weapons keeps it local and attached to us, so the object pool plus a model
--- match on the weapon's own model finds exactly it.
local function findProp(ped)
    local want = hash ~= 0 and GetWeapontypeModel(hash) or 0
    for _, obj in ipairs(GetGamePool('CObject') or {}) do
        if DoesEntityExist(obj) and GetEntityAttachedTo(obj) == ped
            and (want == 0 or GetEntityModel(obj) == want) then
            return obj
        end
    end
    return nil
end

--- The biggest of the three readings, named. Ties go to the earlier one, which only happens at zero.
local function dominant(behind, side, up)
    local ab, as, au = math.abs(behind), math.abs(side), math.abs(up)
    if ab >= as and ab >= au then
        return L(behind >= 0 and 'fpdbg.sling.dir_back' or 'fpdbg.sling.dir_front'), ab
    end
    if as >= au then
        return L(side >= 0 and 'fpdbg.sling.dir_right' or 'fpdbg.sling.dir_left'), as
    end
    return L(up >= 0 and 'fpdbg.sling.dir_up' or 'fpdbg.sling.dir_down'), au
end

local function selfTest()
    if busy or not active then return end
    busy = true
    CreateThread(function()
        local ped = PlayerPedId()
        local prop = findProp(ped)
        local delta = tonumber(S.probeDelta) or 0.10
        local pause = tonumber(S.probeWaitMs) or 60
        local keep = copy3(pos)

        if not prop then
            say(L('fpdbg.sling.test_noprop'))
            busy = false
            return
        end

        say(L('fpdbg.sling.test_head', { bone = bone, d = fmt(delta) }))
        for _, axis in ipairs({ 'x', 'y', 'z' }) do
            pos = copy3(keep)
            apply()
            Wait(pause)
            local before = GetEntityCoords(prop)
            -- Read the facing per axis: the owner may have drifted a degree between samples.
            -- Both are taken on an upright ped, so forward's own z is ignored and up is world up.
            local fwd = GetEntityForwardVector(ped)
            local right = vector3(fwd.y, -fwd.x, 0.0)

            pos[axis] = keep[axis] + delta
            apply()
            Wait(pause)
            local moved = GetEntityCoords(prop) - before

            local behind = -(moved.x * fwd.x + moved.y * fwd.y)
            local side = moved.x * right.x + moved.y * right.y
            local up = moved.z
            local dir, size = dominant(behind, side, up)
            say(L('fpdbg.sling.test_axis', { axis = axis, dir = dir, m = fmt(size),
                behind = fmt(behind), right = fmt(side), up = fmt(up) }))
        end

        pos = keep
        apply()
        pcall(function() return exports.bs_weapons:SlingDebug() end)
        say(L('fpdbg.sling.test_end'))
        busy = false
    end)
end

-- The panel

local function text(line, x, y, bright)
    SetTextFont(0)
    SetTextScale(0.0, 0.30)
    if bright then SetTextColour(255, 221, 102, 240) else SetTextColour(255, 255, 255, 230) end
    SetTextOutline()
    SetTextEntry('STRING')
    AddTextComponentString(line)
    DrawText(x, y)
end

--- Three numbers with the selected one bracketed, so the panel says what the keys will move.
local function triple(kind, values)
    local picked = AXES[sel]
    local out = {}
    for _, axis in ipairs({ 'x', 'y', 'z' }) do
        local one = fmt(values[axis])
        if picked.kind == kind and picked.axis == axis then one = '>' .. one .. '<' end
        out[#out + 1] = one
    end
    return table.concat(out, '  ')
end

local function panelLines()
    local step = (fine and S.step.fine or S.step.coarse) or {}
    local picked = AXES[sel]
    local k = S.keys or {}
    local out = {
        L('fpdbg.sling.hud_title', { group = group ~= '' and group or '?', model = model ~= '' and model or '?' }),
        L('fpdbg.sling.hud_bone', { bone = bone ~= '' and bone or '?', slot = slot ~= '' and slot or '?' }),
        L('fpdbg.sling.hud_pos', { v = triple('pos', pos) }),
        L('fpdbg.sling.hud_rot', { v = triple('rot', rot) }),
        L('fpdbg.sling.hud_sel', {
            axis = picked.kind .. '.' .. picked.axis,
            step = fmt(step.pos), rstep = fmt(step.rot, 1),
            mode = L(fine and 'fpdbg.sling.fine' or 'fpdbg.sling.coarse'),
        }),
        L('fpdbg.sling.hud_keys1', { up = tostring(k.up), down = tostring(k.down),
            prev = tostring(k.prev), next = tostring(k.next) }),
        L('fpdbg.sling.hud_keys2', { step = tostring(k.step), bone = tostring(k.bone),
            reset = tostring(k.reset) }),
        L('fpdbg.sling.hud_keys3', { test = tostring(k.test), print = tostring(k.print),
            exit = tostring(k.exit) }),
        L('fpdbg.sling.hud_unsaved', { print = tostring(k.print) }),
    }
    if busy then out[#out + 1] = L('fpdbg.sling.hud_testing') end
    if packWorn then out[#out + 1] = L('fpdbg.sling.hud_pack') end
    -- 4 is first person: the gun is behind the camera there, so there is nothing to look at.
    if GetFollowPedCamViewMode() == 4 then out[#out + 1] = L('fpdbg.sling.hud_firstperson') end
    return out
end

local function drawLoop()
    CreateThread(function()
        local p = S.panel or {}
        local x, y = tonumber(p.x) or 0.012, tonumber(p.y) or 0.520
        local w, lh = tonumber(p.w) or 0.330, tonumber(p.lineH) or 0.021
        local bg = p.bg or { 0, 0, 0, 160 }
        while active do
            local lines = panelLines()
            local h = lh * (#lines + 0.7)
            DrawRect(x + w / 2, y + h / 2 - lh * 0.35, w, h,
                bg[1] or 0, bg[2] or 0, bg[3] or 0, bg[4] or 160)
            for i, line in ipairs(lines) do
                text(line, x + 0.005, y + (i - 1) * lh, i <= 5)
            end
            Wait(0)
        end
    end)
end

-- Open and close

local stop

--- The gun can go away under us: holstered, holstered into our hands, died, resource restarted.
--- Rather than draw stale numbers, pick the new gun up or close.
local function watchLoop()
    CreateThread(function()
        while active do
            Wait(500)
            if active and not busy then
                local info = slingGet()
                if not info or info.ok ~= true then
                    say(L('fpdbg.sling.lost', { reason = info and tostring(info.reason or '?') or '?' }))
                    stop()
                elseif (info.hash or 0) ~= hash then
                    grab()
                    apply()
                end
            end
        end
    end)
end

stop = function()
    if not active then return end
    active = false
    dump()
    restore()
    notify('info', 'fpdbg.sling.closed')
end

local function start()
    if active then return stop() end
    if GetResourceState('bs_weapons') ~= 'started' then
        notify('warn', 'fpdbg.sling.no_weapons')
        say(L('fpdbg.sling.no_weapons'))
        return
    end
    local ok, reason = grab()
    if not ok then
        notify('warn', 'fpdbg.sling.unavailable', { reason = tostring(reason) })
        say(L('fpdbg.sling.unavailable', { reason = tostring(reason) }))
        return
    end
    active, busy, sel, fine = true, false, 1, false
    apply()
    say(L('fpdbg.sling.opened', { group = group, bone = bone }))
    drawLoop()
    watchLoop()
end

-- Keys
-- RegisterKeyMapping cannot be undone at runtime, so the binds are registered once and every handler
-- returns immediately while the tuner is closed. Closed, these keys do nothing whatsoever.

local function nudge(dir)
    if busy then return end
    local picked = AXES[sel]
    local step = (fine and S.step.fine or S.step.coarse) or {}
    local by = (picked.kind == 'pos' and (tonumber(step.pos) or 0.010)
        or (tonumber(step.rot) or 5.0)) * dir
    local target = picked.kind == 'pos' and pos or rot
    target[picked.axis] = target[picked.axis] + by
    apply()
end

local function pick(dir)
    sel = ((sel - 1 + dir) % #AXES) + 1
end

local function cycleBone()
    if busy then return end
    local list = S.bones or {}
    if #list == 0 then return end
    boneAt = (boneAt % #list) + 1
    bone = list[boneAt]
    apply()
end

local function resetAll()
    if busy then return end
    restore()
    grab()
    apply()
end

local function bind(name, key, label, fn)
    RegisterCommand(name, function()
        if active then fn() end
    end, false)
    if type(key) == 'string' and key ~= '' then
        RegisterKeyMapping(name, label, 'keyboard', key)
    end
end

do
    local k = S.keys or {}
    bind('bs_slingtune_up', k.up, L('fpdbg.sling.key_up'), function() nudge(1) end)
    bind('bs_slingtune_down', k.down, L('fpdbg.sling.key_down'), function() nudge(-1) end)
    bind('bs_slingtune_prev', k.prev, L('fpdbg.sling.key_prev'), function() pick(-1) end)
    bind('bs_slingtune_next', k.next, L('fpdbg.sling.key_next'), function() pick(1) end)
    bind('bs_slingtune_step', k.step, L('fpdbg.sling.key_step'), function() fine = not fine end)
    bind('bs_slingtune_bone', k.bone, L('fpdbg.sling.key_bone'), cycleBone)
    bind('bs_slingtune_reset', k.reset, L('fpdbg.sling.key_reset'), resetAll)
    bind('bs_slingtune_print', k.print, L('fpdbg.sling.key_print'), dump)
    bind('bs_slingtune_test', k.test, L('fpdbg.sling.key_test'), selfTest)
    bind('bs_slingtune_exit', k.exit, L('fpdbg.sling.key_exit'), function() stop() end)
end

-- Entry point. The command only asks; the server decides whether we are staff and sends it back.
RegisterNetEvent('bs:fpdebug:slingtune', start)

RegisterCommand(S.command or 'slingtune', function()
    -- Closing needs no round trip: we were already let in once.
    if active then return stop() end
    TriggerServerEvent('bs:fpdebug:slingtune')
end, false)

TriggerEvent('chat:addSuggestion', '/' .. (S.command or 'slingtune'), L('fpdbg.sling.suggest'))

-- Nothing of this may outlive the mode: no preview left on the gun, no draw thread, no stale numbers.
AddEventHandler('bs:hook:player:unloaded', function() stop() end)
RegisterNetEvent('bs:medical:died', function() stop() end)
AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and active then
        active = false
        restore()
    end
end)
