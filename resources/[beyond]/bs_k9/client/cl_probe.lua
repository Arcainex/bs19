-- /k9probe [assets|bark|caches|strays] - admin only (the server decides, see bs:k9:probe in sv_main.lua). Prints to F8.
--   (none)  state on both sides, which layer drives the dog, follow numbers
--   assets  every animation dict/clip in K9.AnimSets: exists / loaded on this build, every model: in the game files
--   bark    plays the bark clip and PlayAnimalVocalization on your dog (the speech name is the one unverified asset)
--   caches  every cache: distance, open/refill timer, revealed to you, on your cooldown
--   strays  forces a dog into every stray spot right now (re-rolls them all present)
local TAG = '^5[k9probe]^7 '
local function say(line) print(TAG .. tostring(line)) end

RegisterCommand('k9probe', function(_, args)
    TriggerServerEvent('bs:k9:probe', tostring(args[1] or ''))
end, false)
TriggerEvent('chat:addSuggestion', '/k9probe', 'K9 debug (admin)', { { name = 'mode', help = 'assets | bark | caches | strays' } })

RegisterNetEvent('bs:k9:probe', function(mode, payload)
    local ok, data = pcall(json.decode, payload or '')
    if not ok or type(data) ~= 'table' then say('bad payload'); return end
    CreateThread(function()
        say(('--- server --- enabled=%s char=%s'):format(tostring(data.enabled), tostring(data.charId)))
        local row = data.row
        say(row and ('row: %s (%s) status=%s health=%s out=%s died_at=%s'):format(row.name, row.model, row.status,
            tostring(row.health), tostring(row.is_out), tostring(row.died_at)) or 'row: none (never adopted)')
        local d = data.dog
        if d then
            say(('dog: net=%s ready=%s status=%s order=%s serverHp=%s reportedHp=%s owner=%s downLeft=%s'):format(
                tostring(d.net), tostring(d.ready), tostring(d.status), tostring(d.command), tostring(d.serverHp),
                tostring(d.reportedHp), tostring(d.owner), tostring(d.downLeft)))
        else say('dog: not out') end
        say('recall in ' .. tostring(data.recallIn) .. ' s')
        local n = 0
        for id, s in pairs(data.strays or {}) do n = n + 1; say(('stray %-10s %-16s %.0f %.0f %.0f'):format(id, s.model, s.x, s.y, s.z)) end
        if n == 0 then say('strays: none present (/k9probe strays forces all)') end

        say('--- client ---')
        local s = BSK9.state
        local ped = s and s.dog and NetworkGetEntityFromNetworkId(s.net) or 0
        if s and s.dog and ped ~= 0 and DoesEntityExist(ped) then
            local me = PlayerPedId()
            local mv = BSK9Move.Debug(me)
            say(('body exists, control=%s hp=%d/%d dead=%s distance=%.1f m'):format(tostring(NetworkHasControlOfEntity(ped)),
                GetEntityHealth(ped), GetEntityMaxHealth(ped), tostring(IsEntityDead(ped)), #(GetEntityCoords(ped) - GetEntityCoords(me))))
            say(('driver %s  your pace %s  task speed %s  issued %s ms ago  anchor %s'):format(tostring(BSK9.Layer() or 'move'),
                tostring(mv.pace), tostring(mv.speed), tostring(mv.since), mv.anchor and 'set' or '-'))
        elseif s and s.dog then say('dog is out but its body is not streamed here')
        else say('no dog out') end
        local al = BSK9AlertDebug()
        say(('alert: last bark %s ms ago, last kind %s'):format(al.lastBark > 0 and GetGameTimer() - al.lastBark or -1,
            al.last and al.last.kind or '-'))
        local tr = BSK9TrackDebug()
        say(('track: %s, wounded animals %d, target %s'):format(tr.status, tr.wounded, tostring(tr.target)))
        local sn = BSK9SniffDebug()
        say('sniff: marked ' .. (#sn.marked > 0 and table.concat(sn.marked, ', ') or 'none'))
        local st = BSK9StrayDebug()
        say('local strays: ' .. (#st > 0 and table.concat(st, ', ') or 'none'))

        if mode == 'assets' then
            say('--- assets ---')
            for _, line in ipairs(BSK9Anim.Probe()) do say(line) end
        elseif mode == 'bark' then
            if s and ped ~= 0 and DoesEntityExist(ped) then
                say('playing bark clip + vocalization ' .. K9.Vocal.speech)
                say('bark clip played=' .. tostring(BSK9Anim.Play(ped, s.model, 'bark', false, 1800)))
                BSK9Anim.Bark(ped, s.model)
            else say('bark: no dog body here') end
        elseif mode == 'caches' then
            say('--- caches (nearest first) ---')
            for _, c in ipairs(data.caches or {}) do
                say(('%-12s %5d m  loot=%-6s refillIn=%s revealed=%s cooldown=%s'):format(c.id, c.d, c.loot,
                    c.open and tostring(c.open) .. 's' or 'ready', tostring(c.revealed), tostring(c.cooldown)))
            end
        end
    end)
end)
