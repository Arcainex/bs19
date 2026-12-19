local hidden = {}
local session

-- Temporary wheel changes must not become the saved character outfit.
exports('WardrobeOriginals', function(ped)
    local originals = { components = {}, props = {} }
    for _, saved in pairs(hidden) do
        if type(saved) == 'table' and saved.ped == ped then
            for slot, value in pairs(saved.components or {}) do
                originals.components[tostring(slot)] = value
            end
            for slot, value in pairs(saved.props or {}) do
                originals.props[tostring(slot)] = value
            end
        end
    end
    return originals
end)

AddEventHandler('bs:emotes:outfitApplying', function(ped, outfit)
    if ped ~= PlayerPedId() or type(outfit) ~= 'table' then return end
    for id, saved in pairs(hidden) do
        if type(saved) == 'table' and saved.ped == ped then
            for slot in pairs(saved.components or {}) do
                if outfit.components and outfit.components[tostring(slot)] then hidden[id] = nil break end
            end
            if hidden[id] then
                for slot in pairs(saved.props or {}) do
                    if outfit.props and outfit.props[tostring(slot)] then hidden[id] = nil break end
                end
            end
        end
    end
end)

-- Wheel order, clockwise from the top. `off` is the drawable worn when the piece is taken off;
-- male/female give it per freemode model when the two differ.
local choices = {
    { id = 'hat', label = 'Headwear', icon = 'clothes_hat', prop = 0 },
    { id = 'glasses', label = 'Glasses', icon = 'clothes_glasses', prop = 1 },
    { id = 'mask', label = 'Face covering', icon = 'clothes_mask', component = 1, off = 0 },
    { id = 'coat', label = 'Outer layer', icon = 'clothes_coat', component = 11, off = 15 },
    { id = 'vest', label = 'Vest', icon = 'clothes_vest', component = 9, off = 0 },
    { id = 'gloves', label = 'Gloves', icon = 'clothes_gloves', component = 3, off = 15 },
    { id = 'pants', label = 'Trousers', icon = 'clothes_trousers', component = 4, male = 61, female = 14 },
    { id = 'shoes', label = 'Footwear', icon = 'clothes_boots', component = 6 },
    { id = 'backpack', label = 'Backpack', icon = 'clothes_pack', component = 5, off = 0 },
}

local function freemode(ped)
    local model = GetEntityModel(ped)
    return model == joaat('mp_m_freemode_01') or model == joaat('mp_f_freemode_01')
end

local function itemFor(id)
    for _, item in ipairs(choices) do
        if item.id == id then return item end
    end
end

local function offFor(item, ped)
    if item.id == 'shoes' then
        local female = GetEntityModel(ped) == joaat('mp_f_freemode_01')
        local collection = female and 'female_apt01' or 'male_apt01'
        if not IsPedCollectionComponentVariationValid(ped, 6, collection, 1, 0) then return nil end
        local index = GetPedDrawableGlobalIndexFromCollection(ped, 6, collection, 1)
        return index >= 0 and index or nil
    end
    return item.off or (GetEntityModel(ped) == joaat('mp_f_freemode_01') and item.female or item.male)
end

local function toggle(item, ped)
    if item.id == 'backpack' then
        local ok, state, bagId = pcall(function() return exports.bs_inventory:GetBackpackAppearance() end)
        if not ok or state == 'none' then return end
        pcall(function() exports.bs_inventory:SetBackpackVisible(state == 'off', bagId) end)
        return
    end

    local saved = hidden[item.id]
    if saved and saved.ped == ped then
        for slot, value in pairs(saved.components or {}) do
            SetPedComponentVariation(ped, slot, value.drawable, value.texture, value.palette)
        end
        for slot, value in pairs(saved.props or {}) do
            if value.drawable < 0 then ClearPedProp(ped, slot)
            else SetPedPropIndex(ped, slot, value.drawable, value.texture, true) end
        end
        hidden[item.id] = nil
        return
    end

    -- Both actions can own the arms slot. Do not stack snapshots that would
    -- restore the other action's temporary drawable as the saved original.
    if (item.id == 'coat' and hidden.gloves) or (item.id == 'gloves' and hidden.coat) then return end

    if item.prop then
        local drawable = GetPedPropIndex(ped, item.prop)
        if drawable < 0 then return end
        hidden[item.id] = { ped = ped, props = {
            [item.prop] = { drawable = drawable, texture = GetPedPropTextureIndex(ped, item.prop) }
        } }
        ClearPedProp(ped, item.prop)
    else
        local drawable = GetPedDrawableVariation(ped, item.component)
        local off = offFor(item, ped)
        local plan = (item.id == 'coat' or item.id == 'gloves')
            and BS.WardrobeOffComponents(item.id, ped) or nil
        if item.id == 'coat' or item.id == 'gloves' then
            if not plan then return end
        else
            if off == nil or drawable == off or not IsPedComponentVariationValid(ped, item.component, off, 0) then return end
            plan = {{ slot = item.component, drawable = off, texture = 0, palette = 0 }}
        end
        local snapshot = { ped = ped, components = {} }
        for _, piece in ipairs(plan) do
            snapshot.components[piece.slot] = {
                drawable = GetPedDrawableVariation(ped, piece.slot),
                texture = GetPedTextureVariation(ped, piece.slot),
                palette = GetPedPaletteVariation(ped, piece.slot),
            }
        end
        for _, piece in ipairs(plan) do
            SetPedComponentVariation(ped, piece.slot, piece.drawable, piece.texture, piece.palette)
        end
        hidden[item.id] = snapshot
    end
end

-- 'on' worn, 'off' taken off here and can go back on, 'none' nothing in that slot to take off.
local function stateOf(item, ped)
    if item.id == 'backpack' then
        if GetResourceState('bs_inventory') ~= 'started' then return 'none' end
        local ok, state = pcall(function() return exports.bs_inventory:GetBackpackAppearance() end)
        return ok and state or 'none'
    end
    local saved = hidden[item.id]
    if saved and saved.ped == ped then return 'off' end
    if (item.id == 'coat' and hidden.gloves) or (item.id == 'gloves' and hidden.coat) then return 'none' end
    if item.prop then
        return GetPedPropIndex(ped, item.prop) >= 0 and 'on' or 'none'
    end
    -- The wheel must not offer an action that the validated variant resolver
    -- will refuse (notably unknown addon sleeves on the gloves segment).
    if item.id == 'coat' or item.id == 'gloves' then
        return BS.WardrobeOffComponents(item.id, ped) and 'on' or 'none'
    end
    local off = offFor(item, ped)
    return off ~= nil and GetPedDrawableVariation(ped, item.component) ~= off and 'on' or 'none'
end

local function slots(ped)
    local out = {}
    for _, item in ipairs(choices) do
        local state = stateOf(item, ped)
        out[#out + 1] = { id = item.id, label = item.label, icon = item.icon,
            disabled = state == 'none', active = state == 'on',
            note = state == 'off' and L('emote.put_on') or L('emote.take_off') }
    end
    return out
end

local gestures = {
    shoes = { 'mp_clothing@female@shoes', 'try_shoes_neutral_a' },
    pants = { 'mp_clothing@female@trousers', 'try_trousers_neutral_a' },
    hat = { 'missheistdockssetup1hardhat@', 'put_on_hat' },
    glasses = { 'mp_clothing@female@glasses', 'try_glasses_positive_a' },
    mask = { 'mp_masks@standard_car@ds@', 'put_on_mask' },
}
local upperGesture = { 'mp_clothing@female@shirt', 'try_shirt_neutral_a' }

local function close(current)
    if current ~= session or not current then return end
    session = nil
    if current.token then pcall(function() exports.bs_radial:Abandon(current.token) end) end
    if current.camera then pcall(function() exports.bs_inventory:CloseWardrobeCamera() end) end
    if current.gesture then
        StopAnimTask(current.ped, current.gesture[1], current.gesture[2], 3.0)
    end
end

local function ready(s)
    return session == s and PlayerPedId() == s.ped and not IsPedDeadOrDying(s.ped, true)
        and not IsPedInAnyVehicle(s.ped, false)
end

local function dress(s, item)
    local gesture = gestures[item.id] or upperGesture
    RequestAnimDict(gesture[1])
    local deadline = GetGameTimer() + 900
    while ready(s) and not HasAnimDictLoaded(gesture[1]) and GetGameTimer() < deadline do Wait(0) end
    if ready(s) and HasAnimDictLoaded(gesture[1]) then
        s.gesture = gesture
        local flag = (item.id == 'shoes' or item.id == 'pants') and 0 or 48
        TaskPlayAnim(s.ped, gesture[1], gesture[2], 4.0, -4.0, 1100, flag, 0, false, false, false)
        Wait(450)
    end
    if ready(s) then toggle(item, s.ped) end
    RemoveAnimDict(gesture[1])
end

local function open()
    if session then return end
    local s = { ped = PlayerPedId() }
    if not freemode(s.ped) or IsPedDeadOrDying(s.ped, true) or IsPedInAnyVehicle(s.ped, false) then return end
    session = s
    CreateThread(function()
        local ok, err = pcall(function()
            while ready(s) do
                s.opening = true
                s.token = exports.bs_radial:Begin({ title = L('emote.key_clothing'), anchor = 'left', survivorStyle = true,
                    blur = false, hold = false, items = slots(s.ped) })
                s.opening = false
                if not s.token then break end
                if not s.camera and GetResourceState('bs_inventory') == 'started' then
                    s.camera = exports.bs_inventory:OpenWardrobeCamera()
                end
                local answer
                repeat
                    Wait(20)
                    if not ready(s) then return end
                    answer = exports.bs_radial:Poll(s.token)
                until answer and answer.done
                s.token = nil
                local item = itemFor(answer.id)
                if not item then break end
                dress(s, item)
            end
        end)
        close(s)
        if not ok then print(('[bs_emotes] clothing wheel: %s'):format(err)) end
    end)
end

AddEventHandler('bs:ui:opened', function(what)
    if session and not (what == 'radial' and session.opening) then close(session) end
end)
AddEventHandler('bs:ui:requestClose', function(who)
    if session and not (who == 'radial' and session.opening) then close(session) end
end)
AddEventHandler('bs:hook:player:unloaded', function() close(session); hidden = {} end)
AddEventHandler('onResourceStop', function(resource)
    if resource == GetCurrentResourceName() or resource == 'bs_radial' or resource == 'bs_inventory' then close(session) end
end)

-- The same wardrobe opens from L, F5 or the command.
RegisterCommand('bs_clotheswheel', open, false)
RegisterKeyMapping('bs_clotheswheel', L('emote.key_clothing'), 'keyboard', 'L')
exports('OpenClothingWheel', open)

AddEventHandler('playerSpawned', function() hidden = {} end)
