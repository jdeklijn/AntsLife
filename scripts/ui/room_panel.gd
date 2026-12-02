extends CanvasLayer

# The column on the right of the playfield, the mirror of the resources card on the left.
# It belongs to the ant card: it only slides in while an ant is selected, and it sits
# right under the ant card, so the two never cover each other.
#
# The cards are the rooms the player can place. Press the left button on a card and drag
# into the field: a ghost of the room follows the mouse. Green means it fits, red means it
# does not. Let go to place it; a room that does not fit simply disappears. The right
# button rotates the ghost by a quarter turn while it is being dragged.

const FONT = preload("res://assets/ui/fonts/Nunito/Nunito-VariableFont_wght.ttf")
const BOTTOM_MARGIN := 4.0
const NO_CELL := Vector3i(-999, -999, -999)

# The rooms in the catalogue. The size is width x height x depth in cells, measured the
# way the room stands by default; rotating swaps width and depth.
const ROOMS := [
	{
		"id": "storage",
		"name": "Storage room",
		"size": Vector3i(2, 2, 4),
		"image": "res://assets/ui/levels/rooms/images/storageroom.jpg",
	},
	{
		"id": "sleep",
		"name": "Sleep room",
		"size": Vector3i(2, 2, 4),
		"image": "res://assets/ui/levels/rooms/images/sleeproom.jpg",
	},
	{
		"id": "fungus",
		"name": "Fungus room",
		"size": Vector3i(2, 2, 3),
		"image": "res://assets/ui/levels/rooms/images/fungusroom.jpg",
	},
]

@export var margin: float = 0.0
@export var slide_time: float = 0.25
@export var background_color: Color = Color(0.06, 0.08, 0.05, 0.78)
@export var accent_color: Color = Color(0.55, 0.78, 0.35)
@export var title_color: Color = Color(0.94, 0.96, 0.88)
@export var text_color: Color = Color(0.80, 0.85, 0.74)

var _panel: PanelContainer
var _scroll: ScrollContainer
var _list: VBoxContainer
var _empty: Label
# The ant card above us; its height decides where our top edge is
var _info: Node = null
var _open: bool = false
var _sliding: bool = false
var _tween: Tween

# ---- Dragging a room into the field ----
var _selected_card: Control = null
var _selected_room: Dictionary = {}
var _dragging: bool = false
var _drag_room: Dictionary = {}
var _drag_rotated: bool = false
# The volume under the mouse last time the ghost was shown
var _ghost_cell := NO_CELL
var _ghost_valid: bool = false

func _ready() -> void:
	layer = 2
	_build()
	_panel.visible = false
	set_process_input(false)
	_info = get_tree().get_first_node_in_group("ant_info_panel")
	if _info != null and _info.has_signal("stack_changed"):
		_info.connect("stack_changed", _on_stack_changed)
	Events.ant_selected.connect(_on_ant_selected)
	Events.ant_deselected.connect(_on_ant_deselected)
	get_viewport().size_changed.connect(_layout)
	_layout()

func _process(_delta: float) -> void:
	# The ant card works out its own height, so follow it instead of copying the sums here
	_layout()
	if _dragging:
		_update_drag()

func _build() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = background_color
	# Mirrored: the accent edge and the rounded corners face the level, like the ant card
	style.corner_radius_top_left = 12
	style.corner_radius_bottom_left = 12
	style.border_width_left = 4
	style.border_color = accent_color
	style.content_margin_left = 20.0
	style.content_margin_right = 16.0
	style.content_margin_top = 14.0
	style.content_margin_bottom = 14.0

	_panel = PanelContainer.new()
	_panel.name = "RoomsCard"
	_panel.add_theme_stylebox_override("panel", style)
	_panel.clip_contents = true
	add_child(_panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	_panel.add_child(column)

	var title := _make_label(14, accent_color)
	title.text = "ROOMS"
	column.add_child(title)

	var hint := _make_label(11, text_color)
	hint.text = "Drag in · right-click rotates · click a room to furnish"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.modulate.a = 0.55
	column.add_child(hint)

	# The scroll bar on the right: the cards grow downwards, the panel keeps its size
	_scroll = ScrollContainer.new()
	_scroll.name = "RoomList"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_scroll)

	_list = VBoxContainer.new()
	_list.name = "Cards"
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	_scroll.add_child(_list)

	_empty = null
	if ROOMS.is_empty():
		_empty = _make_label(13, text_color)
		_empty.name = "EmptyHint"
		_empty.text = "No rooms yet"
		_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_empty.custom_minimum_size = Vector2(0.0, 48.0)
		_empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_empty.modulate.a = 0.5
		_list.add_child(_empty)

	_build_cards()

func _build_cards() -> void:
	if _empty != null:
		_empty.visible = false
	for room in ROOMS:
		_list.add_child(_make_room_card(room))

func _make_room_card(room: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.name = "Room_%s" % str(room["id"])
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.add_theme_stylebox_override("panel", _card_style(false))

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 2)
	card.add_child(column)

	var image := TextureRect.new()
	image.texture = load(str(room["image"])) as Texture2D
	image.custom_minimum_size = Vector2(0.0, 92.0)
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(image)

	var name_label := _make_label(14, title_color)
	name_label.text = str(room["name"])
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(name_label)

	var size: Vector3i = room["size"]
	var size_label := _make_label(12, text_color)
	size_label.text = "%d × %d × %d" % [size.x, size.y, size.z]
	size_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	size_label.modulate.a = 0.65
	column.add_child(size_label)

	card.gui_input.connect(_on_card_input.bind(room, card))
	return card

func _card_style(selected: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1.0, 1.0, 1.0, 0.06)
	style.corner_radius_top_left = 8
	style.corner_radius_top_right = 8
	style.corner_radius_bottom_left = 8
	style.corner_radius_bottom_right = 8
	style.content_margin_left = 4.0
	style.content_margin_right = 4.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	if selected:
		style.bg_color = Color(accent_color.r, accent_color.g, accent_color.b, 0.16)
		style.border_width_left = 2
		style.border_width_top = 2
		style.border_width_right = 2
		style.border_width_bottom = 2
		style.border_color = accent_color
	return style

func _make_label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

# ---- Dragging a room in ----

func _on_card_input(event: InputEvent, room: Dictionary, card: Control) -> void:
	# While furniture is being placed, the mouse belongs to the room menu
	if get_tree().get_first_node_in_group("room_build") != null:
		return
	var button := event as InputEventMouseButton
	if button == null or button.button_index != MOUSE_BUTTON_LEFT or not button.pressed:
		return
	_select_card(card, room)
	_start_drag(room)
	card.accept_event()

func _select_card(card: Control, room: Dictionary) -> void:
	if _selected_card != null and is_instance_valid(_selected_card):
		_selected_card.add_theme_stylebox_override("panel", _card_style(false))
	_selected_card = card
	_selected_room = room
	card.add_theme_stylebox_override("panel", _card_style(true))

func _start_drag(room: Dictionary) -> void:
	_dragging = true
	_drag_room = room
	_drag_rotated = false
	_ghost_cell = NO_CELL
	_ghost_valid = false
	add_to_group("room_drag")
	set_process_input(true)

# Node._input runs before the camera and the field tools, so the left release and the
# right button belong to the drag and never reach them.
func _input(event: InputEvent) -> void:
	if not _dragging:
		return
	var button := event as InputEventMouseButton
	if button == null:
		return
	if button.button_index == MOUSE_BUTTON_RIGHT:
		if button.pressed:
			_rotate_drag()
		get_viewport().set_input_as_handled()
		return
	if button.button_index == MOUSE_BUTTON_LEFT:
		if not button.pressed:
			_finish_drag()
		get_viewport().set_input_as_handled()

func _update_drag() -> void:
	# A release outside the window never reaches _input, so watch the button itself too
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_finish_drag()
		return
	var mouse := get_viewport().get_mouse_position()
	if _mouse_over_ui(mouse):
		_hide_ghost()
		return
	var view := get_tree().get_first_node_in_group("level_view")
	var camera := get_viewport().get_camera_3d()
	if view == null or camera == null:
		_hide_ghost()
		return
	var hit: Dictionary = view.call("ray_hit", camera, mouse)
	if hit.is_empty():
		_hide_ghost()
		return
	# The empty cell in front of the face under the mouse is where the room's floor goes
	var normal: Vector3 = hit["normal"]
	var pointed: Vector3i = hit["cell"] + Vector3i(roundi(normal.x), roundi(normal.y), roundi(-normal.z))
	var size := _drag_size()
	var anchor: Vector3i = view.call("room_anchor", pointed, size)
	_ghost_cell = anchor
	_ghost_valid = bool(view.call("room_can_place", anchor, size))
	view.call("show_room_ghost", anchor, size, _ghost_valid)

func _finish_drag() -> void:
	if not _dragging:
		return
	_dragging = false
	remove_from_group("room_drag")
	set_process_input(false)
	var view := get_tree().get_first_node_in_group("level_view")
	# A room that does not fit is not placed: the ghost simply disappears
	if _ghost_valid and _ghost_cell != NO_CELL and view != null:
		view.call("place_room", _drag_room, _ghost_cell, _drag_size())
	if view != null and view.has_method("hide_room_ghost"):
		view.call("hide_room_ghost")
	_ghost_cell = NO_CELL
	_ghost_valid = false

func _hide_ghost() -> void:
	var view := get_tree().get_first_node_in_group("level_view")
	if view != null and view.has_method("hide_room_ghost"):
		view.call("hide_room_ghost")
	_ghost_cell = NO_CELL
	_ghost_valid = false

func _rotate_drag() -> void:
	_drag_rotated = not _drag_rotated

# The size of the ghost, with width and depth swapped after a right-click
func _drag_size() -> Vector3i:
	var size: Vector3i = _drag_room.get("size", Vector3i.ONE)
	if _drag_rotated:
		return Vector3i(size.z, size.y, size.x)
	return size

func _mouse_over_ui(mouse: Vector2) -> bool:
	if _panel.visible and _panel.get_global_rect().has_point(mouse):
		return true
	if _info != null and _info.has_method("get_panel_rect"):
		var info_rect: Rect2 = _info.call("get_panel_rect")
		if info_rect.has_area() and info_rect.has_point(mouse):
			return true
	var sidebar := _sidebar_rect()
	if sidebar.has_area() and sidebar.has_point(mouse):
		return true
	return get_viewport().gui_get_hovered_control() != null

# ---- Showing and hiding with the ant card ----

func _on_ant_selected(_ant: Node) -> void:
	_show_panel()

func _on_ant_deselected(_ant: Node) -> void:
	_hide_panel()

func _on_stack_changed(_rect: Rect2, _stack_top: float) -> void:
	_layout()

func _show_panel() -> void:
	if _open:
		_layout()
		return
	_open = true
	_layout()
	# Start outside the screen, like the ant card
	_panel.position.x = get_viewport().get_visible_rect().size.x
	_panel.visible = true
	_slide_to(_rest_x())

func _hide_panel() -> void:
	if not _open:
		return
	_open = false
	_slide_to(get_viewport().get_visible_rect().size.x)

func _slide_to(target_x: float) -> void:
	_sliding = true
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_panel, "position:x", target_x, slide_time)
	_tween.finished.connect(_on_slide_finished)

func _on_slide_finished() -> void:
	_sliding = false
	if not _open:
		_panel.visible = false

# ---- Placement ----

# The rectangle of the resources card, measured from the left edge of the screen
func _sidebar_rect() -> Rect2:
	var sidebar := get_tree().get_first_node_in_group("level_sidebar")
	if sidebar != null and sidebar.has_method("get_resources_rect"):
		var rect: Rect2 = sidebar.call("get_resources_rect")
		return rect
	return Rect2()

# Where the ant card ends; our top edge goes right under it
func _stack_top() -> float:
	if _info != null and _info.has_method("get_stack_top"):
		return float(_info.call("get_stack_top"))
	return _sidebar_rect().position.y

# Right edge of the screen, the mirror of the resources card on the left
func _rest_x() -> float:
	return get_viewport().get_visible_rect().size.x - _panel.size.x - margin

func _layout() -> void:
	if _panel == null:
		return
	var screen := get_viewport().get_visible_rect().size
	var source := _sidebar_rect()
	var width := source.size.x if source.size.x > 0.0 else 200.0
	var resources_height := source.size.y if source.size.y > 0.0 else screen.y * 0.6
	var top := _stack_top()
	# Same height as the resources card, unless the ant card leaves less room
	var height := minf(resources_height, screen.y - top - BOTTOM_MARGIN)
	height = maxf(height, 80.0)
	_panel.size = Vector2(width, height)
	_panel.position.y = top
	if not _sliding:
		_panel.position.x = _rest_x() if _open else screen.x
