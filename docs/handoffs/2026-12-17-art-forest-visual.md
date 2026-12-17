# art: forest visual (Milestone 2b)
Branch/worktree: worktree-agent-a0f715c26c585cf94
Status: done

## Changed
- scripts/world/ForestVisual.gd (new, class_name ForestVisual) — child of a ForestPatch; MultiMesh trees (cones + balls + trunks = 3 draws), snapped via ProceduralTerrain.height_at, no colliders; burn on forest_burned (3 s orange glow, flames, light) ending in black trunks, no crowns, dark scorch disc. Exports in groups Scatter/Trees/Burned.
- scripts/world/WarBoard.gd — dark-green disc + mini trees per patch from the `forests` group (built once with the relief); switch to near-black on forest_burned.

## Verified
- --import clean; --headless --quit-after 900 on Main: no errors/warnings.
- Screenshot in Main's lighting, camera 70 m up, patch r=60 at 400 m: reads as one dark mass, darker than grass, but haze desaturates it to grey-green; burn and scorched states checked too. Trees sit on the ground (close-up checked).
- WarBoard forest pieces not visually checked (no patch in Main yet).

## Needs from manager (shared files)
- Main.tscn: a ForestVisual child (script scripts/world/ForestVisual.gd) under each ForestPatch. Nothing else.
- GameEvents.forest_burned(forest) must exist (not in this branch). Both scripts connect duck-typed (has_signal), so they work before it lands but do nothing on burn.

## Heads-up
- Patch position/radius are read once at _ready (radius) — changing radius later needs a rebuild.
- ForestVisual waits for terrain, so trees appear a frame or two after start.
- Patches added to the group after WarBoard builds its relief are not shown on the table.
- Tune density/tree_height if the mass still reads light; fog dominates at 400 m.
