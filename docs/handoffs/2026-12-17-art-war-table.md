# art: war table look
Branch/worktree: worktree-agent-acd44786547e9578b (merged war-table e10bf9f first)
Status: done (visual quality not seen by a human)

## Changed
- scripts/world/WarBoard.gd — table (legs, apron, carved frame, posts), relief miniature sampled from ProceduralTerrain, glass river, plank bridges, owner-tinted tower pieces (capture_towers + MainBase), ink overlay mesh. All contract functions unchanged.
- scripts/world/SquadToken.gd — pawn with pole and billboard banner (Label3D number), selection ring, strength squash; shared per-team materials.

## Verified
- --import and --quit-after 900 → no errors or warnings. Temp probe (removed): height_at_uv works, a SquadToken builds and takes all setters.
- Not verified: how it looks. Needs a human: relief scale, river glass, banner legibility, ink over hills.

## Heads-up
- WarBoard uses GameEvents, so headless --script tests cannot name it.
- The real field is nearly flat (terrain size 3000, hills outside the 1.5 km view), so `relief_reference` = 10 m maps to the full 2.5 cm relief; tune with `relief_exaggeration` / `relief_reference`.
- Ink overlay is a second mesh hugging the relief (above the river too), not a Decal, so the glass does not hide it. Uses the board's uv 0..1 over the whole surface.
- Relief builds a frame or more after _ready; height_at_uv returns 0.0 until then, so tokens placed in the first frames sit at base. Collider top is 3 cm above base on layer 16 only.
- Main.tscn still has the old MapViewport under WarBoard; no change requested.
