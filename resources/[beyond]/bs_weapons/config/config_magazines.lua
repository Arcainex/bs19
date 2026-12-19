-- bs_weapons - magazines as items, calibres and bullet types
-- Also loaded by bs_inventory, which builds the round and magazine items from it.

Weapons = Weapons or {}

Weapons.MagSystem = {
    -- Master switch, read as Weapons.Magazines.enabled.
    -- false = the box-of-rounds ammo system, exactly as before.
    enabled = false,

    -- No round count while the system is on (weapon wheel, vanilla counter).
    hideCounter = true,

    -- Magazine tooltip in the bag: true = exact count, false = an estimate in words.
    exactInBag = true,

    -- First draw of a gun after the switch goes on: its saved rounds become a loaded standard magazine.
    migrateLegacy = true,

    chamber = {
        -- A chambered round stays in the gun on a reload (+1).
        enabled = true,
        -- Extra time (ms) to chamber a round after reloading an empty gun.
        emptyTime = 700,
    },

    reload = {
        -- Double-tap R: the old magazine is dropped on the ground instead of stowed.
        fastEnabled = true,
        -- Window (ms) for the second tap. Also the delay before a single tap reloads.
        doubleTap = 260,
        -- Extra time (ms) a normal reload costs for stowing the old magazine.
        stowTime = 600,
    },

    packing = {
        -- ms per round pushed into a magazine, and per round stripped out of it.
        roundTime = 450,
        unloadRoundTime = 200,
        -- Moving further than this (m) or taking damage cancels the job.
        moveTolerance = 0.8,
        cancelOnDamage = true,
        -- INPUT_VEH_DUCK (X) cancels.
        cancelControl = 73,
        -- The server refuses rounds arriving faster than roundTime * minInterval.
        minInterval = 0.7,
        -- First clip that exists is used.
        anims = {
            { dict = 'mp_arresting', clip = 'a_uncuff', flag = 49 },
            { dict = 'anim@heists@ornate_bank@grab_cash_heels', clip = 'grab', flag = 49 },
        },
    },

    -- Magazine fill in words: fraction of capacity above which each wording is used.
    estimate = { moreHalf = 0.6, half = 0.4, lessHalf = 0.15 },

    -- Bullet types. damage = multiplier on weapon damage, penetration = share of armour ignored (0-1),
    -- price = multiplier on the calibre's base price.
    bullets = {
        fmj       = { label = 'FMJ',             damage = 1.00, penetration = 0.25, price = 1.0 },
        hp        = { label = 'hollow point',    damage = 1.25, penetration = 0.05, price = 1.5 },
        ap        = { label = 'armour piercing', damage = 0.90, penetration = 0.75, price = 2.5 },
        tracer    = { label = 'tracer',          damage = 1.00, penetration = 0.25, price = 1.2 },
        buck      = { label = 'buckshot',        damage = 1.00, penetration = 0.10, price = 1.0 },
        slug      = { label = 'slug',            damage = 1.30, penetration = 0.40, price = 1.6 },
        flechette = { label = 'flechette',       damage = 0.85, penetration = 0.70, price = 2.2 },
    },

    -- Calibres. box = the existing ammo box that unpacks into loose rounds of the first type.
    -- price = base price of one round, weight = kg per round, stack = rounds per stack.
    calibres = {
        ['9mm']   = { label = '9mm',      box = 'ammo_pistol',  price = 1, weight = 0.012, stack = 60, types = { 'fmj', 'hp', 'ap', 'tracer' } },
        ['44']    = { label = '.44',      box = 'ammo_magnum',  price = 2, weight = 0.020, stack = 40, types = { 'fmj', 'hp', 'ap' } },
        ['12g']   = { label = '12 gauge', box = 'ammo_shotgun', price = 2, weight = 0.045, stack = 40, types = { 'buck', 'slug', 'flechette' } },
        ['rifle'] = { label = 'rifle',    box = 'ammo_rifle',   price = 2, weight = 0.016, stack = 60, types = { 'fmj', 'hp', 'ap', 'tracer' } },
    },

    -- Weapon -> calibre. A weapon not listed takes the calibre whose box is its Weapons.Magazines[..].ammo.
    weaponCalibre = {
        -- WEAPON_PISTOL50 = '44',
    },

    -- Weapons loaded round by round from loose rounds (cylinders, tubes, barrels). They take no magazine item.
    internal = {
        WEAPON_REVOLVER = true, WEAPON_REVOLVER_MK2 = true,
        WEAPON_PUMPSHOTGUN = true, WEAPON_PUMPSHOTGUN_MK2 = true, WEAPON_SAWNOFFSHOTGUN = true,
        WEAPON_BULLPUPSHOTGUN = true, WEAPON_DBSHOTGUN = true, WEAPON_MUSKET = true,
    },

    -- Magazine families, in order: the first one a weapon takes is its standard magazine.
    -- A magazine fits when the weapon is listed and cap is not above the weapon's own magazine size
    -- (Weapons.Magazines, extended mag part included), so the long ones need the extended mag part fitted.
    families = {
        { id = 'pistol',         item = 'mag_pistol',         label = 'Pistol magazine',          cal = '9mm', cap = 12, w = 1, h = 1, weight = 0.10, value = 40,
          weapons = { 'WEAPON_PISTOL', 'WEAPON_COMBATPISTOL', 'WEAPON_PISTOL_MK2', 'WEAPON_MACHINEPISTOL' } },
        { id = 'pistol_ext',     item = 'mag_pistol_ext',     label = 'Extended pistol magazine', cal = '9mm', cap = 16, w = 1, h = 1, weight = 0.14, value = 90,
          weapons = { 'WEAPON_PISTOL', 'WEAPON_COMBATPISTOL', 'WEAPON_PISTOL_MK2', 'WEAPON_MACHINEPISTOL' } },
        { id = 'pistol_compact', item = 'mag_pistol_compact', label = 'Compact pistol magazine',  cal = '9mm', cap = 6,  w = 1, h = 1, weight = 0.07, value = 30,
          weapons = { 'WEAPON_SNSPISTOL', 'WEAPON_SNSPISTOL_MK2', 'WEAPON_VINTAGEPISTOL' } },
        { id = 'pistol_heavy',   item = 'mag_pistol_heavy',   label = 'Heavy pistol magazine',    cal = '9mm', cap = 18, w = 1, h = 1, weight = 0.13, value = 60,
          weapons = { 'WEAPON_APPISTOL', 'WEAPON_HEAVYPISTOL' } },
        { id = 'pistol50',       item = 'mag_pistol50',       label = '.50 pistol magazine',      cal = '44',  cap = 9,  w = 1, h = 1, weight = 0.15, value = 70,
          weapons = { 'WEAPON_PISTOL50' } },
        { id = 'smg_short',      item = 'mag_smg_short',      label = 'Short SMG magazine',       cal = '9mm', cap = 16, w = 1, h = 1, weight = 0.12, value = 50,
          weapons = { 'WEAPON_MICROSMG' } },
        { id = 'smg',            item = 'mag_smg',            label = 'SMG magazine',             cal = '9mm', cap = 30, w = 1, h = 2, weight = 0.18, value = 80,
          weapons = { 'WEAPON_SMG', 'WEAPON_SMG_MK2', 'WEAPON_ASSAULTSMG', 'WEAPON_COMBATPDW', 'WEAPON_GUSENBERG' } },
        { id = 'rifle',          item = 'mag_rifle',          label = 'Rifle magazine',           cal = 'rifle', cap = 30, w = 1, h = 2, weight = 0.20, value = 110,
          weapons = { 'WEAPON_ASSAULTRIFLE', 'WEAPON_CARBINERIFLE', 'WEAPON_ADVANCEDRIFLE', 'WEAPON_SPECIALCARBINE', 'WEAPON_BULLPUPRIFLE',
                      'WEAPON_COMPACTRIFLE', 'WEAPON_MILITARYRIFLE', 'WEAPON_ASSAULTRIFLE_MK2', 'WEAPON_CARBINERIFLE_MK2',
                      'WEAPON_SPECIALCARBINE_MK2', 'WEAPON_BULLPUPRIFLE_MK2' } },
        { id = 'rifle_ext',      item = 'mag_rifle_ext',      label = 'Extended rifle magazine',  cal = 'rifle', cap = 45, w = 1, h = 2, weight = 0.28, value = 240,
          weapons = { 'WEAPON_ASSAULTRIFLE', 'WEAPON_CARBINERIFLE', 'WEAPON_ADVANCEDRIFLE', 'WEAPON_SPECIALCARBINE', 'WEAPON_BULLPUPRIFLE',
                      'WEAPON_COMPACTRIFLE', 'WEAPON_MILITARYRIFLE', 'WEAPON_ASSAULTRIFLE_MK2', 'WEAPON_CARBINERIFLE_MK2',
                      'WEAPON_SPECIALCARBINE_MK2', 'WEAPON_BULLPUPRIFLE_MK2' } },
        { id = 'dmr',            item = 'mag_dmr',            label = 'Marksman magazine',        cal = 'rifle', cap = 8,  w = 1, h = 1, weight = 0.16, value = 120,
          weapons = { 'WEAPON_MARKSMANRIFLE', 'WEAPON_MARKSMANRIFLE_MK2', 'WEAPON_SNIPERRIFLE' } },
        { id = 'sniper_heavy',   item = 'mag_sniper_heavy',   label = 'Heavy sniper magazine',    cal = 'rifle', cap = 6,  w = 1, h = 2, weight = 0.35, value = 200,
          weapons = { 'WEAPON_HEAVYSNIPER', 'WEAPON_HEAVYSNIPER_MK2' } },
        { id = 'lmg',            item = 'mag_lmg',            label = 'Machine gun box',          cal = 'rifle', cap = 54, w = 2, h = 2, weight = 0.90, value = 320,
          weapons = { 'WEAPON_MG', 'WEAPON_COMBATMG', 'WEAPON_COMBATMG_MK2' } },
        { id = 'shotgun',        item = 'mag_shotgun',        label = 'Shotgun magazine',         cal = '12g', cap = 6,  w = 1, h = 2, weight = 0.25, value = 130,
          weapons = { 'WEAPON_ASSAULTSHOTGUN', 'WEAPON_HEAVYSHOTGUN' } },
    },
}

-- Weapons.Magazines stays the per-weapon size table; only the key 'enabled' is routed to the switch above,
-- so loops over the table never see it.
if Weapons.Magazines then
    setmetatable(Weapons.Magazines, {
        __index = function(_, key)
            if key == 'enabled' then return Weapons.MagSystem.enabled end
            return nil
        end,
        __newindex = function(t, key, value)
            if key == 'enabled' then
                Weapons.MagSystem.enabled = value == true
            else
                rawset(t, key, value)
            end
        end,
    })
end
