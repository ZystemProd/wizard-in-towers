# art: Fireball impact with real volume
Branch/worktree: worktree-agent-a3918b1209b342eb4
Status: done

## Changed
- scripts/world/FireballImpactFx.gd — fire burst, dust ring and smoke column are now ~33 lit 3D puffs (shared sphere + 3 shared materials, per-puff instance uniforms life/heat/seed, driven by tweens). Billboard particles and the flat shock ring removed. Audio, signals, scorch cap, hit/kill scaling kept. smoke_colour default is now mid grey-tan; scorch colour lifted from black to dark brown.
- assets/shaders/FireballPuff.gdshader (+.uid) — vertex noise displacement with matching normals, edge-inward noise dissolve, HDR heat ramp yellow-orange-red-none, sun-lit albedo lighter on top, orange underglow on lower side (1.2 s), Fresnel edge softening, depth-texture soft contact with ground.

## Verified
- --import; fireball, fireball_feel, enemy_wizard, forest tests PASS; --quit-after 900 boot clean.
- Renders (throwaway, deleted) at 0.3/1.5/4 s, close and ~450 m from 75 m up. Close: lumpy, lit grey top, orange underglow bottom, tan rolling dust: has depth. 450 m: mid-grey lumpy column that haze sits in; not black, not flat, but small (~50 px wide) and shorter than I would like at that range. Silhouette is still slightly faceted on the 32x16 sphere close up.

## Heads-up
- Not seen running in motion by a human. Puff shader needs Forward+ (depth texture).
