extends "res://scripts/scenes/scene_stage.gd"

# A crane swings one floor after the other over the tower. Tap while the floor
# hangs right above it: a perfect drop counts for two.

const FLOOR := 78.0
const BASE := 96.0
const DROP := 0.34
const FINISH := 2.6

var levels_built := 0
var offsets := []
var camera := 0.0
var drop_age := 9.0
var drop_from := 0.0
var finish_age := 9.0
var drop_count := 0
var towers := 0


static func pictures(_id: String) -> Array:
	return ["scenes/build", "barriers/workers/hammer", "scenes/poses"]


func setup_world() -> void:
	sheet = "build"
	add_target("drop", Rect2(120, 260, 660, 330), tap_scene, "Drop the floor")


func help_text() -> String:
	return "Every success adds a floor. Tap while the next floor hangs right above the tower: a perfect drop adds two. A finished tower joins the skyline."


func target_enabled(_id: String) -> bool:
	return running() and not finale()


func finale() -> bool:
	return finish_age < FINISH


func _catch_up() -> void:
	levels_built = floori(scene.step)
	towers = scene.rounds
	offsets = []
	for index in levels_built: offsets.append(_wobble(index))
	drop_age = 9.0
	finish_age = 9.0


func _wobble(index: int) -> float:
	return float(absi(hash("%d-%d" % [towers, index])) % 29 - 14)


func _camera_goal() -> float:
	return maxf(0.0, BASE + levels_built * FLOOR - 128.0)


func on_event(event: Dictionary) -> void:
	if not event.has("success"): return
	drop_age = 0.0
	drop_from = _swing(1.0)
	if not event.success:
		drop_count = 0
		return
	var now := int(scene.need()) if event.done else floori(scene.step)
	drop_count = maxi(0, now - levels_built)
	for index in range(levels_built, now): offsets.append(0.0 if event.tapped else _wobble(index))
	levels_built = now
	if event.done:
		finish_age = 0.0
		pop_rewards(event.rewards, Vector2(690, 380))


func sync_world() -> void:
	_catch_up()
	camera = _camera_goal()


func move_world(delta: float, _active: bool) -> bool:
	var was := finish_age
	drop_age += delta
	finish_age += delta
	if was < FINISH and finish_age >= FINISH: _catch_up()
	var goal_y := _camera_goal()
	camera = lerpf(camera, goal_y, 1.0 - exp(-delta * 4.5))
	return absf(camera - goal_y) > 0.5 or drop_age < 1.0 or finish_age < FINISH + 0.2


func _swing(at: float) -> float:
	var middle := (float(scene.rules.tap_from) + float(scene.rules.tap_to)) * 0.5
	return sin((at - middle) * TAU) * 190.0


func draw_world(active: bool) -> void:
	var height := camera
	var high := clampf(height / 900.0, 0.0, 1.0)
	fill_face(Color("#5fb3e6").lerp(Color("#35478f"), high), Color("#f6d9b8").lerp(Color("#9fc3ee"), high))
	for index in 7:
		var x := across(index * 211.0 + clock * (4.0 + index))
		put("cloud", Vector2(x, fmod(210.0 + index * 97.0 + height * 0.55, 700.0)), 0.5 + index % 3 * 0.14, 0.0, Color(1, 1, 1, 0.8))
	var ground := 592.0 + height
	# Every finished tower stays in the skyline.
	for index in mini(12, towers):
		var column := (index * 5) % 12
		var x := west() + 41.0 + column * (east() - west() - 80.0) / 11.0
		if absf(x - 450.0) < 130.0: x += 170.0 if x > 450.0 else -170.0
		put("mini", Vector2(x, ground - height * 0.4 + 6.0), 0.72 + (index % 4) * 0.13, 0.0, Color("#c9cfe6"))
	if ground < view.y + 40.0:
		draw_rect(Rect2(west(), ground - 4, east() - west(), maxf(4.0, view.y - ground + 8.0)), Color("#b98d5c"))
		draw_line(Vector2(west(), ground - 4), Vector2(east(), ground - 4), INK, 7)
	if ground - BASE < view.y: put("tower-base", Vector2(450, ground), 1.0)
	var top := ground - BASE
	for index in levels_built:
		var y := top - index * FLOOR
		if y < -20.0 or y > view.y + 90.0: continue
		var x := 450.0 + float(offsets[index])
		var falling := index >= levels_built - drop_count and drop_age < DROP
		if falling:
			var t := drop_age / DROP
			y = lerpf(448.0, y, t * t)
			x = lerpf(450.0 + drop_from, x, t)
		var squash := 1.0
		if drop_age >= DROP and drop_age < DROP + 0.2: squash = 1.0 - 0.10 * sin((drop_age - DROP) / 0.2 * PI)
		put("floor%d" % ((index + towers) % 4), Vector2(x, y), 1.0, 0.0, Color.WHITE, false, Vector2(1.0, squash))
	var roof := top - levels_built * FLOOR
	if finish_age < FINISH:
		var t := clampf((finish_age - 0.35) / 0.4, 0.0, 1.0)
		if finish_age > 0.35: put("tower-roof", Vector2(450, lerpf(190.0, roof + 6.0, t * t)), 0.94)
		burst(Vector2(450, roof - 60.0), (finish_age - 0.75) / 0.9, 2.4)
	_draw_crane(active, roof)
	if hit_age < 0.9 and not hit and drop_age < 0.9:
		# A miss drops the floor next to the tower.
		var t := drop_age / 0.9
		put("floor%d" % ((levels_built + towers) % 4), Vector2(450.0 + drop_from + 190.0 * t * (1.0 if drop_from >= 0.0 else -1.0), 350.0 + 620.0 * t * t), 0.96, t * 4.0 * (1.0 if drop_from >= 0.0 else -1.0))
	# The builder stands on the roof of what is there so far.
	var on_top := Vector2(450.0 - 46.0 + (float(offsets.back()) if not offsets.is_empty() else 0.0), roof - 2.0)
	if finish_age < FINISH: pose("cheer", Vector2(190, ground - 6.0 if ground < 600.0 else 590.0), 0.8)
	elif drop_age < DROP: pose("huddle", on_top - Vector2(70, 0), 0.72)
	else: worker("hammer", on_top - Vector2(34, 0), 150.0)
	veil()
	var text := "Perfect!" if drop_age < 1.2 and last_event.get("tapped", false) else "Floor %d of %d" % [levels_built, int(scene.need())]
	label(text, Vector2(174, 224), 48, GOLD if text == "Perfect!" else Color.WHITE)
	label(counted(scene.rounds, "tower"), Vector2(744, 224), 48)


func _draw_crane(active: bool, roof: float) -> void:
	if finish_age < FINISH: return
	var x := 450.0 + (_swing(phase()) if active else sin(clock * 0.8) * 60.0)
	put("crane", Vector2(170, 272), 1.0)
	var line := 40.0
	draw_line(Vector2(x, 280), Vector2(x, 280 + line), INK, 14, true)
	put("hook", Vector2(x, 280), 0.62)
	if drop_age < 0.45: return
	var ready := active and scene.in_tap_window(phase()) and not scene.tap_spent
	var glow := Color(1.25, 1.2, 0.9) if ready or scene.tapped else Color.WHITE
	for side: float in [-62.0, 62.0]: rope(Vector2(x, 346), Vector2(x + side, 374), 0.0, CREAM, 5.0)
	put("floor%d" % ((levels_built + towers) % 4), Vector2(x, 280 + line + FLOOR + 50.0), 0.9, sin(clock * 2.1) * 0.03, glow)
	if active and not scene.tap_spent:
		var tone := GOLD if ready else Color(1, 1, 1, 0.6)
		for side: float in [-96.0, 96.0]: draw_dashed_line(Vector2(450 + side, 440), Vector2(450 + side, minf(roof, 590.0)), tone, 6.0, 16.0)
