# interface: right-button drawn paths
Branch/worktree: worktree-agent-a5e0b8aa74dccbca0
Status: done

## Changed
- scripts/ui/TacticalMap.gd — left = click-select / always box-select; right click = straight move; right-drag = ink path, selection (or the squad under the press, if none selected) walks it via command_follow_path. Selected units draw get_remaining_path().
- scripts/ui/SquadOrders.gd — pure `resample_path` (~4 m spacing) and `shift_path` (formation slides along line).
- tests/cases/squad_map_case.gd — new scheme, path offsets, resample spacing, edge clamp.
- PlayerController already routes right button to surfaces and holds the grab until release; unchanged.

## Verified
- import, gesture_bench, all tests/*_test.gd, 900-frame boot → clean/pass.
- Path feel, drawing, real follow behaviour: not verified (needs a human; Unit stub goes straight to the path's end until gameplay merges).

## Needs from manager (shared files)
- docs/SETUP.md §4 controls lines (see report).

## Heads-up
- Group's centroid is placed on the path's first point, so a selection far from the press point first walks there.
