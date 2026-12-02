extends CanvasLayer

# A small menu that opens when the player clicks a placed room. It shows what the room is
# and what can be put inside it. More room options can be added here later; for now the
# storage room offers its rack, and a placed rack can be taken out again.
#
# Picking a piece of furniture starts a placement mode: a ghost snaps to the two-block bays
# along the room walls, so the player chooses the wall and the spot. Left click places,
# right click or Escape stops. A bay that already holds something turns red.

const FONT = preload("res://assets/ui/fonts/Nunito/Nunito-VariableFont_wght.ttf")
const BUILD_GROUP := "room_build"

# What each room can hold. The type is stored in the room entry; the name is the button.
const ROOM_FURNITURE := {
	"storage": [{"type": "rack", "name": "Storage rack"}],
}

@export var background_color: Color = Color(0.06, 0.08, 0.05, 0.94)
@export var accent_color: Color = Color(0.55, 0.78, 0.35)
@export var title_color: Color = Color(0.94, 0.96, 0.88)
@export var text_color: Color = Color(0.80, 0.85, 0.74)

var _view: Node = null
var _root: Control
var _catcher: Control
var _panel: PanelContainer
var _title: Label
var _subtitle: Label
var _list: VBoxContainer
var _hint: Label
var _open := false
var _room: Dictionary = {}

# Placement mode: the room and the bay under the mouse
var _placing := false
var _entry: Dictionary = {}
var _prop: Dictionary = {}
var _valid := false

func _ready() -> void:
	layer = 3
	_build()
	_hide_menu()
	set_process(false)

func _build() -> void:
	_root = Control.new()
	_root.name = "RoomMenuRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	# A full-screen catcher behind the panel: a click next to the menu closes it
	_catcher = Control.new()
	_catcher.name = "CloseCatcher"
	_catcher.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	_catcher.gui_input.connect(_on_catcher_input)
	_root.add_child(_catcher)

	var style := StyleBoxFlat.new()
	style.bg_color = background_color
	style.corner_radius_top_left = 10
	style.corner_radius_top_right = 10
	style.corner_radius_bottom_left = 10
	style.corner_radius_bottom_right = 10
	style.border_width_left = 4
	style.border_color = accent_color
	style.content_margin_left = 16.0
	style.content_margin_right = 16.0
	style.content_margin_top = 12.0
	style.content_margin_bottom = 12.0

	_panel = PanelContainer.new()
	_panel.name = "RoomMenu"
	_panel.add_theme_stylebox_override("panel", style)
	_root.add_child(_panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	_panel.add_child(column)

	_title = _make_label(15, title_color)
	column.add_child(_title)

	_subtitle = _make_label(11, text_color)
	_subtitle.modulate.a = 0.6
	column.add_child(_subtitle)

	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 4)
	column.add_child(_list)

	# A short hint at the bottom while a piece of furniture is being placed
	_hint = _make_label(13, title_color)
	_hint.name = "PlaceHint"
	_hint.text = "Click a bay to place  ·  right-click or Esc to stop"
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	_hint.add_theme_constant_override("outline_size", 4)
	_hint.visible = false
	_root.add_child(_hint)

func _make_label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _make_button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_font_override("font", FONT)
	button.add_theme_font_size_override("font_size", 13)
	button.add_theme_color_override("font_color", title_color)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", Color.WHITE)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size = Vector2(170.0, 28.0)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_stylebox_override("normal", _button_style(Color(1.0, 1.0, 1.0, 0.06)))
	button.add_theme_stylebox_override("hover", _button_style(
		Color(accent_color.r, accent_color.g, accent_color.b, 0.22)))
	button.add_theme_stylebox_override("pressed", _button_style(
		Color(accent_color.r, accent_color.g, accent_color.b, 0.34)))
	button.pressed.connect(callback)
	return button

func _button_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.corner_radius_top_left = 6
	style.corner_radius_top_right = 6
	style.corner_radius_bottom_left = 6
	style.corner_radius_bottom_right = 6
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	return style

# ---- Opening and closing ----

# A click on a placed room opens the menu. This runs as unhandled input, after the HUD and
# the dig tool, but before the ant, so a click on a room does not also order a walk. An ant
# under the mouse keeps priority: clicking it selects it as before.
func _unhandled_input(event: InputEvent) -> void:
	if _placing or _open:
		return
	var button := event as InputEventMouseButton
	if button == null or button.button_index != MOUSE_BUTTON_LEFT or button.pressed:
		return
	if get_tree().get_first_node_in_group("room_drag") != null:
		return
	var camera := get_viewport().get_camera_3d()
	if camera is PlayfieldCamera and camera.view_dragged():
		return
	if _ant_under_mouse():
		return
	if _view == null:
		_view = get_tree().get_first_node_in_group("level_view")
	if _view == null:
		return
	var entry: Dictionary = _view.call("room_at_screen", camera,
		get_viewport().get_mouse_position())
	if entry.is_empty():
		return
	_open_menu(entry)
	get_viewport().set_input_as_handled()

func _input(event: InputEvent) -> void:
	if _placing:
		_input_placing(event)
		return
	if _open and event is InputEventMouseButton \
			and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		_hide_menu()
		get_viewport().set_input_as_handled()
		return
	if _open and event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_ESCAPE:
		_hide_menu()
		get_viewport().set_input_as_handled()

func _ant_under_mouse() -> bool:
	for ant in Ants.get_ants():
		if ant.has_method("_is_under_mouse") and bool(ant.call("_is_under_mouse")):
			return true
	return false

func _open_menu(entry: Dictionary) -> void:
	_room = entry
	_open = true
	_title.text = str(entry.get("name", "Room"))
	var size: Vector3i = entry.get("size", Vector3i.ONE)
	_subtitle.text = "%d × %d × %d" % [size.x, size.y, size.z]
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()

	var id := str(entry.get("id", ""))
	for option in ROOM_FURNITURE.get(id, []):
		var option_name := str(option.get("name", "Furniture"))
		_list.add_child(_make_button(option_name,
			_start_placement.bind(entry, option)))
	var props = entry.get("props", [])
	if props is Array and not props.is_empty():
		_list.add_child(_make_button("Remove last item",
			_remove_last.bind(entry)))
	_list.add_child(_make_button("Close", _hide_menu))

	_catcher.visible = true
	_panel.visible = true
	_panel.reset_size()
	var mouse := get_viewport().get_mouse_position()
	var screen := get_viewport().get_visible_rect().size
	_panel.position = Vector2(
		clampf(mouse.x + 16.0, 8.0, maxf(8.0, screen.x - _panel.size.x - 8.0)),
		clampf(mouse.y + 8.0, 8.0, maxf(8.0, screen.y - _panel.size.y - 8.0)))

func _hide_menu() -> void:
	_open = false
	_room = {}
	if _panel != null:
		_panel.visible = false
	if _catcher != null:
		_catcher.visible = false

func _on_catcher_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null and button.pressed:
		_hide_menu()

func _remove_last(entry: Dictionary) -> void:
	if _view == null:
		_view = get_tree().get_first_node_in_group("level_view")
	if _view != null:
		_view.call("remove_last_room_prop", entry)
	_hide_menu()

# ---- Placing furniture ----

func _start_placement(entry: Dictionary, option: Dictionary) -> void:
	_hide_menu()
	if _view == null:
		_view = get_tree().get_first_node_in_group("level_view")
	if _view == null:
		return
	_placing = true
	_entry = entry
	_prop = {"type": str(option.get("type", "rack")), "wall": 1, "offset": 0}
	_valid = false
	add_to_group(BUILD_GROUP)
	Input.set_default_cursor_shape(Input.CURSOR_CROSS)
	_show_hint(true)
	set_process(true)
	_update_ghost()

func _stop_placement() -> void:
	_placing = false
	_entry = {}
	_prop = {}
	_valid = false
	remove_from_group(BUILD_GROUP)
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	_show_hint(false)
	set_process(false)
	if _view != null and _view.has_method("hide_prop_ghost"):
		_view.call("hide_prop_ghost")

func _show_hint(shown: bool) -> void:
	if _hint == null:
		return
	_hint.visible = shown
	if shown:
		var screen := get_viewport().get_visible_rect().size
		_hint.size = Vector2(520.0, 24.0)
		_hint.position = Vector2(screen.x * 0.5 - 260.0, screen.y - 104.0)

func _process(_delta: float) -> void:
	if _placing:
		_update_ghost()

func _update_ghost() -> void:
	if not _placing or _view == null:
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var mouse := get_viewport().get_mouse_position()
	if get_viewport().gui_get_hovered_control() != null:
		_view.call("hide_prop_ghost")
		_valid = false
		return
	# The floor of the room is the bottom of its cells; the mouse ray meets it there
	var origin := camera.project_ray_origin(mouse)
	var direction := camera.project_ray_normal(mouse)
	if absf(direction.y) < 0.0001:
		_view.call("hide_prop_ghost")
		_valid = false
		return
	var room_cell: Vector3i = _entry.get("cell", Vector3i.ZERO)
	var floor_y := float(room_cell.y)
	var distance := (floor_y - origin.y) / direction.y
	if distance <= 0.0:
		_view.call("hide_prop_ghost")
		_valid = false
		return
	var point := origin + direction * distance
	# Stay close to the room; the bay snaps to a wall even when the mouse is a bit off
	var cell: Vector3i = _entry.get("cell", Vector3i.ZERO)
	var size: Vector3i = _entry.get("size", Vector3i.ONE)
	if point.x < float(cell.x) - 1.0 or point.x > float(cell.x + size.x) + 1.0 \
			or -point.z < float(cell.z) - 1.0 or -point.z > float(cell.z + size.z) + 1.0:
		_view.call("hide_prop_ghost")
		_valid = false
		return
	_prop = _view.call("prop_slot_at", _entry, point)
	_valid = bool(_view.call("room_prop_free", _entry, _prop))
	_view.call("show_prop_ghost", _entry, _prop, _valid)

func _input_placing(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
		_stop_placement()
		get_viewport().set_input_as_handled()
		return
	var button := event as InputEventMouseButton
	if button == null:
		return
	if button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
		_stop_placement()
		get_viewport().set_input_as_handled()
		return
	if button.button_index != MOUSE_BUTTON_LEFT or not button.pressed:
		return
	# A click on the HUD belongs to the HUD
	if get_viewport().gui_get_hovered_control() != null:
		return
	if _valid:
		_view.call("add_room_prop", _entry, _prop)
		# The same bay is now taken: show that at once, then the player can pick another
		_update_ghost()
	get_viewport().set_input_as_handled()
