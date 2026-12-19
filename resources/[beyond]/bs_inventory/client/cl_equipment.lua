-- bs_inventory - equipment state: what your gear does (carry weight, armour, stealth), not how it looks.

local Equip = { last = nil, stats = {}, backpackBase = nil }

local function restoreBag(ped)
    local base = Equip.backpackBase
    if base and Equip.basePed == ped and DoesEntityExist(ped) then
        SetPedComponentVariation(ped, 5, base.d, base.t, base.p)
    end
    Equip.backpackBase = nil
end

local function syncBackpackVisual()
    local ped = PlayerPedId()
    if not DoesEntityExist(ped) then return end
    if Equip.basePed ~= ped then
        Equip.backpackBase = nil
    end
    Equip.basePed = ped
    local item = Clothing.Items[Equip.last and Equip.last.backpack or '']
    local vis = Equip.packVisual
    if not item or (vis and vis.hidden) then restoreBag(ped) return end
    local sex = GetEntityModel(ped) == GetHashKey('mp_f_freemode_01') and 'female' or 'male'
    local legacy = (vis and vis[sex]) or (item.data.wear and item.data.wear[sex])
    if not legacy then restoreBag(ped) return end
    if not Equip.backpackBase then
        Equip.backpackBase = { d=GetPedDrawableVariation(ped,5), t=GetPedTextureVariation(ped,5),
            p=GetPedPaletteVariation(ped,5) }
    end
    if (GetPedDrawableVariation(ped, 5) ~= legacy.d or GetPedTextureVariation(ped, 5) ~= (legacy.t or 0)) then
        SetPedComponentVariation(ped, 5, legacy.d, legacy.t or 0, 0)
    end
end

AddEventHandler('onResourceStop', function(resource)
    if resource == GetCurrentResourceName() then restoreBag(PlayerPedId()) end
end)

AddEventHandler('bs:hook:player:unloaded', function()

    restoreBag(PlayerPedId())
    Equip.last, Equip.packVisual, Equip.basePed = nil, nil, nil
    Equip.stats, Equip.weight, Equip.maxWeight = {}, nil, nil
end)

local function backpackAppearance()
    if not (Equip.last and Equip.last.backpack) then return 'none' end
    local visual = Equip.packVisual
    return visual and visual.hidden and 'off' or 'on', visual and visual.bagId
end

local function setBackpackVisible(visible, expectedBagId)
    local state, bagId = backpackAppearance()
    if type(visible) ~= 'boolean' or state == 'none' or (expectedBagId and bagId ~= expectedBagId) then
        return false
    end
    if visible == (state == 'on') then return true end
    local result = BSB.Await('inventory:packLook', 8000, nil, not visible, expectedBagId or bagId)
    return result and result.ok == true or false
end

exports('GetBackpackAppearance', backpackAppearance)
exports('SetBackpackVisible', setBackpackVisible)

-- Existing callers pass the desired hidden state. Inventory remains the source
-- of truth for both the wardrobe and the inventory pack appearance control.
RegisterNetEvent('bs:inventory:backpackAppearance', function(hidden)
    CreateThread(function() setBackpackVisible(not hidden) end)
end)

CreateThread(function()
    while true do
        Wait(1000)
        if Equip.last and Equip.last.backpack then syncBackpackVisual() end
    end
end)
-- Bookkeeping only. `worn` is slot id to item name for everything equipped
function Equip.Apply(worn)
    Equip.last = worn or {}
    syncBackpackVisual()
end

RegisterNetEvent('bs:inventory:state', function(payload)
    if type(payload) ~= 'table' or type(payload.player) ~= 'table' then return end
    if payload.player.worn == nil then return end

    -- Totals come down with the state. The server already ran Clothing.Aggregate for the carry limit; recomputing here could disagree.
    Equip.stats = payload.player.equipStats or {}
    Equip.packVisual = payload.player.packVisual
    Equip.weight, Equip.maxWeight = tonumber(payload.player.weight) or 0, tonumber(payload.player.maxWeight) or 40

    Equip.Apply(payload.player.worn)
end)

-- Gear stats for other systems. bs_zombies reads them for the bite (armour) and sight range (stealth)
exports('EquipmentStats', function()
    local out = {}
    for k, v in pairs(Equip.stats or {}) do out[k] = v end
    return out
end)

-- What is worn right now, for anything that wants to ask (armour, warmth).
exports('WornItems', function()
    local out = {}
    for k, v in pairs(Equip.last or {}) do out[k] = v end
    return out
end)

exports('IsWearing', function(itemName)
    for _, item in pairs(Equip.last or {}) do
        if item == itemName then return true end
    end
    return false
end)

BSInvEquipment = Equip

-- Heavy load: above heavyLoadAt of the carry limit sprinting drains stamina faster; over the limit you cannot sprint.
CreateThread(function()
    local toldAt = -60000
    while true do
        local ratio = (Equip.maxWeight and Equip.maxWeight > 0) and (Equip.weight or 0) / Equip.maxWeight or 0
        local from = Inventory.Settings.heavyLoadAt or 0.8
        if ratio >= 1.0 then
            Wait(0)
            DisableControlAction(0, 21, true)   -- sprint, must be every frame
            -- Say why, otherwise it looks like a stuck sprint
            if IsDisabledControlJustPressed(0, 21) and GetGameTimer() - toldAt > 15000 then
                toldAt = GetGameTimer()
                TriggerEvent('bs:ui:notify', { type = 'warn', message = L('inv.cant_sprint_heavy'), duration = 4000 })
            end
        else
            Wait(250)
            if ratio >= from and IsPedSprinting(PlayerPedId()) then
                -- Extra drain per 250 ms, growing to heavySprintDrain at the limit.
                local drain = (ratio - from) / (1.0 - from) * (Inventory.Settings.heavySprintDrain or 1.5)
                pcall(function() exports.bs_core:AdjustStamina(-drain) end)
            end
        end
    end
end)
