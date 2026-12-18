class_name PlayerController
extends Node3D
## The wizard. Owns the first-person camera and mouse look, decides which of the three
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
	MAP,        ## The war table: commanding units. Only while the table is focused.
}

@export_group("Scene wiring")
## The first-person camera. Left empty, the current viewport camera is used.
@export var camera: Camera3D
## Turned by mouse look. Should be the camera's parent, so that
## the camera keeps its own local offset.
@export var camera_pivot: Node3D
## The book page in the wizard's left hand. Assign the DiegeticSurface whose
## SubViewport holds SpellbookDrawer.
@export var spellbook_surface: DiegeticSurface
## The war table on the parapet. Its child SubViewport holds TacticalMap, which is
## drawn as a transparent ink overlay on the board; squad tokens stand on it.
@export var war_board: WarBoard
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

@export_group("Book and table")
## Raises and lowers the book. Raised, the cursor comes back so you can draw
## runes and looking around stops. Lowered, it sits at the bottom of the frame
## with only its edge showing and the mouse turns the head again.
@export var book_key: Key = KEY_Q
## Turns the view to the war table and back. At the table the cursor comes back
## and looking stops, as with the book. The book and the table are exclusive:
## two cursor surfaces at once would leave nowhere obvious for a click to go.
@export var table_key: Key = KEY_E
## Put the book down as soon as a spell that needs a target is recognised, so
## the player goes straight from drawing to aiming with the crosshair. The
## cursor spot on the page is remembered for the next Q as usual.
@export var lower_book_on_armed_spell: bool = true

@export_group("War table")
## Seconds the view takes to turn to the table, and to turn back.
@export var table_focus_time: float = 0.35
## Vertical FOV while leaning over the table; narrower than the walking view so
## the board fills more of the frame. Restored on leaving.
@export_range(20.0, 100.0, 1.0) var table_fov_degrees: float = 58.0

@export_group("Feedback")
## Degrees the camera pitches up when a Fireball leaves the hand. Additive on
## top of mouse look; it decays back to nothing, so aim never drifts.
@export var cast_recoil_degrees: float = 1.1
## Seconds the recoil takes to settle.
@export var cast_recoil_time: float = 0.25
## Master switch for explosion shake.
@export var shake_enabled: bool = true
## Peak rotation offset in degrees at trauma 1.0 (before squaring).
@export var shake_max_degrees: float = 4.0
## Speed of the shake noise.
@export var shake_frequency: float = 22.0
## Trauma lost per second. 1.4 means a full hit lasts under a second.
@export var shake_decay: float = 1.4
## Distance at which a blast gives trauma 0.5. Trauma = 1 / (1 + (d/this)^2) * 0.9:
## ~0.88 at 20 m, ~0.1 at 400 m, ~0.01 at 1200 m with the default 130.
@export var shake_half_distance: float = 130.0
## Extra trauma per kill, so a massacre shakes harder than a miss.
@export var shake_per_kill: float = 0.03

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

@export_group("Mouse look")
## With the book and the map both put away the mouse is captured and turns the
## wizard's head, all the way round: towers are spread over the whole field, so
## there is no "front" worth locking the view to. Spells are aimed with the
## crosshair in the middle of the screen.
## Degrees of turn per pixel of mouse movement.
@export var look_sensitivity: float = 0.12
## How far above the horizon the wizard can look. The pivot's authored pitch is
## where the view starts.
@export_range(0.0, 89.0, 1.0) var max_look_up_degrees: float = 60.0
## How far below the horizon. Steep, because the battle is at the tower's foot.
@export_range(0.0, 89.0, 1.0) var max_look_down_degrees: float = 80.0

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
## Escape hands the cursor back to the desktop. While set, nothing captures or
## confines the mouse; a click on the game takes it back.
var _cursor_released: bool = false
## Where the cursor was when each surface was last lowered, keyed by surface.
## Restored when that surface comes up again.
var _cursor_memory: Dictionary = {}
var _rest_rotation_degrees: Vector3 = Vector3.ZERO
## True while the view is turned to the war table.
var _table_focused: bool = false
## The press that began on the board keeps the drag until release.
var _table_grabbed: bool = false
var _table_last_position: Vector2 = Vector2.ZERO
var _table_viewport: SubViewport = null
var _tokens: WarTableTokens = null
var _summoning: WarTableSummoning = null
var _view_tween: Tween = null
## Head angles from before the table was focused, restored on leaving.
var _pre_table_yaw: float = 0.0
var _pre_table_pitch: float = 0.0
var _rest_fov: float = 70.0
## Absolute head angles in degrees, written onto the pivot every change. Kept
## here rather than read back from the pivot so yaw can wrap cleanly.
var _look_yaw: float = 0.0
var _look_pitch: float = 0.0

# Camera feedback offsets, applied to the camera's own local rotation so mouse
# look (on the pivot) is never touched. The book and map surfaces are children
# of the camera and rays come from the same camera, so picking stays exactly
# consistent with what is drawn mid-shake.
var _camera_rest_rotation: Vector3 = Vector3.ZERO
var _trauma: float = 0.0
var _recoil: float = 0.0
var _shake_noise: FastNoiseLite = null
var _shake_time: float = 0.0
var _offset_dirty: bool = false
var _popups: ImpactPopups = null


func _ready() -> void:
	if camera == null:
		camera = get_viewport().get_camera_3d()
	if camera == null:
		push_warning("PlayerController: no Camera3D assigned and none active. Targeting is disabled.")
	if camera_pivot != null:
		_rest_rotation_degrees = camera_pivot.rotation_degrees
		_look_pitch = _rest_rotation_degrees.x
		_look_yaw = _rest_rotation_degrees.y
	if camera != null:
		_rest_fov = camera.fov
		_camera_rest_rotation = camera.rotation
		_shake_noise = FastNoiseLite.new()
		_shake_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
		_shake_noise.seed = 7
		_popups = ImpactPopups.new()
		_popups.camera = camera
		add_child(_popups)

	if spellbook_surface != null:
		spellbook = spellbook_surface.get_content() as SpellbookDrawer
	_setup_war_table()

	mana = max_mana
	GameEvents.mana_changed.emit(mana, max_mana)

	# Player sits under the tower rig, so this is where "home" is.
	_home_transform = global_transform
	_build_fade()
	GameEvents.teleport_requested.connect(_on_teleport_requested)
	GameEvents.summon_requested.connect(_on_summon_requested)
	GameEvents.tower_owner_changed.connect(_on_tower_owner_changed)
	GameEvents.match_ended.connect(func(_winner: int) -> void: _match_over = true)

	# The spellbook announces recognised gestures; we decide what to do with them.
	GameEvents.gesture_recognized.connect(_on_gesture_recognized)
	GameEvents.spell_cast.connect(_on_spell_cast_feedback)
	GameEvents.fireball_detonated.connect(_on_fireball_detonated)

	# The book has run its own _ready (children first), so whether it starts
	# raised is already settled.
	_apply_mouse_mode()


func _process(delta: float) -> void:
	_teleport_cooldown_left = maxf(0.0, _teleport_cooldown_left - delta)
	_regenerate_mana(delta)
	SpellLibrary.tick_cooldowns(delta)
	_tick_prepared_spell(delta)
	_update_focus()
	_update_reticle()
	_update_camera_feedback(delta)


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
	var next := Focus.WORLD
	if _table_focused:
		if _table_grabbed or _carrying_figurine() or _board_under_cursor():
			next = Focus.MAP
	else:
		var surface := _grabbed_surface
		if surface == null:
			surface = surface_under_cursor()
		if surface != null and surface == spellbook_surface:
			next = Focus.SPELLBOOK

	if next != focus:
		var previous := focus
		focus = next
		GameEvents.focus_changed.emit(focus, previous)


## In look mode the crosshair is always up in the middle of the screen, because
## with the cursor hidden it is the only way to know what a click will hit. It
## takes the armed spell's colour. In cursor mode it only follows the mouse
## while a spell is armed, as before.
func _update_reticle() -> void:
	if reticle == null:
		return
	var looking := is_mouse_looking()
	var aiming := focus == Focus.WORLD and prepared_spell != null
	reticle.visible = looking or aiming
	if not reticle.visible:
		return
	reticle.global_position = aim_point() - reticle.size * 0.5
	if prepared_spell != null:
		reticle.modulate = prepared_spell.color
	else:
		reticle.modulate = Color(1, 1, 1, 0.55)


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
	# A click on the game after Escape takes the mouse back, and does nothing
	# else: the player was clicking to return, not to cast.
	if _cursor_released and event is InputEventMouseButton and event.is_pressed():
		_cursor_released = false
		_apply_mouse_mode()
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseMotion and is_mouse_looking():
		# The view is still turning back from the table; a flick now would fight it.
		if _view_tween != null and _view_tween.is_running():
			get_viewport().set_input_as_handled()
			return
		_apply_mouse_look((event as InputEventMouseMotion).relative)
		get_viewport().set_input_as_handled()
		return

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

	elif event is InputEventKey and event.is_pressed() and not event.is_echo():
		var key := event as InputEventKey

		# Checked before the match because the keys are configurable, and `match`
		# would bind a variable pattern rather than compare against it.
		if key.keycode == book_key and spellbook_surface != null:
			toggle_spellbook()
			get_viewport().set_input_as_handled()
			return

		if key.keycode == table_key and war_board != null and camera_pivot != null:
			toggle_table()
			get_viewport().set_input_as_handled()
			return

		if key.keycode == home_key:
			GameEvents.teleport_requested.emit(null)
			get_viewport().set_input_as_handled()
			return

		match key.keycode:
			KEY_ESCAPE:
				# First press puts down a carried figurine, then an armed spell,
				# and only then frees the cursor.
				if _carrying_figurine():
					_summoning.cancel_hold()
				elif prepared_spell != null:
					clear_prepared_spell()
				else:
					_cursor_released = not _cursor_released
					_apply_mouse_mode()
				get_viewport().set_input_as_handled()


## Where a spell or a surface ray is aimed from, in viewport pixels: the centre
## of the screen while mouse-looking, the cursor otherwise.
func aim_point() -> Vector2:
	if is_mouse_looking():
		return get_viewport().get_visible_rect().size * 0.5
	return get_viewport().get_mouse_position()


## Which interface surface, if any, the aim point is on.
func surface_under_cursor() -> DiegeticSurface:
	var hit := raycast_from_screen(aim_point(), surface_mask)
	if hit.is_empty():
		return null
	return hit.get("collider") as DiegeticSurface


## True when the cursor is over the board's collider (the table must be focused
## for that to mean anything).
func _board_under_cursor() -> bool:
	return _board_at(aim_point())


## True when the board's collider is under the viewport point `screen`.
func _board_at(screen: Vector2) -> bool:
	if war_board == null:
		return false
	var hit := raycast_from_screen(screen, surface_mask)
	var collider := hit.get("collider") as Node
	return collider != null and war_board.is_ancestor_of(collider)


## Hands a mouse event to the book or the table. Returns true if one took it.
func _route_surface_input(event: InputEvent) -> bool:
	if camera == null or is_mouse_looking():
		return false
	if _table_focused:
		return _route_table_input(event)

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


## Mouse events on the war table go to TacticalMap exactly as they did on the
## paper map: ray to board uv, uv to MapViewport pixels, push into the viewport.
## A press that landed on the board keeps the drag until release, even off its edge.
func _route_table_input(event: InputEvent) -> bool:
	if _table_viewport == null:
		return false
	# The figurine tray and a carried figurine come first: the tray is off the
	# board's collider, and a carried figurine owns the mouse until it is dropped.
	# A press already grabbed by the board keeps its drag.
	if _summoning != null and not _table_grabbed and _summoning.handle_input(event):
		return true
	var button := event as InputEventMouseButton
	if button != null:
		var routable := button.button_index == MOUSE_BUTTON_LEFT \
				or button.button_index == MOUSE_BUTTON_RIGHT
		if not routable:
			return false

	# The event's own position, which is the cursor in play; this keeps the
	# routing testable with synthetic events.
	var mouse := get_viewport().get_mouse_position()
	var mouse_event := event as InputEventMouse
	if mouse_event != null:
		mouse = mouse_event.position
	var origin := camera.project_ray_origin(mouse)
	var direction := camera.project_ray_normal(mouse)

	# A tower piece stands up off the board, so the ray meets the flat base plane
	# well beyond its foot. A left press (and its release) on a piece is mapped to
	# the piece's foot instead, which is where TacticalMap has the tower.
	var tower_uv = null
	if button != null and button.button_index == MOUSE_BUTTON_LEFT \
			and (button.pressed or _table_grabbed):
		tower_uv = pick_table_tower(origin, direction)

	if not _table_grabbed and tower_uv == null and not _board_at(mouse):
		return false

	var uv = tower_uv if tower_uv != null else war_board.ray_to_uv(origin, direction)
	if uv == null:
		return false
	var at: Vector2 = (uv as Vector2) * Vector2(_table_viewport.size)

	if button != null and button.pressed:
		_table_grabbed = true

	var converted := event.duplicate()
	if converted is InputEventMouseButton:
		(converted as InputEventMouseButton).position = at
		(converted as InputEventMouseButton).global_position = at
	elif converted is InputEventMouseMotion:
		var motion := converted as InputEventMouseMotion
		motion.relative = at - _table_last_position
		motion.velocity = Vector2.ZERO
		motion.position = at
		motion.global_position = at
	_table_last_position = at
	_table_viewport.push_input(converted, true)

	if button != null and not button.pressed:
		_table_grabbed = false
	return true


## Hit-tests a mouse ray against the tower pieces on the board, each a vertical
## cylinder standing on its foot, and returns the nearest hit piece's foot as a
## board uv, or null. Candidates are the capture towers and the friendly home
## (the enemy home is not clickable, as on the map). Sizes come from
## WarBoard._make_tower_piece: about 0.036 m tall and 0.012 m wide per unit of
## scale (crown plus roof cone, and the 0.0105 m crown ring), scale 1.7 for the
## home and 1.0 for capture towers. Board-local metres, scaled by the board's scale.
func pick_table_tower(origin: Vector3, direction: Vector3) -> Variant:
	if war_board == null or not war_board.is_inside_tree():
		return null
	var pieces: Array = []
	for node in get_tree().get_nodes_in_group(&"capture_towers"):
		var tower := node as Node3D
		if tower != null:
			pieces.append([tower.global_position, 1.0])
	for node in get_tree().get_nodes_in_group(TowerWard.GROUP):
		var ward := node as TowerWard
		if ward != null and ward.team == Unit.Team.FRIENDLY:
			pieces.append([ward.global_position, 1.7])
	var basis := war_board.global_transform.basis
	var up := basis.y.normalized()
	var unit_scale := basis.get_scale().x
	var best_t := INF
	var best_uv = null
	for piece in pieces:
		var uv := war_board.world_to_uv(piece[0])
		var foot := war_board.to_global(war_board.uv_to_local(uv))
		var height: float = 0.036 * float(piece[1]) * unit_scale
		var radius: float = 0.012 * float(piece[1]) * unit_scale
		var t := _ray_vs_cylinder(origin, direction, foot, up, height, radius)
		if t >= 0.0 and t < best_t:
			best_t = t
			best_uv = uv
	return best_uv


## Distance along the ray to the closest approach to the segment foot..foot+up*height
## when that approach is within `radius`, else -1. A capsule rather than a capped
## cylinder: indistinguishable at these sizes and it has no edge cases.
func _ray_vs_cylinder(origin: Vector3, direction: Vector3, foot: Vector3,
		up: Vector3, height: float, radius: float) -> float:
	var w := origin - foot
	var b := direction.dot(up)
	var d := direction.dot(w)
	var e := up.dot(w)
	var denom := 1.0 - b * b
	var s := 0.0
	if denom > 0.00001:
		s = (e - b * d) / denom
	s = clampf(s, 0.0, height)
	var on_axis := foot + up * s
	var t := (on_axis - origin).dot(direction)
	if t < 0.0:
		return -1.0
	var closest := origin + direction * t
	return t if closest.distance_to(on_axis) <= radius else -1.0


## Finds the table's TacticalMap, turns it into an ink overlay, hands its texture
## to the board and starts the squad tokens. Everything is found under the
## board, so the scene needs no extra wiring.
func _setup_war_table() -> void:
	if war_board == null:
		return
	for child in war_board.get_children():
		var viewport := child as SubViewport
		if viewport == null:
			continue
		for inner in viewport.get_children():
			if inner is TacticalMap:
				_table_viewport = viewport
				tactical_map = inner
	if tactical_map == null:
		push_warning("PlayerController: war_board has no SubViewport with a TacticalMap.")
		return
	tactical_map.overlay_mode = true
	war_board.set_overlay_texture(_table_viewport.get_texture())
	_tokens = WarTableTokens.new()
	_tokens.name = "WarTableTokens"
	_tokens.setup(war_board, tactical_map)
	add_child(_tokens)
	_summoning = WarTableSummoning.new()
	_summoning.name = "WarTableSummoning"
	_summoning.setup(war_board, self)
	add_child(_summoning)


# -----------------------------------------------------------------------------
# Spellbook stowing and the war table
# -----------------------------------------------------------------------------

func toggle_spellbook() -> void:
	if spellbook_surface != null:
		set_spellbook_raised(not spellbook_surface.is_raised())


func toggle_table() -> void:
	if war_board != null:
		set_table_focused(not _table_focused)


## True while a figurine is being carried over the table.
func _carrying_figurine() -> bool:
	return _summoning != null and _summoning.is_holding()


func is_table_focused() -> bool:
	return _table_focused


## Raising the book leaves the table (the view turns back, see _leave_table),
## and either one being up switches the mouse from turning the head to driving
## a cursor.
func set_spellbook_raised(value: bool) -> void:
	_switch_surfaces(value, false if value else _table_focused)


func set_table_focused(value: bool) -> void:
	if value and (war_board == null or camera_pivot == null or camera == null):
		return
	_switch_surfaces(false if value else _book_raised(), value)


func _book_raised() -> bool:
	return spellbook_surface != null and spellbook_surface.is_raised()


## Puts the book and the table into the wanted state in one pass, then sets the
## mouse mode once. Doing it in one pass matters: lowering the book on the way
## to the table must not flick the mouse into capture for a frame, or the cursor
## would jump.
##
## The cursor is remembered per surface (the book, the board). Leaving one stores
## where the cursor was; coming back puts the cursor there, so you pick up on the
## page or the table exactly where you left off.
func _switch_surfaces(want_book: bool, want_table: bool) -> void:
	if want_book and spellbook_surface == null:
		want_book = false
	var book_was := _book_raised()
	var table_was := _table_focused
	if book_was == want_book and table_was == want_table:
		return
	var cursor := get_viewport().get_mouse_position()
	var remember := Input.mouse_mode != Input.MOUSE_MODE_CAPTURED

	if book_was and not want_book:
		if remember:
			_cursor_memory[spellbook_surface] = cursor
		_set_surface_raised(spellbook_surface, false)
		if spellbook != null and spellbook.is_capturing():
			# A half-drawn stroke the player can no longer see is not one they
			# can finish.
			spellbook.clear()
	if table_was and not want_table:
		if remember:
			_cursor_memory[war_board] = cursor
		_leave_table()
	if want_table and not table_was:
		_enter_table()
	if want_book and not book_was:
		_set_surface_raised(spellbook_surface, true)

	_apply_mouse_mode()
	var arrived: Object = null
	if want_table and not table_was:
		arrived = war_board
	elif want_book and not book_was:
		arrived = spellbook_surface
	if arrived != null and not _cursor_released:
		# First time up there is nothing remembered. The middle of the screen
		# sits between book and table, the same distance from either, and the
		# table turn leaves the board centred there.
		#
		# Viewport.warp_mouse, not Input.warp_mouse: the remembered spot is in
		# viewport coordinates, and with canvas_items stretch on a maximised
		# window those are smaller than window pixels. Input.warp_mouse takes
		# window pixels, so it put the cursor proportionally up and to the left.
		get_viewport().warp_mouse(_cursor_memory.get(arrived, get_viewport().get_visible_rect().size * 0.5))


## Turns the view to the board centre and narrows the FOV a little. The camera's
## own transform is never touched (the book is its child); only the pivot turns.
func _enter_table() -> void:
	_table_focused = true
	_pre_table_yaw = _look_yaw
	_pre_table_pitch = _look_pitch
	var direction := war_board.centre_global() - camera.global_position
	var parent := camera_pivot.get_parent() as Node3D
	if parent != null:
		direction = parent.global_transform.basis.inverse() * direction
	var euler := Basis.looking_at(direction, Vector3.UP).get_euler()
	var pitch := clampf(rad_to_deg(euler.x), -max_look_down_degrees, max_look_up_degrees)
	_tween_view(pitch, rad_to_deg(euler.y), table_fov_degrees)


## Back to the view from before the table, in every case. Raising the book from
## the table does the same: the next thing after drawing a rune is aiming at the
## battlefield the player was looking at, and a book held over a view of the
## table's own relief would be a dead end.
func _leave_table() -> void:
	if _summoning != null:
		_summoning.cancel_hold()
	_table_focused = false
	_table_grabbed = false
	_tween_view(_pre_table_pitch, _pre_table_yaw, _rest_fov)


func _tween_view(pitch: float, yaw: float, fov: float) -> void:
	if _view_tween != null:
		_view_tween.kill()
	var from_yaw := _look_yaw
	var to_yaw := from_yaw + wrapf(yaw - from_yaw, -180.0, 180.0)
	var from_pitch := _look_pitch
	var from_fov := camera.fov
	_view_tween = create_tween()
	_view_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_view_tween.tween_method(func(t: float) -> void:
		_look_yaw = wrapf(lerpf(from_yaw, to_yaw, t), -180.0, 180.0)
		_look_pitch = lerpf(from_pitch, pitch, t)
		_write_look()
		camera.fov = lerpf(from_fov, fov, t),
		0.0, 1.0, maxf(table_focus_time, 0.01))


## Lowering has to tidy up after itself: a surface still holding the mouse grab
## would keep eating clicks meant for the battlefield.
func _set_surface_raised(surface: DiegeticSurface, value: bool) -> void:
	if surface == null or surface.is_raised() == value:
		return
	surface.set_raised(value)
	if not value and _grabbed_surface == surface:
		_grabbed_surface = null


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
	return raycast_from_screen(aim_point(), 0b1)


# -----------------------------------------------------------------------------
# Spell flow
# -----------------------------------------------------------------------------

func _on_gesture_recognized(spell: SpellData, _score: float) -> void:
	if spell.targeting == SpellData.Targeting.SELF:
		# No aiming step: fire it where the wizard stands.
		_attempt_commit(spell, global_position, self)
	else:
		prepare_spell(spell)
		# The next thing the player wants is to aim, and aiming is mouse look
		# with the crosshair. Lowering here saves a Q press on every cast.
		# Self-targeted spells leave the book up: there is nothing to aim, so
		# the player is likely to draw the next rune straight away.
		if lower_book_on_armed_spell:
			set_spellbook_raised(false)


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
	var hit := raycast_from_screen(aim_point())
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

## True while the book is up or the table is focused: the mouse drives a cursor.
func is_cursor_mode() -> bool:
	return _book_raised() or _table_focused


## True while the mouse turns the head: book down, table not focused and the cursor not
## handed back to the desktop with Escape.
func is_mouse_looking() -> bool:
	return camera_pivot != null and not _cursor_released and not is_cursor_mode()


## The one place the OS mouse mode is set, so the three states (looking,
## cursor, released) can never disagree with it.
##
## Looking uses CAPTURED: hidden, and motion keeps arriving at the window edge,
## which full turns need. Cursor mode uses CONFINED rather than VISIBLE so a
## fast stroke on the book cannot slide off into another window.
func _apply_mouse_mode() -> void:
	if _cursor_released:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif is_mouse_looking():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CONFINED


func _apply_mouse_look(relative: Vector2) -> void:
	_look_yaw = wrapf(_look_yaw - relative.x * look_sensitivity, -180.0, 180.0)
	_look_pitch = clampf(_look_pitch - relative.y * look_sensitivity,
			-max_look_down_degrees, max_look_up_degrees)
	_write_look()


func _write_look() -> void:
	camera_pivot.rotation_degrees = Vector3(_look_pitch, _look_yaw, _rest_rotation_degrees.z)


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


## The player dropped a figurine on the war table: check the Summoner's rules
## (cap, cooldown), then the purse, pay, and start the summon. Mana is spent only
## after Summoner.refusal() is clear, so a refused summon never costs anything.
func _on_summon_requested(figurine_id: StringName, destination: Vector3) -> void:
	if _match_over or TowerWard.match_is_over(get_tree()):
		return
	var figurine := FigurineLibrary.get_figurine(figurine_id)
	var summoner := get_tree().get_first_node_in_group(Summoner.GROUP) as Summoner
	if figurine == null or summoner == null:
		_refuse("Summoning is not available")
		return
	var reason := summoner.refusal(Unit.Team.FRIENDLY, figurine_id)
	if not reason.is_empty():
		if reason == "squad cap":
			reason = "squad cap %d/%d" % [summoner.squad_count(Unit.Team.FRIENDLY), summoner.max_squads]
		_refuse(reason)
		return
	if mana < figurine.mana_cost:
		_refuse("not enough mana")
		return
	if summoner.summon(Unit.Team.FRIENDLY, figurine_id, destination):
		spend_mana(figurine.mana_cost)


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

	# The board travels with the wizard, so the focused view would be stale.
	if _table_focused:
		_switch_surfaces(_book_raised(), false)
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


## A new tower faces its own way, so the head starts again from the pivot's
## authored pose relative to it.
func _reset_head_look() -> void:
	if _view_tween != null:
		_view_tween.kill()
	if camera != null:
		camera.fov = _rest_fov
	_look_pitch = _rest_rotation_degrees.x
	_look_yaw = _rest_rotation_degrees.y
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


# -----------------------------------------------------------------------------
# Camera feedback: cast recoil and explosion shake
# -----------------------------------------------------------------------------

func _on_spell_cast_feedback(spell: SpellData, _target: Vector3, _collider: Node) -> void:
	if spell != null and spell.id == SpellLibrary.FIREBALL:
		_recoil = 1.0


func _on_fireball_detonated(position: Vector3, _radius: float, _caster_team: int,
		_hits: int, kills: int) -> void:
	if not shake_enabled or camera == null:
		return
	var ratio := camera.global_position.distance_to(position) / maxf(shake_half_distance, 1.0)
	var amount := 0.9 / (1.0 + ratio * ratio) + shake_per_kill * float(kills)
	# Shake squares trauma, so adding then clamping keeps stacked blasts bounded.
	_trauma = minf(1.0, maxf(_trauma, amount) + 0.1 * minf(_trauma, amount))


func _update_camera_feedback(delta: float) -> void:
	if camera == null:
		return
	if _trauma <= 0.0 and _recoil <= 0.0:
		if _offset_dirty:
			camera.rotation = _camera_rest_rotation
			_offset_dirty = false
		return
	_trauma = maxf(0.0, _trauma - shake_decay * delta)
	if cast_recoil_time > 0.0:
		_recoil = maxf(0.0, _recoil - delta / cast_recoil_time)
	else:
		_recoil = 0.0
	_shake_time += delta * shake_frequency
	var power := _trauma * _trauma * shake_max_degrees
	var offset := Vector3.ZERO
	if power > 0.0 and _shake_noise != null:
		offset = Vector3(
			_shake_noise.get_noise_2d(_shake_time, 0.0),
			_shake_noise.get_noise_2d(_shake_time, 100.0),
			_shake_noise.get_noise_2d(_shake_time, 200.0) * 0.6) * power
	# Squared ease: kicks hard at the moment of the cast, then settles smoothly.
	offset.x += cast_recoil_degrees * _recoil * _recoil
	camera.rotation = _camera_rest_rotation + Vector3(deg_to_rad(offset.x),
			deg_to_rad(offset.y), deg_to_rad(offset.z))
	_offset_dirty = true
