extends SceneTree
## Tests packet encoding, consent, host recipient filtering, distance gain,
## rate bounds, and synthetic local generator creation. No hardware/mic required.
const Voice := preload("res://scripts/proximity_voice.gd")
var _failed := 0

class TestKid extends Node3D:
	var display_name := "Test Kid"

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	if not condition:
		_failed += 1
		push_error("FAIL: " + label)

func _run() -> void:
	var players := Node3D.new()
	root.add_child(players)
	for id in [1, 2, 3, 4]:
		var p := TestKid.new()
		p.name = str(id)
		p.position = Vector3([0.0, 3.0, 24.0, 5.0][id - 1], 0, 0)
		players.add_child(p)
	var voice := Voice.new()
	root.add_child(voice)
	voice.setup(players)
	_check(not voice.is_enabled() and not voice.is_transmitting(), "voice defaults off")
	voice.set_enabled(true)
	_check(not voice.is_enabled(), "cannot opt in outside active session")
	voice.set_session_active(true)
	_check(not voice.is_enabled(), "new session starts without consent")
	voice.set_enabled(true)
	_check(voice.is_enabled(), "explicit consent toggles enabled")
	_check(voice.list_available_peers().size() == 3, "peer display names available")
	var samples := PackedFloat32Array()
	samples.resize(Voice.FRAME_SAMPLES)
	samples[0] = 2.0
	samples[1] = -2.0
	samples[2] = 0.5
	samples[3] = NAN
	var packet := Voice.encode_pcm(samples)
	_check(Voice.validate_packet(packet) and packet.size() == 640, "PCM bounded to 20ms/640 bytes")
	_check(not Voice.validate_packet(PackedByteArray([1, 2, 3])), "invalid size rejected")
	var decoded := Voice.decode_pcm(packet)
	_check(decoded.size() == Voice.FRAME_SAMPLES, "decode exact frame count")
	_check(is_equal_approx(decoded[0].x, Voice.PLAYBACK_GAIN), "clamp positive PCM")
	_check(is_equal_approx(decoded[1].x, -Voice.PLAYBACK_GAIN), "clamp negative PCM")
	_check(absf(decoded[2].x - Voice.PLAYBACK_GAIN * 0.5) < 0.0001, "PCM encoding precision")
	_check(decoded[3] == Vector2.ZERO, "nonfinite input replaced")
	_check(Voice.decode_pcm(PackedByteArray()).is_empty(), "malformed data never decoded")
	_check(Voice.distance_gain(0.4) == 1.0 and Voice.distance_gain(100) == 0.0, "gain endpoints")
	_check(Voice.distance_gain(12.0) > 0.0 and Voice.distance_gain(12.0) < Voice.distance_gain(6.0), "distance attenuation monotonic")
	voice._update_consent(1, true)
	voice._update_consent(2, true)
	voice._update_consent(3, true)
	var recipients: Array[int] = voice._relay_targets(1)
	_check(recipients.size() == 1 and recipients[0] == 2, "only nearby consenting listeners receive")
	_check(voice._relay_targets(4).is_empty(), "nonconsenting speaker excluded")
	for i in range(int(Voice.RATE_BURST)):
		_check(voice._rate_accept(2, 1000), "allowed burst %d" % i)
	_check(not voice._rate_accept(2, 1000), "overrate packet rejected")
	voice._update_consent(2, false)
	voice._update_consent(2, true)
	_check(not voice._rate_accept(2, 1000), "consent toggling cannot reset burst")
	_check(voice._rate_accept(2, 1020), "rate refills over time")
	voice._receive_locally(2, packet)
	_check(voice._speakers.has(2), "synthetic packet creates generator playback")
	voice.set_peer_muted(2, true)
	_check(voice.is_peer_muted(2) and not voice._speakers.has(2), "mute clears playback")
	voice._receive_locally(2, packet)
	_check(not voice._speakers.has(2), "muted peer ignored")
	voice._receive_locally(3, packet)
	_check(not voice._speakers.has(3), "distant peer ignored")
	voice.set_session_active(false)
	_check(not voice.is_enabled() and not voice.is_transmitting() and voice._speakers.is_empty(), "session end revokes consent")
	voice.set_session_active(true)
	_check(not voice.is_enabled(), "next session consent off")
	await create_timer(0.20).timeout
	print("VOICE_SMOKE ", "PASS" if _failed == 0 else "FAIL %d" % _failed, " (synthetic audio; no mic/device/network test)")
	quit(_failed)
