extends CanvasLayer
## Responsive menu and in-world round UI. No required fonts, textures or plugins.

signal solo_requested
signal host_requested(port: int)
signal join_requested(address: String, port: int)
signal resume_requested
signal restart_requested
signal leave_requested

const INK := Color("#1b2928")
const CREAM := Color("#fff5db")
const MUTED := Color("#cbdbd1")
const GOLD := Color("#ffd17e")
const TEAL := Color("#79c6b4")
const CORAL := Color("#ff997b")

var round_system: Node
var playing := false
var _root: Control
var _game_ui: Control
var _menu_overlay: ColorRect
var _result_overlay: ColorRect
var _title: Label
var _menu_subtitle: Label
var _start_buttons: VBoxContainer
var _pause_buttons: VBoxContainer
var _address: LineEdit
var _port: LineEdit
var _menu_status: Label
var _lobby_label: Label
var _phase: Label
var _clock: Label
var _countdown: Label
var _time_bar: ProgressBar
var _team: Label
var _personal: Label
var _target: Label
var _hint: Label
var _feedback: Label
var _result_summary: Label
var _result_rows: VBoxContainer
var _next_day: Button
var _feedback_time := 0.0
var _last_finished_day := -1

func setup(round_node: Node) -> void:
	round_system = round_node
	if _root == null:
		_build()
	round_system.feedback.connect(_announce)
	reset_to_title()

func _process(delta: float) -> void:
	if not is_instance_valid(round_system) or not playing:
		return
	if _feedback_time > 0.0:
		_feedback_time -= delta
		_feedback.visible = _feedback_time > 0.0
	var record: Dictionary = round_system.get_local_record()
	var curfew: bool = round_system.curfew_on
	var finished: bool = round_system.finished
	_phase.text = round_system.phase_text()
	_phase.add_theme_color_override("font_color", CORAL if curfew else GOLD)
	_clock.text = round_system.clock_text()
	_countdown.text = "%s %s" % ["HOME IN" if curfew else "CURFEW IN", round_system.remaining_text()]
	_time_bar.value = round_system.progress()
	var total: int = round_system.banked_total
	var goal: int = round_system.team_target
	_team.text = "%d / %d  TOYS SAVED" % [total, goal]
	_team.add_theme_color_override("font_color", TEAL if total >= goal and goal > 0 else CREAM)
	_personal.text = "%d carried  ·  %d Street Cred" % [record.get("carried", 0), round_system.score_of(record)]
	var distance: int = round_system.get_local_distance()
	var home_number := int(record.get("slot", 0)) + 1
	if curfew:
		_target.text = "HOME %d   •   %dm" % [home_number, distance]
		if bool(record.get("home", false)):
			_hint.text = "You're safe. Cheer for your friends!"
		else:
			_hint.text = "Mom's calling! Find your numbered home."
	else:
		_target.text = "CLUBHOUSE   •   %dm" % distance
		if int(record.get("carried", 0)) >= 3:
			_hint.text = "Pockets full! Bring toys to the glowing clubhouse circle."
		elif int(record.get("carried", 0)) > 0:
			_hint.text = "Return toys to the clubhouse, or fill your pockets."
		else:
			_hint.text = "Run near lost toys to pick them up. Save them at the clubhouse!"
	if finished and _last_finished_day != round_system.day_number:
		_last_finished_day = round_system.day_number
		_show_results()
	elif not finished and _result_overlay.visible:
		_result_overlay.hide()

func show_menu() -> void:
	if _root == null:
		return
	if playing and is_instance_valid(round_system) and round_system.finished:
		_show_results()
		return
	_menu_overlay.show()
	_result_overlay.hide()
	_start_buttons.visible = not playing
	_pause_buttons.visible = playing
	_title.text = "STREET LIGHTS" if not playing else "ONE MORE GAME"
	_menu_subtitle.text = "Summer of '98  •  Maplewood Heights" if not playing else "The daylight clock keeps running."
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func enter_game() -> void:
	if _root == null:
		return
	playing = true
	_game_ui.show()
	_menu_overlay.hide()
	_result_overlay.hide()
	_feedback.hide()
	_last_finished_day = -1
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func reset_to_title() -> void:
	if _root == null:
		return
	playing = false
	_game_ui.hide()
	_result_overlay.hide()
	_feedback.hide()
	_last_finished_day = -1
	show_menu()

func set_network_status(message: String) -> void:
	if is_instance_valid(_menu_status):
		_menu_status.text = message

func set_lobby_info(message: String) -> void:
	if is_instance_valid(_lobby_label):
		_lobby_label.text = message

func _announce(message: String) -> void:
	if not is_instance_valid(_feedback):
		return
	_feedback.text = message
	_feedback.show()
	_feedback_time = 3.5

func _build() -> void:
	_root = Control.new()
	_root.name = "StreetLightsUI"
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_game_ui()
	_build_menu()
	_build_results()

func _build_game_ui() -> void:
	_game_ui = Control.new()
	_root.add_child(_game_ui)
	_game_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_game_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var clock_card := _panel(_game_ui, Color("#1b2928df"), 12)
	clock_card.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	clock_card.position = Vector2(18, 18)
	clock_card.custom_minimum_size = Vector2(230, 0)
	var clock_box := _column(clock_card, 4)
	_phase = _label(clock_box, "SCHOOL'S OUT", 15, GOLD)
	_clock = _label(clock_box, "3:00 PM", 34, CREAM)
	_countdown = _label(clock_box, "CURFEW IN 3:07", 14, MUTED)
	_time_bar = ProgressBar.new()
	_time_bar.max_value = 1.0
	_time_bar.show_percentage = false
	_time_bar.custom_minimum_size = Vector2(0, 8)
	_time_bar.add_theme_stylebox_override("background", _style(Color("#415552"), 4, 0))
	_time_bar.add_theme_stylebox_override("fill", _style(GOLD, 4, 0))
	clock_box.add_child(_time_bar)
	_ignore_mouse(clock_card)
	var score_card := _panel(_game_ui, Color("#1b2928df"), 12)
	score_card.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	score_card.offset_left = -328
	score_card.offset_right = -18
	score_card.offset_top = 18
	var score_box := _column(score_card, 4)
	_label(score_box, "NEIGHBORHOOD CHALLENGE", 13, GOLD)
	_team = _label(score_box, "0 / 12 TOYS SAVED", 21, CREAM)
	_personal = _label(score_box, "0 carried  ·  0 Street Cred", 15, MUTED)
	_ignore_mouse(score_card)
	var crosshair := _label(_game_ui, "·", 34, Color("#fffbebe0"))
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	crosshair.offset_left = -12
	crosshair.offset_right = 12
	crosshair.offset_top = -24
	crosshair.offset_bottom = 24
	crosshair.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	crosshair.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bottom := _panel(_game_ui, Color("#1b2928e8"), 10)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	bottom.offset_left = -270
	bottom.offset_right = 270
	bottom.offset_top = -102
	bottom.offset_bottom = -17
	var objective := _column(bottom, 3)
	_target = _label(objective, "CLUBHOUSE   •   0m", 20, GOLD, true)
	_hint = _label(objective, "Run near lost toys to pick them up.", 15, CREAM, true)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ignore_mouse(bottom)
	_feedback = _label(_game_ui, "", 20, GOLD, true)
	_feedback.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_feedback.offset_left = -350
	_feedback.offset_right = 350
	_feedback.offset_top = -140
	_feedback.offset_bottom = -105
	_feedback.add_theme_color_override("font_shadow_color", Color("#102020"))
	_feedback.add_theme_constant_override("shadow_offset_x", 2)
	_feedback.add_theme_constant_override("shadow_offset_y", 2)
	_feedback.hide()
	_feedback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var controls := _label(_game_ui, "WASD  Move  •  R  Flop  •  Esc  Menu", 13, CREAM)
	controls.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	controls.offset_left = 18
	controls.offset_top = -32
	controls.add_theme_color_override("font_shadow_color", Color("#102020"))
	controls.add_theme_constant_override("shadow_offset_y", 2)
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE

func _build_menu() -> void:
	_menu_overlay = ColorRect.new()
	_menu_overlay.color = Color("#1b2928ba")
	_root.add_child(_menu_overlay)
	_menu_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := _panel(_menu_overlay, Color("#1b2928f7"), 25)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.offset_left = -252
	panel.offset_right = 252
	panel.offset_top = -305
	panel.offset_bottom = 305
	var content := _column(panel, 9)
	_label(content, "SUMMER '98", 16, TEAL)
	_title = _label(content, "STREET LIGHTS", 43, GOLD)
	_menu_subtitle = _label(content, "Maplewood Heights", 17, MUTED)
	_separator(content)
	_start_buttons = VBoxContainer.new()
	_start_buttons.add_theme_constant_override("separation", 8)
	content.add_child(_start_buttons)
	_label(_start_buttons, "One more game before Mom calls.", 19, CREAM)
	var solo := _button(_start_buttons, "PLAY SOLO", GOLD, INK)
	solo.pressed.connect(func(): solo_requested.emit())
	_label(_start_buttons, "PLAY WITH FRIENDS  ·  LAN / direct IP", 13, MUTED)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_start_buttons.add_child(row)
	_address = LineEdit.new()
	_address.placeholder_text = "Host IP or hostname"
	_address.custom_minimum_size.y = 36
	_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_address)
	_port = LineEdit.new()
	_port.text = "24560"
	_port.placeholder_text = "Port"
	_port.custom_minimum_size = Vector2(78, 36)
	_port.max_length = 5
	row.add_child(_port)
	var multiplayer_buttons := HBoxContainer.new()
	multiplayer_buttons.add_theme_constant_override("separation", 8)
	_start_buttons.add_child(multiplayer_buttons)
	var host := _button(multiplayer_buttons, "HOST GAME", TEAL, INK)
	host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host.pressed.connect(_on_host_pressed)
	var join := _button(multiplayer_buttons, "JOIN GAME", Color("#394f4a"), CREAM)
	join.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join.pressed.connect(_on_join_pressed)
	var quit := _button(_start_buttons, "QUIT", Color("#394f4a"), CREAM)
	quit.pressed.connect(func(): get_tree().quit())
	_label(_start_buttons, "Host or join on the same network. Internet play may require port forwarding.", 13, MUTED).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pause_buttons = VBoxContainer.new()
	_pause_buttons.add_theme_constant_override("separation", 10)
	content.add_child(_pause_buttons)
	var resume := _button(_pause_buttons, "KEEP PLAYING", GOLD, INK)
	resume.pressed.connect(func(): resume_requested.emit())
	var leave := _button(_pause_buttons, "LEAVE SESSION", Color("#394f4a"), CREAM)
	leave.pressed.connect(func(): leave_requested.emit())
	_separator(content)
	_lobby_label = _label(content, "", 14, TEAL)
	_lobby_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_menu_status = _label(content, "", 14, CORAL)
	_menu_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label(content, "CONTROLS", 13, GOLD)
	var ctrl := _label(content, "WASD Move  ·  Mouse Look  ·  Shift Sprint  ·  Space Jump\nCtrl Crouch  ·  Mouse buttons Grab  ·  F Throw  ·  R Flop", 13, MUTED)
	ctrl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _build_results() -> void:
	_result_overlay = ColorRect.new()
	_result_overlay.color = Color("#182328d9")
	_root.add_child(_result_overlay)
	_result_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := _panel(_result_overlay, Color("#1b2928f7"), 22)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.offset_left = -305
	panel.offset_right = 305
	panel.offset_top = -302
	panel.offset_bottom = 302
	var content := _column(panel, 10)
	_label(content, "SUMMER '98  •  END OF DAY", 15, TEAL)
	_label(content, "YOU MADE IT... MOSTLY.", 30, GOLD)
	_result_summary = _label(content, "", 18, CREAM)
	_result_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_separator(content)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = 280
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(scroll)
	_result_rows = VBoxContainer.new()
	_result_rows.add_theme_constant_override("separation", 6)
	_result_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_result_rows)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	content.add_child(buttons)
	_next_day = _button(buttons, "ANOTHER SUMMER DAY", GOLD, INK)
	_next_day.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_next_day.pressed.connect(func(): restart_requested.emit())
	var leave := _button(buttons, "LEAVE", Color("#394f4a"), CREAM)
	leave.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	leave.pressed.connect(func(): leave_requested.emit())
	_result_overlay.hide()

func _show_results() -> void:
	if not is_instance_valid(round_system):
		return
	_menu_overlay.hide()
	_result_overlay.show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var entries: Array = round_system.sorted_results()
	var home_count := 0
	for entry in entries:
		if bool(entry.get("home", false)):
			home_count += 1
	var success: bool = round_system.banked_total >= round_system.team_target
	_result_summary.text = "%s   ·   %d/%d toys saved   ·   %d/%d home" % [
		"Challenge complete!" if success else "Half the toys are still missing...",
		round_system.banked_total, round_system.team_target, home_count, entries.size()
	]
	for child in _result_rows.get_children():
		_result_rows.remove_child(child)
		child.queue_free()
	for i in range(entries.size()):
		var entry: Dictionary = entries[i]
		var background := _panel(_result_rows, Color("#354a45"), 8)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		background.add_child(row)
		_label(row, "%02d" % (i + 1), 17, GOLD if i == 0 else MUTED)
		var details := VBoxContainer.new()
		details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		details.add_theme_constant_override("separation", 2)
		row.add_child(details)
		_label(details, str(entry.get("name", "Neighbor")), 18, CREAM)
		_label(details, round_system.get_award(entry), 13, TEAL if bool(entry.get("home", false)) else CORAL)
		_label(row, "%d pts" % int(entry.get("score", 0)), 18, GOLD)
	_next_day.disabled = not round_system.is_host()
	_next_day.text = "ANOTHER SUMMER DAY" if round_system.is_host() else "WAITING FOR HOST"

func _on_host_pressed() -> void:
	var number := _read_port()
	if number > 0:
		set_network_status("Starting lobby...")
		host_requested.emit(number)

func _on_join_pressed() -> void:
	var address := _address.text.strip_edges()
	if address.is_empty():
		set_network_status("Enter the host's IP address or hostname.")
		_address.grab_focus()
		return
	var number := _read_port()
	if number > 0:
		set_network_status("Connecting...")
		join_requested.emit(address, number)

func _read_port() -> int:
	var value := _port.text.strip_edges()
	if not value.is_valid_int() or int(value) < 1 or int(value) > 65535:
		set_network_status("Port must be a number from 1 to 65535.")
		_port.grab_focus()
		return 0
	return int(value)

func _ignore_mouse(node: Node) -> void:
	if node is Control:
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		_ignore_mouse(child)

func _style(color: Color, radius: int, inset: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.content_margin_left = inset
	style.content_margin_right = inset
	style.content_margin_top = inset
	style.content_margin_bottom = inset
	return style

func _panel(parent: Node, color: Color, inset: int) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := _style(color, 12, inset)
	style.border_color = Color("#59756870")
	style.set_border_width_all(1)
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	return panel

func _column(parent: Node, spacing: int) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", spacing)
	parent.add_child(column)
	return column

func _label(parent: Node, value: String, font_size: int, color: Color, centered := false) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if centered:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(label)
	return label

func _button(parent: Node, value: String, background: Color, foreground: Color) -> Button:
	var button := Button.new()
	button.text = value
	button.custom_minimum_size.y = 39
	button.add_theme_font_size_override("font_size", 15)
	button.add_theme_color_override("font_color", foreground)
	button.add_theme_color_override("font_hover_color", foreground)
	button.add_theme_color_override("font_pressed_color", foreground)
	button.add_theme_stylebox_override("normal", _style(background, 8, 7))
	button.add_theme_stylebox_override("hover", _style(background.lightened(0.12), 8, 7))
	button.add_theme_stylebox_override("pressed", _style(background.darkened(0.15), 8, 7))
	button.add_theme_stylebox_override("disabled", _style(Color("#39423e"), 8, 7))
	parent.add_child(button)
	return button

func _separator(parent: Node) -> void:
	var line := ColorRect.new()
	line.color = Color("#69867a80")
	line.custom_minimum_size.y = 1
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)
