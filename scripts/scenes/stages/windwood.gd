extends "res://scripts/scenes/scene_stage.gd"

# Nobody has ever seen this tree. Only a gust with leaves in it shows where it
# stands. Chop during the gust and the axe finally hits it properly.

const TREE := Vector2(560, 590)
const FINISH := 2.6

var finish_age := 9.0
var cuts := 0.0
var gust := 0.0


static func pictures(_id: String) -> Array:
	return ["scenes/wood", "woodcutting/groves/chop-grounded"]


func setup_world() -> void:
	sheet = "wood"
	add_target("chop", Rect2(180, 240, 600, 350), tap_scene, "Chop now")


func help_text() -> String:
	return "The tree is invisible. Leaves in the wind show where it is for a moment. Tap during the gust to hit it twice as hard. Once it falls, everybody hears it."


func target_enabled(_id: String) -> bool:
	return running() and not finale()


func finale() -> bool:
	return finish_age < FINISH


func on_event(event: Dictionary) -> void:
	if not event.get("success", false): return
	cuts = scene.need() if event.done else scene.step
	if event.done:
		finish_age = 0.0
		pop_rewards(event.rewards, Vector2(420, 380))


func sync_world() -> void:
	cuts = scene.step
	finish_age = 9.0


func move_world(delta: float, active: bool) -> bool:
	var was := finish_age
	finish_age += delta
	if was < FINISH and finish_age >= FINISH: cuts = scene.step
	var target := 1.0 if active and scene.in_tap_window(phase()) else 0.0
	gust = move_toward(gust, target, delta * 3.2)
	return finish_age < FINISH + 0.1 or gust > 0.0


func draw_world(active: bool) -> void:
	var fall := clampf((finish_age - 0.35) / 0.9, 0.0, 1.0) if finish_age < FINISH else 0.0
	var lean := fall * fall * 1.5
	if finish_age < FINISH:
		# It becomes visible the moment it no longer matters.
		var alpha := smoothstep(0.0, 0.3, finish_age) * (1.0 - smoothstep(FINISH - 0.4, FINISH, finish_age))
		put("wind", TREE, 0.96, lean, Color(1, 1, 1, alpha))
		if fall >= 1.0:
			for index in 3: burst(TREE + Vector2(90 + index * 92, -40 - (index % 2) * 60), (finish_age - 1.25) / 0.8, 1.7)
			var jolt := maxf(0.0, 1.0 - (finish_age - 1.25) / 0.4)
			label("THUD", Vector2(712, 440), 60 + roundi(18.0 * jolt), Color.WHITE, 1.0 - smoothstep(1.0, 1.3, finish_age - 1.25))
	else:
		put("wind~", TREE, 0.96, sin(clock * 2.0) * 0.01 * gust, Color(1, 1, 1, 0.10 + 0.90 * gust))
	# Leaves drift by all the time and hug the tree during a gust.
	for index in 26:
		var speed := 0.10 + (index % 5) * 0.022
		var t := fmod(clock * speed + index * 0.137, 1.0)
		var free := Vector2(lerpf(west() - 43.0, east() + 43.0, t), 250.0 + (index * 53) % 300 + sin(clock * 1.7 + index) * 18.0)
		var angle := TAU * index / 26.0 + clock * 2.3
		var around := TREE + Vector2(cos(angle) * (150.0 + index % 3 * 22.0), -205.0 + sin(angle) * (150.0 + index % 4 * 12.0))
		var kind: String = ["leaf", "leaf-g", "leaf-o"][index % 3]
		put(kind, free.lerp(around, gust * 0.92), 0.62 + (index % 3) * 0.12, angle)
	# Notches hang in the air where the trunk must be.
	if finish_age > FINISH:
		for index in floori(cuts): put("chip", TREE + Vector2(-34 + (index % 3) * 24, -62 - floori(index / 3.0) * 26 + sin(clock * 2.0 + index) * 2.0), 1.1, index * 0.9)
	if hit and hit_age < 0.5 and finish_age > 0.5:
		var t := hit_age / 0.5
		for index in 6: put("chip", TREE + Vector2(-46 - (index * 21) * t, -70 - sin(t * PI) * (60 + index * 15)), 1.0, t * 9.0 + index)
	if not hit and hit_age < 0.7: label("Whoosh", Vector2(400, 400), 48, Color.WHITE, 1.0 - hit_age / 0.7)
	worker("chop", TREE + Vector2(-134 if hit or hit_age > 0.7 else -84, 6), 236.0)
	if active and gust > 0.5 and not scene.tap_spent and not scene.tapped: arrow(TREE + Vector2(0, -378 + sin(clock * 8.0) * 6.0))
	goal(216, "Good hit!" if scene.tapped else "Windwood %d" % (scene.rounds + (0 if finale() else 1)))
