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

Rough role split: 1, 4 → `gameplay`; 2 → `gameplay` (squad logic) then
`interface` (map selection); 3 → `interface`. New signals agreed by the
manager first.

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
