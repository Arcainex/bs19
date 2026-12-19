-- bs_world - keeps the world empty of traffic, peds and ambient noise.

World = {}

World.Population = {
    -- Master switch. Turn off to get vanilla GTA back for testing.
    enabled          = true,

    -- Ambient traffic and pedestrians. 0.0 = none.
    vehicleDensity   = 0.0,
    pedDensity       = 0.0,
    scenarioDensity  = 0.0,

    -- Parked cars are atmosphere, not traffic, so they are kept by default. They make a dead city look abandoned.
    keepParkedCars   = true,
    -- Parked cars are capped and thinned
    -- Each one uses a VehicleStreamRequest/Render slot and both pools are fixed at 256
    parkedDensity    = 0.4,
    parkedLimit      = 30,

    -- The sweep is a backstop
    -- The density multipliers stop spawns at the source; the sweep only deletes leftovers and backs off its interval when it finds nothing
    sweepEnabled     = true,
    sweepInterval    = 3000,
    sweepIdleAfter   = 3,
    sweepIdleInterval = 60000,
    -- Never delete a vehicle a player is in, or one within this radius of one.
    sweepSafeRadius  = 3.0,

    -- Emergency services, cops responding, random events - all off.
    disableDispatch  = true,
    disableWanted    = true,
    -- Random "ambient" events (drug deals, muggers, etc).
    disableAmbient   = true,

    -- Scenario peds/vehicles spawn outside the density multipliers, so each type must be disabled by name
    -- Emergency services first, since they are the most visible
    scenarioTypes = {
        'WORLD_VEHICLE_AMBULANCE',
        'WORLD_VEHICLE_FIRE_TRUCK',
        'WORLD_VEHICLE_POLICE',
        'WORLD_VEHICLE_POLICE_CAR',
        'WORLD_VEHICLE_POLICE_BIKE',
        'WORLD_VEHICLE_POLICE_NEXT_TO_CAR',
        'WORLD_VEHICLE_SECURITY_CAR',
        'WORLD_VEHICLE_HELI_LIFEGUARD',
        'WORLD_VEHICLE_MILITARY_PLANES_BIG',
        'WORLD_VEHICLE_MILITARY_PLANES_SMALL',
        'WORLD_VEHICLE_TRUCK_LOGS',
        'WORLD_VEHICLE_TRACTOR',
        'WORLD_VEHICLE_TRACTOR_BEACH',
    },

    -- Scenario groups cover whole sets at once
    -- Use strings, not hashes: the native takes a name and a backtick literal silently does nothing
    scenarioGroups = {
        'LSA_Planes',
        'SANDY_PLANES',
        'GRAPESEED_PLANES',
        'ng_planes',
        'POLICE_POUND01',
        'POLICE_POUND02',
        'POLICE_POUND03',
    },
}

World.Environment = {
    -- Wind and dust make an empty map feel less sterile.
    windSpeed        = 1.2,
    -- Distant sirens / city hum are wrong now that nobody is left.
    muteAmbientRadio = true,

    -- Interior audio emitters (bars, clubs, shops, arcades) keep playing in an empty world
    -- One native call per name; add more to the list as you find them
    silenceEmitters = {
        'SE_DLC_Casino_Nightclub_Ambience',
        'SE_Nightclub_Music_Emitter',
        'SE_Bahama_Mamas_Nightclub',
        'SE_Tequilala_Nightclub',
        'SE_Vanilla_Unicorn_Music_Emitter',
        'SE_Strip_Club_Music_Emitter',
        'SE_Ammunation_Music_Emitter',
        'SE_LOST_CLUBHOUSE_Music_Emitter',
        'SE_Comedy_Club_Music_Emitter',
        'SE_Cinema_Music_Emitter',
        'SE_247supermarket_01_Music_Emitter',
        'SE_Barbers_Music_Emitter',
        'SE_ClothesStore_Music_Emitter',
        'SE_TattooParlour_Music_Emitter',
        'SE_Carwash_Music_Emitter',
    },
}

-- Apocalypse colour grade: a streamed timecycle modifier (data/apoc_timecycle.xml) held in the extra slot.
-- It steps aside for any other effect that uses that slot and takes the slot back when that effect ends.
-- The grade belongs to the client: each player's own switch (ESC settings, or /worldgrade) decides whether
-- it is on their screen, and nothing on the server - this config, the clock, forced or synced weather -
-- turns it off for a player who switched it on. Editing the XML needs a client reconnect; everything
-- below applies live.
World.Grade = {
    -- The DEFAULT for a player who has never touched the switch. Not a veto: a player who switches the
    -- grade on keeps it on with this false, and one who switches it off keeps it off with this true.
    -- Set playerToggle = false to make this the only answer for everyone.
    enabled       = false,
    -- 0.0 .. 1.0 in steps of 0.1, how much of the look is blended in.
    strength      = 0.6,
    -- Night variant (less sun, moon and sky light): multiplier on strength during the night hours.
    -- 0 keeps the day look all night.
    nightDarkness = 1.3,
    nightStart    = 21,     -- game hour the night variant starts
    nightEnd      = 5,      -- game hour it ends
    -- Players may switch the grade for themselves (ESC settings, /worldgrade).
    -- false takes the choice away and pins everyone to `enabled`.
    playerToggle  = true,
    -- Strength given to the extra timecycle slot itself (0 .. 1). The slot keeps whatever the last
    -- effect left there, so it is set every time: 1.0 renders the step as the file describes it,
    -- lower tones the whole grade down without touching the file.
    slotStrength  = 1.0,
    modifier      = 'bs_apoc',
    nightModifier = 'bs_apoc_night',
    -- data/apoc_timecycle.xml is a STREAMED timecycle file: the client reads it when it connects, and a
    -- client that never got it (first join after the file changed, a build that rejected the file) has no
    -- bs_apoc modifier at all. Setting a modifier the game does not know is silent, which is exactly how
    -- the grade ends up doing literally nothing. cl_grade.lua probes bs_apoc once and, when it is not
    -- there, uses the first of these STOCK GTA modifiers that is - stock names need no streamed file, so
    -- something always renders. /gradedebug prints which source is live and what the probes found.
    fallback      = { 'spectator5', 'spectator10', 'hud_def_blur' },
    fadeMs        = 1500,   -- fade in, out and between day and night
    checkInterval = 250,    -- ms between slot checks; the modifier and its strength are re-asserted every one
}
