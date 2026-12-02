extends Node3D

# Sky and endless ground around the level. The ground lies exactly at the top of the
# grass, so the plain continues the grass surface and the horizon stays in line with
# the grass/soil border.
#
# Nothing here has to turn with the camera: a sky is drawn at infinity, and a horizontal
# ground keeps the same horizon height however the camera orbits around the level.

# The ground and the level share the calmest grass texture, so the plain continues the
# grass on top of the blocks without a pattern that starts to shimmer at a distance.
const DEFAULT_GRASS := preload("res://assets/world/textures/grass_b.png")
const DEFAULT_GRANITE := preload("res://assets/world/textures/granite.png")

# Height of the grass surface. Negative means: read it from the level.
# Set it to the level's surface_y for a plain at the grass/soil border instead.
@export var surface_height: float = -1.0
@export var ground_size: float = 1000.0
@export var ground_texture: Texture2D = DEFAULT_GRASS
# How often the ground texture repeats per world unit. 0.5 makes one grass texture
# cover 2 x 2 blocks, the same size as the grass on top of the level, so the plain and
# the level line up at their edge.
@export var ground_tiles_per_unit: float = 0.5
@export var ground_tint: Color = Color(1.0, 1.0, 1.0)
# What stays of the plain where it hides the field from the camera: 0.05 = 95% see-through
@export_range(0.0, 1.0, 0.01) var window_alpha: float = 0.05

@export_group("Sky")
@export var sky_top_color: Color = Color(0.36, 0.58, 0.88)
@export var sky_horizon_color: Color = Color(0.78, 0.87, 0.95)
# Below the horizon the sky hemisphere is painted as rock, so a view from under the plain
# shows stone instead of more sky
@export var underground_horizon_color: Color = Color(0.20, 0.21, 0.25)
@export var underground_bottom_color: Color = Color(0.06, 0.06, 0.08)
@export var ambient_energy: float = 0.8
@export var fog_density: float = 0.002
# Fog in granite colours, so the distance never turns back into sky blue (which is what
# you would see underground)
@export var fog_color: Color = Color(0.21, 0.22, 0.26)

@export_group("Night")
# The same colours, but for the night. set_night_amount() blends between the day value
# above and the night value here: 0 = day, 1 = night.
@export var night_sky_top_color: Color = Color(0.03, 0.05, 0.13)
@export var night_sky_horizon_color: Color = Color(0.10, 0.13, 0.26)
@export var night_ambient_energy: float = 0.30
@export var night_fog_color: Color = Color(0.05, 0.06, 0.10)
@export var night_fog_density: float = 0.003
@export var night_ground_tint: Color = Color(0.35, 0.40, 0.55)
@export var night_ceiling_tint: Color = Color(0.32, 0.34, 0.40)
# Lights that are a sibling of the backdrop are dimmed too
@export var night_light_energy: float = 0.15
@export var night_light_color: Color = Color(0.55, 0.65, 1.0)

@export_group("Sun")
# The DirectionalLight3D beside the backdrop is the sun: set_cycle() turns it in an arc
@export var sun_follows_cycle: bool = true
# Height of the sun at noon, in degrees above the horizon
@export_range(10.0, 89.0) var sun_max_elevation: float = 65.0
# Turns the whole arc around the level, in degrees. 90 = sunrise at +X, noon at +Z
@export var sun_azimuth_offset: float = 90.0
# Colour of the sun when it hangs low, at sunrise and sunset
@export var sun_sunset_color: Color = Color(1.0, 0.52, 0.22)
# How low the sun must hang before it is fully orange (in sun height, 1 = noon)
@export_range(0.05, 0.8) var sun_glow_height: float = 0.35
# The sun is weaker near the horizon, so sunrise and sunset stay soft
@export_range(0.0, 1.0) var sun_horizon_energy: float = 0.55
# The horizon of the sky turns orange along with the low sun
@export var sunset_sky_horizon_color: Color = Color(0.98, 0.62, 0.34)

@export_group("Underground")
# Granite roof under the grass. It is only drawn from below, so above ground you never
# see it, but under ground it hides the sky and reads as the underside of the rock.
@export var rock_texture: Texture2D = DEFAULT_GRANITE
@export var ceiling_tint: Color = Color(0.92, 0.93, 0.98)
# How far the rock roof sits below the grass surface
@export var ceiling_offset: float = 0.05

# Rock around the field itself is drawn by the level view: one flat cross-section in the
# cut plane, so the underground stays a 2D field instead of a cavern with a horizon.
# The plain above it is a plane: it hides the side of the field from a camera above the
# surface, and the roof below it hides the sky from a camera under the surface. Both stay
# in place; only the part of the plain that stands between the camera and the field turns
# see-through, so the field reads as a window from either side.

# The plain is drawn with this shader instead of a plain material: where the line of sight
# through a pixel runs on into the level, the plain fades to window_alpha, so the side of
# the field under it stays visible. The rest of the plain is untouched.
const GROUND_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_back;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic;
uniform vec4 tint : source_color = vec4(1.0);
// The block the level occupies: x0, y0, z0 and x1, y1, z1
uniform vec3 level_min = vec3(0.0);
uniform vec3 level_max = vec3(0.0);
// Where the camera is. Godot gives this only to shaders that know it, so it is handed in.
uniform vec3 camera_pos = vec3(0.0);
// What stays of the plain over that window: 0.05 = 95% see-through
uniform float window_alpha = 0.05;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// True when the line of sight through this point runs into the level. The ray starts a
// hair past the point, on the far side of the plain, and must enter the box from outside.
bool sees_level(vec3 point) {
	vec3 ray = point - camera_pos;
	vec3 start = point + normalize(ray) * 0.001;
	vec3 dir = ray + vec3(1e-6);
	vec3 a = (level_min - start) / dir;
	vec3 b = (level_max - start) / dir;
	vec3 enter_at = min(a, b);
	vec3 leave_at = max(a, b);
	float enter = max(max(enter_at.x, enter_at.y), enter_at.z);
	float leave = min(min(leave_at.x, leave_at.y), leave_at.z);
	return enter > 0.0 && leave > enter;
}

void fragment() {
	ALBEDO = texture(albedo_texture, UV).rgb * tint.rgb;
	ALPHA = 1.0;
	if (any(greaterThan(level_max, level_min)) && sees_level(world_pos)) {
		ALPHA = window_alpha;
	}
}
"""

var _environment: Environment
var _sky_material: ProceduralSkyMaterial
var _ground_material: ShaderMaterial
var _ground_shader: Shader
# The plain and the rock roof are each only visible from one side. Keep both, so they
# can be switched off as soon as the camera is on the other side.
var _ground: MeshInstance3D
var _ceiling_material: StandardMaterial3D
var _ceiling: MeshInstance3D
var _surface: float = 0.0
var _level: LevelData
# How many front layers the plain covered when it was last built
var _ground_hidden: int = 0
var _lights: Array[Dictionary] = []
var _sun: DirectionalLight3D
var _sun_day_color: Color = Color(1.0, 1.0, 1.0)
var _sun_day_energy: float = 1.0

func _ready() -> void:
	_level = LevelData.find_sibling(self)
	var height := _surface_height()
	_surface = height
	_build_environment()
	_build_ground(height)
	_build_ceiling(height)
	_collect_lights()

# Above the grass the plain is visible and the rock roof is not; below it is the other way
# round. Hide the one that cannot be seen from where the camera is.
func _process(_delta: float) -> void:
	_follow_hidden_front()
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var above := camera.global_position.y >= _surface
	if _ground != null:
		_ground.visible = above
	if _ceiling != null:
		_ceiling.visible = not above
	if above and _ground_material != null:
		_ground_material.set_shader_parameter("camera_pos", camera.global_position)

# The plain covers the hidden front layers. When the player switches one back on, the
# hole over the field and the window in the plain both grow with it, row by row, so the
# grass uncovers exactly the part that became visible again.
func _follow_hidden_front() -> void:
	if _level == null or _level.hidden_front == _ground_hidden:
		return
	_ground_hidden = _level.hidden_front
	if _ground != null:
		_ground.mesh = _make_ground_mesh()
	if _ground_material != null:
		_ground_material.set_shader_parameter("level_max",
			Vector3(float(_level.size.x), float(_level.surface_y + 1), float(-_level.hidden_front)))

# In this level the grass is the top cell row, so its surface is surface_y + 1
func _surface_height() -> float:
	if surface_height >= 0.0:
		return surface_height
	var level := LevelData.find_sibling(self)
	if level != null:
		return float(level.surface_y) + 1.0
	return float(Level01.surface_y()) + 1.0

func _build_environment() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = sky_top_color
	sky_material.sky_horizon_color = sky_horizon_color
	sky_material.sky_curve = 0.15
	# The lower half of the sky is the underground, not more sky
	sky_material.ground_horizon_color = underground_horizon_color
	sky_material.ground_bottom_color = underground_bottom_color
	sky_material.ground_curve = 0.35

	var sky := Sky.new()
	sky.sky_material = sky_material

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = ambient_energy
	# The far edge of the ground fades into rock-ish haze, so no edge shows
	env.fog_enabled = true
	env.fog_light_color = fog_color
	env.fog_density = fog_density
	env.fog_sky_affect = 0.0

	_environment = env
	_sky_material = sky_material

	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)

func _build_ground(height: float) -> void:
	# The plain is a ring, not a full plane: it has a hole exactly over the visible part
	# of the level. The blocks already carry the grass there, and a hole that is a hair
	# too small (or a plain that sits a hair too low) shows the soil side of the top
	# blocks as a brown line along the whole edge.
	if _ground_shader == null:
		_ground_shader = Shader.new()
		_ground_shader.code = GROUND_SHADER_CODE
	var material := ShaderMaterial.new()
	material.shader = _ground_shader
	material.set_shader_parameter("albedo_texture", ground_texture)
	material.set_shader_parameter("tint", ground_tint)
	material.set_shader_parameter("window_alpha", window_alpha)
	var level := _level
	if level != null:
		material.set_shader_parameter("level_min",
			Vector3(0.0, 0.0, float(-level.size.z)))
		# The hidden front layers are covered by the plain, so the window ends at the
		# visible face; _follow_hidden_front grows it again when they come back
		material.set_shader_parameter("level_max",
			Vector3(float(level.size.x), float(level.surface_y + 1), float(-level.hidden_front)))
		_ground_hidden = level.hidden_front

	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = _make_ground_mesh()
	ground.material_override = material
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Exactly at the grass surface, so the grass of the blocks and the plain form one
	# unbroken field
	ground.position = Vector3(0.0, height, 0.0)
	add_child(ground)
	_ground_material = material
	_ground = ground

# The ring with a hole over the visible part of the field, rebuilt when the hidden front
# layers change.
func _make_ground_mesh() -> ArrayMesh:
	var half := ground_size * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hole := _level_footprint()
	if hole.size.x > 0.0 and hole.size.y > 0.0:
		_add_ground_quad(st, -half, -half, hole.position.x, half)
		_add_ground_quad(st, hole.end.x, -half, half, half)
		_add_ground_quad(st, hole.position.x, -half, hole.end.x, hole.position.y)
		_add_ground_quad(st, hole.position.x, hole.end.y, hole.end.x, half)
	else:
		_add_ground_quad(st, -half, -half, half, half)
	return st.commit()

# One flat quad at the surface, given by its two opposite corners in world x/z. The
# corners are wound like the top face of a block, so the plain is visible from above,
# and the UVs come from the world position: the grass texture then continues from the
# blocks onto the plain without a jump.
func _add_ground_quad(st: SurfaceTool, x0: float, z0: float, x1: float, z1: float) -> void:
	var corners := [
		Vector3(x0, 0.0, z1), Vector3(x0, 0.0, z0),
		Vector3(x1, 0.0, z0), Vector3(x1, 0.0, z1)]
	for i in [0, 1, 2, 0, 2, 3]:
		var corner: Vector3 = corners[i]
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(corner.x, -corner.z) * ground_tiles_per_unit)
		st.add_vertex(corner)

# The spot the level covers, in world x/z: the ring leaves a hole there. The level
# starts at x 0 and at world z = -size.z, and is size.x by size.z blocks big. The hidden
# front layers stay under the plain, so the hole stops at the visible face and follows it
# when the player brings layers back.
func _level_footprint() -> Rect2:
	if _level == null:
		return Rect2()
	return Rect2(Vector2(0.0, float(-_level.size.z)),
		Vector2(float(_level.size.x), float(_level.size.z - _level.hidden_front)))

# The underside of the ground. The grass plane is single-sided, so from below it is
# invisible and you would look straight into the sky. This plane is the mirror image
# of it: drawn only from below, dark rock, so an underground view shows stone overhead.
func _build_ceiling(height: float) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(ground_size, ground_size)

	var material := _rock_material(ceiling_tint)
	material.uv1_scale = Vector3(ground_size, ground_size, 1.0)

	var ceiling := MeshInstance3D.new()
	ceiling.name = "GraniteCeiling"
	ceiling.mesh = plane
	ceiling.material_override = material
	ceiling.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ceiling.position = Vector3(0.0, height - ceiling_offset, 0.0)
	add_child(ceiling)
	_ceiling_material = material
	_ceiling = ceiling

# Remembers the lights around the backdrop, so the night can dim them. The first
# directional light becomes the sun, which is turned by set_cycle().
func _collect_lights() -> void:
	_lights.clear()
	var parent := get_parent()
	if parent == null:
		return
	for node in parent.get_children():
		var light := node as Light3D
		if light == null:
			continue
		var directional := light as DirectionalLight3D
		if directional != null and _sun == null:
			_sun = directional
			_sun_day_color = directional.light_color
			_sun_day_energy = directional.light_energy
			continue
		_lights.append({
			"node": light,
			"energy": light.light_energy,
			"color": light.light_color,
		})

# Called every frame by the day/night clock. sun_angle: 0 = sunrise, PI/2 = noon,
# PI = sunset, 3PI/2 = midnight.
func set_cycle(night_amount: float, sun_angle: float) -> void:
	var night := clampf(night_amount, 0.0, 1.0)
	var height := sin(sun_angle)
	var glow := 0.0
	if _sun != null and sun_follows_cycle:
		glow = 1.0 - smoothstep(0.0, sun_glow_height, absf(height))
	_apply_lighting(night, glow * (1.0 - night))
	_update_sun(sun_angle, night, glow)

# 0 = full day, 1 = full night. Blends the sky, the fog, the ambient light, the ground
# and the other lights between the day and the night values.
func set_night_amount(amount: float) -> void:
	_apply_lighting(clampf(amount, 0.0, 1.0), 0.0)

func _apply_lighting(night: float, horizon_glow: float) -> void:
	if _sky_material != null:
		_sky_material.sky_top_color = sky_top_color.lerp(night_sky_top_color, night)
		var horizon := sky_horizon_color.lerp(night_sky_horizon_color, night)
		_sky_material.sky_horizon_color = horizon.lerp(sunset_sky_horizon_color, horizon_glow)
	if _environment != null:
		_environment.ambient_light_energy = lerpf(ambient_energy, night_ambient_energy, night)
		_environment.fog_light_color = fog_color.lerp(night_fog_color, night)
		_environment.fog_density = lerpf(fog_density, night_fog_density, night)
	if _ground_material != null:
		_ground_material.set_shader_parameter("tint", ground_tint.lerp(night_ground_tint, night))
	if _ceiling_material != null:
		_ceiling_material.albedo_color = ceiling_tint.lerp(night_ceiling_tint, night)
	for entry in _lights:
		var light := entry["node"] as Light3D
		if light == null:
			continue
		light.light_energy = lerpf(float(entry["energy"]), night_light_energy, night)
		light.light_color = (entry["color"] as Color).lerp(night_light_color, night)

# Turns the sun along its arc and gives it the warm colour of a low sun. It never goes
# under the ground: at night the same arc is followed above the horizon, as moonlight.
func _update_sun(sun_angle: float, night: float, glow: float) -> void:
	if _sun == null:
		return
	if not sun_follows_cycle:
		_sun.light_energy = lerpf(_sun_day_energy, night_light_energy, night)
		_sun.light_color = _sun_day_color.lerp(night_light_color, night)
		return
	var height := sin(sun_angle)
	var elevation := absf(height) * sun_max_elevation
	# 90 = sunrise at +X, 0 = noon at +Z, -90 = sunset at -X
	var azimuth := sun_azimuth_offset - rad_to_deg(sun_angle)
	_sun.rotation_degrees = Vector3(-elevation, azimuth, 0.0)
	var color := _sun_day_color.lerp(sun_sunset_color, glow)
	_sun.light_color = color.lerp(night_light_color, night * night)
	var energy := lerpf(_sun_day_energy, night_light_energy, night)
	energy *= lerpf(sun_horizon_energy, 1.0, smoothstep(0.0, sun_glow_height, absf(height)))
	_sun.light_energy = energy

# Unshaded rock, drawn from the inside only: invisible above ground, dark underground
func _rock_material(tint: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_texture = rock_texture
	material.albedo_color = tint
	material.cull_mode = BaseMaterial3D.CULL_FRONT
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return material
