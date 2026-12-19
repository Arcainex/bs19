-- bs_vehicles - scavenged parts and survival upgrades.
-- A layer on top of the wear model in config_vehicles.lua: the entries below turn the engine, tyres, radiator and battery
-- into things that can be pulled out of one car and bolted into another, add a fuel pump, and add bolt-on upgrades.
-- Vehicles.Parts stays the list of wearing parts; the keys added here sit beside that list and do not change it.
-- With enabled = false nothing in this file is read and vehicles behave as they did before.

Vehicles.Parts.enabled = false

-- Parts, upgrades and the condition readout open the vehicle dossier panel (html/vehicle.js).
-- true falls back to the old text list drawn on the screen, in case the panel misbehaves.
Vehicles.Parts.classicMenu = false

Vehicles.Parts.settings = {
    range          = 4.5,       -- metres from the vehicle to inspect, fit or remove
    cancelMove     = 1.5,       -- metres walked that abort a fit or removal
    -- A vehicle nobody has looked at yet gets its parts rolled once, the first time someone inspects or drives it.
    scavengeMin    = 25,
    scavengeMax    = 80,
    -- Roll the engine, tyres and radiator of unowned vehicles too (only ever downwards). false: only the fuel pump is rolled.
    scavengeCore   = true,
    newCondition   = 100,       -- condition of a part item that carries none (spawned, bought)
    reportInterval = 10000,     -- ms between the driver's distance reports
    wearInterval   = 30000,     -- ms between server wear passes
    maxSpeed       = 75.0,      -- m/s; distance reported beyond this is thrown away
}

-- Parts. `core` names the entry in the Vehicles.Parts list whose condition this part carries; wear per km and the
-- worn/failed behaviour of those (power floor, grip, tyre bursts, a cooking engine) stay in Vehicles.Parts and Vehicles.Effects.
-- A removed part reads 0 and counts as failed; a removed engine or fuel pump means the car does not run at all.
Vehicles.Parts.fittedOrder = { 'engine', 'battery', 'tyres', 'radiator', 'fuel_pump' }
Vehicles.Parts.fitted = {
    engine    = { core = 'engine',   item = 'car_engine',   time = 20000, removable = true, stallAt = 0 },
    -- The battery keeps its own rules (charge and capacity, sv_pumps): the item is the existing car battery.
    battery   = { core = 'battery',  item = 'battery',      time = 8000,  removable = true },
    tyres     = { core = 'tyres',    item = 'tyre_set',     time = 16000, removable = true },   -- a set of four
    radiator  = { core = 'radiator', item = 'car_radiator', time = 12000, removable = true },
    -- Not in the wear list: tracked here. Worn, it wastes fuel; at 0 or missing the engine gets none.
    fuel_pump = { item = 'fuel_pump', time = 10000, removable = true, wearPerKm = 0.35, warn = 45, fail = 10,
                  drainMax = 1.6 },    -- fuel use multiplier with the pump at its fail line
}

-- Upgrades. One of each per vehicle.
Vehicles.Parts.upgradeOrder = { 'armour_plates', 'ram_bar', 'roof_rack', 'aux_fuel_tank', 'lift_kit', 'offroad_wheels' }
Vehicles.Parts.upgrades = {
    -- Fraction of body and engine damage that still gets through.
    armour_plates  = { item = 'armour_plates',  time = 15000, removable = true, bodyDamage = 0.6, engineDamage = 0.6 },
    -- Fraction of damage that gets through when hitting something nose first.
    ram_bar        = { item = 'ram_bar',        time = 12000, removable = true, frontDamage = 0.5 },
    -- Extra boot slots and weight. Comes off only while the boot is empty.
    roof_rack      = { item = 'roof_rack',      time = 10000, removable = true, trunkSlots = 10, trunkWeight = 60.0 },
    -- Extra tank, as a fraction of the standard one. The gauge stays 0-100, so a full tank simply lasts longer.
    aux_fuel_tank  = { item = 'aux_fuel_tank',  time = 14000, removable = true, capacity = 0.5 },
    -- Metres the body sits higher.
    lift_kit       = { item = 'lift_kit',       time = 18000, removable = true, raise = 0.08 },
    -- GTA wheel category (4 = off-road) and the wheel within it.
    offroad_wheels = { item = 'offroad_wheels', time = 16000, removable = true, wheelType = 4, wheelIndex = 0 },
}

-- Running hot: only a radiator below `radiatorBelow` can overheat, and only when the engine is worked hard.
Vehicles.Parts.overheat = {
    enabled       = true,
    radiatorBelow = 50,     -- radiator condition under which heat builds
    hardRpm       = 0.75,   -- 0..1 revs above which heat builds
    heatPerSec    = 0.035,  -- at full revs with the radiator gone; scales down as the radiator gets better
    coolPerSec    = 0.03,
    warnAt        = 0.70,
    powerLossAt   = 0.85,
    powerFloor    = 0.55,   -- power multiplier just before it stalls
    stallMs       = 6000,   -- how long it stays dead after boiling over
}

-- Turbo lag: after lifting off, power comes back on a short ramp.
Vehicles.Parts.turbo = {
    enabled = true,
    models  = { 'sultan', 'sultanrs', 'kuruma', 'elegy2', 'jester', 'sandking', 'sandking2' },
    liftMs  = 600,      -- off the throttle this long before lag applies
    rampMs  = 1100,
    floor   = 0.65,     -- power multiplier at the start of the ramp
}
