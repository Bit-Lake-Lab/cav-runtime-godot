class_name Hud
extends CanvasLayer
## Everything written on the screen: the title, the bar on top, the talk and the end.

signal play_pressed
signal load_pressed
signal answered(text: String)
signal _continued

const INK := Color("0e1120")
const PALE := Color("e8ecfa")
const DIM := Color("9aa3c4")
const GOLD := Color("ffcf6b")
const RED := Color("ff6a55")
const GREEN := Color("7fdca4")
const BLUE := Color("9fd8ff")

const SUGGESTIONS := [
	["I am the new gardener. The captain sent me to water the roses.", "Good evening, sir. I lost my cat. Have you seen her?", "The queen is expecting me with this letter."],
	["Oh, I was just walking around.", "What is it to you?", "I am a potato."],
	["Out of my way, tin head!", "Let me pass or I will hurt you."],
]
const PHASES := {"waiting": "Waiting", "download": "Downloading", "convert": "Preparing", "verify": "Checking", "load": "Loading", "preinstall": "Copying"}

var objective := ""

var _root := Control.new()
var _bar := Control.new()
var _hint: Label
var _shards := 0
var _suspicion := 0.0
var _shown_suspicion := 0.0
var _chased := false
var _can_talk := false
var _bar_mind := ""

var _title: Control
var _rows := {}
var _load: Button
var _play: Button

var _talk: Control
var _said: Label
var _line: RichTextLabel
var _choices: VBoxContainer
var _edit: LineEdit
var _continue: Button
var _bars := {}
var _verdict: Label
var _judged_by: Label
var _change: Label

var _end: Control
var _end_title: Label
var _end_text: Label
var _again: Button


## Builds the screens. [param minds] names the models.
func setup(minds: Minds) -> void:
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = _theme()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.draw.connect(_draw_bar)
	_root.add_child(_bar)
	_hint = _label("E: talk to Osric", 17, GOLD)
	_hint.visible = false
	_root.add_child(_hint)
	_build_talk()
	_build_title(minds)
	_build_end()
	show_minds(minds.status)
	show_title()


func show_title() -> void:
	_title.visible = true
	_talk.visible = false
	_end.visible = false
	_bar.visible = false
	_play.grab_focus()


func show_play() -> void:
	_title.visible = false
	_end.visible = false
	_talk.visible = false
	_bar.visible = true
	_shown_suspicion = 0
	get_viewport().gui_release_focus()


func show_state(shards: int, suspicion: float, chased: bool, can_talk: bool) -> void:
	_shards = shards
	_suspicion = suspicion
	_chased = chased
	_can_talk = can_talk


## The two models' progress, on the title and in the bar.
func show_minds(status: Dictionary) -> void:
	var states: Array = status.values().map(func(s: Dictionary) -> String: return s.state)
	for of: String in _rows:
		var now: Dictionary = status[of]
		var row: Dictionary = _rows[of]
		row.progress.visible = now.state == "loading"
		row.text.modulate = {"ready": GREEN, "failed": RED}.get(now.state, DIM)
		match now.state:
			"absent":
				row.text.text = "Not on this computer yet"
			"ready":
				row.text.text = "Ready"
			"failed":
				row.text.text = now.error
			"loading":
				var known: bool = now.total > 0
				row.progress.value = 100.0 * now.done / now.total if known else 0.0
				row.text.text = PHASES.get(now.phase, now.phase.capitalize())
				if known and now.phase == "download":
					row.text.text += "  %d of %d MB" % [now.done / 1e6, now.total / 1e6]
				elif known:
					row.text.text += "  %d %%" % roundi(100.0 * now.done / now.total)
	_load.visible = "absent" in states or "failed" in states
	_load.text = "Try again" if "failed" in states else "Download Osric's mind (1.8 GB, only once)"
	if "loading" in states:
		var done := 0.0
		for now: Dictionary in status.values():
			done += 50.0 if now.state == "ready" else (50.0 * now.done / now.total if now.get("total", 0) and now.phase == "download" else 0.0)
		_bar_mind = "Osric's mind is on its way: %d %%" % done
		_play.text = "Play meanwhile"
	else:
		_bar_mind = "" if states.all(func(s: String) -> bool: return s == "ready") else "Osric follows simple rules"
		_play.text = "Play" if _bar_mind == "" else "Play without it"
	_bar.queue_redraw()


## The guard speaks. [param above]: the panel goes up, not to cover who is talking.
func open_talk(line: String, above := false) -> void:
	_talk.visible = true
	_talk.position.y = 64 if above else 446
	_hint.visible = false
	_said.visible = false
	_line.text = line
	_verdict.text = "Osric waits for your answer"
	_verdict.modulate = DIM
	_judged_by.text = ""
	_change.text = ""
	for bar: ProgressBar in _bars.values():
		bar.value = 0
	_continue.visible = false
	_choices.visible = true
	_edit.visible = true
	_edit.text = ""
	for i in 3:
		(_choices.get_child(i) as Button).text = SUGGESTIONS[i].pick_random()
	_edit.grab_focus()


func close_talk() -> void:
	_talk.visible = false
	get_viewport().gui_release_focus()


func show_thinking(answer: String) -> void:
	_said.text = "You: “%s”" % answer
	_said.visible = true
	_line.text = ""
	_verdict.text = "Osric thinks…"
	_choices.visible = false
	_edit.visible = false


func show_verdict(verdict: Dictionary, action: String, suspicion: float) -> void:
	for of: String in _bars:
		create_tween().tween_property(_bars[of], "value", 100.0 * verdict[of], 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_verdict.text = {Minds.LET_GO: "He believes you", Minds.WATCH: "He has his doubts", Minds.ALARM: "He raises the alarm!"}[action]
	_verdict.modulate = {Minds.LET_GO: GREEN, Minds.WATCH: GOLD, Minds.ALARM: RED}[action]
	_change.text = "Suspicion %+d" % roundi(suspicion - _suspicion)
	_judged_by.text = "Judged by %s" % verdict.by
	_suspicion = suspicion


func add_text(piece: String) -> void:
	_line.text += piece


## Until the player has read the answer.
func wait_continue() -> void:
	_continue.visible = true
	_continue.grab_focus()
	await _continued


func press_continue() -> void:
	_continued.emit()


func show_end(won: bool, why: String, seconds: float, talks: int) -> void:
	_talk.visible = false
	_hint.visible = false
	_end.visible = true
	_end_title.text = "You got away" if won else "Caught"
	_end_title.modulate = BLUE if won else RED
	_end_text.text = "%s\n\nTime  %d:%02d      Talks with Osric  %d" % [why, int(seconds) / 60, int(seconds) % 60, talks]
	_again.grab_focus()


func _process(delta: float) -> void:
	_shown_suspicion = move_toward(_shown_suspicion, _suspicion, 60 * delta)
	_hint.visible = _can_talk and _bar.visible and not _talk.visible and not _end.visible
	if _hint.visible:
		_hint.position = (get_parent() as Game).guard.position + Vector2(-_hint.size.x / 2, 26)
	_bar.queue_redraw()


func _draw_bar() -> void:
	var font := _root.get_theme_default_font()
	_bar.draw_rect(Rect2(0, 0, 1280, 52), Color(INK, 0.88))
	for i in 3:
		Courtyard.draw_shard(_bar, Vector2(36 + i * 30, 26), 0.95, i < _shards)
	_bar.draw_string(font, Vector2(0, 33), objective if not _chased else "Run! Get out of his sight!", HORIZONTAL_ALIGNMENT_CENTER, 1280, 20, RED if _chased else PALE)
	_bar.draw_string(font, Vector2(900, 32), "Suspicion", HORIZONTAL_ALIGNMENT_RIGHT, 140, 15, DIM)
	_bar.draw_rect(Rect2(1054, 18, 200, 16), Color("2a3050"))
	_bar.draw_rect(Rect2(1054, 18, 2 * _shown_suspicion, 16), GREEN.lerp(RED, _shown_suspicion / 100))
	if _bar_mind:
		_bar.draw_string(font, Vector2(0, 708), _bar_mind, HORIZONTAL_ALIGNMENT_RIGHT, 1262, 14, DIM)


# ---- the screens ------------------------------------------------------------------------------

func _build_title(minds: Minds) -> void:
	_title = _screen(Color(INK, 0.72))
	var box := _panel(_title, Vector2(720, 0))
	box.add_child(_label("Night Watch", 54, GOLD, true))
	box.add_child(_label("Steal the three moon shards from the castle courtyard. Then find Osric, the guard,\nand talk him into opening the gate. If he stops you before that, you had better explain.", 17, PALE, true))
	box.add_child(_label("Arrows or WASD: move      E: talk to Osric      Type anything you like, or pick an answer", 15, DIM, true))
	box.add_child(HSeparator.new())
	for of: Array in [["judgement", "His judgement", minds.judgement.model, "834 MB"], ["voice", "His voice", minds.voice.model, "986 MB"]]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		var names := _label("%s\n%s, %s" % [of[1], of[2], of[3]], 15, PALE)
		names.custom_minimum_size.x = 210
		row.add_child(names)
		var right := VBoxContainer.new()
		right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		right.alignment = BoxContainer.ALIGNMENT_CENTER
		var text := _label("", 15, Color.WHITE)
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		right.add_child(text)
		var progress := _progress(BLUE)
		right.add_child(progress)
		row.add_child(right)
		box.add_child(row)
		_rows[of[0]] = {"text": text, "progress": progress}
	box.add_child(_label("Two AI models that run on this computer: what you type never leaves it.\nUntil they are here, Osric follows simple rules.", 14, DIM, true))
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 16)
	_load = _button("")
	_load.pressed.connect(func() -> void: load_pressed.emit())
	buttons.add_child(_load)
	_play = _button("Play")
	_play.pressed.connect(func() -> void: play_pressed.emit())
	buttons.add_child(_play)
	box.add_child(buttons)


func _build_talk() -> void:
	_talk = PanelContainer.new()
	_talk.position = Vector2(20, 446)
	_talk.custom_minimum_size = Vector2(1240, 254)
	_root.add_child(_talk)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 24)
	_talk.add_child(columns)
	var face := Control.new()
	face.custom_minimum_size = Vector2(150, 200)
	face.draw.connect(func() -> void: _draw_face(face))
	columns.add_child(face)
	var middle := VBoxContainer.new()
	middle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	middle.add_theme_constant_override("separation", 7)
	columns.add_child(middle)
	_said = _label("", 15, DIM)
	_said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	middle.add_child(_said)
	_line = RichTextLabel.new()
	_line.add_theme_font_size_override("normal_font_size", 23)
	_line.scroll_active = false
	_line.size_flags_vertical = Control.SIZE_EXPAND_FILL
	middle.add_child(_line)
	_choices = VBoxContainer.new()
	_choices.add_theme_constant_override("separation", 4)
	for i in 3:
		var choice := _button("", 15)
		choice.alignment = HORIZONTAL_ALIGNMENT_LEFT
		choice.pressed.connect(func() -> void: answered.emit(choice.text))
		_choices.add_child(choice)
	middle.add_child(_choices)
	_edit = LineEdit.new()
	_edit.placeholder_text = "Or answer in your own words, and press Enter"
	_edit.max_length = 160
	_edit.text_submitted.connect(func(text: String) -> void:
		if text.strip_edges():
			answered.emit(text.strip_edges()))
	middle.add_child(_edit)
	_continue = _button("Continue")
	_continue.size_flags_horizontal = Control.SIZE_SHRINK_END
	_continue.pressed.connect(press_continue)
	middle.add_child(_continue)
	columns.add_child(VSeparator.new())
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 285
	right.add_theme_constant_override("separation", 5)
	columns.add_child(right)
	_verdict = _label("", 20, Color.WHITE)
	right.add_child(_verdict)
	for of: Array in [["explains", "You explain yourself", GREEN], ["evades", "You dodge the question", GOLD], ["rude", "You insult or threaten", RED]]:
		right.add_child(_label(of[1], 14, DIM))
		var bar := _progress(of[2])
		bar.show_percentage = true
		bar.custom_minimum_size.y = 19
		_bars[of[0]] = bar
		right.add_child(bar)
	_change = _label("", 17, PALE)
	right.add_child(_change)
	_judged_by = _label("", 13, DIM)
	right.add_child(_judged_by)


func _build_end() -> void:
	_end = _screen(Color(INK, 0.6))
	var box := _panel(_end, Vector2(560, 0))
	_end_title = _label("", 48, Color.WHITE, true)
	box.add_child(_end_title)
	_end_text = _label("", 18, PALE, true)
	box.add_child(_end_text)
	_again = _button("Play again")
	_again.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_again.pressed.connect(func() -> void: play_pressed.emit())
	box.add_child(_again)


func _draw_face(on: Control) -> void:
	var c := Vector2(75, 104)
	on.draw_circle(c, 74, Color("232a48"))
	on.draw_colored_polygon([c + Vector2(-54, 50), c + Vector2(-30, 30), c + Vector2(30, 30), c + Vector2(54, 50), c + Vector2(30, 67), c + Vector2(-30, 67)], Color("a5343f"))
	on.draw_circle(c + Vector2(0, 6), 35, Color("dba583"))
	on.draw_colored_polygon([c + Vector2(-28, 18), c + Vector2(28, 18), c + Vector2(16, 48), c + Vector2(0, 56), c + Vector2(-16, 48)], Color("7a4a2e"))
	on.draw_colored_polygon([c + Vector2(-20, 21), c + Vector2(0, 14), c + Vector2(20, 21), c + Vector2(0, 27)], Color("935c3a"))
	on.draw_arc(c + Vector2(0, 4), 37, PI, TAU, 40, Color("8f98b4"), 10)
	on.draw_colored_polygon([c + Vector2(-41, 0), c + Vector2(-34, -28), c + Vector2(0, -46), c + Vector2(34, -28), c + Vector2(41, 0)], Color("b9c2da"))
	on.draw_rect(Rect2(c + Vector2(-42, -7), Vector2(84, 9)), Color("8f98b4"))
	on.draw_rect(Rect2(c + Vector2(-4, -44), Vector2(8, 62)), Color("d5dced"))
	for side: int in [-1, 1]:
		on.draw_circle(c + Vector2(15 * side, 10), 5, Color.WHITE)
		on.draw_circle(c + Vector2(15 * side, 10), 2.6, INK)
		on.draw_line(c + Vector2(24 * side, 2), c + Vector2(8 * side, 6), Color("5b3520"), 4)


func _screen(color: Color) -> Control:
	var screen := ColorRect.new()
	screen.color = color
	screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(screen)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen.add_child(center)
	return screen


func _panel(screen: Control, least: Vector2) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = least
	screen.get_child(0).add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	panel.add_child(box)
	return box


static func _label(text: String, size: int, color: Color, centered := false) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	if centered:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label


static func _button(text: String, size := 18) -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", size)
	return button


static func _progress(color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size.y = 8
	bar.add_theme_font_size_override("font_size", 13)
	bar.add_theme_stylebox_override("background", _box(Color("2a3050"), 4, 0))
	bar.add_theme_stylebox_override("fill", _box(Color(color, 0.75), 4, 0))
	return bar


static func _box(color: Color, corner: int, margin: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(corner)
	box.set_content_margin_all(margin)
	return box


static func _theme() -> Theme:
	var theme := Theme.new()
	var panel := _box(Color(INK, 0.94), 14, 24)
	panel.border_color = Color("3b4470")
	panel.set_border_width_all(2)
	theme.set_stylebox("panel", "PanelContainer", panel)
	for of: Array in [["normal", "2a3050"], ["hover", "3b4470"], ["pressed", "1d2340"]]:
		var box := _box(Color(of[1] as String), 7, 7)
		box.content_margin_left = 14
		box.content_margin_right = 14
		theme.set_stylebox(of[0], "Button", box)
	var focus := _box(Color.TRANSPARENT, 7, 0)
	focus.border_color = GOLD
	focus.set_border_width_all(2)
	theme.set_stylebox("focus", "Button", focus)
	theme.set_stylebox("focus", "LineEdit", focus)
	theme.set_stylebox("normal", "LineEdit", _box(Color("1d2340"), 7, 8))
	return theme
