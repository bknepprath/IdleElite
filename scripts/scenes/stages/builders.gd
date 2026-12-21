extends "res://scripts/scenes/scene_stage.gd"

# A building that builds builders. Every new builder helps with the next one,
# so it starts slowly and ends in a rush.

const FINISH := 2.8

var crew := 0
var finish_age := 9.0
var new_age := 9.0
var new_from := 0


static func pictures(_id: String) -> Array:
	return ["scenes/build", "scenes/poses", "barriers/workers/hammer"]


func setup_world() -> void:
	sheet = "build"
	add_target("site", Rect2(20, 250, 860, 340), tap_scene, "Build builders")


func help_text() -> String:
	return "Every builder helps to build the next one, so the last ones arrive in a rush. A full crew pays a big bonus and leaves to build something of their own."


func target_enabled(_id: String) -> bool:
	return not running()


func finale() -> bool:
	return finish_age < FINISH


func on_event(event: Dictionary) -> void:
	if not event.get("success", false): return
	new_from = crew
	new_age = 0.0
	crew = int(scene.rules.crew_max) if event.done else scene.crew
	if event.done:
		finish_age = 0.0
		pop_rewards(event.rewards, Vector2(236, 330))


func sync_world() -> void:
	crew = scene.crew
	finish_age = 9.0
	new_age = 9.0


func move_world(delta: float, _active: bool) -> bool:
	var was := finish_age
	finish_age += delta
	new_age += delta
	if was < FINISH and finish_age >= FINISH:
		crew = scene.crew
		new_from = crew
	return finish_age < FINISH + 0.1 or new_age < 1.0


func _stand(index: int) -> Vector2:
	var row := floori(index / 4.0)
	return Vector2(468.0 + (index % 4) * 112.0 + (row % 2) * 6.0, 592.0 - row * 98.0)


func draw_world(active: bool) -> void:
	var busy := active or new_age < 0.5
	var pump := 1.0 + 0.02 * sin(clock * (11.0 if busy else 2.0))
	shadow(Vector2(214, 586), 150)
	put("factory", Vector2(208, 598), 0.98, 0.0, Color.WHITE, false, Vector2(1.0 / pump, pump))
	for level in 2:
		var y := 592.0 - (level + 1) * 98.0
		for post: float in [418.0, 640.0, 862.0]:
			draw_line(Vector2(post, y), Vector2(post, y + 98.0), INK, 17, true)
			draw_line(Vector2(post, y), Vector2(post, y + 98.0), Color("#c9a66b"), 7, true)
		pill(Rect2(404, y - 6, 474, 24), Color("#c98a45"))
	var most := int(scene.rules.crew_max)
	var leaving := clampf((finish_age - 1.3) / 1.4, 0.0, 1.0) if finish_age < FINISH else 0.0
	for index in most:
		var at := _stand(index)
		if index >= crew:
			if index == crew and finish_age > FINISH: _draw_next(at)
			else: draw_circle(at - Vector2(0, 8), 15.0, Color(1, 1, 1, 0.35), true, -1, true)
			continue
		var tint := Color.WHITE
		if finish_age < FINISH:
			if leaving > 0.0:
				var way := at + Vector2(leaving * leaving * 1000.0 + index * 6.0, -absf(sin(leaving * 26.0 + index)) * 16.0)
				put("poses/run", way, 0.62)
			else: put("poses/cheer", at - Vector2(0, absf(sin(finish_age * 9.0 + index * 0.7)) * 18.0), 0.52)
			continue
		var fresh := new_age if index >= new_from else 9.0
		if fresh < 0.5:
			# Fresh out of the door.
			var t := out(fresh / 0.5)
			put("poses/jump", Vector2(214, 560).lerp(at, t) - Vector2(0, sin(t * PI) * 150.0), 0.62)
			continue
		_draw_builder(index, at, active, tint)
	_draw_boss(active)
	label("%d of %d builders" % [crew, most], Vector2(640, 214), 48, GOLD if crew >= most else Color.WHITE)


# The builders hammer in turns instead of all at once.
func _draw_builder(index: int, at: Vector2, active: bool, tint: Color) -> void:
	var beat := fmod(clock * 1.35 + index * 0.23, 1.0)
	var frame := 0
	if active: frame = 0 if beat < 0.35 else (1 if beat < 0.55 else (2 if beat < 0.72 else (3 if beat < 0.80 else (4 if beat < 0.9 else 5))))
	worker("hammer", at, 128.0, index % 4 == 3, frame, tint)


func _draw_next(at: Vector2) -> void:
	var cost := float(scene.rules.crew_cost) + scene.crew
	var ready := clampf((scene.step + phase() * scene.gain() * (1.0 + scene.crew * 0.5)) / cost, 0.0, 1.0)
	put("poses/stand", at, 0.62, 0.0, Color(0, 0, 0, 0.35))
	put_part("poses/stand", at, ready, 0.62)
	bar(Rect2(at.x - 46, at.y - 118, 92, 26), ready)


func _draw_boss(active: bool) -> void:
	worker("hammer", Vector2(330, 602), 196.0, true)
