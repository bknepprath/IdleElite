extends Control

const Christmas = preload("res://scripts/seasonal/christmas.gd")
const REGIONS := [
	Rect2(52, 35, 372, 404), Rect2(461, 17, 331, 435), Rect2(832, 15, 365, 440),
	Rect2(61, 459, 330, 387), Rect2(424, 472, 406, 374), Rect2(841, 457, 348, 391),
	Rect2(120, 849, 276, 399), Rect2(446, 872, 358, 350), Rect2(814, 882, 422, 333)
]
class ShelfItem extends Control:
	var anchor_y := 1.0
	var icon: Texture2D
	var wrap: AtlasTexture
	var paper := Color.WHITE
	var age := 1.0
	var matched := false
	var celebrating := false
	var waiting := false
	var returning_toy: Texture2D
	var returning_anchor := 1.0
	const CLOSE_SECONDS := 0.42

	func _ready() -> void:
		set_process(false)

	func reveal(gift: AtlasTexture, pair: bool) -> void:
		waiting = false
		celebrating = false
		returning_toy = null
		wrap = gift
		age = 0.0
		matched = pair
		set_process(true)
		queue_redraw()

	func rebox(delay: float) -> void:
		returning_toy = icon
		returning_anchor = anchor_y
		age = -delay
		set_process(true)
		queue_redraw()

	func _draw_rebox(foot: Vector2, unit: float) -> void:
		var t := clampf(age / CLOSE_SECONDS, 0.0, 1.0)
		var close := smoothstep(0.0, 0.60, t)
		if t < 0.60:
			# The toy dips behind the front of the box before the lid lands.
			var bounds := returning_toy.get_size()
			var drawn := bounds * minf(size.x / bounds.x, size.y / bounds.y)
			var hop := sin(PI * close)
			draw_set_transform(foot - Vector2(0, 10 * hop * unit), -0.13 * hop, Vector2.ONE * (1.0 - 0.84 * sqrt(close)))
			draw_texture_rect(returning_toy, Rect2(Vector2(-drawn.x * 0.5, -drawn.y * returning_anchor), drawn), false)
			var base := smoothstep(0.0, 0.38, t)
			if base > 0.0:
				draw_set_transform(foot, 0, Vector2(0.65 + 0.35 * base, base) * unit)
				draw_texture_rect_region(wrap.atlas, Rect2(-79,-76,158,76), Rect2(52,259,372,180), paper)
				draw_line(Vector2(-62,-75), Vector2(62,-75), Color.BLACK, 6.0, true)
			var lid := smoothstep(0.09, 0.60, t)
			if lid > 0.0:
				var arc := sin(PI * lid)
				draw_set_transform(foot + Vector2(42 * (1.0 - lid), -124 - 14 * arc) * unit, 0.48 * (1.0 - lid), Vector2.ONE * minf(1.0, lid * 2.3) * unit)
				draw_texture_rect_region(wrap.atlas, Rect2(-79,-48,158,96), Rect2(52,35,372,224), paper)
				draw_line(Vector2(-68,46), Vector2(68,46), Color.BLACK, 6.0, true)
			return
		var settle := (t - 0.60) / 0.40
		var spring := sin(TAU * settle) * (1.0 - settle)
		draw_set_transform(foot, 0, Vector2(1.0 + 0.12 * spring, 1.0 - 0.19 * spring) * unit)
		draw_texture_rect(wrap, Rect2(-79, -172, 158, 172), false, paper)

	func celebrate() -> void:
		# The first toy stays visible as the second lid opens.
		celebrating = true
		matched = true
		age = 0.0
		set_process(true)

	func _process(delta: float) -> void:
		age += delta
		if returning_toy != null and age >= CLOSE_SECONDS:
			returning_toy = null
			age = 1.0
		if not waiting and age >= 0.62: set_process(false)
		queue_redraw()

	func _draw() -> void:
		if icon == null: return
		var bounds := icon.get_size()
		var drawn := bounds * minf(size.x / bounds.x, size.y / bounds.y)
		var foot := Vector2(size.x * 0.5, size.y)
		var box_scale := size.y / 172.0
		if returning_toy != null:
			_draw_rebox(foot, box_scale)
			return
		if waiting:
			var rock := sin(age * 12.0)
			draw_set_transform(foot, rock * 0.065, Vector2.ONE * box_scale)
			draw_texture_rect(icon, Rect2(-79, -172, 158, 172), false, paper)
			return
		if age < 0.14 and not celebrating:
			var squash := sin(PI * age / 0.14)
			draw_set_transform(foot, -0.08 * squash, Vector2(1.0 + 0.08 * squash, 1.0 - 0.17 * squash) * box_scale)
			draw_texture_rect(wrap, Rect2(-79, -172, 158, 172), false, paper)
			return
		var t := clampf((age - 0.14) / 0.48, 0.0, 1.0)
		var lift := sin(PI * minf(1.0, t / 0.72))
		var bounce := sin(PI * clampf((t - 0.72) / 0.28, 0.0, 1.0))
		if t < 1.0:
			draw_set_transform(foot, 0, Vector2.ONE * box_scale)
			var center := Vector2(0, -76)
			var power := sin(PI * t)
			draw_circle(center, 102 * power, Color(1, 0.79, 0.15, 0.45 * power))
			for i in (12 if matched else 8):
				var angle := TAU * i / (12 if matched else 8) + 0.3 * t
				var pos := center + Vector2.from_angle(angle) * Vector2(1, 0.75) * (38 + 65 * sqrt(t))
				var radius := (24 if matched else 19) * power
				var points := PackedVector2Array()
				for j in 8:
					points.append(pos + Vector2.from_angle(j * PI / 4) * radius * (1.0 if j % 2 == 0 else 0.34))
				if radius > 0.3: draw_colored_polygon(points, Color("#ffdf46") if i % 2 else Color.WHITE)
		var scale_up := lerpf(1.0 if celebrating else 0.22, 1.0, minf(1.0, t * 3.5)) + 0.05 * lift
		draw_set_transform(foot - Vector2(0, (16 * lift + 6 * bounce) * box_scale), 0.12 * lift, Vector2.ONE * scale_up)
		var rect := Rect2(Vector2(-drawn.x * 0.5, -drawn.y * anchor_y), drawn)
		draw_texture_rect(icon, rect, false, paper if icon == wrap else Color.WHITE)
		if t < 0.44 and not celebrating:
			var p := t / 0.48
			var opacity := Color(paper, 1.0 - smoothstep(0.50, 0.91, p))
			draw_set_transform(foot - Vector2(0, 34 * box_scale), 0, Vector2(1, 1.0 - p) * box_scale)
			draw_texture_rect_region(wrap.atlas, Rect2(-79,-42,158,76), Rect2(52,259,372,180), opacity)
			draw_set_transform(foot + Vector2(80 * sin(p * PI * 0.52), -124 - 24 * sin(p * PI * 0.7)) * box_scale, 1.2 * p, Vector2.ONE * (1.0 - p * p) * box_scale)
			draw_texture_rect_region(wrap.atlas, Rect2(-79,-48,158,96), Rect2(52,35,372,224), opacity)


var host
var puzzle: Christmas
var paper_material := ShaderMaterial.new()
const Lamp = preload("res://scripts/seasonal/xp_lamp.gd")
# The small toys have their own art. In particular, combat sprites rely on
# outlines added by the arena and should never appear here.
const TOY_REGIONS := {
	"rooster": Rect2(18, 16, 394, 414),
	"goblin": Rect2(444, 33, 365, 391),
	"chest": Rect2(842, 76, 397, 330),
	"crab": Rect2(20, 480, 393, 329),
	"snowfish": Rect2(422, 474, 396, 330),
	"octopus": Rect2(838, 453, 395, 364),
	"shark": Rect2(11, 893, 397, 308),
	"anglerfish": Rect2(424, 866, 403, 340),
	"spyglass": Rect2(853, 862, 390, 347)
}
# Supplies use a 768px import. Leave a clear gutter around each toy.
const SUPPLY_REGIONS := {
	"candle": Rect2(53, 12, 293, 365),
	"hive": Rect2(416, 31, 306, 346),
	"net": Rect2(54, 390, 307, 375),
	"scrapwood": Rect2(387, 412, 347, 336)
}
# Normal rotates one item per group. Hard uses every item in this order.
const GAME_ART := [
	["candle", "rooster", "goblin"],
	["production/lantern.png", "spyglass", "chest", "net"],
	["crab", "snowfish", "octopus", "shark", "anglerfish"],
	["production/honey-bottle.png", "scrapwood", "hive"]
]
# Art with a padded canvas has an authored contact point on the shelf.
const ITEM_FEET := {
	"production/lantern.png": 0.971, "production/honey-bottle.png": 0.92
}
var toy_icons: Dictionary = {}
var cabinet: Texture2D
var shelf_anchors: Dictionary = {}
var icons: Array[Texture2D] = []
var holiday_icons: Array[Texture2D] = []
var stats: Control
var tiles: Array[Button] = []
var status_row: HBoxContainer
var status: Label
var candy: TextureRect
var candy_flight: Tween
var flying_candy: TextureRect
var lamp_icon: TextureRect
var lamp_bounce: Tween
var candy_until := 0
var action: Dictionary
var first := -1
var second := -1
var pending := -1
var reset_at := 0
var next_check := 0
var shown_day := 0
var last_searches := -1
var last_matches := -1
var was_running := false
var shelves: Control
var lamp: Button
var lamp_label: Label
var last_lamps := -1
var next_board: Button
var next_label: Label
var finished: Label
var mode: Button
var mode_label: Label
var shown_hard := false


func setup(game, definition: Dictionary, stat_row: Control) -> void:
	stats = stat_row
	host = game
	action = definition
	puzzle = host.christmas
	name = "ChristmasWorkshop"
	mouse_filter = MOUSE_FILTER_IGNORE
	paper_material.shader = preload("res://scripts/seasonal/gift_paper.gdshader")
	shelves = Control.new()
	shelves.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(shelves)
	shelves.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shelves.offset_left = 92
	shelves.offset_right = -92
	resized.connect(queue_redraw)
	cabinet = host.visual_texture_cache._texture(Christmas.WORKSHOP_TEXTURES.cabinet)
	var sheet := host.visual_texture_cache._texture(Christmas.WORKSHOP_TEXTURES.gifts) as Texture2D
	for region in REGIONS:
		var icon := AtlasTexture.new()
		icon.atlas = sheet
		icon.region = region
		icon.filter_clip = true
		holiday_icons.append(icon)
	_load_toys(host.visual_texture_cache._texture(Christmas.WORKSHOP_TEXTURES.toys), TOY_REGIONS)
	_load_toys(host.visual_texture_cache._texture(Christmas.WORKSHOP_TEXTURES.supplies), SUPPLY_REGIONS)
	status_row = HBoxContainer.new()
	status_row.set_anchors_preset(Control.PRESET_TOP_WIDE)
	status_row.offset_left = 78
	status_row.offset_right = -330
	status_row.offset_top = 682
	status_row.offset_bottom = 774
	status_row.alignment = BoxContainer.ALIGNMENT_CENTER
	status_row.mouse_filter = MOUSE_FILTER_IGNORE
	status_row.add_theme_constant_override("separation", 12)
	add_child(status_row)
	status = Lamp.outlined(host, "", 52)
	status.add_theme_constant_override("outline_size", 14)
	status_row.add_child(status)
	candy = Lamp.image_icon(host, "res://assets/content/events/halloween/candy.tres", 82)
	candy.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	candy.name = "CandyEarned"
	candy.hide()
	status_row.add_child(candy)
	flying_candy = TextureRect.new()
	flying_candy.texture = candy.texture
	flying_candy.texture_filter = candy.texture_filter
	flying_candy.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	flying_candy.size = Vector2(88, 88)
	flying_candy.pivot_offset = flying_candy.size * 0.5
	flying_candy.mouse_filter = MOUSE_FILTER_IGNORE
	flying_candy.hide()
	add_child(flying_candy)
	mode = Lamp.raised_button(host, Lamp.MODE_COLOR)
	mode.name = "SwitchDifficulty"
	mode.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	mode.offset_left = -318
	mode.offset_right = -82
	mode.offset_top = 678
	mode.offset_bottom = 777
	mode.add_to_group("production_controls")
	mode.pressed.connect(_switch_board.bind(mode))
	add_child(mode)
	mode_label = Lamp.outlined(host, "", 48)
	mode_label.add_theme_constant_override("outline_size", 16)
	Lamp.face(mode, 8).add_child(mode_label)
	_build_lamp()
	_sync_day()


func _switch_board(source: Button) -> void:
	if not source.get_meta("production_valid_tap", false): return
	source.set_meta("production_valid_tap", false)
	if not source.is_visible_in_tree() or puzzle.picker_visible() or puzzle.hard != shown_hard: return
	if not host._activity_unlock_runtime()._is_action_unlocked("build", action): return
	if not puzzle.available(puzzle.today()) or puzzle.today() != shown_day: return
	puzzle.switch_board()
	_stop_if_complete()
	_sync_day()
	host._mark_save_dirty("Christmas difficulty")
	host.save_game()


func _draw() -> void:
	if not shown_hard: return
	# Reuse the cabinet's rounded golden lip on the three extra shelves.
	for y in [223, 400, 577]:
		draw_texture_rect_region(cabinet, Rect2(74, y, size.x - 148, 14), Rect2(99, 415, 1056, 35))


func _ensure_gift_tiles() -> void:
	for i in range(tiles.size(), puzzle.cards.size()):
		var tile := Button.new()
		tile.name = "Gift%d" % i
		tile.focus_mode = Control.FOCUS_NONE
		tile.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		host._apply_empty_button_style(tile)
		tile.add_to_group("production_controls")
		tile.pressed.connect(_flip.bind(i))
		shelves.add_child(tile)
		tiles.append(tile)
		var picture := ShelfItem.new()
		picture.material = paper_material
		picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		picture.resized.connect(picture.queue_redraw)
		picture.mouse_filter = MOUSE_FILTER_IGNORE
		tile.add_child(picture)
		picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _layout_board() -> void:
	_ensure_gift_tiles()
	shown_hard = puzzle.hard
	var cols := 6 if shown_hard else 4
	var bottoms := [226, 319, 404, 493, 581, 670] if shown_hard else [323, 497, 675]
	# Shuffle balanced sets separately from the hidden pair order.
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle.day * 37 + cols
	var colors := Lamp.SkillTheme.SKILL_THEME_COLORS.values()
	var papers: Array[Color] = []
	for i in puzzle.cards.size():
		papers.append(colors[i % colors.size()])
	for i in range(papers.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var temp := papers[i]
		papers[i] = papers[j]
		papers[j] = temp
	var height := 69.0 if shown_hard else 156.0
	for i in tiles.size():
		var tile := tiles[i]
		tile.visible = i < puzzle.cards.size()
		if not tile.visible: continue
		var row := floori(float(i) / cols)
		var top: float = bottoms[row - 1] if row > 0 else 140
		var bottom: float = bottoms[row]
		# Share the shelf width between the real buttons, keeping each icon square.
		tile.anchor_left = float(i % cols) / cols
		tile.anchor_right = float(i % cols + 1) / cols
		tile.offset_left = 0
		tile.offset_right = 0
		tile.offset_top = top
		tile.offset_bottom = bottom
		var picture := tile.get_child(0) as ShelfItem
		picture.paper = papers[i]
		picture.wrap = holiday_icons[0]
		picture.offset_top = tile.size.y - height
		picture.age = 1.0
		picture.returning_toy = null
		picture.waiting = false
		picture.queue_redraw()
		picture.set_process(false)
	mode_label.text = "Hard" if shown_hard else "Normal"
	queue_redraw()


func _load_toys(sheet: Texture2D, regions: Dictionary) -> void:
	for key in regions:
		var toy := AtlasTexture.new()
		toy.atlas = sheet
		toy.region = regions[key]
		toy.filter_clip = true
		toy_icons[key] = toy


func _set_item(slot: int, key: String) -> void:
	if toy_icons.has(key):
		icons[slot] = toy_icons[key]
	else:
		icons[slot] = host.visual_texture_cache._texture("res://assets/content/" + key)
		shelf_anchors[slot] = ITEM_FEET[key]


func _daily_art(date: int) -> void:
	# Keep the existing card IDs and save mask. Only change their illustrations.
	icons.assign(holiday_icons)
	shelf_anchors.clear()
	if puzzle.hard:
		icons.resize(Christmas.HARD_PAIRS + 1)
		var index := 1
		for group in GAME_ART:
			for entry in group:
				_set_item(index, entry)
				index += 1
		while index <= Christmas.HARD_PAIRS:
			icons[index] = holiday_icons[1 + posmod(date + index, holiday_icons.size() - 1)]
			index += 1
		return
	var unique: Array[int] = []
	for id in puzzle.cards:
		if not unique.has(id): unique.append(id)
	var rng := RandomNumberGenerator.new()
	rng.seed = date + 731
	for group in GAME_ART:
		var slot: int = unique.pop_at(rng.randi_range(0, unique.size() - 1))
		_set_item(slot, group[posmod(date - puzzle.first_day, group.size())])


func _running() -> bool:
	return host.running_skill_id == "build" and host.running_action_id == Christmas.ACTION_ID


func _stop_if_complete() -> void:
	if _running() and puzzle.count() == puzzle.pair_count():
		host._action_runtime()._stop_running_action("build", Christmas.ACTION_ID, true)


func _sync_day() -> void:
	var date := puzzle.today()
	var rebuild := puzzle.cards.is_empty() or puzzle.day != date
	if not puzzle.start(date):
		hide()
		return
	if rebuild or shown_day != date or shown_hard != puzzle.hard:
		_clear_reward_motion()
		shown_day = date
		_layout_board()
		_daily_art(puzzle.day)
		first = -1
		second = -1
		pending = -1
		candy_until = 0
	_refresh()


func _process(_delta: float) -> void:
	if not is_visible_in_tree(): return
	var now := Time.get_ticks_msec()
	if puzzle.hard != shown_hard or puzzle.cards.is_empty() or puzzle.day != shown_day:
		_sync_day()
	elif now >= next_check:
		next_check = now + 1000
		if shown_day != puzzle.today() or not puzzle.available(shown_day): _sync_day()
	if not visible or puzzle.cards.is_empty(): return
	if candy_until > 0 and now >= candy_until:
		_update_status()
	if second >= 0 and now >= reset_at:
		(tiles[first].get_child(0) as ShelfItem).rebox(0.0)
		(tiles[second].get_child(0) as ShelfItem).rebox(0.055)
		first = -1
		second = -1
		_refresh()
	if last_searches != puzzle.searches or last_matches != puzzle.matched or was_running != _running() or last_lamps != puzzle.lamps:
		if not _running(): pending = -1
		if pending >= 0 and puzzle.searches > 0:
			first = pending
			pending = -1
			_open_gift(first, false)
		_refresh()


func _flip(index: int) -> void:
	if not tiles[index].get_meta("production_valid_tap", false): return
	tiles[index].set_meta("production_valid_tap", false)
	if not host._activity_unlock_runtime()._is_action_unlocked("build", action): return
	if shown_hard != puzzle.hard or puzzle.today() != shown_day or not puzzle.available(shown_day) or puzzle.cards.is_empty():
		_sync_day()
		return
	if index >= puzzle.cards.size() or second >= 0 or first == index or puzzle.solved(index): return
	# Banked searches still work during other activities or without stamina.
	if not _running() and (puzzle.searches == 0 or (host.running_action_id.is_empty() and not host._activity_queue_runtime().activity_queue_running)):
		var started: bool = host._action_runtime()._start_action("build", Christmas.ACTION_ID)
		if not started and puzzle.searches == 0: return
	if puzzle.searches == 0:
		pending = index
	elif first < 0:
		first = index
		_open_gift(index, false)
	else:
		var amount := puzzle.match_pair(first, index, shown_day)
		_open_gift(index, amount > 0)
		if amount == 0:
			second = index
			reset_at = Time.get_ticks_msec() + 1180
		else:
			(tiles[first].get_child(0) as ShelfItem).celebrate()
			first = -1
			var gained: int = host._halloween_runtime().grant_candy(amount, "Christmas match")
			puzzle.earned += gained
			if gained > 0:
				candy_until = Time.get_ticks_msec() + 1100
				_send_candy(index)
			if puzzle.count() == puzzle.pair_count(): _show_lamp_reward()
			_stop_if_complete()
		host._mark_save_dirty("Workshop search")
		host.save_game()
	_refresh()


func _open_gift(index: int, matched: bool) -> void:
	(tiles[index].get_child(0) as ShelfItem).reveal(icons[0], matched)
	host._audio_director().play_gift_open(matched)


func _clear_reward_motion() -> void:
	if is_instance_valid(candy_flight): candy_flight.kill()
	if is_instance_valid(lamp_bounce): lamp_bounce.kill()
	flying_candy.hide()
	lamp_icon.scale = Vector2.ONE
	lamp_icon.rotation = 0.0


func _send_candy(index: int) -> void:
	if is_instance_valid(candy_flight): candy_flight.kill()
	flying_candy.hide()
	var origin := shelves.position + tiles[index].get_rect().get_center()
	candy_flight = create_tween()
	candy_flight.tween_interval(0.22)
	candy_flight.tween_callback(flying_candy.show)
	candy_flight.tween_method(_move_candy.bind(origin), 0.0, 1.0, 0.43)
	candy_flight.tween_callback(flying_candy.hide)


func _move_candy(t: float, origin: Vector2) -> void:
	var target := status_row.position + candy.get_rect().get_center()
	var center := origin.lerp(target, t)
	center.y -= sin(PI * t) * minf(118.0, origin.y - 178.0)
	flying_candy.position = center - flying_candy.pivot_offset
	flying_candy.rotation = -0.62 * sin(PI * t)
	flying_candy.scale = Vector2.ONE * lerpf(0.25, 1.0, minf(t * 3.0, 1.0))


func _show_lamp_reward() -> void:
	if is_instance_valid(lamp_bounce): lamp_bounce.kill()
	lamp_icon.pivot_offset = Vector2(44, 44)
	lamp_bounce = create_tween()
	lamp_bounce.tween_interval(0.2)
	lamp_bounce.tween_method(_lift_lamp, 0.0, 1.0, 0.6)


func _lift_lamp(t: float) -> void:
	lamp_icon.scale = Vector2.ONE * (1.0 - 0.23 * sin(TAU * t) * (1.0 - t))
	lamp_icon.rotation = sin(TAU * t) * 0.15


func _refresh() -> void:
	_sync_lamp()
	last_searches = puzzle.searches
	last_matches = puzzle.matched
	was_running = _running()
	for i in puzzle.cards.size():
		var revealed := puzzle.solved(i) or first == i or second == i
		var picture := tiles[i].get_child(0) as ShelfItem
		var slot := puzzle.cards[i] if revealed else 0
		if picture.icon != icons[slot]:
			picture.icon = icons[slot]
			picture.anchor_y = shelf_anchors.get(slot, 1.0)
			picture.queue_redraw()
		if picture.waiting != (i == pending):
			picture.returning_toy = null
			picture.waiting = i == pending
			picture.age = 0.0 if picture.waiting else 1.0
			picture.set_process(picture.waiting)
			picture.queue_redraw()
		tiles[i].modulate = Color(1, 0.82, 0.48) if i == pending else Color.WHITE
	_update_status()


func _update_status() -> void:
	var now := Time.get_ticks_msec()
	if now >= candy_until: candy_until = 0
	var found := puzzle.count()
	var total := puzzle.pair_count()
	candy.visible = false
	if candy_until > 0:
		status.text = "%d/%d pairs    +1" % [found, total]
		candy.show()
	elif found == total:
		status.text = "%d/%d complete" % [found, total]
	elif puzzle.searches == 0 and not was_running and found == 0 and not puzzle.hard:
		status.text = "Tap a gift to start"
	elif found == 0 and first < 0:
		status.text = "18 pairs for 2 lamps" if puzzle.hard else "6 pairs for 1 lamp"
	else:
		var unit := "search" if puzzle.searches == 1 else "searches"
		var progress := "%d/%d" % [found, total]
		if not puzzle.hard: progress += " pairs"
		status.text = "%s   %d %s" % [progress, puzzle.searches, unit]


func _build_lamp() -> void:
	lamp = Lamp.raised_button(host, Lamp.GOLD)
	lamp.name = "OpenLamp"
	lamp.add_to_group("production_controls")
	lamp.pressed.connect(_open_picker)
	_place_footer(lamp)
	var row := Lamp.face(lamp, 8)
	lamp_icon = Lamp.image_icon(host, Lamp.LAMP, 88)
	row.add_child(lamp_icon)
	lamp_label = Lamp.outlined(host, "Open XP lamp", 60)
	lamp_label.add_theme_constant_override("outline_size", 20)
	row.add_child(lamp_label)
	next_board = Lamp.raised_button(host, Lamp.PLAY_COLOR)
	next_board.name = "PlayOtherBoard"
	next_board.add_to_group("production_controls")
	next_board.pressed.connect(_switch_board.bind(next_board))
	_place_footer(next_board)
	var next_row := Lamp.face(next_board, 8)
	var present := TextureRect.new()
	present.texture = holiday_icons[0]
	present.texture_filter = TextureRect.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	present.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	present.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	present.custom_minimum_size = Vector2(72, 72)
	present.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	present.mouse_filter = MOUSE_FILTER_IGNORE
	next_row.add_child(present)
	next_label = Lamp.outlined(host, "", 60)
	next_row.add_child(next_label)
	finished = Lamp.outlined(host, "", 52)
	finished.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_place_footer(finished)


func _place_footer(control: Control) -> void:
	add_child(control)
	control.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	control.offset_left = 80
	control.offset_right = -80
	control.offset_top = 778
	control.offset_bottom = 884


func _sync_lamp() -> void:
	last_lamps = puzzle.lamps
	lamp.visible = last_lamps > 0
	lamp_label.text = "Open XP lamp" if last_lamps <= 1 else "Open XP lamp (%d)" % last_lamps
	# A spent shelf cannot start an activity. Give it a working next action
	# instead of showing the stamina cost and timer of an unplayable board.
	var playable := puzzle.count() < puzzle.pair_count()
	stats.visible = playable and not lamp.visible
	var spent := not playable and not lamp.visible
	next_board.visible = spent and not puzzle.other_complete()
	finished.visible = spent and not next_board.visible
	if next_board.visible:
		var verb := "Continue" if puzzle.other_matched != 0 else "Play"
		next_label.text = "%s %s" % [verb, "Normal" if puzzle.hard else "Hard"]
	if finished.visible:
		finished.text = "New gifts at midnight" if shown_day < puzzle.last_day else "Both boards complete"


func _open_picker() -> void:
	if not lamp.get_meta("production_valid_tap", false): return
	lamp.set_meta("production_valid_tap", false)
	if puzzle.available(puzzle.today()): puzzle.open_lamp(host, self, _awarded)


func _awarded() -> void:
	candy_until = 0
	_sync_lamp()
	_update_status()
