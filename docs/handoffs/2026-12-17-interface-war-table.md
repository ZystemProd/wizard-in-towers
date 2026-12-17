# interface: war table focus, overlay and tokens
Branch/worktree: worktree-agent-a998c8c671f1410a8 (on top of war-table e10bf9f)
Status: done (feel not verified)

## Changed
- scripts/player/PlayerController.gd — E (`table_key`) focuses the table from anywhere: pivot tweens (0.35 s cubic ease-out) to look at `centre_global()`, FOV 70->58, restored on leave. Camera3D transform never touched. `map_surface`/`map_key`/`toggle_map` removed; `set_table_focused`, `toggle_table`, `is_table_focused` added. Focus.MAP = table focused and cursor on the board.
- Same file — `_switch_surfaces(want_book, want_table)`; per-surface cursor memory (book, board) kept, `Viewport.warp_mouse`. Board input: ray_to_uv -> uv*viewport size -> push_input, press-grab kept until release, board hit via layer 16 raycast. Off-board left click still casts an armed spell.
- Q while focused leaves the table AND turns the view back to the pre-focus yaw/pitch (the book is for drawing then aiming at the field; staying on the table view would be a dead end). Teleporting while focused leaves the table.
- scripts/ui/TacticalMap.gd — `overlay_mode` (default false, PlayerController sets true) + `overlay_scale` 2.0: ink only (towers, selection rings + order lines, telegraphs, order marker, ink, box); no paper/grid/river/blips/flags; padding 0 so pixel = board uv. Grab radii/thresholds scale; clicking a squad's centroid selects it.
- scripts/ui/WarTableTokens.gd (new, created by PlayerController) — one SquadToken per living squad, both teams; regroup 8 Hz, exponential glide, scale pop-in/out on birth/death; label squad_id+1, selected from map, strength = health/full.

## Verified
- --import, boot --quit-after 900: no errors. squad_map, teleport, path, capture tests pass.
- Temporary probe (deleted): 6 tokens built; E -> pivot (-47.3, -90, 0), fov 58, cursor mode; board centre ray -> uv (0.5, 0.5), layer-16 hit; click at a token's pixel selects its 10 units; Q returns view and fov, E E round-trips.
- NOT verified: real mouse routing/feel, tween feel, ink readability, token look.

## Needs from manager (shared files)
- SETUP.md controls: E = turn to/leave the war table (cursor mode, board clicks drive TacticalMap); remove MapSurface from node tree docs.
- Optional: MapPaper is 1024 px; if ink looks thin tune `overlay_scale` on it, no scene change needed.

## Heads-up
- Uses only WarBoard/SquadToken public seams. World-space ink for rings assumes board uv = viewport px/1024 (flip_north false).
