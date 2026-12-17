# Wizard in Towers — design direction

What the game is *for*. `SETUP.md` records how the code works; this records
what it is trying to become. It is a direction, not a spec — when playtesting
contradicts a line here, change the line.

---

## The one-sentence pitch

A **1v1 duel between two tower wizards**: armies clash on the field between
you, and you win by drawing the right rune, cleanly, at the right moment.

## Pillars

Every feature should serve at least one of these. If it serves none, cut it.

1. **The hand is the skill.** Drawing runes under pressure is the core verb and
   the main way a good player beats a worse one. Not clicks per minute.
2. **The army is the board, spells are the hand.** Soldiers create the
   situations; spells decide them. The army should be readable at a glance
   from the tower, not micro-managed.
3. **Every spell has an answer.** Fireball has Shield. A spell with no counter
   is a button, not a decision.
4. **Short, tense matches.** 3–5 minutes. Comebacks possible until the end.

## What we are *not* making

**Not StarCraft.** StarCraft's fun is precise micro at hundreds of actions a
minute with a free camera and hotkeys. A stationary wizard giving orders
through a paper map with one hand busy drawing will always lose that contest.
Unit-level micro fights pillar 1, so it goes.

---

## Army control: squads, ordered by drawing

- The player commands **3–5 squads**, not individual soldiers. A squad is
  selected and ordered as one; soldiers inside it fight on their own, as
  `Unit.gd` already does.
- **Orders are drawn on the map**: drag an arrow from a squad to where it
  should go. Same verb as casting, so the whole game is one skill.
- A small order set: **advance, hold, charge, fall back**. Formation and facing
  come later, if playtests ask for them.

Fallback if squads still feel fiddly: **lanes** (Clash Royale, Kingdom Rush) —
units walk 2–3 fixed lanes and the player only chooses what to send where.

## Match structure: 1v1 tower duel

- An **enemy wizard** on a tower across the field, mirroring the player: it
  sends squads and casts spells.
- **Win condition:** break the enemy tower's ward (a health pool on the tower).
- **One resource, mana**, spent on either **reinforcements** or **spells**.
  Every cast is a squad you did not summon, and vice versa.
- The enemy's spells **telegraph** (a visible charge-up), so the player has a
  window to counter. This is what makes Shield matter.

## Spells

- **Rune quality scales power.** `GestureRecognizer` already scores each stroke
  0.8–1.0. A clean rune hits harder than a sloppy one.
- **Bigger spells, harder shapes.** Risk and reward: a complex rune is more
  powerful and more likely to fail when rushed.
- Each new spell ships with its counter, or counters an existing one.

## Story

Kept light. You are one of several rival tower wizards. The campaign is a
**ladder of duels**; each rival has a style (fire mage, necromancer, …) that
forces a new counter. The story is told through who you fight.

---

## Milestone 1 — find the fun

The smallest build that tests the pitch. If this is not exciting with box
soldiers, the direction is wrong and should change before any art is made.

1. **Enemy wizard AI (basic):** an enemy tower that casts a telegraphed
   Fireball at the player's units every few seconds.
2. **Squads:** group the opening army into squads; map selection picks a squad.
3. **Drawn orders:** drag an arrow on the map to move a squad.
4. **Tower ward + win/lose:** both towers have a ward; the match ends when one
   breaks.

### Contracts (agreed by the manager, already in the code)

- **Signals** in `GameEvents`: `enemy_spell_telegraphed(spell, target_position,
  delay)`, `enemy_spell_cast(spell, target_position)`, `ward_changed(team,
  current, maximum)`, `match_ended(winner)`. Teams are `Unit.Team` values.
- **`Unit.squad_id`** (`int`, −1 = none). Spawner sets it; the map reads it.
- **`TowerWard`** (to be written by `gameplay`): a `Node3D` in group
  `tower_wards` with `team: Unit.Team`, `take_damage(amount)`, `is_broken()`.
  Units with no enemy in `aggro_range` advance on the enemy ward and attack it.
- The enemy tower mirrors the player's: `TowerRig` at `(0, 0, 80)`, so the
  enemy's sits at `(0, 0, −80)`.

### Work split

| Phase | Who | Task |
|---|---|---|
| 1 (parallel) | `gameplay` | Squads in `UnitSpawner` (opening army as 3 squads a side). `TowerWard` + units attacking it + `match_ended`. `EnemyWizard`: telegraphed Fireball at the densest friendly squad every ~8 s, with a ground marker during the delay. Enemy fireball damage to friendlies in `SpellEffects`. Tests for wards and squads. |
| 1 (parallel) | `interface` | Map: click selects a whole squad; drag an arrow from a squad to order it (replaces right-click). Draw squad markers. Ward bars and a match-over message in `scripts/ui/`. |
| 2 | manager | Wire `Main.tscn`: enemy tower + wards, `EnemyWizard`, HUD nodes. Run `qa`. Merge. Update `SETUP.md`. |
| 3 | you | Play it. Is it fun? |

**Status (2026-12-17):** phases 1 and 2 done and merged; all headless tests
pass. Headless, with no player input, the enemy wins in about two minutes —
the player's spells are meant to turn that around. **Phase 3, the playtest,
is next.** Its notes decide Milestone 2.

## Milestone 1.5 — scale up the battlefield (built 2026-12-17, awaiting playtest)

From the first playtest (2026-12-17): squads and drawn paths feel good, but the
field is cramped. The player wants room to manoeuvre and to *see* where the
enemy army is heading. Agreed numbers:

- **Towers 400 m apart** — friendly `TowerRig` and ward at `(0, 0, 200)`,
  enemy tower, ward and `EnemyWizard` at `(0, 0, −200)`. Was ±80.
- **Towers 60 m tall** — parapet floor at y = 60 (was 30); shaft, player and
  camera raised to match. Camera pitched further down so the field reads like
  a living map below.
- **Terrain ~1 km square**, regenerated in Blender (`art`, needs the `blender`
  MCP server — loaded from the repo's local `.mcp.json` at session start), with
  flat pads under **both** towers and a walkable battle floor between them.
- **Map and spawns follow:** `TacticalMap.world_bounds` covers the whole field;
  musters, `aggro_range` and EnemyWizard targeting re-checked for the new
  distances.
- **Readability:** soldiers are specks at 400 m, so each squad gets a numbered,
  team-coloured **banner floating above it in the 3D world**.
- **Pacing:** expect ~4–5 minute matches from the longer march; re-measure
  headless after the change.

Split: `art` (terrain, then tower placeholders), `gameplay` (spawns, wards,
wizard ranges, 3D squad banners), `interface` (map bounds, camera pitch);
manager wires `Main.tscn` positions and heights last.

## Open questions

- Does the enemy wizard also draw runes (visible to the player), or just cast?
- Reinforcements: summoned by rune, or bought from a menu on the map?
- Lanes or free movement — decide after the first squad playtest.

## References worth playing

- **Sacrifice** (2000) — wizards duelling, each commanding creatures and
  casting. The closest existing game to this pitch.
- **Clash Royale** — 1v1 match length, single-resource economy, lanes.
- **Total War** — squad-level orders that still feel tactical.
- **Black & White**, **Arx Fatalis** — gesture spellcasting.
