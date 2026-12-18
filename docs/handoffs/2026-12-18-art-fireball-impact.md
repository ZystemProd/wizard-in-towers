# art: Fireball impact FX
Branch/worktree: worktree-agent-a1e37c087f2e3525a
Status: done

## Changed
- scripts/world/FireballImpactFx.gd (new, class_name FireballImpactFx, Node3D) — listens to fireball_detonated (flash+light, fire burst, dust ring + shock ring, smoke column ~90 m / 7 s, lasting scorch capped at 40, positional boom) and spell_cast (non-positional whoosh, Fireball only). Revision 2 after player feedback: boom is a soft low-passed thump+rumble (12 ms fade-in, tanh-rounded, normalised to 0.7 FS, volume 0 dB, loudness via unit_size 700), whoosh likewise soft; fire/dust/smoke are many lumpy, spinning, unevenly growing puffs using code-drawn ragged blob textures; smoke leans on a random wind; flash is a soft glow billboard (no sphere); scorch has a ragged noisy edge (3 variants). All code-generated; CPU particles + meshes; exports in groups Scale/Colours/Light/Scorch/Audio.

## Verified
- --import clean; --quit-after 900 boot with no errors (node not in Main.tscn yet, so the boot does not exercise it).
- Temporary probe scene (deleted) added the node to Main, emitted a detonation 450 m ahead of the tower camera: bright flash dome, then a dark smoke column clearly readable above the haze, scorch ellipse on the ground. Re-checked after revision: churning irregular smoke, ragged scorch, no hard dome; fire burst now larger but still brief. Audio not heard (no human ear); boom/whoosh synthesis ran without error.

## Needs from manager (shared files)
- Main.tscn: one node `FireballImpact` of type Node3D, script res://scripts/world/FireballImpactFx.gd, parent `World`. No exports need setting, no node_paths.

## Heads-up
- It reads the active Camera3D for the sound delay (<=0.4 s) and ProceduralTerrain.find_in for ground height.
- Scorch quads are unshaded and slope-aligned, 0.15 m above ground.
- Needs SpellEffects to stop spawning its own Fireball sphere flash (gameplay lane).
