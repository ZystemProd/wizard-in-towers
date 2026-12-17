# interface: capturable towers, player side
Branch/worktree: worktree-agent-a599c86bebe4f926c (merged main for the 2a signals)
Status: done

## Changed
- scripts/player/PlayerController.gd — current_tower, teleport (cooldown 4 s, fade 0.3 s, H = home), refusals, bounce home on tower loss, +1.5 mana/s per held tower, cancels prepared spell, resets head look. Duck-typed, never names CaptureTower.
- scripts/ui/TacticalMap.gd — tower icons by owner colour (neutral grey), capture circle to scale, capture arc in capture_team colour, home towers from TowerWards, "you are here" ring. Double-click on a tower or own home emits teleport_requested.
- scripts/ui/MatchHud.gd — notice label under the ward bars.
- tests/teleport_test.gd + tests/cases/teleport_case.gd — fake duck-typed tower.

## Verified
- --import, --quit-after 900 boot: no errors. teleport_test, squad_map_test, ward_test, banners_test, shield_test: PASS.
- Not verified (needs a human): double-click feel through the diegetic map, fade look, real CaptureTower.

## Needs from manager (shared files)
- A `notice(text)` signal would be cleaner. Now refusals and "Tower lost - back home" go out as `cast_failed(null, text)`; MatchHud shows null-spell ones, the book shows them too.

## Heads-up
- Controls for SETUP.md: H = return home; double-click a held tower (or your home tower) on the map = teleport. A single click still selects squads. The second click of a double-click is swallowed (no selection change).
- Fade is a CanvasLayer + ColorRect built in code by PlayerController; no Main.tscn node needed.
- Forced return home does not start the cooldown. Enemy home is not clickable.
- Mana income is only applied while mana < max (same as base regen).
- My branch lacked the 2a signals, so I merged main into it.
