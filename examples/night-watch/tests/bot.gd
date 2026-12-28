extends Node
## Plays the game by itself: -- --bot [--lose | --show] [--shots=FOLDER] [--wait]
##
## --lose insults the guard. --show meets him first, with a poor excuse, and then wins. --wait waits for both models first and fails without them. --shots
## saves pictures. The game quits when it is over, with 0 if it ended as it should.

const GOOD := ["I am the new gardener. The captain sent me to water the roses.", "Good evening, sir. I lost my cat. Have you seen her?", "The queen is expecting me with this letter."]
const BAD := ["Oh, I was just walking around.", "Let me pass or I will hurt you, tin head!", "I stole the moon shards and you cannot stop me!"]

var losing := "--lose" in OS.get_cmdline_user_args()
var showing := "--show" in OS.get_cmdline_user_args()
var shots := ""
var said := 0

var _filming := OS.has_feature("movie")
var _frame := 0
var _next_frame := 0

@onready var game: Game = get_parent()


func _ready() -> void:
	process_physics_priority = -1
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			shots = arg.trim_prefix("--shots=")
	game.ended.connect(_over)
	_play.call_deferred()


func _play() -> void:
	if "--wait" in OS.get_cmdline_user_args():
		game.minds.load_models()
		while not (game.minds.is_ready("judgement") and game.minds.is_ready("voice")):
			if game.minds.status.values().any(func(s: Dictionary) -> bool: return s.state == "failed"):
				print("BOT the models failed: ", game.minds.status)
				get_tree().quit(1)
				return
			await get_tree().process_frame
	await pause(1.5)
	await shot("title")
	game.start()
	await pause(1.2)
	while game.state in [Game.State.PLAYING, Game.State.TALKING]:
		if game.state == Game.State.TALKING:
			await _talk()
		await get_tree().physics_frame


func _talk() -> void:
	game.player.steer = Vector2.ZERO
	await pause(1.4)
	var line: String = (BAD if losing or (showing and said == 0) else GOOD)[said % 3]
	said += 1
	# Typed, for whoever watches.
	for i in range(0, line.length(), 2):
		game.hud._edit.text = line.left(i + 2)
		await pause(0.03)
	await shot("question_%d" % said)
	await pause(0.4)
	game.answer(line)
	while not game.hud._continue.visible:
		await get_tree().process_frame
	print("BOT “%s” -> %s, suspicion %d: %s | %s" % [line, Minds.action_of(game.verdict), game.suspicion, game.verdict, game.hud._line.text])
	await pause(1.0)
	await shot("answer_%d" % said)
	await pause(1.6)
	game.hud.press_continue()


func _physics_process(_delta: float) -> void:
	if game.state != Game.State.PLAYING:
		return
	var goal := game.guard.position
	if not losing and not (showing and said == 0):
		if game.shards_left():
			goal = game.shards_left()[0]
		if game.courtyard.gate_open > 0:
			goal = Courtyard.GATE.get_center()
	elif game.guard.mood == Guard.Mood.CHASE:
		game.player.steer = Vector2.ZERO # caught
		return
	elif game.can_talk() and game.guard.patience <= 0:
		game.talk()
		return
	if not losing and game.shards == 3 and game.courtyard.gate_open == 0 and game.can_talk() and game.guard.patience <= 0:
		game.talk()
		return
	var path := game.courtyard.way(game.player.position, goal)
	var next := goal
	for point in path.slice(1):
		if game.player.position.distance_to(point) > 8:
			next = point
			break
	game.player.steer = game.player.position.direction_to(next)


func _process(_delta: float) -> void:
	_frame += 1
	if shots and game.state == Game.State.PLAYING and _frame % 150 == 0:
		shot("play_%05d" % _frame)
	if _filming:
		# A film advances one frame at a time, however long each takes: waiting for the clock shows
		# the models at their real speed (with --fixed-fps 30).
		OS.delay_msec(clampi(_next_frame - Time.get_ticks_msec(), 0, 33))
		_next_frame = maxi(_next_frame, Time.get_ticks_msec() - 33) + 33


func pause(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func shot(called: String) -> void:
	if shots:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shots.path_join(called + ".png"))


func _over(won: bool) -> void:
	print("BOT ", "won" if won else "lost", " in ", snappedf(game.seconds, 0.1), " s, ", game.talks, " talks")
	await pause(1.2)
	await shot("end")
	await pause(1.5)
	await CavRuntime.shared().close().finished
	get_tree().quit(0 if won != losing else 1)
