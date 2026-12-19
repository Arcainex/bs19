-- bs_weapons - magazines as items, server side
-- The rounds of a drawn gun live on its weapon item:
--   metadata.mag     = { item = 'mag_pistol' | false, cap = 12, rounds = run list }
--   metadata.chamber = bullet type of the chambered round, or nil
-- A magazine item carries metadata.rounds (same run list, see shared/sh_magazines.lua).
-- Nothing here runs while Weapons.Magazines.enabled is false.

local M = Weapons.MagSystem

local LastPack   = {}   -- [src] = GetGameTimer() of the last packed round
local LastAction = {}   -- [src] = GetGameTimer() of the last reload / unload
local ReloadedAt = {}   -- [src] = { [weapon] = GetGameTimer() }, reports are ignored shortly after a swap

local REPORT_QUIET = 2000   -- ms a round report is ignored after a reload (it may still carry the old count)
local ACTION_GAP   = 900    -- ms between two reloads or unloads

local function on()
    return Mags.On()
end

local function managed(weapon)
    return on() and Mags.Managed(weapon)
end

local function inv()
    return exports.bs_inventory
end

local function sizeOf(weapon, meta)
    return Weapons.MagSizeFor(weapon, meta and meta.attachments) or 0
end

local function firstType(cal)
    local c = M.calibres[cal]
    return c and c.types[1] or nil
end

local function loaded(meta)
    return Mags.Count(meta.mag.rounds) + (meta.chamber and 1 or 0)
end

-- Writes the magazine state back: onto the weapon item, or onto the itemless record for a gun that
-- has no item behind it (admin-given, legacy save). sv_main decides which.
local function save(src, weapon, slot, item, meta)
    return Weapons.SaveState(src, weapon, slot, item, meta)
end

-- First look at a gun after the switch went on: its saved rounds become a loaded standard magazine.
local function seed(src, weapon, meta)
    local size = sizeOf(weapon, meta)
    local legacy = 0
    if M.migrateLegacy and Weapons.LegacyAmmo then
        legacy = math.floor(tonumber(Weapons.LegacyAmmo.get(src, weapon)) or 0)
    end

    local mag
    if Mags.Internal(weapon) then
        local kind = firstType(Mags.CalibreOf(weapon))
        mag = { item = false, cap = size, rounds = {} }
        if kind and legacy > 0 then Mags.Push(mag.rounds, kind, math.min(legacy, size)) end
    else
        local family = Mags.FamiliesFor(weapon, size)[1] or Mags.FamiliesFor(weapon)[1]
        local kind = family and firstType(family.cal)
        if family and kind and legacy > 0 then
            mag = { item = family.item, cap = family.cap, rounds = {} }
            Mags.Push(mag.rounds, kind, math.min(legacy, family.cap))
        else
            mag = { item = false, cap = 0, rounds = {} }
        end
    end

    if legacy > 0 and Weapons.LegacyAmmo then Weapons.LegacyAmmo.set(src, weapon, 0) end
    return mag
end

-- The weapon state this player means, with its magazine made safe. nil when the weapon is not ours to
-- handle. A gun the player is holding with no item behind it gets an itemless record (see sv_main).
local function gun(src, weapon)
    if type(weapon) ~= 'string' or #weapon > 48 or not managed(weapon) then return nil end
    local slot, item, meta = Weapons.State(src, weapon, true)
    if not slot or type(meta) ~= 'table' then return nil end

    local dirty = false
    if type(meta.mag) ~= 'table' then
        meta.mag = seed(src, weapon, meta)
        meta.chamber = nil
        dirty = true
    end

    local mag = meta.mag
    if Mags.Internal(weapon) then
        mag.item, mag.cap = false, sizeOf(weapon, meta)
    else
        local family = mag.item and Mags.MagItems[mag.item]
        if family then mag.cap = family.cap else mag.item, mag.cap, mag.rounds = false, 0, {} end
    end
    mag.rounds = Mags.Clean(mag.rounds, mag.cap)
    if meta.chamber ~= nil and not M.bullets[meta.chamber] then meta.chamber = nil; dirty = true end
    if not meta.chamber and #mag.rounds > 0 then
        meta.chamber = Mags.Pop(mag.rounds)
        dirty = true
    end

    if dirty then save(src, weapon, slot, item, meta) end
    return slot, item, meta
end

-- One shot: the chambered round leaves and the next one comes up from the magazine.
local function fire(meta)
    if meta.chamber then
        meta.chamber = Mags.Pop(meta.mag.rounds)
    else
        Mags.Pop(meta.mag.rounds)
    end
end

-- Brings the stored state down to what the client says is left. Never up. Returns true when something changed.
local function sync(meta, reported)
    local total = loaded(meta)
    reported = math.max(0, math.floor(tonumber(reported) or total))
    if reported >= total then return false end
    for _ = 1, total - reported do fire(meta) end
    return true
end

-- What the client may know: the total, the capacity, and the feed order (chamber first, then the magazine top down).
local function view(weapon, meta)
    local runs = {}
    if meta.chamber then runs[1] = { t = meta.chamber, n = 1 } end
    local list = meta.mag.rounds
    for i = #list, 1, -1 do
        local last = runs[#runs]
        if last and last.t == list[i].t then
            last.n = last.n + list[i].n
        else
            runs[#runs + 1] = { t = list[i].t, n = list[i].n }
        end
    end
    return {
        total = loaded(meta),
        cap = meta.mag.cap,
        has = (meta.mag.item and true) or Mags.Internal(weapon),
        internal = Mags.Internal(weapon),
        runs = runs,
    }
end

local function holding(src, weapon)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    return (GetSelectedPedWeapon(ped) & 0xFFFFFFFF) == (GetHashKey(weapon) & 0xFFFFFFFF)
end

local function tooSoon(book, src, gap)
    local now = GetGameTimer()
    if book[src] and now - book[src] < gap then return true end
    book[src] = now
    return false
end

local function fail(src, key)
    return { ok = false, error = Lp(src, key) }
end

local function dropAtFeet(src, item, metadata)
    local ok, done = pcall(function() return inv():DropAtFeet(src, item, 1, metadata) end)
    return ok and done == true
end

local function giveQuiet(src, item, amount, metadata)
    return inv():GiveItem(src, item, amount, metadata, { pickup = false }) == true
end

-- Hooks used by sv_main.lua

-- Round report from the client. Returns true when the magazine system took it.
function Weapons.MagReport(src, weapon, rounds)
    if not managed(weapon) then return false end
    local quiet = ReloadedAt[src] and ReloadedAt[src][weapon]
    if quiet and GetGameTimer() - quiet < REPORT_QUIET then return true end

    local slot, item, meta = gun(src, weapon)
    if not slot then return true end

    local total = loaded(meta)
    if rounds > total then
        -- The ped holds more than the item does: the item wins.
        TriggerClientEvent('bs:weapons:magSet', src, weapon, view(weapon, meta))
    elseif sync(meta, rounds) then
        save(src, weapon, slot, item, meta)
    end
    return true
end

-- Rounds in the gun (magazine + chamber), or nil when the box system owns this weapon.
function Weapons.MagAmmo(src, weapon)
    if not managed(weapon) then return nil end
    local slot, _, meta = gun(src, weapon)
    if not slot then return nil end
    return loaded(meta)
end

function Weapons.MagState(src, weapon)
    if not managed(weapon) then return nil end
    local slot, _, meta = gun(src, weapon)
    if not slot then return nil end
    return view(weapon, meta)
end

exports('MagazinesEnabled', function() return on() end)
exports('MagManaged', function(weapon) return managed(weapon) end)

BSB.RegisterCallback('weapons:mag:state', function(src, weapon)
    if not on() then return { ok = false } end
    local state = Weapons.MagState(src, weapon)
    if not state then return { ok = false } end
    return { ok = true, view = state }
end)

-- Reload

-- Tubes, cylinders and barrels: topped up from loose rounds, first bullet type that is in the bag first.
local function reloadInternal(src, weapon, slot, item, meta)
    local cal = Mags.CalibreOf(weapon)
    local def = cal and M.calibres[cal]
    if not def then return fail(src, 'wp.mg_no_loose') end

    local need = sizeOf(weapon, meta) - loaded(meta)
    if need <= 0 then return fail(src, 'wp.already_loaded') end

    local taken = 0
    for _, kind in ipairs(def.types) do
        if need <= 0 then break end
        local name = Mags.RoundItem(cal, kind)
        local take = math.min(need, tonumber(inv():CountItem(src, name)) or 0)
        if take > 0 and inv():RemoveItem(src, name, take, true) then
            Mags.Push(meta.mag.rounds, kind, take)
            need, taken = need - take, taken + take
        end
    end
    if taken == 0 then return fail(src, 'wp.mg_no_loose') end

    local empty = meta.chamber == nil
    if empty then meta.chamber = Mags.Pop(meta.mag.rounds) end
    save(src, weapon, slot, item, meta)
    return { ok = true, view = view(weapon, meta), empty = empty, loaded = taken }
end

local function reloadMagazine(src, weapon, slot, item, meta, fast)
    local size = sizeOf(weapon, meta)

    -- The fullest magazine in the bag that goes into this gun.
    local best
    for _, family in ipairs(Mags.FamiliesFor(weapon, size)) do
        local okList, list = pcall(function() return inv():ItemMetaList(src, family.item) end)
        if okList and type(list) == 'table' then
            for _, e in ipairs(list) do
                local rounds = Mags.Clean(e.metadata and e.metadata.rounds, family.cap)
                local n = Mags.Count(rounds)
                if n > 0 and (not best or n > best.n) then
                    best = { slot = e.slot, family = family, rounds = rounds, n = n, metadata = e.metadata }
                end
            end
        end
    end
    if not best then return fail(src, 'wp.mg_no_mag') end

    local old = meta.mag
    if old.item and best.n <= Mags.Count(old.rounds) then return fail(src, 'wp.mg_no_better') end

    -- Without a chamber the round in the gun goes back into the magazine that comes out.
    if not M.chamber.enabled and meta.chamber and old.item and Mags.Count(old.rounds) < old.cap then
        Mags.Push(old.rounds, meta.chamber, 1)
        meta.chamber = nil
    end

    if not inv():RemoveSlot(src, best.slot, best.family.item) then return fail(src, 'wp.reload_fail') end

    local dropped = false
    if old.item then
        local oldMeta = { rounds = old.rounds }
        if fast and M.reload.fastEnabled then dropped = dropAtFeet(src, old.item, oldMeta) end
        if not dropped and not giveQuiet(src, old.item, 1, oldMeta) then
            dropped = dropAtFeet(src, old.item, oldMeta)
            if not dropped then
                -- Nowhere to put it: the swap is undone.
                giveQuiet(src, best.family.item, 1, best.metadata)
                return fail(src, 'wp.mg_no_room')
            end
        end
    end

    local empty = meta.chamber == nil
    meta.mag = { item = best.family.item, cap = best.family.cap, rounds = best.rounds }
    if empty then meta.chamber = Mags.Pop(meta.mag.rounds) end
    save(src, weapon, slot, item, meta)

    return { ok = true, view = view(weapon, meta), empty = empty, dropped = dropped, stowed = old.item and not dropped or false }
end

Weapons.Mutation('weapons:mag:reload', function(src, weapon, rounds, fast)
    if not on() then return { ok = false } end
    if type(weapon) ~= 'string' or not managed(weapon) or not holding(src, weapon) then
        return fail(src, 'wp.reload_fail')
    end
    if tooSoon(LastAction, src, ACTION_GAP) then return fail(src, 'wp.mg_too_fast') end

    local slot, item, meta = gun(src, weapon)
    if not slot then return fail(src, 'wp.not_carrying') end

    -- What was fired since the last report comes off first.
    rounds = tonumber(rounds)
    if rounds and rounds >= 0 and rounds <= 999 and sync(meta, rounds) then save(src, weapon, slot, item, meta) end

    local result
    if Mags.Internal(weapon) then
        result = reloadInternal(src, weapon, slot, item, meta)
    else
        result = reloadMagazine(src, weapon, slot, item, meta, fast == true)
    end

    if result.ok then
        ReloadedAt[src] = ReloadedAt[src] or {}
        ReloadedAt[src][weapon] = GetGameTimer()
    end
    return result
end)

-- Packing and unloading a magazine in the bag

-- The magazine item in that bag slot: entry, family, cleaned run list.
local function magazineAt(src, slot, item)
    slot = math.tointeger(tonumber(slot))
    local family = type(item) == 'string' and Mags.MagItems[item] or nil
    if not slot or not family then return nil end
    local okList, list = pcall(function() return inv():ItemMetaList(src, item) end)
    if not okList or type(list) ~= 'table' then return nil end
    for _, e in ipairs(list) do
        if e.slot == slot then
            return e, family, Mags.Clean(e.metadata and e.metadata.rounds, family.cap)
        end
    end
    return nil
end

-- One round from the bag into the magazine. The client calls this once per round, no faster than packing.roundTime.
Weapons.Mutation('weapons:mag:pack', function(src, slot, item, wanted)
    if not on() then return { ok = false } end

    local entry, family, rounds = magazineAt(src, slot, item)
    if not entry then return fail(src, 'wp.mg_gone') end

    local n = Mags.Count(rounds)
    if n >= family.cap then return { ok = false, full = true, n = n, cap = family.cap, error = Lp(src, 'wp.mg_full') } end

    local def = M.calibres[family.cal]
    local kind, name
    if def then
        if type(wanted) == 'string' and M.bullets[wanted]
            and (tonumber(inv():CountItem(src, Mags.RoundItem(family.cal, wanted))) or 0) > 0 then
            kind = wanted
        else
            for _, t in ipairs(def.types) do
                if (tonumber(inv():CountItem(src, Mags.RoundItem(family.cal, t))) or 0) > 0 then kind = t break end
            end
        end
    end
    if not kind then return { ok = false, none = true, n = n, cap = family.cap, error = Lp(src, 'wp.mg_no_rounds') } end
    name = Mags.RoundItem(family.cal, kind)

    local gap = math.floor((M.packing.roundTime or 450) * (M.packing.minInterval or 0.7))
    if tooSoon(LastPack, src, gap) then return fail(src, 'wp.mg_too_fast') end

    if not inv():RemoveItem(src, name, 1, true) then
        return { ok = false, none = true, n = n, cap = family.cap, error = Lp(src, 'wp.mg_no_rounds') }
    end

    Mags.Push(rounds, kind, 1)
    local metadata = entry.metadata or {}
    metadata.rounds = rounds
    if not inv():SetItemMeta(src, entry.slot, item, metadata) then
        giveQuiet(src, name, 1)
        return fail(src, 'wp.mg_gone')
    end

    return { ok = true, n = n + 1, cap = family.cap, full = n + 1 >= family.cap }
end)

-- Every round out of the magazine and back into the bag as loose rounds. What does not fit stays in the magazine.
Weapons.Mutation('weapons:mag:unload', function(src, slot, item)
    if not on() then return { ok = false } end
    if tooSoon(LastAction, src, ACTION_GAP) then return fail(src, 'wp.mg_too_fast') end

    local entry, family, rounds = magazineAt(src, slot, item)
    if not entry then return fail(src, 'wp.mg_gone') end
    if #rounds == 0 then return fail(src, 'wp.mg_empty_mag') end

    local out = 0
    for i = #rounds, 1, -1 do
        local run = rounds[i]
        local name = Mags.RoundItem(family.cal, run.t)
        local before = tonumber(inv():CountItem(src, name)) or 0
        local ok = giveQuiet(src, name, run.n)
        local got = ok and run.n or math.max(0, (tonumber(inv():CountItem(src, name)) or 0) - before)
        got = math.min(got, run.n)
        out = out + got
        run.n = run.n - got
        if run.n > 0 then break end
        rounds[i] = nil
    end

    local metadata = entry.metadata or {}
    metadata.rounds = rounds
    if not inv():SetItemMeta(src, entry.slot, item, metadata) then return fail(src, 'wp.mg_gone') end

    return { ok = out > 0, out = out, left = Mags.Count(rounds), cap = family.cap,
             error = out == 0 and Lp(src, 'wp.mg_no_room') or nil }
end)

local function forget(src)
    LastPack[src], LastAction[src], ReloadedAt[src] = nil, nil, nil
end

AddEventHandler('playerDropped', function() forget(source) end)
AddEventHandler('bs:hook:player:unloaded', function(player)
    if player and player.source then forget(player.source) end
end)
