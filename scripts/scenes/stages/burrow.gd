extends "res://scripts/scenes/scene_stage.gd"

# A town below the grass. Every room is dug first and furnished next, then
# somebody moves in. A full level opens the next one below it.

const ROOM := Vector2(262, 158)
const TOP := 262.0
const THINGS := ["bed", "kitchen", "shelf", "bathtub", "farm", "arcade"]
const TONES := ["#f0c987", "#b9dcd2", "#e9b7a0", "#bcd1ef", "#cfe0a2", "#d5bdea"]
const FINISH := 2.7

var done_steps := 0.0
var finish_age := 9.0
var town := 0
var work_age := 9.0


static func pictures(_id: String) -> Array:
	return ["scenes/build", "barriers/workers/crowbar", "barriers/workers/hammer", "scenes/thieving"]


func setup_world() -> void:
	sheet = "build"
	add_target("dig", Rect2(20, 260, 860, 336), tap_scene, "Dig")


func help_text() -> String:
	return "Two successes per room: one digs it, one furnishes it. Then somebody moves in. A full level pays a big bonus and opens the next one below."


func target_enabled(_id: String) -> bool:
	return not running()


func finale() -> bool:
	return finish_age < FINISH


func on_event(event: Dictionary) -> void:
	if not event.get("success", false): return
	work_age = 0.0
	if event.done:
		done_steps = scene.need()
		finish_age = 0.0
		pop_rewards(event.rewards, Vector2(450, 440))
	else: done_steps = scene.step


func sync_world() -> void:
	done_steps = scene.step
	town = scene.rounds
	finish_age = 9.0
	work_age = 9.0


func move_world(delta: float, _active: bool) -> bool:
	var was := finish_age
	finish_age += delta
	work_age += delta
	if was < FINISH and finish_age >= FINISH:
		done_steps = scene.step
		town = scene.rounds
	return finish_age < FINISH + 0.1 or work_age < 0.6


func _room(index: int, slide: float) -> Rect2:
	var place := Vector2(index % 3, floori(index / 3.0))
	return Rect2(Vector2(45.0 + place.x * 274.0, TOP + place.y * 168.0 + slide), ROOM)


func draw_world(active: bool) -> void:
	var slide := smoothstep(0.0, 1.0, (finish_age - 1.5) / 1.1) if finish_age < FINISH else 0.0
	_draw_level(done_steps, town, -slide * 344.0, active)
	if slide > 0.0:
		_draw_level(0.0, town + 1, (1.0 - slide) * 344.0, false)
		# The grass covers whatever scrolls away.
		draw_set_transform(Vector2.ZERO)
		var sky := _rounded_top()
		sky.append(Vector2(size.x - 3.0, 222.0 * unit))
		sky.append(Vector2(3.0, 222.0 * unit))
		var tones := PackedColorArray()
		for point in sky: tones.append(Color("#5fb3e6").lerp(Color("#8fcdee"), point.y / (222.0 * unit)))
		draw_polygon(sky, tones)
		reset()
		draw_rect(Rect2(west(), 218, east() - west(), 34), Color("#8fc75a"))
		draw_line(Vector2(west(), 252), Vector2(east(), 252), Color("#3f6b2a"), 6)
	label("Level %d" % (town + 1), Vector2(450, 214), 52, GOLD)


func _draw_level(steps: float, number: int, slide: float, active: bool) -> void:
	for index in 6:
		var rect := _room(index, slide)
		if rect.position.y > view.y or rect.end.y < 170.0: continue
		var part := steps / scene.need() * 12.0 - index * 2.0
		_draw_room(index, number, rect, part, number == scene.rounds and floori(steps / scene.need() * 6.0) == index)


func _draw_room(index: int, number: int, rect: Rect2, part: float, here: bool) -> void:
	var kind := (index + number * 5) % THINGS.size()
	if part < 1.0 and not here:
		# Still earth: a dashed plan of the room.
		var plan := rect.grow(-14)
		var dash := Color(1, 1, 1, 0.34)
		draw_dashed_line(plan.position, Vector2(plan.end.x, plan.position.y), dash, 5, 15)
		draw_dashed_line(Vector2(plan.end.x, plan.position.y), plan.end, dash, 5, 15)
		draw_dashed_line(plan.end, Vector2(plan.position.x, plan.end.y), dash, 5, 15)
		draw_dashed_line(Vector2(plan.position.x, plan.end.y), plan.position, dash, 5, 15)
		return
	var ready := clampf(part, 0.0, 1.0)
	var face := StyleBoxFlat.new()
	var space := rect.grow(-6)
	if part < 1.0:
		# The hole grows from the side he works on.
		space.size.x *= lerpf(0.62, 1.0, ready)
	face.bg_color = Color(TONES[kind]) if part >= 1.0 else Color("#4a3120")
	face.border_color = INK
	face.set_border_width_all(8)
	face.set_corner_radius_all(24)
	draw_style_box(face, space)
	if part >= 1.0:
		draw_rect(Rect2(space.position.x + 9, space.end.y - 28, space.size.x - 18, 19), Color(TONES[kind]).darkened(0.24))
		put("lamp", Vector2(space.get_center().x + 20, space.position.y + 6), 0.66, sin(clock * 1.4 + index) * 0.06)
	var ground := space.end.y - 20.0
	if part >= 2.0:
		var fresh := work_age if ceili(done_steps / scene.need() * 6.0) - 1 == index else 9.0
		put(THINGS[kind], Vector2(space.position.x + 164, ground), 0.76 * spring(fresh / 0.4))
		var hop := absf(sin(finish_age * 10.0 + index)) * 20.0 if finish_age < 1.5 else absf(sin(clock * 1.6 + index * 1.7)) * 3.0
		put("thieving/crew%d" % ((index + number) % 6), Vector2(space.position.x + 62, ground - hop), 0.70 * spring((fresh - 0.25) / 0.4) if fresh > 0.25 else 0.01)
	elif here:
		worker("hammer" if part >= 1.0 else "crowbar", Vector2(space.position.x + 70, ground + 2), 172.0)
		if part < 1.0 and (running() or hit_age < 0.4):
			for speck in 4:
				var t := fmod(clock * 1.3 + speck * 0.25, 1.0)
				draw_circle(Vector2(space.end.x - 20 - 60.0 * t, ground - 40 - sin(t * PI) * 40.0 + speck * 8.0), 8.0 * (1.0 - t) + 2.0, Color("#8f6642"), true, -1, true)
