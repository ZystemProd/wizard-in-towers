# interface: forest on the map and tokens
Branch/worktree: worktree-agent-a817b7dcc39d44a63
Status: done (feel and in-game look not verified)

## Changed
- scripts/ui/TacticalMap.gd — `_enemy_units()` drops concealed soldiers, so blips, banners and centroids use visible enemies only (partly hidden squad shows at the visible men). Nothing selects enemies, so no selection/hover leak.
- TacticalMap.gd — `_draw_hidden_rings()`: dashed green ring round own squads whose soldiers are all hidden (paper map and overlay mode). Squads stay selectable and orderable.
- TacticalMap.gd — `_draw_forests()` (paper map only, not overlay): dark-green discs from group `forests` (`radius`, `is_burned`), scorched grey once burned. Exports `forest_color`, `forest_burned_color`, `hidden_ring_color`.
- scripts/ui/WarTableTokens.gd — enemy squads are tokenised from visible soldiers only; all hidden means no token (it pops out). Concealment change forces an immediate regroup.
- Redraw/regroup is signal driven (`unit_concealment_changed`, `forest_burned`), connected by name behind `has_signal`, so the branch runs without the new signals.

## Verified
- `--import`, all 11 tests/*_test.gd PASS, `--quit-after 900` boot: no errors.
- Hidden/forest logic itself NOT exercised (no ForestPatch or Unit.is_hidden in this branch); needs a merged run.
- Look of rings/discs and token pop: needs a human.

## Needs from manager (shared files)
- Nothing. After merge, optionally switch the by-name signal connects to direct ones.

## Heads-up
- Suggested test (gameplay): hide one enemy of a squad, assert token_count unchanged and token uv moves to the visible soldier; hide all, assert token_count drops.
- Seam wish for art: a `SquadToken.set_concealed(bool)` for own hidden squads (currently only the overlay ring marks them).
