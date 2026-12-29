extends SceneTree
## Two-process ENet synthetic-voice test. Does not open a real microphone.
## Terminal 1: godot --headless --script tests/voice_network.gd -- host
## Terminal 2: godot --headless --script tests/voice_network.gd -- client
const Voice := preload("res://scripts/proximity_voice.gd")
const PORT := 24578

class TestKid extends Node3D:
	var display_name := "Synthetic Kid"

var _host := false
var _players: Node3D
var _voice
var _peer: ENetMultiplayerPeer
var _client_id: int = 0
var _started_at: int = 0
var _failed := 0
var _started := false

func _initialize() -> void:
	call_deferred("_setup")

func _setup() -> void:
	_host = "host" in OS.get_cmdline_user_args()
	_players = Node3D.new()
	_players.name = "Players"
	root.add_child(_players)
	_voice = Voice.new()
	_voice.name = "ProximityVoice"
	root.add_child(_voice)
	_voice.setup(_players)
	_peer = ENetMultiplayerPeer.new()
	var err: Error
	if _host:
		root.multiplayer.peer_connected.connect(_connected_host)
		err = _peer.create_server(PORT, 1)
	else:
		root.multiplayer.connected_to_server.connect(_connected_client)
		root.multiplayer.connection_failed.connect(_connection_failed)
		err = _peer.create_client("127.0.0.1", PORT)
	if err != OK:
		push_error("Cannot start ENet: " + error_string(err))
		quit(2)
		return
	root.multiplayer.multiplayer_peer = _peer
	await create_timer(12.0).timeout
	if not _started:
		push_error("Voice network test connection timeout")
		quit(2)

func _connection_failed() -> void:
	push_error("Synthetic voice client connection failed")
	quit(2)

func _connected_host(id: int) -> void:
	_begin.call_deferred(id)

func _connected_client() -> void:
	_begin.call_deferred(root.multiplayer.get_unique_id())

func _begin(id: int) -> void:
	if _started:
		return
	_started = true
	_client_id = id
	for peer_id in [1, id]:
		var p := TestKid.new()
		p.name = str(peer_id)
		p.position = Vector3(0, 0, 0) if peer_id == 1 else Vector3(3, 0, 0)
		_players.add_child(p)
	_voice.set_session_active(true)
	_started_at = Time.get_ticks_msec()
	_check(not _voice.is_enabled() and not _voice.is_transmitting(), "consent defaults off")
	if _host:
		await _host_scenario()
	else:
		await _client_scenario()
	await _at(5300)
	_check(not _voice.is_transmitting(), "no microphone opened")
	_voice.set_session_active(false)
	_check(not _voice.is_enabled() and _voice._speakers.is_empty(), "consent revoked and audio cleared")
	await _at(5550)
	_peer.close()
	root.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	print("VOICE_NETWORK ", "host" if _host else "client", " ", "PASS" if _failed == 0 else "FAIL %d" % _failed, " (synthetic PCM only)")
	quit(_failed)

func _check(condition: bool, label: String) -> void:
	if not condition:
		_failed += 1
		push_error("FAIL: " + label)

func _at(ms: int) -> void:
	var remaining := float(_started_at + ms - Time.get_ticks_msec()) / 1000.0
	if remaining > 0.0:
		await create_timer(remaining).timeout

func _emit_synthetic() -> void:
	var samples := PackedFloat32Array()
	samples.resize(Voice.FRAME_SAMPLES)
	for i in range(samples.size()):
		samples[i] = 0.06 * sin(TAU * i / 48.0)
	var packet := Voice.encode_pcm(samples)
	for i in range(3):
		_voice._send_packet(packet)
		await create_timer(0.03).timeout

func _move_client(x: float) -> void:
	(_players.get_node(str(_client_id)) as Node3D).position.x = x

func _host_scenario() -> void:
	_voice.set_enabled(true)
	await _at(500)
	_check(_voice._relay_targets(1).is_empty(), "host excludes opted-out client before relay")
	await _emit_synthetic()
	await _at(1600)
	_check(_voice._consent.has(_client_id), "client consent RPC accepted")
	_check(_voice._relay_targets(1).has(_client_id), "nearby consenting client included")
	await _at(1750)
	await _emit_synthetic()
	await _at(2450)
	_check(_voice._speakers.has(_client_id), "client-to-host voice RPC and playback")
	_check(not _voice._speakers.has(1), "host doesn't play its own audio")
	await _at(2650)
	await _emit_synthetic()
	await _at(3200)
	_move_client(50.0)
	await _at(3450)
	_check(_voice._relay_targets(1).is_empty(), "distant client excluded before relay")
	await _emit_synthetic()
	await _at(4050)
	_move_client(3.0)
	_voice.set_enabled(false)
	await _at(4600)
	_check(_voice._relay_targets(_client_id).is_empty(), "host opted-out from receiver targets")
	_check(_voice._speakers.is_empty(), "disabled host has no playback")

func _client_scenario() -> void:
	await _at(900)
	_check(_voice._speakers.is_empty(), "opted-out client receives no audio playback")
	await _at(1100)
	_voice.set_enabled(true)
	await _at(2100)
	_check(_voice._speakers.has(1), "host-to-client voice RPC and playback")
	await _emit_synthetic()
	await _at(2350)
	_voice.set_peer_muted(1, true)
	_check(_voice._speakers.is_empty(), "mute removes active playback")
	await _at(3000)
	_check(_voice._speakers.is_empty(), "muted incoming frames produce no playback")
	await _at(3100)
	_voice.set_peer_muted(1, false)
	await _at(3200)
	_move_client(50.0)
	await _at(3800)
	_check(_voice._speakers.is_empty(), "distant incoming frames produce no playback")
	await _at(4050)
	_move_client(3.0)
	await _at(4400)
	await _emit_synthetic()
	await _at(4850)
	_check(not _voice._speakers.has(_client_id), "client does not play own voice")
