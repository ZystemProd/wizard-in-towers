# gameplay: drawn-path following
Branch/worktree: worktree-agent-a3f22fff1cc19de2d
Status: done

## Changed
- scripts/world/Unit.gd — `command_follow_path` now walks the waypoints in order; `command_move_to` is a one-point path; `stop`/arrival/death/`match_ended` clear the path; new export `path_pass_radius` = 1.5 m (intermediate points; last point still uses `arrive_radius`). A waypoint also counts as passed once the unit is beyond it along its leg, so separation shoves never make a man turn back.
- tests/path_test.gd + tests/cases/path_case.gd — zigzag path: waypoints passed in order, worst stray 1.08 m, remaining path shrinks, move mid-path replaces route, stop/match end/death clear it.

## Verified
- --import clean; gesture_bench 200/200 all four spells; every tests/*_test.gd PASS; --quit-after 900 boot, no errors.
- Not verified by a human in the running game (needs the interface lane's right-drag input).

## Needs from manager (shared files)
- docs/SETUP.md: movement section can say units follow drawn paths (`path_pass_radius`); still no pathfinding round obstacles.

## Heads-up
- interface: TacticalMap.gd ~line 500 still draws a straight line to `get_destination()`; switch it to `get_remaining_path()`.
