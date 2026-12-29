local target, received, mode, lastRoute = 29, {}, 2, 0
local effects, muted = {}, false
exports('SetMuted',function(value) muted=value==true;TriggerServerEvent('bs:voice:mute',muted);if muted then MumbleClearVoiceTarget(29) end end)
local function clear()
    MumbleClearVoiceTarget(target)
    MumbleSetVoiceTarget(target)
    for id in pairs(received) do
        MumbleSetVolumeOverrideByServerId(tonumber(id), -1.0)
        MumbleSetSubmixForServerId(tonumber(id), -1)
    end
    received = {}
end
local function initialise()
    clear()
    -- Each player has a private source channel. Only explicit targets carry audio.
    MumbleSetVoiceChannel(10000 + GetPlayerServerId(PlayerId()))
    MumbleSetTalkerProximity(Voice.ranges[mode] + 0.0)
end
-- Walkie radio effects by effect id sent from bs_radio (1..3 radio tiers, 4..5 degraded signal).
-- Tune these by ear; o_freq_lo/o_freq_hi follow freq_low/freq_hi.
local walkieMixes = {
    {id=1,freq_low=500.0,freq_hi=2800.0,rm_mod_freq=300.0,rm_mix=0.25,fudge=4.0}, -- Field radio
    {id=2,freq_low=300.0,freq_hi=4000.0,rm_mod_freq=300.0,rm_mix=0.12,fudge=2.0}, -- Expedition radio
    {id=3,freq_low=150.0,freq_hi=6500.0,rm_mod_freq=300.0,rm_mix=0.0,fudge=0.0},  -- Military radio
    {id=4,freq_low=600.0,freq_hi=2200.0,rm_mod_freq=300.0,rm_mix=0.40,fudge=6.0}, -- Noisy
    {id=5,freq_low=800.0,freq_hi=1800.0,rm_mod_freq=300.0,rm_mix=0.60,fudge=9.0}  -- Very noisy
}
CreateThread(function()
    for _,preset in ipairs(walkieMixes) do
        local mix = CreateAudioSubmix('bs_walkie_'..preset.id)
        if mix ~= -1 then
            SetAudioSubmixEffectRadioFx(mix,0)
            SetAudioSubmixEffectParamInt(mix,0,`default`,1)
            SetAudioSubmixEffectParamFloat(mix,0,`freq_low`,preset.freq_low)
            SetAudioSubmixEffectParamFloat(mix,0,`freq_hi`,preset.freq_hi)
            SetAudioSubmixEffectParamFloat(mix,0,`rm_mod_freq`,preset.rm_mod_freq)
            SetAudioSubmixEffectParamFloat(mix,0,`rm_mix`,preset.rm_mix)
            SetAudioSubmixEffectParamFloat(mix,0,`fudge`,preset.fudge)
            SetAudioSubmixEffectParamFloat(mix,0,`o_freq_lo`,preset.freq_low)
            SetAudioSubmixEffectParamFloat(mix,0,`o_freq_hi`,preset.freq_hi)
            AddAudioSubmixOutput(mix,0)
            effects[preset.id]=mix
        end
    end
    muted=LocalPlayer.state.bs_tutorial=='tour' or LocalPlayer.state.bs_tutorial=='pick'
    initialise()
    TriggerServerEvent('bs:voice:mute',muted)
    TriggerServerEvent('bs:voice:mode',mode)
    while true do
        if GetGameTimer()-lastRoute > 1500 then clear() end
        TriggerEvent('bs:voice:hud',{mode=Voice.names[mode],range=Voice.ranges[mode],talking=NetworkIsPlayerTalking(PlayerId()),connected=GetGameTimer()-lastRoute<=1500})
        Wait(250)
    end
end)
AddEventHandler('mumbleConnected', initialise)
RegisterNetEvent('bs:voice:ranges', function(ranges) Voice.ranges=ranges;MumbleSetTalkerProximity(Voice.ranges[mode]+0.0) end)
RegisterNetEvent('bs:voice:route', function(peers, incoming, selected, ranges)
    if ranges then Voice.ranges=ranges end
    lastRoute=GetGameTimer();mode=selected
    MumbleClearVoiceTarget(target)
    MumbleSetVoiceTarget(target)
    MumbleSetTalkerProximity(Voice.ranges[mode]+0.0)
    for _,id in ipairs(muted and {} or peers) do MumbleAddVoiceTargetPlayerByServerId(target,id) end
    for id in pairs(received) do
        if not incoming[id] then MumbleSetVolumeOverrideByServerId(tonumber(id),-1.0);MumbleSetSubmixForServerId(tonumber(id),-1) end
    end
    for id,tier in pairs(incoming) do
        MumbleSetVolumeOverrideByServerId(tonumber(id),1.0)
        MumbleSetSubmixForServerId(tonumber(id),effects[tonumber(tier)] or -1)
    end
    received=incoming
end)
-- CAPS LOCK is radio transmit now, so the range cycle has a new command name and no default key (bind it in FiveM settings).
RegisterCommand('voicecycle',function()end,false)
RegisterCommand('bs_voicerange',function() mode=mode%3+1;TriggerServerEvent('bs:voice:mode',mode) end,false)
RegisterKeyMapping('bs_voicerange','Change speaking distance','keyboard','')
AddEventHandler('onResourceStop',function(name) if name==GetCurrentResourceName() then clear();MumbleSetVoiceChannel(10000+GetPlayerServerId(PlayerId()));MumbleSetTalkerProximity(0.0) end end)

local proximityHeld, radioHeld = false, false
-- Old K binding: retired so it no longer fights crouch. Push-to-talk moved to N under a new name.
RegisterCommand('+bsproximitytalk',function()end,false)
RegisterCommand('-bsproximitytalk',function() proximityHeld=false end,false)
RegisterCommand('+bs_voice_ptt',function() proximityHeld=true end,false)
RegisterCommand('-bs_voice_ptt',function() proximityHeld=false end,false)
RegisterKeyMapping('+bs_voice_ptt','Speak nearby','keyboard','N')
AddEventHandler('bs:voice:radioPtt',function(held) radioHeld=held==true end)
CreateThread(function()
    while true do
        -- Only block the push-to-talk control while nobody holds a talk key (or when muted): the engine's voice
        -- layer reads the real control, so blocking it every frame stopped all transmission.
        if muted or not (proximityHeld or radioHeld) then DisableControlAction(0,249,true) end
        if not muted and (proximityHeld or radioHeld) then SetControlNormal(0,249,1.0) end
        Wait(0)
    end
end)
