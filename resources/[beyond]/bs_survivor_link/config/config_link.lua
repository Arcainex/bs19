SurvivorLink = {
    enabled=false,
    access='everyone', -- everyone, ace, admins
    ace='bs.survivorlink',
    range=180.0,
    commandRange=100.0,
    spawnCooldown=600,
    replacementCooldown=300,
    switchCooldown=3,
    allowTarget=true,
    allowTrade=true,
    showHud=true,
    followDistance=2.5,
    accuracy=30,
    defensiveStealth=0.1, -- walker sight and contact range multiplier for a defensive companion (1.0 = normal)
    avoidRange=25.0,
    -- While he is following you, a defensive companion only steps around walkers this close to HIM. avoidRange
    -- above still governs hold and hidden orders. Raise this and the avoidance owns him instead of the follow
    -- task, which is what made him trail along at a fixed speed instead of matching your pace.
    followAvoidRange=8.0,
    -- Under a hold order (hold here / guard / sit tight) he only answers threats this close to the spot he was
    -- told to hold, and never walks off it to reach one. 0 would make him ignore everything.
    holdEngageRange=8.0,
    -- Despawn / call back (F5 > Companion). Despawn keeps his health, gear and orders; call back brings the same
    -- survivor next to you. Refused while he is downed/grabbed or fighting walkers (see server/main.lua).
    despawnEnabled=true,
    despawnCooldown=30,         -- seconds between a despawn and a call back, either way
    despawnCombatSeconds=20,    -- no despawn this long after a walker hit him
    despawnWalkerRange=15.0,    -- no despawn while a live walker is this close to him or you (0 = no check)
    despawnKeepsSquad=true,     -- a despawned companion stays in your squad, like an offline member
    callbackRadius=6.0,         -- call back: he appears within this many metres of you (out of your view first) and walks in
    despawnFadeMs=1200,         -- despawn: he fades out this long before the body is removed (0 = removed at once)
    grabWindow=60, -- seconds to save a companion a walker has pinned (0 = he goes straight down) -- a defensive companion walks away from walkers inside this range
}
