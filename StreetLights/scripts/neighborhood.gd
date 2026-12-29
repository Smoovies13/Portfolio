extends Node3D
## Original procedural blockout for Street Lights. Measurements are in meters.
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

var _materials: Dictionary = {}
var _built: bool = false
var _sun: DirectionalLight3D
var _environment: Environment
var _sky_material: ProceduralSkyMaterial
var _lamps: Array[OmniLight3D] = []
var _lamp_glass: StandardMaterial3D
var _window_glass: StandardMaterial3D
var _evening: float = 0.0


func build() -> void:
	if _built:
		return
	_built = true
	_setup_light()
	_ground()
	for i in range(8):
		_house_lot(i)
	_park(1.0)
	_park(-1.0)
	_alleys()
	_street_furniture()
	_comedy_and_hiding()
	_boundary()
	_batch_static_visuals()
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
	_environment.ambient_light_energy = lerpf(0.76, 0.62, gold_to_dusk)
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
		var dimensions := Vector3.ONE
		if visual.mesh is BoxMesh:
			kind = "box"
			dimensions = (visual.mesh as BoxMesh).size
		elif visual.mesh is SphereMesh:
			kind = "sphere"
			var sphere := visual.mesh as SphereMesh
			dimensions = Vector3(sphere.radius, sphere.height * 0.5, sphere.radius)
		else:
			continue
		var batch_key: String = kind + str(visual.material_override.get_instance_id())
		if not groups.has(batch_key):
			groups[batch_key] = {"material": visual.material_override, "kind": kind, "transforms": [], "nodes": []}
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
		batch.mesh = box_mesh if entry["kind"] == "box" else sphere_mesh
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
		_box(house, Vector3(width + 0.025, 0.025, 0.04), Vector3(0, y, front + 0.025), TRIM)
		_box(house, Vector3(width + 0.025, 0.025, 0.04), Vector3(0, y, -front - 0.025), TRIM)
	for sign_x in [-1.0, 1.0]:
		_box(house, Vector3(0.12, height, 0.12), Vector3(sign_x * width / 2.0, height / 2.0, front + 0.015), TRIM)
	# Roof with a simple closed gable and pitched overhang.
	_roof(house, width, depth, height, roof_color, body_color)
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
	# Freestanding home mailbox sign faces the viewer at any angle.
	var marker := Node3D.new()
	marker.name = "HomeMarker%02d" % (index + 1)
	add_child(marker)
	marker.position = home + Vector3(-2.15, 0, side * 0.8)
	_box(marker, Vector3(0.13, 1.05, 0.14), Vector3(0, 0.53, 0), "d5c2a4", true)
	_box(marker, Vector3(0.60, 0.28, 0.34), Vector3(0, 1.03, 0), body_color)
	_box(marker, Vector3(0.11, 0.18, 0.06), Vector3(0.23, 1.18, 0.19), "bc6251")
	_label(marker, Vector3(0, 1.65, 0), "HOME %d" % (index + 1), 0.008, true)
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


func _roof(house: Node3D, width: float, depth: float, height: float, roof_color: String, body_color: String) -> void:
	var run: float = depth / 2 + 0.37
	var rise: float = 1.35
	var panel_depth: float = sqrt(run * run + rise * rise)
	var angle: float = rad_to_deg(atan2(rise, run))
	for side in [-1.0, 1.0]:
		_box(house, Vector3(width + 0.63, 0.16, panel_depth), Vector3(0, height + rise / 2, side * run / 2), roof_color, false, Vector3(side * angle, 0, 0))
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
