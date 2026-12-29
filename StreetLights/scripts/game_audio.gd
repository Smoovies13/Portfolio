extends Node3D
## Original, locally synthesized sound effects only. No songs, voice samples,
## asset downloads or microphone usage. The game's voice chat is separate.

const RATE := 22050
const MAX_SPATIAL := 22
const STEP_VARIANTS := 3
var streams: Dictionary = {}
var _active: Array[AudioStreamPlayer3D] = []
var _counter := 0
var _session := false
var _day: AudioStreamPlayer
var _dusk: AudioStreamPlayer
var _global: AudioStreamPlayer
var _progress := 0.0

func _ready() -> void:
	_prepare()
	_global = AudioStreamPlayer.new()
	_global.name = "ImportantCue"
	_global.max_polyphony = 3
	add_child(_global)
	_day = AudioStreamPlayer.new()
	_day.name = "AfternoonAmbience"
	_day.stream = streams["day_loop"][0]
	_dusk = AudioStreamPlayer.new()
	_dusk.name = "EveningAmbience"
	_dusk.stream = streams["dusk_loop"][0]
	add_child(_day)
	add_child(_dusk)
	_set_ambience_levels()

func set_session_active(value: bool) -> void:
	if _session == value:
		return
	_session = value
	if value:
		_day.play()
		_dusk.play()
	else:
		_day.stop()
		_dusk.stop()
		_global.stop()
		for player in _active:
			if is_instance_valid(player):
				player.stop()
				player.queue_free()
		_active.clear()

func set_evening(progress: float) -> void:
	_progress = clampf(progress,0.0,1.0)
	_set_ambience_levels()

func _set_ambience_levels() -> void:
	if not is_instance_valid(_day):
		return
	var night := smoothstep(.48,.88,_progress)
	_day.volume_db = linear_to_db(maxf(.009,(1.0-night)*.36))
	_dusk.volume_db = linear_to_db(maxf(.009,night*.32))

func play_cue(cue: String, position: Vector3 = Vector3.ZERO) -> void:
	if not _session:
		return
	if cue == "step_concrete":
		cue = "step_asphalt"
	if not streams.has(cue):
		return
	var variants: Array = streams[cue]
	_counter += 1
	var wave: AudioStreamWAV = variants[posmod(_counter,variants.size())]
	if cue in ["curfew","event","tag"]:
		_global.stream = wave
		_global.volume_db = -12.0 if cue=="curfew" else -16.0
		_global.play()
		return
	# Prevent runaway object/audio allocation even in a full 8-player lobby.
	while _active.size() >= MAX_SPATIAL:
		var oldest: AudioStreamPlayer3D = _active.pop_front()
		if is_instance_valid(oldest):
			oldest.stop()
			oldest.queue_free()
	var speaker := AudioStreamPlayer3D.new()
	speaker.stream = wave
	speaker.unit_size = 3.8
	speaker.max_distance = 29.0
	speaker.volume_db = -19.0 if cue.begins_with("step_") else -13.0
	speaker.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	add_child(speaker)
	speaker.global_position = position
	_active.append(speaker)
	speaker.finished.connect(_on_speaker_finished.bind(speaker),CONNECT_ONE_SHOT)
	speaker.play()

func _on_speaker_finished(speaker: AudioStreamPlayer3D) -> void:
	_active.erase(speaker)
	if is_instance_valid(speaker):
		speaker.queue_free()

func _exit_tree() -> void:
	# The normal leave/close path stops streams early; this remains a fallback
	# for scenes removed by an external test or the editor.
	if _session:
		set_session_active(false)

func _prepare() -> void:
	var durations := {"step_asphalt":.13,"step_grass":.15,"step_wood":.19,"step_wet":.18,"jump":.18,"land":.23,"flop":.27,"bounce":.37,"slip":.27,"can_kick":.46,"tag":.18,"curfew":1.05,"event":.45,"prop_grab":.12,"prop_throw":.24,"shove":.25,"tug":.24}
	for cue: String in durations:
		var variants: Array[AudioStreamWAV] = []
		var count := STEP_VARIANTS if cue.begins_with("step_") else 1
		for i in range(count):
			variants.append(_render(cue,float(durations[cue]),i))
		streams[cue] = variants
	streams["day_loop"] = [_render("day_loop",7.0,0,true)]
	streams["dusk_loop"] = [_render("dusk_loop",7.0,0,true)]

func _render(cue: String, duration: float, variation: int, looped: bool=false) -> AudioStreamWAV:
	var frames := int(duration*RATE)
	var data := PackedByteArray()
	data.resize(frames*2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 15329+cue.hash()+variation*9721
	var low := 0.0
	var drift := float(variation)*17.0
	for i in range(frames):
		var t := float(i)/RATE
		var n := rng.randf_range(-1.0,1.0)
		low = lerpf(low,n,.15)
		var sharp := n-low
		var sample := 0.0
		var attack := minf(t/.008,1.0)
		var decay := exp(-t/maxf(duration*.24,.025))
		match cue:
			"step_asphalt":
				sample = (low*.90+sharp*.15+sin(TAU*(95+drift)*t)*.25)*decay
			"step_grass":
				sample = (sharp*.52+low*.55)*exp(-t/.054)*(1.0+.22*sin(t*TAU*67))
			"step_wood":
				sample = (sin(TAU*(148+drift)*t)*.55+low*.40+sin(TAU*310*t)*.12)*decay
			"step_wet":
				sample = (sharp*.42+sin(TAU*(230*t-390*t*t))*.26+low*.42)*exp(-t/.066)
			"jump","prop_throw":
				sample = sharp*.40*sin(PI*t/duration)+low*.12
			"land","flop","shove":
				sample = (sin(TAU*(74*t-55*t*t))*.55+low*.47+sharp*.13)*exp(-t/.075)
			"bounce":
				sample = (sin(TAU*(240*t+850*t*t))*.45+sin(TAU*(490*t+1700*t*t))*.12+low*.12)*exp(-t/.13)
			"slip","tug":
				sample = (sharp*.35+sin(TAU*(480*t-600*t*t))*.25+low*.20)*exp(-t/.092)
			"can_kick":
				sample = (sin(TAU*1133*t)*.35+sin(TAU*1621*t)*.22+sin(TAU*2347*t)*.12+sharp*.33)*exp(-t/.095)
			"tag","prop_grab":
				sample = (sin(TAU*(262*t-130*t*t))*.44+sharp*.27)*exp(-t/.064)
			"curfew":
				# An electrical switch snap and decaying lamp-ballast buzz, not music.
				sample = sharp*.55*exp(-t/.025)+(sin(TAU*120*t)*.29+sin(TAU*238*t)*.13+low*.3)*minf(t/.075,1.0)*exp(-t/.39)
			"event":
				sample = sharp*.30*exp(-t/.065)+sin(TAU*(405*t+520*t*t))*.26*exp(-t/.15)
			"day_loop":
				var local := fposmod(t,2.05)
				var chirp := exp(-pow((local-.36)*22.0,2.0))+exp(-pow((local-.52)*25.0,2.0))
				sample = low*.09+sin(TAU*(1130*t+68*sin(t*6.0)))*chirp*.12
			"dusk_loop":
				var tick := fposmod(t,.76)
				var chirp := exp(-pow((tick-.20)*32.0,2.0))+exp(-pow((tick-.32)*36.0,2.0))
				sample = low*.055+(sin(TAU*3070*t)*.13+sin(TAU*3670*t)*.035)*chirp
		if looped:
			attack = minf(minf(t/.07,(duration-t)/.07),1.0)
		else:
			attack *= minf((duration-t)/.019,1.0)
		var pcm := int(clampf(sample*attack,-.85,.85)*32767)
		data.encode_s16(i*2,pcm)
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = RATE
	wave.stereo = false
	wave.data = data
	if looped:
		wave.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wave.loop_begin = 0
		wave.loop_end = frames
	return wave
