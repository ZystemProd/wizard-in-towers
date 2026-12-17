# gameplay: milestone 1 (squads, wards, enemy wizard)
Branch/worktree: worktree-agent-aaeb2e2682345fa4a (fast-forwarded onto 9547024 contracts first)
Status: done

## Changed
- scripts/world/UnitSpawner.gd — opening army = 3 squads a side (Footmen A ×3 left, Archers ×3 centre 5 m back, Footmen B ×3 right, 14 m apart); unique `squad_id` across teams via `new_squad_id()`; `deploy_squad()`; `spawn()` takes optional squad_id/centre. Debug spawns stay −1.
- scripts/world/TowerWard.gd — new. Group `tower_wards`; `team`, `max_health` 2400 (one footman squad ≈38 dps ≈ 60 s), `radius` 6, `aim_height` 3; `take_damage`, `is_broken`, `aim_point`; statics `target_for(node, team)`, `match_is_over(tree)`. Emits `ward_changed` (also once, deferred, on ready) and `match_ended` once.
- scripts/world/Unit.gd — idle units march on the enemy ward and attack from its edge; enemies still take priority; ordered units also hit a ward in reach. After `match_ended`: stand, refuse orders, drop swing. `attack_started` now takes Node3D.
- scripts/world/Arrow.gd — target is any Node3D with `aim_point()`/`take_damage()`; archers shoot real arrows at wards. `Arrow.is_live_target()` shared with Unit.
- scripts/world/EnemyWizard.gd — new. Every `cast_interval` 8 s (first after 6 s) telegraphs Fireball at the densest friendly cluster, pulsing red disc for `telegraph_delay` 2 s, then casts at the same fixed point. Stops on `match_ended`.
- scripts/world/SpellEffects.gd — `enemy_spell_cast` → flash + falloff damage to friendlies via `Unit.take_damage` (Shield absorbs).
- tests/ — new ward, squad, enemy_wizard tests; all tests now a stub + `tests/cases/*_case.gd` (see Heads-up).

## Verified
- --import → ok. gesture_bench → 200/200 all four. shield/squad/enemy_wizard/ward tests → PASS. --quit-after 900 → no errors.
- Temporary probe: Main.tscn + both wards + EnemyWizard added in code, 45 s → telegraph/cast pairs, field fight, survivors march and damage the friendly ward, no errors. Probe deleted.
- Not verified: how it feels; the marker's look on real terrain.

## Needs from manager (shared files)
- Main.tscn, under World: `FriendlyWard` (TowerWard.gd, team=0, position (0,0,80)); `EnemyWard` (TowerWard.gd, team=1, position (0,0,−80)); `EnemyWizard` (EnemyWizard.gd, position (0,0,−80)). No node paths to wire. Plus the enemy tower model at (0,0,−80).
- CLAUDE.md trap: a `--script` file is compiled before autoloads exist, so naming any class that uses `GameEvents` (now including Unit) fails to compile. Load such scripts at runtime (see tests/*_test.gd stubs). The interface agent's map test will hit this.

## Heads-up
- Balance: in the probe, the enemy's fireballs decided the opening fight in its favour without player spells. Fine for "find the fun", but tune `cast_interval` after playtest.
