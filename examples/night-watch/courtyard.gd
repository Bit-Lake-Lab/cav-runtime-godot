class_name Courtyard
extends Node2D
## The place: what blocks the way and the sight, where things are, and how it looks.

const SIZE := Vector2(1280, 720)
const CELL := 20
const START := Vector2(90, 640)
const GATE := Rect2(1214, 330, 40, 110)
const FOUNTAIN := Vector2(655, 405)
const SHARDS: Array[Vector2] = [Vector2(335, 150), Vector2(915, 170), Vector2(1125, 625)]
const ROUND: Array[Vector2] = [Vector2(1140, 385), Vector2(900, 440), Vector2(700, 270), Vector2(340, 250), Vector2(180, 420), Vector2(500, 500), Vector2(860, 650), Vector2(1100, 560)]
const HEDGES: Array[Rect2] = [
	Rect2(210, 190, 60, 200), Rect2(400, 130, 250, 54), Rect2(400, 290, 54, 170), Rect2(790, 130, 58, 230),
	Rect2(970, 230, 170, 54), Rect2(180, 520, 220, 54), Rect2(560, 570, 230, 50), Rect2(960, 470, 54, 150),
]

## Everything solid: the walls, the hedges and the fountain.
static var solids: Array[Rect2] = _solids()

var grid := AStarGrid2D.new()
var taken: Array[bool] = [false, false, false]
var gate_open := 0.0

var _lights: Array[PointLight2D] = []
var _time := 0.0
var _live := Node2D.new()


static func _solids() -> Array[Rect2]:
	var all: Array[Rect2] = [
		Rect2(0, 0, 1280, 96), Rect2(0, 690, 1280, 30), Rect2(0, 0, 36, 720),
		Rect2(1214, 0, 66, GATE.position.y), Rect2(1214, GATE.end.y, 66, 720 - GATE.end.y),
		Rect2(FOUNTAIN - Vector2(52, 52), Vector2(104, 104)),
	]
	all.append_array(HEDGES)
	return all


## The nearest place to [param at] where a circle fits.
static func pushed_out(at: Vector2, radius: float) -> Vector2:
	for solid in solids:
		var nearest := at.clamp(solid.position, solid.end)
		var away := at - nearest
		if nearest == at: # inside: out by the closest side
			var sides := [at.x - solid.position.x, solid.end.x - at.x, at.y - solid.position.y, solid.end.y - at.y]
			var side: int = sides.find(sides.min())
			at = [Vector2(solid.position.x - radius, at.y), Vector2(solid.end.x + radius, at.y), Vector2(at.x, solid.position.y - radius), Vector2(at.x, solid.end.y + radius)][side]
		elif away.length() < radius:
			at = nearest + away.normalized() * radius
	return at


## True if nothing stands between two points.
static func in_sight(from: Vector2, to: Vector2) -> bool:
	for solid in solids:
		var corners := [solid.position, Vector2(solid.end.x, solid.position.y), solid.end, Vector2(solid.position.x, solid.end.y)]
		if solid.has_point(to):
			return false
		for i in 4:
			if Geometry2D.segment_intersects_segment(from, to, corners[i], corners[(i + 1) % 4]) != null:
				return false
	return true


func _init() -> void:
	grid.region = Rect2i(0, 0, int(SIZE.x) / CELL, int(SIZE.y) / CELL)
	grid.cell_size = Vector2(CELL, CELL)
	grid.offset = grid.cell_size / 2
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	for x in grid.region.size.x:
		for y in grid.region.size.y:
			var at := grid.get_point_position(Vector2i(x, y))
			grid.set_point_solid(Vector2i(x, y), solids.any(func(solid: Rect2) -> bool: return solid.grow(17).has_point(at)))


func _ready() -> void:
	add_child(_live)
	_live.draw.connect(_draw_live)
	for solid in solids:
		var occluder := LightOccluder2D.new()
		occluder.occluder = OccluderPolygon2D.new()
		# A little smaller than what is drawn, so that its near edge is lit.
		var r := solid.grow(-9)
		occluder.occluder.polygon = [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
		add_child(occluder)
	for at in SHARDS:
		_lights.append(add_glow(self, at, 130, Color(0.45, 0.8, 1.0), 1.1))
	for at: Vector2 in [Vector2(1196, 312), Vector2(1196, 458), Vector2(150, 112), Vector2(715, 112)]:
		add_glow(self, at, 170, Color(1.0, 0.7, 0.35), 0.9)
	add_glow(self, FOUNTAIN, 150, Color(0.5, 0.65, 1.0), 0.5)


## A round light on [param parent].
static func add_glow(parent: Node, at: Vector2, radius: float, color: Color, energy: float) -> PointLight2D:
	var light := PointLight2D.new()
	var texture := GradientTexture2D.new()
	texture.gradient = Gradient.new()
	texture.gradient.colors = [Color.WHITE, Color(1, 1, 1, 0.35), Color(1, 1, 1, 0)]
	texture.gradient.offsets = [0.0, 0.4, 1.0]
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 256
	texture.height = 256
	light.texture = texture
	light.texture_scale = radius / 128
	light.position = at
	light.color = color
	light.energy = energy
	parent.add_child(light)
	return light


## The path between two points, around what is solid.
func way(from: Vector2, to: Vector2) -> PackedVector2Array:
	return grid.get_point_path(_free_cell(from), _free_cell(to))


func reset() -> void:
	taken = [false, false, false]
	gate_open = 0.0
	for light in _lights:
		light.visible = true


## Picks up a shard within reach. True if there was one.
func take_shard(near: Vector2) -> bool:
	for i in SHARDS.size():
		if not taken[i] and near.distance_to(SHARDS[i]) < 30:
			taken[i] = true
			_lights[i].visible = false
			return true
	return false


func _free_cell(at: Vector2) -> Vector2i:
	var cell := Vector2i(at / CELL).clamp(Vector2i.ZERO, grid.region.size - Vector2i.ONE)
	if not grid.is_point_solid(cell):
		return cell
	var best := cell
	var distance := INF
	for x in range(maxi(cell.x - 3, 0), mini(cell.x + 4, grid.region.size.x)):
		for y in range(maxi(cell.y - 3, 0), mini(cell.y + 4, grid.region.size.y)):
			var there := Vector2i(x, y)
			if not grid.is_point_solid(there) and grid.get_point_position(there).distance_to(at) < distance:
				best = there
				distance = grid.get_point_position(there).distance_to(at)
	return best


func _process(delta: float) -> void:
	_time += delta
	for i in _lights.size():
		_lights[i].energy = 1.0 + 0.25 * sin(_time * 2.4 + i * 2)
	_live.queue_redraw()


func _draw() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 7
	draw_rect(Rect2(Vector2.ZERO, SIZE), Color("4a5068"))
	# Cobblestones, in rows laid like bricks.
	var y := 90.0
	var row := 0
	while y < 700:
		var x := 30.0 - (row % 2) * 17
		while x < 1220:
			var wide := random.randf_range(27, 37)
			var tone := random.randf_range(-0.045, 0.045)
			_stone(Rect2(x, y, wide - 3, 19), Color(0.41 + tone, 0.44 + tone, 0.54 + tone))
			x += wide
		y += 22
		row += 1
	# Moss between them.
	for i in 90:
		var at := Vector2(random.randf_range(40, 1210), random.randf_range(100, 690))
		draw_circle(at, random.randf_range(3, 9), Color(0.30, 0.47, 0.36, 0.35))
	_draw_walls(random)
	for hedge in HEDGES:
		_draw_hedge(hedge, random)
	_draw_fountain()


func _stone(r: Rect2, color: Color) -> void:
	draw_rect(Rect2(r.position + Vector2(0, 2), r.size), Color(0.2, 0.22, 0.31))
	draw_rect(r, color)
	draw_line(r.position, Vector2(r.end.x, r.position.y), color.lightened(0.14), 1.5)


func _draw_walls(random: RandomNumberGenerator) -> void:
	for wall: Rect2 in [solids[0], solids[1], solids[2], solids[3], solids[4]]:
		draw_rect(Rect2(wall.position, wall.size + Vector2(0, 12)), Color(0.07, 0.08, 0.15, 0.45))
	for wall: Rect2 in [solids[2], solids[3], solids[4], solids[1], solids[0]]:
		draw_rect(wall, Color("5d6480"))
		var y := wall.position.y
		var row := 0
		while y < wall.end.y:
			var x := wall.position.x - (row % 2) * 24
			while x < wall.end.x:
				var brick := Rect2(x + 1, y + 1, 46, 22).intersection(wall)
				if brick.has_area():
					var tone := random.randf_range(-0.03, 0.03)
					draw_rect(brick, Color(0.41 + tone, 0.45 + tone, 0.58 + tone))
				x += 48
			y += 24
			row += 1
	# Battlements along the top wall.
	draw_rect(Rect2(0, 84, 1280, 12), Color("757d9c"))
	for x in range(8, 1270, 44):
		draw_rect(Rect2(x, 62, 26, 24), Color("757d9c"))
		draw_rect(Rect2(x, 62, 26, 4), Color("949cbb"))
	for x: int in [150, 715]:
		_draw_torch(Vector2(x, 104))
	_draw_torch(Vector2(1204, 312))
	_draw_torch(Vector2(1204, 458))


func _draw_torch(at: Vector2) -> void:
	draw_rect(Rect2(at + Vector2(-3, 0), Vector2(6, 16)), Color("4b3324"))
	draw_circle(at + Vector2(0, -3), 8, Color("ff9b3d"))
	draw_circle(at + Vector2(0, -2), 4.5, Color("ffe9a8"))


func _draw_hedge(r: Rect2, random: RandomNumberGenerator) -> void:
	draw_rect(Rect2(r.position + Vector2(5, 9), r.size), Color(0.05, 0.07, 0.13, 0.5))
	draw_rect(r.grow(-6), Color("1f4a3a"))
	for shade: Array in [[Color("245844"), 0.0, 13.0], [Color("2f6d50"), -3.0, 10.0], [Color("438a62"), -6.0, 6.0]]:
		for i in int(r.get_area() / 190):
			var at := Vector2(random.randf_range(r.position.x + 8, r.end.x - 8), random.randf_range(r.position.y + 8, r.end.y - 8))
			draw_circle(at + Vector2(0, shade[1]), random.randf_range(0.6, 1.0) * shade[2], Color(shade[0], 0.85))
	for i in int(r.get_area() / 2600):
		var at := Vector2(random.randf_range(r.position.x + 10, r.end.x - 10), random.randf_range(r.position.y + 8, r.end.y - 14))
		for petal in 5:
			draw_circle(at + Vector2.from_angle(petal * TAU / 5) * 3.2, 2.4, Color("e58fa8"))
		draw_circle(at, 2, Color("ffe3a1"))


func _draw_fountain() -> void:
	draw_circle(FOUNTAIN + Vector2(4, 9), 58, Color(0.05, 0.07, 0.13, 0.5))
	draw_circle(FOUNTAIN, 57, Color("7f88a8"))
	draw_circle(FOUNTAIN + Vector2(0, -2), 54, Color("a4adca"))
	draw_circle(FOUNTAIN, 45, Color("28507f"))


# What moves: the water, the shards and the gate.
func _draw_live() -> void:
	for i in 3:
		var ring := fmod(_time * 14 + i * 15, 45)
		_live.draw_arc(FOUNTAIN, ring, 0, TAU, 40, Color(0.65, 0.85, 1.0, 0.5 * (1 - ring / 45)), 2, true)
	_live.draw_circle(FOUNTAIN, 13, Color("a4adca"))
	_live.draw_circle(FOUNTAIN, 8, Color("d9ecff"))
	for i in 8:
		var fall := fmod(_time * 0.9 + i * 0.37, 1.0)
		_live.draw_circle(FOUNTAIN + Vector2.from_angle(i * TAU / 8) * (9 + 24 * fall), 2.6 * (1 - fall) + 0.6, Color(0.85, 0.95, 1.0, 0.9))
	for i in SHARDS.size():
		if not taken[i]:
			var at := SHARDS[i] + Vector2(0, 4 * sin(_time * 2.2 + i))
			_live.draw_circle(SHARDS[i] + Vector2(0, 19), 9, Color(0.05, 0.07, 0.13, 0.35))
			draw_shard(_live, at, 1.0)
	_draw_gate()


## A moon shard, also drawn by the HUD.
static func draw_shard(on: CanvasItem, at: Vector2, size: float, lit := true) -> void:
	var tones := [Color("e9f8ff"), Color("9fd8ff"), Color("5fa9e6")] if lit else [Color("49506c"), Color("3d445e"), Color("333951")]
	var top := at + Vector2(0, -17) * size
	var low := at + Vector2(0, 17) * size
	var left := at + Vector2(-10, -3) * size
	var right := at + Vector2(10, -3) * size
	var middle := at + Vector2(-2, 1) * size
	on.draw_colored_polygon([top, middle, left], tones[0])
	on.draw_colored_polygon([top, right, middle], tones[1])
	on.draw_colored_polygon([left, middle, low], tones[1])
	on.draw_colored_polygon([middle, right, low], tones[2])


func _draw_gate() -> void:
	var r := GATE.grow_individual(0, 0, 26, 0)
	_live.draw_rect(r, Color("12162a"))
	# The road outside, seen once the bars are up.
	_live.draw_rect(Rect2(r.position + Vector2(0, 8), r.size - Vector2(0, 16)), Color(0.55, 0.62, 0.85, 0.8 * gate_open))
	var length := r.size.y * (1 - gate_open)
	if length > 2:
		for x in range(6, int(r.size.x), 12):
			_live.draw_line(r.position + Vector2(x, 0), r.position + Vector2(x, length), Color("9aa2bd"), 4)
		for y in range(12, int(length), 24):
			_live.draw_line(r.position + Vector2(0, y), r.position + Vector2(r.size.x, y), Color("7d86a3"), 4)
	_live.draw_rect(Rect2(r.position + Vector2(-6, -10), Vector2(r.size.x + 6, 12)), Color("b7a179"))
	_live.draw_rect(Rect2(Vector2(r.position.x - 6, r.end.y - 2), Vector2(r.size.x + 6, 12)), Color("b7a179"))
