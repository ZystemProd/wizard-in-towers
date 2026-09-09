class_name SoldierVisual
extends Node3D
## A soldier built out of boxes at runtime, with an arm that can swing a sword
## or draw a bow.
##
## Placeholder geometry, like TowerParapet: it exists so combat can be watched
## and tuned before there is a modelled, rigged soldier. From the tower a unit
## covers roughly twenty screen pixels, so what matters here is silhouette and
## motion, not detail. The legs and the raised arm are what make a formation
## read as men rather than markers.
##
## SWAPPING IN A REAL MODEL
##   Replace this node with the imported scene and reimplement three functions:
##   play_attack(), flash_hit() and launch_point(). Unit.gd calls nothing else.
##   play_attack() would then drive an AnimationPlayer instead of a Tween.

## Which arm pose and weapon to build. Mirrors Unit.Role.
enum Weapon { SWORD, BOW }

@export var weapon: Weapon = Weapon.SWORD:
	set(value):
		weapon = value
		if is_inside_tree():
			rebuild()

## Drives the torso, the leg wraps and the shield face. The unit sets this from
## its team, so one scene serves both armies.
@export var team_color: Color = Color(0.24, 0.36, 0.62):
	set(value):
		team_color = value
		_apply_team_color()

@export_group("Proportions")
## Total height in metres, helmet included. The collision capsule in the unit
## scene should match.
@export var soldier_height: float = 1.8
@export var shoulder_width: float = 0.62

@export_group("Palette")
@export var leather_color: Color = Color(0.30, 0.22, 0.15)
@export var steel_color: Color = Color(0.66, 0.68, 0.72)
@export var skin_color: Color = Color(0.72, 0.55, 0.42)
@export var wood_color: Color = Color(0.40, 0.28, 0.16)
## Colour the whole soldier flashes towards when hit.
@export var hit_color: Color = Color(1.0, 0.92, 0.85)

## Moved forward on a strike, so the blow carries the body with it.
var _body: Node3D
## Shoulder joint of the arm that holds the sword, or draws the string.
var _weapon_arm: Node3D
## The other shoulder: shield for a swordsman, bow for an archer.
var _offhand_arm: Node3D
## Where an arrow leaves the bow. Null for a swordsman.
var _launch: Node3D

var _weapon_rest: float = 0.0
var _offhand_rest: float = 0.0

## Every material we made, so a hit can flash the whole soldier at once.
var _materials: Array[StandardMaterial3D] = []
var _base_colors: Array[Color] = []
## Multiplier applied to team_color for each material, or NAN where the
## material is not team-coloured. Parallel to _materials.
var _team_shades: Array[float] = []

var _attack_tween: Tween
var _flash_tween: Tween


func _ready() -> void:
	rebuild()


## Clears and regenerates the soldier. Safe to call after changing any export.
func rebuild() -> void:
	if _attack_tween != null:
		_attack_tween.kill()
	if _flash_tween != null:
		_flash_tween.kill()
	for child in get_children():
		remove_child(child)
		child.queue_free()

	_materials.clear()
	_base_colors.clear()
	_team_shades.clear()

	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)

	_build_torso()
	_build_arms()
	_apply_team_color()


# -----------------------------------------------------------------------------
# Animation
# -----------------------------------------------------------------------------

## Swings the weapon so the blow lands exactly `windup` seconds from now, then
## returns to rest over `recovery`.
##
## The timings are passed in rather than exported here because Unit.gd owns
## them: the damage tick and the animation have to agree, and a single owner
## for that number is what stops them drifting apart.
func play_attack(windup: float, recovery: float) -> void:
	if _weapon_arm == null or windup <= 0.0:
		return
	if _attack_tween != null:
		_attack_tween.kill()
	_attack_tween = create_tween()

	if weapon == Weapon.SWORD:
		_build_sword_swing(windup, recovery)
	else:
		_build_bow_draw(windup, recovery)


func _build_sword_swing(windup: float, recovery: float) -> void:
	# Most of the windup is the raise, so the strike itself snaps.
	var raise_time := windup * 0.62
	var strike_time := maxf(windup - raise_time, 0.04)
	var back := maxf(recovery, 0.12)

	# -150 puts the arm up and behind the head, not merely behind the back. The
	# difference matters: at -100 the blade sits horizontal and the soldier
	# reads as holding a spear rather than winding up a chop.
	_attack_tween.tween_property(_weapon_arm, "rotation_degrees:x", -150.0, raise_time) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_SINE)
	_attack_tween.tween_property(_weapon_arm, "rotation_degrees:x", 68.0, strike_time) \
			.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	# The lunge starts with the strike, not with the raise.
	_attack_tween.parallel().tween_property(_body, "position:z", -0.20, strike_time) \
			.set_ease(Tween.EASE_OUT)

	_attack_tween.tween_property(_weapon_arm, "rotation_degrees:x", _weapon_rest, back) \
			.set_ease(Tween.EASE_IN_OUT)
	_attack_tween.parallel().tween_property(_body, "position:z", 0.0, back) \
			.set_ease(Tween.EASE_IN_OUT)


func _build_bow_draw(windup: float, recovery: float) -> void:
	# Pull the string hand back, then let it snap forward as the arrow leaves.
	var draw_time := windup * 0.82
	var release_time := maxf(windup - draw_time, 0.05)
	var back := maxf(recovery * 0.6, 0.15)

	_attack_tween.tween_property(_weapon_arm, "rotation_degrees:x", 30.0, draw_time) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_SINE)
	_attack_tween.parallel().tween_property(_offhand_arm, "rotation_degrees:x", 92.0, draw_time)
	_attack_tween.tween_property(_weapon_arm, "rotation_degrees:x", 66.0, release_time) \
			.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)

	_attack_tween.tween_property(_weapon_arm, "rotation_degrees:x", _weapon_rest, back) \
			.set_ease(Tween.EASE_IN_OUT)
	_attack_tween.parallel().tween_property(_offhand_arm, "rotation_degrees:x", _offhand_rest, back) \
			.set_ease(Tween.EASE_IN_OUT)


## Brief pale flash over the whole soldier. At this range a flash is the only
## damage cue that survives; a blood decal would be a few subpixels.
func flash_hit(duration: float = 0.22) -> void:
	if _flash_tween != null:
		_flash_tween.kill()
	_flash_tween = create_tween()
	_flash_tween.tween_method(_apply_flash, 1.0, 0.0, duration).set_ease(Tween.EASE_OUT)


func _apply_flash(amount: float) -> void:
	for i in _materials.size():
		_materials[i].albedo_color = _base_colors[i].lerp(hit_color, amount)


## World position an arrow should leave from. Falls back to the chest, so a
## swordsman handed a bow's job still fires from somewhere sensible.
func launch_point() -> Vector3:
	if _launch != null:
		return _launch.global_position
	return global_position + Vector3.UP * soldier_height * 0.72


# -----------------------------------------------------------------------------
# Construction
# -----------------------------------------------------------------------------

func _build_torso() -> void:
	var h := soldier_height
	var half := shoulder_width * 0.5

	_box("LegLeft", Vector3(0.17, h * 0.43, 0.20), Vector3(-half * 0.48, h * 0.215, 0.0),
			_team_material(0.55))
	_box("LegRight", Vector3(0.17, h * 0.43, 0.20), Vector3(half * 0.48, h * 0.215, 0.0),
			_team_material(0.55))
	_box("Torso", Vector3(shoulder_width * 0.82, h * 0.34, 0.29), Vector3(0.0, h * 0.60, 0.0),
			_team_material(1.0))
	# A belt splits the torso from the legs at a glance.
	_box("Belt", Vector3(shoulder_width * 0.86, h * 0.045, 0.31), Vector3(0.0, h * 0.435, 0.0),
			_plain(leather_color))
	_box("Head", Vector3(0.20, 0.21, 0.20), Vector3(0.0, h * 0.89, 0.0), _plain(skin_color))
	# The helmet is the brightest thing on the model, so the head stays legible
	# against dark ground.
	_box("Helm", Vector3(0.23, 0.10, 0.23), Vector3(0.0, h * 0.955, 0.0), _plain(steel_color))


func _build_arms() -> void:
	var h := soldier_height
	var shoulder_y := h * 0.72
	var half := shoulder_width * 0.5

	if weapon == Weapon.SWORD:
		_weapon_rest = 12.0
		_offhand_rest = 18.0
	else:
		# An archer stands with the bow arm out straight and the string hand
		# already up by the chest.
		_weapon_rest = 62.0
		_offhand_rest = 86.0

	# Both arms are also splayed outwards, away from the body's centre line.
	# Without it the bow stands straight through the archer's own face, and the
	# sword clips the leg on the way down. The outward angle is the pivot's Z,
	# and because the bow's frame cancels the X afterwards the pair works out as
	# a yaw, which leaves the bow standing upright.
	var weapon_out := 10.0 if weapon == Weapon.SWORD else 14.0
	var offhand_out := -12.0 if weapon == Weapon.SWORD else -26.0
	_weapon_arm = _arm("WeaponArm", Vector3(half, shoulder_y, 0.0), _weapon_rest, weapon_out)
	_offhand_arm = _arm("OffhandArm", Vector3(-half, shoulder_y, 0.0), _offhand_rest, offhand_out)

	if weapon == Weapon.SWORD:
		_build_sword(_weapon_arm)
		_build_shield(_offhand_arm)
	else:
		_build_bow(_offhand_arm)


## A shoulder joint with an upper arm hanging from it. Rotating the joint about
## its local X swings the arm forward for positive angles and back for
## negative ones, because a unit's forward is -Z. Its local Z swings the arm
## out sideways: positive towards the soldier's right, negative towards its
## left. Only X is animated; the outward angle is set once and left alone.
func _arm(node_name: String, at: Vector3, rest_degrees: float,
		out_degrees: float = 0.0) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = node_name
	pivot.position = at
	pivot.rotation_degrees = Vector3(rest_degrees, 0.0, out_degrees)
	_body.add_child(pivot)

	var arm_length := soldier_height * 0.30
	_box("Limb", Vector3(0.14, arm_length, 0.14), Vector3(0.0, -arm_length * 0.5, 0.0),
			_plain(leather_color), pivot)
	return pivot


func _build_sword(arm: Node3D) -> void:
	# Everything hangs further down the arm's own axis, so the blade sweeps
	# through the same arc the hand does.
	var hand := -soldier_height * 0.30
	_box("Grip", Vector3(0.05, 0.20, 0.05), Vector3(0.0, hand - 0.08, 0.0),
			_plain(leather_color), arm)
	_box("Guard", Vector3(0.27, 0.05, 0.07), Vector3(0.0, hand - 0.19, 0.0),
			_plain(steel_color), arm)
	_box("Blade", Vector3(0.085, 0.78, 0.035), Vector3(0.0, hand - 0.60, 0.0),
			_plain(steel_color), arm)


func _build_shield(arm: Node3D) -> void:
	var hand := -soldier_height * 0.30
	_box("Shield", Vector3(0.44, 0.54, 0.05), Vector3(0.0, hand - 0.04, -0.11),
			_team_material(1.15), arm)
	_box("Boss", Vector3(0.13, 0.13, 0.04), Vector3(0.0, hand - 0.04, -0.15),
			_plain(steel_color), arm)


func _build_bow(arm: Node3D) -> void:
	var hand := -soldier_height * 0.30
	# The arm points forward at rest, so the bow needs a frame of its own to
	# stand upright in the world. Cancelling the arm's rest angle does that.
	var grip := Node3D.new()
	grip.name = "BowGrip"
	grip.position = Vector3(0.0, hand, 0.0)
	grip.rotation_degrees = Vector3(-_offhand_rest, 0.0, 0.0)
	arm.add_child(grip)

	_box("Stave", Vector3(0.05, 1.10, 0.05), Vector3.ZERO, _plain(wood_color), grip)
	# Tips angled back, which is the whole silhouette of a bow at this size.
	var upper := _box("StaveUpper", Vector3(0.045, 0.26, 0.045), Vector3(0.0, 0.62, 0.05),
			_plain(wood_color), grip)
	upper.rotation_degrees = Vector3(-14.0, 0.0, 0.0)
	var lower := _box("StaveLower", Vector3(0.045, 0.26, 0.045), Vector3(0.0, -0.62, 0.05),
			_plain(wood_color), grip)
	lower.rotation_degrees = Vector3(14.0, 0.0, 0.0)
	_box("String", Vector3(0.012, 1.34, 0.012), Vector3(0.0, 0.0, 0.09),
			_plain(Color(0.86, 0.83, 0.74)), grip)

	_launch = Node3D.new()
	_launch.name = "Launch"
	# Just in front of the stave, so arrows do not appear to start inside it.
	_launch.position = Vector3(0.0, 0.0, -0.12)
	grip.add_child(_launch)


func _box(node_name: String, box_size: Vector3, at: Vector3, material: StandardMaterial3D,
		parent: Node = null) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = box_size
	mesh.material = material

	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = at
	(parent if parent != null else _body).add_child(instance)
	return instance


## A material with a fixed colour, registered for the hit flash.
func _plain(colour: Color) -> StandardMaterial3D:
	return _register(colour, NAN)


## A material tinted from team_color. `shade` above 1 lightens, below darkens.
func _team_material(shade: float) -> StandardMaterial3D:
	return _register(_shaded(shade), shade)


func _register(colour: Color, shade: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	material.roughness = 0.85
	_materials.append(material)
	_base_colors.append(colour)
	_team_shades.append(shade)
	return material


func _shaded(shade: float) -> Color:
	return Color(team_color.r * shade, team_color.g * shade, team_color.b * shade)


func _apply_team_color() -> void:
	for i in _materials.size():
		var shade := _team_shades[i]
		if is_nan(shade):
			continue
		var tinted := _shaded(shade)
		_base_colors[i] = tinted
		_materials[i].albedo_color = tinted
