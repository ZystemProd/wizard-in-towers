# gameplay: Fireball feel (feedback pass 1)
Branch/worktree: worktree-agent-a35157cf0e3f6cf56
Status: done

## Changed
- scripts/world/SpellEffects.gd — both Fireballs go through `_fireball_impact`: burn forests, damage, knock back, then emit `fireball_detonated(pos, radius, caster_team, hits, kills)`; no sphere flash for Fireball (other spells keep it). `_damage_area` returns `Vector2i(hits, kills)`; hits = living units in radius (shield-soaked ones count), kills = alive before, dead after. New export `fireball_knockback`.
- scripts/world/Unit.gd — `knock_back(from, strength)`: ground-plane shove of `knockback_distance * strength` m (4 m at 1) decaying linearly over 0.4 s, added in `_apply_velocity` so move_and_slide/terrain still apply. A unit killed in the same frame is flung instead (arc out ~5-10 m, up ~3-6 m, tumble, land on terrain height, then the usual sink + queue_free). Exports under "Blast reaction". Shield-soaked units are not shoved.
- tests/fireball_feel_test.gd + tests/cases/fireball_feel_case.gd — new, 33 checks.

## Verified
- `--import` → no errors. All 13 `tests/*_test.gd` → PASS (incl. fireball, forest, shield, new fireball_feel).
- gesture_bench → 200/200 for all four spells. `--quit-after 900` boot → no errors/warnings.
- Not verified: how the shove and fling look from the tower at 400 m (needs a human, phase 3).

## Needs from manager (shared files)
- None. SETUP.md could note `Unit.knock_back` and that Fireball's visuals are FireballImpactFx-only.

## Heads-up
- art: SpellEffects no longer draws anything for Fireball impact; until FireballImpactFx is in Main.tscn a landing is invisible except for the fling.
- `caster_team` is `Unit.Team.FRIENDLY` for the player's ball, `Unit.Team.ENEMY` for the enemy wizard's.
