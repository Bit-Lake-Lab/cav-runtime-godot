## The addon against the real runtime and a small model:
##   godot --headless --path . -s res://tests/run.gd
## $CAV_RUNTIME_TEST_MODEL (smollm-135m) is downloaded into $CAV_RUNTIME_TEST_DATA, which a later
## run reuses. $CAV_RUNTIME_TEST_DECIDE names a model for decide(), when the runtime has it;
## $CAV_RUNTIME_TEST_SPEAK one that speaks and $CAV_RUNTIME_TEST_HEAR one that transcribes, or no
## model runs speech.
extends SceneTree

const Quit := preload("res://tests/quit_midway.gd")

var data := OS.get_environment("CAV_RUNTIME_TEST_DATA")
var model := OS.get_environment("CAV_RUNTIME_TEST_MODEL")
var failures := 0
var checks := 0


func _initialize() -> void:
	if not data:
		data = ProjectSettings.globalize_path("user://tests")
	if not model:
		model = "smollm-135m"
	_run.call_deferred()


func check(what: bool, message: String, detail: Variant = null) -> void:
	checks += 1
	if not what:
		failures += 1
		printerr("  FAILED: ", message, "" if detail == null else " — %s" % [detail])


func _run() -> void:
	var only := OS.get_cmdline_user_args()
	for method in get_method_list():
		var name: String = method.name
		if name.begins_with("test_") and (not only or name in only):
			print(name)
			var from := Time.get_ticks_msec()
			await call(name)
			print("  %d ms" % (Time.get_ticks_msec() - from))
	print("%d checks, %d failed" % [checks, failures])
	quit(1 if failures else 0)


func open(folder := "models") -> CavRuntime:
	var rt := CavRuntime.new()
	rt.data_dir = data.path_join(folder)
	return rt


func test_library() -> void:
	check(CavRuntime.is_available(), "the runtime library loads")
	check(CavRuntime.get_runtime_version().begins_with("0."), "runtime version", CavRuntime.get_runtime_version())
	check(CavRuntime.get_sdk_version() == ProjectSettings.get_setting("application/config/version"), "SDK version")
	check(CavRuntime.shared() == CavRuntime.shared(), "one shared runtime")
	check(CavRuntime.shared().data_dir == "user://cav_runtime", "it keeps models in the player's folder")


func test_open_calls_close() -> void:
	var rt := open("open")
	var task := rt.device_info()
	check(not task.is_done(), "a call returns before it ends")
	var same: CavTask = await task.finished
	check(same == task, "finished hands over the task")
	check(task.is_ok() and task.result.cpu.cores is int, "device_info", task.json)
	task = rt.list_installed()
	await task.finished
	check(task.result.models == [], "nothing installed", task.json)
	task = rt.close()
	await task.finished
	check(task.is_ok(), "close", task.error_message)
	task = rt.list_installed()
	await task.finished
	check(task.is_ok(), "it opens again", task.error_message)


func test_errors() -> void:
	var rt := open("open")
	var task := rt.ensure("no-such-model-anywhere")
	await task.finished
	check(task.error_code == "MESH-E-NOT-FOUND", "an unknown model", task.error_code)
	check("not in the catalog" in task.error_message, "says so", task.error_message)
	task = rt.chat("no-such-model-anywhere", "Hello")
	await task.finished
	check(task.error_code == "MESH-E-NOT-FOUND" and "ensure()" in task.error_message, "a model not loaded", task.error_message)
	FileAccess.open(data.path_join("file"), FileAccess.WRITE).close()
	rt = open("file/inside")
	task = rt.ensure(model)
	await task.finished
	check(not task.is_ok() and task.error_message != "", "a folder that cannot be", task.error_message)


func test_shared_folder() -> void:
	var a := open("same")
	var b := open("same")
	var c := open("same")
	c.catalog = ""
	var ta := a.open()
	var tb := b.open()
	await tb.finished
	if not ta.is_done():
		await ta.finished
	check(ta.is_ok() and tb.is_ok(), "two objects share a folder", tb.error_message)
	var tc := c.open()
	await tc.finished
	check(tc.error_code == "MESH-E-INVALID", "not with other settings", tc.error_code)
	await a.close().finished
	tb = b.list_installed()
	await tb.finished
	check(tb.is_ok(), "one closing leaves the other open", tb.error_message)
	b.close()
	tc = c.open()
	await tc.finished
	check(tc.is_ok(), "a folder being closed is waited for", tc.error_message)
	# Back and forth between two settings: each opens while the other is closing.
	var held := c
	for i in 50:
		held.close()
		held = open("same")
		if i % 2 == 1:
			held.catalog = ""
		tc = held.open()
		var until := Time.get_ticks_msec() + 20000
		while not tc.is_done() and Time.get_ticks_msec() < until:
			await process_frame
		if not tc.is_ok():
			break
	check(tc.is_ok(), "however often", tc.error_message if tc.is_done() else "it never ended")


func test_ensure_cancelled() -> void:
	var rt := open("cancelled")
	var task := rt.ensure(model)
	task.progress.connect(func(_event: Dictionary) -> void: task.cancel())
	await task.finished
	check(task.is_cancelled() and task.error_code == "MESH-E-CANCELLED", "ensure stops", task.error_code)


func test_ensure() -> void:
	var rt := open()
	var phases := {}
	var task := rt.ensure(model, {"threads": 4})
	var frames := [0]
	var tick := func() -> void: frames[0] += 1
	process_frame.connect(tick)
	task.progress.connect(func(event: Dictionary) -> void: phases[event.phase] = event)
	await task.finished
	process_frame.disconnect(tick)
	check(task.is_ok(), "ensure", task.error_message)
	check(phases.has("load"), "progress", phases.keys())
	check(frames[0] > 3, "frames went on meanwhile", frames[0])
	task = rt.list_installed()
	await task.finished
	check(task.result.models.any(func(m: Dictionary) -> bool: return m.id == model and m.loaded), "installed", task.json)
	task = rt.license(model)
	await task.finished
	check(task.text.length() > 100, "licence", task.error_message)
	task = rt.unload(model)
	await task.finished
	check(task.result.get("unloaded") == true, "unload", task.json)


func test_chat() -> void:
	var rt := open()
	await rt.ensure(model).finished
	var pieces: Array[String] = []
	var ask := {"max_tokens": 16, "temperature": 0}
	var task := rt.chat(model, "Say hello.", ask)
	task.text_received.connect(func(piece: String) -> void: pieces.append(piece))
	await task.finished
	check(task.is_ok() and task.text != "", "chat", task.error_message)
	check("".join(pieces) == task.text and pieces.size() > 1, "the pieces make the text", pieces)
	check(task.result.choices[0].index is int, "whole numbers are ints")
	var listed := rt.chat(model, [{"role": "user", "content": "Say hello."}], ask)
	await listed.finished
	var whole := rt.chat(model, {"messages": [{"role": "user", "content": "Say hello."}], "max_tokens": 16.0, "temperature": 0.0})
	await whole.finished
	check(listed.text == task.text and whole.text == task.text, "every way of asking is the same", [listed.text, whole.text, whole.error_message])
	var words := "ñandú 日本 \"quoted\"\n\\ 🎮"
	task = rt.chat(model, words, {"max_tokens": 4})
	await task.finished
	check(task.is_ok(), "any text", task.error_message)
	var two := [rt.chat(model, "One?", ask), rt.chat(model, "Two?", ask)]
	for one: CavTask in two:
		if not one.is_done():
			await one.finished
		check(one.is_ok(), "two at once", one.error_message)


func test_chat_cancelled() -> void:
	var rt := open()
	await rt.ensure(model).finished
	var count := [0]
	var task := rt.chat(model, "Tell me a long story.", {"max_tokens": 400})
	task.text_received.connect(func(_piece: String) -> void:
		count[0] += 1
		if count[0] == 3:
			task.cancel())
	await task.finished
	check(task.is_cancelled() and task.is_ok() and task.text != "", "a chat stops and keeps its text", task.json)
	check(task.result.choices[0].finish_reason == "cancelled", "finish_reason")
	# Closing in the middle of a call, then using the folder again.
	task = rt.chat(model, "Tell me a long story.", {"max_tokens": 400})
	await task.text_received
	await rt.close().finished
	check(task.is_done() and task.is_cancelled(), "close cancels")
	task = rt.list_installed()
	await task.finished
	check(task.is_ok(), "and opens again", task.error_message)


func test_dropped_objects() -> void:
	# The runtime and the task are let go at once: the call goes on, and ends.
	var held := open()
	await held.ensure(model).finished
	var got := [""]
	(func() -> void:
		var rt := open()
		rt.chat(model, "Say hello.", {"max_tokens": 6}).finished.connect(func(t: CavTask) -> void: got[0] = t.text)).call()
	for i in 600:
		if got[0]:
			break
		await create_timer(0.05).timeout
	check(got[0] != "", "a task outlives the objects")


func test_session() -> void:
	var rt := open()
	await rt.ensure(model).finished
	var talk: Array = [{"role": "user", "content": "My name is Ana and I sell fish at the harbour market."}]
	var with := {"max_tokens": 12, "temperature": 0, "session": "npc"}
	var task := rt.chat(model, talk, with)
	await task.finished
	talk += [task.result.choices[0].message, {"role": "user", "content": "What do I sell?"}]
	task = rt.chat(model, talk, with)
	await task.finished
	check(task.result.mesh.timings.reused_tokens > 0, "a session reuses what it computed", task.json)
	task = rt.reset_session("npc")
	await task.finished
	check(task.result.get("reset") == true, "reset", task.json)


func test_decide() -> void:
	var questions := {
		"action": CavDecision.choice("What does the guard do?", {"attack": "the player is a threat", "talk": null}),
		"alarmed": CavDecision.yes_no("Is the guard alarmed?"),
		"trust": CavDecision.score("How much does the guard trust the player?", ["not at all", "somewhat", "fully"]),
	}
	var state := {"player": "draws a sword", "distance": 3}
	var rt := open()
	check(CavRuntime.can_decide(), "the runtime decides")
	await rt.ensure(model).finished
	var task := rt.decide(model, state, questions)
	await task.finished
	check(task.is_ok(), "decide", task.error_message)
	if task.is_ok():
		var action: Dictionary = task.answers.action
		check(action.choice in ["attack", "talk"] and absf(action.probabilities.attack + action.probabilities.talk - 1) < 0.01, "a choice", action)
		check(task.answers.alarmed.noul >= 0 and task.answers.alarmed.noul <= 1, "a yes or no", task.answers.alarmed)
		check(task.answers.trust.score >= 0 and task.answers.trust.score <= 2, "a score", task.answers.trust)

	for wrong: Dictionary in [{}, {"q": {"type": "maybe", "instructions": "?"}}, {"q": CavDecision.choice("?", {})}]:
		task = rt.decide(model, state, wrong)
		await task.finished
		check(task.error_code == "MESH-E-INVALID", "a wrong question", [wrong, task.error_code, task.error_message])

	# The node, and with a model made to decide, that it decides well.
	var judge := OS.get_environment("CAV_RUNTIME_TEST_DECIDE")
	var brain := CavDecision.new()
	brain.runtime = rt
	brain.model = judge if judge else model
	brain.questions = {
		"action": CavDecision.choice("What does the guard do now?", {
			"wait": "the player has said nothing that matters yet",
			"alarm": "the player threatens the guard or draws a weapon",
		}),
		"hostile": CavDecision.yes_no("Is the player hostile?"),
	}
	root.add_child(brain)
	brain.decide({"player_says": "Drop your spear or I will kill you!"})
	var threat: Dictionary = await brain.decided
	brain.decide({"player_says": "Nice weather tonight."})
	var small_talk: Dictionary = await brain.decided
	check(threat.size() == 2 and small_talk.size() == 2, "CavDecision", [threat, small_talk])
	if judge and threat and small_talk:
		check(threat.action.choice == "alarm" and small_talk.action.choice == "wait", "it tells a threat", [threat, small_talk])
		check(threat.hostile.noul > small_talk.hostile.noul, "and who is hostile", [threat, small_talk])
	brain.questions = {}
	brain.decide("x")
	check((await brain.decided) == {}, "a failure ends the wait")
	brain.queue_free()


func test_nodes() -> void:
	var chat := CavChat.new()
	chat.runtime = open()
	chat.model = model
	chat.max_tokens = 12
	chat.system_prompt = "You are a blacksmith."
	root.add_child(chat)
	var heard := [""]
	chat.text_received.connect(func(piece: String) -> void: heard[0] += piece)
	chat.say("Hello")
	check(chat.is_busy(), "busy")
	var answer: String = await chat.replied
	check(answer != "" and answer == heard[0], "say", [answer, heard[0]])
	check(chat.messages.size() == 2 and not chat.is_busy(), "the conversation is kept", chat.messages)
	# Interrupted by the player.
	chat.max_tokens = 300
	chat.say("Tell me a long story")
	await chat.text_received
	chat.max_tokens = 8
	chat.say("Stop, how much is a sword?")
	await chat.replied
	await chat.replied
	check(chat.messages.map(func(m: Dictionary) -> String: return m.role) == ["user", "assistant", "user", "assistant", "user", "assistant"], "an interruption", chat.messages)
	chat.clear()
	check(chat.messages.is_empty(), "clear")
	# Freed while it talks.
	chat.max_tokens = 300
	chat.say("Tell me a long story")
	await chat.text_received
	await process_frame
	chat.free()
	await create_timer(0.3).timeout

	var brain := CavDecision.new()
	brain.runtime = open()
	brain.model = "no-such-model"
	root.add_child(brain)
	var why := [""]
	brain.failed.connect(func(code: String, _message: String) -> void: why[0] = code)
	brain.decide("anything")
	var answers: Dictionary = await brain.decided
	check(answers.is_empty() and why[0] == "MESH-E-NOT-FOUND", "a failure ends the wait", why)
	await process_frame
	brain.free()


func test_tools() -> void:
	# A small model calls no tools by itself: the node is given an answer that does.
	var chat := CavChat.new()
	chat.runtime = open()
	chat.model = model
	chat.max_tokens = 6
	root.add_child(chat)
	chat.tools = [CavChat.tool("price_of", "The price of an item", {"item": {"type": "string"}})]
	chat.say("How much is a sword?")
	await chat.replied
	check(true, "tools are accepted")
	chat._pending = {"1": true}
	chat.answer_tool("1", {"gold": 30})
	await chat.replied
	check(chat.messages[-2].role == "tool" and chat.messages[-2].content == '{"gold":30}', "a tool's answer goes back", chat.messages)
	await process_frame
	chat.free()


func test_audio() -> void:
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	sound.mix_rate = 22050
	sound.stereo = true
	sound.data = PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8])
	var wav := CavAudio.to_wav(sound)
	check(wav.size() == 52, "a WAV file", wav.size())
	var back := CavAudio.from_wav(wav)
	check(back.data == sound.data and back.mix_rate == 22050 and back.stereo, "and back")
	var part := CavRuntime.audio_part(wav)
	check(Marshalls.base64_to_raw(part.input_audio.data) == wav, "base64")
	var image := Image.create(4, 4, false, Image.FORMAT_RGB8)
	check(CavRuntime.image_part(image).image_url.url.begins_with("data:image/png;base64,iVBOR"), "an image")
	# The same call through the runtime, refused by a model that does not hear.
	var task := open().transcribe(model, wav)
	await task.finished
	check(task.error_code == "MESH-E-UNSUPPORTED" or not task.is_ok(), "transcribe with a chat model", task.error_code)


func test_speech() -> void:
	var voice := OS.get_environment("CAV_RUNTIME_TEST_SPEAK")
	if not voice:
		return
	var rt := open("speech")
	var task := rt.ensure(voice)
	await task.finished
	check(task.is_ok(), "a voice", task.error_message)
	task = rt.speak(voice, "The gate is closed until morning.")
	await task.finished
	check(task.is_ok(), "speak", task.error_message)
	var sound := CavAudio.from_wav(task.audio)
	check(sound != null and sound.get_length() > 1.0 and sound.get_length() < 10.0, "a sound to play", sound.get_length() if sound else 0.0)
	print("  %.1f s of sound at %d Hz" % [sound.get_length(), sound.mix_rate])
	var ear := OS.get_environment("CAV_RUNTIME_TEST_HEAR")
	if not ear:
		return
	await rt.ensure(ear).finished
	task = rt.transcribe(ear, CavAudio.to_wav(sound), {"timestamps": true})
	await task.finished
	check("morning" in task.text.to_lower(), "what was said is heard", [task.text, task.error_message])


func test_preinstalled() -> void:
	# Installed models shipped with a game: copied on the first run, and used with no network
	# (the catalog's address leads nowhere).
	await open().close().finished
	var folder := "first_run_%d" % Time.get_ticks_usec()
	var rt := open(folder)
	rt.preinstalled = data.path_join("models")
	rt.catalog = "http://127.0.0.1:9/catalog"
	var phases := {}
	var task := rt.ensure(model)
	task.progress.connect(func(event: Dictionary) -> void: phases[event.phase] = true)
	await task.finished
	check(task.is_ok(), "a preinstalled model loads offline", task.error_message)
	check(phases.has("preinstall"), "progress of the copy", phases.keys())
	task = rt.chat(model, "Say hello.", {"max_tokens": 6})
	await task.finished
	check(task.is_ok(), "and answers", task.error_message)
	await rt.remove(model).finished
	await rt.close().finished
	_delete(data.path_join(folder))


func test_converted() -> void:
	# A model converted with CavChat, put in a game with the tool and used with no network.
	var ship := data.path_join("ship")
	_delete(ship)
	var output := []
	var from := ProjectSettings.globalize_path("res://tests/data/tiny-stories")
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "-s", "res://addons/cav_runtime/tools/preinstall.gd", "--", ship, "--converted", from], output, true)
	check(code == 0 and 'load it as "tiny-stories@v1"' in output[0], "preinstall.gd --converted", output)
	# Into a folder that already has a cache, as when an update of the game brings the model.
	var folder := "converted_%d" % Time.get_ticks_usec()
	var rt := open(folder)
	await rt.device_info().finished
	await rt.close().finished
	DirAccess.make_dir_absolute(data.path_join(folder).path_join("cache"))
	rt.preinstalled = ship
	rt.catalog = "http://127.0.0.1:9/catalog"
	var task := rt.ensure("tiny-stories@v1")
	await task.finished
	check(task.is_ok(), "a converted model loads offline", task.error_message)
	task = rt.chat("tiny-stories@v1", "Once upon a time", {"max_tokens": 8, "temperature": 0})
	await task.finished
	check(task.is_ok() and task.text.length() > 5, "and writes", [task.error_message, task.text])
	await rt.close().finished
	# Later runs, without the shipped folder.
	_delete(ship)
	rt = open(folder)
	rt.catalog = "http://127.0.0.1:9/catalog"
	task = rt.ensure("tiny-stories@v1")
	await task.finished
	check(task.is_ok(), "it stays", task.error_message)
	await rt.close().finished
	_delete(data.path_join(folder))
	# A repository of one's own together with the catalog.
	var repo := data.path_join("own_repo")
	_delete(repo)
	_copy(from, repo)
	rt = open("models")
	rt.source = repo
	for name: String in ["tiny-stories", model]:
		task = rt.ensure(name)
		await task.finished
		check(task.is_ok(), "source and catalog together", [name, task.error_message])
	await rt.close().finished
	_delete(repo)


func test_quit_midway() -> void:
	# Games are closed at any moment: other processes that end in the middle of a call.
	for what: String in Quit.WAYS:
		var output := []
		OS.set_environment("CAV_RUNTIME_TEST_DATA", data)
		OS.set_environment("CAV_RUNTIME_TEST_MODEL", model)
		await open().close().finished
		var from := Time.get_ticks_msec()
		var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "-s", "res://tests/quit_midway.gd", "--", what], output, true)
		var took := Time.get_ticks_msec() - from
		check(code == 0 and "quitting" in output[0], "quitting during %s" % what, [code, output])
		check(took < 20000, "in a moment", took)
		check(not "ERROR" in output[0], "quietly", output)


func _copy(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	for file in DirAccess.get_files_at(from):
		DirAccess.copy_absolute(from.path_join(file), to.path_join(file))
	for sub in DirAccess.get_directories_at(from):
		_copy(from.path_join(sub), to.path_join(sub))


func _delete(folder: String) -> void:
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	for sub in DirAccess.get_directories_at(folder):
		_delete(folder.path_join(sub))
	DirAccess.remove_absolute(folder)
