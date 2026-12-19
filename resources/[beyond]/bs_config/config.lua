BSConfig = BSConfig or {}

BSConfig.Settings = {
    key         = 'F1',                                 -- default key (players can rebind in GTA settings)
    adminAces   = { 'bs.admin', 'bs.superadmin' },      -- fallback when bs_admin is not running
    ownerAces   = { 'bs.owner' },                       -- only these may delete profiles
    auditLimit  = 200,                                  -- rows shown in the audit tab
    nameMax     = 32,
}

-- Categories shown in the left rail, in order.
BSConfig.TestIds = {}

BSConfig.Categories = {
    { id = 'survivorlink', label = 'Survivor Link' },
    { id = 'k9',        label = 'K9 Companion' },
    { id = 'zombies',   label = 'Zombies' },
    { id = 'meleefeel', label = 'Melee feel' },
    { id = 'economy',   label = 'Economy & Loot' },
    -- Scavenging & loot: one subject, one tab. The rows of this category are drawn inside the
    -- "Scavenging & loot" extension page (html/ext_loot.js) together with the loot workbench, so
    -- hidden = true keeps them out of the left rail instead of listing the subject twice. They
    -- still count, search and appear under "Modified only" like any other category.
    { id = 'loot',      label = 'Scavenging & Loot', hidden = true },
    { id = 'survival',  label = 'Survival & Medical' },
    { id = 'drugs',     label = 'Drugs & Addiction' },
    { id = 'gadgets',   label = 'Gadgets' },
    { id = 'factions',  label = 'Factions / Squads / VIP' },
    { id = 'building',  label = 'Building & Raids' },
    { id = 'weather',   label = 'Weather & Time' },
    { id = 'weapons',   label = 'Weapons & Recoil' },
    { id = 'safezones', label = 'Safe Zones & PvP' },
    { id = 'factionsafe', label = 'Vanilla Faction Safezones' },
    { id = 'vehicles',  label = 'Vehicles' },
    { id = 'ui',        label = 'Keybinds & UI' },
    { id = 'themes',    label = 'Themes & UI' },
    { id = 'events',    label = 'World Events' },
    { id = 'anticheat', label = 'Anti-cheat' },
    { id = 'crafting',  label = 'Crafting & Recycling' },
    { id = 'jobs',      label = 'Faction Jobs' },
    { id = 'hunting',   label = 'Hunting' },
    { id = 'parkour',   label = 'Parkour' },
    { id = 'fighting',  label = 'Fighting' },
    { id = 'gates',     label = 'Map Gates' },
    { id = 'tutorial',  label = 'Tutorial & Pause Menu' },
    { id = 'pass',      label = 'Wasteland Pass' },
    { id = 'operations', label = 'Operations' },
    { id = 'darkzone',  label = 'Dark Zone' },
    { id = 'testserver', label = 'Test server' },
}

-- Read-only built-in profiles. 'Default' = the config files as shipped.
BSConfig.Builtin = { 'Default', 'Easy', 'Hardcore', 'PvP' }

-- Resources with their own F1 page (html/ext_*.js draws it, the resource's ConfigExt export answers).
BSConfig.Extensions = { bs_crafting = true, bs_recycler = true, bs_pass = true, bs_tutorial = true, bs_operations = true, bs_darkzone = true, bs_radio = true, bs_interactions = true, bs_economy = true, bs_building = true, bs_core = true }
