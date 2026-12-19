--[[ BeyondSurvival | bs_multichar/config/config_multichar.lua
     Where the character-select scene is staged and how it looks.              ]]

Multichar = {}

Multichar.Scene = {
    -- The lineup shell: the enclosed interior under the map (402.88, -996.45, -99.0), also used by BigDaddy-CharacterManager. Always loaded, enclosed, empty. It is pitch dark under the world blackout, hence Multichar.Scene.lights.
    -- Entered in two steps (z = 30 first so the column caches, then dropped). z is -99.0 not -98.5 because the preview ped is frozen and would hover half a metre up.
    ped     = { x = 402.88, y = -996.45, z = -99.0, h = 180.0 },

    -- The cache-in point directly above the shell.
    precache = { x = 402.88, y = -996.45, z = 30.0 },

    -- Camera framing. A ped's origin is at its feet and an adult is ~1.8m, so every z is measured up from the ground.
    -- offset.x slides the camera and look-at target sideways together (parallel shift, no angle) so the character sits clear of the survivor list on the left. Negative x puts the ped right of centre.
    -- Shift as a fraction of half-screen = offset.x / (d*tan(fov/2)*aspect). At d=2.55, fov 36, 16:9 the half-width is ~1.47m, so -0.42 is ~14% right of centre.
    cam     = {
        offset = { x = -0.27, y = 2.75, z = 0.50 },
        look   = { x = 0.0,   y = 0.0,  z = 0.50 },
        fov    = 50.0,
    },

    rotateSpeed = 0.65,
    zoomSpeed   = 0.18,
    zoomMin     = 0.75,
    zoomMax     = 2.2,

    -- Max camera distance from the ped.
    maxCamDistance = 3.4,

    -- Mood while choosing: local only - does not touch the server's weather.
    weather = 'OVERCAST',
    hour    = 21,
    minute  = 40,

    -- Lights: the world blackout kills every map light, but the lineup shell has no daylight.
    lights  = {
        enabled = true,
        -- Key light, in front and above: the direction the camera looks from.
        key     = { x = 0.0,  y = -2.2, z = 1.9, r = 240, g = 232, b = 214, range = 6.5, intensity = 3.0 },
        -- Cold rim from behind, so the silhouette separates from the dark.
        rim     = { x = 1.5,  y = 1.9,  z = 1.7, r = 120, g = 145, b = 180, range = 5.0, intensity = 1.6 },
        -- Warm bounce off the floor.
        bounce  = { x = 0.0,  y = -0.7, z = 0.15, r = 205, g = 155, b = 110, range = 3.4, intensity = 1.0 },
    },

    fadeIn  = 600,
    fadeOut = 400,
}

Multichar.Settings = {
    --- Camera angles the UI can jump to. y is metres back, z is a fraction of the measured body height
    focus = {
        -- z is a fraction of the measured body, 0 at the soles and 1 at the crown (taken from bones, see bodySpan() in cl_scene.lua).

        -- head to toe, with headroom: 2.57m of subject, centred at mid-body
        full = { offset = { x = -0.27, y = 2.75, z = 0.50 }, look = { x = 0.0, y = 0.0, z = 0.50 }, fov = 50.0 },
        -- waist to just over the head: 1.53m, centred at the sternum
        body = { offset = { x = -0.27, y = 1.90, z = 0.74 }, look = { x = 0.0, y = 0.0, z = 0.74 }, fov = 44.0 },
        -- head and shoulders: 0.67m, centred on the face
        face = { offset = { x = -0.27, y = 1.10, z = 0.92 }, look = { x = 0.0, y = 0.0, z = 0.92 }, fov = 34.0 },
    },
    -- Idle animation for the preview ped (checked against the animation dump; the old team_idle_a / idle_a_m2 is not in the game).
    idleAnim = { dict = 'anim@heists@heist_corona@team_idles@male_a', clip = 'idle' },
    idleAnimFemale = { dict = 'anim@heists@heist_corona@team_idles@female_a', clip = 'idle' },
    -- Show the weapon the character last had in hand.
    showLastWeapon = true,
}

-- Character creator rework

-- F1 setting: show the CLOTHING step. Off = the step is hidden and the default outfit is used.
Multichar.Creator = {
    clothingStep = true,
}

-- Identity extras, saved in metadata.identity. Lengths are enforced by the server.
Multichar.Identity = {
    nicknameMax  = 20,
    backstoryMax = 200,
    heightMin = 150, heightMax = 205, heightDefault = 175,   -- cm, cosmetic text only
    bloodTypes  = { 'O+', 'O-', 'A+', 'A-', 'B+', 'B-', 'AB+', 'AB-' },
    -- Labels are locale keys occ.<id>.
    occupations = { 'unemployed', 'mechanic', 'nurse', 'teacher', 'soldier', 'farmer', 'police', 'cook', 'driver', 'student', 'office', 'builder' },
}

-- Starting kit: one melee weapon and up to maxGoodies basic extras. item is a bs_inventory item name
Multichar.Kit = {
    enabled    = true,
    maxGoodies = 5,
    melee = {
        { id = 'knife',    item = 'hunting_knife' },
        { id = 'bat',      item = 'reinforced_bat' },
        { id = 'crowbar',  item = 'crowbar' },
        { id = 'machete',  item = 'machete' },
        { id = 'hatchet',  item = 'hatchet' },
    },
    goodies = {
        { id = 'water',      item = 'water_bottle', amount = 5 },
        { id = 'canned',     item = 'canned_food',  amount = 5 },
        { id = 'bandage',    item = 'bandage',      amount = 2 },
        { id = 'painkiller', item = 'painkillers',  amount = 1 },
        { id = 'antiseptic', item = 'antiseptic',   amount = 1 },
        { id = 'repair',     item = 'repair_kit',   amount = 1 },
        { id = 'flashlight', item = 'flashlight',   amount = 1 },
        { id = 'lockpick',   item = 'lockpick',     amount = 1 },
        { id = 'matches',    item = 'matches',      amount = 1 },
        { id = 'rags',       item = 'rags',         amount = 3 },
    },
}

-- Clothing slots in the creator: top, legs, shoes and gloves/arms only.
local function R(a, b) local t = {} for i = a, b do t[#t + 1] = i end return t end
local function cat(...) local t = {} for _, l in ipairs({ ... }) do for _, v in ipairs(l) do t[#t + 1] = v end end return t end

Multichar.Clothes = {
    maxTexture = 24,
    armsRange  = { 0, 40 },
    -- [topDrawable] = arms drawable. Arms must match the top's cut: the top id itself is wrong for most tops and leaves holes in the upper body.
    armsFor    = {
        male = {
            [0] = 0, [1] = 0, [2] = 2, [3] = 14, [4] = 14, [5] = 5, [6] = 14, [7] = 14, [8] = 8, [9] = 0, [10] = 14,
            [11] = 15, [12] = 12, [13] = 11, [14] = 12, [16] = 0, [17] = 5, [18] = 0, [19] = 14, [20] = 14, [21] = 15,
            [22] = 0, [23] = 14, [24] = 14, [25] = 15, [26] = 11, [27] = 14, [28] = 14, [29] = 14, [30] = 14,
        },
        female = {
            [0] = 0, [1] = 5, [2] = 2, [3] = 3, [4] = 4, [5] = 4, [6] = 5, [7] = 5, [8] = 5, [9] = 0, [10] = 5,
            [11] = 4, [12] = 12, [13] = 15, [14] = 14, [16] = 15, [17] = 0, [18] = 15, [19] = 0, [20] = 5, [21] = 0,
            [22] = 4, [23] = 4, [24] = 5, [25] = 5, [26] = 12, [27] = 0, [28] = 15, [29] = 9, [30] = 2,
        },
    },
    -- kind: c = component, p = prop. none per sex; props use -1.
    top        = { c = 11, male = cat(R(0, 14), R(16, 30)), female = cat(R(0, 14), R(16, 30)) },
    legs       = { c = 4,  male = cat(R(0, 10), { 12, 13, 14 }), female = cat(R(0, 10), { 12, 13, 14 }) },
    shoes      = { c = 6,  male = { 1, 5, 6, 10, 12, 24, 25, 27 }, female = { 1, 2, 5, 6, 9, 10, 24, 25 } },
}

-- Starting look per sex (applied when the creator opens and on every sex switch). Merged over bs_core's Config.DefaultLook.
Multichar.Defaults = {
    male   = { motherIndex = 21, fatherIndex = 0, shapeMix = 0.70, skinMix = 0.60, hairStyle = 2, hairColor = 1, hairHighlight = 1,
               beardStyle = -1, beardColor = 1, beardOpacity = 0.8, eyebrowStyle = 0, eyebrowColor = 1, eyeColor = 4 },
    female = { motherIndex = 21, fatherIndex = 0, shapeMix = 0.30, skinMix = 0.40, hairStyle = 4, hairColor = 3, hairHighlight = 3,
               beardStyle = -1, eyebrowStyle = 4, eyebrowColor = 3, eyeColor = 4,
               makeupStyle = -1, lipstickStyle = -1, blushStyle = -1 },
}

-- ROLL A FACE. Everything is picked from these lists, so results stay natural. Pairs are { mother index (21-41), father index (0-20) }.
-- shape = range of shapeMix (0 = mother's shape, 1 = father's). skin follows the dominant parent: skinMix = shapeMix +- skinSpread, clamped to skinMin..skinMax.
Multichar.Roll = {
    featureRange = 0.35,   -- face details are rolled within +-this
    male = {
        pairs = { {21,0}, {22,1}, {25,3}, {26,5}, {28,4}, {29,12}, {31,2}, {37,8}, {38,9}, {40,6}, {41,7}, {24,19}, {34,15}, {35,17}, {23,10}, {39,14} },
        shape = { 0.60, 0.85 }, skinSpread = 0.12, skinMin = 0.45, skinMax = 0.95,
        hair = { 1, 2, 3, 4, 5, 9, 10, 12, 13, 15, 16, 18 },
        hairColors = { 0, 1, 1, 2, 2, 3, 3, 4, 5, 8, 9 },
        browStyles = { 0, 1, 2, 3, 4, 7, 10, 12 },
        eyeColors  = { 0, 2, 3, 4, 4, 5, 5, 5, 6, 7, 8 },
        beard = { chance = 0.45, styles = { 0, 1, 2, 3, 4, 5, 6, 8 }, opacity = { 0.6, 1.0 } },
        lipstick = { chance = 0.0 },
    },
    female = {
        pairs = { {21,1}, {22,3}, {23,0}, {25,4}, {26,9}, {28,8}, {29,12}, {31,2}, {37,7}, {38,10}, {39,6}, {40,9}, {41,3}, {24,18}, {34,15}, {35,17} },
        shape = { 0.15, 0.40 }, skinSpread = 0.12, skinMin = 0.05, skinMax = 0.55,
        hair = { 1, 2, 3, 4, 7, 9, 10, 11, 15, 16, 18, 19 },
        hairColors = { 0, 1, 1, 2, 2, 3, 3, 4, 5, 8, 9, 10 },
        browStyles = { 1, 4, 5, 8, 9, 10, 14 },
        eyeColors  = { 0, 2, 3, 4, 4, 5, 5, 6, 7, 8 },
        beard = { chance = 0.0 },
        lipstick = { chance = 0.0, styles = { 0 }, colors = { 5 } },
    },
}


-- Selection scenery is client-local and lives in its own server routing bucket.
Multichar.Selection = {
    preset = 'grapeseed', weather = 'CLEAR', hour = 16, minute = 0,
    lineup = true, arrival = false, arrivalMs = 1400,
    sound = true, reducedMotion = false,
    -- Screen grade while choosing: 'crisp' (no grade), 'cinematic' (light filmic contrast) or 'legacy' (the old soft haze).
    grade = 'crisp',
    -- Slow ease-in and a few centimetres of drift on the camera. Players can still turn motion off on the screen.
    cameraMotion = true,
    presets = {
        grapeseed = { label='Grapeseed main street', ped={x=1666.28,y=4861.68,z=42.06,h=185.0}, cameraHeading=5.0, outdoor=true, props={} },
        motel = { label='Abandoned motel', ped={x=966.0,y=-207.0,z=73.0,h=150.0}, cameraHeading=330.0, outdoor=true, props={} },
        lineup = { label='Original lineup room', ped={x=402.88,y=-996.45,z=-99.0,h=180.0}, cameraHeading=0.0, outdoor=false, props={} },
    },
    factions = {},
    props = {},
    -- On opening, wait at most this long (ms) for the faction cards before showing the first survivor, so a faction
    -- survivor starts in their own scene instead of switching scene on the first pick.
    cardsWaitMs = 1500,
}

-- Walk to swap: picking another survivor sends them to the front mark and the one standing there back to the
-- spot just freed. Everyone else stays put. A walk that cannot start, gets stuck or runs past maxMs is snapped.
Multichar.Walk = {
    enabled = true,
    speed = 1.0,             -- 1.0 walk, 1.5 brisk, 2.0 jog
    arriveRadius = 0.25,     -- metres from the mark that count as arrived
    maxMs = 7000,            -- hard cap on one walk; past it the survivor is placed on the mark
    stuckMs = 2200,          -- no progress for this long: next method (route -> navmesh -> straight), then place
    turnMs = 1100,           -- time allowed to turn to the mark's heading after arriving
    navmesh = true,          -- navmesh is the fallback when the side-point route stalls; straight line after it
    -- Passing: each of the two swapping survivors walks round a point this far off the middle of its line, on
    -- opposite sides, so they pass shoulder to shoulder (the lineup peds never collide with each other).
    passOffset = 0.45,       -- metres; 0 = straight at each other (collision is still off)
    passMinDist = 1.2,       -- walks shorter than this go straight to the mark
    viaRadius = 0.25,        -- metres from a paired-interaction stop that count as there
    staggerMs = 300,         -- the survivor stepping back starts first; the picked one follows this much later

    curvePoints = 4,         -- the walk round the side point is a smooth curve of this many route points (2-7)
    approachRadius = 0.9,    -- metres out, the walk hands over once to a last-metre task that slows, stops on the
                             -- mark and turns to face the camera as it stops (0 = the route ends on its own, then a
                             -- turn on the spot)
    slideDist = 0.4,         -- that last task slides up to this far into the exact spot instead of shuffling
    stopSpeed = 0.3,         -- m/s: inside arriveRadius the survivor counts as arrived once slower than this
    settleMs = 600,          -- ...or after this long inside arriveRadius in any case
    turnRate = 150,          -- degrees a second when a stalled turn is helped round
    releaseBlend = 4.0,      -- how fast a pose blends out under the first steps (higher = quicker)
    fadeMs = 220,            -- a walk that fails is placed behind a fade of the survivor this long (0 = cut)
    -- Warm-up when the lineup is built: nothing counts as ready (and a pick made meanwhile waits) until the pose,
    -- interaction and walk dicts are loaded and, outdoors, the navmesh round the front mark, at most `ms`.
    preload = {
        enabled = true,
        ms = 2500,
        navmesh = true,
        navMs = 1500,
        -- walk / stop / turn anims for both bodies (checked against animDictsCompact.json)
        dicts = { 'move_m@generic', 'move_f@generic', 'move_f@multiplayer' },
    },
    -- Back marks, metres from the front mark: x to the side, y away from the camera. Turned with the scene camera.
    marks = { { x = -1.1, y = 1.4 }, { x = 1.6, y = 1.95 }, { x = -1.6, y = 1.95 } },
    -- Interactions on a swap (both survivors start from standing). Solo ones play on the upper body as they pass
    -- and never slow the walk; paired ones stop both at their side points, placed `dist` apart, face to face.

    -- Paired `pair` per couple: m_m, f_f, f_m (the female plays `a`), or `any`. `who` (solo): picked / front / any.
    interactions = {
        enabled = true,
        chance = 0.7,        -- share of swaps with one (never the same one twice in a row)
        maxMs = 1500,        -- longest a paired stop lasts once both are there (turn included)
        waitMs = 1000,       -- longest one waits at its stop for the other; past it both walk on
        faceMs = 350,        -- time to turn face to face before a paired clip
        meetDist = 1.1,      -- solo ones play when the two are this close (or as soon as they start to part)
        list = {
            { id = 'nod', kind = 'solo', who = 'any',
              clips = { m = { 'gestures@m@standing@casual', 'gesture_nod_yes_soft' },
                        f = { 'gestures@f@standing@casual', 'gesture_nod_yes_soft' } } },
            { id = 'hello', kind = 'solo', who = 'picked',
              clips = { m = { 'gestures@m@standing@casual', 'gesture_hello' },
                        f = { 'gestures@f@standing@casual', 'gesture_hello' } } },
            { id = 'wave', kind = 'solo', who = 'front',
              clips = { m = { 'gestures@m@standing@casual', 'gesture_bye_soft' },
                        f = { 'gestures@f@standing@casual', 'gesture_bye_soft' } } },
            { id = 'after_you', kind = 'solo', who = 'front',
              clips = { m = { 'gestures@m@standing@casual', 'gesture_hand_right' },
                        f = { 'gestures@f@standing@casual', 'gesture_hand_right' } } },
            { id = 'glance', kind = 'solo', who = 'any' },   -- a look at each other, no clip
            { id = 'fist_bump', kind = 'pair', dist = 1.0, ms = 1150,
              pair = { m_m = { dict = 'anim@mp_player_intcelebrationpaired@m_m_fist_bump', a = 'fist_bump_left', b = 'fist_bump_right' },
                       f_f = { dict = 'anim@mp_player_intcelebrationpaired@f_f_fist_bump', a = 'fist_bump_left', b = 'fist_bump_right' },
                       f_m = { dict = 'anim@mp_player_intcelebrationpaired@f_m_fist_bump', a = 'fist_bump_left', b = 'fist_bump_right' } } },
            { id = 'high_five', kind = 'pair', dist = 1.0, ms = 1150,
              pair = { m_m = { dict = 'anim@mp_player_intcelebrationpaired@m_m_high_five', a = 'high_five_left', b = 'high_five_right' },
                       f_f = { dict = 'anim@mp_player_intcelebrationpaired@f_f_high_five', a = 'high_five_left', b = 'high_five_right' },
                       f_m = { dict = 'anim@mp_player_intcelebrationpaired@f_m_high_five', a = 'high_five_left', b = 'high_five_right' } } },
            { id = 'handshake', kind = 'pair', dist = 1.0, ms = 1150,
              pair = { m_m = { dict = 'anim@mp_player_intcelebrationpaired@m_m_manly_handshake', a = 'manly_handshake_left', b = 'manly_handshake_right' },
                       f_f = { dict = 'anim@mp_player_intcelebrationpaired@f_f_manly_handshake', a = 'manly_handshake_left', b = 'manly_handshake_right' },
                       f_m = { dict = 'anim@mp_player_intcelebrationpaired@f_m_manly_handshake', a = 'manly_handshake_left', b = 'manly_handshake_right' } } },
        },
    },
}

-- Survivor poses (Fortnite style). Each survivor stands in their saved pose on the survivor screen; the pose also
-- plays for a moment on entering the world. Every pose is free from the start: no level, VIP or unlock gate.
-- `emote` is an id from the bs_emotes catalogue (bs_emotes/config/config_emotes*.lua), so dict and clip come from
-- there. Only plain standing clips: no props, no scenarios, nothing that sits or lies down. Every one was checked

Multichar.Poses = {
    enabled = true,
    default = 'easy',
    holsterWeapon = true,    -- poses other than the default put the last weapon away so the hands are free
    entryEnabled = true,     -- play the saved pose when the survivor enters the world
    entryMs = 3500,          -- how long; any movement input cancels it at once
    entryDelayMs = 400,      -- wait after the spawn fade before starting it
    list = {
        -- stances
        -- (bs_emotes 'v_teamidle' is VIP-only and is left out; its clip was fixed on 19 Dec to team_idles@male_c.)
        { id = 'easy',       emote = 'idle',       group = 'stance' },
        { id = 'easy_f',     emote = 'idle2',      group = 'stance' },
        { id = 'loose',      emote = 'idle6',      group = 'stance' },
        { id = 'restless',   emote = 'idle7',      group = 'stance' },
        { id = 'weight',     emote = 'idle5',      group = 'stance' },
        { id = 'lookout',    emote = 'idle9',      group = 'stance' },
        { id = 'impatient',  emote = 'impatient',  group = 'stance' },
        { id = 'hold_arm',   emote = 'wait3',      group = 'stance' },
        { id = 'guard',      emote = 'cop2',       group = 'stance' },
        -- arms
        { id = 'arms',       emote = 'crossarms',  group = 'arms' },
        { id = 'boss',       emote = 'boss',       group = 'arms' },
        { id = 'arms_low',   emote = 'crossarms6', group = 'arms' },
        { id = 'arms_side',  emote = 'crossarmsside', group = 'arms' },
        { id = 'lean_back',  emote = 'crossarms4', group = 'arms' },
        { id = 'think',      emote = 'think',      group = 'arms' },
        { id = 'warm',       emote = 'warmth',     group = 'arms' },
        { id = 'nervous',    emote = 'nervous',    group = 'arms' },
        -- gestures
        { id = 'wave',       emote = 'wave',       group = 'gesture' },
        { id = 'hello',      emote = 'wave9',      group = 'gesture' },
        { id = 'salute',     emote = 'salute3',    group = 'gesture' },
        { id = 'thumbs',     emote = 'thumbsup',   group = 'gesture' },
        { id = 'knuckles',   emote = 'knuckles',   group = 'gesture' },
        { id = 'slowclap',   emote = 'slowclap3',  group = 'gesture' },
        { id = 'stretch',    emote = 'stretch',    group = 'gesture' },
    },
}
