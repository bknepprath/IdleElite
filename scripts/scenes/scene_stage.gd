extends Control

# The shared face of every living scene: header, worker, taps, goal, upgrades.
# scripts/scenes/stages/<kind>.gd extends this and draws one kind of world.
# Everything is measured in scene units. The world is 900 units wide and stands
# in the middle. Wider cards show more on both sides, from west() to east().

const HeaderStats = preload("res://scripts/ui/activity_header_stats.gd")
const SceneArt = preload("res://scripts/scenes/scene_art.gd")
const UpgradeButton = preload("res://scripts/ui/arena_upgrade_button.gd")
const GameFormatting = preload("res://scripts/core/formatting.gd")
const ThemeStyles = preload("res://scripts/ui/theme_styles.gd")
const Rules = preload("res://scripts/scenes/scene_rules.gd")
const INK := Color("#17151a")
const GOLD := Color("#ffdb41")
const CREAM := Color("#fff3cf")
const WIDTH := 900.0
const UNIT := 1.04
# Card face below the picture: the progress rail and the raised edge.
const FOOT := 74.0
const HEADER := 172.0
const STATS := ["xp", "stamina", "time", "success"]
const UPGRADE_ROW := 142.0
const EFFECTS := {
	"step": "Progress per success", "xp": "More XP from this activity", "payout": "More materials", "grip": "A miss loses less",
	"guard": "Misses you can take", "slots": "How many fill at once", "fill": "Time to fill", "luck": "More rare finds", "comfort": "More stamina from resting here",
}
const WORKERS := "res://assets/content/barriers/workers/%s.png"
const WORKER_ANCHOR := Vector2(203, 540)
const CHOP_ANCHOR := Vector2(320, 600)
const GROVE_FEET := [Vector2(256, 494), Vector2(241, 491), Vector2(234, 490), Vector2(249, 479), Vector2(237, 476), Vector2(234, 474)]
# Rod tips on the 600 pixel cells of the rod sheet.
const ROD_TIPS := [Vector2(423, 272), Vector2(457, 354), Vector2(489, 426), Vector2(399, 285), Vector2(391, 170), Vector2(402, 264)]

var host
var card: Dictionary
var scene: Rules
var key := ""
# Keeps the progress rail that every regular card has.
var regular_layout := true
var sheet := ""
var view := Vector2(900, 700)
var unit := 1.0
var origin := Vector2.ZERO
var clock := 0.0
var hit_age := 9.0
var hit := false
var last_event := {}
var last_active := false
var last_stats := []
var last_playable := false
var asleep := true
# The change of the scene that this picture has reached.
var seen := -1
var scroll: ScrollContainer
var icons := {}
var buttons := {}
var target_rects := {}
var upgrade_widgets: Array[Control] = []
var help_button: Button
var pops: Array[Dictionary] = []
var textures := {}
var refresh_wait := 0.0
# Middle of every stat in the header, spread evenly whatever the numbers are.
var stat_x := [167.0, 333.0, 532.0, 735.0]


# Everything a card draws besides its background, so a page can load it early.
static func texture_paths(action: Dictionary) -> Array:
	if not action.has("scene"): return []
	return load("res://scripts/scenes/stages/%s.gd" % action.scene.kind).pictures(str(action.id)).map(func(id): return "res://assets/content/%s.png" % id)


static func attach(owner, record: Dictionary, body: Dictionary) -> void:
	var rules = owner._scene_runtime().scene(str(record.skill_id), str(record.action_id))
	if rules == null: return
	var stage = load("res://scripts/scenes/stages/%s.gd" % rules.kind).new()
	stage.host = owner
	stage.card = record
	stage.scene = rules
	stage.key = "%s:%s" % [rules.skill, rules.id]
	stage.name = "LivingScene"
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.z_index = 225
	stage.clip_contents = true
	stage.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	record.pop.add_child(stage)
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# The stat panel expands the card downwards. The picture stays where it is.
	stage.anchor_bottom = 0.0
	stage.offset_bottom = float(record.action.presentation.height) - FOOT
	(body.margin as Control).hide()
	record.title.hide()
	record["production_stage"] = stage
	record["scene_stage"] = stage
	if is_instance_valid(record.medal): record.medal.reparent(record.pop, false)
	stage._setup()


func _setup() -> void:
	var ancestor := get_parent()
	while ancestor != null and not ancestor is ScrollContainer: ancestor = ancestor.get_parent()
	scroll = ancestor as ScrollContainer
	view = Vector2(WIDTH, (float(card.action.presentation.height) - FOOT) / UNIT)
	for stat: String in STATS:
		icons[stat] = host.visual_texture_cache._texture(HeaderStats.SYMBOLS[stat])
	for index in STATS.size():
		add_target(STATS[index], Rect2(stat_x[index] - 83, 101, 166, 68), _stat_pressed.bind(STATS[index]))
	if shows_upgrade_row():
		for entry: Dictionary in scene.rules.upgrades: _add_upgrade(entry)
	setup_world()
	sync_world()
	var help := help_text()
	if not help.is_empty():
		help_button = host._skill_detail_surface()._skill_header_info_button(str(card.action.name), help)
		help_button.add_theme_font_size_override("font_size", 50)
		help_button.add_to_group("production_controls")
		help_button.z_index = 5
		add_child(help_button)
	host._scene_runtime().changed.connect(_on_changed)
	resized.connect(_layout)
	_layout()
	_sync_controls()


# ---- What a kind may override --------------------------------------------------

func setup_world() -> void: pass
func layout_world() -> void: pass
func draw_world(_active: bool) -> void: pass
func on_event(_event: Dictionary) -> void: pass
# Shows the scene as it is now, without moving there. Everything a stage keeps for
# its animations starts here again.
func sync_world() -> void: pass
# True while the stage shows how something was finished. Quick players have their
# next success before that is over. It counts, but the picture waits for the end.
func finale() -> bool: return false
func shows_upgrade_row() -> bool: return true
func backdrop_focus() -> float: return 0.5
func help_text() -> String: return str(card.action.scene.get("help", ""))
func target_enabled(_id: String) -> bool: return true
# Moves things. Returns true while something still moves without the worker.
func move_world(_delta: float, _active: bool) -> bool: return false


# ---- Controls ------------------------------------------------------------------

func make_button(node_name: String, callback: Callable, custom_face := false) -> Button:
	var button := Button.new()
	button.name = node_name.validate_node_name()
	button.accessibility_name = node_name
	button.add_to_group("production_controls")
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if not custom_face: host._apply_empty_button_style(button)
	button.gui_input.connect(func(input: InputEvent):
		if input is InputEventKey and input.pressed and not input.echo and input.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
			button.set_meta("production_valid_tap", true)
	)
	button.pressed.connect(func():
		if not button.get_meta("production_valid_tap", false): return
		button.set_meta("production_valid_tap", false)
		if playable(): callback.call()
	)
	return button


# An invisible button on something in the picture. Holding it stops the
# activity, exactly like holding the card.
func add_target(id: String, rect: Rect2, callback: Callable, title := "") -> void:
	var button := make_button(title if not title.is_empty() else id.capitalize(), callback)
	if id not in STATS: button.set_meta("hold_to_stop_action", scene.id)
	add_child(button)
	buttons[id] = button
	target_rects[id] = rect


func move_target(id: String, rect: Rect2) -> void:
	if target_rects.get(id) == rect: return
	target_rects[id] = rect
	_place(buttons[id], rect)


func _place(node: Control, rect: Rect2) -> void:
	node.position = origin + rect.position * unit
	node.size = rect.size * unit


func playable() -> bool:
	return is_instance_valid(card.get("button")) and not card.button.disabled and not is_instance_valid(card.get("jail_overlay")) and not host.queue_selection_mode and host.current_screen == "skill"


func running() -> bool:
	return host.running_skill_id == scene.skill and host.running_action_id == scene.id


func phase() -> float:
	return clampf(host.action_progress, 0.0, 1.0) if running() else 0.0


func tap_scene(target := -1) -> void:
	host._scene_runtime().tap(scene.skill, scene.id, target)


func _stat_pressed(stat: String) -> void:
	host._skill_detail_surface()._toggle_activity_stat_popup_for_card(card, scene.skill, scene.id, stat)


func _add_upgrade(entry: Dictionary) -> void:
	var widget := UpgradeButton.new()
	widget.value_below = true
	add_child(widget)
	widget.setup(self, str(entry.name), func(): buy(str(entry.id)), ThemeStyles.skill_theme_color(scene.skill, host.COLOR_BLUE))
	upgrade_widgets.append(widget)


func buy(id: String) -> void:
	host._scene_runtime().buy(scene.skill, scene.id, id)


# Short value on an upgrade button: what the player has now.
func upgrade_value(entry: Dictionary) -> String:
	match entry.effect:
		"slots": return str(scene.slot_count())
		"guard": return str(scene.guard())
		"fill": return GameFormatting.countdown(roundi(scene.fill_seconds() / (1.0 + scene.effect("fill"))))
		"step", "luck": return "x%s" % GameFormatting.significant_digits(1.0 + scene.effect(entry.effect))
	return "+%d%%" % roundi(scene.effect(entry.effect) * 100.0)


# Fishing costs no stamina, so that number is missing there.
func _stat_text(stat: String) -> String:
	return str(card.get("last_" + stat + "_text", ""))


func _place_stats() -> void:
	if host.app_bold_font == null: return
	var spans := []
	var total := 0.0
	var shown := 0
	for stat: String in STATS:
		spans.append(0.0 if _stat_text(stat).is_empty() else 60.0 + text_width(_stat_text(stat)))
		total += spans.back()
		if spans.back() > 0.0: shown += 1
	var gap := minf(46.0 if shown > 3 else 64.0, (850.0 - total) / maxf(1.0, shown - 1.0))
	var x := 450.0 - (total + gap * (shown - 1.0)) * 0.5
	for index in STATS.size():
		if spans[index] <= 0.0: continue
		stat_x[index] = x + spans[index] * 0.5
		move_target(STATS[index], Rect2(x - gap * 0.4, 101, spans[index] + gap * 0.8, 68))
		x += spans[index] + gap


func _sync_controls() -> void:
	var enabled := playable()
	_place_stats()
	for id: String in buttons: buttons[id].visible = enabled and (not _stat_text(id).is_empty() if id in STATS else target_enabled(id))
	if is_instance_valid(help_button): help_button.visible = enabled
	for index in upgrade_widgets.size():
		var entry: Dictionary = scene.rules.upgrades[index]
		var widget = upgrade_widgets[index]
		widget.modulate.a = 1.0 if enabled else 0.55
		widget.refresh(upgrade_value(entry), scene.cost(entry.id), str(EFFECTS.get(entry.effect, "")))
		if enabled:
			widget.button.add_to_group("production_controls")
			continue
		# Bars, a lock or the queue cover the card. They get the taps, not a grey button.
		widget.button.disabled = true
		widget.button.remove_from_group("production_controls")


# Fills the face with the backdrop without stretching it. `focus` picks the
# part that stays when the sides are cut. In a wider card the picture stays in
# the middle, where everything stands on it, and goes on mirrored at the sides.
func cover(focus := 0.5) -> void:
	var extent: Vector2 = card.bg.texture.get_size()
	var face: Vector2 = card.bg.size
	if face.y < 1.0 or extent.x < 1.0: return
	var spare := 1.0 - extent.y * face.x / face.y / extent.x
	if spare < 0.0: focus = 0.5
	card.bg.aspect_mode = 0
	card.bg.crop_left = spare * focus
	card.bg.crop_right = spare * (1.0 - focus)
	card.bg.crop_top = 0.0
	card.bg.crop_bottom = 0.0
	card.bg.queue_redraw()


func _layout() -> void:
	if size.x < 1.0: return
	cover(backdrop_focus())
	unit = minf(size.x / view.x, size.y / view.y)
	origin = (size - view * unit) * 0.5
	for id: String in buttons: _place(buttons[id], target_rects[id])
	if is_instance_valid(help_button):
		help_button.position = Vector2(size.x - 78, 24)
		help_button.size = Vector2(58, 58)
	var count := upgrade_widgets.size()
	for index in count:
		upgrade_widgets[index].position = Vector2(20 + index * (size.x - 28) / count, upgrade_top())
		upgrade_widgets[index].size = Vector2((size.x - 28) / count - 12, UPGRADE_ROW)
	layout_world()
	queue_redraw()


func upgrade_top() -> float:
	return size.y - UPGRADE_ROW - 12


# The edges of the card. On a phone they are the edges of the world.
func west() -> float:
	return 3.0 - origin.x / unit


func east() -> float:
	return 897.0 + origin.x / unit


# Where something is that keeps coming in on one side and leaving on the other.
func across(way: float, beyond := 113.0) -> float:
	return west() - beyond + fposmod(way, east() - west() + beyond * 2.0)


# Lowest point a world may use when the upgrade buttons are shown.
func floor_y() -> float:
	return view.y - ((UPGRADE_ROW + 22.0) / UNIT if not upgrade_widgets.is_empty() else 0.0)


# ---- Time ----------------------------------------------------------------------

func on_screen() -> bool:
	return is_visible_in_tree() and get_global_rect().intersects(scroll.get_global_rect() if is_instance_valid(scroll) else get_viewport_rect())


func _on_changed(changed_key: String, event: Dictionary) -> void:
	if changed_key != key or asleep or not can_process() or not on_screen(): return
	# More than this one change is new, so _process reads the whole scene again.
	if scene.revision > seen + 1: return
	seen = scene.revision
	if event.has("success"):
		hit_age = 0.0
		hit = event.success
		last_event = event
	if not finale() or not event.has("success") or event.done: on_event(event)
	_sync_controls()
	queue_redraw()


func _process(delta: float) -> void:
	if not is_instance_valid(host) or not is_inside_tree(): return
	if not on_screen():
		asleep = true
		return
	# Back in view, or played while nobody looked: start from how things are now.
	var fresh := asleep or scene.revision != seen
	if fresh:
		seen = scene.revision
		hit_age = 9.0
		pops.clear()
		sync_world()
	var active := running()
	var stats := STATS.map(_stat_text)
	var can_play := playable()
	var changed := fresh or active != last_active or stats != last_stats or can_play != last_playable
	refresh_wait += delta
	if changed or refresh_wait > 0.4:
		refresh_wait = 0.0
		_sync_controls()
	asleep = false
	last_active = active
	last_stats = stats
	last_playable = can_play
	clock += delta
	hit_age += delta
	for index in range(pops.size() - 1, -1, -1):
		pops[index].age += delta
		if pops[index].age > 1.5: pops.remove_at(index)
	var moving := move_world(delta, active)
	if active or changed or moving or hit_age < 1.0 or not pops.is_empty(): queue_redraw()


# ---- Drawing -------------------------------------------------------------------

func _draw() -> void:
	if not is_instance_valid(host) or size.x < 100 or host.app_bold_font == null: return
	reset()
	draw_world(running())
	reset()
	_draw_pops()
	draw_header()
	draw_set_transform(Vector2.ZERO)


func reset() -> void:
	draw_set_transform(origin, 0.0, Vector2.ONE * unit)


func texture(path: String) -> Texture2D:
	if not textures.has(path): textures[path] = host.visual_texture_cache._texture(path)
	return textures[path]


func _region(id: String) -> Array:
	var from := sheet
	var at := id.find("/")
	if at >= 0:
		from = id.left(at)
		id = id.substr(at + 1)
	return [from, SceneArt.SHEETS.get(from, {}).get(id, [])]


# Size of one sprite in scene units.
func art_size(id: String) -> Vector2:
	var region: Array = _region(id)[1]
	return Vector2(region[2], region[3]) / SceneArt.SCALE if region.size() == 6 else Vector2.ZERO


# How far a sprite reaches below its own anchor, for things that must stand.
func below(id: String, zoom := 1.0) -> float:
	var region: Array = _region(id)[1]
	return (float(region[3]) - float(region[5])) * zoom / SceneArt.SCALE if region.size() == 6 else 0.0


# Draws a sprite standing on `at`. "sheet/name" picks another atlas.
func put(id: String, at: Vector2, zoom := 1.0, angle := 0.0, tint := Color.WHITE, flip := false, squash := Vector2.ONE) -> void:
	var found := _region(id)
	var region: Array = found[1]
	assert(region.size() == 6, "No sprite called " + id)
	if region.size() != 6: return
	var scaling := squash * zoom * unit / SceneArt.SCALE
	draw_set_transform(origin + at * unit, angle, Vector2(-scaling.x if flip else scaling.x, scaling.y))
	draw_texture_rect_region(texture(SceneArt.ROOT + found[0] + ".png"), Rect2(-region[4], -region[5], region[2], region[3]), Rect2(region[0], region[1], region[2], region[3]), tint)
	reset()


# The authored grove trees: birch, pine, oak, maple, ironwood, ancient tree.
func grove(index: int, foot: Vector2, tall: float, tint := Color.WHITE, angle := 0.0, squash := Vector2.ONE, stump := false) -> void:
	var art := texture("res://assets/content/woodcutting/groves/%s.png" % ("stumps" if stump else "trees"))
	draw_set_transform(origin + foot * unit, angle, squash * unit * tall / 480.0)
	draw_texture_rect_region(art, Rect2(-GROVE_FEET[index], Vector2(512, 512)), Rect2(Vector2(index % 3, floori(index / 3.0)) * 512.0, Vector2(512, 512)), tint)
	reset()


# Only the lower part of a sprite, for things that are being built.
func put_part(id: String, at: Vector2, ratio: float, zoom := 1.0, tint := Color.WHITE) -> void:
	var found := _region(id)
	var region: Array = found[1]
	ratio = clampf(ratio, 0.0, 1.0)
	assert(region.size() == 6, "No sprite called " + id)
	if region.size() != 6 or ratio <= 0.0: return
	var tall := float(region[3]) * ratio
	draw_set_transform(origin + at * unit, 0.0, Vector2.ONE * zoom * unit / SceneArt.SCALE)
	draw_texture_rect_region(texture(SceneArt.ROOT + found[0] + ".png"), Rect2(-region[4], region[3] - region[5] - tall, region[2], tall), Rect2(region[0], region[1] + region[3] - tall, region[2], tall), tint)
	reset()


func picture(art: Texture2D, center: Vector2, span: Vector2, angle := 0.0, tint := Color.WHITE, flip := false) -> void:
	if art == null: return
	draw_set_transform(origin + center * unit, angle, Vector2(-unit if flip else unit, unit))
	draw_texture_rect(art, Rect2(-span * 0.5, span), false, tint)
	reset()


func shadow(at: Vector2, half_width: float, strength := 0.22) -> void:
	draw_set_transform(origin + at * unit, 0.0, Vector2(1.0, minf(0.2, 20.0 / maxf(1.0, half_width))) * unit)
	draw_circle(Vector2.ZERO, half_width, Color(0.12, 0.07, 0.03, strength), true, -1.0, true)
	reset()


# The authored worker with the tool of one skill. Contact starts only when the
# game has paid a success or a miss, exactly like the workers on the barriers.
func worker_frame(tool: String, active: bool) -> int:
	var progress := phase() if active else 0.0
	match tool:
		"hammer":
			if hit_age < 0.10: return 4
			if hit_age < 0.18: return 5
			if progress >= 0.935: return 3
			if progress >= 0.63: return 2
			return 1 if progress >= 0.39 else 0
		"punch":
			if hit_age < 0.13: return 3
			if hit_age < 0.20: return 4
			if hit_age < 0.26: return 5
			if progress >= 0.78: return 2
			if progress >= 0.64: return 0
			return 1 if progress >= 0.50 else 0
		"chop":
			if hit_age < 0.14: return 2
			return 0 if progress >= 0.56 else 1
	if hit_age < 0.12: return 4
	if hit_age < 0.22: return 5
	if progress >= 0.90: return 3
	if progress >= 0.64: return 2
	return 1 if progress >= 0.46 else 0


func worker(tool: String, foot: Vector2, side := 236.0, flip := false, frame := -1, tint := Color.WHITE) -> void:
	if frame < 0: frame = worker_frame(tool, running())
	shadow(foot, side * 0.27)
	draw_set_transform(origin + foot * unit, 0.0, Vector2(-unit if flip else unit, unit))
	if tool == "chop":
		var gutter := 96 if frame == 2 else 8
		var zoom := side / 600.0
		draw_texture_rect_region(texture("res://assets/content/woodcutting/groves/chop-grounded.png"), Rect2((Vector2(gutter, 0) - CHOP_ANCHOR) * zoom, Vector2(632 - gutter, 640) * zoom), Rect2(frame * 640 + gutter, 0, 632 - gutter, 640), tint)
	else:
		var cell := Vector2(frame % 3, floori(frame / 3.0)) * 600.0
		draw_texture_rect_region(texture(WORKERS % tool), Rect2(-WORKER_ANCHOR * (side / 600.0), Vector2.ONE * side), Rect2(cell, Vector2(600, 600)), tint)
	reset()


# A still pose of the same character, for everything without a tool.
func pose(id: String, foot: Vector2, zoom := 1.0, flip := false, angle := 0.0, tint := Color.WHITE, squash := Vector2.ONE) -> void:
	shadow(foot, art_size("poses/" + id).x * 0.36 * zoom)
	put("poses/" + id, foot, zoom, angle, tint, flip, squash)


# The upper corners of the card, from left to right.
func _rounded_top() -> PackedVector2Array:
	var r := 30.0
	var edge := 3.0
	var points := PackedVector2Array()
	for index in 9: points.append(Vector2(edge + r, edge + r) + Vector2.from_angle(PI + PI * 0.5 * index / 8.0) * r)
	for index in 9: points.append(Vector2(size.x - edge - r, edge + r) + Vector2.from_angle(PI * 1.5 + PI * 0.5 * index / 8.0) * r)
	return points


# Rounded like the card, for worlds that move behind the scene.
func fill_face(top: Color, bottom: Color) -> void:
	draw_set_transform(Vector2.ZERO)
	var points := _rounded_top()
	points.append(Vector2(size.x - 3.0, size.y))
	points.append(Vector2(3.0, size.y))
	var colors := PackedColorArray()
	for point in points: colors.append(top.lerp(bottom, clampf(point.y / size.y, 0.0, 1.0)))
	draw_polygon(points, colors)
	reset()


# Keeps the header readable where a world moves behind it.
func veil() -> void:
	draw_set_transform(Vector2.ZERO)
	var points := _rounded_top()
	var low := 214.0 * unit
	var colors := PackedColorArray()
	for point in points: colors.append(Color(INK, 0.5 * (1.0 - point.y / low)))
	points.append(Vector2(size.x - 3.0, low))
	points.append(Vector2(3.0, low))
	colors.append(Color(INK, 0.0))
	colors.append(Color(INK, 0.0))
	draw_polygon(points, colors)
	reset()


func rod_tip(foot: Vector2, side := 236.0, flip := false) -> Vector2:
	var offset: Vector2 = (ROD_TIPS[worker_frame("rod", running())] - WORKER_ANCHOR) * side / 600.0
	return foot + Vector2(-offset.x if flip else offset.x, offset.y)


func label(text: String, center: Vector2, pixels := 48, color := Color.WHITE, alpha := 1.0) -> void:
	var font: Font = host.app_bold_font
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	var point := (center + Vector2(-width, font.get_ascent(pixels) - font.get_descent(pixels)) * 0.5).round()
	draw_string_outline(font, point, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, 15, Color(INK, alpha))
	draw_string(font, point, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, Color(color, color.a * alpha))


# "1 tower", "3 towers".
func counted(count: int, word: String) -> String:
	return "%s %s%s" % [GameFormatting.compact_inventory_number(count), word, "" if count == 1 else "s"]


func text_width(text: String, pixels := 48) -> float:
	return host.app_bold_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x


func icon(id: String, center: Vector2, side: float, alpha := 1.0) -> void:
	if not icons.has(id):
		var path: String = "res://assets/content/icons/resources/fish-currency-icon.png" if id == "fish" else host.material_runtime.icon_path(id)
		icons[id] = host.visual_texture_cache._texture_or_visual_fallback(path)
	var art: Texture2D = icons[id]
	if art == null: return
	var extent := art.get_size()
	var span := extent * (side / maxf(extent.x, extent.y))
	draw_texture_rect(art, Rect2(center - span * 0.5, span), false, Color(1, 1, 1, alpha))


# An icon with an amount, centred as one piece.
func priced(id: String, text: String, center: Vector2, color := Color.WHITE, alpha := 1.0) -> void:
	var width := text_width(text)
	icon(id, center - Vector2((width + 10.0) * 0.5, 0), 54.0, alpha)
	label(text, center + Vector2(32, 0), 48, color, alpha)


func star(at: Vector2, radius: float, color := Color.WHITE) -> void:
	if radius < 1.0: return
	var points := PackedVector2Array()
	for index in 8: points.append(at + Vector2.UP.rotated(index * PI / 4.0) * (radius if index % 2 == 0 else radius * 0.32))
	draw_colored_polygon(points, color)


func burst(at: Vector2, t: float, reach := 1.0) -> void:
	if t < 0.0 or t >= 1.0: return
	for index in 8:
		var direction := Vector2.UP.rotated(TAU * index / 8.0 + 0.2) * (54 + (index * 29) % 62) * reach
		star(at + direction * (1.0 - (1.0 - t) * (1.0 - t)) + Vector2(0, 44 * t * t), (1.0 - t) * 24.0 * reach, Color.WHITE if index % 2 else GOLD)


func arrow(at: Vector2, angle := 0.0, color := GOLD, zoom := 1.0) -> void:
	draw_set_transform(origin + at * unit, angle, Vector2.ONE * unit * zoom)
	var head := PackedVector2Array([Vector2(-26, -12), Vector2(26, -12), Vector2(0, 18)])
	draw_colored_polygon(head, color)
	head.append(head[0])
	draw_polyline(head, INK, 7, true)
	reset()


func pill(rect: Rect2, color: Color, border := 6.0) -> void:
	var radius := rect.size.y * 0.5
	for pass_index in 2:
		var inset := border * pass_index
		var tone := INK if pass_index == 0 else color
		var inner := rect.grow(-inset)
		var r := maxf(0.5, radius - inset)
		if inner.size.x < r * 2.0: return
		draw_circle(inner.position + Vector2(r, r), r, tone, true, -1.0, true)
		draw_circle(inner.position + Vector2(inner.size.x - r, r), r, tone, true, -1.0, true)
		draw_rect(Rect2(inner.position + Vector2(r, 0), Vector2(inner.size.x - 2.0 * r, inner.size.y)), tone)


# Filled part, then what the running cycle is about to add.
func bar(rect: Rect2, ratio: float, coming := 0.0, color := GOLD) -> void:
	pill(rect, Color("#4b443c"))
	var inner := rect.grow(-6.0)
	var full := clampf(ratio, 0.0, 1.0) * inner.size.x
	var next := clampf(ratio + coming, 0.0, 1.0) * inner.size.x
	if next > full + 1.0: _fill(inner, next, color.darkened(0.38))
	if full > 1.0: _fill(inner, full, color)


func _fill(inner: Rect2, width: float, color: Color) -> void:
	var r := inner.size.y * 0.5
	width = maxf(width, inner.size.y)
	draw_circle(inner.position + Vector2(r, r), r, color, true, -1.0, true)
	draw_circle(inner.position + Vector2(width - r, r), r, color, true, -1.0, true)
	draw_rect(Rect2(inner.position + Vector2(r, 0), Vector2(width - 2.0 * r, inner.size.y)), color)


# The goal of this round with a caption on it. A finished one stays full while its
# show runs, whatever the next round has gained by then.
func goal(y: float, caption: String) -> void:
	var over := finale()
	var coming := phase() * scene.gain() / scene.need() if running() and not over else 0.0
	bar(Rect2(60, y - 27, 780, 54), 1.0 if over else scene.step / scene.need(), coming)
	label(caption, Vector2(450, y), 48)


# The needle runs with the activity. Tap while it is inside the gold part.
func gauge(center: Vector2, radius: float, active: bool) -> void:
	var from := -PI * 0.5
	var ready := active and scene.in_tap_window(phase()) and not scene.tap_spent
	draw_arc(center, radius, 0.0, TAU, 64, INK, 30.0, true)
	draw_arc(center, radius, 0.0, TAU, 64, Color("#5d5348"), 17.0, true)
	var gold := Color("#a0ff53") if scene.tapped else (GOLD if not scene.tap_spent else Color("#9b8f7c"))
	draw_arc(center, radius, from + TAU * float(scene.rules.tap_from), from + TAU * float(scene.rules.tap_to), 32, gold.lightened(0.35) if ready else gold, 23.0 if ready else 17.0, true)
	if not active: return
	var hand := Vector2.from_angle(from + TAU * phase())
	draw_line(center + hand * (radius - 20), center + hand * (radius + 20), INK, 17.0, true)
	draw_line(center + hand * (radius - 16), center + hand * (radius + 16), Color.WHITE, 8.0, true)


func bubble(rect: Rect2, tail: Vector2, color := Color.WHITE) -> void:
	var root := Vector2(clampf(tail.x, rect.position.x + 40, rect.end.x - 40), rect.end.y - 8 if tail.y > rect.get_center().y else rect.position.y + 8)
	var spike := PackedVector2Array([root + Vector2(-20, 0), root + Vector2(20, 0), tail])
	draw_colored_polygon(spike, INK)
	draw_polyline(PackedVector2Array([spike[0], spike[2], spike[1]]), INK, 13, true)
	var face := StyleBoxFlat.new()
	face.bg_color = color
	face.border_color = INK
	face.set_border_width_all(7)
	face.set_corner_radius_all(30)
	draw_style_box(face, rect)
	draw_colored_polygon(PackedVector2Array([root + Vector2(-14, -4 if tail.y > root.y else 4), root + Vector2(14, -4 if tail.y > root.y else 4), root.lerp(tail, 0.82)]), color)


# Something earned floats up and fades.
func pop(text: String, at: Vector2, art := "", color := GOLD, delay := 0.0) -> void:
	pops.append({"text": text, "at": at, "art": art, "color": color, "age": -delay})


func pop_rewards(rewards: Dictionary, at: Vector2) -> void:
	var index := 0
	var wide := (rewards.size() - 1) * 158.0
	var from := clampf(at.x - wide * 0.5, 84.0, maxf(84.0, 812.0 - wide))
	for item: String in rewards:
		pop("+%s" % GameFormatting.compact_inventory_number(float(rewards[item])), Vector2(from + index * 158.0, at.y), item, GOLD, 0.12 * index)
		index += 1


func _draw_pops() -> void:
	for entry in pops:
		if entry.age < 0.0: continue
		var t: float = entry.age / 1.5
		var alpha := 1.0 - smoothstep(0.65, 1.0, t)
		var at: Vector2 = entry.at + Vector2(0, -95.0 * (1.0 - (1.0 - t) * (1.0 - t)))
		if entry.art.is_empty(): label(entry.text, at, 52, entry.color, alpha)
		else: priced(entry.art, entry.text, at, entry.color, alpha)


func draw_header() -> void:
	var title := str(card.action.name)
	var pixels := 60
	var room := 690.0
	var width := text_width(title, pixels)
	if width > room: pixels = maxi(48, floori(pixels * room / width))
	label(title, Vector2(450, 57), pixels)
	for index in STATS.size():
		var stat: String = STATS[index]
		var text := _stat_text(stat)
		if text.is_empty(): continue
		var span := text_width(text)
		icon(stat, Vector2(stat_x[index] - 0.5 * (span + 8), 135), 52.0)
		label(text, Vector2(stat_x[index] + 30, 135))


# A line with the thick outline of everything else. `sag` lets it hang.
func rope(from: Vector2, to: Vector2, sag := 0.0, color := Color("#d9b27a"), width := 7.0) -> void:
	var points := PackedVector2Array()
	for index in 17:
		var t := index / 16.0
		points.append(from.lerp(to, t) + Vector2(0, sin(t * PI) * sag))
	draw_polyline(points, INK, width + 9.0, true)
	draw_polyline(points, color, width, true)


# Marks for everything counted: misses left, rooms, tumblers.
func dots(center: Vector2, count: int, full: float, color := Color("#a0ff53"), step_x := 50.0) -> void:
	for index in count:
		var at := center + Vector2((index - (count - 1) * 0.5) * step_x, 0)
		draw_circle(at, 21, INK, true, -1, true)
		draw_circle(at, 14.5, Color("#5d5348").lerp(color, clampf(full - index, 0.0, 1.0)), true, -1, true)


static func out(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return 1.0 - pow(1.0 - t, 3.0)


# Overshoots a little, like everything that pops into this world.
static func spring(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return 1.0 + pow(t - 1.0, 2.0) * (2.8 * (t - 1.0) + 1.8)
