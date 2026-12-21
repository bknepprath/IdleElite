extends "res://scripts/scenes/scene_stage.gd"

# The game ends at level 99. He builds level 100 anyway, every single time.

const DIGITS := [["d1", 236.0], ["d0", 422.0], ["d0", 642.0]]
const GROUND := 566.0
const TALL := 248.0
const FINISH := 4.2

var built := 0.0
var finish_age := 99.0


static func pictures(_id: String) -> Array:
	return ["scenes/build", "barriers/workers/hammer", "scenes/poses"]


func setup_world() -> void:
	sheet = "build"
	add_target("build", Rect2(60, 260, 780, 330), tap_scene, "Build")


func help_text() -> String:
	return "Every success adds a layer of bricks. Tap when the needle is on gold to lay two. A finished level 100 pays a huge bonus, right before somebody notices it."


func target_enabled(_id: String) -> bool:
	return running() and not finale()


func finale() -> bool:
	return finish_age < FINISH


func on_event(event: Dictionary) -> void:
	if not event.get("success", false): return
	if event.done:
		built = scene.need()
		finish_age = 0.0
		pop_rewards(event.rewards, Vector2(450, 380))
	else: built = scene.step


func sync_world() -> void:
	built = scene.step
	finish_age = 99.0


func move_world(delta: float, _active: bool) -> bool:
	var was := finish_age
	finish_age += delta
	if was < FINISH and finish_age >= FINISH: built = scene.step
	return finish_age < FINISH + 0.1


func draw_world(active: bool) -> void:
	var share := built / scene.need() * 3.0
	var fall := clampf((finish_age - 2.5) / 1.5, 0.0, 1.0) if finish_age < FINISH else 0.0
	var current := clampi(floori(share), 0, 2)
	for index in 3:
		var at := Vector2(DIGITS[index][1], GROUND)
		var ready := clampf(share - index, 0.0, 1.0)
		if finish_age > FINISH:
			put(str(DIGITS[index][0]) + "~", at)
			if index == current: _draw_scaffold(at)
		var hop := absf(sin(finish_age * 6.0 - index * 0.6)) * 26.0 if finish_age < 1.5 else 0.0
		if fall > 0.0:
			# Rules are rules.
			put(DIGITS[index][0], at + Vector2((index - 1) * 120.0 * fall, 420.0 * fall * fall), 1.0, (index - 1.2) * 1.1 * fall)
		else: put_part(DIGITS[index][0], at - Vector2(0, hop), ready)
	burst(Vector2(450, 420), finish_age / 1.1, 3.4)
	burst(Vector2(250, 380), (finish_age - 0.3) / 1.0, 2.2)
	burst(Vector2(660, 380), (finish_age - 0.5) / 1.0, 2.2)
	if finish_age < FINISH:
		if finish_age > 1.6:
			var slam := clampf((finish_age - 1.6) / 0.16, 0.0, 1.0)
			put("stamp", Vector2(450, 420), lerpf(3.6, 1.9, slam), 0.0, Color(1, 1, 1, slam))
		var sad := finish_age > 1.75
		pose("cheer" if not sad else "stand", Vector2(790, 596 - (absf(sin(finish_age * 9.0)) * 18.0 if not sad else 0.0)), 0.86)
		if sad and finish_age < 3.9:
			bubble(Rect2(560, 296, 300, 88), Vector2(790, 440))
			label("Not again", Vector2(710, 340), 48)
	else:
		var height := fmod(share, 1.0) if share < 3.0 else 0.0
		var foot := Vector2(float(DIGITS[current][1]) - 100.0, GROUND + 22.0 - clampf(height * TALL - 60.0, 0.0, 152.0))
		worker("hammer", foot, 190.0)
		if active: gauge(Vector2(92, 330), 50, active)
	goal(216, "Level 100")


func _draw_scaffold(at: Vector2) -> void:
	put("scaffold", at + Vector2(-34, 4), 1.02, 0.0, Color(1, 1, 1, 0.96))
