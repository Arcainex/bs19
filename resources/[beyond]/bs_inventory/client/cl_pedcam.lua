-- bs_inventory - your character in the bag screen.

local Cam = {
    handle = nil,
    active = false,
}

-- Where the character stands on screen. `side` shifts the camera along its right vector
local VIEW = {
    -- A head-to-feet portrait needs distance, not a larger FOV: a wide lens distorts the clothes.
    distance = 3.55,
    cameraHeight = 0.20,  -- low camera, aligned with the full-body composition
    aimHeight = 0.24,     -- lower aim lifts the complete figure into frame
    side = 1.30,          -- beside the UI while keeping weapons inside frame
    fov = 42.0,
}

local function destroy()
    Cam.wardrobe = false
    Cam.active = false

    if Cam.handle then
        RenderScriptCams(false, false, 0, true, true)
        DestroyCam(Cam.handle, true)
        Cam.handle = nil
    end
end

Cam.Destroy = destroy

-- `preset` (optional) replaces VIEW for one start: Carter's Inventory passes Inventory.Carter.camera. Without it the framing above is used as before.
function Cam.Start(subject, preset)
    if Cam.active then return end

    local ped = subject or PlayerPedId()
    if not ped or ped == 0 or not DoesEntityExist(ped) then return end
    if IsPedDeadOrDying(ped, true) then return end

    local at = GetEntityCoords(ped)
    local heading = GetEntityHeading(ped)
    local view = VIEW
    if type(preset) == 'table' then
        view = {
            distance = tonumber(preset.distance) or VIEW.distance,
            cameraHeight = tonumber(preset.cameraHeight) or VIEW.cameraHeight,
            aimHeight = tonumber(preset.aimHeight) or VIEW.aimHeight,
            side = tonumber(preset.side) or VIEW.side,
            fov = tonumber(preset.fov) or VIEW.fov,
        }
    end

    -- In a vehicle: pull back far enough to frame the whole car, aimed at its middle.
    local veh = GetVehiclePedIsIn(ped, false)
    if veh ~= 0 then
        local mn, mx = GetModelDimensions(GetEntityModel(veh))
        local size = math.max(mx.x - mn.x, mx.y - mn.y, mx.z - mn.z)
        at = GetEntityCoords(veh)
        heading = GetEntityHeading(veh)
        view = {
            distance = math.max(view.distance, size * 1.45),
            cameraHeight = (mx.z - mn.z) * 0.45,
            aimHeight = (mx.z - mn.z) * 0.15,
            side = view.side * math.max(1.0, size / 2.6),
            fov = view.fov,
            far = size * 2.2,
        }
    end

    -- In front of the ped, in the direction it faces, not at a fixed world angle (which can put the camera inside a wall).
    local rad = math.rad(heading)
    local fx, fy = -math.sin(rad), math.cos(rad)   -- the ped's forward
    local rx, ry =  math.cos(rad), math.sin(rad)   -- and its right

    local cx = at.x + fx * view.distance + rx * view.side
    local cy = at.y + fy * view.distance + ry * view.side
    local cz = at.z + view.cameraHeight

    Cam.handle = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA',
        cx, cy, cz, 0.0, 0.0, 0.0, view.fov, false, 0)
    if not Cam.handle or Cam.handle == 0 then Cam.handle = nil return end

    -- Aimed at a point offset like the camera, so the ped sits off-center in a straight-on shot instead of a three-quarter view.
    PointCamAtCoord(Cam.handle,
        at.x + rx * view.side,
        at.y + ry * view.side,
        at.z + view.aimHeight)

    SetCamActive(Cam.handle, true)
    RenderScriptCams(true, true, 420, true, true)

    -- Depth of field so the world behind the character falls away; the game blur bs_inventory fades in does the rest.
    SetCamUseShallowDofMode(Cam.handle, true)
    SetCamNearDof(Cam.handle, 0.55)
    -- keep the whole car sharp when framing a vehicle
    SetCamFarDof(Cam.handle, math.max(3.20, view.distance + (view.far or 0) * 0.5))
    SetCamDofStrength(Cam.handle, 0.85)

    -- Add a light on the ped; at night a portrait without its own light is a silhouette.

    -- Shallow camera DOF keeps the survivor sharp. A global timecycle blur would soften both, so it is omitted.


    Cam.subject=ped
    Cam.active = true

    -- HiDof is a this-frame flag, so re-assert it every frame while the camera lives. The loop ends itself when the camera goes.
    CreateThread(function()
        while Cam.active and Cam.handle do
            SetUseHiDof()
            Wait(0)
        end
    end)
end

-- Turning on the spot to see the back of the outfit.
function Cam.Turn(delta)
    if not Cam.active then return end

    local ped = Cam.subject or PlayerPedId()
    if not ped or ped == 0 then return end
    -- seated peds can not turn; leave the car alone
    if GetVehiclePedIsIn(ped, false) ~= 0 then return end

    SetEntityHeading(ped, (GetEntityHeading(ped) + (delta or 0.0)) % 360.0)
end

exports('OpenWardrobeCamera', function()
    if Cam.active then return false end
    Cam.Start(PlayerPedId())
    Cam.wardrobe = Cam.active
    return Cam.wardrobe
end)
exports('CloseWardrobeCamera', function()
    if Cam.wardrobe then destroy() end
end)

exports('PedCamActive', function() return Cam.active end)

AddEventHandler('bs:hook:player:died', destroy)
AddEventHandler('bs:hook:player:unloaded', destroy)
AddEventHandler('onResourceStop', function(resource)
    if resource == GetCurrentResourceName() then destroy() end
end)

BSInvPedCam = Cam
