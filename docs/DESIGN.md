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
  team-coloured **banner floating above it in the 3D world**. *(Removed
  2026-12-17 after playtest: the numbered flags on the map, where squads
  are ordered, are enough.)*
- **Pacing:** expect ~4–5 minute matches from the longer march; re-measure
  headless after the change.

Split: `art` (terrain, then tower placeholders), `gameplay` (spawns, wards,
wizard ranges, 3D squad banners), `interface` (map bounds, camera pitch);
manager wires `Main.tscn` positions and heights last.

## Milestone 2 — sketch: towers to take, ground that matters (idea stage)

From a design talk with the player (2026-12-17). Deliberately loose: core loop
first, numbers and rules settle once it can be played.

### Capturable towers (teleport points)

- **Neutral towers stand in the middle of the battlefield.** A team captures
  one by holding the ground around it with its army (capture-the-point).
- **The holder's wizard can teleport to it**, and casts from there with that
  tower's view of the field. This is how the wizard moves: from tower to
  tower, still stationary while on one — pillar 1 is untouched.
- **If the enemy takes it, it is theirs**: you lose the teleport, they gain it.
  Taking a tower extends your reach and cuts off theirs — a tug of war.
- Open: what happens to a wizard standing on a tower when it flips (forced
  back home? a fight on the parapet?). Is the home tower capturable, or is
  that still the ward?

### Economy (towers are resource nodes)

- **Each captured tower secures an area that feeds the wizard** — themed as a
  gold mine, a rare mineral, a gas vent, or a ley-line node.
- So a tower is both a teleport point and income: holding ground feeds your
  army, losing it starves you.
- **Decided (2026-12-17): mana stays the only resource.** Towers add mana
  income; there is no gold. Every summon competes with every spell for the
  same pool. Split into two resources later only if playtests find it too
  tight.
- Watch **snowballing** (pillar 4): first to grab towers may run away with the
  match. Possible brakes: towers far from home are harder to hold, income
  capped, comeback bonus for the side holding fewer.

### Summoning the army: cards

*(Superseded 2026-12-18: cards become figurines on the war table — see
Milestone 3. The sourcing rules below carry over.)*

There is no training system yet; this is how the army gets made.

- **Squads are summoned with cards**, each with a mana cost. Spending mana on
  a card is mana not spent on a spell.
- **Where cards come from — both (agreed 2026-12-17):**
  - a small **pre-match loadout**, the army you could field, chosen like a
    deck; plus
  - **bonus cards unlocked by the towers you hold**, themed by their terrain
    (a forest tower might give stealthy units, a river tower swimmers). Lose
    the tower, lose the card.
- Summoning must stay quick so it does not pull focus from drawing runes
  (pillar 1). Open: is a card played by tapping it, or by drawing a short
  rune? Does the player hold a hand drawn from the loadout, or always see the
  whole set? Where do the cards sit diegetically — in the book, on the map?

### Guards on the towers (idea, 2026-12-17)

The player wants **neutral mobs guarding the towers** — at the first ones, or
on every tower. A tower must be cleared of its guards before it can be
captured. Not built yet. Two cautions from the terrain research: creep camps
invite farming and pull toward micro (against pillar 2 and 3–5 minute
matches), so keep them small and fixed — a few guards per tower, no respawn
at first — and decide whether the *first* towers are guarded lightly (a
speed bump) or the centre heavily (a prize).

### Terrain that affects units

- **Rivers / water** slow units that wade through. *(Built 2026-12-17: the
  river slows waders to 40%, four bridges and the centre ford cross it. Water
  stays a rule, not a simulation, like other RTS games; a better water shader
  (ripples, depth colour, shore foam) is a later art task.)*
- **Some units cannot swim**, so **bridges** become natural choke points.
- **Forests / thick trees hide units** from the opponent — scouting and ambush.
  *(Rules agreed 2026-12-17: see Milestone 2b.)*
- **Poison zones** hurt units inside them — risk and reward, especially if a
  tower or resource sits inside one.
- Readability from the tower matters (pillar 2): each zone must read at a
  glance from 400 m, and on the paper map.
- Strongest fit with the pitch: **terrain spells can change** — freeze a river
  into a crossing, burn a forest to reveal what hides in it.

### Further terrain ideas

From a research pass over RTS, tactics, MOBA and wizard games (from
knowledge of those games, no web sources). The strongest theme: **terrain
that spells change, and that stays changed** — the battlefield becomes a
record of the runes cast on it, and terrain effects come in natural counter
pairs (pillars 1 and 3). Sacrifice does this.

Recommended first:

- **Ice bridge / frozen lake** — *Freeze* makes a crossing over the river,
  *Fireball* melts it and drowns whoever is on it. Cheap next to the planned
  river, counter built in, reads white-on-blue from 400 m.
- **Burnable forest and grass** — fire spreads and leaves bare scorched
  ground: hide in the forest, or burn it and lose the cover for both sides.
  *Rain* stops the spread.
- **High ground** — plateaus give bonus range and damage, one simple rule.
  *Raise Earth* / *Earthquake* lift or flatten one.
- **Ley lines / mana wells** — glowing lines whose nodes add mana regen.
  Ties mid-field control to mana, keeping one resource. Could sit under the
  capturable towers so the two ideas reinforce each other, a natural fit
  for the mana-only decision above.

Also worth considering: destructible walls that block arrows; roads (+30%
speed, orders snap to them); fog valleys (*Gust* / *Mist*); a dam that floods
the lowlands as a telegraphed comeback event; timed lava vents; contested
shrines giving a one-shot buff; mud after *Rain*.

Avoid: neutral creep camps as a core feature (farming busywork, pushes toward
micro, longer matches); fine line-of-sight rules on every ridge (the tower
already sees everything); many small capture points (keep ~3 large sites).
Technical caution: terrain spells should switch between pre-built states, not
deform a live heightmap — new colliders need a physics frame before raycasts
see them.

## Milestone 2a — capturable towers

**Scale (2026-12-17, after playtest): the battlefield was 1.5× bigger, then doubled again** — terrain 3 km, home towers at z = ±600 (1.2 km apart), muster at ±525, map bounds 1.5 km. The point is that each tower gives a different view, so teleporting means something. Soldiers run 10 / 8.5 m/s (were 6 / 5) to keep a crossing near 2 min. Distances in the table below are the scaled ones. Home towers are 90 m tall, capture towers 60 m. Expect longer matches; re-measure. (built 2026-12-17, awaiting playtest)

First slice of the Milestone 2 sketch: neutral towers a squad can take, and a
wizard who can teleport to the ones their side holds. Cards and terrain
effects come after. The player asked for sensible defaults; these are them,
all exported so a playtest can retune them.

**Layout — five neutral towers, point-symmetric so neither side is favoured.** Playtest note: with one centre tower both armies fought over it at once, so each side now has two towers of its own to take first; the armies meet around the centre only after that.

| Tower | Position | Note |
|---|---|---|
| Home West / Home East | (∓420, 0, 260) | The player's two own-half towers, out on the flanks, ~540 m from home. Teleporting here shows the field side-on (their `look_target` is the map centre). |
| Enemy West / Enemy East | (∓420, 0, −260) | The enemy's, mirrored. |
| Centre | (0, 0, 0) | On the river. Its flat pad dries a ford through the channel — a natural crossing to fight over. |

Each is a full 60 m tower like the home towers, so the view from it matches.
Home towers cannot be captured; they keep their wards.

**Capturing:**

- A **25 m capture circle**, drawn on the ground and on the map.
- **One team's living soldiers alone in the circle** move the tower toward
  that team. A lone soldier takes **15 s** to take a neutral tower; each extra
  soldier adds 50%, capped at double speed, so a full 3-man squad takes
  7.5 s. Flipping an enemy tower drains it to neutral first: 15 s for a squad.
- **Both teams in the circle: frozen.** Contested ground never moves.
- **Nobody in the circle:** progress drifts back to the holder (or to empty
  if neutral) over ~30 s, so a half-finished capture does not stick.
- Holding a tower gives **+1.5 mana/s** (base regen is 6/s) — the first,
  small taste of the mana-only economy.

**Teleporting:**

- **Double-click a tower on the map** that your side holds to teleport
  there. Your home tower is always a valid target; **H** also returns home.
  Double-click, not single, so selecting a squad next to a tower never
  teleports by accident.
- **4 s cooldown**, a short fade, no mana cost. You arrive at the same spot on
  the parapet as at home, facing the enemy's home tower.
- **If the tower you stand on is lost, you are thrown back home at once**,
  with a "Tower lost" message. Nobody fights on a parapet.
- A prepared spell is cancelled by a teleport; a half-drawn rune survives.

**Known gaps in this slice:** the enemy side has no plan for towers — its
soldiers only take the centre tower if their march happens to cross it, and
the enemy wizard never teleports. The enemy wizard's target is still the
player's army, wherever the player stands.

### Contracts (manager, in the code before agents start)

- **Signals** in `GameEvents`: `tower_owner_changed(tower, new_owner,
  previous_owner)`, `teleport_requested(tower)`, `player_teleported(tower)`.
  Owners are `Unit.Team` values or `CaptureTower.NEUTRAL` (−1). A `tower`
  argument of `null` means the player's home tower.
- **`CaptureTower`** (`gameplay`, `scripts/world/CaptureTower.gd`): a
  `Node3D` in group `capture_towers` with `owner_team: int`,
  `capture_team: int` (who is filling it, or −1), `capture_amount: float`
  (0–1 toward `capture_team`), `capture_radius: float`, `display_name:
  String`, and `stand_transform() -> Transform3D` — the global transform the
  player node takes on arrival.
- **`PlayerController`** (`interface`) owns teleporting: it answers
  `teleport_requested`, emits `player_teleported`, adds tower mana income, and
  returns home on `tower_owner_changed`. The map only emits the request.

| Phase | Who | Task |
|---|---|---|
| 1 (parallel) | `gameplay` | `CaptureTower`: capture rules, owner signal, placeholder shaft + parapet, capture ring and team flag. Headless test. |
| 1 (parallel) | `interface` | Teleport, home key, cooldown, bounce-home, mana income in `PlayerController`. Tower icons with owner colour, capture progress and "you are here" on the map; double-click to request. "Tower lost" message. |
| 2 | manager | Pads in `Battlefield.pad_positions`, three towers in `Main.tscn`, `qa`, merge, `SETUP.md`. |

## Milestone 2b — stealth forest (built 2026-12-17, awaiting playtest)

Ground that hides an army, and fire as the answer to it (pillar 3). The
first terrain feature to give a spell a second job: Fireball damages *and*
reshapes the field, and the field stays changed.

**Rules (agreed with the player):**

- **Hidden means hidden from the opponent.** An enemy soldier inside an
  unburned forest is not drawn in the 3D view and has no token on the map or
  the war table. The enemy wizard cannot pick it as a Fireball target.
  The same rule hides the player's soldiers from the enemy AI. The player still
  sees their own hidden soldiers, marked as hidden on the map.
- **What reveals a hidden soldier:**
  - it **attacks** (a swing or an arrow) — revealed for a few seconds
    (start at 5 s);
  - an **enemy soldier comes within ~30 m** — revealed while one stays that
    close;
  - its **forest burns** — the cover is gone for good.
- **Fire burns the forest.** A Fireball whose blast reaches a forest sets that
  patch on fire. The Fireball deals its normal blast damage, but the burning
  forest adds **no extra damage**: it only reveals what was hiding.
- **Burned stays burned** for the rest of the match: scorched bare ground, no
  cover for either side. Each burn is a real decision, because the burner
  loses that cover too.
- **Placement:** a few large patches, **point-symmetric** like the towers,
  near the flank towers (±420, ±260) and the bridges, where an ambush
  matters. Exact shapes and sizes are tuned in play; every patch must read as
  one dark mass from 400 m and on the paper map (pillar 2).
- **Looks:** simple trees built in code first (cone or ball on a stick,
  drawn with a MultiMesh), like the other placeholders. Swap in a CC0
  low-poly tree set (Poly Haven / Poly Pizza through the `blender` MCP
  server) once the rules play well.

**Open:**

- Does a burn spread across the patch over a few seconds, or take the whole
  patch at once? Start with the whole patch at once over ~3 s, then reveal.
- Do units move more slowly in a forest? Not for now: one rule per zone.
- Is a forest ever a tower's bonus card terrain ("stealthy units")? Later,
  with cards.

### Contracts (manager adds these before agents start)

- **Signals** in `GameEvents`: `forest_burned(forest: Node3D)` and
  `unit_concealment_changed(unit: Node3D, hidden: bool)`.
- **`ForestPatch`** (`gameplay`, `scripts/world/ForestPatch.gd`): a `Node3D`
  in group `forests` with `radius: float` (a circle to start; a polygon only
  if playtests ask), `is_burned: bool`, `contains(point: Vector3) -> bool`,
  `burn()`.
- **`Unit.is_hidden() -> bool`** and **`Unit.reveal(seconds: float)`**. Every
  "who can see this soldier" check goes through `is_hidden()`: map tokens,
  war-table tokens, the 3D visual, EnemyWizard and EnemyCommander targeting.
- **`ForestVisual`** (`art`, `scripts/world/ForestVisual.gd`): child of a
  `ForestPatch`, scatters trees inside its radius and swaps to a scorched
  look on `forest_burned`.

### Work split

| Phase | Who | Task |
|---|---|---|
| 0 | manager | Add the two signals to `GameEvents`. Give `ForestVisual.gd` to `art` and `ForestPatch.gd` to `gameplay` in the ownership table in `CLAUDE.md`. *(Done 2026-12-17.)* |
| 1 (parallel) | `gameplay` | `ForestPatch`, `Unit.is_hidden()` and `reveal()`, the three reveal rules, Fireball burning patches in `SpellEffects`, hiding enemy soldiers' 3D visual, EnemyWizard and EnemyCommander skipping hidden targets. Headless test: a soldier hides, is revealed by an approaching enemy, by attacking, and by a burn. |
| 1 (parallel) | `art` | `ForestVisual`: MultiMesh placeholder trees, burned look. Check that a patch reads as one dark mass from the tower at 400 m. |
| 1 (parallel) | `interface` | Forest patches on the map and the war table relief, scorched when burned. No tokens for hidden enemy squads; the player's own hidden squads marked as hidden. |
| 2 | manager | Place the mirrored patches in `Main.tscn`, run `qa`, merge, update `SETUP.md`. |
| 3 | you | Play it: is ambush fun, and is burning a forest worth the cover you lose? |

## Feedback pass 1 — Fireball feel (built 2026-12-18; playtest: flight good, impact and sound "fine, looks okay" after two revisions)

From a talk with the player about feedback and game feel (prompted by the
Unite Copenhagen talk "How to design with feedback and game feel in mind").
The principle, for this game: **short feedback** answers every action
at once and makes it feel powerful; **long feedback** (towers held, cards
unlocked, a field scarred by your spells) gives the match a direction. Short
feedback is the thinnest part of the game today: a Fireball lands as a
translucent sphere, with no sound, no shake and no visible result. The game
has no audio at all. Fireball is the signature move, so it goes first.

**What a Fireball should do to the senses, in order:**

1. **Cast:** a snap in the book when the rune is recognised; a small recoil of
   the camera and a whoosh as the ball leaves the hand.
2. **Impact:** a bright flash and light, a burst of fire, a dust shockwave
   ring racing out along the ground, a smoke column readable from 400 m+, and
   a boom. Shake the camera, scaled by distance and by how much it hit.
3. **Result:** soldiers in the blast are thrown outward; the killed ones fly.
   A brief popup at the impact says what it did (e.g. "×3"). A scorch mark
   stays on the ground for the rest of the match, the long-feedback echo of
   each cast.
4. **The enemy's Fireball** gets the same impact and result treatment, so
   being hit reads as clearly as hitting.

Sounds are generated in code for now, like the placeholder geometry: no audio
files to license yet. Real sounds replace them later behind the same seam.

**Later, not in this pass:** rune quality scaling the blast (a clean rune
hits harder and looks bigger, see "Spells"), the same treatment for Shield,
Lightning and Rally, and long-feedback rewards (tower capture fanfare, cards).

### Contracts (manager, in the code before agents start)

- **Signal** in `GameEvents`: `fireball_detonated(position, radius,
  caster_team, hits, kills)`, emitted by `SpellEffects` after damage, for
  both sides' Fireballs.
- **`Unit.knock_back(from: Vector3, strength: float)`** (`gameplay`): a short
  outward shove away from `from`; a soldier killed by a blast is flung.
- **`FireballImpactFx`** (`art`, `scripts/world/FireballImpactFx.gd`): one
  `Node3D` in `Main.tscn` that listens for `fireball_detonated` (explosion,
  shockwave, smoke, scorch, boom) and `spell_cast` (launch whoosh).
  `SpellEffects` stops spawning its sphere flash for Fireball.

### Work split

| Phase | Who | Task |
|---|---|---|
| 0 | manager | Signal in `GameEvents`. *(Done.)* |
| 1 (parallel) | `gameplay` | Emit `fireball_detonated` with hits and kills; drop the Fireball sphere flash; `Unit.knock_back`, death fling; tests. |
| 1 (parallel) | `art` | `FireballImpactFx`: explosion, ground shockwave, smoke column, lasting scorch, procedural boom and whoosh. |
| 1 (parallel) | `interface` | Rune-recognised snap in the book; camera recoil on cast; camera shake on `fireball_detonated`; result popup ("×3"). |
| 2 | manager | `FireballImpactFx` node in `Main.tscn`, `qa`, merge, `SETUP.md`. |
| 3 | you | Play: does landing a Fireball feel good? |

## Milestone 3 — summoning with figurines (built and playtested 2026-12-18: summoning "feels good"; snap-to-tower placement and the castle double-click fix accepted)

From a talk with the player (2026-12-18): **instead of cards, the army is
summoned with small figurines that look like the units, placed on the war
table** — the 3D miniature of the battlefield the player already uses to
order squads. This is the biggest gap in the game: today a match has no way to
raise new troops after the opening army.

**Why it fits:** it is diegetic like the book and the table; it reuses the
table, so summoning and ordering are the same place and the same hand; a
figurine standing on the table *is* the squad's token, so placing one is
both summoning and the first order. It also gives long feedback: the
collection of figurines you can field grows with the towers you hold.

**What carries over from the card sketch (agreed 2026-12-17):**

- One resource: **each figurine costs mana**, the same pool as spells. Every
  squad summoned is a spell not cast.
- **Where figurines come from — both:** a small **pre-match loadout** (the army
  you could field), plus **bonus figurines unlocked by towers you hold**,
  themed by their terrain (a forest tower gives stealthy units, a river tower
  swimmers). Lose the tower, lose the figurine: you can summon no more of
  that type, but **squads already summoned from it stay** (decided
  2026-12-18).
- Summoning must be **quick** so it does not pull focus from drawing runes
  (pillar 1).

**Rough shape, to be confirmed:**

- A **rack or tray of figurines at the edge of the war table**, one per unit
  type in the loadout, plus tower bonuses appearing and disappearing as
  towers change hands. Each shows its mana cost; ones you cannot afford look
  greyed / cracked.
- **Pick one up and drop it on the table** to summon that squad. The squad
  appears in the world at the matching spot (or marches in from a muster
  point — see open questions) after a short summon delay, with a visible
  effect so it reads from the tower.
- A **cooldown per figurine type**, so the strongest unit cannot be spammed.
- The enemy wizard summons by the same rules, so its army grows too.

**Decided (2026-12-18, with the player):**

1. **Placement: snaps to your towers.** *(Changed after the first playtest,
   2026-12-18; was "drop anywhere, march".)* A carried figurine snaps to the
   nearest of **your summon points**: the castle muster, or a captured tower
   you hold. That point lights up while you carry it. Dropping it anywhere on
   the board summons there. The squad appears at that point after the delay
   and **holds** until you order it. Placing is the summon; ordering is a
   second step. Towers matter as forward summon points.
2. **Cost and timing:** **Footmen 50 mana, Archers 60** (two Fireballs). A
   **3 s summon delay** with a visible effect at the summon point. A
   **cooldown per figurine**: 15 s for Footmen, 20 s for Archers. With no
   spells cast, that is about one squad every 8–10 s at base regen.
   Summoned squads are full size: 10 footmen or 8 archers.
3. **Units: just Footmen and Archers** in the first build. No tower bonus
   figurines and no loadout picker yet. Unlocks come in a later step, once
   the loop plays well. Keep the data shaped so a figurine can name a tower
   that unlocks it. Losing that tower only stops new summons of it; its
   squads on the field stay.
4. **Squad cap: 5 living squads a side.** A squad counts until its last
   soldier dies. A figurine greys out at the cap.
5. **Look: procedural figurines.** `art` builds a sword-bearer and a bowman
   in code. They stand in a tray along the table's near edge, each with its
   mana cost on a tag, and grey out or crack when you cannot afford them (or
   while cooling down, or at the cap). The squad's token on the board takes
   the same figure. Carved Blender models come later, behind the same seam.
6. **Enemy: mirrors the player's pool.** The enemy gets the same mana pool
   (100 max, 6/s plus 1.5/s per tower held). **Its Fireballs now cost 25**
   from that pool, and it summons by the same rules (costs, cooldowns, cap,
   nearest summon point). It summons roughly 2 Footmen for every 1 Archer,
   aims at the front, and `EnemyCommander` takes the new squad over. Every
   enemy cast is a squad it did not summon.

Still to watch in play: whether 50/60 crowds out spells; how the cap feels;
whether summoning only at towers keeps the front too far from home when
you hold none.

### Contracts (manager, in the code before agents start)

- **Signals** in `GameEvents`:
  - `summon_requested(figurine_id: StringName, destination: Vector3)`: the
    player dropped a figurine. Emitted by the war table (`interface`) and
    answered by `PlayerController`, like `teleport_requested`.
  - `squad_summon_started(team, figurine_id, origin, destination, delay)`: a
    summon was paid for and is on its way. `art` plays the summon effect at
    `origin`. Emitted by `Summoner` for both sides.
  - `squad_summoned(team, squad_id, figurine_id, units)`: the squad stands on
    the field. Emitted by `Summoner`.
  - A refused summon reuses `cast_failed(null, reason)`, the notice path
    `MatchHud` and the spellbook already show.
- **`FigurineData`** (`gameplay`, `scripts/core/FigurineData.gd`, Resource):
  `id: StringName`, `display_name`, `role: int` (`Unit.Role`), `squad_size`,
  `mana_cost`, `cooldown`, `summon_delay`, `unlocked_by: StringName` (empty =
  always available; unused for now). **`FigurineLibrary`** (static,
  `scripts/core/FigurineLibrary.gd`): `all() -> Array[FigurineData]`,
  `get_figurine(id) -> FigurineData`. Ids: `&"footman"`, `&"archer"`.
- **`Summoner`** (`gameplay`, `scripts/world/Summoner.gd`): one `Node3D` in
  `Main.tscn` (`World/Summoner`, group `summoner`), holding a `UnitSpawner`
  reference. It owns cooldowns, the cap and summon points. It **does not
  touch mana**: the caller pays.
  - `refusal(team: int, figurine_id: StringName) -> String`: `""` if allowed,
    else a short reason ("squad cap", "cooldown 4 s"). Mana is not checked.
  - `summon(team: int, figurine_id: StringName, destination: Vector3) -> bool`:
    starts the cooldown, picks the origin, emits `squad_summon_started`,
    deploys the squad after `summon_delay` through
    `UnitSpawner.deploy_squad`, orders it to `destination`, and emits
    `squad_summoned`. A friendly summoned squad counts as player-ordered
    (`FriendlyCommander` leaves it alone). An enemy one is handed to
    `EnemyCommander`.
  - `cooldown_remaining(team, figurine_id) -> float`, `cooldown_fraction(team,
    figurine_id) -> float` (1 = just used, 0 = ready), `squad_count(team) ->
    int` (living squads, pending summons included), `max_squads: int = 5`,
    `summon_origin(team, destination) -> Vector3`.
- **`ManaPool`** (`gameplay`, `scripts/world/ManaPool.gd`): a `Node` with
  `team`, `max_mana`, `regen_per_second`, `per_held_tower`, `current`,
  `can_afford(amount)`, `spend(amount) -> bool`. It is used for the enemy
  only: `World/EnemyMana`. `EnemyWizard` spends 25 per Fireball from it (and
  waits if it cannot afford one). `EnemyCommander` with `auto_summon = true`
  spends the rest on figurines. The player's mana stays in
  `PlayerController`.
- **`PlayerController`** (`interface`) answers `summon_requested`: it checks
  `Summoner.refusal()` and its own mana, spends `mana_cost`, and calls
  `Summoner.summon(FRIENDLY, …)`. On a refusal it emits `cast_failed(null,
  reason)`.
- **`Figurine`** (`art`, `scripts/world/Figurine.gd`): a `Node3D` whose
  origin is its base. `set_figurine(id: StringName)`, `set_team(team)`,
  `set_cost(mana: int)`, `set_available(on: bool)` (greyed or cracked when
  off), `set_cooldown(fraction: float)`, `set_held(on: bool)` (lifted, with a
  glow), and `pick_radius() -> float`, which the table uses for hit-testing.
- **`WarBoard`** (`art`) gains the tray: `tray_slot_count() -> int`,
  `tray_slot_global(index) -> Vector3`. **`SquadToken`** (`art`) gains
  `set_figurine(id: StringName)`, so a squad's token is the same figure.
- **`SummonFx`** (`art`, `scripts/world/SummonFx.gd`): one `Node3D` in
  `Main.tscn` that plays a summoning effect at `origin` for `delay` seconds on
  `squad_summon_started`, readable from the tower at 600 m+, in team colour.
- **`WarTableTokens`** (`interface`) runs the tray: it fills it with one
  `Figurine` per `FigurineLibrary` entry, updates availability from mana,
  cooldown and cap every frame, and handles press–drag–release from a tray
  figurine onto the board. A release on the board emits `summon_requested`.
  A ghost figurine stays where it was dropped until `squad_summoned`.

### Work split

| Phase | Who | Task |
|---|---|---|
| 0 | manager | Signals in `GameEvents`. *(Done.)* New files are owned as named in the contracts above. |
| 1 (parallel) | `gameplay` | `FigurineData`, `FigurineLibrary`, `Summoner`, `ManaPool`; enemy Fireball cost; enemy summoning in `EnemyCommander`; tests (cap, cooldown, origin choice, delayed spawn, enemy summons over time). |
| 1 (parallel) | `art` | `Figurine`, tray in `WarBoard`, `SquadToken.set_figurine`, `SummonFx`. |
| 2 | `interface` | Tray input, drag and drop, ghost, availability; `PlayerController` summon handler; a `squad_summoned` notice. Built on the merged phase 1. |
| 3 | manager | `Summoner`, `EnemyMana`, `SummonFx` in `Main.tscn`; `qa`; merge; `SETUP.md`; headless pacing re-measure. |
| 4 | you | Play: is summoning quick, and does mana feel tight in a good way? |

## Open questions

- Does the enemy wizard also draw runes (visible to the player), or just cast?
- Reinforcements: summoned by figurines on the war table (Milestone 3,
  rules decided 2026-12-18).
- Lanes or free movement — decide after the first squad playtest.

## References worth playing

- **Sacrifice** (2000) — wizards duelling, each commanding creatures and
  casting. The closest existing game to this pitch.
- **Clash Royale** — 1v1 match length, single-resource economy, lanes.
- **Total War** — squad-level orders that still feel tactical.
- **Black & White**, **Arx Fatalis** — gesture spellcasting.
