extends Node3D
const CharacterStyle := preload("res://scripts/character_style.gd")
## Transient, passive articulated ragdoll. The standing character motor drives
## locomotion; on a flop, actual rigid bodies and joints take over the pose.
## Limbs intentionally collide with the neighborhood, not each other.

var pelvis: RigidBody3D
var bodies: Array[RigidBody3D] = []
var joints: Array[ConeTwistJoint3D] = []
var _impact := Vector3.ZERO
var _start_basis := Basis.IDENTITY
var _start_origin := Vector3.ZERO
var _local_view := false
var _materials: Array[Material] = []
var _style: Dictionary = {}

func build(origin: Vector3, basis: Basis, impact: Vector3, local_view: bool, shirt: Material, skin: Material, pants: Material, shoe: Material, style: Dictionary = {}) -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	_start_origin = origin
	_start_basis = basis
	_impact = impact.limit_length(12.0)
	_local_view = local_view
	_materials = [shirt,skin,pants,shoe]
	_style = style if not style.is_empty() else CharacterStyle.profile(0)
	pelvis = _bone("Pelvis",Vector3(0,.57,0),Vector3(0,.77,0),.18,2,.85)
	var torso := _bone("Torso",Vector3(0,.77,0),Vector3(0,1.22,0),.22,0,1.5)
	var head := _bone("Head",Vector3(0,1.26,0),Vector3(0,1.62,-.04),.235,1,.45)
	_link(pelvis,torso,Vector3(0,.75,0),50,40)
	_link(torso,head,Vector3(0,1.23,0),80,55)
	# Use the same distinct outfit and head silhouette during the tumble.
	var torso_details := Node3D.new()
	torso.add_child(torso_details)
	CharacterStyle.shirt_details(torso_details,_style,_local_view,-.225)
	if not _local_view:
		var face := CharacterStyle.head(head,_style)
		face.mouth.scale.y = 1.9
		face.root.basis = head.global_basis.inverse()*_start_basis
	for side in [-1.0,1.0]:
		var prefix := "Left" if side < 0 else "Right"
		var shoulder := Vector3(side*.235,1.23,0)
		var elbow := Vector3(side*.38,.99,-.12)
		var palm := Vector3(side*.41,.74,-.24)
		var upper_arm := _bone(prefix+"UpperArm",shoulder,elbow,.085,0,.21)
		var lower_arm := _bone(prefix+"ForeArm",elbow,palm,.070,1,.18)
		_link(torso,upper_arm,shoulder,110,65)
		_link(upper_arm,lower_arm,elbow,100,28)
		var hand := _bone(prefix+"Hand",palm,palm+Vector3(side*.01,-.12,-.035),.085,1,.12)
		_link(lower_arm,hand,palm,75,40)
		var hip := Vector3(side*.135,.66,0)
		var knee := Vector3(side*.16,.35,-.025)
		var ankle := Vector3(side*.17,.14,0)
		var upper_leg := _bone(prefix+"UpperLeg",hip,knee,.12,2,.38)
		var lower_leg := _bone(prefix+"LowerLeg",knee,ankle,.095,2,.31)
		_link(pelvis,upper_leg,hip,70,35)
		_link(upper_leg,lower_leg,knee,100,25)
		var foot := _bone(prefix+"Shoe",ankle,Vector3(side*.17,.10,-.19),.10,3,.17)
		var sneaker := CharacterStyle.shoe(foot,_style,_local_view)
		sneaker.basis = foot.global_basis.inverse()*_start_basis
		_link(lower_leg,foot,ankle,55,30)
	# Kick the trunk into a tumble rather than simply dropping an upright puppet.
	torso.angular_velocity += _start_basis * Vector3(-4.8, .6, 2.0)
	pelvis.angular_velocity += _start_basis * Vector3(-3.0,.4,1.1)

func _point(p: Vector3) -> Vector3:
	return _start_origin + _start_basis*p

func _bone(label: String, a: Vector3, b: Vector3, radius: float, material_index: int, mass: float) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.name = label
	body.collision_layer = 4
	body.collision_mask = 1
	body.mass = mass
	body.linear_damp = .8
	body.angular_damp = 1.4
	body.continuous_cd = true
	if label == "Pelvis":
		body.contact_monitor = true
		body.max_contacts_reported = 4
	var material := PhysicsMaterial.new()
	material.friction = .75
	material.bounce = .06
	body.physics_material_override = material
	add_child(body)
	var v := _point(b)-_point(a)
	var y := v.normalized()
	var z := _start_basis.z
	if absf(y.dot(z))>.96:
		z = _start_basis.x
	var x := y.cross(z).normalized()
	z = x.cross(y).normalized()
	body.global_transform = Transform3D(Basis(x,y,z),(_point(a)+_point(b))*.5)
	var height := maxf(v.length()+radius*1.20,radius*2.0)
	var shape := CapsuleShape3D.new()
	shape.radius = radius
	shape.height = height
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 10
	mesh.rings = 5
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = _materials[material_index]
	if label == "Head" or label.ends_with("Shoe"):
		visual.visible = false
	if _local_view:
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(visual)
	body.linear_velocity = _impact + Vector3(0,.35,0)
	body.angular_velocity = _start_basis * Vector3(-1.4,.2,1.2)
	bodies.append(body)
	return body

func _link(a: RigidBody3D, b: RigidBody3D, anchor: Vector3, swing: float, twist: float) -> void:
	var joint := ConeTwistJoint3D.new()
	joint.name = a.name+"To"+b.name
	joint.exclude_nodes_from_collision = true
	joint.swing_span = deg_to_rad(swing)
	joint.twist_span = deg_to_rad(twist)
	joint.bias = .30
	joint.softness = .85
	joint.relaxation = 1.0
	add_child(joint)
	joint.global_position = _point(anchor)
	joint.global_basis = b.global_basis
	joint.node_a = joint.get_path_to(a)
	joint.node_b = joint.get_path_to(b)
	joints.append(joint)

func anchor_position() -> Vector3:
	return pelvis.global_position if is_instance_valid(pelvis) else _start_origin

func anchor_velocity() -> Vector3:
	return pelvis.linear_velocity if is_instance_valid(pelvis) else Vector3.ZERO

func shift_world(offset: Vector3) -> void:
	# Remote pose correction translates the assembly as a whole, keeping joints aligned.
	for body in bodies:
		body.global_position += offset
	for joint in joints:
		joint.global_position += offset
