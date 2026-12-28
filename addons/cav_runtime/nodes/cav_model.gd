@icon("res://addons/cav_runtime/icons/cav_runtime.svg")
class_name CavModel
extends Node
## A model of the CAV Runtime, made ready when it is first needed.
##
## The base of [CavChat] and [CavDecision]. Used by itself, it loads a model ahead of time, for
## instance behind a loading screen.

## While the model is made ready. [param phase] is [code]"download"[/code], [code]"convert"[/code],
## [code]"load"[/code]...; [param done] and [param total] are bytes for a download, and a total of
## 0 is unknown.
signal loading(phase: String, done: int, total: int)
## The model is in memory.
signal loaded
## The model could not be loaded, or a call failed. Not sent for what [method stop] ends. [param code] is the runtime's, such as
## [code]"MESH-E-SOURCE-UNREACHABLE"[/code].
signal failed(code: String, message: String)

## The model's id in the catalog, or its name in the runtime's own source.
@export var model := "smollm-135m"
## Load the model as soon as the node is ready, instead of at the first call.
@export var load_on_ready := false
## How the model is made ready: [code]device[/code] ([code]"cpu"[/code], [code]"gpu"[/code] or
## [code]"auto"[/code]), [code]threads[/code], [code]context[/code]. See [method CavRuntime.ensure].
@export var ensure_options := {}

## The runtime that computes: [method CavRuntime.shared] unless set before the first call.
var runtime: CavRuntime

var _loading: CavTask
var _is_loaded := false
var _when_loaded: Callable


func _ready() -> void:
	if load_on_ready:
		load_model()


func _exit_tree() -> void:
	stop()


## Downloads the model if this machine does not have it, and loads it. Ends in [signal loaded] or
## [signal failed].
func load_model() -> void:
	if _is_loaded:
		loaded.emit()
		return
	if _loading:
		return
	if not runtime:
		runtime = CavRuntime.shared()
	_loading = runtime.ensure(model, ensure_options)
	_loading.progress.connect(_on_loading)
	_loading.finished.connect(_on_loaded, CONNECT_ONE_SHOT)


## True once the model is in memory.
func is_loaded() -> bool:
	return _is_loaded


## Stops what the node is doing.
func stop() -> void:
	_when_loaded = Callable()
	if _loading:
		_loading.cancel()


# Runs `call` with the model loaded, or _on_failure().
func _with_model(call: Callable) -> void:
	if _is_loaded:
		call.call()
		return
	_when_loaded = call
	load_model()


func _on_failure(code: String, message: String) -> void:
	if code != "MESH-E-CANCELLED":
		failed.emit(code, message)


func _on_loading(event: Dictionary) -> void:
	loading.emit(event.get("phase", ""), event.get("done", 0), event.get("total", 0))


func _on_loaded(task: CavTask) -> void:
	_loading = null
	var next := _when_loaded
	_when_loaded = Callable()
	if task.is_cancelled() and next.is_valid():
		_with_model(next) # asked for again after stop()
		return
	if not task.is_ok():
		_on_failure(task.error_code, task.error_message)
		return
	_is_loaded = true
	loaded.emit()
	if next.is_valid():
		next.call()
