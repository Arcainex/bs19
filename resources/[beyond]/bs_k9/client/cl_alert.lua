-- bs_k9 - alert bark. Watches walkers and other players around YOU and barks at the one you are least likely to have
-- seen: behind you, off screen, or out of sight. Walkers are read from their bsZombie state bag (bs_zombies is only
-- read, never changed). The cue is a short notification in the normal HUD style, with the direction in words.
local C = K9
local A = C.Alert
local lastBark, lastBy = 0, {}
---@type { kind: string, at: integer }|nil
local lastPick = nil

local function walker(ped)
    local st = Entity(ped).state
    return st and st.bsZombie and not st.bsZombieDead
end

local function squadOf(serverId)
    local st = Player(serverId).state
    local sq = st and st.bsSquad
    return type(sq) == 'table' and sq.id or nil
end

-- Angle between the camera and the threat, 0 = dead ahead.
local function offView(at)
    local cam = GetGameplayCamRot(2)
    local r = math.rad(cam.z)
    local fx, fy = -math.sin(r), math.cos(r)
    local me = GetEntityCoords(PlayerPedId())
    local dx, dy = at.x - me.x, at.y - me.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.01 then return 0.0 end
    local dot = (dx / len) * fx + (dy / len) * fy
    return math.deg(math.acos(math.max(-1.0, math.min(1.0, dot))))
end

-- "behind you", "to your left", ... relative to the character, not the camera.
local function direction(at)
    local me = PlayerPedId()
    local rel = GetOffsetFromEntityGivenWorldCoords(me, at.x, at.y, at.z)
    if rel.y < -math.abs(rel.x) * 0.6 then return 'behind' end
    if math.abs(rel.x) > math.abs(rel.y) then return rel.x > 0 and 'right' or 'left' end
    return 'ahead'
end

local function pick(dog)
    local me = PlayerPedId()
    local myAt = GetEntityCoords(me)
    local mySquad = A.ignoreSquad and squadOf(GetPlayerServerId(PlayerId())) or nil
    local now = GetGameTimer()
    local best, bestScore, bestKind
    for _, ped in ipairs(GetGamePool('CPed')) do
        if ped ~= me and ped ~= dog and DoesEntityExist(ped) and not IsEntityDead(ped) then
            local kind
            if A.walkers and walker(ped) then kind = 'walker'
            elseif A.players and IsPedAPlayer(ped) then
                local pid = NetworkGetPlayerIndexFromPed(ped)
                local sid = pid and pid ~= -1 and GetPlayerServerId(pid) or 0
                if sid > 0 and not (mySquad and squadOf(sid) == mySquad) then kind = 'player' end
            end
            if kind and now - (lastBy[ped] or 0) >= A.sameTarget * 1000 then
                local at = GetEntityCoords(ped)
                local d = #(at - myAt)
                if d <= A.range then
                    local angle = offView(at)
                    local unseen = angle > A.viewAngle or not IsEntityOnScreen(ped)
                        or not HasEntityClearLosToEntity(me, ped, 17)
                    if unseen or not A.onlyUnseen then
                        -- Lower is more urgent: close and unseen first, players weigh a little more than walkers.
                        local score = d - (unseen and 15.0 or 0.0) - (kind == 'player' and 4.0 or 0.0)
                        if not bestScore or score < bestScore then best, bestScore, bestKind = ped, score, kind end
                    end
                end
            end
        end
    end
    return best, bestKind
end

local function bark(dog, model, target, kind)
    local at = GetEntityCoords(target)
    if not BSK9.Claim('alert', 2600) then return end
    lastBark, lastBy[target], lastPick = GetGameTimer(), GetGameTimer(), { kind = kind, at = GetGameTimer() }
    ClearPedTasks(dog)
    TaskTurnPedToFaceCoord(dog, at.x, at.y, at.z, 900)
    CreateThread(function()
        Wait(700)
        if not BSK9.Dog() then return end
        BSK9Anim.Play(dog, model, 'bark', false, 1800)
        BSK9Anim.Bark(dog, model)
        if A.cue then
            BSK9.Notify(L('k9.alert_' .. kind, { dir = L('k9.dir_' .. direction(at)) }), 'warn', A.cueMs)
        end
        Wait(1800)
        BSK9.Release('alert')
    end)
end

CreateThread(function()
    while true do
        Wait(A.interval)
        if C.enabled and A.enabled then
            local dog = BSK9.Dog()
            local s = BSK9.state
            if dog and s then
                if GetGameTimer() - lastBark >= A.cooldown * 1000 and BSK9.Layer() ~= 'alert' then
                    local target, kind = pick(dog)
                    if target then bark(dog, s.model, target, kind) end
                end
            end
        end
        -- Forget handles that are gone so the table does not grow all session.
        if math.random() < 0.05 then for ped in pairs(lastBy) do if not DoesEntityExist(ped) then lastBy[ped] = nil end end end
    end
end)

function BSK9AlertDebug() return { lastBark = lastBark, last = lastPick } end
