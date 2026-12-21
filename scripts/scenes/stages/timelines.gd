extends "res://scripts/scenes/scene_stage.gd"

# One tree in four ages. Cutting an earlier one means the later ones never
# grew. The order is the whole game: the future first, the past last.

const TOP := 188.0
const TALL := 408.0
const SKIES := [["#8fd0a0", "#e4f3bf"], ["#7cc3ea", "#e2f5f0"], ["#5c78b8", "#d7a7d4"], ["#1c1746", "#5a3a92"]]
const GROUNDS := ["#7fae4c", "#93c561", "#7b8794", "#6d55a4"]
const WAIT := 1.9

var wood := []
var felled := -1
var fell_age := 9.0
var vanished := []
var hero_x := 0.0


static func pictures(_id: String) -> Array:
	return ["scenes/wood", "woodcutting/groves/trees", "woodcutting/groves/chop-grounded"]


func setup_world() -> void:
	sheet = "wood"
	for index in 4:
		add_target("time%d" % index, _panel(index), tap_scene.bind(index), str(scene.rules.timelines[index].name))


func help_text() -> String:
	return "Tap an age to chop its tree. Later trees pay more. Careful: cut a tree in the past and it never grows up, so every later one vanishes without paying. Start with the far future."


func target_enabled(id: String) -> bool:
	var index := int(id.trim_prefix("time"))
	return fell_age > WAIT and index < scene.trees.size() and float(scene.trees[index]) > 0.0


# Four ages side by side, as wide as the card.
func _panel(index: int) -> Rect2:
	var wide := (east() - west() - 18.0) / 4.0
	return Rect2(west() + 13.0 + index * wide, TOP, wide - 8.0, TALL)


func layout_world() -> void:
	for index in 4: move_target("time%d" % index, _panel(index))
	hero_x = _hero_goal()


func _hero_goal() -> float:
	return _panel(maxi(0, scene.timeline())).get_center().x - 57.5


func on_event(event: Dictionary) -> void:
	if not event.get("success", false): return
	if event.has("felled"):
		felled = event.felled
		vanished = event.paradox
		fell_age = 0.0
		pop_rewards(event.rewards, Vector2(clampf(_panel(felled).get_center().x, 170, 730), 340))
	elif fell_age > WAIT: wood = scene.trees.duplicate()


func sync_world() -> void:
	wood = scene.trees.duplicate()
	fell_age = 9.0
	felled = -1
	vanished = []
	hero_x = _hero_goal()


func move_world(delta: float, active: bool) -> bool:
	var was := fell_age
	fell_age += delta
	if was < WAIT and fell_age >= WAIT:
		wood = scene.trees.duplicate()
		felled = -1
		vanished = []
	if fell_age > WAIT: hero_x = lerpf(hero_x, _hero_goal(), 1.0 - exp(-delta * 8.0))
	return fell_age < WAIT + 0.6 or (active and absf(hero_x - _hero_goal()) > 0.5)


func draw_world(active: bool) -> void:
	fill_face(Color("#3a3357"), Color("#241f3a"))
	for index in 4: _draw_age(index, active)
	worker("chop", Vector2(hero_x, TOP + TALL - 22.0), 178.0)


func _draw_age(index: int, active: bool) -> void:
	var rect := _panel(index)
	var chosen := scene.timeline() == index and fell_age > WAIT
	draw_rect(rect.grow(7 if chosen else 4), GOLD if chosen and active else INK)
	var steps := 9
	for band in steps:
		var tone := Color(SKIES[index][0]).lerp(Color(SKIES[index][1]), band / float(steps - 1))
		draw_rect(Rect2(rect.position + Vector2(0, band * rect.size.y / steps), Vector2(rect.size.x, rect.size.y / steps + 1)), tone)
	var ground := rect.end.y - 58.0
	var middle := rect.get_center().x + 20.0
	if index == 3:
		for dot in 14: draw_circle(rect.position + Vector2(fmod(dot * 61.0, rect.size.x - 11.0) + 6, (dot * 47) % 230 + 8), 2.0 + dot % 2, Color(1, 1, 0.85, 0.5 + 0.5 * sin(clock * 2.0 + dot)), true, -1, true)
	if index == 2:
		var towers := floori((rect.size.x + 4.0) / 52.0)
		var step := (rect.size.x - 3.0) / towers
		for tower in towers:
			var high := 84.0 + (tower * 53) % 90
			draw_rect(Rect2(rect.position.x + 4 + tower * step, ground - high, step - 8.0, high), Color("#4a5a94"))
			for light in 4: draw_rect(Rect2(rect.position.x + 14 + tower * step, ground - high + 12 + light * 20, 9, 11), Color("#ffe08a", 0.8))
	draw_rect(Rect2(rect.position.x, ground, rect.size.x, 58), Color(GROUNDS[index]))
	draw_line(Vector2(rect.position.x, ground), Vector2(rect.end.x, ground), INK, 6)
	if index == 0: put("dino", Vector2(rect.position.x + 66, ground + 2 - absf(sin(clock * 1.1)) * 4.0), 0.56)
	var standing: bool = index < wood.size() and float(wood[index]) > 0.0
	var tall: float = [150.0, 200.0, 204.0, 204.0][index]
	var foot := Vector2(middle, ground + 26)
	if index == felled and fell_age < WAIT:
		var t := clampf((fell_age - 0.1) / 0.7, 0.0, 1.0)
		_draw_tree(index, foot, tall, Color(1, 1, 1, 1.0 - smoothstep(0.8, 1.4, fell_age)), t * t * 1.45)
		burst(foot + Vector2(40, -40), (fell_age - 0.75) / 0.7, 1.2)
	elif vanished.has(index) and fell_age < WAIT:
		# It never grew, so it was never there.
		var t := clampf((fell_age - 0.7) / 0.8, 0.0, 1.0)
		var blink := 1.0 if t <= 0.0 else (1.0 - t) * (0.4 + 0.6 * absf(sin(t * 26.0)))
		_draw_tree(index, foot, tall * (1.0 - 0.5 * t), Color(1, 1, 1, blink), 0.0)
		if t > 0.2: label("Gone!", Vector2(rect.get_center().x, rect.position.y + 190), 48, Color("#ff8f7a"), sin(minf(1.0, t) * PI))
	elif standing:
		var grow := spring((fell_age - WAIT) / 0.45) if fell_age < WAIT + 0.45 else 1.0
		var shake := sin(hit_age * 50.0) * 0.03 * maxf(0.0, 1.0 - hit_age / 0.3) if chosen and hit else sin(clock + index) * 0.008
		_draw_tree(index, foot, tall * grow, Color.WHITE, shake)
	label(str(scene.rules.timelines[index].name), Vector2(rect.get_center().x, rect.position.y + 34), 48)
	if standing and fell_age > WAIT:
		var full := float(scene.rules.timelines[index].wood)
		bar(Rect2(rect.position.x + 14, rect.position.y + 66, rect.size.x - 28, 34), 1.0 - float(wood[index]) / full, phase() * scene.gain() / full if chosen and active else 0.0)


func _draw_tree(index: int, foot: Vector2, tall: float, tint: Color, angle: float) -> void:
	match index:
		0: put("sapling", foot, tall / 130.0, angle, tint)
		1: grove(2, foot, tall, tint, angle)
		2: put("robotree", foot, tall / 280.0, angle, tint)
		_: put("startree", foot, tall / 248.0, angle, tint)
