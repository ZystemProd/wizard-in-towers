# interface: milestone 1 (squad map, drawn orders, telegraph, match HUD)
Branch/worktree: worktree-agent-a9579420f4529cec6 (fast-forwarded onto 9547024 contracts first)
Status: done (logic tested; feel and visuals not verified)

## Changed
- scripts/ui/SquadOrders.gd — new, pure static squad maths: squad keys (team + squad_id; −1 = squad of one), grouping, centroid, formation-preserving targets.
- scripts/ui/TacticalMap.gd — click/box select whole squads; left-drag from a squad (blip within select_radius or its banner) draws an ink arrow and orders it on release, formation kept, targets clamped to world_bounds and height-sampled per soldier; dragging a selected squad carries the whole selection; drag from paper = box. Right-click still orders the selection (fallback). Squad banners for both teams (squadless units get none). Red pulsing telegraph ring with draining countdown arc and seconds label; ends early on `enemy_spell_cast` at the same spot.
- scripts/ui/MatchHud.gd — new; builds its own ward bars (top centre) and Victory/Defeat label; all mouse_filter IGNORE.
- tests/squad_map_test.gd — new, 41 checks (grouping, selection, drawn/right-click orders, clamping, telegraph lifetime, HUD).

## Verified
- `--import` → clean; `--script tests/squad_map_test.gd` → PASS (41/41); `tests/shield_test.gd` → PASS; `tests/gesture_bench.gd` → 200/200 all four spells; `--quit-after 900` → no errors.
- Not verified (needs a human): arrow/banner/telegraph look and legibility on the 3D paper, drag feel, HUD layout.

## Needs from manager (shared files)
- Main.tscn: add `Control` `MatchHud` under `UI/HUD`, script `res://scripts/ui/MatchHud.gd`, full rect, mouse_filter Ignore. Nothing else.
- SETUP.md §4 Controls: map click selects a squad; drag from a squad draws an order; drag from paper box-selects; right-click is the fallback order. §1: add SquadOrders, MatchHud.

## Heads-up
- Scripts naming the `GameEvents` autoload can't be statically referenced from a `--script` test (compile error); the test `load()`s them at runtime instead.
- A box-select must start > select_radius (14 px) from any friendly blip, or it becomes an order.
- Banners show `squad_id + 1`; if gameplay numbers squads globally the enemy's read 4–6.
