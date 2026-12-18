# Interface: Fireball feel (2026-12-18)
Branch: see commit on worktree branch `worktree-agent-aba7579b82550a2d5`.

**Done**
- `SpellbookDrawer`: rune snap (0.25 s: stroke eases onto a smoothed form, swells, glows in the spell colour, page flash) and a softer red-grey fizzle on rejection (0.3 s). `_begin_stroke` cancels both, so the next rune is never delayed. Exports `snap_time`, `fizzle_time`.
- `PlayerController`: Fireball cast recoil (1.1 deg pitch, 0.25 s) and trauma shake on `fireball_detonated` (trauma = 0.9/(1+(d/130)^2) + 0.03/kill, shake ~ trauma^2, simplex noise, rotation only). Group "Feedback" has all tunables incl. `shake_enabled`.
- New `scripts/ui/ImpactPopups.gd`, created in code by PlayerController (no Main.tscn change): "xN" (kills, else hits) in the fireball colour for the player's blast; smaller grey-red "-N" for the enemy's. Screen-space labels, 1.2 s rise and fade, font scales with distance.

**Decisions**
- Offsets go on the Camera3D's local rotation, never the pivot, so mouse look/aim cannot drift. The book and war-table surfaces are children of the camera and rays come from the same camera, so picking matches the picture mid-shake (the book shakes with the view).

**Verified**: `--import`, all `tests/*_test.gd` PASS, `--quit-after 900` boot has no errors. Gesture bench not run (recognition untouched).
**Needs a human**: feel of snap, recoil strength, shake at 400/1200 m, popup legibility.
**Main.tscn needs**: none.
**Caveat**: the enemy popup shows for any enemy blast with hits > 0 (the signal does not say which side was hit).
