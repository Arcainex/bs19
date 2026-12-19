-- bs_inventory - STACK and TIDY on the carried grid. The client only asks; the plan is made and checked here.
-- Both work on a copy of the bag, verify that every item is still there, write it in one transaction, then push once.

local T = Inv.TradeInternals
Inv.MutationOwners = Inv.MutationOwners or {}

local Organise = {}
Inv.Organise = Organise

local lastRun = {} -- [src] = GetGameTimer() of the last accepted request

local function cfg() return Inventory.Organise or {} end

local function clone(v)
    if type(v) ~= 'table' then return v end
    local out = {}
    for k, child in pairs(v) do out[k] = clone(child) end
    return out
end

-- Stable text for a value so two metadata tables compare by content. 1 and 1.0 (DB decode vs fresh) read the same.
local function canon(v)
    local kind = type(v)
    if kind == 'nil' then return '~' end
    if kind == 'number' then
        if v % 1 == 0 and math.abs(v) < 2 ^ 53 then return ('%d'):format(v) end
        return ('%.17g'):format(v)
    end
    if kind == 'string' then return ('%q'):format(v) end
    if kind ~= 'table' then return tostring(v) end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b)
        local ta, tb = type(a), type(b)
        if ta ~= tb then return ta < tb end
        return tostring(a) < tostring(b)
    end)
    local parts = {}
    for _, k in ipairs(keys) do parts[#parts + 1] = type(k):sub(1, 1) .. tostring(k) .. '=' .. canon(v[k]) end
    return '{' .. table.concat(parts, ',') .. '}'
end
Organise.Canon = canon

-- Two stacks may merge only when nothing about them differs but the count.
local function signature(entry)
    local meta = entry.metadata
    if type(meta) ~= 'table' then meta = {} end
    return entry.item .. '|' .. canon(entry.durability) .. '|' .. canon(meta)
end

local function mergeable(entry)
    local def = Items.Get(entry.item)
    if not def or (def.stack or 1) <= 1 then return false end
    if def.data and def.data.bag then return false end
    if type(entry.metadata) == 'table' and entry.metadata.bagId then return false end
    return entry.amount < def.stack
end

local function byPosition(slots)
    return function(a, b)
        local ea, eb = slots[a], slots[b]
        local ay, by = ea.y or math.huge, eb.y or math.huge
        if ay ~= by then return ay < by end
        local ax, bx = ea.x or math.huge, eb.x or math.huge
        if ax ~= bx then return ax < bx end
        return a < b
    end
end

-- Planning (pure: works on the slots table it is given)

--- Fills the earliest partial stack of each identical item from the later ones.
--- @return table changed set of slot ids
--- @return integer removed stacks emptied
function Organise.PlanStack(slots, bagSlots)
    local groups, order = {}, {}
    for _, slot in ipairs(bagSlots) do
        local e = slots[slot]
        if e and mergeable(e) then
            local sig = signature(e)
            if not groups[sig] then groups[sig] = {}; order[#order + 1] = sig end
            table.insert(groups[sig], slot)
        end
    end

    local changed, removed = {}, 0
    for _, sig in ipairs(order) do
        local list = groups[sig]
        if #list > 1 then
            table.sort(list, byPosition(slots))
            local max = Items.Get(slots[list[1]].item).stack
            local i, j = 1, #list
            while i < j do
                local into, from = slots[list[i]], slots[list[j]]
                local put = math.min(max - into.amount, from.amount)
                if put > 0 then
                    into.amount = into.amount + put
                    from.amount = from.amount - put
                    changed[list[i]], changed[list[j]] = true, true
                end
                if from.amount <= 0 then
                    slots[list[j]] = nil
                    removed = removed + 1
                    j = j - 1
                end
                if into.amount >= max then i = i + 1 end
            end
        end
    end
    return changed, removed
end

local SORT_KEYS = {
    category = function(a, b, rank)
        local ra, rb = rank[a.cat] or math.huge, rank[b.cat] or math.huge
        if ra ~= rb then return ra < rb end
        if a.cat ~= b.cat then return a.cat < b.cat end
    end,
    name   = function(a, b) if a.name ~= b.name then return a.name < b.name end end,
    size   = function(a, b) if a.area ~= b.area then return a.area > b.area end end,
    amount = function(a, b) if a.amount ~= b.amount then return a.amount > b.amount end end,
    weight = function(a, b) if a.weight ~= b.weight then return a.weight > b.weight end end,
}

local function comparator(keys, rank)
    return function(a, b)
        for _, k in ipairs(keys) do
            local f = SORT_KEYS[k]
            if f then
                local r = f(a, b, rank)
                if r ~= nil then return r end
            end
        end
        if a.item ~= b.item then return a.item < b.item end
        return a.slot < b.slot
    end
end

-- First fit for one item: upright, then turned. With rotation off it keeps the way it lies now.
local function place(bounds, placed, it, allowRotate)
    local tries
    if allowRotate then tries = it.w ~= it.h and { false, true } or { false }
    else tries = { it.rot } end
    for _, rot in ipairs(tries) do
        local probe = { id = it.slot, w = it.w, h = it.h, rot = rot }
        for y = 1, bounds.height do
            for x = 1, bounds.width do
                if Grid.Fits(bounds, placed, probe, x, y) then return x, y, rot end
            end
        end
    end
end

local function tryPack(bounds, list, extras, allowRotate)
    local placed, out = {}, {}
    for _, it in ipairs(list) do
        local x, y, rot = place(bounds, placed, it, allowRotate)
        if not x then return nil end
        placed[#placed + 1] = { id = it.slot, w = it.w, h = it.h, x = x, y = y, rot = rot }
        out[it.slot] = { x = x, y = y, rot = rot }
    end
    -- Items that had no cell before only get one if there is room; they are never required.
    for _, it in ipairs(extras) do
        local x, y, rot = place(bounds, placed, it, allowRotate)
        if x then
            placed[#placed + 1] = { id = it.slot, w = it.w, h = it.h, x = x, y = y, rot = rot }
            out[it.slot] = { x = x, y = y, rot = rot }
        end
    end
    return out
end

--- Repacks the grid in the configured order. Returns nil when it cannot fit everything, and the slots stay as they were.
--- @return table? changed set of slot ids
function Organise.PlanTidy(slots, bagSlots, bounds, tightHeight, opts)
    opts = opts or cfg()
    local rank = {}
    for i, c in ipairs(opts.categoryOrder or {}) do rank[c] = i end
    local keys = opts.sortOrder or { 'category', 'name', 'size' }
    local allowRotate = opts.allowRotate ~= false

    local items, extras = {}, {}
    for _, slot in ipairs(bagSlots) do
        local e = slots[slot]
        if e then
            local def = Items.Get(e.item) or {}
            local w, h = def.w or 1, def.h or 1
            local it = {
                slot = slot, item = e.item, w = w, h = h, rot = e.rot == true, area = w * h,
                cat = def.category or 'misc', name = def.label or e.item,
                amount = e.amount or 1, weight = (def.weight or 0) * (e.amount or 1),
            }
            if e.x and e.y then items[#items + 1] = it else extras[#extras + 1] = it end
        end
    end
    if #items == 0 then return {} end

    local wanted = comparator(keys, rank)
    local sorted = clone(items)
    table.sort(sorted, wanted)
    -- Fallback order when the sorted pass leaves gaps nothing fits into: biggest first, same order within a size.
    local bySize = clone(items)
    table.sort(bySize, function(a, b) if a.area ~= b.area then return a.area > b.area end return wanted(a, b) end)
    table.sort(extras, wanted)

    local heights = { tightHeight or bounds.height }
    if heights[1] ~= bounds.height then heights[2] = bounds.height end

    local plan
    for _, hgt in ipairs(heights) do
        local b = { width = bounds.width, height = math.min(hgt, bounds.height) }
        plan = tryPack(b, sorted, extras, allowRotate) or tryPack(b, bySize, extras, allowRotate)
        if plan then break end
    end
    if not plan then return nil end

    local changed = {}
    for slot, p in pairs(plan) do
        local e = slots[slot]
        if e.x ~= p.x or e.y ~= p.y or (e.rot == true) ~= p.rot then
            e.x, e.y, e.rot = p.x, p.y, p.rot
            changed[slot] = true
        end
    end
    return changed
end

-- Every item still there, nothing doubled, nothing overlapping or off the grid.
function Organise.Verify(before, after, bagSlots, bounds)
    local function totals(slots)
        local t = {}
        for _, slot in ipairs(bagSlots) do
            local e = slots[slot]
            if e then
                if e.amount <= 0 then return nil end
                local sig = signature(e)
                t[sig] = (t[sig] or 0) + e.amount
            end
        end
        return t
    end
    local a, b = totals(before), totals(after)
    if not a or not b then return false end
    for sig, n in pairs(a) do if b[sig] ~= n then return false end end
    for sig in pairs(b) do if not a[sig] then return false end end

    local placed = {}
    for _, slot in ipairs(bagSlots) do
        local e = after[slot]
        if e and e.x and e.y then
            local def = Items.Get(e.item) or {}
            local probe = { id = slot, w = def.w or 1, h = def.h or 1, rot = e.rot }
            if not Grid.Fits(bounds, placed, probe, e.x, e.y) then return false end
            placed[#placed + 1] = { id = slot, w = probe.w, h = probe.h, x = e.x, y = e.y, rot = e.rot }
        end
    end
    return true
end

-- Running

local function busy(src) return { ok = false, error = Lp(src, 'inv.org_busy') } end

-- Rows keep their ids: only amount and position change, or the row goes when its stack was emptied.
local function save(inv, draft, changed)
    local queries = {}
    for slot in pairs(changed) do
        local live, e = inv.slots[slot], draft[slot]
        if not live or not live.id then return false end
        if e then
            queries[#queries + 1] = {
                query = 'UPDATE bs_inventory_items SET amount = ?, grid_x = ?, grid_y = ?, rotated = ? WHERE id = ? AND inventory_id = ?',
                values = { e.amount, e.x or 0, e.y or 0, e.rot and 1 or 0, live.id, inv.id },
            }
        else
            queries[#queries + 1] = {
                query = 'DELETE FROM bs_inventory_items WHERE id = ? AND inventory_id = ?',
                values = { live.id, inv.id },
            }
        end
    end
    if #queries == 0 then return true end
    return MySQL.transaction.await(queries) == true
end

local function snapshot(inv, changed)
    local s = {}
    for slot in pairs(changed) do
        local e = inv.slots[slot]
        s[slot] = e and table.concat({ tostring(e.id), e.item, tostring(e.amount), tostring(e.x), tostring(e.y), tostring(e.rot) }, '|') or '-'
    end
    return s
end

local function run(src, kind)
    src = tonumber(src)
    if not src then return { ok = false } end
    local c = cfg()
    if (kind == 'stack' and c.stackButton == false) or (kind == 'tidy' and c.tidyButton == false) then
        return { ok = false, error = Lp(src, 'inv.org_off') }
    end

    local now = GetGameTimer()
    if lastRun[src] and now - lastRun[src] < (tonumber(c.cooldownMs) or 1500) then
        return { ok = false, error = Lp(src, 'inv.org_wait') }
    end

    local inv, player = T.of(src)
    if not inv or not player then return busy(src) end
    local owner = tostring(player.charId)
    -- A live trade or any other locked change owns the inventory; a pending write means row ids are not settled yet.
    if Inv.TradeLock[src] or Inv.TradeLockedOwner[owner] or Inv.MutationOwners[owner] or T.pending(inv) > 0 then
        return busy(src)
    end
    lastRun[src] = now
    Inv.MutationOwners[owner] = true

    local ok, result = pcall(function()
        local bagSlots = T.bagSlots(inv)
        local bounds = T.gridBounds(inv)
        local draft = clone(inv.slots)
        local changed, removed

        if kind == 'stack' then
            changed, removed = Organise.PlanStack(draft, bagSlots)
        else
            changed = Organise.PlanTidy(draft, bagSlots, bounds, Inventory.Settings.gridHeight + T.packRows(inv), c)
            if not changed then return { ok = false, error = Lp(src, 'inv.org_no_fit') } end
        end

        if not next(changed) then
            return { ok = true, changed = 0, note = Lp(src, kind == 'stack' and 'inv.org_nothing_stack' or 'inv.org_nothing_tidy') }
        end
        if not Organise.Verify(inv.slots, draft, bagSlots, bounds) then
            print(('[bs_inventory] %s plan failed verification for character %s; nothing changed'):format(kind, owner))
            return { ok = false, error = Lp(src, 'inv.org_failed') }
        end

        local before = snapshot(inv, changed)
        if not save(inv, draft, changed) then return { ok = false, error = Lp(src, 'inv.org_failed') } end

        -- The lock keeps other changes out during the write. If the bag moved anyway, reload it from the database.
        local after = snapshot(inv, changed)
        local same = true
        for slot, v in pairs(before) do if after[slot] ~= v then same = false break end end
        if same then
            for slot in pairs(changed) do
                local e = draft[slot]
                if e then
                    local live = inv.slots[slot]
                    live.amount, live.x, live.y, live.rot = e.amount, e.x, e.y, e.rot
                else
                    inv.slots[slot] = nil
                end
            end
        else
            T.evict(player.charId)
        end

        local n = 0
        for _ in pairs(changed) do n = n + 1 end
        return { ok = true, changed = n, merged = removed }
    end)
    Inv.MutationOwners[owner] = nil

    if not ok then
        print(('[bs_inventory] %s failed for character %s: %s'):format(kind, owner, tostring(result)))
        return { ok = false, error = Lp(src, 'inv.org_failed') }
    end
    if result.ok and result.changed > 0 then Inv.Push(src) end
    return result
end

BSB.RegisterCallback('inventory:stack', function(src) return run(src, 'stack') end)
BSB.RegisterCallback('inventory:tidy', function(src) return run(src, 'tidy') end)

AddEventHandler('playerDropped', function() lastRun[source] = nil end)
