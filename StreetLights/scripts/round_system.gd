extends Node
## Server-authoritative summer-day loop. Geometry is generated locally; snapshots
## carry only game state, so every peer sees the same toy and curfew progress.

signal day_started
signal day_finished
signal feedback(message: String)

@export_range(45.0, 1800.0, 1.0) var duration_seconds: float = 240.0
const CURFEW_PROGRESS := 0.78
const MAX_CARRY := 3
const PICKUP_RADIUS := 1.25
const STASH_RADIUS := 3.3
const SNAPSHOT_INTERVAL := 0.25
const TOY_COLORS := [
	Color("#e9514f"), Color("#eebc45"), Color("#77a955"),
	Color("#55a9cd"), Color("#a184d1"), Color("#ef9271")
]

var world: Node3D
var players_root: Node3D
var active := false
var finished := false
var elapsed := 0.0
var day_number := 0
var curfew_on := false
var team_target := 0
var total_tokens := 0
var banked_total := 0
var records: Dictionary = {}
var token_active: Array = []
var toy_positions: Array[Vector3] = []
var stash_position := Vector3(0, 0.05, -17)
var _token_nodes: Array[Node3D] = []
var _stash_visual: Node3D
var _home_visual: Label3D
var _clock_since_snapshot := 0.0
var _visual_time := 0.0
var _last_applied_day := 0
var _revision := 0
var _last_revision := -1

func setup(new_world: Node3D, new_players: Node3D) -> void:
	world = new_world
	players_root = new_players
	if world.has_method("get_token_positions"):
		for point in world.call("get_token_positions"):
			toy_positions.append(point)
	if toy_positions.is_empty():
		for i in range(18):
			var side := 1.0 if i % 2 == 0 else -1.0
			toy_positions.append(Vector3(-32.0 + 8.0 * float(i % 9), 0.65, 15.0 * side))
	if world.has_method("get_stash"):
		stash_position = world.call("get_stash")
	total_tokens = toy_positions.size()
	team_target = int(ceil(total_tokens * 0.60))
	_make_toy_meshes()
	_make_stash_marker()
	_make_home_marker()
	_refresh_visuals()

func is_host() -> bool:
	return multiplayer.multiplayer_peer == null or multiplayer.is_server()

func start_day() -> void:
	if not is_host():
		return
	day_number += 1
	active = true
	finished = false
	curfew_on = false
	elapsed = 0.0
	banked_total = 0
	records.clear()
	token_active.clear()
	for _point in toy_positions:
		token_active.append(true)
	_clock_since_snapshot = 0.0
	_update_roster()
	_refresh_visuals()
	_update_lighting()
	day_started.emit()
	_broadcast_state(true)

func reset_day() -> void:
	active = false
	finished = false
	curfew_on = false
	elapsed = 0.0
	banked_total = 0
	records.clear()
	token_active.clear()
	_clock_since_snapshot = 0.0
	_last_applied_day = 0
	_last_revision = -1
	_refresh_visuals()
	_update_lighting()

func sync_peer(peer_id: int) -> void:
	if is_host() and multiplayer.multiplayer_peer != null:
		_update_roster()
		_receive_reliable.rpc_id(peer_id, _snapshot())

func _process(delta: float) -> void:
	_visual_time += delta
	for i in range(_token_nodes.size()):
		if _token_nodes[i].visible:
			_token_nodes[i].position.y = toy_positions[i].y + 0.13 * sin(_visual_time * 2.5 + float(i))
			_token_nodes[i].rotation.y = _visual_time * 1.2 + float(i)
	if not active:
		return
	if is_host():
		elapsed = minf(elapsed + delta, duration_seconds)
		_update_roster()
		var next_curfew := elapsed >= duration_seconds * CURFEW_PROGRESS
		if next_curfew and not curfew_on:
			curfew_on = true
			feedback.emit("THE STREET LIGHTS ARE ON! Race home!")
			_broadcast_state(true)
		_update_players()
		if elapsed >= duration_seconds or (curfew_on and _all_home()):
			_finish_day()
			return
		_clock_since_snapshot += delta
		if _clock_since_snapshot >= SNAPSHOT_INTERVAL:
			_clock_since_snapshot = 0.0
			_broadcast_state(false)
	else:
		# Visual-only clock interpolation between authoritative snapshots.
		elapsed = minf(elapsed + delta, duration_seconds)
	_update_lighting()

func _update_roster() -> void:
	if not is_instance_valid(players_root):
		return
	var current: Dictionary = {}
	for node in players_root.get_children():
		if not node is Node3D:
			continue
		var id := int(str(node.name))
		if id <= 0:
			continue
		current[id] = true
		if not records.has(id):
			records[id] = {
				"name": str(node.get("display_name")),
				"slot": int(node.get("slot")),
				"carried": 0, "carried_ids": [], "picked": 0, "banked": 0, "home": false
			}
		else:
			records[id]["name"] = str(node.get("display_name"))
			records[id]["slot"] = int(node.get("slot"))
	# Preserve total delivered count, but remove disconnected players from results.
	for old_id in records.keys():
		if not current.has(old_id):
			# Release any unbanked pickups so departing cannot softlock the objective.
			for index in records[old_id].get("carried_ids", []):
				if int(index) >= 0 and int(index) < token_active.size():
					token_active[int(index)] = true
			records.erase(old_id)
	_refresh_visuals()

func _update_players() -> void:
	if not is_instance_valid(players_root):
		return
	for node in players_root.get_children():
		if not node is Node3D:
			continue
		var id := int(str(node.name))
		if not records.has(id):
			continue
		var record: Dictionary = records[id]
		var point: Vector3 = node.global_position
		if curfew_on:
			var home_radius: float = 2.75
			if world.has_method("get_home_radius"):
				home_radius = float(world.call("get_home_radius"))
			if not bool(record["home"]) and _flat_distance(point, get_home_position(id)) <= home_radius:
				record["home"] = true
				if id == local_id():
					feedback.emit("Made it home! Mom's favorite.")
			continue
		if int(record["carried"]) < MAX_CARRY:
			for i in range(toy_positions.size()):
				if int(record["carried"]) >= MAX_CARRY:
					break
				if bool(token_active[i]) and _flat_distance(point, toy_positions[i]) < PICKUP_RADIUS and absf(point.y - toy_positions[i].y) < 2.25:
					token_active[i] = false
					record["carried"] = int(record["carried"]) + 1
					record["carried_ids"].append(i)
					record["picked"] = int(record["picked"]) + 1
					_token_nodes[i].visible = false
					if id == local_id():
						feedback.emit("Toy found! %d/%d carried" % [record["carried"], MAX_CARRY])
		if int(record["carried"]) > 0 and _flat_distance(point, stash_position) <= STASH_RADIUS:
			var returned := int(record["carried"])
			record["banked"] = int(record["banked"]) + returned
			record["carried"] = 0
			record["carried_ids"].clear()
			banked_total += returned
			if id == local_id():
				feedback.emit("%d toy%s saved! +%d Street Cred" % [returned, "" if returned == 1 else "s", returned * 100])
		records[id] = record

func _all_home() -> bool:
	if records.is_empty():
		return false
	for record in records.values():
		if not bool(record["home"]):
			return false
	return true

func _finish_day() -> void:
	active = false
	finished = true
	curfew_on = true
	_refresh_visuals()
	_update_lighting()
	_broadcast_state(true)
	day_finished.emit()

func local_id() -> int:
	return multiplayer.get_unique_id() if multiplayer.multiplayer_peer != null else 1

func get_record(peer_id: int) -> Dictionary:
	return records.get(peer_id, {})

func get_local_record() -> Dictionary:
	return get_record(local_id())

func get_home_position(peer_id: int) -> Vector3:
	var record := get_record(peer_id)
	var slot := int(record.get("slot", 0))
	if is_instance_valid(world) and world.has_method("get_home"):
		return world.call("get_home", slot)
	return Vector3.ZERO

func get_local_position() -> Vector3:
	if is_instance_valid(players_root):
		var node := players_root.get_node_or_null(str(local_id()))
		if node is Node3D:
			return node.global_position
	return Vector3.ZERO

func get_local_distance() -> int:
	var target := get_home_position(local_id()) if curfew_on else stash_position
	return int(round(_flat_distance(get_local_position(), target)))

func progress() -> float:
	return clampf(elapsed / maxf(1.0, duration_seconds), 0.0, 1.0)

func clock_text() -> String:
	# 3 PM -> 8 PM at streetlights -> 8:20 at the end of the sprint.
	var p := progress()
	var minute := 900 + int(300.0 * p / CURFEW_PROGRESS) if p <= CURFEW_PROGRESS else 1200 + int(20.0 * (p - CURFEW_PROGRESS) / (1.0 - CURFEW_PROGRESS))
	var hour := (minute / 60) as int
	return "%d:%02d PM" % [hour - 12, minute % 60]

func phase_text() -> String:
	if finished:
		return "DAY COMPLETE"
	if curfew_on:
		return "STREET LIGHTS ON"
	if progress() >= 0.58:
		return "ONE MORE GAME"
	if progress() >= 0.35:
		return "GOLDEN HOUR"
	return "SCHOOL'S OUT"

func remaining_text() -> String:
	var target := duration_seconds if curfew_on else duration_seconds * CURFEW_PROGRESS
	var seconds := maxi(0, int(ceil(target - elapsed)))
	return "%d:%02d" % [seconds / 60, seconds % 60]

func score_of(record: Dictionary) -> int:
	return int(record.get("banked", 0)) * 100 + (200 if bool(record.get("home", false)) else 0)

func sorted_results() -> Array:
	var entries: Array = []
	for key in records.keys():
		var record: Dictionary = records[key].duplicate()
		record["id"] = key
		record["score"] = score_of(record)
		entries.append(record)
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["score"]) == int(b["score"]):
			return int(a["id"]) < int(b["id"])
		return int(a["score"]) > int(b["score"])
	)
	return entries

func get_award(record: Dictionary) -> String:
	if not bool(record.get("home", false)):
		return "Grounded Until Christmas"
	if int(record.get("banked", 0)) >= maxi(3, team_target):
		return "Neighborhood Hero"
	if int(record.get("carried", 0)) == MAX_CARRY:
		return "Full Pockets"
	if int(record.get("banked", 0)) >= 3:
		return "Toy Rescuer"
	if int(record.get("banked", 0)) == 0:
		return "Professional Procrastinator"
	return "Mom's Favorite"

func _snapshot() -> Dictionary:
	_revision += 1
	return {
		"revision": _revision,
		"active": active, "finished": finished, "curfew": curfew_on,
		"day": day_number, "elapsed": elapsed, "duration": duration_seconds,
		"banked": banked_total, "tokens": token_active.duplicate(),
		"records": records.duplicate(true), "target": team_target
	}

func _broadcast_state(reliable: bool) -> void:
	if not is_host() or multiplayer.multiplayer_peer == null:
		return
	if multiplayer.get_peers().is_empty():
		return
	if reliable:
		_receive_reliable.rpc(_snapshot())
	else:
		_receive_snapshot.rpc(_snapshot())

@rpc("authority", "call_remote", "reliable")
func _receive_reliable(state: Dictionary) -> void:
	_apply_snapshot(state)

@rpc("authority", "call_remote", "unreliable_ordered")
func _receive_snapshot(state: Dictionary) -> void:
	_apply_snapshot(state)

func _apply_snapshot(state: Dictionary) -> void:
	# Ignore stale messages from a previous day or any delayed pre-finish state.
	var incoming_day := int(state["day"])
	var incoming_revision := int(state.get("revision", 0))
	if incoming_revision <= _last_revision or incoming_day < _last_applied_day or (incoming_day == day_number and finished and not bool(state["finished"])):
		return
	_last_revision = incoming_revision
	var was_finished := finished
	var was_curfew := curfew_on
	var prior: Dictionary = get_local_record().duplicate()
	_last_applied_day = incoming_day
	day_number = incoming_day
	active = bool(state["active"])
	finished = bool(state["finished"])
	curfew_on = bool(state["curfew"])
	elapsed = float(state["elapsed"])
	duration_seconds = float(state["duration"])
	banked_total = int(state["banked"])
	team_target = int(state["target"])
	records = state["records"]
	token_active = state["tokens"]
	_refresh_visuals()
	_update_lighting()
	var current := get_local_record()
	if not was_curfew and curfew_on:
		feedback.emit("THE STREET LIGHTS ARE ON! Race home!")
	elif int(current.get("banked", 0)) > int(prior.get("banked", 0)):
		feedback.emit("Toys saved! +%d Street Cred" % [(int(current["banked"]) - int(prior.get("banked", 0))) * 100])
	elif int(current.get("carried", 0)) > int(prior.get("carried", 0)):
		feedback.emit("Toy found! %d/%d carried" % [current["carried"], MAX_CARRY])
	elif bool(current.get("home", false)) and not bool(prior.get("home", false)):
		feedback.emit("Made it home! Mom's favorite.")
	if finished and not was_finished:
		day_finished.emit()

func _update_lighting() -> void:
	if is_instance_valid(world) and world.has_method("set_evening"):
		world.call("set_evening", 1.0 if finished else progress())

func _refresh_visuals() -> void:
	for i in range(_token_nodes.size()):
		_token_nodes[i].visible = active and not curfew_on and i < token_active.size() and bool(token_active[i])
	if is_instance_valid(_stash_visual):
		_stash_visual.visible = active and not curfew_on
	if is_instance_valid(_home_visual):
		var local := get_local_record()
		_home_visual.visible = active and curfew_on and not local.is_empty() and not bool(local.get("home", false))
		if _home_visual.visible:
			_home_visual.position = get_home_position(local_id()) + Vector3(0, 4.5, 0)
			_home_visual.text = "HOME %d  ↓" % (int(local.get("slot", 0)) + 1)

func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _mat(color: Color, glow: bool = false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.54
	if glow:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 0.5
	return material

func _mesh(parent: Node3D, shape: Mesh, material: Material, at: Vector3, scale_by := Vector3.ONE) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = shape
	mesh.material_override = material
	parent.add_child(mesh)
	mesh.position = at
	mesh.scale = scale_by
	return mesh

func _make_toy_meshes() -> void:
	for i in range(toy_positions.size()):
		var item := Node3D.new()
		item.name = "Toy_%02d" % i
		add_child(item)
		item.position = toy_positions[i]
		var color: Color = TOY_COLORS[i % TOY_COLORS.size()]
		var visual := _mat(color, true)
		var trim := _mat(Color("#fcf3d8"))
		match i % 3:
			0:
				# Wind-up toy car: primary color body, cream cabin and tiny wheels.
				var body := BoxMesh.new()
				body.size = Vector3(0.64, 0.26, 0.42)
				_mesh(item, body, visual, Vector3.ZERO)
				var cabin := BoxMesh.new()
				cabin.size = Vector3(0.32, 0.22, 0.34)
				_mesh(item, cabin, trim, Vector3(-0.03, 0.21, 0))
				var wheel := CylinderMesh.new()
				wheel.top_radius = 0.12
				wheel.bottom_radius = 0.12
				wheel.height = 0.08
				for x in [-0.23, 0.23]:
					for z in [-0.23, 0.23]:
						var w := _mesh(item, wheel, _mat(Color("#3b3845")), Vector3(x, -0.07, z))
						w.rotation.x = PI / 2.0
			1:
				var ball := SphereMesh.new()
				ball.radius = 0.29
				ball.height = 0.58
				_mesh(item, ball, visual, Vector3.ZERO)
				var stripe := CylinderMesh.new()
				stripe.top_radius = 0.294
				stripe.bottom_radius = 0.294
				stripe.height = 0.055
				_mesh(item, stripe, trim, Vector3.ZERO)
			_:
				# Chunky retro toy brick with nubs.
				var brick := BoxMesh.new()
				brick.size = Vector3(0.46, 0.29, 0.46)
				_mesh(item, brick, visual, Vector3.ZERO)
				var stud := CylinderMesh.new()
				stud.top_radius = 0.075
				stud.bottom_radius = 0.075
				stud.height = 0.085
				for x in [-0.12, 0.12]:
					for z in [-0.12, 0.12]:
						_mesh(item, stud, trim, Vector3(x, 0.18, z))
		var label := Label3D.new()
		label.text = "TOY"
		label.font_size = 30
		label.pixel_size = 0.006
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.modulate = Color("#fff4c2")
		label.outline_size = 5
		label.position = Vector3(0, 0.52, 0)
		item.add_child(label)
		_token_nodes.append(item)

func _make_stash_marker() -> void:
	_stash_visual = Node3D.new()
	_stash_visual.name = "ClubhouseToyDrop"
	add_child(_stash_visual)
	_stash_visual.position = stash_position
	var ring := TorusMesh.new()
	ring.inner_radius = 2.9
	ring.outer_radius = 3.05
	ring.ring_segments = 32
	ring.rings = 12
	_mesh(_stash_visual, ring, _mat(Color("#ffcc62"), true), Vector3(0, 0.045, 0))
	var label := Label3D.new()
	label.text = "CLUBHOUSE\nTOY DROP"
	label.no_depth_test = true
	label.font_size = 54
	label.pixel_size = 0.012
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = Color("#ffdb83")
	label.outline_size = 8
	label.position = Vector3(0, 3.0, 0)
	_stash_visual.add_child(label)

func _make_home_marker() -> void:
	_home_visual = Label3D.new()
	_home_visual.name = "LocalHomeBeacon"
	_home_visual.text = "HOME"
	_home_visual.font_size = 56
	_home_visual.pixel_size = 0.012
	_home_visual.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_home_visual.no_depth_test = true
	_home_visual.modulate = Color("#a1ffb9")
	_home_visual.outline_size = 10
	add_child(_home_visual)
