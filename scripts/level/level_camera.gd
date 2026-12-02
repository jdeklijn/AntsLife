class_name PlayfieldCamera
extends Camera3D

# Emitted after the view changes: the name is "front", "left", "back", "right", "top" or
# "bottom", and the index counts the quarter turns (0 = start view, 1 = left, 2 = back, 3 = right)
signal view_changed(view_name: String, view_index: int)

# Pan speed in world units per second, measured at a field of view of 20 degrees.
# It scales with the zoom, so the movement on screen feels the same at any zoom level.
@export var pan_speed: float = 8.0

# Hold the left mouse button and drag to slide the level in the plane of the screen.
# A press that stays within this many pixels is a click, which selects an ant.
@export var drag_threshold: float = 6.0
# On: the level follows the mouse, like dragging a map. Off: the view moves the same way
# you drag, which is the direction WASD uses.
@export var drag_follows_mouse: bool = true

# Hold the right mouse button and drag to turn the camera freely around the level.
# The value is radians of rotation per pixel of mouse movement.
@export var mouse_sensitivity: float = 0.005
# Set this when dragging up and down feels the wrong way round
@export var invert_mouse_y: bool = false
# The camera stops just before looking straight up or down, so the view cannot flip
@export var max_pitch: float = 1.55

# Zoom limits, as field of view in degrees (smaller = zoomed in)
@export var min_fov: float = 5.0
@export var max_fov: float = 40.0
# How far the camera is zoomed in when the game starts. The field of view set on this node
# is divided by it: 1 = exactly the scene's fov, 2 = twice as close, 0.5 = twice as far.
# This is the same thing the mouse wheel does, but for the view the game opens with.
@export_range(0.25, 4.0, 0.05) var start_zoom: float = 2.0
# How far the side views look down on the field, in degrees. 0 is level with the grass,
# 90 straight down. The front view the game opens with uses this too, so the ant is seen
# from above instead of edge-on. Set it to -1 to keep the angle of the Camera3D node.
@export_range(-1.0, 89.0, 1.0) var side_pitch_degrees: float = 30.0
# How far the opening view is turned to the right, in degrees. A small angle shows the
# side of the field as well, so the grass and the cut-away soil read as a 3D scene
# instead of a flat front view. Set it to 0 to look straight at the front face.
@export_range(-45.0, 45.0, 1.0) var start_yaw_degrees: float = 0.0
# The field of view is multiplied by this for every notch of the mouse wheel
@export var wheel_zoom_step: float = 0.9
# The field of view is halved this many times per second while + or - is held
@export var key_zoom_rate: float = 0.5

# The camera turns around the level. These are only fallbacks: when a level is found in
# the scene its size sets the centre and the pan bounds, so a level can grow without
# editing the numbers here.
@export var level_center: Vector3 = Vector3(5.0, 6.0, -5.0)
# The point the camera looks at can never leave this box (the size of the level)
@export var bounds_min: Vector3 = Vector3(0.0, 0.0, -10.0)
@export var bounds_max: Vector3 = Vector3(10.0, 12.0, 0.0)
# Take the centre, the pan bounds and the starting zoom from the level in the scene.
# Turn this off to keep the values above exactly as they are.
@export var fit_level: bool = true
# The level size the starting view above was tuned for. The starting distance grows or
# shrinks with the level, so a bigger level keeps the same relative framing.
const DESIGN_SIZE := Vector3(10.0, 12.0, 10.0)
# How quickly the camera moves to another view
@export var turn_speed: float = 10.0

const SIDE_NAMES := ["front", "left", "back", "right"]
# Camera pitch when looking straight down (top view) or straight up (bottom view)
const TOP_PITCH := -PI / 2.0
const BOTTOM_PITCH := PI / 2.0

enum Mode { SIDE, TOP, BOTTOM }

var _target: Vector3       # the point the camera looks at
var _distance: float       # distance from the camera to that point
var _yaw: float
var _pitch: float
var _yaw_goal: float
var _pitch_goal: float
var _side_pitch: float     # pitch used for the four side views
var _mode: Mode = Mode.SIDE
var _view_index: int = 0   # counts the quarter turns, 0 = the view the game started with
var _dragging: bool = false
# The left button is either a click (select) or a drag (slide the level)
var _left_down: bool = false
var _panning: bool = false
var _pan_was_drag: bool = false
var _press_position: Vector2
var _mouse_was_down: bool = false

# Above this pitch the HUD switches to its top or bottom layout, because the side faces
# are then almost seen edge-on.
const POLE_PITCH := 1.40

# The view the game started with, which C returns to
var _home_target: Vector3
var _home_yaw: float
var _home_pitch: float
var _home_fov: float
var _going_home: bool = false

func _ready() -> void:
	# A level in the same scene decides where the camera turns and how far it starts out
	var level := _find_level()
	var fits := fit_level and level != null
	var level_scale := 1.0
	if fits:
		level_scale = _fit_to_level(level)
		_target = level_center
		_distance = global_position.distance_to(_target) * level_scale
	else:
		# Work out what the camera looks at from where the scene placed it, so the
		# starting view stays exactly as you set it up in the editor
		var forward := -global_basis.z
		var along := (level_center - global_position).dot(forward)
		_target = global_position + forward * along
		_distance = global_position.distance_to(_target)
	_yaw = rotation.y + deg_to_rad(start_yaw_degrees)
	_pitch = rotation.x
	# The start view is the front side view, so take its angle from the export when set
	if side_pitch_degrees >= 0.0:
		_pitch = -deg_to_rad(side_pitch_degrees)
	_yaw_goal = _yaw
	_pitch_goal = _pitch
	_side_pitch = _pitch
	# Start as close in as start_zoom asks, measured against the fov set in the scene
	fov = clampf(fov / start_zoom, min_fov, max_fov)
	_home_target = _target
	_home_yaw = _yaw
	_home_pitch = _pitch
	_home_fov = fov
	# Centre on the ant once it has placed itself, so a zoomed-in start keeps it in view
	_focus_on_ant.call_deferred()

# The level data lives on the level view beside this camera
func _find_level() -> LevelData:
	return LevelData.find_sibling(self)

# Looks at the grass surface rather than the middle of the soil, keeps panning inside the
# level, and returns how much bigger this level is than the one the view was tuned for
func _fit_to_level(level: LevelData) -> float:
	level_center = Vector3(level.size.x * 0.5, float(level.surface_y + 1), -level.size.z * 0.5)
	bounds_min = Vector3(0.0, 0.0, -level.size.z)
	bounds_max = Vector3(level.size.x, level.size.y, 0.0)
	var size := Vector3(level.size)
	return maxf(size.x / DESIGN_SIZE.x, maxf(size.y / DESIGN_SIZE.y, size.z / DESIGN_SIZE.z))

# Points the view at the first ant in the scene, at the height of its body, so the game
# does not open with the ant at the edge of the screen. Does nothing when there is no ant.
func _focus_on_ant() -> void:
	if not is_inside_tree():
		return
	var ant := _first_ant()
	if ant == null:
		return
	var point := ant.global_position + Vector3.UP * 0.5
	_target = point.clamp(bounds_min, bounds_max)
	_home_target = _target
	_update_transform()

# The ant the game starts with. The registry is filled while the ants run their _ready,
# which happens before this deferred call.
func _first_ant() -> Node3D:
	if not is_instance_valid(Ants):
		return null
	for ant in Ants.get_ants():
		if ant is Node3D and is_instance_valid(ant):
			return ant
	return null

func _input(event: InputEvent) -> void:
	# While a room is dragged in, the right button rotates the room instead of the view
	if get_tree().get_first_node_in_group("room_drag") != null:
		# Drop a look-around that was still held when the drag began
		_dragging = false
		return
	# While furniture is placed, the right button stops the placement
	if get_tree().get_first_node_in_group("room_build") != null:
		_dragging = false
		return
	# Right mouse button: hold it down and drag to look around freely
	var button := event as InputEventMouseButton
	if button != null:
		if button.button_index != MOUSE_BUTTON_RIGHT:
			return
		_dragging = button.pressed
		if _dragging:
			_going_home = false
		get_viewport().set_input_as_handled()
		return
	var motion := event as InputEventMouseMotion
	if motion != null and _dragging:
		_turn_with_mouse(motion.relative)
		get_viewport().set_input_as_handled()

# Turns the camera the way the mouse moves, like looking around in a 3D game
func _turn_with_mouse(relative: Vector2) -> void:
	_going_home = false
	_yaw_goal -= relative.x * mouse_sensitivity
	var pitch_delta := relative.y * mouse_sensitivity
	if not invert_mouse_y:
		pitch_delta = -pitch_delta
	_pitch_goal = clampf(_pitch_goal + pitch_delta, -max_pitch, max_pitch)
	_sync_view_from_angles()

# The HUD draws the eyes for one face at a time. While the camera turns freely, keep it
# in step with the side that now faces the viewer, and use the pole layout near the top
# or the bottom, where a side face is almost seen edge-on.
func _sync_view_from_angles() -> void:
	var index := roundi(-_yaw_goal / (PI / 2.0))
	var mode := Mode.SIDE
	if _pitch_goal <= -POLE_PITCH:
		mode = Mode.TOP
	elif _pitch_goal >= POLE_PITCH:
		mode = Mode.BOTTOM
	if mode == _mode and posmod(index, 4) == posmod(_view_index, 4):
		return
	_view_index = index
	_mode = mode
	_announce()

func _unhandled_input(event: InputEvent) -> void:
	# A room drag owns the left button until it is dropped
	if get_tree().get_first_node_in_group("room_drag") != null:
		return
	# The room menu owns the mouse while furniture is being placed
	if get_tree().get_first_node_in_group("room_build") != null:
		return
	if event is InputEventMouseButton:
		# The left button slides the level. A press that does not move is a click, so the
		# ant can still select itself when the button is released.
		if event.button_index == MOUSE_BUTTON_LEFT:
			_left_down = event.pressed
			if event.pressed:
				_panning = false
				_pan_was_drag = false
				_press_position = event.position
			return
		if not event.pressed:
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(wheel_zoom_step)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(1.0 / wheel_zoom_step)
	elif event is InputEventMouseMotion:
		if _left_down and not _dragging and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			_drag_view(event)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_Q: _turn_to_side(1)           # the side on the left of the current view
			KEY_E: _turn_to_side(-1)          # the side on the right of the current view
			KEY_Z: _toggle_mode(Mode.TOP)     # look from above, press again to go back
			KEY_X: _toggle_mode(Mode.BOTTOM)  # look from below, press again to go back
			KEY_C: _go_home()                 # back to the starting view

# Slides the level along with the mouse while the left button is held. Only after the
# mouse has moved drag_threshold pixels, so a small wobble stays a click.
func _drag_view(motion: InputEventMouseMotion) -> void:
	if not _panning:
		if motion.position.distance_to(_press_position) < drag_threshold:
			return
		_panning = true
		_pan_was_drag = true
	_going_home = false
	# The same screen directions WASD uses: camera right (kept flat) and the up direction
	# of the screen. One pixel of mouse movement moves the level one pixel on screen.
	var right := Vector3(global_basis.x.x, 0.0, global_basis.x.z).normalized()
	var up := global_basis.y if absf(_pitch) > PI / 4.0 else Vector3.UP
	var per_pixel := 2.0 * _distance * tan(deg_to_rad(fov) * 0.5) / maxf(
		get_viewport().get_visible_rect().size.y, 1.0)
	var move := (up * motion.relative.y - right * motion.relative.x) * per_pixel
	if not drag_follows_mouse:
		move = -move
	_target = (_target + move).clamp(bounds_min, bounds_max)
	get_viewport().set_input_as_handled()

# The ant asks this when the left button is released: after a drag it was not a click
func view_dragged() -> bool:
	return _pan_was_drag

func _process(delta: float) -> void:
	# Each new press starts a fresh click. The HUD may have eaten the press event, so watch
	# the real mouse as well and make sure a previous drag cannot block the next click.
	var down := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	if down and not _mouse_was_down and not _panning:
		_pan_was_drag = false
	_mouse_was_down = down
	# Keep the held state in step with the real mouse: the release can be eaten by the
	# HUD, and then this node never receives it
	if _left_down and not down:
		_left_down = false
		_panning = false
	_pan(delta)
	_zoom_with_keys(delta)

	var t := 1.0 - exp(-turn_speed * delta)
	_yaw = lerpf(_yaw, _yaw_goal, t)
	_pitch = lerpf(_pitch, _pitch_goal, t)

	if _going_home:
		_target = _target.lerp(_home_target, t)
		fov = lerpf(fov, _home_fov, t)
		if _target.distance_to(_home_target) < 0.01 and absf(fov - _home_fov) < 0.01:
			_target = _home_target
			fov = _home_fov
			_going_home = false

	_update_transform()

func _update_transform() -> void:
	var look_basis := Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
	global_position = _target + look_basis.z * _distance
	rotation = Vector3(_pitch, _yaw, 0.0)

# step = 1 turns the camera to the left side, step = -1 to the right side
func _turn_to_side(step: int) -> void:
	_going_home = false
	_view_index += step
	_yaw_goal -= step * PI / 2.0
	_announce()

# Switches to the top or bottom view, or back to the side views when already there
func _toggle_mode(mode: Mode) -> void:
	_going_home = false
	if _mode == mode:
		_mode = Mode.SIDE
		_pitch_goal = _side_pitch
	else:
		_mode = mode
		_pitch_goal = TOP_PITCH if mode == Mode.TOP else BOTTOM_PITCH
	_announce()

# Returns to the view the game started with: front side, original position and zoom
func _go_home() -> void:
	_mode = Mode.SIDE
	_view_index = 0
	_pitch_goal = _home_pitch
	# Take the nearest equivalent angle, so the camera does not spin all the way back
	_yaw_goal = _home_yaw + roundf((_yaw_goal - _home_yaw) / TAU) * TAU
	_going_home = true
	_announce()

# Public, so buttons on screen can do the same as the keys Q and E
func turn_left() -> void:
	_turn_to_side(1)

func turn_right() -> void:
	_turn_to_side(-1)

func _announce() -> void:
	var view_name: String = SIDE_NAMES[posmod(_view_index, 4)]
	if _mode == Mode.TOP:
		view_name = "top"
	elif _mode == Mode.BOTTOM:
		view_name = "bottom"
	view_changed.emit(view_name, posmod(_view_index, 4))

# W = up, S = down, A = left, D = right, all in the plane of the screen
func _pan(delta: float) -> void:
	var input := Vector2.ZERO
	if Input.is_key_pressed(KEY_W): input.y += 1.0
	if Input.is_key_pressed(KEY_S): input.y -= 1.0
	if Input.is_key_pressed(KEY_A): input.x -= 1.0
	if Input.is_key_pressed(KEY_D): input.x += 1.0
	if input == Vector2.ZERO:
		return
	_going_home = false

	# "Right" follows the camera but stays flat. In the side views "up" is world up,
	# so the distance to the level does not change; in the top and bottom views it is
	# the up direction of the screen.
	var right := Vector3(global_basis.x.x, 0.0, global_basis.x.z).normalized()
	var up := global_basis.y if absf(_pitch) > PI / 4.0 else Vector3.UP
	var move := (right * input.x + up * input.y).normalized()
	var speed := pan_speed * (fov / 20.0)

	_target += move * speed * delta
	_target = _target.clamp(bounds_min, bounds_max)

# + zooms in, - zooms out (both the main keys and the numeric keypad)
func _zoom_with_keys(delta: float) -> void:
	var direction := 0.0
	if Input.is_key_pressed(KEY_EQUAL) or Input.is_key_pressed(KEY_PLUS) or Input.is_key_pressed(KEY_KP_ADD):
		direction += 1.0
	if Input.is_key_pressed(KEY_MINUS) or Input.is_key_pressed(KEY_KP_SUBTRACT):
		direction -= 1.0
	if direction != 0.0:
		_zoom(pow(key_zoom_rate, direction * delta))

# Zooming changes the field of view and not the camera position, so the
# flat, 2D look stays the same at every zoom level
func _zoom(factor: float) -> void:
	_going_home = false
	fov = clampf(fov * factor, min_fov, max_fov)
