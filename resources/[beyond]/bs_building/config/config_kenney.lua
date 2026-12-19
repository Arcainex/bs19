-- Kenney Building Kit pieces selected from sibaaa2k17-boop's building contribution.
-- License and source: bs_building_assets/CREDITS.txt.
-- The names players see come from the locale files (piece.<id> and piece.<id>.d). The label below is only
-- a fallback for a piece that has no key yet, so correct wording in locales/en.lua and locales/pt.lua.
-- snap = the same socket kinds as the plywood pieces: wood floors join edge to edge and onto foundations, wood
-- walls stand on floor edges, join end to end and at corners and stack for a second storey, the doorway walls
-- take a door. Without a snap kind a piece is placed freely. support='any' keeps them placeable on their own.
local pieces = {
    bs_k_floor = { label='Wood floor', cat='structure', snap='floor', models={'bs_k_floor'}, size={3,3,0.125}, health=900, support='any', cost={{item='wood_plank',amount=5},{item='nails',amount=6}} },
    bs_k_floor_half = { label='Half wood floor', cat='structure', snap='floor', models={'bs_k_floor_half'}, size={3,1.5,0.125}, health=900, support='any', cost={{item='wood_plank',amount=3},{item='nails',amount=3}} },
    bs_k_floor_quarter = { label='Quarter wood floor', cat='structure', snap='floor', models={'bs_k_floor_quarter'}, size={1.5,1.5,0.125}, health=900, support='any', cost={{item='wood_plank',amount=2},{item='nails',amount=2}} },
    bs_k_wall = { label='Wood wall', cat='structure', snap='wall', models={'bs_k_wall'}, size={3,0.15,3}, health=900, support='any', cost={{item='wood_plank',amount=4},{item='nails',amount=4}} },
    bs_k_wall_half = { label='Half wood wall', cat='structure', snap='wall', models={'bs_k_wall_half'}, size={1.5,0.15,3}, health=850, support='any', cost={{item='wood_plank',amount=3},{item='nails',amount=2}} },
    bs_k_wall_low = { label='Low wood wall', cat='structure', snap='wall', models={'bs_k_wall_low'}, size={3,0.15,1.5}, health=850, support='any', cost={{item='wood_plank',amount=3},{item='nails',amount=2}} },
    bs_k_wall_corner = { label='Corner wall', cat='structure', models={'bs_k_wall_corner'}, size={3,3,3}, health=900, support='any', cost={{item='wood_plank',amount=6},{item='nails',amount=6}} },
    bs_k_wall_doorway_square = { label='Square doorway', cat='openings', snap='doorway', models={'bs_k_wall_doorway_square'}, size={3,0.3,3}, health=900, support='any', cost={{item='wood_plank',amount=5},{item='nails',amount=5}} },
    bs_k_wall_doorway_wide_square = { label='Wide square doorway', cat='openings', snap='doorway', models={'bs_k_wall_doorway_wide_square'}, size={6,0.3,3}, health=900, support='any', cost={{item='wood_plank',amount=8},{item='nails',amount=8}} },
    bs_k_wall_window_square = { label='Square window wall', cat='openings', snap='wall', models={'bs_k_wall_window_square'}, size={3,0.3,3}, health=900, support='any', cost={{item='wood_plank',amount=5},{item='nails',amount=5}} },
    bs_k_wall_window_wide_square = { label='Wide square window wall', cat='openings', snap='wall', models={'bs_k_wall_window_wide_square'}, size={6,0.3,3}, health=900, support='any', cost={{item='wood_plank',amount=8},{item='nails',amount=8}} },
    bs_k_stairs_closed = { label='Closed stairs', cat='structure', models={'bs_k_stairs_closed'}, size={6,1.95,3}, health=900, support='any', cost={{item='wood_plank',amount=8},{item='nails',amount=8}} },
    bs_k_stairs_closed_short = { label='Short closed stairs', cat='structure', models={'bs_k_stairs_closed_short'}, size={3,1.95,1.56}, health=900, support='any', cost={{item='wood_plank',amount=5},{item='nails',amount=5}} },
    bs_k_column = { label='Wood post', cat='structure', models={'bs_k_column'}, size={0.75,0.75,3}, health=750, support='any', cost={{item='wood_plank',amount=2},{item='nails',amount=3}} },
    bs_k_barricade_doorway_a = { label='Doorway barricade', cat='defense', models={'bs_k_barricade_doorway_a'}, size={1.884,0.113,1.825}, health=650, support='any', cost={{item='wood_plank',amount=4},{item='nails',amount=3}} },
    bs_k_barricade_window_a = { label='Window barricade', cat='defense', models={'bs_k_barricade_window_a'}, size={1.884,0.113,1.2}, health=650, support='any', cost={{item='wood_plank',amount=4},{item='nails',amount=3}} },
}

for id, piece in pairs(pieces) do
    if not Building.Pieces[id] then Building.Pieces[id] = piece end
end
