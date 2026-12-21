extends "res://scripts/scenes/scene_stage.gd"

# Places that fill up by themselves, even while the game is closed. A success
# empties a full one. Without a full one, the worker helps the closest along.

const SKINS := {
	"thieves-hideout": {"more": ["barriers/workers/crowbar"], "sheet": "thieving", "tool": "crowbar", "word": "sacks", "floor": 520.0, "help": "Your crew sneaks out and comes back with loot, even while you are away. A success collects a full sack. With nobody back yet, you help the next one home. Tap a sack to choose it."},
	"sugar-maples": {"more": ["barriers/workers/hammer", "woodcutting/groves/trees"], "sheet": "wood", "tool": "hammer", "floor": 528.0, "help": "Sap drips into the buckets all by itself, even while you are away. A success empties a full bucket into the pan. With none full, you tap the next tree a little deeper. Tap a tree to choose it."},
	"barn-dojo": {"more": ["barriers/workers/punch"], "sheet": "fight", "tool": "punch", "floor": 526.0, "help": "The chickens train all by themselves, even while you are away. A success passes one that is ready and gives it a belt. With nobody ready, you train along and the next one gets there sooner. Tap a chicken to choose it."},
	"crab-pots": {"more": ["scenes/poses", "scenes/wood"], "sheet": "fishing", "lead": 0.0, "floor": 592.0, "help": "Crabs wander into the pots all by themselves, even while you are away. A success pulls up a full pot. With none full, you shake the bait, and the next one fills sooner. Tap a pot to choose it."},
	"anchor-tiny-boat-dock": {"more": ["scenes/poses", "scenes/fishing"], "sheet": "build", "floor": 588.0, "help": "Tiny boats sail in all by themselves, even while you are away. A success ties one up and unloads it. With no boat in, you wave, and the next one hurries up. Tap a boat to choose it."},
	"tiny-town": {"more": ["barriers/workers/hammer", "scenes/thieving"], "sheet": "build", "tool": "hammer", "floor": 520.0, "help": "Every house pays rent once in a while, even while you are away. A success collects from a house that is ready. With no rent due, you do repairs, and the next one pays sooner. Tap a house to choose it."},
}
const CREW := ["crew0", "crew1", "crew2", "crew3", "crew4", "crew5"]

var look := {}
var hero_x := 200.0
var flights: Array[Dictionary] = []
var pile := 0.0
var tend_age := 9.0
var tend_slot := -1


static func pictures(id: String) -> Array:
	return ["scenes/" + SKINS[id].sheet] + SKINS[id].get("more", [])


func setup_world() -> void:
	look = SKINS[scene.id]
	sheet = look.sheet
	for index in 12: add_target("slot%d" % index, Rect2(0, 0, 10, 10), tap_scene.bind(index), "Collect here")


func help_text() -> String:
	return look.help


func target_enabled(id: String) -> bool:
	return int(id.trim_prefix("slot")) < scene.stock.size()


func _slot(index: int) -> Vector2:
	var count := scene.stock.size()
	var room := minf(156.0, 620.0 / maxf(1.0, count - 0.4))
	return Vector2(544.0 + (index - (count - 1) * 0.5) * room, look.floor)


func _place_slots() -> void:
	for index in scene.stock.size(): move_target("slot%d" % index, Rect2(_slot(index) - Vector2(66, 190), Vector2(132, 200)))


func _hero_slot() -> int:
	var ready := scene.ready_slot()
	if ready >= 0: return ready
	var nearest := 0
	for index in scene.stock.size():
		if float(scene.stock[index]) > float(scene.stock[nearest]): nearest = index
	return nearest


func _hero_goal() -> float:
	return _slot(_hero_slot()).x - float(look.get("lead", 98.0))


func on_event(event: Dictionary) -> void:
	if event.has("bought"): _place_slots()
	if event.has("slot"):
		flights.append({"from": _slot(event.slot) - Vector2(0, 60), "age": 0.0, "slot": int(event.slot)})
		var over := _slot(event.slot) + Vector2(40, -150)
		# Above the water, next to the boat.
		if scene.id == "crab-pots": over = Vector2(over.x + (190.0 if over.x < 560.0 else -270.0), 356)
		pop_rewards(event.rewards, over)
	if event.has("tended"):
		tend_age = 0.0
		tend_slot = event.tended


func sync_world() -> void:
	flights.clear()
	pile = 0.0
	tend_age = 9.0
	_place_slots()
	hero_x = _hero_goal()


func move_world(delta: float, active: bool) -> bool:
	tend_age += delta
	for index in range(flights.size() - 1, -1, -1):
		flights[index].age += delta
		if flights[index].age > 0.7:
			flights.remove_at(index)
			pile = 1.0
			host._audio_director().play_production_delivery()
	pile = maxf(0.0, pile - delta * 3.0)
	var goal_x := _hero_goal()
	if hit_age > 0.28: hero_x = lerpf(hero_x, goal_x, 1.0 - exp(-delta * 8.0))
	# Slots visibly fill all the time, but slowly: a few pictures a second do.
	return not flights.is_empty() or pile > 0.0 or tend_age < 0.6 or (active and absf(hero_x - goal_x) > 1.0) or fmod(clock, 0.5) < delta or scene.full_slots() > 0


func draw_world(active: bool) -> void:
	for index in scene.stock.size(): call("_draw_" + scene.id.replace("-", "_"), index, _slot(index), clampf(float(scene.stock[index]) / scene.fill_seconds(), 0.0, 1.0), active)
	var own := "_hero_" + scene.id.replace("-", "_")
	if has_method(own): call(own, active)
	else: worker(look.tool, Vector2(hero_x, look.floor + 66.0), 214.0)
	call("_front_" + scene.id.replace("-", "_"))
	var ready := scene.full_slots()
	var text := "%d ready" % ready
	if ready == 0:
		var wait := INF
		for seconds: float in scene.stock: wait = minf(wait, scene.fill_seconds() - seconds)
		text = "Next in " + GameFormatting.countdown(ceili(wait / (1.0 + scene.effect("fill"))))
	label(text, Vector2(450, 214), 48, GOLD if ready > 0 else Color.WHITE)


# A ring that shows how long it still takes.
func timer(center: Vector2, ratio: float, radius := 30.0) -> void:
	draw_circle(center, radius + 7.0, INK, true, -1, true)
	draw_circle(center, radius, Color("#5d5348"), true, -1, true)
	if ratio > 0.01: draw_arc(center, radius * 0.5, -PI * 0.5, -PI * 0.5 + TAU * ratio, 32, GOLD, radius, true)


func ready_mark(at: Vector2, index: int, active: bool) -> void:
	var chosen := active and scene.ready_slot() == index
	arrow(at + Vector2(0, sin(clock * 6.0 + index) * 5.0), 0.0, GOLD if chosen else Color.WHITE, 1.0 if chosen else 0.8)


# ---- Thieves' hideout ----

func _draw_thieves_hideout(index: int, at: Vector2, ratio: float, active: bool) -> void:
	shadow(at, 52)
	put("stool", at, 0.86)
	var name: String = CREW[index % CREW.size()]
	if ratio >= 1.0:
		var hop := absf(sin(clock * 4.0 + index)) * 7.0
		put(name, at + Vector2(0, -52 - hop), 1.0)
		put("lootsack", at + Vector2(34, 8), 0.62, sin(clock * 3.0 + index) * 0.03)
		ready_mark(at - Vector2(0, 222), index, active)
		return
	if ratio > 0.86:
		# Nearly back: sneaking in behind the stool.
		put(name, at + Vector2(lerpf(120.0, 0.0, (ratio - 0.86) / 0.14), -40), 0.94, 0.0, Color(0.55, 0.5, 0.6, 0.85))
	timer(at - Vector2(0, 124), ratio, 30.0 * (1.0 + 0.25 * maxf(0.0, 1.0 - tend_age / 0.4) if tend_slot == index else 1.0))


func _front_thieves_hideout() -> void:
	var home := Vector2(84, 602)
	shadow(home, 74)
	put("lootsack", home, 1.12, 0.0, Color.WHITE, false, Vector2(1.0 + 0.12 * pile, 1.0 - 0.10 * pile))
	label(GameFormatting.compact_inventory_number(scene.rounds), home - Vector2(0, 178), 48, GOLD)
	for flight in flights:
		var t := clampf(flight.age / 0.7, 0.0, 1.0)
		var at: Vector2 = flight.from.lerp(home - Vector2(0, 90), t) - Vector2(0, sin(t * PI) * 130.0)
		put("lootsack", at + Vector2(0, 40), lerpf(0.62, 0.34, t), t * -5.0)


# ---- Tiny town ----

func _draw_tiny_town(index: int, at: Vector2, ratio: float, active: bool) -> void:
	var name := "house%d" % (index % 6)
	var zoom := 0.92 if scene.stock.size() < 5 else 0.76
	shadow(at, 74 * zoom)
	var bounce := 0.05 * maxf(0.0, 1.0 - tend_age / 0.35) if tend_slot == index else 0.0
	put(name, at, zoom, 0.0, Color.WHITE, false, Vector2(1.0 + bounce, 1.0 - bounce))
	var roof := at - Vector2(0, art_size(name).y * zoom)
	if ratio >= 1.0:
		var hop := absf(sin(clock * 3.6 + index)) * 12.0
		put("thieving/f-coin", roof - Vector2(0, 34 + hop), 0.9)
		if active and scene.ready_slot() == index: ready_mark(roof - Vector2(0, 98), index, active)
		return
	timer(roof - Vector2(0, 24), ratio, 24.0)


func _front_tiny_town() -> void:
	var home := Vector2(98, 602)
	shadow(home, 80)
	put("townhall", home, 0.84, 0.0, Color.WHITE, false, Vector2(1.0 + 0.08 * pile, 1.0 - 0.07 * pile))
	label(GameFormatting.compact_inventory_number(scene.rounds), home - Vector2(0, 206), 48, GOLD)
	for flight in flights:
		var t := clampf(flight.age / 0.7, 0.0, 1.0)
		var from: Vector2 = flight.from - Vector2(0, 130)
		put("thieving/f-coin", from.lerp(home - Vector2(0, 100), t) - Vector2(0, sin(t * PI) * 120.0), lerpf(0.9, 0.55, t), t * 9.0)


# ---- Sugar maples ----

func _draw_sugar_maples(index: int, at: Vector2, ratio: float, active: bool) -> void:
	var tall := 232.0 if scene.stock.size() < 5 else 206.0
	shadow(at, 70)
	var shake := sin(tend_age * 40.0) * 0.02 * (1.0 - tend_age / 0.4) if tend_slot == index and tend_age < 0.4 else sin(clock * 0.9 + index) * 0.006
	grove(3, at, tall, Color.WHITE, shake)
	var tap_at := at - Vector2(0, tall * 0.21)
	draw_line(tap_at + Vector2(-2, -4), tap_at + Vector2(20, -2), INK, 14, true)
	draw_line(tap_at + Vector2(0, -4), tap_at + Vector2(18, -2), Color("#c3ccd5"), 6, true)
	var full := ratio >= 1.0
	var bucket := tap_at + Vector2(18, 4)
	put("sap-full" if full else "sap-empty", bucket, 0.58, sin(clock * 5.0 + index) * 0.05 if full else 0.0)
	if full:
		ready_mark(at - Vector2(0, tall + 24), index, active)
		return
	var fall := fmod(clock * 0.8 + index * 0.37, 1.0)
	put("drop", tap_at + Vector2(18, 4 + fall * fall * 26.0), 0.42, 0.0, Color(1, 1, 1, 1.0 - fall * 0.5))
	timer(at - Vector2(0, tall + 14), ratio, 24.0)


func _front_sugar_maples() -> void:
	var home := Vector2(96, 602)
	shadow(home, 82)
	put("pan", home, 0.86, 0.0, Color.WHITE, false, Vector2(1.0 + 0.10 * pile, 1.0 - 0.08 * pile))
	for bubble_index in 3:
		var t := fmod(clock * 0.9 + bubble_index * 0.33, 1.0)
		draw_circle(home + Vector2((bubble_index - 1) * 36.0, -96.0 - t * 12.0), 7.0 * sin(t * PI), Color("#ffd98a"), true, -1, true)
	label(GameFormatting.compact_inventory_number(scene.rounds), home - Vector2(0, 168), 48, GOLD)
	for flight in flights:
		var t := clampf(flight.age / 0.7, 0.0, 1.0)
		var at: Vector2 = flight.from.lerp(home - Vector2(0, 110), t) - Vector2(0, sin(t * PI) * 130.0)
		put("sap-full", at, 0.58, t * 2.6 if t > 0.6 else 0.0)


# ---- Barn dojo ----

func _draw_barn_dojo(index: int, at: Vector2, ratio: float, active: bool) -> void:
	var ready := ratio >= 1.0
	var beat := fmod(clock * (0.8 + index * 0.07) + index * 0.41, 1.0)
	var kick := not ready and beat > 0.62 and beat < 0.84
	var zoom := 0.86 if scene.stock.size() < 5 else 0.74
	var dummy := at + Vector2(48, 0) * zoom
	shadow(at, 66.0 * zoom)
	put("dummy", dummy, zoom, sin((beat - 0.66) * 34.0) * 0.16 * maxf(0.0, 1.0 - (beat - 0.66) * 4.0) if beat > 0.66 and not ready else 0.0)
	var hop := absf(sin(clock * 5.0 + index)) * 9.0 if ready else (14.0 * sin((beat - 0.62) / 0.22 * PI) if kick else 0.0)
	put("chick%d%s" % [index % 3, "k" if kick else ""], at + Vector2(-44 * zoom + (14.0 if kick else 0.0), -hop), zoom)
	if ready: ready_mark(at - Vector2(0, 168.0 * zoom + 20.0), index, active)
	else: timer(at - Vector2(0, 160.0 * zoom + 22.0), ratio, 26.0 * (1.0 + 0.25 * maxf(0.0, 1.0 - tend_age / 0.4) if tend_slot == index else 1.0))


func _front_barn_dojo() -> void:
	var home := Vector2(92, 602)
	shadow(home, 82)
	put("rack", home, 0.88, 0.0, Color.WHITE, false, Vector2(1.0 + 0.08 * pile, 1.0 - 0.08 * pile))
	label(GameFormatting.compact_inventory_number(scene.rounds), home - Vector2(0, 186), 48, GOLD)
	for flight in flights:
		var t := clampf(flight.age / 0.7, 0.0, 1.0)
		var at: Vector2 = flight.from.lerp(home - Vector2(0, 90), t) - Vector2(0, sin(t * PI) * 150.0)
		put("belt", at, 0.9 - 0.3 * t, t * 9.0)


# ---- Crab pots ----

const SURFACE := 404.0

# How far the pot is out of the water: up with the cycle, then down again.
func _haul(index: int, active: bool) -> float:
	for flight in flights:
		if flight.slot == index: return 1.0 - out(flight.age / 0.6)
	return smoothstep(0.1, 0.95, phase()) if active and scene.ready_slot() == index else 0.0


func _draw_crab_pots(index: int, at: Vector2, ratio: float, active: bool) -> void:
	if index == 0:
		for swimmer in 3:
			var way := across(clock * (17.0 + swimmer * 6.0) + swimmer * 390.0, 103.0)
			put(["fish00", "fish03", "fish10"][swimmer], Vector2(way, 466.0 + swimmer * 34.0 + sin(clock * 1.4 + swimmer * 2.0) * 8.0), 0.5, 0.0, Color(0.78, 0.9, 1.0, 0.75), true)
	var up := _haul(index, active)
	var sway := sin(clock * 1.2 + index * 1.9)
	var place := at - Vector2(0, 88.0 * up)
	var top := Vector2(at.x + sway * 4.0, SURFACE + 10.0 + sin(clock * 2.1 + index) * 4.0)
	shadow(at, 54.0 * (1.0 - 0.4 * up))
	rope(place - Vector2(0, 88), top, 0.0, Color("#d9b27a"), 5.0)
	if absf(hero_x - at.x) > 62.0: put("buoy", top, 0.74, sway * 0.08)
	var rattle := sin(tend_age * 44.0) * 0.06 * maxf(0.0, 1.0 - tend_age / 0.45) if tend_slot == index else 0.0
	put("pot-back", place, 0.88, rattle)
	var inside := clampi(ceili(ratio * 3.0 - 0.05), 0, 3)
	for crab in inside:
		var hop := absf(sin(clock * (2.4 + crab * 0.5) + crab * 2.0 + index)) * (8.0 if ratio >= 1.0 else 3.0)
		put("fish02", place + Vector2((crab - (inside - 1) * 0.5) * 27.0, -32.0 - hop), 0.44, 0.0, Color.WHITE, crab % 2 == 1)
	put("pot-front", place, 0.88, rattle)
	if ratio < 1.0: timer(at - Vector2(0, 124), ratio, 23.0 * (1.0 + 0.25 * maxf(0.0, 1.0 - tend_age / 0.4) if tend_slot == index else 1.0))
	elif up < 0.35: ready_mark(at - Vector2(0, 116), index, active)


func _hero_crab_pots(active: bool) -> void:
	var bob := sin(clock * 1.7) * 3.0
	var tug := sin(phase() * PI * 3.0) if active else 0.0
	put("poses/pull", Vector2(hero_x - 16.0, SURFACE + 4.0 + bob), 0.94, -0.11 * tug)
	put("rowboat", Vector2(hero_x, SURFACE + 32.0 + bob), 0.74, sin(clock * 1.3) * 0.025)
	# The keel sits in the water.
	draw_rect(Rect2(hero_x - 92.0, SURFACE + 16.0, 184.0, 20.0), Color("#4aadd4", 0.62))


func _front_crab_pots() -> void:
	var home := Vector2(76, 424.0 - below("wood/sap-empty"))
	for crab in mini(3, scene.rounds): put("fish02", home + Vector2((crab - 1) * 26.0, 12.0 - (12.0 if crab == 1 else 0.0) - absf(sin(clock * 2.0 + crab * 2.0)) * 4.0), 0.46, 0.0, Color.WHITE, crab == 2)
	put("wood/sap-empty", home, 1.0, 0.0, Color.WHITE, false, Vector2(1.0 + 0.12 * pile, 1.0 - 0.10 * pile))
	label(GameFormatting.compact_inventory_number(scene.rounds), home - Vector2(0, 58), 48, GOLD)
	for flight in flights:
		var t := clampf(flight.age / 0.7, 0.0, 1.0)
		for crab in 3:
			var late := clampf(t * 1.3 - crab * 0.15, 0.0, 1.0)
			var at: Vector2 = (flight.from - Vector2(0, 150)).lerp(home, late) - Vector2((crab - 1) * 26.0, sin(late * PI) * (110.0 + crab * 26.0))
			if late < 1.0: put("fish02", at, 0.5, late * (7.0 + crab))


# ---- Tiny boat dock ----

func _draw_anchor_tiny_boat_dock(index: int, at: Vector2, ratio: float, active: bool) -> void:
	var name := "boat%d" % (index % 3)
	var side := 1.0 if index % 2 else -1.0
	var full_size := 0.64 if scene.stock.size() < 5 else 0.54
	for flight in flights:
		if flight.slot != index: continue
		# Unloaded and off again.
		var t := clampf(flight.age / 0.7, 0.0, 1.0)
		put(name, at + Vector2(t * t * 130.0, 0), full_size, 0.0, Color(1, 1, 1, 1.0 - t * t), true)
	var near := ratio * 0.45 + ratio * ratio * 0.55
	var place := Vector2(lerpf(at.x + 70.0 * side, at.x, near), lerpf(376.0, at.y, near))
	var zoom := lerpf(0.17, full_size, near)
	var bob := sin(clock * 1.8 + index * 1.3)
	var hurry := maxf(0.0, 1.0 - tend_age / 0.5) if tend_slot == index else 0.0
	if ratio >= 1.0 and active and scene.ready_slot() == index:
		place.x -= 26.0 * smoothstep(0.1, 0.9, phase())
		rope(_bollard(), place + Vector2(-70.0 * full_size, -34.0 * full_size), 30.0 * (1.0 - phase()), CREAM, 5.0)
	put(name, place + Vector2(0, bob * 5.0 * near - 12.0 * hurry), zoom, bob * 0.035, Color.WHITE, true)
	if ratio >= 1.0:
		put("fishing/cargo%d" % (index % 3), place + Vector2(-34.0 * full_size, -52.0 * full_size + bob * 5.0), 0.62 * full_size / 0.64, bob * 0.035)
		ready_mark(at - Vector2(0, 155.0 * full_size + 26.0), index, active)
	else: timer(place - Vector2(0, 155.0 * zoom + 30.0), ratio, lerpf(17.0, 25.0, near) * (1.0 + 0.3 * hurry))


func _bollard() -> Vector2:
	return Vector2(254, 484)


func _hero_anchor_tiny_boat_dock(active: bool) -> void:
	var foot := Vector2(208, 546)
	if active and scene.ready_slot() >= 0: pose("pull", foot, 0.98, false, -0.10 * sin(phase() * PI * 3.0))
	elif active: pose("cheer" if fmod(clock, 0.8) < 0.4 else "front", foot, 0.9)
	else: pose("front", foot, 0.9)


func _front_anchor_tiny_boat_dock() -> void:
	var home := Vector2(66, 478)
	for box in mini(3, 1 + scene.rounds): put("fishing/cargo%d" % box, home + Vector2([-14.0, 30.0, 6.0][box], [0.0, 2.0, -51.0][box]), 0.66, 0.0, Color.WHITE, false, Vector2(1.0 + 0.12 * pile, 1.0 - 0.10 * pile))
	label(GameFormatting.compact_inventory_number(scene.rounds), home - Vector2(-6, 154), 48, GOLD)
	for flight in flights:
		var t := clampf(flight.age / 0.7, 0.0, 1.0)
		put("fishing/cargo%d" % (int(flight.slot) % 3), flight.from.lerp(home - Vector2(-6, 70), t) - Vector2(0, sin(t * PI) * 150.0), 0.66, t * -5.0)
