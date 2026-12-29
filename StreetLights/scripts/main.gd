extends Node3D
## Owns the common scene tree, connection lifecycle, pose relay, and host-side prop grabs.
## Sprint 3 is a private direct-IP prototype, not a secure public-lobby implementation.

const PlayerScene := preload("res://scripts/player.gd")
const Neighborhood := preload("res://scripts/neighborhood.gd")
const RoundSystem := preload("res://scripts/round_system.gd")
const GameHUD := preload("res://scripts/hud.gd")
const GameAudio := preload("res://scripts/game_audio.gd")
const MAX_PLAYERS := 8
const POSE_INTERVAL := 0.05
const PROP_INTERVAL := 0.10

var world
var round_system
var hud
var voice
var game_audio
var players_root: Node3D
var menu_camera: Camera3D
var roster: Dictionary = {}
var players: Dictionary = {}
var _props: Dictionary = {}
var _initial_transforms: Dictionary = {}
var _held: Dictionary = {}
var _networked := false
var _connecting := false
var _playing := false
var _connection_elapsed := 0.0
var _pose_elapsed := 0.0
var _prop_elapsed := 0.0
var _qa_mode := ""
var _qa_elapsed := 0.0
var _qa_peak := 0
var _qa_pose_seen := false
var _qa_moved := false
var _qa_contact_done := false
var _dns_id := -1
var _dns_host := ""
var _dns_port := 0
var _contact_cooldowns: Dictionary = {}
var _victim_cooldowns: Dictionary = {}
var _teleport_grace: Dictionary = {}
var _closing := false

func _ready() -> void:
	get_tree().auto_accept_quit = false
	_bind_inputs()
	world = Neighborhood.new()
	world.name = "World"
	add_child(world)
	world.build()
	world.set_evening(0.08)
	players_root = Node3D.new()
	players_root.name = "Players"
	add_child(players_root)
	round_system = RoundSystem.new()
	round_system.name = "RoundSystem"
	add_child(round_system)
	round_system.setup(world, players_root)
	game_audio = GameAudio.new()
	game_audio.name = "GameAudio"
	add_child(game_audio)
	if round_system.has_signal("audio_cue"):
		round_system.audio_cue.connect(_play_cue)
	if round_system.has_signal("teleport_requested"):
		round_system.teleport_requested.connect(_round_teleport)
	hud = GameHUD.new()
	hud.name = "HUD"
	add_child(hud)
	hud.setup(round_system)
	if ResourceLoader.exists("res://scripts/proximity_voice.gd"):
		var VoiceScript = load("res://scripts/proximity_voice.gd")
		voice = VoiceScript.new()
		voice.name = "ProximityVoice"
		add_child(voice)
		voice.setup(players_root)
		if hud.has_method("setup_voice"):
			hud.call("setup_voice",voice)
	hud.host_requested.connect(_host)
	hud.join_requested.connect(_join)
	hud.solo_requested.connect(_solo)
	hud.resume_requested.connect(_resume)
	hud.restart_requested.connect(_restart)
	hud.leave_requested.connect(_leave)
	hud.show_menu()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	menu_camera = Camera3D.new()
	menu_camera.name = "TitleCamera"
	add_child(menu_camera)
	menu_camera.position = Vector3(-24.0, 7.8, 2.0)
	menu_camera.look_at(Vector3(12.0,1.8,0.0))
	menu_camera.fov = 72.0
	menu_camera.current = true
	_cache_props()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	var arguments := OS.get_cmdline_user_args()
	if "--qa-solo" in arguments:
		_qa_mode = "solo"
		_solo.call_deferred()
	elif "--qa-host" in arguments:
		_qa_mode = "host"
		_host.call_deferred(24569)
	elif "--qa-client" in arguments:
		_qa_mode = "client"
		_join.call_deferred("127.0.0.1:24569",24560)
	elif "--qa-hide-host" in arguments:
		_qa_mode = "hide_host"
		round_system.hide_start_fraction = 0.0
		round_system.hide_grace_seconds = 1.0
		_host.call_deferred(24570)
	elif "--qa-hide-client" in arguments:
		_qa_mode = "hide_client"
		_join.call_deferred("127.0.0.1",24570)
	elif "--qa-can-host" in arguments:
		_qa_mode = "can_host"
		round_system.hide_start_fraction = .65
		round_system.can_start_fraction = 0.0
		round_system.can_grace_seconds = 1.0
		_host.call_deferred(24571)
	elif "--qa-can-client" in arguments:
		_qa_mode = "can_client"
		_join.call_deferred("127.0.0.1",24571)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_quit_clean(0)

func _quit_clean(code: int) -> void:
	if _closing:
		return
	_closing = true
	if is_instance_valid(game_audio):
		game_audio.set_session_active(false)
	if is_instance_valid(voice):
		voice.set_session_active(false)
	# Let AudioServer release stopped WAV playbacks before engine shutdown.
	await get_tree().create_timer(.22).timeout
	get_tree().quit(code)

func _bind_inputs() -> void:
	var actions := {"move_forward":KEY_W,"move_back":KEY_S,"move_left":KEY_A,"move_right":KEY_D,"sprint":KEY_SHIFT,"jump":KEY_SPACE,"crouch":KEY_CTRL,"throw_prop":KEY_F,"flop":KEY_R,"shove_player":KEY_E,"tag_player":KEY_Q,"voice_ptt":KEY_V}
	for action: String in actions:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
			var key := InputEventKey.new()
			key.physical_keycode = actions[action]
			InputMap.action_add_event(action,key)

func _unhandled_input(event: InputEvent) -> void:
	if not _playing:
		return
	if event.is_action_pressed("tag_player") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and round_system.has_method("request_action"):
		round_system.request_action()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			hud.show_menu()
		else:
			_resume()
		get_viewport().set_input_as_handled()

func _physics_process(delta: float) -> void:
	if _connecting:
		_poll_dns()
		_connection_elapsed += delta
		if _connection_elapsed > 14.0:
			_return_to_menu("Connection timed out. Check the host address, UDP port, firewall, and whether the host is still in the lobby.")
	if _playing:
		if is_instance_valid(game_audio):
			game_audio.set_evening(round_system.progress())
		var local = players.get(_local_id())
		if local != null:
			var movement_locked: bool = _round_locked(_local_id())
			var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
			local.controls_enabled = captured and not movement_locked
			if is_instance_valid(voice):
				voice.set_input_allowed(captured)
			for id in players:
				var role: String = str(round_system.call("player_role",id)) if round_system.has_method("player_role") else ""
				var can_runner: bool = round_system.can_active() and round_system.can_role(id) == "runner" if round_system.has_method("can_role") else false
				players[id].set_name_tag_visible((role != "hider" or not round_system.hide_active()) and not can_runner)
			if _networked:
				_pose_elapsed += delta
				if _pose_elapsed >= POSE_INTERVAL:
					_pose_elapsed = 0.0
					_send_pose(local)
		if not _networked or multiplayer.is_server():
			_update_grabs()
			_update_contact_cooldowns(delta)
			_update_teleport_grace(delta)
			if _networked:
				_prop_elapsed += delta
				if _prop_elapsed >= PROP_INTERVAL:
					_prop_elapsed = 0.0
					_send_props()
	if not _qa_mode.is_empty():
		_qa_tick(delta)

func _local_id() -> int:
	return multiplayer.get_unique_id() if _networked else 1

func _solo() -> void:
	if _playing or _connecting:
		return
	_networked = false
	_connecting = false
	_apply_roster({1:0})
	_reset_props()
	round_system.start_day()
	_enter_game("Solo practice · no network needed")

func _host(port: int) -> void:
	if _playing or _connecting:
		return
	if port < 1 or port > 65535:
		hud.set_network_status("Enter a valid UDP port (1–65535).")
		return
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS - 1)
	if err != OK:
		hud.set_network_status("Could not host on UDP %d. Port unavailable (%s)." % [port,error_string(err)])
		return
	multiplayer.multiplayer_peer = peer
	_networked = true
	_connecting = false
	_apply_roster({1:0})
	_reset_props()
	round_system.start_day()
	_enter_game("Hosting · UDP %d · %s" % [port,_lan_address()])
	hud.set_network_status("Host ready. LAN friends can join with %s and UDP port %d." % [_lan_address(),port])
	if hud.has_method("set_host_address"):
		hud.call("set_host_address",_lan_address(),port)

func _join(address: String, port: int) -> void:
	if _playing or _connecting:
		return
	var host := address.strip_edges()
	# Host-copy text can be pasted directly: IPv4/DNS:port or [IPv6]:port.
	if host.begins_with("["):
		var bracket := host.find("]")
		if bracket > 1:
			var suffix := host.substr(bracket+1)
			if suffix.begins_with(":") and suffix.substr(1).is_valid_int():
				port = int(suffix.substr(1))
				host = host.substr(1,bracket-1)
			elif suffix.is_empty():
				host = host.substr(1,bracket-1)
	elif host.count(":") == 1 and not host.contains("://"):
		var pieces := host.split(":",false)
		if pieces.size() == 2 and pieces[1].is_valid_int():
			host = pieces[0]
			port = int(pieces[1])
	if port < 1 or port > 65535:
		hud.set_network_status("Enter a valid UDP port (1–65535).")
		return
	if host.is_empty() or host.contains("://") or host.contains("/") or host.contains(" ") or (host.contains(":") and not host.is_valid_ip_address()):
		hud.set_network_status("Enter a bare IP/hostname or paste the copied host:port address.")
		return
	if host.is_valid_ip_address():
		_open_client(host,host,port)
		return
	var numeric_dotted := RegEx.new()
	numeric_dotted.compile("^[0-9.]+$")
	if numeric_dotted.search(host) != null:
		hud.set_network_status("That IP address is invalid. Check its four numeric groups.")
		return
	var hostname_pattern := RegEx.new()
	hostname_pattern.compile("^[a-zA-Z0-9][a-zA-Z0-9.-]{0,252}$")
	if hostname_pattern.search(host) == null:
		hud.set_network_status("That hostname is not valid. Use a bare IP address or DNS name.")
		return
	_dns_id = IP.resolve_hostname_queue_item(host,IP.TYPE_ANY)
	if _dns_id < 0:
		hud.set_network_status("Cannot start hostname lookup. Check the address or use an IP.")
		return
	_dns_host = host
	_dns_port = port
	_connecting = true
	_connection_elapsed = 0.0
	hud.set_network_status("Looking up "+host+"…")

func _poll_dns() -> void:
	if _dns_id < 0:
		return
	var status := IP.get_resolve_item_status(_dns_id)
	if status == IP.RESOLVER_STATUS_WAITING:
		return
	var resolved := IP.get_resolve_item_address(_dns_id) if status == IP.RESOLVER_STATUS_DONE else ""
	var host := _dns_host
	var port := _dns_port
	_cancel_dns()
	if resolved.is_empty() or not resolved.is_valid_ip_address():
		_connecting = false
		hud.set_network_status("Could not resolve that address. Check the host IP or hostname.")
		return
	_open_client(resolved,host,port)

func _cancel_dns() -> void:
	if _dns_id >= 0:
		IP.erase_resolve_item(_dns_id)
	_dns_id = -1
	_dns_host = ""
	_dns_port = 0

func _open_client(resolved: String, host: String, port: int) -> void:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(resolved, port)
	if err != OK:
		_connecting = false
		hud.set_network_status("Could not open connection: %s." % error_string(err))
		return
	_networked = true
	_connecting = true
	_connection_elapsed = 0.0
	multiplayer.multiplayer_peer = peer
	_freeze_client_props()
	hud.set_network_status("Connecting to %s:%d…" % [host,port])

func _lan_address() -> String:
	var best := "127.0.0.1"
	for address: String in IP.get_local_addresses():
		var private_172 := false
		if address.begins_with("172.") and not address.contains(":"):
			var parts := address.split(".")
			if parts.size() == 4:
				private_172 = int(parts[1]) >= 16 and int(parts[1]) <= 31
		if address.begins_with("192.168.") or address.begins_with("10.") or private_172:
			return address
		if not address.contains(":") and not address.begins_with("127.") and not address.begins_with("169.254."):
			best = address
	return best

func _enter_game(info: String) -> void:
	_playing = true
	_connecting = false
	if is_instance_valid(voice):
		voice.set_session_active(_networked)
	if is_instance_valid(game_audio):
		game_audio.set_session_active(true)
	hud.set_lobby_info(info)
	hud.enter_game()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var p = players.get(_local_id())
	if p != null:
		p.controls_enabled = true
		if p.get("_camera") != null:
			p.get("_camera").current = true

func _resume() -> void:
	if _playing:
		hud.enter_game()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _leave() -> void:
	_return_to_menu("Session left. Ready for another summer day.")

func _return_to_menu(message: String) -> void:
	# Stop callbacks from the old peer before replacing it.
	_playing = false
	_connecting = false
	_networked = false
	_cancel_dns()
	if is_instance_valid(voice):
		voice.set_session_active(false)
	if is_instance_valid(game_audio):
		game_audio.set_session_active(false)
	_teleport_grace.clear()
	_contact_cooldowns.clear()
	_victim_cooldowns.clear()
	_clear_grabs()
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_clear_players()
	round_system.reset_day()
	_reset_props()
	world.set_evening(0.08)
	menu_camera.current = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.reset_to_title()
	if hud.has_method("set_host_address"):
		hud.call("set_host_address","",0)
	hud.set_network_status(message)

func _restart() -> void:
	if not _playing or (_networked and not multiplayer.is_server()):
		return
	_reset_scene_players()
	_reset_props()
	round_system.start_day()
	if _networked:
		_reset_remote_scene.rpc()
	hud.enter_game()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

@rpc("authority","call_remote","reliable")
func _reset_remote_scene() -> void:
	_reset_scene_players()
	hud.enter_game()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _reset_scene_players() -> void:
	_clear_grabs()
	_teleport_grace.clear()
	_contact_cooldowns.clear()
	_victim_cooldowns.clear()
	for id in players:
		var p = players[id]
		p.teleport(world.get_spawn(p.slot))
		p.rotation.y = PI if world.get_spawn(p.slot).z < 0.0 else 0.0
		p.ragdoll_count = 0
		p.hands = 0
		p.visual_flop = 0.0

func _on_connected() -> void:
	if not _networked:
		return
	hud.set_network_status("Connected. Syncing the neighborhood…")

func _on_connection_failed() -> void:
	_return_to_menu("Failed to connect. Check that the host is running and that the selected UDP port is reachable.")

func _on_server_disconnected() -> void:
	_return_to_menu("The host disconnected. Your session has ended.")

func _on_peer_connected(id: int) -> void:
	if not _networked or not multiplayer.is_server():
		return
	var next_roster := roster.duplicate()
	var slot := -1
	for i in range(MAX_PLAYERS):
		if not next_roster.values().has(i):
			slot = i
			break
	if slot < 0:
		multiplayer.multiplayer_peer.disconnect_peer(id)
		return
	next_roster[id] = slot
	_apply_roster(next_roster)
	_receive_roster.rpc(roster)
	round_system.sync_peer(id)
	_send_props()

func _on_peer_disconnected(id: int) -> void:
	if not _networked or not multiplayer.is_server():
		return
	_release_for_peer(id)
	_contact_cooldowns.erase(id)
	_victim_cooldowns.erase(id)
	_teleport_grace.erase(id)
	var next_roster := roster.duplicate()
	next_roster.erase(id)
	_apply_roster(next_roster)
	_receive_roster.rpc(roster)

@rpc("authority","call_remote","reliable")
func _receive_roster(new_roster: Dictionary) -> void:
	_apply_roster(new_roster)
	if not _playing and players.has(_local_id()):
		_enter_game("Connected · direct-IP lobby")

func _apply_roster(new_roster: Dictionary) -> void:
	var old_ids := players.keys()
	for id in old_ids:
		if not new_roster.has(id):
			var old_player: Node = players[id]
			_release_for_peer(id)
			players_root.remove_child(old_player)
			old_player.queue_free()
			players.erase(id)
	roster = new_roster.duplicate()
	for id in roster:
		if players.has(id):
			continue
		var p = PlayerScene.new()
		p.name = str(id)
		p.slot = int(roster[id])
		p.display_name = "Kid %02d" % (p.slot+1)
		p.is_local = int(id) == _local_id()
		p.world_map = world
		p.position = world.get_spawn(p.slot)
		p.rotation.y = PI if p.position.z < 0.0 else 0.0
		p.grab_requested.connect(_local_grab)
		p.release_requested.connect(_local_release)
		p.throw_requested.connect(_local_throw)
		p.player_contact_requested.connect(_local_player_contact)
		p.audio_cue.connect(_play_cue)
		players_root.add_child(p)
		players[id] = p

func _clear_players() -> void:
	for node in players_root.get_children():
		players_root.remove_child(node)
		node.queue_free()
	players.clear()
	roster.clear()

func _send_pose(p) -> void:
	if multiplayer.is_server():
		_receive_pose.rpc(1,p.global_position,p.rotation.y,p.network_pitch,p.velocity,p.hands,p.visual_flop,p.ragdoll_count,p.crouched_pose)
	else:
		_submit_pose.rpc_id(1,p.global_position,p.rotation.y,p.network_pitch,p.velocity,p.hands,p.visual_flop,p.ragdoll_count,p.crouched_pose)

@rpc("any_peer","call_remote","unreliable_ordered",1)
func _submit_pose(pos: Vector3, yaw: float, pitch: float, vel: Vector3, hands: int, flop: float, count: int, crouch: bool) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if _round_locked(id) or _teleport_grace.has(id):
		return
	if not players.has(id) or not pos.is_finite() or not vel.is_finite() or not is_finite(yaw) or not is_finite(pitch) or not is_finite(flop):
		return
	if absf(pos.x) > 55.0 or absf(pos.z) > 45.0 or pos.y > 25.0 or pos.y < -10.0:
		return
	pitch = clampf(pitch,-1.43,1.43)
	vel = vel.limit_length(35.0)
	players[id].apply_remote(pos,yaw,pitch,vel,hands,flop,count,crouch)
	_receive_pose.rpc(id,pos,yaw,pitch,vel,hands,flop,count,crouch)

@rpc("authority","call_remote","unreliable_ordered",1)
func _receive_pose(id: int, pos: Vector3, yaw: float, pitch: float, vel: Vector3, hands: int, flop: float, count: int, crouch: bool) -> void:
	if players.has(id) and id != _local_id():
		players[id].apply_remote(pos,yaw,pitch,vel,hands,flop,count,crouch)

func _cache_props() -> void:
	for prop in get_tree().get_nodes_in_group("grab_prop"):
		if prop is RigidBody3D and world.is_ancestor_of(prop):
			var path := str(world.get_path_to(prop))
			_props[path] = prop
			_initial_transforms[path] = prop.global_transform

func _freeze_client_props() -> void:
	for prop in _props.values():
		prop.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		prop.freeze = true

func _reset_props() -> void:
	_clear_grabs()
	for path in _props:
		var prop: RigidBody3D = _props[path]
		prop.freeze = true
		prop.global_transform = _initial_transforms[path]
		prop.linear_velocity = Vector3.ZERO
		prop.angular_velocity = Vector3.ZERO
		prop.freeze = _networked and not multiplayer.is_server()
		prop.sleeping = false

func _local_grab(hand: int, prop: RigidBody3D) -> void:
	var path := str(world.get_path_to(prop))
	if _networked and not multiplayer.is_server():
		_request_grab.rpc_id(1,hand,path)
	else:
		_take_grab(_local_id(),hand,path)

func _local_release(hand: int) -> void:
	if _networked and not multiplayer.is_server():
		_request_release.rpc_id(1,hand,false)
	else:
		_release_grab(_local_id(),hand,false)

func _local_throw(hand: int) -> void:
	if _networked and not multiplayer.is_server():
		_request_release.rpc_id(1,hand,true)
	else:
		_release_grab(_local_id(),hand,true)

@rpc("any_peer","call_remote","reliable")
func _request_grab(hand: int, path: String) -> void:
	if multiplayer.is_server():
		_take_grab(multiplayer.get_remote_sender_id(),hand,path)

@rpc("any_peer","call_remote","reliable")
func _request_release(hand: int, toss: bool) -> void:
	if multiplayer.is_server():
		_release_grab(multiplayer.get_remote_sender_id(),hand,toss)

func _grab_key(id: int, hand: int) -> String:
	return "%d:%d" % [id, hand]

func _take_grab(id: int, hand: int, path: String) -> void:
	if hand < 0 or hand > 1 or not players.has(id) or not _props.has(path):
		return
	var p = players[id]
	if p.is_flopping() or _round_locked(id):
		return
	var prop: RigidBody3D = _props[path]
	if p.global_position.distance_to(prop.global_position) > 3.25:
		return
	for info in _held.values():
		if info.path == path:
			return
	_release_grab(id,hand,false)
	_held[_grab_key(id,hand)] = {"id":id,"hand":hand,"path":path,"gravity":prop.gravity_scale}
	prop.gravity_scale = 0.3
	prop.sleeping = false
	_play_cue("prop_grab",prop.global_position)

func _release_grab(id: int, hand: int, toss: bool) -> void:
	var key := _grab_key(id,hand)
	if not _held.has(key):
		return
	var info: Dictionary = _held[key]
	_held.erase(key)
	if not _props.has(info.path):
		return
	var prop: RigidBody3D = _props[info.path]
	prop.gravity_scale = info.gravity
	if toss and players.has(id):
		var aim: Vector3 = players[id].aim_direction()
		prop.apply_central_impulse((aim*9.0+Vector3.UP*2.0)*prop.mass)
		prop.apply_torque_impulse(Vector3(0.4,0.8,0.5)*prop.mass)
		_play_cue("prop_throw",prop.global_position)

func _release_for_peer(id: int) -> void:
	_release_grab(id,0,false)
	_release_grab(id,1,false)

func _clear_grabs() -> void:
	for info in _held.values():
		if _props.has(info.path):
			_props[info.path].gravity_scale = info.gravity
	_held.clear()

func _update_grabs() -> void:
	for key in _held.keys():
		var info: Dictionary = _held[key]
		if not players.has(info.id) or not _props.has(info.path):
			_release_grab(info.id,info.hand,false)
			continue
		var p = players[info.id]
		var target: Vector3 = p.hold_target(info.hand)
		var prop: RigidBody3D = _props[info.path]
		var diff := target-prop.global_position
		if diff.length() > 4.5:
			_release_grab(info.id,info.hand,false)
			continue
		var force := (diff*75.0-prop.linear_velocity*10.0).limit_length(230.0)*prop.mass
		prop.apply_central_force(force)
		prop.sleeping = false

func _play_cue(cue: String, position: Vector3) -> void:
	if is_instance_valid(game_audio):
		game_audio.play_cue(cue,position)

func _round_locked(peer_id: int) -> bool:
	if round_system.has_method("is_player_locked"):
		return bool(round_system.call("is_player_locked",peer_id))
	return bool(round_system.call("is_seeker_locked",peer_id)) if round_system.has_method("is_seeker_locked") else false

func _update_teleport_grace(delta: float) -> void:
	for id in _teleport_grace.keys():
		_teleport_grace[id] = float(_teleport_grace[id])-delta
		if _teleport_grace[id]<=0.0:
			_teleport_grace.erase(id)

func _round_teleport(peer_id: int, position: Vector3) -> void:
	if not players.has(peer_id) or not position.is_finite() or (_networked and not multiplayer.is_server()):
		return
	if absf(position.x)>48.0 or absf(position.z)>37.0 or position.y<-.1 or position.y>15.0:
		return
	_release_for_peer(peer_id)
	_teleport_grace[peer_id] = .32
	_apply_round_teleport(peer_id,position)
	if _networked:
		_receive_round_teleport.rpc(peer_id,position)

func _apply_round_teleport(peer_id: int, position: Vector3) -> void:
	if players.has(peer_id):
		var player = players[peer_id]
		player.teleport(position)
		player.hands = 0

@rpc("authority","call_remote","reliable")
func _receive_round_teleport(peer_id: int, position: Vector3) -> void:
	_apply_round_teleport(peer_id,position)

func _local_player_contact(target_id: int, tug: bool) -> void:
	if _networked and not multiplayer.is_server():
		_submit_player_contact.rpc_id(1,target_id,tug)
	else:
		_try_player_contact(_local_id(),target_id,tug)

@rpc("any_peer","call_remote","reliable")
func _submit_player_contact(target_id: int, tug: bool) -> void:
	if multiplayer.is_server():
		_try_player_contact(multiplayer.get_remote_sender_id(),target_id,tug)

func _update_contact_cooldowns(delta: float) -> void:
	for table in [_contact_cooldowns,_victim_cooldowns]:
		for id in table.keys():
			table[id] = float(table[id])-delta
			if float(table[id]) <= 0.0:
				table.erase(id)

func _try_player_contact(actor_id: int, requested_id: int, tug: bool) -> bool:
	if not _playing or not players.has(actor_id) or _contact_cooldowns.has(actor_id):
		return false
	if _round_locked(actor_id):
		return false
	var actor = players[actor_id]
	if actor.is_flopping():
		return false
	var eye: Vector3 = actor.global_position + Vector3.UP*(1.0 if actor.crouched_pose else 1.48)
	var facing: Vector3 = actor.aim_direction()
	var best_target := 0
	var best_metric := 10.0
	for id: int in players:
		if id == actor_id or (requested_id != 0 and id != requested_id) or _victim_cooldowns.has(id):
			continue
		if _round_locked(id):
			continue
		var victim = players[id]
		if victim.is_flopping():
			continue
		var torso: Vector3 = victim.global_position+Vector3.UP*(.75 if victim.crouched_pose else 1.05)
		var offset := torso-eye
		var distance := offset.length()
		if distance > 2.65 or distance < .15 or facing.dot(offset.normalized()) < .55:
			continue
		var ray := PhysicsRayQueryParameters3D.create(eye,torso,1,[actor.get_rid(),victim.get_rid()])
		if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			continue
		var metric := distance + (1.0-facing.dot(offset.normalized()))
		if metric < best_metric:
			best_target = id
			best_metric = metric
	if best_target == 0:
		return false
	var target = players[best_target]
	var away: Vector3 = target.global_position-actor.global_position
	away.y = 0.0
	if away.length_squared()<.01:
		away = -actor.global_basis.z
	away = away.normalized()
	var impulse := away*(-3.5 if tug else 5.0)+Vector3.UP*(.60 if tug else 1.1)
	_contact_cooldowns[actor_id] = 1.30
	_victim_cooldowns[best_target] = 2.5
	_release_for_peer(best_target)
	_apply_contact_reaction(best_target,impulse,1.18)
	if _networked:
		_receive_contact_reaction.rpc(best_target,impulse,1.18)
	return true

func _apply_contact_reaction(target_id: int, impulse: Vector3, duration: float) -> void:
	if not players.has(target_id):
		return
	var victim = players[target_id]
	_play_cue("shove" if impulse.length()>4.5 else "tug",victim.global_position)
	if victim.is_local:
		victim.start_stumble(duration,impulse)
	else:
		victim.preview_flop(impulse,duration)

@rpc("authority","call_remote","reliable")
func _receive_contact_reaction(target_id: int, impulse: Vector3, duration: float) -> void:
	_apply_contact_reaction(target_id,impulse,duration)

func _send_props() -> void:
	var poses := {}
	for path in _props:
		var prop: RigidBody3D = _props[path]
		poses[path] = prop.global_transform
	_receive_props.rpc(poses)

@rpc("authority","call_remote","unreliable_ordered",2)
func _receive_props(poses: Dictionary) -> void:
	for path in poses:
		if _props.has(path):
			_props[path].global_transform = poses[path]

func _qa_tick(delta: float) -> void:
	_qa_elapsed += delta
	_qa_peak = maxi(_qa_peak,players.size())
	if _qa_mode in ["client","hide_client"] and _playing and _qa_elapsed > 2.0 and not _qa_moved:
		var local = players.get(_local_id())
		if local != null:
			local.teleport(world.get_spawn(0) + Vector3(0.0,0.05,1.65))
			_qa_moved = true
	if _qa_mode == "host":
		for id in players:
			if id != 1:
				var remote = players[id]
				var spawn: Vector3 = world.get_spawn(remote.slot)
				if remote.global_position.distance_to(spawn) > 0.8:
					_qa_pose_seen = true
					if not _qa_contact_done:
						_qa_contact_done = _try_player_contact(1,id,false)
	if _qa_mode == "hide_host" and _playing and round_system.hide_state == "seeking":
		round_system.request_tag()
	if _qa_mode == "can_host" and _playing:
		if round_system.can_state in ["grace","playing"] and not _qa_moved and players.size()>=2:
			# Day 1's remote guard faces positive Z, so place the QA runner
			# in front of the guard. No teleport shortcut exists in real input.
			players[1].teleport(round_system.can_position+Vector3(0,.05,2.7))
			_qa_moved = true
		if round_system.can_state=="complete" and players[1].global_position.distance_to(round_system.get_jail_position(0))<.7:
			_qa_contact_done = true
	if _qa_mode == "can_client" and _playing:
		if round_system.local_can_role()=="guard" and players.has(_local_id()):
			var guard = players[_local_id()]
			if guard.global_position.distance_to(round_system.can_position+Vector3(0,.05,1.2))<.75:
				_qa_moved = true
			if _qa_moved and round_system.can_state=="playing" and _qa_elapsed>2.5 and not _qa_contact_done:
				round_system.request_action()
				_qa_contact_done = true
	if _qa_elapsed < (8.0 if _qa_mode in ["host","hide_host","can_host"] else 5.0):
		return
	var required := 1 if _qa_mode == "solo" else 2
	var ok: bool = _playing and _qa_peak >= required and players.has(_local_id()) and round_system.active
	if _qa_mode == "host":
		ok = ok and _qa_pose_seen and _qa_contact_done
	elif _qa_mode == "client":
		ok = ok and _qa_moved and players.size() == 2 and players[_local_id()].ragdoll_count > 0
	elif _qa_mode == "hide_host":
		ok = ok and round_system.hide_started and round_system.hide_state == "complete" and int(round_system.get_local_record().get("seek_win",0)) > 0
	elif _qa_mode == "hide_client":
		ok = ok and round_system.hide_started and round_system.hide_state == "complete" and round_system.local_role() == "found"
	elif _qa_mode == "can_host":
		ok = ok and round_system.can_started and round_system.can_state=="complete" and _qa_moved and _qa_contact_done
	elif _qa_mode == "can_client":
		ok = ok and _qa_moved and round_system.can_started and round_system.can_state=="complete" and int(round_system.get_local_record().get("can_wins",0))>0
	print("STREET_LIGHTS_QA mode=",_qa_mode," players=",players.size()," peak=",_qa_peak," local=",_local_id()," props=",_props.size()," pose_seen=",_qa_pose_seen," contact=",_qa_contact_done," hide=",round_system.hide_state," role=",round_system.local_role()," can=",round_system.can_state," can_role=",round_system.local_can_role()," pass=",ok)
	_qa_mode = ""
	_quit_clean(0 if ok else 1)
