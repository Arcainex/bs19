fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'bs_k9'
author 'BeyondSurvival'
description 'BeyondSurvival - K9 companion: adopt a stray at a safezone, it follows, warns, tracks and sniffs out caches'
version '0.1.0'

shared_scripts {
    '@bs_core/shared/sh_bridge.lua',
    '@bs_core/shared/sh_locale.lua',
    -- Zones.Safe, read directly so stray spots follow their safezone (same include as bs_traders). Read only.
    '@bs_zombies/config/config_zones.lua',
    'config/config_k9.lua',
    '@bs_config/shared/apply.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/sv_main.lua',
    'server/sv_caches.lua',
}

client_scripts {
    'client/cl_anim.lua',
    'client/cl_move.lua',
    'client/cl_main.lua',
    'client/cl_alert.lua',
    'client/cl_track.lua',
    'client/cl_sniff.lua',
    'client/cl_stray.lua',
    'client/cl_probe.lua',
}

files { 'locales/*.lua' }

dependencies { 'bs_core', 'bs_inventory', 'bs_interactions', 'bs_radial', 'bs_zombies' }
