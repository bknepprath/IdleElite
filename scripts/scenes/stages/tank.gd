extends "res://scripts/scenes/scene_stage.gd"

# An aquarium that fills up. Whatever comes out of the hole in the floor moves
# in, gets a name and swims around for good.

const HOLE := Vector2(318, 588)
const POOL := Rect2(462, 330, 386, 206)
const FLIGHT := 1.0
const SHOW := 2.6
# Those who would rather walk.
const WALKERS := [1, 2, 7, 9, 22, 23]

var show_age := 9.0
var show_fish := -1
var show_new := false
var known := []


static func pictures(_id: String) -> Array:
	return ["scenes/fishing", "barriers/workers/rod", "scenes/poses"]


func setup_world() -> void:
	sheet = "fishing"


func help_text() -> String:
	return "Every success reels in a bit more line. Whatever you catch moves into the tank and gets a name. Every new kind adds XP for good. There are %d kinds, and the hole in the floor has all of them." % scene.rules.names.size()


func _count() -> void:
	known = []
	for index in scene.rules.names.size():
		if scene.found.has(str(index)): known.append(index)


func on_event(event: Dictionary) -> void:
	if not event.has("success") or not event.done: return
	show_fish = int(event.get("find", -1))
	show_new = event.get("new", false)
	show_age = 0.0
	pop_rewards(event.rewards, Vector2(196, 330))


func sync_world() -> void:
	show_age = 9.0
	_count()


func move_world(delta: float, _active: bool) -> bool:
	var was := show_age
	show_age += delta
	if was < FLIGHT and show_age >= FLIGHT or show_age >= FLIGHT and known.size() != scene.species(): _count()
	# Fish never stop swimming.
	return true


func draw_world(active: bool) -> void:
	for index: int in known: _draw_fish(index)
	# Glass and rim in front of everybody.
	draw_colored_polygon(PackedVector2Array([Vector2(486, 318), Vector2(520, 318), Vector2(476, 480), Vector2(462, 480), Vector2(462, 400)]), Color(1, 1, 1, 0.20))
	draw_colored_polygon(PackedVector2Array([Vector2(536, 318), Vector2(550, 318), Vector2(490, 540), Vector2(476, 540)]), Color(1, 1, 1, 0.16))
	put("hole", HOLE + Vector2(0, 24), 0.86)
	var foot := Vector2(112, 592)
	var landed := show_age < 1.4
	if landed: pose("cheer", foot + Vector2(10, -absf(sin(show_age * 8.0)) * 14.0), 0.88)
	else:
		worker("rod", foot, 246.0)
		var bite := maxf(0.0, 1.0 - hit_age / 0.4) if hit else 0.0
		var tip := rod_tip(foot, 246.0)
		var dip := HOLE + Vector2(sin(clock * 2.0) * 4.0 * (3.0 if active else 1.0), -4)
		var middle := tip.lerp(dip, 0.5) + Vector2(16.0 * (1.0 - bite), 8)
		for pass_index in 2: draw_polyline(PackedVector2Array([tip, middle, dip]), INK if pass_index == 0 else Color.WHITE, 8.0 if pass_index == 0 else 3.5, true)
		var ring := fmod(clock * 1.1, 1.0)
		draw_set_transform(origin + (HOLE + Vector2(0, -2)) * unit, 0.0, Vector2(1.0, 0.3) * unit)
		draw_arc(Vector2.ZERO, 16.0 + ring * 38.0, 0.0, TAU, 32, Color(1, 1, 1, 0.8 * (1.0 - ring)), 6.0, true)
		reset()
		if bite > 0.0: put("splash", HOLE, 0.62 * (0.6 + 0.4 * bite), 0.0, Color(1, 1, 1, bite))
	_draw_catch()
	var total: int = scene.rules.names.size()
	goal(216, "All %d kinds" % total if known.size() >= total else "%d of %d kinds" % [known.size(), total])


func _draw_fish(index: int) -> void:
	var name := "fish%02d" % index
	var crowd := clampf(1.0 - known.size() * 0.012, 0.72, 1.0)
	var zoom := 0.62 * crowd
	var span := art_size(name) * zoom
	var pace := 0.16 + (index * 37 % 11) * 0.018
	var turn := clock * pace + index * 1.37
	# Out to one side, a turn, and back again.
	var way := asin(sin(turn)) / (PI * 0.5)
	var right := cos(turn) > 0.0
	var room := POOL.size.x * 0.5 - span.x * 0.5
	var at := Vector2(POOL.get_center().x + way * room, 0)
	if index in WALKERS:
		at.y = POOL.end.y - span.y * 0.5 + 6.0 + (index % 3) * 4.0 - absf(sin(clock * 3.0 + index)) * 3.0
	else:
		var lane := (index * 5 % 9) / 8.0
		at.y = lerpf(POOL.position.y + span.y * 0.5, POOL.end.y - 62.0, lane) + sin(clock * 1.3 + index) * 7.0
	put(name, at, zoom, sin(clock * 2.0 + index) * 0.05, Color.WHITE, right and not index in WALKERS)


func _draw_catch() -> void:
	if show_fish < 0 or show_age > SHOW: return
	var t := clampf(show_age / FLIGHT, 0.0, 1.0)
	var top := Vector2(POOL.get_center().x, 300)
	if t < 1.0:
		var at := HOLE.lerp(top, t) - Vector2(0, sin(t * PI) * 250.0)
		put("fish%02d" % show_fish, at, 1.25 - 0.45 * t, t * TAU)
		if t < 0.4: put("splash", HOLE, 0.9 * out(t / 0.3), 0.0, Color(1, 1, 1, 1.0 - t / 0.4))
	else:
		var ring := clampf((show_age - FLIGHT) / 0.5, 0.0, 1.0)
		if ring < 1.0: put("splash", top + Vector2(0, 26), 0.8 + 0.5 * ring, 0.0, Color(1, 1, 1, 1.0 - ring))
	var alpha := clampf((show_age - 0.25) * 5.0, 0.0, 1.0) * clampf((SHOW - show_age) * 4.0, 0.0, 1.0)
	var text := str(scene.rules.names[show_fish]) if show_fish < scene.rules.names.size() else ""
	var half := text_width(text, 52) * 0.5
	label(text, Vector2(clampf(654.0, half + 16.0, 884.0 - half), 432), 52, GOLD if show_new else Color.WHITE, alpha)
	if show_new: label("New!", Vector2(654, 374), 52, Color("#a0ff53"), alpha)
