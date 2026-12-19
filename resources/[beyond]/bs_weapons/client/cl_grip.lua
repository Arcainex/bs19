-- Experimental: pull the left hand onto a fitted foregrip in third person.
-- GTA's third-person rifle clips keep the left hand on the handguard whether or not a grip component is fitted,
-- and our outer grip models are separate props, so nothing in the weapon data moves the hand. This adds a light
-- arm IK target on the weapon's grip bone every frame while the gun is simply held or aimed.
local G=Weapons.GripPose or {}
local gripComponents={}
-- Hash to weapon name, for the per-weapon grip nudge. Built here rather than through the export in
-- cl_main, so this file does not depend on load order.
local weaponNames={}
for _,name in ipairs(Weapons.Known or {})do weaponNames[GetHashKey(name)]=name end
CreateThread(function()
    Wait(1000)
    for _,part in pairs(Weapons.Attachments or {})do
        if part.slot=='grip'then
            for weapon,component in pairs(part.components or {})do
                local hash=GetHashKey(weapon)
                gripComponents[hash]=gripComponents[hash]or {}
                -- Keyed by component hash, with the component name as the value so the grip probe can name it.
                gripComponents[hash][GetHashKey(component)]=component
            end
        end
    end
end)
-- A grip counts when the native component is on the weapon OR when one of our own grip models is
-- attached to it: a custom grip fitted through the O wheel is a separate prop, and the ped must be posed
-- for that case too - that is the case the owner reported as 'not grabbing the grip'.
local function hasGrip(ped,hash)
    local list=gripComponents[hash]
    if list then
        for component in pairs(list)do if HasPedGotWeaponComponent(ped,hash,component)then return true end end
    end
    local prop=Weapons.GripPropFor and Weapons.GripPropFor(ped)
    return prop~=nil and DoesEntityExist(prop)
end
local function canPose(ped,isLocal)
    if IsPedReloading(ped)or IsPedRagdoll(ped)or IsPedInAnyVehicle(ped,true)or IsPedClimbing(ped)or IsPedFalling(ped)
        or IsPedSwimming(ped)or IsPedDeadOrDying(ped,true)or IsPedInCover(ped,false)then return false end
    if G.skipSprint~=false and IsPedSprinting(ped)then return false end
    -- First person already has its own grip clips.
    if isLocal and GetFollowPedCamViewMode()==4 and not (Weapons.PreviewActive and Weapons.PreviewActive())then return false end
    return true
end
local targets={}
-- The grip probe asks this file to stop writing an IK target for a moment, so that what it measures on
-- the hand is its own doing and not a race with this thread. Zero unless a probe asked, and bounded there.
local suspendUntil=0
local rescan=false
local function nudge()rescan=true end
AddEventHandler('bs:weapons:sync',nudge)
AddEventHandler('bs:weapons:instanceChanged',nudge)
AddEventHandler('bs:weapons:forgetAll',function()targets={};rescan=true end)
AddStateBagChangeHandler('bsWeaponCosmetic',nil,function()nudge()end)
CreateThread(function()
    while true do
        if not (Weapons.GripPose and Weapons.GripPose.enabled)then Wait(1500)
        else
            -- Every 400 ms: which streamed players hold a gun with a grip fitted.
            local list,me={},PlayerPedId()
            local origin=GetEntityCoords(me)
            for _,player in ipairs(GetActivePlayers())do
                local ped=GetPlayerPed(player)
                if ped~=0 and DoesEntityExist(ped)and #(GetEntityCoords(ped)-origin)<(G.distance or 40.0)then
                    local hash=GetSelectedPedWeapon(ped)
                    if hash and hasGrip(ped,hash)then list[#list+1]={ped=ped,local_=ped==me}end
                end
            end
            targets=list
            -- Fitting or removing an attachment must show straight away, so the wait is cut short by the
            -- events that follow a change on the weapon (cl_main's sync, the instance swap, cosmetics).
            local until_=GetGameTimer()+(G.rescanMs or 400)
            while GetGameTimer()<until_ and not rescan do Wait(50)end
            rescan=false
        end
    end
end)
-- Where the left hand goes, in world space.
-- Order matters, and getting it wrong is what put the hand on the barrel: the fitted grip's OWN position
-- first (a custom grip is a prop of ours, so its position is the grip, wherever it was calibrated), then
-- the weapon's grip mount bone, and only then a point worked out from the model's bounds. That last
-- fallback used to sit at 0.64 of the weapon's length, which on a rifle is out past the handguard on the
-- barrel; it is now the handguard fraction and it is a last resort, not the usual answer.
local function boneTarget(weapon,name)
    local bone=GetEntityBoneIndexByName(weapon,name)
    if bone<0 then return nil end
    local w=GetWorldPositionOfEntityBone(weapon,bone)
    if not w then return nil end
    return GetOffsetFromEntityGivenWorldCoords(weapon,w.x,w.y,w.z)
end
local function gripPoint(ped,weapon)
    local local_,source
    local prop=Weapons.GripPropFor and Weapons.GripPropFor(ped)
    if prop and DoesEntityExist(prop)then
        local w=GetEntityCoords(prop)
        local_=GetOffsetFromEntityGivenWorldCoords(weapon,w.x,w.y,w.z);source='prop'
    end
    if not local_ then
        for _,name in ipairs(G.bones or {'WAPGrip','WAPGrip_2','WAPAFGrip'})do
            local_=boneTarget(weapon,name)
            if local_ then source=name break end
        end
    end
    if not local_ then
        local low,high=GetModelDimensions(GetEntityModel(weapon))
        local longX=(high.x-low.x)>=(high.y-low.y)
        local fraction=G.handguard or .42
        local along=longX and low.x+(high.x-low.x)*fraction or low.y+(high.y-low.y)*fraction
        local z=low.z+(high.z-low.z)*(G.height or .25)
        local_=longX and vector3(along,(low.y+high.y)*.5,z)or vector3((low.x+high.x)*.5,along,z);source='bounds'
    end
    -- A per-weapon nudge on top, because no two models put the handguard in the same place.
    local o=G.offset or {}
    local name=weaponNames[GetSelectedPedWeapon(ped)]
    local per=name and (G.perWeapon or {})[name]or nil
    local x=(o.x or 0.0)+(per and per.x or 0.0)
    local y=(o.y or 0.0)+(per and per.y or 0.0)
    local z=(o.z or -0.035)+(per and per.z or 0.0)
    return GetOffsetFromEntityInWorldCoords(weapon,local_.x+x,local_.y+y,local_.z+z),source
end
local debugGrip=false
RegisterCommand('gripdebug',function()debugGrip=not debugGrip;print('[bs_weapons] grip pose debug '..(debugGrip and 'on'or 'off'))end,false)
CreateThread(function()
    local lastPrint=0
    while true do
        G=Weapons.GripPose or G
        if #targets==0 or not (G and G.enabled)or GetGameTimer()<suspendUntil then Wait(250)
        else
            Wait(0)
            for _,t in ipairs(targets)do
                local ped=t.ped
                if DoesEntityExist(ped)and canPose(ped,t.local_)then
                    local weapon=GetCurrentPedWeaponEntityIndex(ped,0)
                    if weapon and weapon~=0 and DoesEntityExist(weapon)then
                        local at,source=gripPoint(ped,weapon)
                        -- No entity: the offset is the world position. Called every frame; IK_PART_ARM_LEFT = 3.
                        -- ikFlags is eIkTargetFlags: 0 leaves the solver on the clip's own IK tags, which is
                        -- why /gripprobe measures the hand before anyone changes an offset again.
                        SetIkTarget(ped,G.ikPart or 3,0,-1,at.x+0.0,at.y+0.0,at.z+0.0,G.ikFlags or 0,G.blendIn or 0,G.blendOut or 150)
                        if debugGrip and t.local_ then
                            DrawMarker(28,at.x,at.y,at.z,0.0,0.0,0.0,0.0,0.0,0.0,.02,.02,.02,80,220,90,200,false,false,2,false,nil,nil,false)
                            if GetGameTimer()>lastPrint then lastPrint=GetGameTimer()+2000;print(('[bs_weapons] grip target from %s at %.2f %.2f %.2f'):format(source,at.x,at.y,at.z))end
                        end
                    end
                end
            end
        end
    end
end)
-- Read-only report of what this file would do for a ped right now, for /gripprobe in bs_fpdebug.
-- Nothing here changes the pose. It exists because three offset changes were made blind: the probe has to
-- be able to say which bone the weapon really has and whether the hand moves at all when the IK is written.
local function vec(v)return v and {x=v.x+0.0,y=v.y+0.0,z=v.z+0.0}or nil end
function Weapons.GripDiagnostics(ped)
    ped=ped or PlayerPedId()
    local cfg=Weapons.GripPose or {}
    local o=cfg.offset or {}
    local hash=GetSelectedPedWeapon(ped)
    local out={
        ped=ped,isLocal=ped==PlayerPedId(),weaponHash=hash,weaponName=weaponNames[hash],
        enabled=cfg.enabled==true,ikPart=cfg.ikPart or 3,ikFlags=cfg.ikFlags or 0,
        blendIn=cfg.blendIn or 0,blendOut=cfg.blendOut or 150,
        bones=cfg.bones or {'WAPGrip','WAPGrip_2','WAPAFGrip'},
        offset={x=o.x or 0.0,y=o.y or 0.0,z=o.z or -0.035},
        handguard=cfg.handguard or .42,height=cfg.height or .25,
        viewMode=GetFollowPedCamViewMode(),
        hasGrip=hasGrip(ped,hash)==true,canPose=canPose(ped,ped==PlayerPedId())==true,
        inTargets=false,components={},parts={},
    }
    for _,t in ipairs(targets)do if t.ped==ped then out.inTargets=true;break end end
    for component,name in pairs(gripComponents[hash]or {})do
        out.components[#out.components+1]={hash=component,name=name,fitted=HasPedGotWeaponComponent(ped,hash,component)==true}
    end
    local prop=Weapons.GripPropFor and Weapons.GripPropFor(ped)
    if prop and DoesEntityExist(prop)then out.gripProp=prop;out.gripPropModel=GetEntityModel(prop)end
    out.parts=Weapons.CosmeticPartsFor and Weapons.CosmeticPartsFor(ped)or {}
    local weapon=GetCurrentPedWeaponEntityIndex(ped,0)
    if weapon and weapon~=0 and DoesEntityExist(weapon)then
        out.weapon=weapon
        out.weaponModel=GetEntityModel(weapon)
        local low,high=GetModelDimensions(out.weaponModel)
        out.modelLow,out.modelHigh=vec(low),vec(high)
        local at,source=gripPoint(ped,weapon)
        if at then
            out.source=source
            out.target=vec(at)
            out.targetLocal=vec(GetOffsetFromEntityGivenWorldCoords(weapon,at.x,at.y,at.z))
        end
    end
    -- SKEL_L_Hand. The gap between the hand and the target is the only honest answer to 'is the IK applied'.
    local hand=GetPedBoneCoords(ped,18905,0.0,0.0,0.0)
    out.leftHand=vec(hand)
    if out.target then out.handToTarget=#(hand-vector3(out.target.x,out.target.y,out.target.z))end
    return out
end
exports('GripDiagnostics',function(ped)return Weapons.GripDiagnostics(ped)end)
-- Stops the pose thread writing an IK target for up to 20 seconds, so a probe's measurement is not a race.
-- Does nothing unless something asks for it.
exports('GripPoseSuspend',function(ms)
    ms=tonumber(ms)or 0
    if ms<0 then ms=0 elseif ms>20000 then ms=20000 end
    suspendUntil=GetGameTimer()+ms
    return true
end)
