class_name Player
extends Node2D
## The moon thief: a hooded cloak that follows the keys.

const RADIUS := 14.0
const SPEED := 165.0

## Moves this way instead of by the keys, if not null.
var steer: Variant = null
var active := false

var _facing := Vector2.RIGHT
var _step := 0.0


func _ready() -> void:
	Courtyard.add_glow(self, Vector2.ZERO, 120, Color(0.62, 0.7, 1.0), 0.55)


func reset() -> void:
	position = Courtyard.START
	_facing = Vector2.RIGHT


func _physics_process(delta: float) -> void:
	var way := Vector2.ZERO
	if active:
		way = steer if steer != null else _keys()
	if way:
		_facing = _facing.slerp(way.normalized(), 1 - exp(-14 * delta)) if absf(_facing.angle_to(way)) < 3 else way.normalized()
		_step += delta * 11
		position = Courtyard.pushed_out(position + way.limit_length() * SPEED * delta, RADIUS)
	queue_redraw()


static func _keys() -> Vector2:
	var way := Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	return (way + Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")).limit_length()


func _draw() -> void:
	var bob := sin(_step) * 1.6
	draw_circle(Vector2(3, 8), 16, Color(0.03, 0.04, 0.1, 0.45))
	draw_set_transform(Vector2.ZERO, _facing.angle())
	draw_colored_polygon([Vector2(9, -13), Vector2(14, 0), Vector2(9, 13), Vector2(-9, 15), Vector2(-20 - bob, 7), Vector2(-15, 0), Vector2(-20 + bob, -7), Vector2(-9, -15)], Color("6b3f8f"))
	draw_colored_polygon([Vector2(7, -9), Vector2(10, 0), Vector2(7, 9), Vector2(-8, 11), Vector2(-14 - bob, 4), Vector2(-14 + bob, -4), Vector2(-8, -11)], Color("8a55b5"))
	draw_circle(Vector2(1, 0), 9.5, Color("5a3379"))
	draw_colored_polygon([Vector2(4, -7), Vector2(12, 0), Vector2(4, 7)], Color("5a3379"))
	draw_circle(Vector2(5, 0), 5.5, Color("1a1030"))
	draw_circle(Vector2(7, -2.4), 1.5, Color("ffe9a8"))
	draw_circle(Vector2(7, 2.4), 1.5, Color("ffe9a8"))
	draw_set_transform(Vector2.ZERO)
