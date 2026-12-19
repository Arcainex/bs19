local C=SurvivorLink
local companion,opened,acting=nil,false,false
local lastCommand,lastIssued,revision=nil,0,0
local aimedTarget
local openWheel, wheelBusy, startTrade
local function post(data)SendNUIMessage(data)end
local function notify(text)TriggerEvent('bs:ui:notify',{type='info',message=text,duration=4500})end
local function entity(net)
    if not net then return end
    local p=NetworkGetEntityFromNetworkId(net)
    if p~=0 and DoesEntityExist(p)then return p end
end
local function close()
    if not opened then return end
    opened=false;SetNuiFocus(false,false);post({action='close'})
    TriggerEvent('bs:ui:closed','survivorLink')
end
local function refresh()
    local result=BSB.Await('link:roster',7000)
    if opened then post({action='roster',data=result})end
    return result
end
local function open(wheel)
    if wheel then return openWheel()end
    if not exports.bs_core:IsLoaded()then return end
    if opened then close();return end
    local hit,aimed=GetEntityPlayerIsFreeAimingAt(PlayerId())
    aimedTarget=hit and aimed~=0 and IsEntityAPed(aimed)and not IsPedAPlayer(aimed)and NetworkGetNetworkIdFromEntity(aimed)or nil
    local result=BSB.Await('link:roster',7000)
    if not result or not result.ok then notify(result and result.error or L('link.unavailable'));return end
    TriggerEvent('bs:ui:opened','survivorLink')
    local okIcons,icons=pcall(function()return exports.bs_radial:Icons()end)
    opened=true;SetNuiFocus(true,true);post({action='open',data=result,icons=okIcons and icons or nil})
end
RegisterNetEvent('bs:link:open',function()CreateThread(function()open(false)end)end)
RegisterCommand('survivorlink',function()CreateThread(function()open(false)end)end,false)
-- Retire the old F7 command so a saved mapping cannot conflict with VIP.
RegisterCommand('+survivorlink',function()end,false)
RegisterCommand('-survivorlink',function()end,false)
-- Old saved L bindings can still fire. F5 dispatches the dedicated openWheel event.
RegisterCommand('+bs_link_wheel',function()end,false)
RegisterCommand('-bs_link_wheel',function()end,false)
AddEventHandler('bs:link:openWheel',function()CreateThread(function()open(true)end)end)
RegisterNUICallback('close',function(_,cb)close();cb({ok=true})end)
---@return table
local function action(route,...)
    if acting then return {ok=false,error='Please wait.'}end
    acting=true
    local ok,result=pcall(BSB.Await,route,15000,...)
    acting=false
    if not ok then result=nil end
    if not result then result={ok=false,error='Server did not respond.'}end
    if not result.ok then notify(result.error)end
    return result
end
RegisterNUICallback('summon',function(data,cb)CreateThread(function()local result=action('link:summon',data.id);cb(result);refresh()end)end)
RegisterNUICallback('dismiss',function(_,cb)CreateThread(function()local result=action('link:dismiss');cb(result);refresh()end)end)
local function switchControl(cb)
    StopScreenEffect('SwitchHUDIn')
    if not companion or not companion.life or companion.life.status~='alive' then
        local result={ok=false,error='Call a living survivor before switching.'}
        notify(result.error)
        if cb then cb(result)end
        return
    end
    close()
    local result=action('link:switch')
    StopScreenEffect('SwitchHUDIn')
    if result.ok then PlaySoundFrontend(-1,'SELECT','HUD_FRONTEND_DEFAULT_SOUNDSET',true)end
    if cb then cb(result)end
end
RegisterNUICallback('switch',function(_,cb)CreateThread(function()switchControl(cb)end)end)
-- His gear uses the normal inventory layout with his character as the subject.
local function openGear(cb)
    local result=action('link:inventory')
    if result.ok then close();TriggerEvent('bs:inventory:showContainer',result)end
    if cb then cb(result)end
end
local function setAmmo(mode,cb)
    local result=action('link:ammoMode',mode)
    if result.ok then notify(result.label)end
    if cb then cb(result)end
end
RegisterNUICallback('gear',function(_,cb)CreateThread(function()openGear(cb)end)end)
startTrade=function()
    close()
    action('link:tradeStart')
end
local function reviveCompanion(cb)
    local result=action('link:reviveStart')
    if not result.ok then if cb then cb(result)end;return end
    close()
    local ped=PlayerPedId()
    local body=companion and entity(companion.net)
    -- Turn to face him and get the syringe into your hand first, then let RunSearch own the kneel and the bar
    -- together. pose='kneel' is the framework's own medic kneel, so the pose cannot outlast or undercut the bar
    -- and WASD cancels it like every other kneeling action. entity=body stands you up if the body goes away.
    BSLinkRevive.Prepare(body)
    local ok,completed=pcall(function()
        return exports.bs_interactions:RunSearch(L('link.reviving'),result.duration,{pose='kneel',entity=body})
    end)
    BSLinkRevive.Finish()
    if not ok or not completed or IsEntityDead(ped)then
        result={ok=false,error=L('link.revive_interrupted')}
        notify(result.error)
        if cb then cb(result)end
        return
    end
    result=action('link:reviveFinish');if cb then cb(result)end
end
-- Same wheel and look as F5 (survivorStyle). Picking a stance carries it into the next order, as the old Orders tab did.
local ORDERS={{'follow','order_follow'},{'wait','order_wait'},{'guard','order_guard'},{'hide','order_hide'},{'sit','order_sit'},
    {'regroup','order_regroup'},{'enter','car_door'},{'exit','door'},{'target','order_target'},{'cancel','close'}}
local STANCES={{'defensive','order_guard'},{'aggressive','weapon'},{'hidden','order_hide'}}
local nextStance
local function orderItems(c,listening)
    local out={}
    for _,o in ipairs(ORDERS)do
        out[#out+1]={id=o[1],label=L('link.o_'..o[1]),icon=o[2],note=L('link.o_'..o[1]..'_n'),active=c and c.command==o[1]or nil,
            disabled=not listening or(o[1]=='target'and not aimedTarget)}
    end
    return out
end
-- Despawn while he is out, Call back while he is despawned (same slot). Dismiss keeps its own slot and meaning:
-- it ends the link (he goes back to Survivors, leaves the squad, summon cooldown); despawn only puts him away.
local function parkItem(c,status,result)
    local on=result.parkEnabled~=false
    local p=result.parked
    if not c and p then
        local wait=tonumber(p.wait)or 0
        local inCar=IsPedInAnyVehicle(PlayerPedId(),false)
        return {id='callback',label=L('link.w_callback'),icon='order_regroup',disabled=not on or wait>0 or inCar,
            note=inCar and L('link.w_park_car')or wait>0 and L('link.w_park_wait',{s=wait})or p.name}
    end
    -- Greyed while he sits in a car (the server refuses it too); body may not be streamed, then the server decides.
    local body=c and entity(c.net)
    local inCar=body and IsPedInAnyVehicle(body,false)or false
    return {id='despawn',label=L('link.w_despawn'),icon='walk',disabled=not on or not c or status~='alive'or inCar,
        note=inCar and L('link.w_park_car')or c and L('link.w_despawn_n')or nil}
end
local function despawnCompanion()
    local result=action('link:despawn')
    if result.ok then notify(result.label)end
end
local function callBack()
    local spot=BSLinkPark.SafeSpot()
    if not spot then notify(L('link.e_no_spot'));return end
    local result=action('link:callBack',spot)
    if result.ok then notify(result.label)end
end
openWheel=function(section)
    if wheelBusy or acting or not exports.bs_core:IsLoaded()then return end
    wheelBusy=true
    close()
    local hit,ped=GetEntityPlayerIsFreeAimingAt(PlayerId())
    aimedTarget=hit and ped~=0 and IsEntityAPed(ped)and not IsPedAPlayer(ped)and NetworkGetNetworkIdFromEntity(ped)or nil
    local result=refresh()
    if not result or not result.ok then wheelBusy=false;nextStance=nil;notify(L('link.unavailable'));return end
    local c=result.companion
    companion=c or nil
    local status=c and c.life and c.life.status
    local alive=status=='alive'
    -- Orders also go to a downed companion; he carries them out once he is up.
    local listening=c and status~='dead'
    local items,title
    if section=='orders'then
        items=orderItems(c,listening)
        title=L('link.w_orders'):upper()..(nextStance and(' / '..L('link.stance_'..nextStance):upper())or '')
    else
        nextStance=nil
        local stances,ammo={},{}
        for _,s in ipairs(STANCES)do
            stances[#stances+1]={id='stance:'..s[1],label=L('link.stance_'..s[1]),icon=s[2],note=L('link.stance_'..s[1]..'_n'),active=c and c.stance==s[1]or nil}
        end
        for _,a in ipairs({{'conserve','ammo'},{'normal','magazine'},{'free','weapon'}})do
            ammo[#ammo+1]={id='ammo:'..a[1],label=L('link.ammo_'..a[1]),icon=a[2],note=L('link.ammo_'..a[1]..'_hint'),active=c and(c.ammoMode or 'normal')==a[1]or nil}
        end
        title=L('link.wheel_title')
        items={
            {id='switch',label=L('link.w_switch'),icon='seat_swap',disabled=not alive,note=alive and c.name or L('link.w_switch_none')},
            {id='orders',label=L('link.w_orders'),icon='order_follow',disabled=not listening,note=listening and not alive and L('link.order_wait')or nil,submenu=orderItems(c,listening)},
            {id='stance',label=L('link.w_stance'),icon='order_guard',disabled=not listening,note=c and c.stance and L('link.stance_'..c.stance)or L('link.w_stance_n'),submenu=stances},
            {id='ammo',label=L('link.ammo_title'),icon='ammo',disabled=not c,note=c and L('link.ammo_'..(c.ammoMode or 'normal'))or nil,submenu=ammo},
            {id='gear',label=L('link.inv_open'),icon='inventory',disabled=not c or status=='dead'},
            {id='trade',label=L('link.w_trade'),icon='key_give',disabled=not alive or C.allowTrade==false},
            {id='revive',label=L('link.w_revive'),icon='heart',disabled=status~='downed'or(c and c.life.flat)==true},
            {id='recruit',label=L('link.w_recruit'),icon='key',disabled=not alive,submenu={
                {id='recruit:faction',label=L('link.w_recruit_faction'),icon='faction'},
                {id='recruit:squad',label=L('link.w_recruit_squad'),icon='companion'},
            }},
            parkItem(c,status,result),
            {id='dismiss',label=L('link.w_dismiss'),icon='close',danger=true,disabled=not c or status=='downed'or status=='grabbed',note=c and L('link.w_dismiss_n')or nil},
            {id='manage',label=L('link.w_survivors'),icon='survivor',note=L('link.w_survivors_n')},
        }
    end
    local ok,choice=pcall(function()return BSB.Radial({title=title,survivorStyle=true,blur=false,hold=false,items=items})end)
    wheelBusy=false
    local stance=nextStance;nextStance=nil
    if not ok or not choice then return end
    if choice=='switch'then switchControl()
    elseif choice=='revive'then reviveCompanion()
    elseif choice=='gear'then openGear()
    elseif choice=='trade'then startTrade()
    elseif choice=='manage'then open(false)
    elseif choice=='dismiss'then action('link:dismiss')
    elseif choice=='despawn'then despawnCompanion()
    elseif choice=='callback'then callBack()
    elseif type(choice)=='string'and choice:sub(1,5)=='ammo:'then setAmmo(choice:sub(6))
    elseif type(choice)=='string'and choice:sub(1,7)=='stance:'then nextStance=choice:sub(8);openWheel('orders')
    elseif choice=='recruit:faction'then local r=action('link:factionJoin');if r.ok then notify(r.message or L('link.recruited'))end
    elseif choice=='recruit:squad'then local r=action('link:squadJoin');if r.ok then notify(L('link.squad_joined',{squad=r.label or ''}))end
    else
        local result=action('link:command',choice,choice=='target'and aimedTarget or nil,choice=='hide'and 'hidden'or(stance or(c and c.stance)or 'defensive'))
        if result.queued then notify(result.label)end
    end
end
RegisterNUICallback('revive',function(_,cb)CreateThread(function()reviveCompanion(cb)end)end)
-- The companion's Orders interaction opens the orders wheel straight away.
AddEventHandler('bs:link:openTab',function(tab)
    if tab=='trade'then CreateThread(startTrade);return end
    if tab=='commands'then CreateThread(function()openWheel('orders')end)end
end)
RegisterNUICallback('wheel',function(_,cb)cb({ok=true});CreateThread(function()close();openWheel()end)end)
AddEventHandler('bs:link:action',function(name)
    CreateThread(function()if name=='switch'then switchControl()elseif name=='revive'then reviveCompanion()elseif name=='gear'then openGear()
        elseif name=='squad'then local r=action('link:squadJoin');if r.ok then notify(L('link.squad_joined',{squad=r.label or ''}))end end end)
end)
RegisterNetEvent('bs:link:state',function(data)
    companion=data or nil;post({action='state',data=data,showHud=C.showHud})
    if not companion then lastCommand=nil end
end)
RegisterNetEvent('bs:link:dress',function(net,appearance,outfit,life,weapon)
    CreateThread(function()
        local untilAt=GetGameTimer()+7000;local ped=entity(net)
        while not ped and GetGameTimer()<untilAt do Wait(50);ped=entity(net)end
        if not ped then return end
        NetworkRequestControlOfEntity(ped)
        local controlDeadline=GetGameTimer()+2000
        while not NetworkHasControlOfEntity(ped)and GetGameTimer()<controlDeadline do NetworkRequestControlOfEntity(ped);Wait(25)end
        if not NetworkHasControlOfEntity(ped)then return end
        SetPedDefaultComponentVariation(ped)
        exports.bs_core:ApplyAppearanceTo(ped,appearance)
        if outfit then exports.bs_core:ApplyOutfit(ped,outfit)end
        SetEntityMaxHealth(ped,math.max(200,life.health or 200))
        SetEntityHealth(ped,life.status=='alive' and math.max(101,life.health or 200)or 105)
        SetPedArmour(ped,life.armour or 0)
        SetPedDropsWeaponsWhenDead(ped,false);SetPedCanRagdoll(ped,true)
        SetPedCombatAbility(ped,1);SetPedAccuracy(ped,C.accuracy)
        SetPedCombatAttributes(ped,5,true);SetPedCombatAttributes(ped,46,true);SetPedCombatAttributes(ped,58,true);SetPedFleeAttributes(ped,0,false)
        SetPedRelationshipGroupHash(ped,GetPedRelationshipGroupHash(PlayerPedId()))
        SetBlockingOfNonTemporaryEvents(ped,true)
        RemoveAllPedWeapons(ped,true)
        if weapon then GiveWeaponToPed(ped,joaat(weapon.weapon),weapon.ammo or 0,false,true)end
        lastCommand=nil
        if life.status~='alive'then TriggerEvent('bs:link:fallen',net,life)end
    end)
end)
RegisterNetEvent('bs:link:command',function(net,command,target,stance,rev)
    revision=rev or revision+1
    lastCommand={net=net,command=command,target=target,stance=stance,revision=revision};lastIssued=0
end)
-- Getting up is handled in cl_downed; here we only drop the stale order.
RegisterNetEvent('bs:link:revived',function(net,hp,how)
    lastIssued=0
    if how=='medical'then CreateThread(function()Wait(400);BSLinkRevive.Wake(entity(net))end)end
end)
local function issue(ped,order)
    local me=PlayerPedId();local command=order.command
    SetPedStealthMovement(ped,order.stance=='hidden',0)
    SetPedCombatMovement(ped,order.stance=='aggressive' and 2 or 1)
    if command=='target'then local target=entity(order.target);if target and not IsEntityDead(target)then TaskCombatPed(ped,target,0,16)else lastCommand=nil end
    elseif BSLinkMove.Following[command]then
        FreezeEntityPosition(ped,false);ClearPedTasks(ped);BSLinkMove.StartFollow(ped,me)
    elseif command=='enter'then
        local vehicle=GetVehiclePedIsIn(me,false)
        if vehicle~=0 then for seat=0,GetVehicleMaxNumberOfPassengers(vehicle)-1 do if IsVehicleSeatFree(vehicle,seat)then TaskEnterVehicle(ped,vehicle,10000,seat,2.0,1,0);break end end end
    elseif command=='exit'then local vehicle=GetVehiclePedIsIn(ped,false);if vehicle~=0 then TaskLeaveVehicle(ped,vehicle,0)end
    elseif command=='hide'then SetPedStealthMovement(ped,true,0);BSLinkMove.StartHold(ped,command,order.revision or 0)
    else BSLinkMove.StartHold(ped,command,order.revision or 0)end
end
-- Who last hurt the companion, the enemy we sent it after, and the body this logic drives.
local hurtBy,hurtAt,fighting,fightAt,trackedNet,pinnedNet=nil,0,nil,0,nil,nil
local function alive(p)return p and p~=0 and DoesEntityExist(p)and not IsEntityDead(p)end
local function threatFor(ped,order,me,cornered)
    if order.command=='target'then return nil end
    if alive(cornered)then return cornered end
    local at=GetEntityCoords(ped)
    -- A hold order means hold. He still answers anything that comes to him, but only inside holdEngageRange
    -- of the spot he was told to hold, measured from the spot and not from wherever the last fight left him.
    -- Without this the picker treated 'wait' exactly like 'follow': any walker fighting you within 12 m of him
    -- pulled him off his spot, and HasEntityBeenDamagedByEntity never expires, so the set only ever grew.
    local hold=BSLinkMove.Stay[order.command]and order.stance~='aggressive'and BSLinkMove.Anchor()or nil
    local holdRange=(SurvivorLink and SurvivorLink.holdEngageRange)or 8.0
    local function reachable(enemy)
        if not hold then return true end
        return #(GetEntityCoords(enemy)-hold)<=holdRange
    end
    -- Walkers that bite are evaded in defensive/hidden stance; anyone else who hurts it gets answered.
    if alive(hurtBy)and GetGameTimer()-hurtAt<6000 and #(GetEntityCoords(hurtBy)-at)<40.0 and reachable(hurtBy)then
        if order.stance=='aggressive'or not Entity(hurtBy).state.bsZombie then return hurtBy end
    end
    if order.stance=='hidden'then return nil end
    local range=(order.stance=='aggressive'and 30.0 or 12.0)*(BSLinkGear and BSLinkGear.Reach()or 1.0)
    local best,bestD
    for _,enemy in ipairs(GetGamePool('CPed'))do
        if enemy~=ped and enemy~=me and alive(enemy)and not IsPedAPlayer(enemy)then
            local d=#(GetEntityCoords(enemy)-at)
            if d<range and(not bestD or d<bestD)and reachable(enemy)then
                local st=Entity(enemy).state
                if not st.bsSurvivorLink then
                    local threat=st.bsZombie and not st.bsZombieDead and order.stance=='aggressive'
                    if not threat then
                        threat=HasEntityBeenDamagedByEntity(ped,enemy,true)or HasEntityBeenDamagedByEntity(me,enemy,true)
                            or IsPedInCombat(enemy,me)or IsPedInCombat(enemy,ped)
                    end
                    if threat then best,bestD=enemy,d end
                end
            end
        end
    end
    return best
end
CreateThread(function()
    while true do
        local delay=750
        if companion and C.enabled and companion.net~=trackedNet then
            -- New body (summon or switch): start its orders fresh, nothing carried from the old one.
            trackedNet=companion.net;lastIssued=0;fighting=nil;hurtBy=nil;pinnedNet=nil;BSLinkMove.Reset()
            if lastCommand and lastCommand.net~=companion.net then lastCommand=nil end
            BSLinkStealth.Reset();ClearEntityLastDamageEntity(PlayerPedId())
        end
        if companion and C.enabled then
            local ped=entity(companion.net)
            local me=PlayerPedId()
            if ped and ped~=me and companion.life.status=='alive'then
                if not NetworkHasControlOfEntity(ped)then NetworkRequestControlOfEntity(ped);delay=250
                else
                    -- Keep the body on this client so another player streaming it does not take it over.
                    if pinnedNet~=companion.net then SetNetworkIdCanMigrate(companion.net,false);pinnedNet=companion.net end
                    local order=lastCommand or {command=companion.command or 'follow',stance=companion.stance}
                    local avoiding,released,cornered=BSLinkStealth.Update(ped,order,me)
                    if released then lastIssued=0 end
                    local now=GetGameTimer()
                    if avoiding then fighting=nil;delay=250
                    else
                        local enemy=threatFor(ped,order,me,cornered)
                        if enemy then
                            if fighting~=enemy or(not IsPedInCombat(ped,enemy)and now-fightAt>1500)then
                                -- Under a hold order he fights from the spot, so the combat task is not allowed
                                -- to walk him to the enemy. issue() set this per stance; combat never did.
                                SetPedCombatMovement(ped,BSLinkMove.Stay[order.command]and 0
                                    or(order.stance=='aggressive'and 2 or 1))
                                FreezeEntityPosition(ped,false);TaskCombatPed(ped,enemy,0,16)
                                fighting,fightAt=enemy,now
                            end
                            delay=250
                        else
                            -- Fight over: back to the standing order.
                            if fighting then fighting=nil;lastIssued=0 end
                            if lastIssued==0 then issue(ped,order);lastIssued=now
                            elseif BSLinkMove.Following[order.command]and not IsPedInAnyVehicle(ped,false)then BSLinkMove.FollowTick(ped,me);delay=250
                            elseif BSLinkMove.Stay[order.command]then BSLinkMove.Hold(ped,order.command,order.revision or 0);delay=400 end
                        end
                    end
                end
            end
        end
        Wait(delay)
    end
end)
AddEventHandler('bs:hook:player:spawned',function()
    StopScreenEffect('SwitchHUDIn');close();lastCommand=nil
    local data=exports.bs_core:GetData();local life=data.metadata and data.metadata.survivorLink
    if life and life.status=='alive'then
        SetEntityHealth(PlayerPedId(),math.max(101,math.min(GetEntityMaxHealth(PlayerPedId()),life.health or 200)))
        SetPedArmour(PlayerPedId(),life.armour or 0)
    end
end)
AddEventHandler('bs:hook:player:unloaded',function()close()end)
AddEventHandler('bs:ui:opened',function(who)if who~='survivorLink'then close()end end)
AddEventHandler('onResourceStop',function(res)if res==GetCurrentResourceName()then close();post({action='state',data=false})end end)

AddEventHandler('gameEventTriggered',function(name,args)
    if name~='CEventNetworkEntityDamage'or not companion or companion.life.status~='alive'then return end
    local ped=entity(companion.net);local victim=args[1]
    if ped and victim==ped and args[2]and args[2]~=0 and args[2]~=PlayerPedId()and DoesEntityExist(args[2])then hurtBy,hurtAt=args[2],GetGameTimer()end
    if ped and args[2]==ped and victim and DoesEntityExist(victim)then
        local zid=Entity(victim).state.bsZombie
        if zid then local hit,bone=GetPedLastDamageBone(victim);TriggerServerEvent('bs:link:hit',zid,hit and bone==31086)end
    end
end)
local decayAt=0
CreateThread(function()
    while true do
        Wait(1000)
        if companion and companion.life.status=='alive'then
            local ped=entity(companion.net)
            if ped then
                -- HasEntityBeenDamagedByEntity is sticky until something clears it, so without this the threat
                -- picker treats every walker that ever touched you or him as a live threat for the rest of the
                -- session. hurtBy/hurtAt already carries the real 6 s recency, so the flags can be dropped.
                -- Only these two peds: bs_zombies reads the same flag on walker peds and clears it itself.
                if GetGameTimer()-decayAt>5000 then
                    decayAt=GetGameTimer()
                    ClearEntityLastDamageEntity(PlayerPedId())
                    if NetworkHasControlOfEntity(ped)then ClearEntityLastDamageEntity(ped)end
                end
                TriggerServerEvent('bs:link:vitals',companion.net,GetEntityHealth(ped))
                local at=GetEntityCoords(ped);local count=0
                for _,z in ipairs(GetGamePool('CPed'))do
                    if z~=ped and DoesEntityExist(z)and #(GetEntityCoords(z)-at)<2.0 then
                        local st=Entity(z).state
                        if st.bsZombie and st.zTarget==-companion.net then TriggerServerEvent('bs:link:claw',NetworkGetNetworkIdFromEntity(z));hurtBy,hurtAt=z,GetGameTimer();count=count+1;if count>=8 then break end end
                    end
                end
            end
        end
    end
end)

local function offerRescue(bag,key,value)
    if value~=true or bag~=('player:'..GetPlayerServerId(PlayerId()))or not companion or companion.life.status~='alive'then return end
    notify(L('link.rescue_hint'))
end
AddStateBagChangeHandler('bsDowned',nil,offerRescue)
AddStateBagChangeHandler('bsDead',nil,offerRescue)

local hudPanel
AddEventHandler('bs:ui:opened',function(name)
    hudPanel=name
    post({action='hudVisibility',visible=false})
end)
AddEventHandler('bs:ui:closed',function(name)
    if name==nil or name==hudPanel then hudPanel=nil;post({action='hudVisibility',visible=true})end
end)
AddEventHandler('bs:link:membershipChanged',function()if opened then CreateThread(refresh)end end)
