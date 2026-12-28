## Quits in the middle of a call; run.gd's test_quit_midway runs it once for each of WAYS.
extends SceneTree

const WAYS := ["opening", "ensure", "chat", "chat_node", "decide", "device_info"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var what := OS.get_cmdline_user_args()[0]
	var model := OS.get_environment("CAV_RUNTIME_TEST_MODEL")
	var rt := CavRuntime.shared()
	rt.data_dir = OS.get_environment("CAV_RUNTIME_TEST_DATA").path_join("models")
	match what:
		"opening":
			rt.open()
		"ensure":
			await rt.ensure(model).progress
		"chat":
			await rt.ensure(model).finished
			await rt.chat(model, "Tell me a long story.", {"max_tokens": 400}).text_received
		"chat_node":
			var chat := CavChat.new()
			chat.model = model
			chat.max_tokens = 400
			root.add_child(chat)
			chat.say("Tell me a long story.")
			await chat.text_received
		"decide":
			await rt.ensure(model).finished
			rt.decide(model, "The player draws a sword. ".repeat(80), {"hostile": CavDecision.yes_no("Is the player hostile?")})
		"device_info":
			rt.device_info()
	print("quitting")
	quit()
