-- bs_inventory - loose rounds and magazines, built from bs_weapons/config/config_magazines.lua
-- Change calibres, bullet types, capacities and prices there, not here.
-- The items always exist; they only do something while Weapons.Magazines.enabled is on.

do
    local M = Weapons and Weapons.MagSystem
    if M then
        local function add(id, def)
            if Items.Definitions[id] == nil then Items.Definitions[id] = def end
        end

        for cal, c in pairs(M.calibres) do
            for _, kind in ipairs(c.types) do
                local b = M.bullets[kind]
                if b then
                    add(Mags.RoundItem(cal, kind), {
                        label = ('%s %s'):format(c.label, b.label),
                        category = 'ammo', weight = c.weight or 0.02, w = 1, h = 1,
                        stack = c.stack or 60, usable = false,
                        value = math.max(1, math.floor((c.price or 1) * (b.price or 1) + 0.5)),
                        data = { round = { cal = cal, type = kind } },
                    })
                end
            end
        end

        for _, f in ipairs(M.families) do
            add(f.item, {
                label = f.label, category = 'ammo', weight = f.weight or 0.2,
                w = f.w or 1, h = f.h or 1, stack = 1, usable = true, value = f.value or 50,
                data = { magazine = { family = f.id, cal = f.cal, cap = f.cap } },
            })
        end
    end
end
