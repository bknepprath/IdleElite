extends "res://scripts/scenes/scene_stage.gd"

# Something in this sack does not want to be in there. Punch until it comes
# out, then find out what it was. It is never the same thing twice in a row.

const BEAM := Vector2(566, 178)
const ROPE := 108.0
const FINISH := 3.4
const INSIDE := [
	["fight/chick1", "A chicken!", 1.0], ["thieving/f-sock", "One sock!", 1.7], ["friends/fox", "A fox!", 0.86], ["fight/sack", "Another sack!", 0.62],
	["build/duck", "A duck!", 1.3], ["thieving/f-tinycouch", "A tiny couch!", 1.8], ["friends/badger", "A badger!", 0.86], ["fight/pumpkin0", "A pumpkin!", 0.72],
	["wood/dino", "A dinosaur?!", 0.86], ["thieving/crew3", "A burglar!", 1.0], ["friends/porcupine", "Ouch!", 0.86], ["thieving/f-parrot", "A parrot!", 1.7],
	["build/arcade", "An arcade?!", 1.0], ["friends/hound", "Good dog!", 0.86], ["thieving/alien", "Uh oh!", 0.72], ["wood/stump-meh", "A stump!", 0.7],
]

var swing := 0.0
var speed := 0.0
var damage := 0.0
var finish_age := 9.0
var inside := 0


static func pictures(_id: String) -> Array:
	return ["scenes/fight", "barriers/workers/punch", "scenes/poses", "scenes/friends", "scenes/thieving"]


func setup_world() -> void:
	sheet = "fight"
	add_target("punch", Rect2(180, 240, 620, 350), tap_scene, "Punch now")


func help_text() -> String:
	return "Every success hits the sack. Tap when the needle is on gold to hit twice as hard. Once it bursts you get a bonus and finally see what was wriggling in there."


func target_enabled(_id: String) -> bool:
	return running() and not finale()


func finale() -> bool:
	return finish_age < FINISH


func on_event(event: Dictionary) -> void:
	if not event.has("success"): return
	if event.success:
		speed = 5.4 if event.tapped else 3.9
		damage = 1.0 if event.done else scene.step / scene.need()
	if event.done:
		inside = (scene.rounds * 7 + 4) % INSIDE.size()
		finish_age = 0.0
		pop_rewards(event.rewards, Vector2(240, 330))


func sync_world() -> void:
	swing = 0.0
	speed = 0.0
	finish_age = 9.0
	damage = scene.step / scene.need()


func move_world(delta: float, _active: bool) -> bool:
	var was := finish_age
	finish_age += delta
	if was < FINISH and finish_age >= FINISH: damage = scene.step / scene.need()
	speed += (-26.0 * swing - 1.5 * speed) * delta
	swing += speed * delta
	return absf(swing) > 0.002 or absf(speed) > 0.01 or finish_age < FINISH + 0.6


func draw_world(active: bool) -> void:
	var burst_open := finish_age < FINISH
	var angle := -swing * 0.34
	var top := BEAM + Vector2(0, ROPE).rotated(angle)
	var arrive := spring((finish_age - FINISH) / 0.5) if finish_age < FINISH + 0.5 and not burst_open else 1.0
	if not burst_open: top = BEAM + Vector2(0, ROPE * arrive - (1.0 - arrive) * 300.0).rotated(angle)
	draw_line(BEAM - Vector2(70, 4), BEAM + Vector2(70, -4), INK, 24, true)
	draw_line(BEAM - Vector2(66, 4), BEAM + Vector2(66, -4), Color("#c98a45"), 12, true)
	shadow(Vector2(top.x, 600), 86)
	rope(BEAM, top + Vector2(0, 8), 0.0)
	var wriggle := 1.0 + damage * 1.6
	put("sack-open" if burst_open else "sack", top, 1.0, angle, Color.WHITE, false, Vector2(1.0 + 0.06 * sin(hit_age * 30.0) * maxf(0.0, 1.0 - hit_age / 0.4), 1.0))
	if not burst_open:
		# Whatever is in there keeps looking for a way out.
		for index in 2:
			var t := clock * (1.3 + index * 0.7) * wriggle + index * 2.0
			var place := Vector2(sin(t) * 34.0, 128.0 + cos(t * 0.8) * 54.0)
			var out_by := 0.5 + 0.5 * sin(t * 2.1)
			if out_by > 0.35: put("lump", top + place.rotated(angle), 0.5 + 0.5 * out_by, angle + sin(t) * 0.8)
		if damage > 0.55:
			var shake := sin(clock * 30.0) * 5.0
			label("?!" if damage > 0.8 else "?", top + Vector2(116 + shake, 34), 64, GOLD)
	if hit and hit_age < 0.45 and not burst_open:
		put("puff", top + Vector2(-92.0 - hit_age * 60.0, 130.0), 0.8 + hit_age, 0.0, Color(1, 1, 1, 1.0 - hit_age / 0.45))
	var hero := Vector2(406, 600)
	if burst_open:
		var thing: Array = INSIDE[inside]
		var t := clampf(finish_age / 0.7, 0.0, 1.0)
		var land := Vector2(764, 596 - below(thing[0], float(thing[2])))
		var leave := clampf((finish_age - 2.7) / 0.7, 0.0, 1.0)
		var at := (top + Vector2(0, 170)).lerp(land, t) - Vector2(0, sin(t * PI) * 170.0)
		if t >= 1.0: at = land + Vector2(leave * 260.0, -absf(sin((finish_age - 0.7) * 7.0)) * 22.0 * (1.0 if leave > 0.0 else maxf(0.0, 1.5 - finish_age)))
		if t >= 1.0: shadow(Vector2(at.x, 598), 60)
		put(thing[0], at, float(thing[2]) * minf(1.0, 0.4 + t), (1.0 - t) * 5.0, Color.WHITE, str(thing[0]).begins_with("friends") and leave <= 0.0)
		burst(top + Vector2(0, 150), finish_age / 0.8, 2.2)
		for index in 4: put("puff", top + Vector2((index - 1.5) * 60.0 * (1.0 + finish_age), 170.0 - absf(index - 1.5) * 20.0), 0.9 + finish_age * 0.6, index * 1.4, Color(1, 1, 1, clampf(1.0 - finish_age / 0.7, 0.0, 1.0)))
		if t > 0.8: label(thing[1], Vector2(clampf(764.0, 0.0, 890.0 - text_width(thing[1], 56) * 0.5), 384), 56, Color.WHITE, clampf((finish_age - 0.56) * 5.0, 0.0, 1.0) * (1.0 - leave))
		pose("cheer" if finish_age > 0.7 and not str(thing[1]) in ["Uh oh!", "Ouch!"] else "guard", hero + Vector2(-60, 0), 0.96)
	else:
		worker("punch", hero, 236.0)
	if active and not burst_open: gauge(Vector2(96, 318), 50, active)
	goal(216, "Sack %d" % (scene.rounds + (0 if burst_open else 1)))
