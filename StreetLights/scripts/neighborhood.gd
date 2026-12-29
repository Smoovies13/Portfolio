extends Node3D
## Original procedural stylized neighborhood for Street Lights. Measurements are in meters.
## Event/activity code may request homes, token routes, and the clubhouse bank.

const HOME_X := [-33.0, -15.0, 15.0, 33.0]
const HOUSE_COLORS := ["a1b9ba", "d7ba8c", "c99779", "bfd0af", "a7a9ca", "e8c58c", "b4c9bc", "bc8990"]
const ROOF_COLORS := ["4a6370", "7c5b50", "584843", "5a6b65", "5e586c", "775b47", "526259", "68504b"]
const TRIM := "f5e8d6"
const FENCE := "b69879"
const ROAD := "54595c"
const GRASS := "89a36d"
const GRASS_ALT := "91ad72"
const CONCRETE := "c6bca8"
const MAP_HALF_X := 47.0
const MAP_HALF_Z := 35.0
const TRAMPOLINE_CENTER := Vector3(4.3, 0.42, -12.5)
const TRAMPOLINE_RADIUS := 1.5
const SPRINKLER_CENTER := Vector3(4.2, 0.05, 9.7)
const SPRINKLER_RADIUS := 2.8
const CAN_CENTER := Vector3(0, 0.05, -8.7)
const SHUTTER_COLORS := ["4e786e", "997151", "597889", "65665e", "77607e", "8d6751", "587b75", "76605e"]

var _materials: Dictionary = {}
var _built: bool = false
var _sun: DirectionalLight3D
var _environment: Environment
var _sky_material: ProceduralSkyMaterial
var _lamps: Array[OmniLight3D] = []
var _lamp_glass: StandardMaterial3D
var _window_glass: StandardMaterial3D
var _evening: float = 0.0
var _sprinkler_active := false
var _sprinkler_fx: Node3D
var _spray_drops: MultiMeshInstance3D
var _fireflies: MultiMeshInstance3D
var _firefly_bases: Array[Vector3] = []
var _cloud_material: StandardMaterial3D
var _fx_time := 0.0


func build() -> void:
	if _built:
		return
	_built = true
	_setup_light()
	_backdrop()
	_ground()
	for i in range(8):
		_house_lot(i)
	_park(1.0)
	_park(-1.0)
	_alleys()
	_street_furniture()
	_comedy_and_hiding()
	_neighborhood_details()
	_boundary()
	_batch_static_visuals()
	_build_sprinkler_fx()
	_build_fireflies()
	set_evening(0.0)


func get_home(index: int) -> Vector3:
	var slot: int = posmod(index, 8)
	var side: float = -1.0 if slot < 4 else 1.0
	return Vector3(HOME_X[slot % 4], 0.05, side * 8.5)


func get_spawn(index: int) -> Vector3:
	var home: Vector3 = get_home(index)
	return home - Vector3(0.0, 0.0, sign(home.z) * 1.8)


func get_home_radius() -> float:
	return 2.75


func get_stash() -> Vector3:
	return Vector3(0, 0.05, -17.0)


func get_seek_start() -> Vector3:
	return Vector3(0, 0.05, 10.4)


func get_can_position() -> Vector3:
	return CAN_CENTER


func get_jail_position(slot: int) -> Vector3:
	var i := posmod(slot, 8)
	return Vector3(-1.2 + 1.2 * (i % 4), 0.05, -24.5 if i < 4 else -26.3)


func get_sprinkler_center() -> Vector3:
	return SPRINKLER_CENTER


func is_event_active(event_id: String) -> bool:
	return event_id == "sprinkler" and _sprinkler_active


func set_event_active(event_id: String, active: bool) -> void:
	# The host's round snapshot selects the event. This method only applies it.
	if event_id != "sprinkler":
		return
	_sprinkler_active = active
	if is_instance_valid(_sprinkler_fx):
		_sprinkler_fx.visible = active


func get_surface_traction(feet: Vector3) -> float:
	if not _sprinkler_active or not feet.is_finite() or feet.y > 0.25 or feet.y < -0.15:
		return 1.0
	var offset := Vector2(feet.x - SPRINKLER_CENTER.x, feet.z - SPRINKLER_CENTER.z)
	return 0.22 if offset.length_squared() <= SPRINKLER_RADIUS * SPRINKLER_RADIUS else 1.0


func get_footstep_surface(feet: Vector3) -> String:
	if get_surface_traction(feet) < 1.0:
		return "wet"
	if feet.y > 0.20:
		if absf(feet.x + 3.85) < 2.0 and feet.z > -25.6 and feet.z < -17.6:
			return "wood"
		if absf(feet.x + 4.1) < 1.4 and feet.z > 18.0 and feet.z < 24.2:
			return "wood"
		if (absf(feet.x - 22) < 3.2 and absf(feet.z - 18.5) < 0.80) or (absf(feet.x + 26) < 3.2 and absf(feet.z + 18.5) < 0.80):
			return "wood"
	if absf(feet.z) < 3.6 or (feet.x > 0.5 and feet.x < 6.7 and feet.z > 13.7 and feet.z < 22.7):
		return "asphalt"
	if (absf(feet.z) > 3.5 and absf(feet.z) < 5.3) or (absf(feet.z) > 29.5 and absf(feet.z) < 32.4) or absf(absf(feet.x) - 43.2) < 0.68:
		return "concrete"
	for i in range(8):
		var home := get_home(i)
		var drive_x: float = home.x + (5.4 if i % 2 == 0 else -5.4)
		if signf(feet.z) == signf(home.z) and absf(feet.z) >= 5.3 and absf(feet.z) <= 22.5:
			if absf(feet.x - drive_x) < 1.3 or (absf(feet.x - home.x) < 0.55 and absf(feet.z) < 13.4):
				return "concrete"
	return "grass"


func get_bounce_impulse(feet: Vector3, vertical_velocity: float) -> float:
	# The player motor calls this after landing on a floor, not during ascent.
	if not feet.is_finite() or not is_finite(vertical_velocity) or vertical_velocity >= -1.2:
		return 0.0
	if feet.y < 0.28 or feet.y > 0.80:
		return 0.0
	var offset := Vector2(feet.x - TRAMPOLINE_CENTER.x, feet.z - TRAMPOLINE_CENTER.z)
	if offset.length_squared() > 1.35 * 1.35:
		return 0.0
	return clampf(8.8 + absf(vertical_velocity) * 0.25, 8.8, 12.5)


func get_token_positions() -> Array[Vector3]:
	return [
		Vector3(-41.0, 0.65, 5.3),
		Vector3(-26.0, 0.65, 5.3),
		Vector3(-6.0, 0.65, 5.3),
		Vector3(6.0, 0.65, 5.3),
		Vector3(26.0, 0.65, 5.3),
		Vector3(41.0, 0.65, 5.3),
		Vector3(-41.0, 0.65, -5.3),
		Vector3(-25.0, 0.65, -5.3),
		Vector3(0.0, 0.65, -7.5),
		Vector3(25.0, 0.65, -5.3),
		Vector3(39.0, 0.65, -5.3),
		Vector3(0.0, 0.65, 8.2),
		Vector3(-5.0, 0.65, 14.0),
		Vector3(4.0, 0.65, 24.0),
		Vector3(0.0, 0.65, 29.1),
		Vector3(-6.5, 0.65, -13.0),
		Vector3(5.0, 0.65, -22.0),
		Vector3(-4.5, 0.65, -30.7),
		Vector3(-24.0, 0.65, -31.0),
		Vector3(24.0, 0.65, 31.0),
		Vector3(41.0, 0.65, -31.0),
		Vector3(-41.0, 0.65, 31.0)
	]


func is_streetlights_on() -> bool:
	return _evening >= 0.78


func set_evening(progress: float) -> void:
	_evening = clampf(progress, 0.0, 1.0)
	if not _built:
		return
	var dawn_to_gold: float = smoothstep(0.0, 0.65, _evening)
	var gold_to_dusk: float = smoothstep(0.5, 1.0, _evening)
	_sky_material.sky_top_color = Color("#7eb4d3").lerp(Color("#ad95b4"), dawn_to_gold).lerp(Color("#333f67"), gold_to_dusk)
	_sky_material.sky_horizon_color = Color("#d8d7c5").lerp(Color("#ffb67d"), dawn_to_gold).lerp(Color("#877599"), gold_to_dusk)
	_sky_material.ground_horizon_color = Color("#d1c9a4").lerp(Color("#da956f"), dawn_to_gold).lerp(Color("#625a86"), gold_to_dusk)
	_sky_material.ground_bottom_color = Color("#809169").lerp(Color("#45546f"), gold_to_dusk)
	_environment.ambient_light_color = Color("#f6e6d0").lerp(Color("#a7b6d7"), gold_to_dusk)
	_environment.ambient_light_energy = lerpf(0.76, 0.63, gold_to_dusk)
	_environment.fog_light_color = Color("#d7d7c3").lerp(Color("#dfa889"), dawn_to_gold).lerp(Color("#57647c"), gold_to_dusk)
	_environment.fog_density = lerpf(0.0042, 0.0065, gold_to_dusk)
	if is_instance_valid(_cloud_material):
		_cloud_material.albedo_color = Color("#f4e4d0").lerp(Color("#e7bcac"), dawn_to_gold).lerp(Color("#7c7795"), gold_to_dusk)
	if is_instance_valid(_fireflies):
		_fireflies.visible = _evening > 0.65
	_sun.rotation_degrees = Vector3(lerpf(-49.0, -8.0, _evening), -35, 0)
	_sun.light_color = Color("#fff0cd").lerp(Color("#f2a06a"), dawn_to_gold).lerp(Color("#b7c6ec"), gold_to_dusk)
	_sun.light_energy = lerpf(1.25, 0.34, gold_to_dusk)
	var lamps_on: bool = is_streetlights_on()
	_lamp_glass.albedo_color = Color("#f1ddae") if lamps_on else Color("#c5bda8")
	_lamp_glass.emission_enabled = lamps_on
	_lamp_glass.emission = Color("#ffbd56")
	_lamp_glass.emission_energy_multiplier = 2.5
	_window_glass.emission_enabled = lamps_on
	_window_glass.emission = Color("#f8b875")
	_window_glass.emission_energy_multiplier = 0.45
	for lamp in _lamps:
		lamp.visible = lamps_on


func _setup_light() -> void:
	var sky := Sky.new()
	_sky_material = ProceduralSkyMaterial.new()
	_sky_material.sun_angle_max = 20.0
	_sky_material.sun_curve = 0.16
	sky.sky_material = _sky_material
	_environment = Environment.new()
	_environment.background_mode = Environment.BG_SKY
	_environment.sky = sky
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.ambient_light_sky_contribution = 0.22
	_environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_environment.fog_enabled = true
	_environment.fog_light_energy = 0.85
	_environment.fog_sky_affect = 0.12
	var world_environment := WorldEnvironment.new()
	world_environment.name = "NeighborhoodSky"
	world_environment.environment = _environment
	add_child(world_environment)
	_sun = DirectionalLight3D.new()
	_sun.name = "LateSummerSun"
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 75.0
	add_child(_sun)
	_lamp_glass = _material("c5bda8")
	_window_glass = _material("6f969f")
	_window_glass.roughness = 0.35


func _build_sprinkler_fx() -> void:
	# Animated droplet transforms stay separate from the baked static meshes.
	_sprinkler_fx = Node3D.new()
	_sprinkler_fx.name = "WaterOn"
	add_child(_sprinkler_fx)
	_sprinkler_fx.position = SPRINKLER_CENTER
	var water := StandardMaterial3D.new()
	water.albedo_color = Color(0.48, 0.80, 0.96, 0.83)
	water.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	water.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var droplet_mesh := SphereMesh.new()
	droplet_mesh.radius = 0.037
	droplet_mesh.height = 0.074
	droplet_mesh.radial_segments = 6
	droplet_mesh.rings = 3
	var stream := MultiMesh.new()
	stream.transform_format = MultiMesh.TRANSFORM_3D
	stream.mesh = droplet_mesh
	stream.instance_count = 64
	stream.custom_aabb = AABB(Vector3(-3, 0, -3), Vector3(6, 3, 6))
	_spray_drops = MultiMeshInstance3D.new()
	_spray_drops.multimesh = stream
	_spray_drops.material_override = water
	_spray_drops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sprinkler_fx.add_child(_spray_drops)
	var puddle_mat := StandardMaterial3D.new()
	puddle_mat.albedo_color = Color(0.29, 0.51, 0.58, 0.29)
	puddle_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puddle_mat.roughness = 0.26
	var puddle_mesh := CylinderMesh.new()
	puddle_mesh.top_radius = 0.64
	puddle_mesh.bottom_radius = 0.64
	puddle_mesh.height = 0.012
	puddle_mesh.radial_segments = 20
	for i in range(11):
		var angle := float(i) * 2.39996
		var p := MeshInstance3D.new()
		p.mesh = puddle_mesh
		p.material_override = puddle_mat
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_sprinkler_fx.add_child(p)
		var radius := 0.32 + float(i % 4) * 0.57
		p.position = Vector3(cos(angle) * radius, 0.005 + i * 0.0005, sin(angle) * radius)
		p.scale = Vector3(1.0 + float(i % 3) * 0.18, 1, 0.60 + float(i % 3) * 0.16)
		p.rotation.y = angle
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = SPRINKLER_RADIUS - 0.05
	ring_mesh.outer_radius = SPRINKLER_RADIUS
	ring_mesh.rings = 8
	ring_mesh.ring_segments = 64
	var ring := MeshInstance3D.new()
	ring.mesh = ring_mesh
	ring.material_override = water
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sprinkler_fx.add_child(ring)
	ring.position.y = 0.014
	_label(_sprinkler_fx, Vector3(0, 2.1, 0), "WET GRASS!", 0.0075, true)
	_sprinkler_fx.visible = _sprinkler_active


func _build_fireflies() -> void:
	var glimmer_mat := StandardMaterial3D.new()
	glimmer_mat.albedo_color = Color("#f8e28b")
	glimmer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var glimmer_mesh := SphereMesh.new()
	glimmer_mesh.radius = 0.044
	glimmer_mesh.height = 0.088
	glimmer_mesh.radial_segments = 6
	glimmer_mesh.rings = 3
	var rng := RandomNumberGenerator.new()
	rng.seed = 1998
	for i in range(40):
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var x: float = (-1.0 if i % 4 < 2 else 1.0) * rng.randf_range(4.7, 7.2)
		_firefly_bases.append(Vector3(x, rng.randf_range(0.46, 1.6), side * rng.randf_range(9.0, 28.2)))
	var stream := MultiMesh.new()
	stream.transform_format = MultiMesh.TRANSFORM_3D
	stream.mesh = glimmer_mesh
	stream.instance_count = _firefly_bases.size()
	stream.custom_aabb = AABB(Vector3(-9, 0, -30), Vector3(18, 3, 60))
	_fireflies = MultiMeshInstance3D.new()
	_fireflies.name = "DuskFireflies"
	_fireflies.multimesh = stream
	_fireflies.material_override = glimmer_mat
	_fireflies.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_fireflies)
	_fireflies.visible = false


func _process(delta: float) -> void:
	_fx_time += delta
	if is_instance_valid(_spray_drops) and _sprinkler_active:
		for i in range(_spray_drops.multimesh.instance_count):
			_spray_drops.multimesh.set_instance_transform(i, _water_droplet_transform(i, _fx_time))
	if is_instance_valid(_fireflies) and _fireflies.visible:
		for i in range(_firefly_bases.size()):
			var t := _fx_time * 0.93 + i * 1.71
			var drift := Vector3(sin(t * 0.7) * 0.29, sin(t * 1.12) * 0.21, cos(t * 0.65) * 0.30)
			var glow := 0.13 + 0.87 * pow(0.5 + sin(t * 1.63) * 0.5, 3.0)
			_fireflies.multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * glow), _firefly_bases[i] + drift))


func _water_droplet_transform(i: int, t: float) -> Transform3D:
	var jet: int = i % 4
	var phase: float = fposmod(t * 0.92 + floorf(float(i) / 4.0) / 16.0, 1.0)
	var angle := TAU * float(jet) / 4.0 + t * 1.45 - phase * 1.2
	var dist := 0.16 + phase * 2.55
	var height := 0.18 + 4.7 * phase * (1.0 - phase)
	var scale_by := Vector3(1.0, 1.0 + 0.5 * (1.0 - phase), 1.0)
	return Transform3D(Basis.IDENTITY.scaled(scale_by), Vector3(cos(angle) * dist, height, sin(angle) * dist))


func _material(hex: String) -> StandardMaterial3D:
	if _materials.has(hex):
		return _materials[hex]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(hex)
	m.roughness = 0.91
	_materials[hex] = m
	return m


func _box(parent: Node3D, size: Vector3, at: Vector3, color: String, collision: bool = false, euler: Vector3 = Vector3.ZERO) -> Node3D:
	var body: Node3D = StaticBody3D.new() if collision else Node3D.new()
	parent.add_child(body)
	body.position = at
	body.rotation_degrees = euler
	var mesh := BoxMesh.new()
	mesh.size = size
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = _material(color)
	body.add_child(visual)
	if collision:
		var shape := BoxShape3D.new()
		shape.size = size
		var col := CollisionShape3D.new()
		col.shape = shape
		body.add_child(col)
	return body


func _cylinder(parent: Node3D, at: Vector3, height: float, top_radius: float, bottom_radius: float, color: String, collision: bool = false, euler: Vector3 = Vector3.ZERO) -> Node3D:
	var body: Node3D = StaticBody3D.new() if collision else Node3D.new()
	parent.add_child(body)
	body.position = at
	body.rotation_degrees = euler
	var mesh := CylinderMesh.new()
	mesh.height = height
	mesh.top_radius = top_radius
	mesh.bottom_radius = bottom_radius
	mesh.radial_segments = 10
	mesh.rings = 1
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = _material(color)
	body.add_child(visual)
	if collision:
		var shape := CylinderShape3D.new()
		shape.height = height
		shape.radius = maxf(top_radius, bottom_radius)
		var collider := CollisionShape3D.new()
		collider.shape = shape
		body.add_child(collider)
	return body


func _sphere(parent: Node3D, at: Vector3, radius: float, color: String, scale_by: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 10
	mesh.rings = 6
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = _material(color)
	parent.add_child(visual)
	visual.position = at
	visual.scale = scale_by
	return visual


func _label(parent: Node3D, at: Vector3, content: String, px: float = 0.01, facing: bool = false) -> Label3D:
	var label := Label3D.new()
	label.text = content
	label.font_size = 44
	label.outline_size = 10
	label.pixel_size = px
	label.modulate = Color("#fff2cd")
	label.outline_modulate = Color("#4b4650")
	if facing:
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	parent.add_child(label)
	label.position = at
	return label


func _batch_static_visuals() -> void:
	# Identical primitive topology and material can be rendered in one draw call.
	# The full collision graph and all moving props remain independent.
	var groups: Dictionary = {}
	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3.ONE
	var sphere_mesh := SphereMesh.new()
	sphere_mesh.radius = 1.0
	sphere_mesh.height = 2.0
	sphere_mesh.radial_segments = 10
	sphere_mesh.rings = 6
	var local_from_world: Transform3D = global_transform.affine_inverse()
	for node in find_children("*", "MeshInstance3D", true, false):
		var visual := node as MeshInstance3D
		var ancestor: Node = visual.get_parent()
		var moving: bool = false
		while ancestor != self and ancestor != null:
			if ancestor is RigidBody3D:
				moving = true
				break
			ancestor = ancestor.get_parent()
		if moving or visual.material_override == null:
			continue
		var kind: String = ""
		var normalized_mesh: Mesh
		var dimensions := Vector3.ONE
		if visual.mesh is BoxMesh:
			kind = "box"
			normalized_mesh = box_mesh
			dimensions = (visual.mesh as BoxMesh).size
		elif visual.mesh is SphereMesh:
			kind = "sphere"
			normalized_mesh = sphere_mesh
			var sphere := visual.mesh as SphereMesh
			dimensions = Vector3(sphere.radius, sphere.height * 0.5, sphere.radius)
		elif visual.mesh is CylinderMesh:
			var cylinder := visual.mesh as CylinderMesh
			var max_radius := maxf(cylinder.top_radius, cylinder.bottom_radius)
			if max_radius <= 0.001:
				continue
			var top := cylinder.top_radius / max_radius
			var bottom := cylinder.bottom_radius / max_radius
			kind = "cylinder_%.5f_%.5f_%d_%d" % [top, bottom, cylinder.radial_segments, cylinder.rings]
			var unit := CylinderMesh.new()
			unit.top_radius = top
			unit.bottom_radius = bottom
			unit.height = 1.0
			unit.radial_segments = cylinder.radial_segments
			unit.rings = cylinder.rings
			normalized_mesh = unit
			dimensions = Vector3(max_radius, cylinder.height, max_radius)
		else:
			continue
		var batch_key: String = kind + str(visual.material_override.get_instance_id())
		if not groups.has(batch_key):
			groups[batch_key] = {"material": visual.material_override, "mesh": normalized_mesh, "transforms": [], "nodes": []}
		var entry: Dictionary = groups[batch_key]
		var xf: Transform3D = local_from_world * visual.global_transform
		xf.basis.x *= dimensions.x
		xf.basis.y *= dimensions.y
		xf.basis.z *= dimensions.z
		entry["transforms"].append(xf)
		entry["nodes"].append(visual)
	for key in groups:
		var entry: Dictionary = groups[key]
		var transforms: Array = entry["transforms"]
		if transforms.size() < 2:
			continue
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = entry["mesh"]
		batch.instance_count = transforms.size()
		for i in range(transforms.size()):
			batch.set_instance_transform(i, transforms[i])
		var rendered := MultiMeshInstance3D.new()
		rendered.multimesh = batch
		rendered.material_override = entry["material"]
		add_child(rendered)
		for original in entry["nodes"]:
			var wrapper: Node = original.get_parent()
			# Most noncolliding boxes have a disposable one-child transform wrapper.
			if wrapper != self and wrapper.get_class() == "Node3D" and wrapper.get_child_count() == 1:
				wrapper.free()
			else:
				original.free()


func _floor(size: Vector2, at: Vector3, color: String) -> void:
	_box(self, Vector3(size.x, 0.025, size.y), at + Vector3(0, 0.002, 0), color)


func _backdrop() -> void:
	# Scenic extension beyond the collision boundary avoids the empty edge look.
	_box(self, Vector3(310, 0.8, 245), Vector3(0, -0.51, 0), "8c9e79")
	var rng := RandomNumberGenerator.new()
	rng.seed = 70698
	for side in [-1.0, 1.0]:
		for i in range(5):
			var p := Vector3(-84.0 + i * 42.0, -6.5, side * (60.0 + rng.randf_range(-8.0, 8.0)))
			_sphere(self, p, 24.0 + float(i % 2) * 5.0, ["809475", "93a17f", "849674"][i % 3], Vector3(1.5, 0.48 + 0.05 * float(i % 3), 0.92))
		for i in range(7):
			var house := Node3D.new()
			add_child(house)
			house.position = Vector3(-43.0 + i * 14.5 + rng.randf_range(-1.0, 1.0), -0.05, side * rng.randf_range(41.5, 44.5))
			house.rotation_degrees.y = rng.randf_range(-8, 8)
			var w := rng.randf_range(4.8, 6.7)
			var d := rng.randf_range(4.0, 5.4)
			var h := rng.randf_range(2.5, 3.3)
			_box(house, Vector3(w, h, d), Vector3(0, h * 0.5, 0), ["b5baac","c2b6a0","b8aa9e","a0b4b1"][i % 4])
			_roof(house, w, d, h, ["71796f","847565","6e7b7c"][i % 3], ["b5baac","c2b6a0","b8aa9e","a0b4b1"][i % 4], i, false)
			_window(house, Vector3(-w * 0.23, 1.35, -side * d * 0.5), 0.9, side > 0)
			_window(house, Vector3(w * 0.23, 1.35, -side * d * 0.5), 0.9, side > 0)
		for i in range(13):
			var p := Vector3(-60.0 + i * 9.5, 0, side * rng.randf_range(37.8, 52.0))
			var h := rng.randf_range(2.8, 4.5)
			_box(self, Vector3(0.28, h * 0.70, 0.30), p + Vector3(0, h * 0.35, 0), "86785d")
			_sphere(self, p + Vector3(0, h, 0), h * 0.48, ["73916b", "82976f", "90a27c"][i % 3], Vector3(1.0, 0.86, 1.0))
	# Soft low-poly distant cloud silhouettes, colored by the evening gradient.
	_cloud_material = _material("f4e4d0")
	_cloud_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in range(5):
		var center := Vector3(-57 + i * 31, 20 + (i % 3) * 3, -54 + (i % 2) * 108)
		for j in range(3):
			_sphere(self, center + Vector3((j - 1) * 4.3, float(j % 2) * 0.6, 0.8 * (j - 1)), 4.0 + (j % 2), "f4e4d0", Vector3(1.6, 0.23, 0.75))


func _neighborhood_details() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 121998
	# Old asphalt repairs and curb drains are subtle visual decals, not obstacles.
	for i in range(26):
		var x := rng.randf_range(-44.0, 44.0)
		var z := (-1.0 if i % 2 == 0 else 1.0) * rng.randf_range(1.2, 2.6)
		_floor(Vector2(rng.randf_range(0.45, 1.75), rng.randf_range(0.20, 0.70)), Vector3(x, 0.022, z), ["616563", "505658", "5a5c5b"][i % 3])
	for side in [-1.0, 1.0]:
		for x in [-35.0, -19.0, 19.0, 35.0]:
			_floor(Vector2(0.76, 0.34), Vector3(x, 0.031, side * 3.38), "777a73")
			_floor(Vector2(0.63, 0.25), Vector3(x, 0.035, side * 3.38), "424c4c")
			for n in range(6):
				_floor(Vector2(0.035, 0.25), Vector3(x - 0.27 + 0.108 * n, 0.041, side * 3.38), "919086")
		# Decorative worn driveway joints between road and lots.
		for i in range(4):
			var slot := i if side < 0 else i + 4
			var drive_x: float = HOME_X[i] + (5.4 if slot % 2 == 0 else -5.4)
			for n in range(4):
				_floor(Vector2(2.45, 0.027), Vector3(drive_x, 0.030, side * (7.1 + 3.6 * n)), "96968d")
	_telephone_line()
	_park_sign()
	_picnic_table(Vector3(-5.0, 0, 11.4), 0)
	_hopscotch(Vector3(-1.80, 0, 12.8))
	_parked_car(Vector3(-20.4, 0, -18.2), 0, "a77765", false)
	_parked_car(Vector3(27.6, 0, 19.2), 180, "6c8794", true)
	# Low profile pop-up sprinkler and hose, safe even when inactive.
	_cylinder(self, SPRINKLER_CENTER + Vector3(0,-0.02,0), 0.10, 0.14, 0.21, "72805c")
	_cylinder(self, SPRINKLER_CENTER + Vector3(0,0.055,0), 0.06, 0.10, 0.12, "d7b45b")
	for i in range(8):
		var angle: float = TAU * i / 8.0
		_box(self, Vector3(0.05, 0.035, 0.07), SPRINKLER_CENTER + Vector3(cos(angle) * 0.10, 0.079, sin(angle) * 0.10), "828d6b")
	for j in range(7):
		_box(self, Vector3(0.45, 0.025, 0.045), SPRINKLER_CENTER + Vector3(0.21 + j * 0.37, -0.012, sin(j * 0.53) * 0.28), "698c60", false, Vector3(0, cos(j * 0.53) * 18.0, 0))


func _telephone_line() -> void:
	var xs: Array[float] = [-44.0, -12.0, 12.0, 44.0]
	var z := -6.5
	for x in xs:
		_cylinder(self, Vector3(x, 3.25, z), 6.5, 0.11, 0.18, "8c7659", true)
		_box(self, Vector3(0.15, 0.17, 1.5), Vector3(x, 5.95, z), "8a785c")
		for off in [-0.57, 0, 0.57]:
			_cylinder(self, Vector3(x, 6.09, z + off), 0.15, 0.055, 0.08, "b2b5a1")
		_cylinder(self, Vector3(x + 0.25, 5.35, z), 0.8, 0.19, 0.19, "989c91")
		for step in range(4):
			_box(self, Vector3(0.28, 0.045, 0.045), Vector3(x + (0.11 if step % 2 == 0 else -0.11), 2.80 + step * 0.45, z), "737b74")
	for k in range(xs.size() - 1):
		for off in [-0.57, 0, 0.57]:
			for s in range(8):
				var t0 := float(s) / 8.0
				var t1 := float(s + 1) / 8.0
				var a := Vector3(lerpf(xs[k], xs[k + 1], t0), 6.12 - sin(t0 * PI) * 0.70, z + off)
				var b := Vector3(lerpf(xs[k], xs[k + 1], t1), 6.12 - sin(t1 * PI) * 0.70, z + off)
				var d := b - a
				_box(self, Vector3(d.length() + 0.025, 0.025, 0.025), (a + b) * 0.5, "515957", false, Vector3(0, 0, rad_to_deg(atan2(d.y, d.x))))


func _park_sign() -> void:
	var signpost := Node3D.new()
	signpost.name = "ParkEntranceSign"
	add_child(signpost)
	signpost.position = Vector3(-3.6, 0, 7.6)
	for sx in [-1.0, 1.0]:
		_box(signpost, Vector3(0.15, 1.32, 0.15), Vector3(sx * 0.9, 0.66, 0), "a88960", true)
	_box(signpost, Vector3(2.24, 0.68, 0.12), Vector3(0, 1.30, 0), "6d9275", true)
	_box(signpost, Vector3(2.38, 0.11, 0.17), Vector3(0, 1.66, 0), "d8c89c")
	var front := _label(signpost, Vector3(0, 1.30, -0.075), "MAPLEWOOD
PLAY LOT", 0.0048)
	front.rotation_degrees.y = 180
	_label(signpost, Vector3(0, 1.30, 0.075), "MAPLEWOOD
PLAY LOT", 0.0048)


func _picnic_table(at: Vector3, yaw: float) -> void:
	var table := Node3D.new()
	add_child(table)
	table.position = at
	table.rotation_degrees.y = yaw
	_box(table, Vector3(1.85, 0.10, 0.78), Vector3(0, 0.79, 0), "ab8060", true)
	for n in range(4):
		_box(table, Vector3(1.82, 0.022, 0.028), Vector3(0, 0.855, -0.29 + 0.19 * n), "87694d")
	for side in [-1.0, 1.0]:
		_box(table, Vector3(1.96, 0.10, 0.29), Vector3(0, 0.45, side * 0.70), "bb9772", true)
	for x in [-0.68, 0.68]:
		for side in [-1.0, 1.0]:
			_box(table, Vector3(0.14, 0.91, 0.14), Vector3(x, 0.41, side * 0.30), "69756d", true, Vector3(-side * 31, 0, 0))
		_box(table, Vector3(0.14, 0.10, 1.54), Vector3(x, 0.34, 0), "69756d")
	# A fixed cooler decorates the table without adding a networked prop.
	_box(table, Vector3(0.46, 0.28, 0.30), Vector3(-0.62, 0.99, 0), "6a8c9f")
	_box(table, Vector3(0.49, 0.08, 0.33), Vector3(-0.62, 1.16, 0), TRIM)


func _hopscotch(at: Vector3) -> void:
	var i := 1
	for row in range(6):
		var offsets: Array = [-0.35, 0.35] if row % 2 == 1 else [0.0]
		for offset in offsets:
			var p := at + Vector3(offset, 0.055, row * 0.70)
			var chalk: String = ["e7c07c", "d8d5a5", "d6a3a5", "b9dcd1"][i % 4]
			for edge in [-1.0, 1.0]:
				_floor(Vector2(0.64, 0.031), p + Vector3(0, 0, edge * 0.32), chalk)
				_floor(Vector2(0.031, 0.64), p + Vector3(edge * 0.32, 0, 0), chalk)
			var number := _label(self, p + Vector3(0, 0.022, 0), str(i), 0.0041)
			number.rotation_degrees.x = -90
			number.modulate = Color(chalk)
			number.outline_size = 1
			i += 1


func _parked_car(at: Vector3, yaw: float, paint: String, wagon: bool) -> void:
	var car := Node3D.new()
	add_child(car)
	car.position = at
	car.rotation_degrees.y = yaw
	_box(car, Vector3(1.68, 0.61, 3.82), Vector3(0, 0.57, 0), paint, true)
	var cabin_len: float = 2.12 if wagon else 1.78
	_box(car, Vector3(1.48, 0.64, cabin_len), Vector3(0, 1.14, -0.22), paint, true)
	var glass := "647f85"
	_box(car, Vector3(1.34, 0.48, 0.09), Vector3(0, 1.15, cabin_len * 0.5 - 0.19), glass, false, Vector3(15, 0, 0))
	_box(car, Vector3(1.34, 0.46, 0.09), Vector3(0, 1.15, -cabin_len * 0.5 - 0.22), glass)
	for sx in [-1.0, 1.0]:
		_box(car, Vector3(0.04, 0.44, cabin_len - 0.21), Vector3(sx * 0.752, 1.15, -0.22), glass)
		_box(car, Vector3(0.055, 0.53, 0.075), Vector3(sx * 0.753, 1.15, -0.25), paint)
		_box(car, Vector3(0.05, 0.055, 0.17), Vector3(sx * 0.85, 0.78, 0.08), "d1c2ac")
		_box(car, Vector3(0.09, 0.12, 0.31), Vector3(sx * 0.86, 1.02, cabin_len * 0.5 - 0.18), paint)
		for z in [-1.27, 1.27]:
			_cylinder(car, Vector3(sx * 0.81, 0.31, z), 0.27, 0.30, 0.30, "3f4a4a", false, Vector3(0, 0, 90))
			_cylinder(car, Vector3(sx * 0.959, 0.31, z), 0.035, 0.16, 0.16, "a7aaa5", false, Vector3(0, 0, 90))
		_box(car, Vector3(0.39, 0.18, 0.09), Vector3(sx * 0.56, 0.70, 1.95), "efddaa")
		_box(car, Vector3(0.35, 0.17, 0.08), Vector3(sx * 0.59, 0.72, -1.95), "b86158")
	_box(car, Vector3(1.72, 0.15, 0.10), Vector3(0, 0.37, 1.96), "686e66")
	_box(car, Vector3(1.72, 0.15, 0.10), Vector3(0, 0.37, -1.96), "686e66")
	_box(car, Vector3(0.75, 0.15, 0.07), Vector3(0, 0.68, 1.96), "586467")
	_box(car, Vector3(0.32, 0.15, 0.06), Vector3(0, 0.62, -2.0), TRIM)
	if wagon:
		for x in [-0.49, 0.49]:
			_box(car, Vector3(0.045, 0.07, 1.80), Vector3(x, 1.50, -0.28), "777c72")


func _ground() -> void:
	_box(self, Vector3(96, 1, 72), Vector3(0, -0.5, 0), GRASS, true)
	_floor(Vector2(94, 7.0), Vector3.ZERO, ROAD)
	for side in [-1.0, 1.0]:
		_floor(Vector2(94, 0.50), Vector3(0, 0.012, side * 3.65), "a3a297")
		_floor(Vector2(94, 1.45), Vector3(0, 0.014, side * 4.55), CONCRETE)
		for i in range(30):
			_floor(Vector2(0.035, 1.42), Vector3(-45.0 + i * 3.1, 0.025, side * 4.55), "9f9e92")
		_floor(Vector2(94, 2.8), Vector3(0, 0.014, side * 31.0), "b6b09d")
		_floor(Vector2(1.35, 55), Vector3(-43.2, 0.016, 0), CONCRETE)
		_floor(Vector2(1.35, 55), Vector3(43.2, 0.016, 0), CONCRETE)
	for x in range(-42, 44, 4):
		_floor(Vector2(1.9, 0.12), Vector3(x, 0.021, 0), "d3bb80")
	for x in [-42.0, 0.0, 42.0]:
		for n in range(8):
			_floor(Vector2(0.22, 0.5), Vector3(x, 0.02, -3.0 + n * 0.83), "e7e1d2")


func _house_lot(index: int) -> void:
	var home: Vector3 = get_home(index)
	var side: float = signf(home.z)
	var house := Node3D.new()
	house.name = "Home%02d" % (index + 1)
	add_child(house)
	house.position = Vector3(home.x, 0.0, side * 18.0)
	# Local z = front (facing the street). Flip the south-facing lots.
	house.rotation_degrees.y = 180.0 if side > 0 else 0.0
	var width: float = 8.3 if index % 3 == 0 else 7.5
	var depth: float = 7.8 if index % 2 == 0 else 7.0
	var height: float = 3.5 if index % 3 == 1 else 3.05
	var body_color: String = HOUSE_COLORS[index]
	var roof_color: String = ROOF_COLORS[index]
	var front: float = depth / 2.0
	# A different lawn and concrete drive anchor each lot.
	_floor(Vector2(14.0, 24.0), Vector3(home.x, -0.002, side * 18.2), GRASS_ALT if index % 2 == 0 else "8ba36b")
	var drive_x: float = home.x + (5.4 if index % 2 == 0 else -5.4)
	_floor(Vector2(2.55, 17.0), Vector3(drive_x, 0.015, side * 14.0), "aeaaa0")
	_floor(Vector2(1.1, 8.1), Vector3(home.x, 0.031, side * 9.35), CONCRETE)
	_box(house, Vector3(width, height, depth), Vector3(0, height / 2.0, 0), body_color, true)
	_box(house, Vector3(width + 0.12, 0.32, depth + 0.12), Vector3(0, 0.18, 0), "a4a39a")
	# Lap siding strips and defining trim, kept understated.
	for n in range(1, 8):
		var y := 0.45 + n * (height - 0.65) / 8.0
		var seam := Color(body_color).darkened(0.12).to_html(false)
		_box(house, Vector3(width + 0.025, 0.021, 0.04), Vector3(0, y, front + 0.025), seam)
		_box(house, Vector3(width + 0.025, 0.021, 0.04), Vector3(0, y, -front - 0.025), seam)
		_box(house, Vector3(0.04, 0.021, depth + 0.025), Vector3(width / 2 + 0.025, y, 0), seam)
		_box(house, Vector3(0.04, 0.021, depth + 0.025), Vector3(-width / 2 - 0.025, y, 0), seam)
	for sign_x in [-1.0, 1.0]:
		_box(house, Vector3(0.12, height, 0.12), Vector3(sign_x * width / 2.0, height / 2.0, front + 0.015), TRIM)
	# Roof with a simple closed gable and pitched overhang.
	_roof(house, width, depth, height, roof_color, body_color, index)
	# Front door, frame, knob, storm window.
	_box(house, Vector3(1.18, 2.05, 0.13), Vector3(0, 1.05, front + 0.055), TRIM)
	_box(house, Vector3(0.94, 1.89, 0.15), Vector3(0, 1.02, front + 0.09), "785a47" if index % 2 == 0 else "567579")
	_box(house, Vector3(0.50, 0.49, 0.17), Vector3(0, 1.56, front + 0.10), "a3b8b7")
	_sphere(house, Vector3(0.34, 0.98, front + 0.22), 0.055, "e2bb69")
	_window(house, Vector3(-width * 0.30, 1.78, front), 1.46)
	_window(house, Vector3(width * 0.30, 1.78, front), 1.46)
	_window(house, Vector3(-width * 0.27, 1.76, -front), 1.42, true)
	_window(house, Vector3(width * 0.27, 1.76, -front), 1.42, true)
	# Accessible broad porch pad (very low step) with welcome mat.
	_box(house, Vector3(2.90, 0.12, 1.56), Vector3(0, 0.06, front + 0.65), "bbb0a0")
	_box(house, Vector3(0.9, 0.035, 0.54), Vector3(0, 0.139, front + 0.86), "805e48")
	if index % 2 == 1:
		_box(house, Vector3(3.0, 0.20, 1.8), Vector3(0, 2.47, front + 0.68), roof_color, false, Vector3(7, 0, 0))
		for sx in [-1.0, 1.0]:
			_box(house, Vector3(0.13, 2.43, 0.13), Vector3(sx * 1.30, 1.22, front + 1.25), TRIM, true)
	# Foundation shrubs and flower pots.
	for sx in [-1.0, 1.0]:
		_bush(house, Vector3(sx * (width / 2.0 - 0.35), 0, front + 0.55), 0.62, "66875a")
		_cylinder(house, Vector3(sx * 1.85, 0.22, front + 0.82), 0.42, 0.23, 0.16, "be795a")
		_sphere(house, Vector3(sx * 1.85, 0.47, front + 0.82), 0.27, "719553")
		_sphere(house, Vector3(sx * 1.83, 0.65, front + 0.82), 0.11, "f1b452" if index % 2 == 0 else "de87a3")
	_house_details(house, index, width, depth, height, body_color, roof_color)
	# Freestanding old-fashioned metal mailbox faces the player at any angle.
	var marker := Node3D.new()
	marker.name = "HomeMarker%02d" % (index + 1)
	add_child(marker)
	marker.position = home + Vector3(-2.15, 0, side * 0.8)
	_box(marker, Vector3(0.13, 1.05, 0.14), Vector3(0, 0.53, 0), "d5c2a4", true)
	var mailbox_color: String = SHUTTER_COLORS[index]
	_box(marker, Vector3(0.60, 0.23, 0.34), Vector3(0, 1.03, 0), mailbox_color)
	_cylinder(marker, Vector3(0, 1.14, 0), 0.60, 0.17, 0.17, mailbox_color, false, Vector3(0, 0, 90))
	_box(marker, Vector3(0.06, 0.24, 0.36), Vector3(0.31, 1.10, 0), "74817a")
	_box(marker, Vector3(0.06, 0.05, 0.14), Vector3(0.35, 1.16, 0), "c0b9a2")
	_box(marker, Vector3(0.10, 0.25, 0.045), Vector3(0.19, 1.22, 0.19), "bc6251")
	_box(marker, Vector3(0.48, 0.075, 0.40), Vector3(0, 0.88, 0), "af9472")
	_box(marker, Vector3(0.08, 0.47, 0.10), Vector3(-0.10, 0.70, 0), "ba9f7b", false, Vector3(0, 0, -32))
	_label(marker, Vector3(0, 1.78, 0), "HOME %d" % (index + 1), 0.008, true)
	# Small open gate across the rear fence; visible side fences create hiding routes.
	var boundary_x: float = home.x + 7.0
	_fence_line(Vector3(boundary_x, 0, side * 13.0), Vector3(boundary_x, 0, side * 23.0))
	_fence_line(Vector3(home.x - 6.8, 0, side * 28.7), Vector3(home.x - 1.35, 0, side * 28.7))
	_fence_line(Vector3(home.x + 1.35, 0, side * 28.7), Vector3(home.x + 6.8, 0, side * 28.7))
	_tree(Vector3(home.x - 5.6, 0, side * 26.9), 0.95 + 0.12 * (index % 3))
	# Props are stable named bodies so multiplayer authority can address them.
	_trash_can(Vector3(home.x + 3.9, 0, side * 11.0), "Trash%02d" % (index + 1), "62766d" if index % 2 == 0 else "647b8c")
	if index % 2 == 0:
		_shed(Vector3(home.x + 3.5, 0, side * 25.4), side, roof_color)
	else:
		_box(self, Vector3(1.8, 0.55, 1.1), Vector3(home.x + 2.9, 0.275, side * 24.9), "b88e68", true)
		_crate(Vector3(home.x + 4.7, 0, side * 25.0), "Crate%02d" % (index + 1))
	_yard_details(index, home, side)


func _house_details(house: Node3D, index: int, width: float, depth: float, height: float, body_color: String, roof_color: String) -> void:
	var front := depth * 0.5
	var shutter_color: String = SHUTTER_COLORS[index]
	var shutter_seam: String = Color(shutter_color).lightened(0.13).to_html(false)
	# Colored wooden shutters, flower boxes, side windows, and trim distinguish lots.
	for side in [-1.0, 1.0]:
		var wx: float = side * width * 0.30
		for sx in [-1.0, 1.0]:
			var shutter_x: float = wx + sx * 0.99
			_box(house, Vector3(0.36, 1.18, 0.10), Vector3(shutter_x, 1.78, front + 0.073), shutter_color)
			for n in range(5):
				_box(house, Vector3(0.29, 0.035, 0.015), Vector3(shutter_x, 1.37 + n * 0.20, front + 0.13), shutter_seam)
		if (index + (0 if side < 0 else 1)) % 3 != 0:
			_box(house, Vector3(1.42, 0.22, 0.40), Vector3(wx, 1.06, front + 0.25), "976e55")
			_box(house, Vector3(1.36, 0.055, 0.36), Vector3(wx, 1.19, front + 0.25), "6b6650")
			for i in range(5):
				_sphere(house, Vector3(wx - 0.55 + i * 0.26, 1.23, front + 0.25), 0.14, "71915c", Vector3(1.0, 0.73, 1.0))
				_sphere(house, Vector3(wx - 0.55 + i * 0.26, 1.36, front + 0.25), 0.074, ["d99a8e","edbf6d","dcc4d2"][(i + index) % 3])
	for sx in [-1.0, 1.0]:
		var side_window := Node3D.new()
		house.add_child(side_window)
		side_window.position = Vector3(sx * width * 0.5, 1.65, -0.42 + 0.18 * (index % 3))
		side_window.rotation_degrees.y = sx * 90
		_window(side_window, Vector3.ZERO, 1.10)
		for sz in [-1.0, 1.0]:
			_box(house, Vector3(0.13, height - 0.08, 0.13), Vector3(sx * width * 0.5, height * 0.5, sz * front), TRIM)
	# Partial brick underpinning on two houses, painted foundation on the others.
	if index % 4 == 2:
		_box(house, Vector3(width + 0.08, 0.76, 0.10), Vector3(0, 0.44, front + 0.03), "ae7766")
		for row in range(4):
			_box(house, Vector3(width, 0.025, 0.02), Vector3(0, 0.15 + 0.18 * row, front + 0.091), "d4b49a")
			for j in range(int(width / 0.52)):
				var x: float = -width / 2 + 0.23 + j * 0.52 + float(row % 2) * 0.20
				if absf(x) < width * 0.49:
					_box(house, Vector3(0.025, 0.14, 0.02), Vector3(x, 0.23 + 0.18 * row, front + 0.091), "d4b49a")
	else:
		_box(house, Vector3(width - 0.22, 0.065, 0.075), Vector3(0, 0.39, front + 0.04), "d9cfba")
	# House number, porch lantern and different overhead shelter styles.
	_box(house, Vector3(0.36, 0.20, 0.045), Vector3(0.79, 1.69, front + 0.08), shutter_color)
	_label(house, Vector3(0.79, 1.69, front + 0.105), str(121 + index), 0.0036)
	_box(house, Vector3(0.11, 0.21, 0.16), Vector3(-0.83, 2.02, front + 0.10), "656960")
	_box(house, Vector3(0.22, 0.28, 0.18), Vector3(-0.83, 1.98, front + 0.23), "6f969f")
	_box(house, Vector3(0.26, 0.060, 0.23), Vector3(-0.83, 2.15, front + 0.23), "666e64")
	_box(house, Vector3(0.24, 0.055, 0.22), Vector3(-0.83, 1.83, front + 0.23), "666e64")
	if index % 2 == 1:
		for sx in [-1.0, 1.0]:
			_box(house, Vector3(0.12, 0.11, 1.03), Vector3(sx * 1.31, 0.88, front + 0.71), TRIM, true)
			for n in range(3):
				_box(house, Vector3(0.055, 0.63, 0.055), Vector3(sx * 1.31, 0.55, front + 0.32 + 0.34 * n), TRIM)
	elif index % 4 == 0:
		# Canvas awning with muted alternating stripes.
		_box(house, Vector3(1.82, 0.12, 0.97), Vector3(0, 2.29, front + 0.49), shutter_color, false, Vector3(12, 0, 0))
		for n in range(5):
			_box(house, Vector3(0.19, 0.021, 0.98), Vector3(-0.76 + n * 0.38, 2.359, front + 0.49), "d4c5a5", false, Vector3(12, 0, 0))
		_box(house, Vector3(1.82, 0.18, 0.06), Vector3(0, 2.13, front + 0.98), shutter_color)
	else:
		_box(house, Vector3(1.65, 0.14, 0.88), Vector3(0, 2.25, front + 0.41), roof_color, false, Vector3(15, 0, 0))
		for sx in [-1.0, 1.0]:
			_box(house, Vector3(0.11, 0.11, 0.62), Vector3(sx * 0.66, 2.03, front + 0.28), TRIM, false, Vector3(-35, 0, 0))
	# Individual front-door panels and back step; no collision changes to doors.
	for row in range(2):
		for x in [-0.20, 0.20]:
			_box(house, Vector3(0.29, 0.36, 0.025), Vector3(x, 0.33 + row * 0.47, front + 0.175), Color(shutter_color).darkened(0.09).to_html(false))
	_box(house, Vector3(1.45, 0.12, 0.84), Vector3(0, 0.06, -front - 0.38), "bcb4a3")
	_box(house, Vector3(0.77, 0.04, 0.36), Vector3(0, 0.135, -front - 0.53), "8d795f")
	_box(house, Vector3(0.88, 1.89, 0.10), Vector3(0, 1.02, -front - 0.08), shutter_color)
	_box(house, Vector3(0.45, 0.48, 0.045), Vector3(0, 1.58, -front - 0.15), "a3b8b7")
	# Downspouts and gutter trim add depth when viewed from alleys.
	_box(house, Vector3(width + 0.35, 0.10, 0.11), Vector3(0, height + 0.012, front + 0.29), TRIM)
	_box(house, Vector3(width + 0.35, 0.10, 0.11), Vector3(0, height + 0.012, -front - 0.29), TRIM)
	for sx in [-1.0, 1.0]:
		_box(house, Vector3(0.08, height - 0.22, 0.09), Vector3(sx * (width * 0.5 - 0.22), (height - 0.22) * 0.5 + 0.10, -front - 0.12), "bcbdb0")


func _yard_details(index: int, home: Vector3, side: float) -> void:
	var p := Vector3(home.x - 3.15, 0, side * 24.9)
	if index % 4 == 0:
		_clothesline(p)
	elif index % 4 == 2:
		_backyard_swing(p)
	else:
		_garden(p, index)


func _clothesline(at: Vector3) -> void:
	var laundry := Node3D.new()
	add_child(laundry)
	laundry.position = at
	for z in [-1.58, 1.58]:
		_cylinder(laundry, Vector3(0, 0.98, z), 1.96, 0.055, 0.07, "999f92", true)
		_box(laundry, Vector3(0.62, 0.07, 0.12), Vector3(0, 1.78, z), "999f92")
	for off in [-0.24, 0.24]:
		_box(laundry, Vector3(0.025, 0.025, 3.15), Vector3(off, 1.80, 0), "b7bbad")
	# Hanging cloth has authentic sight-blocking collision; crouch below it.
	_box(laundry, Vector3(0.065, 0.63, 1.30), Vector3(-0.24, 1.48, -0.58), "e1d5bd", true)
	_box(laundry, Vector3(0.065, 0.61, 0.76), Vector3(0.24, 1.48, 0.88), "9faeba", true)
	for z in [-1.12, -0.04, 0.56, 1.18]:
		_box(laundry, Vector3(0.11, 0.08, 0.055), Vector3(-0.24 if z < 0.4 else 0.24, 1.81, z), "b38b66")


func _backyard_swing(at: Vector3) -> void:
	var swing := Node3D.new()
	add_child(swing)
	swing.position = at
	_box(swing, Vector3(2.18, 0.13, 0.13), Vector3(0, 2.04, 0), "a77b5c")
	for x in [-0.98, 0.98]:
		for sz in [-1.0, 1.0]:
			_box(swing, Vector3(0.12, 2.20, 0.12), Vector3(x, 1.00, sz * 0.41), "738e91", true, Vector3(-sz * 23, 0, 0))
	for x in [-0.30, 0.30]:
		_box(swing, Vector3(0.035, 1.37, 0.035), Vector3(x, 1.27, 0), "7a7965")
	_box(swing, Vector3(0.76, 0.085, 0.35), Vector3(0, 0.57, 0), "be985e", true)
	# Decorative sand beneath the swing; the physics seat is stationary this sprint.
	_floor(Vector2(2.3, 1.75), at + Vector3(0, 0.035, 0), "b9ac84")


func _garden(at: Vector3, style: int) -> void:
	var bed := Node3D.new()
	add_child(bed)
	bed.position = at
	_box(bed, Vector3(1.88, 0.30, 1.36), Vector3(0, 0.15, 0), "a78562", true)
	_box(bed, Vector3(1.70, 0.045, 1.17), Vector3(0, 0.318, 0), "82715c")
	for i in range(6):
		var pos := Vector3(-0.56 + (i % 3) * 0.56, 0.34, -0.30 if i < 3 else 0.30)
		_sphere(bed, pos + Vector3(0, 0.14, 0), 0.21, "749459", Vector3(1.05, 0.80, 1.0))
		_sphere(bed, pos + Vector3(0.05, 0.31, 0), 0.09, ["e6bc65", "d18875", "b9a6c4"][(i + style) % 3])
		_box(bed, Vector3(0.035, 0.45, 0.035), pos + Vector3(0.17, 0.14, 0.10), "a18a66")


func _roof(house: Node3D, width: float, depth: float, height: float, roof_color: String, body_color: String, style: int = 0, detailed: bool = true) -> void:
	var run: float = depth / 2 + 0.37
	var rise: float = [1.22, 1.58, 1.04, 1.74][style % 4]
	var panel_depth: float = sqrt(run * run + rise * rise)
	var angle: float = rad_to_deg(atan2(rise, run))
	for side in [-1.0, 1.0]:
		_box(house, Vector3(width + 0.63, 0.16, panel_depth), Vector3(0, height + rise / 2, side * run / 2), roof_color, false, Vector3(side * angle, 0, 0))
		if detailed:
			var seam := Color(roof_color).darkened(0.10).to_html(false)
			for n in range(1, 7):
				var t: float = float(n) / 7.0
				_box(house, Vector3(width + 0.57, 0.025, 0.038), Vector3(0, height + rise * (1.0 - t) + 0.085, side * run * t), seam, false, Vector3(side * angle, 0, 0))
			_box(house, Vector3(width + 0.68, 0.13, 0.12), Vector3(0, height + 0.005, side * run), TRIM, false, Vector3(side * angle, 0, 0))
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		# Two faces are drawn so no backface issue from opposite roof sides.
		for v in [
			Vector3(side * width / 2, height, -depth / 2),
			Vector3(side * width / 2, height, depth / 2),
			Vector3(side * width / 2, height + rise, 0),
			Vector3(side * width / 2, height + rise, 0),
			Vector3(side * width / 2, height, depth / 2),
			Vector3(side * width / 2, height, -depth / 2)
		]:
			st.add_vertex(v)
		st.generate_normals()
		var face := MeshInstance3D.new()
		face.mesh = st.commit()
		face.material_override = _material(body_color)
		house.add_child(face)
	if detailed:
		_box(house, Vector3(width + 0.65, 0.12, 0.21), Vector3(0, height + rise + 0.09, 0), Color(roof_color).lightened(0.08).to_html(false))
		if style % 3 != 2:
			var chimney_x := width * (0.29 if style % 2 == 0 else -0.29)
			var chimney_z := -0.93
			var roof_y := height + rise * (1.0 - absf(chimney_z) / run)
			_box(house, Vector3(0.65, 1.12, 0.60), Vector3(chimney_x, roof_y + 0.42, chimney_z), "a87864")
			_box(house, Vector3(0.78, 0.12, 0.72), Vector3(chimney_x, roof_y + 1.02, chimney_z), "b4a092")
			for n in range(4):
				_box(house, Vector3(0.66, 0.022, 0.62), Vector3(chimney_x, roof_y + 0.10 + n * 0.24, chimney_z), "c6a791")


func _window(parent: Node3D, at: Vector3, width: float, rear: bool = false) -> void:
	var direction: float = -1.0 if rear else 1.0
	_box(parent, Vector3(width + 0.18, 1.22, 0.11), at + Vector3(0, 0, direction * 0.04), TRIM)
	var glass: Node3D = _box(parent, Vector3(width - 0.05, 1.0, 0.12), at + Vector3(0, 0, direction * 0.07), "6f969f")
	(glass.get_child(0) as MeshInstance3D).material_override = _window_glass
	_box(parent, Vector3(0.075, 1.02, 0.14), at + Vector3(0, 0, direction * 0.11), TRIM)
	_box(parent, Vector3(width - 0.03, 0.07, 0.14), at + Vector3(0, 0, direction * 0.11), TRIM)
	_box(parent, Vector3(width + 0.28, 0.10, 0.23), at + Vector3(0, -0.58, direction * 0.13), TRIM)


func _fence_line(start: Vector3, stop: Vector3, height: float = 1.05) -> void:
	var difference: Vector3 = stop - start
	var length: float = difference.length()
	if length < 0.2:
		return
	var fence := Node3D.new()
	add_child(fence)
	fence.position = (start + stop) * 0.5
	fence.rotation.y = atan2(-difference.z, difference.x)
	# Continuous box collision makes navigation reliable. Top is low enough to leap.
	_box(fence, Vector3(length, height, 0.13), Vector3(0, height / 2, 0), FENCE, true)
	for i in range(int(length / 0.54) + 1):
		var x: float = -length / 2.0 + 0.15 + i * 0.54
		if x <= length / 2.0:
			_box(fence, Vector3(0.035, height * 0.93, 0.018), Vector3(x, height * 0.50, 0.074), "9f866e")
	for x in [-length / 2.0, length / 2.0]:
		_box(fence, Vector3(0.17, height + 0.13, 0.20), Vector3(x, (height + 0.13) / 2.0, 0), "d4b58e")


func _tree(at: Vector3, scale_factor: float = 1.0) -> void:
	var tree := Node3D.new()
	add_child(tree)
	tree.position = at
	var trunk_height: float = 3.1 * scale_factor
	_cylinder(tree, Vector3(0, trunk_height / 2, 0), trunk_height, 0.17 * scale_factor, 0.32 * scale_factor, "806244", true)
	_sphere(tree, Vector3(0, 3.6, 0) * scale_factor, 1.61 * scale_factor, "557c57", Vector3(1.05, 0.88, 1.0))
	_sphere(tree, Vector3(-0.95, 2.95, 0.65) * scale_factor, 1.13 * scale_factor, "6a925d")
	_sphere(tree, Vector3(0.85, 3.05, -0.50) * scale_factor, 1.15 * scale_factor, "789c61")
	_sphere(tree, Vector3(0.3, 4.57, 0.11) * scale_factor, 1.2 * scale_factor, "7ba464", Vector3(1.05, 0.8, 1.05))


func _bush(parent: Node3D, at: Vector3, radius: float, color: String) -> void:
	for i in range(3):
		_sphere(parent, at + Vector3((i - 1) * radius * 0.60, radius * 0.55, 0), radius * (0.7 if i != 1 else 0.92), color, Vector3(1.0, 0.8, 1.0))


func _shed(at: Vector3, side: float, roof_color: String) -> void:
	var shed := Node3D.new()
	add_child(shed)
	shed.position = at
	shed.rotation_degrees.y = 180.0 if side > 0 else 0.0
	# Open-faced lean-to, so hiders may enter and no door interaction is needed.
	_box(shed, Vector3(2.24, 2.1, 0.15), Vector3(0, 1.05, -1.0), "ab8e72", true)
	for sx in [-1.0, 1.0]:
		_box(shed, Vector3(0.15, 2.1, 2.03), Vector3(sx * 1.05, 1.05, 0), "b69b85", true)
	_box(shed, Vector3(2.53, 0.15, 2.33), Vector3(0, 2.18, 0), roof_color, true, Vector3(6, 0, 0))
	_box(shed, Vector3(2.2, 0.06, 1.9), Vector3(0, 0.03, 0), "b8a68e")


func _park(side: float) -> void:
	# Leave wide running lanes around the center path and activity anchor.
	_floor(Vector2(15.0, 23.0), Vector3(0, 0.015, side * 18), "9db07b")
	_floor(Vector2(1.6, 26.6), Vector3(0, 0.027, side * 18.1), "cfbf9e")
	for x in [-7.1, 7.1]:
		_tree(Vector3(x, 0, side * 26.5), 1.15)
	_bush(self, Vector3(-6.2, 0, side * 9.6), 0.7, "6f935e")
	_bush(self, Vector3(6.2, 0, side * 9.6), 0.7, "7b9a61")
	_bench(Vector3(-5.3, 0, side * 8.5), 0 if side < 0 else 180)
	_bench(Vector3(5.2, 0, side * 26.0), 180 if side < 0 else 0)
	if side < 0:
		_clubhouse()
		var sign_root := Node3D.new()
		add_child(sign_root)
		sign_root.position = Vector3(-4.0, 0, -16)
		_box(sign_root, Vector3(0.15, 1.20, 0.15), Vector3(-0.60, 0.60, 0), "8c6e51")
		_box(sign_root, Vector3(0.15, 1.20, 0.15), Vector3(0.60, 0.60, 0), "8c6e51")
		_box(sign_root, Vector3(1.80, 0.52, 0.12), Vector3(0, 1.38, 0), "8d6b51")
		_label(sign_root, Vector3(0, 1.38, 0.095), "CLUBHOUSE", 0.006, false)
		_label(sign_root, Vector3(0, 1.38, -0.095), "CLUBHOUSE", 0.006, false).rotation_degrees.y = 180
		_crate(Vector3(-5.7, 0, -18.6), "ClubhouseCrate")
		_trash_can(Vector3(6.2, 0, -18.5), "ParkTrash", "6a8272")
	else:
		# A small asphalt half-court, original chalk paint, play structure.
		_floor(Vector2(6.2, 9.0), Vector3(3.6, 0.03, 18.2), "7e8180")
		for sx in [-1.0, 1.0]:
			_floor(Vector2(0.06, 8.5), Vector3(3.6 + sx * 2.82, 0.046, 18.2), "e8debb")
		_floor(Vector2(5.65, 0.06), Vector3(3.6, 0.046, 13.98), "e8debb")
		_floor(Vector2(5.65, 0.06), Vector3(3.6, 0.046, 22.44), "e8debb")
		_floor(Vector2(2.5, 0.06), Vector3(3.6, 0.048, 19.65), "e8debb")
		_cylinder(self, Vector3(3.6, 1.6, 22.5), 3.2, 0.1, 0.1, "8b918f", true)
		_box(self, Vector3(1.45, 0.85, 0.09), Vector3(3.6, 2.98, 22.28), "d1e3dc")
		_box(self, Vector3(0.58, 0.33, 0.025), Vector3(3.6, 2.94, 22.218), "bc7963")
		_ring_visual(Vector3(3.6, 2.70, 21.95), 0.35, "d8724e")
		_ball(Vector3(2.75, 0.0, 16.7), "Basketball", "d48b4c", 0.24)
		_play_structure(Vector3(-4.1, 0, 19.4))
		_ball(Vector3(-4.7, 0, 24.0), "PlaygroundBall", "dfb754", 0.31)


func _bench(at: Vector3, yaw: float) -> void:
	var bench := Node3D.new()
	add_child(bench)
	bench.position = at
	bench.rotation_degrees.y = yaw
	for sx in [-1.0, 1.0]:
		_box(bench, Vector3(0.18, 0.45, 0.56), Vector3(sx * 0.73, 0.225, 0), "626f69", true)
	_box(bench, Vector3(1.88, 0.10, 0.58), Vector3(0, 0.49, 0), "b99369", true)
	for i in range(2):
		_box(bench, Vector3(1.88, 0.14, 0.09), Vector3(0, 0.73 + 0.18 * i, -0.28), "b99369", true)


func _clubhouse() -> void:
	var club := Node3D.new()
	club.name = "Clubhouse"
	add_child(club)
	club.position = Vector3(-3.85, 0, -23.9)
	var deck_y := 1.70
	_box(club, Vector3(3.4, 0.18, 3.0), Vector3(0, deck_y, 0), "a8855e", true)
	for x in [-1.45, 1.45]:
		for z in [-1.25, 1.25]:
			_box(club, Vector3(0.23, 3.7, 0.23), Vector3(x, 1.85, z), "806344", true)
	_box(club, Vector3(3.4, 0.82, 0.13), Vector3(0, deck_y + 0.50, -1.42), "a7a17c", true)
	for sx in [-1.0, 1.0]:
		_box(club, Vector3(0.13, 0.82, 3.0), Vector3(sx * 1.60, deck_y + 0.50, 0), "a7a17c", true)
	_box(club, Vector3(3.8, 0.14, 3.5), Vector3(0, 3.63, 0), "7d8e68", true, Vector3(-4, 0, 0))
	# Ramp starts flush with terrain, runs toward the open deck.
	var run := 4.7
	var rise := deck_y + 0.09
	var ramp_len := sqrt(run * run + rise * rise)
	var pitch := rad_to_deg(atan2(rise, run))
	_box(club, Vector3(1.45, 0.14, ramp_len), Vector3(0, rise / 2.0, 1.50 + run / 2.0), "bda073", true, Vector3(pitch, 0, 0))
	for i in range(6):
		_sphere(club, Vector3(-1.35 + 0.54 * i, 3.27, 1.40), 0.10, ["d47b6b", "e6ba63", "9ab4b6"][i % 3])
	_label(club, Vector3(0, 3.12, 1.48), "NO GROWN-UPS", 0.0065)


func _play_structure(at: Vector3) -> void:
	var play := Node3D.new()
	add_child(play)
	play.position = at
	for x in [-1.28, 1.28]:
		for z in [-1.06, 1.06]:
			_cylinder(play, Vector3(x, 1.32, z), 2.64, 0.095, 0.095, "ba8e5a", true)
	_box(play, Vector3(2.78, 0.13, 2.35), Vector3(0, 1.15, 0), "9e7955", true)
	_box(play, Vector3(2.90, 0.12, 2.45), Vector3(0, 2.62, 0), "ac6e6c")
	for s in [-1.0, 1.0]:
		_box(play, Vector3(0.10, 0.7, 2.3), Vector3(s * 1.32, 1.52, 0), "6492a0", true)
	# Ramp/slide is traversable in either direction.
	var rlen := sqrt(3.4 * 3.4 + 1.22 * 1.22)
	_box(play, Vector3(1.02, 0.10, rlen), Vector3(0, 0.61, 2.85), "d1a448", true, Vector3(rad_to_deg(atan2(1.22, 3.4)), 0, 0))
	_box(play, Vector3(1.2, 0.30, 0.15), Vector3(0, 1.32, -1.1), "6f94a2")


func _ring_visual(at: Vector3, radius: float, color: String) -> void:
	for i in range(12):
		var angle: float = TAU * float(i) / 12.0
		var p := at + Vector3(cos(angle) * radius, 0, sin(angle) * radius)
		_box(self, Vector3(0.20, 0.045, 0.045), p, color, false, Vector3(0, -rad_to_deg(angle) - 90, 0))


func _alleys() -> void:
	for side in [-1.0, 1.0]:
		# Small boulevard trees behind the houses frame alley routes.
		for x in [-43.0, -24.0, 24.0, 43.0]:
			_tree(Vector3(x, 0, side * 33.3), 0.83)
		_floor(Vector2(3.0, 1.4), Vector3(0, 0.02, side * 31.0), "c6b59b")


func _street_furniture() -> void:
	for side in [-1.0, 1.0]:
		for x in [-40.0, -8.1, 8.1, 40.0]:
			_streetlamp(Vector3(x, 0, side * 5.7), side)
		for x in [-26.0, 26.0]:
			_tree(Vector3(x, 0, side * 7.8), 0.92)
		_hydrant(Vector3(-3.5, 0, side * 5.8))
		_hydrant(Vector3(23.5, 0, side * 5.8))
	for x in [-43.0, 43.0]:
		_street_sign(Vector3(x, 0, -5.7), "MAPLEWOOD")
	_ball(Vector3(-1.7, 0, 11.8), "Kickball", "cb716c", 0.25)


func _streetlamp(at: Vector3, side: float) -> void:
	var lamp := Node3D.new()
	add_child(lamp)
	lamp.position = at
	_cylinder(lamp, Vector3(0, 0.20, 0), 0.40, 0.19, 0.27, "777d72", true)
	_cylinder(lamp, Vector3(0, 2.45, 0), 4.8, 0.075, 0.12, "69756d", true)
	_cylinder(lamp, Vector3(0, 4.76, -side * 0.38), 0.82, 0.058, 0.065, "69756d", false, Vector3(90, 0, 0))
	_box(lamp, Vector3(0.38, 0.15, 0.53), Vector3(0, 4.74, -side * 0.78), "747d70")
	# Glass panel shares emissive dusk material; physical lights appear at curfew.
	var glass_node: Node3D = _box(lamp, Vector3(0.29, 0.08, 0.42), Vector3(0, 4.64, -side * 0.78), "c5bda8")
	(glass_node.get_child(0) as MeshInstance3D).material_override = _lamp_glass
	var light := OmniLight3D.new()
	lamp.add_child(light)
	light.position = Vector3(0, 4.50, -side * 0.78)
	light.light_color = Color("#ffd294")
	light.light_energy = 2.4
	light.omni_range = 9.5
	light.omni_attenuation = 1.35
	light.shadow_enabled = false
	light.visible = false
	_lamps.append(light)


func _hydrant(at: Vector3) -> void:
	var hydrant := Node3D.new()
	add_child(hydrant)
	hydrant.position = at
	_cylinder(hydrant, Vector3(0, 0.32, 0), 0.64, 0.17, 0.22, "b65e55", true)
	_sphere(hydrant, Vector3(0, 0.66, 0), 0.19, "bf7360", Vector3(1, 0.60, 1))
	_cylinder(hydrant, Vector3(0, 0.42, 0), 0.58, 0.10, 0.10, "ca7460", false, Vector3(0, 0, 90))


func _street_sign(at: Vector3, content: String) -> void:
	var signpost := Node3D.new()
	add_child(signpost)
	signpost.position = at
	_cylinder(signpost, Vector3(0, 1.2, 0), 2.4, 0.055, 0.055, "999e94")
	_box(signpost, Vector3(1.8, 0.32, 0.075), Vector3(0, 2.25, 0), "597a70")
	_label(signpost, Vector3(0, 2.25, 0.045), content + "  DR.", 0.005)
	_label(signpost, Vector3(0, 2.25, -0.045), content + "  DR.", 0.005).rotation_degrees.y = 180


func _comedy_and_hiding() -> void:
	_trampoline()
	_cardboard_fort(Vector3(-22.0, 0, 15.5), 180.0, "FortCardboardNorth")
	_cardboard_fort(Vector3(24.7, 0, -15.8), 0.0, "FortCardboardSouth")
	_play_tunnel(Vector3(-2.9, 0, 26.3))
	_hedge(Vector3(-39.7, 0, 14.5), 90.0)
	_hedge(Vector3(40.0, 0, -14.6), 90.0)
	_fence_bridge(22.0, 18.5)
	_fence_bridge(-26.0, -18.5)
	_rolling_tire(Vector3(6.5, 0, 12.9), "PlaygroundSpareTire")
	_rolling_tire(Vector3(-37.2, 0, -10.4), "GarageSpareTire")


func _trampoline() -> void:
	var tramp := Node3D.new()
	tramp.name = "Trampoline"
	add_child(tramp)
	tramp.position = Vector3(TRAMPOLINE_CENTER.x, 0, TRAMPOLINE_CENTER.z)
	var deck := _cylinder(tramp, Vector3(0, 0.35, 0), 0.14, TRAMPOLINE_RADIUS, TRAMPOLINE_RADIUS, "4a5566", true) as StaticBody3D
	var spring_material := PhysicsMaterial.new()
	spring_material.bounce = 0.95
	spring_material.friction = 0.68
	spring_material.absorbent = false
	deck.physics_material_override = spring_material
	for n in range(24):
		var angle: float = TAU * float(n) / 24.0
		_box(tramp, Vector3(0.40, 0.11, 0.19), Vector3(cos(angle) * 1.42, 0.39, sin(angle) * 1.42), "8cabaf" if n % 2 == 0 else "6b9ca4", false, Vector3(0, -rad_to_deg(angle) - 90, 0))
	for n in range(6):
		var angle: float = TAU * n / 6.0
		_cylinder(tramp, Vector3(cos(angle) * 1.16, 0.16, sin(angle) * 1.16), 0.32, 0.07, 0.08, "aab4af")
	_box(tramp, Vector3(0.92, 0.12, 0.82), Vector3(0, 0.06, 1.72), "909f9d", true)
	_box(tramp, Vector3(0.92, 0.23, 0.58), Vector3(0, 0.115, 1.50), "788f90", true)
	# Physical pad is the only launch zone; this poleside sign does not block LOS.
	_box(tramp, Vector3(0.09, 1.1, 0.09), Vector3(1.9, 0.55, 0), "a09576")
	_label(tramp, Vector3(1.9, 1.25, 0), "BOUNCE!", 0.005, true)


func _cardboard_fort(at: Vector3, yaw: float, name_of_fort: String) -> void:
	var fort := Node3D.new()
	fort.name = name_of_fort
	add_child(fort)
	fort.position = at
	fort.rotation_degrees.y = yaw
	# Open-ended crouch hideout. Interior width 1.74m, clearance 1.14m.
	_box(fort, Vector3(2.04, 1.38, 0.11), Vector3(0, 0.69, -1.15), "b8956c", true)
	for sx in [-1.0, 1.0]:
		_box(fort, Vector3(0.13, 1.38, 2.28), Vector3(sx * 0.96, 0.69, 0), "c6a477", true)
		_box(fort, Vector3(0.04, 1.36, 2.30), Vector3(sx * 1.04, 0.68, 0), "c6a477")
		_box(fort, Vector3(0.095, 0.86, 0.95), Vector3(sx * 1.02, 0.77, -0.30), "ae8057", false)
	_box(fort, Vector3(2.19, 0.10, 2.49), Vector3(0, 1.19, 0), "d2b68d", true)
	_box(fort, Vector3(0.19, 0.025, 2.42), Vector3(0, 1.25, 0), "a38661")
	_box(fort, Vector3(2.14, 0.028, 0.20), Vector3(0, 1.25, -0.10), "a38661")
	_box(fort, Vector3(2.0, 0.20, 0.11), Vector3(0, 1.28, 1.17), "bd986a")
	_label(fort, Vector3(0, 1.33, 1.235), "SECRET BASE", 0.0045)
	# Scattered marker-color stripes evoke a homemade cardboard hideout.
	_box(fort, Vector3(0.56, 0.10, 0.015), Vector3(-0.55, 0.54, -1.213), "a6645d", false, Vector3(0, 0, 15))
	_box(fort, Vector3(0.44, 0.10, 0.015), Vector3(0.40, 0.83, -1.213), "69888d", false, Vector3(0, 0, -12))


func _play_tunnel(at: Vector3) -> void:
	var tunnel := Node3D.new()
	tunnel.name = "PlaygroundTunnel"
	add_child(tunnel)
	tunnel.position = at
	# Open on both ends and wide enough for the crouched capsule.
	for side in [-1.0, 1.0]:
		_box(tunnel, Vector3(0.15, 1.29, 2.84), Vector3(side * 0.74, 0.645, 0), "dbad55", true)
	_box(tunnel, Vector3(1.63, 0.16, 2.92), Vector3(0, 1.23, 0), "d6a54f", true)
	for z in [-1.32, -0.64, 0, 0.64, 1.32]:
		_box(tunnel, Vector3(1.74, 0.11, 0.12), Vector3(0, 1.34, z), "6e979e")
		for sx in [-1.0, 1.0]:
			_box(tunnel, Vector3(0.12, 1.32, 0.12), Vector3(sx * 0.84, 0.65, z), "6e979e")


func _hedge(at: Vector3, yaw: float) -> void:
	var hedge := Node3D.new()
	add_child(hedge)
	hedge.position = at
	hedge.rotation_degrees.y = yaw
	# Deliberate solid hiding cover; collider stays under the rounded foliage.
	_box(hedge, Vector3(3.3, 1.48, 0.92), Vector3(0, 0.74, 0), "648452", true)
	for i in range(6):
		_sphere(hedge, Vector3(-1.38 + i * 0.55, 1.38, 0), 0.58, ["7b9a5c", "6e9057"][i % 2], Vector3(1.0, 0.74, 0.91))


func _fence_bridge(x: float, z: float) -> void:
	# A two-way shortcut over a real fence, slope under 25 degrees.
	var bridge := Node3D.new()
	add_child(bridge)
	bridge.position = Vector3(x, 0, z)
	var rise := 1.16
	var run := 2.70
	var pitch := rad_to_deg(atan2(rise, run))
	var ramp_len := sqrt(rise * rise + run * run)
	_box(bridge, Vector3(0.68, 0.12, 1.55), Vector3(0, 1.10, 0), "a7855d", true)
	for side in [-1.0, 1.0]:
		_box(bridge, Vector3(ramp_len, 0.13, 1.48), Vector3(side * (0.34 + run * 0.5), rise / 2.0, 0), "c4a57c", true, Vector3(0, 0, -side * pitch))
		for n in range(6):
			var fraction: float = float(n + 1) / 7.0
			_box(bridge, Vector3(0.055, 0.018, 1.43), Vector3(side * (0.34 + run * fraction), rise * (1.0 - fraction) + 0.075, 0), "aa8c64", false, Vector3(0, 0, -side * pitch))


func _rolling_tire(at: Vector3, name_of_prop: String) -> void:
	var shape := CylinderShape3D.new()
	shape.radius = 0.50
	shape.height = 0.28
	var body := _rigid(name_of_prop, at + Vector3(0, 0.54, 0), shape, 2.1)
	body.rotation_degrees.z = 90.0
	body.physics_material_override.friction = 0.82
	body.physics_material_override.bounce = 0.38
	var tire_mesh := TorusMesh.new()
	tire_mesh.inner_radius = 0.27
	tire_mesh.outer_radius = 0.50
	tire_mesh.rings = 12
	tire_mesh.ring_segments = 16
	var tire := MeshInstance3D.new()
	tire.mesh = tire_mesh
	tire.material_override = _material("454a4b")
	body.add_child(tire)
	for n in range(12):
		var angle: float = TAU * n / 12.0
		_box(body, Vector3(0.18, 0.14, 0.10), Vector3(cos(angle) * 0.45, 0, sin(angle) * 0.45), "575b58", false, Vector3(0, -rad_to_deg(angle) - 90, 0))


func _boundary() -> void:
	for side in [-1.0, 1.0]:
		_fence_line(Vector3(-46.2, 0, 34.8 * side), Vector3(46.2, 0, 34.8 * side), 0.90)
		_fence_line(Vector3(46.2 * side, 0, -34.8), Vector3(46.2 * side, 0, 34.8), 0.90)
		# Invisible catch wall beyond boundary: no falling out of the prototype map.
		_invisible_wall(Vector3(47.0 * side, 2.2, 0), Vector3(0.4, 4.4, 71.2))
		_invisible_wall(Vector3(0, 2.2, 35.0 * side), Vector3(95.0, 4.4, 0.4))


func _invisible_wall(at: Vector3, size: Vector3) -> void:
	var wall := StaticBody3D.new()
	add_child(wall)
	wall.position = at
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	wall.add_child(collider)


func _rigid(name_of_prop: String, at: Vector3, shape: Shape3D, mass: float) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.name = name_of_prop
	body.mass = mass
	var physics_material := PhysicsMaterial.new()
	physics_material.friction = 0.65
	physics_material.bounce = 0.20
	body.physics_material_override = physics_material
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	add_child(body)
	body.position = at
	body.add_to_group("grabbable")
	body.add_to_group("grab_prop")
	return body


func _trash_can(at: Vector3, name_of_prop: String, color: String) -> void:
	var shape := CylinderShape3D.new()
	shape.radius = 0.35
	shape.height = 0.93
	var body := _rigid(name_of_prop, at + Vector3(0, 0.49, 0), shape, 2.5)
	_cylinder(body, Vector3(0, 0, 0), 0.84, 0.32, 0.28, color)
	_cylinder(body, Vector3(0, 0.43, 0), 0.12, 0.35, 0.35, "4c615a")
	_box(body, Vector3(0.16, 0.045, 0.09), Vector3(0, 0.51, 0), "465750")
	for i in range(6):
		var angle: float = TAU * i / 6.0
		_box(body, Vector3(0.028, 0.72, 0.045), Vector3(cos(angle) * 0.30, -0.02, sin(angle) * 0.30), "99a39a", false, Vector3(0, -rad_to_deg(angle), 0))


func _crate(at: Vector3, name_of_prop: String) -> void:
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.70, 0.55, 0.67)
	var body := _rigid(name_of_prop, at + Vector3(0, 0.30, 0), shape, 1.65)
	_box(body, shape.size, Vector3.ZERO, "b48b63")
	for z in [-0.34, 0.34]:
		_box(body, Vector3(0.06, 0.61, 0.035), Vector3(-0.27, 0, z), "936b50")
		_box(body, Vector3(0.06, 0.61, 0.035), Vector3(0.27, 0, z), "936b50")
		_box(body, Vector3(0.73, 0.06, 0.035), Vector3(0, -0.24, z), "936b50")
		_box(body, Vector3(0.73, 0.06, 0.035), Vector3(0, 0.24, z), "936b50")


func _ball(at: Vector3, name_of_prop: String, color: String, radius: float) -> void:
	var shape := SphereShape3D.new()
	shape.radius = radius
	var body := _rigid(name_of_prop, at + Vector3(0, radius + 0.04, 0), shape, 0.45)
	body.physics_material_override.bounce = 0.62
	_sphere(body, Vector3.ZERO, radius, color)
