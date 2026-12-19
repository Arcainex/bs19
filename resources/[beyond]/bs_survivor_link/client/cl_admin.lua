-- F10 > Survivor Link helpers on the owner's client: god mode on the body, follow reset, state dump and a debug overlay.
local companion,overlay,invincible

local function entity(net)
    if not net then return end
    local p=NetworkGetEntityFromNetworkId(net)
    if p~=0 and DoesEntityExist(p)then return p end
end
RegisterNetEvent('bs:link:state',function(data)companion=data or nil end)
RegisterNetEvent('bs:link:adminDump',function(text)
    print('[Survivor Link] server state: '..tostring(text))
    local ped=companion and entity(companion.net)
    if ped then
        local hash=GetSelectedPedWeapon(ped)
        print(('[Survivor Link] client: health %d/%d owner %s control %s combat %s ragdoll %s weapon %s ammo %d'):format(
            GetEntityHealth(ped),GetEntityMaxHealth(ped),tostring(NetworkGetEntityOwner(ped)),tostring(NetworkHasControlOfEntity(ped)),
            tostring(IsPedInCombat(ped,0)),tostring(IsPedRagdoll(ped)),tostring(hash),GetAmmoInPedWeapon(ped,hash)))
    else print('[Survivor Link] client: companion body not streamed here') end
end)
RegisterNetEvent('bs:link:adminReset',function(net)
    local ped=entity(net)
    if ped and NetworkHasControlOfEntity(ped)then
        ClearPedTasksImmediately(ped);FreezeEntityPosition(ped,false)
        if BSLinkStealth and BSLinkStealth.Reset then BSLinkStealth.Reset()end
    end
end)
RegisterNetEvent('bs:link:adminOverlay',function()overlay=not overlay end)

-- One line that answers "why is he doing that": which movement layer owns the ped this tick, the pace the
-- follow task was last issued at, how long ago, and how far he has drifted off a hold spot.
local function driver(ped)
    if not ped then return 'driver -' end
    local d=BSLinkMove and BSLinkMove.Debug and BSLinkMove.Debug(PlayerPedId())or {}
    local drift='-'
    if d.anchor then drift=('%.1f'):format(#(GetEntityCoords(ped)-d.anchor))end
    return ('driver %s  your pace %s  task speed %s  issued %s ms ago  off spot %s m%s'):format(
        tostring(BSLinkStealth and BSLinkStealth.Why and BSLinkStealth.Why(ped)or '?'),
        tostring(d.pace),tostring(d.speed),tostring(d.since),drift,d.returning and '  (walking back)'or '')
end

local function text(s,x,y)
    SetTextFont(0);SetTextScale(0.0,0.30);SetTextColour(255,255,255,230);SetTextOutline()
    SetTextEntry('STRING');AddTextComponentString(s);DrawText(x,y)
end
CreateThread(function()
    while true do
        local delay=1000
        local ped=companion and entity(companion.net)
        if ped and NetworkHasControlOfEntity(ped)then
            -- God mode follows the server flag; only undo what we set.
            local want=companion.god==true
            if want~=(invincible==ped)then SetEntityInvincible(ped,want);invincible=want and ped or nil end
        end
        if overlay and companion then
            delay=0
            local l=companion.life or {}
            local w=companion.weapon
            local lines={
                ('SURVIVOR LINK  %s  #%s'):format(companion.name or '?',tostring(companion.id)),
                ('life %s  hp %s  order %s  stance %s'):format(tostring(l.status),ped and GetEntityHealth(ped)or '-',tostring(companion.command),tostring(companion.stance)),
                ('ammo use %s  weapon %s  rounds %s  rev %s'):format(tostring(companion.ammoMode),w and w.weapon or 'none',w and tostring(w.ammo)or '-',w and tostring(w.rev)or '-'),
                ('god %s  ignored %s  grab %s  owner %s  control %s'):format(tostring(companion.god==true),tostring(companion.zIgnore==true),
                    tostring(l.grabLeft or '-'),ped and tostring(NetworkGetEntityOwner(ped))or '-',ped and tostring(NetworkHasControlOfEntity(ped))or '-'),
                ('distance %s m  combat %s'):format(ped and ('%.1f'):format(#(GetEntityCoords(ped)-GetEntityCoords(PlayerPedId())))or '-',ped and tostring(IsPedInCombat(ped,0))or '-'),
                -- Which layer is actually driving him. 'avoid' means bs_survivor_link's walker avoidance owns
                -- the ped and the follow task is not running at all; 'follow' means cl_move.lua owns it.
                driver(ped),
            }
            DrawRect(0.165,0.340,0.31,0.128,0,0,0,150)
            for i,s in ipairs(lines)do text(s,0.015,0.282+(i-1)*0.021)end
        end
        Wait(delay)
    end
end)

-- /linkprobe - read-only, local console only, nothing is tasked or spawned. It answers the two questions the
-- code cannot answer without the game running: does the revive kit (syringe model, kneel dicts, groggy clipset)
-- exist on this build, and which movement layer is driving the companion right now.
local TAG='^5[linkprobe]'
local function say(line)print(TAG..'^7 '..line)end
RegisterCommand('linkprobe',function()
    CreateThread(function()
        local ped=companion and entity(companion.net)
        say('--- revive kit ---')
        local probe=BSLinkRevive and BSLinkRevive.Probe and BSLinkRevive.Probe()or nil
        if not probe then say('BSLinkRevive.Probe missing - cl_revive.lua did not load')
        else for _,key in ipairs({'model','bone','kneelBase','kneelWork','groggy','lastStep','prop'})do
            say(('%-10s %s'):format(key,tostring(probe[key])))
        end end
        -- Despawn / call back: the parked record lives on the server (per account), so ask the read-only roster.
        say('--- despawn / call back ---')
        local okR,roster=pcall(BSB.Await,'link:roster',7000)
        if not okR or type(roster)~='table'or not roster.ok then say('roster unavailable: '..tostring(roster and roster.error))
        else
            local p=roster.parked
            say(('feature %s  cooldown %ss  combat %ss  walkerRange %sm  keepsSquad %s  callbackRadius %sm  fade %sms'):format(
                roster.parkEnabled~=false and 'ON'or 'OFF',tostring(SurvivorLink.despawnCooldown),tostring(SurvivorLink.despawnCombatSeconds),
                tostring(SurvivorLink.despawnWalkerRange),tostring(SurvivorLink.despawnKeepsSquad~=false),tostring(SurvivorLink.callbackRadius),
                tostring(SurvivorLink.despawnFadeMs)))
            say('wheel: Despawn = put away (state kept, stays in squad); Dismiss = end the link (back to Survivors, leaves squad)')
            if p then
                say(('DESPAWNED: char %s (%s)  order %s/%s  parked at unix %s  call back in %ss'):format(tostring(p.charId),tostring(p.name),
                    tostring(p.command),tostring(p.stance),tostring(p.at or '?'),tostring(p.wait or 0)))
            elseif roster.companion then say('out in the world (not despawned)')
            else say('nothing despawned, no companion out') end
            if not(BSLinkPark and BSLinkPark.SafeSpot)then say('call-back spot now: cl_park.lua did not load')
            else
                local spot,why=BSLinkPark.SafeSpot()
                if spot then
                    local me=GetEntityCoords(PlayerPedId())
                    say(('call-back spot now: %.1f %.1f %.1f  (%.1f m away, %s)'):format(spot.x,spot.y,spot.z,
                        #(vector2(spot.x,spot.y)-vector2(me.x,me.y)),spot.hidden and 'out of view'or 'in view'))
                else say('call-back spot now: none ('..tostring(why)..')')end
            end
        end
        say('--- movement ---')
        if not companion then say('no companion: call one from F5 > Survivor Link first')
        elseif not ped then say('companion body is not streamed on this client')
        else
            say(('order %s  stance %s  life %s'):format(tostring(companion.command),tostring(companion.stance),
                tostring(companion.life and companion.life.status)))
            say(driver(ped))
            say(('followAvoidRange %s  avoidRange %s  holdEngageRange %s  followDistance %s'):format(
                tostring(SurvivorLink.followAvoidRange),tostring(SurvivorLink.avoidRange),
                tostring(SurvivorLink.holdEngageRange),tostring(SurvivorLink.followDistance)))
        end
    end)
end,false)
