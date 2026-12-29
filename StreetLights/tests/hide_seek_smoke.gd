extends SceneTree
## Run: godot --headless --path . --script tests/hide_seek_smoke.gd
## Host-authority gameplay checks using real 3D collision objects.
const RoundSystem = preload("res://scripts/round_system.gd")
const GameHUD = preload("res://scripts/hud.gd")

class MockWorld extends Node3D:
	func get_token_positions() -> Array[Vector3]:
		return [Vector3(30, .6, 2), Vector3(40, .6, 2), Vector3(45, .6, 2)]
	func get_home(slot: int) -> Vector3:
		return Vector3(30 + 4 * slot, 0, 20)
	func get_home_radius() -> float:
		return 2.75
	func get_stash() -> Vector3:
		return Vector3(0, 0, 12)
	func set_evening(_progress: float) -> void:
		pass

class MockPlayer extends CharacterBody3D:
	var display_name: String = "Test Kid"
	var slot: int = 0
	func _ready() -> void:
		collision_layer = 2
		collision_mask = 1
		var cs := CollisionShape3D.new()
		var shape := CapsuleShape3D.new()
		shape.height = 1.5
		shape.radius = .3
		cs.shape = shape
		cs.position.y = .75
		add_child(cs)
	func aim_direction() -> Vector3:
		return -global_basis.z.normalized()

var failures: int = 0
var players: Node3D
var round_system
var hider_b: MockPlayer
var seeker: MockPlayer
var world: Node3D

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, title: String) -> void:
	if condition:
		print("HIDE SEEK PASS: ", title)
	else:
		push_error("HIDE SEEK FAIL: " + title)
		failures += 1

func _new_player(id: int, slot: int, pos: Vector3) -> MockPlayer:
	var player := MockPlayer.new()
	player.name = str(id)
	player.slot = slot
	player.display_name = "Kid %d" % id
	players.add_child(player)
	player.position = pos
	return player

func _tick(delta: float) -> void:
	round_system._process(delta)

func _wall() -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	world.add_child(body)
	body.position = Vector3(0, .8, -1)
	var shape := BoxShape3D.new()
	shape.size = Vector3(2, 1.6, .2)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	return body

func _run() -> void:
	world = MockWorld.new()
	root.add_child(world)
	players = Node3D.new()
	root.add_child(players)
	seeker = _new_player(1, 0, Vector3.ZERO)
	round_system = RoundSystem.new()
	root.add_child(round_system)
	round_system.set_process(false)
	round_system.duration_seconds = 100.0
	round_system.hide_start_fraction = 0.05
	round_system.hide_grace_seconds = 5.0
	round_system.seek_seconds = 15.0
	round_system.setup(world, players)
	var hud := GameHUD.new()
	root.add_child(hud)
	hud.set_process(false)
	hud.setup(round_system)
	hud.enter_game()
	round_system.start_day()
	_tick(6)
	check(not round_system.hide_started, "solo never starts fake multiplayer Hide & Seek")
	hider_b = _new_player(2, 1, Vector3(0, 0, -2))
	var hider_c := _new_player(3, 2, Vector3(12, 0, -2))
	_tick(.01)
	check(round_system.hide_state == "hiding" and round_system.hide_seeker == 1 and round_system.player_role(2) == "hider" and round_system.player_role(3) == "hider", "two or more players trigger real roles")
	check(round_system.local_seeker_blind() and round_system.is_seeker_locked(1) and not round_system.is_seeker_locked(2), "only seeker is locked during grace")
	hud._process(.01)
	check(hud._blind_overlay.visible, "opaque seeker countdown is shown")
	check(not round_system._try_tag(1), "grace cannot be skipped by requesting a tag")
	var late := _new_player(4, 3, Vector3(20, 0, 0))
	_tick(.01)
	check(round_system.player_role(4) == "spectator" and not round_system.hide_participants.has(4), "late join is not silently added as hider")
	_tick(5.1)
	hud._process(.01)
	check(round_system.hide_state == "seeking" and not round_system.local_seeker_blind() and not hud._blind_overlay.visible, "host countdown releases seeking")
	check(not round_system._try_tag(2), "non-seeker cannot tag")
	await physics_frame
	seeker.rotation.y = PI
	check(not round_system._try_tag(1), "aiming away does not tag")
	seeker.rotation.y = 0.0
	_tick(.8)
	var barrier := _wall()
	await physics_frame
	await physics_frame
	check(not round_system._try_tag(1) and round_system.player_role(2) == "hider", "solid cover blocks tag ray")
	world.remove_child(barrier)
	barrier.queue_free()
	hider_b.position = Vector3(0, 0, -4.0)
	_tick(.8)
	await physics_frame
	check(not round_system._try_tag(1), "out of range tag rejected")
	hider_b.position = Vector3(0, 0, -2)
	await physics_frame
	check(not round_system._try_tag(1), "tag attempts respect cooldown")
	_tick(.8)
	await physics_frame
	check(round_system._try_tag(1) and round_system.player_role(2) == "found" and int(round_system.get_record(1).get("tags")) == 1, "visible nearby hider is tagged and scores awarded")
	check(round_system.hiders_remaining() == 1, "found hider immediately leaves active hunt")
	hider_b.position = Vector3(30, 0, 2)
	_tick(.1)
	check(int(round_system.get_record(2).get("carried")) == 1, "found hider can resume toy collection")
	round_system.elapsed = round_system.hide_end_elapsed
	_tick(.01)
	check(round_system.hide_state == "complete" and int(round_system.get_record(3).get("survived")) == 1 and round_system.score_of(round_system.get_record(3)) == 200, "unfound hider wins at timeout")
	var snapshot: Dictionary = round_system._snapshot()
	var replica := RoundSystem.new()
	root.add_child(replica)
	replica.set_process(false)
	replica.setup(world, players)
	replica._apply_snapshot(snapshot)
	check(replica.hide_state == "complete" and replica.player_role(2) == "found" and int(replica.get_record(3).get("survived")) == 1, "authoritative snapshot carries phase, roles and score")
	replica.queue_free()
	round_system.start_day()
	_tick(6)
	check(round_system.hide_state == "hiding" and round_system.hide_seeker == 2, "next day resets and rotates seeker")
	players.remove_child(hider_b)
	hider_b.queue_free()
	_tick(.01)
	check(round_system.hide_state == "complete" and round_system.hide_outcome.contains("seeker left"), "seeker disconnect cancels without trapping others")
	round_system.start_day()
	_tick(6)
	_tick(5.1)
	var active_seeker_id: int = round_system.hide_seeker
	var active_seeker: Node3D = players.get_node(str(active_seeker_id))
	active_seeker.position = Vector3.ZERO
	active_seeker.rotation.y = 0
	for id in round_system.hide_participants:
		if id != active_seeker_id:
			players.get_node(str(id)).position = Vector3(0, 0, -2)
			await physics_frame
			round_system._try_tag(active_seeker_id)
			_tick(.8)
			# Clear the found player from the line of sight.
			players.get_node(str(id)).position = Vector3(15, 0, 0)
	check(round_system.hide_state == "complete" and int(round_system.get_record(active_seeker_id).get("seek_win")) == 1, "all hiders found ends hunt and awards seeker win")
	round_system.start_day()
	_tick(6)
	round_system.elapsed = round_system.duration_seconds * RoundSystem.CURFEW_PROGRESS
	_tick(.01)
	check(round_system.curfew_on and not round_system.hide_active() and round_system.hide_state == "complete", "curfew ends an in-progress hunt")
	round_system.reset_day()
	check(round_system.hide_state == "waiting" and round_system.hide_participants.is_empty(), "leave/reset clears hide-and-seek")
	print("HIDE SEEK SMOKE failures=", failures)
	quit(failures)
