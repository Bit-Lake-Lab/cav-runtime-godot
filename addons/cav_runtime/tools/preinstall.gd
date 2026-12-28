## Puts models into a folder of the project, to ship them inside the game:
##
##   godot --headless --path . -s res://addons/cav_runtime/tools/preinstall.gd -- res://models smollm-135m
##   godot --headless --path . -s res://addons/cav_runtime/tools/preinstall.gd -- res://models --converted FOLDER
##
## The first downloads models of the catalog; the second copies the ones that CavChat's Model
## converter saved in FOLDER. Both may be given at once.
##
## Then add "models/*" to the export preset's filter of non-resource files, and set
## CavRuntime.shared().preinstalled = "res://models" before the first call.
extends SceneTree

const USAGE := "usage: -s res://addons/cav_runtime/tools/preinstall.gd -- <folder> [--converted <folder>] [<model> ...]"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var converted := ""
	var at := args.find("--converted")
	if at > 0 and at + 1 < args.size():
		converted = args[at + 1]
		args.remove_at(at + 1)
		args.remove_at(at)
	if args.is_empty() or args[0].begins_with("-") or (args.size() < 2 and not converted):
		printerr(USAGE)
		quit(2)
		return
	var failure := ""
	if converted:
		failure = await _copy_converted(converted, args[0].path_join("source"))
	if not failure and args.size() > 1:
		failure = await _install(args[0], args.slice(1))
	if failure:
		printerr(failure)
	quit(1 if failure else 0)


func _install(folder: String, models: PackedStringArray) -> String:
	var runtime := CavRuntime.new()
	runtime.data_dir = folder
	for model in models:
		print("%s: downloading and converting" % model)
		var task := runtime.ensure(model)
		await task.finished
		if not task.is_ok():
			return "%s: %s (%s)" % [model, task.error_message, task.error_code]
		print("%s: ready, %s" % [model, task.result.model])
	await runtime.close().finished
	return ""


func _copy_converted(from: String, to: String) -> String:
	# The converter makes this folder inside one that has other files.
	if not FileAccess.file_exists(from.path_join("superblock.json")):
		from = from.path_join("CAVS DB models")
	if not FileAccess.file_exists(from.path_join("superblock.json")):
		return "%s has no converted models: give the folder of the converter's \"Save to\"" % from.get_base_dir()
	if FileAccess.file_exists(to.path_join("superblock.json")):
		return "%s already has converted models: delete that folder first" % to
	var error := _copy(from, to)
	if error:
		return "cannot copy %s to %s: %s" % [from, to, error_string(error)]
	# What it holds, as the game will name it.
	var runtime := CavRuntime.new()
	runtime.data_dir = "user://cav_preinstall_check"
	runtime.catalog = ""
	runtime.source = to
	var task := runtime.list_source()
	await task.finished
	await runtime.close().finished
	if not task.is_ok():
		return "%s: %s (%s)" % [to, task.error_message, task.error_code]
	for model: Dictionary in task.result.get("models", []):
		print("copied: load it as \"%s@%s\"" % [model.name, model.version])
	return ""


func _copy(from: String, to: String) -> Error:
	var error := DirAccess.make_dir_recursive_absolute(to)
	for file in DirAccess.get_files_at(from):
		if not error and not file in ["LOCK", "in-use"]:
			error = DirAccess.copy_absolute(from.path_join(file), to.path_join(file))
	for folder in DirAccess.get_directories_at(from):
		if not error:
			error = _copy(from.path_join(folder), to.path_join(folder))
	return error
