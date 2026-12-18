class_name Figurine
extends Node3D
## A small painted miniature the player picks up from the tray on the war table
## and drops on the board to summon a squad. Procedural, like the other
## placeholders; a carved Blender model can replace it behind the same seams.
##
## CONTRACT (art owns the look, interface calls only these functions)
##   Origin is the centre of the round base, standing on the table at y = 0 of
##   the parent's space. About 6 cm across the base and 8.5 cm to the top of the
##   helmet or hood, with the cost tag floating at 11 cm. (Modelled at 3.7 cm and
##   scaled by SIZE: at the war table viewing distance, 1.8 m, anything smaller
##   than about 5 cm is under 30 px tall and the two figures stop reading.)
##   set_figurine(id)      &"footman" (sword and shield) or &"archer" (bow)
##   set_team(team)        Unit.Team value (0 friendly, 1 enemy), tints the cloth
##   set_cost(mana)        number on the floating tag; 0 hides the tag
##   set_available(on)     false: greyed with a cracked base (cannot afford,
##                         squad cap or cooling down: the caller decides)
##   set_cooldown(f)       1 = just used, 0 = ready; a sweep ring round the base
##   set_held(on)          lifted 2.5 cm with a glow and a little light
##   pick_radius() -> float  local metres, for hit-testing the base
##   set_token_mode(on)    used by SquadToken: no base, tag, ring or glow, so the
##                         figure can stand on a token's own base
## All of these may be called before the node enters the tree.

## Which way the figure faces, degrees about Y from local +Z. The tray stands
## on the table's west edge and the player stands to the west of the table, so
## the default turns the shield and bow toward them.
@export var facing_degrees: float = -90.0

const FRIENDLY_COLOR := Color(0.22, 0.42, 0.92)
const ENEMY_COLOR := Color(0.88, 0.24, 0.19)
## Metres the figure rises when held.
const LIFT := 0.025
const BASE_RADIUS := 0.0185
## Scale of the whole miniature, base included.
const SIZE := 1.6

enum Tint { NONE, MAIN, DARK }

static var _materials: Dictionary = {}
static var _dim_material: ShaderMaterial
static var _ring_shader: Shader
static var _glow_shader: Shader

var _id: StringName = &"footman"
var _team: int = 0
var _cost: int = 0
var _available: bool = true
var _cooldown: float = 0.0
var _held: bool = false
var _token_mode: bool = false

var _model: Node3D          # everything that lifts when held
var _figure: Node3D         # the sculpt only, rebuilt when the id changes
var _base: Node3D
var _cracks: Node3D
var _tag: Label3D
var _sweep: MeshInstance3D
var _sweep_material: ShaderMaterial
var _glow: MeshInstance3D
var _light: OmniLight3D
var _team_parts: Array = []  # [MeshInstance3D, Tint]
var _lift_tween: Tween


func _ready() -> void:
	_build_shell()
	_rebuild_figure()
	_apply_all()


func set_figurine(id: StringName) -> void:
	if id == _id:
		return
	_id = id
	if _model != null:
		_rebuild_figure()
		_apply_all()


func set_team(team: int) -> void:
	_team = team
	for entry in _team_parts:
		entry[0].material_override = _tint_material(entry[1])
	if _glow != null:
		(_glow.material_override as ShaderMaterial).set_shader_parameter("tint", _team_color())
		_light.light_color = _team_color().lightened(0.3)
		_sweep_material.set_shader_parameter("tint", _team_color().lightened(0.35))
		_base_rim_material()


func set_cost(mana: int) -> void:
	_cost = mana
	if _tag != null:
		_tag.text = str(mana)
		_tag.visible = mana > 0 and not _token_mode


func set_available(on: bool) -> void:
	_available = on
	if _model == null:
		return
	_cracks.visible = not on and not _token_mode
	var overlay: Material = null if on else _dim()
	for mesh in _all_meshes(_figure):
		mesh.material_overlay = overlay
	for mesh in _all_meshes(_base):
		mesh.material_overlay = overlay
	if _tag != null:
		_tag.modulate = Color(1.0, 0.86, 0.4) if on else Color(0.62, 0.62, 0.66)


## 1 = just used, 0 = ready. Draws a sweep ring round the base that empties
## clockwise as the cooldown runs out.
func set_cooldown(fraction: float) -> void:
	_cooldown = clampf(fraction, 0.0, 1.0)
	if _sweep != null:
		_sweep.visible = _cooldown > 0.001 and not _token_mode
		_sweep_material.set_shader_parameter("remaining", _cooldown)


func set_held(on: bool) -> void:
	_held = on
	if _model == null:
		return
	_glow.visible = on and not _token_mode
	_light.visible = on and not _token_mode
	if _lift_tween != null:
		_lift_tween.kill()
	_lift_tween = create_tween()
	_lift_tween.tween_property(_model, "position:y", LIFT if on else 0.0, 0.12) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## Radius of the base, with a margin so a cursor near the foot still picks it.
func pick_radius() -> float:
	return BASE_RADIUS * SIZE + 0.004


func set_token_mode(on: bool) -> void:
	_token_mode = on
	if _model == null:
		return
	_base.visible = not on
	set_cost(_cost)
	set_cooldown(_cooldown)
	set_available(_available)
	set_held(_held)


func _apply_all() -> void:
	set_team(_team)
	set_cost(_cost)
	set_available(_available)
	set_cooldown(_cooldown)
	set_token_mode(_token_mode)
	_model.position.y = LIFT if (_held and not _token_mode) else 0.0
	_glow.visible = _held and not _token_mode
	_light.visible = _held and not _token_mode


func _team_color() -> Color:
	return FRIENDLY_COLOR if _team == 0 else ENEMY_COLOR


# ---------------------------------------------------------------- shell

func _build_shell() -> void:
	_model = Node3D.new()
	_model.name = "Model"
	_model.scale = Vector3.ONE * SIZE
	add_child(_model)

	_base = Node3D.new()
	_base.name = "Base"
	_model.add_child(_base)
	_cyl(_base, BASE_RADIUS * 0.96, BASE_RADIUS, 0.004, Vector3(0, 0.002, 0), _mat(&"wood_dark"))
	var rim := _cyl(_base, BASE_RADIUS + 0.0006, BASE_RADIUS + 0.0006, 0.0014, Vector3(0, 0.0026, 0), _mat(&"gold"))
	rim.name = "Rim"
	_cyl(_base, BASE_RADIUS * 0.93, BASE_RADIUS * 0.93, 0.0012, Vector3(0, 0.0046, 0), _mat(&"felt"))

	# Cracks: thin dark slivers across the base, shown while unavailable.
	_cracks = Node3D.new()
	_cracks.visible = false
	_base.add_child(_cracks)
	for c in [[0.0, 0.0, 0.026, 25.0], [0.006, -0.004, 0.018, -40.0], [-0.007, 0.006, 0.014, 70.0]]:
		var sliver := _box(_cracks, Vector3(0.0009, 0.0008, c[2]), Vector3(c[0], 0.0054, c[1]), _mat(&"crack"))
		sliver.rotation_degrees.y = c[3]

	# Cooldown sweep: a flat ring just outside the base.
	_sweep = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.056, 0.056)
	_sweep.mesh = quad
	_sweep.rotation_degrees.x = -90.0
	_sweep.position.y = 0.0058
	_sweep_material = ShaderMaterial.new()
	_sweep_material.shader = _get_ring_shader()
	_sweep.material_override = _sweep_material
	_sweep.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sweep.visible = false
	_model.add_child(_sweep)

	_tag = Label3D.new()
	_tag.pixel_size = 0.00032
	_tag.font_size = 64
	_tag.outline_size = 14
	_tag.modulate = Color(1.0, 0.86, 0.4)
	_tag.outline_modulate = Color(0.06, 0.04, 0.02)
	_tag.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_tag.shaded = false
	_tag.no_depth_test = true
	_tag.render_priority = 3
	_tag.position = Vector3(0, 0.068, 0)
	_tag.visible = false
	_model.add_child(_tag)

	_glow = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.034
	sphere.height = 0.068
	sphere.radial_segments = 24
	sphere.rings = 12
	_glow.mesh = sphere
	var glow_material := ShaderMaterial.new()
	glow_material.shader = _get_glow_shader()
	_glow.material_override = glow_material
	_glow.position.y = 0.028
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow.visible = false
	_model.add_child(_glow)

	_light = OmniLight3D.new()
	_light.omni_range = 0.3
	_light.light_energy = 0.9
	_light.position.y = 0.04
	_light.shadow_enabled = false
	_light.visible = false
	_model.add_child(_light)


func _base_rim_material() -> void:
	var rim := _base.get_node_or_null("Rim") as MeshInstance3D
	if rim != null:
		rim.material_override = _tint_material(Tint.MAIN)


func _rebuild_figure() -> void:
	if _figure != null:
		_model.remove_child(_figure)
		_figure.queue_free()
	_team_parts.clear()
	_figure = Node3D.new()
	_figure.name = "Figure"
	_figure.rotation_degrees.y = facing_degrees
	_model.add_child(_figure)
	if _id == &"archer":
		_build_archer()
	else:
		_build_footman()
	_base_rim_material()


## Sword-bearer: helmet with a nose guard, tabard in the team colour, a sword
## raised in the right hand and a round shield on the left arm.
func _build_footman() -> void:
	var f := _figure
	# Legs and boots.
	for s in [-1.0, 1.0]:
		_limb(f, Vector3(s * 0.0045, 0.0045, 0.0), Vector3(s * 0.0045, 0.0185, 0.0), 0.0036, _mat(&"leather"))
	# Tabard, belt, shoulders.
	_team_cyl(f, Tint.MAIN, 0.0078, 0.0098, 0.0185, Vector3(0, 0.0275, 0))
	_cyl(f, 0.0097, 0.0097, 0.0026, Vector3(0, 0.0205, 0), _mat(&"leather"))
	_cyl(f, 0.0086, 0.0086, 0.0015, Vector3(0, 0.0345, 0), _mat(&"steel"))
	# Head and helmet.
	_sphere(f, 0.0062, Vector3(0, 0.0425, 0), _mat(&"skin"))
	var helmet := _sphere(f, 0.0072, Vector3(0, 0.0445, 0), _mat(&"steel"))
	(helmet.mesh as SphereMesh).is_hemisphere = true
	(helmet.mesh as SphereMesh).height = 0.0072
	_cyl(f, 0.0074, 0.0074, 0.0013, Vector3(0, 0.0441, 0), _mat(&"steel"))
	_box(f, Vector3(0.0014, 0.0075, 0.0014), Vector3(0, 0.0418, 0.0066), _mat(&"steel"))
	# Crest in the team colour so the two sides differ at a glance.
	var crest := _team_box(f, Tint.DARK, Vector3(0.0022, 0.0045, 0.0115), Vector3(0, 0.0532, -0.0005))
	crest.name = "Crest"
	# Sword arm and sword, raised.
	_limb(f, Vector3(0.0085, 0.033, 0.0), Vector3(0.0125, 0.0285, 0.0065), 0.0028, _mat(&"skin"))
	var hand := Vector3(0.0125, 0.0285, 0.0065)
	_blade(f, hand + Vector3(0, -0.003, 0), hand + Vector3(0.002, 0.0235, 0.0016), 0.0032, 0.0011, _mat(&"blade"))
	_box(f, Vector3(0.0105, 0.0016, 0.0022), hand + Vector3(0.0003, 0.0012, 0.0003), _mat(&"gold"))
	_sphere(f, 0.0017, hand + Vector3(-0.0003, -0.0035, 0), _mat(&"gold"))
	# Shield on the left arm, face to the front.
	_limb(f, Vector3(-0.0085, 0.033, 0.0), Vector3(-0.0112, 0.027, 0.0035), 0.0028, _mat(&"skin"))
	var shield_at := Vector3(-0.0125, 0.0275, 0.0062)
	var rim_disc := _cyl(f, 0.0118, 0.0118, 0.0022, shield_at, _mat(&"steel"))
	rim_disc.rotation_degrees.x = 90.0
	var face := _team_cyl(f, Tint.MAIN, 0.0098, 0.0098, 0.0026, shield_at + Vector3(0, 0, 0.0006))
	face.rotation_degrees.x = 90.0
	var boss := _sphere(f, 0.0032, shield_at + Vector3(0, 0, 0.0021), _mat(&"gold"))
	boss.scale.z = 0.6


## Bowman: hood and cloak in the team colour, a bow held out front, a quiver
## on the back.
func _build_archer() -> void:
	var f := _figure
	for s in [-1.0, 1.0]:
		_limb(f, Vector3(s * 0.0042, 0.0045, 0.0), Vector3(s * 0.0042, 0.0185, 0.0), 0.0033, _mat(&"leather"))
	# Cloak: a cone, wider at the hem.
	_team_cyl(f, Tint.MAIN, 0.0052, 0.0105, 0.0235, Vector3(0, 0.0295, 0))
	_cyl(f, 0.0079, 0.0079, 0.0022, Vector3(0, 0.0235, 0), _mat(&"leather"))
	# Head under a pointed hood.
	_sphere(f, 0.0059, Vector3(0, 0.0425, 0.0006), _mat(&"skin"))
	var hood := _team_cyl(f, Tint.DARK, 0.0, 0.0078, 0.0125, Vector3(0, 0.0495, -0.0014))
	hood.rotation_degrees.x = -12.0
	_cyl(f, 0.0066, 0.0066, 0.003, Vector3(0, 0.0408, -0.0012), _mat_team_dark())
	# Quiver on the back with fletched arrows.
	var quiver := _cyl(f, 0.0033, 0.0029, 0.0185, Vector3(0.0045, 0.0345, -0.0092), _mat(&"leather"))
	quiver.rotation_degrees.x = 14.0
	for i in 3:
		var tip := Vector3(0.0045 + (i - 1) * 0.0018, 0.0462 + (i % 2) * 0.0008, -0.0112 - 0.0007 * (i - 1))
		_limb(f, tip + Vector3(0, -0.0035, 0.0006), tip, 0.0008, _mat(&"wood_light"))
		_box(f, Vector3(0.0022, 0.0035, 0.0007), tip + Vector3(0, 0.001, 0), _mat(&"fletch"))
	# Bow: a tall arc held upright at the left side, belly bulging outward so the
	# curve shows from the front (the tray figures face the player). The string
	# is straight between the tips.
	var grip := Vector3(-0.0215, 0.0295, 0.0035)
	var points: Array[Vector3] = []
	var half := 0.0235
	for i in 13:
		var t := float(i) / 12.0 * 2.0 - 1.0
		points.append(grip + Vector3(0.0115 * t * t, t * half, 0.0))
	var bow := MeshInstance3D.new()
	bow.mesh = _tube(points, 0.0017, 5)
	bow.material_override = _mat(&"wood_light")
	f.add_child(bow)
	_limb(f, points[0], points[12], 0.0005, _mat(&"string"))
	_limb(f, Vector3(-0.0085, 0.033, 0.0), grip + Vector3(0.0006, 0.0, 0.0), 0.0027, _mat(&"skin"))
	# Right arm rests at the side with the hand on the belt.
	_limb(f, Vector3(0.0085, 0.033, 0.0), Vector3(0.0105, 0.0245, 0.0025), 0.0027, _mat(&"skin"))


# ---------------------------------------------------------------- build helpers

func _cyl(parent: Node3D, top: float, bottom: float, height: float, at: Vector3, material: Material) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = height
	m.radial_segments = 14
	m.rings = 1
	return _instance(parent, m, at, material)


func _team_cyl(parent: Node3D, tint: int, top: float, bottom: float, height: float, at: Vector3) -> MeshInstance3D:
	var inst := _cyl(parent, top, bottom, height, at, _tint_material(tint))
	_team_parts.append([inst, tint])
	return inst


func _team_box(parent: Node3D, tint: int, size: Vector3, at: Vector3) -> MeshInstance3D:
	var inst := _box(parent, size, at, _tint_material(tint))
	_team_parts.append([inst, tint])
	return inst


func _sphere(parent: Node3D, radius: float, at: Vector3, material: Material) -> MeshInstance3D:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = 14
	m.rings = 7
	return _instance(parent, m, at, material)


func _box(parent: Node3D, size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	return _instance(parent, m, at, material)


## A round limb between two points.
func _limb(parent: Node3D, a: Vector3, b: Vector3, radius: float, material: Material) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = radius
	m.bottom_radius = radius
	m.height = a.distance_to(b)
	m.radial_segments = 8
	m.rings = 1
	m.cap_top = true
	var inst := _instance(parent, m, (a + b) * 0.5, material)
	inst.basis = _aim_y(b - a)
	return inst


## A flat blade between two points, wide in X before aiming.
func _blade(parent: Node3D, a: Vector3, b: Vector3, width: float, thick: float, material: Material) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = Vector3(width, a.distance_to(b), thick)
	var inst := _instance(parent, m, (a + b) * 0.5, material)
	inst.basis = _aim_y(b - a)
	return inst


static func _aim_y(direction: Vector3) -> Basis:
	return Basis(Quaternion(Vector3.UP, direction.normalized()))


func _instance(parent: Node3D, mesh: Mesh, at: Vector3, material: Material) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	inst.mesh = mesh
	inst.material_override = material
	inst.position = at
	parent.add_child(inst)
	return inst


## A thin tube along a polyline, for the bow.
static func _tube(points: Array[Vector3], radius: float, sides: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []
	for i in points.size():
		var tangent := (points[mini(i + 1, points.size() - 1)] - points[maxi(i - 1, 0)]).normalized()
		var side := tangent.cross(Vector3.RIGHT).normalized()
		var up := tangent.cross(side).normalized()
		var ring: Array[Vector3] = []
		for s in sides:
			var a := TAU * s / sides
			ring.append(points[i] + (side * cos(a) + up * sin(a)) * radius)
		rings.append(ring)
	for i in points.size() - 1:
		for s in sides:
			var s2 := (s + 1) % sides
			var a: Vector3 = rings[i][s]
			var b: Vector3 = rings[i][s2]
			var c: Vector3 = rings[i + 1][s2]
			var d: Vector3 = rings[i + 1][s]
			st.add_vertex(a)
			st.add_vertex(c)
			st.add_vertex(b)
			st.add_vertex(a)
			st.add_vertex(d)
			st.add_vertex(c)
	st.generate_normals()
	return st.commit()


static func _all_meshes(root: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if root == null:
		return out
	for child in root.get_children():
		if child is MeshInstance3D:
			out.append(child)
		out.append_array(_all_meshes(child))
	return out


# ---------------------------------------------------------------- materials

func _tint_material(tint: int) -> Material:
	var key := StringName("team_%d_%d" % [_team, tint])
	if not _materials.has(key):
		var c := _team_color()
		if tint == Tint.DARK:
			c = c.darkened(0.35)
		_materials[key] = _paint(c, 0.5)
	return _materials[key]


func _mat_team_dark() -> Material:
	return _tint_material(Tint.DARK)


static func _paint(color: Color, roughness: float, metallic: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	return m


static func _mat(key: StringName) -> Material:
	if _materials.has(key):
		return _materials[key]
	var m: StandardMaterial3D
	match key:
		&"skin": m = _paint(Color(0.86, 0.66, 0.5), 0.6)
		&"steel": m = _paint(Color(0.62, 0.65, 0.7), 0.4, 0.35)
		&"blade": m = _paint(Color(0.86, 0.88, 0.92), 0.25, 0.4)
		&"gold": m = _paint(Color(0.9, 0.7, 0.25), 0.35, 0.3)
		&"leather": m = _paint(Color(0.36, 0.22, 0.12), 0.8)
		&"wood_dark": m = _paint(Color(0.26, 0.16, 0.09), 0.75)
		&"wood_light": m = _paint(Color(0.6, 0.4, 0.2), 0.7)
		&"felt": m = _paint(Color(0.12, 0.16, 0.12), 1.0)
		&"fletch": m = _paint(Color(0.92, 0.9, 0.82), 0.9)
		&"string": m = _paint(Color(0.9, 0.88, 0.8), 0.9)
		&"crack": m = _paint(Color(0.02, 0.02, 0.02), 1.0)
		_: m = _paint(Color.MAGENTA, 1.0)
	_materials[key] = m
	return m


## Grey wash laid over a figure that cannot be used. A shader so it stays flat
## and dim whatever the table light does.
static func _dim() -> Material:
	if _dim_material == null:
		var shader := Shader.new()
		shader.code = "shader_type spatial;\nrender_mode unshaded, blend_mix, depth_draw_never;\nvoid fragment() { ALBEDO = vec3(0.30, 0.31, 0.35); ALPHA = 0.62; }\n"
		_dim_material = ShaderMaterial.new()
		_dim_material.shader = shader
		_dim_material.render_priority = 1
	return _dim_material


## Sweep ring: `remaining` of the circle is dark, clockwise from the top; the
## rest glows in the team tint.
static func _get_ring_shader() -> Shader:
	if _ring_shader == null:
		_ring_shader = Shader.new()
		_ring_shader.code = """shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
uniform vec4 tint : source_color = vec4(0.5, 0.7, 1.0, 1.0);
uniform float remaining = 0.0;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float inner = 0.33; float outer = 0.5;
	float edge = smoothstep(inner - 0.01, inner + 0.01, r) * (1.0 - smoothstep(outer - 0.01, outer + 0.01, r));
	float a = fract(atan(p.x, -p.y) / 6.28318530718);
	float dark = step(a, remaining);
	vec3 col = mix(tint.rgb * 1.3, vec3(0.03, 0.03, 0.05), dark);
	ALBEDO = col;
	ALPHA = edge * mix(0.9, 0.85, dark);
}
"""
	return _ring_shader


static func _get_glow_shader() -> Shader:
	if _glow_shader == null:
		_glow_shader = Shader.new()
		_glow_shader.code = """shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back;
uniform vec4 tint : source_color = vec4(0.5, 0.7, 1.0, 1.0);
void fragment() {
	float f = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.0);
	ALBEDO = tint.rgb * 1.6;
	ALPHA = clamp(f * 0.55 + 0.05, 0.0, 1.0);
}
"""
	return _glow_shader
