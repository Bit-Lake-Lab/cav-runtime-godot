@icon("res://addons/cav_runtime/icons/cav_chat.svg")
class_name CavChat
extends CavModel
## A character that talks: a conversation with a model, streamed.
##
## [codeblock]
## @onready var smith: CavChat = $Smith
##
## func _ready():
##     smith.system_prompt = "You are Bruna, a blacksmith. Answer in one or two sentences."
##     smith.text_received.connect(func(piece): $Bubble.text += piece)
##     smith.say("Can you mend my sword?")
##     var answer: String = await smith.replied
## [/codeblock]
## The node keeps the conversation in [member messages]. The engine keeps what it computed of it
## too, so a turn costs only what is new.

## The next piece of the answer, as the model writes it.
signal text_received(piece: String)
## The answer is over: the whole text. Also after [method stop] (with what there was) and after
## [signal CavModel.failed] (empty), so awaiting it always ends.
signal replied(text: String)
## The model calls one of [member tools]. Give each call its result with [method answer_tool]; the
## answer follows once every call has one.
signal tool_called(id: String, name: String, arguments: Dictionary)

## Who the character is and how it speaks.
@export_multiline var system_prompt := ""
## The longest answer, in tokens (about three quarters of a word each).
@export var max_tokens := 256
## 0 always gives the likeliest answer; higher is more varied.
@export_range(0.0, 2.0, 0.05) var temperature := 0.7
## More fields of the request: [code]top_p[/code], [code]seed[/code], [code]stop[/code],
## [code]reasoning[/code]...
@export var options := {}

## Functions the model may call, as OpenAI describes them. See [method tool].
var tools: Array = []
## The conversation so far, without the system prompt: [code]role[/code] and [code]content[/code].
var messages: Array = []

var _task: CavTask
var _pending := {}
var _waiting := false
var _asked := 0
@onready var _session := "cav_chat_%d" % get_instance_id()


## A tool for [member tools]: [param parameters] maps each argument to its JSON schema, such as
## [code]{"item": {"type": "string"}}[/code]. All of them are required.
static func tool(name: String, description: String, parameters := {}) -> Dictionary:
	return {
		"type": "function",
		"function": {
			"name": name,
			"description": description,
			"parameters": {"type": "object", "properties": parameters, "required": parameters.keys()},
		},
	}


## Says [param text] to the character. The answer comes in [signal text_received] and
## [signal replied]. While it is still answering, that answer is cut short first.
func say(text: String) -> void:
	messages.append({"role": "user", "content": text})
	_answer()


## Gives the result of a call announced by [signal tool_called].
func answer_tool(id: String, result: Variant) -> void:
	if not _pending.erase(id):
		push_warning("CavChat: no tool call %s is waiting" % id)
		return
	messages.append({
		"role": "tool", "tool_call_id": id,
		"content": result if result is String else JSON.stringify(result),
	})
	if _pending.is_empty():
		_answer()


## True while the model is being loaded for an answer, or is answering.
func is_busy() -> bool:
	return _waiting or _task != null


## Cuts the answer short. What was said stays in [member messages].
func stop() -> void:
	super()
	_waiting = false
	if _task:
		_task.cancel()


## Forgets the conversation.
func clear() -> void:
	stop()
	messages.clear()
	_pending.clear()
	if runtime:
		runtime.reset_session(_session)


func _answer() -> void:
	if _task:
		# _on_finished answers what was said meanwhile.
		_waiting = true
		_task.cancel()
		return
	_waiting = true
	_with_model(_start)


func _start() -> void:
	_waiting = false
	_asked = messages.size()
	var request := messages.duplicate()
	if system_prompt:
		request.push_front({"role": "system", "content": system_prompt})
	var with := {"max_tokens": max_tokens, "temperature": temperature, "session": _session}
	if tools:
		with["tools"] = tools
	with.merge(options, true)
	_task = runtime.chat(model, request, with)
	_task.text_received.connect(_on_text)
	_task.finished.connect(_on_finished, CONNECT_ONE_SHOT)


func _on_text(piece: String) -> void:
	text_received.emit(piece)


func _on_finished(task: CavTask) -> void:
	_task = null
	if not task.is_ok() and not task.is_cancelled():
		_waiting = false
		_on_failure(task.error_code, task.error_message)
		return
	var calls: Array = task.tool_calls
	if calls and not task.is_cancelled():
		messages.append(task.result.choices[0].message)
		for call: Dictionary in calls:
			_pending[call.id] = true
		for call: Dictionary in calls:
			tool_called.emit(call.id, call.name, call.arguments)
		return
	if task.text:
		# Before what was said while it was cut short.
		messages.insert(mini(_asked, messages.size()), {"role": "assistant", "content": task.text})
	var again := _waiting
	_waiting = false
	replied.emit(task.text)
	if again:
		_answer()


func _on_failure(code: String, message: String) -> void:
	_waiting = false
	super(code, message)
	replied.emit("")
