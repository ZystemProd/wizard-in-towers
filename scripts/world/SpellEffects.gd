class_name SpellEffects
extends Node3D
## Turns a "spell was cast" event into something visible and something harmful.
##
## This is placeholder plumbing, not final VFX. It exists so the whole loop
## (draw a rune -> arm a spell -> click the field -> something happens) can be
## played and felt on day one. Replace the generated sphere with a real
## GPUParticles3D scene per spell when you have art. Fireball already has one:
## it gets no sphere here, only GameEvents.fireball_detonated, which
## FireballImpactFx draws.

## Damage a POINT spell deals at the centre of its blast, falling off to zero
## at the edge of its effect_radius.
@export var point_damage: float = 60.0
## How much a UNIT-targeted support spell restores.
@export var support_heal: float = 40.0
@export var flash_duration: float = 0.45
## Damage a Shield dome soaks for friendly units inside it before collapsing.
## About ten footman blows, or one dome per enemy squad's opening volley.
@export var shield_capacity: float = 150.0
## Seconds a dome lasts if never broken. Matches the spell's cooldown, so a
## player who recasts on cooldown can keep one dome up but never stack two.
@export var shield_duration: float = 8.0

@export_group("Fireball impact")
## Knock-back strength at the centre of a Fireball, falling off with the
## damage. 1.0 is Unit.knockback_distance (a few metres) for a soldier at
## ground zero; a man at the rim barely stumbles.
@export var fireball_knockback: float = 1.0

@export_group("Fireball flight")
## Where the player's Fireball leaves from. Left empty, the current viewport
## camera is used, which follows the player when they teleport between towers.
@export var player_launch_origin: Node3D
## Offset from the launch origin in its own frame: a little forward and below
## the eye, so the ball leaves from in front of the wizard's hand rather than
## from inside the camera.
@export var player_launch_offset: Vector3 = Vector3(0.4, -0.6, -2.0)


func _ready() -> void:
	GameEvents.spell_cast.connect(_on_spell_cast)
	GameEvents.enemy_spell_cast.connect(_on_enemy_spell_cast)


## The enemy wizard's spells, mirrored: same impact and same falloff as the
## player's, but aimed at the player's units. EnemyWizard emits this when its
## Fireball lands (its ball is timed to arrive with the telegraph), so this is
## already the arrival moment and applies at once. Damage goes through
## Unit.take_damage, so a Shield dome over the target soaks it.
func _on_enemy_spell_cast(spell: SpellData, target_position: Vector3) -> void:
	if spell.id == SpellLibrary.FIREBALL:
		_fireball_impact(target_position, spell, Unit.GROUP_FRIENDLY, Unit.Team.ENEMY)
		return
	_spawn_flash(target_position, spell.color, spell.effect_radius)
	if spell.targeting == SpellData.Targeting.POINT:
		_damage_area(target_position, spell.effect_radius, Unit.GROUP_FRIENDLY, 0.0)


func _on_spell_cast(spell: SpellData, target_position: Vector3, collider: Node) -> void:
	if spell.id == SpellLibrary.SHIELD:
		ShieldDome.spawn(self, target_position, spell.color, Unit.Team.FRIENDLY,
				spell.effect_radius, shield_capacity, shield_duration)
		return

	if spell.id == SpellLibrary.FIREBALL:
		# Damage waits for the ball to land; see _detonate().
		FireballProjectile.launch(self, _player_launch_point(target_position),
				target_position, spell.color, _detonate.bind(spell, Unit.GROUP_ENEMY))
		return

	_spawn_flash(target_position, spell.color, spell.effect_radius)

	match spell.targeting:
		SpellData.Targeting.UNIT:
			if collider is Unit:
				(collider as Unit).heal(support_heal)
		SpellData.Targeting.POINT:
			_damage_area(target_position, spell.effect_radius, Unit.GROUP_ENEMY, 0.0)
		SpellData.Targeting.SELF:
			pass


## The player's Fireball arriving: the same falloff damage the instant spells
## use, applied now rather than at the cast. Damage goes through
## Unit.take_damage, so a Shield raised while the ball was in the air counts.
func _detonate(at: Vector3, spell: SpellData, group: StringName) -> void:
	_fireball_impact(at, spell, group, Unit.Team.FRIENDLY)


## Everything a Fireball does on landing, for either side. No sphere flash:
## FireballImpactFx draws the explosion from fireball_detonated, which is
## emitted last so its hits and kills describe what actually happened.
func _fireball_impact(at: Vector3, spell: SpellData, group: StringName, caster_team: int) -> void:
	_burn_forests(at, spell.effect_radius)
	var result := _damage_area(at, spell.effect_radius, group, fireball_knockback)
	GameEvents.fireball_detonated.emit(at, spell.effect_radius, caster_team,
			result.x, result.y)


## Sets alight every unburned ForestPatch the blast circle reaches (Milestone
## 2b). Burned before the damage is applied, so the soldiers it reveals are
## revealed as the blast lands. The burn itself deals no damage: fire here only
## takes the cover away.
func _burn_forests(centre: Vector3, radius: float) -> void:
	for node in get_tree().get_nodes_in_group(ForestPatch.GROUP):
		var forest := node as ForestPatch
		if forest != null and not forest.is_burned and forest.overlaps_circle(centre, radius):
			forest.burn()


## The world point the player's Fireball leaves from. Falls back to a point
## above the target when there is no camera (headless tests), so the ball
## still flies and lands.
func _player_launch_point(target: Vector3) -> Vector3:
	var origin := player_launch_origin
	if origin == null and is_inside_tree():
		origin = get_viewport().get_camera_3d()
	if origin == null:
		return target + Vector3.UP * 60.0
	return origin.global_transform * player_launch_offset


## Damages every unit in `group` within radius, scaled by how close to the
## centre it was, and returns Vector2i(hits, kills). A hit is any living unit
## inside the radius, even one a Shield fully protected; a kill is one alive
## before the blast and dead after it. With knockback > 0 every unit the
## damage reached is shoved (or, if it died, flung) by knockback * falloff; a
## man whose dome soaked the whole blast stands firm, so the shield reads.
## The group is copied first: a unit that dies leaves it mid-loop.
func _damage_area(centre: Vector3, radius: float, group: StringName,
		knockback: float) -> Vector2i:
	var hits := 0
	var kills := 0
	if radius <= 0.0:
		return Vector2i.ZERO
	for node in get_tree().get_nodes_in_group(group).duplicate():
		var unit := node as Unit
		if unit == null or unit.is_dead():
			continue
		var distance := unit.global_position.distance_to(centre)
		if distance > radius:
			continue
		var falloff := 1.0 - distance / radius
		var before := unit.health
		hits += 1
		unit.take_damage(point_damage * falloff)
		if unit.is_dead():
			kills += 1
		if knockback > 0.0 and unit.health < before:
			unit.knock_back(centre, knockback * falloff)
	return Vector2i(hits, kills)


## A quick expanding sphere. Built in code so the project runs before any
## Blender assets exist.
func _spawn_flash(at: Vector3, colour: Color, radius: float) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = maxf(radius, 0.5)
	mesh.height = mesh.radius * 2.0

	var material := StandardMaterial3D.new()
	material.albedo_color = Color(colour, 0.45)
	material.emission_enabled = true
	material.emission = colour
	material.emission_energy_multiplier = 2.0
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.material = material

	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	add_child(instance)
	instance.global_position = at
	instance.scale = Vector3.ONE * 0.2

	# Tweens clean themselves up with the node they animate, so no bookkeeping.
	var tween := instance.create_tween()
	tween.set_parallel(true)
	tween.tween_property(instance, "scale", Vector3.ONE, flash_duration) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.tween_property(material, "albedo_color:a", 0.0, flash_duration)
	tween.chain().tween_callback(instance.queue_free)
