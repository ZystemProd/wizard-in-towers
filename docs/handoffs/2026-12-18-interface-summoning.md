# interface: summoning on the war table (Milestone 3, phase 2)
Branch/worktree: worktree-agent-a2e875877357d67d0
Status: done (feel needs a human)

## Changed
- scripts/ui/WarTableSummoning.gd (new) — tray (one Figurine per FigurineLibrary entry, slots 0..n-1, friendly colour, cost), per-frame set_available (mana >= cost AND Summoner.refusal == "") and set_cooldown, pick-up/carry/drop, ghosts. Hit-test = mouse ray closest approach to each slot vs pick_radius() x scale.
- scripts/player/PlayerController.gd — creates it beside WarTableTokens; table input offers events to it first (not while the board holds a drag); Escape puts a carried figurine down before disarming a spell; carrying counts as Focus.MAP; leaving the table cancels the carry; `_on_summon_requested` = refusal -> mana -> spend_mana -> summon().
- scripts/ui/WarTableTokens.gd — every token wears a figure: summoned squads by figurine id (from squad_summoned), others by role (MELEE footman, RANGED archer).
- tests/war_table_summon_test.gd + tests/cases/war_table_summon_case.gd (new).

## Controls (focused table, E)
Left press on a tray figurine picks it up (a lifted, glowing copy follows the cursor, standing on the relief). Release on the board summons there. Release off the board, Escape or right click cancels. Unavailable figurines can still be picked up (dimmed); on release the notice says why: "not enough mana", "squad cap 5/5", "cooldown 9 s". Chosen over refusing the pickup: one gesture, no hover tooltip needed. Mana is spent only after Summoner accepts. Ghost = dimmed figurine at the drop with the cooldown ring emptying over the summon delay; removed on squad_summoned (stale ghosts drop after delay + 2 s).

## Verified
- --import clean; all tests/*_test.gd PASS (incl. new one: tray availability, drop -> summon_requested at the right uv, 50 mana spent, ghost, cooldown and low-mana refusals cost nothing, Escape/off-board/right-click cancel, squad arrives after 3 s, ghost gone); gesture_bench 200/200 x4; --quit-after 900 no errors.
- Windowed render of the focused table (temp script, deleted): tray with 50/60 tags, held copy on the board, dimmed ghost after the drop. Looks right.
- Not verified: real mouse feel; existing board selection/path/teleport input only by the unchanged tests (the tray check runs before them and only claims presses on a figurine). The 2D pending marker (item 5) was skipped.

## Needs from manager (shared files)
- SETUP.md "The war table": add the tray and summoning controls above; WarTableSummoning in the file list.

## Heads-up
- Drop world position uses WarBoard.world_bounds (same mapping as world_to_uv) plus a layer-1 ray for height, not TacticalMap.map_to_world. No seam was missing.
- Summoner's refusal string is "squad cap"; the controller rewrites it to "squad cap n/max".
