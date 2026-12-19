-- bs_k9 - the dog. Everything tunable lives here; the (F1) rows are also in bs_config/shared/schema.lua.
-- The whole feature is off by default. Turn K9.enabled on in F1 > K9 Companion to test it.

K9 = {}

K9.enabled = false                 -- (F1) master switch. Off: no strays, no dogs, the F5 slice is hidden

-- Adoption -----------------------------------------------------------------------------------------
K9.Adopt = {
    item          = 'cooked_meat', -- (F1) what a stray will take from you. Consumed on adoption
    amount        = 1,
    feedTime      = 4000,          -- ms kneeling beside the stray before it trusts you
    range         = 4.0,           -- metres between you and the stray spot the server accepts
    requireSafezone = true,        -- (F1) you must be inside a safezone (bs_zombies InSafeZone) to adopt
    strayChance   = 0.6,           -- (F1) chance a stray spot has a dog in it, rolled every strayRollMinutes
    strayRollMinutes = 20,         -- (F1) how often the stray spots are rolled again
    streamRange   = 80.0,          -- strays are local peds, made only on clients this close to the spot
    deathCooldown = 1800,          -- (F1) seconds after a dog dies before that character can adopt again
}

-- Dogs the strays are drawn from. Each model names the animation set it uses (see K9.AnimSets).
-- All four are base-game models; cl_probe.lua (/k9probe) reports IsModelInCdimage for each one.
K9.Models = {
    { model = 'a_c_shepherd',   anims = 'rottweiler', label = 'k9.breed_shepherd' },
    { model = 'a_c_rottweiler', anims = 'rottweiler', label = 'k9.breed_rottweiler' },
    { model = 'a_c_husky',      anims = 'rottweiler', label = 'k9.breed_husky' },
    { model = 'a_c_retriever',  anims = 'retriever',  label = 'k9.breed_retriever' },
}

-- Names a newly adopted dog gets at random. Plain names, they are not translated.
K9.Names = { 'Rex', 'Max', 'Scout', 'Ranger', 'Ash', 'Bandit', 'Ghost', 'Rusty', 'Dusty', 'Blue', 'Diesel', 'Moose' }

-- Where strays turn up. `zone` is an id from Zones.Safe / Zones.FactionSafe (bs_zombies/config/config_zones.lua)
-- and `offset` is metres from that zone's centre, so a spot follows its zone if the zone moves. `coords` instead
-- of zone+offset pins a spot in the world. Height is snapped to the ground on the client.
K9.StraySpots = {
    { id = 'paleto',    zone = 'paleto',    offset = vector3(14.0, -9.0, 0.0) },
    { id = 'military',  zone = 'military',  offset = vector3(-18.0, 12.0, 0.0) },
    { id = 'civilians', zone = 'civilians', offset = vector3(12.0, 16.0, 0.0) },
    { id = 'bikers',    zone = 'bikers',    offset = vector3(-14.0, -10.0, 0.0) },
    { id = 'rebels',    zone = 'rebels',    offset = vector3(-10.0, 4.0, 0.0) },
}

-- Following ----------------------------------------------------------------------------------------
K9.Follow = {
    back       = 1.6,              -- metres behind you
    side       = 1.1,              -- metres to the side
    catchup    = 9.0,              -- past this it sprints to catch up
    settle     = 900,              -- ms between re-paths at the same pace
    paceGap    = 350,              -- ms between re-paths when your pace changed
    teleport   = 90.0,             -- (F1) further than this on foot and it is brought to you (lost on the navmesh)
    leash      = 160.0,            -- (F1) further than this and it goes home by itself (auto-dismiss, recall later)
    recallCooldown = 30,           -- (F1) seconds between recalls
    autoRecall = true,             -- a dog that was out when you logged off comes back when you spawn
}

-- Alert bark: walkers and other players near you, the ones you cannot see first.
K9.Alert = {
    enabled     = true,            -- (F1)
    range       = 28.0,            -- (F1) metres around YOU that the dog watches
    interval    = 1200,            -- ms between scans
    cooldown    = 9,               -- (F1) seconds between two barks
    sameTarget  = 25,              -- seconds before the same walker or player can set it off again
    onlyUnseen  = true,            -- (F1) ignore threats that are in front of you and on screen
    viewAngle   = 65.0,            -- degrees either side of the camera that count as "in view"
    walkers     = true,
    players     = true,            -- (F1) bark at other players
    ignoreSquad = true,            -- not at your own squad (bs_factions bsSquad state bag)
    cue         = true,            -- (F1) the short "behind you" notification
    cueMs       = 2600,
}

-- Tracking wounded wildlife (bs_jobs animals carry the bsAnimal state bag).
K9.Track = {
    enabled     = true,            -- (F1)
    range       = 180.0,           -- (F1) gives up on an animal further than this from you
    timeout     = 120,             -- (F1) seconds after your last hit before it loses the scent
    minDistance = 12.0,            -- the animal must have got at least this far away to be worth tracking
    lead        = 14.0,            -- it runs ahead at most this far, then waits for you
    found       = 6.0,             -- this close to the animal and it stops and points
}

-- Sniffing out hidden caches (server/sv_caches.lua).
K9.Sniff = {
    enabled       = true,          -- (F1)
    range         = 35.0,          -- (F1) metres from the DOG the server searches
    interval      = 6000,          -- ms between sniffs while the dog follows you on foot
    revealMinutes = 20,            -- a revealed cache stays marked for you this long
    respawnMinutes = 45,           -- (F1) after it is first opened, the cache refills this much later
    playerCooldownMinutes = 90,    -- (F1) the same character cannot have the same cache revealed again for this long
    openTime      = 6000,          -- ms digging it out
    openRange     = 2.5,           -- metres from the cache to open it
    size          = 12,            -- container slots
    maxWeight     = 40.0,
    markerRange   = 30.0,          -- the ground marker is drawn this close
}

-- Hidden caches. Invisible until a dog finds one. `loot` is a bs_economy loot table id, rolled on the server when the
-- cache is first opened (bs_economy:RollLoot). This is a starter set in ruined neighbourhoods: heights are rough and the
-- client snaps the marker to the ground; the server only compares flat distance plus a loose height window.
-- /k9cachehere (admin) prints your current position as a ready line for this table.
K9.Caches = {
    { id = 'sandy_1',     coords = vector3(1905.0, 3725.0, 32.8),  loot = 'home' },
    { id = 'sandy_2',     coords = vector3(1777.0, 3790.0, 34.0),  loot = 'urban' },
    { id = 'stab_city',   coords = vector3(62.0, 3705.0, 39.8),    loot = 'rural' },
    { id = 'harmony',     coords = vector3(590.0, 2740.0, 42.0),   loot = 'rural' },
    { id = 'grapeseed',   coords = vector3(2440.0, 4975.0, 46.0),  loot = 'rural' },
    { id = 'paleto_1',    coords = vector3(-365.0, 6290.0, 30.0),  loot = 'home' },
    { id = 'paleto_2',    coords = vector3(-120.0, 6440.0, 31.4),  loot = 'urban' },
    { id = 'mirror_park', coords = vector3(1260.0, -580.0, 69.0),  loot = 'home' },
    { id = 'grove',       coords = vector3(-50.0, -1820.0, 26.5),  loot = 'home' },
    { id = 'davis',       coords = vector3(90.0, -1950.0, 20.8),   loot = 'urban' },
    { id = 'rancho',      coords = vector3(430.0, -1790.0, 28.5),  loot = 'urban' },
    { id = 'chamberlain', coords = vector3(-140.0, -1600.0, 34.5), loot = 'home' },
}
K9.CacheHeightWindow = 8.0         -- metres of height difference the server tolerates

-- Health and death. One rule: a dog brought down stays down for `downSeconds`, a medkit used on it in that window puts
-- it back on its feet; if nobody does, it dies, and that character can adopt a new stray after Adopt.deathCooldown.
-- Logging off or dismissing is refused while it is down; disconnecting with it down counts as the dog dying.
K9.Health = {
    max          = 300,            -- (F1)
    downAt       = 100,            -- at or below this it goes down (GTA peds are finished at 100, so 200 points to lose)
    reviveHealth = 160,            -- health it gets back up with
    downSeconds  = 120,            -- (F1)
    reviveItem   = 'medkit',
    reviveTime   = 8000,           -- ms kneeling beside it
    reviveRange  = 3.0,
    -- Walkers do not hunt the dog (that would be a bs_zombies change). A walker standing on top of it does hurt it:
    biteRange    = 1.5,            -- (F1) metres from the dog
    biteDamage   = 18,             -- (F1) per walker per bite
    biteInterval = 1500,           -- ms between two bites from the same walker
}


K9.AnimSets = {
    rottweiler = {
        bark      = { dict = 'creatures@rottweiler@amb@world_dog_barking@idle_a', clip = 'idle_a' },
        sitEnter  = { dict = 'creatures@rottweiler@amb@world_dog_sitting@enter',  clip = 'enter' },
        sit       = { dict = 'creatures@rottweiler@amb@world_dog_sitting@base',   clip = 'base' },
        sitExit   = { dict = 'creatures@rottweiler@amb@world_dog_sitting@exit',   clip = 'exit' },
        pointLow  = { dict = 'creatures@rottweiler@indication@',                  clip = 'indicate_low' },
        pointAhead= { dict = 'creatures@rottweiler@indication@',                  clip = 'indicate_ahead' },
    },
    retriever = {
        bark      = { dict = 'creatures@retriever@amb@world_dog_barking@idle_a',  clip = 'idle_a' },
        sitEnter  = { dict = 'creatures@retriever@amb@world_dog_sitting@enter',   clip = 'enter' },
        sit       = { dict = 'creatures@retriever@amb@world_dog_sitting@base',    clip = 'base' },
        sitExit   = { dict = 'creatures@retriever@amb@world_dog_sitting@exit',    clip = 'exit' },
        -- The retriever has no indication dict in the dump; it barks instead of pointing.
        pointLow  = { dict = 'creatures@retriever@amb@world_dog_barking@idle_a',  clip = 'idle_b' },
        pointAhead= { dict = 'creatures@retriever@amb@world_dog_barking@idle_a',  clip = 'idle_b' },
    },
}

-- PlayAnimalVocalization(ped, animalType, speech). animalType from the native's own enum: 2 = AUD_ANIMAL_DOG,
-- 3 = AUD_ANIMAL_DOG_ROTTWEILER. The speech name is not in any dump we have offline: /k9probe bark plays it.
K9.Vocal = { speech = 'BARK', types = { a_c_rottweiler = 3 }, default = 2 }

-- Helpers --------------------------------------------------------------------------------------------

function K9.ModelEntry(model)
    for _, m in ipairs(K9.Models) do if m.model == model then return m end end
    return K9.Models[1]
end

-- Zones comes from @bs_zombies/config/config_zones.lua (see fxmanifest); rawget so a missing include is just nil.
local function zoneById(id)
    local Z = rawget(_G, 'Zones')
    for _, z in ipairs((Z and Z.Safe) or {}) do if z.id == id then return z end end
    for _, z in ipairs((Z and Z.FactionSafe) or {}) do if z.id == id then return z end end
end

-- World position of a stray spot, or nil when its zone is missing.
function K9.SpotCoords(spot)
    if spot.coords then return spot.coords end
    local z = zoneById(spot.zone)
    if not z or not z.coords then return nil end
    local o = spot.offset or vector3(0.0, 0.0, 0.0)
    return vector3(z.coords.x + o.x, z.coords.y + o.y, z.coords.z + o.z)
end

function K9.SpotById(id)
    for _, s in ipairs(K9.StraySpots) do if s.id == id then return s end end
end

function K9.CacheById(id)
    for _, c in ipairs(K9.Caches) do if c.id == id then return c end end
end
