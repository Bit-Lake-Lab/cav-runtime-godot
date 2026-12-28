@icon("res://addons/cav_runtime/icons/cav_decision.svg")
class_name CavDecision
extends CavModel
## What a character does next: typed questions about a situation, answered with a probability for
## every option and without generating text.
##
## [codeblock]
## @onready var brain: CavDecision = $Brain
##
## func _ready():
##     brain.model = "tev1-0.8b"
##     brain.questions = {
##         "action": CavDecision.choice("What does the guard do?", {
##             "attack": "the player is a threat", "talk": "the player is friendly", "flee": null}),
##         "alarmed": CavDecision.yes_no("Is the guard alarmed?"),
##     }
##     brain.decide({"player": "draws a sword", "distance": 3})
##     var answers: Dictionary = await brain.decided
##     if answers: act(answers.action.choice)
## [/codeblock]
## Use a model made to decide, such as [code]tev1-0.8b[/code]. Any chat model answers too, but the
## smallest ones choose badly.

## The answers by question, each with [code]type[/code] and [code]choice[/code] and
## [code]probabilities[/code], [code]noul[/code] (the probability of yes) or [code]score[/code].
## Empty after [signal CavModel.failed] or [method stop], so awaiting it always ends.
signal decided(answers: Dictionary)

## The questions asked each time, by id. See [method choice], [method yes_no] and [method score].
@export var questions := {}

var _task: CavTask
var _state: Variant
var _images: Array


## Which of several options. [param criteria] maps each option to what it means, or to null.
static func choice(instructions: String, criteria: Dictionary) -> Dictionary:
	return {"type": "choice", "instructions": instructions, "criteria": criteria}


## Yes or no, answered with the probability of yes in [code]noul[/code].
static func yes_no(instructions: String) -> Dictionary:
	return {"type": "noul", "instructions": instructions}


## How much, on a scale: [param levels] describes each step, from the lowest up.
static func score(instructions: String, levels: Array) -> Dictionary:
	return {"type": "score", "instructions": instructions, "criteria": levels}


## Asks [member questions] about [param state] (text, or a dictionary that describes the situation)
## and, for models that see, [param images]. Ends in [signal decided]. A decision still under way
## is dropped.
func decide(state: Variant, images: Array = []) -> void:
	if _task:
		_drop()
	_state = state
	_images = images
	_with_model(_start)


func stop() -> void:
	super()
	if _task:
		_drop()
		decided.emit({})


func _drop() -> void:
	_task.finished.disconnect(_on_finished)
	_task.cancel()
	_task = null


func _start() -> void:
	_task = runtime.decide(model, _state, questions, _images)
	_task.finished.connect(_on_finished, CONNECT_ONE_SHOT)


func _on_finished(task: CavTask) -> void:
	_task = null
	if task.is_ok():
		decided.emit(task.answers)
	else:
		_on_failure(task.error_code, task.error_message)


func _on_failure(code: String, message: String) -> void:
	super(code, message)
	decided.emit({})
