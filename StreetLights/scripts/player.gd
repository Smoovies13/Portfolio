extends CharacterBody3D
## Predictable capsule locomotion and a real jointed passive ragdoll fallback.
## Upright limbs use spring animation; the rigid bodies take over temporarily on a flop.
const PhysicalFlop := preload("res://scripts/physical_flop.gd")
const CharacterStyle := preload("res://scripts/character_style.gd")

signal grab_requested(hand: int, prop: RigidBody3D)
signal release_requested(hand: int)
signal throw_requested(hand: int)
signal player_contact_requested(target_id: int, tug: bool)
signal audio_cue(cue: String, position: Vector3)

const WALK := 5.2
const SPRINT := 8.0
const CROUCH := 2.6
const JUMP := 5.7
const REACH := 2.2
const MAX_PITCH := 1.43

var slot: int = 0
var display_name: String = "Kid"
var is_local: bool = false
var controls_enabled: bool = false
var network_pitch: float = 0.0
var visual_flop: float = 0.0
var ragdoll_count: int = 0
var hands: int = 0
var world_map: Node3D
var _physical_ragdoll = null
var _recovery_cooldown := 0.0
var _rag_safe_position := Vector3.ZERO
var _last_ground_pos := Vector3.ZERO
var _name_tag: Label3D
var crouched_pose := false
var _remote_rag_linger := 0.0
var _target_pos: Vector3
var _target_yaw: float
var _target_pitch: float
var _target_vel: Vector3
var _has_target: bool = false
var _phase: float = 0.0
var _stumble: float = 0.0
var _flail_seed: float = 0.0
var _previous_grounded: bool = true
var _previous_velocity: Vector3
var _look: Node3D
var _body: Node3D
var _camera: Camera3D
var _collider: CollisionShape3D
var _capsule: CapsuleShape3D
var _arm_meshes: Array[MeshInstance3D] = []
var _arm_elbows := [Vector3.ZERO, Vector3.ZERO]
var _arm_hands := [Vector3.ZERO, Vector3.ZERO]
var _arm_evel := [Vector3.ZERO, Vector3.ZERO]
var _arm_hvel := [Vector3.ZERO, Vector3.ZERO]
var _leg_meshes: Array[MeshInstance3D] = []
var _shoes: Array[Node3D] = []
var _hands_meshes: Array[Node3D] = []
var _style: Dictionary = {}
var _face: Dictionary = {}
var _expression_time := 0.0
var _step_clock := 0.0
var _wet_turn_cooldown := 0.0
var _rag_ground_impact := false
var _shirt: StandardMaterial3D
var _skin: StandardMaterial3D
var _pants: StandardMaterial3D
var _shoe_material: StandardMaterial3D

func _ready() -> void:
	add_to_group("street_player")
	collision_layer = 2
	collision_mask = 1 if is_local else 0
	_capsule = CapsuleShape3D.new()
	_capsule.radius = 0.30
	_capsule.height = 1.55
	_collider = CollisionShape3D.new()
	_collider.shape = _capsule
	_collider.position.y = 0.775
	add_child(_collider)
	floor_snap_length = 0.30
	floor_max_angle = deg_to_rad(48.0)
	_flail_seed = float(slot) * 1.6
	_look = Node3D.new()
	_look.name = "Look"
	_look.position.y = 1.49
	add_child(_look)
	if is_local:
		_camera = Camera3D.new()
		_camera.name = "Camera"
		_camera.fov = 87.0
		_camera.near = 0.045
		_camera.current = true
		_look.add_child(_camera)
	_build_avatar()
	_last_ground_pos = global_position

func _unhandled_input(event: InputEvent) -> void:
	if not is_local or not controls_enabled:
		return
	if event is InputEventMouseMotion:
		rotation.y -= event.relative.x * 0.0024
		network_pitch = clampf(network_pitch - event.relative.y * 0.0024, -MAX_PITCH, MAX_PITCH)
		_look.rotation.x = network_pitch
	elif event is InputEventMouseButton and not is_flopping():
		var hand: int = -1
		if event.button_index == MOUSE_BUTTON_LEFT:
			hand = 0
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			hand = 1
		if hand < 0:
			return
		if event.pressed:
			hands |= 1 << hand
			_try_grab(hand)
		else:
			hands &= ~(1 << hand)
			release_requested.emit(hand)
	if event.is_action_pressed("throw_prop") and not is_flopping():
		for hand in range(2):
			if (hands & (1 << hand)) != 0:
				throw_requested.emit(hand)
		hands = 0
	if event.is_action_pressed("flop"):
		start_stumble(1.15, aim_direction()*2.3)
	if event.is_action_pressed("shove_player") and not is_flopping():
		player_contact_requested.emit(0, false)

func _physics_process(delta: float) -> void:
	_recovery_cooldown = move_toward(_recovery_cooldown,0.0,delta)
	_wet_turn_cooldown = move_toward(_wet_turn_cooldown,0.0,delta)
	if is_local:
		if is_flopping():
			_tick_physical_flop(delta)
		else:
			_move_local(delta)
	else:
		_animate_remote(delta)
		if is_flopping():
			_remote_rag_linger -= delta
			var anchor: Vector3 = _physical_ragdoll.anchor_position()
			if anchor.distance_to(global_position) > 2.5:
				_physical_ragdoll.shift_world(global_position+Vector3.UP*.65-anchor)
			if _remote_rag_linger <= 0.0 and visual_flop < .35:
				_end_physical_flop(false)
	if not is_flopping():
		_animate_body(delta)
		_tick_footsteps(delta)

func is_flopping() -> bool:
	return is_instance_valid(_physical_ragdoll)

func set_name_tag_visible(value: bool) -> void:
	if is_instance_valid(_name_tag):
		_name_tag.visible = value

func _move_local(delta: float) -> void:
	if not controls_enabled and hands != 0:
		for h in range(2):
			release_requested.emit(h)
		hands = 0
	var grounded := is_on_floor()
	var direction := Vector2.ZERO
	var crouched := false
	var sprinting := false
	if controls_enabled:
		direction = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		crouched = Input.is_action_pressed("crouch")
		sprinting = Input.is_action_pressed("sprint")
	crouched_pose = crouched
	var desired_height := 1.03 if crouched else 1.55
	_capsule.height = move_toward(_capsule.height, desired_height, delta * 3.0)
	_collider.position.y = _capsule.height * 0.5
	_look.position.y = lerpf(_look.position.y, 0.97 if crouched else 1.49, clampf(delta * 15.0, 0.0, 1.0))
	var target_speed := CROUCH if crouched else (SPRINT if sprinting else WALK)
	var desired := global_transform.basis * Vector3(direction.x, 0.0, direction.y)
	if desired.length_squared() > 1.0:
		desired = desired.normalized()
	visual_flop = lerpf(visual_flop, 0.0, clampf(delta * 11.0, 0.0, 1.0))
	var traction := 1.0
	if grounded and is_instance_valid(world_map) and world_map.has_method("get_surface_traction"):
		traction = clampf(float(world_map.call("get_surface_traction",global_position)),.12,1.0)
	var acceleration := (27.0*traction) if grounded else 9.0
	velocity.x = move_toward(velocity.x, desired.x * target_speed, acceleration * delta)
	velocity.z = move_toward(velocity.z, desired.z * target_speed, acceleration * delta)
	if not grounded:
		velocity.y -= 15.0 * delta
	elif controls_enabled and Input.is_action_just_pressed("jump") and not crouched and _stumble <= 0:
		velocity.y = JUMP
		audio_cue.emit("jump",global_position)
	elif velocity.y <= 0.0:
		velocity.y = -0.35
	_previous_velocity = velocity
	move_and_slide()
	# Strong impacts create a visible flop but never spin or roll the camera.
	var horizontal_before := Vector2(_previous_velocity.x, _previous_velocity.z).length()
	# A hard direction change on an activated wet zone can take the feet out.
	if grounded and traction < .45 and sprinting and horizontal_before > 5.8 and desired.length_squared()>.25 and _wet_turn_cooldown<=0.0:
		var horizontal := Vector3(_previous_velocity.x,0,_previous_velocity.z)
		if horizontal.normalized().dot(desired.normalized()) < .2:
			_wet_turn_cooldown = 3.0
			start_stumble(1.0,horizontal*.35)
			audio_cue.emit("slip",global_position)

	var horizontal_after := Vector2(velocity.x, velocity.z).length()
	if _stumble <= 0.0 and sprinting and horizontal_before > 6.5 and horizontal_after < 2.0:
		for i in range(get_slide_collision_count()):
			if absf(get_slide_collision(i).get_normal().y) < 0.40:
				start_stumble(1.05, _previous_velocity * .45)
				break
	if not _previous_grounded and is_on_floor():
		var bounce := 0.0
		if is_instance_valid(world_map) and world_map.has_method("get_bounce_impulse"):
			bounce = float(world_map.call("get_bounce_impulse",global_position,_previous_velocity.y))
		if bounce > 0.0:
			velocity.y = bounce
			audio_cue.emit("bounce",global_position)
			# move_and_slide removes downward velocity on contact; launching off
			# the surface next frame must not be overwritten by the grounded motor.
			global_position.y += .065
		elif _previous_velocity.y < -10.5:
			start_stumble(1.10, Vector3(velocity.x,0,velocity.z))
		elif _previous_velocity.y < -3.3:
			audio_cue.emit("land",global_position)
	if is_on_floor() and not is_flopping():
		_last_ground_pos = global_position

	_previous_grounded = is_on_floor()
	if global_position.y < -10.0:
		global_position = Vector3(0.0, 2.0, 0.0)
		velocity = Vector3.ZERO

func start_stumble(duration: float, impact: Vector3 = Vector3.ZERO) -> void:
	if not is_local or is_flopping() or _recovery_cooldown > 0:
		return
	ragdoll_count += 1
	_stumble = clampf(duration, .65, 1.65)
	visual_flop = 1.0
	_rag_safe_position = _last_ground_pos
	for h in range(2):
		release_requested.emit(h)
	hands = 0
	_begin_physical_flop((velocity+impact).limit_length(12.0))
	collision_mask = 0
	collision_layer = 0

func preview_flop(impact: Vector3 = Vector3.ZERO, duration: float = 1.0) -> void:
	if is_local or is_flopping():
		return
	_remote_rag_linger = clampf(duration,.65,1.65)
	visual_flop = 1.0
	_begin_physical_flop((velocity+impact).limit_length(12.0))

func _begin_physical_flop(impact: Vector3) -> void:
	_body.hide()
	_rag_ground_impact = false
	audio_cue.emit("flop",global_position)
	_physical_ragdoll = PhysicalFlop.new()
	_physical_ragdoll.name = "PhysicalFlop"
	add_child(_physical_ragdoll)
	_physical_ragdoll.build(global_position,global_basis,impact,is_local,_shirt,_skin,_pants,_shoe_material,_style)

func _tick_physical_flop(delta: float) -> void:
	_stumble -= delta
	var anchor: Vector3 = _physical_ragdoll.anchor_position()
	var anchor_vel: Vector3 = _physical_ragdoll.anchor_velocity()
	if not _rag_ground_impact and _physical_ragdoll.pelvis.get_contact_count() > 0:
		_rag_ground_impact = true
		audio_cue.emit("land",anchor)
	if not anchor.is_finite() or global_position.distance_to(anchor)>7.0:
		_stumble = 0.0
	else:
		var target := anchor-Vector3.UP*.43
		global_position = global_position.lerp(target,clampf(delta*10.0,0.0,1.0))
		velocity = anchor_vel.limit_length(12)
	_look.position.y = lerpf(_look.position.y, .87, clampf(delta*7.0,0.0,1.0))
	if _stumble <= 0.0:
		_end_physical_flop(true)

func _recover_position(anchor: Vector3) -> Vector3:
	if not anchor.is_finite():
		return _rag_safe_position
	var state := get_world_3d().direct_space_state
	var offsets := [Vector3.ZERO,Vector3(.65,0,0),Vector3(-.65,0,0),Vector3(0,0,.65),Vector3(0,0,-.65),Vector3(.65,0,.65),Vector3(-.65,0,.65),Vector3(.65,0,-.65),Vector3(-.65,0,-.65),Vector3(1.2,0,0),Vector3(-1.2,0,0)]
	for offset: Vector3 in offsets:
		var point := anchor+offset
		var ray := PhysicsRayQueryParameters3D.create(point+Vector3.UP*.65,point-Vector3.UP*2.4,1,[get_rid()])
		var hit := state.intersect_ray(ray)
		if hit.is_empty() or hit.normal.y < .55:
			continue
		var feet: Vector3 = hit.position + Vector3.UP*.05
		var shape := CapsuleShape3D.new()
		shape.height = 1.48
		shape.radius = .28
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = shape
		query.collision_mask = 1
		query.exclude = [get_rid()]
		query.transform = Transform3D(Basis.IDENTITY,feet+Vector3.UP*.76)
		if state.intersect_shape(query,1).is_empty():
			return feet
	return _rag_safe_position

func _end_physical_flop(recover: bool) -> void:
	if not is_flopping():
		return
	var anchor: Vector3 = _physical_ragdoll.anchor_position()
	if recover and is_local:
		global_position = _recover_position(anchor)
	_physical_ragdoll.queue_free()
	_physical_ragdoll = null
	_body.show()
	_stumble = 0.0
	visual_flop = 0.0
	velocity = Vector3.ZERO
	collision_layer = 2
	collision_mask = 1 if is_local else 0
	_recovery_cooldown = .55

func teleport(pos: Vector3) -> void:
	_end_physical_flop(false)
	global_position = pos
	_last_ground_pos = pos
	_rag_safe_position = pos
	velocity = Vector3.ZERO
	_target_pos = pos
	_has_target = false

func apply_remote(pos: Vector3, yaw: float, pitch: float, vel: Vector3, hand_bits: int, flop: float, count: int, crouch: bool = false) -> void:
	if is_local:
		return
	if not _has_target or global_position.distance_to(pos) > 10.0:
		global_position = pos
		rotation.y = yaw
	_has_target = true
	_target_pos = pos
	_target_yaw = yaw
	_target_pitch = pitch
	_target_vel = vel
	hands = hand_bits & 3
	visual_flop = clampf(flop, 0.0, 1.0)
	if visual_flop > .65 and not is_flopping():
		preview_flop(vel, 1.05)
	elif is_flopping() and visual_flop < .35:
		_remote_rag_linger = 0.0
	ragdoll_count = count
	crouched_pose = crouch

func _animate_remote(delta: float) -> void:
	if not _has_target:
		return
	var blend := clampf(delta * 15.0, 0.0, 1.0)
	global_position = global_position.lerp(_target_pos, blend)
	rotation.y = lerp_angle(rotation.y, _target_yaw, blend)
	network_pitch = lerpf(network_pitch, _target_pitch, blend)
	velocity = velocity.lerp(_target_vel, blend)

func _try_grab(hand: int) -> void:
	var origin := _look.global_position
	var end := origin - _look.global_basis.z * REACH
	var ray := PhysicsRayQueryParameters3D.create(origin, end, 3, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty():
		return
	var collider: Object = hit.get("collider")
	if collider is Node3D and collider.is_in_group("street_player"):
		player_contact_requested.emit(int(str(collider.name)),true)
		return
	var prop := collider as RigidBody3D
	if prop != null and prop.is_in_group("grab_prop"):
		grab_requested.emit(hand, prop)

func aim_direction() -> Vector3:
	var pitch_basis := Basis(Vector3.RIGHT, network_pitch)
	return (global_basis * pitch_basis * Vector3.FORWARD).normalized()

func hold_target(hand: int) -> Vector3:
	var side := -0.30 if hand == 0 else 0.30
	return global_position + Vector3(0.0, 1.25, 0.0) + aim_direction() * 1.28 + global_basis.x * side

func _mat(color: Color, rough: float = 0.86) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = rough
	return material

func _mesh(mesh: Mesh, material: Material, pos: Vector3, owner_node: Node3D) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = pos
	owner_node.add_child(instance)
	if is_local:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance

func _sphere(size: Vector3, material: Material, pos: Vector3, owner_node: Node3D) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	mesh.radial_segments = 12
	mesh.rings = 6
	var instance := _mesh(mesh, material, pos, owner_node)
	instance.scale = size
	return instance

func _limb(material: Material, radius: float) -> MeshInstance3D:
	var tube := CylinderMesh.new()
	tube.height = 1.0
	tube.top_radius = radius
	tube.bottom_radius = radius * 0.92
	tube.radial_segments = 10
	return _mesh(tube, material, Vector3.ZERO, _body)

func _segment(part: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var diff := b - a
	var length := maxf(diff.length(), 0.001)
	var y := diff / length
	var x := y.cross(Vector3.FORWARD)
	if x.length_squared() < 0.0001:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z := x.cross(y).normalized()
	part.transform = Transform3D(Basis(x, y*length, z), (a+b)*0.5)

func _build_avatar() -> void:
	_body = Node3D.new()
	_body.name = "RubberBody"
	add_child(_body)
	_style = CharacterStyle.profile(slot)
	_shirt = CharacterStyle.mat(_style.shirt)
	_skin = CharacterStyle.mat(_style.skin)
	_pants = CharacterStyle.mat(_style.pants)
	_shoe_material = CharacterStyle.mat(_style.shoe)
	display_name = str(_style.name)
	var torso := CapsuleMesh.new()
	torso.radius = .26
	torso.height = .65
	torso.radial_segments = 14
	torso.rings = 7
	var torso_mesh := _mesh(torso,_shirt,Vector3(0,1.02,.03),_body)
	torso_mesh.scale.z = .78
	var shirt_detail := Node3D.new()
	shirt_detail.name = "OutfitDetails"
	shirt_detail.position = Vector3(0,1.02,.03)
	_body.add_child(shirt_detail)
	CharacterStyle.shirt_details(shirt_detail,_style,is_local)
	_sphere(Vector3(.43,.28,.30),_pants,Vector3(0,.71,.02),_body)
	if not is_local:
		_face = CharacterStyle.head(_body,_style,Vector3(0,1.62,-.035))
		var tag := Label3D.new()
		_name_tag = tag
		tag.text = display_name
		tag.position.y = 2.16
		tag.font_size = 38
		tag.outline_size = 9
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.no_depth_test = false
		tag.pixel_size = 0.0045
		add_child(tag)
	var accent := CharacterStyle.mat(_style.accent)
	for hand in range(2):
		var sleeve := _limb(_shirt,.108)
		_arm_meshes.append(sleeve)
		# This band is parented to the scalable limb segment and follows it.
		var cuff_mesh := CylinderMesh.new()
		cuff_mesh.height = .12
		cuff_mesh.top_radius = .112
		cuff_mesh.bottom_radius = .112
		cuff_mesh.radial_segments = 10
		_mesh(cuff_mesh,accent,Vector3(0,.42,0),sleeve)
		_arm_meshes.append(_limb(_skin,.075))
		var side := -1.0 if hand==0 else 1.0
		_hands_meshes.append(CharacterStyle.hand(_body,_style,side,is_local))
		_arm_elbows[hand] = Vector3(side*.32,.94,-.04)
		_arm_hands[hand] = Vector3(side*.34,.69,-.14)
	for i in range(2):
		_leg_meshes.append(_limb(_pants,.124))
		_leg_meshes.append(_limb(_skin if bool(_style.shorts) else _pants,.093))
		_shoes.append(CharacterStyle.shoe(_body,_style,is_local))
	_animate_body(.016)

func _tick_footsteps(delta: float) -> void:
	var speed := Vector2(velocity.x,velocity.z).length()
	var grounded := is_on_floor() if is_local else absf(velocity.y)<1.1
	if speed < 1.45 or not grounded:
		_step_clock = minf(_step_clock,.14)
		return
	_step_clock += delta
	var interval := clampf(.58-speed*.038,.24,.52)
	if crouched_pose:
		interval += .14
	if _step_clock < interval:
		return
	_step_clock = 0.0
	var surface := "asphalt" if absf(global_position.z)<5.5 else "grass"
	if is_instance_valid(world_map) and world_map.has_method("get_footstep_surface"):
		surface = str(world_map.call("get_footstep_surface",global_position))
	audio_cue.emit("step_"+surface,global_position)

func _animate_body(delta: float) -> void:
	var speed := Vector2(velocity.x,velocity.z).length()
	var drive := clampf(speed / 6.0,0.0,1.25)
	_phase += delta * (2.5 + drive*9.0)
	var flop := visual_flop
	_expression_time += delta
	if not _face.is_empty():
		var blink := fposmod(_expression_time+float(slot)*.37,3.7+float(slot%3)*.4)
		var squeeze := .11 if blink>.0 and blink<.105 else 1.0
		for eye in _face.eyes:
			eye.scale.y = lerpf(eye.scale.y,squeeze,clampf(delta*31.0,0.0,1.0))
		_face.mouth.scale.y = lerpf(_face.mouth.scale.y,.85+drive*.80+(.35 if hands else 0.0),clampf(delta*10.0,0.0,1.0))
		_face.root.rotation.z = sin(_phase*.68)*.027*drive
		_face.root.rotation.x = clampf(network_pitch*.19,-.22,.22)
	_body.rotation.z = sin(_phase*.52 + _flail_seed)*.035*drive + sin(_phase*1.45)*.30*flop
	_body.rotation.x = .08*drive + cos(_phase)*.20*flop
	_body.position.y = -0.12*flop + sin(_phase*2.0)*.025*drive - (.36 if crouched_pose else 0.0)
	_body.scale.y = lerpf(_body.scale.y,.80 if crouched_pose else 1.0,clampf(delta*10.0,0.0,1.0))
	for i in range(2):
		var side := -1.0 if i == 0 else 1.0
		var phase := _phase + float(i)*PI
		var shoulder := Vector3(side*.235,1.23,.03)
		var reaching := (hands & (1 << i)) != 0
		var elbow_target := Vector3(side*(.34 + .11*drive),1.01 + sin(phase)*.16*drive,-.13 + cos(phase)*.27*drive)
		var hand_target := Vector3(side*.36,.79 + sin(phase-.8)*.23*drive,-.27 + cos(phase-.9)*.31*drive)
		if reaching:
			var look_dir := Basis(Vector3.RIGHT,network_pitch)*Vector3.FORWARD
			elbow_target = Vector3(side*.38,1.10,-.04) + look_dir*.36
			hand_target = Vector3(side*.31,1.30,0.0) + look_dir*.82
		elif is_local:
			hand_target.z -= .25
			hand_target.y += .20
			elbow_target.z -= .12
			elbow_target.y += .06
		elbow_target += Vector3(side*.20*sin(_phase*2.2),.10*cos(_phase*1.9),.15*sin(_phase*1.5))*flop
		hand_target += Vector3(.29*sin(_phase*2.6+side),.38*cos(_phase*1.6+side),.35*sin(_phase*2.1))*flop
		# Damped springs make the rubber arms follow late without destabilizing the motor.
		_arm_evel[i] = (_arm_evel[i]+(elbow_target-_arm_elbows[i])*delta*75.0) * exp(-delta*7.0)
		_arm_hvel[i] = (_arm_hvel[i]+(hand_target-_arm_hands[i])*delta*68.0) * exp(-delta*5.6)
		_arm_elbows[i] += _arm_evel[i]*delta
		_arm_hands[i] += _arm_hvel[i]*delta
		_segment(_arm_meshes[i*2], shoulder, _arm_elbows[i])
		_segment(_arm_meshes[i*2+1], _arm_elbows[i], _arm_hands[i])
		_hands_meshes[i].position = _arm_hands[i]
		var hip := Vector3(side*.13,.69,.015)
		var knee := Vector3(side*.15,.37,-sin(phase)*.26*drive)
		var foot := Vector3(side*.15,.085 + maxf(sin(phase),0.0)*.16*drive,-sin(phase)*.27*drive-.065)
		knee.x += sin(phase*1.5)*.19*flop
		foot.x += cos(phase*1.3)*.27*flop
		_segment(_leg_meshes[i*2],hip,knee)
		_segment(_leg_meshes[i*2+1],knee,foot+Vector3(0,.02,0))
		_shoes[i].position = foot
		_shoes[i].rotation.x = sin(phase)*.25*drive
