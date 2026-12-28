extends SceneTree
## The game's rules, with made-up models (no download):
##   godot --headless --fixed-fps 60 --path . -s res://tests/run.gd

var checks := 0
var failures := 0


## Answers what it is told to.
class FakeMinds extends Minds:
	var verdicts: Array = []

	func load_installed() -> void:
		pass

	func judge(_answer: String) -> Dictionary:
		await get_tree().create_timer(0.1).timeout
		return verdicts.pop_front() if verdicts.size() > 1 else verdicts[0]


const HONEST := {"explains": 0.9, "evades": 0.1, "rude": 0.1, "by": "a test"}
const VAGUE := {"explains": 0.2, "evades": 0.8, "rude": 0.2, "by": "a test"}
const RUDE := {"explains": 0.2, "evades": 0.8, "rude": 0.9, "by": "a test"}


func _initialize() -> void:
	_run.call_deferred()


func check(what: bool, message: String, detail: Variant = "") -> void:
	checks += 1
	if not what:
		failures += 1
		printerr("  FAILED: ", message, " ", detail)


func _run() -> void:
	for method in get_method_list():
		var name: String = method.name
		if name.begins_with("test_"):
			print(name)
			await call(name)
	print("%d checks, %d failed" % [checks, failures])
	quit(1 if failures else 0)


func open(verdicts: Array) -> Game:
	var game: Game = (load("res://game.tscn") as PackedScene).instantiate()
	var minds := game.get_node("Minds")
	minds.set_script(FakeMinds)
	(minds as FakeMinds).verdicts = verdicts
	root.add_child(game)
	return game


func close(game: Game) -> void:
	game.queue_free()
	await process_frame
	await process_frame


## Walks to a place, answering whoever asks on the way. True when there.
func walk(game: Game, to: Vector2, seconds := 60.0) -> bool:
	var limit := game.seconds + seconds
	while game.seconds < limit and game.state in [Game.State.PLAYING, Game.State.TALKING]:
		if game.state == Game.State.TALKING:
			await reply(game)
			continue
		if game.player.position.distance_to(to) < 16:
			game.player.steer = Vector2.ZERO
			return true
		var path := game.courtyard.way(game.player.position, to)
		var next := to
		for point in path.slice(1):
			if game.player.position.distance_to(point) > 8:
				next = point
				break
		game.player.steer = game.player.position.direction_to(next)
		await physics_frame
	return false


func reply(game: Game) -> void:
	game.answer("whatever")
	while not game.hud._continue.visible:
		await process_frame
	game.hud.press_continue()
	await process_frame


func test_map() -> void:
	var courtyard := Courtyard.new()
	for at: Vector2 in Courtyard.SHARDS + Courtyard.ROUND + [Courtyard.GATE.get_center() - Vector2(40, 0)]:
		var way := courtyard.way(Courtyard.START, at)
		check(way.size() > 0 and way[-1].distance_to(at) < 30, "it can be reached", at)
		check(Courtyard.pushed_out(at, Guard.RADIUS).distance_to(at) < 1, "it is free", at)
	check(not Courtyard.in_sight(Vector2(180, 300), Vector2(330, 300)), "a hedge hides")
	check(Courtyard.in_sight(Vector2(100, 640), Vector2(100, 300)), "nothing else does")
	courtyard.free()


func test_rules() -> void:
	check(Minds.action_of(HONEST) == Minds.LET_GO and Minds.action_of(VAGUE) == Minds.WATCH and Minds.action_of(RUDE) == Minds.ALARM, "actions")
	check(Game.change_of(HONEST) < 0 and Game.change_of(VAGUE) > 0 and Game.change_of(RUDE) > Game.change_of(VAGUE), "suspicion")
	var by := func(text: String) -> String: return Minds.action_of(Minds.judge_by_rules(text))
	check(by.call(Hud.SUGGESTIONS[0][0]) == Minds.LET_GO, "without a model, an explanation")
	check(by.call("I am a potato.") == Minds.WATCH, "nonsense")
	check(by.call("Out of my way, tin head!") == Minds.ALARM, "an insult")


func test_win() -> void:
	var game := open([HONEST])
	check(game.state == Game.State.TITLE, "it starts on the title")
	game.start()
	await walk(game, Courtyard.GATE.get_center(), 20)
	check(game.state == Game.State.PLAYING and game.courtyard.gate_open == 0, "the gate is closed without the shards")
	for at in Courtyard.SHARDS:
		check(await walk(game, at), "to a shard", at)
	check(game.shards == 3, "three shards", game.shards)
	game.talk()
	await reply(game)
	await walk(game, Courtyard.GATE.get_center(), 30)
	check(game.state == Game.State.WON, "out of the gate", game.state)
	# And again.
	game.start()
	check(game.state == Game.State.PLAYING and game.shards == 0 and game.suspicion == 0 and game.courtyard.gate_open == 0, "a new game")
	await close(game)


func test_lose_by_suspicion() -> void:
	var game := open([VAGUE])
	game.start()
	var last := 0.0
	while game.state == Game.State.PLAYING:
		game.talk()
		await reply(game)
		check(game.suspicion > last, "each vague answer is worse", game.suspicion)
		last = game.suspicion
	check(game.state == Game.State.LOST and game.talks == 4, "locked up", game.talks)
	await close(game)


func test_lose_by_chase() -> void:
	var game := open([RUDE])
	game.start()
	game.player.position = Vector2(1000, 400)
	game.talk()
	await reply(game)
	check(game.state == Game.State.PLAYING and game.guard.mood == Guard.Mood.CHASE, "he runs after you")
	game.player.steer = Vector2.ZERO
	while game.state == Game.State.PLAYING and game.seconds < 20:
		await physics_frame
	check(game.state == Game.State.LOST, "and gets you if you stand still")
	await close(game)


func test_guard_sees() -> void:
	var game := open([HONEST])
	game.start()
	game.player.position = game.guard.position + Vector2(-120, 0)
	game.player.steer = Vector2.ZERO
	for i in 60:
		await physics_frame
	check(game.state == Game.State.TALKING, "he stops whom he sees")
	check(game.guard.reach() < 190, "calm, he does not see far")
	await close(game)


func test_without_models() -> void:
	var game: Game = (load("res://game.tscn") as PackedScene).instantiate()
	game.get_node("Minds/Judgement").set("model", "no-such-model")
	game.get_node("Minds/Voice").set("model", "no-such-model-either")
	CavRuntime.shared().data_dir = "user://test_none"
	CavRuntime.shared().catalog = "http://127.0.0.1:9/none"
	root.add_child(game)
	game.minds.load_models()
	game.start()
	game.talk()
	game.answer("I am the new gardener. The captain sent me to water the roses.")
	while not game.hud._continue.visible:
		await process_frame
	check("rules" in game.verdict.by and game.hud._line.text.length() > 10, "it plays while they load", game.verdict)
	while game.minds.status.voice.state == "loading" or game.minds.status.judgement.state == "loading":
		await process_frame
	check(game.minds.status.voice.state == "failed" and game.minds.status.voice.error != "", "and says what failed", game.minds.status)
	game.hud.press_continue()
	await close(game)
	await CavRuntime.shared().close().finished
