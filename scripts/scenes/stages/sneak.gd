extends "res://scripts/scenes/scene_stage.gd"

# From crate to crate past a guard that turns around every few seconds. Tap
# while it looks away and the next dash covers two crates.

const GROUND := 562.0
const START := 92.0
const VAULT := 792.0
const DASH := 0.55
const LOOT := 1.7

var from_step := 0.0
var show_step := 0.0
var loot_age := 9.0
var caught_age := 9.0


static func pictures(_id: String) -> Array:
	return ["scenes/thieving", "scenes/poses"]


func setup_world() -> void:
	sheet = "thieving"
	add_target("sneak", Rect2(20, 190, 860, 400), tap_scene, "Sneak")


func help_text() -> String:
	return "Sneak from crate to crate. Tap while the guard looks away to dash twice as far. Being seen three times sends you back to the start."


func target_enabled(_id: String) -> bool:
	return running() and not finale()


func finale() -> bool:
	return loot_age < LOOT


func on_event(event: Dictionary) -> void:
	if not event.has("success"): return
	from_step = show_step
	show_step = scene.step
	if event.done:
		show_step = scene.need()
		loot_age = 0.0
		pop_rewards(event.rewards, Vector2(700, 380))
	elif event.lost: caught_age = 0.0


func sync_world() -> void:
	show_step = scene.step
	from_step = scene.step
	loot_age = 9.0
	caught_age = 9.0


func move_world(delta: float, _active: bool) -> bool:
	var was := loot_age
	loot_age += delta
	caught_age += delta
	if was < LOOT and loot_age >= LOOT:
		show_step = scene.step
		from_step = scene.step
	return loot_age < LOOT + 0.1 or caught_age < 1.2


func _x(step: float) -> float:
	return lerpf(START, VAULT - 128.0, step / scene.need())


func _looks_away(active: bool) -> bool:
	return active and hit_age > 0.9 and scene.in_tap_window(phase())


func draw_world(active: bool) -> void:
	var opened := loot_age < LOOT
	var away := _looks_away(active) or opened
	# The guard keeps watch in the middle of the hall.
	var guard_at := Vector2(470 + sin(clock * 0.7) * 26.0, 478)
	shadow(guard_at, 58)
	if caught_age < 1.0 or (hit_age < 0.8 and not hit):
		put("alien", guard_at - Vector2(0, absf(sin(hit_age * 12.0)) * 14.0), 0.92)
		bubble(Rect2(guard_at.x + 62, guard_at.y - 238, 92, 92), guard_at + Vector2(38, -136))
		label("!", Vector2(guard_at.x + 108, guard_at.y - 192), 64, Color("#ff5a46"))
	elif away:
		put("alien-back", guard_at, 0.92)
		if active and not opened and not scene.tapped and not scene.tap_spent: arrow(guard_at + Vector2(0, -226 + sin(clock * 8.0) * 6.0))
	else: put("alien", guard_at, 0.92)
	var vault := Vector2(VAULT, GROUND - 6)
	shadow(vault, 92)
	put("ufovault", vault, 0.86, 0.0, Color.WHITE, false, Vector2.ONE * (1.0 + 0.07 * sin(loot_age * 24.0) * maxf(0.0, 1.0 - loot_age / 0.5)))
	burst(vault - Vector2(0, 110), loot_age / 0.9, 2.0)
	# The guard is at the back, so he hides on the side that faces the player.
	for index in int(scene.need()): _draw_crate(index)
	_draw_hero(active, opened)
	_draw_status()


func _draw_crate(index: int) -> void:
	var at := Vector2(_x(index), GROUND - 14)
	shadow(at, 52)
	put("spacecrate", at, 0.74)


func _draw_hero(active: bool, opened: bool) -> void:
	var t := clampf(hit_age / DASH, 0.0, 1.0)
	var x := lerpf(_x(from_step), _x(show_step), t)
	if caught_age < 0.9:
		# A tractor beam carries him back to the door.
		var back := out(caught_age / 0.9)
		var at := Vector2(lerpf(_x(from_step), START, back), GROUND - sin(back * PI) * 150.0)
		draw_colored_polygon(PackedVector2Array([Vector2(at.x - 26, 176), Vector2(at.x + 26, 176), Vector2(at.x + 92, at.y + 10), Vector2(at.x - 92, at.y + 10)]), Color(0.56, 1.0, 0.45, 0.32))
		pose("fall", at, 0.95, false, caught_age * 7.0)
		return
	if opened:
		var walk := clampf((loot_age - 0.75) / 0.9, 0.0, 1.0)
		var place := Vector2(lerpf(x + 20.0, west() - 153.0, walk * walk), GROUND)
		put("lootsack", place + Vector2(58, 0), 0.72 * spring(loot_age / 0.4))
		pose("cheer" if walk <= 0.0 else "run", place, 0.8 if walk <= 0.0 else 1.0, walk > 0.0)
		return
	if t < 1.0 and hit and show_step > from_step:
		pose("run", Vector2(x, GROUND - absf(sin(t * PI * 3.0)) * 16.0), 1.0)
		return
	var peek := 0.0
	if active: peek = 5.0 * sin(clock * 2.6)
	pose("crouch" if hit or hit_age > 1.2 else "huddle", Vector2(x + peek, GROUND + 20), 0.86)


func _draw_status() -> void:
	var text := "Double dash!" if scene.tapped else counted(scene.rounds, "vault")
	label(text, Vector2(196, 218), 48, GOLD if scene.tapped else Color.WHITE)
	var count := scene.guard()
	label("Seen", Vector2(640, 218), 48)
	dots(Vector2(715 + (count - 1) * 25.0, 218), count, float(scene.hurt), Color("#ff5a46"))
