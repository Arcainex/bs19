-- bs_zombies - networked zombies: one OneSync ped per walker, created by the server and seen identically by all players
-- 'legacy' = each client builds local copies (cl_sync spawn()), kept for rollback

Zombies = Zombies or {}

Zombies.Mode = Zombies.Mode or 'networked'

-- One mode for server and clients
do
    local function valid(m) return m == 'networked' or m == 'networked_plus' or m == 'legacy' end
    if IsDuplicityVersion() then
        if GetResourceState('bs_config') == 'started' then
            local ok, p = pcall(function() return exports.bs_config:GetPayload() end)
            local mine = ok and type(p) == 'table' and p.bs_zombies
            if type(mine) == 'table' and valid(mine['Zombies.Mode']) then
                Zombies.Mode = mine['Zombies.Mode']
            end
        end
    else
        local ok, gm = pcall(function() return GlobalState.bsZombieMode end)
        if ok and valid(gm) then Zombies.Mode = gm end
    end
    if not valid(Zombies.Mode) then Zombies.Mode = 'networked' end
end

Zombies.Net = {
    -- Promotion: registry record to networked ped
    promoteRadius   = 260.0,
                              -- Beyond ~250m a remote client sees a low-LOD clone that catches up by running.
    demoteHysteresis = 60.0,  -- Ped removed when nobody is within radius + this.
    demoteGraceMs   = 10000,
    spawnPerTick    = 4,      -- Max server CreatePed calls per tick.
    tickMs          = 500,    -- Promotion / sync pass interval.
    cullingRadius   = 0.0,

    -- Caps
    baseCap         = 30,     -- networked walkers with one player online
    perPlayerCap    = 18,     -- added per additional online player
    hardCap         = 160,    -- never more than this, whatever else says
    perPlayerNear   = 34,     -- max networked walkers within promoteRadius of one player

    -- Server performance: measured frame time (GetGameTimer delta of a Wait(0) loop)
    perfBudgetMs    = 70.0,   -- average server frame above this scales the cap down
    perfMinFactor   = 0.35,   -- the cap never scales below this fraction

    -- Whole-server entity monitor (GetAllPeds + GetAllObjects + GetAllVehicles)
    entitySoft      = 1400,   -- above this the cap shrinks linearly
    entityHard      = 1900,   -- down to zero here; at or above it the farthest walkers are shed
    shedPerTick     = 6,      -- walkers removed per tick while over a limit

    -- Per-client FPS guard (clients report FPS every fpsReportMs)
    fpsReportMs     = 5000,
    fpsGood         = 45,     -- at or above: full perPlayerNear around this player
    fpsLow          = 25,     -- at or below: perPlayerNear * lowFpsFactor
    lowFpsFactor    = 0.5,

    -- Lifetime
    corpseSeconds   = 300,
    -- After a server kill the ped's owner must confirm it died. Unconfirmed after deathConfirmMs: every client
    -- is told to kill or drop it; still unconfirmed deathReplaceMs later: the entity is deleted.
    deathConfirmMs  = 1500,
    deathReplaceMs  = 2500,
    corpseRetention = {
        minSeconds = 45,
        lootedSeconds = 60,
        lootedMinSeconds = 15,
        poolSoft = 128,
        poolHard = 215,       -- keep headroom below the 256-ped client pool
        playersAtMinimum = 32,
    },
    orphanSweepMs   = 10000,  -- sweep for bsZombie peds the registry does not know
    replaceOnUnexpectedDelete = false, -- unused: a walker whose ped vanished is removed, never re-created under the same id

    -- Background simulation density while networked. Sim.population.target is multiplied by this at load.
    simDensityScale = 0.35,

    corpseCap       = 96,     -- quiet-server ceiling; local pool pressure clears bodies sooner
    grabMaxMs       = 1500,   -- the server ends every grab after this, whatever any client says

    -- Server-side chase target (sv_net_target.lua)
    target = {
        enabled          = true,
        tickMs           = 300,
        switchMargin     = 2.0,    -- a new target must be this many metres closer to steal the chase
        graceMs          = 1500,   -- keep a target this long after it stops qualifying
        nolosMs          = 2000,
        -- A hit only reveals the shooter if they are close enough to be seen anyway
        -- Beyond this, a suppressed shot from cover stays unknown. Loud shots still draw walkers through noise.
        damageChaseRange = 50.0,
    },

    -- Shedding under load (sv_net.lua)
    -- The cap must move by more than capHysteresis before walkers are shed, and the entity hard limit sheds at most once per entity census
    capHysteresis   = 4,

    -- Never shed a walker a player is looking at (cl_net.lua reports it, sv_net.lua skips it)
    -- The server has no camera: without these reports the shed only knows distance, and the farthest walker
    -- inside a 260 m radius is very often one in plain view down a street or from a roof.
    visReport       = true,    -- false goes back to distance-only shedding
    visReportMs     = 1000,    -- how often each client names the walkers on its screen
    visReportRange  = 400.0,   -- walkers further than this are not reported, whatever the frustum says
    visReportMax    = 160,     -- most ids in one report (and most the server reads from one)
    visGraceMs      = 2500,    -- a reported walker counts as visible this long (must exceed visReportMs)
    shedDeferMaxMs  = 20000,   -- longest a shed can be held off for being visible; then it goes anyway
    visIgnoreOnHardLimit = true, -- at the whole-server entity hard limit, shed regardless of who is watching

    debug           = false,  -- verbose server log lines
}

-- Applied once at load, networked mode only. Needs config_sim.lua loaded first (fxmanifest order).
if (Zombies.Mode == 'networked' or Zombies.Mode == 'networked_plus') and Sim and Sim.population then
    local k = tonumber(Zombies.Net.simDensityScale) or 1.0
    if k > 0 and k ~= 1.0 then
        if type(Sim.population.target) == 'number' then
            Sim.population.target = math.max(1000, math.floor(Sim.population.target * k))
        end
        if type(Sim.population.maxCellBaseline) == 'number' then
            Sim.population.maxCellBaseline = math.max(4, math.floor(Sim.population.maxCellBaseline * k + 0.5))
        end
    end
end

-- Networked+ uses an opt-in weighted population. Empty regions means anywhere.
Zombies.Archetypes = {
    { id='drunk_walker', label='Drunk walker', models={}, gait='move_m@drunk@verydrunk', speed='walk', weight=100, regions={} },
}
