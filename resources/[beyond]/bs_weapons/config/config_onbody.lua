-- bs_weapons - guns you are carrying but not holding are drawn on the body: a long gun across the back,
-- a pistol on the thigh. Every gun the ped actually has shows, including one given by staff with no
-- inventory item behind it; maxPerPed caps it, and the hotbar decides who wins a body slot first.
-- Each machine draws local objects from a replicated list of weapons and appearance data.
-- Enabled in the private build so the new placement can be checked in game.
--
-- AttachEntityToEntity takes offsets in the named bone's local space. A back slot on Spine2
-- cannot reuse numbers tuned for Spine3. The baseline below follows the reference resource's
-- Spine2 long-gun mount and must be checked on both MP models and with a backpack equipped.
--
-- The last centimetre still has to be seen in game. /bs_onbody_tune (staff) nudges the live offsets
-- and `print` dumps a perGroup table ready to paste back over the one below. The SlingGet /
-- SlingPreview / SlingClasses exports in client/cl_onbody.lua do the same thing for an external tuner.

Weapons = Weapons or {}

Weapons.OnBody = {
    enabled = true,

    range      = 30.0,   -- metres: other players further out get no props
    refreshMs  = 700,    -- how often the carried list is worked out again
    maxPerPed  = 2,      -- a back and a hip, never a walking armoury

    -- Staff tuner. /bs_onbody_tune nudges the live offsets and prints a perGroup table to paste here.
    tuneCommand = 'bs_onbody_tune',
    tuneStep    = 0.01,  -- metres per nudge
    tuneStepRot = 5.0,   -- degrees per nudge

    -- A worn backpack occupies the upper back, which is exactly where a slung rifle wants to be.
    -- bs_inventory knows: its GetBackpackAppearance export answers 'none' / 'off' / 'on' for the
    -- local player, and we put that answer on the same state bag as the gun list so every machine
    -- can place other players' guns the same way. While this is off nothing changes and the gun
    -- sits at the no-pack offsets whether a pack is worn or not.
    pack = {
        enabled = true,
        -- Which slots care. A pistol on the thigh is nowhere near the pack.
        slots = { back = true },
        -- Added to pos when a pack is worn AND visible. x pushes the gun further out so it rides on
        -- top of the pack instead of inside it; y lifts it slightly because the pack is thickest low.
        add    = { x = 0.06, y = 0.02, z = 0.0 },
        -- Added to rot. Left at zero: the pack changes how far out the gun sits, not its angle.
        rotAdd = { x = 0.0, y = 0.0, z = 0.0 },
    },

    -- Where each weapon group hangs. bone is a bone name; pos and rot are metres and degrees,
    -- in the bone's own space.
    -- A slot's own bone/pos/rot is the default for its groups; perGroup refines one group, and
    -- overrides below refine one weapon. Later wins, field by field.
    slots = {
        back = {
            -- Baseline adapted from fivem-wl/future-world weapon-on-back; tune in game.
            bone = 'SKEL_Spine2',
            pos  = { x = 0.20, y = -0.12, z = -0.08 },
            rot  = { x = 0.0, y = -20.0, z = 180.0 },
            groups = { 'GROUP_RIFLE', 'GROUP_SMG', 'GROUP_SHOTGUN', 'GROUP_SNIPER', 'GROUP_MG', 'GROUP_HEAVY' },
            perGroup = {
                GROUP_RIFLE   = { pos = { x = 0.20, y = -0.12, z = -0.08 }, rot = { x = 0.0, y = -20.0, z = 180.0 } },
                GROUP_SMG     = { pos = { x = 0.20, y = -0.12, z = -0.08 }, rot = { x = 0.0, y = -20.0, z = 180.0 } },
                GROUP_SHOTGUN = { pos = { x = 0.20, y = -0.12, z = -0.08 }, rot = { x = 0.0, y = -20.0, z = 180.0 } },
                GROUP_SNIPER  = { pos = { x = 0.20, y = -0.12, z = -0.08 }, rot = { x = 0.0, y = -20.0, z = 180.0 } },
                GROUP_MG      = { pos = { x = 0.20, y = -0.12, z = -0.08 }, rot = { x = 0.0, y = -20.0, z = 180.0 } },
                GROUP_HEAVY   = { pos = { x = 0.20, y = -0.12, z = -0.08 }, rot = { x = 0.0, y = -20.0, z = 180.0 } },
            },
        },
        hip = {
            -- Untouched: the pistol on the thigh was never reported wrong, and on the thigh bone the
            -- published numbers mean what they say - y = 0.10 is 10 cm down the thigh, which is where
            -- a holster sits.
            bone = 'SKEL_R_Thigh',
            pos  = { x = -0.01, y = 0.10, z = 0.07 },
            rot  = { x = -115.0, y = 0.0, z = 0.0 },
            groups = { 'GROUP_PISTOL', 'GROUP_STUNGUN' },
            perGroup = {
                GROUP_PISTOL  = { pos = { x = -0.01, y = 0.10, z = 0.07 }, rot = { x = -115.0, y = 0.0, z = 0.0 } },
                GROUP_STUNGUN = { pos = { x = -0.01, y = 0.10, z = 0.07 }, rot = { x = -115.0, y = 0.0, z = 0.0 } },
            },
        },
        -- Defaults for a melee weapon on the back, ready but unused: GROUP_MELEE is in `hide` below,
        -- so nothing is drawn until it is taken out of that list. A bat or a machete is shorter than a
        -- rifle, so it sits lower and more upright than a sling.
        melee = {
            bone = 'SKEL_Spine3',
            pos  = { x = 0.13, y = -0.08, z = 0.06 },
            rot  = { x = 0.0, y = 175.0, z = 10.0 },
            groups = { 'GROUP_MELEE' },
            perGroup = {
                GROUP_MELEE = { pos = { x = 0.13, y = -0.08, z = 0.06 }, rot = { x = 0.0, y = 175.0, z = 10.0 } },
            },
        },
    },

    -- Per weapon tweaks, keyed by weapon name. Any of slot, bone, pos or rot may be given.
    overrides = {
        -- A sawn-off is too short to read as a back gun; prior art hides it rather than slinging it.
        ['WEAPON_SAWNOFFSHOTGUN'] = { slot = 'hip', pos = { x = -0.02, y = 0.10, z = 0.09 }, rot = { x = -115.0, y = 0.0, z = 0.0 } },
    },

    -- Groups that never show on the body whatever is in the hotbar.
    hide = { 'GROUP_MELEE', 'GROUP_THROWN', 'GROUP_PETROLCAN', 'GROUP_FIREEXTINGUISHER' },
}
