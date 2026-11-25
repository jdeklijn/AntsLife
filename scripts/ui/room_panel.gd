extends CanvasLayer

# The column on the right of the playfield, the mirror of the resources card on the left.
# It belongs to the ant card: it only slides in while an ant is selected, and it sits
# right under the ant card, so the two never cover each other.
#
# The list is meant for the pictures of every room the player can place. For now it only
# shows its title and an empty hint; the room cards follow in a later step.

const FONT = preload("res://assets/ui/fonts/Nunito/Nunito-VariableFont_wght.ttf")
const BOTTOM_MARGIN := 4.0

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

func _ready() -> void:
	layer = 2
	_build()
	_panel.visible = false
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

	_empty = _make_label(13, text_color)
	_empty.name = "EmptyHint"
	_empty.text = "No rooms yet"
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty.custom_minimum_size = Vector2(0.0, 48.0)
	_empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty.modulate.a = 0.5
	_list.add_child(_empty)

func _make_label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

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
