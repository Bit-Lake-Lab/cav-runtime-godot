class_name Minds
extends Node
## The guard's two models, and what he does without them.
##
## Judgement (a [CavDecision]) reads what the player typed and gives probabilities; the game turns
## those into what happens. Voice (a [CavChat]) is then told what was decided and says it in the
## guard's words. So the plot never depends on the text a small model happens to write.

## A model's state changed: see [member status].
signal changed

## What the guard may do. See [method action_of].
const LET_GO := "let_go"
const WATCH := "watch"
const ALARM := "alarm"

const QUESTION := "Halt! What brings you to the castle at this hour?"

## How the guard speaks, by example: small models copy better than they obey.
const MANNERS := [
	["I came to fix the fountain.", LET_GO, "The fountain? About time! Go on, and mind the wet stones."],
	["I don't remember why I am here.", WATCH, "Hm. Odd thing to forget. I'll be watching you."],
	["Shut up, old fool.", ALARM, "Old fool, am I? Guards! Seize this rat!"],
	["I bring a cake for the cook.", LET_GO, "Smells good, that cake. The kitchen is on the left. Off you go."],
	["Nothing. Nobody. Forget it.", WATCH, "Nobody, eh? I have good eyes, nobody. Remember that."],
]
const DECIDED := {
	LET_GO: "You believe it. Let the stranger go.",
	WATCH: "You have doubts. Say that you will keep an eye on the stranger.",
	ALARM: "You are angry. Call the other guards.",
}
const CANNED := {
	LET_GO: ["Fair enough. Off you go, then.", "Hm. That sounds right. Move along."],
	WATCH: ["Is that so? I'll be watching you.", "I don't like that answer. Mind your step."],
	ALARM: ["How dare you! Guards! To me!", "That does it. Seize this scoundrel!"],
}

## By model ("judgement", "voice"): [code]state[/code] ("absent", "loading", "ready" or "failed"),
## [code]phase[/code], [code]done[/code] and [code]total[/code] while it loads, [code]error[/code].
var status := {
	"judgement": {"state": "absent"},
	"voice": {"state": "absent"},
}

@onready var voice: CavChat = $Voice
@onready var judgement: CavDecision = $Judgement


func _ready() -> void:
	judgement.questions = {
		"answer": CavDecision.choice("What is the stranger's answer?", {
			"explains": "an explanation: work, an errand, something lost, an invitation",
			"evades": "evasive or nonsense",
		}),
		"rude": CavDecision.yes_no("Is the stranger insulting or threatening the guard?"),
	}
	_follow("judgement", judgement)
	_follow("voice", voice)
	for manner: Array in MANNERS:
		voice.messages.append({"role": "user", "content": _told(manner[0], manner[1])})
		voice.messages.append({"role": "assistant", "content": manner[2]})


## Loads the models if this machine already has them; a download waits for the player's word.
func load_installed() -> void:
	var task := CavRuntime.shared().list_installed()
	await task.finished
	if not task.is_ok():
		_failed("judgement", task.error_code, task.error_message)
		_failed("voice", task.error_code, task.error_message)
		return
	var here: Array = task.result.models.map(func(m: Dictionary) -> String: return m.id if m.id else m.name)
	if judgement.model in here and voice.model in here:
		load_models()


## Downloads the models this machine lacks, and loads them. Again after a failure.
func load_models() -> void:
	for of: String in ["judgement", "voice"]:
		if status[of].state in ["absent", "failed"]:
			var node: CavModel = judgement if of == "judgement" else voice
			status[of] = {"state": "loading", "phase": "waiting", "done": 0, "total": 0}
			node.load_model()
	changed.emit()


func is_ready(of: String) -> bool:
	return status[of].state == "ready"


## What the guard makes of an answer: the probability that it [code]explains[/code] and that it
## [code]evades[/code], how [code]rude[/code] it is, all from 0 to 1, and who judged.
func judge(answer: String) -> Dictionary:
	if is_ready("judgement"):
		var from := Time.get_ticks_msec()
		judgement.decide({"guard": QUESTION, "stranger": answer})
		var answers: Dictionary = await judgement.decided
		if answers:
			return {
				"explains": answers.answer.probabilities.explains,
				"evades": answers.answer.probabilities.evades,
				"rude": answers.rude.noul,
				"by": "%s, in %d ms" % [judgement.model, Time.get_ticks_msec() - from],
			}
	return judge_by_rules(answer)


## Says it as the guard, giving [param heard] each piece as it comes. Returns the whole text.
func speak(answer: String, action: String, heard: Callable) -> String:
	if is_ready("voice"):
		# Each talk starts from the examples alone.
		voice.messages.resize(MANNERS.size() * 2)
		voice.text_received.connect(heard)
		voice.say(_told(answer, action))
		var text: String = await voice.replied
		voice.text_received.disconnect(heard)
		if text:
			return text
	var line: String = CANNED[action].pick_random()
	for word in line.split(" "):
		heard.call(word + " ")
		await get_tree().create_timer(0.06).timeout
	return line


## What the guard does after a verdict of [method judge].
static func action_of(verdict: Dictionary) -> String:
	if verdict.rude >= 0.5:
		return ALARM
	return LET_GO if verdict.explains >= verdict.evades else WATCH


## The guard without a model: he looks for a few words.
static func judge_by_rules(answer: String) -> Dictionary:
	var words := answer.to_lower()
	var has := func(list: Array) -> bool:
		return list.any(func(word: String) -> bool: return word in words)
	var rude: bool = has.call(["fool", "idiot", "stupid", "ugly", "tin head", "bucket", "shut up", "kill", "hurt", "stole", "steal", "out of my way"])
	var explains: bool = words.split(" ", false).size() >= 5 and has.call(["i am the", "i'm the", "sent me", "i lost", "looking for", "i bring", "came to", "here to", "for the", "home", "queen", "captain", "work"])
	return {
		"explains": 0.8 if explains else 0.2,
		"evades": 0.2 if explains else 0.8,
		"rude": 0.9 if rude else 0.1,
		"by": "simple rules (no model)",
	}


func _told(answer: String, action: String) -> String:
	return "Stranger: \"%s\"\n%s" % [answer, DECIDED[action]]


func _follow(of: String, node: CavModel) -> void:
	node.loading.connect(func(phase: String, done: int, total: int) -> void:
		status[of] = {"state": "loading", "phase": phase, "done": done, "total": total}
		changed.emit())
	node.loaded.connect(func() -> void:
		status[of] = {"state": "ready"}
		changed.emit())
	node.failed.connect(func(code: String, message: String) -> void: _failed(of, code, message))


func _failed(of: String, code: String, message: String) -> void:
	var why := message
	if code == "MESH-E-UNAVAILABLE" or "UNREACHABLE" in message:
		why = "The model cannot be downloaded. Check the connection and try again."
	elif code == "MESH-E-NO-SPACE":
		why = "There is not enough space on the disk."
	elif code == "MESH-E-NO-RUNTIME":
		why = "The CAV Runtime has no version for this computer."
	push_warning("%s: %s (%s)" % [of, message, code])
	# A call that failed leaves the model as it was.
	if status[of].state != "ready":
		status[of] = {"state": "failed", "error": why}
	changed.emit()
