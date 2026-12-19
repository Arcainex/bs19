-- bs_k9 - movement. The same approach as bs_survivor_link/client/cl_move.lua (copied, not shared, so the human
-- companion is never touched by a dog change): the follow task's speed is fixed when it is issued, so a pace change
-- re-issues it at once; stay pins an anchor and walks back to it.
BSK9Move = {}
local M = BSK9Move
local F = K9.Follow
local follow = { at = 0, speed = -1, side = 1.0 }
local anchor, returning, sitting

local function running(ped, name) return GetScriptTaskStatus(ped, joaat(name)) ~= 7 end

-- Walk / run / sprint like the player (same thresholds as the companion).
local function paceOf(me)
    local s = GetEntitySpeed(me)
    if s < 0.4 then return 0 end
    if s < 2.4 then return 1.0 end
    if s < 5.2 then return 2.0 end
    return 3.0
end
M.PaceOf = paceOf

function M.Reset() anchor, returning, sitting = nil, nil, nil; follow.at, follow.speed = 0, -1 end
function M.Anchor() return anchor end
function M.Debug(me)
    return { pace = me and paceOf(me) or 0, speed = follow.speed, side = follow.side,
             since = follow.at > 0 and GetGameTimer() - follow.at or -1, anchor = anchor, sitting = sitting == true }
end

function M.StartFollow(ped, me)
    anchor, returning, sitting = nil, nil, nil
    local p = GetEntityCoords(ped)
    local rel = GetOffsetFromEntityGivenWorldCoords(me, p.x, p.y, p.z)
    follow.side = rel.x >= 0 and F.side or -F.side
    follow.at, follow.speed = 0, -1
    ClearPedTasks(ped)
    M.FollowTick(ped, me, true)
end

function M.FollowTick(ped, me, force)
    local now = GetGameTimer()
    local at, mine = GetEntityCoords(ped), GetEntityCoords(me)
    local d = #(at - mine)
    local pace = paceOf(me)
    local speed = d > F.catchup and 3.0 or math.max(pace, d > 3.0 and 2.0 or 1.0)
    local rel = GetOffsetFromEntityGivenWorldCoords(me, at.x, at.y, at.z)
    -- In front of you while you move: swing round behind so it never trips you up.
    local blocking = pace > 0 and rel.y > 0.2 and math.abs(rel.x) < 1.2 and d < 3.0
    local changed = speed ~= follow.speed
    if not force and now - follow.at < (changed and F.paceGap or F.settle) then return end
    if force or blocking or changed or not running(ped, 'SCRIPT_TASK_FOLLOW_TO_OFFSET_OF_ENTITY') then
        if blocking then follow.side = rel.x >= 0 and F.side or -F.side end
        TaskFollowToOffsetOfEntity(ped, me, follow.side, -F.back, 0.0, speed, -1, 1.0, true)
        SetPedKeepTask(ped, true)
        follow.at, follow.speed = now, speed
    end
end

-- Stay: sit where it is told and keep that spot.
function M.StartStay(ped, model)
    anchor, returning, sitting = GetEntityCoords(ped), false, false
    ClearPedTasks(ped)
    TaskStandStill(ped, -1)
    SetPedKeepTask(ped, true)
    CreateThread(function()
        Wait(400)
        if anchor and BSK9Anim.Play(ped, model, 'sitEnter', false, 1200) then Wait(1100) end
        if anchor and BSK9Anim.Play(ped, model, 'sit', true) then sitting = true end
    end)
end

function M.Stay(ped, model)
    if not anchor then M.StartStay(ped, model); return end
    local d = #(GetEntityCoords(ped) - anchor)
    if d > 1.5 and not returning then
        returning, sitting = true, false
        TaskGoStraightToCoord(ped, anchor.x, anchor.y, anchor.z, 1.0, 8000, GetEntityHeading(ped), 0.4)
    elseif returning and d < 0.7 then
        returning = false
        if BSK9Anim.Play(ped, model, 'sit', true) then sitting = true else TaskStandStill(ped, -1) end
    end
end

-- Used by the alert / track / sniff layers when they hand the dog back.
function M.Release() follow.at, follow.speed = 0, -1; sitting = false end
