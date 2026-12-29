extends Node
## Server-authoritative summer-day loop. Geometry is generated locally; snapshots
## carry only game state, so every peer sees the same toy and curfew progress.

signal day_started
signal day_finished
signal feedback(message: String)
signal teleport_requested(peer_id: int, position: Vector3)
signal audio_cue(cue: String, pos: Vector3)

@export_range(45.0, 1800.0, 1.0) var duration_seconds: float = 240.0
const CURFEW_PROGRESS := 0.78
const MAX_CARRY := 3
const PICKUP_RADIUS := 1.25
const STASH_RADIUS := 3.3
# Role/score/phase snapshots can be larger than an ENet MTU with eight kids.
# Keep transitions immediate/reliable and periodic state at 2 Hz on reliable
# channel so ENet can fragment it safely; player movement remains separate.
const SNAPSHOT_INTERVAL := 0.5
const TAG_RANGE := 2.85
const TAG_COOLDOWN := 0.7
const TAG_DOT := 0.42
const CAN_KICK_RANGE := 3.0
const CAN_JAIL_SECONDS := 10.0
const CAN_IMMUNITY_SECONDS := 3.0
@export_range(0.0, 0.65, 0.01) var can_start_fraction: float = 0.43
@export_range(2.0, 20.0, 1.0) var can_grace_seconds: float = 7.0
@export_range(12.0, 90.0, 1.0) var can_seconds: float = 48.0
@export_range(0.0, 0.65, 0.01) var hide_start_fraction: float = 0.12
@export_range(3.0, 30.0, 1.0) var hide_grace_seconds: float = 12.0
@export_range(8.0, 120.0, 1.0) var seek_seconds: float = 50.0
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
# One real multiplayer hide-and-seek activity per day. Late arrivals can keep
# rescuing toys without changing an active game's player/role assignments.
var hide_state: String = "waiting"
var hide_seeker: int = 0
var hide_end_elapsed: float = 0.0
var hide_outcome: String = ""
var hide_started: bool = false
var hide_participants: Array[int] = []
var _next_tag_at: float = 0.0
var can_state: String = "waiting"
var can_started: bool = false
var can_guard: int = 0
var can_end_elapsed: float = 0.0
var can_outcome: String = ""
var can_participants: Array[int] = []
var can_position := Vector3(0, .05, -8.7)
var can_rescued_total: int = 0
var can_kick_at: float = -100.0
var can_kick_direction := Vector3.FORWARD
var _can_visual: Node3D
var _can_body: Node3D
var _jail_visual: Node3D
var _can_next_action: Dictionary = {}
var event_id: String = ""
var event_state: String = "waiting"
var event_seed: int = 0
var event_start_elapsed: float = 0.0
var event_end_elapsed: float = 0.0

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
	if world.has_method("get_can_position"):
		can_position = world.call("get_can_position")
	_make_can_markers()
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
	_reset_hide()
	_reset_can()
	_reset_event()
	records.clear()
	token_active.clear()
	for _point in toy_positions:
		token_active.append(true)
	_clock_since_snapshot = 0.0
	_schedule_event()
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
	_reset_hide()
	_reset_can()
	_reset_event()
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
	_animate_can()
	if not active:
		return
	if is_host():
		elapsed = minf(elapsed + delta, duration_seconds)
		_update_roster()
		var next_curfew := elapsed >= duration_seconds * CURFEW_PROGRESS
		if next_curfew and not curfew_on:
			if hide_active():
				_end_hide(false, "Street lights interrupted the game.")
			if can_active():
				_end_can(false, false, "Curfew! Everybody out of jail.")
			_end_event()
			curfew_on = true
			feedback.emit("THE STREET LIGHTS ARE ON! Race home!")
			audio_cue.emit("curfew", get_local_position())
			_broadcast_state(true)
		_update_event()
		_update_hide()
		_update_can()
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
				"carried": 0, "carried_ids": [], "picked": 0, "banked": 0, "home": false,
				"hide_role": "spectator" if hide_started else "waiting",
				"tags": 0, "survived": 0, "seek_win": 0,
				"can_role": "spectator" if can_started else "waiting", 
				"can_catches": 0, "can_kicks": 0, "can_freed": 0, "can_wins": 0,
				"can_survived": 0, "jail_until": 0.0, "can_immunity": 0.0, "event_bonus": 0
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
		if _activity_focus(id):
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
			var bonus := returned * 100 if event_active() and event_id == "toy_rush" else 0
			record["event_bonus"] = int(record.get("event_bonus", 0)) + bonus
			if id == local_id():
				feedback.emit("%d toy%s saved! +%d Street Cred" % [returned, "" if returned == 1 else "s", returned * 100 + bonus])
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
	return int(record.get("banked", 0)) * 100 + (200 if bool(record.get("home", false)) else 0) + int(record.get("tags", 0)) * 150 + int(record.get("survived", 0)) * 200 + int(record.get("seek_win", 0)) * 150 + int(record.get("can_catches", 0)) * 100 + int(record.get("can_kicks", 0)) * 100 + int(record.get("can_freed", 0)) * 100 + int(record.get("can_wins", 0)) * 150 + int(record.get("can_survived", 0)) * 100 + int(record.get("event_bonus", 0))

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
	if int(record.get("can_freed", 0)) > 0:
		return "Neighborhood Jailbreaker"
	if int(record.get("can_wins", 0)) > 0:
		return "Can Commander"
	if int(record.get("can_catches", 0)) > 0:
		return "Jailhouse Captain"
	if int(record.get("can_survived", 0)) > 0:
		return "Untouchable"
	if int(record.get("seek_win", 0)) > 0:
		return "Nobody's Safe"
	if int(record.get("survived", 0)) > 0:
		return "Neighborhood Ghost"
	if int(record.get("tags", 0)) > 0:
		return "Playground Detective"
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
		"hide_state": hide_state, "hide_seeker": hide_seeker, "hide_end_elapsed": hide_end_elapsed,
		"hide_started": hide_started, "hide_outcome": hide_outcome,
		"hide_participants": hide_participants.duplicate(), "next_tag_at": _next_tag_at,
		"can_state": can_state, "can_started": can_started, "can_guard": can_guard,
		"can_end_elapsed": can_end_elapsed, "can_outcome": can_outcome,
		"can_participants": can_participants.duplicate(), "can_rescued_total": can_rescued_total,
		"can_kick_at": can_kick_at, "can_kick_direction": can_kick_direction,
		"event_id": event_id, "event_state": event_state, "event_seed": event_seed,
		"event_start_elapsed": event_start_elapsed, "event_end_elapsed": event_end_elapsed,
		"banked": banked_total, "tokens": token_active.duplicate(),
		"records": records.duplicate(true), "target": team_target
	}

func _broadcast_state(_reliable: bool) -> void:
	if not is_host() or multiplayer.multiplayer_peer == null:
		return
	if multiplayer.get_peers().is_empty():
		return
	# Both immediate transitions and low-frequency periodic full-state updates
	# must be reliable (large snapshots exceed a single unreliable datagram).
	# The interval controls the periodic path; `reliable` distinguishes callers
	# documenting immediate transitions but not transport method.
	_receive_reliable.rpc(_snapshot())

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
	var old_hide_state := hide_state
	var old_can_state := can_state
	var old_event_state := event_state
	var old_kick_at := can_kick_at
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
	hide_state = str(state.get("hide_state", "waiting"))
	hide_seeker = int(state.get("hide_seeker", 0))
	hide_end_elapsed = float(state.get("hide_end_elapsed", 0))
	hide_started = bool(state.get("hide_started", false))
	hide_outcome = str(state.get("hide_outcome", ""))
	hide_participants.clear()
	for id in state.get("hide_participants", []):
		hide_participants.append(int(id))
	_next_tag_at = float(state.get("next_tag_at", 0))
	can_state = str(state.get("can_state", "waiting"))
	can_started = bool(state.get("can_started", false))
	can_guard = int(state.get("can_guard", 0))
	can_end_elapsed = float(state.get("can_end_elapsed", 0.0))
	can_outcome = str(state.get("can_outcome", ""))
	can_participants.clear()
	for id in state.get("can_participants", []):
		can_participants.append(int(id))
	can_rescued_total = int(state.get("can_rescued_total", 0))
	can_kick_at = float(state.get("can_kick_at", -100.0))
	can_kick_direction = state.get("can_kick_direction", Vector3.FORWARD)
	event_id = str(state.get("event_id", ""))
	event_state = str(state.get("event_state", "waiting"))
	event_seed = int(state.get("event_seed", 0))
	event_start_elapsed = float(state.get("event_start_elapsed", 0.0))
	event_end_elapsed = float(state.get("event_end_elapsed", 0.0))
	_apply_event_visuals()
	records = state["records"]
	token_active = state["tokens"]
	_refresh_visuals()
	_update_lighting()
	var current := get_local_record()
	if not was_curfew and curfew_on:
		feedback.emit("THE STREET LIGHTS ARE ON! Race home!")
		audio_cue.emit("curfew", get_local_position())
	elif old_can_state != can_state and can_state == "grace":
		feedback.emit("Kick the Can! " + ("Guard the can!" if local_can_role() == "guard" else "Get ready, runners!"))
	elif old_can_state != can_state and can_state == "playing":
		feedback.emit("Kick the Can is ON!")
	elif old_can_state != can_state and can_state == "complete":
		feedback.emit(can_outcome)
	elif str(prior.get("can_role", "")) == "runner" and local_can_role() == "jailed":
		feedback.emit("You're in jail! Friends can kick the can to free you.")
		audio_cue.emit("tag", get_local_position())
	elif str(prior.get("can_role", "")) == "jailed" and local_can_role() == "runner":
		feedback.emit("You're free! Run!")
	elif old_event_state != event_state and event_active():
		feedback.emit(event_text())
		audio_cue.emit("event", get_local_position())
	elif old_hide_state != hide_state and hide_state == "hiding":
		feedback.emit("Hide and Seek! " + ("You're IT. Close your eyes." if local_role() == "seeker" else "Find a hiding spot!" if local_role() == "hider" else "Keep rescuing toys."))
	elif old_hide_state != hide_state and hide_state == "seeking":
		feedback.emit("Ready or not, here we come!")
	elif old_hide_state != hide_state and hide_state == "complete":
		feedback.emit(hide_outcome)
	elif str(prior.get("hide_role", "")) == "hider" and local_role() == "found":
		feedback.emit("You've been found! Back to rescuing toys.")
		audio_cue.emit("tag", get_local_position())
	elif int(current.get("tags", 0)) > int(prior.get("tags", 0)):
		feedback.emit("You found someone! +150 Street Cred")
	elif int(current.get("banked", 0)) > int(prior.get("banked", 0)):
		feedback.emit("Toys saved! +%d Street Cred" % [(int(current["banked"]) - int(prior.get("banked", 0))) * 100 + int(current.get("event_bonus", 0)) - int(prior.get("event_bonus", 0))])
	elif int(current.get("carried", 0)) > int(prior.get("carried", 0)):
		feedback.emit("Toy found! %d/%d carried" % [current["carried"], MAX_CARRY])
	elif bool(current.get("home", false)) and not bool(prior.get("home", false)):
		feedback.emit("Made it home! Mom's favorite.")
	if can_kick_at > old_kick_at and can_kick_at >= 0.0:
		audio_cue.emit("can_kick", can_position)
	if finished and not was_finished:
		day_finished.emit()

func _update_lighting() -> void:
	if is_instance_valid(world) and world.has_method("set_evening"):
		world.call("set_evening", 1.0 if finished else progress())

func _refresh_visuals() -> void:
	for i in range(_token_nodes.size()):
		var activity_focus := _activity_focus(local_id())
		_token_nodes[i].visible = active and not curfew_on and not activity_focus and i < token_active.size() and bool(token_active[i])
	if is_instance_valid(_stash_visual):
		_stash_visual.visible = active and not curfew_on and not _activity_focus(local_id())
	if is_instance_valid(_can_visual):
		_can_visual.visible = can_active()
	if is_instance_valid(_jail_visual):
		_jail_visual.visible = can_active()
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


# ---- Hide & Seek ------------------------------------------------------------
func _reset_hide() -> void:
	hide_state = "waiting"
	hide_started = false
	hide_seeker = 0
	hide_end_elapsed = 0.0
	hide_outcome = ""
	hide_participants.clear()
	_next_tag_at = 0.0

func hide_active() -> bool:
	return active and not curfew_on and hide_state in ["hiding", "seeking"]

func player_role(peer_id: int) -> String:
	return str(get_record(peer_id).get("hide_role", "waiting"))

func local_role() -> String:
	return player_role(local_id())

func is_seeker_locked(peer_id: int) -> bool:
	return hide_active() and hide_state == "hiding" and peer_id == hide_seeker

func local_seeker_blind() -> bool:
	return is_seeker_locked(local_id())

func hide_seconds_left() -> int:
	return maxi(0, int(ceil(hide_end_elapsed - elapsed)))

func hiders_remaining() -> int:
	var count := 0
	for id in hide_participants:
		if records.has(id) and player_role(id) == "hider":
			count += 1
	return count

func _update_hide() -> void:
	if not is_host() or curfew_on:
		return
	if not hide_started:
		if can_started or can_active() or event_active():
			return
		var available := duration_seconds * CURFEW_PROGRESS - elapsed
		if records.size() >= 2 and elapsed >= duration_seconds * hide_start_fraction and elapsed <= duration_seconds * .36 and available >= hide_grace_seconds + 8.0:
			_start_hide()
		return
	if not hide_active():
		return
	if not records.has(hide_seeker):
		_end_hide(false, "The seeker left. Back to toys!")
		return
	var present_other := 0
	for id in hide_participants:
		if id != hide_seeker and records.has(id):
			present_other += 1
	if present_other == 0:
		_end_hide(false, "The hiders left. Back to toys!")
		return
	if hide_state == "hiding" and elapsed >= hide_end_elapsed:
		hide_state = "seeking"
		hide_end_elapsed = minf(elapsed + seek_seconds, duration_seconds * CURFEW_PROGRESS)
		_next_tag_at = elapsed
		feedback.emit("Ready or not, here we come!")
		_broadcast_state(true)
	elif hide_state == "seeking":
		if hiders_remaining() == 0:
			_end_hide(false, "Everyone was found or left the game.", _all_hiders_found())
		elif elapsed >= hide_end_elapsed:
			_end_hide(true, "Time's up! The hidden kids win.")

func _start_hide() -> void:
	if not is_host() or hide_started or records.size() < 2:
		return
	hide_started = true
	hide_state = "hiding"
	hide_participants.clear()
	var ids: Array = records.keys()
	# Stable slot order + rotating day gives each kid a chance at being IT.
	ids.sort_custom(func(a, b): return int(records[a].get("slot", 0)) < int(records[b].get("slot", 0)))
	for id in ids:
		hide_participants.append(int(id))
	hide_seeker = hide_participants[posmod(day_number - 1, hide_participants.size())]
	hide_end_elapsed = elapsed + hide_grace_seconds
	_next_tag_at = hide_end_elapsed
	for id in hide_participants:
		records[id]["hide_role"] = "seeker" if id == hide_seeker else "hider"
	_refresh_visuals()
	feedback.emit("Hide and Seek! " + ("You're IT. Close your eyes." if local_role() == "seeker" else "Find a hiding spot!"))
	_broadcast_state(true)

func _all_hiders_found() -> bool:
	for id in hide_participants:
		if id != hide_seeker and (not records.has(id) or player_role(id) != "found"):
			return false
	return hide_participants.size() >= 2

func _end_hide(award_survivors: bool, message: String, seeker_win := false) -> void:
	if not is_host():
		return
	if award_survivors:
		for id in hide_participants:
			if records.has(id) and player_role(id) == "hider":
				records[id]["survived"] = int(records[id].get("survived", 0)) + 1
	if seeker_win and records.has(hide_seeker):
		records[hide_seeker]["seek_win"] = int(records[hide_seeker].get("seek_win", 0)) + 1
	hide_state = "complete"
	hide_outcome = message
	hide_end_elapsed = elapsed
	_refresh_visuals()
	feedback.emit(message)
	_broadcast_state(true)

func request_tag() -> void:
	if not hide_active() or hide_state != "seeking" or local_role() != "seeker":
		return
	if is_host():
		_try_tag(local_id())
	else:
		_submit_tag.rpc_id(1)

@rpc("any_peer", "call_remote", "reliable")
func _submit_tag() -> void:
	if is_host():
		_try_tag(multiplayer.get_remote_sender_id())

func _try_tag(peer_id: int) -> bool:
	# Client supplies no target or range. Only host role, clock, position,
	# facing and physics-space occlusion are used.
	if not is_host() or not hide_active() or hide_state != "seeking" or peer_id != hide_seeker:
		return false
	if elapsed < _next_tag_at:
		return false
	var seeker := _player_node(peer_id)
	if not is_instance_valid(seeker):
		return false
	_next_tag_at = elapsed + TAG_COOLDOWN
	var best_id := 0
	var best_dist := TAG_RANGE + 0.01
	for id in hide_participants:
		if id == peer_id or not records.has(id) or player_role(id) != "hider":
			continue
		var target := _player_node(id)
		if not is_instance_valid(target):
			continue
		var distance := seeker.global_position.distance_to(target.global_position)
		if distance <= TAG_RANGE and distance < best_dist and _can_tag(seeker, target):
			best_id = id
			best_dist = distance
	if best_id == 0:
		_tag_feedback(peer_id, "Aim at a nearby hider. No tags through walls!")
		return false
	records[best_id]["hide_role"] = "found"
	records[peer_id]["tags"] = int(records[peer_id].get("tags", 0)) + 1
	_tag_feedback(peer_id, "You found %s! +150 Street Cred" % records[best_id]["name"])
	_tag_feedback(best_id, "You've been found! Back to rescuing toys.")
	if is_instance_valid(_player_node(best_id)):
		audio_cue.emit("tag", _player_node(best_id).global_position)
	if hiders_remaining() == 0:
		var all_found := _all_hiders_found()
		_end_hide(false, "Everyone was found!" if all_found else "No more hiders. Back to toys!", all_found)
	else:
		_broadcast_state(true)
	return true

func _player_node(peer_id: int) -> Node3D:
	if is_instance_valid(players_root):
		return players_root.get_node_or_null(str(peer_id)) as Node3D
	return null

func _can_tag(seeker: Node3D, target: Node3D) -> bool:
	if not seeker.is_inside_tree() or not target.is_inside_tree():
		return false
	var origin: Vector3 = seeker.global_position + Vector3(0, 1.35, 0)
	var look: Node3D = seeker.get_node_or_null("Look") as Node3D
	if is_instance_valid(look):
		origin = look.global_position
	var facing: Vector3 = -seeker.global_basis.z.normalized()
	if seeker.has_method("aim_direction"):
		facing = seeker.call("aim_direction")
	var exclusions: Array[RID] = []
	if seeker is CollisionObject3D:
		exclusions.append(seeker.get_rid())
	var space := seeker.get_world_3d().direct_space_state
	# Two body-height samples allow a visible crouching hider to be tagged,
	# but fences, sheds, props and any intervening player still block the ray.
	for height in [0.62, 1.12]:
		var target_point: Vector3 = target.global_position + Vector3(0, height, 0)
		var offset: Vector3 = target_point - origin
		if offset.length() > TAG_RANGE or offset.length_squared() < 0.001:
			continue
		if facing.dot(offset.normalized()) < TAG_DOT:
			continue
		var query := PhysicsRayQueryParameters3D.create(origin, target_point, 3, exclusions)
		query.collide_with_areas = false
		query.hit_from_inside = true
		var hit := space.intersect_ray(query)
		if hit.is_empty() or hit.get("collider") == target:
			return true
	return false

func _tag_feedback(peer_id: int, message: String) -> void:
	if peer_id == local_id():
		feedback.emit(message)
	elif multiplayer.multiplayer_peer != null and multiplayer.get_peers().has(peer_id):
		_receive_tag_feedback.rpc_id(peer_id, message)

@rpc("authority", "call_remote", "reliable")
func _receive_tag_feedback(message: String) -> void:
	feedback.emit(message)


# ---- Kick the Can ----------------------------------------------------------
func _reset_can() -> void:
	can_state = "waiting"
	can_started = false
	can_guard = 0
	can_end_elapsed = 0.0
	can_outcome = ""
	can_participants.clear()
	can_rescued_total = 0
	can_kick_at = -100.0
	can_kick_direction = Vector3.FORWARD
	_can_next_action.clear()

func can_active() -> bool:
	return active and not curfew_on and can_state in ["grace", "playing"]

func can_role(peer_id: int) -> String:
	return str(get_record(peer_id).get("can_role", "waiting"))

func local_can_role() -> String:
	return can_role(local_id())

func can_seconds_left() -> int:
	return maxi(0, int(ceil(can_end_elapsed - elapsed)))

func local_jail_seconds() -> int:
	return maxi(0, int(ceil(float(get_local_record().get("jail_until", 0.0)) - elapsed)))

func can_distance() -> int:
	return int(round(_flat_distance(get_local_position(), can_position)))

func can_jailed_count() -> int:
	var count := 0
	for id in can_participants:
		if records.has(id) and can_role(id) == "jailed":
			count += 1
	return count

func is_player_locked(peer_id: int) -> bool:
	return is_seeker_locked(peer_id) or (can_active() and (can_role(peer_id) == "jailed" or (can_state == "grace" and peer_id == can_guard)))

func _activity_focus(peer_id: int) -> bool:
	return (hide_active() and player_role(peer_id) in ["hider", "seeker"]) or (can_active() and can_role(peer_id) in ["runner", "guard", "jailed"])

func request_action() -> void:
	if can_active() and can_state == "playing" and local_can_role() in ["guard", "runner"]:
		if is_host():
			_try_can_action(local_id())
		else:
			_submit_can_action.rpc_id(1)
	elif hide_active():
		request_tag()

@rpc("any_peer", "call_remote", "reliable")
func _submit_can_action() -> void:
	if is_host():
		_try_can_action(multiplayer.get_remote_sender_id())

func _update_can() -> void:
	if not is_host() or curfew_on:
		return
	if not can_started:
		var available := duration_seconds * CURFEW_PROGRESS - elapsed
		if not hide_active() and not event_active() and records.size() >= 2 and elapsed >= duration_seconds * can_start_fraction and available >= can_grace_seconds + 12.0:
			_start_can()
		return
	if not can_active():
		return
	if not records.has(can_guard):
		_end_can(false, false, "The guard left. Everybody's free!")
		return
	var present_runners := 0
	for id in can_participants:
		if id != can_guard and records.has(id):
			present_runners += 1
	if present_runners == 0:
		_end_can(false, false, "The runners left. Back to toys!")
		return
	if can_state == "grace":
		if elapsed >= can_end_elapsed:
			can_state = "playing"
			can_end_elapsed = minf(elapsed + can_seconds, duration_seconds * CURFEW_PROGRESS - 1.0)
			feedback.emit("Kick the Can is ON!")
			_broadcast_state(true)
		return
	if can_jailed_count() == present_runners:
		var full_roster := present_runners == can_participants.size() - 1
		_end_can(full_roster, false, "The guard caught everyone!" if full_roster else "No free runners remain. Everyone's out!")
		return
	if elapsed >= can_end_elapsed:
		_end_can(false, true, "Time's up! The free runners win.")
		return
	var released := false
	for id in can_participants:
		if records.has(id) and can_role(id) == "jailed" and elapsed >= float(records[id].get("jail_until", 0.0)):
			_release_prisoner(id)
			_tag_feedback(id, "Time served! You're free for now.")
			released = true
	if released:
		_broadcast_state(true)

func _start_can() -> void:
	if not is_host() or can_started or records.size() < 2:
		return
	can_started = true
	can_state = "grace"
	can_end_elapsed = elapsed + can_grace_seconds
	can_participants.clear()
	var ids: Array = records.keys()
	ids.sort_custom(func(a, b): return int(records[a].get("slot", 0)) < int(records[b].get("slot", 0)))
	for id in ids:
		can_participants.append(int(id))
	can_guard = can_participants[posmod(day_number, can_participants.size())]
	if can_guard == hide_seeker:
		can_guard = can_participants[posmod(can_participants.find(can_guard) + 1, can_participants.size())]
	for id in can_participants:
		records[id]["can_role"] = "guard" if id == can_guard else "runner"
		records[id]["jail_until"] = 0.0
		records[id]["can_immunity"] = 0.0
	teleport_requested.emit(can_guard, can_position + Vector3(0.0, 0.05, 1.2))
	_refresh_visuals()
	feedback.emit("Kick the Can! " + ("Guard the can!" if local_can_role() == "guard" else "Get ready, runners!"))
	_broadcast_state(true)

func _end_can(guard_won: bool, award_runners: bool, message: String) -> void:
	if not is_host():
		return
	if guard_won and records.has(can_guard):
		records[can_guard]["can_wins"] = int(records[can_guard].get("can_wins", 0)) + 1
	if award_runners:
		for id in can_participants:
			if records.has(id) and can_role(id) == "runner":
				records[id]["can_survived"] = int(records[id].get("can_survived", 0)) + 1
	for id in can_participants:
		if records.has(id) and can_role(id) == "jailed":
			_release_prisoner(id)
	can_state = "complete"
	can_outcome = message
	can_end_elapsed = elapsed
	_refresh_visuals()
	feedback.emit(message)
	_broadcast_state(true)

func _release_prisoner(id: int) -> void:
	if records.has(id):
		records[id]["can_role"] = "runner"
		records[id]["jail_until"] = 0.0
		records[id]["can_immunity"] = elapsed + CAN_IMMUNITY_SECONDS

func get_jail_position(slot: int) -> Vector3:
	if is_instance_valid(world) and world.has_method("get_jail_position"):
		return world.call("get_jail_position", slot)
	return Vector3(float(slot % 4) * 1.2 - 1.2, .05, -24.5 - 1.8 * float(slot / 4))

func _try_can_action(peer_id: int) -> bool:
	if not is_host() or not can_active() or can_state != "playing" or not can_participants.has(peer_id) or not records.has(peer_id):
		return false
	var role := can_role(peer_id)
	if not role in ["guard", "runner"] or elapsed < float(_can_next_action.get(peer_id, 0.0)):
		return false
	var actor := _player_node(peer_id)
	if not is_instance_valid(actor):
		return false
	_can_next_action[peer_id] = elapsed + TAG_COOLDOWN
	if role == "guard":
		if peer_id != can_guard:
			return false
		var nearest := 0
		var distance := TAG_RANGE + 0.01
		for id in can_participants:
			if not records.has(id) or can_role(id) != "runner" or elapsed < float(records[id].get("can_immunity", 0.0)):
				continue
			var candidate := _player_node(id)
			if not is_instance_valid(candidate):
				continue
			var d := candidate.global_position.distance_to(actor.global_position)
			if d <= TAG_RANGE and d < distance and _can_tag(actor, candidate):
				nearest = id
				distance = d
		if nearest == 0:
			_tag_feedback(peer_id, "Aim at an exposed nearby runner. No tags through walls.")
			return false
		records[nearest]["can_role"] = "jailed"
		records[nearest]["jail_until"] = elapsed + CAN_JAIL_SECONDS
		records[peer_id]["can_catches"] = int(records[peer_id].get("can_catches", 0)) + 1
		var victim := _player_node(nearest)
		audio_cue.emit("tag", victim.global_position)
		teleport_requested.emit(nearest, get_jail_position(int(records[nearest]["slot"])))
		_tag_feedback(nearest, "Jail! A friend can free you by kicking the can.")
		_tag_feedback(peer_id, "Captured %s! +100 Street Cred" % records[nearest]["name"])
		_broadcast_state(true)
		return true
	# Runner actions target the fixed game can, never other players.
	if not _can_reach(actor):
		_tag_feedback(peer_id, "Get close, face the can, and press Q.")
		return false
	if can_jailed_count() == 0:
		_tag_feedback(peer_id, "Nobody's in jail yet. Save your kick!")
		return false
	if elapsed - can_kick_at < 1.0:
		return false
	var released := 0
	for id in can_participants:
		if records.has(id) and can_role(id) == "jailed":
			_release_prisoner(id)
			_tag_feedback(id, "Kicked free! Run!")
			released += 1
	can_rescued_total += released
	records[peer_id]["can_kicks"] = int(records[peer_id].get("can_kicks", 0)) + 1
	records[peer_id]["can_freed"] = int(records[peer_id].get("can_freed", 0)) + released
	can_kick_at = elapsed
	can_kick_direction = (can_position - actor.global_position)
	can_kick_direction.y = 0.0
	can_kick_direction = can_kick_direction.normalized() if can_kick_direction.length() > 0.01 else Vector3.FORWARD
	audio_cue.emit("can_kick", can_position)
	_tag_feedback(peer_id, "JAILBREAK! %d freed · +%d Street Cred" % [released, 100 + 100 * released])
	_broadcast_state(true)
	return true

func _can_reach(actor: Node3D) -> bool:
	var origin := actor.global_position + Vector3.UP * 1.35
	var look := actor.get_node_or_null("Look") as Node3D
	if is_instance_valid(look):
		origin = look.global_position
	var goal := can_position + Vector3.UP * 0.25
	var offset := goal - origin
	if offset.length() > CAN_KICK_RANGE or offset.length_squared() < .001:
		return false
	var facing := -actor.global_basis.z.normalized()
	if actor.has_method("aim_direction"):
		facing = actor.call("aim_direction")
	if facing.dot(offset.normalized()) < .34:
		return false
	var exclusions: Array[RID] = []
	if actor is CollisionObject3D:
		exclusions.append(actor.get_rid())
	var query := PhysicsRayQueryParameters3D.create(origin, goal, 3, exclusions)
	query.collide_with_areas = false
	return actor.get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func _make_can_markers() -> void:
	_can_visual = Node3D.new()
	_can_visual.name = "KickCanMarker"
	add_child(_can_visual)
	_can_visual.position = can_position
	var circle := TorusMesh.new()
	circle.inner_radius = 1.15
	circle.outer_radius = 1.22
	circle.ring_segments = 32
	_mesh(_can_visual, circle, _mat(Color("#efb45f"), true), Vector3(0,.045,0))
	_can_body = Node3D.new()
	_can_body.name = "AnimatedCan"
	_can_visual.add_child(_can_body)
	var tin := CylinderMesh.new()
	tin.top_radius = .23
	tin.bottom_radius = .23
	tin.height = .47
	var metal := _mat(Color("#ccd0cb"))
	metal.metallic = .68
	metal.roughness = .38
	_mesh(_can_body, tin, metal, Vector3.UP*.26)
	var wrap := CylinderMesh.new()
	wrap.top_radius = .236
	wrap.bottom_radius = .236
	wrap.height = .29
	_mesh(_can_body, wrap, _mat(Color("#bc5c4f")), Vector3.UP*.26)
	var lip := CylinderMesh.new()
	lip.top_radius = .244
	lip.bottom_radius = .244
	lip.height = .055
	_mesh(_can_body, lip, metal, Vector3.UP*.49)
	_mesh(_can_body, lip, metal, Vector3.UP*.03)
	var marker := Label3D.new()
	marker.text = "KICK THE CAN"
	marker.font_size = 46
	marker.pixel_size = .010
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.no_depth_test = true
	marker.modulate = Color("#ffd58d")
	marker.outline_size = 8
	marker.position = Vector3.UP*2.7
	_can_visual.add_child(marker)
	_jail_visual = Node3D.new()
	_jail_visual.name = "JailChalkCircle"
	add_child(_jail_visual)
	var center := Vector3.ZERO
	for slot in range(8):
		center += get_jail_position(slot)
	center /= 8.0
	_jail_visual.position = center
	var jail_ring := TorusMesh.new()
	jail_ring.inner_radius = 2.7
	jail_ring.outer_radius = 2.82
	jail_ring.ring_segments = 40
	_mesh(_jail_visual, jail_ring, _mat(Color("#d76d58"), true), Vector3(0,.035,0))
	var jail_label := Label3D.new()
	jail_label.text = "JAIL"
	jail_label.font_size = 48
	jail_label.pixel_size = .011
	jail_label.modulate = Color("#ff977c")
	jail_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	jail_label.no_depth_test = true
	jail_label.outline_size = 8
	jail_label.position = Vector3.UP*2.8
	_jail_visual.add_child(jail_label)

func _animate_can() -> void:
	if not is_instance_valid(_can_body):
		return
	var kick_age := elapsed - can_kick_at
	if kick_age >= 0.0 and kick_age < 1.4:
		var t := kick_age / 1.4
		_can_body.position = can_kick_direction * (sin(t * PI) * 1.7) + Vector3.UP*sin(t*PI)*.85
		_can_body.rotation.z = sin(t * PI) * 2.5
		_can_body.rotation.x = sin(t * PI * 2.0) * .8
	else:
		_can_body.position = Vector3.ZERO
		_can_body.rotation = Vector3.ZERO

# ---- Host-scheduled neighborhood event -----------------------------------
func _reset_event() -> void:
	event_state = "waiting"
	event_seed = 0
	event_id = ""
	event_start_elapsed = 0.0
	event_end_elapsed = 0.0
	_apply_event_visuals()

func _schedule_event() -> void:
	event_seed = int(Time.get_ticks_usec()) ^ (day_number * 100003)
	var rng := RandomNumberGenerator.new()
	rng.seed = event_seed
	event_id = "sprinkler" if rng.randi_range(0, 1) == 0 else "toy_rush"
	event_start_elapsed = duration_seconds * .02
	event_end_elapsed = minf(event_start_elapsed + 18.0, duration_seconds * .095)
	event_end_elapsed = minf(event_end_elapsed, duration_seconds * hide_start_fraction - .5)
	event_state = "scheduled" if event_end_elapsed - event_start_elapsed >= 2.0 else "complete"

func event_active() -> bool:
	return active and not curfew_on and event_state == "active"

func event_seconds_left() -> int:
	return maxi(0, int(ceil(event_end_elapsed - elapsed)))

func event_text() -> String:
	if event_id == "sprinkler":
		return "SPRINKLER CHAOS! Watch out for the slippery lawn."
	if event_id == "toy_rush":
		return "TOY RUSH! Deliver toys for double Street Cred."
	return ""

func _update_event() -> void:
	if not is_host() or curfew_on:
		return
	if event_state == "scheduled" and elapsed >= event_start_elapsed:
		if elapsed >= event_end_elapsed or hide_active() or can_active():
			_end_event()
			return
		event_state = "active"
		_apply_event_visuals()
		feedback.emit(event_text())
		audio_cue.emit("event", get_local_position())
		_broadcast_state(true)
	elif event_state == "active" and (elapsed >= event_end_elapsed or hide_active() or can_active()):
		_end_event()

func _end_event() -> void:
	if event_state in ["waiting", "complete"]:
		return
	event_state = "complete"
	_apply_event_visuals()
	_broadcast_state(true)

func _apply_event_visuals() -> void:
	if is_instance_valid(world) and world.has_method("set_event_active"):
		world.call("set_event_active", "sprinkler", event_active() and event_id == "sprinkler")
