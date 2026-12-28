class_name Game
extends Node2D
## Night Watch. Take the three moon shards, then talk the guard into opening the gate.
##
## The rules are here; minds.gd has all there is of AI. Run with [code]-- --bot[/code] to see it
## play by itself (tests/bot.gd).

## The game is over.
signal ended(won: bool)

enum State { TITLE, PLAYING, TALKING, WON, LOST }

var state := State.TITLE
var shards := 0
var suspicion := 0.0
var seconds := 0.0
var talks := 0
## The last verdict: see [method Minds.judge].
var verdict := {}

@onready var courtyard: Courtyard = $Courtyard
@onready var player: Player = $Player
@onready var guard: Guard = $Guard
@onready var hud: Hud = $Hud
@onready var minds: Minds = $Minds


func _ready() -> void:
	guard.courtyard = courtyard
	guard.player = player
	guard.noticed.connect(talk)
	guard.caught.connect(func() -> void: finish(false, "Osric caught you."))
	minds.changed.connect(func() -> void: hud.show_minds(minds.status))
	hud.play_pressed.connect(start)
	hud.load_pressed.connect(minds.load_models)
	hud.answered.connect(answer)
	hud.setup(minds)
	_reset()
	minds.load_installed()
	var args := OS.get_cmdline_user_args()
	if "--bot" in args:
		add_child((load("res://tests/bot.gd") as GDScript).new())


## A new game.
func start() -> void:
	_reset()
	state = State.PLAYING
	hud.show_play()
	_set_active(true)


## The guard stops the player, or the player speaks to him.
func talk() -> void:
	if state != State.PLAYING:
		return
	state = State.TALKING
	talks += 1
	_set_active(false)
	guard.face(player.position)
	hud.open_talk(Minds.QUESTION if shards < 3 else "Halt! The gate is closed. Why should I open it for you?",
		maxf(player.position.y, guard.position.y) > 420)


## The player answers. The judgement decides what happens, and the voice says it.
func answer(text: String) -> void:
	if state != State.TALKING:
		return
	hud.show_thinking(text)
	verdict = await minds.judge(text)
	var action := Minds.action_of(verdict)
	suspicion = clampf(suspicion + change_of(verdict), 0, 100)
	guard.suspicion = suspicion
	hud.show_verdict(verdict, action, suspicion)
	await minds.speak(text, action, hud.add_text)
	await hud.wait_continue()
	_after_talk(action)


## By how much a verdict moves the suspicion. The probabilities count, not only the winner.
static func change_of(of: Dictionary) -> float:
	match Minds.action_of(of):
		Minds.LET_GO:
			return -25.0 * of.explains
		Minds.WATCH:
			return 30.0 * of.evades + 20.0 * of.rude
	return 20.0 + 35.0 * of.rude


## Ends the game.
func finish(won: bool, why: String) -> void:
	state = State.WON if won else State.LOST
	_set_active(false)
	hud.show_end(won, why, seconds, talks)
	ended.emit(won)


func _after_talk(action: String) -> void:
	if suspicion >= 100:
		finish(false, "Osric has heard enough. He locks you up.")
		return
	state = State.PLAYING
	hud.close_talk()
	_set_active(true)
	match action:
		Minds.LET_GO:
			guard.patience = 8
			if shards == 3:
				create_tween().tween_property(courtyard, "gate_open", 1.0, 1.2)
				hud.objective = "The gate is open. Walk out!"
		Minds.WATCH:
			guard.patience = 3.5
		Minds.ALARM:
			guard.chase(7, 1.2)


func _reset() -> void:
	shards = 0
	suspicion = 0
	seconds = 0
	talks = 0
	verdict = {}
	courtyard.reset()
	player.reset()
	guard.reset()
	hud.objective = "Take the three moon shards"
	_set_active(false)


func _set_active(on: bool) -> void:
	player.active = on
	guard.active = on


func _physics_process(delta: float) -> void:
	if state != State.PLAYING:
		return
	seconds += delta
	# He pushes past whoever is in his way.
	var between := player.position - guard.position
	if guard.mood == Guard.Mood.ROUND and between.length() < 44:
		player.position = Courtyard.pushed_out(guard.position + (between.normalized() if between else Vector2.DOWN) * 44, Player.RADIUS)
	if courtyard.take_shard(player.position):
		shards += 1
		if shards == 3:
			hud.objective = "Now talk Osric into opening the gate"
	hud.show_state(shards, suspicion, guard.mood == Guard.Mood.CHASE, can_talk())
	if courtyard.gate_open > 0.6 and Courtyard.GATE.grow(18).has_point(player.position):
		finish(true, "You walked out with the moon in your pocket.")


## Where the shards that are left are.
func shards_left() -> Array[Vector2]:
	var left: Array[Vector2] = []
	for i in Courtyard.SHARDS.size():
		if not courtyard.taken[i]:
			left.append(Courtyard.SHARDS[i])
	return left


## True when the player is close enough to the guard to speak to him.
func can_talk() -> bool:
	return state == State.PLAYING and guard.mood == Guard.Mood.ROUND and player.position.distance_to(guard.position) < 85


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_pressed() and not event.is_echo() and (event as InputEventKey).physical_keycode == KEY_E and can_talk():
		get_viewport().set_input_as_handled()
		talk()
