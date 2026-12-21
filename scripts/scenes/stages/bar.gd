extends "res://scripts/scenes/scene_stage.gd"

# The last thing made of wood is the progress bar below this very card. He
# stands on it and chops. It keeps working while he does.

const RAIL := 56.0
const FINISH := 2.8

var cuts := 0.0
var finish_age := 9.0


static func pictures(_id: String) -> Array:
	return ["scenes/wood", "woodcutting/groves/chop-grounded", "scenes/poses"]


func setup_world() -> void:
	sheet = "wood"
	# The bar belongs to the card, so this picture reaches down to it.
	clip_contents = false
	regular_layout = false
	add_target("chop", Rect2(20, 400, 860, 340), tap_scene, "Chop the bar")


func help_text() -> String:
	return "He chops the progress bar of this activity. Tap when the needle is on gold to chop twice as deep. Once it breaks, a new one rolls in, and nobody asks where it came from."


func target_enabled(_id: String) -> bool:
	return running() and not finale()


func finale() -> bool:
	return finish_age < FINISH


func upgrade_top() -> float:
	return 186.0 * unit


func on_event(event: Dictionary) -> void:
	if not event.get("success", false): return
	cuts = scene.need() if event.done else scene.step
	if event.done:
		finish_age = 0.0
		pop_rewards(event.rewards, Vector2(640, 560))


func sync_world() -> void:
	cuts = scene.step
	finish_age = 9.0


func move_world(delta: float, _active: bool) -> bool:
	var was := finish_age
	finish_age += delta
	if was < FINISH and finish_age >= FINISH: cuts = scene.step
	return finish_age < FINISH + 0.1


func draw_world(active: bool) -> void:
	var y := view.y + 3.0
	var tall := RAIL / UNIT
	var split := out((finish_age - 0.1) / 0.8) if finish_age < 1.6 else 0.0
	var roll := out((finish_age - 1.6) / 1.0) if finish_age < FINISH and finish_age >= 1.6 else 1.0
	var notch := 540.0
	var hero := Vector2(notch - 82.0, y + 2.0)
	# Whatever was behind the bar all this time: more wood.
	var from := west()
	var wide := east() - from
	draw_rect(Rect2(from, y, wide, tall - 6.0), Color("#3b2514"))
	if finish_age < 1.6:
		_draw_log(Rect2(from, y, notch - from, tall - 6.0), 0.0, split * 0.05, Vector2(-26 * split, 14 * split), 1.0, -1.0)
		_draw_log(Rect2(notch, y, from + wide - notch, tall - 6.0), 0.0, -split * 0.07, Vector2(26 * split, 18 * split), 1.0, -1.0)
	else:
		_draw_log(Rect2(from, y, wide, tall - 6.0), cuts / scene.need() if finish_age > FINISH else 0.0, 0.0, Vector2(-(wide + 36.0) * (1.0 - roll), 0), phase() if active else 0.0, notch)
	if hit and hit_age < 0.55:
		var t := hit_age / 0.55
		for index in 9: put("chip", Vector2(notch + (index - 4) * 46.0 * t, y - sin(t * PI) * (90 + (index * 31) % 80)), 1.2, t * 10.0 + index)
	burst(Vector2(notch, y), (finish_age - 0.1) / 0.8, 2.6)
	if finish_age < FINISH:
		var slip := clampf(finish_age / 0.5, 0.0, 1.0)
		pose("jump" if finish_age < 1.5 else "stand", Vector2(hero.x - 40, y - sin(slip * PI) * 90.0), 0.98)
		if finish_age > 0.5 and finish_age < 1.7:
			bubble(Rect2(hero.x + 60, 460, 214, 88), Vector2(hero.x + 6, 604))
			label("Oops", Vector2(hero.x + 167, 504), 48)
	else:
		worker("chop", hero, 250.0)
		if active: gauge(Vector2(notch + 214, 610), 62, active)
	label("Bars chopped: %s" % GameFormatting.compact_inventory_number(scene.rounds), Vector2(450, 388), 48, GOLD)


# One log that is also the bar: the pale part is how far this cycle is.
func _draw_log(rect: Rect2, cut: float, angle: float, move: Vector2, filled: float, notch: float) -> void:
	draw_set_transform(origin + (rect.position + move) * unit, angle, Vector2.ONE * unit)
	var span := rect.size
	draw_rect(Rect2(Vector2.ZERO, span), Color("#8a5229"))
	draw_rect(Rect2(0, 5, span.x, span.y * 0.24), Color("#ab6f3d"))
	if filled > 0.0 and filled < 1.0:
		draw_rect(Rect2(0, 0, span.x * filled, span.y), Color("#e0a45c"))
		draw_rect(Rect2(0, 5, span.x * filled, span.y * 0.24), Color("#f6cb8c"))
	for index in floori(span.x / 74.0): draw_line(Vector2(26 + index * 74, 24 + index % 3 * 7), Vector2(58 + index * 74, 24 + index % 3 * 7), Color("#5e3517"), 5, true)
	draw_line(Vector2.ZERO, Vector2(span.x, 0), INK, 7)
	if notch > 0.0 and cut > 0.0:
		var deep := span.y * cut * 0.96
		var wide := 18.0 + 62.0 * cut
		var at := notch - rect.position.x
		var wedge := PackedVector2Array([Vector2(at - wide, -4), Vector2(at + wide, -4), Vector2(at + 5, deep), Vector2(at - 5, deep)])
		draw_colored_polygon(wedge, Color("#c98a45"))
		draw_colored_polygon(PackedVector2Array([Vector2(at - wide + 9, -5), Vector2(at + wide - 9, -5), Vector2(at, deep - 8)]), Color("#ffe3b0"))
		draw_polyline(PackedVector2Array([wedge[0], wedge[3], wedge[2], wedge[1]]), INK, 7, true)
	reset()
