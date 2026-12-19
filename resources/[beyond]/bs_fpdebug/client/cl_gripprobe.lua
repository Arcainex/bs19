-- bs_fpdebug - /gripprobe: what the weapon in your hands really exposes, for the foregrip hand pose.
-- Read-only apart from the sweep at the end, which writes a left-arm IK target on your own ped for a few
-- hundred ms per flag value and then stops. Admin only; the gate is the same one the menu uses.

local TAG = '^5[gripprobe]'
local SKEL_L_HAND = 18905
local STEP_MS = 700
-- Below this, the hand has clearly been pulled to the point rather than left where the clip put it.
local MOVED_BY = 0.05

-- Every weapon bone this framework names anywhere (cl_grip, cl_attachment_view, cl_cosmetics, the custom
-- attachment catalogue), plus the usual suspects a weapon model may carry. Absent is as useful as present.
local CANDIDATES = {
    'WAPGrip', 'WAPGrip_2', 'WAPAFGrip', 'WAPSupp', 'WAPSupp_2', 'WAPScop', 'WAPScop_2',
    'WAPFlsh', 'WAPFlshLasr', 'WAPLasr', 'WAPClip', 'WAPClip_2', 'WAPStock', 'WAPSight',
    'Gun_GripR', 'Gun_GripL', 'Gun_Muzzle', 'gun_muzzle', 'Gun_Nuzzle', 'gun_root', 'SHOT_Muzzle',
}

-- eIkTargetFlags, in the order worth trying: the value the pose ships with first, then the tag modes that
-- decide whether the arm solver is allowed to run during a clip that tags no arm IK.
local FLAGS = {
    { value = 0,  label = 'ITF_DEFAULT' },
    { value = 16, label = 'ITF_IK_TAG_MODE_ALLOW' },
    { value = 8,  label = 'ITF_IK_TAG_MODE_NORMAL' },
    { value = 32, label = 'ITF_IK_TAG_MODE_BLOCK' },
}

local busy = false
local lines = {}

local function say(key, vars)
    local text = L(key, vars)
    lines[#lines + 1] = text
    print(TAG .. '^7 ' .. text)
end

-- Console takes the whole report at once; chat gets it dripped, so the flood guard keeps all of it.
local function flush()
    local out = lines
    lines = {}
    for _, text in ipairs(out) do
        TriggerEvent('chat:addMessage', { args = { TAG, text } })
        Wait(40)
    end
end

local function diag(ped)
    local ok, r = pcall(function() return exports.bs_weapons:GripDiagnostics(ped) end)
    if ok and type(r) == 'table' then return r end
    return nil
end

local function suspend(ms)
    pcall(function() return exports.bs_weapons:GripPoseSuspend(ms) end)
end

local function n(v, places)
    return ('%.' .. (places or 3) .. 'f'):format(tonumber(v) or 0.0)
end

local function yes(v) return v and L('fpdbg.grip.yes') or L('fpdbg.grip.no') end

-- Prints every candidate against one entity. onlyHits keeps an attachment prop's list short.
local function boneList(entity, onlyHits)
    local hits = 0
    for _, name in ipairs(CANDIDATES) do
        local index = GetEntityBoneIndexByName(entity, name)
        if index and index >= 0 then
            hits = hits + 1
            say(onlyHits and 'fpdbg.grip.part_bone' or 'fpdbg.grip.bone_found', { name = name, index = index })
        elseif not onlyHits then
            say('fpdbg.grip.bone_absent', { name = name })
        end
    end
    return hits
end

-- Writes the IK target every frame for ms, re-reading the point because the weapon moves with the ped,
-- and returns the closest the left hand came to it. flags = nil writes nothing: that is the baseline.
local function measure(ped, flags, ms, ikPart)
    local best, until_ = 9.999, GetGameTimer() + ms
    suspend(ms + 800)
    while GetGameTimer() < until_ do
        local d = diag(ped)
        if d and d.target then
            if flags then
                SetIkTarget(ped, ikPart, 0, -1, d.target.x, d.target.y, d.target.z, flags, 0, 0)
            end
            if d.handToTarget and d.handToTarget < best then best = d.handToTarget end
        end
        Wait(0)
    end
    return best
end

local function report()
    local ped = PlayerPedId()
    if GetResourceState('bs_weapons') ~= 'started' then say('fpdbg.grip.no_weapons'); return end
    local d = diag(ped)
    if not d then say('fpdbg.grip.no_export'); return end
    if not d.weapon then say('fpdbg.grip.unarmed'); return end

    say('fpdbg.grip.title')
    say('fpdbg.grip.weapon', { name = tostring(d.weaponName or '?'), hash = tostring(d.weaponHash),
        entity = tostring(d.weapon), model = tostring(d.weaponModel) })
    say('fpdbg.grip.state', { enabled = yes(d.enabled), grip = yes(d.hasGrip), pose = yes(d.canPose),
        list = yes(d.inTargets), view = tostring(d.viewMode) })

    say('fpdbg.grip.components')
    if #d.components == 0 then say('fpdbg.grip.none') end
    for _, c in ipairs(d.components) do
        say('fpdbg.grip.component', { name = tostring(c.name), hash = tostring(c.hash), fitted = yes(c.fitted) })
    end

    say('fpdbg.grip.bones')
    boneList(d.weapon, false)

    say('fpdbg.grip.parts')
    if #d.parts == 0 then say('fpdbg.grip.none') end
    for _, p in ipairs(d.parts) do
        local wanted = p.mountBone and GetEntityBoneIndexByName(d.weapon, p.mountBone) or -1
        say('fpdbg.grip.part', { key = tostring(p.key), id = tostring(p.id), model = tostring(p.model),
            bone = tostring(p.mountBone or '-'), index = tostring(wanted) })
        if boneList(p.object, true) == 0 then say('fpdbg.grip.part_nobones') end
    end
    if d.gripProp then
        say('fpdbg.grip.prop', { entity = tostring(d.gripProp), model = tostring(d.gripPropModel) })
    end

    local tl, tw = d.targetLocal or {}, d.target or {}
    say('fpdbg.grip.resolve', { source = tostring(d.source or '-'),
        lx = n(tl.x), ly = n(tl.y), lz = n(tl.z), wx = n(tw.x, 2), wy = n(tw.y, 2), wz = n(tw.z, 2) })
    say('fpdbg.grip.offset', { ox = n(d.offset.x), oy = n(d.offset.y), oz = n(d.offset.z),
        part = tostring(d.ikPart), flags = tostring(d.ikFlags), bin = tostring(d.blendIn), bout = tostring(d.blendOut) })
    say('fpdbg.grip.hand', { d = n(d.handToTarget) })

    if d.viewMode == 4 then say('fpdbg.grip.first_person') end
    say('fpdbg.grip.sweep', { ms = tostring(STEP_MS) })
    local base = measure(ped, nil, STEP_MS, d.ikPart)
    say('fpdbg.grip.sweep_base', { d = n(base) })
    local bestFlag, bestValue = nil, 9.999
    for _, f in ipairs(FLAGS) do
        local got = measure(ped, f.value, STEP_MS, d.ikPart)
        say('fpdbg.grip.sweep_flag', { flags = tostring(f.value), label = f.label, d = n(got) })
        if got < bestValue then bestFlag, bestValue = f, got end
    end
    suspend(0)
    if bestFlag and base - bestValue >= MOVED_BY then
        say('fpdbg.grip.works', { flags = tostring(bestFlag.value), label = bestFlag.label, d = n(bestValue) })
    elseif base < 9.0 then
        say('fpdbg.grip.ignored')
    end
    -- No verdict when the baseline never measured: that means the weapon went away mid-sweep, not that
    -- the IK was ignored. Run it again standing still rather than reading anything into the numbers.
    say('fpdbg.grip.end')
end

RegisterNetEvent('bs:fpdebug:gripprobe', function()
    if busy then return end
    busy = true
    CreateThread(function()
        local ok, err = pcall(report)
        if not ok then say('fpdbg.grip.failed', { error = tostring(err) }) end
        flush()
        busy = false
    end)
end)

RegisterCommand('gripprobe', function()
    if busy then return end
    TriggerServerEvent('bs:fpdebug:gripprobe')
end, false)
