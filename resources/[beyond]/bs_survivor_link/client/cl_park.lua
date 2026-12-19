-- Despawn / call back: find a dry, open spot near you for the companion, stand him on the ground once he exists,
-- and fade his body out before a despawn. The server decides both actions (server-authoritative); this only
-- supplies the spot and handles the look of the body.
local C=SurvivorLink
BSLinkPark={}

local function shapeResult(handle)
    local deadline=GetGameTimer()+400
    while GetGameTimer()<deadline do
        local state,hit=GetShapeTestResult(handle)
        if state==2 then return hit==true or hit==1 end
        if state~=1 then return true end -- failed test: treat as blocked
        Wait(0)
    end
    return true -- no answer counts as blocked
end

-- Ground under (x, y) near the given height: map, buildings and objects count, water does not.
local function groundAt(x,y,z)
    local ok,gz=GetGroundZFor_3dCoord(x,y,z+1.5,false)
    if ok and math.abs(gz-z)<=2.5 then return gz end
    return nil
end

local function wet(x,y,gz)
    local hasWater,wz=GetWaterHeight(x,y,gz+2.0)
    if hasWater and wz>gz-0.2 then return true end
    return false
end

-- Feet of the local player: the ped origin is about a metre above the ground.
local function feet(ped)
    local c=GetEntityCoords(ped)
    return vector3(c.x,c.y,groundAt(c.x,c.y,c.z-1.0)or(c.z-1.0))
end

-- Would the camera see a body standing here? Feet, chest and head are checked: on screen with nothing between
-- the camera and that point counts as seen.
local function seen(x,y,gz,ped)
    local cam=GetFinalRenderedCamCoord()
    for _,dz in ipairs({0.3,1.0,1.7})do
        local onScreen=GetScreenCoordFromWorldCoord(x,y,gz+dz)
        if onScreen then
            local probe=StartShapeTestLosProbe(cam.x,cam.y,cam.z,x,y,gz+dz,1+16,ped,7)
            if not shapeResult(probe)then return true end
        end
    end
    return false
end

local ANGLES={180,135,225,90,270,45,315,0}
local function search(ped,me,heading,rings,hiddenOnly)
    for _,r in ipairs(rings)do
        for _,a in ipairs(ANGLES)do
            local rad=math.rad(heading+a)
            local x,y=me.x-math.sin(rad)*r,me.y+math.cos(rad)*r
            local gz=groundAt(x,y,me.z)
            if gz and not wet(x,y,gz)and not(hiddenOnly and seen(x,y,gz,ped))then
                -- Nothing between you and the spot (no spawning behind a wall or through a fence)...
                local los=StartShapeTestLosProbe(me.x,me.y,me.z+1.0,x,y,gz+1.0,1+16,ped,7)
                if not shapeResult(los)then
                    -- ...and room to stand there (no pillar, car or prop inside his capsule).
                    local cap=StartShapeTestCapsule(x,y,gz+0.6,x,y,gz+1.7,0.35,1+2+16,ped,7)
                    if not shapeResult(cap)then
                        local h=GetHeadingFromVector_2d(me.x-x,me.y-y)
                        return {x=x,y=y,z=gz,h=h,hidden=hiddenOnly}
                    end
                end
            end
        end
    end
    return nil
end

-- Returns {x, y, z (ground), h, hidden} or nil. First pass: the farthest spots out of your view (behind the
-- camera or behind cover), so he appears unseen and walks in on his follow order. Second pass: the nearest open
-- spot, seen or not (2 m, 3 m, then callbackRadius). Last resort: the game's own safe ped point.
function BSLinkPark.SafeSpot()
    local ped=PlayerPedId()
    if IsPedSwimming(ped)or IsEntityInWater(ped)then return nil,'water'end
    local me=feet(ped)
    local heading=GetEntityHeading(ped)
    local maxR=math.max(1.5,tonumber(C.callbackRadius)or 6.0)
    local spot=search(ped,me,heading,{maxR,math.max(1.5,maxR-1.5),math.max(1.5,maxR-3.0)},true)
        or search(ped,me,heading,{math.min(2.0,maxR),math.min(3.0,maxR),maxR},false)
    if spot then return spot end
    local ok,v=GetSafeCoordForPed(me.x,me.y,me.z+1.0,true,16)
    if ok and v and #(vector2(v.x,v.y)-vector2(me.x,me.y))<=maxR and math.abs(v.z-me.z)<=2.5 and not wet(v.x,v.y,v.z)then
        return {x=v.x,y=v.y,z=v.z,h=heading,hidden=false}
    end
    return nil,'blocked'
end

local function ownBody(net)
    local e=NetworkGetEntityFromNetworkId(net)
    if e==0 or not DoesEntityExist(e)then return nil end
    local st=Entity(e).state.bsSurvivorLink
    if st and st.owner==GetPlayerServerId(PlayerId())then return e end
    return nil
end

-- Server: he exists now; put his feet on the ground at the chosen spot (bs_core SettlePedOnGround).
RegisterNetEvent('bs:link:settle',function(net,_,x,y,z)
    if type(net)~='number'or type(x)~='number'or type(y)~='number'or type(z)~='number'then return end
    CreateThread(function()
        local deadline=GetGameTimer()+8000
        local ped
        repeat
            ped=ownBody(net)
            if not ped then Wait(100)end
        until ped or GetGameTimer()>deadline
        if not ped then return end
        while DoesEntityExist(ped)and not NetworkHasControlOfEntity(ped)and GetGameTimer()<deadline do NetworkRequestControlOfEntity(ped);Wait(25)end
        if not DoesEntityExist(ped)or not NetworkHasControlOfEntity(ped)then return end
        local ok=pcall(function()return exports.bs_core:SettlePedOnGround(ped,x,y,z,{freeze=false,rise=2.0,drop=4.0,timeout=4000})end)
        if not ok and DoesEntityExist(ped)then FreezeEntityPosition(ped,false)end
    end)
end)

-- Server: fade his body out over `ms` before a despawn (show=false), or bring him back to full when the server
-- refused the despawn after the fade had started (show=true). Look only: the server removes the body itself, so
-- a client that never gets this event still ends with the same state.
local fadeToken=0
RegisterNetEvent('bs:link:fade',function(net,_,show,ms)
    if type(net)~='number'then return end
    fadeToken=fadeToken+1
    local token=fadeToken
    local ped=ownBody(net)
    if not ped then return end
    if show==true then ResetEntityAlpha(ped);return end
    ms=math.max(100,math.min(5000,tonumber(ms)or 1200))
    CreateThread(function()
        local started=GetGameTimer()
        while token==fadeToken and DoesEntityExist(ped)do
            local t=(GetGameTimer()-started)/ms
            if t>=1.0 then SetEntityAlpha(ped,0,false);break end
            SetEntityAlpha(ped,math.floor(255*(1.0-t)),false)
            Wait(0)
        end
    end)
end)
