-- bs_skills - skill XP, levels and perks, persisted per character. The server owns every number.

local State = {}        -- [src] = { charId, skills = {}, perks = {}, dirty }

-- Load / save

local function blankSkills()
    local out = {}
    for treeId in pairs(Skills.Trees) do out[treeId] = { level = 0, xp = 0 } end
    return out
end

local function load(src, charId)
    -- perks = active perks (effects, HasPerk, the sync). inactive = [perk] = points refunded for it, see reconcile.
    local entry = { charId = charId, skills = blankSkills(), perks = {}, inactive = {}, dirty = false }

    local rows = exports.oxmysql:query_async(
        'SELECT `skill`, `level`, `xp` FROM `bs_character_skills` WHERE `character_id` = ?',
        { charId }) or {}

    for _, row in ipairs(rows) do
        if entry.skills[row.skill] then
            entry.skills[row.skill] = { level = row.level or 0, xp = row.xp or 0 }
        end
    end

    local ok, perks = pcall(function()
        return exports.oxmysql:query_async(
            'SELECT `perk`, `rank`, `inactive_reason`, `refunded_points` FROM `bs_character_perks` WHERE `character_id` = ?',
            { charId })
    end)
    if not ok or perks == nil then
        -- 051_perk_inactive.sql is not applied yet: read the old columns, keep every perk active, refund nothing.
        entry.noInactive = true
        perks = exports.oxmysql:query_async(
            'SELECT `perk`, `rank` FROM `bs_character_perks` WHERE `character_id` = ?',
            { charId }) or {}
    end

    for _, row in ipairs(perks) do
        if row.inactive_reason ~= nil then
            entry.inactive[row.perk] = tonumber(row.refunded_points) or 0
        else
            entry.perks[row.perk] = row.rank or 1
        end
    end

    State[src] = entry
    return entry
end

local function persistSkill(charId, treeId, data)
    exports.oxmysql:execute_async([[
        INSERT INTO `bs_character_skills` (`character_id`, `skill`, `level`, `xp`)
        VALUES (?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE `level` = VALUES(`level`), `xp` = VALUES(`xp`)
    ]], { charId, treeId, data.level, data.xp })
end

-- Writing a perk always makes it active: buying or granting a perk that sat inactive starts it over.
local function persistPerk(entry, perkId, rank)
    if entry.inactive then entry.inactive[perkId] = nil end
    if entry.noInactive then
        exports.oxmysql:execute_async([[
            INSERT INTO `bs_character_perks` (`character_id`, `perk`, `rank`)
            VALUES (?, ?, ?)
            ON DUPLICATE KEY UPDATE `rank` = VALUES(`rank`)
        ]], { entry.charId, perkId, rank })
        return
    end
    exports.oxmysql:execute_async([[
        INSERT INTO `bs_character_perks` (`character_id`, `perk`, `rank`)
        VALUES (?, ?, ?)
        ON DUPLICATE KEY UPDATE `rank` = VALUES(`rank`), `inactive_reason` = NULL, `refunded_points` = 0, `inactive_at` = NULL
    ]], { entry.charId, perkId, rank })
end

-- Mirroring to the owning client

--- Everything the client needs to apply perk effects locally.
local function effectsFor(entry)
    local out = {
        weaponDamage = 0.0, meleeDamage = 0.0,
        hungerRate = 0.0, thirstRate = 0.0, stealth = 0.0,
        flags = {},
    }

    for treeId, tree in pairs(Skills.Trees) do
        for perkId, perk in pairs(tree.perks or {}) do
            if entry.perks[perkId] and not perk.pending then
                local effect = perk.effect or {}
                out.weaponDamage = out.weaponDamage + (effect.weaponDamage or 0.0)
                out.meleeDamage  = out.meleeDamage  + (effect.meleeDamage or 0.0)
                out.hungerRate   = out.hungerRate   + (effect.hungerRate or 0.0)
                out.thirstRate   = out.thirstRate   + (effect.thirstRate or 0.0)
                out.stealth      = out.stealth      + (effect.stealth or 0.0)
                if effect.flag then out.flags[effect.flag] = true end
            end
        end
    end

    return out
end

local function levelsFor(entry)
    local out = {}
    for treeId, data in pairs(entry.skills) do
        out[treeId] = data.level
    end
    return out
end

local function sync(src)
    local entry = State[src]
    if not entry then return end
    -- `points` is sent with the sync so the character sheet draws unspent points and trees from one payload
    local points = 0
    pcall(function() points = exports.bs_core:GetSkillPoints(src) or 0 end)

    TriggerClientEvent('bs:skills:sync', src, {
        levels  = levelsFor(entry),
        perks   = entry.perks,
        effects = effectsFor(entry),
        points  = points,
    })
end

-- Perks for parkour moves. A perk with needsMoves exists only while bs_parkour can perform every listed move
-- (exports.bs_parkour:MoveEnabled: switched on in Parkour.Moves and implemented in v3). A perk that follows an
-- unavailable perk (needsPerk) is unavailable too. With Skills.HideUnavailablePerks on, an unavailable perk is
-- left out of the Skills tab and cannot be bought, and a character who owns one is reconciled (see reconcile).
-- bs_parkour not running, or a move name it does not know, is "unknown": nothing is hidden, refunded or
-- reactivated then, so a load-order hiccup can never take a perk away or charge for one.
local function findPerk(perkId)
    for treeId, tree in pairs(Skills.Trees) do
        local perk = tree.perks and tree.perks[perkId]
        if perk then return perk, treeId end
    end
end

local warnedMoves = {}
local function moveState(kind)
    if GetResourceState('bs_parkour') ~= 'started' then return nil end
    local ok, on = pcall(function() return exports.bs_parkour:MoveEnabled(kind) end)
    if not ok then return nil end
    if on == nil and not warnedMoves[kind] then
        warnedMoves[kind] = true
        print(('^3[bs_skills]^7 needsMoves names "%s", which bs_parkour does not know; perks that need it are never hidden'):format(tostring(kind)))
    end
    return on
end

--- 'off' = needs a move that is off or not implemented; 'on' = available; 'unknown' = cannot tell right now.
local function perkState(perkId, depth)
    if Skills.HideUnavailablePerks == false then return 'on' end
    depth = depth or 0
    local perk = findPerk(perkId)
    if not perk or depth > 8 then return 'on' end
    local unknown = false
    for _, kind in ipairs(perk.needsMoves or {}) do
        local on = moveState(kind)
        if on == false then return 'off' end
        if on == nil then unknown = true end
    end
    if perk.needsPerk then
        local parent = perkState(perk.needsPerk, depth + 1)
        if parent == 'off' then return 'off' end
        if parent == 'unknown' then unknown = true end
    end
    return unknown and 'unknown' or 'on'
end

local function perkRow(charId, perkId)
    local rows = exports.oxmysql:query_async(
        'SELECT `inactive_reason`, `refunded_points` FROM `bs_character_perks` WHERE `character_id` = ? AND `perk` = ?',
        { charId, perkId }) or {}
    return rows[1]
end

local function savePoints(src)
    pcall(function() exports.bs_core:SavePlayer(src, true) end)
end

--  1. An active perk whose state is 'off' is marked inactive in bs_character_perks with refunded_points = its cost
--     (0 for trainer perks). The UPDATE only matches a row that is still active, and the points are paid only
--     when it changed exactly that one row, so the same perk can never be refunded twice, whatever runs it again.
--     If paying fails, the mark is undone so the next run pays. The row is never deleted.
--  2. An inactive perk whose state is 'on' again comes back. It takes refunded_points back if the character
--     still has that many unspent points; then the row is set active again (refunded_points 0). If the points
--     are spent, it stays inactive and this is logged; the player can buy it again from the Skills tab.
--  3. 'unknown' changes nothing.
local function reconcileOnce(src, entry)
    local refunded, restored, changed = 0, 0, false
    local active = {}
    for perkId in pairs(entry.perks) do active[#active + 1] = perkId end
    for _, perkId in ipairs(active) do
        if State[src] ~= entry then return end
        if entry.perks[perkId] and perkState(perkId) == 'off' then
            local perk = findPerk(perkId)
            local cost = (perk and not perk.trainer) and (perk.cost or 1) or 0
            local marked = exports.oxmysql:update_async([[
                UPDATE `bs_character_perks` SET `inactive_reason` = 'move_off', `refunded_points` = ?, `inactive_at` = NOW()
                WHERE `character_id` = ? AND `perk` = ? AND `inactive_reason` IS NULL
            ]], { cost, entry.charId, perkId })
            if State[src] ~= entry then return end
            entry.perks[perkId] = nil
            changed = true
            if tonumber(marked) == 1 then
                local paid = cost == 0
                if cost > 0 then
                    local ok, res = pcall(function() return exports.bs_core:GrantSkillPoints(src, cost) end)
                    paid = ok and res ~= false
                end
                if paid then
                    entry.inactive[perkId] = cost
                    refunded = refunded + cost
                    print(('^3[bs_skills]^7 perk %s set inactive for character %s, %d point(s) refunded: it needs a parkour move that is off'):format(perkId, tostring(entry.charId), cost))
                else
                    exports.oxmysql:update_async([[
                        UPDATE `bs_character_perks` SET `inactive_reason` = NULL, `refunded_points` = 0, `inactive_at` = NULL
                        WHERE `character_id` = ? AND `perk` = ? AND `inactive_reason` = 'move_off'
                    ]], { entry.charId, perkId })
                    entry.perks[perkId] = 1
                    print(('^1[bs_skills]^7 could not refund perk %s to character %s; it stays active until the next try'):format(perkId, tostring(entry.charId)))
                end
            else
                -- Already inactive in the database (refunded before), or no row: never pay again.
                local row = perkRow(entry.charId, perkId)
                if row and row.inactive_reason ~= nil then entry.inactive[perkId] = tonumber(row.refunded_points) or 0 end
                print(('^3[bs_skills]^7 perk %s of character %s was already inactive, nothing refunded'):format(perkId, tostring(entry.charId)))
            end
        end
    end

    -- Parents before children (tree order), so a perk never comes back while the perk it follows stays inactive.
    local idle = {}
    for perkId, owed in pairs(entry.inactive) do
        local perk = findPerk(perkId)
        if perk then idle[#idle + 1] = { id = perkId, owed = owed, order = perk.order or 99, parent = perk.needsPerk } end
    end
    table.sort(idle, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.id < b.id end)
    for _, it in ipairs(idle) do
        if State[src] ~= entry then return end
        if entry.inactive[it.id] and perkState(it.id) == 'on' then
            local owed = it.owed
            local have = 0
            pcall(function() have = exports.bs_core:GetSkillPoints(src) or 0 end)
            if it.parent and not entry.perks[it.parent] and entry.inactive[it.parent] then
                -- its parent stayed inactive (points spent), so this one waits too
                entry.short = entry.short or {}
                if not entry.short[it.id] then
                    entry.short[it.id] = true
                    print(('^3[bs_skills]^7 perk %s of character %s stays inactive: %s, the perk before it, is still inactive'):format(it.id, tostring(entry.charId), it.parent))
                end
            elseif owed > have then
                entry.short = entry.short or {}
                if not entry.short[it.id] then
                    entry.short[it.id] = true
                    print(('^3[bs_skills]^7 perk %s of character %s stays inactive: its move is back, but it needs %d unspent point(s) and they have %d'):format(it.id, tostring(entry.charId), owed, have))
                end
            else
                local spent = owed == 0
                if owed > 0 then
                    local ok, res = pcall(function() return exports.bs_core:SpendSkillPoints(src, owed) end)
                    spent = ok and res == true
                end
                if spent then
                    local done = exports.oxmysql:update_async([[
                        UPDATE `bs_character_perks` SET `inactive_reason` = NULL, `refunded_points` = 0, `inactive_at` = NULL
                        WHERE `character_id` = ? AND `perk` = ? AND `inactive_reason` IS NOT NULL
                    ]], { entry.charId, it.id })
                    if State[src] ~= entry then return end
                    entry.inactive[it.id] = nil
                    changed = true
                    if tonumber(done) == 1 then
                        entry.perks[it.id] = 1
                        restored = restored + owed
                        print(('^2[bs_skills]^7 perk %s active again for character %s, %d point(s) taken back'):format(it.id, tostring(entry.charId), owed))
                    else
                        if owed > 0 then pcall(function() exports.bs_core:GrantSkillPoints(src, owed) end) end
                        local row = perkRow(entry.charId, it.id)
                        if row and row.inactive_reason == nil then entry.perks[it.id] = 1 end
                    end
                end
            end
        end
    end

    if refunded > 0 or restored > 0 then savePoints(src) end
    if refunded > 0 then
        TriggerClientEvent('bs:ui:notify', src, { type = 'info', message = Lp(src, 'skill.refund_unavailable', { n = refunded }), duration = 8000 })
    end
    if restored > 0 then
        TriggerClientEvent('bs:ui:notify', src, { type = 'info', message = Lp(src, 'skill.restored_perks', { n = restored }), duration = 8000 })
    end
    if changed then sync(src) end
end

local function reconcile(src)
    local entry = State[src]
    if not entry or entry.noInactive then return end
    -- One run at a time per character; a request that lands mid-run makes it run once more at the end.
    if entry.reconciling then entry.again = true return end
    entry.reconciling = true
    repeat
        entry.again = false
        reconcileOnce(src, entry)
    until not entry.again or State[src] ~= entry
    entry.reconciling = false
end

local function reconcileAll()
    for src in pairs(State) do reconcile(src) end
end
-- bs_parkour starts after bs_skills, and its moves can be switched on or off live from F1. Never at script load.
AddEventHandler('onResourceStart', function(res)
    if res == 'bs_parkour' then SetTimeout(2000, reconcileAll) end
end)
AddEventHandler('bs_config:changed:bs_parkour', function() SetTimeout(500, reconcileAll) end)
AddEventHandler('bs_config:changed:bs_skills', function() SetTimeout(500, reconcileAll) end)

-- Lifecycle

AddEventHandler('bs:hook:player:loaded', function(player)
    if not player or not player.source then return end
    local src = player.source
    CreateThread(function()
        load(src, player.charId)
        sync(src)
        reconcile(src)
    end)
end)

AddEventHandler('bs:hook:player:unloaded', function(player)
    if not player or not player.source then return end
    State[player.source] = nil
end)

AddEventHandler('playerDropped', function()
    State[source] = nil
end)

-- A resource restart does not replay the player-loaded hook, so rehydrate every connected survivor.
CreateThread(function()
    Wait(750)
    for _, idText in ipairs(GetPlayers()) do
        local src = tonumber(idText)
        if src and not State[src] then
            local ok, player = pcall(function() return exports.bs_core:GetPlayer(src) end)
            if ok and player and player.charId then
                load(src, player.charId)
                sync(src)
                reconcile(src)
            end
        end
    end
end)

-- XP

--- @param src number
--- @param treeId string
--- @param amount number
--- @return number levels gained
-- Tree and perk text in a player's language, config text as fallback.
local function skillText(src, key, fallback)
    local text = Lp(src, key)
    return text ~= key and text or fallback
end

local function addSkillXP(src, treeId, amount)
    local entry = State[src]
    if not entry then return 0 end

    local tree = Skills.Trees[treeId]
    if not tree then return 0 end

    amount = math.min(math.floor(tonumber(amount) or 0), Skills.Settings.maxXpPerGrant)
    if amount <= 0 then return 0 end

    local data = entry.skills[treeId]
    local gained = Skills.Math.Apply(treeId, data, amount)

    persistSkill(entry.charId, treeId, data)

    TriggerClientEvent('bs:skills:xp', src, treeId, data.xp,
        Skills.Math.ToNext(treeId, data.level), data.level, amount)

    if gained > 0 then
        -- A skill level is a real event: it may have just unlocked a perk.
        TriggerClientEvent('bs:ui:notify', src, {
            type = 'success',
            message = Lp(src, 'skill.level_up', { tree = skillText(src, 'tree.' .. treeId, tree.label), level = data.level }),
            duration = 3200,
        })

        -- Played from the server, since only the server knows a level was gained. A toast alone is too weak for a level up.
        TriggerClientEvent('bs:skills:levelUp', src, treeId, data.level, tree.label)

        sync(src)
    end

    return gained
end

exports('AddSkillXP', addSkillXP)

-- Reads, for other resources

exports('GetSkillLevel', function(src, treeId)
    local entry = State[src]
    if not entry or not entry.skills[treeId] then return 0 end
    return entry.skills[treeId].level
end)

exports('HasPerk', function(src, perkId)
    local entry = State[src]
    if not entry then return false end
    if not entry.perks[perkId] then return false end

    -- A pending perk is owned but does nothing, and says so.
    for _, tree in pairs(Skills.Trees) do
        local perk = tree.perks and tree.perks[perkId]
        if perk then return not perk.pending end
    end
    return false
end)

--- Sum of one numeric perk effect (e.g. meleeDamage) over the perks this player owns. bs_zombies reads meleeDamage.
exports('PerkEffect', function(src, key)
    local entry = State[src]
    if not entry or type(key) ~= 'string' then return 0 end
    local total = 0
    for _, tree in pairs(Skills.Trees) do
        for perkId, perk in pairs(tree.perks or {}) do
            if entry.perks[perkId] and not perk.pending then
                total = total + (tonumber((perk.effect or {})[key]) or 0)
            end
        end
    end
    return total
end)

--- Extra loot draws, read by bs_interactions and bs_zombies.
exports('LootBonus', function(src)
    local entry = State[src]
    if not entry then return 0 end

    local bonus = 0
    for _, tree in pairs(Skills.Trees) do
        for perkId, perk in pairs(tree.perks or {}) do
            if entry.perks[perkId] and not perk.pending then
                bonus = bonus + ((perk.effect or {}).lootRolls or 0)
            end
        end
    end
    return bonus
end)

-- Never send infinity to the client: Skills.Math.ToNext returns math.huge for a maxed tree
local function jsonSafeNumber(n)
    if type(n) ~= 'number' then return n end
    -- n ~= n is true only for NaN; the comparisons catch both infinities.
    if n ~= n or n == math.huge or n == -math.huge then return nil end
    return n
end

-- What the hub shows. Plain data only, no functions cross this boundary.
local function getSkills(src)
    local entry = State[src]
    if not entry then return nil end

    local out = {}
    for treeId, tree in pairs(Skills.Trees) do
        local data = entry.skills[treeId]
        out[treeId] = {
            id       = treeId,
            label    = skillText(src, 'tree.' .. treeId, tree.label),
            blurb    = skillText(src, 'tree.' .. treeId .. '.blurb', tree.blurb),
            level    = data.level,
            maxLevel = tree.maxLevel or 20,
            xp       = data.xp,
            xpToNext = jsonSafeNumber(Skills.Math.ToNext(treeId, data.level)),
            perks    = {},
        }
        -- Perks for a move this server has switched off are not in the field manual at all.
        for _, p in ipairs(Skills.Math.PerkList(treeId, data.level, entry.perks)) do
            if perkState(p.id) ~= 'off' then table.insert(out[treeId].perks, p) end
        end
        for _, p in ipairs(out[treeId].perks) do
            p.label = skillText(src, 'perk.' .. p.id, p.label)
            p.description = skillText(src, 'perk.' .. p.id .. '.desc', p.description)
        end
    end
    return out
end

exports('GetSkills', getSkills)

--- bs_core asks this before paying out any action.
exports('RewardMultiplier', function(src, actionId)
    local entry = State[src]
    if not entry then return 1.0 end

    local multiplier = 1.0

    -- Levels in the matching skill pay a little more.
    local treeId = Skills.ActionSkill[actionId]
    if treeId and entry.skills[treeId] then
        local bonus = math.min(entry.skills[treeId].level * Skills.LevelBonus.perLevel,
                               Skills.LevelBonus.max)
        multiplier = multiplier + bonus
    end

    -- Flat XP perks apply to everything.
    for _, tree in pairs(Skills.Trees) do
        for perkId, perk in pairs(tree.perks or {}) do
            if entry.perks[perkId] and not perk.pending then
                multiplier = multiplier + ((perk.effect or {}).xpBonus or 0.0)
            end
        end
    end

    return multiplier
end)

-- Spending points

-- Reserve the unlock synchronously with a per-entry pendingUnlock marker before the yielding SpendSkillPoints
BSB.RegisterCallback('skills:unlock', function(src, treeId, perkId)
    local entry = State[src]
    if not entry then return { ok = false, error = 'not loaded' } end

    local tree = Skills.Trees[treeId]
    local perk = tree and tree.perks and tree.perks[perkId]
    if not perk then return { ok = false, error = 'no such perk' } end

    if entry.perks[perkId] then return { ok = false, error = 'already unlocked' } end
    -- Trainer perks are taught by NPCs (bs_parkour and friends), never bought with points
    if perk.trainer then return { ok = false, error = Lp(src, 'skill.trainer_only') } end
    if perkState(perkId) == 'off' then return { ok = false, error = Lp(src, 'skill.not_on_server') } end

    entry.pendingUnlock = entry.pendingUnlock or {}
    if entry.pendingUnlock[perkId] then return { ok = false, error = 'already unlocked' } end

    if perk.needsPerk and not entry.perks[perk.needsPerk] then
        local prev = tree.perks[perk.needsPerk]
        return { ok = false, error = Lp(src, 'skill.needs_perk', { perk = skillText(src, 'perk.' .. perk.needsPerk, prev and prev.label or perk.needsPerk) }) }
    end

    local level = entry.skills[treeId].level
    if level < (perk.requires or 0) then
        return { ok = false, error = Lp(src, 'skill.needs_level', { tree = skillText(src, 'tree.' .. treeId, tree.label), level = perk.requires }) }
    end

    -- Reserve synchronously, before the yield, so a second request for the same perk sees the marker.
    entry.pendingUnlock[perkId] = true

    -- The points live on the character row, so bs_core does the spending.
    local ok, paid = pcall(function() return exports.bs_core:SpendSkillPoints(src, perk.cost or 1) end)
    if not ok or not paid then
        entry.pendingUnlock[perkId] = nil
        return { ok = false, error = Lp(src, 'skill.no_points') }
    end

    -- Re-fetch: State[src] may have been torn down (disconnect, character unload) while the spend call was suspended.
    entry = State[src]
    if not entry then return { ok = false, error = 'not loaded' } end

    entry.perks[perkId] = 1
    if entry.pendingUnlock then entry.pendingUnlock[perkId] = nil end
    persistPerk(entry, perkId, 1)
    sync(src)

    return { ok = true, perk = perkId, label = perk.label, pending = perk.pending or false }
end)

-- Spend a point on training instead of a perk, so an unspent point is useful at level 1 when every perk is still locked.
BSB.RegisterCallback('skills:train', function(src, treeId)
    if not Skills.Training.enabled then return { ok = false, error = 'training is disabled' } end

    local entry = State[src]
    if not entry then return { ok = false, error = 'not loaded' } end

    local tree = Skills.Trees[treeId]
    if not tree then return { ok = false, error = 'unknown skill' } end

    local data = entry.skills[treeId]
    if data.level >= (tree.maxLevel or 20) then
        return { ok = false, error = ('%s is already at the cap.'):format(tree.label) }
    end

    local paid = exports.bs_core:SpendSkillPoints(src, Skills.Training.cost or 1)
    if not paid then return { ok = false, error = Lp(src, 'skill.no_points') } end

    local needed = Skills.Math.ToNext(treeId, data.level)
    local granted = math.max(1, math.floor(needed * (Skills.Training.levels or 1.0)))

    -- Goes through Apply so levels roll over exactly like earned XP.
    local gained = Skills.Math.Apply(treeId, data, granted)
    persistSkill(entry.charId, treeId, data)
    sync(src)

    TriggerClientEvent('bs:skills:xp', src, treeId, data.xp,
        Skills.Math.ToNext(treeId, data.level), data.level, granted)

    return { ok = true, level = data.level, gained = gained, label = tree.label }
end)

BSB.RegisterCallback('skills:list', function(src)
    local entry = State[src]
    if not entry then return { ok = false } end
    return {
        ok = true,
        points = exports.bs_core:GetSkillPoints(src),
        skills = getSkills(src),
        training = { enabled = Skills.Training.enabled, cost = Skills.Training.cost or 1 },
        respec = { enabled = Skills.Settings.allowRespec, cost = Skills.Settings.respecXpCost or 0 },
    }
end)

-- Respec: wipes perks and refunds points.
BSB.RegisterCallback('skills:respec', function(src)
    if not Skills.Settings.allowRespec then return { ok = false, error = 'disabled' } end

    local entry = State[src]
    if not entry then return { ok = false } end

    local refund = 0
    for perkId in pairs(entry.perks) do
        for _, tree in pairs(Skills.Trees) do
            local perk = tree.perks and tree.perks[perkId]
            if perk then refund = refund + (perk.cost or 1) end
        end
    end

    if refund == 0 then return { ok = false, error = Lp(src, 'skill.nothing_undo') } end

    local cost = Skills.Settings.respecXpCost or 0
    if cost > 0 and not exports.bs_core:SpendXP(src, cost) then
        return { ok = false, error = Lp(src, 'skill.respec_xp', { n = cost }) }
    end

    -- Inactive perks were refunded when they went inactive, so they are dropped here without paying again.
    exports.oxmysql:execute_async('DELETE FROM `bs_character_perks` WHERE `character_id` = ?',
        { entry.charId })

    entry.perks, entry.inactive = {}, {}
    exports.bs_core:GrantSkillPoints(src, refund)
    sync(src)

    return { ok = true, refunded = refund, xpSpent = cost }
end)

-- Staff surface, driven by the admin menu. Bypasses level requirements and point costs so staff can test perks.

exports('SetSkillLevel', function(src, treeId, level)
    local entry = State[src]
    if not entry then return false, 'that character is not loaded' end

    local tree = Skills.Trees[treeId]
    if not tree then return false, 'unknown skill' end

    level = math.max(0, math.min(math.floor(tonumber(level) or 0), tree.maxLevel or 20))

    entry.skills[treeId] = { level = level, xp = 0 }
    persistSkill(entry.charId, treeId, entry.skills[treeId])
    sync(src)

    TriggerClientEvent('bs:skills:xp', src, treeId, 0,
        Skills.Math.ToNext(treeId, level), level, 0)
    return true
end)

exports('GrantPerk', function(src, perkId)
    local entry = State[src]
    if not entry then return false, 'that character is not loaded' end

    local found
    for _, tree in pairs(Skills.Trees) do
        if tree.perks and tree.perks[perkId] then found = tree.perks[perkId] end
    end
    if not found then return false, 'unknown perk' end
    if entry.perks[perkId] then return false, 'already has it' end
    -- Granting a perk for a move that is off would only be refunded as free points on the next check.
    if perkState(perkId) == 'off' then return false, 'its parkour move is off on this server' end

    entry.perks[perkId] = 1
    persistPerk(entry, perkId, 1)
    sync(src)
    return true
end)

exports('RevokePerk', function(src, perkId)
    local entry = State[src]
    if not entry then return false, 'that character is not loaded' end
    if not entry.perks[perkId] and not (entry.inactive and entry.inactive[perkId]) then return false, 'they do not have it' end

    entry.perks[perkId] = nil
    if entry.inactive then entry.inactive[perkId] = nil end
    exports.oxmysql:execute_async(
        'DELETE FROM `bs_character_perks` WHERE `character_id` = ? AND `perk` = ?',
        { entry.charId, perkId })
    sync(src)
    return true
end)

-- Wipes every perk and refunds points even when there is nothing to undo, so staff can reset a test character.
exports('ForceRespec', function(src)
    local entry = State[src]
    if not entry then return 0 end

    local refund = 0
    for perkId in pairs(entry.perks) do
        for _, tree in pairs(Skills.Trees) do
            local perk = tree.perks and tree.perks[perkId]
            if perk then refund = refund + (perk.cost or 1) end
        end
    end

    exports.oxmysql:execute_async('DELETE FROM `bs_character_perks` WHERE `character_id` = ?',
        { entry.charId })
    entry.perks, entry.inactive = {}, {}

    if refund > 0 then exports.bs_core:GrantSkillPoints(src, refund) end
    sync(src)
    return refund
end)

--- Every perk that exists, for the staff menu's list.
exports('PerkCatalogue', function()
    local out = {}
    for treeId, tree in pairs(Skills.Trees) do
        for perkId, perk in pairs(tree.perks or {}) do
            out[#out + 1] = {
                id = perkId, tree = treeId, label = perk.label,
                requires = perk.requires, cost = perk.cost or 1,
                pending = perk.pending or false,
            }
        end
    end
    table.sort(out, function(a, b)
        if a.tree ~= b.tree then return a.tree < b.tree end
        return (a.requires or 0) < (b.requires or 0)
    end)
    return out
end)

-- Staff

RegisterCommand('skillxp', function(src, args)
    if src ~= 0 and not IsPlayerAceAllowed(src, 'bs.admin') then return end
    local target = tonumber(args[1])
    local tree   = args[2]
    local amount = tonumber(args[3])
    if not target or not tree or not amount then
        return print('usage: skillxp <playerId> <combat|survival|crafting|medical|lockpicking> <xp>')
    end
    addSkillXP(target, tree, amount)
    print(('^2[BS SKILLS]^7 gave %d %s xp to %d'):format(amount, tree, target))
end, false)

exports.bs_core:RegisterModule('skills', { side = 'server', version = '1.0.0', ready = true })

-- Display-only sheet for a saved linked character; it never replaces a player's loaded skill state.
exports('LinkedCharacterSheet',function(charId)
    if GetInvokingResource()~='bs_survivor_link'then return end
    local entry={skills=blankSkills(),perks={}}
    for _,row in ipairs(exports.oxmysql:query_async('SELECT skill, level, xp FROM bs_character_skills WHERE character_id = ?',{charId})or{})do
        if entry.skills[row.skill]then entry.skills[row.skill]={level=row.level or 0,xp=row.xp or 0}end
    end
    for _,row in ipairs(exports.oxmysql:query_async('SELECT * FROM bs_character_perks WHERE character_id = ?',{charId})or{})do
        if row.inactive_reason==nil then entry.perks[row.perk]=row.rank or 1 end
    end
    local levels,trees={},{}
    for id,tree in pairs(Skills.Trees)do levels[id]=entry.skills[id].level;trees[id]={label=tree.label,maxLevel=tree.maxLevel or 20}end
    return {levels=levels,trees=trees,effects=effectsFor(entry)}
end)
