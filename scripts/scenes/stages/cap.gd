extends "res://scripts/scenes/scene_stage.gd"

# The level cap turns out to be a real cap. It breaks. A tougher one lands,
# and the number on it is a little higher every time.

const SPOT := Vector2(610, 520)
const FINISH := 3.0
# Where the number sits on each cap, measured from its foot.
const FACES := [Vector2(-52, -98), Vector2(0, -128), Vector2(0, -62), Vector2(-4, -76), Vector2(0, -92)]
const DUST := ["#c3c9d6", "#8a95a5", "#ffe694", "#b99aec", "#ffb458"]

var ratio := 0.0
var finish_age := 9.0
var shown_round := 0


static func pictures(_id: String) -> Array:
	return ["scenes/fight", "barriers/workers/punch", "scenes/poses"]


func setup_world() -> void:
	sheet = "fight"
	add_target("punch", Rect2(180, 250, 700, 340), tap_scene, "Punch now")


func help_text() -> String:
	return "The cap says 99. Punch it until it breaks and the next one says a little more. Tap when the needle is on gold to punch twice as hard. Every broken cap pays a huge bonus."


func target_enabled(_id: String) -> bool:
	return running() and finish_age > FINISH


# The next number is up there long before the show is over.
func finale() -> bool:
	return finish_age < 1.5


func _catch_up() -> void:
	shown_round = scene.rounds
	ratio = scene.step / scene.need()


func on_event(event: Dictionary) -> void:
	if not event.get("success", false): return
	ratio = 1.0 if event.done else scene.step / scene.need()
	if event.done:
		finish_age = 0.0
		pop_rewards(event.rewards, Vector2(300, 340))


func sync_world() -> void:
	finish_age = 9.0
	_catch_up()


func move_world(delta: float, _active: bool) -> bool:
	var was := finish_age
	finish_age += delta
	if was < 1.5 and finish_age >= 1.5: _catch_up()
	return finish_age < FINISH + 0.1


# 99, 99.1 up to 99.9, then 99.91. It gets closer to 100 for ever.
static func number(round_index: int) -> String:
	if round_index <= 0: return "99"
	var nines := floori((round_index - 1) / 9.0)
	return "99." + "9".repeat(mini(nines, 4)) + str((round_index - 1) % 9 + 1)


func draw_world(active: bool) -> void:
	# A block of stone holds it at punching height.
	draw_rect(Rect2(SPOT.x - 150, SPOT.y - 6, 300, 84), INK)
	draw_rect(Rect2(SPOT.x - 141, SPOT.y + 3, 282, 66), Color("#8f96a6"))
	draw_rect(Rect2(SPOT.x - 141, SPOT.y + 3, 282, 15), Color("#c3c9d6"))
	draw_rect(Rect2(SPOT.x + 96, SPOT.y + 18, 45, 51), Color("#626978"))
	var kind := shown_round % 5
	if finish_age < 1.5:
		for index in 14:
			var way := Vector2.from_angle(index * 2.399) * (190.0 + (index * 57) % 210)
			var t := finish_age
			put("chunk%d" % (index % 3), SPOT + Vector2(0, -90) + way * t + Vector2(0, -160.0 * t + 620.0 * t * t), 1.1 - t * 0.3, t * (4.0 + index % 5) * (1.0 if index % 2 else -1.0), Color(DUST[kind]).lerp(Color.WHITE, 0.25))
		burst(SPOT + Vector2(0, -90), finish_age / 0.9, 3.0)
		if finish_age > 0.35: label("Cap raised!", Vector2(570, 340), 72, Color("#a0ff53"), clampf((finish_age - 0.35) * 5.0, 0.0, 1.0) * (1.0 - smoothstep(1.2, 1.5, finish_age)))
	else:
		var fall := clampf((finish_age - 1.7) / 0.4, 0.0, 1.0) if finish_age < FINISH else 1.0
		var drop := (1.0 - fall * fall) * -640.0
		var thud := maxf(0.0, 1.0 - (finish_age - 2.1) / 0.35) if finish_age >= 2.1 and finish_age < FINISH else 0.0
		var shake := Vector2(sin(hit_age * 74.0) * 13.0 * maxf(0.0, 1.0 - hit_age / 0.35), 0) if hit else Vector2.ZERO
		if finish_age < FINISH: shake = Vector2.ZERO
		if finish_age < 1.7: return _draw_rest(active)
		var at := SPOT + Vector2(0, 2 + drop) + shake
		put("cap%d" % kind, at, 1.0, 0.0, Color.WHITE, false, Vector2(1.0 + 0.10 * thud, 1.0 - 0.16 * thud))
		var middle: Vector2 = at + FACES[kind]
		var text := number(shown_round)
		var stage := clampi(ceili(ratio * 3.999) - 1, -1, 2)
		if stage >= 0: put("crack%d" % stage, middle + Vector2(10, -6), 1.16)
		label(text, middle, 104 if text.length() < 5 else 84, Color.WHITE)
		if thud > 0.0:
			for side: float in [-1.0, 1.0]: put("puff", SPOT + Vector2(side * (170.0 + 60.0 * (1.0 - thud)), 60), 0.8, 0.0, Color(1, 1, 1, thud))
	_draw_rest(active)


func _draw_rest(active: bool) -> void:
	var hero := Vector2(338, 602)
	if finish_age < FINISH:
		var look_up := finish_age > 1.5
		pose("guard" if look_up and finish_age < 2.3 else ("flex" if finish_age < 1.5 else "front"), hero, 0.98)
	else: worker("punch", hero, 236.0)
	if active and finish_age > FINISH: gauge(Vector2(96, 318), 50, active)
	goal(216, "Caps broken: %s" % GameFormatting.compact_inventory_number(scene.rounds))
