extends "res://scripts/scenes/scene_stage.gd"

# Something with many hiding places. Every success opens one and finds
# something, and every kind of find is kept in a collection.

# Hiding places: sprite, foot, size, and where the opened piece lands.
const SKINS := {
	"pocket-couch-coins": {
		"more": ["barriers/workers/crowbar"],
		"sheet": "thieving", "tool": "crowbar", "way": "toss",
		"body": ["couch", 450, 552, 1.0],
		"spots": [["cushion-back", 326, 460, 0.98, 92, 566], ["cushion-back", 450, 460, 0.98, 178, 590], ["cushion-back", 574, 460, 0.98, 806, 560],
			["cushion-seat", 326, 506, 0.96, 118, 520], ["cushion-seat", 450, 506, 0.96, 716, 596], ["cushion-seat", 574, 506, 0.96, 800, 512]],
		"help": "Every success opens one hiding place. Tap the one you want next. Finish all of them for a big bonus. Each new kind of find joins your collection."},
	"gather-sand": {
		"more": ["build/animations/gather-sand/gather-sand-atlas-v2", "scenes/thieving"],
		"sheet": "build", "tool": "sand", "way": "dig",
		"spots": [["mound", 262, 452, 1.0], ["mound", 486, 446, 1.0], ["mound", 712, 456, 1.0], ["mound", 250, 578, 1.12], ["mound", 502, 584, 1.12], ["mound", 760, 580, 1.12]],
		"help": "Every success digs up one pile of sand and whatever is hiding in it. Tap the pile you want next. Dig up all of them for a big bonus."},
	"loot-a-pirate-ship": {
		"more": ["barriers/workers/crowbar", "scenes/thieving", "scenes/fight"],
		"sheet": "fishing", "tool": "crowbar", "way": "poof",
		"spots": [["barrel", 206, 488, 0.86], ["coil", 356, 486, 0.9], ["thieving/chest", 580, 490, 0.92], ["wheel", 768, 492, 0.86], ["cannon", 372, 596, 0.96], ["phat", 690, 598, 0.94]],
		"help": "Every success searches one spot on the ship. Tap the one you want next. Search all of them for a big bonus. Each new kind of find joins your collection."},
	"drifting-bottles": {
		"more": ["barriers/workers/rod", "scenes/fight"],
		"sheet": "fishing", "tool": "rod", "way": "poof", "bob": true,
		"spots": [["bottle0", 232, 396, 0.72], ["bottle1", 484, 384, 0.7], ["bottle2", 742, 398, 0.72], ["bottle1", 330, 500, 0.9], ["bottle2", 590, 494, 0.9], ["bottle0", 824, 502, 0.9]],
		"help": "Every success fishes out one bottle and reads the note. Tap the bottle you want next. Read all of them for a big bonus. Each new kind of note joins your collection."},
}
# The authored shovel animation: which frame is shown until which part of a dig.
const SHOVEL := "res://assets/content/build/animations/gather-sand/gather-sand-atlas-v2.png"
const SHOVEL_FRAMES := [[0.07, 0], [0.16, 5], [0.27, 1], [0.37, 2], [0.43, 3], [0.50, 6], [0.58, 7], [0.69, 8], [0.80, 9], [0.90, 10], [1.0, 11]]

var look := {}
var opened_age := {}
var show_age := 9.0
var show_find := -1
var show_new := false
var show_from := Vector2.ZERO
var refill_age := 9.0
var hero_x := 0.0
var visible_open := []
var dig_spot := -1
var dig_since := -9.0


static func pictures(id: String) -> Array:
	return ["scenes/" + SKINS[id].sheet] + SKINS[id].get("more", [])


func setup_world() -> void:
	look = SKINS[scene.id]
	sheet = look.sheet
	for index in look.spots.size():
		var spot: Array = look.spots[index]
		var span := art_size(spot[0]) * float(spot[3])
		add_target("spot%d" % index, Rect2(Vector2(spot[1], spot[2] + below(spot[0], float(spot[3]))) - Vector2(span.x * 0.5, span.y), span), tap_scene.bind(index), "Search here")


func help_text() -> String:
	return look.help


func target_enabled(id: String) -> bool:
	return refill_age > 0.6 and not scene.opened.has(int(id.trim_prefix("spot")))


func _spot(index: int) -> Vector2:
	var spot: Array = look.spots[index]
	return Vector2(spot[1], spot[2])


func _hero_goal() -> float:
	var next := scene.next_spot()
	return _spot(next).x if next >= 0 and next < look.spots.size() else 450.0


func on_event(event: Dictionary) -> void:
	if not event.has("spot"): return
	opened_age[int(event.spot)] = 0.0
	visible_open.append(int(event.spot))
	show_find = int(event.get("find", -1))
	show_new = event.get("new", false)
	show_from = _spot(event.spot) - Vector2(0, 40)
	show_age = 0.0
	pop_rewards(event.rewards, Vector2(690, 340))
	if event.done: refill_age = -0.9


func sync_world() -> void:
	visible_open = scene.opened.duplicate()
	opened_age.clear()
	dig_spot = scene.next_spot()
	hero_x = _hero_goal()
	refill_age = 9.0
	show_age = 9.0


func move_world(delta: float, active: bool) -> bool:
	show_age += delta
	for index: int in opened_age: opened_age[index] += delta
	var was := refill_age
	refill_age += delta
	if was < 0.0 and refill_age >= 0.0:
		# Quick hands have already searched one of the new ones.
		visible_open = scene.opened.duplicate()
		for index: int in opened_age.keys():
			if index not in visible_open: opened_age.erase(index)
	# He finishes the swing, then moves on to the next pile.
	if hit_age > 0.42 and refill_age > 0.0:
		var next := scene.next_spot()
		if next != dig_spot:
			dig_spot = next
			dig_since = clock
	var goal_x := _hero_goal()
	if hit_age > 0.3: hero_x = lerpf(hero_x, goal_x, 1.0 - exp(-delta * 9.0))
	return show_age < 2.2 or refill_age < 0.8 or (active and absf(hero_x - goal_x) > 1.0)


func draw_world(active: bool) -> void:
	if look.has("body"): put(look.body[0], Vector2(look.body[1], look.body[2]), look.body[3])
	for index in look.spots.size(): _draw_spot(index, active)
	if look.tool == "sand": _draw_digger(active)
	else:
		var foot := Vector2(maxf(72.0, hero_x - 104.0), 590)
		worker(look.tool, foot, 214.0)
		var next := scene.next_spot()
		if look.tool == "rod" and active and next >= 0 and refill_age > 0.6 and hit_age > 0.2:
			var tip := rod_tip(foot, 214.0)
			var to := _afloat(next) + Vector2(12, -40)
			for pass_index in 2: draw_polyline(PackedVector2Array([tip, tip.lerp(to, 0.5) + Vector2(0, 26.0 * (1.0 - phase())), to]), INK if pass_index == 0 else Color.WHITE, 8.0 if pass_index == 0 else 3.5, true)
	_draw_find()
	_draw_collection()


# Where a spot is right now. Bottles never lie still.
func _afloat(index: int) -> Vector2:
	return _spot(index) + (Vector2(sin(clock * 0.8 + index * 1.7) * 9.0, sin(clock * 1.7 + index * 2.1) * 6.0) if look.has("bob") else Vector2.ZERO)


func _draw_spot(index: int, active: bool) -> void:
	var spot: Array = look.spots[index]
	var home := _afloat(index)
	if look.way == "poof" and visible_open.has(index):
		var gone := clampf(float(opened_age.get(index, 9.0)) / 0.4, 0.0, 1.0)
		if gone >= 1.0: return
		put(spot[0], home, float(spot[3]) * (1.0 - gone), gone * 0.5)
		var middle := home - Vector2(0, art_size(spot[0]).y * 0.5 * float(spot[3]) - below(spot[0], float(spot[3])))
		for puff in 3: put("fight/puff", middle + Vector2.from_angle(puff * 2.1 + 0.4) * 46.0 * gone + Vector2(0, 28), 0.8 + 0.7 * gone, puff * 1.3, Color(1, 1, 1, 1.0 - gone))
		return
	if look.way == "dig" and visible_open.has(index):
		if index != dig_spot: put("hole", home + Vector2(0, 8), float(spot[3]))
		return
	if look.way == "dig" and index == dig_spot and refill_age > 0.45: return
	if visible_open.has(index):
		var t := clampf(float(opened_age.get(index, 9.0)) / 0.45, 0.0, 1.0)
		var land := Vector2(spot[4], spot[5])
		var at := home.lerp(land, t) - Vector2(0, sin(t * PI) * 170.0)
		if t >= 1.0: shadow(land, 48)
		put(spot[0], at, float(spot[3]) * lerpf(1.0, 0.78, t), t * (3.5 if land.x > home.x else -3.3))
		return
	var wiggle := 0.0
	if active and index == scene.next_spot() and refill_age > 0.6: wiggle = sin(clock * 13.0) * 0.035 * smoothstep(0.3, 0.9, phase())
	if look.has("bob"):
		wiggle += 0.34 + sin(clock * 1.1 + index) * 0.12
	put(spot[0], home, float(spot[3]) * (spring(refill_age / 0.45) if refill_age < 0.45 and refill_age >= 0.0 else 1.0), wiggle)
	if look.has("bob"):
		# The lower end is under water.
		draw_set_transform(origin + (home + Vector2(-16, 52) * float(spot[3])) * unit, 0.0, Vector2(1.0, 0.30) * unit * float(spot[3]))
		draw_circle(Vector2.ZERO, 62.0, Color("#3488bb"), true, -1, true)
		draw_arc(Vector2.ZERO, 62.0, PI * 1.06, PI * 1.94, 24, Color(1, 1, 1, 0.75), 8.0, true)
		reset()
	if active and index == scene.next_spot() and refill_age > 0.6: arrow(home - Vector2(0, art_size(spot[0]).y * float(spot[3]) - below(spot[0], float(spot[3])) + 24 + sin(clock * 6.0) * 5.0))


# The shovel, the bucket and the pile he digs in are one authored picture.
func _draw_digger(active: bool) -> void:
	if dig_spot < 0: return
	var home := _spot(dig_spot)
	var zoom := 0.76 * float(look.spots[dig_spot][3])
	var part := phase() if active else 0.0
	var frame := 0
	for entry: Array in SHOVEL_FRAMES:
		frame = entry[1]
		if part <= entry[0]: break
	if not active: frame = 0
	var arrive := spring((clock - dig_since) / 0.3)
	draw_set_transform(origin + home * unit, 0.0, Vector2(1.0, arrive) * unit * zoom)
	draw_texture_rect_region(texture(SHOVEL), Rect2(-303, -331, 384, 384), Rect2((frame % 6) * 384, floori(frame / 6.0) * 384, 384, 384))
	reset()


func _draw_find() -> void:
	if show_find < 0 or show_age > 1.9: return
	var center := Vector2(450, 356)
	var out := clampf(show_age / 0.3, 0.0, 1.0)
	var home := clampf((show_age - 1.45) / 0.4, 0.0, 1.0)
	var at := show_from.lerp(center, out) - Vector2(0, sin(out * PI) * 60.0)
	at = at.lerp(_shelf(show_find), home * home)
	if show_age < 1.45:
		burst(center, show_age / 0.8, 1.4 if show_new else 0.9)
	put(_art(show_find), at, lerpf(2.1 * spring(show_age / 0.35), 0.72, home), sin(show_age * 5.0) * 0.06 * (1.0 - home))
	if show_age > 0.2 and home <= 0.0:
		label(str(scene.rules.finds[show_find].name), Vector2(450, 444), 52, GOLD if show_new else Color.WHITE)
		if show_new: label("New!", Vector2(304, 330), 52, Color("#a0ff53"))


func _art(index: int) -> String:
	var art := str(scene.rules.finds[index].art)
	return art if art.contains("/") else "thieving/" + art


func _shelf(index: int) -> Vector2:
	var count: int = scene.rules.finds.size()
	return Vector2(450.0 + (index - (count - 1) * 0.5) * minf(76.0, 760.0 / count), 214.0)


func _draw_collection() -> void:
	var count: int = scene.rules.finds.size()
	pill(Rect2(_shelf(0).x - 48.0, 180.0, _shelf(count - 1).x - _shelf(0).x + 96.0, 68.0), Color("#5b4634"))
	for index in count:
		var known: bool = scene.found.has(str(index)) and not (index == show_find and show_new and show_age < 1.75)
		put(_art(index), _shelf(index), 0.72, 0.0, Color.WHITE if known else Color(0.06, 0.05, 0.05, 0.55))
		# All notes look alike until somebody has read them.
		if not known and _art(index).contains("note"): label("?", _shelf(index), 48, Color("#a08f78"))
