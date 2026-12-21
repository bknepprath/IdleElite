extends "res://scripts/scenes/scene_stage.gd"

# The World Tree may only be chopped with the right form. He brings an axe to
# the paperwork instead. There is always more paperwork.

const TITLES := ["1-A", "1-B", "27", "27-B", "W-2", "404", "0", "X-9", "9-C", "3.14", "???", "1-A"]
const TREE := Vector2(708, 588)
const FINISH := 3.0

var gone := 0
var cut_age := 9.0
var finish_age := 9.0
var titles := []
var pile_age := 9.0


static func pictures(_id: String) -> Array:
	return ["scenes/wood", "woodcutting/groves/chop-grounded"]


func setup_world() -> void:
	sheet = "wood"
	add_target("chop", Rect2(20, 260, 560, 330), tap_scene, "Chop the form")


func help_text() -> String:
	return "Every success chops one form in half. Tap when the needle is on gold to chop two. An empty desk gets you a big bonus and a slightly bigger pile."


func target_enabled(_id: String) -> bool:
	return running() and finish_age > FINISH


# A new pile of forms arrives a little earlier.
func finale() -> bool:
	return finish_age < FINISH - 0.5


func on_event(event: Dictionary) -> void:
	if not event.get("success", false): return
	var now := int(scene.need()) if event.done else floori(scene.step)
	titles = []
	for index in range(gone, maxi(gone + 1, now)): titles.append(_title(index))
	gone = now
	cut_age = 0.0
	if event.done:
		finish_age = 0.0
		pop_rewards(event.rewards, Vector2(330, 350))


func sync_world() -> void:
	gone = floori(scene.step)
	cut_age = 9.0
	pile_age = 9.0
	finish_age = 9.0


func move_world(delta: float, _active: bool) -> bool:
	var was := finish_age
	cut_age += delta
	finish_age += delta
	if was < FINISH - 0.5 and finish_age >= FINISH - 0.5:
		gone = floori(scene.step)
		pile_age = 0.0
	pile_age += delta
	return cut_age < 1.2 or finish_age < FINISH + 0.1 or pile_age < 0.6


func _title(index: int) -> String:
	return TITLES[(index + scene.rounds * 5) % TITLES.size()]


func draw_world(active: bool) -> void:
	var glad := finish_age < FINISH
	var sway := sin(clock * (7.0 if glad else 1.2)) * (0.05 if glad else 0.012)
	shadow(TREE, 120)
	put("worldtree", TREE, 1.04, sway)
	var desk := Vector2(356, 594)
	shadow(desk, 160)
	put("desk", desk)
	var top := desk.y - 116.0
	var left := maxi(0, int(scene.need()) - gone)
	var drop := lerpf(-150.0, 0.0, out(pile_age / 0.45)) if pile_age < 0.45 else 0.0
	# What still has to be chopped, piled up at the back of the desk.
	var sheets := maxi(0, left - 1) * 2
	for index in sheets:
		var sheet_y := top - index * 9.0 + drop
		var tone := Color("#fffaf0") if index % 3 else Color("#efe2c4")
		var x := 414.0 + ((index * 37) % 11) - 5.0
		draw_rect(Rect2(x - 4, sheet_y - 13, 112, 15), INK)
		draw_rect(Rect2(x, sheet_y - 9, 104, 7), tone)
	if left > 0 and finish_age > FINISH - 0.5:
		var slide := out(cut_age / 0.35) if cut_age < 0.35 else 1.0
		var at := Vector2(lerpf(470.0, 330.0, slide), top + drop)
		put("form", at, 0.94)
		label(_title(gone), at - Vector2(0, 130), 48)
	for index in titles.size():
		if cut_age > 1.1: break
		var t := cut_age / 1.1
		for side: float in [-1.0, 1.0]:
			var at := Vector2(330 + side * (30.0 + 170.0 * t) + index * 40.0, top - 98 - sin(minf(1.0, t * 1.4) * PI) * 120.0 + 300.0 * t * t)
			put("form-r" if side > 0 else "form-l", at, 0.94, side * t * 1.8, Color(1, 1, 1, 1.0 - t * t * t))
	worker("chop", Vector2(192, 602), 236.0)
	if active and finish_age > FINISH: gauge(Vector2(92, 316), 50, active)
	if glad:
		bubble(Rect2(560, 196, 312, 88), TREE + Vector2(-20, -200))
		label("Approved!", Vector2(716, 240), 48, Color("#a0ff53"))
	else:
		label(counted(left, "form") + " left", Vector2(330, 216), 48)
