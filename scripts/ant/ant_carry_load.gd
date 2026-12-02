class_name AntCarryLoad
extends Node3D

# The clump of sand an ant carries in its mandibles while it walks a load to the dump
# pile. It is a handful of overlapping lumps instead of one ball, so it reads as loose
# dirt. The ant shows and hides it; it starts hidden.

const SAND_COLOR := Color(0.76, 0.60, 0.36)

# Lumps that make up the clump: an offset in units of load_radius, and a size factor
const LUMPS := [
	{ "offset": Vector3(0.0, 0.0, 0.0), "scale": 1.0 },
	{ "offset": Vector3(0.62, 0.18, 0.22), "scale": 0.72 },
	{ "offset": Vector3(-0.58, 0.10, -0.18), "scale": 0.66 },
	{ "offset": Vector3(0.08, 0.52, -0.20), "scale": 0.60 },
	{ "offset": Vector3(-0.16, -0.30, 0.48), "scale": 0.56 },
]

# Size of the biggest lump. The ant's body is about half a block long, so this is a
# mouthful that stays clear of the ground and of the legs.
@export var load_radius: float = 0.048
@export var color: Color = SAND_COLOR

func _ready() -> void:
	visible = false
	_build()

func _build() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	material.metallic_specular = 0.1
	for lump in LUMPS:
		var mesh := SphereMesh.new()
		mesh.radius = load_radius * float(lump["scale"])
		mesh.height = mesh.radius * 2.0
		mesh.radial_segments = 8
		mesh.rings = 4
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.material_override = material
		instance.position = Vector3(lump["offset"]) * load_radius
		# Squash it a little, so it sits like a pile instead of a floating ball
		instance.scale = Vector3(1.0, 0.85, 1.0)
		add_child(instance)
