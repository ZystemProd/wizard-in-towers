# Wizard in Towers — foundation setup

Godot 4.8, Forward+, Jolt physics.

`scenes/Main.tscn` is built, wired and set as the project's main scene. Press
**F5** and it runs.

The spellbook and the tactical map are **not** screen-space UI panels. They are
objects in the 3D world — a page held in front of you and a map lying on the
parapet stone — following the concept art. Section 2 explains how that works,
because it is the one genuinely unusual thing in this codebase.

---

## 1. What each script does

| File | Node type it goes on | Responsibility |
|---|---|---|
| `scripts/core/GameEvents.gd` | *autoload* | Global signal bus. The only thing the subsystems share. |
| `scripts/core/SpellData.gd` | Resource | One spell: id, cost, cooldown, targeting mode, gesture template. |
| `scripts/core/SpellLibrary.gd` | static class | The list of spells. Add new ones here. |
| `scripts/core/GestureRecognizer.gd` | static class | Stroke → shape matching. Pure maths, no nodes. |
| `scripts/player/PlayerController.gd` | `Node3D` | Camera owner, focus, screen→world raycasts, input routing, mana. |
| `scripts/ui/DiegeticSurface.gd` | `Area3D` | Renders a Control onto a quad in the world and routes mouse input back into it. |
| `scripts/ui/SpellbookDrawer.gd` | `Control` | The page. Captures and draws the stroke, asks for a match. |
| `scripts/ui/TacticalMap.gd` | `Control` | The map. 2D paper ↔ 3D world coordinates, RTS selection. |
| `scripts/ui/DebugSpawnPanel.gd` | `PanelContainer` | Screen-corner test panel. Not diegetic, meant to be deleted. |
| `scripts/world/TowerParapet.gd` | `Node3D` | Procedural crenellated tower top. Placeholder for the Blender model. |
| `scripts/world/Unit.gd` | `CharacterBody3D` | A soldier: orders, target selection, attacking, dying. |
| `scripts/world/SoldierVisual.gd` | `Node3D` | Procedural box soldier with a swinging weapon arm. Placeholder. |
| `scripts/world/HealthBar3D.gd` | `Node3D` | Camera-facing bar above a unit. **Unused** since 2026-12-17: the unit scenes no longer carry one, and each squad's health shows as a bar over its flag on the map instead. `Unit` still drives one if a scene adds it. |
| `scripts/world/Arrow.gd` | `Node3D` | An arrow in flight. Parametric, not a physics body. |
| `scripts/world/UnitSpawner.gd` | `Node3D` | Places units at the correct ground height. |
| `scripts/world/SpellEffects.gd` | `Node3D` | Placeholder VFX + damage so the loop is playable today. |
| `scripts/world/ShieldDome.gd` | `Node3D` | A cast Shield: a damage pool friendly units inside it draw on first. |
| `scripts/world/TowerWard.gd` | `Node3D` | A tower's health. Units attack the enemy's; when one breaks the match ends. |
| `scripts/world/MainBase.gd` | `Node3D` | Dresses a home tower as the main base: foundation, four turrets, team banner. Home towers stand on 30 m hills, so a 60 m shaft puts the player at 90 m, over the 60 m capture towers. |
| `scripts/world/CaptureTower.gd` | `Node3D` | A neutral mid-field tower: capture rules, owner flag and ring, where the player stands on arrival. |
| `scripts/world/EnemyWizard.gd` | `Node3D` | The opponent: a telegraphed Fireball at your densest cluster every 8 s. |
| `scripts/world/FireballProjectile.gd` | `Node3D` | The flying Fireball: arc, glow, smoke trail; calls back on arrival. |
| `scripts/world/ForestPatch.gd` | `Node3D` | A circle of forest cover (group `forests`): `contains()`, `burn()`. Rules only; burned stays burned. |
| `scripts/world/ForestVisual.gd` | `Node3D` | Child of a ForestPatch: MultiMesh placeholder trees on the terrain, 3 s burn, scorched end state. |
| `scripts/world/FireballVisual.gd` | `Node3D` | The Fireball in flight: teardrop flame head, soft core, braided trail ribbon, sparks. |
| `scripts/world/FireballImpactFx.gd` | `Node3D` | Everything seen and heard when a Fireball lands: fire, dust, smoke, scorch, boom; whoosh on cast. |
| `scripts/world/EnemyCommander.gd` | `Node` | Orders enemy squads to the nearest tower the enemy does not hold yet; releases them to attack the ward when none is left. |
| `scripts/core/FigurineData.gd` | Resource | One summonable figurine: role, squad size, mana cost, cooldown, delay. |
| `scripts/core/FigurineLibrary.gd` | static class | The list of figurines (footman, archer). |
| `scripts/world/Summoner.gd` | `Node3D` | Summons squads for both sides: cooldowns, 5-squad cap, summon points. Never touches mana. |
| `scripts/world/ManaPool.gd` | `Node` | The enemy's mana: regen, tower income, a reserve for its Fireball. |
| `scripts/world/Figurine.gd` | `Node3D` | A procedural miniature (footman / archer) for the war-table tray and squad tokens. |
| `scripts/world/SummonFx.gd` | `Node3D` | Rune circle, light column and burst where a summoned squad appears. |
| `scripts/ui/WarTableSummoning.gd` | `Node` | The war-table figurine tray: availability, pick up, drag, drop to summon, ghosts. |
| `scripts/ui/SquadOrders.gd` | static class | Squad maths for the map: grouping, centroids, formation-keeping orders. |
| `scripts/ui/ImpactPopups.gd` | `Control` | "×N" / "−N" result popups at Fireball impacts. Created in code by PlayerController. |
| `scripts/ui/MatchHud.gd` | `Control` | Screen-space ward bars and the Victory/Defeat message. |
| `tests/gesture_bench.gd` | — | Headless benchmark for tuning the match threshold. |
| `tests/*_test.gd` | — | Headless tests: shield, squad, ward, enemy wizard, enemy commander, map, path, terrain, capture, teleport, fireball, fireball feel, forest. Each loads `tests/cases/*_case.gd` at runtime. |

Nothing calls anything else directly across subsystems. The spellbook announces
"a circle was drawn"; `PlayerController` decides that means arming Shield; the
map never hears about it.

> Naming note: Godot's style guide wants `snake_case.gd` file names. These use
> `PascalCase.gd` because that is how you asked for them. Pick one before the
> file count grows.

---

## 2. The node tree

```
Main                                    (Node3D)
├── World                               (Node3D)
│   ├── WorldEnvironment                sunset sky + light haze
│   ├── Sun                             (DirectionalLight3D)  low, warm, backlit
│   ├── Battlefield                     ← ProceduralTerrain.gd: 3 km square height field,
│   │                                     trimesh collider on layer 1, water ribbon (no collider)
│   ├── Forests                         six ForestPatch nodes, point-symmetric (Home*/Enemy*),
│   │   └── HomeFlank … EnemyOuter        each with a ForestVisual child "Trees"; placed before
│   │                                     TowerRig so WarBoard finds them when it builds its relief
│   ├── TowerRig                        (Node3D)  at (0, 30, 600), on a 30 m hill
│   │   ├── TowerShaft                  (MeshInstance3D) placeholder cylinder
│   │   ├── Parapet                     ← TowerParapet.gd, floor surface at y = 60 of its rig (home rigs sit at y = 30 on a hill)
│   │   └── Player                      ← PlayerController.gd, at (0, 62.2, −3.6) of its rig, 92.2 m above sea level
│   │       ├── CameraPivot             (Node3D) pitched −20°
│   │       │   └── Camera3D            the first-person camera (mouse look turns CameraPivot)
│   │       │       └── SpellbookSurface  ← DiegeticSurface.gd   collision_layer 16
│   │       │           ├── SpellbookViewport   (SubViewport, 512 × 336)
│   │       │           │   └── SpellbookPage   ← SpellbookDrawer.gd
│   │       │           └── BookModel           book_left_hand.glb
│   │       └── WarBoard                ← WarBoard.gd, at (1.2, −1.3, 0): the war table to the wizard's right
│   │           └── MapViewport         (SubViewport, 1024 × 1024, transparent) — the ink overlay
│   │               └── MapPaper        ← TacticalMap.gd (overlay_mode set on at startup)
│   ├── Units                           (Node3D)  empty; filled at runtime
│   ├── Projectiles                     (Node3D)  group "projectile_root"
│   ├── UnitSpawner                     ← UnitSpawner.gd
│   ├── SpellEffects                    ← SpellEffects.gd
│   ├── EnemyTowerRig                   (Node3D) at (0, 30, −600): placeholder shaft + parapet
│   ├── FriendlyWard                    ← TowerWard.gd, team 0, at (0, 30, 600)
│   ├── EnemyWard                       ← TowerWard.gd, team 1, at (0, 30, −600)
│   ├── EnemyWizard                     ← EnemyWizard.gd, at (0, 30, −600)
│   ├── EnemyCommander                  ← EnemyCommander.gd
│   └── CaptureTowers                   (Node3D)
│       ├── CentreTower                 ← CaptureTower.gd, at (0, 0, 0)
│       ├── HomeWestTower / HomeEastTower     ← CaptureTower.gd, at (∓420, 0, 260)
│       └── EnemyWestTower / EnemyEastTower   ← CaptureTower.gd, at (∓420, 0, −260)
└── UI                                  (CanvasLayer)
    └── HUD                             (Control) full rect, mouse_filter IGNORE
        ├── Reticle                     (Control) crosshair, mouse_filter IGNORE
        ├── DebugPanel                  ← DebugSpawnPanel.gd, F1 toggles
        └── MatchHud                    ← MatchHud.gd, full rect, mouse_filter IGNORE
```

**No units are placed by hand.** `UnitSpawner` deploys the opening armies on the
first physics frame, and the debug panel adds more. It has to wait for that
frame: the terrain's collider is in the tree during `_ready()` but the physics
space has not been stepped yet, so a ray cast at it finds nothing and every
soldier is dropped at height zero.

Arrows live under `Projectiles`, not under the archer who fired them, because a
shot has to outlive the man who loosed it. `Unit` finds that container through
the group name and falls back to the scene root.

The two surfaces are children of the **camera**, so they stay locked to the view
the way held objects would, and mouse look carries them round with your gaze.

### How a 2D interface ends up on a book page

`DiegeticSurface` is the whole trick, and it runs in two directions.

**Outward — pixels onto geometry.** A `SubViewport` renders an ordinary
`Control` off-screen, exactly as if it were a normal 2D UI. That viewport's
texture is painted onto a quad mesh in the world. The quad and its collision box
are generated at runtime from `size`, so the visible surface, the thing rays hit,
and the coordinate maths can never drift apart.

**Inward — mouse back into pixels.** `PlayerController` casts a ray from the
cursor, hits the surface's collider, and converts the hit point to viewport
pixels. It then rewrites the event's position and pushes it into the SubViewport,
where the Control receives it as a perfectly normal click.

```
mouse position ──ray──▶ surface collider ──local XY──▶ uv ──▶ viewport pixels
                                                                    │
                                                            push_input()
                                                                    ▼
                                                     SpellbookDrawer._gui_input
```

**`SpellbookDrawer` and `TacticalMap` needed no changes for any of this.** They
still work in their own local pixel space and have no idea they are being
displayed on a book page. That is the payoff for keeping them as plain Controls.

Two details worth knowing:

- **Input routing is explicit.** With a screen-space HUD, a `Control` with
  `mouse_filter = STOP` swallows clicks for you. Here there is no Control under
  the cursor, so `PlayerController._route_surface_input()` offers every mouse
  event to the surfaces first and only aims at the battlefield with what they
  decline. The surface that took the last press keeps receiving events until the
  button comes up, so a stroke running off the edge of the page still finishes on
  the page instead of casting a spell.
- **The surfaces live on their own physics layer** (layer 5, mask `16`), kept out
  of `PlayerController.target_mask`. The book is physically between your eye and
  the battlefield, so without that separation every spell would land on the book.

---

## 3. Building it by hand

If you would rather construct the tree yourself than inherit `Main.tscn`:

1. **Autoload.** *Project Settings → Globals → Autoload*, add
   `res://scripts/core/GameEvents.gd` as `GameEvents`. Do this first — every
   other script refers to it and will not compile without it. (Already set.)
2. **Physics layers.** *Project Settings → Layer Names → 3D Physics*: 1 `Terrain`,
   2 `Friendly Units`, 3 `Enemy Units`, 4 `Spell Volumes`, 5 `Interface Surfaces`.
   (Already set.) Labels only, but the default masks assume this order.
3. **Scene root.** `Node3D` named `Main`, with a `World` child.
4. **World.** `WorldEnvironment` with a sky, a `DirectionalLight3D` with
   shadows reaching 700 m (`directional_shadow_max_distance`; the 100 m default
   leaves the far field unshadowed), and a `Node3D` named `Battlefield` running
   `ProceduralTerrain.gd`, placed **before** `UnitSpawner` in the tree.
5. **Tower.** `TowerRig` (`Node3D`) at `(0, 0, 300)`, a placeholder 60 m cylinder on a 30 m hill (`pad_positions` y = 30; rig, ward and wizard at y = 30),
   and a `Node3D` named `Parapet` at `(0, 60, 0)` running `TowerParapet.gd`.
6. **Player.** Under `TowerRig`, a `Node3D` at `(0, 62.2, -3.6)` running
   `PlayerController.gd` — leaning on the parapet, not standing back from it, or
   the wall hides the near ranks. Under it `CameraPivot` rotated `−20°` on X, and
   under that a `Camera3D` with *Current* on, *Near* 0.02, *Far* 3000.
7. **Surfaces.** Under `Camera3D`, add two `Area3D` nodes running
   `DiegeticSurface.gd`, `collision_layer = 16`, `collision_mask = 0`:

   | | Position | Rotation° | Size.x | SubViewport |
   |---|---|---|---|---|
   | `SpellbookSurface` | (−0.30, −0.02, −0.52) | (−34, 6, −3) | 0.32 | 512 × 336 |

   The book's −34° pitch is what makes you look *down* onto the open spread
   rather than at it face-on, matching the `BK_001_LH` concept sheet. Its page
   is a 1.52:1 spread (0.32 × 0.21 m), not 4:3.

   Give each a `SubViewport` child with *Update Mode* = **Always**, and inside
   that a full-rect `Control` running `SpellbookDrawer.gd` / `TacticalMap.gd`.
   Only `size.x` matters — the height is derived from the viewport's aspect.
8. **Armies.** Under `World`, three empty nodes: `Units` (where soldiers are
   parented), `Projectiles` (**add it to the group `projectile_root`** — arrows
   look for it by that name), and `UnitSpawner` running `UnitSpawner.gd` with
   `scenes/units/Footman.tscn` and `Archer.tscn` assigned and `units_root`
   pointing at `Units`. Place no soldiers by hand; the spawner does it.
9. **Reticle and debug panel.** A `CanvasLayer` `UI` → `Control` `HUD` (full
   rect, `mouse_filter = Ignore`) → a 26 × 26 `Control` `Reticle` holding two
   thin `ColorRect`s, and a `PanelContainer` `DebugPanel` running
   `DebugSpawnPanel.gd` at the top left. `Reticle` starts hidden and is
   `Ignore`; `DebugPanel` must be `Stop`, or clicks meant for its buttons fall
   through and cast a spell at the battlefield behind it.
10. **Wire the exports.** On `Player`: Camera, Camera Pivot, Spellbook Surface,
    War Board, Reticle. On `MapPaper`: Camera → the same `Camera3D`
    (`../../../CameraPivot/Camera3D`), which draws the view cone on the map. On `DebugPanel`:
    Spawner → `World/UnitSpawner`.

> Hand-editing `Main.tscn` in a text editor rather than the Godot editor: an
> exported node reference needs `node_paths=PackedStringArray(...)` naming those
> properties on the `[node ...]` header, as well as the
> `property = NodePath("...")` line. Without it Godot resolves the path the
> moment the node is created, before its siblings exist, and any path leaving the
> node's own subtree silently comes back `null`. The editor writes this for you.

---

## 4. Controls

| Input | Where | Effect |
|---|---|---|
| Drag left mouse | On the page | Draw a rune. Release to identify it. |
| Right click | On the page | Wipe the current stroke. |
| Left click | Battlefield | Cast the armed spell at that point. |
| Right click | Battlefield | Cancel the armed spell. |
| Left click | On the map | Select the whole squad of the nearest friendly soldier (or click its flag). |
| Left drag | On the map | Box-select every squad the box touches — always, even starting on a squad. |
| Shift + left click/drag | On the map | Add to the selection. |
| Right click | On the map | Move the selection straight there, formation kept. |
| Right drag | On the map | Draw a path; the selection walks along it in formation (`Unit.command_follow_path`, waypoints every ~4 m). With nothing selected, orders the squad under the press. |
| Double-click a tower | On the map | Teleport to a capture tower your side holds, or your home tower. 4 s cooldown. |
| H | Anywhere | Teleport back to your home tower. |
| Mouse | Book and map down | Look around: a full 360° turn, pitch clamped by `max_look_up_degrees` / `max_look_down_degrees` on `Player`. Spells aim at the centre crosshair. |
| Q | Anywhere | Raise or lower the spellbook. Raised, the cursor comes back for drawing and looking stops. Puts the map away. |
| E | Anywhere | Turn to the war table and lean over it (cursor on, look off), or straighten back up to where you were looking. Puts the book away. |
| Escape | Anywhere | Cancel the armed spell; press again to free the cursor. Click the game to take it back. |
| F1 | Anywhere | Show or hide the debug spawn panel. |
| Shift + a spawn button | Debug panel | Spawn five instead of one. |

### Raising and lowering the book

The book starts lowered: dropped to the bottom-left with only its top edge and
spine in frame, so you can see the wizard is holding something but the
battlefield is unobstructed. **Q** raises it to reading height, **Q** again puts
it away. **E** does the same job for the war table (below).

Which surface is up decides what the mouse does. With both down the mouse is
captured and turns the head (`PlayerController.is_mouse_looking()`), and
`aim_point()` is the centre of the screen. With the book up or the
table focused the mouse is a confined cursor again, and `aim_point()` is the cursor, so you can still click past the book into the battlefield.
Only one is up at a time: raising one lowers the other.
Each surface remembers where the cursor was when it was lowered and puts it
back there when raised again (`_cursor_memory`); the first time, it starts in
the middle of the screen. Raising and lowering go through one
`_switch_surfaces()` pass, so swapping book for table never flicks the mouse
into capture in between.

Recognising a spell that needs a target lowers the book on its own
(`lower_book_on_armed_spell` on `Player`, on by default), so drawing flows
straight into aiming with the crosshair. Self-targeted spells leave it up.
`_apply_mouse_mode()` is the only place `Input.mouse_mode` is written.

Lowered, it is completely inert. Its collider leaves the physics query, so the
patch of screen it occupies is ordinary battlefield you can aim and cast
through — an invisible collider quietly eating clicks along the bottom edge
would be far worse than no book at all. Lowering also cancels a half-drawn
stroke, since a gesture the player can no longer see is not one they can finish.

The two poses live on `SpellbookSurface` as `stowed_offset` and
`stowed_rotation`, both measured **from** the authored pose rather than being
absolute, so the raised position can be re-tuned without re-deriving the lowered
one. Lowering never writes to the authored transform, so toggling cannot drift
it. The mechanism is on `DiegeticSurface` rather than the spellbook.

### The war table

The hand-held paper map is gone. Orders are given on a **war table** standing
on the parapet to the wizard's right (`WarBoard`, a child of `Player`, so it
travels with every teleport): a carved table whose square top is a painted
relief miniature of the 1.5 km field, built from `ProceduralTerrain`'s own
height function. River as sunken blue glass, plank bridges, carved tower
pieces tinted by owner (updated on `tower_owner_changed`), and one
`SquadToken` pawn per living squad with its number on a banner.

- **Focus (E).** `PlayerController.set_table_focused()` turns the pivot to the
  board centre over 0.35 s and narrows FOV 70 → 58; leaving restores the
  previous yaw, pitch and FOV. E again, Q, or a teleport leaves. Q also turns
  the view back, because after drawing the next thing is aiming at the field.
  The Camera3D's own transform is never touched (the book hangs off it).
- **Input.** While focused, a press on the board's layer-16 collider is routed
  like a DiegeticSurface: `WarBoard.ray_to_uv()` on the flat base plane →
  `uv × MapViewport.size` → `push_input`. The press keeps the drag until
  release. Off-board left clicks still cast an armed spell. `Focus.MAP` means
  "table focused and cursor on the board".
- **Ink overlay.** `TacticalMap.overlay_mode` draws only ink (selection, paths,
  rings, tower icons, telegraphs) on a transparent background: no paper, grid,
  river, blips or flags. `overlay_scale` (2.0) thickens lines and grab radii for
  the 1024 px viewport. `WarBoard.set_overlay_texture()` lays it on a mesh that
  hugs the relief 2 mm up, not a Decal, so the glass river cannot hide it.
- **Tokens.** `scripts/ui/WarTableTokens.gd`, created in code by the
  controller, regroups squads at 8 Hz and glides each token with exponential
  smoothing; new squads scale in, dead ones shrink out. Label is
  `squad_id + 1`; strength is health over full strength.
- **Relief scale.** The field inside the board is nearly flat (the hill ring
  lies outside the 1.5 km bounds), so `relief_reference` (10 m) maps to the full
  `relief_height` (2.5 cm). Tune with `relief_reference` / `relief_exaggeration`.
  The relief builds a frame or more after `_ready`; `height_at_uv()` is 0 until
  then.
- **Summoning tray.** `scripts/ui/WarTableSummoning.gd`, created by the
  controller and offered table input before the board, puts one `Figurine`
  per `FigurineLibrary` entry in the tray and refreshes availability every
  frame (mana, `Summoner.refusal`, cooldown sweep). The tray has no collider:
  it hit-tests the mouse ray against each slot with `pick_radius()`. Press on
  a figurine to pick it up (allowed even when unavailable, shown dimmed); a
  glowing copy **snaps to the nearest of `Summoner.summon_points(FRIENDLY)`**
  (the muster, or a point beside each tower you hold), with a blue
  `SnapRing` there and a faint line from the cursor; release anywhere on the
  board emits `summon_requested` with that point, so the squad appears there
  and holds (playtest change 2026-12-18; it used to march to the drop).
  Release off the board, Escape, right click or leaving
  the table cancels. `PlayerController._on_summon_requested` checks the
  refusal first, then mana, so a refused drop costs nothing, and shows the
  reason ("not enough mana", "squad cap 5/5", "cooldown 4 s") through
  `cast_failed(null, …)`. A dimmed ghost stands at the drop until
  `squad_summoned` (or the delay plus 2 s). Tokens wear figures: summoned
  squads their figurine, opening squads by role.
- **Tower pieces are clicked as 3D shapes.** The castle piece is ~6 cm
  tall, so a click on its top mapped through the base plane landed ~3 cm
  past its foot, outside the 2 cm select radius, and double-clicking home
  failed. `PlayerController.pick_table_tower()` now hit-tests left presses
  against each piece as a vertical cylinder (height 0.036 × scale, radius
  0.012 × scale; scale 1.7 home, 1.0 capture) and substitutes the foot's uv.
  Those sizes are copied from `WarBoard._make_tower_piece`: keep them in
  step. Table routing reads the event position, not
  `get_mouse_position()`, so tests can drive it with synthetic events.
- **Seams.** `WarBoard` and `SquadToken` carry a CONTRACT comment: art owns the
  look, interface calls only those public functions. `WarBoard` uses
  `GameEvents`, so headless `--script` tests cannot name it.

The runes, drawn along the top of the page (the bottom-left corner is under
the hand):

| Shape | Spell | Targeting |
|---|---|---|
| Straight slash | Fireball | click a point |
| Circle (either direction) | Shield | click a point |
| Zigzag / "Z" | Lightning | click a point |
| Triangle | Rally | click one of **your** units |

---

## 5. How the gesture matching works

`GestureRecognizer` is a "$1 recognizer": it normalises your stroke and every
spell template into the same canonical form — resample to 64 evenly spaced
points, rotate to a fixed angle, scale to a fixed box, centre on the origin —
then scores each template by average point-to-point distance.

One addition beyond the textbook version: a **complexity** term, the ratio of
ink length to bounding-box diagonal (a line ≈ 1.0, a circle ≈ 2.2, a zigzag
≈ 2.6). Point distance alone cannot tell a deliberate slash from an idle drag,
because after centring and scaling a wandering squiggle puts its points in
roughly the same places as a straight line. Measured over 800 synthetic strokes
against 800 random scribbles at the 0.80 threshold, adding it cut false matches
from **33.8% to 1.6%**, with recall unchanged at 100%. Nearly all the remaining
false matches are the straight-line Fireball rune — the lowest-information shape
in the set, and the one to watch if you add more.

### Adding a spell

1. Add an id constant and a `SpellData` in `SpellLibrary._build()`.
2. Give it a gesture: a `GestureRecognizer.make_*()` helper, or tick
   **Debug → Debug Print Strokes** on `SpellbookPage`, run, draw your shape, and
   paste the printed `PackedVector2Array` from the Output panel.
3. Set `rotation_invariant` (off if the angle is part of the shape) and
   `direction_invariant` (on for symmetric shapes like circles).
4. Re-run the benchmark — a new template can eat a neighbour's margin:

```bash
"C:\Godot\Godot_v4.8-stable_win64.exe" --headless --path . --script res://tests/gesture_bench.gd
```

It prints per-spell accuracy and a threshold sweep. Set
`SpellbookPage → Capture → Min Match Score` from that table.

---

## 6. Resizing the battlefield

`TacticalMap.world_bounds` is a `Rect2` describing the field's footprint on the
world **XZ** plane: `position` is the `(x, z)` corner drawn at the map's
top-left, `size` is `(width, depth)` in metres. `Main.tscn` sets it
to `(-750, -750, 1500, 1500)` — the tactical area around both towers at z = ±300,
deliberately smaller than the 1 km ground so terrain runs past the horizon.

Change this if you move the fighting, or orders will land in the wrong place.
`flip_north` inverts the vertical axis. Height is filled in by a downward raycast
against layer 1, so orders follow the sculpted terrain — verified reading −7.3 m
in the river valley and 0.0 m on the tower pad.

> **Scale note (Milestone 1.5).** The terrain is now built in code by
> `ProceduralTerrain.gd` (3 km square at 12 m cells = 63 001 vertices, under the 16-bit index limit; flat pads under both towers at z = ±600,
> battle floor max slope 0.18). Its knobs are exports on `World/Battlefield`. The
> two bullets below describe the original Blender terrain, whose constraints
> the code version keeps at the larger scale.

The terrain is generated by a height function, not sculpted by hand, so the two
constraints it has to respect are worth knowing:

- **A flat pad under the tower.** The height is multiplied by a smoothstep that
  reaches zero within 26 m of (0, 80), so `TowerRig` at y = 0 neither floats nor
  buries itself.
- **A walkable battle floor.** `Unit` moves with plain gravity and
  `move_and_slide`, no pathfinding, so the rolling noise is damped to 12% of its
  amplitude inside a 50 m radius and eased back in by 130 m. Max slope inside the
  play area is 0.41. The river channel is deliberately shallow and wide (5 m deep,
  22 m sigma) for the same reason — units wade across rather than being blocked.
  *(That was the Blender terrain. The current `ProceduralTerrain` river: 3.4 m
  deep, 45 m sigma, water at −2.0, so about 65 m of open water and a deepest
  wade of 1.4 m. See "Water and bridges" in section 7.)*

---

## 7. How a battle runs

### Water and bridges

The water is not simulated: a flat see-through ribbon at `water_level` over a
channel cut into the height field. What it does is one rule in `Unit`: a
soldier whose feet are below `water_level` is slowed, linearly down to
`wade_speed_factor` (0.4) at `wade_full_depth` (0.6 m) or deeper. Measured
headless: a footman wades at 4.0 m/s against 10 on land. Bridges
(`ProceduralTerrain.bridge_x`, at x = −650, −220, 220, 650 in Main.tscn) are
deck colliders on the terrain layer at 0.4 m, so a soldier on one is above the
water and needs no special case; the deck follows the ground over the banks
and ramps into it, with no step over 0.1 m (units cannot climb steps). The
centre tower's pad dries a ford at x = 0. The map draws the river (broken at
the ford) and each bridge. Units do not route to bridges by themselves — they
walk straight, so the player draws a path over one; the commanders ignore
water too.

**Look:** `assets/shaders/River.gdshader`, opaque and self-lit (no screen
reads, cheap). The ribbon is 48 columns across with water depth per vertex
in UV.x, giving pale shallows, deep blue mid-channel and broken foam at the
banks; two noise ripple layers flow along +x at 1.6 m/s and fade past ~260 m
so the far river does not shimmer. Fresnel sky mix is capped at 0.28 and
specular is off: the low sun once turned a stretch of plain water white from
the tower. Keep the mesh winding facing up (terrain_test checks it).

### Stealth forest (Milestone 2b)

Six `ForestPatch` circles under `World/Forests`, in point-symmetric pairs
(x, z) ↔ (−x, −z): `*Flank` at (∓300, ±320) r 55 beside the flank towers,
`*Bridge` at (±290, ±150) r 50 by the inner bridges, `*Outer` at (±680, ±160)
r 55 by the outer bridges. All clear of the 25 m capture circles, because
hidden soldiers still count for `CaptureTower`.

**Rules, all in `Unit.gd` ("Concealment" exports):** a soldier inside an
unburned patch is hidden from the other side, re-checked every
`concealment_interval` (0.2 s) rather than every frame. It is revealed while
any living enemy is within `reveal_distance` (30 m), for `attack_reveal_time`
(5 s) from the start of a swing or bow draw, and for good when its patch burns
(re-checked at once on `forest_burned`, so the reveal lands with the
Fireball). `unit_concealment_changed` fires only on a flip. A hidden ENEMY sets
`visible = false` on the whole unit; friendly soldiers stay drawn.
`_acquire_target` and `EnemyWizard` skip hidden targets; `EnemyCommander` reads
only its own squads and towers. Since 30 m is inside `aggro_range` (45) and
the archers' 25.5 m stand-off, close fights are always in the open; the
forest decides who sees a squad coming, and who the wizard can aim at.

**Fire:** every Fireball (both sides) calls `burn()` on each patch its blast
circle reaches, before damage. Burning adds no damage. Burned stays burned.

**Display:** `ForestVisual` (art) scatters cone and ball trees, three MultiMesh
draws a patch, snapped with `ProceduralTerrain.height_at`, no colliders; on a
burn, 3 s of glow and flame, then black trunks on a scorch disc. At 400 m a
patch reads as one dark mass, greyed by the haze; raise `density` or darken
the crowns if it needs more contrast. `WarBoard` draws each patch on the relief
(read once when the relief is built) and chars it on `forest_burned`.
`TacticalMap` draws forest discs on the paper map (not in overlay mode), drops
hidden enemies from its blips, and rings your own all-hidden squads with a
dashed line. `WarTableTokens` builds enemy tokens from visible soldiers only,
so a hidden squad's token vanishes and a partly hidden one stands on the
visible men.

### Fireball is a projectile

`FireballProjectile` (built in code) flies from the caster to the target on
an arc and the blast lands on arrival. Flight = distance / 300 m/s, clamped to
1.2–2.5 s; arc peak 8% of distance (3–45 m). The player's ball leaves from the
current camera, so it is right after a teleport. The enemy's ball is visual
only: it leaves 62 m above `EnemyWizard` timed to land when the 2 s telegraph
ends, and damage still comes from `enemy_spell_cast`, so the Shield window is
unchanged. A Shield raised while a ball is in the air soaks it.

The ball in flight is drawn by `FireballVisual` (art): a teardrop head shell
(`FireballHead.gdshader`, scrolling noise minus a V gradient), an inverted-Fresnel
core (`FireballCore.gdshader`), a camera-facing trail ribbon with braided wisps
(`FireballFlame.gdshader`) and a few sparks. Colours are HDR (>1); it looks right
with WorldEnvironment glow on, which Main.tscn now has (threshold 1.2, so only
HDR colours bloom; levels 4/5/6 at 0.2/0.4/0.4, intensity 0.5, screen blend).
The look follows a Godot fireball VFX tutorial (head, core, trail, sparks),
scaled ~6× so it reads from the tower. Bigger at range: raise `HEAD_RADIUS` and
`TRAIL_HALF_WIDTH` in `FireballVisual.gd`.

### Fireball feel (feedback pass 1)

Both sides' blasts go through `SpellEffects._fireball_impact`: burn forests,
damage, knock back, then emit `fireball_detonated(position, radius,
caster_team, hits, kills)`. Hits are living units in the radius (a soldier
whose Shield soaked it all still counts, but is not shoved); kills are alive
before and dead after. Everything you see and hear at the impact hangs off
that one signal; `SpellEffects` draws nothing for Fireball any more.

- **Blast reaction** (`Unit.knock_back(from, strength)`, gameplay): a 4 m
  outward shove at strength 1 (the damage falloff), decaying over 0.4 s through
  `move_and_slide`, so terrain stops it. A soldier killed by the blast is
  flung instead: arcs 5–10 m out and 3–6 m up, tumbles, lands, sinks. Exports
  under "Blast reaction"; `SpellEffects.fireball_knockback` scales it.
- **Impact** (`FireballImpactFx`, art, node `World/FireballImpact`): soft
  glow and light, fire burst of ragged spinning puffs (4 × radius), dust ring
  to 5 × radius, a churning, wind-leaning smoke column (~90 m, 7 s) readable
  from the tower, and a ragged scorch mark that stays (40 kept, oldest
  dropped). All scale up to +80% with hits and kills. Sounds are synthesised
  in code: a low-passed thump and rumble for the boom (positional, `unit_size`
  700 so it carries 400 m+, speed-of-sound delay capped at 0.4 s) and a soft
  whoosh on the player's cast. The first boom was harsh (playtest 2026-12-18);
  the second is rounder and normalised to 0.7 full scale.
- **Impact, revision 3** (2026-12-18, after "black sphere, looks 2D"):
  the fire burst, dust and smoke are ~33 lit 3D puffs (one shared sphere mesh,
  three shared materials, `assets/shaders/FireballPuff.gdshader`): noise-
  displaced silhouettes that dissolve from the edges as they age, fire cooling
  yellow → orange → dark red → grey, sun-lit smoke (light top, dark underside,
  orange underglow for ~1.2 s), soft ground contact via the depth texture
  (needs Forward+). Scorch is dark brown. At 450 m the column is small (~50 px);
  scale it up if it is lost.
- **Sound** (`FireballSound.gd`, all synthesised; a commercial game's Fireball
  SFX was analysed by spectrogram as a reference only, nothing taken from it):
  impact = 8 ms crack, pitch-dropping thump (120 → 35 Hz), a held 20–250 Hz roar
  whose highs die first, thinning crackle; 3 variants × near / mid / far renders
  (< 150 m, < 600 m, beyond), the far one low-passed to rumble with a ~5 s echo
  tail; peaks 0.7 FS with soft clip. Cast = fiery ignition, non-positional.
  Flight = positional low roar loop on the ball with doppler (`FireballVisual`;
  turn `doppler_tracking` off there if the swoop is too much). Speed-of-sound
  delay (343 m/s, cap 0.8 s), `boom_unit_size` 120 (≈ −18 dB at 1 km), pitch
  ±5% per hit. Variants are cached at startup (~0.25 s, one per frame).
- **Player side** (interface): `SpellbookDrawer` snaps a recognised rune onto
  a smoothed stroke and glows it in the spell's colour (0.25 s), and fizzles a
  rejected one red-grey (0.3 s); a new stroke cancels both. `PlayerController`
  kicks the camera up 1.1° on a Fireball cast and shakes it on every
  detonation: trauma 0.9 / (1 + (d/130)²) + 0.03 per kill, shake ∝ trauma²,
  rotation only, on the Camera3D's local rotation so aim never drifts (the book
  and table are children of the camera, so their rays still match). "Feedback"
  exports, `shake_enabled` to turn it off. `ImpactPopups` (created in code)
  shows "×N" (kills, else hits) at your blast and a grey-red "−N" at the
  enemy's, rising and fading over 1.2 s.

Everything lives in `Unit.gd`. There is no commander, no squad object and no
behaviour tree: each soldier decides for itself every physics frame. A squad is
only a shared `squad_id`; the map uses it to select and order soldiers together.

**Orders outrank instinct.** A unit with a destination from the map walks to it
and only strikes what comes within reach on the way. A unit with no destination
looks for the nearest living enemy inside `aggro_range`, closes to just inside
`attack_range`, and attacks. Arriving at a destination clears it, so an ordered
squad fights again once it gets where it was sent.

**With no enemy in reach, units march on the enemy tower** and attack its
`TowerWard` from its edge (`radius` 6 m); archers shoot real arrows at it. Each
ward has 2400 health — about a minute for one footman squad. When a ward breaks
it emits `match_ended` once, and every unit stops and refuses further orders.

**Opening deployment:** three squads a side — Footmen A and B (10 each) 20 m
apart, Archers (8) between them 5 m back (28 a side; squads were 3 until the
2026-12-17 playtest). Squad ids are unique across both
teams, so the enemy's flags read 4–6 on the map.

**Attacks are resolved by distance, in code** — never by collision. A blow
therefore cannot be lost to a physics tick landing at an awkward moment.
`attack_windup` is the seconds between the swing starting and the damage
landing, and the same number is handed to the animation, so the blade arrives
on the frame it connects. `Unit` owns that number precisely so the two cannot
drift apart.

**The dead leave their groups before they fall over.** `_die()` removes the unit
from `units` and its team group, clears its collision layer, then topples and
sinks it over about two and a half seconds. Everything else in the game finds
units through those groups, so from the moment it dies nothing targets it,
nothing shoots it and the map stops drawing it — while the body is still
visibly going down.

| Knob | Footman | Archer | What it does |
|---|---|---|---|
| `max_health` | 100 | 65 | |
| `attack_damage` | 14 | 11 | |
| `attack_range` | 2.4 m | 30 m | Where it stops and starts swinging. |
| `attack_cooldown` | 1.1 s | 2.1 s | Start of one attack to the start of the next. |
| `attack_windup` | 0.38 s | 0.55 s | Swing start to damage landing. |
| `aggro_range` | 60 m | 40 m | How far it looks for a fight of its own. |
| `move_speed` | 10 m/s | 8.5 m/s | Raised from 6 / 5 when the field doubled, so a crossing takes ~2 min. |

Two costs are throttled because they scan every other unit: target search runs
every `retarget_interval` (0.35 s) and separation every `separation_interval`
(0.1 s). Separation needs the faster clock — a man at 6 m/s crosses the whole
separation radius in a quarter of a second and would otherwise walk through a
comrade before noticing him.

Units do **not** collide with one another; their masks see only the terrain.
Separation is what keeps a company from converging into a single man, and its
falloff is `1/distance` rather than linear, because a linear push is far too
weak at the range that actually matters: two men already overlapping.

### Summoning (Milestone 3)

New squads are summoned with figurines on the war table; the rules are in
DESIGN.md Milestone 3. The pieces:

- **`FigurineLibrary`** (`scripts/core/`) holds one `FigurineData` per
  figurine: footman (10 men, 50 mana, 15 s cooldown) and archer (8, 60 mana,
  20 s), both 3 s summon delay. `role` is a plain int
  (`FigurineLibrary.ROLE_MELEE` / `ROLE_RANGED`) so `scripts/core` never names
  `Unit` and headless `--script` runs still compile. `unlocked_by` is the
  hook for tower bonus figurines (empty for now).
- **`Summoner`** (`World/Summoner`, group `summoner`) owns cooldowns, the cap
  (`max_squads` 5 living squads a side, pending summons counted) and where a
  squad appears. It **never touches mana**: the caller pays, then calls
  `summon()`. `refusal(team, id)` says why not ("squad cap", "cooldown 4 s",
  "match over"). Summon points are the team's muster plus every tower it
  holds; a tower's point sits `capture_radius + tower_clearance` (10 m) from
  the tower toward that side's home, so a 10×8 m squad lands clear of the
  capture circle. The point nearest the drop is used; if that tower is lost
  during the delay the squad falls back to the nearest point still held.
  It emits `squad_summon_started`, deploys through `UnitSpawner.deploy_squad`
  after the delay, keeps the formation offsets when ordering the march (like a
  map order), and emits `squad_summoned`. Friendly squads hold at the drop;
  enemy squads keep advancing.
- **Commanders and summons.** `EnemyCommander` only learned a squad was
  player-ordered when a think saw a destination it had not issued, which
  failed both ways for summons. So on `squad_summoned` the friendly
  commander marks the squad manual at once, and the enemy commander records
  the march as its own order and takes the squad over.
- **The enemy pays like the player.** `World/EnemyMana` is a `ManaPool`
  (100, 6/s, +1.5/s per tower held). `EnemyWizard` pays 25 per Fireball from
  it (the player's `SpellLibrary` cost) and retries every 0.5 s when short;
  it sets the pool's `reserved` to one Fireball, and summons only spend above
  that, so summoning never starves the wizard. `EnemyCommander` with
  `auto_summon` buys F, F, A, F, F, A… at the open tower it would assign, else
  your ward. The player's mana stays in `PlayerController`.
- **`SummonFx`** (`World/SummonFx`) plays on `squad_summon_started`: a 14 m
  rune circle and a 200 m column of light in team colour for the delay, then a
  flash, shockwave and synthesised thump-and-bell with distance falloff. The
  sound is rendered once at `_ready` (≈100 ms of script) so the first summon
  does not hitch.
- **Figurines** (`scripts/world/Figurine.gd`, art) are built in code: a
  sword-and-shield footman and a hooded bowman on a 6 cm base, 8.5 cm tall
  (`SIZE` 1.6; at 3.7 cm they were under 30 px from the table and stopped
  reading apart). Cost tag, grey-and-cracked when unavailable, cooldown sweep
  on the base, lift and glow when held. `WarBoard` lays six tray slots along
  its near (local −X) edge, outside the layer-16 collider; `SquadToken.
  set_figurine()` swaps a pawn for the same figure at 36%.

Measured headless in the real scene (70 game s, no player input): the enemy
summoned twice and reached the cap (3 opening + 2), cast 8 Fireballs, and
its mana never fell below 24. Early on the cap, not mana, paces it.

### Spawning units while testing

`UnitSpawner` is the only thing that places units, and `DebugSpawnPanel` is a
screen-space panel that calls it. Pick a class, press **+ Friendly** or
**+ Enemy**, hold shift for five at a time, **Clear field** to empty it, **F1**
to hide the whole thing for a clean screenshot.

The panel deliberately is not diegetic. The book and the map are part of the
fiction and have to be earned; this is scaffolding, and it should be deleted
when reinforcements have a real source. That source calls `UnitSpawner.spawn()`,
the same function the buttons call.

To change where the armies muster, edit `friendly_muster` / `enemy_muster` on
`World/UnitSpawner`. They sit at z = ±525, 75 m in front of each tower. The gap is far beyond
`aggro_range`, so the armies do not charge on sight: idle units march on the
enemy ward and meet in the middle. Measured headless with no player input: first
contact at ~25 s, the enemy wins at ~3 min 50 s (both measured on the original 400 m field; the 1.5× field of 2026-12-17 has not been re-measured).

### Capture towers and teleporting (Milestone 2a)

Five neutral `CaptureTower`s, point-symmetric so neither side is favoured: two
on each side's own half, ~540 m from its home tower, out on the flanks (Home West / Home East at
(∓420, 0, 260), Enemy West / East at (∓420, 0, −260)); each flank tower's `look_target` is the map centre, so teleporting to one gives a wide side-on view of the field, unlike the head-on view from home, and Centre (0, 0, 0) on
the river. Each side takes its own towers first, then the armies meet around
the centre. Each also has an entry
in `Battlefield.pad_positions`, which flattens the ground under it — at the
centre that dries a ford through the river channel. The tower builds its own
placeholder 64 m shaft (sunk 4 m), a `TowerParapet` at 60 m, a 25 m ground ring
in the owner's colour, and a flag that climbs its pole with capture progress.
It has no collider: units walk in straight lines and would snag on one.

**Capture**, each physics frame in `CaptureTower.advance()`: living soldiers of
one team alone in the circle push it toward that team. One soldier takes
`capture_time` (15 s) on a neutral tower; each extra adds 50%, capped at
double, so a 3-man squad takes 7.5 s. An enemy-held tower drains to neutral
first. Both teams inside freezes it; nobody inside lets it drift back to its
holder (or to empty) over `decay_time` (30 s). Each change of hands emits
`tower_owner_changed` once. State for readers: `owner_team`, `capture_team`
(−1 when empty, the owner when held) and `capture_amount` 0–1 toward
`capture_team`.

**Teleporting** belongs to `PlayerController`. The map only emits
`teleport_requested(tower)` (null = home) on a double-click; the controller
checks ownership and the 4 s cooldown, moves the `Player` node to
`tower.stand_transform()` (62.2 m up, 3.6 m toward `look_target`, facing it —
for the home tower that reproduces the authored pose exactly), cancels a
prepared spell, fades for 0.3 s and emits `player_teleported`. If the tower
under the player changes hands it sends them home at once, without starting
the cooldown. Each tower held adds `mana_per_held_tower` (1.5/s) to regen.
The double-click is timed in `TacticalMap` itself (400 ms), because the
engine's flag does not reliably survive the push into a SubViewport.

Short player notices ("Tower lost", "cooldown 3 s") ride on
`cast_failed(null, text)`: `MatchHud` shows the null-spell ones under the ward
bars, and the spellbook's status line shows them too. A dedicated notice
signal would be cleaner when there are more of them.

Verified with a temporary probe in the real scene: all three towers stand on
ground height 0.0, a teleport to West lands exactly on its `stand_transform()`,
and losing West puts the player back at (0, 62.2, 196.4).

---

## 8. Assets to generate in Blender

Blender 5.2 LTS is connected over MCP, metric at 1.0 scale — a 1:1 match with
Godot units, so nothing needs rescaling. Export glTF 2.0 into
`assets/models/`, Y-up, −Z forward. `Unit.gd` faces its movement direction with
`look_at()`, which assumes Godot's −Z-forward convention, not Blender's.

In priority order:

### The axis convention, which everything else depends on

glTF export with **+Y up** maps Blender `(x, y, z)` → Godot `(x, z, -y)`. A
`DiegeticSurface` page quad lies in its local XY plane facing +Z, so **in Blender
the page lies in the XZ plane facing −Y**:

| Blender | Godot | Meaning |
|---|---|---|
| +X | +X | page width |
| +Z | +Y | page height |
| −Y | +Z | toward the eye |

So model with Blender's *Front* view looking at the page, and put the body of
the object at **Blender Y > 0** (behind the page). Never model the page face
itself — Godot draws it live, and geometry there would z-fight the parchment.

`book_left_hand.glb` follows this exactly: nothing sits closer than Blender
Y = 0.001, and the paper block is flush with the page footprint (±0.160 ×
±0.120 m) so the live quad caps it precisely.

### Still to build

| Asset | Replaces | Notes |
|---|---|---|
| **Map sheet and right hand** | nothing | Same recipe as the book: paper edges, curl and a hand resting on it, around a 0.30 m square at (0.26, −0.19, −0.46) rotated (−58, −16, 0). Model it in Blender's XZ plane facing −Y, body at Y > 0.001. |
| **Parapet** | `TowerParapet.gd` | Procedural crenellations stand in now. A real model brings stone courses, wear and a wider ledge for the map to sit on. Floor surface must stay at y = 60 relative to its `TowerRig` (home rigs sit at y = 30 on a hill). |
| **Two castles** | — | The silhouettes anchoring the concept art's horizon. |
| **Soldier** | `SoldierVisual.gd` | ~300 tris, one silhouette per team, colour-swapped by material. **Origin at the feet**, about 1.8 m tall, to match the capsule already in the unit scenes. Needs a weapon bone to swing and a nock point for arrows; see `SoldierVisual`'s header for the three functions the replacement must provide. |

PolyHaven is enabled and reachable — 994 HDRIs including 222 tagged
sunrise-sunset, plus stone and fabric textures.

### Texturing from PolyHaven, and the one trap in it

The book uses `brown_leather` (binding, spine, strap) and `rough_linen` (robe
sleeve, and re-tinted again for the page block), both at 1k, downscaled to 512
and recoloured. Recipe:

1. `download_polyhaven_asset` at `1k`, `jpg`.
2. **Recolour by luminance, not by multiplying.** `rough_linen`'s diffuse is
   strongly blue; multiplying it by an olive tint gives mud. Convert to
   luminance, normalise so the mean is 1.0, then multiply by the colour you
   want — that value then *is* the resulting average albedo, and the weave
   detail survives.
3. **Write the result to a real `.png` file** and point the material at that.
   This is the trap: scaling and tinting a `copy()` of a downloaded image leaves
   the datablock still pointing at its source file, and the glTF exporter
   re-reads the original off disk — silently discarding both the downscale and
   the tint. The first export came out 3.1 MB with raw blue linen; writing real
   files brought it to 0.25 MB with the intended palette.
4. **UV unwrap before texturing.** Meshes built with `bmesh.ops.create_cube`
   have no UV layer at all. `bpy.ops.uv.cube_project(cube_size=N)` suits every
   part here, where `N` is how many metres map to one texture tile — 0.30 for
   the covers, 0.09 for the page block, 0.22 for the sleeve.
5. Export with `export_image_format='JPEG'`.

Tints are set for a **backlit** scene. Values picked as if lit head-on came out
nearly black, because the near face of the book is always in shadow.

**Done:** `assets/models/terrain.glb` — a 400 × 400 m height field on a
128 × 128 grid (32k triangles, 0.77 MB), with a ring of hills closing the
horizon, a meandering river channel, and a separate water ribbon. Coloured
entirely with **vertex colours**, no texture: the concept art is painterly and
flat, and a photographic ground texture tiled across 400 m would either vanish
or visibly repeat.

Two things that are easy to get wrong:

- **The `-col` suffix does the collision.** Naming the Blender object
  `Terrain-col` makes Godot's glTF importer build a trimesh `StaticBody3D` child
  on layer 1, which is exactly what the unit controllers and the map's height
  probe need. The water is named plain `Water` so nothing collides with it.
- **Godot will not use vertex colours on its own.** `COLOR_0` exports correctly
  and is present in the `.glb`, but the imported material comes back with
  `vertex_color_use_as_albedo = false`, so the terrain renders white. The scene
  fixes it with a `surface_material_override/0` on the `Terrain` node. If the
  ground ever goes white again, that override is the first thing to check.

**Done:** `assets/models/book_left_hand.glb` — open book with leather binding,
spine, strap, and a left hand supporting it from below. 17 primitives, ~98 KB,
no textures yet. Source is the `BookLeftHand` collection of
`Pictures\Wizard in Towers\Blender\Wizard in Towers.blend`. Re-export with
selection-only, **modifiers applied** (the bevels are modifiers) and **+Y up**.

The grip follows the concept sheet: the wrist comes up from below the book's
bottom-centre, the four fingers curl toward +Y so they end up *behind* the page
and are hidden by the book, and the thumb curls the other way so it comes over
the bottom edge and rests *in front* of the parchment, around
(−0.07, −0.08, +0.03) in page-local metres. That thumb is the reason the rune
row and status line live at the top of the page — anything in the lower-left
would sit under it.

---

## 9. Known gaps

Deliberate stubs, not oversights:

- **The map has no model yet** — its page floats. The book is modelled.
- **The battlefield is mostly empty landscape** — no castles, roads or buildings;
  trees only in the six forest patches.
- **Hidden enemies can still be found by pointing at them.** They keep their
  collider, so the reticle ray hits them. Ignore hidden units in
  `PlayerController`'s target ray if that turns out to give ambushes away.
- **Nobody uses the forests on purpose.** The commanders do not send squads to
  hide or avoid patches, and the enemy wizard never burns one to flush you
  out; it just skips hidden targets. Own hidden squads are marked only by the
  map's dashed ring (no `SquadToken.set_concealed()` seam yet).
- **The hand is untextured and blocky** — flat skin colour on box fingers.
  PolyHaven has no skin textures, and a fabric map there would read as a glove.
- **The book's texturing pays off less than it should.** At the game's viewing
  angle the covers are seen almost edge-on as thin strips, and the largest
  surface — the page — is the live SubViewport, not a texture. The grain shows
  on the bottom edge and the sleeve, and little else.
- **The soldiers are boxes.** `SoldierVisual` builds them at runtime, the way
  `TowerParapet` builds the tower top. Good enough to read a formation and a
  swing at 80 metres, and the seam for a real model is three functions wide:
  `play_attack()`, `flash_hit()` and `launch_point()`.
- **Arrows never miss.** They interpolate to a live target rather than being
  simulated, which is deliberate — see the header of `Arrow.gd`. Roll for a miss
  at the moment of firing when you want one.
- **The enemy tower is a copy of yours.** Same placeholder shaft and parapet at
  `(0, 0, −600)`. It needs its own silhouette.
- **The enemy wizard only throws Fireball**, every 8 s at the densest friendly
  cluster, paying 25 mana from `EnemyMana` like the player, and never
  shields. Reinforcements come from `EnemyCommander`'s summoning. Left alone, its fireballs
  win the opening fight and the enemy breaks your ward in about two minutes
  (measured headless, no player input) — the player is meant to answer them.
- **A unit you order holds where it ends up.** `command_move_to` / `command_follow_path`
  take `keep_advancing` (default false); without it the unit stops marching on the
  ward by itself after arriving, and only fights what comes within aggro_range.
  The commanders pass true.
- **Tower play is basic.** A second `EnemyCommander` (team 0, node
  `FriendlyCommander`) does the same for your squads until you give one an order;
  after that the squad is yours for good. `EnemyCommander` sends each enemy squad
  to the nearest tower the enemy does not hold (swords spread out, archers
  follow swords) and releases them to march on your ward once it holds all five.
  It does not defend held towers, react to your squads, or garrison, and the
  enemy wizard never teleports. Headless, unattended: the enemy holds both of
  its flank towers by ~55 s, the centre and a home-side tower by ~120 s.
- **The ward bars are screen-space**, not diegetic. Fine until the HUD gets art.
- **There is no formation or facing discipline.** Two lines that charge each
  other pass straight through and keep chasing. Units also do not collide with
  each other at all; a separation force is what keeps them apart.
- **Movement is a straight line.** No pathfinding, so a hill or a river bend is
  walked straight through, and nobody detours to a bridge unless ordered over one. `Unit.command_move_to()` is the single seam where a
  `NavigationAgent3D` goes once you bake a navmesh.
- **Shield is a simple damage pool.** A dome of `effect_radius` (10 m) soaks
  150 damage for friendly units standing inside it, then collapses; it also
  expires after 8 s. `Unit.take_damage()` asks `ShieldDome.absorb()` first, so
  every source is covered. It does not block movement or stop arrows mid-air,
  and it thins as the pool drains instead of showing a number. Tune
  `shield_capacity` / `shield_duration` on `World/SpellEffects`.
- **The surfaces are unshaded**, so the page stays readable at any time of day
  but does not catch the sunset. Turn off `unshaded` on `DiegeticSurface` once
  the art is in and you want it lit properly.
- **Input is read from raw events**, not the InputMap, so nothing needs
  configuring before the project runs. Move the keys into *Project Settings →
  Input Map* when you want rebindable controls.
- **The map's view cone uses vertical FOV**, so on a wide window the real view is
  a little wider than the wedge drawn.
