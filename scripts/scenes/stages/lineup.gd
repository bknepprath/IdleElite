extends "res://scripts/scenes/scene_stage.gd"

# Everybody he ever beat on this farm, all at once and in an orderly queue.

const FRONT := Vector2(520, 598)
const FINISH := 3.2
const FLIGHT := 0.8
const FAR := Vector2(778, 302)
const FARM := [["farm-bale", 0.86], ["farm-can", 1.0], ["farm-fork", 0.86], ["farm-barrow", 0.74], ["farm-crate", 0.92], ["wood/stump-mad", 0.74], ["farm-vane", 0.86], ["scarecrow", 0.9]]

var beaten := 0.0
var flying := []
var advance := 0.0
var finish_age := 9.0


static func pictures(_id: String) -> Array:
	return ["scenes/fight", "barriers/workers/punch", "scenes/poses", "scenes/wood"]


func setup_world() -> void:
	sheet = "fight"
	add_target("punch", Rect2(180, 250, 700, 340), tap_scene, "Punch now")


func help_text() -> String:
	return "Every success sends one of them flying. Tap when the needle is on gold to hit two at once. The tractor always comes last. Beat it, and the whole farm lines up again with one more."


func target_enabled(_id: String) -> bool:
	return running() and not finale()


func finale() -> bool:
	return finish_age < FINISH


func on_event(event: Dictionary) -> void:
	if not event.get("success", false): return
	var now := scene.need() if event.done else scene.step
	for index in range(floori(beaten), maxi(floori(beaten) + 1, floori(now))): flying.append({"age": -0.14 * (index - floori(beaten)), "who": _who(index, floori(scene.need()) if not event.done else _last_need())})
	advance = maxf(1.0, floorf(now) - floorf(beaten))
	beaten = now
	if event.done:
		finish_age = 0.0
		pop_rewards(event.rewards, Vector2(600, 330))


func _last_need() -> int:
	return floori(minf(float(scene.rules.steps) + float(scene.rules.growth) * maxi(0, scene.rounds - 1), float(scene.rules.steps_cap)))


func sync_world() -> void:
	beaten = scene.step
	flying.clear()
	advance = 0.0
	finish_age = 9.0


func move_world(delta: float, _active: bool) -> bool:
	var was := finish_age
	finish_age += delta
	if was < FINISH and finish_age >= FINISH:
		beaten = scene.step
		advance = 6.0
	advance = move_toward(advance, 0.0, delta * maxf(1.6, advance * 4.0))
	for index in range(flying.size() - 1, -1, -1):
		flying[index].age += delta
		if flying[index].age > 1.1: flying.remove_at(index)
	return finish_age < FINISH + 0.1 or advance > 0.0 or not flying.is_empty()


func _who(index: int, count: int) -> Array:
	return ["farm-tractor", 0.82] if index >= count - 1 else FARM[(index + scene.rounds * 3) % FARM.size()]


func draw_world(active: bool) -> void:
	var count := floori(scene.need())
	var first := floori(beaten)
	if finish_age > FINISH:
		for index in range(mini(count - first, 6) - 1, -1, -1):
			var who := _who(first + index, count)
			var at := FRONT + Vector2((index + advance) * 118.0 - (0.0 if who[0] != "farm-tractor" else -40.0), -index * 9.0)
			var hop := absf(sin(clock * (3.4 if active else 2.0) + (first + index) * 1.7)) * 13.0
			if at.x > east() + 143.0: continue
			shadow(at, 62)
			put(who[0], at - Vector2(0, hop), float(who[1]) * (1.0 - index * 0.05), sin(clock * 2.2 + index * 1.9) * 0.05, Color.WHITE.darkened(index * 0.05))
	for thing: Dictionary in flying:
		if thing.age < 0.0: continue
		# Off into the distance, below the goal bar, and gone with a twinkle.
		var t: float = thing.age / FLIGHT
		if t < 1.0: put(thing.who[0], (FRONT - Vector2(0, 90)).lerp(FAR, out(t)), float(thing.who[1]) * lerpf(1.0, 0.1, t), t * 8.0)
		star(FAR, 34.0 * sin(PI * clampf((thing.age - FLIGHT + 0.08) / 0.34, 0.0, 1.0)))
		burst(FRONT + Vector2(-20, -90), thing.age / 0.5, 1.7)
	var hero := Vector2(372, 602)
	if finish_age < FINISH:
		pose("flex" if finish_age > 0.6 else "uppercut", hero + Vector2(40, 0) - Vector2(0, absf(sin(finish_age * 7.0)) * 10.0), 1.0)
		if finish_age > 0.6:
			put("flagpole", Vector2(700, 598), 1.1 * spring((finish_age - 0.6) / 0.4), sin(clock * 3.0) * 0.05, Color(1.4, 1.9, 2.0))
			label("The farm gives up!", Vector2(490, 330), 60, Color("#a0ff53"), 1.0 - smoothstep(FINISH - 0.4, FINISH, finish_age))
	else:
		var bonk := maxf(0.0, 1.0 - hit_age / 0.6) if not hit else 0.0
		if bonk > 0.0:
			pose("fall", hero + Vector2(-70.0 * bonk, 0), 0.96)
			label("Bonk", hero + Vector2(-20, -200), 52, Color("#ff8f7a"), bonk)
		else: worker("punch", hero, 236.0)
	if active and finish_age > FINISH: gauge(Vector2(96, 318), 50, active)
	goal(216, "Round %d" % (scene.rounds + (0 if finish_age < FINISH else 1)))
