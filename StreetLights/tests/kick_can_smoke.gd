extends SceneTree
## Host-side actual physics-space KTC validation + timed event/day regression.
## godot --headless --script tests/kick_can_smoke.gd
const RoundSystem := preload("res://scripts/round_system.gd")
const HUD := preload("res://scripts/hud.gd")

class MockWorld extends Node3D:
	var sprinkler_active := false
	func set_evening(_p: float) -> void:
		pass
	func get_token_positions() -> Array[Vector3]:
		return [Vector3(30,.65,0), Vector3(32,.65,0), Vector3(34,.65,0)]
	func get_stash() -> Vector3:
		return Vector3(30,0,8)
	func get_home(slot: int) -> Vector3:
		return Vector3(40+slot*2,0,20)
	func get_home_radius() -> float:
		return 2.5
	func get_can_position() -> Vector3:
		return Vector3(10,.05,-10)
	func get_jail_position(slot: int) -> Vector3:
		return Vector3(10 + 1.2 * (slot%4), .05, -20-float(slot/4)*1.8)
	func set_event_active(event_id: String, enabled: bool) -> void:
		if event_id == "sprinkler":
			sprinkler_active = enabled

class Kid extends CharacterBody3D:
	var slot := 0
	var display_name := "Kid"
	func _ready() -> void:
		collision_layer = 2
		collision_mask = 1
		var col := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.height = 1.5
		cap.radius = .3
		col.shape = cap
		col.position.y = .75
		add_child(col)
	func aim_direction() -> Vector3:
		return -global_basis.z.normalized()

var failures := 0
var world: MockWorld
var players: Node3D
var round_system
var hud
var guard_id := 0
var guard: Kid
var runner_a: Kid
var runner_b: Kid

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if ok:
		print("CAN PASS: ", label)
	else:
		push_error("CAN FAIL: " + label)
		failures += 1

func _tick(dt: float) -> void:
	round_system._process(dt)

func _add_kid(id: int, at: Vector3) -> Kid:
	var p := Kid.new()
	p.name = str(id)
	p.display_name = "Kid %d" % id
	p.slot = id-1
	players.add_child(p)
	p.position = at
	return p

func _barrier(pos: Vector3) -> StaticBody3D:
	var wall := StaticBody3D.new()
	world.add_child(wall)
	wall.position = pos
	wall.collision_layer = 1
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2, 2, .2)
	cs.shape = shape
	wall.add_child(cs)
	return wall

func _remove_barrier(wall: Node) -> void:
	world.remove_child(wall)
	wall.queue_free()

func _reassign_kids() -> void:
	guard_id = round_system.can_guard
	guard = players.get_node(str(guard_id))
	var runners: Array[Kid] = []
	for id in round_system.can_participants:
		if id != guard_id:
			runners.append(players.get_node(str(id)))
	runner_a = runners[0]
	runner_b = runners[1]

func _run() -> void:
	world = MockWorld.new()
	root.add_child(world)
	players = Node3D.new()
	root.add_child(players)
	var host := _add_kid(1, Vector3.ZERO)
	_add_kid(2, Vector3(10,0,0))
	_add_kid(3, Vector3(20,0,0))
	round_system = RoundSystem.new()
	root.add_child(round_system)
	round_system.set_process(false)
	round_system.setup(world, players)
	round_system.teleport_requested.connect(func(id:int, at:Vector3):
		var p: Kid = players.get_node_or_null(str(id))
		if p:
			p.position = at
	)
	hud = HUD.new()
	root.add_child(hud)
	hud.set_process(false)
	hud.setup(round_system)
	hud.enter_game()

	round_system.start_day()
	var rng := RandomNumberGenerator.new()
	rng.seed = round_system.event_seed
	check(round_system.event_id == ("sprinkler" if rng.randi_range(0,1)==0 else "toy_rush"), "event selection is seeded and deterministic")
	round_system.event_id = "toy_rush"
	_tick(5)
	check(round_system.event_active() and not round_system.hide_active() and not round_system.can_active(), "random event occupies separate early-day window")
	host.position = Vector3(30,0,0)
	_tick(.01)
	host.position = world.get_stash()
	_tick(.01)
	check(int(round_system.get_record(1).event_bonus) == 100 and round_system.score_of(round_system.get_record(1)) == 200, "Toy Rush doubles individual delivery score without doubling shared count")
	round_system.event_id = "sprinkler"
	round_system._apply_event_visuals()
	check(world.sprinkler_active, "sprinkler state activates actual world event setter")
	var snapshot_event: Dictionary = round_system._snapshot()
	var replica := RoundSystem.new()
	root.add_child(replica)
	replica.set_process(false)
	replica.setup(world, players)
	replica._apply_snapshot(snapshot_event)
	check(replica.event_active() and replica.event_id == "sprinkler" and replica.event_seed == round_system.event_seed, "event ID, seed and phase replicated")
	replica.queue_free()
	round_system.elapsed = 25
	_tick(.01)
	check(not world.sprinkler_active and not round_system.event_active(), "event ends and clears hazard before Hide & Seek")
	round_system.elapsed = 29
	_tick(.01)
	check(round_system.hide_state == "hiding" and not round_system.can_active(), "Hide & Seek still starts at existing phase")
	round_system.elapsed = round_system.hide_end_elapsed
	_tick(.01)
	round_system.elapsed = round_system.hide_end_elapsed
	_tick(.01)
	check(round_system.hide_state == "complete", "Hide & Seek completes")
	round_system.elapsed = 104
	_tick(.01)
	check(round_system.can_state == "grace" and round_system.can_guard != round_system.hide_seeker, "Kick the Can starts later with different guard")
	_reassign_kids()
	check(guard.global_position.distance_to(round_system.can_position) < 2.0, "guard teleported to can")
	check(round_system.is_player_locked(guard_id) and not round_system._try_can_action(guard_id), "guard grace lock and action rejection")
	round_system.elapsed = round_system.can_end_elapsed
	_tick(.01)
	check(round_system.can_state == "playing" and not round_system.is_player_locked(guard_id), "grace releases guard")
	var late := _add_kid(4, Vector3(10,0,-8))
	_tick(.01)
	check(round_system.can_role(4) == "spectator" and not round_system._try_can_action(4), "late join cannot enter active hunt")

	guard.position = Vector3.ZERO
	guard.rotation.y = 0
	runner_a.position = Vector3(10,0,-8)
	runner_b.position = Vector3(0,0,-2)
	await physics_frame
	check(not round_system._try_can_action(int(str(runner_a.name))), "no kick credit without prisoners")
	var wall := _barrier(Vector3(0,1,-1))
	await physics_frame
	await physics_frame
	check(not round_system._try_can_action(guard_id), "cover prevents guard capture")
	_remove_barrier(wall)
	_tick(.8)
	await physics_frame
	check(round_system._try_can_action(guard_id), "guard captures a nearby visible runner")
	var prisoner_id := int(str(runner_b.name))
	var rescuer_id := int(str(runner_a.name))
	check(round_system.can_role(prisoner_id) == "jailed" and round_system.is_player_locked(prisoner_id) and runner_b.global_position.distance_to(world.get_jail_position(runner_b.slot)) < .05, "captured runner teleports to assigned jail and locks")
	check(not round_system._try_can_action(prisoner_id), "jailed runner cannot tag or kick")
	check(int(round_system.get_record(guard_id).can_catches) == 1, "individual guard capture scored")

	# Move the late join away, then test physical LOS for the rescue can.
	late.position = Vector3(30,0,30)
	var can_wall := _barrier(Vector3(10,1,-9))
	await physics_frame
	await physics_frame
	check(not round_system._try_can_action(rescuer_id) and round_system.can_jailed_count() == 1, "wall prevents kick-through-cover rescue")
	_remove_barrier(can_wall)
	_tick(.8)
	await physics_frame
	check(round_system._try_can_action(rescuer_id), "nearby visible can kick frees prisoner")
	check(round_system.can_jailed_count() == 0 and not round_system.is_player_locked(prisoner_id) and round_system.can_rescued_total == 1, "cooperative rescue releases immediately")
	check(int(round_system.get_record(rescuer_id).can_freed) == 1 and int(round_system.get_record(rescuer_id).can_kicks) == 1 and round_system.can_kick_at >= 0, "rescue points and synchronized kick visual state")
	runner_b.position = Vector3(0,0,-2)
	_tick(.8)
	await physics_frame
	check(not round_system._try_can_action(guard_id), "rescued runner has brief recapture immunity")
	_tick(3.2)
	await physics_frame
	check(round_system._try_can_action(guard_id), "runner can be captured after immunity")
	round_system.elapsed = float(round_system.get_record(prisoner_id).jail_until)
	_tick(.01)
	check(round_system.can_role(prisoner_id) == "runner" and not round_system.is_player_locked(prisoner_id), "jail timeout prevents long forced waiting")
	var can_snapshot: Dictionary = round_system._snapshot()
	var replica2 := RoundSystem.new()
	root.add_child(replica2)
	replica2.set_process(false)
	replica2.setup(world, players)
	replica2._apply_snapshot(can_snapshot)
	check(replica2.can_rescued_total == 1 and replica2.can_guard == guard_id and replica2.can_role(prisoner_id) == "runner", "can roles, guard and rescue score replicate")
	replica2.queue_free()
	round_system.elapsed = round_system.can_end_elapsed
	_tick(.01)
	check(round_system.can_state == "complete" and int(round_system.get_record(rescuer_id).can_survived) == 1, "free runners earn timed outcome")
	hud._process(.01)
	check(not round_system.is_player_locked(guard_id), "HUD/round return to neighborhood")

	# New day, quick real cycle, all caught guard win.
	players.remove_child(late)
	late.queue_free()
	round_system.start_day()
	round_system._start_can()
	_reassign_kids()
	round_system.elapsed = round_system.can_end_elapsed
	round_system._update_can()
	guard.position = Vector3.ZERO
	guard.rotation.y = 0
	runner_a.position = Vector3(0,0,-2)
	runner_b.position = Vector3(20,0,0)
	await physics_frame
	check(round_system._try_can_action(guard_id), "second-day capture works")
	_tick(.8)
	runner_b.position = Vector3(0,0,-2)
	await physics_frame
	check(round_system._try_can_action(guard_id), "guard captures remaining runner")
	_tick(.01)
	check(round_system.can_state == "complete" and int(round_system.get_record(guard_id).can_wins) == 1 and round_system.can_jailed_count() == 0, "all caught gives guard win, all immediately released")

	round_system.start_day()
	round_system._start_can()
	_reassign_kids()
	round_system.elapsed = round_system.can_end_elapsed
	round_system._update_can()
	guard.position = Vector3.ZERO
	guard.rotation.y = 0
	runner_a.position = Vector3(0,0,-2)
	runner_b.position = Vector3(20,0,0)
	await physics_frame
	check(round_system._try_can_action(guard_id), "capture before disconnect")
	players.remove_child(guard)
	guard.queue_free()
	_tick(.01)
	check(round_system.can_state == "complete" and round_system.can_jailed_count() == 0 and round_system.can_outcome.contains("guard left"), "guard disconnect frees prisoners and ends activity")

	round_system.start_day()
	round_system._start_can()
	round_system.elapsed = round_system.duration_seconds * RoundSystem.CURFEW_PROGRESS
	_tick(.01)
	check(round_system.curfew_on and not round_system.can_active() and not world.sprinkler_active, "curfew overrides all activities and hazard")
	round_system.reset_day()
	check(round_system.can_state == "waiting" and round_system.event_state == "waiting" and round_system.can_participants.is_empty(), "leave resets can and event")
	print("KICK CAN SMOKE failures=", failures)
	quit(failures)
