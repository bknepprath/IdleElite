extends "res://scripts/scenes/scene_stage.gd"

# They roll down the hill, one after the other. Behind the fence is the farm.
# A few may get through, then the wave starts over.

const HIT := Vector2(486, 540)
const FINISH := 2.6

var smashed := []
var breach := 9.0
var finish_age := 9.0
var lost_age := 9.0
var left := 0.0
var broken := 0


static func pictures(_id: String) -> Array:
	return ["scenes/fight", "barriers/workers/punch", "scenes/poses"]


func setup_world() -> void:
	sheet = "fight"
	add_target("punch", Rect2(180, 250, 700, 340), tap_scene, "Punch now")


func help_text() -> String:
	return "Every success smashes a pumpkin. A miss lets one through, and it breaks a piece of the fence. With no fence left the wave starts over. Tap when the needle is on gold to smash two at once."


func target_enabled(_id: String) -> bool:
	return running() and not finale()


func finale() -> bool:
	return finish_age < FINISH


func _catch_up() -> void:
	left = scene.need() - scene.step
	broken = scene.hurt


func on_event(event: Dictionary) -> void:
	if event.has("bought"): _catch_up()
	if not event.has("success"): return
	if event.success:
		for index in maxi(1, roundi(minf(left, float(event.gain)))): smashed.append({"age": -0.12 * index, "kind": _kind(left - index)})
		left = 0.0 if event.done else scene.need() - scene.step
		if event.done:
			finish_age = 0.0
			pop_rewards(event.rewards, Vector2(600, 380))
	else:
		breach = 0.0
		if event.lost: lost_age = 0.0


func sync_world() -> void:
	smashed.clear()
	finish_age = 9.0
	lost_age = 9.0
	breach = 9.0
	_catch_up()


func move_world(delta: float, _active: bool) -> bool:
	var was := finish_age
	finish_age += delta
	breach += delta
	lost_age += delta
	for index in range(smashed.size() - 1, -1, -1):
		smashed[index].age += delta
		if smashed[index].age > 1.0: smashed.remove_at(index)
	if breach > 0.42 and broken != scene.hurt and lost_age > 1.6 and finish_age > 0.4: broken = scene.hurt
	if was < FINISH and finish_age >= FINISH: _catch_up()
	if lost_age > 1.6 and lost_age - delta <= 1.6: _catch_up()
	return finish_age < FINISH + 0.1 or lost_age < 1.7 or breach < 1.0 or not smashed.is_empty()


# The last one of every wave wears the crown.
func _kind(waiting: float) -> int:
	if waiting <= 1.001: return 2
	return 1 if roundi(waiting) % 3 == 0 else 0


func _size(kind: int) -> float:
	return [0.62, 0.68, 0.94][kind]


func draw_world(active: bool) -> void:
	for index in 3: put("patch", Vector2([92, 700, 846][index], [486, 474, 500][index]), 0.7)
	# The next ones wait at the top of the hill.
	var waiting := ceili(left) - 1
	for index in range(mini(waiting, 5), 0, -1):
		var bounce := absf(sin(clock * 3.0 + index * 1.3)) * 12.0
		put("pumpkin%d" % _kind(left - index), Vector2(560 + index * 66, 424 - index * 5 - bounce), 0.36 if _kind(left - index) < 2 else 0.46, sin(clock * 2.0 + index) * 0.12)
	_draw_fence()
	var hero := Vector2(344, 600)
	var rolling := left > 0.001 and finish_age > FINISH and lost_age > 1.6
	if rolling:
		var kind := _kind(left)
		var zoom := _size(kind)
		var ground := 594.0 - 62.0 * zoom
		var t := clampf(phase() / 0.94, 0.0, 1.0) if active else 0.36 + 0.02 * sin(clock * 2.0)
		if breach < 0.45: t = 0.0
		var at := Vector2(lerpf(east() + 113.0, HIT.x, t), lerpf(430.0, ground, minf(1.0, t * 1.7)) - absf(sin(t * PI * 4.0)) * 62.0 * (1.0 - t * 0.7))
		shadow(Vector2(at.x, 598), 62.0 * zoom)
		put("pumpkin%d" % kind, at, zoom, -t * 9.0 if active else sin(clock * 2.0) * 0.1)
	if breach < 0.9:
		# Over his head and into the fence.
		var t := clampf(breach / 0.42, 0.0, 1.0)
		var at := HIT.lerp(Vector2(172, 560), t) - Vector2(0, sin(t * PI) * 200.0)
		if t < 1.0: put("pumpkin0", at, 0.62, -9.0 - t * 7.0)
		else:
			var fly := (breach - 0.42) / 0.48
			for index in 6: put("wood/half-%s" % ("l" if index % 2 else "r"), Vector2(172 + (index - 2.5) * 70.0 * fly, 540 - sin(fly * PI) * (70 + index * 14)), 0.4, fly * 7.0 + index, Color(1, 1, 1, 1.0 - fly * fly))
			burst(Vector2(172, 540), fly, 1.5)
	for piece: Dictionary in smashed:
		if piece.age < 0.0: continue
		var t: float = piece.age
		var zoom := _size(piece.kind)
		for side: float in [-1.0, 1.0]:
			var at := HIT + Vector2(side * 40.0 * zoom + (260.0 + side * 200.0) * t, -420.0 * t + 900.0 * t * t)
			put("pump-r" if side > 0 else "pump-l", at, zoom, side * t * 6.0, Color(1, 1, 1, 1.0 - smoothstep(0.7, 1.0, t)))
		burst(HIT, t / 0.6, 1.7)
	if finish_age < FINISH:
		pose("cheer", hero - Vector2(0, absf(sin(finish_age * 8.0)) * 18.0), 0.98)
		label("Held!", Vector2(620, 450), 84, Color("#a0ff53"), 1.0 - smoothstep(FINISH - 0.4, FINISH, finish_age))
	elif lost_age < 1.6:
		pose("fall", hero, 0.96)
		label("Too many!", Vector2(600, 340), 68, Color("#ff8f7a"), 1.0 - smoothstep(1.2, 1.6, lost_age))
	else: worker("punch", hero, 236.0)
	if active and finish_age > FINISH: gauge(Vector2(96, 318), 50, active)
	goal(216, "Wave %d" % (scene.rounds + (0 if finish_age < FINISH else 1)))


# One piece for every miss he can take, from back to front.
func _draw_fence() -> void:
	var count := scene.guard()
	var down := count if lost_age < 1.6 else broken
	for index in count:
		var at := Vector2(108.0 + index * 176.0 / maxf(1.0, count - 1.0) * 0.62, 520.0 + index * 78.0 / maxf(1.0, count - 1.0))
		var gone := index >= count - down
		var shake := sin(breach * 60.0) * 6.0 if breach > 0.42 and breach < 0.7 else 0.0
		put("picket~" if gone else "picket", at + Vector2(shake, 0), 1.0)
