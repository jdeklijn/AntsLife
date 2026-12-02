extends MeshInstance3D

const Face = LevelData.Face

const DEFAULT_GRANITE := preload("res://assets/world/textures/granite.png")

# Drag the textures into these fields in the Inspector
@export var grass_texture: Texture2D
@export var dirt_texture: Texture2D
# The rock the playfield is embedded in. The blocks around the level are real granite
# blocks; further out the backdrop continues the same rock.
@export var granite_texture: Texture2D = DEFAULT_GRANITE
# How many blocks of granite surround the playfield on every side. The blocks never lie
# inside the playfield, so they are outside the level data and can never be dug away.
@export_range(1, 8, 1) var granite_thickness: int = 2
# How many blocks one granite texture covers. 1 matches the rock of the backdrop, so the
# blocks around the level and the plain behind them read as one mass of stone.
@export_range(0.5, 4.0, 0.25) var granite_tile_blocks: float = 1.0

# The mine look of the tunnels the player digs. These textures are only used on block
# faces that touch a dug-out (empty) cell, so the untouched field keeps grass and dirt.
# The wall texture is for the sides of a tunnel, the floor texture for the block below a
# hole and the ceiling texture for the block above it.
const DEFAULT_WALL := preload("res://assets/ui/levels/walls/wall_basic.png")
const DEFAULT_FLOOR := preload("res://assets/ui/levels/walls/floor_basic.png")
const DEFAULT_CEILING := preload("res://assets/ui/levels/walls/ceiling_basic.png")
@export var wall_texture: Texture2D = DEFAULT_WALL
@export var floor_texture: Texture2D = DEFAULT_FLOOR
@export var ceiling_texture: Texture2D = DEFAULT_CEILING
# How many blocks one mine texture covers. The wall image carries two panels in each
# direction, so 4 makes every panel two blocks wide and the wooden frames read as support
# beams at intervals instead of a grid on every block. The floor and ceiling keep the
# finer 2-block scale.
@export_range(0.5, 4.0, 0.25) var mine_wall_tile_blocks: float = 4.0
@export_range(0.5, 4.0, 0.25) var mine_floor_tile_blocks: float = 2.0
# The ceilings point their faces down and would otherwise use the very dark bottom
# shade. A tunnel needs to stay readable, so they get their own brightness.
const SHADE_CEILING := 0.6

# The cut face of the rock: one flat cross-section exactly in the plane where the granite
# was cut away. It fills the view around the field from edge to edge, so the underground
# reads as a 2D playing field set in stone instead of a cavern with a far wall and a
# horizon. It reaches far past the playfield and has a hole exactly over it, so the soil
# stays visible. Like the granite shell it moves with the cut, so it keeps its parallax.
const CROSS_SECTION_PUSH := 0.01
# How far the cross-section reaches past the playfield, as a multiple of its largest side
const CROSS_SECTION_REACH := 3.0

# ---- Cursor around the block under the mouse ----
# Color of the outline around the block the mouse points at
@export var cursor_color: Color = Color(1.0, 0.95, 0.65, 0.95)
# Color of the outline around a forbidden block; the cursor takes this color as well
@export var forbidden_color: Color = Color(1.0, 0.38, 0.32, 0.95)
# Thickness of the outline, as a fraction of a face (0.05 is 5% of the block)
@export_range(0.01, 0.25, 0.01) var cursor_edge_width: float = 0.06
# How many blocks one grass texture covers. 1 draws the whole texture on every block, so
# the same tufts repeat on a strict grid and the field starts to shimmer. 2 makes the
# grass twice as large and repeats it only every two blocks.
@export_range(0.5, 4.0, 0.25) var grass_tile_blocks: float = 2.0

# Night colour of the blocks. The blocks are unshaded, so they cannot follow the sun;
# the day/night clock fades this colour in over them instead, in step with the plain.
@export var night_tint: Color = Color(0.35, 0.40, 0.55)

# Brightness of a face, depending on the way it points (1.0 = full brightness).
# "Front" is the side nearest to the starting camera. Change these to taste.
const SHADE_FRONT := 1.0
const SHADE_SIDE := 0.5    # left and right
const SHADE_BACK := 0.3
const SHADE_TOP := 1.0
const SHADE_BOTTOM := 0.1

# ---- Daylight in the tunnels ----
# The blocks are unshaded, so the light is baked into the vertex colours on every rebuild.
# A block face deep underground gets a dim base, and the daylight that falls through an
# opening is carried down through the open cells and brightens the faces beside them. That
# way a room under the grass is darker than the field, while a shaft shows as a pool of
# daylight on the tunnel floor.
#
# The light fades per cell on its way down and sideways. Straight down it keeps most of its
# strength, so a deep shaft still reaches the bottom; sideways it fades quickly, so the
# pool stays around the shaft instead of lighting the whole tunnel.
const SKY_LIGHT_DOWN := 0.97
const SKY_LIGHT_SIDE := 0.68
# Brightness of a face that lies deep underground and sees no daylight at all, and how many
# rows below the grass it takes to fade to that value. A long fade keeps the wall under the
# grass readable, while the bottom of the level is clearly darker than the field.
const DIM_SHADE := 0.45
const DIM_ROWS := 6.0

# The six steps the sky light can take through the open cells
const LIGHT_STEPS: Array[Vector3i] = [
	Vector3i(0, 1, 0), Vector3i(0, -1, 0),
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
	Vector3i(0, 0, 1), Vector3i(0, 0, -1),
]

# A switched-off layer is hidden completely: its blocks are simply not drawn. The layer
# behind it then shows its own faces, so it looks like the layer was taken away.

# Each face of a cell: the neighbouring cell that would hide it, its outward normal
# (world space) and its four corners as seen from outside: bottom-left, top-left,
# top-right, bottom-right (clockwise, which is what Godot treats as the front).
# World z is the negative of the cell z, so layer z = 0 is the one nearest to a
# camera that looks along -z from the positive side (the "front").
const FACES := [
	{ "dir": Vector3i(0, 1, 0), "normal": Vector3(0, 1, 0),
		"corners": [Vector3(0, 1, 1), Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3(1, 1, 1)] },
	{ "dir": Vector3i(0, -1, 0), "normal": Vector3(0, -1, 0),
		"corners": [Vector3(1, 0, 1), Vector3(1, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 1)] },
	{ "dir": Vector3i(0, 0, -1), "normal": Vector3(0, 0, 1),
		"corners": [Vector3(0, 0, 1), Vector3(0, 1, 1), Vector3(1, 1, 1), Vector3(1, 0, 1)] },
	{ "dir": Vector3i(0, 0, 1), "normal": Vector3(0, 0, -1),
		"corners": [Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3(0, 1, 0), Vector3(0, 0, 0)] },
	{ "dir": Vector3i(1, 0, 0), "normal": Vector3(1, 0, 0),
		"corners": [Vector3(1, 0, 1), Vector3(1, 1, 1), Vector3(1, 1, 0), Vector3(1, 0, 0)] },
	{ "dir": Vector3i(-1, 0, 0), "normal": Vector3(-1, 0, 0),
		"corners": [Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(0, 1, 1), Vector3(0, 0, 1)] },
]

# Texture coordinates for the four corners, in the same order as above
const UVS := [Vector2(0, 1), Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)]
# A quad is two triangles
const TRIANGLE_INDICES := [0, 1, 2, 0, 2, 3]

# The mesh has six surfaces: grass, dirt, granite and the three mine textures
const SURFACE_GRASS := 0
const SURFACE_DIRT := 1
const SURFACE_GRANITE := 2
const SURFACE_WALL := 3
const SURFACE_FLOOR := 4
const SURFACE_CEILING := 5
const SURFACE_COUNT := 6

# Draws the texture on each face and scales its brightness by the direction the face
# points in. It is unshaded on purpose: the brightness comes only from the values above,
# not from the lights in the scene.
const BLOCK_SHADER_CODE := """
shader_type spatial;
render_mode unshaded;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap;
uniform float shade_front = 1.0;
uniform float shade_side = 0.82;
uniform float shade_back = 0.62;
uniform float shade_top = 1.0;
uniform float shade_bottom = 0.5;
// Multiplied over the whole block. The day/night clock uses it to darken the blocks
// along with the plain and the grass, which are unshaded as well.
uniform vec4 tint : source_color = vec4(1.0);

varying vec3 model_normal;
// Daylight per face, baked into the vertex colour: deep blocks are dimmer and the cells
// under a shaft are brighter.
varying vec3 light;

void vertex() {
	model_normal = NORMAL;
	light = COLOR.rgb;
}

void fragment() {
	vec3 tex = texture(albedo_texture, UV).rgb;

	float shade = shade_side;
	if (model_normal.z > 0.5) {
		shade = shade_front;
	} else if (model_normal.z < -0.5) {
		shade = shade_back;
	} else if (model_normal.y > 0.5) {
		shade = shade_top;
	} else if (model_normal.y < -0.5) {
		shade = shade_bottom;
	}

	ALBEDO = tex * shade * tint.rgb * light;
}
"""

# The outline around the block under the mouse (and around forbidden blocks). It is drawn
# as one quad per visible face of the cell, a hair in front of the face, transparent
# except for a band along the face's four edges. Because it uses the same face geometry
# as the terrain, the band lines up with the block exactly.
const CURSOR_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back;

uniform vec4 edge_color : source_color = vec4(1.0, 0.95, 0.65, 0.95);
uniform float edge_width = 0.06;

void fragment() {
	vec2 d = min(UV, vec2(1.0) - UV);
	float edge = 1.0 - smoothstep(0.0, edge_width, min(d.x, d.y));
	ALBEDO = edge_color.rgb;
	ALPHA = edge_color.a * edge;
}
"""

# How far the outline floats in front of a block face, so the depth test keeps it visible
const OVERLAY_PUSH := 0.003
# The source and destination of a move an ant is waiting to do
const MOVE_ORDER_COLOR := Color(0.55, 0.78, 0.35, 0.95)

# The block the move tool has picked as its source. Orange, so it stands apart from the
# pale outline that follows the mouse.
const MOVE_SOURCE_COLOR := Color(1.0, 0.62, 0.18, 0.95)
# The empty cell where the block will be put. Blue, so source and destination never
# look like the same kind of selection.
const MOVE_TARGET_COLOR := Color(0.35, 0.85, 1.0, 0.95)

# The four sand piles, one per block that has been dumped at a site. They are separate
# models, so a pile grows in shape instead of being stretched.
const DUMP_PILES := [
	preload("res://assets/ui/levels/dirtpile/dirt_pile_1.glb"),
	preload("res://assets/ui/levels/dirtpile/dirt_pile_2.glb"),
	preload("res://assets/ui/levels/dirtpile/dirt_pile_3.glb"),
	preload("res://assets/ui/levels/dirtpile/dirt_pile_4.glb"),
]
# How far the lowest point of each model sits below its origin, so every pile stands on
# the bottom of its cell instead of sinking into it or floating above it.
const DUMP_PILE_BOTTOM := [0.2239169, 0.1982594, 0.3000710, 0.3760144]
# A fresh dump site shows a small first pile while the first block is still on its way,
# so the player can see where the loads are going.
const DUMP_MARKER_SCALE := 0.5

# ---- Rooms ----
const ROOM_BOX := preload("res://scripts/level/room_box.gd")
const ROOM_FRAME := preload("res://scripts/level/room_frame.gd")
const ROOM_WALLS := preload("res://scripts/level/room_walls.gd")
const ROOM_PROP := preload("res://scripts/level/room_prop.gd")
# Wall textures per room, when the room has its own decorated walls. The long texture
# covers the long sides of the footprint, the short texture the short sides.
# Only the storage room has wall art for now; the other rooms get their own later.
const ROOM_WALL_TEXTURES := {
	"storage": {
		"long": preload("res://assets/ui/levels/rooms/storageroom/longside_wall_texture.jpg"),
		"short": preload("res://assets/ui/levels/rooms/storageroom/shortside_wall_texture.jpg"),
	},
}
# Furniture models a room can hold. The player picks the wall and the bay through the room
# menu. Only the storage room has a model from Blockbench for now.
const ROOM_PROPS := {
	"storage": preload("res://assets/ui/levels/rooms/storageroom/storageroom_storagerack.gltf"),
}
# Fill and edge colours of the ghost while the room may be placed
const ROOM_GHOST_OK_FILL := Color(0.45, 0.95, 0.45, 0.20)
const ROOM_GHOST_OK_LINE := Color(0.55, 1.0, 0.55, 0.95)
# ... and while it may not: a block is still in the way, or the room is too close to the
# surface
const ROOM_GHOST_BAD_FILL := Color(1.0, 0.32, 0.28, 0.20)
const ROOM_GHOST_BAD_LINE := Color(1.0, 0.45, 0.40, 0.95)
# Colour of a placed room, per room id
const ROOM_COLORS := {
	"storage": Color(0.88, 0.68, 0.30),
	"sleep": Color(0.50, 0.65, 0.90),
	"fungus": Color(0.58, 0.78, 0.38),
}
# The placed marker is only a hint of the volume, so its bright edges do not glow over the
# field. The room itself carries the look now that it has walls.
const ROOM_EDGE_ALPHA := 0.45
const ROOM_FILL_ALPHA := 0.05
# The room walls and props are unshaded, like the blocks. A small dim keeps the yellow
# wall art from reading as a lamp underground.
const ROOM_LIGHT := 0.85
# Ghost of the furniture the player is placing in a room
const PROP_GHOST_OK := Color(0.55, 1.0, 0.55, 0.30)
const PROP_GHOST_BAD := Color(1.0, 0.45, 0.40, 0.30)

var level: LevelData
var _shader: Shader  # one shader for all block materials
var _materials: Array[ShaderMaterial] = []  # all block materials, for the night tint
var _tint: Color = Color.WHITE
var _peeled := {}  # face -> number of switched-off layers, counted from that face inwards
# Daylight per open cell, one value per level cell, filled by _build_sky_light() on every
# rebuild. Solid cells stay 0.
var _sky_light := PackedFloat32Array()
var _sky_size := Vector3i.ZERO

# The cell under the mouse, or NO_CELL when the mouse points at nothing solid. Moving
# and other cell tools can read this without doing their own ray.
const NO_CELL := Vector3i(-1, -1, -1)
var hovered_cell: Vector3i = NO_CELL
# Emitted whenever the mouse moves to another block, so tools can update their own preview
signal hover_changed(cell: Vector3i)
# Emitted after the mesh has been rebuilt, so decorations (grass tufts) can follow it
signal rebuilt
# The top cells of the grass row that are drawn as solid grass. Decorations read this
# instead of walking the whole level themselves.
var grass_cells: Array[Vector3i] = []

var _cursor: MeshInstance3D
var _cursor_material: ShaderMaterial
var _cursor_shader: Shader
var _cursor_is_forbidden: bool = false
var _forbidden_overlay: MeshInstance3D
var _forbidden_version: int = -1
# The orange source block the move tool has picked
var _source_overlay: MeshInstance3D
# The blue outline around the empty cell the block will move to
var _target_overlay: MeshInstance3D
var _move_preview_active: bool = false
# The green outline around blocks and cells that are waiting for an ant to move them
var _order_overlay: MeshInstance3D
# The sand pile drawn in every dump site: one node per cell, showing the model that
# belongs to the number of blocks dumped there
var _piles: Dictionary = {}  # Vector3i -> Node3D
# The room ghost that follows the mouse while a room is dragged in, and the boxes of the
# rooms that are already placed
var _room_ghost = null
var _room_boxes: Array = []
var _room_frames: Array = []
var _room_walls: Array = []
var _room_props: Array = []
# The translucent block that shows where a piece of furniture will stand
var _prop_ghost: MeshInstance3D = null
var _prop_ghost_material: StandardMaterial3D = null
# The side of the playfield the camera looks from. The granite there is left out, so the
# soil stays visible from every view. (0, 0, 0) means nothing is cut away.
var _granite_cut: Vector3i = Vector3i.ZERO

func _ready() -> void:
	# The save system finds the level through this group
	add_to_group("level_view")
	# For testing, every start of the level is a fresh field with an empty stockpile,
	# so all the ground that was dug away comes back. The save code is still here for
	# later; only loading it on start is switched off.
	level = Level01.build()
	# The front half is hidden from the start, but its blocks stay in the level
	for face in Face.values():
		_peeled[face] = 0
	_peeled[Face.FRONT] = level.hidden_front
	Colony.reset()
	_granite_cut = _camera_cut()
	rebuild()
	_make_cursor()
	_restore_piles()
	_restore_rooms()
	# The HUD may not be ready yet, so connect to it a moment later
	_connect_hud.call_deferred()

func _connect_hud() -> void:
	var hud := get_tree().get_first_node_in_group("layer_hud")
	if hud == null:
		push_warning("LevelView3D: no layer HUD found, layers cannot be switched off.")
		return
	hud.connect("layers_changed", _on_layers_changed)

func _on_layers_changed(peeled: Dictionary) -> void:
	_peeled = peeled
	# The backdrop covers the hidden front layers with grass; it follows this count, so
	# switching a front layer back on opens the ground again row by row
	if level != null:
		level.hidden_front = int(_peeled.get(Face.FRONT, 0))
	# The visible faces may have moved, so both outlines have to be built again
	hovered_cell = NO_CELL
	_forbidden_version = -1
	rebuild()

func _process(_delta: float) -> void:
	var cut := _camera_cut()
	if cut != _granite_cut:
		_granite_cut = cut
		rebuild()
	_update_cursor()
	_update_forbidden()

# ---- Cursor around the block under the mouse ----

func _make_cursor() -> void:
	_cursor = MeshInstance3D.new()
	_cursor.name = "BlockCursor"
	_cursor_material = _make_cursor_material(cursor_color)
	_cursor.material_override = _cursor_material
	_cursor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cursor.visible = false
	add_child(_cursor)

	_forbidden_overlay = MeshInstance3D.new()
	_forbidden_overlay.name = "ForbiddenBlocks"
	_forbidden_overlay.material_override = _make_cursor_material(forbidden_color)
	_forbidden_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_forbidden_overlay.visible = false
	add_child(_forbidden_overlay)

	# The source block the move tool has picked
	_source_overlay = MeshInstance3D.new()
	_source_overlay.name = "MoveSource"
	_source_overlay.material_override = _make_cursor_material(MOVE_SOURCE_COLOR)
	_source_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_source_overlay.visible = false
	add_child(_source_overlay)

	# The empty cell where the picked block will be put
	_target_overlay = MeshInstance3D.new()
	_target_overlay.name = "MoveTarget"
	_target_overlay.material_override = _make_cursor_material(MOVE_TARGET_COLOR)
	_target_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_target_overlay.visible = false
	add_child(_target_overlay)

	# The blocks and cells an ant has been sent to move, so an order stays visible while
	# it works
	_order_overlay = MeshInstance3D.new()
	_order_overlay.name = "MoveOrders"
	_order_overlay.material_override = _make_cursor_material(MOVE_ORDER_COLOR)
	_order_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_order_overlay.visible = false
	add_child(_order_overlay)

func _make_cursor_material(color: Color) -> ShaderMaterial:
	if _cursor_shader == null:
		_cursor_shader = Shader.new()
		_cursor_shader.code = CURSOR_SHADER_CODE
	var material := ShaderMaterial.new()
	material.shader = _cursor_shader
	material.set_shader_parameter("edge_color", color)
	material.set_shader_parameter("edge_width", cursor_edge_width)
	return material

# Moves the outline to the block under the mouse. A click on the HUD panels does not
# count, so the outline only appears over the field itself. While the move tool shows a
# source and a destination, those outlines take over and the pale one stays out of the way.
func _update_cursor() -> void:
	if _cursor == null or level == null:
		return
	if _move_preview_active:
		_cursor.visible = false
		return
	var viewport := get_viewport()
	var mouse := viewport.get_mouse_position()
	var camera := viewport.get_camera_3d()
	var cell := NO_CELL
	if camera != null and viewport.get_visible_rect().has_point(mouse) \
			and viewport.gui_get_hovered_control() == null:
		cell = _ray_cell(camera, mouse)
	if cell == hovered_cell:
		return
	hovered_cell = cell
	var mesh: ArrayMesh = _build_face_overlay([cell]) if cell != NO_CELL else null
	_cursor.mesh = mesh
	_cursor.visible = mesh != null
	if mesh != null:
		var forbidden := level.is_forbidden(cell)
		if forbidden != _cursor_is_forbidden:
			_cursor_is_forbidden = forbidden
			_cursor_material.set_shader_parameter("edge_color",
				forbidden_color if forbidden else cursor_color)
	hover_changed.emit(cell)

# One slightly raised quad per face of the given cells that is open to the air, with the
# same corners and UVs as the terrain. That gives a border around every visible face of
# the block, also where it meets a neighbouring block.
func _build_face_overlay(cells: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var quads := 0
	for cell in cells:
		var origin := Vector3(cell.x, cell.y, -cell.z - 1)
		for face in FACES:
			var dir: Vector3i = face["dir"]
			if _is_block(cell + dir):
				continue
			_add_quad(st, origin, face, OVERLAY_PUSH)
			quads += 1
	if quads == 0:
		return null
	return st.commit()

# Draws the first solid cell that the ray from the camera through the mouse enters.
# It steps cell by cell (Amanatides & Woo), so it also works on the side walls and
# through hidden (switched-off) layers. World z is mirrored, hence the flip below.
func _ray_cell(camera: Camera3D, mouse: Vector2) -> Vector3i:
	var origin := camera.project_ray_origin(mouse)
	var direction := camera.project_ray_normal(mouse)
	var o := Vector3(origin.x, origin.y, -origin.z)
	var d := Vector3(direction.x, direction.y, -direction.z)
	if d.length_squared() < 0.000001:
		return NO_CELL
	d = d.normalized()
	var cell := Vector3i(floori(o.x), floori(o.y), floori(o.z))
	if _is_block(cell):
		return cell if _is_solid(cell) else NO_CELL
	var step := Vector3i(_step_axis(d.x), _step_axis(d.y), _step_axis(d.z))
	var t_max := Vector3(
		_boundary_distance(o.x, d.x, cell.x, step.x),
		_boundary_distance(o.y, d.y, cell.y, step.y),
		_boundary_distance(o.z, d.z, cell.z, step.z))
	var t_delta := Vector3(
		_delta_distance(d.x), _delta_distance(d.y), _delta_distance(d.z))
	# Enough steps to cross the level from any side, even from far outside
	for i in 512:
		if t_max.x < t_max.y and t_max.x < t_max.z:
			cell.x += step.x
			t_max.x += t_delta.x
		elif t_max.y < t_max.z:
			cell.y += step.y
			t_max.y += t_delta.y
		else:
			cell.z += step.z
			t_max.z += t_delta.z
		if _is_block(cell):
			# Granite stops the ray, so the cursor does not reach into the rock behind the
			# playfield. It is not part of the level, so it cannot be dug away either.
			return cell if _is_solid(cell) else NO_CELL
		if _past_level(cell, step):
			break
	return NO_CELL

func _step_axis(value: float) -> int:
	if value > 0.0:
		return 1
	if value < 0.0:
		return -1
	return 0

# Distance along the ray to the next cell boundary on this axis (INF when it never crosses)
func _boundary_distance(origin: float, direction: float, cell: int, step: int) -> float:
	if step == 0:
		return INF
	var boundary := float(cell + (1 if step > 0 else 0))
	return (boundary - origin) / direction

# How far the ray travels for every cell it crosses on this axis
func _delta_distance(direction: float) -> float:
	return absf(1.0 / direction) if absf(direction) > 0.000001 else INF

# True when the ray has left the granite around the level on an axis and is heading
# further away, so it can never come back in
func _past_level(cell: Vector3i, step: Vector3i) -> bool:
	var low := -granite_thickness
	var high_x := level.size.x - 1 + granite_thickness
	var high_z := level.size.z - 1 + granite_thickness
	return (cell.x < low and step.x <= 0) or (cell.x > high_x and step.x >= 0) \
		or (cell.y < low and step.y <= 0) or (cell.y > level.surface_y and step.y >= 0) \
		or (cell.z < low and step.z <= 0) or (cell.z > high_z and step.z >= 0)

# ---- Picking and moving blocks ----

# The first level cell that the ray from the camera through this screen position enters,
# as { "cell": Vector3i, "normal": Vector3 } where the normal is the face it entered
# through. An empty dictionary means there is no block under the mouse: granite and
# switched-off layers stop the ray without a result, because they cannot be moved.
func ray_hit(camera: Camera3D, mouse: Vector2) -> Dictionary:
	var origin := camera.project_ray_origin(mouse)
	var direction := camera.project_ray_normal(mouse)
	var o := Vector3(origin.x, origin.y, -origin.z)
	var d := Vector3(direction.x, direction.y, -direction.z)
	if d.length_squared() < 0.000001:
		return {}
	d = d.normalized()
	var cell := Vector3i(floori(o.x), floori(o.y), floori(o.z))
	if _is_block(cell):
		# The camera itself is inside a block: pick the face we would see from here
		if _is_granite(cell) or not _is_solid(cell):
			return {}
		return { "cell": cell, "normal": _entry_normal(d), "distance": 0.0 }
	var step := Vector3i(_step_axis(d.x), _step_axis(d.y), _step_axis(d.z))
	var t_max := Vector3(
		_boundary_distance(o.x, d.x, cell.x, step.x),
		_boundary_distance(o.y, d.y, cell.y, step.y),
		_boundary_distance(o.z, d.z, cell.z, step.z))
	var t_delta := Vector3(
		_delta_distance(d.x), _delta_distance(d.y), _delta_distance(d.z))
	# Enough steps to cross the level from any side, even from far outside
	for i in 512:
		var axis := 0
		# Distance to the face the ray is about to cross, before stepping past it
		var t_hit := 0.0
		if t_max.x < t_max.y and t_max.x < t_max.z:
			t_hit = t_max.x
			cell.x += step.x
			t_max.x += t_delta.x
		elif t_max.y < t_max.z:
			t_hit = t_max.y
			cell.y += step.y
			t_max.y += t_delta.y
			axis = 1
		else:
			t_hit = t_max.z
			cell.z += step.z
			t_max.z += t_delta.z
			axis = 2
		if _is_block(cell):
			if _is_granite(cell) or not _is_solid(cell):
				return {}
			# The face we came in through looks back along the step we just took. The ray
			# works in level space, where z runs the other way than in the world, so the
			# z of the normal has to be mirrored back.
			var normal := Vector3.ZERO
			match axis:
				0: normal.x = -float(step.x)
				1: normal.y = -float(step.y)
				_: normal.z = -float(step.z)
			normal.z = -normal.z
			return { "cell": cell, "normal": normal, "distance": t_hit }
		if _past_level(cell, step):
			break
	return {}

# The face a ray enters through when it starts inside a block: the face that points back
# at the camera, on the axis the ray travels along the most. The direction is in level
# space, so the z of the normal is mirrored back to world space.
func _entry_normal(direction: Vector3) -> Vector3:
	var absolute := direction.abs()
	var normal: Vector3
	if absolute.x >= absolute.y and absolute.x >= absolute.z:
		normal = Vector3(-signf(direction.x), 0.0, 0.0)
	elif absolute.y >= absolute.z:
		normal = Vector3(0.0, -signf(direction.y), 0.0)
	else:
		normal = Vector3(0.0, 0.0, -signf(direction.z))
	normal.z = -normal.z
	return normal

# Shows the blocks the move tool picked (orange) and the empty cell they will go to (blue).
# An empty source list clears the orange outline, so the tool can show the destination
# while the blocks are still being picked.
func show_move_preview(sources: Array, destination: Vector3i) -> void:
	if _source_overlay == null or _target_overlay == null:
		return
	var picked := []
	if level != null:
		for source in sources:
			if level.get_cell(source) != LevelData.Cell.EMPTY \
					and not level.is_forbidden(source) and not _is_switched_off(source):
				picked.append(source)
	_source_overlay.mesh = _build_face_overlay(picked) if not picked.is_empty() else null
	_source_overlay.visible = _source_overlay.mesh != null

	var targets := []
	if can_dump(destination):
		targets.append(destination)
	_target_overlay.mesh = _build_face_overlay(targets) if not targets.is_empty() else null
	_target_overlay.visible = _target_overlay.mesh != null

	_move_preview_active = true
	_update_cursor()

func clear_move_preview() -> void:
	_move_preview_active = false
	# Force the pale outline to find the block under the mouse again
	hovered_cell = NO_CELL
	for overlay in [_source_overlay, _target_overlay]:
		if overlay != null:
			overlay.mesh = null
			overlay.visible = false

# Takes one block out of the level and returns its cell type, or EMPTY when it may not be
# taken. The ant keeps the type and puts the same block back somewhere else.
func take_block(cell: Vector3i) -> int:
	if level == null or _is_switched_off(cell):
		return LevelData.Cell.EMPTY
	var kind := level.get_cell(cell)
	if kind == LevelData.Cell.EMPTY or not level.dig(cell):
		return LevelData.Cell.EMPTY
	hovered_cell = NO_CELL
	rebuild()
	SaveGame.request_save()
	return kind

# Puts a block back in an empty cell. The type comes from take_block, so a moved rock
# stays rock. Returns false when the cell may not receive a block.
func place_block(cell: Vector3i, kind: int = LevelData.Cell.SOIL) -> bool:
	if level == null or not level.can_place(cell):
		return false
	level.set_cell(cell, kind if kind != LevelData.Cell.EMPTY else LevelData.Cell.SOIL)
	hovered_cell = NO_CELL
	rebuild()
	SaveGame.request_save()
	return true

# Dumps a block in one go, for when there is no ant around to do it. The player's tool
# stays usable, but the work happens instantly instead of being carried. The source is
# dug away and the pile at the destination grows; no resources are given, because no ant
# carried anything.
func move_block(source: Vector3i, destination: Vector3i) -> bool:
	if level == null or _is_switched_off(source):
		return false
	var kind := level.get_cell(source)
	if kind == LevelData.Cell.EMPTY or not level.can_dig(source):
		return false
	if not can_dump(destination):
		return false
	level.set_cell(source, LevelData.Cell.EMPTY)
	hovered_cell = NO_CELL
	rebuild()
	dump_block_at(destination)
	return true

# Dumps a whole load at once, for when there is no ant around. The blocks leave the ground
# together and the pile grows by the size of the load. Blocks that are still buried are
# allowed, so a tunnel or shaft can be marked as one load.
func move_load(sources: Array, destination: Vector3i) -> bool:
	if level == null or sources.is_empty() or not can_dump(destination):
		return false
	if dump_count(destination) + sources.size() > LevelData.MAX_DUMPS:
		return false
	for source in sources:
		var cell: Vector3i = source
		if level.get_cell(cell) == LevelData.Cell.EMPTY or level.is_forbidden(cell) \
				or _is_switched_off(cell):
			return false
	for source in sources:
		level.set_cell(source, LevelData.Cell.EMPTY)
	hovered_cell = NO_CELL
	rebuild()
	for i in sources.size():
		dump_block_at(destination)
	return true

# The green outline around the moves that are waiting for an ant. Orders are dictionaries
# with a "source" and a "destination" cell.
func show_move_orders(orders: Array) -> void:
	if _order_overlay == null or level == null:
		return
	var shown := []
	var seen := {}
	for order in orders:
		var source: Vector3i = order["source"]
		var destination: Vector3i = order["destination"]
		if not seen.has(source) and level.get_cell(source) != LevelData.Cell.EMPTY \
				and not level.is_forbidden(source) and not _is_switched_off(source):
			seen[source] = true
			shown.append(source)
		if not seen.has(destination) and can_dump(destination):
			seen[destination] = true
			shown.append(destination)
	_order_overlay.mesh = _build_face_overlay(shown) if not shown.is_empty() else null
	_order_overlay.visible = _order_overlay.mesh != null

# ---- Sand piles at the dump sites ----

# How many blocks have been dumped in this cell
func dump_count(cell: Vector3i) -> int:
	return level.get_dump_count(cell) if level != null else 0

# A cell may receive a dumped block when it is empty and its pile is not full
func can_dump(cell: Vector3i) -> bool:
	return level != null and level.can_dump(cell)

# Cells that already show a pile or a coming pile, so the ant walks around them instead
# of through them
func pile_cells() -> Array:
	return _piles.keys()

# A small first pile at a fresh site, so the player sees where the loads are going while
# the first block is still being carried. A site that already has a pile keeps it.
func show_dump_marker(cell: Vector3i) -> void:
	if not can_dump(cell) or dump_count(cell) > 0:
		return
	if _piles.has(cell):
		return
	_set_pile(cell, 1, true)

# Adds one block that has really been dumped. The cell stays empty; only the pile grows.
# Returns false when the site is full.
func dump_block_at(cell: Vector3i) -> bool:
	if not can_dump(cell):
		return false
	var count := dump_count(cell) + 1
	level.set_dump_count(cell, count)
	_set_pile(cell, count, false)
	SaveGame.request_save()
	return true

# Takes the small first pile away when the move is given up. A site that already has
# blocks keeps its real pile.
func clear_dump_marker(cell: Vector3i) -> void:
	if dump_count(cell) > 0:
		return
	var pile: Node = _piles.get(cell)
	if pile != null and is_instance_valid(pile):
		pile.queue_free()
	_piles.erase(cell)

# Draws the model that belongs to the number of blocks in this cell
func _set_pile(cell: Vector3i, count: int, marker: bool) -> void:
	if level == null:
		return
	var index := clampi(count, 1, DUMP_PILES.size()) - 1
	var old: Node = _piles.get(cell)
	var pile: Node3D = null
	if old != null and is_instance_valid(old):
		if int(old.get_meta("pile_index", -1)) == index:
			pile = old as Node3D
		else:
			old.queue_free()
	if pile == null:
		pile = DUMP_PILES[index].instantiate()
		pile.name = "SandPile"
		pile.set_meta("pile_index", index)
		add_child(pile)
		_piles[cell] = pile
	var scale_factor := DUMP_MARKER_SCALE if marker else 1.0
	pile.scale = Vector3.ONE * scale_factor
	pile.position = Vector3(
		cell.x + 0.5,
		cell.y + float(DUMP_PILE_BOTTOM[index]) * scale_factor,
		-cell.z - 0.5)

# Draws the piles a loaded level already had, so the models and the dump counts never
# drift apart
func _restore_piles() -> void:
	for pile in _piles.values():
		if is_instance_valid(pile):
			pile.queue_free()
	_piles.clear()
	if level == null:
		return
	for key in level.dump_counts:
		var cell: Vector3i = key
		var count := level.get_dump_count(cell)
		if count > 0:
			_set_pile(cell, count, false)

# ---- Rooms ----

# The bottom-min corner of a room whose footprint is centred on the cell the mouse points
# at. The room grows upward from that cell, so the floor stays where the player aims.
func room_anchor(cell: Vector3i, size: Vector3i) -> Vector3i:
	return Vector3i(cell.x - (size.x - 1) / 2, cell.y, cell.z - (size.z - 1) / 2)

# A room may only go where every cell in its volume is already dug out, inside the level,
# clear of piles and other rooms, and at least one block below the grass.
func room_can_place(cell_min: Vector3i, size: Vector3i) -> bool:
	if level == null:
		return false
	if size.x <= 0 or size.y <= 0 or size.z <= 0:
		return false
	# The top cell of the room has to stay under the grass row, so a room can sit right
	# below the lawn without breaking the surface. Above the grass is open air and would
	# let a room float in the sky.
	if cell_min.y + size.y - 1 > level.surface_y - 1:
		return false
	for z in size.z:
		for y in size.y:
			for x in size.x:
				var c := cell_min + Vector3i(x, y, z)
				if not level.in_bounds(c):
					return false
				if level.get_cell(c) != LevelData.Cell.EMPTY:
					return false
				if level.is_forbidden(c) or level.get_dump_count(c) > 0:
					return false
				if _room_cell_used(c):
					return false
	return true

func _room_cell_used(c: Vector3i) -> bool:
	if level == null:
		return false
	for entry in level.rooms:
		var room_cell: Vector3i = entry.get("cell", Vector3i.ZERO)
		var room_size: Vector3i = entry.get("size", Vector3i.ONE)
		if c.x >= room_cell.x and c.x < room_cell.x + room_size.x \
				and c.y >= room_cell.y and c.y < room_cell.y + room_size.y \
				and c.z >= room_cell.z and c.z < room_cell.z + room_size.z:
			return true
	return false

# Shows the ghost at this volume: green when the room fits, red when it does not. The
# ghost is drawn through the terrain, so a buried red box is still visible.
func show_room_ghost(cell_min: Vector3i, size: Vector3i, valid: bool) -> void:
	if _room_ghost == null or not is_instance_valid(_room_ghost):
		_room_ghost = ROOM_BOX.new()
		_room_ghost.name = "RoomGhost"
		add_child(_room_ghost)
		_room_ghost.set_xray(true)
	_room_ghost.show_room(cell_min, size,
		ROOM_GHOST_OK_FILL if valid else ROOM_GHOST_BAD_FILL,
		ROOM_GHOST_OK_LINE if valid else ROOM_GHOST_BAD_LINE)

func hide_room_ghost() -> void:
	if _room_ghost != null and is_instance_valid(_room_ghost):
		_room_ghost.visible = false

# Places a room from the catalogue. False when the volume does not fit, so the caller can
# let the ghost disappear without changing the level.
func place_room(room: Dictionary, cell_min: Vector3i, size: Vector3i) -> bool:
	if not room_can_place(cell_min, size):
		return false
	var entry := {
		"id": str(room.get("id", "")),
		"name": str(room.get("name", "")),
		"cell": cell_min,
		"size": size,
		"props": [],
	}
	level.rooms.append(entry)
	_add_room_box(entry)
	hide_room_ghost()
	SaveGame.request_save()
	return true

func _add_room_box(entry: Dictionary) -> void:
	var cell: Vector3i = entry.get("cell", Vector3i.ZERO)
	var size: Vector3i = entry.get("size", Vector3i.ONE)
	var id := str(entry.get("id", ""))
	var color: Color = ROOM_COLORS.get(id, Color(0.85, 0.75, 0.55))
	var wall_textures = ROOM_WALL_TEXTURES.get(id, null)
	# A room with its own artwork needs less fill: the walls carry the look, the box only
	# marks the volume and keeps its edges.
	var fill_alpha := ROOM_FILL_ALPHA if wall_textures != null else 0.14
	var box = ROOM_BOX.new()
	box.name = "Room_%s_%d" % [id if id != "" else "room", _room_boxes.size()]
	add_child(box)
	box.show_room(cell, size, Color(color.r, color.g, color.b, fill_alpha),
		Color(color.r, color.g, color.b, ROOM_EDGE_ALPHA))
	_room_boxes.append(box)

	# The wooden frame gives the marker the look of a real room. It is a separate node so
	# the ghost can stay a plain translucent box while dragging.
	var frame = ROOM_FRAME.new()
	frame.name = "RoomFrame_%s_%d" % [id if id != "" else "room", _room_frames.size()]
	add_child(frame)
	frame.show_room(cell, size)
	_room_frames.append(frame)

	# Rooms with their own artwork get textured walls inside the frame.
	if wall_textures != null:
		var walls = ROOM_WALLS.new()
		walls.name = "RoomWalls_%s_%d" % [id if id != "" else "room", _room_walls.size()]
		add_child(walls)
		walls.show_room(cell, size, wall_textures.get("long"),
			wall_textures.get("short"), level)
		walls.set_tint(_room_tint())
		_room_walls.append(walls)

	# Rooms from an older save have no furniture list yet. Keep the rack they used to get,
	# so the room does not suddenly stand empty; new rooms start with an empty list and the
	# player places the rack through the room menu.
	if not entry.has("props") or entry["props"] == null:
		var default_props: Array = []
		if id == "storage":
			default_props.append({"type": "rack", "wall": RoomProp.Wall.Z_FAR, "offset": 0})
		entry["props"] = default_props
	for prop in entry["props"]:
		_add_room_prop(entry, prop)

# One piece of furniture in a room, built from its saved dictionary
func _add_room_prop(entry: Dictionary, prop_data: Dictionary) -> void:
	var scene = ROOM_PROPS.get(str(entry.get("id", "")), null)
	if scene == null:
		return
	var prop = ROOM_PROP.new()
	prop.name = "RoomProp_%s_%d" % [str(entry.get("id", "room")), _room_props.size()]
	add_child(prop)
	prop.show_prop(scene, entry.get("cell", Vector3i.ZERO),
		entry.get("size", Vector3i.ONE), prop_data)
	prop.set_tint(_room_tint())
	_room_props.append(prop)

# ---- Placing furniture in a room ----

# The placed room under the mouse, or an empty dictionary. A block in front of the room
# keeps the click: the room is only picked when the ray reaches it before the first block.
func room_at_screen(camera: Camera3D, mouse: Vector2) -> Dictionary:
	if level == null or camera == null:
		return {}
	var origin := camera.project_ray_origin(mouse)
	var direction := camera.project_ray_normal(mouse)
	if direction.length_squared() < 0.000001:
		return {}
	var hit: Dictionary = ray_hit(camera, mouse)
	var block_distance := INF
	if not hit.is_empty():
		block_distance = float(hit.get("distance", INF))
	var best: Dictionary = {}
	var best_distance := INF
	for entry in level.rooms:
		var box := _room_aabb(entry)
		var point = box.intersects_ray(origin, direction)
		if point == null:
			continue
		var distance := origin.distance_to(point)
		if distance < best_distance:
			best_distance = distance
			best = entry
	if best.is_empty() or best_distance > block_distance + 0.05:
		return {}
	return best

func _room_aabb(entry: Dictionary) -> AABB:
	var cell: Vector3i = entry.get("cell", Vector3i.ZERO)
	var size: Vector3i = entry.get("size", Vector3i.ONE)
	return AABB(Vector3(cell.x, cell.y, -float(cell.z + size.z)),
		Vector3(size.x, size.y, size.z))

# The bay the mouse points at, for the room's furniture
func prop_slot_at(entry: Dictionary, world_point: Vector3) -> Dictionary:
	return RoomProp.slot_at(entry.get("cell", Vector3i.ZERO),
		entry.get("size", Vector3i.ONE), world_point)

# True when no other piece of furniture already stands in this bay, and the bay is not the
# entrance of the room: a rack in the doorway would block the way in.
func room_prop_free(entry: Dictionary, prop: Dictionary) -> bool:
	if _prop_blocks_entrance(entry, prop):
		return false
	var cell: Vector3i = entry.get("cell", Vector3i.ZERO)
	var size: Vector3i = entry.get("size", Vector3i.ONE)
	var box := RoomProp.slot_aabb(cell, size, prop).grow(-0.02)
	for other in entry.get("props", []):
		if box.intersects(RoomProp.slot_aabb(cell, size, other).grow(-0.02)):
			return false
	return true

# A bay is the entrance when the terrain just outside one of its wall blocks is open
func _prop_blocks_entrance(entry: Dictionary, prop: Dictionary) -> bool:
	if level == null:
		return false
	var cell: Vector3i = entry.get("cell", Vector3i.ZERO)
	var size: Vector3i = entry.get("size", Vector3i.ONE)
	var wall := int(prop.get("wall", RoomProp.Wall.Z_FAR))
	var offset := int(prop.get("offset", 0))
	for i in 2:
		for j in size.y:
			var outside := Vector3i.ZERO
			match wall:
				RoomProp.Wall.X_MIN:
					outside = Vector3i(cell.x - 1, cell.y + j, cell.z + offset + i)
				RoomProp.Wall.X_MAX:
					outside = Vector3i(cell.x + size.x, cell.y + j, cell.z + offset + i)
				RoomProp.Wall.Z_FAR:
					outside = Vector3i(cell.x + offset + i, cell.y + j, cell.z + size.z)
				_:
					outside = Vector3i(cell.x + offset + i, cell.y + j, cell.z - 1)
			if level.in_bounds(outside) \
					and level.get_cell(outside) == LevelData.Cell.EMPTY:
				return true
	return false

func add_room_prop(entry: Dictionary, prop: Dictionary) -> bool:
	if not room_prop_free(entry, prop):
		return false
	var props = entry.get("props", null)
	if props == null:
		props = []
		entry["props"] = props
	var stored: Dictionary = prop.duplicate()
	props.append(stored)
	_add_room_prop(entry, stored)
	SaveGame.request_save()
	return true

func remove_last_room_prop(entry: Dictionary) -> bool:
	var props = entry.get("props", null)
	if props == null or props.is_empty():
		return false
	props.pop_back()
	_refresh_room_props()
	SaveGame.request_save()
	return true

func _refresh_room_props() -> void:
	for prop in _room_props:
		if is_instance_valid(prop):
			prop.queue_free()
	_room_props.clear()
	if level == null:
		return
	for entry in level.rooms:
		for prop in entry.get("props", []):
			_add_room_prop(entry, prop)

# Shows the bay where the furniture will stand: green when it is free, red when another
# piece is already there.
func show_prop_ghost(entry: Dictionary, prop: Dictionary, valid: bool) -> void:
	if _prop_ghost == null or not is_instance_valid(_prop_ghost):
		_prop_ghost = MeshInstance3D.new()
		_prop_ghost.name = "PropGhost"
		_prop_ghost.mesh = BoxMesh.new()
		_prop_ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_prop_ghost_material = StandardMaterial3D.new()
		_prop_ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_prop_ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_prop_ghost_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_prop_ghost_material.no_depth_test = true
		_prop_ghost.material_override = _prop_ghost_material
		add_child(_prop_ghost)
	var box := RoomProp.slot_aabb(entry.get("cell", Vector3i.ZERO),
		entry.get("size", Vector3i.ONE), prop)
	(_prop_ghost.mesh as BoxMesh).size = box.size
	_prop_ghost.position = box.get_center()
	_prop_ghost_material.albedo_color = PROP_GHOST_OK if valid else PROP_GHOST_BAD
	_prop_ghost.visible = true

func hide_prop_ghost() -> void:
	if _prop_ghost != null and is_instance_valid(_prop_ghost):
		_prop_ghost.visible = false

# The room walls are unshaded and follow the day tint, dimmed so the wall art does not
# glow brighter than the dug-out ground around it
func _room_tint() -> Color:
	return Color(_tint.r * ROOM_LIGHT, _tint.g * ROOM_LIGHT, _tint.b * ROOM_LIGHT, 1.0)

# Draws the rooms a loaded level already had, so their boxes come back with the terrain
func _restore_rooms() -> void:
	for box in _room_boxes:
		if is_instance_valid(box):
			box.queue_free()
	_room_boxes.clear()
	for frame in _room_frames:
		if is_instance_valid(frame):
			frame.queue_free()
	_room_frames.clear()
	for walls in _room_walls:
		if is_instance_valid(walls):
			walls.queue_free()
	_room_walls.clear()
	for prop in _room_props:
		if is_instance_valid(prop):
			prop.queue_free()
	_room_props.clear()
	if level == null:
		return
	for entry in level.rooms:
		_add_room_box(entry)

# ---- Granite around the playfield ----

# Which side of the playfield the camera is on, as a step along one axis. The granite on
# that side is left out, so the soil is not hidden behind rock: from the front you look
# into the field, from the left you look at its left face, and so on.
func _camera_cut() -> Vector3i:
	if level == null:
		return Vector3i.ZERO
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return Vector3i.ZERO
	var forward := -camera.global_basis.z
	# Straight down: the granite already lies under the grass, nothing has to go
	if forward.y < -0.9:
		return Vector3i.ZERO
	# Straight up: open the floor, so the underside of the field stays visible
	if forward.y > 0.9:
		return Vector3i(0, -1, 0)
	var centre := Vector3(level.size.x * 0.5, level.surface_y * 0.5, -level.size.z * 0.5)
	var dir := camera.global_position - centre
	if absf(dir.x) > absf(dir.z):
		return Vector3i(1 if dir.x > 0.0 else -1, 0, 0)
	return Vector3i(0, 0, 1 if dir.z > 0.0 else -1)

# True when this granite cell lies on the camera's side of the field and is left out
func _is_cut(p: Vector3i) -> bool:
	if _granite_cut.x > 0:
		return p.x >= level.size.x
	if _granite_cut.x < 0:
		return p.x < 0
	if _granite_cut.z > 0:
		return p.z < 0
	if _granite_cut.z < 0:
		return p.z >= level.size.z
	if _granite_cut.y < 0:
		return p.y < 0
	return false

# The granite is a shell of solid rock around the level data: it never lies inside the
# playfield, so the level itself stays exactly as big as before and nothing can dig it.
func _is_granite(p: Vector3i) -> bool:
	if level == null or level.in_bounds(p):
		return false
	if p.y < -granite_thickness or p.y > level.surface_y:
		return false
	if p.x < -granite_thickness or p.x >= level.size.x + granite_thickness:
		return false
	if p.z < -granite_thickness or p.z >= level.size.z + granite_thickness:
		return false
	return not _is_cut(p)

# ---- Forbidden blocks ----

# Rebuilds the red outlines only when the level says a forbidden flag changed
func _update_forbidden() -> void:
	if _forbidden_overlay == null or level == null:
		return
	if _forbidden_version == level.forbidden_version:
		return
	_forbidden_version = level.forbidden_version
	_rebuild_forbidden()

func _rebuild_forbidden() -> void:
	var cells := []
	for z in level.size.z:
		for y in level.size.y:
			for x in level.size.x:
				var cell := Vector3i(x, y, z)
				if level.get_cell(cell) != LevelData.Cell.EMPTY and level.is_forbidden(cell):
					cells.append(cell)
	_forbidden_overlay.mesh = _build_face_overlay(cells)
	_forbidden_overlay.visible = _forbidden_overlay.mesh != null

func rebuild() -> void:
	var surface_tools: Array[SurfaceTool] = []
	var counts: Array[int] = []
	for i in SURFACE_COUNT:
		var surface_tool := SurfaceTool.new()
		surface_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		surface_tools.append(surface_tool)
		counts.append(0)
	grass_cells.clear()
	_build_sky_light()

	for z in level.size.z:
		for y in level.size.y:
			for x in level.size.x:
				var p := Vector3i(x, y, z)
				if level.get_cell(p) == LevelData.Cell.EMPTY:
					continue
				# A switched-off layer is invisible: skip it completely, so the layer
				# behind it shows its own faces
				if _is_switched_off(p):
					continue
				var origin := Vector3(x, y, -z - 1)
				for face in FACES:
					var dir: Vector3i = face["dir"]
					var neighbour := p + dir
					if _is_block(neighbour):
						# A face between two solid cells can never be seen
						continue
					# Only the top of the surface row is grass
					var is_grass := dir == Vector3i(0, 1, 0) and y == level.surface_y
					var surface := SURFACE_GRASS if is_grass else SURFACE_DIRT
					var uvs: Array = _grass_uvs(p, face) if is_grass else []
					# A face that looks into a dug-out cell is a tunnel wall, floor or
					# ceiling, so it gets the mine texture
					if not is_grass and _touches_dug_cell(neighbour):
						surface = _mine_surface(dir)
						uvs = _mine_uvs(p, face, mine_wall_tile_blocks
							if surface == SURFACE_WALL else mine_floor_tile_blocks)
					_add_quad(surface_tools[surface], origin, face, 0.0, uvs,
						_face_light(p, dir))
					counts[surface] += 1
					if is_grass:
						grass_cells.append(p)

	# The granite shell around the playfield. Its top lies under the grass plain, so it is
	# never drawn; every other face that does not touch another block is.
	for z in range(-granite_thickness, level.size.z + granite_thickness):
		for y in range(-granite_thickness, level.surface_y + 1):
			for x in range(-granite_thickness, level.size.x + granite_thickness):
				var p := Vector3i(x, y, z)
				if not _is_granite(p):
					continue
				var origin := Vector3(x, y, -z - 1)
				for face in FACES:
					var dir: Vector3i = face["dir"]
					if dir == Vector3i(0, 1, 0):
						continue
					if _is_block(p + dir):
						continue
					_add_quad(surface_tools[SURFACE_GRANITE], origin, face, 0.0,
						_granite_uvs(p, face), _face_light(p, dir))
					counts[SURFACE_GRANITE] += 1

	# The flat rock face where the granite was cut away. It stands in for all the rock that
	# would otherwise show as a far wall with a horizon, so the underground view is stone
	# from edge to edge.
	counts[SURFACE_GRANITE] += _add_cross_section(surface_tools[SURFACE_GRANITE])

	var new_mesh := ArrayMesh.new()
	_materials.clear()
	for surface in SURFACE_COUNT:
		if counts[surface] == 0:
			continue
		var texture := _surface_texture(surface)
		if texture == null:
			texture = dirt_texture
		surface_tools[surface].set_material(_make_material(
			texture, SHADE_CEILING if surface == SURFACE_CEILING else SHADE_BOTTOM))
		surface_tools[surface].commit(new_mesh)
	mesh = new_mesh
	# A dig may have opened a tunnel into a room, so its wall has to show the doorway
	_refresh_room_walls()
	rebuilt.emit()

func _refresh_room_walls() -> void:
	if level == null:
		return
	for walls in _room_walls:
		if is_instance_valid(walls):
			walls.refresh(level)

# Cells outside the block, and cells in a switched-off layer, do not count as solid.
# So the outside of the block is drawn, and so is the surface that a hidden layer uncovers.
func _is_solid(p: Vector3i) -> bool:
	return level.get_cell(p) != LevelData.Cell.EMPTY and not _is_switched_off(p)

# Everything that hides a face: the level's own blocks and the granite around them
func _is_block(p: Vector3i) -> bool:
	return _is_solid(p) or _is_granite(p)

# A cell is switched off when it lies in one of the layers that were taken away,
# counted from any of the six faces. Note that the level z is the front layer at 0.
func _is_switched_off(p: Vector3i) -> bool:
	return p.z < _peeled[Face.FRONT] \
		or p.z >= level.size.z - _peeled[Face.BACK] \
		or p.x < _peeled[Face.LEFT] \
		or p.x >= level.size.x - _peeled[Face.RIGHT] \
		or p.y > level.surface_y - _peeled[Face.TOP] \
		or p.y < _peeled[Face.BOTTOM]

# Adds one quad of a cell face. `push` moves it along the face normal, which the outline
# uses to float just in front of the block. `uvs` overrides the usual 0..1 per face.
func _add_quad(st: SurfaceTool, origin: Vector3, face: Dictionary, push: float = 0.0,
		uvs: Array = [], light: float = 1.0) -> void:
	var corners: Array = face["corners"]
	var normal: Vector3 = face["normal"]
	var offset := normal * push
	var color := Color(light, light, light)
	for i in TRIANGLE_INDICES:
		var corner: Vector3 = corners[i]
		st.set_normal(normal)
		st.set_uv(uvs[i] if not uvs.is_empty() else UVS[i])
		st.set_color(color)
		st.add_vertex(origin + corner + offset)

# The grass texture is laid over the whole surface instead of once per block. With
# grass_tile_blocks = 2 the same texture covers 2 x 2 blocks, so the tufts become larger
# than one block and the field no longer repeats its pattern on every block. The UVs
# come from the world position, so the blocks stay seamless. World z is the negative of
# cell z, hence the flipped v: it runs the same way as the v of the plain around the
# level, so the texture continues without a mirror line at the edge.
func _grass_uvs(cell: Vector3i, face: Dictionary) -> Array:
	if grass_tile_blocks <= 0.0:
		return UVS
	var uvs := []
	for corner in face["corners"]:
		uvs.append(Vector2(
			(cell.x + corner.x) / grass_tile_blocks,
			(cell.z + 1.0 - corner.z) / grass_tile_blocks))
	return uvs

# ---- Mine textures on the dug-out tunnels ----

# True when the neighbouring cell is part of the level and was dug away. Only then does
# the face look into a tunnel; the open air above the field is not a mine.
func _touches_dug_cell(neighbour: Vector3i) -> bool:
	return level.in_bounds(neighbour) and level.get_cell(neighbour) == LevelData.Cell.EMPTY

# The top face of the block below a hole is the floor of the tunnel, the bottom face of
# the block above it is the ceiling, and every side face is a wall.
func _mine_surface(dir: Vector3i) -> int:
	if dir.y > 0:
		return SURFACE_FLOOR
	if dir.y < 0:
		return SURFACE_CEILING
	return SURFACE_WALL

# The mine textures repeat over the position of every corner, like the grass, so the
# wooden frames continue across the blocks instead of restarting on each one.
func _mine_uvs(cell: Vector3i, face: Dictionary, tile: float) -> Array:
	var dir: Vector3i = face["dir"]
	var uvs := []
	for corner in face["corners"]:
		var p := Vector3(cell.x + corner.x, cell.y + corner.y, cell.z + corner.z)
		var uv: Vector2
		if absi(dir.y) > 0:
			uv = Vector2(p.x, p.z)
		elif absi(dir.x) > 0:
			uv = Vector2(p.z, p.y)
		else:
			uv = Vector2(p.x, p.y)
		uvs.append(uv / tile)
	return uvs

# The granite is one continuous mass of rock, so its UVs come from the world position of
# every corner instead of from the block. Sides use the height as one axis and the top
# the two horizontal ones; the blocks then form one rock face without seams.
func _granite_uvs(cell: Vector3i, face: Dictionary) -> Array:
	var dir: Vector3i = face["dir"]
	var uvs := []
	for corner in face["corners"]:
		var p := Vector3(cell.x + corner.x, cell.y + corner.y, -cell.z - 1.0 + corner.z)
		var uv: Vector2
		if absi(dir.y) > 0:
			uv = Vector2(p.x, p.z)
		elif absi(dir.x) > 0:
			uv = Vector2(p.z, p.y)
		else:
			uv = Vector2(p.x, p.y)
		uvs.append(uv / granite_tile_blocks)
	return uvs

# The cross-section of the rock at the side the camera looks from: a flat U-shaped face in
# the cut plane, with a rectangular hole over the playfield itself. Its three (or, seen
# from below, four) strips fill the view around the field with stone. Because the face is
# exactly in the plane the granite blocks end at, its texture continues theirs without a
# seam and the view keeps the flat look of a 2D field.
func _add_cross_section(st: SurfaceTool) -> int:
	var hx0 := 0.0
	var hx1 := float(level.size.x)
	var hy0 := 0.0
	var hy1 := float(level.surface_y + 1)
	var hz0 := float(-level.size.z)
	var hz1 := 0.0
	var reach := float(maxi(level.size.x, maxi(level.size.y, level.size.z))) \
		* CROSS_SECTION_REACH
	var ox0 := hx0 - reach
	var ox1 := hx1 + reach
	var oy0 := hy0 - reach
	var oz0 := hz0 - reach
	var oz1 := hz1 + reach

	if _granite_cut.z != 0:
		# Front or back face: the plane hangs in world x/y at the near or far side.
		var normal := Vector3(0.0, 0.0, signf(float(_granite_cut.z)))
		var plane_z := hz1 + CROSS_SECTION_PUSH if _granite_cut.z > 0 \
			else hz0 - CROSS_SECTION_PUSH
		_cross_section_rect(st, normal, plane_z, ox0, hx0, oy0, hy1)
		_cross_section_rect(st, normal, plane_z, hx1, ox1, oy0, hy1)
		_cross_section_rect(st, normal, plane_z, hx0, hx1, oy0, hy0)
		return 3
	if _granite_cut.x != 0:
		# Left or right face: the plane hangs in world z/y.
		var normal := Vector3(signf(float(_granite_cut.x)), 0.0, 0.0)
		var plane_x := hx1 + CROSS_SECTION_PUSH if _granite_cut.x > 0 \
			else hx0 - CROSS_SECTION_PUSH
		_cross_section_rect(st, normal, plane_x, oz0, hz0, oy0, hy1)
		_cross_section_rect(st, normal, plane_x, hz1, oz1, oy0, hy1)
		_cross_section_rect(st, normal, plane_x, hz0, hz1, oy0, hy0)
		return 3
	if _granite_cut.y < 0:
		# Seen from below the cut is the floor: the plane is horizontal, with the hole of
		# the field and stone on all four sides of it.
		var normal := Vector3(0.0, -1.0, 0.0)
		var plane_y := hy0 - CROSS_SECTION_PUSH
		_cross_section_rect(st, normal, plane_y, ox0, hx0, oz0, oz1)
		_cross_section_rect(st, normal, plane_y, hx1, ox1, oz0, oz1)
		_cross_section_rect(st, normal, plane_y, hx0, hx1, oz0, hz0)
		_cross_section_rect(st, normal, plane_y, hx0, hx1, hz1, oz1)
		return 4
	return 0

# One rectangle of the cross-section, lying in a plane at `constant` and given by its two
# in-plane axes: (x, y) for a front or back face, (z, y) for a side face and (x, z) for the
# floor. The rectangle's winding is fixed up so its face looks along `normal`.
func _cross_section_rect(st: SurfaceTool, normal: Vector3, constant: float,
		a0: float, a1: float, b0: float, b1: float) -> void:
	var a: Vector3
	var b: Vector3
	var c: Vector3
	var d: Vector3
	if absf(normal.z) > 0.5:
		a = Vector3(a0, b0, constant)
		b = Vector3(a1, b0, constant)
		c = Vector3(a1, b1, constant)
		d = Vector3(a0, b1, constant)
	elif absf(normal.x) > 0.5:
		a = Vector3(constant, b0, a0)
		b = Vector3(constant, b0, a1)
		c = Vector3(constant, b1, a1)
		d = Vector3(constant, b1, a0)
	else:
		a = Vector3(a0, constant, b0)
		b = Vector3(a1, constant, b0)
		c = Vector3(a1, constant, b1)
		d = Vector3(a0, constant, b1)
	_cross_section_quad(st, a, b, c, d, normal)

# Adds the quad, turning its winding if needed. Godot treats a clockwise winding as the
# front of a face, so the corners of a face that looks along its normal have a cross
# product that points the other way. The block shader takes the brightness from the
# normal, and the granite faces are culled from behind.
func _cross_section_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3,
		d: Vector3, normal: Vector3) -> void:
	if (b - a).cross(c - a).dot(normal) > 0.0:
		var swap := b
		b = d
		d = swap
	for p in [a, b, c, a, c, d]:
		st.set_normal(normal)
		st.set_uv(_granite_uv_at(p, normal))
		# The rock face follows the same dimming with depth as the blocks around it
		var light := _depth_shade(maxi(0, level.surface_y - floori(p.y)))
		st.set_color(Color(light, light, light))
		st.add_vertex(p)

# The granite UV at a world position on a face with this normal, on the same scale as the
# blocks of the shell, so the texture of the cross-section continues theirs.
func _granite_uv_at(p: Vector3, normal: Vector3) -> Vector2:
	var uv: Vector2
	if absf(normal.y) > 0.5:
		uv = Vector2(p.x, p.z)
	elif absf(normal.x) > 0.5:
		uv = Vector2(p.z, p.y)
	else:
		uv = Vector2(p.x, p.y)
	return uv / granite_tile_blocks

# Called every frame by the day/night clock, the same signal the backdrop follows.
# sun_angle is not used here: the blocks get their brightness from the shader, not the sun.
func set_cycle(night_amount: float, _sun_angle: float) -> void:
	_tint = Color.WHITE.lerp(night_tint, clampf(night_amount, 0.0, 1.0))
	for material in _materials:
		material.set_shader_parameter("tint", _tint)
	# The room walls are unshaded too, so they follow the same day/night colour
	var room_tint := _room_tint()
	for walls in _room_walls:
		if is_instance_valid(walls):
			walls.set_tint(room_tint)
	for prop in _room_props:
		if is_instance_valid(prop):
			prop.set_tint(room_tint)

# ---- Daylight ----

# Fills the per-cell daylight. Every open cell at or above the grass row starts at full
# sky light; the light then walks down and sideways through open cells, fading per step.
# Only cells that are really empty take part: the layers that were switched off for the
# view are still ground in the level, so daylight does not pour in through the cut face.
# Solid cells stay 0, so a face reads the light of the open cell in front of it.
func _build_sky_light() -> void:
	_sky_size = level.size
	_sky_light.resize(_sky_size.x * _sky_size.y * _sky_size.z)
	_sky_light.fill(0.0)
	var queue := PackedInt32Array()
	for z in _sky_size.z:
		for x in _sky_size.x:
			for y in range(level.surface_y, _sky_size.y):
				var p := Vector3i(x, y, z)
				if not _light_open(p):
					continue
				var index := _light_index(p)
				_sky_light[index] = 1.0
				queue.append(index)
	var head := 0
	while head < queue.size():
		var index := queue[head]
		head += 1
		var p := _light_cell(index)
		for dir in LIGHT_STEPS:
			var n := p + dir
			if not level.in_bounds(n) or not _light_open(n):
				continue
			var value := _sky_light[index] \
				* (SKY_LIGHT_DOWN if dir.y < 0 else SKY_LIGHT_SIDE)
			var ni := _light_index(n)
			if value > _sky_light[ni]:
				_sky_light[ni] = value
				queue.append(ni)

# Daylight only travels through cells that were really dug away
func _light_open(p: Vector3i) -> bool:
	return level.get_cell(p) == LevelData.Cell.EMPTY

func _light_index(p: Vector3i) -> int:
	return p.x + _sky_size.x * (p.y + _sky_size.y * p.z)

func _light_cell(index: int) -> Vector3i:
	var plane := _sky_size.x * _sky_size.y
	var z := index / plane
	var rest := index % plane
	var y := rest / _sky_size.x
	var x := rest % _sky_size.x
	return Vector3i(x, y, z)

func _sky_light_at(p: Vector3i) -> float:
	if not level.in_bounds(p):
		return 0.0
	return _sky_light[_light_index(p)]

# Brightness of a block face: the base dim for its depth, lifted by the daylight in the
# open cell in front of it. The grass row stays at full brightness, so the field still
# meets the plain without a seam.
func _face_light(cell: Vector3i, dir: Vector3i) -> float:
	var open := cell + dir
	var ambient := _depth_shade(maxi(0, level.surface_y - open.y))
	return ambient + (1.0 - ambient) * _sky_light_at(open)

func _depth_shade(depth: int) -> float:
	return lerpf(1.0, DIM_SHADE, clampf(float(depth) / DIM_ROWS, 0.0, 1.0))

# The texture that belongs to a mesh surface
func _surface_texture(surface: int) -> Texture2D:
	match surface:
		SURFACE_GRANITE: return granite_texture
		SURFACE_GRASS: return grass_texture
		SURFACE_WALL: return wall_texture
		SURFACE_FLOOR: return floor_texture
		SURFACE_CEILING: return ceiling_texture
	return dirt_texture

# The block materials share one shader: the texture, the face brightness and the tint are
# settings of the material. The ceiling passes a brighter bottom shade so a tunnel does
# not turn black overhead.
func _make_material(texture: Texture2D, bottom_shade: float = SHADE_BOTTOM) -> ShaderMaterial:
	if texture == null:
		push_error("LevelView3D: assign the grass, dirt and granite textures in the Inspector.")
	if _shader == null:
		_shader = Shader.new()
		_shader.code = BLOCK_SHADER_CODE
	var material := ShaderMaterial.new()
	material.shader = _shader
	material.set_shader_parameter("albedo_texture", texture)
	material.set_shader_parameter("shade_front", SHADE_FRONT)
	material.set_shader_parameter("shade_side", SHADE_SIDE)
	material.set_shader_parameter("shade_back", SHADE_BACK)
	material.set_shader_parameter("shade_top", SHADE_TOP)
	material.set_shader_parameter("shade_bottom", bottom_shade)
	material.set_shader_parameter("tint", _tint)
	_materials.append(material)
	return material
