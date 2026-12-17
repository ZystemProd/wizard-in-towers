# gameplay: Fireball flies as a projectile
Branch/worktree: worktree-agent-ad0f15f626b9d2197 (fast-forwarded to main 57c98b5 first)
Status: done

## Changed
- scripts/world/FireballProjectile.gd (new): code-built ball (emissive core, additive glow, OmniLight, CPUParticles3D trail), parametric arc; calls `on_arrive(point)` on landing. Flight = clamp(dist / 300 m/s, 1.2, 2.5) s; arc peak = clamp(0.08 x dist, 3, 45) m.
- scripts/world/SpellEffects.gd: player Fireball launches a ball from the viewport camera (+ offset (0.4, -0.6, -2) in camera space; optional `player_launch_origin` export) and applies flash + falloff damage on arrival via `_detonate`. Other spells unchanged (Lightning still instant).
- scripts/world/EnemyWizard.gd: launches a visual-only ball from `global_position + 62 m` (`launch_height`) at `telegraph_delay - flight`, flying for exactly the remaining telegraph. Damage still waits for `enemy_spell_cast`, so the 2 s answer window is unchanged; ball fizzled on land/match end.
- tests/fireball_test.gd + tests/cases/fireball_case.gd (new): no damage at cast/mid-flight, damage on arrival, Shield raised mid-flight soaks (player and enemy), Lightning instant, enemy ball from tower top lands telegraph_delay +-0.1 s.

## Verified
- fireball, shield, squad, ward, enemy_wizard, enemy_commander, capture, teleport, squad_map, path, terrain tests → all PASS
- gesture_bench → 200/200 for all four spells
- `--quit-after 900` and `--quit-after 20000` (~2.5 min) headless → no errors. Look of the ball not verified (no windowed runs allowed).

## Needs from manager (shared files)
- Optional: add caster position to `enemy_spell_telegraphed` so SpellEffects could own the enemy ball too. Not needed now.
- SETUP.md: note Fireball is now a projectile (flight numbers above); add fireball_test to the test list.

## Heads-up
- Player Fireball origin follows the current camera, so it is correct after teleporting with no wiring.
