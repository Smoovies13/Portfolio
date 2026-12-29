extends Node
## Private-LAN prototype: opt-in, hold-to-talk, ephemeral mono PCM.
## The host validates sender identity, consent, packet rate and proximity before relay.
## No microphone opens until the local user explicitly enables voice and holds V.
## This is not a hardened public voice service, encryption, or a production codec.

signal enabled_changed(enabled: bool)
signal transmitting_changed(active: bool)
signal status_changed(text: String)

const SAMPLE_RATE := 16000
const FRAME_SAMPLES := 320 # 20 milliseconds of audio
const PACKET_BYTES := FRAME_SAMPLES * 2
const MAX_DISTANCE := 19.0
const FULL_GAIN_DISTANCE := 2.0
const PLAYBACK_GAIN := 0.70
const RATE_PER_SECOND := 55.0
const RATE_BURST := 8.0
const SPEAKER_TIMEOUT_MS := 1400

var _players_root: Node3D
var _session_active := false
var _enabled := false
var _input_allowed := false
var _transmitting := false
var _status := "Voice off"
var _consent: Dictionary = {}
var _rates: Dictionary = {}
var _muted: Dictionary = {}
var _speakers: Dictionary = {}
var _last_voice: Dictionary = {}
var _capture: AudioEffectCapture
var _microphone: AudioStreamPlayer
var _capture_bus: StringName
var _input_mix_rate: float = 48000.0
var _sample_phase: float = 0.0
var _sample_sum: float = 0.0
var _sample_count: int = 0
var _tx_samples := PackedInt32Array()


func setup(players_root: Node3D) -> void:
	_players_root = players_root
	if not multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)


func set_session_active(active: bool) -> void:
	if _session_active == active:
		return
	if not active:
		set_enabled(false)
	_session_active = active
	_input_allowed = false
	_consent.clear()
	_rates.clear()
	_muted.clear()
	_stop_capture()
	_clear_speakers()
	_set_status("Voice off")


func is_session_active() -> bool:
	return _session_active


func set_enabled(enabled: bool) -> void:
	var requested := enabled and _session_active
	if _enabled == requested:
		return
	_enabled = requested
	if not _enabled:
		_stop_capture()
		_clear_speakers()
	if _network_connected():
		var me := multiplayer.get_unique_id()
		if multiplayer.is_server():
			_update_consent(me, _enabled)
		else:
			_server_set_consent.rpc_id(1, _enabled)
	enabled_changed.emit(_enabled)
	_set_status("Hold V to talk" if _enabled else "Voice off")


func is_enabled() -> bool:
	return _enabled


func set_input_allowed(allowed: bool) -> void:
	_input_allowed = allowed
	if not allowed:
		_stop_capture()


func is_transmitting() -> bool:
	return _transmitting


func get_status() -> String:
	return _status


func set_peer_muted(peer_id: int, muted: bool) -> void:
	if muted:
		_muted[peer_id] = true
		_remove_speaker(peer_id)
	else:
		_muted.erase(peer_id)


func is_peer_muted(peer_id: int) -> bool:
	return _muted.has(peer_id)


func list_available_peers() -> Dictionary:
	var peers: Dictionary = {}
	if not _session_active or not is_instance_valid(_players_root):
		return peers
	var me := _local_id()
	for child in _players_root.get_children():
		var name_text := str(child.name)
		if not name_text.is_valid_int():
			continue
		var peer_id := name_text.to_int()
		if peer_id <= 0 or peer_id == me or not child is Node3D:
			continue
		var display = child.get("display_name")
		peers[peer_id] = str(display) if display != null else "Kid %d" % peer_id
	return peers


func _local_id() -> int:
	return multiplayer.get_unique_id() if _network_connected() else 1


func _network_connected() -> bool:
	return _session_active and multiplayer.multiplayer_peer != null and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func _player(peer_id: int) -> Node3D:
	if not is_instance_valid(_players_root) or peer_id < 1:
		return null
	return _players_root.get_node_or_null(NodePath(str(peer_id))) as Node3D


func _distance_between(first: int, second: int) -> float:
	var a := _player(first)
	var b := _player(second)
	if a == null or b == null:
		return INF
	return a.global_position.distance_to(b.global_position)


static func distance_gain(distance: float) -> float:
	if not is_finite(distance) or distance >= MAX_DISTANCE:
		return 0.0
	return clampf(1.0 - (maxf(distance, 0.0) - FULL_GAIN_DISTANCE) / (MAX_DISTANCE - FULL_GAIN_DISTANCE), 0.0, 1.0)


static func validate_packet(packet: PackedByteArray) -> bool:
	# Never allocate an audio array based on a remotely supplied length.
	return packet.size() == PACKET_BYTES


static func encode_pcm(samples: PackedFloat32Array) -> PackedByteArray:
	if samples.size() != FRAME_SAMPLES:
		return PackedByteArray()
	var packet := PackedByteArray()
	packet.resize(PACKET_BYTES)
	for i in range(FRAME_SAMPLES):
		var sample := samples[i] if is_finite(samples[i]) else 0.0
		packet.encode_s16(i * 2, roundi(clampf(sample, -1.0, 1.0) * 32767.0))
	return packet


static func decode_pcm(packet: PackedByteArray) -> PackedVector2Array:
	var decoded := PackedVector2Array()
	if not validate_packet(packet):
		return decoded
	decoded.resize(FRAME_SAMPLES)
	for i in range(FRAME_SAMPLES):
		var sample := clampf(float(packet.decode_s16(i * 2)) / 32767.0, -1.0, 1.0) * PLAYBACK_GAIN
		decoded[i] = Vector2(sample, sample)
	return decoded


func _set_status(text: String) -> void:
	if _status != text:
		_status = text
		status_changed.emit(text)


func _process(_delta: float) -> void:
	if not _network_connected() or not _enabled:
		_stop_capture()
		if not _speakers.is_empty():
			_clear_speakers()
		return
	var ptt := _input_allowed and InputMap.has_action("voice_ptt") and Input.is_action_pressed("voice_ptt")
	if ptt and not _transmitting:
		_start_capture()
	elif not ptt:
		_stop_capture()
	if _transmitting:
		_capture_and_send()
	_update_playbacks()


func _start_capture() -> void:
	if _transmitting or not _enabled or not _input_allowed or not _network_connected():
		return
	if not bool(ProjectSettings.get_setting("audio/driver/enable_input", false)):
		_set_status("Microphone input disabled in project settings")
		return
	# Private microphone audio bus. Capture happens before the silent bus gain,
	# so the local microphone is never played back to the local speakers.
	_capture_bus = StringName("StreetLightsCapture_%d" % get_instance_id())
	AudioServer.add_bus()
	var index := AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, _capture_bus)
	AudioServer.set_bus_volume_db(index, -80.0)
	_capture = AudioEffectCapture.new()
	_capture.buffer_length = 0.16
	AudioServer.add_bus_effect(index, _capture)
	_microphone = AudioStreamPlayer.new()
	_microphone.stream = AudioStreamMicrophone.new()
	_microphone.bus = _capture_bus
	add_child(_microphone)
	_input_mix_rate = AudioServer.get_mix_rate()
	_sample_phase = 0.0
	_sample_sum = 0.0
	_sample_count = 0
	_tx_samples.clear()
	_microphone.play()
	_transmitting = true
	transmitting_changed.emit(true)
	_set_status("Talking")


func _stop_capture() -> void:
	var was_transmitting := _transmitting
	_transmitting = false
	if is_instance_valid(_microphone):
		_microphone.stop()
		_microphone.queue_free()
	_microphone = null
	if _capture != null:
		_capture.clear_buffer()
	_capture = null
	if not _capture_bus.is_empty():
		var index := AudioServer.get_bus_index(_capture_bus)
		if index >= 1:
			AudioServer.remove_bus(index)
	_capture_bus = &""
	_tx_samples.clear()
	_sample_sum = 0.0
	_sample_count = 0
	_sample_phase = 0.0
	if was_transmitting:
		transmitting_changed.emit(false)
		_set_status("Hold V to talk" if _enabled else "Voice off")


func _capture_and_send() -> void:
	if _capture == null:
		return
	var available := _capture.get_frames_available()
	if available <= 0:
		return
	# Keep only recent audio on a lag spike; don't queue a delayed conversation.
	var max_frames := maxi(1, int(_input_mix_rate * 0.10))
	if available > max_frames:
		_capture.get_buffer(available - max_frames)
		available = max_frames
	var audio := _capture.get_buffer(available)
	for stereo in audio:
		var mono := clampf((stereo.x + stereo.y) * 0.5, -1.0, 1.0)
		_sample_sum += mono
		_sample_count += 1
		_sample_phase += SAMPLE_RATE
		if _sample_phase >= _input_mix_rate:
			_sample_phase -= _input_mix_rate
			_tx_samples.append(roundi(_sample_sum / float(maxi(1, _sample_count)) * 32767.0))
			_sample_sum = 0.0
			_sample_count = 0
			if _tx_samples.size() == FRAME_SAMPLES:
				var packet := PackedByteArray()
				packet.resize(PACKET_BYTES)
				for i in range(FRAME_SAMPLES):
					packet.encode_s16(i * 2, _tx_samples[i])
				_tx_samples.clear()
				_send_packet(packet)


func _send_packet(packet: PackedByteArray) -> void:
	if not _enabled or not _network_connected() or not validate_packet(packet):
		return
	if multiplayer.is_server():
		_accept_and_relay(multiplayer.get_unique_id(), packet)
	else:
		_server_receive_voice.rpc_id(1, packet)


func _update_consent(peer_id: int, allowed: bool) -> void:
	if allowed and peer_id > 0:
		_consent[peer_id] = true
	else:
		_consent.erase(peer_id)


@rpc("any_peer", "call_remote", "reliable", 0)
func _server_set_consent(allowed: bool) -> void:
	if not _network_connected() or not multiplayer.is_server():
		return
	# Never trust a peer identifier passed from the client.
	var sender := multiplayer.get_remote_sender_id()
	if sender > 1 and sender in multiplayer.get_peers():
		_update_consent(sender, allowed)


@rpc("any_peer", "call_remote", "unreliable_ordered", 3)
func _server_receive_voice(packet: PackedByteArray) -> void:
	if not _network_connected() or not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender > 1 and sender in multiplayer.get_peers():
		_accept_and_relay(sender, packet)


func _rate_accept(peer_id: int, now_ms: int) -> bool:
	var previous: Dictionary = _rates.get(peer_id, {"ms": now_ms, "tokens": RATE_BURST})
	var elapsed := maxf(float(now_ms - int(previous["ms"])) / 1000.0, 0.0)
	var tokens := minf(RATE_BURST, float(previous["tokens"]) + elapsed * RATE_PER_SECOND)
	var accepted := tokens >= 1.0
	_rates[peer_id] = {"ms": now_ms, "tokens": tokens - 1.0 if accepted else tokens}
	return accepted


func _relay_targets(speaker_id: int) -> Array[int]:
	var targets: Array[int] = []
	if not _consent.has(speaker_id) or _player(speaker_id) == null:
		return targets
	for target in _consent:
		var id := int(target)
		if id != speaker_id and distance_gain(_distance_between(speaker_id, id)) > 0.0:
			targets.append(id)
	return targets


func _accept_and_relay(sender: int, packet: PackedByteArray) -> void:
	if not validate_packet(packet) or not _consent.has(sender) or _player(sender) == null:
		return
	if not _rate_accept(sender, Time.get_ticks_msec()):
		return
	for listener in _relay_targets(sender):
		if listener == multiplayer.get_unique_id():
			_receive_locally(sender, packet)
		elif listener in multiplayer.get_peers():
			_receive_voice.rpc_id(listener, sender, packet)


@rpc("authority", "call_remote", "unreliable_ordered", 3)
func _receive_voice(speaker_id: int, packet: PackedByteArray) -> void:
	if not _network_connected():
		return
	_receive_locally(speaker_id, packet)


func _receive_locally(speaker_id: int, packet: PackedByteArray) -> void:
	if not _enabled or not _session_active or speaker_id == _local_id() or is_peer_muted(speaker_id) or not validate_packet(packet):
		return
	var gain := distance_gain(_distance_between(_local_id(), speaker_id))
	if gain <= 0.0:
		return
	_last_voice[speaker_id] = Time.get_ticks_msec()
	if not _speakers.has(speaker_id) or not is_instance_valid(_speakers[speaker_id]):
		var source := AudioStreamGenerator.new()
		source.mix_rate = SAMPLE_RATE
		source.buffer_length = 0.14
		var playback_node := AudioStreamPlayer.new()
		playback_node.stream = source
		add_child(playback_node)
		playback_node.play()
		_speakers[speaker_id] = playback_node
	var audio_player := _speakers[speaker_id] as AudioStreamPlayer
	audio_player.volume_db = linear_to_db(maxf(gain, 0.0001))
	var playback := audio_player.get_stream_playback() as AudioStreamGeneratorPlayback
	if playback != null and playback.get_frames_available() >= FRAME_SAMPLES:
		playback.push_buffer(decode_pcm(packet))


func _update_playbacks() -> void:
	var now := Time.get_ticks_msec()
	for id in _speakers.keys():
		var gain := distance_gain(_distance_between(_local_id(), int(id)))
		if gain <= 0.0 or now - int(_last_voice.get(id, 0)) > SPEAKER_TIMEOUT_MS or is_peer_muted(id):
			_remove_speaker(id)
		elif is_instance_valid(_speakers[id]):
			(_speakers[id] as AudioStreamPlayer).volume_db = linear_to_db(maxf(gain, 0.0001))


func _remove_speaker(peer_id: int) -> void:
	if _speakers.has(peer_id) and is_instance_valid(_speakers[peer_id]):
		(_speakers[peer_id] as AudioStreamPlayer).stop()
		_speakers[peer_id].queue_free()
	_speakers.erase(peer_id)
	_last_voice.erase(peer_id)


func _clear_speakers() -> void:
	for peer_id in _speakers.keys():
		_remove_speaker(int(peer_id))


func _on_peer_disconnected(peer_id: int) -> void:
	_update_consent(peer_id, false)
	_rates.erase(peer_id)
	_muted.erase(peer_id)
	_remove_speaker(peer_id)


func _exit_tree() -> void:
	_stop_capture()
	_clear_speakers()
