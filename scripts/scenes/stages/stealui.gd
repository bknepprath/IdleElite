extends "res://scripts/scenes/scene_stage.gd"

# The last thing left to steal is this activity itself. Every success takes one
# piece of its own card. When nothing is left, he gives it all back.

const PIECES := ["xp", "title0", "time", "medal", "title2", "success", "info", "title1", "stamina", "lamp", "shadow", "wall"]
const FLY := 0.6
const BACK := 3.2
const HERO := Vector2(420, 586)

var gone := 0
var fly_age := 9.0
var flying := []
var back_age := 9.0
var medal_hidden := false


static func pictures(_id: String) -> Array:
	return ["scenes/thieving", "scenes/rest", "barriers/workers/crowbar", "scenes/poses"]


func setup_world() -> void:
	sheet = "thieving"
	add_target("grab", Rect2(250, 300, 400, 300), tap_scene, "Steal faster")


func help_text() -> String:
	return "Every success steals one piece of this very card. Tap when the needle is on gold to grab two at once. Once everything is gone, it all comes back and you start over."


func target_enabled(_id: String) -> bool:
	return running() and back_age > BACK


# Everything drops back into place before the show is over.
func finale() -> bool:
	return back_age < BACK - 0.8


func on_event(event: Dictionary) -> void:
	if not event.has("success"): return
	var now: int = PIECES.size() if event.done else floori(scene.step)
	flying = []
	for index in range(gone, mini(now, PIECES.size())): flying.append(PIECES[index])
	gone = now
	fly_age = 0.0
	if event.done:
		back_age = 0.0
		pop_rewards(event.rewards, Vector2(650, 330))
	_sync_medal()


func sync_world() -> void:
	gone = floori(scene.step)
	flying = []
	fly_age = 9.0
	back_age = 9.0
	_sync_medal()


func move_world(delta: float, _active: bool) -> bool:
	var was := back_age
	fly_age += delta
	back_age += delta
	if was < BACK - 0.8 and back_age >= BACK - 0.8:
		gone = floori(scene.step)
		flying = []
		host._audio_director().play_production_delivery()
	_sync_medal()
	return fly_age < FLY or back_age < BACK + 0.6


func _taken(piece: String) -> bool:
	return PIECES.find(piece) < gone


func _sync_medal() -> void:
	if not is_instance_valid(card.get("medal")): return
	var hide := _taken("medal")
	if hide == medal_hidden and not hide: return
	medal_hidden = hide
	card.medal.modulate.a = 0.0 if hide else 1.0
	if is_instance_valid(help_button): help_button.modulate.a = 0.0 if _taken("info") else 1.0


# Pieces drop back into place with a bounce.
func _settle_y() -> float:
	if back_age < BACK - 0.8 or back_age > BACK + 0.4: return 0.0
	var t := (back_age - BACK + 0.8) / 1.2
	return -absf(cos(t * PI * 2.5)) * 90.0 * (1.0 - t)


func draw_world(active: bool) -> void:
	if _taken("wall"):
		# Even the picture is gone.
		fill_face(Color("#8f959c"), Color("#7b8188"))
		for index in range(1, 9): draw_line(Vector2(index * 112.0, 5), Vector2(index * 112.0, view.y), Color("#858b92"), 6)
	if not _taken("lamp"):
		shadow(Vector2(764, 500), 44)
		put("rest/lantern", Vector2(764, 504 + _settle_y()), 1.35)
	var full := float(gone) / PIECES.size()
	var sack := Vector2(188, 592)
	if not _taken("shadow"): shadow(sack, 82 + 40 * full)
	var gulp := maxf(0.0, 1.0 - absf(fly_age - FLY) / 0.18)
	put("lootsack", sack, 0.86 + 1.02 * full, 0.0, Color.WHITE, false, Vector2(1.0 + 0.10 * gulp, 1.0 - 0.08 * gulp))
	if back_age < BACK:
		var bashful := back_age > 1.0
		put("poses/" + ("cheer" if not bashful else "stand"), HERO + Vector2(40, 0 if bashful else -absf(sin(back_age * 9.0)) * 18.0), 1.0)
		if bashful and back_age < BACK - 0.7:
			bubble(Rect2(480, 246, 360, 92), HERO + Vector2(86, -150))
			var say := "Fine. Keep it."
			label(say, Vector2(660, 292), 48)
	else:
		if not _taken("shadow"): shadow(HERO, 64)
		worker("crowbar", HERO, 236.0, false, -1, Color.WHITE)
		if active: gauge(HERO + Vector2(94, -172), 52, active)
	if fly_age < FLY: _draw_flying(sack)
	var text := "%d of %d" % [mini(gone, PIECES.size()), PIECES.size()]
	if scene.tapped: text = "Two at once!"
	label(text, Vector2(720, 560), 48, GOLD if scene.tapped else Color.WHITE)


func _home(piece: String) -> Vector2:
	match piece:
		"xp", "stamina", "time", "success": return Vector2(stat_x[STATS.find(piece)], 135)
		"title0": return Vector2(290, 57)
		"title1": return Vector2(430, 57)
		"title2": return Vector2(590, 57)
		"medal": return Vector2(66, 62)
		"info": return Vector2(850, 52)
		"lamp": return Vector2(764, 420)
	return Vector2(450, 420)


func _draw_flying(sack: Vector2) -> void:
	var t := fly_age / FLY
	for index in flying.size():
		var piece: String = flying[index]
		var at := _home(piece).lerp(sack - Vector2(0, 150), t * t) - Vector2(0, sin(t * PI) * 90.0)
		var zoom := lerpf(1.0, 0.45, t)
		draw_set_transform(origin + at * unit, t * 5.0, Vector2.ONE * unit * zoom)
		if piece in STATS: icon(piece, Vector2.ZERO, 62.0)
		elif piece.begins_with("title"): label(_words()[int(piece.right(1))], Vector2.ZERO, 60)
		elif piece == "medal": star(Vector2.ZERO, 44, GOLD)
		elif piece == "info":
			draw_circle(Vector2.ZERO, 30, INK, true, -1, true)
			label("?", Vector2.ZERO, 48)
		elif piece == "shadow": draw_circle(Vector2.ZERO, 40, Color(0, 0, 0, 0.5), true, -1, true)
		elif piece == "lamp": put("rest/lantern", at + Vector2(0, 40), zoom, t * 5.0)
		else:
			# The wallpaper, rolled up.
			pill(Rect2(-104, -34, 208, 68), Color("#5d3f86"))
			for stripe in 4: draw_line(Vector2(-60 + stripe * 40, -27), Vector2(-60 + stripe * 40, 27), Color("#7a5aa8"), 9)
		reset()


func _words() -> PackedStringArray:
	return str(card.action.name).split(" ")


func draw_header() -> void:
	var words := _words()
	var pixels := 60
	var gap := 18.0
	var width := gap * (words.size() - 1)
	for word in words: width += text_width(word, pixels)
	var x := 450.0 - width * 0.5
	var drop := _settle_y()
	for index in words.size():
		var span := text_width(words[index], pixels)
		if not _taken("title%d" % index): label(words[index], Vector2(x + span * 0.5, 57 + drop), pixels)
		x += span + gap
	for index in STATS.size():
		var stat: String = STATS[index]
		if _taken(stat): continue
		var text := str(card.get("last_" + stat + "_text", ""))
		var center: float = stat_x[index]
		icon(stat, Vector2(center - 0.5 * (text_width(text) + 8), 135 + drop), 52.0)
		label(text, Vector2(center + 30, 135 + drop))
