extends "res://scripts/scenes/scene_stage.gd"

# The backup bank keeps its money in a safe, inside a safe, inside a safe.

const BODIES := ["safe-body", "safe-body2", "safe-body3"]
const DOORS := ["safe-door", "safe-door2", "safe-door3"]
const CENTER := Vector2(500, 420)
const INNER := 0.46
const OPEN_TIME := 1.35

var open_age := 9.0
var layer := 0


static func pictures(_id: String) -> Array:
	return ["scenes/thieving", "barriers/workers/crowbar"]


func setup_world() -> void:
	sheet = "thieving"
	add_target("dial", Rect2(330, 240, 340, 370), tap_scene, "Turn the dial")


func help_text() -> String:
	return "Inside every safe is another safe. Tap when the needle is in the gold part to be twice as fast. Every safe pays, and nobody knows how deep it goes."


func target_enabled(_id: String) -> bool:
	return running() and open_age > OPEN_TIME


func on_event(event: Dictionary) -> void:
	if event.get("done", false):
		open_age = 0.0
		pop_rewards(event.rewards, Vector2(760, 470))


func sync_world() -> void:
	open_age = 9.0
	layer = scene.rounds


func move_world(delta: float, _active: bool) -> bool:
	open_age += delta
	if open_age >= OPEN_TIME: layer = scene.rounds
	return open_age < OPEN_TIME + 0.2


func draw_world(active: bool) -> void:
	var open := smoothstep(0.0, 0.35, open_age) if open_age < OPEN_TIME else 0.0
	var dive := smoothstep(0.45, OPEN_TIME, open_age) if open_age < OPEN_TIME else 0.0
	var zoom := lerpf(1.0, 1.0 / INNER, dive)
	shadow(CENTER + Vector2(0, 178), 168)
	_draw_safe(layer, zoom, open, active)
	worker("crowbar", Vector2(226, 604), 226.0)
	label("Safe %d" % (scene.rounds + 1), Vector2(172, 240), 52, GOLD)
	dots(Vector2(740, 240), int(scene.need()), scene.step)


func _draw_safe(number: int, zoom: float, open: float, active: bool) -> void:
	var skin := number % 3
	var foot := CENTER + Vector2(0, 178) * zoom
	put(BODIES[skin], foot, zoom)
	var next := (number + 1) % 3
	if open > 0.0:
		var inner_zoom := zoom * INNER
		var inner_foot := CENTER + Vector2(0, 178) * inner_zoom
		put(BODIES[next], inner_foot, inner_zoom)
		put(DOORS[next], CENTER + Vector2(-131, 3) * inner_zoom, inner_zoom)
		put("handle", CENTER + Vector2(0, 3) * inner_zoom, 0.62 * inner_zoom)
	if open_age < OPEN_TIME and open >= 1.0 and zoom > 1.6: return
	var hinge := CENTER + Vector2(-131, 3) * zoom
	put(DOORS[skin], hinge, zoom, 0.0, Color.WHITE.darkened(0.25 * open), false, Vector2(lerpf(1.0, -0.32, open), 1.0))
	if open > 0.05: return
	put("handle", CENTER + Vector2(0, 3), 0.62, TAU * phase() + scene.step * 1.9)
	if active: gauge(CENTER + Vector2(0, 3), 92, active)
