class_name Guard
extends Node2D
## Osric: walks his round with a lantern, and runs after whoever made him angry.

## He has seen the player for long enough.
signal noticed
## He got to the player while chasing.
signal caught

enum Mood { ROUND, CHASE }

const RADIUS := 15.0
const HALF_ANGLE := 0.46
const WALK := 74.0
const RUN := 150.0
const NOTICE_TIME := 0.45

var courtyard: Courtyard
var player: Player
var mood := Mood.ROUND
## From 0 to 100: the more he suspects, the farther his lantern reaches.
var suspicion := 0.0
## Seconds during which he does not stop the player.
var patience := 0.0
var active := false

var _leg := 0
var _path := PackedVector2Array()
var _chase := 0.0
var _repath := 0.0
var _seen := 0.0
var _angle := PI
var _step := 0.0
var _lantern: PointLight2D


func _ready() -> void:
	Courtyard.add_glow(self, Vector2.ZERO, 105, Color(1.0, 0.78, 0.45), 0.7)
	_lantern = PointLight2D.new()
	_lantern.texture = _beam()
	_lantern.shadow_enabled = true
	_lantern.shadow_filter = PointLight2D.SHADOW_FILTER_PCF5
	_lantern.shadow_filter_smooth = 2.0
	_lantern.energy = 1.5
	add_child(_lantern)


func reset() -> void:
	position = Courtyard.ROUND[0]
	mood = Mood.ROUND
	suspicion = 0
	patience = 0
	_leg = 0
	_path.clear()
	_seen = 0
	_angle = PI


## How far he sees.
func reach() -> float:
	return 185 + suspicion * 1.1


func sees(at: Vector2) -> bool:
	var to := at - position
	return to.length() < reach() and absf(angle_difference(_angle, to.angle())) < HALF_ANGLE and Courtyard.in_sight(position, at)


## Runs after the player for [param seconds], after giving [param start] seconds of advantage.
func chase(seconds: float, start: float) -> void:
	mood = Mood.CHASE
	_chase = seconds + start
	patience = start
	_repath = 0


func face(at: Vector2) -> void:
	_angle = (at - position).angle()


func _physics_process(delta: float) -> void:
	if active:
		patience = maxf(patience - delta, 0)
		if mood == Mood.CHASE:
			_run(delta)
		else:
			_walk(delta)
	_lantern.rotation = _angle
	_lantern.texture_scale = reach() / 256
	_lantern.color = Color("ffcb78").lerp(Color("ff5a3c"), 1.0 if mood == Mood.CHASE else suspicion / 130)
	queue_redraw()


func _walk(delta: float) -> void:
	if _path.is_empty():
		_leg = (_leg + 1) % Courtyard.ROUND.size()
		_path = courtyard.way(position, Courtyard.ROUND[_leg])
	_go(WALK, delta)
	if patience > 0 or not sees(player.position):
		_seen = maxf(_seen - delta, 0)
		return
	_seen += delta
	if _seen >= NOTICE_TIME:
		_seen = 0
		noticed.emit()


func _run(delta: float) -> void:
	_chase -= delta
	if _chase <= 0:
		mood = Mood.ROUND
		patience = 2
		_path.clear()
		return
	if patience > 0:
		face(player.position)
		return
	_repath -= delta
	if _repath <= 0:
		_repath = 0.25
		_path = courtyard.way(position, player.position)
		if _path.size() > 1:
			_path.remove_at(0)
	_go(RUN, delta)
	if position.distance_to(player.position) < RADIUS + Player.RADIUS + 6:
		caught.emit()


func _go(speed: float, delta: float) -> void:
	if _path.is_empty():
		return
	var to := _path[0] - position
	if to.length() < 6:
		_path.remove_at(0)
		return
	position = Courtyard.pushed_out(position + to.normalized() * minf(speed * delta, to.length()), RADIUS)
	_angle = rotate_toward(_angle, to.angle(), 4.5 * delta)
	_step += delta * speed * 0.09


# The lantern's light: a wedge that fades, pointing right.
static func _beam() -> ImageTexture:
	var image := Image.create(512, 512, false, Image.FORMAT_RGBA8)
	for y in 512:
		for x in 512:
			var at := Vector2(x - 256, y - 256)
			var far := at.length() / 256
			var side := absf(at.angle()) / HALF_ANGLE
			if far < 1 and side < 1:
				image.set_pixel(x, y, Color(1, 1, 1, (1 - far * far) * smoothstep(1.0, 0.8, side)))
	return ImageTexture.create_from_image(image)


func _draw() -> void:
	draw_circle(Vector2(3, 8), 18, Color(0.03, 0.04, 0.1, 0.45))
	draw_set_transform(Vector2.ZERO, _angle)
	var sway := sin(_step) * 2
	# Boots, tabard, shoulders, helmet, spear and lantern.
	draw_circle(Vector2(4 + sway * 2, -7), 5, Color("3a2a22"))
	draw_circle(Vector2(4 - sway * 2, 7), 5, Color("3a2a22"))
	draw_line(Vector2(-18, 17), Vector2(34, 17), Color("7c5a3a"), 3.5)
	draw_colored_polygon([Vector2(32, 13), Vector2(46, 17), Vector2(32, 21)], Color("d5dced"))
	draw_colored_polygon([Vector2(9, -15), Vector2(12, 0), Vector2(9, 15), Vector2(-9, 17), Vector2(-13, 0), Vector2(-9, -17)], Color("a5343f"))
	draw_circle(Vector2(1, -14), 6, Color("8f98b4"))
	draw_circle(Vector2(1, 14), 6, Color("8f98b4"))
	draw_circle(Vector2.ZERO, 11, Color("7f88a6"))
	draw_circle(Vector2(-1, -1), 8.5, Color("b9c2da"))
	draw_line(Vector2(-11, 0), Vector2(10, 0), Color("d5dced"), 2.5)
	draw_line(Vector2(8, -6), Vector2(8, 6), Color("20243a"), 3)
	draw_line(Vector2(5, -15), Vector2(16, -15), Color("8f98b4"), 4)
	draw_circle(Vector2(19, -15), 6, Color("ffb347"))
	draw_circle(Vector2(19, -15), 3.5, Color("fff3c4"))
	draw_set_transform(Vector2.ZERO)
	if mood == Mood.CHASE or _seen > 0:
		var mark := Color("ff5a3c") if mood == Mood.CHASE else Color("ffd98a")
		draw_rect(Rect2(-3, -48, 6, 15), mark)
		draw_circle(Vector2(0, -27), 3.6, mark)
