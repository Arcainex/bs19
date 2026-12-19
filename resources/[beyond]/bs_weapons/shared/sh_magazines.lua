-- bs_weapons - magazine helpers shared by client, server and bs_inventory
-- A magazine's contents are a run list from the bottom up: { { t = 'fmj', n = 10 }, { t = 'hp', n = 2 } }.
-- The last run is the top of the magazine and is fed first.

Mags = {}

local M = Weapons.MagSystem

Mags.Rounds = {}     -- [item] = { cal = , type = }
Mags.MagItems = {}   -- [item] = family
Mags.Boxes = {}      -- [box item] = calibre

function Mags.RoundItem(cal, kind)
    return ('rnd_%s_%s'):format(cal, kind)
end

for cal, def in pairs(M.calibres) do
    for _, kind in ipairs(def.types) do
        Mags.Rounds[Mags.RoundItem(cal, kind)] = { cal = cal, type = kind }
    end
    if def.box then Mags.Boxes[def.box] = cal end
end

for _, family in ipairs(M.families) do
    Mags.MagItems[family.item] = family
    family.has = {}
    for _, weapon in ipairs(family.weapons) do family.has[weapon] = true end
end

function Mags.Internal(weapon)
    return M.internal[weapon] == true
end

function Mags.CalibreOf(weapon)
    local cal = M.weaponCalibre[weapon]
    if cal and M.calibres[cal] then return cal end
    local sizes = Weapons.Magazines and rawget(Weapons.Magazines, weapon)
    local box = type(sizes) == 'table' and sizes.ammo
    return box and Mags.Boxes[box] or nil
end

-- Families whose magazine goes into this weapon, config order. size = the weapon's own magazine size.
function Mags.FamiliesFor(weapon, size)
    local out = {}
    for _, family in ipairs(M.families) do
        if family.has[weapon] and (not size or family.cap <= size) then out[#out + 1] = family end
    end
    return out
end

function Mags.Count(list)
    local n = 0
    if type(list) == 'table' then
        for _, run in ipairs(list) do n = n + (tonumber(run.n) or 0) end
    end
    return n
end

function Mags.Top(list)
    local run = type(list) == 'table' and list[#list]
    return run and run.t or nil
end

function Mags.Push(list, kind, n)
    n = n or 1
    local run = list[#list]
    if run and run.t == kind then
        run.n = run.n + n
    else
        list[#list + 1] = { t = kind, n = n }
    end
    return list
end

-- Takes the top round off. Returns its type, or nil when the list is empty.
function Mags.Pop(list)
    local run = list[#list]
    if not run then return nil end
    run.n = run.n - 1
    if run.n <= 0 then list[#list] = nil end
    return run.t
end

-- A stored list made safe: known types only, whole positive counts, never above cap.
function Mags.Clean(list, cap)
    local out, total = {}, 0
    if type(list) ~= 'table' then return out end
    for _, run in ipairs(list) do
        local n = type(run) == 'table' and math.tointeger(tonumber(run.n)) or nil
        if n and n > 0 and M.bullets[run.t] then
            if cap then n = math.min(n, cap - total) end
            if n > 0 then
                Mags.Push(out, run.t, n)
                total = total + n
            end
        end
    end
    return out
end

-- Fill in words. Returns one of: full, more_half, half, less_half, almost_empty, empty.
function Mags.Estimate(n, cap)
    local e = M.estimate
    if n <= 0 then return 'empty' end
    if cap <= 0 or n >= cap then return 'full' end
    local f = n / cap
    if f > e.moreHalf then return 'more_half' end
    if f >= e.half then return 'half' end
    if f > e.lessHalf then return 'less_half' end
    return 'almost_empty'
end

function Mags.Bullet(kind)
    return M.bullets[kind]
end

function Mags.On()
    return M.enabled == true
end

-- True for a weapon the magazine system looks after: fed from a magazine item, or round by round from loose rounds.
-- Anything else (launchers, miniguns, weapons with no family) keeps the box system even while the switch is on.
function Mags.Managed(weapon)
    if type(weapon) ~= 'string' then return false end
    if Mags.Internal(weapon) then return Mags.CalibreOf(weapon) ~= nil end
    for _, family in ipairs(M.families) do
        if family.has[weapon] then return true end
    end
    return false
end
