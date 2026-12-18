# gameplay: Milestone 3 summoning (Summoner, ManaPool, enemy summons)
Branch/worktree: worktree-agent-a496ec53bb7ba0628
Status: done

## Changed
- scripts/core/FigurineData.gd, FigurineLibrary.gd — per DESIGN; `role` is an int (FigurineLibrary.ROLE_MELEE/RANGED) so core never names Unit.
- scripts/world/Summoner.gd — refusal/summon/cooldowns/cap/points per contract, plus `summon_points(team)`, `pending_count(team)`, `advance(delta)`; tower point = capture_radius + `tower_clearance` (10 m, clears the 10x8 squad spread) toward home; lost tower during the delay falls back to nearest held point.
- scripts/world/ManaPool.gd — per contract, plus `reserved` (EnemyWizard sets it to one Fireball; summons stay above it).
- EnemyWizard.gd — `mana_pool` export; Fireball costs SpellLibrary's 25; held cast retries after `mana_retry_interval` 0.5 s.
- EnemyCommander.gd — `auto_summon`, `mana_pool`, `summoner`, `footmen_per_archer` 2, `try_summon()`, `summon_destination()`. On `squad_summoned`: team 0 → squad marked manual at once (a squad arriving before the next think would otherwise be grabbed); team 1 → adopted, so think() takes it over.
- tests/summon_test, enemy_mana_test (unit-level), summon_wiring_test (real Main.tscn, 70 s at 8x; wires the nodes below in code if absent).

## Verified
- import clean; all 16 tests/*_test.gd PASS; gesture_bench 200/200 x4; `--quit-after 900` exit 0, no errors.
- summon_wiring (70 game s): enemy 3 opening + 2 summons = cap 5, 8 Fireballs, mana floor 24; friendly summon held 0.4 m from its drop.

## Needs from manager (shared files)
- Main.tscn: `World/Summoner` (Summoner.gd, `spawner = NodePath("../UnitSpawner")`, node_paths header); `World/EnemyMana` (ManaPool.gd, team = 1).
- `World/EnemyCommander`: auto_summon = true, mana_pool = ../EnemyMana, summoner = ../Summoner. `World/FriendlyCommander`: unchanged (auto_summon false).
- `World/EnemyWizard`: mana_pool = ../EnemyMana. SETUP §7: summon points and enemy mana.

## Heads-up
- Enemy starts with 3 squads, so it hits the cap after 2 summons; the cap, not mana, paces it early. 2 ObjectDB leaks at boot also occur on main 6295dff.
