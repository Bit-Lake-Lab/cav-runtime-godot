## Downloads models into a folder of the project, to ship them inside the game:
##
##   godot --headless --path . -s res://addons/cav_runtime/tools/preinstall.gd -- res://models smollm-135m
##
## Then add "models/*" to the export preset's filter of non-resource files, and set
## CavRuntime.shared().preinstalled = "res://models" before the first call.
extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		printerr("usage: -s res://addons/cav_runtime/tools/preinstall.gd -- <folder> <model> [<model> ...]")
		quit(2)
		return
	var runtime := CavRuntime.new()
	runtime.data_dir = args[0]
	for model in args.slice(1):
		print("%s: downloading and converting" % model)
		var task := runtime.ensure(model)
		await task.finished
		if not task.is_ok():
			printerr("%s: %s (%s)" % [model, task.error_message, task.error_code])
			quit(1)
			return
		print("%s: ready, %s" % [model, task.result.model])
	await runtime.close().finished
	quit()
