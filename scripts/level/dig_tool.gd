extends CanvasLayer

# The player's dig tool, now used to move a block.
#
# While the tool is on, the left mouse button picks two cells: first the block that has to
# go (orange), then the empty cell where it has to come back (blue). The block is carried
# there by the nearest ant. After one order the tool switches itself off, so the mouse is
# free again for selecting the ant; press 1 for the next block. While the tool is off, the
# left button keeps its normal job: sliding the view around, the same directions WASD uses.
#
# The tool is switched on with 1 or by picking "Dig" from an ant's radial menu. There is
# no button in the bottom right corner: that corner stays free for a later panel.
#
# A block can only be picked when an ant can work on it from the side or from above. The
# ant never stands inside the block; it digs it loose from next to it and steps off before
# the block leaves the ground.

const NO_CELL := Vector3i(-1, -1, -1)

var _view: Node = null
var _camera: Camera3D = null
var _active: bool = false

# The block the player picked first, and the empty cell under the mouse where it will go
var _source_set: bool = false
var _source := NO_CELL
var _destination := NO_CELL

func _ready() -> void:
	_view = get_tree().get_first_node_in_group("level_view")
	_camera = get_viewport().get_camera_3d()
	Events.action_requested.connect(_on_action_requested)

func set_active(active: bool) -> void:
	if _active == active:
		return
	_active = active
	if _active:
		_clear_selection()
		Input.set_default_cursor_shape(Input.CURSOR_CROSS)
	else:
		_cancel()
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)

func is_active() -> bool:
	return _active

func toggle() -> void:
	set_active(not _active)

# Picking "Dig" in an ant's menu also puts the dig tool in the player's hand
func _on_action_requested(_ant: Node, action: Resource) -> void:
	if action == null:
		return
	if String(action.get("id")) == "dig":
		set_active(true)

func _typing() -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	return focused is LineEdit or focused is TextEdit

# The destination follows the mouse even when the camera moves under it, not only when
# the mouse itself moves
func _process(_delta: float) -> void:
	if _active and _source_set:
		_update_destination(get_viewport().get_mouse_position())

func _input(event: InputEvent) -> void:
	# The keys work even while the tool is off, so 1 can always pick it up
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and not _typing():
		if key.keycode == KEY_1:
			toggle()
			get_viewport().set_input_as_handled()
			return
		if key.keycode == KEY_ESCAPE and _active:
			# Escape lets go of the source first, so a wrong pick does not close the
			# whole tool
			if _source_set:
				_clear_selection()
			else:
				set_active(false)
			get_viewport().set_input_as_handled()
			return
	if not _active or _typing():
		return
	if _view == null:
		_view = get_tree().get_first_node_in_group("level_view")
	if _camera == null:
		_camera = get_viewport().get_camera_3d()
	if _view == null or _camera == null:
		return
	# Node._input runs before the camera and the ants see the mouse, so handling it here
	# is what keeps the left button from sliding the view while the tool is on.
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		# A press or release on a HUD card belongs to the HUD, not to the field
		if get_viewport().gui_get_hovered_control() != null:
			return
		if button.pressed:
			_click(button.position)
		get_viewport().set_input_as_handled()
		return
	var motion := event as InputEventMouseMotion
	if motion != null and _source_set:
		_update_destination(motion.position)

# The first click picks the source, the second one the destination
func _click(screen_position: Vector2) -> void:
	if not _source_set:
		_pick_source(screen_position)
	else:
		_pick_destination(screen_position)

func _pick_source(screen_position: Vector2) -> void:
	var hit: Dictionary = _view.ray_hit(_camera, screen_position)
	if hit.is_empty():
		return
	var cell: Vector3i = hit["cell"]
	var level: LevelData = _view.get("level")
	if level == null or not level.can_dig(cell):
		return
	# Only blocks an ant can reach from the side or from above; a block that can only be
	# reached by standing inside it is not offered.
	if not _has_work_cell(level, cell):
		return
	_source = cell
	_source_set = true
	_destination = NO_CELL
	_view.show_move_preview(_source, NO_CELL)

func _pick_destination(screen_position: Vector2) -> void:
	var hit: Dictionary = _view.ray_hit(_camera, screen_position)
	if hit.is_empty():
		return
	var destination := _destination_for(hit)
	if not _can_place(destination):
		return
	# The order is placed: let go of the tool so the mouse can select the ant again
	if _order(_source, destination):
		_clear_selection()
		set_active(false)

# Keeps the blue destination outline under the mouse while the source is picked
func _update_destination(screen_position: Vector2) -> void:
	if not _source_set:
		return
	var next := NO_CELL
	var viewport := get_viewport()
	if viewport.get_visible_rect().has_point(screen_position) \
			and viewport.gui_get_hovered_control() == null:
		var hit: Dictionary = _view.ray_hit(_camera, screen_position)
		if not hit.is_empty():
			next = _destination_for(hit)
	if next != NO_CELL and not _can_place(next):
		next = NO_CELL
	if next == _destination:
		return
	_destination = next
	_view.show_move_preview(_source, _destination)

# The empty cell in front of the face under the mouse: the block goes there. The normal
# is in world space, where z runs the other way than in the level, hence the flip.
func _destination_for(hit: Dictionary) -> Vector3i:
	var cell: Vector3i = hit["cell"]
	var normal: Vector3 = hit["normal"]
	return cell + Vector3i(roundi(normal.x), roundi(normal.y), roundi(-normal.z))

func _can_place(destination: Vector3i) -> bool:
	if destination == NO_CELL:
		return false
	var level: LevelData = _view.get("level")
	if level == null or not level.can_place(destination):
		return false
	# A dump site that already holds four blocks takes no more
	if _view != null and _view.has_method("can_dump") \
			and not bool(_view.call("can_dump", destination)):
		return false
	# Never dump a block in the cell an ant is standing in
	return not _ant_at(destination)

func _ant_at(cell: Vector3i) -> bool:
	for ant in Ants.get_ants():
		if ant.get("cell") == cell:
			return true
	return false

# Cells that already show a sand pile, so the ant does not try to stand in one
func _blocked_piles() -> Dictionary:
	var blocked := {}
	if _view != null and _view.has_method("pile_cells"):
		for cell in _view.call("pile_cells"):
			blocked[cell] = true
	return blocked

# True when an ant can stand beside or on top of this block. A block that can only be
# reached by standing inside it is not diggable.
func _has_work_cell(level: LevelData, cell: Vector3i) -> bool:
	var nav := AntNavigation.new()
	return not nav.work_cells(level, cell, _blocked_piles()).is_empty()

# Hands the move to the nearest ant, the same way a colony works: the player marks the
# work and the ant carries the block. With no ant around the block still moves at once,
# so the tool never feels broken. False when the work was refused.
func _order(source: Vector3i, destination: Vector3i) -> bool:
	var ant := _nearest_ant(source)
	if ant != null:
		return bool(ant.call("assign_move", source, destination))
	if _view != null:
		return bool(_view.call("move_block", source, destination))
	return false

# The ant that is closest to the source block, by world position
func _nearest_ant(target: Vector3i) -> Node:
	var point := Vector3(target.x + 0.5, target.y, -target.z - 0.5)
	var best: Node = null
	var best_distance := INF
	for ant in Ants.get_ants():
		if not ant.has_method("assign_move"):
			continue
		var distance: float = (ant as Node3D).global_position.distance_squared_to(point)
		if distance < best_distance:
			best_distance = distance
			best = ant
	return best

func _clear_selection() -> void:
	_source_set = false
	_source = NO_CELL
	_destination = NO_CELL
	if _view != null:
		_view.clear_move_preview()

func _cancel() -> void:
	_clear_selection()
