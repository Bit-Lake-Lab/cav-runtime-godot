## A guard at a gate. What the player says goes to two models at once: a chat model that answers
## in the guard's voice, streamed into the balloon, and a decision that picks what the guard does.
extends Control

const ACTIONS := {
	"open": "the player said the password, which is heron",
	"wait": "the player has said nothing that matters yet",
	"alarm": "the player threatens the guard or draws a weapon",
}

## Any chat model of the catalog. This one is 400 MB, under Apache-2.0.
@export var model := "qwen2.5-0.5b"

var suspicion := 0.2

@onready var guard: CavChat = $Guard
@onready var brain: CavDecision = $Brain
@onready var balloon: RichTextLabel = %Balloon
@onready var says: LineEdit = %Says
@onready var status: Label = %Status
@onready var gate: ColorRect = %Gate
@onready var lamp: ColorRect = %Lamp


func _ready() -> void:
	guard.model = model
	brain.model = model
	guard.loading.connect(_on_loading)
	guard.loaded.connect(func() -> void: status.text = "")
	guard.failed.connect(func(_code: String, message: String) -> void: status.text = message)
	guard.text_received.connect(func(piece: String) -> void: balloon.text += piece)
	brain.questions = {
		"action": CavDecision.choice("What does the guard do now?", ACTIONS),
		"hostile": CavDecision.yes_no("Is the player hostile?"),
	}
	brain.decided.connect(_on_decided)
	says.text_submitted.connect(_on_says)
	says.grab_focus()
	guard.load_model()


func _on_says(text: String) -> void:
	says.clear()
	balloon.text = ""
	guard.say(text)
	if CavRuntime.can_decide():
		brain.decide({"player_says": text, "place": "the gate at night", "suspicion": suspicion})
	else:
		status.text = "The guard only talks: decisions need CAV Runtime 0.10.0, this is %s" % CavRuntime.get_runtime_version()


func _on_decided(answers: Dictionary) -> void:
	if not answers:
		return
	suspicion = answers.hostile.noul
	var action: String = answers.action.choice
	status.text = "%s (%d %%)" % [action, roundi(answers.action.probabilities[action] * 100)]
	lamp.color = Color.RED if action == "alarm" else Color.GOLD
	create_tween().tween_property(gate, "scale:y", 0.1 if action == "open" else 1.0, 0.8)


func _on_loading(phase: String, done: int, total: int) -> void:
	status.text = "%s %d %%" % [phase, roundi(100.0 * done / total)] if total else phase
