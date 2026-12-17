# gameplay: stealth forest (Milestone 2b)
Branch/worktree: worktree-agent-aca56ac2f92f5283e (fast-forwarded to b4b33a3 first)
Status: done

## Changed
- scripts/world/ForestPatch.gd — new: group `forests`, `radius`, `is_burned`, `contains()`, `overlaps_circle()`, `burn()` (emits forest_burned once), static `cover_at()`.
- scripts/world/Unit.gd — `is_hidden()`, `reveal(s)`; "Concealment" exports (attack_reveal_time 5, reveal_distance 30, concealment_interval 0.2); reveal on attack start; instant re-check on forest_burned; hidden ENEMY units set `visible = false` on the whole unit (body, bar, highlight); `_acquire_target` skips hidden enemies and drops a held target that hides; death un-hides.
- scripts/world/SpellEffects.gd — player and enemy Fireball burn every patch the blast circle reaches, before damage; no extra damage.
- scripts/world/EnemyWizard.gd — skips hidden soldiers; holds the cast if all are hidden.
- tests/forest_test.gd + tests/cases/forest_case.gd — 39 checks incl. a no-stall ambush scenario.

## Verified
- --import clean; forest_test PASS; shield, fireball, enemy_wizard, enemy_commander, capture, path, squad, squad_map, teleport, terrain, ward all PASS; gesture_bench 200/200 x4; --quit-after 900 boot: no errors (no forests in Main.tscn yet). Feel of ambush: not verified (needs a human).

## Needs from manager (shared files)
- Main.tscn: ForestPatch nodes (script only, plus art's ForestVisual child), point-symmetric, e.g. at (±420, 0, ±260)-ish near flank towers and bridges. Tested with radius 20; nothing depends on size, start ~40-60 m. Keep patches clear of tower capture circles unless hidden capture is wanted (hidden units still count for CaptureTower).
- SETUP.md §7: add the concealment rules and the three exports above.

## Heads-up
- interface: listen to unit_concealment_changed / forest_burned; filter map and war-table tokens with `Unit.is_hidden()` for ENEMY units. Hidden enemies keep their collider, so the reticle/ray can still hit them: decide whether to ignore them there.
- EnemyCommander needed no change: it only reads its own team's squads and towers, never enemy soldiers.
- With reveal_distance 30 inside every aggro_range, melee and archers (25.5 m stand-off) always reveal what they fight; the attack reveal matters for ward attacks and after the attacker's foe leaves.
