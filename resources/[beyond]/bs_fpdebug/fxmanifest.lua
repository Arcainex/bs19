fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'bs_fpdebug'
author 'BeyondSurvival'
description 'BeyondSurvival - FightParkDebug menu (admin only): fighting and parkour test tools.'
version '1.0.0'

shared_scripts {
    '@bs_core/shared/sh_util.lua',
    '@bs_core/shared/sh_bridge.lua',
    '@bs_core/shared/sh_locale.lua',
    'config/config_slingtune.lua',
}

client_scripts {
    'client/cl_main.lua',
    -- /gripprobe: weapon bones and the left-hand IK, read off the gun in your hands. Independent of the menu.
    'client/cl_gripprobe.lua',
    -- /slingtune: nudge the gun on your back live and print the offsets for config_onbody.lua.
    'client/cl_slingtune.lua',
}
server_scripts { 'server/sv_main.lua' }

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/css/style.css',
    'html/js/app.js',
    'locales/*.lua',
}

dependencies { 'bs_core' }
