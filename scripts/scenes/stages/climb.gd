extends "res://scripts/scenes/scene_stage.gd"

# Up or down without an end. Landmarks are checkpoints: a miss slips back,
# but never past the last one.

const SKINS := {
	"tunnel-to-the-worlds-vault": {"look": "tunnel", "sheet": "thieving", "down": true, "pixels": 34.0, "unit": 10, "help": "Dig as deep as you like. A miss slips back a little, but never past the last vault. Every vault pays, and every 100 meters add XP for good."},
	"elevator-past-the-clouds": {"more": ["barriers/workers/hammer", "scenes/thieving"], "look": "elevator", "sheet": "build", "pixels": 34.0, "unit": 1, "word": "floor", "help": "Build the shaft as high as you like. A miss drops the cabin a little, but never below the last stop. Every tenth floor pays and adds XP for good."},
	"climb-the-world-tree": {"more": ["scenes/poses", "scenes/build", "scenes/rest"], "look": "worldtree", "sheet": "wood", "pixels": 34.0, "unit": 10, "help": "Climb as high as you like. A miss slides down a little, but never past the last branch he rested on. Every 100 meters pay and add XP for good."},
	"dive-below-the-map": {"more": ["scenes/poses"], "look": "dive", "sheet": "fishing", "down": true, "pixels": 34.0, "unit": 10, "help": "Dive as deep as you like. A miss drifts back up a little, but never past the last stop. Every 100 meters pay and add XP for good. The map ends at 1,000 meters. The sea does not."},
	"climb-the-endless-stairs": {"more": ["scenes/poses", "scenes/build", "scenes/friends"], "look": "stairs", "sheet": "fight", "pixels": 34.0, "unit": 10, "word": "step", "help": "There is no top. A miss trips him down a little, but never past the last landing. Every 100 steps pay and add XP for good. Nobody has ever overtaken the tortoise."},
}

var look := {}
var shown := 0.0
var kick := 9.0
var mark_age := 9.0
var last_mark := 0


static func pictures(id: String) -> Array:
	return ["scenes/" + SKINS[id].sheet] + SKINS[id].get("more", [])


func setup_world() -> void:
	look = SKINS[scene.id]
	sheet = look.sheet


func help_text() -> String:
	return look.help


func on_event(event: Dictionary) -> void:
	if event.has("success"): kick = 0.0
	if event.has("mark"):
		mark_age = 0.0
		last_mark = event.mark
		# Opposite the submarine that waits at every other stop.
		pop_rewards(event.rewards, Vector2(196 if look.look == "dive" and int(event.mark) % 2 == 0 else 716, 460))


func sync_world() -> void:
	shown = scene.step
	last_mark = scene.marks()
	mark_age = 9.0
	kick = 9.0


func move_world(delta: float, _active: bool) -> bool:
	kick += delta
	mark_age += delta
	shown = lerpf(shown, scene.step, 1.0 - exp(-delta * 5.0))
	if absf(shown - scene.step) < 0.004: shown = scene.step
	return shown != scene.step or mark_age < 1.4


func draw_world(active: bool) -> void:
	call("_draw_" + str(look.look), active)
	veil()
	_draw_height()


# Height of a point in the world, as a place on the screen.
func _screen(height: float, hero_y: float) -> float:
	var way := (height - shown) * float(look.pixels)
	return hero_y + (way if look.get("down", false) else -way)


func _meters(height: float) -> String:
	if look.get("word", "") == "floor": return "Floor %s" % _count(floorf(height))
	var way := floorf(height * float(look.unit))
	if look.get("word", "") == "step": return _count(way) + (" step" if way == 1.0 else " steps")
	return _count(way) + " m"


# Every meter counts, so records stay exact for as long as they fit.
static func _count(amount: float) -> String:
	return GameFormatting.grouped_digits(int(amount)) if amount < 100_000.0 else GameFormatting.compact_inventory_number(amount)


func _draw_height() -> void:
	var text := _meters(scene.step)
	var width := maxf(190.0, text_width(text, 52) + 54.0)
	pill(Rect2(886.0 - width, 182, width, 74), Color("#3b332b"))
	label(text, Vector2(886.0 - width * 0.5, 219), 52, GOLD)
	var next := (scene.marks() + 1) * float(scene.rules.mark)
	bar(Rect2(886.0 - width, 266, width, 34), 1.0 - (next - scene.step) / float(scene.rules.mark), phase() * scene.gain() / float(scene.rules.mark))
	if scene.best > scene.step + 0.5:
		var best := "Best " + _meters(scene.best).trim_prefix("Floor ")
		label(best, Vector2(884.0 - text_width(best) * 0.5, 332), 48)


# Things leave through the header without covering its numbers.
static func _fade(y: float) -> Color:
	return Color(1, 1, 1, smoothstep(150.0, 240.0, y))


static func _pick(number: int, count: int) -> int:
	return absi(hash("place%d" % number)) % maxi(1, count)


# ---- The tunnel ----

const EARTH := [["#8a5a34", "#7a4c2a", "#9c6a40"], ["#a0623a", "#8c5230", "#b57848"], ["#77706c", "#655f5c", "#8d8682"], ["#5c4a7c", "#4c3c69", "#725d96"], ["#7a3326", "#66281e", "#943f2e"], ["#2f3f63", "#263453", "#3d5079"]]
const BURIED := [["rock", "worm", "rock", "worm"], ["worm", "pipe", "rock", "f-sock"], ["fossil", "rock", "f-dino", "f-bone"], ["f-gem", "rock", "f-ring", "f-gem"], ["lava", "rock", "lava", "f-crown"], ["f-star", "alien", "moon-donut", "rock"]]

func _draw_tunnel(active: bool) -> void:
	var hero := Vector2(450, 446)
	var zone := clampi(floori(shown / 30.0), 0, 1_000_000)
	var blend := smoothstep(0.86, 1.0, fmod(shown / 30.0, 1.0))
	var tone := Color(EARTH[zone % EARTH.size()][0]).lerp(Color(EARTH[(zone + 1) % EARTH.size()][0]), blend)
	fill_face(tone.lightened(0.05), tone.darkened(0.16))
	var first := maxi(0, floori(shown - 14.0))
	for number in range(first, first + 34):
		var y := _screen(number, hero.y)
		if y < -40.0 or y > view.y + 60.0: continue
		var kind := floori(number / 30.0) % EARTH.size()
		var spot := _pick(number * 7 + 3, 1000) / 1000.0
		var left := number % 2 == 0
		var x := lerpf(west() + 37.0, 250.0, spot) if left else lerpf(650.0, east() - 37.0, spot)
		draw_circle(Vector2(x, y), 9.0 + spot * 15.0, Color(EARTH[kind][1 + number % 2]), true, -1, true)
		if number % 3 == 1:
			var thing: String = BURIED[kind][_pick(number, 4)]
			var place := Vector2(150.0 if left else 744.0, y + 40.0)
			var zoom := 0.82
			if thing == "pipe": place.x = west() + 87.0 if left else east() - 87.0
			if thing == "alien": zoom = 0.5
			if thing == "moon-donut": zoom = 0.4
			put(thing, place, zoom, 0.0 if thing in ["pipe", "lava", "alien"] else (spot - 0.5) * 0.7, _fade(place.y), not left)
	# The shaft behind the machine, with the ladder home.
	var top := minf(_screen(0.0, hero.y) - 40.0, hero.y)
	var shaft := Rect2(352, maxf(3.0, top), 196, hero.y - 40.0 - maxf(3.0, top))
	if shaft.size.y > 4.0:
		draw_rect(Rect2(shaft.position - Vector2(9, 0), shaft.size + Vector2(18, 0)), INK)
		draw_rect(shaft, tone.darkened(0.62))
		for index in 24:
			var rung := shaft.end.y - 40.0 - index * 46.0 + fmod(shown * float(look.pixels), 46.0) * -1.0
			if rung < shaft.position.y + 6.0: break
			draw_line(Vector2(418, rung), Vector2(482, rung), INK, 13, true)
			draw_line(Vector2(420, rung), Vector2(480, rung), Color("#c98a45"), 6, true)
		for x: float in [414.0, 486.0]:
			draw_line(Vector2(x, shaft.position.y), Vector2(x, shaft.end.y), INK, 14, true)
			draw_line(Vector2(x, shaft.position.y), Vector2(x, shaft.end.y), Color("#a86c30"), 7, true)
	# Vaults wait at every checkpoint.
	for mark in range(scene.marks(), scene.marks() + 3):
		if mark <= 0: continue
		var y := _screen(mark * float(scene.rules.mark), hero.y + 148.0)
		var passed: bool = shown >= mark * float(scene.rules.mark) - 0.05
		if passed:
			# Gone before it reaches the numbers in the header.
			var seen_by := smoothstep(330.0, 390.0, y)
			put("signpost", Vector2(248, y - 30.0), 1.16, 0.0, Color(1, 1, 1, seen_by))
			label(_meters(mark * float(scene.rules.mark)), Vector2(236, y - 120.0), 48, Color.WHITE, seen_by)
		else:
			shadow(Vector2(450, y + 96.0), 80)
			put("chest", Vector2(450, y + 96.0), 1.1)
	var shake := Vector2(sin(clock * 61.0) * 2.6, sin(clock * 47.0) * 2.0) if active else Vector2.ZERO
	if kick < 0.35 and not hit: shake += Vector2(sin(kick * 70.0) * 9.0, -18.0 * (1.0 - kick / 0.35))
	var at := hero + shake
	put("head", at + Vector2(0, -88), 1.5)
	put("drill-glass", at + Vector2(0, -84), 1.12)
	put("drill", at + Vector2(0, 118), 0.96)
	if active or kick < 0.4: _draw_dirt(at + Vector2(0, 104), tone)
	burst(at + Vector2(0, 40), mark_age / 0.9, 2.2)


func _draw_dirt(at: Vector2, tone: Color) -> void:
	for index in 7:
		var t := fmod(clock * 1.7 + index * 0.143, 1.0)
		var side := -1.0 if index % 2 else 1.0
		var place := at + Vector2(side * (22.0 + t * (54.0 + index * 9.0)), -sin(t * PI) * (54.0 + index * 6.0))
		draw_circle(place, (1.0 - t) * 14.0 + 3.0, INK, true, -1, true)
		draw_circle(place, (1.0 - t) * 14.0 - 1.0, tone.lightened(0.22), true, -1, true)


# ---- The elevator ----

const HEIGHTS := [["#7cc3ea", "#d8f0f6"], ["#5aa7e2", "#bfe2f5"], ["#6b7fd0", "#f3b9a2"], ["#3b3f8f", "#8d6bb8"], ["#1c1f52", "#3b3f8f"], ["#120f33", "#2a1c52"]]
const FLYING := [["cloud", "bird", "cloud", "bird"], ["cloud", "balloon", "cloud", "bird"], ["cloud", "balloon", "bird", "cloud"], ["cloud", "satellite", "cloud", "thieving/f-star"], ["satellite", "thieving/moon-crescent", "thieving/f-star", "thieving/moon-disco"], ["thieving/moon-donut", "satellite", "thieving/moon-cheese", "thieving/galaxy"]]

func sky(zones: Array, length := 30.0) -> void:
	var zone := clampi(floori(shown / length), 0, zones.size() - 1)
	var next := mini(zone + 1, zones.size() - 1)
	var blend := smoothstep(0.55, 1.0, fmod(shown / length, 1.0)) if shown / length < zones.size() else 1.0
	fill_face(Color(zones[zone][0]).lerp(Color(zones[next][0]), blend), Color(zones[zone][1]).lerp(Color(zones[next][1]), blend))
	var night := clampf(shown / length - 2.6, 0.0, 1.0)
	if night <= 0.0: return
	for index in 46:
		var x := west() + 7.0 + fmod(index * 173.3, east() - west() - 14.0)
		var y := fmod(index * 97.7 + shown * 5.0, view.y)
		draw_circle(Vector2(x, y), 1.8 + index % 3, Color(1.0, 0.97, 0.82, night * (0.55 + 0.45 * sin(clock * 2.0 + index))), true, -1, true)


# Things float by on both sides. Each has its own drift.
func floaters(kinds: Array, hero_y: float, length := 30.0, keep := 150.0) -> void:
	var first := maxi(1, floori(shown - 14.0))
	for number in range(first, first + 34):
		if number % 3 != 0: continue
		var y := _screen(number, hero_y)
		if y < -70.0 or y > view.y + 80.0: continue
		var zone := clampi(floori(number / length), 0, kinds.size() - 1)
		var thing: String = kinds[zone][_pick(number, 4)]
		var left := floori(number / 3.0) % 2 == 0
		var spot := _pick(number * 11 + 5, 100) / 100.0
		var x := lerpf(west() + 67.0, 450.0 - keep - 40.0, spot) if left else lerpf(450.0 + keep + 40.0, east() - 67.0, spot)
		x += sin(clock * 0.5 + number) * 16.0
		var span := art_size(thing)
		put(thing, Vector2(x, y + sin(clock * 0.9 + number) * 5.0), minf(0.9, 120.0 / maxf(span.x, span.y)), 0.0, _fade(y - span.y * 0.3), not left)


func _draw_elevator(active: bool) -> void:
	var hero := Vector2(450, 540)
	sky(HEIGHTS)
	floaters(FLYING, hero.y)
	var ground := _screen(0.0, hero.y) + 6.0
	if ground < view.y + 30.0:
		for index in 8:
			var x: float = [90, 232, 668, 812, -52, 954, -194, 1096][index]
			if x > west() and x < east(): put("house%d" % (index % 6), Vector2(x, ground + 4.0), 0.9)
		draw_rect(Rect2(west(), ground, east() - west(), maxf(2.0, view.y - ground + 10.0)), Color("#8fc75a"))
		draw_line(Vector2(west(), ground), Vector2(east(), ground), Color("#3f6b2a"), 7)
	# Rails up to what is built, then the plan of what comes next.
	var finished := hero.y - 214.0
	for x: float in [346.0, 554.0]:
		draw_line(Vector2(x, finished), Vector2(x, minf(view.y, ground)), INK, 22, true)
		draw_line(Vector2(x, finished), Vector2(x, minf(view.y, ground)), Color("#aeb8c2"), 10, true)
		draw_dashed_line(Vector2(x, finished - 8.0), Vector2(x, 170), Color(1, 1, 1, 0.55), 7, 17)
	for index in 16:
		var y := finished + 24.0 + fmod(shown * float(look.pixels), 62.0) + index * 62.0
		if y > minf(view.y, ground) - 12.0: break
		draw_line(Vector2(350, y), Vector2(550, y), INK, 13, true)
		draw_line(Vector2(352, y), Vector2(548, y), Color("#7d8893"), 5, true)
	for mark in range(maxi(1, scene.marks() - 1), scene.marks() + 3):
		var y := _screen(mark * float(scene.rules.mark), hero.y) + 8.0
		if y < 250.0 or y > view.y + 40.0: continue
		var reached: bool = shown >= mark * float(scene.rules.mark) - 0.05
		for side: float in [-1.0, 1.0]: pill(Rect2(450.0 + side * 206.0 - 86.0, y - 4.0, 172, 26), GOLD if reached else Color("#c9d2da"))
		put("bell", Vector2(272, y - 6.0), 0.86, sin(mark_age * 26.0) * 0.4 * maxf(0.0, 1.0 - mark_age) if mark == last_mark else 0.0)
		put("thieving/crew%d" % (mark % 6), Vector2(606, y - 4.0 - (absf(sin(mark_age * 9.0)) * 16.0 if mark == last_mark and mark_age < 1.4 else 0.0)), 0.74)
	var shake := Vector2(0, 0)
	if kick < 0.5 and not hit: shake.y = sin(kick * 26.0) * 16.0 * (1.0 - kick / 0.5)
	draw_line(Vector2(450, 0), Vector2(450, hero.y - 210.0 + shake.y), INK, 12, true)
	draw_line(Vector2(450, 0), Vector2(450, hero.y - 210.0 + shake.y), Color("#7d8893"), 5, true)
	put("cabin", hero + shake + Vector2(0, 8), 1.0)
	worker("hammer", hero + shake + Vector2(-20, -22), 186.0)
	burst(hero - Vector2(0, 120), mark_age / 0.9, 2.4)


# ---- The World Tree ----

const TREETOPS := [["#7fc7b8", "#dff3c8"], ["#7cc3ea", "#d8f0f6"], ["#5aa7e2", "#cfe6fa"], ["#6b7fd0", "#f3b9a2"], ["#2e2f78", "#8d6bb8"], ["#15123c", "#3a2a70"]]
const AROUND := [["leaf", "build/bird", "leaf-g", "build/cloud"], ["build/cloud", "build/bird", "leaf", "build/cloud"], ["build/cloud", "build/balloon", "build/bird", "leaf-o"], ["build/cloud", "build/balloon", "leaf-g", "build/bird"], ["thieving/f-star", "build/satellite", "thieving/moon-crescent", "build/cloud"], ["thieving/galaxy", "thieving/f-star", "thieving/moon-full", "build/satellite"]]
const HOMES := ["nest", "treehouse", "rest/birdhouse", "nest", "treehouse"]

func _draw_worldtree(active: bool) -> void:
	var hero := Vector2(450, 470)
	sky(TREETOPS)
	floaters(AROUND, hero.y, 30.0, 180.0)
	var ground := _screen(0.0, hero.y) + 100.0
	var half := 122.0
	if ground < view.y + 60.0:
		for side: float in [-1.0, 1.0]: draw_colored_polygon(PackedVector2Array([Vector2(450 + side * half, ground - 170), Vector2(450 + side * (half + 40), ground - 60), Vector2(450 + side * (half + 170), ground + 14), Vector2(450 + side * 40, ground + 14)]), INK)
		for side: float in [-1.0, 1.0]: draw_colored_polygon(PackedVector2Array([Vector2(450 + side * (half - 8), ground - 160), Vector2(450 + side * (half + 28), ground - 58), Vector2(450 + side * (half + 146), ground + 14), Vector2(450 + side * 40, ground + 14)]), Color("#8a5a30"))
	draw_rect(Rect2(450 - half, 3, half * 2.0, minf(view.y, ground + 6.0) - 3.0), INK)
	draw_rect(Rect2(450 - half + 9, 3, half * 2.0 - 18, minf(view.y, ground + 6.0) - 3.0), Color("#9a6a3c"))
	draw_rect(Rect2(450 - half + 9, 3, 34, minf(view.y, ground + 6.0) - 3.0), Color("#bd8a55"))
	draw_rect(Rect2(450 + half - 51, 3, 42, minf(view.y, ground + 6.0) - 3.0), Color("#7b5029"))
	var first := maxi(0, floori(shown - 10.0))
	for number in range(first, first + 28):
		var y := _screen(number, hero.y)
		if y < -60.0 or y > view.y + 60.0 or y > ground - 20.0: continue
		var spot := _pick(number * 5 + 1, 100) / 100.0
		draw_line(Vector2(390 + spot * 110, y), Vector2(390 + spot * 110, y + 30 + spot * 20), Color("#6b4423"), 7, true)
	if ground < view.y + 40.0:
		draw_rect(Rect2(west(), ground, east() - west(), maxf(2.0, view.y - ground + 8.0)), Color("#7fb65c"))
		draw_line(Vector2(west(), ground), Vector2(east(), ground), Color("#3f6b35"), 7)
	# Branches everywhere, and somebody lives on every tenth one.
	for number in range(maxi(1, floori((shown - 9.0) / 5.0)), floori((shown + 13.0) / 5.0) + 1):
		var height := number * 5.0
		var y := _screen(height, hero.y) + 104.0
		if y < 190.0 or y > view.y + 60.0: continue
		var left := number % 2 == 0
		var tone := _fade(y - 40.0)
		put("branch-l" if left else "branch-r", Vector2(450 - half + 8 if left else 450 + half - 8, y), 1.06, 0.0, tone)
		if number % 2 == 0:
			var mark := floori(number / 2.0)
			var glad := absf(sin(mark_age * 9.0)) * 16.0 if mark == last_mark and mark_age < 1.4 else 0.0
			put(HOMES[mark % HOMES.size()], Vector2(450 - half - 96, y - 26.0 - glad), 0.74, 0.0, tone)
	var slip := maxf(0.0, 1.0 - kick / 0.5) if not hit else 0.0
	var reach := phase() if active else 0.0
	# Hand over hand, up on the bark.
	var swing := fmod(reach * 3.0, 1.0)
	var bounce := -12.0 * sin(swing * PI) if active else 0.0
	var at := hero + Vector2(0, 104.0 + bounce + 24.0 * sin(slip * PI))
	put("poses/uppercut" if floori(reach * 3.0) % 2 == 0 else "poses/jump", at, 1.02, sin(slip * 20.0) * 0.12 * slip, Color.WHITE, floori(reach * 3.0) % 2 == 1)
	if active:
		for index in 3:
			var t := fmod(clock * 1.1 + index * 0.33, 1.0)
			put("chip", at + Vector2((index - 1) * 56.0, -60.0 + 120.0 * t * t), 0.8, t * 6.0, Color(1, 1, 1, 1.0 - t))
	burst(hero + Vector2(0, 20), mark_age / 0.9, 2.4)


# ---- The endless stairs ----

const OUTSIDE := [["#6fb7dd", "#e8f6ee"], ["#7cc3ea", "#ffe3c0"], ["#7b6fd0", "#ffb59a"], ["#34357f", "#9a6bb8"], ["#1c1a50", "#4a3a8a"], ["#100d30", "#2c1c58"]]
const PASSING := [["build/bird", "build/cloud", "build/balloon", "build/cloud"], ["build/cloud", "build/bird", "build/cloud", "build/balloon"], ["build/cloud", "build/balloon", "build/bird", "build/cloud"], ["thieving/f-star", "build/cloud", "build/satellite", "thieving/moon-crescent"], ["thieving/moon-full", "build/satellite", "thieving/f-star", "thieving/moon-donut"], ["thieving/galaxy", "thieving/f-star", "thieving/moon-disco", "build/satellite"]]
const STONES := [["#a9b0bf", "#d9dee8", "#7d8494"], ["#d9a869", "#f3cd97", "#ad7f45"], ["#c7867a", "#eab3a6", "#985c53"], ["#7f8fd6", "#b3bff5", "#5665a8"], ["#f6c443", "#ffe694", "#cc9120"], ["#9a7be0", "#cdb8ff", "#6f52b0"]]
const LANDINGS := ["cooler", "statue", "gong", "flagpole", "rest/plant"]
const RUN := 64.0

func _draw_stairs(active: bool) -> void:
	var hero := Vector2(410, 470)
	sky(OUTSIDE)
	floaters(PASSING, hero.y - 90.0, 30.0, 20.0)
	var foot := hero.y + 100.0
	var low := view.y + 12.0
	# From the far end down to the front, so every step covers the one behind it.
	var more := ceili(origin.x / unit / RUN)
	for number in range(floori(shown) + 10 + more, maxi(-1, floori(shown) - 9 - more) - 1, -1):
		var x := hero.x - 40.0 + (number - shown) * RUN
		if x > east() + 3.0: continue
		var y := foot - (number - shown) * float(look.pixels)
		var wide := RUN if number >= 0 else x + RUN
		var left := maxf(west(), x)
		var right := minf(east(), x + RUN)
		if number < 0: left = west()
		if right <= left: continue
		var stone: Array = STONES[clampi(floori(maxi(0, number) / 20.0), 0, 1_000_000) % STONES.size()]
		if number % 10 == 0 and number > 0: stone = STONES[4] if stone != STONES[4] else STONES[0]
		draw_rect(Rect2(left, y - 5.0, right - left, low - y), INK)
		draw_rect(Rect2(left + (6.0 if number >= 0 else 0.0), y + 3.0, right - left - (6.0 if number >= 0 else 0.0), low - y), Color(stone[0]))
		draw_rect(Rect2(left + (6.0 if number >= 0 else 0.0), y + 3.0, right - left - (6.0 if number >= 0 else 0.0), 11.0), Color(stone[1]))
		draw_rect(Rect2(left + (6.0 if number >= 0 else 0.0), y + 3.0, 9.0 if number >= 0 else 0.0, low - y), Color(stone[2]))
		if number > 0 and number % 10 == 0:
			var glad := absf(sin(mark_age * 9.0)) * 14.0 if floori(number / 10.0) == last_mark and mark_age < 1.4 else 0.0
			var thing: String = LANDINGS[floori(number / 10.0) % LANDINGS.size()]
			put(thing, Vector2(x + RUN * 0.5 + 6.0, y + 2.0 - glad), 0.74, 0.0, _fade(y - 90.0))
	# Always a few steps ahead of the best climb, never in a hurry.
	var ahead := maxf(scene.best, shown) + 2.4
	var there := Vector2(hero.x - 8.0 + (floorf(ahead) - shown) * RUN, foot - (floorf(ahead) - shown) * float(look.pixels))
	if there.x < east() + 103.0: put("friends/tortoise", there + Vector2(0, 2.0 - absf(sin(clock * 1.6)) * 5.0), 0.52, 0.0, Color.WHITE, false)
	var slip := maxf(0.0, 1.0 - kick / 0.7) if not hit else 0.0
	var stride := phase() * 8.0 if active else 0.0
	var at := hero + Vector2(-6, 100.0 - absf(sin(stride * PI)) * 13.0)
	if slip > 0.0: put("poses/fall", at + Vector2(-26.0 * slip, 2), 0.92, -0.3 * slip)
	elif active or absf(shown - scene.step) > 0.02: put("poses/run" if floori(stride) % 2 == 0 else "poses/jump", at, 0.9 if floori(stride) % 2 == 0 else 0.8, -0.08)
	else: put("poses/front", at, 0.92)
	burst(hero, mark_age / 0.9, 2.4)


# ---- Below the map ----

const WATERS := [["#58bfe0", "#3796c8"], ["#3796c8", "#2873ab"], ["#2467a0", "#1a4c84"], ["#1a4a80", "#12315f"], ["#112d59", "#0b1c40"]]
const SWIMMING := [["fish00", "fish10", "fish03", "fish05"], ["fish12", "fish11", "fish13", "fish04"], ["fish14", "fish17", "fish06", "fish08"], ["fish15", "fish16", "fish21", "fish17"], ["fish18", "fish19", "fish15", "fish16"]]
# Everything that ever fell off the world.
const LOST := ["thieving/f-sock", "missing", "thieving/f-remote", "build/duck", "missing", "thieving/f-key", "thieving/f-wig", "missing", "note-q", "thieving/f-spoon", "thieving/moon-cheese", "missing", "rest/umbrella", "thieving/f-tinycouch", "missing", "rest/teapot"]
const VOID := Color("#100b1c")
const MAP_END := 100.0
const DEEP_ZONE := 20.0

func _draw_dive(active: bool) -> void:
	var middle := Vector2(450, 420)
	var edge := _screen(MAP_END, middle.y) + 150.0
	var zone := clampi(floori(shown / DEEP_ZONE), 0, WATERS.size() - 1)
	var next := mini(zone + 1, WATERS.size() - 1)
	var blend := smoothstep(0.4, 1.0, fmod(shown / DEEP_ZONE, 1.0)) if shown < MAP_END else 1.0
	var high := Color(WATERS[zone][0]).lerp(Color(WATERS[next][0]), blend)
	var deep := Color(WATERS[zone][1]).lerp(Color(WATERS[next][1]), blend)
	var surface := _screen(0.0, middle.y) - 150.0
	if surface > 40.0:
		fill_face(Color("#8fd0ee"), Color("#d8f0f6"))
		draw_polygon(PackedVector2Array([Vector2(west(), surface), Vector2(east(), surface), Vector2(east(), view.y + 8.0), Vector2(west(), view.y + 8.0)]), PackedColorArray([high, high, deep, deep]))
	elif edge > -120.0: fill_face(high, deep)
	else: fill_face(VOID, VOID)
	if edge < view.y + 120.0: _draw_void(edge)
	if surface > -60.0:
		if surface > 40.0: draw_line(Vector2(west(), surface), Vector2(east(), surface), Color("#1f5c8a"), 7)
		put("rowboat", Vector2(450, surface + 34.0 + sin(clock * 1.7) * 3.0), 0.8)
	var first := maxi(1, floori(shown - 14.0))
	for number in range(first, first + 34):
		var y := _screen(number, middle.y)
		if y < -90.0 or y > view.y + 90.0: continue
		var spot := _pick(number * 11 + 5, 100) / 100.0
		var left := floori(number / 3.0) % 2 == 0
		if number < MAP_END - 4.0:
			if number % 3 == 0:
				var kind: String = SWIMMING[clampi(floori(number / DEEP_ZONE), 0, SWIMMING.size() - 1)][_pick(number, 4)]
				var way := across(clock * (26.0 + spot * 34.0) + spot * 900.0 + number * 77.0)
				put(kind, Vector2(way if left else 900.0 - way, y + sin(clock * 1.5 + number) * 8.0), 0.92, 0.0, _fade(y - 30.0), left)
			if number % 5 == 2 and number < 64: _draw_ledge(number, y, number % 2 == 0)
		elif number > MAP_END + 4.0 and number % 2 == 0:
			var thing: String = LOST[floori(number / 2.0) % LOST.size()]
			var x := lerpf(west() + 67.0, 270.0, spot) if number % 4 == 0 else lerpf(630.0, east() - 67.0, spot)
			put(thing, Vector2(x, y + sin(clock * 0.8 + number) * 9.0), 0.86 if thing != "thieving/moon-cheese" else 0.5, sin(clock * 0.35 + number) * 0.7, _fade(y - 40.0))
	# Somebody keeps the lights on at every stop.
	for mark in range(maxi(1, scene.marks() - 1), scene.marks() + 3):
		var y := _screen(mark * float(scene.rules.mark), middle.y) + 30.0
		if y < 170.0 or y > view.y + 90.0: continue
		var glad := absf(sin(mark_age * 9.0)) * 14.0 if mark == last_mark and mark_age < 1.4 else 0.0
		var left := mark % 2 == 1
		var x := 176.0 if left else 724.0
		# On the right it would end up behind the depth display.
		var seen_by := _fade(y - 20.0) if left else Color(1, 1, 1, smoothstep(350.0, 420.0, y))
		put("sub", Vector2(x, y - glad + sin(clock * 1.2 + mark) * 6.0), 1.12, sin(clock * 0.9 + mark) * 0.04, seen_by, not left)
		if y + 96.0 < floor_y() - 22.0: label(_meters(mark * float(scene.rules.mark)), Vector2(x, y + 96.0), 48, GOLD if shown >= mark * float(scene.rules.mark) - 0.05 else Color.WHITE, seen_by.a)
	# Head first, with the hose all the way back to the boat.
	var slip := maxf(0.0, 1.0 - kick / 0.6) if not hit else 0.0
	var stroke := sin(phase() * PI * 6.0) if active else sin(clock * 1.4) * 0.3
	var turn := PI * 0.90 + stroke * 0.07 + slip * 1.6
	var foot := middle - Vector2(4, -76).rotated(turn) - Vector2(0, 26.0 * sin(slip * PI))
	var head := foot + Vector2(19, -112).rotated(turn)
	var hose := PackedVector2Array()
	for index in 25:
		var t := index / 24.0
		hose.append(Vector2(lerpf(head.x + 20.0, 450.0, t) + sin(t * 9.0 + clock * 1.6) * 24.0 * sin(t * PI), lerpf(head.y - 10.0, maxf(8.0, surface - 20.0), t)))
	for pass_index in 2:
		var tones := PackedColorArray()
		for point in hose: tones.append(Color(INK if pass_index == 0 else Color("#ffcf4a"), _fade(point.y).a if surface < 150.0 else 1.0))
		draw_polyline_colors(hose, tones, 17.0 if pass_index == 0 else 8.0, true)
	put("poses/jump" if stroke > -0.2 else "poses/uppercut", foot, 1.0, turn)
	put("helmet", head, 0.78, turn)
	for index in 4:
		var t := fmod(clock * 0.7 + index * 0.25, 1.0)
		put("bubbles", head + Vector2(sin(t * 6.0 + index) * 20.0 + (index - 1.5) * 16.0, -40.0 - t * 240.0), 0.45 + 0.35 * t, 0.0, Color(1, 1, 1, (1.0 - t) * 0.9))
	burst(middle, mark_age / 0.9, 2.4)


func _draw_ledge(number: int, y: float, left: bool) -> void:
	var x := west() - 3.0 if left else east() + 3.0
	var side := 1.0 if left else -1.0
	var tone := Color("#5d7fa0").lerp(Color("#2f4668"), clampf(number / 60.0, 0.0, 1.0))
	var rock := PackedVector2Array([Vector2(x, y - 6), Vector2(x + side * 96, y - 2), Vector2(x + side * 124, y + 18), Vector2(x + side * 86, y + 48), Vector2(x + side * 34, y + 74), Vector2(x, y + 96)])
	var seen := _fade(y - 10.0).a
	if seen <= 0.0: return
	draw_colored_polygon(rock, Color(tone, seen))
	draw_polyline(rock, Color(INK, seen), 8.0, true)
	draw_line(Vector2(x, y + 6), Vector2(x + side * 88, y + 9), Color(tone.lightened(0.25), seen), 8.0, true)
	var plant: String = ["coral0", "weed", "coral1", "weed"][_pick(number, 4)]
	put(plant, Vector2(x + side * 56.0, y + 2.0), 0.8, sin(clock * 1.2 + number) * 0.05 if plant == "weed" else 0.0, _fade(y - 70.0))


# Nobody ever drew this part. There is only the paper's edge and a grid.
func _draw_void(edge: float) -> void:
	var top := maxf(edge + 40.0, 3.0)
	if top < view.y and edge > -40.0: draw_rect(Rect2(west(), top, east() - west(), view.y - top + 8.0), VOID)
	for column in range(floori(west() / 90.0), ceili(east() / 90.0)):
		if top < view.y: draw_line(Vector2(45.0 + column * 90.0, top), Vector2(45.0 + column * 90.0, view.y + 6.0), Color(1, 1, 1, 0.10), 4.0)
	var row := top + 60.0 - fmod(shown * float(look.pixels), 90.0) if edge < -40.0 else edge + 110.0
	while row < view.y:
		if row > top: draw_line(Vector2(west(), row), Vector2(east(), row), Color(1, 1, 1, 0.10), 4.0)
		row += 90.0
	if edge > -110.0:
		for piece in range(-1, 3): put("mapedge", Vector2(-10.0 + piece * 460.0, edge), 1.0)
		label("End of map", Vector2(184, edge - 42.0), 56, CREAM, _fade(edge - 60.0).a)
