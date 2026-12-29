extends SceneTree
## Deterministic map geometry and activity anchor checks (no graphics).
const Neighborhood := preload("res://scripts/neighborhood.gd")
var _failed := 0
var _checks := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failed += 1
		push_error("FAIL: " + label)

func _ray(world: Node3D, from: Vector3, to: Vector3) -> Dictionary:
	return world.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1))

func _floor_clear(world: Node3D, p: Vector3, label: String) -> void:
	var hit := _ray(world, Vector3(p.x, 1.9, p.z), Vector3(p.x, -0.5, p.z))
	_check(not hit.is_empty() and absf((hit.get("position", Vector3(0, 999, 0)) as Vector3).y) < 0.12, label + " floor clear")

func _run() -> void:
	var world := Neighborhood.new()
	root.add_child(world)
	world.build()
	await physics_frame
	await physics_frame
	for home in range(8):
		_floor_clear(world, world.get_spawn(home), "spawn %d" % home)
		_floor_clear(world, world.get_home(home), "home %d" % home)
	for p in world.get_token_positions():
		_floor_clear(world, p, "token " + str(p))
	_floor_clear(world, world.get_seek_start(), "seeker start")
	_floor_clear(world, world.get_stash(), "clubhouse bank")
	_check(get_nodes_in_group("grab_prop").size() == 19, "19 deterministic props, including two rolling tires")
	_check(world.get_node_or_null("PlaygroundSpareTire") is RigidBody3D, "tire physics body present")
	var spring := Neighborhood.TRAMPOLINE_CENTER
	var surface := _ray(world, spring + Vector3(0, 2, 0), spring - Vector3(0, 1, 0))
	_check(not surface.is_empty() and absf((surface.get("position", Vector3(0, 999, 0)) as Vector3).y - spring.y) < 0.05, "trampoline surface")
	_check(world.get_bounce_impulse(spring, -6.0) > 9.0, "landing launches")
	_check(world.get_bounce_impulse(spring, 4.0) == 0.0, "ascent not relaunched")
	_check(world.get_bounce_impulse(spring + Vector3(3,0,0), -5.0) == 0.0, "outside pad not launched")
	_check(world.get_bounce_impulse(spring + Vector3(0,-0.42,0), -5.0) == 0.0, "ground not launched")
	# An opaque back wall and low ceiling provide genuine physics/LOS cover.
	var covered := _ray(world, Vector3(-22, 0.88, 18.7), Vector3(-22, 0.88, 15.5))
	_check(not covered.is_empty(), "secret base back wall blocks LOS")
	var open_entry := _ray(world, Vector3(-22, 0.88, 13.4), Vector3(-22, 0.88, 15.5))
	_check(open_entry.is_empty(), "secret base entrance clear")
	var ceiling := _ray(world, Vector3(-22, 0.5, 15.5), Vector3(-22, 1.7, 15.5))
	var headroom: float = (ceiling.get("position", Vector3.ZERO) as Vector3).y
	_check(not ceiling.is_empty() and headroom > 1.04 and headroom < 1.3, "crouch clearance")
	var tunnel := _ray(world, Vector3(-2.9, 0.88, 24.5), Vector3(-2.9, 0.88, 28.0))
	_check(tunnel.is_empty(), "play tunnel open both ends")
	var ramp := _ray(world, Vector3(23.7, 3.0, 18.5), Vector3(23.7, -0.1, 18.5))
	var ramp_normal: Vector3 = ramp.get("normal", Vector3.ZERO)
	_check(not ramp.is_empty() and ramp_normal.y > 0.85 and ramp_normal.y < 0.99, "ramp walkable slope")
	for slot in range(8):
		_floor_clear(world, world.get_jail_position(slot), "Kick Can jail slot %d" % slot)
	_floor_clear(world, world.get_can_position(), "Kick Can center")
	var wet := world.get_sprinkler_center()
	_floor_clear(world, wet, "sprinkler center")
	_check(not world.is_event_active("sprinkler") and world.get_surface_traction(wet) == 1.0, "sprinkler defaults dry")
	var water_fx := world.get_node_or_null("WaterOn") as Node3D
	_check(water_fx != null and not water_fx.visible, "water effects start hidden")
	world.set_event_active("sprinkler", true)
	_check(world.is_event_active("sprinkler") and water_fx.visible, "sprinkler and effects on")
	_check(is_equal_approx(world.get_surface_traction(wet), 0.22), "wet acceleration traction on")
	_check(world.get_footstep_surface(wet) == "wet", "wet step surface")
	_check(world.get_surface_traction(wet + Vector3(Neighborhood.SPRINKLER_RADIUS + 0.10, 0, 0)) == 1.0, "outside sprinkler normal")
	_check(world.get_surface_traction(wet + Vector3(0, 0.6, 0)) == 1.0, "airborne normal")
	_check(world.get_surface_traction(Vector3(NAN,0,0)) == 1.0, "invalid coordinate normal")
	# Dummy headless renderer does not expose GPU MultiMesh instance transforms.
	var old_time: float = world._fx_time
	var old_drop: Vector3 = world._water_droplet_transform(0, old_time).origin
	await create_timer(0.12).timeout
	_check(world._fx_time > old_time and old_drop.distance_to(world._water_droplet_transform(0, world._fx_time).origin) > 0.02, "water animation clock and trajectory computed")
	world.set_event_active("sprinkler", false)
	_check(not world.is_event_active("sprinkler") and not water_fx.visible and world.get_surface_traction(wet) == 1.0, "sprinkler clears at round end")
	_check(world.get_footstep_surface(Vector3(0,0.05,0)) == "asphalt", "road footsteps")
	_check(world.get_footstep_surface(Vector3(2,0.05,4.5)) == "concrete", "sidewalk footsteps")
	_check(world.get_footstep_surface(Vector3(-3.85,1.79,-23.9)) == "wood", "clubhouse deck footsteps")
	_check(world.get_footstep_surface(Vector3(4.2,0.05,9.7)) == "grass", "dry grass footsteps")
	_check(world.find_children("*", "MultiMeshInstance3D", true, false).size() > 40, "static scenery batching retained")
	world.set_evening(0.77)
	_check(not world.is_streetlights_on(), "lights off before curfew")
	world.set_evening(0.78)
	_check(world.is_streetlights_on(), "lights on at curfew")
	_check(world.get_node("DuskFireflies").visible, "fireflies visible at dusk")
	world.set_evening(0.0)
	_check(not world.get_node("DuskFireflies").visible, "fireflies hidden in daylight")
	print("NEIGHBORHOOD_SMOKE ", "PASS" if _failed == 0 else "FAIL %d" % _failed, " checks=", _checks, " props=", get_nodes_in_group("grab_prop").size(), " nodes=", world.find_children("*", "", true, false).size())
	quit(_failed)
