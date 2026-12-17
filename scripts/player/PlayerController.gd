class_name PlayerController
extends Node3D
## The wizard. Owns the fixed first-person camera, decides which of the three
## interface areas currently has focus, converts screen clicks into 3D world
## targets, and holds the mana pool.
##
## Deliberately it does NOT know how a gesture is recognised or how the map is
## drawn. It listens to GameEvents for "a spell was recognised" and publishes
## "a spell was cast". Swap the spellbook for a hotbar later and nothing here
## needs to change.
##
## Attach this to a Node3D positioned at the top of the tower, with the camera
## rig as its children. See docs/SETUP.md for the exact node tree.

## Which interface area the mouse is currently working in.
## The value is decided by cursor position, except while a panel has grabbed the
## mouse mid-stroke or mid-drag, in which case that panel keeps focus.
enum Focus {
	NONE,
	SPELLBOOK,  ## Left panel: drawing a spell.
	WORLD,      ## Centre: aiming into the 3D battlefield.
	MAP,        ## Right panel: commanding units.
}

@export_group("Scene wiring")
## The fixed first-person camera. Left empty, the current viewport camera is used.
@export var camera: Camera3D
## Rotated by the optional head-look. Should be the camera's parent, so that
## the camera keeps its own local offset.
@export var camera_pivot: Node3D
## The book page in the wizard's left hand. Assign the DiegeticSurface whose
## SubViewport holds SpellbookDrawer.
@export var spellbook_surface: DiegeticSurface
## The map lying on the parapet stone. Assign the DiegeticSurface whose
## SubViewport holds TacticalMap.
@export var map_surface: DiegeticSurface
## Optional crosshair Control that follows the mouse while aiming.
@export var reticle: Control

@export_group("Targeting")
## How far into the world a targeting ray reaches, in metres.
@export var ray_length: float = 2000.0
## Which physics layers a targeting ray may hit. Defaults to layers 1-3
## (terrain, friendly units, enemy units).
@export_flags_3d_physics var target_mask: int = 0b111
## Layer the book page and map sit on (layer 5). Kept out of `target_mask` on
## purpose: the book is physically between the eye and the battlefield, so a
## spell ray would otherwise always stop on the book.
@export_flags_3d_physics var surface_mask: int = 0b10000

@export_group("Spellbook")
## Raises and lowers the book. Lowered, it sits at the bottom of the frame with
## only its edge showing: you can see the wizard is still holding it, but the
## battlefield is unobstructed and the whole view is free for aiming.
@export var stow_key: Key = KEY_F

@export_group("Resources")
@export var max_mana: float = 100.0
@export var mana_regen_per_second: float = 6.0

@export_group("Towers and teleporting")
## Seconds between teleports. Returning home because your tower fell ignores it.
@export var teleport_cooldown: float = 4.0
## Seconds the screen takes to fade back in after a teleport. The move itself
## is instant; the fade hides the cut.
@export var teleport_fade: float = 0.3
## Pressing this asks to return to the home tower.
@export var home_key: Key = KEY_H
## Extra mana per second for every capture tower the friendly side holds.
@export var mana_per_held_tower: float = 1.5

@export_group("Prepared spell")
## Seconds an armed spell waits for a target before it fizzles. 0 disables the
## timeout and the spell stays armed until cast or cancelled.
@export var prepared_spell_timeout: float = 8.0

@export_group("Mouse")
## Keep the cursor inside the window during play. Escape toggles it back off so
## you can reach other windows.
@export var confine_mouse: bool = true

@export_group("Head look (optional)")
## The wizard cannot walk, but letting the player lean into the view sells the
## tower. Hold the middle mouse button to look around. Off by default because
## the brief calls for a fixed camera.
@export var enable_head_look: bool = false
@export var look_sensitivity: float = 0.12
@export_range(0.0, 90.0, 1.0) var max_yaw_degrees: float = 25.0
@export_range(0.0, 90.0, 1.0) var max_pitch_degrees: float = 15.0

## Currently active interface area. Read-only from outside.
var focus: Focus = Focus.NONE
## Resolved from the surfaces at startup, so the rest of the game can talk to
## the Controls without caring that they are painted onto objects in the world.
var spellbook: SpellbookDrawer
var tactical_map: TacticalMap
## The spell armed and waiting for a target, or null.
var prepared_spell: SpellData = null
var mana: float = 0.0

## The capture tower the wizard stands on, or null at the home tower. Typed
## Node3D, not CaptureTower, so this script does not depend on that class.
var current_tower: Node3D = null

var _prepared_timer: float = 0.0
var _home_transform: Transform3D = Transform3D.IDENTITY
var _teleport_cooldown_left: float = 0.0
var _match_over: bool = false
var _fade_rect: ColorRect = null
var _fade_tween: Tween = null
## The surface that took the last mouse press. It keeps receiving events until
## the button comes up, so a stroke that runs off the edge of the page still
## finishes on the page instead of casting into the battlefield.
var _grabbed_surface: DiegeticSurface = null
var _mouse_confined: bool = false
var _looking: bool = false
var _look_return_position: Vector2 = Vector2.ZERO
var _rest_rotation_degrees: Vector3 = Vector3.ZERO
var _look_yaw: float = 0.0
var _look_pitch: float = 0.0


func _ready() -> void:
	if camera == null:
		camera = get_viewport().get_camera_3d()
	if camera == null:
		push_warning("PlayerController: no Camera3D assigned and none active. Targeting is disabled.")
	if camera_pivot != null:
		_rest_rotation_degrees = camera_pivot.rotation_degrees

	if spellbook_surface != null:
		spellbook = spellbook_surface.get_content() as SpellbookDrawer
	if map_surface != null:
		tactical_map = map_surface.get_content() as TacticalMap

	mana = max_mana
	GameEvents.mana_changed.emit(mana, max_mana)

	# Player sits under the tower rig, so this is where "home" is.
	_home_transform = global_transform
	_build_fade()
	GameEvents.teleport_requested.connect(_on_teleport_requested)
	GameEvents.tower_owner_changed.connect(_on_tower_owner_changed)
	GameEvents.match_ended.connect(func(_winner: int) -> void: _match_over = true)

	# The spellbook announces recognised gestures; we decide what to do with them.
	GameEvents.gesture_recognized.connect(_on_gesture_recognized)

	_set_mouse_confined(confine_mouse)


func _process(delta: float) -> void:
	_teleport_cooldown_left = maxf(0.0, _teleport_cooldown_left - delta)
	_regenerate_mana(delta)
	SpellLibrary.tick_cooldowns(delta)
	_tick_prepared_spell(delta)
	_update_focus()
	_update_reticle()


# -----------------------------------------------------------------------------
# Focus
# -----------------------------------------------------------------------------

## Decides which interface the mouse is working in.
##
## Because the book and the map are objects in the world rather than rectangles
## on the screen, "what is the cursor over" is answered with a raycast, exactly
## the way aiming a spell is. A surface that is mid-interaction wins outright:
## if you start a stroke on the page and your hand drifts past its edge you are
## still drawing, and releasing must not fire a spell at the battlefield.
func _update_focus() -> void:
	var surface := _grabbed_surface
	if surface == null:
		surface = surface_under_cursor()

	var next := Focus.WORLD
	if surface != null and surface == spellbook_surface:
		next = Focus.SPELLBOOK
	elif surface != null and surface == map_surface:
		next = Focus.MAP

	if next != focus:
		var previous := focus
		focus = next
		GameEvents.focus_changed.emit(focus, previous)


func _update_reticle() -> void:
	if reticle == null:
		return
	var aiming := focus == Focus.WORLD and prepared_spell != null
	reticle.visible = aiming
	if not aiming:
		return
	reticle.global_position = get_viewport().get_mouse_position() - reticle.size * 0.5
	reticle.modulate = prepared_spell.color


# -----------------------------------------------------------------------------
# Input
# -----------------------------------------------------------------------------

## Every mouse event is offered to the diegetic surfaces first; whatever they
## decline is aimed at the battlefield instead.
##
## This replaces the mouse_filter trick a screen-space HUD would use. There is
## no longer a Control under the cursor to swallow the click, so the routing has
## to be explicit: _route_surface_input returns true when the book or the map
## took the event.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		if _route_surface_input(event):
			get_viewport().set_input_as_handled()
			return

	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		match button.button_index:
			MOUSE_BUTTON_LEFT:
				if button.pressed:
					_try_cast_at_cursor()
					get_viewport().set_input_as_handled()
			MOUSE_BUTTON_RIGHT:
				if button.pressed and prepared_spell != null:
					clear_prepared_spell()
					get_viewport().set_input_as_handled()
			MOUSE_BUTTON_MIDDLE:
				if enable_head_look:
					_set_looking(button.pressed)
					get_viewport().set_input_as_handled()

	elif event is InputEventMouseMotion and _looking:
		_apply_head_look((event as InputEventMouseMotion).relative)

	elif event is InputEventKey and event.is_pressed() and not event.is_echo():
		var key := event as InputEventKey

		# Checked before the match because the key is configurable, and `match`
		# would bind a variable pattern rather than compare against it.
		if key.keycode == stow_key and spellbook_surface != null:
			toggle_spellbook()
			get_viewport().set_input_as_handled()
			return

		if key.keycode == home_key:
			GameEvents.teleport_requested.emit(null)
			get_viewport().set_input_as_handled()
			return

		match key.keycode:
			KEY_ESCAPE:
				# First press drops an armed spell, second frees the cursor.
				if prepared_spell != null:
					clear_prepared_spell()
				else:
					_set_mouse_confined(not _mouse_confined)
				get_viewport().set_input_as_handled()


## Which interface surface, if any, the cursor is pointing at.
func surface_under_cursor() -> DiegeticSurface:
	var hit := raycast_from_screen(get_viewport().get_mouse_position(), surface_mask)
	if hit.is_empty():
		return null
	return hit.get("collider") as DiegeticSurface


## Hands a mouse event to the book or the map. Returns true if one took it.
func _route_surface_input(event: InputEvent) -> bool:
	if camera == null or _looking:
		return false

	var button := event as InputEventMouseButton
	if button != null:
		# Leave the middle button and the wheel to the controller itself.
		var routable := button.button_index == MOUSE_BUTTON_LEFT \
				or button.button_index == MOUSE_BUTTON_RIGHT
		if not routable:
			return false

	var target := _grabbed_surface
	if target == null:
		target = surface_under_cursor()
	if target == null:
		return false

	if button != null and button.pressed:
		_grabbed_surface = target

	var mouse := get_viewport().get_mouse_position()
	var at := target.ray_to_viewport(
			camera.project_ray_origin(mouse), camera.project_ray_normal(mouse))
	target.push(event, at)

	if button != null and not button.pressed:
		_grabbed_surface = null
	return true


# -----------------------------------------------------------------------------
# Spellbook stowing
# -----------------------------------------------------------------------------

func toggle_spellbook() -> void:
	if spellbook_surface != null:
		set_spellbook_raised(not spellbook_surface.is_raised())


## Lowering has to tidy up after itself. A half-drawn stroke the player can no
## longer see is not a stroke they can finish, and a surface still holding the
## mouse grab would keep eating clicks meant for the battlefield.
func set_spellbook_raised(value: bool) -> void:
	if spellbook_surface == null or spellbook_surface.is_raised() == value:
		return
	spellbook_surface.set_raised(value)

	if not value:
		if _grabbed_surface == spellbook_surface:
			_grabbed_surface = null
		if spellbook != null and spellbook.is_capturing():
			spellbook.clear()


# -----------------------------------------------------------------------------
# Screen to world
# -----------------------------------------------------------------------------

## Casts a ray from a point on the screen into the battlefield.
##
## `screen_position` is in viewport pixels, which is exactly what
## get_viewport().get_mouse_position() returns. This works because the 3D
## camera renders the full window and the UI panels merely sit on top of it. If
## you later move the 3D view into a SubViewport so it is letterboxed inside the
## centre panel, convert the position into that SubViewport's space first.
##
## Returns the dictionary from PhysicsDirectSpaceState3D.intersect_ray:
## empty on a miss, otherwise keys including "position", "normal", "collider".
func raycast_from_screen(screen_position: Vector2, mask: int = -1) -> Dictionary:
	if camera == null:
		return {}
	var space := camera.get_world_3d().direct_space_state
	var from := camera.project_ray_origin(screen_position)
	var to := from + camera.project_ray_normal(screen_position) * ray_length
	var query := PhysicsRayQueryParameters3D.create(from, to, mask if mask >= 0 else target_mask)
	query.collide_with_bodies = true
	query.collide_with_areas = true
	return space.intersect_ray(query)


## Where on the ground the cursor is pointing, ignoring units. Handy for ground
## previews. Returns false in `hit` when the ray misses the terrain entirely.
func ground_point_under_cursor() -> Dictionary:
	return raycast_from_screen(get_viewport().get_mouse_position(), 0b1)


# -----------------------------------------------------------------------------
# Spell flow
# -----------------------------------------------------------------------------

func _on_gesture_recognized(spell: SpellData, _score: float) -> void:
	if spell.targeting == SpellData.Targeting.SELF:
		# No aiming step: fire it where the wizard stands.
		_attempt_commit(spell, global_position, self)
	else:
		prepare_spell(spell)


## Arms a spell. The next click in the 3D view will cast it.
func prepare_spell(spell: SpellData) -> void:
	prepared_spell = spell
	_prepared_timer = prepared_spell_timeout
	GameEvents.spell_prepared.emit(spell)


func clear_prepared_spell() -> void:
	if prepared_spell == null:
		return
	prepared_spell = null
	_prepared_timer = 0.0
	GameEvents.spell_cleared.emit()


func _tick_prepared_spell(delta: float) -> void:
	if prepared_spell == null or prepared_spell_timeout <= 0.0:
		return
	_prepared_timer -= delta
	if _prepared_timer <= 0.0:
		clear_prepared_spell()


func _try_cast_at_cursor() -> void:
	if prepared_spell == null:
		return
	var hit := raycast_from_screen(get_viewport().get_mouse_position())
	if hit.is_empty():
		GameEvents.cast_failed.emit(prepared_spell, "nothing under the cursor")
		return

	var collider := hit.get("collider") as Node
	if prepared_spell.targeting == SpellData.Targeting.UNIT and not _is_unit(collider):
		GameEvents.cast_failed.emit(prepared_spell, "that spell needs a unit target")
		return

	_attempt_commit(prepared_spell, hit["position"] as Vector3, collider)


## Runs the shared cost and cooldown checks, then publishes the cast.
func _attempt_commit(spell: SpellData, target_position: Vector3, collider: Node) -> void:
	if not spell.is_ready():
		GameEvents.cast_failed.emit(spell, "on cooldown (%.1fs)" % spell.cooldown_remaining)
		return
	if mana < spell.mana_cost:
		GameEvents.cast_failed.emit(spell, "not enough mana")
		return

	spend_mana(spell.mana_cost)
	spell.cooldown_remaining = spell.cooldown
	GameEvents.spell_cast.emit(spell, target_position, collider)
	clear_prepared_spell()


func _is_unit(node: Node) -> bool:
	return node != null and node.is_in_group(Unit.GROUP_ALL)


# -----------------------------------------------------------------------------
# Mana
# -----------------------------------------------------------------------------

func spend_mana(amount: float) -> void:
	mana = maxf(0.0, mana - amount)
	GameEvents.mana_changed.emit(mana, max_mana)


func _regenerate_mana(delta: float) -> void:
	if mana >= max_mana:
		return
	var income := mana_regen_per_second + mana_per_held_tower * held_tower_count()
	mana = minf(max_mana, mana + income * delta)
	GameEvents.mana_changed.emit(mana, max_mana)


# -----------------------------------------------------------------------------
# Mouse mode and head look
# -----------------------------------------------------------------------------

## CONFINED keeps the cursor inside the window but still visible, which is what
## a mouse-driven game like this wants. VISIBLE lets it leave. We never use
## CAPTURED except during head-look, because a hidden cursor cannot draw runes.
func _set_mouse_confined(confined: bool) -> void:
	_mouse_confined = confined
	Input.mouse_mode = Input.MOUSE_MODE_CONFINED if confined else Input.MOUSE_MODE_VISIBLE


func _set_looking(active: bool) -> void:
	if active == _looking or camera_pivot == null:
		return
	_looking = active
	if active:
		# Remember where the cursor was so the player does not lose their place
		# in the spellbook while glancing across the battlefield.
		_look_return_position = get_viewport().get_mouse_position()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		_set_mouse_confined(_mouse_confined)
		Input.warp_mouse(_look_return_position)


func _apply_head_look(relative: Vector2) -> void:
	_look_yaw = clampf(_look_yaw - relative.x * look_sensitivity, -max_yaw_degrees, max_yaw_degrees)
	_look_pitch = clampf(_look_pitch - relative.y * look_sensitivity, -max_pitch_degrees, max_pitch_degrees)
	camera_pivot.rotation_degrees = _rest_rotation_degrees + Vector3(_look_pitch, _look_yaw, 0.0)


# -----------------------------------------------------------------------------
# Capture towers and teleporting
# -----------------------------------------------------------------------------
# Written against CaptureTower's duck-typed contract (group "capture_towers",
# owner_team, stand_transform()) so this script never names the class.

const TOWER_GROUP: StringName = &"capture_towers"


## How many capture towers the friendly side holds right now.
func held_tower_count() -> int:
	var count := 0
	for tower in get_tree().get_nodes_in_group(TOWER_GROUP):
		if _is_friendly_held(tower):
			count += 1
	return count


func _is_friendly_held(tower: Node) -> bool:
	return tower != null and int(tower.get("owner_team")) == Unit.Team.FRIENDLY


func teleport_cooldown_remaining() -> float:
	return _teleport_cooldown_left


## Tell the player something went wrong with a teleport. There is no notice
## signal, so this reuses cast_failed with a null spell; the book and the
## match HUD both show the text.
func _refuse(reason: String) -> void:
	GameEvents.cast_failed.emit(null, reason)


## `tower` null means home. Refusals leave the player where they are.
func _on_teleport_requested(tower: Node3D) -> void:
	if _match_over or TowerWard.match_is_over(get_tree()):
		return
	if tower == current_tower:
		_refuse("Already here")
		return
	if tower != null and not _is_friendly_held(tower):
		_refuse("Teleport: that tower is not yours")
		return
	if _teleport_cooldown_left > 0.0:
		_refuse("Teleport: cooldown %ds" % ceili(_teleport_cooldown_left))
		return
	if _teleport_to(tower):
		_teleport_cooldown_left = teleport_cooldown


## Moves the Player node. Returns false when the tower cannot say where to stand.
func _teleport_to(tower: Node3D) -> bool:
	var target := _home_transform
	if tower != null:
		if not tower.has_method("stand_transform"):
			return false
		target = tower.call("stand_transform")

	global_transform = target
	current_tower = tower
	clear_prepared_spell()
	_reset_head_look()
	_play_fade()
	GameEvents.player_teleported.emit(tower)
	return true


func _on_tower_owner_changed(tower: Node3D, new_owner: int, _previous_owner: int) -> void:
	if tower == null or tower != current_tower or new_owner == Unit.Team.FRIENDLY:
		return
	_teleport_to(null)
	_refuse("Tower lost - back home")


func _reset_head_look() -> void:
	_set_looking(false)
	_look_yaw = 0.0
	_look_pitch = 0.0
	if camera_pivot != null:
		camera_pivot.rotation_degrees = _rest_rotation_degrees


## A black rect on its own CanvasLayer, so no scene node is needed. It starts
## each teleport opaque and fades out: the cut is instant, the fade hides it.
func _build_fade() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 50
	_fade_rect = ColorRect.new()
	_fade_rect.color = Color(0, 0, 0, 1)
	_fade_rect.modulate.a = 0.0
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_fade_rect)
	add_child(layer)


func _play_fade() -> void:
	if _fade_rect == null or teleport_fade <= 0.0:
		return
	if _fade_tween != null:
		_fade_tween.kill()
	_fade_rect.modulate.a = 1.0
	_fade_tween = create_tween()
	_fade_tween.tween_property(_fade_rect, "modulate:a", 0.0, teleport_fade)
