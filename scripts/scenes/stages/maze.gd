extends "res://scripts/scenes/scene_stage.gd"

# A new maze every time, always with exactly one way out. He runs it step by
# step. A miss is a dead end, and something lives in there.

const FIELD := Rect2(24, 262, 806, 336)
const FINISH := 2.4

var rooms := Vector2i(6, 3)
var walls := {}
var path := PackedVector2Array()
var lengths := PackedFloat32Array()
var shown := 0.0
var finish_age := 9.0
var built := -1
var grown := 9.0
var short_cut := 9.0
var scare := Vector2.ZERO


static func pictures(_id: String) -> Array:
	return ["scenes/fight", "scenes/poses"]


func setup_world() -> void:
	sheet = "fight"
	add_target("run", FIELD, tap_scene, "Run")


func help_text() -> String:
	return "Every success runs one part of the way. Tap when the needle is on gold to find a short cut and run twice as far. Outside waits a bonus, and right behind it the next, bigger maze."


func target_enabled(_id: String) -> bool:
	return running() and not finale()


func finale() -> bool:
	return finish_age < FINISH


func _grow() -> void:
	built = scene.rounds
	rooms = Vector2i(clampi(6 + floori(built / 2.0), 6, 9), 3 if built < 4 else 4)
	var dice := RandomNumberGenerator.new()
	dice.seed = 77_000 + built * 131
	walls = {}
	for y in rooms.y * 2 + 1:
		for x in rooms.x * 2 + 1: walls[Vector2i(x, y)] = true
	# Dig from room to room until every room is connected.
	var start := Vector2i(0, rooms.y - 1)
	var goal_room := Vector2i(rooms.x - 1, 0)
	var from := {start: start}
	var stack: Array[Vector2i] = [start]
	walls.erase(start * 2 + Vector2i.ONE)
	while not stack.is_empty():
		var room: Vector2i = stack.back()
		var free: Array[Vector2i] = []
		for way: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var next := room + way
			if next.x >= 0 and next.y >= 0 and next.x < rooms.x and next.y < rooms.y and not from.has(next): free.append(next)
		if free.is_empty() or room == goal_room:
			stack.pop_back()
			continue
		var pick := free[dice.randi() % free.size()]
		from[pick] = room
		walls.erase(room + pick + Vector2i.ONE)
		walls.erase(pick * 2 + Vector2i.ONE)
		stack.append(pick)
	walls.erase(Vector2i(0, start.y * 2 + 1))
	walls.erase(Vector2i(rooms.x * 2, goal_room.y * 2 + 1))
	var way := PackedVector2Array([_cell(Vector2i(rooms.x * 2 + 1, goal_room.y * 2 + 1))])
	var room := goal_room
	while room != start:
		way.append(_cell(room * 2 + Vector2i.ONE))
		way.append(_cell(room + (from[room] as Vector2i) + Vector2i.ONE))
		room = from[room]
	way.append(_cell(start * 2 + Vector2i.ONE))
	way.append(_cell(Vector2i(0, start.y * 2 + 1)))
	way.reverse()
	path = way
	lengths = PackedFloat32Array([0.0])
	for index in range(1, path.size()): lengths.append(lengths[index - 1] + path[index].distance_to(path[index - 1]))
	shown = scene.step / scene.need()


func _span() -> Vector2:
	return FIELD.size / Vector2(rooms.x * 2 + 1, rooms.y * 2 + 1)


# Where somebody in this cell stands.
func _cell(cell: Vector2i) -> Vector2:
	var span := _span()
	return FIELD.position + Vector2((cell.x + 0.5) * span.x, (cell.y + 0.92) * span.y)


func _along(ratio: float) -> Vector2:
	var way := clampf(ratio, 0.0, 1.0) * lengths[lengths.size() - 1]
	for index in range(1, path.size()):
		if way <= lengths[index]: return path[index - 1].lerp(path[index], (way - lengths[index - 1]) / maxf(0.001, lengths[index] - lengths[index - 1]))
	return path[path.size() - 1]


func on_event(event: Dictionary) -> void:
	if not event.has("success"): return
	if event.success and event.tapped: short_cut = 0.0
	if not event.success:
		var here := _along(shown)
		scare = here + Vector2(70.0 if here.x < 450.0 else -70.0, -4.0)
	if event.done:
		finish_age = 0.0
		pop_rewards(event.rewards, Vector2(450, 420))


func sync_world() -> void:
	finish_age = 9.0
	short_cut = 9.0
	grown = 9.0
	_grow()


func move_world(delta: float, _active: bool) -> bool:
	var was := finish_age
	finish_age += delta
	grown += delta
	short_cut += delta
	if was < FINISH and finish_age >= FINISH:
		_grow()
		grown = 0.0
	var target := 1.0 if finish_age < FINISH else scene.step / scene.need()
	shown = move_toward(shown, target, delta * maxf(0.16, absf(target - shown) * 2.6))
	return finish_age < FINISH + 0.1 or grown < 1.0 or absf(shown - target) > 0.0005


func draw_world(active: bool) -> void:
	var span := _span()
	var here := _along(shown)
	var ahead := _along(minf(1.0, shown + 0.02))
	var moving := absf(shown - (1.0 if finish_age < FINISH else scene.step / scene.need())) > 0.002
	# The way he came, step by step.
	var steps := floori(shown * lengths[lengths.size() - 1] / 26.0)
	for index in steps:
		var at := _along(index * 26.0 / lengths[lengths.size() - 1])
		draw_circle(at + Vector2(0, -4.0 + (index % 2) * 7.0), 5.0, Color(0.32, 0.18, 0.08, 0.5), true, -1, true)
	var plants := maxi(1, roundi(span.x / 44.0))
	var hero_row := clampi(floori((here.y - FIELD.position.y) / span.y), 0, rooms.y * 2)
	for row in rooms.y * 2 + 1:
		if row == 1: put("exit", Vector2(FIELD.end.x - 26.0, FIELD.position.y + span.y + 2.0), 0.6)
		if row == hero_row and finish_age > 0.7: _draw_hero(here, ahead.x < here.x - 0.5, moving, active)
		for column in rooms.x * 2 + 1:
			if not walls.has(Vector2i(column, row)): continue
			for plant in plants:
				var seed_at := column * 7 + row * 13 + plant * 3
				var at := FIELD.position + Vector2((column + (plant + 0.5) / plants) * span.x, (row + 1.0) * span.y)
				var rise := spring((grown - 0.02 * column) / 0.4) if grown < 1.0 else 1.0
				var near := maxf(0.0, 1.0 - at.distance_to(here) / 70.0) if moving else 0.0
				put("corn1" if seed_at % 2 == 0 else "corn0", at + Vector2(0, 4), (0.72 + (seed_at % 3) * 0.04) * maxf(0.0, rise), sin(clock * 1.4 + seed_at) * 0.03 + sin(clock * 26.0 + seed_at) * 0.12 * near)
	if not hit and hit_age < 1.0:
		var rise := spring(hit_age / 0.3) * (1.0 - smoothstep(0.75, 1.0, hit_age))
		put("scarecrow", scare, 0.5 * rise)
		label("Boo!", Vector2(clampf(scare.x, 80, 820), maxf(286.0, scare.y - 130.0)), 52, Color.WHITE, rise)
	if short_cut < 1.0: label("Short cut!", Vector2(clampf(here.x, 150, 750), maxf(286.0, here.y - 110.0 - short_cut * 30.0)), 48, Color("#a0ff53"), 1.0 - short_cut * short_cut)
	if finish_age < FINISH:
		burst(here - Vector2(0, 50), (finish_age - 0.7) / 0.8, 1.6)
		label("Out!", Vector2(430, 420), 90, Color("#a0ff53"), smoothstep(0.3, 0.6, finish_age) * (1.0 - smoothstep(FINISH - 0.4, FINISH, finish_age)))
	bar(Rect2(172, 190, 688, 54), scene.step / scene.need() if finish_age > FINISH else 1.0, phase() * scene.gain() / scene.need() if active and finish_age > FINISH else 0.0)
	label("Maze %d" % (scene.rounds + (0 if finish_age < FINISH else 1)), Vector2(516, 217), 48)
	gauge(Vector2(98, 222), 40, active and finish_age > FINISH)


func _draw_hero(at: Vector2, left: bool, moving: bool, active: bool) -> void:
	var lost := not hit and hit_age < 0.9
	var out_now := finish_age < FINISH and not moving
	var hop := -absf(sin(clock * 13.0)) * 7.0 if moving else (-absf(sin(clock * 8.0)) * 20.0 if out_now else 0.0)
	shadow(at, 20)
	put("poses/run" if moving else ("poses/cheer" if out_now else ("poses/guard" if lost else "poses/front")), at + Vector2(0, hop), 0.5 if moving else 0.44, 0.0, Color.WHITE, left and moving)
	if active and not moving and not lost and not out_now and fmod(clock, 2.4) < 1.0: label("?", at - Vector2(0, 100), 48)
