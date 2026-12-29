extends SceneTree
## Run: godot --headless --path . --script tests/round_smoke.gd
## Uses controlled positions to exercise the server-side round, including
## disconnect recovery and a grounded result.

const RoundSystem = preload("res://scripts/round_system.gd")
const GameHUD = preload("res://scripts/hud.gd")

class MockWorld extends Node3D:
	var light_progress := 0.0
	func get_token_positions() -> Array[Vector3]:
		return [Vector3(-10, 0.6, 0), Vector3(10, 0.6, 0), Vector3(15, 0.6, 0)]
	func get_home(slot: int) -> Vector3:
		return Vector3(30 + 8 * slot, 0, 0)
	func get_home_radius() -> float:
		return 2.75
	func get_stash() -> Vector3:
		return Vector3(0, 0, 12)
	func set_evening(progress: float) -> void:
		light_progress = progress

class MockPlayer extends Node3D:
	var display_name := "Test Kid"
	var slot := 0

var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, title: String) -> void:
	if not condition:
		push_error("ROUND TEST FAIL: " + title)
		failures += 1
	else:
		print("ROUND TEST PASS: " + title)

func _run() -> void:
	var world := MockWorld.new()
	root.add_child(world)
	var players := Node3D.new()
	root.add_child(players)
	var player := MockPlayer.new()
	player.name = "1"
	players.add_child(player)
	var round_system := RoundSystem.new()
	root.add_child(round_system)
	round_system.set_process(false)
	round_system.duration_seconds = 60.0
	round_system.setup(world, players)
	var hud := GameHUD.new()
	root.add_child(hud)
	hud.set_process(false)
	hud.setup(round_system)
	hud.enter_game()
	round_system.start_day()
	check(round_system.active and round_system.total_tokens == 3, "start day initializes toys")
	player.position = Vector3(-10, 0, 0)
	round_system._process(0.1)
	check(round_system.get_record(1).carried == 1 and not round_system.token_active[0], "proximity pickup")
	player.position = world.get_stash()
	round_system._process(0.1)
	check(round_system.banked_total == 1 and round_system.get_record(1).banked == 1 and round_system.get_record(1).carried == 0, "clubhouse deposit / team score")
	var other := MockPlayer.new()
	other.name = "2"
	other.slot = 1
	players.add_child(other)
	other.position = Vector3(10, 0, 0)
	round_system._process(0.1)
	check(round_system.get_record(2).carried == 1 and not round_system.token_active[1], "second player collects independently")
	players.remove_child(other)
	other.queue_free()
	round_system._process(0.1)
	check(round_system.token_active[1] and not round_system.token_active[0] and not round_system.records.has(2), "disconnect returns carried but not banked toy")
	round_system.elapsed = 48.0
	round_system._process(0.1)
	check(round_system.curfew_on and world.light_progress >= RoundSystem.CURFEW_PROGRESS, "streetlights switch at curfew")
	player.position = world.get_home(0)
	round_system._process(0.1)
	check(round_system.finished and round_system.get_record(1).home and round_system.score_of(round_system.get_record(1)) == 300, "assigned home and score / early finish")
	hud._process(0.1)
	check(hud._result_overlay.visible, "result UI is shown")
	round_system.start_day()
	hud.enter_game()
	player.position = Vector3.ZERO
	round_system._process(0.1)
	check(round_system.active and round_system.day_number == 2 and round_system.banked_total == 0 and round_system.token_active.count(true) == 3, "new independent day resets round")
	round_system.elapsed = 60.0
	round_system._process(0.1)
	check(round_system.finished and not round_system.get_record(1).home and round_system.get_award(round_system.get_record(1)) == "Grounded Until Christmas", "missed curfew award")
	round_system.reset_day()
	hud.reset_to_title()
	check(not round_system.active and not round_system.finished and hud._menu_overlay.visible, "leave returns to title")
	print("ROUND SMOKE failures=", failures)
	quit(failures)
