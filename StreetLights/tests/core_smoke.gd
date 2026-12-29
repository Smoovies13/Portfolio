extends SceneTree
## Noninteractive smoke test for the prototype controller/interaction lifecycle.
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _expect(condition: bool, label: String) -> void:
	if condition:
		print("PASS ",label)
	else:
		push_error("FAIL "+label)
		failures += 1

func _frames(count: int) -> void:
	for _index in range(count):
		await physics_frame

func _run() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await _frames(3)
	game._solo()
	await _frames(6)
	var player = game.players.get(1)
	_expect(player != null, "solo local player")
	if player == null:
		quit(1)
		return
	_expect(game.round_system.active, "standalone day started")
	# The headless display cannot capture a hardware pointer. Explicitly enable
	# control while exercising the motor and synthetic mouse event.
	game.set_physics_process(false)
	player.controls_enabled = true
	var initial: Vector3 = player.global_position
	Input.action_press("move_forward")
	await _frames(32)
	Input.action_release("move_forward")
	await _frames(6)
	_expect(player.global_position.distance_to(initial)>0.7,"WASD input moves the character motor")
	var initial_yaw: float = player.rotation.y
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(45.0, -12.0)
	player._unhandled_input(motion)
	_expect(absf(player.rotation.y-initial_yaw)>.07,"mouse look moves camera heading")
	var initial_flops: int = player.ragdoll_count
	player.start_stumble(.8)
	_expect(player.ragdoll_count == initial_flops+1,"flop increments counter")
	await _frames(55)
	_expect(player.visual_flop < .65,"stumble naturally recovers")
	var test_path: String = game._props.keys()[0]
	var prop: RigidBody3D = game._props[test_path]
	player.teleport(prop.global_position + Vector3(0.0, 0.0, 1.5))
	game._take_grab(1,0,test_path)
	_expect(game._held.has("1:0"),"host acquires nearby grabbable prop")
	_expect(is_equal_approx(prop.gravity_scale,.3),"held prop uses spring-control gravity")
	game._release_grab(1,0,true)
	_expect(not game._held.has("1:0"),"throw releases prop")
	_expect(not is_equal_approx(prop.gravity_scale,.3),"release restores prop gravity")
	await _frames(3)
	_expect(prop.linear_velocity.length()>1.0,"throw gives rigid body momentum")
	game.set_physics_process(true)
	game._leave()
	await _frames(3)
	_expect(game.players.is_empty() and not game.round_system.active, "leave cleans player objects and round")
	game._join("http://bad.example",24560)
	_expect(not game._connecting and not game._playing,"invalid join input rejected")
	game._solo()
	await _frames(6)
	_expect(game.players.has(1) and game.round_system.active,"new solo session starts after leaving")
	game._leave()
	await _frames(2)
	print("CORE_SMOKE ", "PASS" if failures == 0 else "FAIL", " failures=",failures)
	quit(0 if failures == 0 else 1)
