class_name RoomWalls
extends Node3D

# Textured walls inside a placed room. The long sides of the footprint get the long wall
# texture and the short sides the short one, so a 2 x 4 storage room shows four different
# walls and a quarter turn swaps which pair is which.
#
# The walls are built per block, so a dug-out entrance leaves a hole instead of a painted
# wall over the opening: a wall block whose outside neighbour is empty is simply left out.
# The texture coordinates still run over the whole wall, so the remaining pieces line up
# and the artwork does not repeat.
#
# The planes face into the room and are only visible from that side. That keeps the wall
# nearest to the camera out of the way: looking into the room from any side, you see the
# far walls and the near one drops away. The walls are visual only; the ant walks through.

# Small gap to the terrain faces around the room, so the two do not flicker
const WALL_INSET := 0.01

var _materials: Array[StandardMaterial3D] = []
var _cell_min := Vector3i.ZERO
var _size := Vector3i.ONE
var _long_texture: Texture2D = null
var _short_texture: Texture2D = null
var _tint := Color.WHITE

# Builds the four walls for the room with its bottom-min corner at cell_min. `level` is
# used to find the openings: an empty cell just outside a wall block means an entrance.
func show_room(cell_min: Vector3i, size: Vector3i,
		long_texture: Texture2D, short_texture: Texture2D, level: LevelData = null) -> void:
	_cell_min = cell_min
	_size = size
	_long_texture = long_texture
	_short_texture = short_texture
	_build(level)

# Rebuilds the walls after the terrain changed, so a new tunnel opens the wall it enters
func refresh(level: LevelData) -> void:
	_build(level)

func _build(level: LevelData) -> void:
	for child in get_children():
		child.queue_free()
	_materials.clear()
	if _size.x <= 0 or _size.y <= 0 or _size.z <= 0:
		return
	if _long_texture == null and _short_texture == null:
		return
	# If only one texture was given, use it for both pairs
	if _long_texture == null:
		_long_texture = _short_texture
	if _short_texture == null:
		_short_texture = _long_texture

	# World z runs the other way than the level z
	var x0 := float(_cell_min.x)
	var x1 := x0 + float(_size.x)
	var y0 := float(_cell_min.y)
	var z0 := -float(_cell_min.z + _size.z)
	var z1 := -float(_cell_min.z)
	var height := float(_size.y)

	# The walls along z use the long texture when the room is deeper than it is wide
	var x_walls_long := _size.z >= _size.x
	var long_tool := SurfaceTool.new()
	long_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var short_tool := SurfaceTool.new()
	short_tool.begin(Mesh.PRIMITIVE_TRIANGLES)

	# x = x0, facing +x: from inside the texture runs from z1 to z0
	_add_wall(long_tool if x_walls_long else short_tool,
		Vector3(x0 + WALL_INSET, y0, z1), Vector3(0.0, 0.0, -float(_size.z)),
		height, _size.z, level, Wall.X_MIN)
	# x = x1, facing -x
	_add_wall(long_tool if x_walls_long else short_tool,
		Vector3(x1 - WALL_INSET, y0, z0), Vector3(0.0, 0.0, float(_size.z)),
		height, _size.z, level, Wall.X_MAX)
	# z = z0, facing +z
	_add_wall(short_tool if x_walls_long else long_tool,
		Vector3(x0, y0, z0 + WALL_INSET), Vector3(float(_size.x), 0.0, 0.0),
		height, _size.x, level, Wall.Z_FAR)
	# z = z1, facing -z
	_add_wall(short_tool if x_walls_long else long_tool,
		Vector3(x1, y0, z1 - WALL_INSET), Vector3(-float(_size.x), 0.0, 0.0),
		height, _size.x, level, Wall.Z_NEAR)

	_add_mesh(long_tool, _long_texture)
	_add_mesh(short_tool, _short_texture)

enum Wall { Z_NEAR, Z_FAR, X_MIN, X_MAX }

# One wall as a grid of block-sized quads. A quad is skipped when the terrain block just
# outside it was dug away, which is where a tunnel enters the room.
func _add_wall(st: SurfaceTool, start: Vector3, along: Vector3, height: float,
		length: int, level: LevelData, wall: Wall) -> void:
	if length <= 0:
		return
	var rows := _size.y
	if rows <= 0:
		return
	var step := along / float(length)
	var row := Vector3(0.0, height / float(rows), 0.0)
	for i in length:
		for j in rows:
			if _is_open_outside(level, wall, i, j):
				continue
			# v counts from the top of the texture down, like the block faces
			var v_top := 1.0 - float(j + 1) / float(rows)
			_add_quad(st, start + step * float(i) + row * float(j), step, row,
				float(i) / float(length), v_top,
				1.0 / float(length), 1.0 / float(rows))

# True when the level cell directly outside this wall block is dug out. Out of bounds
# counts as closed: the edge of the field still shows a wall.
func _is_open_outside(level: LevelData, wall: Wall, i: int, j: int) -> bool:
	if level == null:
		return false
	var outside := Vector3i.ZERO
	match wall:
		Wall.X_MIN:
			outside = Vector3i(_cell_min.x - 1, _cell_min.y + j, _cell_min.z + i)
		Wall.X_MAX:
			outside = Vector3i(_cell_min.x + _size.x, _cell_min.y + j,
				_cell_min.z + _size.z - 1 - i)
		Wall.Z_FAR:
			outside = Vector3i(_cell_min.x + i, _cell_min.y + j,
				_cell_min.z + _size.z)
		Wall.Z_NEAR:
			outside = Vector3i(_cell_min.x + _size.x - 1 - i, _cell_min.y + j,
				_cell_min.z - 1)
	if not level.in_bounds(outside):
		return false
	return level.get_cell(outside) == LevelData.Cell.EMPTY

# One block quad. The corner order and UVs match the block faces, so the texture stands
# upright and the front face looks into the room.
func _add_quad(st: SurfaceTool, start: Vector3, along: Vector3, up: Vector3,
		u: float, v: float, du: float, dv: float) -> void:
	var corners := [start, start + up, start + along + up, start + along]
	var uvs := [Vector2(u, v + dv), Vector2(u, v), Vector2(u + du, v),
		Vector2(u + du, v + dv)]
	var normal := along.cross(up).normalized()
	for index in [0, 1, 2, 0, 2, 3]:
		st.set_normal(normal)
		st.set_uv(uvs[index])
		st.add_vertex(corners[index])

func _add_mesh(st: SurfaceTool, texture: Texture2D) -> void:
	if texture == null:
		return
	var mesh := st.commit()
	if mesh == null:
		return
	var instance := MeshInstance3D.new()
	instance.name = "Wall"
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The blocks are unshaded too; underground there is no light for a shaded surface
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_BACK
	material.albedo_texture = texture
	material.albedo_color = _tint
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	instance.material_override = material
	_materials.append(material)
	add_child(instance)

# Follows the day/night tint of the terrain, so the walls do not keep glowing at night
func set_tint(tint: Color) -> void:
	_tint = tint
	for material in _materials:
		material.albedo_color = tint
