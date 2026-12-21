extends "res://scripts/scenes/scene_stage.gd"

# Tug of war. Every success pulls the other side closer, every miss gives
# ground back. The next one is tougher.

const SKINS := {
	"steal-the-moon": {"more": ["scenes/poses"], "look": "moon", "sheet": "thieving", "help": "Every success pulls the moon closer, a miss lets some rope slip. Tap when the needle is on gold to pull twice as hard. There is always another moon."},
	"negotiate-with-angry-stump": {"more": ["scenes/poses"], "look": "stump", "sheet": "wood", "pops": Vector2(400, 380), "help": "Every success wins the stump over a little, a miss makes it angry again. Tap when the needle is on gold: now it is really listening. A deal pays well, but the next stump is even harder to please."},
	"fight-rat-king": {"more": ["scenes/poses"], "look": "rat", "sheet": "fishing", "pops": Vector2(330, 400), "help": "Every success pulls the cheese your way, a miss lets the king pull back. Tap when the needle is on gold to pull twice as hard. Win the cheese for a bonus. Then somebody even more important wants it."},
	"fight-armored-catfish": {"more": ["scenes/poses", "barriers/workers/rod"], "look": "catfish", "sheet": "fishing", "pops": Vector2(450, 400), "help": "Every success reels it in and knocks off some armor, a miss lets it swim away again. Tap when the needle is on gold to pull twice as hard. Land it for a bonus. It always has a bigger cousin."},
	"fight-a-shark": {"more": ["scenes/poses", "scenes/build"], "look": "shark", "sheet": "fishing", "pops": Vector2(330, 340), "help": "Wait until it is close, then boop it on the nose. A miss costs a bite of boat. Tap when the needle is on gold to boop twice as hard. Once it sees enough stars, it leaves you a gift."},
	"arm-wrestle-the-kraken": {"more": ["scenes/poses"], "look": "kraken", "sheet": "fishing", "pops": Vector2(300, 340), "help": "Every success bends the arm down a little, a miss lets it come back. Tap when the needle is on gold to push twice as hard. One arm down, seven to go."},
}
const RATS := ["Mine!", "Let go!", "Rude!", "My cheese!", "Hey!"]
const MOONS := ["moon-crescent", "moon-full", "moon-cheese", "moon-disco", "moon-donut"]
const LAND := 1.9

var look := {}
var pulled := 0.0
var land_age := 9.0
var landed := 0
var shown_round := 0


static func pictures(id: String) -> Array:
	return ["scenes/" + SKINS[id].sheet] + SKINS[id].get("more", [])


func setup_world() -> void:
	look = SKINS[scene.id]
	sheet = look.sheet
	add_target("pull", Rect2(20, 260, 860, 330), tap_scene, "Pull harder")


func help_text() -> String:
	return look.help


func target_enabled(_id: String) -> bool:
	return running() and land_age > LAND


func finale() -> bool:
	return land_age < LAND


func on_event(event: Dictionary) -> void:
	if event.get("done", false):
		landed = shown_round
		land_age = 0.0
		pop_rewards(event.rewards, look.get("pops", Vector2(660, 400)))


func sync_world() -> void:
	land_age = 9.0
	shown_round = scene.rounds
	pulled = scene.step / scene.need()


func move_world(delta: float, _active: bool) -> bool:
	var was := land_age
	land_age += delta
	if was < LAND and land_age >= LAND:
		shown_round = scene.rounds
		pulled = 0.0
	var target := 1.0 if land_age < LAND else scene.step / scene.need()
	pulled = lerpf(pulled, target, 1.0 - exp(-delta * 7.0))
	return land_age < LAND + 0.6 or absf(pulled - target) > 0.002


func draw_world(active: bool) -> void:
	call("_draw_" + str(look.look), active)


func _name(index: int) -> String:
	var names: Array = scene.rules.names
	return str(names[index % names.size()]) if not names.is_empty() else ""


func _caption() -> String:
	return _name(shown_round) if land_age < LAND else _name(scene.rounds)


# ---- The moon ----

func _draw_moon(active: bool) -> void:
	var index := (landed if land_age < LAND else shown_round) % MOONS.size()
	var fall := clampf(land_age / 0.45, 0.0, 1.0) if land_age < LAND else 0.0
	var roll := clampf((land_age - 0.95) / 0.9, 0.0, 1.0) if land_age < LAND else 0.0
	var arrive := out((land_age - LAND) / 0.6)
	var cart := Vector2(640 + roll * roll * (east() - 437.0), 588)
	var sway := sin(clock * 1.1) * 14.0
	var high := Vector2(690, 322).lerp(Vector2(640, 426), pulled) + Vector2(sway * (1.0 - pulled), (1.0 - arrive) * -190.0)
	var zoom := lerpf(0.62, 1.08, pulled)
	if hit_age < 0.4 and not hit and land_age >= LAND: high.y -= sin(hit_age / 0.4 * PI) * 26.0
	var moon := high.lerp(cart - Vector2(0, 118), fall * fall) if land_age < LAND else high
	if roll > 0.0: moon = cart - Vector2(0, 118)
	put(MOONS[index], moon, zoom, sin(clock * 0.9) * 0.08 + roll * 1.4)
	shadow(cart, 96)
	put("cart", cart, 0.92)
	burst(cart - Vector2(0, 100), (land_age - 0.4) / 0.8, 1.7)
	# The thief on the ridge.
	var foot := Vector2(236, 584)
	if land_age < LAND:
		pose("cheer", foot - Vector2(0, absf(sin(land_age * 9.0)) * 16.0), 0.86)
	else:
		var slip := maxf(0.0, 1.0 - hit_age / 0.5) if not hit else 0.0
		var tug := sin(clock * 9.0) * 0.02 if active else 0.0
		var lift := Vector2(26, -46) * sin(slip * PI)
		var hands := foot + lift + Vector2(40, -80)
		rope(hands, moon + (hands - moon).normalized() * 84.0 * zoom, 8.0 * (1.0 - pulled), CREAM, 7.0)
		pose("pull", foot + lift, 1.12, false, tug - 0.14 * maxf(0.0, 1.0 - hit_age / 0.25) * (1.0 if hit else -1.0))
	goal(216, _caption())
	if active and land_age > LAND + 0.4: gauge(Vector2(120, 330), 52, active)


# ---- The stump ----

const OFFERS := ["honey", "berries", "bottled-honey", "sand", "glass", "scrapwood"]
const ANSWERS := [["No.", "Never.", "Go away."], ["Hmm.", "Why?", "And?"], ["Maybe.", "Go on.", "Fair."]]

func _draw_stump(active: bool) -> void:
	var done := land_age < LAND
	var level := clampi(floori(pulled * 3.0), 0, 2)
	var mood: String = "happy" if done else ["mad", "angry", "meh"][level]
	var rage := maxf(0.0, 1.0 - hit_age / 0.6) if not hit else 0.0
	var arrive := out((land_age - LAND) / 0.6)
	var size_up := 1.0 + minf(0.24, 0.06 * shown_round)
	var at := Vector2(656 + (1.0 - arrive) * (east() - 477.0), 594)
	if done:
		var leave := clampf((land_age - 1.0) / 0.9, 0.0, 1.0)
		at = Vector2(656 + leave * leave * (east() - 417.0), 594 - absf(sin(land_age * 9.0)) * 30.0)
	at.x += sin(hit_age * 70.0) * 12.0 * rage
	shadow(Vector2(at.x, 594), 112 * size_up)
	put("stump-" + mood, at, size_up, 0.0, Color.WHITE.lerp(Color(1.3, 0.62, 0.55), rage), false, Vector2(1.0, 1.0 + 0.012 * sin(clock * 2.0)))
	burst(at - Vector2(0, 120), land_age / 0.8, 1.7)
	var foot := Vector2(220, 598)
	var talking := active and phase() > 0.12
	var saying := "point" if talking and fmod(clock, 1.5) < 0.9 else "front"
	if done: saying = "cheer"
	elif rage > 0.0: saying = "guard"
	pose(saying, foot + Vector2(-26.0 * rage, 0), 0.96)
	if done: label("Deal!", at - Vector2(0, 240), 64, Color("#a0ff53"))
	elif active or hit_age < 1.2:
		if talking:
			var offer: String = OFFERS[(floori(scene.step) + scene.rounds) % OFFERS.size()]
			bubble(Rect2(268, 300, 118, 100), foot + Vector2(34, -186))
			icon(offer, Vector2(327, 350), 66.0)
		if hit_age < 1.2 or phase() > 0.5:
			var words: Array = ANSWERS[level]
			var word: String = "NO!" if rage > 0.0 else words[(floori(scene.step * 2.0) + scene.rounds) % words.size()]
			var width := text_width(word, 52) + 64.0
			bubble(Rect2(656 - width * 0.5, 292, width, 92), Vector2(690, 594 - 168 * size_up))
			label(word, Vector2(656, 338), 52, Color("#ff7a68") if rage > 0.0 else Color.WHITE)
	goal(216, _caption())
	if active and land_age > LAND + 0.4: gauge(Vector2(96, 318), 50, active)


# ---- The Rat King ----

func _draw_rat(active: bool) -> void:
	var done := land_age < LAND
	var arrive := out((land_age - LAND) / 0.6)
	var size_up := 0.94 + minf(0.2, 0.04 * shown_round)
	var jerk := sin(clampf(hit_age / 0.45, 0.0, 1.0) * PI) * (1.0 if hit else -1.0)
	var strain := sin(clock * 12.0) * 2.5 if active else 0.0
	var way := pulled + 0.07 * jerk
	var hero := Vector2(lerpf(214.0, 168.0, way), 592)
	var coming := (1.0 - arrive) * (east() - 567.0)
	var rat := Vector2(lerpf(778.0, 690.0, way) + coming, 596)
	var cheese := Vector2(lerpf(560.0, 350.0, way) + strain + coming, 508.0)
	if done:
		# The king follows his cheese a step too far.
		var slide := clampf(land_age / 0.35, 0.0, 1.0)
		var sink := clampf((land_age - 0.35) / 0.45, 0.0, 1.0)
		var into := Vector2(lerpf(690.0, 482.0, slide), 596.0 - sin(slide * PI) * 70.0 + sink * 30.0)
		if sink < 1.0: put("ratking", into, size_up * (1.0 - 0.75 * sink), -0.9 * slide - sink)
		if land_age > 0.3 and land_age < 1.0: put("splash", Vector2(470, 598), 0.7 + 1.1 * out((land_age - 0.3) / 0.5), 0.0, Color(0.78, 1.0, 0.16, clampf((1.0 - land_age) * 4.0, 0.0, 1.0)))
		if land_age > 0.9: put("bubbles", Vector2(470, 560.0 - (land_age - 0.9) * 46.0), 0.8, 0.0, Color(0.85, 1.0, 0.5, clampf((LAND - land_age) * 3.0, 0.0, 1.0)))
		var hop := absf(sin(land_age * 8.0)) * 14.0
		pose("cheer", Vector2(170, 592 - hop), 0.88)
		put("cheese", Vector2(350, 508).lerp(Vector2(170, 366 - hop), out(land_age / 0.4)), 0.86, sin(land_age * 8.0) * 0.08)
	else:
		var left := hero + Vector2(40, -80)
		var right := rat + Vector2(-98, -92) * size_up
		if arrive > 0.8: rope(left, cheese - Vector2(50, 0), 0.0 if active else 10.0, Color("#d9b27a"), 6.0)
		rope(cheese + Vector2(50, 0), right, 0.0 if active else 10.0, Color("#d9b27a"), 6.0)
		if arrive > 0.8: pose("pull", hero, 1.06, false, -0.12 * maxf(0.0, jerk) + 0.16 * maxf(0.0, -jerk) + strain * 0.006)
		else: pose("front", hero - Vector2(30, 0), 0.96)
		shadow(rat, 92.0 * size_up)
		put("ratking", rat, size_up, 0.06 * maxf(0.0, -jerk) - 0.07 * maxf(0.0, jerk) + strain * 0.004)
		put("cheese", cheese, 0.78, strain * 0.02)
		if hit_age < 1.1 and land_age > LAND + 0.4:
			var word: String = RATS[(floori(scene.step * 2.0) + scene.rounds) % RATS.size()] if hit else "Ha ha!"
			var width := text_width(word, 52) + 60.0
			var room := Rect2(minf(rat.x - 60.0, 880.0 - width), 262, width, 88)
			bubble(room, Vector2(rat.x - 16.0, 596.0 - 214.0 * size_up))
			label(word, room.get_center(), 52)
	goal(216, _caption())
	if active and land_age > LAND + 0.4: gauge(Vector2(90, 326), 50, active)


# ---- Water in front of whoever swims in it ----

func water(top: float, high: Color, deep: Color, from := -INF) -> void:
	from = maxf(from, west())
	var to := east()
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	var edge := PackedVector2Array()
	var count := ceili((to - from) / 29.8)
	for index in count + 1:
		var x := lerpf(from, to, index / float(count))
		edge.append(Vector2(x, top + sin(x * 0.045 + clock * 2.2) * 5.0))
		points.append(edge[index])
		colors.append(high)
	points.append(Vector2(to, view.y + 8.0))
	points.append(Vector2(from, view.y + 8.0))
	colors.append(deep)
	colors.append(deep)
	draw_polygon(points, colors)
	draw_polyline(edge, high.darkened(0.45), 6.0, true)
	for index in edge.size(): edge[index].y += 7.0
	draw_polyline(edge, high.lightened(0.42), 4.0, true)


# ---- The armored catfish ----

func _draw_catfish(active: bool) -> void:
	var done := land_age < LAND
	var arrive := out((land_age - LAND) / 0.7)
	var size_up := 1.0 + minf(0.22, 0.05 * shown_round)
	var foot := Vector2(132, 584)
	var leap := absf(sin(clock * (3.1 if active else 1.3)))
	var at := Vector2(lerpf(740.0, 486.0, pulled) + (1.0 - arrive) * (east() - 597.0), 652.0 - leap * 26.0)
	var lean := sin(clock * 2.3) * 0.05 - 0.10 * pulled
	if done:
		var fly := clampf(land_age / 0.55, 0.0, 1.0)
		var back := clampf((land_age - 1.3) / 0.55, 0.0, 1.0)
		var bank := Vector2(304, 606)
		at = Vector2(486, 640).lerp(bank, fly) - Vector2(0, sin(fly * PI) * 130.0)
		if fly >= 1.0: at = bank - Vector2(0, absf(sin(land_age * 12.0)) * 26.0)
		if back > 0.0: at = bank.lerp(Vector2(700, 720), back) - Vector2(0, sin(back * PI) * 150.0)
		lean = -0.5 * fly + back * 2.6
	if not done: put("splash", Vector2(at.x + 6.0, 612), 1.05 + 0.25 * leap, 0.0, Color(0.72, 1.0, 0.62, 0.9))
	put("catfish", at, size_up, lean)
	if done and land_age > 1.7: put("splash", Vector2(690, 612), 1.3, 0.0, Color(0.72, 1.0, 0.62, 0.9))
	# It always finds more armor somewhere.
	if hit and hit_age < 0.85:
		for index in 3:
			var t := hit_age / 0.85
			var side := float(index - 1)
			put("plate%d" % (index % 2), at + Vector2(-10 + side * (60.0 + 150.0 * t), -170.0 - sin(minf(1.0, t * 1.2) * PI) * 110.0 + 130.0 * t * t), 0.9, t * (6.0 + index * 2.0), Color(1, 1, 1, clampf((1.0 - t) * 4.0, 0.0, 1.0)))
	water(604, Color("#668f4e"), Color("#4f7843"), 336.0)
	if done: pose("cheer", foot - Vector2(46, absf(sin(land_age * 8.0)) * 14.0), 0.86)
	else:
		var drag := sin(clampf(hit_age / 0.5, 0.0, 1.0) * PI) * 34.0 if not hit else 0.0
		worker("rod", foot + Vector2(drag, 0), 246.0)
		var mouth := at + (Vector2(-52, -206) * size_up).rotated(lean)
		draw_polyline(PackedVector2Array([rod_tip(foot + Vector2(drag, 0), 246.0), mouth]), INK, 8.0, true)
		draw_polyline(PackedVector2Array([rod_tip(foot + Vector2(drag, 0), 246.0), mouth]), Color.WHITE, 3.5, true)
	goal(216, _caption())
	if active and land_age > LAND + 0.4: gauge(Vector2(814, 326), 50, active)


# ---- The shark ----

func _draw_shark(active: bool) -> void:
	var done := land_age < LAND
	var size_up := 0.96 + minf(0.2, 0.04 * shown_round)
	var near := smoothstep(0.52, 0.86, phase()) if active else 0.0
	if hit_age < 1.0: near = maxf(near, 1.0 - smoothstep(0.4, 0.9, hit_age))
	if done: near = 1.0 - smoothstep(LAND - 0.45, LAND, land_age)
	var bob := sin(clock * 1.7) * 4.0
	var bite := maxf(0.0, 1.0 - hit_age / 0.7) if not hit else 0.0
	var recoil := maxf(0.0, 1.0 - hit_age / 0.6) if hit else 0.0
	# Before it comes up there is only the fin, going round the boat.
	if near < 0.5:
		var way := clock * 0.9
		var place := Vector2(560.0 + cos(way) * 270.0, 500.0 + sin(way) * 44.0)
		var tone := Color(1, 1, 1, 1.0 - near * 2.0)
		put("build/fin", place + Vector2(0, sin(clock * 3.0) * 3.0), 0.72 + 0.2 * (sin(way) + 1.0) * 0.5, 0.0, tone, sin(way) < 0.0)
		draw_line(place + Vector2(-44, 2), place + Vector2(44, 2), Color(1, 1, 1, 0.75 * tone.a), 5.0, true)
	var shark := Vector2(600.0 + 46.0 * recoil - 40.0 * sin(bite * PI), lerpf(1000.0, 688.0, near) - (12.0 * absf(sin(land_age * 7.0)) if done else 0.0))
	var lean := 0.20 * recoil - 0.12 * sin(bite * PI) + sin(clock * 2.6) * 0.02
	if near > 0.02:
		put("shark", shark, size_up, lean)
		for side: float in [-1.0, 1.0]: put("splash", Vector2(shark.x + 22.0 + side * 118.0, 618), 0.86 * near, 0.0, Color(1, 1, 1, near), side < 0.0)
		# One star for every good boop so far.
		var stars := 5 if done else ceili(pulled * 5.0)
		for index in stars:
			var turn := clock * 3.0 + TAU * index / maxf(1.0, stars)
			star(shark + Vector2(-14.0 + cos(turn) * 96.0, -296.0 * size_up + sin(turn) * 20.0), 19.0, GOLD)
	var boat := Vector2(230, 636.0 + bob)
	var tilt := sin(clock * 1.3) * 0.02 + sin(bite * 18.0) * 0.16 * bite
	var stand := Vector2(boat.x - 4.0, boat.y - 68.0)
	if done: pose_at("cheer", stand - Vector2(0, absf(sin(land_age * 8.0)) * 12.0), 0.86, tilt)
	elif bite > 0.0: pose_at("fall", stand - Vector2(6, 30.0 * sin(bite * PI)), 0.94, tilt - 0.2)
	elif hit and hit_age < 0.32: pose_at("punch", stand + Vector2(54.0 * sin(hit_age / 0.32 * PI), -4), 1.06, -0.06)
	elif near > 0.25: pose_at("guard", stand + Vector2(sin(clock * 34.0) * 1.6, 0), 0.96, tilt)
	else: pose_at("front", stand, 0.9, tilt)
	put("rowboat", boat, 0.94, tilt)
	if hit and hit_age < 0.5: burst(shark + Vector2(-126, -238) * size_up, hit_age / 0.5, 1.2)
	if bite > 0.0:
		for index in 3: put("build/plank", boat + Vector2(110.0 + index * 34.0 + 120.0 * hit_age, -80.0 - sin(hit_age / 0.7 * PI) * (90.0 + index * 30.0)), 0.8, hit_age * (7.0 + index * 3.0), Color(1, 1, 1, clampf(bite * 2.0, 0.0, 1.0)))
	water(606, Color("#348cba"), Color("#2c7eae"))
	if done:
		var t := clampf((land_age - 0.25) / 0.6, 0.0, 1.0)
		var gift := Vector2(470, 470).lerp(boat + Vector2(56, -84), t) - Vector2(0, sin(t * PI) * 120.0)
		if land_age > 0.25: put("cargo%d" % (landed % 3), gift, 0.8, (1.0 - t) * 4.0)
		label("For me?", Vector2(238, 340), 56, Color.WHITE, clampf(land_age * 5.0 - 3.0, 0.0, 1.0) * clampf((LAND - land_age) * 4.0, 0.0, 1.0))
	goal(216, _caption())
	if active and land_age > LAND + 0.4: gauge(Vector2(820, 322), 50, active)


# Somebody standing in a boat has no shadow.
func pose_at(id: String, foot: Vector2, zoom: float, angle := 0.0) -> void:
	put("poses/" + id, foot, zoom, angle)


# ---- The kraken ----

const SKIN := Color("#8f63d2")

# One arm: thick at the root, thin at the tip, suckers along the inside.
func tentacle(path: PackedVector2Array, thick: float, thin: float, side := 1.0) -> void:
	var curve := Curve2D.new()
	for index in path.size():
		var before := path[maxi(0, index - 1)]
		var after := path[mini(path.size() - 1, index + 1)]
		var handle := (after - before) / 6.0
		curve.add_point(path[index], -handle, handle)
	var long := curve.get_baked_length()
	var count := maxi(8, ceili(long / 7.0))
	for pass_index in 3:
		for index in count + 1:
			var t := index / float(count)
			var at := curve.sample_baked(long * t)
			var r := lerpf(thick, thin, t)
			if pass_index == 0: draw_circle(at, r + 6.0, INK, true, -1, true)
			elif pass_index == 1: draw_circle(at, r, SKIN, true, -1, true)
			elif index % 4 == 2 and t < 0.94:
				var ahead := (curve.sample_baked(minf(long, long * t + 6.0)) - at).normalized()
				draw_circle(at + ahead.orthogonal() * r * 0.5 * side, r * 0.30, Color("#e3c4ff"), true, -1, true)


func _draw_kraken(active: bool) -> void:
	var done := land_age < LAND
	var arrive := out((land_age - LAND) / 0.6)
	var worried := done or pulled > 0.55
	for drop in 26:
		var fall := fmod(clock * 1.5 + drop * 0.137, 1.0)
		var x := west() - 3.0 + fmod(drop * 211.0, east() - west() + 66.0) - fall * 60.0
		var from := Vector2(x, 180.0 + fall * 430.0)
		draw_line(from, from + Vector2(-7, 30), Color(0.8, 0.9, 1.0, 0.34), 4.0, true)
	var lift := sin(clock * 1.4) * 6.0
	var sulk := 40.0 * smoothstep(0.4, 1.2, land_age) * (1.0 - smoothstep(LAND - 0.3, LAND, land_age)) if done else 0.0
	for index in 2:
		var out_to := 1.0 if index == 0 else -1.0
		var root := Vector2(738.0 + out_to * 66.0, 560.0 + sulk)
		var wave := sin(clock * 1.7 + index * 2.4) * 16.0
		tentacle(PackedVector2Array([root, root + Vector2(out_to * 16.0 + wave * 0.3, -120), root + Vector2(out_to * 30.0 + wave, -196), root + Vector2(out_to * 6.0 + wave * 1.8, -240)]), 24.0, 9.0, out_to)
	put("kraken1" if worried else "kraken0", Vector2(738, 640.0 + lift + sulk), 1.06, sin(clock * 1.1) * 0.02, Color.WHITE, false, Vector2(1.0, 1.0 + 0.012 * sin(clock * 2.2)))
	water(606, Color("#28617f"), Color("#1c4a6b"), 548.0)
	var table := Vector2(446, 612)
	shadow(table, 74)
	put("barrel", table, 1.0)
	var elbow := table + Vector2(0, -134)
	# From nearly lost to flat on the barrel.
	var shiver := sin(clock * 27.0) * 0.016 if active else 0.0
	var jerk := sin(clampf(hit_age / 0.4, 0.0, 1.0) * PI) * (0.10 if hit else -0.16)
	var angle := lerpf(-0.42, 1.18, pulled) + shiver + jerk * (1.0 if not done else 0.0)
	if done: angle = 1.32 + 0.05 * sin(land_age * 30.0) * maxf(0.0, 1.0 - land_age / 0.4)
	var hand := elbow + Vector2(0, -98).rotated(angle)
	var hero := Vector2(300, 598)
	var root := Vector2(610, 652)
	var wrist := hand + Vector2(16, 6).rotated(angle)
	if not done or land_age < 0.9:
		tentacle(PackedVector2Array([root.lerp(Vector2(760, 700), 1.0 - arrive), Vector2(566, 556), elbow + Vector2(56, -6), elbow.lerp(wrist, 0.55) + Vector2(28, 0).rotated(angle), wrist]), 27.0, 15.0)
	if done and land_age > 0.55: pose("cheer", hero - Vector2(20, absf(sin(land_age * 8.0)) * 16.0), 0.92)
	else:
		pose("guard", hero + Vector2(sin(clock * 27.0) * 1.2 if active else 0.0, 0), 1.18, false, 0.05 + 0.10 * pulled)
		_arm(hero + Vector2(30, -112), elbow + Vector2(-22, -8), hand)
	if done:
		burst(elbow + Vector2(90, -20), land_age / 0.7, 1.7)
		label("Slam!", Vector2(476, 408), 64, GOLD, clampf((1.3 - land_age) * 4.0, 0.0, 1.0))
	goal(216, _caption())
	if active and land_age > LAND + 0.4: gauge(Vector2(92, 326), 50, active)


# His arm in the same two tones as the rest of him.
func _arm(shoulder: Vector2, elbow: Vector2, hand: Vector2) -> void:
	for pass_index in 3:
		var tone: Color = [INK, Color("#0a8bff"), Color("#7cc8ff")][pass_index]
		var width: float = [40.0, 28.0, 6.0][pass_index]
		var move := Vector2(-6, -5) if pass_index == 2 else Vector2.ZERO
		draw_line(shoulder + move, elbow + move, tone, width, true)
		draw_line(elbow + move, hand + move, tone, width, true)
		if pass_index < 2:
			draw_circle(elbow, width * 0.5, tone, true, -1, true)
			draw_circle(hand, width * 0.5 + 9.0, tone, true, -1, true)
		else: draw_circle(hand + Vector2(-9, -9), 6.0, tone, true, -1, true)
