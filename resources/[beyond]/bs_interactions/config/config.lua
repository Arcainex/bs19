-- BeyondSurvival - bs_interactions config.

Interactions = {}

Interactions.Settings = {
    -- Hold to aim (LALT). Releasing without a pick selects nothing.
    targetKey        = 19,
    -- Confirm the highlighted option.
    interactKey      = 38,          -- E
    -- How far the ray reaches.
    maxDistance      = 3.2,
    -- Raycast shape flags: peds, vehicles, objects, world, foliage.
    traceFlags       = 4294967295,

    -- Nothing through walls: every proximity fallback checks line of sight to the candidate before
    -- offering it. false = distance only (anything in reach, wall or not).
    requireLineOfSight = true,
    -- Flags for HasEntityClearLosToEntity: 1 map + 16 objects.
    losEntityFlags   = 17,
    -- Flags for the confirming head probe: map geometry only, so a prop in the way is not a wall.
    losFlags         = 1,
    -- How far short of the target the head probe stops, so a prop flush against a surface it is
    -- standing on still counts. Keep it well under the thickness of a wall.
    losPullback      = 0.1,
    -- The head probe aims at the nearest point of the target's bounding box, not at its origin.
    -- A bin's origin sits at its base, so the probe used to run down to the floor and could miss
    -- the wall it had to cross; the nearest face is the thing the player is reaching for.
    losNearestSurface = true,
    -- Below this (m) from the head to that nearest face, nothing is in between and the probe is
    -- skipped. This used to be 0.6 m, which is wider than a GTA interior wall: a bin flush
    -- against the far side of one sat inside the bypass and was offered through it (Sandy Shores
    -- sheriff's office, release row 142).
    losTouching      = 0.08,
    -- A probe that does not resolve (status other than 2) counts as clear. false = counts as
    -- blocked, which is stricter but can swallow legitimate targets on a bad frame.
    losFailOpen      = true,

    -- Zone interactions (a sphere in the world, e.g. a furniture search point) are resolved on
    -- distance from the player, with no entity to test, so they were the one path a wall never
    -- stopped. The probe runs to the zone centre and only counts as blocked when it stops short
    -- of the sphere: a hit inside the sphere is the furniture itself, not a wall.
    requireZoneLineOfSight = true,
    zoneSightMargin  = 0.35,

    -- Debug overlay reach: separate from `maxDistance` (3.2m, interaction reach) so the overlay can inspect any
    debugDistance    = 250.0,
    -- Milliseconds between rays while aiming. 0 = every frame (smoothest).
    scanInterval     = 50,

    -- Fallback search numbers: the camera ray is one of four ways the dot finds a target

    -- Milliseconds between refreshes of the entity pool snapshot for the proximity fallback.
    poolInterval     = 250,

    -- Downward fan of probes cast from the player when the camera ray finds nothing usable.
    probeStartHeight = 0.35,        -- chest, relative to the ped's root
    probeDrop        = 0.95,        -- how far the far end sits below the start
    probeSpread      = 0.5,         -- left/right offset of the outer probes

    -- Extra ray length beyond the player's reach, so a hit just past maxDistance is still measured.
    camPadding       = 1.0,

    -- The dot itself.
    dotSize          = 6,           -- px
    dotIdleAlpha     = 0.35,
    dotActiveAlpha   = 1.0,
    -- Grow the dot into a ring when something is targetable.
    ringSize         = 26,

    -- Outline the entity under the dot.
    useOutline       = true,
    -- Vehicles look broken with the native outline (thick blob through the cabin), so they are skipped
    outlineVehicles  = false,
    outline          = { r = 200, g = 118, b = 58, a = 190 },

    -- Do not target while these are true.
    blockInVehicle   = false,

    -- The ALT dot is disabled while a firearm is aimed or fired.
    blockWhileAiming = true,
    blockWhenDead    = true,
    blockWhenCuffed  = true,
}

-- How interactions are offered.
--   'both'    : a thing with exactly one available option shows a "[E] Label" prompt when you look at it within reach;
--               things with several options keep the ALT menu.
--   'prompts' : everything is look-and-press; several options open the menu on the key press.
--   'alt'     : ALT dot only.
Interactions.promptMode = 'both'

Interactions.Prompt = {
    -- Milliseconds between look checks while no prompt is on screen.
    scanInterval  = 200,
    -- Shown in the key box; the key itself is Settings.interactKey.
    keyLabel      = 'E',
    -- A menu opened from a prompt closes by itself after this long (ms). Backspace closes it sooner.
    menuTimeout   = 8000,
    -- Players can turn prompts off for themselves (/lookprompts); this is the value for a new player.
    playerDefault = true,

    -- Where the prompt sits. 'screen' keeps it where it has always been, one line near the bottom
    -- centre. 'world' pins it to the thing you are looking at, so it rides above the object and moves
    -- with it. Both read the same prompt, only the placement differs. (F1)
    anchor        = 'screen',
    -- 'world' only: metres above the top of the object the prompt floats.
    worldLift     = 0.12,
    -- 'world' only: the prompt stops being drawn past this distance, in metres, even if the look ray
    -- still reaches. Keeps a prompt from sitting on a speck at the end of a street.
    worldMaxDist  = 12.0,
}

-- Options are matched against what the ray hit; the first matching group is shown and every entry is re-validated on the server.
-- model: name or list of names | entityType: 'ped'|'vehicle'|'object'
-- zone: { coords = vector3, radius = number }
-- canInteract(entity, distance, data) to boolean (client pre-filter)
-- event / serverEvent: fired on pick (server gets the entity net id)
-- item: required item | job/class: required character class
Interactions.Options = {}

--- Registers options at runtime:
--- exports.bs_interactions:AddModel({ 'prop_bin_01a' }, { ... })
Interactions.Models = {}
Interactions.Zones  = {}
