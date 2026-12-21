extends "res://scripts/scenes/scene_stage.gd"

# After all that chopping: put it back. Every success plants a tree, and the
# older ones keep growing while the next ones are planted.

const FINISH := 3.6
const GUESTS := ["fox", "tortoise", "hound", "ram"]

var planted := 0.0
var plant_age := 9.0
var finish_age := 9.0
var land := 0
var hero := Vector2.ZERO
var birth := {}


static func pictures(_id: String) -> Array:
	return ["scenes/wood", "scenes/poses", "woodcutting/groves/trees", "scenes/friends"]


func setup_world() -> void:
	sheet = "wood"
	add_target("plant", Rect2(20, 260, 860, 330), tap_scene, "Plant")


func help_text() -> String:
	return "Every success plants a tree. The older ones keep growing meanwhile. Tap when the needle is on gold to plant two. A finished forest pays a huge bonus and brings visitors."


func target_enabled(_id: String) -> bool:
	return running() and not finale()


func finale() -> bool:
	return finish_age < FINISH


func sync_world() -> void:
	planted = scene.step
	land = scene.rounds
	birth = {}
	plant_age = 9.0
	finish_age = 99.0
	hero = _spot(mini(floori(planted), int(scene.need()) - 1)) + Vector2(-70, 8)


func on_event(event: Dictionary) -> void:
	if not event.get("success", false): return
	var now := scene.need() if event.done else scene.step
	for index in range(floori(planted), floori(now)): birth[index] = 0.0
	planted = now
	plant_age = 0.0
	if event.done:
		finish_age = 0.0
		pop_rewards(event.rewards, Vector2(450, 372))


func move_world(delta: float, active: bool) -> bool:
	var was := finish_age
	finish_age += delta
	plant_age += delta
	for index: int in birth: birth[index] += delta
	if was < FINISH and finish_age >= FINISH: sync_world()
	var goal_at := _spot(mini(floori(planted), int(scene.need()) - 1)) + Vector2(-70, 8)
	if plant_age > 0.35 and finish_age > FINISH: hero = hero.lerp(goal_at, 1.0 - exp(-delta * 7.0))
	return finish_age < FINISH + 0.1 or plant_age < 1.0 or (active and hero.distance_to(goal_at) > 1.0)


# Back row first, so the front trees stand in front.
func _spot(index: int) -> Vector2:
	var count := int(scene.need())
	var rows := 3
	var wide := ceili(count / float(rows))
	var row := floori(index / float(wide))
	var place := index % wide
	return Vector2(136.0 + (place + (0.5 if row == 1 else 0.0)) * 690.0 / maxf(1.0, wide - 0.5), 452.0 + row * 68.0)


func draw_world(active: bool) -> void:
	var count := int(scene.need())
	var green := clampf(planted / count, 0.0, 1.0)
	if finish_age < FINISH: green = 1.0
	# The ground turns green from below as the trees come back.
	for band in 6:
		var y := 434.0 + band * 56.0
		var alpha := clampf(green * 1.7 - band * 0.13, 0.0, 1.0)
		draw_rect(Rect2(west(), y, east() - west(), 57 if band < 5 else view.y - y), Color(0.55, 0.77, 0.38, alpha))
	if green > 0.0: draw_line(Vector2(west(), 432), Vector2(east(), 432), Color(0.25, 0.42, 0.21, green), 6)
	for index in count:
		var foot := _spot(index)
		if index < planted - 0.001:
			var age := clampf((planted - index) / 5.0, 0.16, 1.0)
			if finish_age < FINISH: age = lerpf(age, 1.0, out(finish_age / 1.1))
			_draw_plant(index, foot, age, float(birth.get(index, 9.0)))
		elif index == ceili(planted) or index == floori(planted):
			if finish_age > FINISH: draw_circle(foot, 15.0 + sin(clock * 4.0) * 2.0, Color(1, 1, 1, 0.5), false, 5.0, true)
		if absf(hero.y - foot.y) < 34.0 and index % ceili(count / 3.0) == ceili(count / 3.0) - 1 and finish_age > FINISH: _draw_hero(active)
	if finish_age < FINISH:
		for index in GUESTS.size():
			var t := clampf((finish_age - 0.7 - index * 0.25) / 0.9, 0.0, 1.0)
			if t <= 0.0: continue
			var from := west() - 143.0 if index % 2 == 0 else east() + 143.0
			var at := Vector2(lerpf(from, [104.0, 270.0, 632.0, 800.0][index], out(t)), 594.0 - absf(sin(finish_age * 8.0 + index)) * 16.0)
			put("friends/" + GUESTS[index], at, 0.72, 0.0, Color.WHITE, index % 2 == 1)
		pose("cheer", Vector2(450, 590 - absf(sin(finish_age * 8.0)) * 16.0), 0.9)
	# Trees need the whole field, so the needle sits next to the goal.
	bar(Rect2(172, 190, 688, 54), planted / count if finish_age < FINISH else scene.step / scene.need(), phase() * scene.gain() / scene.need() if active and finish_age > FINISH else 0.0)
	label("Forest %d" % (land + 1), Vector2(516, 217), 48)
	gauge(Vector2(98, 222), 40, active and finish_age > FINISH)


func _draw_hero(_active: bool) -> void:
	if plant_age < 0.35: pose("kneel", hero, 0.98)
	elif phase() > 0.62: pose("reach", hero, 0.9)
	else: pose("stand", hero, 0.92)


func _draw_plant(index: int, foot: Vector2, age: float, fresh: float) -> void:
	var pop_in := spring(fresh / 0.4) if fresh < 0.4 else 1.0
	shadow(foot, 20.0 + 44.0 * age)
	var sway := sin(clock * 1.2 + index) * 0.012
	if age < 0.3: put("seedling", foot + Vector2(0, 6), 1.0 * pop_in, sway)
	elif age < 0.5: put("sapling", foot, (0.62 + age * 0.6) * pop_in, sway)
	else: grove([2, 1, 0, 3, 5][(index * 3 + land) % 5], foot, 210.0 * lerpf(0.55, 1.0, (age - 0.5) * 2.0), Color.WHITE, sway)
