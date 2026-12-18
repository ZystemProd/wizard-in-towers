# art: Fireball in flight restyle
Branch/worktree: worktree-agent-a3918b1209b342eb4
Status: done

## Changed
- scripts/world/FireballVisual.gd (+.uid) — new: head, core, trail ribbon, sparks; self-orienting; exposes `body`, `embers`
- scripts/world/FireballProjectile.gd — only `_build_visual` replaced (old `_build_trail`/`_mesh` removed); flight code untouched
- assets/shaders/FireballHead.gdshader, FireballCore.gdshader, FireballFlame.gdshader (trail) (+.uid)
- docs/SETUP.md — one paragraph under "Fireball is a projectile"

## Recipe match (1-5)
1 Head: teardrop half-sphere, V along length, unshaded/cull off, HDR (2,1.3,.6) tinted 35% by ball colour, alpha = noise(pan 0.1,3.0) - V gradient. Matched; head 5 m x 13 m. Noise is FBM simplex, not cellular.
2 Core: sphere 0.7x head, inverted Fresnel pow 4.5, orange-red, head render_priority 1. Matched.
3 Trail: recorded-position strip, 0.4 s (~120 m), procedural braided-wisp texture panned x2, yellow (3,1.5,.2) to deep red, alpha to 0 at end. Matched; camera-facing so it kinks slightly on sharp turns.
4 Sparks: 14 CPU particles, 0.4 s, explosiveness 0.4, sphere surface, backward 25-50 m/s, additive, shrink curve. Not stretched: align_y did not stretch them, so they are round dots.
5 Glow: see below. Not enabled in Main.tscn.

## Verified
- --import; fireball, fireball_feel, enemy_wizard, shield tests PASS; --quit-after 900 boot no errors.
- Throwaway render from 75 m up at ~100 m, 400 m, 800 m and close: reads as a comet with ragged trail at all ranges (bigger at 400 m+ would still help; raise HEAD_RADIUS). Probe deleted.

## Needs from manager (shared files)
- Main.tscn Environment has NO glow. Add: glow_enabled=true, glow_intensity=0.5, glow_bloom=0.05, glow_hdr_threshold=1.2, glow_blend_mode=1 (screen), levels 4=0.2, 5=0.4, 6=0.4 (others 0). Tuned with these; without glow the ball still shows but is flatter.

## Heads-up
- Visual is hidden on landing, trail ribbon fades over 0.4 s; FireballImpactFx unchanged (colours already match).
