extends "res://scripts/scenes/scene_stage.gd"

# Split a log, both halves land on the pile. A full pile never stays for long.

const BLOCK := Vector2(268, 596)
const PILE := Vector2(664, 592)
const FLY := 0.55
const FINISH := 3.0

var pieces := 0
var fly_age := 9.0
var finish_age := 9.0
var batch := 2


static func pictures(_id: String) -> Array:
	return ["scenes/wood", "woodcutting/groves/chop-grounded", "scenes/friends"]


func setup_world() -> void:
	sheet = "wood"
	add_target("chop", Rect2(20, 260, 500, 330), tap_scene, "Split")


func help_text() -> String:
	return "Every success splits a log for the pile. Tap when the needle is on gold to split two at once. A full pile pays a big bonus, and somebody always comes to pick it up."


func target_enabled(_id: String) -> bool:
	return running() and not finale()


func finale() -> bool:
	return finish_age < FINISH


func _count(step: float) -> int:
	return floori(step / scene.need() * 20.0 + 0.001)


func on_event(event: Dictionary) -> void:
	if not event.get("success", false): return
	var now := 20 if event.done else _count(scene.step)
	batch = maxi(1, now - pieces)
	pieces = now
	fly_age = 0.0
	if event.done:
		finish_age = 0.0
		pop_rewards(event.rewards, Vector2(PILE.x - 40, 360))


func sync_world() -> void:
	pieces = _count(scene.step)
	fly_age = 9.0
	finish_age = 9.0


func move_world(delta: float, _active: bool) -> bool:
	var was := finish_age
	fly_age += delta
	finish_age += delta
	if was < FINISH and finish_age >= FINISH: pieces = _count(scene.step)
	return fly_age < FLY + 0.2 or finish_age < FINISH + 0.1


# Rows of six, five, four, three and two.
func _spot(index: int) -> Vector2:
	var row := 0
	var wide := 6
	while index >= wide:
		index -= wide
		row += 1
		wide -= 1
	return PILE + Vector2((index - (wide - 1) * 0.5) * 55.0, -27.0 - row * 46.0)


func draw_world(active: bool) -> void:
	var away := Vector2.ZERO
	var walk := 0.0
	if finish_age < FINISH:
		# The bear thanks him and leaves with the whole pile.
		walk = clampf((finish_age - 1.3) / 1.6, 0.0, 1.0)
		var come := out(finish_age / 1.0)
		var leave := walk * walk * (east() - 277.0)
		var bear := Vector2(lerpf(east() + 163.0, 720.0, come) + leave, 602.0 - absf(sin(finish_age * 9.0)) * 10.0)
		if walk > 0.0: away = Vector2(leave, -26.0 - absf(sin(finish_age * 9.0)) * 10.0)
		shadow(Vector2(bear.x, 600), 110)
		put("friends/bear", bear, 1.35, 0.0, Color.WHITE, walk <= 0.0)
	else: shadow(PILE + Vector2(0, 2), 170, 0.14)
	for index in pieces:
		var home := _spot(index)
		if index >= pieces - batch and fly_age < FLY:
			var t := fly_age / FLY
			home = Vector2(BLOCK.x, BLOCK.y - 120).lerp(home, t) - Vector2(0, sin(t * PI) * 150.0)
			put("logend", home, 1.0, t * 8.0)
			continue
		var bump := 0.0
		if fly_age > FLY and fly_age < FLY + 0.16: bump = sin((fly_age - FLY) / 0.16 * PI) * 4.0
		put("logend", home + away - Vector2(0, bump), 1.0, index * 0.7)
	shadow(BLOCK, 88)
	put("block", BLOCK)
	if hit and hit_age < 0.5:
		var t := hit_age / 0.5
		for side: float in [-1.0, 1.0]:
			put("half-r" if side > 0 else "half-l", BLOCK + Vector2(side * (24 + 120 * t), -138 - sin(t * PI) * 60 + 90 * t * t), 0.9, side * t * 2.6, Color(1, 1, 1, 1.0 - t * t))
		for index in 5: put("chip", BLOCK + Vector2((index - 2) * 60.0 * t, -130 - sin(t * PI) * (70 + index * 14)), 1.0, t * 9.0 + index)
	else:
		var wobble := sin(hit_age * 40.0) * 0.12 * maxf(0.0, 1.0 - hit_age / 0.5) if not hit else 0.0
		put("log", BLOCK - Vector2(0, 76), spring((hit_age - 0.5) / 0.25) if hit else 1.0, wobble)
	worker("chop", BLOCK + Vector2(-104, 4), 236.0)
	if active and finish_age > FINISH: gauge(Vector2(96, 316), 50, active)
	goal(216, "%s of 20 pieces" % (pieces if finish_age > FINISH else 20))
