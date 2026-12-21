extends "res://scripts/scenes/scene_stage.gd"

# He is not fishing for fish. Every compliment makes him bigger, and a rude
# remark takes half of it away again.

const SEATS := [Vector2(462, 606), Vector2(632, 606), Vector2(800, 606)]
const RUDE := ["Meh.", "Is that a hat?", "Seen better.", "Who is this?", "My mom fishes.", "Sit down."]
const TALK := 1.9
const PARTY := 2.4

var pride := 0.0
var talk_age := 9.0
var line := ""
var rude := false
var speaker := 0
var speaker_fish := 0
var party_age := 9.0


static func pictures(_id: String) -> Array:
	return ["scenes/fishing", "barriers/workers/rod", "scenes/rest", "scenes/poses"]


func setup_world() -> void:
	sheet = "fishing"


func help_text() -> String:
	return "Cast a line and wait for something nice. Every compliment makes you more confident, and confidence is worth XP. A miss gets you a rude remark, and half of your confidence is gone."


func finale() -> bool:
	return party_age < PARTY


func on_event(event: Dictionary) -> void:
	if not event.has("success"): return
	talk_age = 0.0
	rude = not event.success
	speaker = (speaker + 1 + (floori(scene.step) + scene.rounds) % 2) % SEATS.size()
	speaker_fish = [0, 3, 4, 10, 12, 14, 5, 11][absi(hash("%d|%d|%s" % [scene.rounds, floori(scene.step * 2.0), rude])) % 8]
	if rude: line = RUDE[(floori(scene.step) + scene.rounds * 3) % RUDE.size()]
	elif event.has("find"): line = str(scene.rules.names[int(event.find)])
	if event.done:
		party_age = 0.0
		pop_rewards(event.rewards, Vector2(396, 470))


func sync_world() -> void:
	pride = scene.combo
	talk_age = 9.0
	party_age = 9.0


func move_world(delta: float, _active: bool) -> bool:
	talk_age += delta
	party_age += delta
	pride = lerpf(pride, float(scene.combo), 1.0 - exp(-delta * 6.0))
	return talk_age < TALK + 0.3 or party_age < PARTY or absf(pride - scene.combo) > 0.02


func draw_world(active: bool) -> void:
	var party := finale()
	var foot := Vector2(122, 566)
	var side := 206.0 + pride * 12.0
	var shame := maxf(0.0, 1.0 - talk_age / 0.8) if rude else 0.0
	if party: pose("cheer" if fmod(party_age, 1.2) < 0.6 else "flex", foot - Vector2(-10, absf(sin(party_age * 7.0)) * 14.0), side / 252.0)
	elif shame > 0.3: pose("sit", foot + Vector2(sin(talk_age * 40.0) * 4.0 * shame, 0), side / 236.0)
	else:
		worker("rod", foot, side)
		var tip := rod_tip(foot, side)
		var float_at := Vector2(388, 604.0 + sin(clock * 2.2) * 4.0)
		for pass_index in 2: draw_polyline(PackedVector2Array([tip, tip.lerp(float_at, 0.5) + Vector2(0, 26), float_at]), INK if pass_index == 0 else Color.WHITE, 8.0 if pass_index == 0 else 3.5, true)
		put("buoy", float_at, 0.42, sin(clock * 2.2) * 0.1)
	if party:
		for index in SEATS.size():
			var hop := absf(sin(party_age * 5.0 + index * 1.1))
			_draw_head(index, [0, 10, 12][index], 0.75 + 0.45 * hop)
			if index != 1: put("rest/heart", SEATS[index] + Vector2(0, -156.0 - fmod(party_age * 70.0 + index * 40.0, 130.0)), 0.9, sin(party_age * 5.0 + index) * 0.2, Color(1, 1, 1, clampf((PARTY - party_age) * 3.0, 0.0, 1.0)))
		burst(foot - Vector2(0, 150), party_age / 0.9, 2.0)
		label("Biggest fan club ever!" if scene.rounds % 3 == 0 else ("They love you!" if scene.rounds % 3 == 1 else "What a crowd!"), Vector2(600, 372), 52, GOLD, clampf(party_age * 5.0, 0.0, 1.0) * clampf((PARTY - party_age) * 4.0, 0.0, 1.0))
	elif talk_age < TALK:
		var rise := minf(out(talk_age / 0.3), out((TALK - talk_age) / 0.3))
		_draw_head(speaker, speaker_fish, rise)
		if rise > 0.6:
			var seat: Vector2 = SEATS[speaker]
			var width := maxf(150.0, text_width(line, 52) + 60.0)
			var room := Rect2(clampf(seat.x - width * 0.5, 268.0, 886.0 - width), 330, width, 90)
			bubble(room, seat + Vector2(-14, -142), Color("#ffd9d2") if rude else Color.WHITE)
			label(line, room.get_center(), 52, Color("#ff7a68") if rude else GOLD)
	elif active:
		# Someone is already looking up.
		var next := (speaker + 1) % SEATS.size()
		var peek := smoothstep(0.55, 0.95, phase()) * 0.42
		if peek > 0.02: _draw_head(next, 12 if next == 1 else 0, peek)
	_draw_pride()
	goal(216, "%d of %d compliments" % [floori(scene.need()) if party else floori(scene.step), roundi(scene.need())])


func _draw_head(seat: int, fish: int, rise: float) -> void:
	var at: Vector2 = SEATS[seat] + Vector2(0, 78.0 - 150.0 * rise)
	put("fish%02d" % fish, at, 1.15, 0.36 + sin(clock * 5.0 + seat) * 0.05)
	put("splash", SEATS[seat] + Vector2(4, 12), 0.72 * clampf(rise * 1.6, 0.0, 1.0))


# Ten hearts of confidence and what they are worth.
func _draw_pride() -> void:
	var text := "+%d%% XP" % (scene.combo * 5)
	var from := 450.0 - (10 * 44.0 + 24.0 + text_width("+50% XP")) * 0.5 + 22.0
	for index in 10:
		var on := clampf(pride - index, 0.0, 1.0)
		var at := Vector2(from + index * 44.0, 304)
		if on < 1.0: put("rest/heart", at, 0.70, 0.0, Color(0.13, 0.10, 0.14, 0.62))
		if on > 0.0: put("rest/heart", at, 0.70 * (0.5 + 0.5 * spring(on)))
	label(text, Vector2(from + 10 * 44.0 + text_width("+50% XP") * 0.5, 284), 48, GOLD if scene.combo > 0 else Color("#cfc4b4"))
