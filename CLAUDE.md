# Wizard in Towers

First-person spellcasting/strategy game in **Godot 4.8** (Forward+, Jolt, D3D12). Moved from 4.7.2 on 2026-12-17 after D3D12 lost the GPU device (black screen) on 4.7.2; Vulkan is the fallback if it recurs.
The player is a stationary wizard on a tower: draw runes on a book held in the
left hand, command units on a map lying on the parapet, cast into the
battlefield below.

**Read `docs/SETUP.md` before changing anything.** It is the design record —
node tree, the diegetic-surface mechanism, combat rules, the Blender asset
pipeline, and a "Known gaps" list of deliberate stubs. Keep it current: if a
change makes a line in it wrong, fix the line in the same pass.

**`docs/DESIGN.md` is the design direction** — pitch, pillars, and the current
milestone. Check new work against its pillars; the manager owns it.

---

## Team: manager + role agents

The main session is the **manager**: it plans, delegates, reviews and merges,
and is the only one who edits the shared files below. Role agents live in
`.claude/agents/`:

| Agent | Owns | Never touches |
|---|---|---|
| `gameplay` | `scripts/core/`, `Unit.gd`, `Arrow.gd`, `UnitSpawner.gd`, `SpellEffects.gd`, `ForestPatch.gd`, `EnemyWizard.gd`, `EnemyCommander.gd`, `scenes/units/`, `tests/` | ui, player, assets |
| `interface` | `scripts/player/`, `scripts/ui/` | core, unit logic, assets |
| `art` | `assets/`, Blender file, `SoldierVisual.gd`, `TowerParapet.gd`, `HealthBar3D.gd`, `ForestVisual.gd`, `FireballImpactFx.gd` | gameplay and ui scripts |
| `qa` | nothing (read-only) — runs import, gesture bench, boot test | everything |

**Shared, manager-only files** (the merge-conflict hotspots): `scenes/Main.tscn`,
`project.godot`, `scripts/core/GameEvents.gd`, `docs/SETUP.md`, `docs/DESIGN.md`. A role agent that
needs a change there asks for it in its handoff note.

Workflow:
1. Manager splits a goal along the ownership lines above. Cross-role contracts
   (a new signal, a new seam function) are agreed first and added to
   `GameEvents.gd` by the manager before agents start.
2. Run role agents in separate worktrees (`isolation: "worktree"`), one branch
   each, so two agents never edit the same `.tscn` or `.gd`.
3. Each agent finishes with a handoff note in `docs/handoffs/` (template in its
   README).
4. Manager runs `qa`, reads the handoffs, merges, then folds anything
   lasting into `docs/SETUP.md` and deletes the note.

Parallelise only independent lanes. If two roles need the same file, run them
one after the other.

---

## Toolchain

The editor binary is at:

```
C:\Users\Mattias Viklund\Godot\Godot_v4.8-stable_win64.exe
```

It used to be run straight out of `%TEMP%`, where Windows deleted it overnight
and the game stopped starting. Do not run it from Temp again. If it is missing,
re-extract `~/Downloads/Godot_v4.8-stable_win64.exe.zip` to the path above
rather than guessing at another location.

Blender is reachable over MCP through the lowercase `blender` server. The
capital-B `Blender MCP` server in this machine's config is broken and disabled —
do not try to revive it.

## Verifying work

Never report something as working without running it. The three ways, in
ascending cost:

```bash
godot --headless --path . --import          # register new class_name scripts
godot --headless --path . --script tests/gesture_bench.gd
godot --headless --path . --quit-after 900  # boot the game, watch for errors
```

- `--check-only` gives **false negatives** here: it does not register autoloads,
  so it reports `GameEvents` as an unknown identifier. Ignore that specific error.
- `--quit-after N` counts **frames, not seconds**, and headless runs far above
  60 fps. 900 frames is a few seconds of game time.
- To inspect running state, add a temporary autoload `tests/_probe.gd`, run,
  then **delete the file and remove the autoload from `project.godot`.** Never
  leave a probe behind.
- `tests/gesture_bench.gd` is the regression test for spell recognition. Run it
  after touching anything in `scripts/core/`. It should stay at 200/200 per spell.

## Conventions

- `PascalCase.gd` filenames, tabs for indent, `##` doc comments on every script
  and every exported property, `@export_group` to keep the inspector readable.
- Comments explain **why**, not what. If a number was measured or tuned, say
  what it was measured against.
- Subsystems talk through `GameEvents` (autoload signal bus) for notifications
  and direct calls for commands. The spellbook, the map and the world view must
  not reference each other.

## Traps this project has already hit

Every one of these cost a debugging session. Do not rediscover them.

**Editing `.tscn` by hand**

- An exported node reference needs `node_paths=PackedStringArray("prop", ...)`
  on the `[node]` header *as well as* the `prop = NodePath("...")` line. Without
  it, any path leaving the node's own subtree silently resolves to `null`.
- `Transform3D`'s basis is written **row-major**. Writing columns transposes it,
  which inverts the rotation. Prefer `position` and `rotation_degrees`, which
  round-trip exactly.

**Headless tests**

- A `--script` file, and every class it names, is compiled *before* autoloads
  exist. Naming any class that uses `GameEvents` (Unit, TowerWard, TacticalMap,
  …) fails to compile, and the test then hangs instead of quitting. Keep
  `tests/*_test.gd` as a stub that `load()`s `tests/cases/*_case.gd` at
  runtime — copy `tests/shield_test.gd`.

**Physics**

- A raycast in `_ready()` finds nothing: colliders are in the tree but the space
  has not been stepped. Wait one physics frame. `UnitSpawner` shows the pattern.
- Units collide only with terrain, never each other. Spacing comes from the
  separation force in `Unit.gd`, not from physics.

**Blender → Godot**

- glTF exported +Y up maps Blender `(x, y, z)` → Godot `(x, z, −y)`.
- A mesh named with a `-col` suffix imports as a trimesh `StaticBody3D` on
  layer 1. The suffix is stripped from the node name.
- Godot's glTF importer leaves `vertex_color_use_as_albedo` **off**. A
  vertex-coloured mesh renders pure white until a `surface_material_override`
  turns it on. If the terrain ever goes white, this is why.
- A `copy()`ed Blender image datablock still points at the source file, so
  tint and resize changes are silently discarded on export. Write real files.

**This shell**

- The Bash tool collapses backslashes before the shell sees them, which breaks
  heredocs and any GDScript containing `\` line continuations. Use the **Write**
  tool for new files and **Edit** for changes containing `\`. Short `python -
  <<'PY'` patch scripts are fine as long as they contain no backslashes.

## Layout

```
scripts/core/     spells, gesture recognition, the signal bus   (no nodes)
scripts/player/   PlayerController: camera, focus, raycasts, mana
scripts/ui/       Controls drawn into SubViewports + the debug panel
scripts/world/    units, combat, projectiles, procedural placeholder geometry
scenes/units/     Footman.tscn, Archer.tscn — one per role, team set at spawn
assets/models/    .glb exported from "Wizard in Towers.blend"
docs/SETUP.md     the design record
```

Placeholder geometry is built in code (`TowerParapet`, `SoldierVisual`,
`Arrow`, `HealthBar3D`) so the game runs before any art exists. Each one names
the functions a real model must provide to replace it.
