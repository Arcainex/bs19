-- bs_admin - staff free-camera movement

Noclip = { active = false }

local speed = Admin.Settings.noclipSpeed

local controlledPed

function Noclip.Toggle(state)
    if state == nil then state = not Noclip.active end
    if state == Noclip.active then return state end
    if state then
        if AdminZSpectateActive and AdminZSpectateActive() then AdminZSpectateStop() end
        local ped = PlayerPedId()
        if not DoesEntityExist(ped) or IsEntityDead(ped) then return false end
        controlledPed = ped
        SetEntityInvincible(ped, true)
        SetEntityVisible(ped, false, false)
        SetEntityCollision(ped, false, false)
        FreezeEntityPosition(ped, true)
    elseif controlledPed and DoesEntityExist(controlledPed) then
        local hidden, god, frozen = Noclip.StaffOverrides()
        SetEntityCollision(controlledPed, true, true)
        FreezeEntityPosition(controlledPed, frozen)
        SetEntityVisible(controlledPed, not hidden, false)
        SetEntityInvincible(controlledPed, god)
    end
    if not state then controlledPed = nil end
    Noclip.active = state
    return state
end

CreateThread(function()
    while true do
        if Noclip.active then
            local ped = controlledPed
            if PlayerPedId() ~= ped or not DoesEntityExist(ped) or IsEntityDead(ped) then
                Noclip.Toggle(false)
                goto nextFrame
            end
            local cam = GetGameplayCamRot(2)
            local pos = GetEntityCoords(ped)

            -- Disable first, then read the disabled state (a disabled control always reads as not pressed).
            DisableControlAction(0, 32, true)   -- W
            DisableControlAction(0, 33, true)   -- S
            DisableControlAction(0, 34, true)   -- A
            DisableControlAction(0, 35, true)   -- D
            DisableControlAction(0, 22, true)   -- space
            DisableControlAction(0, 44, true)   -- Q
            DisableControlAction(0, 21, true)   -- shift
            DisableControlAction(0, 36, true)   -- ctrl
            DisableControlAction(0, 268, true)

            local mult = speed
            if IsDisabledControlPressed(0, 21) then mult = mult * Admin.Settings.noclipFastMult end
            if IsDisabledControlPressed(0, 36) then mult = mult * Admin.Settings.noclipSlowMult end

            local dx, dy, dz = 0.0, 0.0, 0.0
            if IsDisabledControlPressed(0, 32) then dy = mult end        -- W
            if IsDisabledControlPressed(0, 33) then dy = -mult end       -- S
            if IsDisabledControlPressed(0, 34) then dx = -mult end       -- A
            if IsDisabledControlPressed(0, 35) then dx = mult end        -- D
            if IsDisabledControlPressed(0, 22) then dz = mult end        -- space
            if IsDisabledControlPressed(0, 44) then dz = -mult end       -- Q

            if dx ~= 0.0 or dy ~= 0.0 or dz ~= 0.0 then
                local yaw = math.rad(cam.z)
                local pitch = math.rad(cam.x)
                local fx = -math.sin(yaw) * math.cos(pitch)
                local fy =  math.cos(yaw) * math.cos(pitch)
                local fz =  math.sin(pitch)
                local rx =  math.cos(yaw)
                local ry =  math.sin(yaw)

                SetEntityCoordsNoOffset(ped,
                    pos.x + fx * dy + rx * dx,
                    pos.y + fy * dy + ry * dx,
                    pos.z + fz * dy + dz, true, true, true)
            end

            SetEntityHeading(ped, cam.z)
        else
            Wait(250)
        end
        ::nextFrame::
        Wait(0)
    end
end)

AddEventHandler('bs:hook:player:unloaded', function() Noclip.Toggle(false) end)

AddEventHandler('onResourceStop', function(resource)
    if resource == GetCurrentResourceName() and Noclip.active then Noclip.Toggle(false) end
end)

-- Optional key toggle ("Noclip with \\" in F10 > Self). Off by default, saved per player.
-- The default key is OEM_5 (the \\ key on QWERTY). Any key can be set in Settings > Key Bindings > FiveM > "Staff: noclip".
Noclip.keyEnabled = GetResourceKvpInt('bs_admin:noclipkey') == 1

function Noclip.SetKeyEnabled(on)
    Noclip.keyEnabled = on == true
    SetResourceKvpInt('bs_admin:noclipkey', Noclip.keyEnabled and 1 or 0)
    return Noclip.keyEnabled
end

local checkingKey = false
local lastKeyFrame = -1
local function noclipKey()
    local frame = GetFrameCount()
    if checkingKey or lastKeyFrame == frame or not Noclip.keyEnabled then return end
    lastKeyFrame = frame
    if Noclip.active then Noclip.Toggle(false); return end
    checkingKey = true
    local ok, info = pcall(BSB.Await, 'admin:whoami', 5000)
    checkingKey = false
    if ok and info and info.admin == true and Noclip.keyEnabled and not Noclip.active then
        Noclip.Toggle(true)
    end
end

-- Preserve existing bindings and also cover the ISO keyboard's extra backslash key.
RegisterCommand('bs_staff_noclip', noclipKey, false)
RegisterKeyMapping('bs_staff_noclip', 'Staff: noclip (backslash)', 'keyboard', 'OEM_5')
RegisterCommand('bs_staff_noclip_alt', noclipKey, false)
RegisterKeyMapping('bs_staff_noclip_alt', 'Staff: noclip (alternative key)', 'keyboard', 'OEM_3')
RegisterCommand('bs_staff_noclip_iso', noclipKey, false)
RegisterKeyMapping('bs_staff_noclip_iso', 'Staff: noclip (ISO keyboard)', 'keyboard', 'OEM_102')
