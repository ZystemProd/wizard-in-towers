# art: figurines, tray, summon effect (Milestone 3)
Branch/worktree: worktree-agent-a44eff2629b360b59
Status: done

## Changed
- scripts/world/Figurine.gd (new) — Node3D, origin = base centre. Seams: set_figurine(&"footman"|&"archer"), set_team(int), set_cost(int), set_available(bool), set_cooldown(0..1, 1 = just used), set_held(bool), pick_radius() -> float (local m, ~3.4 cm), set_token_mode(bool). Base 6 cm across, 8.5 cm tall, cost tag floats at 11 cm. Faces -X (toward the player) via `facing_degrees`.
- scripts/world/SummonFx.gd (new) — listens to squad_summon_started itself; `spawn(team, origin, delay)` for previews, `active_count()` for tests.
- scripts/world/WarBoard.gd — tray on the west (near) edge, local -X: `tray_slot_count() -> int` (6, exported `tray_slots`, min 4), `tray_slot_global(i) -> Vector3`, plus `tray_slot_local(i)`. Slots 0,1 are the middle pair, then fan out alternately (2 left, 3 right...). No collider, outside the layer-16 box; ray_to_uv unchanged (tray slots have uv.x < 0).
- scripts/world/SquadToken.gd — `set_figurine(id)`: same miniature at 36% of tray size replaces pawn body/head; banner, ring, strength (shrinks y) unchanged. Unknown/empty id keeps the pawn.

## Verified
- `--headless --import` clean; `--quit-after 900` no new errors; all tests/*_test.gd PASS.
- Rendered a temp scene (deleted): figures, tray, tokens, held/unavailable/cooldown states, summon column at 40 m and from a 92 m tower at 600 m. Not verified in the real Main.tscn, nor the sound by ear.

## Needs from manager (shared files)
- Main.tscn: add `SummonFx` (script res://scripts/world/SummonFx.gd) as a Node3D child of `World`, e.g. `World/SummonFx`. No exports needed.

## Heads-up
- Interface: hit-test the tray with your own plane ray (Plane at the board base via ray_to_uv, uv.x < 0 is the tray) and `pick_radius()`; figurines are parented by you. Figurine parts are meshes only, no colliders.
- Figurine SIZE = 1.6 (6 cm base): at the 1.8 m table view 3.7 cm was under 30 px. Tray spacing 0.08 m.
- SummonFx drops to terrain with a layer-1 ray at spawn, circle 14 m, column 200 m x 12 m foot, burst at `delay`. At 600 m the column is ~10 px wide on a 1417 px frame. First sound render (~100 ms) is deferred at _ready.
- Gap: figure tint uses SquadToken team colours; cracks and dim are plain overlays.
