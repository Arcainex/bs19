-- bs_parkour config. Most numbers are F1 settings (bs_config, category Parkour).

Parkour = {}

Parkour.Settings = {
    enabled          = true,
    adminAces        = { 'bs.admin', 'bs.superadmin' },
    -- Space near an obstacle picks the move. The dedicated key (wall run / slide) is remappable in GTA settings.
    contextJump      = true,
    -- Mouse 4 by default (C is GTA's look-back). Players rebind it under Settings > Key Bindings > FiveM.
    moveKeyDevice    = 'MOUSE_BUTTON',
    moveKey          = 'MOUSE_EXTRABTN1',
    -- The move key also vaults / climbs when an obstacle is ahead (off = it only slides and wall-bounces)
    moveKeyObstacles = true,
    debug            = false,    -- print why an obstacle move fell back (F8)
    probeMs          = 90,       -- how often the obstacle probe runs while on foot
    -- Shooting
    noFireDuringMove = true,
    aimPenaltyMs     = 900,      -- camera shake after a move, shortened by perks
    aimPenaltyShake  = 0.35,
    -- Carry weight only slows moves (never blocks them). At full load moves take this much longer.
    weightSlowAtFull = 0.35,
    -- Passive fall damage reduction, per parkour level, capped
    fallReducePerLevel = 0.025,
    fallReduceMax      = 0.55,
    fallSafeHeight     = 3.5,    -- metres before a fall hurts at all
    fallHpPerMetre     = 9.0,    -- damage per metre past the safe height, before reduction
    rollMinHeight      = 2.5,
    rollMaxHeight      = 9.0,
    rollWindowMs       = 450,    -- press Space or the move key this close to landing to roll
    -- XP
    xpMult           = 1.0,
    xpPerMinuteCap   = 160,
    -- Escapes: a walker within chaseRange for chaseMinSeconds is a chase, none within lostRange for lostSeconds breaks it
    escapeEnabled    = true,
    escapeXp         = 40,
    chaseRange       = 14.0,
    chaseMinSeconds  = 4,
    lostRange        = 35.0,
    lostSeconds      = 6,
    escapeMinDistance = 35.0,
    escapeCooldown   = 60,
    -- Trainers
    basicCost        = 150,      -- cash
    advancedCost     = 600,
    advancedLevel    = 5,        -- parkour level the advanced trainers ask for
    advancedNeedsTrial = true,   -- the basic trainers' rooftop trial must be done first
}

-- Per move: enabled, stamina cost (0 = free), skill XP, cooldown (ms)
-- A move switched off here is never offered: the obstacle probe drops the candidate, so the key press
-- stays with the game instead of being taken by a move that cannot finish. Run /pkcliptest to see what
-- each move does on this build; the last block of its output names the reason for every "off" below.
Parkour.Moves = {
    vault     = { enabled = true, stamina = 0,  xp = 4,  cooldown = 900 },
    climb     = { enabled = true, stamina = 8,  xp = 6,  cooldown = 1200 },
    climbHigh = { enabled = true, stamina = 16, xp = 10, cooldown = 1800 },
    slide     = { enabled = true, stamina = 0,  xp = 4,  cooldown = 1400 },
    -- Hood slide: off. Its clips (move_climb bonnet_slide_*) exist, but none of them is verified as a
    -- standalone clip, so the move had no clip of its own and handed the car to GTA's own climb task -
    -- and a car hood is exactly where that task finds no hand-hold and leaves the ped in a bind pose.
    -- To bring it back: /pkcliptest move_climb bonnet_slide_l_in (and _slide, _out, and the r side),
    -- put the flags it prints in Parkour.Pk3.Standalone, then set this back to true.
    bonnet    = { enabled = false, stamina = 0,  xp = 4,  cooldown = 900 },
    step      = { enabled = true, stamina = 0,  xp = 0,  cooldown = 350 },   -- auto step up, no XP
    roll      = { enabled = true, stamina = 0,  xp = 6,  cooldown = 900 },
    -- Wall run, ledge hang, shimmy and wall grab (release idea 8, 18 Dec 2026): implemented in
    -- client/cl_pk3_ledge.lua, shipped OFF until tested in game (new systems start switched off). Turn each
    -- one on here or in F1 > Parkour. While a move is off, the skill perks that need it (needsMoves in
    -- bs_skills: Wall runner, Double wall -> wallrun; Iron grip -> ledge; Cat balance -> ledge + shimmy)
    -- are hidden and refunded; switching the move on brings them back by themselves.
    -- Every one of them refuses to start when its clip does not load - it never falls back to GTA's climb.
    wallrun   = { enabled = false, stamina = 18, xp = 10, cooldown = 2200 },
    walljump  = { enabled = true, stamina = 12, xp = 12, cooldown = 700 },
    ledge     = { enabled = false, stamina = 10, xp = 8,  cooldown = 1200 },
    shimmy    = { enabled = false, stamina = 0,  xp = 1,  cooldown = 350 },
    -- Wall grab: Space at a wall too tall to climb (up to Tuning.hangMax): kick up it and catch the top,
    -- then hang (needs ledge) or pull straight up while Space is held.
    wallgrab  = { enabled = false, stamina = 12, xp = 10, cooldown = 1500 },
}

-- Which trainer tier unlocks a move
Parkour.MoveTier = {
    vault = 'basic', climb = 'basic', climbHigh = 'basic', slide = 'basic', roll = 'basic', bonnet = 'basic',
    wallrun = 'advanced', walljump = 'advanced', ledge = 'advanced', shimmy = 'advanced', wallgrab = 'advanced',
}
Parkour.TierPerk = { basic = 'pk_basics', advanced = 'pk_advanced' }

Parkour.Tuning = {
    ledgeDrainPerSec = 3.0,      -- stamina while hanging
    ledgeClimbCost   = 8,
    vaultMax         = 1.35,     -- metres: below this a thin obstacle is vaulted
    climbMax         = 2.4,      -- native climb height
    climbHighMax     = 3.2,      -- our own climb, raised by High reach
    hangMax          = 4.2,      -- a ledge up to this height can be grabbed (advanced)
    wallRunSeconds   = 0.9,
    wallRunSpeed     = 7.5,
    wallJumpPush     = 6.5,
    wallJumpLift     = 6.0,
    springHeelsMult  = 1.25,     -- Spring heels perk: wall jump push and lift multiplier
    slideSeconds     = 0.75,
    slideSpeed       = 9.0,
    shimmyStep       = 0.45,
}

-- Animations. GTA clips by default; the first entry whose dict and clip exist is used.
-- A custom pack goes in Parkour.CustomAnims: if the dict is streamed on the server, its clips are tried first.
Parkour.Anims = {
    climbHigh = { { dict = 'move_climb', clip = 'standclimbup_295_low' }, { dict = 'move_climb', clip = 'standclimbup_220_high' }, { dict = 'move_climb', clip = 'standclimbup_180_high' } },
    slide     = { { dict = 'missheistfbi3b_ig6_v2', clip = 'rubble_slide_gunman' } },
    roll      = { { dict = 'move_fall', clip = 'land_roll' }, { dict = 'move_strafe@roll', clip = 'combatroll_fwd_p1_00' } },
    wallrun   = { { dict = 'move_m@brave', clip = 'run' }, { dict = 'move_jump', clip = 'jump_launch_r' } },
    wallup    = { { dict = 'laddersbase', clip = 'climb_up' }, { dict = 'move_climb', clip = 'standclimbup_180_low' }, { dict = 'move_m@brave', clip = 'run' } },
    walljump  = { { dict = 'anim@arena@celeb@flat@solo@no_props@', clip = 'flip_a_player_a' }, { dict = 'move_jump', clip = 'jump_launch_l_to_skydive' } },
    ledge     = { { dict = 'missfam1_yachtbattleonyacht02_', clip = 'onboom_twohand_hang_idle' }, { dict = 'missfbi1', clip = 'ledge_loop' } },
}
-- "Parkour animations" pack by BoringNeptune (Mixamo-based, second pack by QwertNikol), gta5-mods.com/misc/parkour-animations.
-- Drop its .ycd files in bs_parkour/stream/; clips are used only when the dict streams in.
-- Checked 25 Nov 2026: NEITHER dict ships with this build. bs_parkour/stream holds only its README, and
-- neither name is a base game dict, so every clip below is unreachable today. optional = true is what
-- makes that safe: a pack whose dict does not exist is skipped whole and the move falls back to the stock
-- clips in Parkour.Anims above, all of which do exist. Nothing here needs to be installed for the moves
-- to work; installing the pack only replaces the stock clip. /pkcliptest lists these rows as
-- "optional pack not installed" rather than as faults, so the count cannot be misread again.
Parkour.CustomAnims = {
    { optional = true, dict = 'parkour_part_2@anim', clips = { climbHigh = 'ledge_jump_up', wallup = 'ledge_jump_up_power', wallrun = 'wallrun_right_side', ledge = 'ledge_idle', roll = 'diveroll_r' } },
    { optional = true, dict = 'parkour@anims', clips = { slide = 'slide', walljump = 'wall_flip', climbHigh = 'big_jump_01' } },
}

-- Parkour v3: vault, climb, high climb, car hood slide and auto step. Everyone can do the basic moves;
-- AdvancedMoves need parkour level >= advancedLevel or the advanced perk (pk_advanced). Server checks the same.
Parkour.Pk3 = {
    probeMs        = 50,     -- obstacle probe interval while on foot
    coyoteMs       = 150,    -- Space still triggers a move this long after the obstacle was last seen / the ground was left
    bufferMs       = 120,    -- Space pressed this early still triggers once the obstacle is seen
    jumpWindowMs   = 300,    -- a move can still take over this long into a normal jump (for the buffer)
    reachBase      = 1.0,    -- probe reach in metres, plus reachPerSpeed per m/s of speed, capped at reachMax
    reachPerSpeed  = 0.12,
    reachMax       = 1.9,
    -- Step up small obstacles without input. OFF since 28 Nov: the step plays no clip and moves the ped by
    -- script position (a 220 ms carry onto the top), which reads as a teleport. Off, a 0.3-0.5 m obstacle
    -- is GTA's: walk up it, or Space and the game's own jump climbs it. true brings the carry back.
    autoStep       = false,
    stepMin        = 0.30,   -- below this GTA steps on its own
    stepMax        = 0.50,
    stepMs         = 220,
    vaultDepth     = 1.0,    -- deepest obstacle vaulted over; deeper ones are climbed onto
    vaultMaxDrop   = 2.5,    -- deepest drop allowed on the far side of a vault
    vaultApex      = 0.35,   -- how high the body passes over the top
    bonnetMin      = 0.6,    -- car hood height band for the hood slide
    bonnetMax      = 1.25,
    bonnetDepth    = 3.2,
    bonnetApex     = 0.3,
    bonnetSide     = 'auto', -- 'auto', 'l' or 'r'
    confirmMs      = 250,    -- how long to wait for the clip to start before giving up (nothing moves before that)
    timeoutPadMs   = 600,    -- hard stop = clip length + this
    retries        = 1,      -- a clip dropped mid-move is restarted this many times, then the move finishes quickly
    firstPerson    = 'clip', -- 'clip' or 'native' (first person uses GTA's own climb)
    firstPersonAlign = false, -- turn the body to face the obstacle in first person (turns the camera too)
    useNative      = false,  -- safe mode: every obstacle move uses GTA's own climb
    -- Vault and climb use GTA's own climb task (TaskClimb): its clips are layered by the task with IK and
    -- play as a bare T-pose when started on their own. true = try our own clips first (only verified ones).
    ownVaultClimb  = false,
    poseCheckMs    = 160,    -- after a clip starts, wait this long and check the body is not in a T-pose
    -- GTA's own climb (TaskClimb). It is asked for nativeTries times, and if the climb never starts the
    -- task is cleared instead of being left on the ped (a held climb task with no clip is the T-pose).
    nativeTries    = 2,
    nativeStartMs  = 350,    -- how long each try waits for the climb to start
    nativeMaxMs    = 2200,   -- normal length of a native climb; past it the ped is only touched if it is stuck
    nativeHardMs   = 4000,   -- past this the climb is handed back with its task intact (never cleared)
    nativeTposeMs  = 250,    -- bind pose this long during a native climb = the task has no clip, drop it
    -- How a native vault/climb is started (vault and climb always are; high climb until it has a clip).
    -- 'jump' = Space is left to GTA's own jump, which climbs or vaults by itself exactly as the base game
    -- does, and the climb is then picked up for XP. 'task' = Space is taken and TaskClimb is given.
    nativeSpace    = 'jump',
    -- TaskClimb (the move key, or nativeSpace 'task') is only given this close to the face, in metres.
    -- The probe reads obstacles up to ~2 m out; a climb tasked from there is the suspected "teleport onto

    nativeFireDist = 1.1,
    nativeHoldMs   = 600,    -- the move key pressed farther out waits this long for the ped to get in reach
    -- A climb GTA starts itself within adoptMs of a parkour obstacle read counts as the move (XP, stamina).
    adoptNative    = true,
    adoptMs        = 600,
    -- Stairs and ramps are the engine's job: a riser read as a climbable face is what caused the T-pose
    -- on stairs. The ground ahead is sampled, and a steady rise past the top means no parkour move here.
    Stairs = {
        enabled         = true,
        probes          = 4,     -- how many floor samples ahead
        probeStep       = 0.35,  -- metres between samples
        probeUp         = 2.2,   -- sample ray starts this high above the feet
        probeDown       = 0.6,   -- and ends this far below them
        minUp           = 0.55,  -- floor normal must be at least this upright to count as a tread
        maxRisePerProbe = 0.45,  -- a bigger jump between samples is a real ledge, not a step
        maxDip          = 0.05,  -- a drop bigger than this means it is not a staircase going up
        minGain         = 0.04,  -- a sample this much higher than the last counts as rising
        minRisingProbes = 2,     -- samples that must rise before it is called a staircase
        continueAbove   = 0.10,  -- and it must still be climbing this far above the top the face rays found
    },
    -- Step: the auto step plays no clip, it carries the ped. If that loses the engine's locomotion the
    -- step is dropped at once and the ped walks up the obstacle instead.
    stepRepair     = true,
    stepPoseMs     = 80,     -- how far into the step the pose is first checked
    -- Last-resort watchdog: a ped with no animation on it is put back under the engine's control.
    -- It runs all the time, because an obstacle move can hand the ped back and leave it stuck after.
    Guard = {
        enabled       = true,
        sampleMs      = 50,      -- how often it looks during a move (and afterMoveMs after one)
        tposeMs       = 400,     -- bind pose this long during a move = rescue
        afterMoveMs   = 3000,    -- a move is still watched closely this long after it ends
        alwaysOn      = true,    -- keep sweeping outside moves (an obstacle T-pose shows up there)
        idleSampleMs  = 250,
        idleTposeMs   = 700,     -- bind pose this long outside a move = rescue
        -- A skeleton that does not move at all also means nothing is playing, but a held frame is
        -- legitimate for a moment, so this test waits longer and is skipped during emotes / prone / seats.
        frozenTest    = true,
        frozenWindowMs = 300,    -- gap between the two skeleton samples
        frozenTol     = 0.004,   -- metres a hand must move between samples to count as animating
        frozenMs      = 700,     -- still skeleton this long during a move = rescue
        idleFrozenMs  = 1600,
        cooldownMs    = 1500,    -- shortest gap between two rescues
        notify        = true,    -- tell the player control was restored
        -- In the air a cleared task is a bind pose itself, so a short ragdoll is used instead.
        ragdollRescue = true,
        ragdollMs     = 700,
        airHeight     = 1.2,     -- metres above ground from which the ragdoll rescue is used
    },
    -- Clips verified to animate the whole body when played on their own, 'dict/clip' = flag
    -- (a TaskPlayAnim flag number, or 'adv' for TaskPlayAnimAdvanced). Only these are used by the high climb
    -- and the hood slide; without any, those moves use GTA's own climb. Fill from /pkcliptest <dict> <clip>.
    Standalone     = {
    },
    -- Startup animation report, console only (F8), printed once, delayMs after the resource starts.
    -- Every dict an enabled move can ask for is requested with a timeout; anything that does not arrive is
    -- printed with the moves that own it, then any move that has nothing left to play. No gameplay effect.
    StartupCheck   = {
        enabled     = true,
        -- Long enough that the player has spawned and the game is past its own streaming: asking for a
        -- dict mid-load reports a failure that is not real. The report never fills the move resolver's
        -- cache, so a pessimistic answer here cannot switch a move off either way.
        delayMs     = 15000,
        timeoutMs   = 5000,   -- a dict that has not loaded by then counts as failed
        quietWhenOk = false,  -- true = print nothing when every dict loaded
    },
    advancedLevel  = 3,
    AdvancedMoves  = { climbHigh = true, walljump = true, wallrun = true, ledge = true, shimmy = true, wallgrab = true },

    -- Every clip below is a base game clip checked against the GTA animation dump. A list is tried in order;
    -- a move whose list has nothing that loads refuses to start (it never hands the ped to GTA's climb task).
    -- Movement: the catch and the wall run are physics (velocity), the climb up is the clip's own root motion,
    -- the hang holds the body still. Shimmy is the one place the script slides the held body along the edge.
    Ledge = {
        -- Shape of the hang (metres, from the ped origin, which sits about 1 m above the feet)
        hangDrop      = 1.05,   -- origin this far below the top of the ledge while hanging (hands on the edge)
        hangOff       = 0.34,   -- and this far out from the face
        reach         = 0.95,   -- how far ahead the face may be when grabbing from the air
        airMinUp      = 0.45,   -- a ledge top this far above the origin, up to airMaxUp, can be grabbed in the air
        airMaxUp      = 1.55,
        -- The origin must hang at least this far above the ground (1.6 = feet about 0.6 m up). Lower than that
        -- it is a wall GTA's own climb handles, so no hang is offered there.
        groundClear   = 1.6,
        airMinMs      = 150,    -- no catch in the first moments of a jump (that Space press is GTA's)
        standDepth    = 0.45,   -- standing spot looked for this far behind the edge (climb up needs it)
        catchTol      = 0.30,   -- the catch fails if the body ends further than this from the hang spot
        glideMs       = 220,    -- time to reach the hang spot from the air
        glideMaxSpeed = 7.0,    -- m/s cap while gliding to it
        dropPush      = 1.2,    -- let go: pushed this fast away from the wall
        hangMaxSeconds = 30,    -- longest hang (0 = no limit). Stamina usually decides first.
        xpHoldMs      = 1500,   -- a hang held this long pays the ledge XP even if you let go
        -- Input: Space or W climbs up, S / Ctrl / the move key let go, A / D shimmy
        grabOnSpace   = true,   -- Space in the air grabs a ledge at hand height
        grabOnMoveKey = true,   -- the move key in the air grabs it too (before the landing roll press)
        autoGrab      = false,  -- grab a ledge at hand height while falling past it, no key
        -- Climb up from the hang
        climbFlag     = 1538,   -- 2 hold + 512 no collision + 1024 anim drives the body (root motion)
        climbPadMs    = 500,
        assist        = true,   -- the clip rose less than a quarter of the way by assistAt: finish by physics
        assistAt      = 0.45,
        -- Shimmy
        shimmySpeed   = 0.85,   -- m/s (Cat balance doubles it)
        shimmyProbe   = 0.25,   -- the edge is read again every this many metres
        sideRoom      = 0.30,   -- a wall this close beside the body stops the shimmy (inside corner)
        maxStepZ      = 0.25,   -- the edge may rise or fall this much between reads
        maxTurnDeg    = 35,     -- and turn this much (outside corners stop)
        shimmyXpEvery = 1.0,    -- metres of shimmy per XP report
        -- Wall grab (Space at a wall too tall to climb)
        grabReach     = 1.7,
        grabMs        = 520,    -- the run up the wall takes this long
        grabWindowMs  = 350,    -- Space must have been pressed this recently when the jump starts
        grabMinSpeed  = 2.5,    -- arrive at least jogging
        -- Wall run (move key, or Space with wallRunOnJump, in a sprint jump beside a wall)
        wallRunReach  = 1.1,    -- side wall at most this far
        wallRunParallel = 0.5,  -- |forward . wall normal| below this = running along it
        wallRunLift   = 2.6,    -- vertical speed at the start, falling to wallRunEndVz
        wallRunEndVz  = -1.6,
        wallRunStick  = 0.6,    -- small push into the wall
        wallRunOnJump = false,  -- true = a sprint jump beside a wall starts the run with no move key
        wallRunMinMs  = 350,    -- a run shorter than this pays no XP
        -- Clips. { dict, clip, flag } - flag overrides the default for that slot.
        hangClips     = {
            { dict = 'missfam1_yachtbattleonyacht02_', clip = 'onboom_twohand_hang_idle', flag = 1 },
            { dict = 'missfam1_yachtbattleonyacht02_', clip = 'onboom_hangloop_j', flag = 1 },
            { dict = 'laddersbase', clip = 'base_left_hand_up', flag = 1 },
        },
        shimmyClips   = {
            { dict = 'missfam1_yachtbattleonyacht02_', clip = 'onboom_shufflealong_thug', flag = 1 },
            { dict = 'missfam1_yachtbattleonyacht02_', clip = 'onboom_twohand_hang_idle', flag = 1 },
        },
        climbClips    = {
            { dict = 'laddersbase', clip = 'get_off_top_back_stand_left_hand' },
            { dict = 'missfbi1', clip = 'ledge_climbout' },
        },
        runUpClips    = {
            { dict = 'laddersbase', clip = 'climb_up', flag = 1 },
        },
        wallRunClips  = {
            { dict = 'move_m@brave', clip = 'run', flag = 1 },
            { dict = 'move_jump', clip = 'jump_launch_r', flag = 1 },
        },
    },
    -- Base game clips (move_climb). The first one that exists is used.
    VaultClips = {
        run   = { { dict = 'move_climb', clip = 'standvault_80' }, { dict = 'move_climb', clip = 'standvault_20' } },
        stand = { { dict = 'move_climb', clip = 'standvault_80' }, { dict = 'move_climb', clip = 'standvaultclose_20' } },
    },
    -- Climbs by height label; the band closest to the obstacle height is used. run = arriving above 3 m/s.
    ClimbBands = {
        { label = 0.8,  run = { 'runclimbup_80', 'runclimbup_80_low' },             stand = { 'standclimbup_80', 'standclimbup_80_low' } },
        { label = 1.4,  run = { 'runclimbup_140_high', 'runclimbup_140_low' },      stand = { 'standclimbup_140_high', 'standclimbup_140_low' } },
        { label = 1.8,  run = { 'runclimbup_180_high', 'runclimbup_180_low' },      stand = { 'standclimbup_180_high', 'standclimbup_180_low' } },
        { label = 2.2,  run = { 'runclimbup_220', 'runclimbup_220_high' },          stand = { 'standclimbup_220', 'standclimbup_220_high' } },
        { label = 2.95, run = { 'runclimbup_295_low' },                             stand = { 'standclimbup_295_low' } },
    },
    -- Car hood slide: in, slide, out, played in order
    BonnetClips = {
        l = { 'bonnet_slide_l_in', 'bonnet_slide_l_slide', 'bonnet_slide_l_out' },
        r = { 'bonnet_slide_r_in', 'bonnet_slide_r_slide', 'bonnet_slide_r_out' },
    },
}

-- Measured clip offsets, keyed 'dict/clip'. Fill with /pkmeasure <dict> <clip> (prints a ready line to F8).
-- fwd / up / right = metres the clip moves the body, dur = seconds, upEnd = phase where the rise is done,
-- curve = { {fwd, up}, ... } at every 10% of the clip. Without an entry the move uses a default path.
Parkour.ClipOffsets = {
}

-- Trainers. Basic ones stand in each faction safezone; advanced ones are hidden, no blip.
-- z is a hint: the ped is snapped to the ground when the area streams in.
Parkour.Trainers = {
    { id = 'mil_basic', tier = 'basic', label = 'Sergeant Okafor', model = 's_m_y_marine_03', x = 1752.0, y = 3268.0, z = 41.2, h = 105.0, chains = { 'pk_first_steps', 'pk_rooftops' }, blip = true },
    { id = 'reb_basic', tier = 'basic', label = 'Dash',            model = 'a_m_y_runner_01', x = 1024.0, y = -311.0, z = 66.9, h = 180.0, chains = { 'pk_first_steps', 'pk_rooftops' }, blip = true },
    { id = 'civ_basic', tier = 'basic', label = 'Coach Marlow',    model = 'a_f_y_runner_01', x = -257.0, y = -2041.0, z = 27.0, h = 230.0, chains = { 'pk_first_steps', 'pk_rooftops' }, blip = true },
    { id = 'bik_basic', tier = 'basic', label = 'Skids',           model = 'a_m_y_motox_01',  x = 966.0,  y = -198.0, z = 72.1, h = 150.0, chains = { 'pk_first_steps', 'pk_rooftops' }, blip = true },
    { id = 'adv_vinewood', tier = 'advanced', label = 'The Sign Keeper', model = 'a_m_y_hippy_01',   x = 726.0,  y = 1196.0,  z = 326.0, h = 170.0, chains = { 'pk_ghost_line' } },
    { id = 'adv_docks',    tier = 'advanced', label = 'Crane',           model = 'a_m_m_hillbilly_02', x = 1090.0, y = -3020.0, z = 5.9,   h = 90.0,  chains = { 'pk_ghost_line' } },
    { id = 'adv_chiliad',  tier = 'advanced', label = 'Old Wren',        model = 'a_f_m_tramp_01',   x = 452.0,  y = 5566.0,  z = 781.2, h = 90.0,  chains = { 'pk_ghost_line' } },
}
Parkour.TrainerRange = 6.0

-- Trials, in the same shape as bs_operations chains: ordered steps and a reward paid on claim (Mission Log).
-- Step types: move (kind, count), escape (count), goto (x, y, z, radius, minZ)
-- A move step must name a move that is switched on and implemented (shared/sh_moves.lua). If not, the trial
-- is closed ("not available on this server") and the console names the trial and the move.
Parkour.Chains = {
    pk_first_steps = {
        tier = 'basic', needsPerk = 'pk_basics', cooldownHours = 0, once = true,
        steps = {
            { type = 'move', kind = 'vault', count = 3 },
            { type = 'move', kind = 'climb', count = 2 },
            { type = 'move', kind = 'slide', count = 2 },
        },
        reward = { skillXp = 250, xp = 150, money = 100 },
    },
    pk_rooftops = {
        tier = 'basic', needsPerk = 'pk_basics', requires = 'pk_first_steps', cooldownHours = 0, once = true,
        steps = {
            { type = 'move', kind = 'climbHigh', count = 2 },
            { type = 'move', kind = 'roll', count = 2 },
            { type = 'escape', count = 1 },
        },
        reward = { skillXp = 500, xp = 300, money = 250 },
    },
    pk_ghost_line = {
        tier = 'advanced', needsPerk = 'pk_advanced', requires = 'pk_rooftops', cooldownHours = 24,
        -- Until 2 Dec 2026 this asked for wall runs and ledge hangs, which v3 cannot do, so nobody could finish it.
        steps = {
            { type = 'move', kind = 'walljump', count = 4 },
            { type = 'move', kind = 'climbHigh', count = 3 },
            { type = 'move', kind = 'vault', count = 4 },
            { type = 'move', kind = 'slide', count = 3 },
            { type = 'move', kind = 'roll', count = 2 },
            { type = 'escape', count = 2 },
        },
        reward = { skillXp = 900, xp = 600, money = 500, items = { { item = 'water_bottle', amount = 2 }, { item = 'bandage', amount = 2 } } },
    },
}
