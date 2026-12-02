class_name RoomProp
extends Node3D

# A 3D prop that stands on the floor of a room, against one of its walls. The Blockbench
# model is placed by its measured bounds, so the model does not have to be centred on its
# own origin. The prop is stored in the room entry as a small dictionary: which wall and
# which bay along that wall, so the player chooses where it stands and can add more later.
#
# The materials are copied per instance, so the day/night tint of this room does not
# change the imported model or another prop.

# Gap between the wall and the back of the prop, so it clears the frame pillars
const WALL_INSET := 0.31
# The rack is two blocks wide and about half a block deep, as measured from the model
const RACK_WIDTH := 2.0
const RACK_DEPTH := 0.5
const RACK_HEIGHT := 1.75

# The four walls of a room. Z_NEAR is the side with the largest world z (the side the
# starting camera looks at); X_MIN and X_MAX are the left and right walls.
enum Wall { Z_NEAR = 0, Z_FAR = 1, X_MIN = 2, X_MAX = 3 }

var _materials: Array[BaseMaterial3D] = []

# The length of a wall in blocks, measured along the wall
static func wall_length(room_size: Vector3i, wall: int) -> int:
	if wall == Wall.Z_NEAR or wall == Wall.Z_FAR:
		return room_size.x
	return room_size.z

# The bay nearest to a world point, snapped to the two-block slots the frame makes. The
# wall closest to the point wins, so the player can point at any side of the room.
static func slot_at(cell_min: Vector3i, room_size: Vector3i, point: Vector3) -> Dictionary:
	var z_near := -float(cell_min.z)
	var z_far := -float(cell_min.z + room_size.z)
	var x_min := float(cell_min.x)
	var x_max := float(cell_min.x + room_size.x)
	var distances := [
		absf(point.z - z_near),
		absf(point.z - z_far),
		absf(point.x - x_min),
		absf(point.x - x_max),
	]
	var wall := 0
	for i in range(1, distances.size()):
		if distances[i] < distances[wall]:
			wall = i
	var length := wall_length(room_size, wall)
	var offset := 0
	if wall == Wall.Z_NEAR or wall == Wall.Z_FAR:
		offset = floori((point.x - x_min) / 2.0) * 2
	else:
		# Level z grows as world z shrinks, and the wall starts at cell_min.z
		offset = floori((-point.z - float(cell_min.z)) / 2.0) * 2
	offset = clampi(offset, 0, maxi(length - 2, 0))
	return {"type": "rack", "wall": wall, "offset": offset}

# World-space box of the prop's footprint, used for the ghost and for overlap checks
static func slot_aabb(cell_min: Vector3i, room_size: Vector3i, prop: Dictionary) -> AABB:
	var wall := int(prop.get("wall", Wall.Z_FAR))
	var offset := int(prop.get("offset", 0))
	var floor_y := float(cell_min.y)
	match wall:
		Wall.Z_NEAR:
			var z := -float(cell_min.z)
			return AABB(Vector3(cell_min.x + offset, floor_y, z - RACK_DEPTH),
				Vector3(RACK_WIDTH, RACK_HEIGHT, RACK_DEPTH))
		Wall.X_MIN:
			var x := float(cell_min.x)
			var z0 := -float(cell_min.z + offset + 2)
			return AABB(Vector3(x, floor_y, z0),
				Vector3(RACK_DEPTH, RACK_HEIGHT, RACK_WIDTH))
		Wall.X_MAX:
			var x := float(cell_min.x + room_size.x) - RACK_DEPTH
			var z0 := -float(cell_min.z + offset + 2)
			return AABB(Vector3(x, floor_y, z0),
				Vector3(RACK_DEPTH, RACK_HEIGHT, RACK_WIDTH))
		_:
			var z := -float(cell_min.z + room_size.z)
			return AABB(Vector3(cell_min.x + offset, floor_y, z),
				Vector3(RACK_WIDTH, RACK_HEIGHT, RACK_DEPTH))

# Builds the prop in the room with its bottom-min corner at cell_min
func show_prop(scene: PackedScene, cell_min: Vector3i, room_size: Vector3i,
		prop: Dictionary) -> void:
	for child in get_children():
		child.queue_free()
	_materials.clear()
	if scene == null:
		return
	var model := scene.instantiate() as Node3D
	if model == null:
		return
	add_child(model)

	var wall := int(prop.get("wall", Wall.Z_FAR))
	# The model opens toward +x by default; turn it so the open side faces into the room
	match wall:
		Wall.Z_NEAR:
			model.rotation.y = PI * 0.5
		Wall.Z_FAR:
			model.rotation.y = -PI * 0.5
		Wall.X_MIN:
			model.rotation.y = 0.0
		Wall.X_MAX:
			model.rotation.y = PI
	var box := _aabb(model, Transform3D.IDENTITY)
	var floor_y := float(cell_min.y)
	var slot := slot_aabb(cell_min, room_size, prop)
	var position := Vector3.ZERO
	position.y = floor_y - box.position.y
	match wall:
		Wall.Z_NEAR:
			position.z = slot.end.z - WALL_INSET - box.end.z
			position.x = slot.get_center().x - box.get_center().x
		Wall.X_MIN:
			position.x = slot.position.x + WALL_INSET - box.position.x
			position.z = slot.get_center().z - box.get_center().z
		Wall.X_MAX:
			position.x = slot.end.x - WALL_INSET - box.end.x
			position.z = slot.get_center().z - box.get_center().z
		_:
			position.z = slot.position.z + WALL_INSET - box.position.z
			position.x = slot.get_center().x - box.get_center().x
	model.position = position
	_collect_materials(model)

# Follows the day/night tint of the terrain and the room walls
func set_tint(tint: Color) -> void:
	for material in _materials:
		material.albedo_color = tint

func _collect_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var instance := node as MeshInstance3D
		if instance.mesh != null:
			for surface in instance.mesh.get_surface_count():
				var material := instance.get_active_material(surface)
				if material is BaseMaterial3D:
					var copy := (material as BaseMaterial3D).duplicate() as BaseMaterial3D
					# Like the blocks and the room walls: underground there is no light to
					# shade the model with, so it takes its brightness from the day tint.
					copy.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
					instance.set_surface_override_material(surface, copy)
					_materials.append(copy)
	for child in node.get_children():
		_collect_materials(child)

func _aabb(node: Node, parent: Transform3D) -> AABB:
	var here := parent
	if node is Node3D:
		here = parent * (node as Node3D).transform
	var out := AABB()
	var found := false
	if node is MeshInstance3D:
		out = here * (node as MeshInstance3D).get_aabb()
		found = true
	for child in node.get_children():
		var child_box := _aabb(child, here)
		if child_box.size == Vector3.ZERO:
			continue
		out = child_box if not found else out.merge(child_box)
		found = true
	return out
