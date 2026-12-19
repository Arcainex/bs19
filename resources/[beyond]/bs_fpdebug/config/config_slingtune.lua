-- bs_fpdebug - /slingtune: the live tuner for the gun slung on your back. Staff only, debug only.
--
-- Nothing here runs until the command is used, and the command itself can do nothing unless
-- Weapons.OnBody.enabled is true in bs_weapons: the props it nudges do not exist otherwise, and that
-- switch ships off. So the tuner is inert on a normal server without anyone having to turn it off.

FPDebug = FPDebug or {}

FPDebug.SlingTune = {
    command = 'slingtune',

    -- Nudge sizes. Coarse finds the ballpark, fine does the last centimetre.
    step = {
        coarse = { pos = 0.010, rot = 5.0 },
        fine   = { pos = 0.002, rot = 1.0 },
    },

    -- The axis self-test shifts the gun by this much along one local axis at a time and measures which
    -- way it really went. Big enough to read clearly, small enough that nothing clips through the ped.
    probeDelta  = 0.10,
    probeWaitMs = 60,    -- let the attach settle before the prop's world position is read back

    -- Bones the attach can be cycled through: the spine chain for a long gun, the thighs for the
    -- pistol case. The list may be reordered or extended freely.
    bones = { 'SKEL_Spine3', 'SKEL_Spine2', 'SKEL_Spine1', 'SKEL_Spine0', 'SKEL_R_Thigh', 'SKEL_L_Thigh' },

    -- Keys, as defaults only: once bound, FiveM remembers a rebind from the pause menu. Every one of
    -- these does nothing at all while the tuner is closed. The numpad was picked because no framework

    keys = {
        up    = 'NUMPAD8',   -- selected value up
        down  = 'NUMPAD2',   -- selected value down
        prev  = 'NUMPAD4',   -- previous axis
        next  = 'NUMPAD6',   -- next axis
        step  = 'NUMPAD7',   -- coarse / fine
        bone  = 'NUMPAD9',   -- cycle the attach bone
        reset = 'NUMPAD1',   -- back to the configured values
        print = 'NUMPAD3',   -- print the paste-ready fragment
        test  = 'NUMPAD5',   -- axis self-test
        exit  = 'NUMPAD0',   -- leave the tuner
    },

    -- The panel. Hard left and low, so in third person it never sits over your own back, which is the
    -- one part of the screen you are looking at while you tune.
    panel = {
        x     = 0.012,
        y     = 0.520,
        w     = 0.330,
        lineH = 0.021,
        bg    = { 0, 0, 0, 160 },
    },
}
