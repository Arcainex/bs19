
-- Which moves this version of bs_parkour can actually perform. Not config: a move missing here has no code path,
-- so switching it on in Parkour.Moves (or F1) changes nothing. Read on both sides: the client probe and clip
-- report (PK3.Implemented), the server's move check, trial validation and the MoveEnabled export that bs_skills
-- uses to hide perks for moves that do not exist. Ledge hang, shimmy, wall grab and wall run came back on
-- 18 Dec 2026 (client/cl_pk3_ledge.lua); they ship switched off in Parkour.Moves until tested.
ParkourImplemented = {
    vault = true, climb = true, climbHigh = true, bonnet = true, step = true,
    slide = true, roll = true, walljump = true,
    ledge = true, shimmy = true, wallgrab = true, wallrun = true,
}

-- true  = the move is switched on in Parkour.Moves and has a v3 implementation
-- false = a known move that is switched off or has no implementation
-- nil   = not a move bs_parkour knows (a typo in a perk or trial); callers must not act on it
function ParkourMoveAvailable(kind)
    local m = Parkour.Moves and Parkour.Moves[kind]
    if not m then return nil end
    return m.enabled == true and ParkourImplemented[kind] == true
end
