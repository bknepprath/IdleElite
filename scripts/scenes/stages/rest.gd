extends "res://scripts/scenes/scene_stage.gd"

# A place to rest. Every completed rest makes it cosier, three pieces of
# furniture make it cosy for good, and at full comfort a friend drops by.

# Furniture: atlas name, where it stands and its size. Things on the ground have
# their price somewhere on them, because something else stands behind or on them.
const LOOKS := {
	"wrap-hands": {"foot": 208, "hands": true, "friend": "hound", "props": [["bucket", 122, 446, 0.9], ["towels", 262, 392, 0.86], ["bell", 762, 446, 0.92]]},
	"catch-breath-between-rounds": {"foot": 231, "friend": "boarlet", "props": [["towels", 150, 446, 1.0], ["bucket", 640, 420, 0.8], ["fan", 772, 446, 1.0]]},
	"shake-out-the-gloves": {"foot": 235, "friend": "ram", "props": [["dumbbell", 178, 446, 1.0], ["trophy", 640, 398, 0.9], ["fan", 780, 446, 1.0]]},
	"ice-the-bruises": {"foot": 236, "friend": "bear", "props": [["radio", 138, 446, 0.95], ["shield", 268, 372, 0.8], ["trophy", 772, 446, 1.05]]},
	"slow-shadow-boxing": {"foot": 235, "friend": "wolf", "props": [["bell", 140, 446, 1.0], ["radio", 646, 414, 0.82], ["umbrella", 780, 446, 0.92]]},
	"count-the-coins": {"foot": 235, "friend": "badger", "props": [["crate", 116, 446, 0.92], ["lantern", 250, 420, 1.0], ["pillows", 764, 446, 1.05]]},
	"hide-in-plain-sight": {"foot": 235, "friend": "fox", "props": [["sign", 158, 446, 1.0], ["rug", 700, 452, 0.9, 654], ["lantern", 800, 420, 1.0]]},
	"case-the-quiet-corner": {"foot": 230, "tint": "#e8b98a", "friend": "lynx", "props": [["teapot", 156, 446, 1.0], ["clock", 640, 400, 0.9], ["plant", 778, 446, 1.0]]},
	"lay-low-until-morning": {"foot": 224, "tint": "#7d7fb5", "friend": "wolf-ash", "props": [["lantern", 108, 440, 1.1], ["pillows", 238, 446, 0.85], ["teapot", 772, 446, 1.0]]},
	"nap-behind-the-market-stall": {"foot": 227, "tint": "#c9a6c9", "friend": "hound-stone", "props": [["rug", 210, 454, 1.0, 264], ["clock", 128, 420, 0.95], ["plant", 776, 446, 1.05]]},
	"sharpen-the-pencil": {"foot": 235, "friend": "pangolin", "props": [["mug", 124, 446, 0.92], ["helmet", 258, 410, 0.85], ["radio", 768, 446, 0.95]]},
	"sit-on-the-toolbox": {"foot": 226, "friend": "hound", "props": [["lunchbox", 160, 446, 1.0], ["umbrella", 664, 430, 0.86], ["mug", 792, 446, 0.95]]},
	"sweep-the-worksite": {"foot": 236, "friend": "badger-ash", "props": [["helmet", 108, 446, 0.95], ["fan", 248, 420, 0.88], ["lunchbox", 764, 446, 1.0]]},
	"inspect-the-blueprints-again": {"foot": 227, "tint": "#ffd9a0", "friend": "porcupine", "props": [["lantern", 140, 446, 1.1], ["crate", 648, 400, 0.8], ["mug", 784, 446, 1.0]]},
	"measure-twice-again": {"foot": 222, "friend": "tortoise", "props": [["radio", 156, 446, 1.0], ["clock", 640, 392, 0.88], ["umbrella", 786, 446, 0.95]]},
	"lean-on-the-axe": {"foot": 216, "friend": "fox", "props": [["mushrooms", 122, 446, 0.92], ["birdhouse", 262, 404, 0.92], ["basket", 764, 446, 1.0]]},
	"snack-on-trail-mix": {"foot": 217, "tint": "#f3e6b5", "friend": "bear", "props": [["campfire", 158, 446, 1.05], ["umbrella", 672, 430, 0.84], ["basket", 790, 446, 0.92]]},
	"oil-the-axe-handle": {"foot": 220, "friend": "boarlet", "props": [["kettle", 156, 446, 1.0], ["birdhouse", 646, 398, 0.9], ["mushrooms", 780, 446, 1.0]]},
	"stretch-the-splinters-out": {"foot": 219, "tint": "#ffcf9a", "friend": "ram", "props": [["blanket", 192, 454, 0.98, 110], ["basket", 252, 442, 0.8], ["campfire", 772, 446, 1.05]]},
	"rest-under-the-stump": {"foot": 217, "tint": "#93a0c9", "friend": "tortoise", "props": [["hammock", 176, 446, 0.95], ["lantern", 690, 400, 0.95], ["campfire", 790, 446, 1.0]]},
}
# What drifts out of a piece of furniture while somebody rests.
const MOODS := {"radio": "note", "teapot": "steam", "mug": "steam", "kettle": "steam", "campfire": "spark", "bell": "note"}
const FLOOR := 446.0
const HERO := Vector2(456, 448)
const FRIEND := Vector2(622, 452)

var look := {}
var ages := {}
var friend_in := 0.0
var hero: Texture2D


func shows_upgrade_row() -> bool:
	return false


func help_text() -> String:
	return "Every rest makes this place cosier, up to +50% stamina. Comfort fades when nobody rests here. Tap an outline to furnish the place. Each piece adds +15% for good. With all three, it never gets cold."


static func pictures(_id: String) -> Array:
	return ["scenes/rest", "scenes/friends"]


func setup_world() -> void:
	sheet = "rest"
	look = LOOKS.get(scene.id, LOOKS["wrap-hands"])
	card.bg.self_modulate = Color(str(look.get("tint", "#ffffff")))
	hero = host.visual_texture_cache._texture_or_visual_fallback(str(card.action.art))
	for index in look.props.size():
		var prop: Array = look.props[index]
		var span := art_size(prop[0]) * float(prop[3])
		var rect := Rect2(Vector2(prop[1], prop[2]) - Vector2(span.x * 0.5, span.y), span).grow(12)
		if index < scene.rules.upgrades.size():
			add_target(str(scene.rules.upgrades[index].id), rect, buy.bind(str(scene.rules.upgrades[index].id)), str(scene.rules.upgrades[index].name))


func sync_world() -> void:
	friend_in = 1.0 if scene.comfort >= Rules.COMFORT_MAX else 0.0
	ages.clear()


# An outline that costs too much lets the tap through to the card.
func target_enabled(id: String) -> bool:
	return host._scene_runtime().can_buy(scene.skill, scene.id, id)


func on_event(event: Dictionary) -> void:
	if event.has("bought"): ages[event.bought] = 0.0
	if event.get("success", false):
		pop("+%s" % GameFormatting.info_chip_number(host._scene_runtime().rest_stamina(scene, card.action)), HERO + Vector2(150, -120), "stamina")


func move_world(delta: float, active: bool) -> bool:
	var target := 1.0 if scene.comfort >= Rules.COMFORT_MAX else 0.0
	var walking := friend_in != target
	friend_in = move_toward(friend_in, target, delta / 1.3)
	for id: String in ages: ages[id] += delta
	return walking or active or ages.values().any(func(age): return age < 1.0)


func draw_world(active: bool) -> void:
	for index in look.props.size(): _draw_prop(index, active)
	var breath := sin(clock * (2.4 if active else 1.3)) * (0.018 if active else 0.008)
	var spot := HERO
	if look.has("hands"): spot += Vector2(0, -34.0 + sin(clock * 2.0) * 4.0)
	else: shadow(HERO + Vector2(0, -2), 96)
	draw_set_transform(origin + spot * unit, 0.0, Vector2(1.0 - breath * 0.5, 1.0 + breath) * unit)
	draw_texture_rect(hero, Rect2(-138, -276.0 * float(look.foot) / 256.0, 276, 276), false)
	reset()
	if friend_in > 0.0: _draw_friend()
	_draw_comfort()


func _draw_prop(index: int, active: bool) -> void:
	var prop: Array = look.props[index]
	var at := Vector2(prop[1], prop[2])
	var zoom := float(prop[3])
	var span := art_size(prop[0]) * zoom
	var entry: Dictionary = scene.rules.upgrades[index] if index < scene.rules.upgrades.size() else {}
	if entry.is_empty(): return
	var flat: bool = prop[0] in ["rug", "blanket"]
	if scene.level(entry.id) > 0:
		var age: float = ages.get(entry.id, 9.0)
		var name: String = prop[0]
		if name == "campfire" and fmod(clock, 0.5) > 0.25: name = "campfire2"
		if not flat: shadow(at + Vector2(0, -4), span.x * 0.42)
		put(name, at, zoom * spring(age / 0.4), sin(clock * 5.0) * 0.03 if name == "bell" and active else 0.0)
		burst(at - Vector2(0, span.y * 0.5), age / 0.7, 1.2)
		if active and MOODS.has(prop[0]): _draw_mood(MOODS[prop[0]], at - Vector2(0, span.y * 0.92), index)
		return
	# Not bought yet: the outline of what could stand here and its price.
	var price := scene.cost(entry.id)
	var rich: bool = host.material_runtime.amount(price.id) + 0.0001 >= float(price.amount)
	put(str(prop[0]) + "~", at, zoom, 0.0, Color(1, 1, 1, 0.86 + 0.14 * sin(clock * 3.0) if rich else 0.55))
	var tag := Vector2(at.x, at.y - (74.0 if span.y > 150.0 else span.y * 0.5))
	if flat: tag = Vector2(prop[4], at.y - 26.0)
	priced(price.id, str(int(price.amount)), tag, GOLD if rich else Color.WHITE)


func _draw_mood(what: String, at: Vector2, index: int) -> void:
	for copy in 2:
		var t := fmod(clock * 0.42 + copy * 0.5 + index * 0.31, 1.0)
		var place := at + Vector2(sin(t * 6.0 + copy) * 16.0 + 10.0, -78.0 * t)
		put(what, place, 0.65 + 0.35 * t, sin(t * 5.0) * 0.2, Color(1, 1, 1, sin(t * PI)))


func _draw_friend() -> void:
	var t := smoothstep(0.0, 1.0, friend_in)
	var start := Vector2(1040, FRIEND.y)
	var at := start.lerp(FRIEND, t)
	var hop := absf(sin(friend_in * PI * 7.0)) * 13.0 if friend_in < 1.0 else 0.0
	var breath := sin(clock * 1.7) * 0.02 if friend_in >= 1.0 else 0.0
	shadow(at + Vector2(0, -4), 78)
	put("friends/" + str(look.friend), at - Vector2(0, hop), 0.82, 0.0, Color.WHITE, true, Vector2(1.0, 1.0 + breath))
	if friend_in >= 1.0:
		var beat := fmod(clock * 0.35, 1.0)
		put("heart", at + Vector2(-58, -92 - 60 * beat), 0.6 + 0.3 * beat, 0.0, Color(1, 1, 1, sin(beat * PI)))


func _draw_comfort() -> void:
	var gain := roundi((scene.rest_multiplier() - 1.0) * 100.0)
	var text := "+%d%%" % gain
	var start := 450.0 - (Rules.COMFORT_MAX * 46.0 + text_width(text) + 14.0) * 0.5
	for index in Rules.COMFORT_MAX:
		var filled := index < scene.comfort
		var beat := 1.0 + 0.22 * maxf(0.0, 1.0 - hit_age / 0.3) if filled and index == scene.comfort - 1 and hit else 1.0
		put("heart" if filled else "heart~", Vector2(start + 23 + index * 46.0, 212), 0.92 * beat)
	label(text, Vector2(start + Rules.COMFORT_MAX * 46.0 + 14.0 + text_width(text) * 0.5, 212), 48, GOLD if gain > 0 else Color.WHITE)
