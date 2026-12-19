-- bs_weapons - the guns you are carrying, drawn on your body.
-- Hotbar item data decides which stowed guns are drawn, including guns not yet equipped on the ped.
-- Other guns actually held by the ped can also show. The weapon in your hands is never drawn twice. The list goes out on
-- a replicated state bag and every machine builds its own local props from it, so nothing is networked
-- except a short list of hashes and fitted appearance. Nothing here runs while
-- Weapons.OnBody.enabled is false.

Weapons = Weapons or {}

local B = Weapons.OnBody or {}
local UNARMED = GetHashKey('WEAPON_UNARMED')

local props = {}        -- [ped] = { [slotName] = { obj = , hash = } }
local mine = nil        -- last list published for us, including appearance data
local lastBuild = 0

local function on() return B.enabled == true end

local function groupName(hash)
    local g = GetWeapontypeGroup(hash)
    for _, name in ipairs({ 'GROUP_RIFLE', 'GROUP_SMG', 'GROUP_SHOTGUN', 'GROUP_SNIPER', 'GROUP_MG',
        'GROUP_HEAVY', 'GROUP_PISTOL', 'GROUP_STUNGUN', 'GROUP_MELEE', 'GROUP_THROWN',
        'GROUP_PETROLCAN', 'GROUP_FIREEXTINGUISHER' }) do
        if g == GetHashKey(name) then return name end
    end
    return nil
end

local function hidden(group)
    for _, name in ipairs(B.hide or {}) do if name == group then return true end end
    return false
end

--- Live tuning, by group name: a full pos/rot pair that wins over the config while it is set.
--- /bs_onbody_tune fills this in game and prints it ready to paste into config_onbody.lua.
local tune = {}

local function copy3(v, fallback)
    v = v or {}
    fallback = fallback or {}
    return { x = v.x or fallback.x or 0.0, y = v.y or fallback.y or 0.0, z = v.z or fallback.z or 0.0 }
end

-- Backpacks
-- A worn pack takes the upper back, which is where a slung long gun wants to be. bs_inventory knows,
-- but only for the local player (its Equip.last is local), so we ask it for ourselves and put the
-- answer on the same state bag as the gun list. Every machine then places everyone's guns the same
-- way. The flag rides as a named key on the list: ipairs still walks only the hashes.

local function packCfg()
    local cfg = B.pack
    if type(cfg) ~= 'table' or cfg.enabled ~= true then return nil end
    return cfg
end

--- Do we have a backpack on, and is it actually being drawn? 'on' is worn and visible; 'off' is worn
--- but hidden, which leaves the upper back clear, so it counts as no pack.
local function myPack()
    if not packCfg() then return false end
    local ok, state = pcall(function() return exports.bs_inventory:GetBackpackAppearance() end)
    return ok and state == 'on'
end

local function listPack(list)
    return type(list) == 'table' and list.pack == true
end

--- The pack nudge for one slot, or nothing. Only the slots named in B.pack.slots care.
local function packShift(slotName, pos, rot, worn)
    local cfg = packCfg()
    if not (cfg and worn and slotName and (cfg.slots or {})[slotName]) then return pos, rot end
    local add, rotAdd = cfg.add or {}, cfg.rotAdd or {}
    return {
        x = pos.x + (add.x or 0.0), y = pos.y + (add.y or 0.0), z = pos.z + (add.z or 0.0),
    }, {
        x = rot.x + (rotAdd.x or 0.0), y = rot.y + (rotAdd.y or 0.0), z = rot.z + (rotAdd.z or 0.0),
    }
end

--- Which body slot a weapon hangs in, and the offsets to use. nil means it is not drawn.
--- Resolved slot default -> perGroup -> per weapon override -> live tuning, field by field.
local function placement(hash, weaponName)
    local over = (B.overrides or {})[weaponName or '']
    local group = groupName(hash)
    if not over and (not group or hidden(group)) then return nil end

    local slotName = over and over.slot
    if not slotName then
        for name, slot in pairs(B.slots or {}) do
            for _, g in ipairs(slot.groups or {}) do
                if g == group then slotName = name break end
            end
            if slotName then break end
        end
    end
    local slot = slotName and (B.slots or {})[slotName]
    if not slot then return nil end

    local perGroup = group and (slot.perGroup or {})[group] or nil
    local live = group and tune[group] or nil

    local bone = (over and over.bone) or (perGroup and perGroup.bone) or slot.bone
    local pos = copy3(slot.pos)
    local rot = copy3(slot.rot)
    for _, layer in ipairs({ perGroup, over, live }) do
        if layer then
            pos = copy3(layer.pos, pos)
            rot = copy3(layer.rot, rot)
        end
    end

    return slotName, bone, pos, rot, group
end

-- Props

local function drop(entry)
    if entry and entry.obj and DoesEntityExist(entry.obj) then
        DetachEntity(entry.obj, false, false)
        DeleteEntity(entry.obj)
    end
end

local function clearPed(ped)
    local set = props[ped]
    if not set then return end
    for _, entry in pairs(set) do drop(entry) end
    props[ped] = nil
end

local function clearAll()
    for ped in pairs(props) do clearPed(ped) end
    props = {}
end

local function makeProp(ped, hash, bone, pos, rot, visual)
    local boneIndex = GetEntityBoneIndexByName(ped, bone)
    if not boneIndex or boneIndex < 0 then return nil end

    local at = GetEntityCoords(ped)
    local obj
    local weaponObject = false
    if IsWeaponValid(hash) then
        RequestWeaponAsset(hash, 31, 0)
        local waited = 0
        while not HasWeaponAssetLoaded(hash) and waited < 1500 do Wait(10); waited = waited + 10 end
        if HasWeaponAssetLoaded(hash) then
            -- The weapon object supports fitted components and tint. Each client
            -- renders its own copy from bsOnBody; the object is never networked.
            obj = CreateWeaponObject(hash, 1, at.x, at.y, at.z - 10.0, true, 1.0, 0)
            weaponObject = obj and obj ~= 0 and DoesEntityExist(obj)
        end
    end

    if not weaponObject then
        -- Add-on weapons can lack a loaded weapon asset. Keep the gun visible
        -- with its model even when component/tint rendering is unavailable.
        local model = GetWeapontypeModel(hash)
        if not model or model == 0 or not IsModelValid(model) then return nil end
        RequestModel(model)
        local waited = 0
        while not HasModelLoaded(model) and waited < 1500 do Wait(10); waited = waited + 10 end
        if not HasModelLoaded(model) then return nil end
        obj = CreateObject(model, at.x, at.y, at.z, false, false, false)
        SetModelAsNoLongerNeeded(model)
        if not obj or obj == 0 or not DoesEntityExist(obj) then return nil end
    end

    visual = visual or {}
    if weaponObject then
        for _, component in ipairs(visual.components or {}) do
            pcall(GiveWeaponComponentToWeaponObject, obj, tonumber(component))
        end
        if type(visual.tint) == 'number' then
            pcall(SetWeaponObjectTintIndex, obj, visual.tint)
        end
    end
    SetEntityCollision(obj, false, false)
    SetEntityCompletelyDisableCollision(obj, false, false)
    AttachEntityToEntity(obj, ped, boneIndex,
        pos.x or 0.0, pos.y or 0.0, pos.z or 0.0,
        rot.x or 0.0, rot.y or 0.0, rot.z or 0.0,
        false, false, false, true, 2, true)
    return obj
end

--- Bring one ped's props in line with the list on its state bag.
local function apply(ped, list)
    local set = props[ped] or {}
    props[ped] = set

    local worn = listPack(list)
    local wanted = {}
    local count = 0
    for _, hash in ipairs(list or {}) do
        hash = tonumber(hash)
        if hash and count < (B.maxPerPed or 2) then
            local slotName, bone, pos, rot, group = placement(hash, nil)
            if slotName and not wanted[slotName] then
                pos, rot = packShift(slotName, pos, rot, worn)
                local visual = type(list.details) == 'table' and list.details[tostring(hash)] or nil
                wanted[slotName] = { hash = hash, bone = bone, pos = pos, rot = rot, group = group,
                    packWorn = worn, visual = visual,
                    signature = type(visual) == 'table' and visual.signature or '' }
                count = count + 1
            end
        end
    end

    -- Gone, a different gun in that slot, or the pack came off and the offsets have to change
    for slotName, entry in pairs(set) do
        local want = wanted[slotName]
        if not want or want.hash ~= entry.hash or want.packWorn ~= entry.packWorn
            or want.signature ~= entry.signature
            or not DoesEntityExist(entry.obj) then
            drop(entry)
            set[slotName] = nil
        end
    end

    for slotName, want in pairs(wanted) do
        if not set[slotName] then
            local obj = makeProp(ped, want.hash, want.bone, want.pos, want.rot, want.visual)
            if obj then
                set[slotName] = { obj = obj, hash = want.hash, bone = want.bone,
                    pos = want.pos, rot = want.rot, group = want.group, packWorn = want.packWorn,
                    slotName = slotName, signature = want.signature }
            end
        end
    end
end

-- What we are carrying

-- Every firearm the config knows, in a fixed order, so the list this builds does not jitter.
local candidates = nil
local function candidateList()
    if candidates then return candidates end
    local seen, names = {}, {}
    local function add(name)
        if type(name) == 'string' and name ~= '' and not seen[name] then
            seen[name] = true
            names[#names + 1] = name
        end
    end
    for name in pairs(Weapons.Magazines or {}) do add(name) end
    for _, att in pairs(Weapons.Attachments or {}) do
        for name in pairs(att.components or {}) do add(name) end
    end
    for name in pairs(B.overrides or {}) do add(name) end
    table.sort(names)

    candidates = {}
    for _, name in ipairs(names) do candidates[#candidates + 1] = { name = name, hash = GetHashKey(name) } end
    return candidates
end

local function weaponVisual(ped, hash, name)
    local components = {}
    if type(name) == 'string' then
        for _, attachment in pairs(Weapons.Attachments or {}) do
            local componentName = (attachment.components or {})[name]
            if componentName then
                local component = GetHashKey(componentName)
                if HasPedGotWeaponComponent(ped, hash, component) then
                    components[#components + 1] = component
                end
            end
        end
    end
    table.sort(components)
    local tint = GetPedWeaponTintIndex(ped, hash)
    return { components = components, tint = tint,
        signature = tostring(tint) .. ':' .. table.concat(components, ',') }
end

local function carried()
    local ped = PlayerPedId()
    local out = { details = {} }
    if IsPedDeadOrDying(ped, true) then return out end

    local inHand = GetSelectedPedWeapon(ped)
    local seen = {}

    local function consider(hash, name, itemBacked)
        hash = tonumber(hash)
        -- The gun in your hands is already on screen; drawing it again puts a second one on your back.
        if not hash or hash == UNARMED or hash == inHand or seen[hash] then return end
        if not itemBacked and not HasPedGotWeapon(ped, hash, false) then return end
        if not placement(hash, name) then return end
        seen[hash] = true
        out[#out + 1] = hash
        out.details[tostring(hash)] = weaponVisual(ped, hash, name)
    end

    -- The hotbar first: with more guns than body slots, the ones bound there are the ones that show.
    local ok, slots = pcall(function() return exports.bs_inventory:Slots() end)
    if ok and type(slots) == 'table' then
        local keys = {}
        for key in pairs(slots) do
            local index = tonumber(key)
            if index and index >= 1 and index <= 5 and index % 1 == 0 then keys[#keys + 1] = index end
        end
        table.sort(keys)
        for _, key in ipairs(keys) do
            local slot = slots[tostring(key)] or slots[key]
            local name = type(slot) == 'table' and slot.weapon
            if type(name) == 'string' and name ~= '' then consider(GetHashKey(name), name, true) end
        end
    end

    -- Then anything else the ped is carrying, item or no item.
    for _, entry in ipairs(candidateList()) do consider(entry.hash, entry.name) end
    return out
end

local function same(a, b)
    if #a ~= #b then return false end
    -- A pack going on or coming off moves the gun, so it has to count as a change.
    if (a.pack == true) ~= (b.pack == true) then return false end
    for i = 1, #a do
        if a[i] ~= b[i] then return false end
        local key = tostring(a[i])
        local av = type(a.details) == 'table' and a.details[key] or nil
        local bv = type(b.details) == 'table' and b.details[key] or nil
        if (av and av.signature) ~= (bv and bv.signature) then return false end
    end
    return true
end

local function publish()
    local list = carried()
    if myPack() then list.pack = true end
    if mine and same(mine, list) then return end
    mine = list
    LocalPlayer.state:set('bsOnBody', #list > 0 and list or nil, true)
end

local function forget()
    mine = nil
    LocalPlayer.state:set('bsOnBody', nil, true)
    clearAll()
end
AddEventHandler('bs:weapons:forgetAll', forget)
AddEventHandler('bs:hook:player:unloaded', forget)

-- Loops

CreateThread(function()
    while true do
        if not on() then
            if mine then forget() end
            Wait(3000)
        else
            Wait(B.refreshMs or 700)
            publish()
        end
    end
end)

CreateThread(function()
    while true do
        if not on() then
            if next(props) then clearAll() end
            Wait(3000)
        else
            Wait(500)
            local me = PlayerPedId()
            local here = GetEntityCoords(me)
            local alive = {}

            for _, player in ipairs(GetActivePlayers()) do
                local ped = GetPlayerPed(player)
                if ped and ped ~= 0 and DoesEntityExist(ped) and not IsPedDeadOrDying(ped, true)
                    and #(GetEntityCoords(ped) - here) <= (B.range or 30.0) then
                    alive[ped] = true
                    local state = Player(GetPlayerServerId(player)).state
                    apply(ped, state and state.bsOnBody or nil)
                end
            end

            -- Anyone who walked off, died or left
            for ped in pairs(props) do
                if not alive[ped] then clearPed(ped) end
            end
        end
    end
end)

-- Live tuning (staff)
-- The offsets above are prior art, not this server's models: the last centimetre has to be seen in game.
-- /bs_onbody_tune nudges the gun on YOUR body only - the props are local - and prints a perGroup table.

local function notify(kind, message)
    TriggerEvent('bs:ui:notify', { type = kind, message = message, duration = 3500 })
end

local staff = nil
local function isStaff()
    if staff ~= nil then return staff end
    local ok, info = pcall(BSB.Await, 'admin:whoami', 5000)
    if ok and type(info) == 'table' then staff = info.admin == true end
    return staff == true
end

--- Re-seat the props already on our own ped with freshly resolved offsets. No prop is rebuilt.
local function reseat()
    local me = PlayerPedId()
    local set = props[me]
    if not set then return 0 end
    local worn = myPack()
    local count = 0
    for _, entry in pairs(set) do
        if entry.obj and DoesEntityExist(entry.obj) then
            local slotName, bone, pos, rot, group = placement(entry.hash, nil)
            if bone and pos and rot then
                pos, rot = packShift(slotName, pos, rot, worn)
                entry.bone, entry.pos, entry.rot, entry.group = bone, pos, rot, group
                entry.slotName, entry.packWorn = slotName, worn
                DetachEntity(entry.obj, false, false)
                AttachEntityToEntity(entry.obj, me, GetEntityBoneIndexByName(me, bone),
                    pos.x, pos.y, pos.z, rot.x, rot.y, rot.z, true, true, false, true, 1, true)
                count = count + 1
            end
        end
    end
    return count
end

--- The group being tuned: the one asked for, else the first gun actually on our body.
local target = nil
local function currentGroup()
    if target then return target end
    local set = props[PlayerPedId()] or {}
    for _, entry in pairs(set) do
        if entry.group then return entry.group end
    end
    return nil
end

local function values(group)
    local live = tune[group]
    if live then return live.pos, live.rot end
    for _, slot in pairs(B.slots or {}) do
        for _, g in ipairs(slot.groups or {}) do
            if g == group then
                local per = (slot.perGroup or {})[group]
                return copy3(per and per.pos, copy3(slot.pos)), copy3(per and per.rot, copy3(slot.rot))
            end
        end
    end
    return nil
end

local function line(group)
    local pos, rot = values(group)
    if not pos then return group .. ': not a body group' end
    return ('%s  pos %.3f %.3f %.3f  rot %.1f %.1f %.1f')
        :format(group, pos.x, pos.y, pos.z, rot.x, rot.y, rot.z)
end

local function dump()
    print('^2[BeyondSurvival]^7 (weapons) on-body offsets - paste into Weapons.OnBody.slots[...].perGroup:')
    local groups = {}
    for group in pairs(tune) do groups[#groups + 1] = group end
    if #groups == 0 then
        for _, slot in pairs(B.slots or {}) do
            for _, g in ipairs(slot.groups or {}) do groups[#groups + 1] = g end
        end
    end
    table.sort(groups)
    for _, group in ipairs(groups) do
        local pos, rot = values(group)
        if pos then
            print(('    %s = { pos = { x = %.3f, y = %.3f, z = %.3f }, rot = { x = %.1f, y = %.1f, z = %.1f } },')
                :format(group, pos.x, pos.y, pos.z, rot.x, rot.y, rot.z))
        end
    end
end

local AXES = { x = 'pos', y = 'pos', z = 'pos', rx = 'rot', ry = 'rot', rz = 'rot' }

RegisterCommand(B.tuneCommand or 'bs_onbody_tune', function(_, args)
    if not on() then notify('warn', L('wp.onbody_off')) return end
    if not isStaff() then notify('warn', L('wp.onbody_staff')) return end

    local what = (args[1] or ''):lower()

    if what == 'group' then
        target = args[2] and args[2]:upper() or nil
        notify('info', target and line(target) or L('wp.onbody_none'))
        return
    end

    if what == 'print' then
        dump()
        notify('info', L('wp.onbody_printed'))
        return
    end

    if what == 'reset' then
        tune = {}
        reseat()
        notify('info', L('wp.onbody_reset'))
        return
    end

    local group = currentGroup()
    if not group then notify('warn', L('wp.onbody_none')) return end

    local axis = AXES[what]
    if axis then
        local pos, rot = values(group)
        tune[group] = { pos = copy3(pos), rot = copy3(rot) }
        local step = axis == 'pos' and (B.tuneStep or 0.01) or (B.tuneStepRot or 5.0)
        local times = tonumber(args[2]) or 1.0
        local key = axis == 'pos' and what or what:sub(2)
        tune[group][axis][key] = tune[group][axis][key] + step * times
        reseat()
    end

    notify('info', line(group))
    print('^5[BeyondSurvival]^7 (weapons) ' .. line(group))
end, false)

TriggerEvent('chat:addSuggestion', '/' .. (B.tuneCommand or 'bs_onbody_tune'),
    'Staff: nudge the gun on your body (x|y|z|rx|ry|rz [times], group GROUP_RIFLE, print, reset)')

-- Exports for an external tuner
-- Same job as /bs_onbody_tune, but driven from outside: read where the gun is, try a transform
-- without saving it, and read back the per-class defaults. Everything here is a no-op when the
-- switch is off or nothing is slung, and nothing here throws: a tuner polling every frame must not
-- be able to take the resource down. Output is console only, so no new user-facing strings.

--- The weapon name behind a hash, if the config knows one. Only for display.
local function weaponName(hash)
    for _, entry in ipairs(candidateList()) do
        if entry.hash == hash then return entry.name end
    end
    return ''
end

--- The gun we would tune: the one on the back if there is one, else whatever else is on our body.
local function slung()
    local me = PlayerPedId()
    local set = props[me]
    if not set then return nil, me end
    local pick = nil
    for slotName, entry in pairs(set) do
        if entry.obj and DoesEntityExist(entry.obj) then
            if slotName == 'back' then return entry, me, slotName end
            if not pick then pick = { entry, slotName } end
        end
    end
    if pick then return pick[1], me, pick[2] end
    return nil, me
end

local function guard(fn, fallback)
    return function(...)
        local ok, result = pcall(fn, ...)
        if ok then return result end
        return fallback
    end
end

--- Where the currently slung weapon is, and on what.
--- { ok, reason, class, model, hash, bone, boneIndex, pos = {x,y,z}, rot = {x,y,z}, packWorn }
--- ok = false with a reason when the switch is off or nothing is slung.
exports('SlingGet', guard(function()
    local blank = { ok = false, reason = nil, class = '', model = '', hash = 0, bone = '',
        boneIndex = -1, pos = { x = 0.0, y = 0.0, z = 0.0 }, rot = { x = 0.0, y = 0.0, z = 0.0 },
        packWorn = false }
    if not on() then blank.reason = 'onbody disabled' return blank end

    local entry, ped = slung()
    if not entry then
        local selected = GetSelectedPedWeapon(ped)
        blank.reason = selected ~= UNARMED and placement(selected, weaponName(selected))
            and 'holster the weapon first' or 'nothing slung'
        blank.packWorn = myPack() == true
        return blank
    end

    local bone = entry.bone or ''
    return {
        ok        = true,
        reason    = nil,
        class     = entry.group or '',
        model     = weaponName(entry.hash),   -- the weapon name, the pair to `hash`
        hash      = entry.hash or 0,
        bone      = bone,
        boneIndex = bone ~= '' and GetEntityBoneIndexByName(ped, bone) or -1,
        pos       = copy3(entry.pos),
        rot       = copy3(entry.rot),
        packWorn  = entry.packWorn == true,
    }
end, { ok = false, reason = 'error', class = '', model = '', hash = 0, bone = '', boneIndex = -1,
    pos = { x = 0.0, y = 0.0, z = 0.0 }, rot = { x = 0.0, y = 0.0, z = 0.0 }, packWorn = false }))

--- Re-attach the slung weapon with these offsets, without saving anything. Any of the three may be
--- nil and keeps what the prop has now; all three nil puts the configured values back.
--- The prop is never rebuilt, so this is cheap enough to call from a slider.
exports('SlingPreview', guard(function(pos, rot, boneName)
    if not on() then return false end
    local entry, ped, slotName = slung()
    if not entry or not entry.obj or not DoesEntityExist(entry.obj) then return false end

    if pos == nil and rot == nil and boneName == nil then
        return reseat() > 0
    end

    local bone = (type(boneName) == 'string' and boneName ~= '' and boneName) or entry.bone
    if type(bone) ~= 'string' or bone == '' then return false end
    local index = GetEntityBoneIndexByName(ped, bone)
    if not index or index < 0 then return false end

    local newPos = copy3(type(pos) == 'table' and pos or nil, entry.pos)
    local newRot = copy3(type(rot) == 'table' and rot or nil, entry.rot)

    DetachEntity(entry.obj, false, false)
    AttachEntityToEntity(entry.obj, ped, index,
        newPos.x, newPos.y, newPos.z, newRot.x, newRot.y, newRot.z,
        true, true, false, true, 1, true)
    entry.bone, entry.pos, entry.rot, entry.slotName = bone, newPos, newRot, slotName or entry.slotName
    return true
end, false))

--- The per-class defaults as they stand: slot default -> perGroup -> live /bs_onbody_tune nudge,
--- keyed by weapon group. `hidden` marks a group that is in B.hide and so never drawn.
exports('SlingClasses', guard(function()
    local out = {}
    for slotName, slot in pairs(B.slots or {}) do
        for _, group in ipairs(slot.groups or {}) do
            local per = (slot.perGroup or {})[group]
            local live = tune[group]
            local pos = copy3(slot.pos)
            local rot = copy3(slot.rot)
            for _, layer in ipairs({ per, live }) do
                if layer then
                    pos = copy3(layer.pos, pos)
                    rot = copy3(layer.rot, rot)
                end
            end
            out[group] = {
                slot   = slotName,
                bone   = (per and per.bone) or slot.bone or '',
                pos    = pos,
                rot    = rot,
                tuned  = live ~= nil,
                hidden = hidden(group),
            }
        end
    end
    return out
end, {}))

--- Diagnostics, console only. The offsets above are in the BONE's space, not the ped's, and which
--- local axis is "up the spine" versus "out from the back" can only be read off in game. This prints
--- the bone's world position against the prop's so the axes can be identified in one step: nudge one
--- axis with SlingPreview, call this, and see which way the prop actually moved.
exports('SlingDebug', guard(function()
    local entry, ped, slotName = slung()
    if not entry then
        print('^3[BeyondSurvival]^7 (weapons) sling: nothing slung (enabled=' .. tostring(on()) .. ')')
        return false
    end
    local bone = entry.bone or ''
    local bonePos = GetWorldPositionOfEntityBone(ped, GetEntityBoneIndexByName(ped, bone))
    local propPos = GetEntityCoords(entry.obj)
    local footZ = GetEntityCoords(ped).z
    print(('^5[BeyondSurvival]^7 (weapons) sling %s %s on %s (slot %s, pack %s)')
        :format(entry.group or '?', weaponName(entry.hash), bone, tostring(slotName),
            tostring(entry.packWorn == true)))
    print(('    offset pos %.3f %.3f %.3f  rot %.1f %.1f %.1f')
        :format(entry.pos.x, entry.pos.y, entry.pos.z, entry.rot.x, entry.rot.y, entry.rot.z))
    print(('    bone world %.3f %.3f %.3f  (%.3f m above the ped origin)')
        :format(bonePos.x, bonePos.y, bonePos.z, bonePos.z - footZ))
    print(('    prop world %.3f %.3f %.3f  (%.3f m above the ped origin, %.3f m below the bone)')
        :format(propPos.x, propPos.y, propPos.z, propPos.z - footZ, bonePos.z - propPos.z))
    return true
end, false))

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then clearAll() end
end)
