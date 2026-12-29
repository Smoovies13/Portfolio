extends RefCounted
## Original Maplewood kids. Each slot has a recognisable silhouette, 1990s
## clothes, warm materials and facial details. Every mesh is constructed here.

static func profile(slot: int) -> Dictionary:
	var cast := [
		{"name":"Pip","skin":"#e8b185","shirt":"#df5c4b","pants":"#536888","accent":"#f6cc65","shoe":"#f4e9d5","hair":"#5b392b","hair_style":"cap","clothes":"stripes","face":"freckles","shorts":false},
		{"name":"Scout","skin":"#9d613f","shirt":"#289c93","pants":"#e3a450","accent":"#f3ca6b","shoe":"#f5e4b5","hair":"#372a2b","hair_style":"puffs","clothes":"overalls","face":"round","shorts":false},
		{"name":"Nico","skin":"#dca477","shirt":"#e7bf4c","pants":"#3f556e","accent":"#3c909c","shoe":"#e9e8e2","hair":"#2d282a","hair_style":"swoop","clothes":"zigzag","face":"glasses","shorts":true},
		{"name":"Jules","skin":"#f2c8a4","shirt":"#9c78ba","pants":"#506491","accent":"#ef9d56","shoe":"#eae4cb","hair":"#9b5c32","hair_style":"twists","clothes":"pocket","face":"tooth","shorts":false},
		{"name":"Benny","skin":"#bf8456","shirt":"#729b55","pants":"#ae8051","accent":"#e9c362","shoe":"#f3e2c6","hair":"#4b3126","hair_style":"spikes","clothes":"vest","face":"brow","shorts":true},
		{"name":"Kit","skin":"#d8a582","shirt":"#e581a1","pants":"#4b647a","accent":"#8454a4","shoe":"#f5d9d9","hair":"#663d30","hair_style":"buns","clothes":"stripes","face":"freckles","shorts":false},
		{"name":"Ozzy","skin":"#744529","shirt":"#6280b3","pants":"#d6aa54","accent":"#f2e8b4","shoe":"#e9e7d7","hair":"#2b272b","hair_style":"flat","clothes":"zigzag","face":"tooth","shorts":false},
		{"name":"Rory","skin":"#ecc7a4","shirt":"#d48a45","pants":"#597c70","accent":"#8d475e","shoe":"#f3e2c1","hair":"#bf7d3c","hair_style":"bowl","clothes":"overalls","face":"round","shorts":true}
	]
	return cast[posmod(slot,cast.size())].duplicate()

static func mat(value: Variant, roughness: float = .88) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = value if value is Color else Color(str(value))
	m.roughness = roughness
	return m

static func blob(parent: Node3D, size: Vector3, position: Vector3, material: Material, local_view: bool = false) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = .5
	mesh.height = 1.0
	mesh.radial_segments = 14
	mesh.rings = 8
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.position = position
	part.scale = size
	if local_view:
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)
	return part

static func block(parent: Node3D, size: Vector3, position: Vector3, material: Material, local_view: bool = false) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.position = position
	if local_view:
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)
	return part

static func head(parent: Node3D, p: Dictionary, pos: Vector3=Vector3.ZERO) -> Dictionary:
	var root := Node3D.new()
	root.name = "CartoonHead"
	root.position = pos
	parent.add_child(root)
	var skin := mat(p.skin)
	var hair := mat(p.hair)
	var accent := mat(p.accent)
	var dark := mat("#413238")
	var ivory := mat("#fff2d8")
	var pink := mat(Color(p.skin).lerp(Color("#e58278"),.30))
	# The broad cheeks, nickable ears and tiny nose sit below a huge forehead.
	blob(root,Vector3(.585,.650,.515),Vector3.ZERO,skin)
	blob(root,Vector3(.50,.29,.47),Vector3(0,-.19,-.018),skin)
	var eyes: Array[Node3D] = []
	var brows: Array[Node3D] = []
	for side in [-1.0,1.0]:
		blob(root,Vector3(.145,.201,.112),Vector3(side*.287,-.045,.01),skin)
		blob(root,Vector3(.081,.105,.05),Vector3(side*.33,-.044,-.019),pink)
		blob(root,Vector3(.115,.072,.063),Vector3(side*.17,-.10,-.223),pink)
		var eye_parent := Node3D.new()
		eye_parent.position = Vector3(side*.116,.045,-.242)
		root.add_child(eye_parent)
		blob(eye_parent,Vector3(.164,.208,.105),Vector3.ZERO,ivory)
		blob(eye_parent,Vector3(.073,.099,.042),Vector3(-side*.008,.004,-.053),dark)
		blob(eye_parent,Vector3(.024,.026,.017),Vector3(-side*.008-.014,.028,-.074),ivory)
		eyes.append(eye_parent)
		var brow := blob(root,Vector3(.146,.043,.035),Vector3(side*.116,.161,-.221),hair)
		brow.rotation.z = side*.13
		brows.append(brow)
	var nose_size := Vector3(.115,.105,.14) if p.face=="round" else Vector3(.16,.117,.16)
	blob(root,nose_size,Vector3(0,-.065,-.286),skin)
	var mouth_root := Node3D.new()
	mouth_root.name = "Mouth"
	mouth_root.position = Vector3(0,-.191,-.246)
	root.add_child(mouth_root)
	blob(mouth_root,Vector3(.17,.070,.040),Vector3.ZERO,dark)
	if p.face=="tooth":
		blob(mouth_root,Vector3(.071,.045,.025),Vector3(.012,.020,-.023),ivory)
	else:
		blob(mouth_root,Vector3(.085,.022,.018),Vector3(0,.013,-.023),ivory)
	if p.face=="freckles":
		for side in [-1.0,1.0]:
			for i in range(3):
				blob(root,Vector3(.021,.021,.02),Vector3(side*(.137+float(i)*.032),-.085+sin(float(i)*2.0)*.017,-.275+float(i)*.012),hair)
	elif p.face=="glasses":
		for side in [-1.0,1.0]:
			for y in [-1.0,1.0]:
				block(root,Vector3(.178,.024,.035),Vector3(side*.116,.045+y*.105,-.305),dark)
			for x in [-1.0,1.0]:
				block(root,Vector3(.024,.201,.035),Vector3(side*.116+x*.087,.045,-.305),dark)
		block(root,Vector3(.059,.024,.035),Vector3(0,.055,-.318),dark)
	elif p.face=="brow":
		for brow in brows:
			brow.scale.x *= 1.15
			brow.scale.y *= 1.36
	# The following silhouettes are deliberately distinct, not shared recolours.
	match str(p.hair_style):
		"cap":
			blob(root,Vector3(.63,.29,.55),Vector3(0,.267,.015),accent)
			var brim := blob(root,Vector3(.43,.066,.40),Vector3(0,.233,.238),mat(p.shirt))
			brim.rotation.x = -.14
			blob(root,Vector3(.055,.05,.055),Vector3(0,.418,.025),accent)
			blob(root,Vector3(.23,.09,.043),Vector3(0,.245,-.267),mat("#fff2d8"))
		"puffs":
			blob(root,Vector3(.59,.33,.50),Vector3(0,.22,.025),hair)
			for side in [-1.0,1.0]:
				blob(root,Vector3(.30,.30,.295),Vector3(side*.25,.33,.00),hair)
				for n in range(4):
					blob(root,Vector3(.13,.135,.13),Vector3(side*.25+sin(float(n)*1.7)*.10,.34+cos(float(n)*1.7)*.10,-.105),hair)
				blob(root,Vector3(.08,.09,.09),Vector3(side*.20,.235,-.14),accent)
		"swoop":
			blob(root,Vector3(.60,.34,.52),Vector3(0,.18,.05),hair)
			var fringe := blob(root,Vector3(.53,.23,.23),Vector3(-.08,.225,-.225),hair)
			fringe.rotation.z = -.42
			blob(root,Vector3(.24,.21,.22),Vector3(.18,.24,-.125),hair)
		"twists":
			blob(root,Vector3(.59,.32,.5),Vector3(0,.21,.037),hair)
			for side in [-1.0,1.0]:
				blob(root,Vector3(.13,.135,.14),Vector3(side*.22,.18,.00),accent)
				for i in range(4):
					blob(root,Vector3(.13,.14,.15),Vector3(side*(.286+.023*float(i)),.04-float(i)*.09,.01+float(i)*.028),hair)
		"spikes":
			blob(root,Vector3(.58,.26,.48),Vector3(0,.23,.06),hair)
			for i in range(5):
				var tuft := blob(root,Vector3(.115,.25,.15),Vector3(-.19+float(i)*.095,.33+sin(float(i)*.9)*.07,-.03),hair)
				tuft.rotation.z = -.36+float(i)*.16
		"buns":
			blob(root,Vector3(.59,.36,.52),Vector3(0,.17,.06),hair)
			for side in [-1.0,1.0]:
				blob(root,Vector3(.24,.24,.23),Vector3(side*.28,.32,.08),hair)
				blob(root,Vector3(.095,.087,.094),Vector3(side*.25,.27,-.06),accent)
			blob(root,Vector3(.42,.14,.15),Vector3(0,.235,-.22),hair)
		"flat":
			var top := block(root,Vector3(.49,.25,.41),Vector3(0,.288,.045),hair)
			top.rotation.z=.06
			blob(root,Vector3(.54,.205,.49),Vector3(0,.185,.04),hair)
			for n in range(4):
				blob(root,Vector3(.132,.12,.15),Vector3(-.17+float(n)*.108,.402,.01),hair)
		_:
			blob(root,Vector3(.61,.39,.54),Vector3(0,.17,.025),hair)
			blob(root,Vector3(.56,.19,.17),Vector3(0,.20,-.238),hair)
			for side in [-1.0,1.0]:
				blob(root,Vector3(.15,.24,.20),Vector3(side*.258,.09,.085),hair)
	return {"root":root,"eyes":eyes,"brows":brows,"mouth":mouth_root}

static func shirt_details(parent: Node3D,p: Dictionary, local_view:bool=false, z_front:float=-.198) -> void:
	var shirt := mat(p.shirt)
	var accent := mat(p.accent)
	var pants := mat(p.pants)
	var seam := mat(Color(p.shirt).darkened(.23))
	var collar := blob(parent,Vector3(.23,.082,.13),Vector3(0,.235,z_front+.016),seam,local_view)
	collar.rotation.x = .27
	blob(parent,Vector3(.14,.046,.073),Vector3(0,.25,z_front-.04),mat(p.skin),local_view)
	match str(p.clothes):
		"stripes":
			for i in range(3):
				var strip := block(parent,Vector3(.365,.050,.025),Vector3(0,.115-float(i)*.108,z_front-.024),accent,local_view)
				strip.rotation.z = -.035
		"overalls":
			block(parent,Vector3(.27,.24,.038),Vector3(0,-.077,z_front-.012),pants,local_view)
			for side in [-1.0,1.0]:
				var strap := block(parent,Vector3(.065,.39,.033),Vector3(side*.137,.048,z_front-.025),pants,local_view)
				strap.rotation.z = side*.105
				blob(parent,Vector3(.045,.045,.026),Vector3(side*.12,.008,z_front-.048),accent,local_view)
			block(parent,Vector3(.151,.087,.018),Vector3(0,-.092,z_front-.043),accent,local_view)
		"zigzag":
			for i in range(4):
				block(parent,Vector3(.085,.055,.031),Vector3(-.137+float(i)*.090,.035+sin(float(i)*PI*.5)*.056,z_front-.033),accent,local_view).rotation.z = .54 if i%2==0 else -.54
		"vest":
			for side in [-1.0,1.0]:
				block(parent,Vector3(.126,.39,.041),Vector3(side*.16,.004,z_front-.025),accent,local_view)
				block(parent,Vector3(.09,.105,.021),Vector3(side*.163,-.106,z_front-.050),shirt,local_view)
			block(parent,Vector3(.022,.39,.018),Vector3(0,0,z_front-.048),seam,local_view)
		_:
			var pocket := block(parent,Vector3(.125,.125,.037),Vector3(.125,.045,z_front-.027),accent,local_view)
			pocket.rotation.z = -.06
			block(parent,Vector3(.095,.025,.025),Vector3(.126,.10,z_front-.052),seam,local_view)
	# The lower seam emphasizes baggy fabric near the player's own camera too.
	block(parent,Vector3(.33,.025,.01),Vector3(0,-.245,z_front+.025),seam,local_view)

static func shoe(parent: Node3D,p: Dictionary,local_view:bool=false) -> Node3D:
	var root := Node3D.new()
	root.name = "ChunkySneaker"
	parent.add_child(root)
	var base := mat(p.shoe)
	var accent := mat(p.accent)
	var sole := mat("#554a46")
	blob(root,Vector3(.246,.164,.405),Vector3(0,.012,-.037),base,local_view)
	blob(root,Vector3(.249,.063,.425),Vector3(0,-.053,-.035),sole,local_view)
	blob(root,Vector3(.21,.11,.151),Vector3(0,.030,-.17),accent,local_view)
	for i in range(3):
		block(root,Vector3(.145,.018,.024),Vector3(0,.094,-.01-float(i)*.036),mat("#f6ecd4"),local_view)
	for side in [-1.0,1.0]:
		blob(root,Vector3(.026,.056,.145),Vector3(side*.117,.023,.025),accent,local_view)
	return root

static func hand(parent:Node3D,p:Dictionary,side:float,local_view:bool=false) -> Node3D:
	var root := Node3D.new()
	root.name = "MittenHand"
	parent.add_child(root)
	var skin := mat(p.skin)
	blob(root,Vector3(.165,.203,.145),Vector3.ZERO,skin,local_view)
	blob(root,Vector3(.077,.114,.096),Vector3(side*.076,.004,-.032),skin,local_view)
	blob(root,Vector3(.148,.047,.126),Vector3(0,.087,0),mat(p.accent),local_view)
	return root
