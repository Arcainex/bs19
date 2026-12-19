-- Reviving the companion. The kneel itself belongs to bs_interactions: Containers.Settings.kneelAnim is the
-- framework's medic kneel (amb@medic@standing@kneel@base holds the pose, the tendtodead idle supplies the hand
-- motion on top of it) and RunSearch plays it, cancels it on movement and clears it at the end. This file only
-- owns the syringe in your hand and the wake-up effect, so there is one kneel in the codebase, not two.
BSLinkRevive={}
local SYRINGE=joaat('prop_syringe_01')
-- SKEL_R_Hand. A bone ID, which is what GetPedBoneIndex takes; GetEntityBoneIndexByName takes a name string.
local R_HAND=57005
-- Groggy walk he wears for a while after he wakes.
local GROGGY='move_m@injured'
local prop,lastStep

local function loadModel(model)
    if not IsModelInCdimage(model)then return false end
    RequestModel(model)
    local untilAt=GetGameTimer()+2500
    while not HasModelLoaded(model)and GetGameTimer()<untilAt do Wait(20)end
    return HasModelLoaded(model)
end
local function dropProp()
    if prop and DoesEntityExist(prop)then DeleteObject(prop)end
    prop=nil
end

-- Face him and put the syringe in your hand, all of it before the progress bar starts.
--
-- This used to play its own clip first and then hand over to RunSearch, which cannot work: RunSearch opens by
-- deselecting the held weapon (SetPedCurrentWeaponVisible with deselect) over the top of the clip that had just
-- started, and the clip was given the full revive duration while the bar only started once the syringe model had
-- finished streaming - up to 2.5 s later - so the pose ran out before the bar did. On top of that the clip it
-- picked was the standing tendtodead idle, which is the layer that goes on top of the kneel, never the kneel.
-- @return boolean whether the syringe made it into your hand
function BSLinkRevive.Prepare(target)
    local me=PlayerPedId()
    if target and DoesEntityExist(target)then
        TaskTurnPedToFaceEntity(me,target,700);Wait(700)
    end
    dropProp()
    if not loadModel(SYRINGE)then lastStep='model';return false end
    local at=GetEntityCoords(me)
    prop=CreateObject(SYRINGE,at.x,at.y,at.z+0.2,false,false,false)
    if not prop or not DoesEntityExist(prop)then prop=nil;lastStep='object';return false end
    SetEntityCollision(prop,false,false)
    AttachEntityToEntity(prop,me,GetPedBoneIndex(me,R_HAND),0.11,0.02,-0.02,-80.0,0.0,0.0,true,true,false,false,1,true)
    SetModelAsNoLongerNeeded(SYRINGE)
    lastStep='attached'
    return true
end
-- RunSearch already ended the pose; only the prop is ours to clean up.
function BSLinkRevive.Finish()
    dropProp()
end

-- Read-only asset check for /linkprobe: a wrong model name or a missing kneel dict can only be seen in game.
-- bs_interactions owns the authoritative pair in Containers.Settings.kneelAnim, but its config is a plain
-- (non-@) shared_script, so that global does not reach this resource. These are the same two dicts; if the
-- probe says one of them does not load, bs_interactions cannot kneel either and that is where to change it.
local KNEEL_BASE,KNEEL_WORK='amb@medic@standing@kneel@base','amb@medic@standing@tendtodead@idle_a'
function BSLinkRevive.Probe()
    local function dict(name)
        if not HasAnimDictLoaded(name)then RequestAnimDict(name)end
        return ('%s loaded=%s'):format(name,tostring(HasAnimDictLoaded(name)))
    end
    return {
        model=('prop_syringe_01 inCdimage=%s loaded=%s'):format(tostring(IsModelInCdimage(SYRINGE)),tostring(HasModelLoaded(SYRINGE))),
        bone=('SKEL_R_Hand(%d) index=%s'):format(R_HAND,tostring(GetPedBoneIndex(PlayerPedId(),R_HAND))),
        kneelBase=dict(KNEEL_BASE),
        kneelWork=dict(KNEEL_WORK),
        groggy=('%s loaded=%s'):format(GROGGY,tostring(HasAnimSetLoaded(GROGGY))),
        lastStep=tostring(lastStep),
        prop=prop and DoesEntityExist(prop)and 'attached'or 'none',
    }
end

-- Groggy for a while after he wakes: short flash for you, limp walk for him.
function BSLinkRevive.Wake(ped)
    AnimpostfxPlay('FocusIn',0,false)
    SetTimeout(1400,function()AnimpostfxStop('FocusIn');AnimpostfxPlay('FocusOut',0,false)end)
    SetTimeout(2600,function()AnimpostfxStop('FocusOut')end)
    if not ped or not DoesEntityExist(ped)then return end
    RequestAnimSet(GROGGY)
    local untilAt=GetGameTimer()+2000
    while not HasAnimSetLoaded(GROGGY)and GetGameTimer()<untilAt do Wait(20)end
    if HasAnimSetLoaded(GROGGY)and NetworkHasControlOfEntity(ped)then
        SetPedMovementClipset(ped,GROGGY,0.5)
        SetTimeout(20000,function()if DoesEntityExist(ped)then ResetPedMovementClipset(ped,0.5)end end)
    end
end
AddEventHandler('bs:hook:player:unloaded',function()dropProp()end)
AddEventHandler('onResourceStop',function(res)if res==GetCurrentResourceName()then dropProp()end end)
