extends Control

# Both the groove and the fill follow this single clockwise path. A changing
# aspect ratio changes the contour length, never the fraction of it earned.
const Medals = preload("res://scripts/achievements/presentation.gd")
const HeaderStats = preload("res://scripts/ui/activity_header_stats.gd")
const RaisedButton = preload("res://scripts/ui/raised_icon_button.gd")
const CLOSED_HEIGHT := 338.0
const OPEN_HEIGHT := 704.0
const STAT_NAMES := {
	"accuracy": "success", "stamina": "stamina cost", "time": "action time", "food": "food", "mastery": "medal XP",
}
const INK := Color("#1b1513")
const HONEY := Color("#ffc926")
const IVORY := Color("#fff4cc")
const LIGHT := Color("#fffdf5")

var host: Node
var skill_id: String
var tier: int
var expanded: bool
var top: Button
var panel: Button
var help: Button
var lens: RaisedButton
var ribbon: Color
var _font: Font
var _data := {}
var _goals := []
var _previous_goals := []
var _textures := {}
var _perimeter := PackedVector2Array()
var _distances := PackedFloat32Array()
var _displayed := 0.0
var _from := 0.0
var _to := 0.0
var _swing := false
var _time := 0.0
var _version := -1
var _traced_width := 0.0
var _openness := 0.0
var _previous_rank := 0
var _spent := 0.0

const RANK_IMPACT := 0.36
const RESET_START := 0.49
const RESET_END := 0.82
const SWING_SECONDS := 0.76


func setup(game: Node, skill: String, number: int, color: Color) -> void:
	host = game
	skill_id = skill
	tier = number
	ribbon = color
	_font = host.app_bold_font
	mouse_filter = MOUSE_FILTER_PASS
	set_meta("detail_lazy_tier_banner", true)
	set_process(false)
	resized.connect(_trace)


func _ready() -> void:
	# Lazily mounted rows can already have their final width on entry. Their
	# first resize signal then comes only when a player opens the drawer.
	if _perimeter.is_empty(): _trace()


func set_expanded(is_open: bool) -> void:
	expanded = is_open
	set_drawer_height(OPEN_HEIGHT if expanded else CLOSED_HEIGHT)
	sync()


func set_drawer_height(height: float) -> void:
	_openness = clampf(inverse_lerp(CLOSED_HEIGHT, OPEN_HEIGHT, height), 0.0, 1.0)
	custom_minimum_size.y = height
	size.y = height
	expanded = _openness > 0.0
	panel.visible = expanded
	panel.size.y = maxf(0.0, height - CLOSED_HEIGHT)
	# The sheet slides out from behind the wood. Only the exposed controls
	# can intercept a tap, even when a second tap reverses the motion.
	help.visible = _openness > 0.90
	help.position.y = 325.0 - _sheet_offset()
	help.modulate.a = smoothstep(0.90, 1.0, _openness)
	if expanded and not lens:
		lens = RaisedButton.new()
		lens.name = "TierLens"
		lens.position = Vector2(85, 318)
		lens.size = Vector2(192, 87)
		lens.z_index = 105
		lens.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		lens.accessibility_name = "Use a polished lens"
		lens.setup(host, "Use", Color("#1483bd"), host._material_collection_surface().open_lens.bind(lens, skill_id), true)
		add_child(lens)
		host.material_runtime.lens_amount_changed.connect(_sync_lens)
	_sync_lens()
	queue_redraw()


func _sheet_offset() -> float:
	return (1.0 - _openness) * (OPEN_HEIGHT - 171.0)


func _sync_lens() -> void:
	if not lens: return
	lens.visible = help.visible and host.material_runtime.amount("lens") >= 1.0
	lens.position.y = 318.0 - _sheet_offset()
	lens.modulate.a = help.modulate.a
	if lens.visible and not lens.picture:
		lens.picture = host.visual_texture_cache._texture_or_visual_fallback(host.material_runtime.icon_path("lens"))
		lens.queue_redraw()


func sync() -> void:
	var version: int = host._action_runtime().stat_cache_version
	if version == _version: return
	_version = version
	var next := AchievementState.tier_medal_counts(host, skill_id, tier)
	if next.is_empty(): return
	if next == _data:
		if expanded: queue_redraw()
		return
	var initial := _data.is_empty()
	if not _swing or _time >= RANK_IMPACT: _previous_goals = _goals
	_previous_rank = _shown_rank() if not initial else int(next.rank)
	_swing = not initial and next.rank > _previous_rank
	_data = next
	_goals = AchievementState.tier_support_goals(host, skill_id, tier)
	_to = float(next.lap) / float(next.step)
	_from = _displayed
	_time = 0.0
	_spent = 0.0
	if initial or (not _swing and _to <= _from) or not is_visible_in_tree():
		_displayed = _to
		_swing = false
		set_process(false)
	else:
		set_process(true)
	accessibility_name = "Tier %d, %s" % [tier, _progress_text()]
	top.accessibility_name = accessibility_name
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	if _swing:
		# Finish the old medal, let it land, then drain clockwise. Never
		# animate backwards when an offline award crosses several ranks.
		_displayed = lerpf(_from, 1.0, smoothstep(0.0, RANK_IMPACT, _time))
		if _data.rank < host.MASTERY_MAX_LEVEL:
			_spent = smoothstep(RESET_START, RESET_END, _time)
			if _time >= RESET_END:
				_spent = 0.0
				_displayed = _to * smoothstep(RESET_END, RESET_END + 0.36, _time)
	else:
		_displayed = lerpf(_from, _to, smoothstep(0.0, 0.46, _time))
	if _time >= (RESET_END + 0.36 if _swing else 0.46):
		_displayed = _to
		_swing = false
		set_process(false)
	queue_redraw()


func _shown_rank() -> int:
	return _previous_rank if _swing and _time < RANK_IMPACT else int(_data.rank)


func _trace() -> void:
	var w := size.x
	if w < 100.0 or is_equal_approx(_traced_width, w): return
	_traced_width = w
	var c := w * 0.5
	var right := PackedVector2Array([Vector2(c, 27)])
	_curve(right, Vector2(c + 19, 27), Vector2(c + 28, 58), Vector2(w * 0.71, 58))
	_curve(right, Vector2(w * 0.88, 58), Vector2(w - 93, 47), Vector2(w - 64, 42))
	_curve(right, Vector2(w - 39, 37), Vector2(w - 29, 48), Vector2(w - 30, 77))
	_curve(right, Vector2(w - 37, 218), Vector2(w - 92, 266), Vector2(w * 0.78, 266))
	_curve(right, Vector2(w * 0.56, 266), Vector2(c + 49, 259), Vector2(c + 11, 293))
	_curve(right, Vector2(c + 7, 297), Vector2(c + 4, 298), Vector2(c, 298))
	_perimeter = right.duplicate()
	for i in range(right.size() - 2, -1, -1):
		_perimeter.append(Vector2(w - right[i].x, right[i].y))
	_distances.resize(_perimeter.size())
	_distances[0] = 0.0
	for i in range(1, _perimeter.size()):
		_distances[i] = _distances[i - 1] + _perimeter[i - 1].distance_to(_perimeter[i])
	queue_redraw()


func _curve(points: PackedVector2Array, a: Vector2, b: Vector2, end: Vector2) -> void:
	var start := points[-1]
	for i in range(1, 17):
		points.append(start.bezier_interpolate(a, b, end, float(i) / 16.0))


func _filled_path(progress: float) -> PackedVector2Array:
	if progress >= 1.0 and _spent <= 0.0: return _perimeter
	if progress <= 0.0 or _distances.is_empty(): return PackedVector2Array()
	var end := _distances[-1] * progress
	var i := clampi(_distances.bsearch(end), 1, _perimeter.size() - 1)
	var first := 0
	var path := PackedVector2Array()
	if _spent > 0.0:
		var start := _distances[-1] * _spent
		first = clampi(_distances.bsearch(start), 1, i)
		path.append(_perimeter[first - 1].lerp(_perimeter[first], inverse_lerp(_distances[first - 1], _distances[first], start)))
	path.append_array(_perimeter.slice(first, i))
	var u := inverse_lerp(_distances[i - 1], _distances[i], end)
	path.append(_perimeter[i - 1].lerp(_perimeter[i], u))
	return path


func _progress_text() -> String:
	if _shown_rank() == host.MASTERY_MAX_LEVEL: return "%d medals (Max)" % _data.earned
	var lap := int(_data.lap)
	var rank := _shown_rank()
	if rank < _data.rank: lap = int(_data.step)
	var text := "%d / %d to %s" % [lap, _data.step, MasteryState.medal_name(rank + 1)]
	if _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 53).x > size.x * 0.42:
		return "%d / %d to rank %d" % [lap, _data.step, rank + 1]
	return text


func _draw() -> void:
	if _data.is_empty() or _perimeter.is_empty(): return
	if expanded: _drawer()
	_board()
	_hanging_medal()
	var c := size.x * 0.5
	_label("Tier %d" % tier, Vector2(c, 124), 78, Color.WHITE, 19)
	_label(_progress_text(), Vector2(c, 202), 53, IVORY, 14)
	var tip := Vector2(size.x * 0.828, 156)
	draw_set_transform(tip, PI * _openness)
	_mark(PackedVector2Array([Vector2(-27, -12), Vector2(0, 12), Vector2(27, -12)]), IVORY)
	draw_set_transform(Vector2.ZERO)


func _board() -> void:
	# The three wood planes share the crest so the rail follows the rim at
	# every width. The grain stops short of the lettering and the rim.
	var c := size.x * 0.5
	draw_set_transform(Vector2(0, 15))
	draw_colored_polygon(_perimeter, Color("#783818"))
	draw_polyline(_perimeter, INK, 34.0, true)
	draw_polyline(_perimeter, Color("#833b18"), 20.0, true)
	draw_set_transform(Vector2.ZERO)
	draw_colored_polygon(_perimeter, Color("#ad511c"))
	draw_set_transform(Vector2(0.018 * size.x, 3), 0.0, Vector2(0.964, 0.893))
	draw_colored_polygon(_perimeter, Color("#ffcd65"))
	draw_set_transform(Vector2(0.018 * size.x, 14), 0.0, Vector2(0.964, 0.872))
	draw_colored_polygon(_perimeter, Color("#ee9131"))
	draw_set_transform(Vector2.ZERO)
	for side in [-1, 1]:
		draw_set_transform(Vector2(c, 0), 0.0, Vector2(side * size.x / 984.0, 1))
		_grain(Vector2(130, 109), Vector2(285, 113), Vector2(402, 96), 5, Color("#fdb245"))
		_grain(Vector2(193, 133), Vector2(317, 144), Vector2(379, 139), 4, Color("#d87725"))
		_grain(Vector2(210, 191), Vector2(273, 186), Vector2(385, 199), 5, Color("#d87725"))
		_grain(Vector2(176, 223), Vector2(224, 218), Vector2(310, 226), 4, Color("#f8a938"))
	draw_set_transform(Vector2.ZERO)
	draw_polyline(_perimeter, INK, 34.0, true)
	draw_polyline(_perimeter, Color("#62351e"), 18.0, true)
	var path := _filled_path(_displayed)
	if path.size() < 2: return
	draw_polyline(path, HONEY, 19.0, true)
	draw_polyline(path, Color("#fff179"), 7.0, true)
	if _displayed < 1.0:
		draw_circle(path[-1], 9.2, Color("#fff7ba"), true, -1.0, true)
	if _spent > 0.0:
		_spark(path[0], 23.0 * sin(PI * _spent))
	elif _time > 0.0 and _time < 0.46:
		_spark(path[-1], 24.0 * sin(PI * _time / 0.46))


func _grain(a: Vector2, mid: Vector2, b: Vector2, width: float, color: Color) -> void:
	var points := PackedVector2Array([a])
	_curve(points, mid - Vector2(35, width), mid + Vector2(15, -width), b)
	_curve(points, mid + Vector2(15, width), mid - Vector2(35, -width), a)
	draw_colored_polygon(points, color)


func _spark(center: Vector2, r: float) -> void:
	if r < 1.0: return
	var pts := PackedVector2Array()
	for i in 8:
		pts.append(center + Vector2.UP.rotated(PI * 0.25 * i) * (r if i % 2 == 0 else r * 0.32))
	draw_colored_polygon(pts, LIGHT)


func _hanging_medal() -> void:
	var rank := _shown_rank()
	if rank == 0: return
	var pin := Vector2(size.x * 0.18, 86)
	var angle := 0.0
	if _swing:
		var t := clampf(_time - RANK_IMPACT, 0.0, SWING_SECONDS)
		angle = sin(15.0 * t) * 0.27 * pow(1.0 - t / SWING_SECONDS, 2)
	draw_set_transform(pin, angle)
	var center := Vector2(0, 81)
	draw_rect(Rect2(-42, 0, 84, 74), INK)
	draw_rect(Rect2(-34, 0, 68, 72), ribbon)
	for x in [-26, 19]:
		draw_rect(Rect2(x, 1, 7, 72), Color(1, 1, 1, 0.47))
	draw_line(Vector2(-49, 0), Vector2(49, 0), INK, 19.0, true)
	draw_line(Vector2(-42, -1), Vector2(42, -1), Color("#ffd37a"), 8.0, true)
	var pop := 1.0
	if _swing: pop += 0.14 * sin(PI * clampf((_time - RANK_IMPACT) / 0.26, 0.0, 1.0))
	_medal(rank, center, Vector2(192, 135) * pop, true)
	draw_set_transform(Vector2.ZERO)


func _medal(level: int, center: Vector2, box: Vector2, shadow := false) -> void:
	if not _textures.has(level):
		_textures[level] = Medals.mastery_medal_visual_texture(level, host.MASTERY_MAX_LEVEL,
			Callable(host.visual_texture_cache, "_texture"), Callable(host.visual_texture_cache, "_visual_fallback_texture"))
	var texture: Texture2D = _textures[level]
	if texture == null: return
	var span := texture.get_size()
	span *= minf(box.x / span.x, box.y / span.y)
	var rect := Rect2(center - 0.5 * span, span)
	if shadow: draw_texture_rect(texture, Rect2(rect.position + Vector2(0, 6), span), false, Color(0.17, 0.07, 0.0, 0.35))
	draw_texture_rect(texture, rect, false)


func _mark(points: PackedVector2Array, color: Color) -> void:
	for width in [27.0, 13.0]:
		var tint := INK if width > 20.0 else color
		draw_polyline(points, tint, width, true)
		for p in points: draw_circle(p, width * 0.5, tint, true, -1.0, true)


func _label(text: String, center: Vector2, pixels: int, color: Color, stroke := 0) -> void:
	var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	var start := (center + Vector2(-width, _font.get_ascent(pixels) - _font.get_descent(pixels)) * 0.5).round()
	if stroke > 0: draw_string_outline(_font, start, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, stroke, INK)
	draw_string(_font, start, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)


func _reward_amount(goal: Dictionary, delta_bp := 0) -> String:
	var points := float(goal.amount) * (1.0 if goal.stat == "accuracy" else 100.0)
	if delta_bp > 0: points = delta_bp / 100.0
	var sign := "-" if goal.stat in ["stamina", "time"] else "+"
	return sign + String.num(points, 2).trim_suffix(".0") + "%"


func _next_reward() -> String:
	if _shown_rank() < _data.rank: return "Rank %d" % _data.rank
	if _data.next_perk < 0: return "Rank %d / %d" % [_data.rank, host.MASTERY_MAX_LEVEL]
	var goal: Dictionary = _goals[_data.next_perk]
	var name_text: String = STAT_NAMES[goal.stat]
	return "%s %s at rank %d" % [_reward_amount(goal, _data.next_bp), name_text, _data.rank + 1]


func _stat_row(y: float, ink: Color, line: Color) -> void:
	var goals := _previous_goals if _shown_rank() < _data.rank else _goals
	# Split spare width, not the text. A late success bonus can read +16.78%.
	var groups := []
	var space := size.x - 136.0
	for goal: Dictionary in goals:
		var key: String = {"accuracy":"success", "mastery":"xp"}.get(goal.stat, goal.stat)
		if not _textures.has(key):
			var texture: Texture2D = host.visual_texture_cache._texture_or_visual_fallback(HeaderStats.SYMBOLS[key])
			_textures[key] = HeaderStats.compact_texture(texture)
		var icon: Texture2D = _textures[key]
		var span := icon.get_size()
		span *= minf(84.0 / span.x, 66.0 / span.y)
		var amount := _reward_amount(goal) if goal.completed else "0%"
		var width := _font.get_string_size(amount, HORIZONTAL_ALIGNMENT_LEFT, -1, 52).x
		space -= width + span.x + 10
		# The crosshair has extra transparent margin on all four sides.
		var scale_factor := 1.39 if key == "success" else (1.25 if key == "food" else 1.0)
		groups.append({"amount":amount, "width":width, "span":span, "icon":icon, "scale":scale_factor})
	var pad := space / (2 * groups.size())
	var x := 68.0
	for i in groups.size():
		var group: Dictionary = groups[i]
		if i > 0: draw_line(Vector2(x, y - 35), Vector2(x, y + 35), line, 4, true)
		var span: Vector2 = group.span
		var box := span * float(group.scale)
		x += pad
		draw_texture_rect(group.icon, Rect2(Vector2(x + span.x * 0.5, y) - box * 0.5, box), false)
		x += span.x + 10
		_label(group.amount, Vector2(x + group.width * 0.5, y), 52, ink)
		x += group.width + pad


func _rank_track(y: float, line: Color) -> void:
	var n: int = host.MASTERY_MAX_LEVEL
	var pitch := (size.x - 172.0) / n
	for i in n:
		var p := Vector2(86.0 + i * pitch, y - 14)
		var cell := Rect2(p, Vector2(pitch - 4, 29))
		var full := i < _shown_rank()
		draw_rect(cell, INK if full else line)
		if full:
			var shade: Color = MasteryState.MEDAL_ACCENTS[i]
			draw_rect(cell.grow(-4), shade)
			draw_rect(Rect2(p + Vector2(4, 4), Vector2(cell.size.x - 8, 6)), shade.lightened(0.48))
		else:
			draw_rect(cell.grow(-4), Color("#674a39") if host.dark_mode_enabled else Color("#f4dcb3"))


func _drawer() -> void:
	var w := size.x
	var c := w * 0.5
	var dark: bool = host.dark_mode_enabled
	var paper := Color("#322c30") if dark else Color("#fff3d7")
	var ink := LIGHT if dark else INK
	var line := Color("#776149") if dark else Color("#dbba83")
	var sheet := StyleBoxFlat.new()
	sheet.bg_color = paper
	sheet.set_corner_radius_all(46)
	sheet.border_color = INK
	sheet.set_border_width_all(9)
	sheet.shadow_color = Color("#291600", 0.22)
	sheet.shadow_size = 3
	sheet.shadow_offset = Vector2(0, 10)
	var dy := _sheet_offset()
	draw_style_box(sheet, Rect2(46, 145, w - 92, OPEN_HEIGHT - 171 - dy))
	if 363.0 - dy > 198.0:
		var heading := "Tier %d perks" % tier if tier == _data.target else "Boosts Tier %d" % _data.target
		_label(heading, Vector2(c, 363 - dy), 61, ink)
	var gold := Color("#ffdc65") if dark else Color("#924015")
	if 412.0 - dy > 145.0:
		draw_line(Vector2(85, 412 - dy), Vector2(w - 85, 412 - dy), line, 4.0, true)
	if 474.0 - dy > 185.0: _stat_row(474.0 - dy, ink, line)
	if 555.0 - dy > 166.0: _rank_track(555.0 - dy, line)
	if 617.0 - dy > 190.0: _label(_next_reward(), Vector2(c, 617 - dy), 52, gold)
