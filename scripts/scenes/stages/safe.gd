extends "res://scripts/scenes/scene_stage.gd"

# One safe after the other. The dial is the timing game: tap while the needle
# is in the gold part and the next number falls twice as fast.

const SKINS := {
	"crack-snack-safe": {"body": "safe-body", "door": "safe-door", "loot": "cookies", "loot_y": 0.0},
	"practice-cracking-vault": {"body": "safe-body2", "door": "safe-door2", "loot": "gold", "loot_y": 0.0},
	"crack-dimensional-vault": {"body": "safe-body3", "door": "safe-door3", "loot": "galaxy", "loot_y": -112.0},
}
const STAND := Vector2(540, 604)
const OPEN_TIME := 2.0

var look := {}
var open_age := 9.0


static func pictures(_id: String) -> Array:
	return ["scenes/thieving", "barriers/workers/crowbar"]


func setup_world() -> void:
	sheet = "thieving"
	look = SKINS[scene.id]
	add_target("dial", Rect2(360, 250, 360, 350), tap_scene, "Turn the dial")


func help_text() -> String:
	return "Every success finds one number. Tap when the needle is in the gold part of the dial: the next success finds more. The last number opens the safe."


func target_enabled(_id: String) -> bool:
	return running() and open_age > OPEN_TIME


func on_event(event: Dictionary) -> void:
	if event.get("done", false):
		open_age = 0.0
		pop_rewards(event.rewards, Vector2(760, 470))


func sync_world() -> void:
	open_age = 9.0


func move_world(delta: float, _active: bool) -> bool:
	open_age += delta
	return open_age < OPEN_TIME + 0.5


func draw_world(active: bool) -> void:
	var slide := 0.0
	var open := 0.0
	if open_age < OPEN_TIME:
		open = smoothstep(0.0, 0.35, open_age)
		slide = -(east() + 3.0) * pow(clampf((open_age - 1.45) / 0.5, 0.0, 1.0), 2.0)
		if open_age > 1.95:
			open = 0.0
			slide = east() - 197.0
	elif open_age < OPEN_TIME + 0.45: slide = (east() - 197.0) * pow(1.0 - (open_age - OPEN_TIME) / 0.45, 3.0)
	var foot := STAND + Vector2(slide, 0)
	shadow(foot + Vector2(0, -4), 165)
	put(look.body, foot)
	if open > 0.0:
		var bob := Vector2(0, float(look.loot_y))
		put(look.loot, foot + Vector2(0, -46) + bob, 0.92 * spring(open_age / 0.5), clock * 0.8 if look.loot == "galaxy" else 0.0)
		burst(foot + Vector2(0, -160), open_age / 0.9, 2.0)
	var kick := Vector2(sin(hit_age * 60.0) * 5.0 * maxf(0.0, 1.0 - hit_age / 0.22), 0)
	var hinge := foot + Vector2(-131, -175) + kick
	put(look.door, hinge, 1.0, 0.0, Color.WHITE.darkened(0.25 * open), false, Vector2(lerpf(1.0, -0.32, open), 1.0))
	if open < 0.05:
		put("handle", hinge + Vector2(131, 0), 0.62, TAU * phase() + scene.step * 1.9)
		if active and open_age > OPEN_TIME + 0.4: gauge(hinge + Vector2(131, 0), 92, active)
	worker("crowbar", Vector2(252, 610), 232.0)
	_draw_numbers(foot)
	_draw_status()


func _draw_numbers(foot: Vector2) -> void:
	var count := int(scene.need())
	dots(foot + Vector2(0, -362), count, scene.step if open_age > OPEN_TIME else float(count))


func _draw_status() -> void:
	var text := "%s opened" % GameFormatting.compact_inventory_number(scene.rounds)
	if scene.tapped: text = "Good ear!"
	elif scene.rounds == 0 and running(): text = "Tap on gold"
	label(text, Vector2(196, 232), 48, GOLD if scene.tapped else Color.WHITE)
