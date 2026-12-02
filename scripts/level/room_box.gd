class_name RoomBox
extends Node3D

# A translucent box with bright edges around the volume of a room. The room tool uses it
# twice: as the ghost that follows the mouse while the player drags a room in, and as the
# marker that stays in the field after the room is placed.
#
# The node sits in the middle of the room volume; every cell is one unit, so the box is
# exactly the size the room takes up in the level.

const EDGE_WIDTH := 0.03

var _size := Vector3i.ONE
var _fill: MeshInstance3D
var _fill_material: StandardMaterial3D
var _edges: Array[MeshInstance3D] = []
var _edge_material: StandardMaterial3D

func _ready() -> void:
	_build()

func _build() -> void:
	_fill = MeshInstance3D.new()
	_fill.name = "Fill"
	_fill.mesh = BoxMesh.new()
	_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fill_material = StandardMaterial3D.new()
	_fill_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fill_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fill_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_fill_material.albedo_color = Color(1.0, 1.0, 1.0, 0.2)
	_fill.material_override = _fill_material
	add_child(_fill)

	_edge_material = StandardMaterial3D.new()
	_edge_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_edge_material.albedo_color = Color.WHITE
	for i in 12:
		var edge := MeshInstance3D.new()
		edge.name = "Edge%d" % i
		edge.mesh = BoxMesh.new()
		edge.material_override = _edge_material
		edge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(edge)
		_edges.append(edge)

# The ghost is drawn over the terrain, so a red box that is still buried in the ground is
# visible too and the player can see why the room does not fit.
func set_xray(enabled: bool) -> void:
	if _fill_material != null:
		_fill_material.no_depth_test = enabled
	if _edge_material != null:
		_edge_material.no_depth_test = enabled

# Places and sizes the box around the cells cell_min .. cell_min + room_size - 1
func show_room(cell_min: Vector3i, room_size: Vector3i, fill: Color, line: Color) -> void:
	if _fill == null:
		_build()
	_size = room_size
	position = Vector3(
		cell_min.x + room_size.x * 0.5,
		cell_min.y + room_size.y * 0.5,
		-(cell_min.z + room_size.z * 0.5))
	(_fill.mesh as BoxMesh).size = Vector3(room_size.x, room_size.y, room_size.z)
	_fill_material.albedo_color = fill
	_edge_material.albedo_color = line
	_layout_edges()
	visible = true

func _layout_edges() -> void:
	var half := Vector3(_size.x, _size.y, _size.z) * 0.5
	var t := EDGE_WIDTH
	var index := 0
	# Four edges along x, four along y, four along z
	for y in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			_place_edge(index, Vector3(0.0, y * half.y, z * half.z),
				Vector3(_size.x, t, t))
			index += 1
	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			_place_edge(index, Vector3(x * half.x, 0.0, z * half.z),
				Vector3(t, _size.y, t))
			index += 1
	for x in [-1.0, 1.0]:
		for y in [-1.0, 1.0]:
			_place_edge(index, Vector3(x * half.x, y * half.y, 0.0),
				Vector3(t, t, _size.z))
			index += 1

func _place_edge(index: int, at: Vector3, box_size: Vector3) -> void:
	var edge := _edges[index]
	(edge.mesh as BoxMesh).size = box_size
	edge.position = at
