-- bs_weapons - condition, jams and cleaning.
-- Condition runs 100 (new) down to 0 (ruined) and lives on the weapon item itself, so two rifles in the
-- same bag wear separately and a gun keeps its condition when it is dropped, traded or looted.
-- Nothing in cl_handling.lua or sv_handling.lua runs while enabled is false.

Weapons = Weapons or {}

Weapons.Handling = {
    enabled = false,

    -- Wear
    wearPerShot    = 0.05,     -- condition lost per round fired
    suppressorWear = 1.25,     -- a suppressor fouls the action faster
    dirtyAt        = 55.0,     -- at or below this the gun counts as dirty
    dirtyWear      = 1.6,      -- and wears this much faster

    -- Jams. Nothing jams above jamAt. Below it the chance per shot climbs straight to jamChanceMax at 0.
    jamAt             = 70.0,
    jamChanceMax      = 0.05,
    jamGraceShots     = 3,     -- shots after drawing or clearing that never jam, so it is not instantly unusable

    -- Clearing a jam: tap, rack, lose the round that was in the chamber.
    -- There is no key of its own for this, and there should not be one: G fought with the vehicle
    -- control and bs_medical's self-bandage, and P is the pause menu. A jammed gun instead turns the
    -- SHIFT+R the player already uses for the magazine check into the jam wheel, which carries clear,
    -- inspect and field clean. See Weapons.JamMenu in client/cl_handling.lua.
    clearMs         = 1500,
    clearLosesRound = true,

    -- Cleaning it back up. cleanItem = nil means no item is needed; name an inventory item to require one.
    cleanCommand = 'bs_cleanweapon',
    cleanItem    = 'weapon_cleaning_kit',
    cleanTo      = 92.0,       -- a field clean never makes a gun new again
    cleanMs      = 8000,

    -- Reports are batched, never one per shot. The server ignores anything arriving faster than this.
    reportMs        = 4000,
    maxRoundsReport = 300,     -- a single report claiming more rounds than this is dropped

    -- Staff test commands, so a jam does not have to be earned with three hundred rounds.
    -- Both are permission checked: the bs.admin ace, or staff in bs_admin.
    jamCommand       = 'bs_jam',            -- client side: jam the gun in your hands now
    conditionCommand = 'bs_setcondition',   -- server side: /bs_setcondition <0-100> [playerId]

    -- Tried in order; the first dict that exists on this server is used. These are weapon clips, so the
    -- gun stays in the hands and posed while the action plays - the generic clips that used to sit here
    -- (a key-fob click, a clipboard idle) drove the arms with no weapon in the clip and the gun floated.
    -- An empty list means the action runs with no animation.
    anims = {
        { dict = 'weapons@rifle@lo@carbine_str', clip = 'reload_aim', flag = 48 },
        { dict = 'weapons@rifle@lo@pump_str', clip = 'reload_aim', flag = 48 },
        { dict = 'weapons@pistol@pistol_str', clip = 'reload_aim', flag = 48 },
    },
}
