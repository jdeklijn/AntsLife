extends CanvasLayer

# The player's dig tool, now used to move blocks.
#
# While the tool is on, the left mouse button picks two things: first the blocks that have
# to go (orange), then the empty cell where they have to come back (blue). A plain click
# picks one block; dragging over a face picks a rectangle of up to four blocks (four in a
# row, or a 2x2 square), so a whole load fits on one dump pile. The blocks are carried
# there by the nearest ant. After one order the tool switches itself off, so the mouse is
# free again for selecting the ant; press 1 for the next load. While the tool is off, the
# left button keeps its normal job: sliding the view around, the same directions WASD uses.
#
# The tool is switched on with 1 or by picking "Dig" from an ant's radial menu. There is
# no button in the bottom right corner: that corner stays free for a later panel.
#
# A block can only be picked when an ant can work on it from the side or from above. The
# ant never stands inside the block; it digs it loose from next to it and steps off before
# the block leaves the ground.

const NO_CELL := Vector3i(-1, -1, -1)
# A dump pile holds four blocks, so one order takes at most four source blocks
const MAX_SELECTED := 4

var _view: Node = null
var _camera: Camera3D = null
var _active: bool = false
var _nav := AntNavigation.new()

# The blocks the player picked (orange) and the empty cell under the mouse where they will
# go (blue). While the button is held the player drags a rectangle; `_selecting` says that
# the drag is still going on, so the mouse is not yet picking the dump cell.
var _sources: Array[Vector3i] = []
var _selecting: bool = false
var _select_anchor := NO_CELL
var _select_normal := Vector3.ZERO
var _destination := NO_CELL
# Set when an order switched the tool off during the press: the release of that same click
# still belongs to the tool, so it does not open a room menu or select an ant.
var _swallow_release := false

func _ready() -> void:
	_view = get_tree().get_first_node_in_group("level_view")
	_camera = get_viewport().get_camera_3d()
	Events.action_requested.connect(_on_action_requested)

func set_active(active: bool) -> void:
	if _active == active:
		return
	_active = active
	if _active:
		_swallow_release = false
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
	# A room drag owns the mouse; the dig destination stays where it was
	if get_tree().get_first_node_in_group("room_drag") != null:
		return
	# While furniture is being placed, the room menu owns the mouse
	if get_tree().get_first_node_in_group("room_build") != null:
		return
	if _active and not _selecting and not _sources.is_empty():
		_update_destination(get_viewport().get_mouse_position())

func _input(event: InputEvent) -> void:
	# While a room is dragged in, the mouse belongs to the room panel
	if get_tree().get_first_node_in_group("room_drag") != null:
		return
	# And while furniture is placed, it belongs to the room menu
	if get_tree().get_first_node_in_group("room_build") != null:
		return
	# The keys work even while the tool is off, so 1 can always pick it up
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and not _typing():
		if key.keycode == KEY_1:
			toggle()
			get_viewport().set_input_as_handled()
			return
		if key.keycode == KEY_ESCAPE and _active:
			# Escape lets go of the selection first, so a wrong pick does not close the
			# whole tool
			if _selecting or not _sources.is_empty():
				_clear_selection()
			else:
				set_active(false)
			get_viewport().set_input_as_handled()
			return
	# The click that placed an order switched the tool off; its release is still ours
	var release := event as InputEventMouseButton
	if _swallow_release and release != null \
			and release.button_index == MOUSE_BUTTON_LEFT and not release.pressed:
		_swallow_release = false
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
			_press(button.position)
		else:
			_release(button.position)
		get_viewport().set_input_as_handled()
		return
	var motion := event as InputEventMouseMotion
	if motion != null:
		if _selecting:
			_update_selection(motion.position)
		elif not _sources.is_empty():
			_update_destination(motion.position)

# A press starts a source selection when nothing is picked yet; once the blocks are picked
# it picks the dump cell instead.
func _press(screen_position: Vector2) -> void:
	if _sources.is_empty():
		_start_selection(screen_position)
	elif not _selecting:
		_pick_destination(screen_position)

# Letting go of the button ends the drag. The blocks stay selected, so the next click can
# put the blue dump cell under the mouse.
func _release(screen_position: Vector2) -> void:
	if not _selecting:
		return
	_selecting = false
	# A selection of only buried blocks can never start, so let it go instead of leaving
	# the player with an orange group that refuses every dump cell.
	if _sources.is_empty() or not _has_ready_source():
		_clear_selection()
		return
	_update_destination(screen_position)

# Starts a selection on the block under the mouse. The face it was hit on is remembered,
# because the drag rectangle lies in that face.
func _start_selection(screen_position: Vector2) -> void:
	var hit: Dictionary = _view.ray_hit(_camera, screen_position)
	if hit.is_empty():
		return
	var cell: Vector3i = hit["cell"]
	var level: LevelData = _view.get("level")
	if level == null or not _may_dig(level, cell):
		return
	# The block under the mouse does not have to be reachable yet: the player may start
	# at the buried end of a shaft and drag up to the exposed block. The rectangle is only
	# accepted once it contains at least one block the ant can work on.
	_selecting = true
	_select_anchor = cell
	_select_normal = hit["normal"]
	_sources = [cell]
	_destination = NO_CELL
	_view.show_move_preview(_sources, NO_CELL)

# Grows the rectangle between the pressed block and the block under the mouse, in the
# plane of the pressed face. Four in a row or a 2x2 square both fit; a drag that clearly
# runs along one line becomes a row or column, even when the mouse drifts a little.
func _update_selection(screen_position: Vector2) -> void:
	var rect := _selection_rect(screen_position)
	if rect.is_empty() or _same_cells(rect, _sources):
		return
	var level: LevelData = _view.get("level")
	if level == null:
		return
	# The whole rectangle has to be solid ground that may be dug eventually. The blocks
	# do not all have to be reachable yet: a shaft or tunnel is dug from the exposed end
	# inwards, so the ant opens the way for the next block.
	var blocked := _blocked_piles()
	var ready := false
	for cell in rect:
		if not _may_dig(level, cell):
			return
		if not ready and not _nav.work_cells(level, cell, blocked).is_empty():
			ready = true
	if not ready:
		return
	_sources = rect
	_view.show_move_preview(_sources, NO_CELL)

# The cells of the drag rectangle, from the anchor to the block under the mouse, inside
# the face that was pressed. Only the two axes along that face vary.
func _selection_rect(screen_position: Vector2) -> Array[Vector3i]:
	var rect: Array[Vector3i] = []
	var level: LevelData = _view.get("level")
	if level == null or _select_anchor == NO_CELL:
		return rect
	var axis := _normal_axis(_select_normal)
	var axes := _face_axes(axis)
	# Where the pressed face lies, in level space (world z is mirrored)
	var normal_z := -_select_normal.z
	var plane := float(_select_anchor[axis])
	if (normal_z if axis == 2 else _select_normal[axis]) > 0.0:
		plane += 1.0
	# The mouse ray, in level space, where z runs the other way
	var origin := _camera.project_ray_origin(screen_position)
	var direction := _camera.project_ray_normal(screen_position)
	var o := Vector3(origin.x, origin.y, -origin.z)
	var d := Vector3(direction.x, direction.y, -direction.z)
	if d.length_squared() < 0.000001:
		return rect
	d = d.normalized()
	if absf(d[axis]) < 0.000001:
		return rect
	var t := (plane - o[axis]) / d[axis]
	if t < 0.0:
		return rect
	var q := o + d * t

	var corner := _select_anchor
	for a in axes:
		corner[a] = clampi(floori(q[a]), 0, level.size[a] - 1)
	var a0: int = axes[0]
	var a1: int = axes[1]
	var step_a := signi(corner[a0] - _select_anchor[a0])
	var step_b := signi(corner[a1] - _select_anchor[a1])
	var span_a := absi(corner[a0] - _select_anchor[a0]) + 1
	var span_b := absi(corner[a1] - _select_anchor[a1]) + 1
	# A drag that clearly runs along one line becomes a row or column, even when the mouse
	# drifts a little sideways. Only a roughly square drag becomes a 2x2.
	var max_span := maxi(span_a, span_b)
	var min_span := mini(span_a, span_b)
	# Clearly longer than it is wide: a row or column. A drag that is only a little off
	# square (like 3x2) stays a square and is capped to 2x2.
	if max_span >= 3 and max_span - min_span >= 2:
		if span_a >= span_b:
			corner[a1] = _select_anchor[a1]
			corner[a0] = _select_anchor[a0] + step_a * (mini(span_a, MAX_SELECTED) - 1)
		else:
			corner[a0] = _select_anchor[a0]
			corner[a1] = _select_anchor[a1] + step_b * (mini(span_b, MAX_SELECTED) - 1)
	else:
		corner[a0] = _select_anchor[a0] + step_a * (mini(span_a, 2) - 1)
		corner[a1] = _select_anchor[a1] + step_b * (mini(span_b, 2) - 1)

	var lo_a := mini(_select_anchor[a0], corner[a0])
	var hi_a := maxi(_select_anchor[a0], corner[a0])
	var lo_b := mini(_select_anchor[a1], corner[a1])
	var hi_b := maxi(_select_anchor[a1], corner[a1])
	for a in range(lo_a, hi_a + 1):
		for b in range(lo_b, hi_b + 1):
			var cell := _select_anchor
			cell[a0] = a
			cell[a1] = b
			rect.append(cell)
	return rect

# Which axis the face normal points along
func _normal_axis(normal: Vector3) -> int:
	if absf(normal.x) > 0.5:
		return 0
	if absf(normal.y) > 0.5:
		return 1
	return 2

# The two axes that lie in a face with this normal axis
func _face_axes(axis: int) -> Array[int]:
	if axis == 0:
		return [1, 2]
	if axis == 1:
		return [0, 2]
	return [0, 1]

func _same_cells(a: Array[Vector3i], b: Array[Vector3i]) -> bool:
	if a.size() != b.size():
		return false
	for cell in a:
		if not b.has(cell):
			return false
	return true

func _pick_destination(screen_position: Vector2) -> void:
	var hit: Dictionary = _view.ray_hit(_camera, screen_position)
	if hit.is_empty():
		return
	var destination := _destination_for(hit)
	if not _can_place(destination):
		return
	# Every picked block goes to the same pile, in one load. A tunnel or shaft is dug
	# from the exposed end inwards, so the ant may queue blocks that are still buried.
	if not _place_load(destination):
		return
	# The order is placed: let go of the tool so the mouse can select the ant again
	_swallow_release = true
	_clear_selection()
	set_active(false)

# Keeps the blue destination outline under the mouse while the blocks are picked
func _update_destination(screen_position: Vector2) -> void:
	if _sources.is_empty():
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
	_view.show_move_preview(_sources, _destination)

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
	# The whole load has to fit on the pile at once, otherwise the last blocks would be
	# refused after the first ones are already on their way
	if _view != null and _view.has_method("dump_count"):
		var count := int(_view.call("dump_count", destination))
		if count + _sources.size() > LevelData.MAX_DUMPS:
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

# A cell that can be part of a load: solid, not forbidden and not covered by a pile.
# Unlike can_dig it does not need an open neighbour yet, because the blocks before it in
# the same load may open the way.
func _may_dig(level: LevelData, cell: Vector3i) -> bool:
	return level.in_bounds(cell) and level.get_cell(cell) != LevelData.Cell.EMPTY \
		and not level.is_forbidden(cell) and level.get_dump_count(cell + Vector3i.UP) == 0

# True when at least one block of the selection can be dug right now
func _has_ready_source() -> bool:
	var level: LevelData = _view.get("level")
	if level == null:
		return false
	var blocked := _blocked_piles()
	for source in _sources:
		if level.can_dig(source) and not _nav.work_cells(level, source, blocked).is_empty():
			return true
	return false

# Hands the whole load to one ant, so a tunnel or shaft is dug from the exposed end
# inwards by the same ant. With no ant around the load still moves at once, so the tool
# never feels broken. False when the work was refused.
func _place_load(destination: Vector3i) -> bool:
	var ant := _nearest_ant_at(_load_center())
	if ant != null:
		return bool(ant.call("assign_load", _sources.duplicate(), destination))
	if _view != null and _view.has_method("move_load"):
		return bool(_view.call("move_load", _sources.duplicate(), destination))
	return false

# Middle of the selected blocks, so the nearest ant is the one beside the load
func _load_center() -> Vector3:
	var sum := Vector3.ZERO
	for source in _sources:
		sum += Vector3(source.x + 0.5, source.y, -source.z - 0.5)
	return sum / maxf(float(_sources.size()), 1.0)

# The ant that is closest to a point, by world position
func _nearest_ant_at(point: Vector3) -> Node:
	var best: Node = null
	var best_distance := INF
	for ant in Ants.get_ants():
		if not ant.has_method("assign_load"):
			continue
		var distance: float = (ant as Node3D).global_position.distance_squared_to(point)
		if distance < best_distance:
			best_distance = distance
			best = ant
	return best

func _clear_selection() -> void:
	_selecting = false
	_sources.clear()
	_select_anchor = NO_CELL
	_select_normal = Vector3.ZERO
	_destination = NO_CELL
	if _view != null:
		_view.clear_move_preview()

func _cancel() -> void:
	_clear_selection()
