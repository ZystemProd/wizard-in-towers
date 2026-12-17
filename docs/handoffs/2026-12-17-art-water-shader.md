# Art handoff: river water shader (2026-12-17)

**Changed**
- `assets/shaders/River.gdshader` (new): opaque, self-lit spatial shader, no screen reads.
- `scripts/world/ProceduralTerrain.gd`: `_build_water()` only. Mesh now 48 columns across (was 1 quad), per-vertex depth in UV.x (`water_level - height_at`); StandardMaterial replaced by ShaderMaterial (`mid_color` = `water_color`). Winding unchanged (up).

**What it does**: ripples scrolling along +x (two noise layers, faded beyond ~260 m), depth colour shallow/mid/deep, broken foam band at the shore, capped fresnel sky mix (max 0.28), no specular (no sun glare).
**Uniforms**: deep/mid/shallow/sky/foam colours, deep_depth 2.2, foam_width 0.28, flow_speed 1.6, ripple_scale 0.35, ripple_strength 0.55, max_reflection 0.28, self_light 0.45.

**Verified**: import clean, terrain_test PASS (water faces up, bridges ok), headless boot 900 frames no errors. Probe removed, project.godot restored.
**Screenshots** (in scratchpad C:/Users/Mattias Viklund/AppData/Local/Temp/claude/s/934838283741/scratchpad/): after_home.png, after_close.png, after_low.png; before_home.png, before_close.png.
**Bridges** untouched. No scene changes needed. Fog/sky not retuned; foam looks best at close range, river is a thin blue band from the home tower as before.
