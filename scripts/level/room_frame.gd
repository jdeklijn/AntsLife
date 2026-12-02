class_name RoomFrame
extends Node3D

# Wooden support frame around a placed room: a pillar in every corner and along the
# sides (spaced at most two blocks), top beams between them and a cross beam wherever two
# opposite pillars face each other. The models are visual only, so the ant can walk past
# them. There are no floor beams.
#
# The GLB models are one block high / one block long by default. A pillar is stretched to
# the room height and a beam to the length of its segment, so the frame always fits the
# room that was placed.

const PILLAR_SCENE := preload("res://assets/ui/levels/rooms/images/3D-wooden-support-pillar.glb")
const BEAM_SCENE := preload("res://assets/ui/levels/rooms/images/3D-wooden-support-beam.glb")

# One beam covers at most this many blocks; longer sides get an extra pillar in between
const MAX_SPAN := 2.0
# Space between the top beam and the ceiling of the room
const TOP_GAP := 0.01

var _pillar_box := AABB()
var _beam_box := AABB()

func _ready() -> void:
	_pillar_box = _measure(PILLAR_SCENE)
	_beam_box = _measure(BEAM_SCENE)

# Builds the frame for the room with its bottom-min corner at cell_min
func show_room(cell_min: Vector3i, size: Vector3i) -> void:
	for child in get_children():
		child.queue_free()
	if _pillar_box.size.y <= 0.0 or _beam_box.size.x <= 0.0:
		return
	var x0 := float(cell_min.x)
	var x1 := x0 + float(size.x)
	# World z runs the other way than the level z
	var z0 := -float(cell_min.z + size.z)
	var z1 := -float(cell_min.z)
	var floor_y := float(cell_min.y)
	var top_y := floor_y + float(size.y)
	var beam_y := top_y - _beam_box.size.y * 0.5 - TOP_GAP

	var xs := _axis_points(x0, x1, size.x)
	var zs := _axis_points(z0, z1, size.z)

	for i in xs.size():
		for j in zs.size():
			# Only the points on the edge of the footprint get a pillar; the middle stays
			# open. Corners are part of both edges naturally.
			if i == 0 or i == xs.size() - 1 or j == 0 or j == zs.size() - 1:
				_add_pillar(xs[i], zs[j], floor_y, size.y)

	# Beams along the two long sides, between the pillars
	for j in zs.size() - 1:
		_add_beam(Vector2(x0, zs[j]), Vector2(x0, zs[j + 1]), beam_y)
		_add_beam(Vector2(x1, zs[j]), Vector2(x1, zs[j + 1]), beam_y)
	# Beams along the two short sides
	for i in xs.size() - 1:
		_add_beam(Vector2(xs[i], z0), Vector2(xs[i + 1], z0), beam_y)
		_add_beam(Vector2(xs[i], z1), Vector2(xs[i + 1], z1), beam_y)
	# Cross beams between opposite pillars, so the top is tied together
	for j in range(1, zs.size() - 1):
		_add_beam(Vector2(x0, zs[j]), Vector2(x1, zs[j]), beam_y)
	for i in range(1, xs.size() - 1):
		_add_beam(Vector2(xs[i], z0), Vector2(xs[i], z1), beam_y)

# Evenly spaced points from a to b, with at most MAX_SPAN between two of them
func _axis_points(a: float, b: float, blocks: int) -> Array[float]:
	var parts := maxi(ceili(float(blocks) / MAX_SPAN), 1)
	var points: Array[float] = []
	for i in parts + 1:
		points.append(lerpf(a, b, float(i) / float(parts)))
	return points

func _add_pillar(x: float, z: float, floor_y: float, room_height: int) -> void:
	var post := PILLAR_SCENE.instantiate() as Node3D
	var stretch := float(room_height) / _pillar_box.size.y
	post.scale = Vector3(1.0, stretch, 1.0)
	post.position = Vector3(x, floor_y - _pillar_box.position.y * stretch, z)
	post.name = "Pillar"
	add_child(post)

func _add_beam(a: Vector2, b: Vector2, y: float) -> void:
	var beam := BEAM_SCENE.instantiate() as Node3D
	var d := b - a
	if d.length_squared() < 0.0001:
		beam.free()
		return
	beam.scale = Vector3(d.length() / _beam_box.size.x, 1.0, 1.0)
	var mid := (a + b) * 0.5
	beam.position = Vector3(mid.x, y, mid.y)
	# The beam model runs along local x; a side along z needs a quarter turn
	if absf(d.y) > absf(d.x):
		beam.rotation.y = PI * 0.5
	beam.name = "Beam"
	add_child(beam)

# Combined local bounds of every mesh in an imported scene, without adding it to the tree
func _measure(scene: PackedScene) -> AABB:
	var root := scene.instantiate()
	var box := _mesh_aabb(root, Transform3D.IDENTITY)
	root.free()
	return box

func _mesh_aabb(node: Node, parent: Transform3D) -> AABB:
	var here := parent
	if node is Node3D:
		here = parent * (node as Node3D).transform
	var out := AABB()
	var found := false
	if node is MeshInstance3D:
		var mesh := (node as MeshInstance3D).get_aabb()
		out = here * mesh
		found = true
	for child in node.get_children():
		var box := _mesh_aabb(child, here)
		if box.size == Vector3.ZERO:
			continue
		out = box if not found else out.merge(box)
		found = true
	return out
