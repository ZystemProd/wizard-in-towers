# Handoff: interface - figurine snap, home castle double-click
Branch: worktree-agent-a2a5518c7efea769e

## Changed
- scripts/player/PlayerController.gd: _route_table_input now uses the event position (same as the cursor in play) and, for a left press/release, first calls the new pick_table_tower(origin, dir). It hit-tests capture towers (scale 1.0) and the friendly TowerWard (1.7) as capsules (0.036 x scale tall, 0.012 x scale wide, matching WarBoard._make_tower_piece) and substitutes the piece's foot uv. Release uses the same substitution while the press is grabbed. Added _board_at(screen).
- scripts/ui/WarTableSummoning.gd: carried figurine snaps to nearest Summoner.summon_points(FRIENDLY) (Array of {position, tower}); held copy stands there, with a glowing blue ring (SnapRing) and a faint line to the cursor. Drop over the board emits summon_requested(id, snap point); off board/Esc/right click still cancel. snap_point(uv) is public. No summoner: falls back to the cursor point.
- tests/cases/war_table_summon_case.gd: snapped drop, held-tower point wins, home double-click teleports (press asserted 112 map px off the foot, far outside the 24 px select radius), capture tower piece double-click still works.

## SETUP.md should say
- Summoning: a dropped figurine's destination is always a summon point (home muster or point beside a held tower); the squad holds there. Read from code: Summoner sends squad to the destination and the friendly EnemyCommander marks it manual.
- War table input: tower pieces are hit-tested as cylinders before the base-plane mapping; the numbers are copied from _make_tower_piece and must be kept in step.

## Unverified (needs a human)
- Feel and look of the ring/line, and clicking the real castle at the real camera angle. Headless tests drive synthetic events only.
- Enemy home is not clickable (not in the hit list); the hit-test uses the TowerWard position, assumed equal to MainBase position.
