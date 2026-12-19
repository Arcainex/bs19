-- bs_weapons - condition and jams, server side. Condition is kept on the weapon item's own metadata,
-- next to its serial and attachments, so it survives dropping, trading and looting. A gun with no item
-- behind it (admin-given, legacy save) keeps its condition in the itemless record instead.
-- After sv_main: uses Weapons.State / Weapons.SaveState, which cover both.

local H = Weapons.Handling or {}

local function on() return H.enabled == true end

local lastReport = {}   -- [src] = ms of the last accepted report

AddEventHandler('playerDropped', function()
    lastReport[source] = nil
end)

local function clamp(v, a, b) return math.max(a, math.min(b, v)) end

-- The client only knows the hash; every lookup in sv_main is by name.
local function stateOf(src, weapon, create)
    local name = Weapons.NameOf(weapon)
    if not name then return nil end
    local slot, item, meta = Weapons.State(src, name, create)
    if not slot or type(meta) ~= 'table' then return nil end
    return slot, item, meta, name
end

--- Current condition of the weapon the player has in hand, 0-100. 100 when it has never been fired.
--- nil only when there is nothing at all to read it from.
local function conditionOf(src, weapon)
    local slot, _, meta = stateOf(src, weapon, false)
    if not slot then return nil end
    local c = tonumber(meta.condition)
    if not c then return 100.0 end
    return clamp(c, 0.0, 100.0)
end

--- Writes a condition. A gun in hand with nothing behind it gets an itemless record here.
local function setCondition(src, weapon, value)
    local slot, item, meta, name = stateOf(src, weapon, true)
    if not slot then return nil end
    local updated = {}
    for key, entry in pairs(meta) do updated[key] = entry end
    updated.condition = clamp(value, 0.0, 100.0)
    if Weapons.SaveState(src, name, slot, item, updated) then return updated.condition end
end

Weapons.ConditionOf = conditionOf

-- The client asks when it draws a gun, so it knows whether to roll for jams at all.
RegisterNetEvent('bs:weapons:handling:ask', function(weapon)
    if not on() then return end
    local src = source
    weapon = tonumber(weapon)
    if not weapon then return end
    -- Nothing stored yet means a gun that has never been fired, so it is new.
    local c = conditionOf(src, weapon) or 100.0
    TriggerClientEvent('bs:weapons:handling:condition', src, weapon, c)
end)

-- Rounds fired, batched by the client. The client is not trusted with the condition itself, only with
-- how many rounds went through: the wear sum is worked out here.
RegisterNetEvent('bs:weapons:handling:report', function(weapon, rounds, suppressed)
    if not on() then return end
    local src = source
    weapon, rounds = tonumber(weapon), tonumber(rounds)
    if not weapon or not rounds or rounds <= 0 then return end
    if rounds > (H.maxRoundsReport or 300) then return end

    local now = GetGameTimer()
    local gap = (H.reportMs or 4000) * 0.5
    if lastReport[src] and now - lastReport[src] < gap then return end
    lastReport[src] = now

    local c = conditionOf(src, weapon) or 100.0

    local per = (H.wearPerShot or 0.05)
    if suppressed == true then per = per * (H.suppressorWear or 1.25) end
    if c <= (H.dirtyAt or 55.0) then per = per * (H.dirtyWear or 1.6) end

    local after = setCondition(src, weapon, c - per * rounds)
    if after then TriggerClientEvent('bs:weapons:handling:condition', src, weapon, after) end
end)

-- A field clean. The client has already run the timer and the animation.
local cleaningPlayers = {}
local function cleanWeapon(src, weapon)
    weapon = tonumber(weapon)
    if not weapon then return end

    local c = conditionOf(src, weapon) or 100.0
    local target = H.cleanTo or 92.0
    if c >= target then
        TriggerClientEvent('bs:weapons:handling:cleaned', src, weapon, c, false)
        return
    end

    if H.cleanItem then
        local ok, removed = pcall(function() return exports.bs_inventory:RemoveItem(src, H.cleanItem, 1) end)
        if not ok or not removed then
            TriggerClientEvent('bs:weapons:handling:cleaned', src, weapon, c, false, 'hand.need_kit')
            return
        end
    end

    local ok, after = pcall(setCondition, src, weapon, target)
    if not ok then after = nil end
    if not after and H.cleanItem then
        exports.bs_inventory:GiveItem(src, H.cleanItem, 1)
    end
    TriggerClientEvent('bs:weapons:handling:cleaned', src, weapon, after or c, after ~= nil)
end

RegisterNetEvent('bs:weapons:handling:clean', function(weapon)
    local src = source
    if not on() or cleaningPlayers[src] then return end
    cleaningPlayers[src] = true
    local ok, err = pcall(cleanWeapon, src, weapon)
    cleaningPlayers[src] = nil
    if not ok then print(('[bs_weapons] Field clean failed: %s'):format(err)) end
end)

-- Staff test command: /bs_setcondition <0-100> [playerId]
-- Condition lives on the item here, so this is the server's job. The client is asked which gun is in the
-- target's hands (the server has no reliable view of that), and the answer is only accepted while this
-- file is waiting for it - that way setting another player's gun does not need that player to be staff.
-- Same permission check as /giveammo in sv_ammodebug.lua: the bs.admin ace, or staff in bs_admin.

local ACE = 'bs.admin'

local function isStaff(src)
    if src == 0 then return true end
    if IsPlayerAceAllowed(src, ACE) then return true end
    if GetResourceState('bs_admin') == 'started' then
        local ok, admin = pcall(function() return exports.bs_admin:IsAdmin(src) end)
        if ok and admin == true then return true end
    end
    return false
end

local function tell(src, message)
    if src == 0 then
        print('^5[BeyondSurvival]^7 (handling) ' .. message)
    else
        TriggerClientEvent('chat:addMessage', src, {
            args = { '[WEAPON]', message }, color = { 200, 118, 58 },
        })
    end
end

-- [target] = { value = , by = , at = } while the target's client is being asked what it holds.
local asked = {}

RegisterCommand(H.conditionCommand or 'bs_setcondition', function(src, args)
    if not isStaff(src) then
        tell(src, 'refused - needs the bs.admin ace or staff in bs_admin.')
        return
    end
    if not on() then
        tell(src, 'Weapons.Handling.enabled is false, so nothing keeps a condition yet.')
        return
    end

    local value = tonumber(args and args[1])
    if not value then
        tell(src, 'usage: /' .. (H.conditionCommand or 'bs_setcondition') .. ' <0-100> [playerId]')
        return
    end
    value = clamp(value, 0.0, 100.0)

    local target = tonumber(args and args[2]) or src
    if target == 0 then
        tell(src, 'name a player id - the console holds no weapon.')
        return
    end
    if GetPlayerName(target) == nil then
        tell(src, ('no player with id %d.'):format(target))
        return
    end

    asked[target] = { value = value, by = src, at = GetGameTimer() }
    TriggerClientEvent('bs:weapons:handling:askHeld', target)

    CreateThread(function()
        Wait(3000)
        local pending = asked[target]
        if pending and pending.at == (asked[target] or {}).at then
            asked[target] = nil
        end
    end)
end, false)

RegisterNetEvent('bs:weapons:handling:heldIs', function(weapon)
    local src = source
    local pending = asked[src]
    if not pending then return end
    asked[src] = nil
    if GetGameTimer() - pending.at > 5000 then return end

    weapon = tonumber(weapon)
    if not weapon or weapon == 0 then
        tell(pending.by, ('%s is not holding a firearm.'):format(GetPlayerName(src) or src))
        return
    end

    local after = setCondition(src, weapon, pending.value)
    if not after then
        tell(pending.by, 'could not write that condition - no item and no itemless record for that gun.')
        return
    end
    TriggerClientEvent('bs:weapons:handling:condition', src, weapon, after)
    tell(pending.by, ('%s: %s is now at %.0f%%.'):format(
        GetPlayerName(src) or src, Weapons.NameOf(weapon) or weapon, after))
end)

AddEventHandler('playerDropped', function()
    asked[source] = nil
end)

-- The weapon card the inventory tooltip draws. bs_inventory calls this through a pcall, so a server
-- running without magazines or without handling still gets a card, only a shorter one. Everything here
-- is read from the item's own metadata, so it describes that gun and not whatever is in hand.
exports('ItemCard', function(weaponHash, metadata)
    weaponHash = tonumber(weaponHash)
    if not weaponHash then return nil end
    metadata = type(metadata) == 'table' and metadata or {}

    local card = {}

    if Mags and Mags.CalibreOf then
        local cal = Mags.CalibreOf(weaponHash)
        if cal then
            local def = ((Weapons.MagSystem or {}).calibres or {})[cal]
            card.calibre = (def and def.label) or cal
        end
    end

    if on() then card.condition = math.floor((tonumber(metadata.condition) or 100.0) + 0.5) end

    local fitted = 0
    for _ in pairs(metadata.attachments or {}) do fitted = fitted + 1 end
    if fitted > 0 then card.fitted = fitted end

    if card.calibre or card.condition or card.fitted then return card end
    return nil
end)
