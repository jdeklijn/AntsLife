class_name Ant3D
extends Node3D

# ---- Position ----
# The cell the ant stands on. It is placed at the bottom centre of that cell. With
# place_on_grass on, only x and z are used and the ant starts on the grass surface.
@export var cell: Vector3i = Vector3i(3, 10, 0)
# Turn this off to place the ant by hand with the Position in the Inspector
@export var place_on_cell: bool = true
# Stand on the grass of whatever level is loaded, so a bigger or taller level does not
# bury the ant. Only the x and z of the cell are used then; turn it off to start the ant
# underground at the exact cell y.
@export var place_on_grass: bool = true

# ---- Animation ----
# The animation that plays as soon as the ant is in the scene. Godot's glTF import strips
# the "_loop" suffix and marks the clip looping, so "idle_loop" in Blockbench arrives here
# as "idle".
@export var idle_animation: StringName = &"idle"
# Playback speed of the idle clip. Lower is slower: 0.5 is half speed, 1.0 the clip's
# own speed.
@export_range(0.1, 3.0, 0.05) var idle_speed: float = 1.0
# The clip that plays while the ant walks to a clicked spot
@export var walking_animation: StringName = &"walking"
@export_range(0.1, 3.0, 0.05) var walking_speed: float = 1.0

# ---- Walking (click to point) ----
# How fast the ant walks, in blocks per second, on a player move order and while it walks
# empty-handed during a job. The legs run at this speed too: see
# AntModelAnimation.WALK_STRIDE.
@export var move_speed: float = 3.0
# Carrying a load to the dump site is a little slower than walking empty-handed, so a
# full trip reads as work instead of a sprint.
@export var carry_speed: float = 2.0
# A load in the mandibles tires the ant out: this much fatigue (0..100) per second while
# it carries, and how fast it recovers while it does anything else.
@export_range(0.0, 10.0, 0.05) var fatigue_per_second: float = 1.2
@export_range(0.0, 10.0, 0.05) var fatigue_recovery_per_second: float = 0.35
# Where the sand clump sits in the ant's own space. Forward is -Z, so it hangs just in
# front of the mandibles, a little below the head.
@export var carry_load_offset: Vector3 = Vector3(0.0, 0.20, -0.19)
# How long the ant scrapes at the block at the start of every load
@export var dig_time: float = 0.7
# A block is moved in this many loads. The sand pile at the destination grows with every
# load; only the last load takes the block out of the ground and puts it back down.
@export_range(1, 8, 1) var trips_per_block: int = 4
# How long the ant pauses at the destination to drop a load
@export var load_drop_time: float = 0.3
# How quickly the ant tips onto the wall when it climbs, and stands upright again when it
# reaches the next cell
@export var climb_pose_speed: float = 8.0
# How far the body moves from the cell centre towards the wall while climbing, so the
# legs really touch the wall instead of hanging in the open cell
@export var climb_wall_offset: float = 0.42
# How far the body is lifted while it hangs on the wall, so its lowest part does not sink
# into the floor at the start and end of the climb
@export var climb_lift: float = 0.16
# Added to the walking direction, in degrees. The model in ant_3d.tscn is turned 180
# degrees, so this is what makes its head point the way it walks. Set it to 0 if the
# model itself already faces -Z.
@export var facing_offset_degrees: float = 180.0
# Which way the ant looks before it walks anywhere, in degrees. The camera looks at the
# grass from +Z, so 180 turns the ant towards the player instead of showing its back.
@export var idle_facing_degrees: float = 180.0

# ---- Ant data (decides which actions are available) ----
@export var ant_name: String = "Ant"
@export var category: String = "excavator"
@export var level: int = 1
@export var tools: Array[String] = []

# What the ant is doing now. Shown in the info panel; empty means idle.
var current_action: String = ""
# The rest of the ant table: number, needs, age, life, type and so on. The registry fills
# it in when the ant registers. See AntData for the fields.
var data: AntData = null

# ---- Selecting the ant with the mouse ----
# An invisible box around the ant that catches the mouse click. With auto_hit_box on it
# is measured from the model on start; these values are the fallback for the first frames
# and for when auto_hit_box is off.
@export var hit_size: Vector3 = Vector3(1.0, 0.9, 1.0)
@export var hit_offset: Vector3 = Vector3(0.0, 0.45, 0.0)
# Show the box, to tune hit_size and hit_offset
@export var show_hit_box: bool = false
# The ring on the ground around a selected ant
@export var ring_radius: float = 0.45
@export var ring_color: Color = Color(0.55, 0.78, 0.35)
# Shift the model so the lowest point of its current pose stands on the cell. This keeps
# the feet on the grass whatever pose (or animation) the model is in.
@export var snap_model_to_ground: bool = true
# Fit the click box to the model on start (plus hit_margin), so a scaled ant stays easy
# to click without editing hit_size by hand. Turn off to use hit_size/hit_offset as-is.
@export var auto_hit_box: bool = true
@export var hit_margin: float = 0.15

# ---- The ant's own light ----
# The model is dark, so the ant carries a small spotlight that walks along with it. It
# shines straight down, so turning the ant does not turn the light, and it only lights the
# ant itself: the grass around it stays out of the beam, so no bright circle slides over
# the field.
@export var follow_light: bool = true
@export var follow_light_color: Color = Color(1.0, 0.95, 0.86)
@export var follow_light_energy: float = 8.0
@export var follow_light_range: float = 5.0
@export var follow_light_angle: float = 55.0

# The render layer only the ant is on, so the follow light can pick it out of the scene
const LIGHT_LAYER := 2
const ANT_CARRY_LOAD := preload("res://scripts/ant/ant_carry_load.gd")

var selected: bool = false
var _ring: MeshInstance3D
# The sand clump in the mandibles while the ant carries a load to the dump pile
var _carry_load: AntCarryLoad = null
var _walking: bool = false
# The cell the player last clicked and whether the walk loop is running. A new click
# replaces the goal; the loop picks it up after the step it is on.
var _player_goal := AntNavigation.NO_CELL
var _player_walking: bool = false

# ---- Moving jobs ----
# The moves the player handed to this ant, oldest first. Every order is a dictionary with
# a "source" and a "destination" cell; it leaves the list after the block is put down.
var _orders: Array[Dictionary] = []
var _job_running: bool = false
var _falling: bool = false
# Where the ant stood when it took the last block, and the hole it left, so it can go
# back to that spot afterwards without walking through its own hole
var _last_dug_stand := Vector3i(-999, -999, -999)
var _last_dug_source := Vector3i(-999, -999, -999)
var _nav := AntNavigation.new()
var _view_cache: Node = null

# ---- Climbing pose ----
# The model is turned onto the wall while the ant climbs: head up going up, head down
# going down. The pose blends in and out so the ant does not snap between the two.
const CLIMB_PITCH := PI * 0.5
var _climb_pose: float = 0.0
var _climb_target: float = 0.0
var _climb_up: bool = true
var _turn_tween: Tween = null
# The model's transform on the ground, so the climb pose can be laid over it
var _model_base: Transform3D
var _model_base_ready: bool = false

func _ready() -> void:
	# This script moves the node it hangs on, so it belongs on the root of ant_3d.tscn only.
	# On a node that contains the level, it would move the whole level.
	for node in find_children("*", "MeshInstance3D", true, false):
		if node.has_method("rebuild"):
			push_error("Ant3D: this script is attached to a node that contains the level view. Attach ant_3d.gd to the root of ant_3d.tscn instead.")
			return
	if place_on_cell:
		var start := cell
		if place_on_grass:
			start.y = _grass_row() + 1
		# Keep the cell in step with the body, so the navigation starts from the cell the
		# ant really stands in instead of the cell typed in the Inspector
		cell = start
		position = cell_to_world(start)
	# Face the player while standing still. Walking turns the ant its own way later on.
	rotation.y = deg_to_rad(idle_facing_degrees)
	_make_ring()
	_make_carry_load()
	if follow_light:
		_make_follow_light()
	if show_hit_box:
		_make_hit_box_debug()
	Events.ant_selected.connect(_on_ant_selected)
	Events.action_requested.connect(_on_action_requested)
	_play_idle()
	# Run the legs at the speed the ant really walks, so the feet stay on the grass
	var animator := find_child("AntModelAnimation", true, false) as AntModelAnimation
	if animator != null:
		animator.walk_speed = move_speed / AntModelAnimation.WALK_STRIDE
	if snap_model_to_ground:
		_snap_model_to_ground.call_deferred()
	Ants.register(self)

func _exit_tree() -> void:
	# The autoload may already be gone while the game shuts down
	if is_instance_valid(Ants):
		Ants.unregister(self)

# World z is the negative of the level z, the same way the level view builds the blocks

func cell_to_world(c: Vector3i) -> Vector3:
	return Vector3(c.x + 0.5, c.y, -c.z - 0.5)

# The grass row of the level in this scene, so the ant stands on top of whatever level
# is loaded instead of on a row that was tuned for one level size
func _grass_row() -> int:
	var level := LevelData.find_sibling(self)
	return level.surface_y if level != null else Level01.surface_y()

# ---- Ring creation ----

func _make_ring() -> void:
	var torus := TorusMesh.new()
	torus.outer_radius = ring_radius
	torus.inner_radius = ring_radius - 0.03
	torus.rings = 32
	torus.ring_segments = 16
	
	_ring = MeshInstance3D.new()
	_ring.name = "ring"
	_ring.mesh = torus
	var material := StandardMaterial3D.new()
	material.albedo_color = ring_color
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ring.material_override = material
	_ring.visible = selected
	add_child(_ring)

# The clump of sand the ant carries. It is a child of the ant, so it walks and turns
# along with the body, and it only shows while the action is "Carry".
func _make_carry_load() -> void:
	_carry_load = ANT_CARRY_LOAD.new()
	_carry_load.name = "CarryLoad"
	_carry_load.position = carry_load_offset
	add_child(_carry_load)

func _update_carry_load() -> void:
	if _carry_load != null:
		_carry_load.visible = current_action == "Carry"

# The ant carries a light of its own, high enough above it to light the whole body. Only
# the ant's render layer is lit by it, so the beam does not show on the grass.
func _make_follow_light() -> void:
	var layer_bit := 1 << (LIGHT_LAYER - 1)
	var light := SpotLight3D.new()
	light.name = "FollowLight"
	light.position = Vector3(0.0, 2.6, 0.0)
	light.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	light.light_color = follow_light_color
	light.light_energy = follow_light_energy
	light.spot_range = follow_light_range
	light.spot_angle = follow_light_angle
	light.light_cull_mask = layer_bit
	light.shadow_enabled = false
	add_child(light)
	for node in find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		# The level view is a mesh with a rebuild method; never put that on our layer
		if mesh.has_method("rebuild"):
			continue
		mesh.layers |= layer_bit

# Debug hit box (larger than ant, invisible)
func _make_hit_box_debug() -> void:
	var hit_shape := SphereShape3D.new()
	hit_shape.radius = 0.6
	var collision := CollisionShape3D.new()
	collision.shape = hit_shape
	add_child(collision)

# ---- Standing on the ground ----

# The rest pose of the model does not have to have its feet on y = 0. Wait until the first
# animation frame has been applied, then move the model so its lowest point sits on the
# ant's cell. With a real idle clip this is what puts the feet exactly on the grass.
func _snap_model_to_ground() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree():
		return
	var model := _model_root()
	if model == null:
		return
	var box := _model_bounds(model)
	if box.size == Vector3.ZERO:
		return
	var shift := global_position.y - box.position.y
	model.position.y += shift
	box.position.y += shift
	# The same box is the click target, with a little extra around the ant
	if auto_hit_box:
		hit_offset = box.get_center() - global_position
		hit_size = box.size + Vector3.ONE * hit_margin * 2.0
	# Remember the grounded transform: the climb pose is laid over it
	_model_base = model.transform
	_model_base_ready = true

# World-space box around every mesh of the model, in its current pose
func _model_bounds(model: Node3D) -> AABB:
	var box := AABB()
	var found := false
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance == null or mesh_instance.mesh == null:
			continue
		var part := mesh_instance.global_transform * mesh_instance.mesh.get_aabb()
		box = part if not found else box.merge(part)
		found = true
	return box

# The first child that holds meshes is the ant model (the selection ring is skipped)
func _model_root() -> Node3D:
	for child in get_children():
		if child == _ring or not (child is Node3D):
			continue
		if not child.find_children("*", "MeshInstance3D", true, false).is_empty():
			return child as Node3D
	return null

# ---- Walking (click to point) ----

# Sends the ant to the cell under the mouse. The click may land on the grass, on the front
# face of the cutaway or on a wall in a tunnel; the ant walks to a cell it can stand in.
# Returns false when the click missed the field, so the caller can clear the selection.
func walk_to_mouse() -> bool:
	var camera := get_viewport().get_camera_3d()
	var view := _level_view()
	if camera == null or view == null or not view.has_method("ray_hit"):
		return false
	var hit: Dictionary = view.call("ray_hit", camera, get_viewport().get_mouse_position())
	if hit.is_empty():
		return false
	# The ant is working or falling: the click still lands on the field, so the selection
	# stays, but the job keeps the ant.
	if _job_running or _falling:
		return true
	# The empty cell in front of the face that was clicked: above the grass, or in front
	# of a wall. The normal comes back in world space and world z runs the other way than
	# the level's z, so the z is mirrored back.
	var cell: Vector3i = hit["cell"]
	var normal: Vector3 = hit["normal"]
	var target := cell + Vector3i(roundi(normal.x), roundi(normal.y), -roundi(normal.z))
	var level := _level_data()
	if level == null:
		return false
	# A face on the outside of the field (the exposed cut) has no floor in front of it.
	# Look for a cell just inside the field first, so a click on the lintel above a tunnel
	# mouth ends in the tunnel instead of on the bare front face.
	if level.in_bounds(target) and _nav.can_walk(level, target):
		return walk_to_cell(target)
	if walk_to_cell_near(cell):
		return true
	return walk_to_cell(target)

# Walks to the cell the player pointed at. If that cell cannot hold the ant, the nearest
# cell around it that can is used, so a click on a face always moves the ant somewhere.
func walk_to_cell(target: Vector3i) -> bool:
	if _job_running or _falling:
		return false
	var level := _level_data()
	if level == null:
		return false
	var blocked := _blocked_piles()
	return _walk_first(level, _walk_goals_near(level, target, blocked, false), blocked)

# A cell just inside the field, near a clicked outer face: the opening of a tunnel or a
# hole in the cut. The search stays close to the click, so only the opening next to it
# counts and a plain wall still sends the ant to the face itself.
func walk_to_cell_near(cell: Vector3i) -> bool:
	if _job_running or _falling:
		return false
	var level := _level_data()
	if level == null:
		return false
	var blocked := _blocked_piles()
	return _walk_first(level, _walk_goals_near(level, cell, blocked, true, 1.5), blocked)

func _walk_first(level: LevelData, goals: Array[Vector3i], blocked: Dictionary) -> bool:
	for goal in goals:
		if _nav.find_path(level, _cell_now(), [goal], blocked).is_empty():
			continue
		_start_player_walk(goal)
		return true
	return false

# The clicked cell first, then the standable cells around it, closest to the click first.
# `inside_only` skips the outer margin, and `max_distance` limits how far the fallback
# looks. Clicking a face in the middle of the ground has no open cell in front of it; the
# ant then walks to the nearest spot it can reach, usually the surface above it.
func _walk_goals_near(level: LevelData, center: Vector3i, blocked: Dictionary,
		inside_only: bool, max_distance := 0.0) -> Array[Vector3i]:
	var goals: Array[Vector3i] = []
	if not inside_only and not blocked.has(center) and _nav.can_walk(level, center):
		goals.append(center)
	var limit := max_distance * max_distance
	var found: Array[Vector3i] = []
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			for dz in range(-2, 3):
				if dx == 0 and dy == 0 and dz == 0:
					continue
				var c := center + Vector3i(dx, dy, dz)
				if inside_only and not level.in_bounds(c):
					continue
				if blocked.has(c) or not _nav.can_walk(level, c):
					continue
				if max_distance > 0.0 and Vector3(c - center).length_squared() > limit:
					continue
				if not found.has(c):
					found.append(c)
	found.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		return Vector3(a - center).length_squared() < Vector3(b - center).length_squared())
	goals.append_array(found)
	return goals

# World position to the cell it lies in (world z is the negative of the level z)
func world_to_cell(p: Vector3) -> Vector3i:
	return Vector3i(floori(p.x), floori(p.y), floori(-p.z))

# Starts walking, or points a walk that is already going at a new cell. The loop below
# re-plans after the step it is on, so the ant takes the new route from where it stands.
func _start_player_walk(goal: Vector3i) -> void:
	_player_goal = goal
	_set_action("")
	if _player_walking:
		return
	_player_walking = true
	_run_player_walk()

func _run_player_walk() -> void:
	while _player_goal != AntNavigation.NO_CELL:
		var goal := _player_goal
		var level := _level_data()
		if level == null:
			break
		var path := _nav.find_path(level, _cell_now(), [goal], _blocked_piles())
		if path.is_empty():
			break
		# A job or a new click takes over: finish the step that is running, then stop or
		# plan the new goal from the cell the ant has reached.
		var redirected := func() -> bool:
			return _job_running or _player_goal != goal
		await _walk_path(path, redirected, move_speed)
		if _player_goal == goal:
			break
	_player_walking = false
	_player_goal = AntNavigation.NO_CELL

# A job or a fall takes the ant over. The walk loop stops after the step it is on.
func stop_walking() -> void:
	_player_goal = AntNavigation.NO_CELL

func is_walking() -> bool:
	return _player_walking

func _process(delta: float) -> void:
	# Carrying a load tires the ant out, also while a job is moving it
	_update_fatigue(delta)
	# The climbing pose has to keep blending while a job moves the ant
	_update_climb_pose(delta)
	# A job or a fall moves the ant itself, step by step
	if _job_running or _falling:
		return
	# A walk climbs along walls on purpose, so some of its cells have no floor. Dropping
	# the ant there would pull it straight back into the pit it is climbing out of.
	if _player_walking:
		return
	# The block under the ant can be dug away while it stands still
	_check_support()
	# Nothing is walking any more, so the legs must not keep running: a walk that was cut
	# short still has to end in the idle pose
	if _walking:
		_set_walking(false)

# Carrying is heavy work: the fatigue rises while the ant walks with the load and drains
# again while it does anything else. The exact value lives on the ant's row, so the panel
# and the save see the same number.
func _update_fatigue(delta: float) -> void:
	var row := get_ant_data()
	if row == null:
		return
	if current_action == "Carry":
		row.add_fatigue(fatigue_per_second * delta)
	else:
		row.add_fatigue(-fatigue_recovery_per_second * delta)

# Switches between the walk clip and the idle clip. A model without clips is animated by
# AntModelAnimation instead, which fades into its own walking motion.
func _set_walking(walking: bool) -> void:
	if _walking == walking:
		return
	_walking = walking
	var blocks := find_child("AntModelAnimation", true, false) as AntModelAnimation
	if blocks != null:
		blocks.set_walking(walking)
	if walking and _play_clip(walking_animation, walking_speed):
		return
	_play_idle()

# ---- Moving blocks: the player marks a block and its new spot, the ant carries it ----

# Called by the dig tool for a single block. A load of several blocks goes through
# assign_load, so a tunnel or shaft can contain blocks that are still buried.
func assign_move(source: Vector3i, destination: Vector3i) -> bool:
	return assign_load([source], destination)

# Queues a whole load (at most four blocks) to one dump cell. The blocks do not all have
# to be reachable yet: a tunnel or shaft is dug from the exposed end inwards, so
# _run_jobs picks whichever block can be reached now and the next one after that.
func assign_load(sources: Array, destination: Vector3i) -> bool:
	var level := _level_data()
	if level == null or sources.is_empty():
		return false
	if not level.can_dump(destination):
		return false
	# The whole load has to fit on the pile at once
	if level.get_dump_count(destination) + sources.size() > LevelData.MAX_DUMPS:
		return false
	# Every block has to be solid ground, not forbidden and not covered by a pile
	for source in sources:
		var cell: Vector3i = source
		if not level.in_bounds(cell) or level.get_cell(cell) == LevelData.Cell.EMPTY \
				or level.is_forbidden(cell) \
				or level.get_dump_count(cell + Vector3i.UP) > 0:
			return false
	# At least one block has to be workable now, otherwise the load can never start
	var blocked := _blocked_piles()
	var ready := false
	for source in sources:
		var cell: Vector3i = source
		if level.can_dig(cell) and not _nav.work_cells(level, cell, blocked).is_empty():
			ready = true
			break
	if not ready:
		return false
	# A second pick on the same source corrects its destination instead of queueing the
	# block twice
	for source in sources:
		var cell: Vector3i = source
		var queued := false
		for order in _orders:
			if order["source"] == cell:
				order["destination"] = destination
				queued = true
				break
		if not queued:
			_orders.append({ "source": cell, "destination": destination })
	_refresh_orders()
	if not _job_running:
		_run_jobs()
	return true

# Works through the queued moves, one block at a time. When the list is done the ant
# walks back to the spot of the block it dug last, so it does not stay at the dump site.
func _run_jobs() -> void:
	if _job_running:
		return
	_job_running = true
	# The job takes over from a walk the player started a moment before. Stop the walk
	# loop and wait for the step that is already running, so two moves do not pull at the
	# ant at the same time.
	stop_walking()
	while _player_walking or _falling:
		await get_tree().process_frame
	_last_dug_stand = AntNavigation.NO_CELL
	_last_dug_source = AntNavigation.NO_CELL
	while not _orders.is_empty():
		var level := _level_data()
		if level == null:
			_orders.clear()
			_refresh_orders()
			break
		# A load can contain blocks that are still buried. Pick the first one the ant can
		# reach now; digging it opens the way for the next block of the same load.
		var blocked := _blocked_piles()
		var index := -1
		for i in _orders.size():
			var candidate: Dictionary = _orders[i]
			var candidate_source: Vector3i = candidate["source"]
			var candidate_destination: Vector3i = candidate["destination"]
			if not level.can_dig(candidate_source) or not _can_dump_at(candidate_destination):
				continue
			if _nav.work_cells(level, candidate_source, blocked).is_empty():
				continue
			index = i
			break
		if index == -1:
			# Nothing in the queue can be dug right now. Drop the first order so the ant
			# never hangs; the rest may still become workable after another ant digs.
			_orders.pop_front()
			_refresh_orders()
			continue
		if index > 0:
			_orders.push_front(_orders.pop_at(index))
			_refresh_orders()
		var order: Dictionary = _orders[0]
		var source: Vector3i = order["source"]
		var destination: Vector3i = order["destination"]
		var moved: bool = await _carry_block(source, destination)
		_orders.pop_front()
		_refresh_orders()
		# A move that could not be finished puts the block back at the source; the ant
		# moves on to the next order so it never hangs on one spot forever
		if not moved:
			continue
	# Back to where the last block was dug out
	if _last_dug_stand != AntNavigation.NO_CELL:
		await _walk_back_to(_last_dug_stand, _last_dug_source)
	_job_running = false
	_set_action("")
	if not _orders.is_empty():
		_run_jobs()

# One block in several loads. The ant digs a load loose and carries it to the dump site.
# The pile there only changes when the whole block has been dumped; a fresh site shows a
# small first pile while the first block is still on its way. Only the last load takes the
# block out of the ground. A dirt block still gives one sand and one wood when it is done.
func _carry_block(source: Vector3i, destination: Vector3i) -> bool:
	var level := _level_data()
	if level == null:
		return false
	var stand: Vector3i = await _walk_to_work_cell(source)
	if stand == AntNavigation.NO_CELL:
		return false
	# Check that the ant can reach the destination before the first load leaves the
	# ground, so a move that cannot be finished does not flicker the block out and back
	var goals := _stand_goals_next_to(destination)
	if goals.is_empty() or _nav.find_path(level, _cell_now(), goals, _blocked_piles()).is_empty():
		return false
	var view := _level_view()
	if view == null or not view.has_method("dump_block_at"):
		return false
	var kind := level.get_cell(source)
	var stand_after_take := AntNavigation.NO_CELL
	for trip in trips_per_block:
		_set_action("Dig")
		await _wait(dig_time)
		var last := trip == trips_per_block - 1
		if last:
			# Get off the block first. If there is no cell that still holds the ant
			# once the block is gone, leave the block in the ground instead of sinking.
			if not await _move_off_block(source):
				return false
			# The block leaves the ground on the final load
			if int(view.call("take_block", source)) == LevelData.Cell.EMPTY:
				view.call("clear_dump_marker", destination)
				return false
			# The ant that stayed on the block drops one cell onto the floor below
			await _settle_now()
			stand_after_take = _cell_now()
			_refresh_orders()
		_set_action("Carry")
		var target_stand: Vector3i = await _walk_next_to(destination, source, carry_speed)
		if target_stand == AntNavigation.NO_CELL:
			# The destination turned out to be out of reach. Only the last trip has taken
			# the block out of the ground, so only that one has something to put back.
			if last:
				view.call("place_block", source, kind)
			view.call("clear_dump_marker", destination)
			return false
		await _wait(load_drop_time)
		# The load is on the ground now, so the ant walks back empty-handed
		_set_action("")
		if last:
			# The block is really dumped: the pile grows by one whole block
			if not bool(view.call("dump_block_at", destination)):
				view.call("place_block", source, kind)
				return false
		else:
			# The first load is on the ground: show the small pile that becomes the
			# first full one when the block is done
			if trip == 0:
				view.call("show_dump_marker", destination)
			var back: Vector3i = await _walk_to_work_cell(source)
			if back == AntNavigation.NO_CELL:
				view.call("clear_dump_marker", destination)
				return false
	# The block is dumped: a dirt block gives one sand and one wood, the same as digging
	# it out did
	_last_dug_stand = stand_after_take
	_last_dug_source = source
	Colony.add("sand", 1)
	Colony.add("wood", 1)
	SaveGame.request_save()
	_set_action("")
	return true

# The dump site still has room for a block. The level view owns the pile, so the ant asks
# it instead of guessing from the terrain.
func _can_dump_at(cell: Vector3i) -> bool:
	var view := _level_view()
	return view != null and view.has_method("can_dump") and bool(view.call("can_dump", cell))

# Cells that show a sand pile (or one that is coming), so the ant walks around them
# instead of through them
func _blocked_piles() -> Dictionary:
	var blocked := {}
	var view := _level_view()
	if view != null and view.has_method("pile_cells"):
		for cell in view.call("pile_cells"):
			blocked[cell] = true
	return blocked

# The cells beside a block where the ant can stand and reach it
func _stand_goals_next_to(target: Vector3i) -> Array[Vector3i]:
	var level := _level_data()
	var goals: Array[Vector3i] = []
	if level == null:
		return goals
	var blocked := _blocked_piles()
	for dir in LevelData.NEIGHBOURS:
		var c: Vector3i = target + dir
		if blocked.has(c):
			continue
		if _nav.is_open(level, c) and _nav.can_walk(level, c):
			goals.append(c)
	return goals

# The nearest cell beside the block where the ant can stand and reach it. Cells beside
# the block go first, so the ant does not stay in the hole it just made or put a block on
# its own head; cells above or below are the fallback. `avoid` is a cell the ant prefers
# not to walk through (the hole it just dug), as long as a detour exists. `speed` lets
# the carry leg walk slower than an empty trip.
func _walk_next_to(target: Vector3i, avoid := AntNavigation.NO_CELL,
		speed := -1.0) -> Vector3i:
	var level := _level_data()
	if level == null:
		return AntNavigation.NO_CELL
	var blocked := _blocked_piles()
	var avoid_blocked := blocked
	if avoid != AntNavigation.NO_CELL:
		avoid_blocked = blocked.duplicate()
		avoid_blocked[avoid] = true
	var sides: Array[Vector3i] = []
	var verticals: Array[Vector3i] = []
	for dir in LevelData.NEIGHBOURS:
		var c: Vector3i = target + dir
		if blocked.has(c):
			continue
		if not _nav.is_open(level, c) or not _nav.can_walk(level, c):
			continue
		if dir.y == 0:
			sides.append(c)
		else:
			verticals.append(c)
	var path := _nav.find_path(level, _cell_now(), sides, avoid_blocked)
	if path.is_empty():
		path = _nav.find_path(level, _cell_now(), verticals, avoid_blocked)
	if path.is_empty() and avoid != AntNavigation.NO_CELL:
		# The hole cannot be walked around: go through it after all
		path = _nav.find_path(level, _cell_now(), sides, blocked)
		if path.is_empty():
			path = _nav.find_path(level, _cell_now(), verticals, blocked)
	if path.is_empty():
		return AntNavigation.NO_CELL
	var ok: bool = await _walk_path(path, Callable(), speed)
	return path[path.size() - 1] if ok else AntNavigation.NO_CELL

# The nearest cell from which the ant can work on the block, and walk there. Only cells
# the ant can stand in and that still hold it after the block is gone count, so a side
# cell that leans on the block itself is skipped.
func _walk_to_work_cell(target: Vector3i) -> Vector3i:
	var level := _level_data()
	if level == null:
		return AntNavigation.NO_CELL
	var blocked := _blocked_piles()
	var goals := _nav.work_cells(level, target, blocked)
	if goals.is_empty():
		return AntNavigation.NO_CELL
	var path := _nav.find_path(level, _cell_now(), goals, blocked)
	if path.is_empty():
		return AntNavigation.NO_CELL
	var ok: bool = await _walk_path(path)
	return path[path.size() - 1] if ok else AntNavigation.NO_CELL

# Before the block leaves the ground the ant has to be on a cell that still holds it
# afterwards: a step off the top, or a side cell with its own floor. Standing on the block
# itself is fine when there is a floor under it: the ant then drops one cell with the block
# gone, which is how it digs a hole deeper. False when there is no such cell, so the caller
# can leave the block in the ground.
func _move_off_block(source: Vector3i) -> bool:
	var level := _level_data()
	if level == null:
		return false
	if _nav.stands_without(level, _cell_now(), source):
		return true
	if _cell_now() == source + Vector3i.UP and _nav.is_solid(level, source + Vector3i.DOWN):
		return true
	var blocked := _blocked_piles()
	var goals: Array[Vector3i] = []
	# Cells beside the top of the block and beside the block itself, as long as they keep
	# a hold of their own once the block is gone
	for dir in AntNavigation.SIDES:
		for base in [source + Vector3i.UP, source]:
			var c: Vector3i = base + dir
			if blocked.has(c) or goals.has(c):
				continue
			if _nav.stands_without(level, c, source):
				goals.append(c)
	if goals.is_empty():
		return false
	var path := _nav.find_path(level, _cell_now(), goals, blocked)
	if path.is_empty():
		return false
	return await _walk_path(path)

# After the work is done the ant goes back to the spot where it dug the last block. The
# cell it stood on then is safe by construction, so the ant ends up next to the hole
# instead of staying at the dump site. The hole itself is avoided when possible, so the
# ant does not dive into it on the way back.
func _walk_back_to(cell: Vector3i, avoid := AntNavigation.NO_CELL) -> void:
	var level := _level_data()
	if level == null or cell == AntNavigation.NO_CELL:
		return
	if _cell_now() == cell:
		return
	var blocked := _blocked_piles()
	if not _nav.can_walk(level, cell) or blocked.has(cell):
		return
	var avoid_blocked := blocked
	if avoid != AntNavigation.NO_CELL:
		avoid_blocked = blocked.duplicate()
		avoid_blocked[avoid] = true
	var path := _nav.find_path(level, _cell_now(), [cell], avoid_blocked)
	if path.is_empty() and avoid != AntNavigation.NO_CELL:
		path = _nav.find_path(level, _cell_now(), [cell], blocked)
	if path.is_empty():
		return
	await _walk_path(path)

# Follows a grid path. Every step is its own little move, so the ant walks over the floor
# and climbs along the walls instead of gliding through the ground.
func _walk_path(path: Array[Vector3i], stop_check := Callable(), speed := -1.0) -> bool:
	var ok := true
	var steps := _expand_path(path)
	for i in range(1, steps.size()):
		# A player walk gives up between two cells when the goal changed or a job started
		if stop_check.is_valid() and bool(stop_check.call()):
			ok = false
			break
		if not await _step_to(steps[i - 1], steps[i], speed):
			ok = false
			break
	# The walk clip stays on for the whole path, so the legs do not stop at every cell
	_set_walking(false)
	_set_climbing(false)
	return ok

# A path can step diagonally from the top of a block to the cell in front of it (a fall
# down the face, for example). The straight move would cut through the corner of the
# block, so such a step is split into a horizontal and a vertical leg through an open
# cell: step off the edge first, then drop along the wall.
func _expand_path(path: Array[Vector3i]) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	if path.is_empty():
		return out
	out.append(path[0])
	var level := _level_data()
	for i in range(1, path.size()):
		var a: Vector3i = path[i - 1]
		var b: Vector3i = path[i]
		if a.y != b.y and (a.x != b.x or a.z != b.z):
			var horizontal := Vector3i(b.x, a.y, b.z)
			var vertical := Vector3i(a.x, b.y, a.z)
			if level != null and _nav.is_open(level, horizontal):
				if horizontal != a:
					out.append(horizontal)
			elif level != null and _nav.is_open(level, vertical):
				if vertical != a:
					out.append(vertical)
		out.append(b)
	return out

func _step_to(from_cell: Vector3i, to_cell: Vector3i, speed := -1.0) -> bool:
	var level := _level_data()
	if level == null:
		return false
	var walk_speed := speed if speed > 0.0 else move_speed
	var from := global_position
	var to := cell_to_world(to_cell)
	var height_change := to_cell.y != from_cell.y
	if height_change:
		_set_climbing(true, signi(to_cell.y - from_cell.y))
		_set_walking(false)
		var hold := from_cell if _nav.has_wall(level, from_cell) else to_cell
		_face(_wall_direction(level, hold))
	else:
		_set_climbing(false)
		_set_walking(true)
		_turn_to(Vector3(to.x - from.x, 0.0, to.z - from.z))
	var duration := maxf(0.08, from.distance_to(to) / maxf(walk_speed, 0.1))
	var tween := create_tween()
	# A row of cells is one continuous walk: no slow-in/slow-out at every cell edge.
	if height_change:
		tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	else:
		tween.set_trans(Tween.TRANS_LINEAR)
	tween.tween_property(self, "global_position", to, duration)
	await _await_tween(tween, duration)
	# A tween that was killed or lost would leave the ant between two cells: land it on
	# the cell it was walking to, so the walk always carries on from a known spot
	global_position = to
	cell = to_cell
	return true

# Turns towards a walking direction without snapping, so a corner does not look like the
# ant was put down again one cell further
func _turn_to(direction: Vector3) -> void:
	if direction.length_squared() < 0.0001:
		return
	var target := atan2(-direction.x, -direction.z) + deg_to_rad(facing_offset_degrees)
	var start := rotation.y
	if _turn_tween != null and _turn_tween.is_valid():
		_turn_tween.kill()
	_turn_tween = create_tween()
	_turn_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_turn_tween.tween_method(func(t: float) -> void:
		rotation.y = lerp_angle(start, target, t), 0.0, 1.0, 0.2)

# The horizontal direction of a solid wall next to this cell, in world space
func _wall_direction(level: LevelData, c: Vector3i) -> Vector3:
	if level == null:
		return Vector3.ZERO
	for dir in AntNavigation.SIDES:
		if _nav.is_solid(level, c + dir):
			return Vector3(dir.x, 0.0, -dir.z)
	return Vector3.ZERO

func _face(direction: Vector3) -> void:
	if direction.length_squared() < 0.0001:
		return
	rotation.y = atan2(-direction.x, -direction.z) + deg_to_rad(facing_offset_degrees)

func _set_climbing(climbing: bool, direction: int = 0) -> void:
	if direction != 0:
		_climb_up = direction > 0
	_climb_target = 1.0 if climbing else 0.0
	var blocks := find_child("AntModelAnimation", true, false) as AntModelAnimation
	if blocks != null:
		blocks.set_climbing(climbing)

# Tips the model onto the wall while it climbs: head up on the way up and head down on
# the way down, with the belly and legs against the wall. The two poses are a quarter
# turn in opposite directions around the ant's side axis, so the belly keeps facing the
# wall in both. The pose is slerped in and out instead of snapping.
func _update_climb_pose(delta: float) -> void:
	var model := _model_root()
	if model == null:
		return
	if not _model_base_ready:
		_model_base = model.transform
		_model_base_ready = true
	_climb_pose = move_toward(_climb_pose, _climb_target, climb_pose_speed * delta)
	if _climb_pose <= 0.001 and _climb_target <= 0.0:
		if model.transform != _model_base:
			model.transform = _model_base
		return
	var target := Basis(Vector3.RIGHT, CLIMB_PITCH)
	if not _climb_up:
		# Head down: half a turn around the wall normal after the upward pose, so the
		# belly still lies against the wall
		target = Basis(Vector3.BACK, PI) * target
	var turned := Quaternion.IDENTITY.slerp(target.get_rotation_quaternion(), _climb_pose)
	var basis := Basis(turned) * _model_base.basis
	var origin := _model_base.origin \
		+ Vector3(0.0, climb_lift * _climb_pose, -climb_wall_offset * _climb_pose)
	model.transform = Transform3D(basis, origin)

func _wait(seconds: float) -> void:
	await get_tree().create_timer(maxf(seconds, 0.0)).timeout

# Waits for a move tween, but never longer than the move itself should take. A tween that
# is killed or lost never sends "finished", and the ant would then stand between two cells
# with its walk loop waiting for ever: the legs keep running and every new order waits for
# a walk that never ends.
func _await_tween(tween: Tween, seconds: float) -> void:
	var waited := 0.0
	while tween.is_valid() and tween.is_running() and waited < seconds + 2.0:
		await get_tree().process_frame
		waited += get_process_delta_time()

func _set_action(action: String) -> void:
	if current_action == action:
		return
	current_action = action
	_update_carry_load()
	if is_instance_valid(Ants):
		Ants.set_action(self, current_action)

func _level_data() -> LevelData:
	return LevelData.find_sibling(self)

func _level_view() -> Node:
	if _view_cache != null and is_instance_valid(_view_cache):
		return _view_cache
	_view_cache = get_tree().get_first_node_in_group("level_view")
	return _view_cache

func _cell_now() -> Vector3i:
	return world_to_cell(global_position)

# Shows the waiting moves in the field, so the player can see what the ant is up to
func _refresh_orders() -> void:
	var view := _level_view()
	if view != null and view.has_method("show_move_orders"):
		view.call("show_move_orders", _orders)

# ---- Falling into a hole ----

# The ant may only stand on a block with a floor under it. As soon as the ground is gone
# it drops to the first block below that still holds it, even in a shaft with walls.
func _check_support() -> void:
	if _falling or _job_running:
		return
	_settle_now()

# Waits for the drop to finish, for code that has to carry on after it (the last load of
# a block that was under the ant itself)
func _settle_now() -> void:
	if _falling:
		return
	var level := _level_data()
	if level == null:
		return
	var here := _cell_now()
	if not _nav.is_open(level, here) or _nav.has_floor(level, here):
		return
	var landing := _nav.fall_landing(level, here)
	if landing == AntNavigation.NO_CELL or landing == here:
		return
	await _fall_to(landing)

func _fall_to(landing: Vector3i) -> void:
	_falling = true
	stop_walking()
	# Let the step that is already running finish before the drop starts
	while _player_walking:
		await get_tree().process_frame
	_set_action("")
	var from := global_position
	var to := cell_to_world(landing)
	var duration := maxf(0.12, from.distance_to(to) / 6.0)
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(self, "global_position", to, duration)
	await _await_tween(tween, duration)
	global_position = to
	cell = landing
	_falling = false

# ---- Selecting ----

func _unhandled_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button == null or button.button_index != MOUSE_BUTTON_LEFT or button.pressed:
		return
	# Selecting happens when the button is released, so holding it down to slide the
	# level does not select the ant as well
	var camera := get_viewport().get_camera_3d()
	if camera is PlayfieldCamera and camera.view_dragged():
		return
	if _is_under_mouse():
		select()
		get_viewport().set_input_as_handled()
		return
	if not selected:
		return
	# A click on the field is a move order for the selected ant. Off the field it lets go.
	if walk_to_mouse():
		get_viewport().set_input_as_handled()
	else:
		deselect()

func _is_under_mouse() -> bool:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return false
	var mouse := get_viewport().get_mouse_position()
	var ray_origin := camera.project_ray_origin(mouse)
	var ray_dir := camera.project_ray_normal(mouse)
	var box := AABB(global_position + hit_offset - hit_size * 0.5, hit_size)
	return box.intersects_ray(ray_origin, ray_dir) != null

func select() -> void:
	if selected:
		return
	selected = true
	if _ring != null:
		_ring.visible = true
	Events.ant_selected.emit(self)

func deselect() -> void:
	if not selected:
		return
	selected = false
	if _ring != null:
		_ring.visible = false
	Events.ant_deselected.emit(self)

func _on_ant_selected(ant: Node) -> void:
	if ant != self and selected:
		selected = false
		if _ring != null:
			_ring.visible = false

# Animation control

# The model's AnimationPlayer. glTF imports usually name it "AnimationPlayer", but fall
# back to the first one found so a renamed node still animates.
func _animation_player() -> AnimationPlayer:
	var player := find_child("AnimationPlayer", true, false) as AnimationPlayer
	if player != null:
		return player
	for node in find_children("*", "AnimationPlayer", true, false):
		player = node as AnimationPlayer
		if player != null:
			return player
	return null

# The keys to try for a clip. Godot's glTF import turns a clip named "idle_loop" into a
# clip named "idle" that loops, so also try the name without that suffix. That keeps both
# naming styles working without editing the exported scene.
func _clip_candidates(clip: StringName) -> Array[StringName]:
	var names: Array[StringName] = [clip]
	var plain := String(clip)
	for suffix in ["_loop", "-loop"]:
		if plain.ends_with(suffix) and plain.length() > suffix.length():
			names.append(StringName(plain.substr(0, plain.length() - suffix.length())))
			break
	return names

# The key the AnimationPlayer needs to play a clip. A glTF import can also store every clip
# in a library named after the animation group ("idle/idle_loop"), so check the libraries
# too. A clip in the default library is played by its plain name.
func _resolve_clip(player: AnimationPlayer, clip: StringName) -> StringName:
	if clip == &"":
		return &""
	var candidates := _clip_candidates(clip)
	for candidate in candidates:
		if player.has_animation(candidate):
			return candidate
	for candidate in candidates:
		var plain := String(candidate)
		var fallback := &""
		for library_name in player.get_animation_library_list():
			var library := player.get_animation_library(library_name)
			if library == null or not library.has_animation(plain):
				continue
			var key := StringName("%s/%s" % [library_name, plain])
			# Prefer the library that is named after the clip ("idle" for "idle_loop")
			if plain.begins_with(String(library_name)):
				return key
			if fallback == &"":
				fallback = key
		if fallback != &"":
			return fallback
	return &""

# Plays one clip of the model's own AnimationPlayer. Returns false when it has no such clip.
func _play_clip(clip: StringName, speed: float) -> bool:
	var player := _animation_player()
	if player == null:
		return false
	var key := _resolve_clip(player, clip)
	if key == &"":
		push_warning("Ant3D: no clip '%s' in the model. Available: %s" % [clip, player.get_animation_list()])
		return false
	if player.current_animation != key or not player.is_playing():
		var animation := player.get_animation(key)
		if animation == null:
			return false
		animation.loop_mode = Animation.LOOP_LINEAR
		player.speed_scale = speed
		player.play(key)
		if OS.is_debug_build():
			print("Ant3D '%s': playing %s" % [ant_name, key])
	else:
		player.speed_scale = speed
	return true

func _play_idle() -> void:
	var player := _animation_player()
	if player == null:
		# A model without clips is animated by AntModelAnimation instead
		if find_child("AntModelAnimation", true, false) != null:
			return
		push_warning("Ant3D: no AnimationPlayer found in the model. Is the model a child of this node?")
		return
	var chosen := _resolve_clip(player, idle_animation)
	if chosen == &"":
		# No idle clip under that name: fall back to whatever the model offers
		var names := player.get_animation_list()
		if names.is_empty():
			return
		chosen = names[0]
	_play_clip(chosen, idle_speed)

func check_action(_action: AntAction) -> String:
	# Placeholder - implement based on ant category/tools
	return ""

# ---- Info for the selection panel ----

func get_ant_name() -> String:
	return data.name if data != null else ant_name

func get_current_action() -> String:
	return current_action

# The row of the ant table. Made on first use, so the registry always has a record.
func get_ant_data() -> AntData:
	if data == null:
		data = AntData.new()
		data.name = ant_name
		data.current_task = current_action
	return data

# Called by the registry when a saved row has been read back
func apply_ant_data(row: AntData) -> void:
	if row == null:
		return
	ant_name = row.name
	current_action = row.current_task
	_update_carry_load()

# Called by the info panel. An empty name is refused, so an ant is never nameless.
func set_ant_name(new_name: String) -> void:
	var trimmed := new_name.strip_edges()
	if trimmed == "":
		return
	ant_name = trimmed
	if data != null:
		data.name = ant_name
	Ants.set_ant_name(self, ant_name)

func _on_action_requested(ant: Node, action: Resource) -> void:
	if ant != self:
		return
	# The chosen action takes over from walking
	stop_walking()
	_set_action(str(action.get("label")))
	# Picking an action ends the interaction: drop the selection, the ring and the panel
	deselect()

# Where the radial menu should appear (2D screen position above the ant)
func get_menu_position() -> Vector2:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return get_viewport().get_visible_rect().size / 2.0
	return camera.unproject_position(global_position + Vector3(0.0, hit_offset.y, 0.0))
