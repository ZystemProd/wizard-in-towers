# gameplay: CaptureTower (Milestone 2a)
Branch/worktree: worktree-agent-af897b2aa53b99e57 (fast-forwarded to main 2b0c4ac first)
Status: done

## Changed
- scripts/world/CaptureTower.gd — new `class_name CaptureTower` (Node3D, group `capture_towers`): capture rules, owner signal, shaft + TowerParapet, ground ring (owner colour), flag that climbs the pole with `capture_amount` in `capture_team` colour. No collider.
- tests/capture_test.gd + tests/cases/capture_case.gd — 44 checks: 1 unit 15 s, squad 7.5 s, cap at 2x, contested, enemy→neutral→friendly with one signal each, decay/refill, dead/outside skipped, stand_transform, match end.

## API
- Consts `NEUTRAL = -1`, `GROUP = &"capture_towers"`. Exports: display_name (falls back to node name), starting_owner, capture_radius 25, capture_time 15, extra_unit_speedup 0.5, max_speedup 2, decay_time 30, look_target (0,0,-200) world space, tower_height 60; Look: shaft_sink, pole_height, flag_size.
- State: `owner_team`, `capture_team` (−1 when empty; equals owner on a held tower), `capture_amount` 0–1 toward capture_team (draining an enemy tower lowers *their* amount, then switches team).
- `stand_transform() -> Transform3D`, `units_inside(team) -> int`, `advance(delta)` (called from _physics_process; public for tests), `static color_for(team) -> Color` (grey / Unit team colours — map can reuse).

## Verified
- --import clean; capture_test PASS; banners/enemy_wizard/path/shield/squad/squad_map/terrain/ward PASS; gesture_bench 200/200 x4; boot 900 frames no errors.
- Not verified: how ring/flag look in-game (tower not in Main.tscn yet; headless can't render).

## Needs from manager (shared files)
- Main.tscn: three `Node3D` + CaptureTower.gd at (0,0,0) "Centre", (−150,0,70) "West", (150,0,−70) "East"; add same points to `Battlefield.pad_positions` — the ring sits at y 0.1 and assumes the flat pad.
- SETUP.md: CaptureTower section; mana income +1.5/s is interface's (not in the tower).
