extends ColorRect

enum View { GEAR, LOG, RATES }

const GameFormatting := preload("res://scripts/core/formatting.gd")
const RaisedButton := preload("res://scripts/ui/raised_icon_button.gd")
const GearArt := preload("res://scripts/ui/arena_gear_art.gd")
const INK := Color("#171615")
const RED := Color("#da4043")
const PAPER := Color("#fff5df")
const GOLD := Color("#ffca30")
const COLORS := [Color("#7ea948"), Color("#3987df"), Color("#9f58d1"), Color("#ed9620")]
const PORTRAIT := Vector2(990, 1534)
const LOG_PORTRAIT := Vector2(990, 1406)
const KC_ROW_HEIGHT := 68.0
const LANDSCAPE := Vector2(1520, 1030)
const DROPS_WIDTH := 918.0
const PREVIEW_POSE := Rect2(0,0,600,600)
const BLUE := Color("#347fd2")
const GREEN := Color("#65b639")
const ARROW := Color("#ffb029")
var game
var gear
var page := 0
var selected := 0
var pages: Array[Array] = []
var board: Panel
var cells := []
var guard: Texture2D
var outfit := {}
var equip_button: RaisedButton
var auto_equip_button: RaisedButton
var mode_button: RaisedButton
var color_button: RaisedButton
var gear_tab: RaisedButton
var log_button: RaisedButton
var rates_button: RaisedButton
var view := View.GEAR
var showing_log: bool:
	get: return view != View.GEAR
var log_page := 0
var dismiss: Button
var time := 0.0
var preview: Control
var previous: RaisedButton
var next: RaisedButton
var wide := false
var drop_origin := Vector2.ZERO
var preview_frame := _frame(Color.TRANSPARENT, 8, 28)
var backdrop: Texture2D
var ground_points := PackedVector2Array()
var ground_uvs := PackedVector2Array()

func setup(host, equipment, source: String) -> void:
	game = host
	gear = equipment
	name = "ArenaGear"
	add_to_group("modal_overlay")
	color = Color(0.04, 0.03, 0.02, 0.68)
	z_as_relative = false
	z_index = 3900
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var start := ""
	if source.is_empty():
		var newest: Array = gear.unseen.keys()
		var worn: Array = gear.equipped.values()
		start = newest.back() if not newest.is_empty() else (worn.front() if not worn.is_empty() else "")
		if not start.is_empty(): source = gear.items[start].action
	for id in gear.arenas:
		var action: Dictionary = game._action_data("fight", id)
		if id == source or gear.kills.has(id) or gear.count_for(id) > 0 or game._activity_unlock_runtime()._is_action_unlocked("fight", action):
			if id == source: page = pages.size()
			pages.append(gear.arenas[id])
	var previous_items: Array = gear.previous_items()
	for i in range(0, previous_items.size(), 4):
		var group := previous_items.slice(i, i + 4)
		if group.has(start): page = pages.size()
		pages.append(group)
	if pages.is_empty():
		close()
		return
	board = Panel.new()
	board.name = "GearBoard"
	board.mouse_filter = Control.MOUSE_FILTER_STOP
	board.add_theme_stylebox_override("panel", _frame(PAPER, 10, 42))
	add_child(board)
	board.draw.connect(_draw_board)
	guard = load("res://assets/content/barriers/workers/punch.png")
	preview = Control.new()
	preview.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	backdrop = load("res://assets/content/fight/backgrounds/01-early.png")
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.clip_contents = true
	preview.draw.connect(_draw_hero)
	board.add_child(preview)
	previous = _button("PreviousArena", "", ARROW, _browse.bind(-1))
	next = _button("NextArena", "", ARROW, _browse.bind(1))
	gear_tab = _button("Gear", "Gear", BLUE, _set_view.bind(View.GEAR))
	log_button = _button("DropLog", "Drop Log", Color("#9756cf"), _set_view.bind(View.LOG))
	rates_button = _button("DropRates", "Drop Rates", GREEN, _set_view.bind(View.RATES))
	dismiss = _button("CloseGear", "", RED, close)
	previous.symbol = -1
	next.symbol = 1
	dismiss.symbol = 0
	previous.visible = pages.size() > 1
	next.visible = pages.size() > 1
	auto_equip_button = _button("AutoEquipGear", "Auto Equip", BLUE, gear.equip_best)
	mode_button = _button("AutoEquipMode", gear.mode_name(), GREEN, gear.cycle_auto_equip_mode)
	mode_button.symbol = 2
	equip_button = _button("EquipGear", "Equip", GREEN, _equip)
	color_button = _button("GearColor", "Color", BLUE, _color)
	for i in range(4):
		var cell := _button("Piece" + str(i), "", COLORS[i], _choose.bind(i))
		cell.tile = true
		cell.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		cells.append(cell)
	gear.changed.connect(_refresh)
	gear.drops_logged.connect(_update_log)
	resized.connect(_fit)
	_fit()
	if pages[page].has(start): _choose(pages[page].find(start))
	else: _focus_find()

func _frame(fill: Color, width: int, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_border_width_all(width)
	style.border_color = INK
	style.set_corner_radius_all(radius)
	return style

func _fit() -> void:
	if not is_instance_valid(board): return
	wide = size.x > size.y
	var box := LANDSCAPE if wide else (LOG_PORTRAIT if showing_log else PORTRAIT)
	if not wide and view == View.LOG: box.y += KC_ROW_HEIGHT
	var factor := clampf(minf((size.x - 32.0) / box.x, (size.y - 36.0) / box.y), 0.01, 1.22 if wide else 1.0)
	board.size = box
	board.scale = Vector2.ONE * factor
	board.position = ((size - box * factor) * 0.5).round()
	dismiss.position = Vector2(box.x - 132, 23)
	dismiss.size = Vector2(104, 100)
	var tabs_left := (box.x - 990) * 0.5 + 27
	gear_tab.position = Vector2(tabs_left, 23)
	gear_tab.size = Vector2(189, 100)
	log_button.position = Vector2(tabs_left + 209, 23)
	log_button.size = Vector2(270, 100)
	rates_button.position = Vector2(tabs_left + 499, 23)
	rates_button.size = Vector2(312, 100)
	preview.position = Vector2(36, 162)
	preview.size = Vector2(482, 299) if wide else Vector2(438, 384)
	_layout_ground()
	auto_equip_button.position = Vector2(36, 891) if wide else Vector2(36, 566)
	auto_equip_button.size = Vector2(482, 108) if wide else Vector2(438, 116)
	mode_button.position = Vector2(36, 769) if wide else Vector2(496, 566)
	mode_button.size = Vector2(482, 108) if wide else Vector2(458, 116)
	drop_origin = Vector2(566, 178) if wide else Vector2(36, 723)
	previous.position = Vector2(36, 166) if showing_log else drop_origin
	next.position = Vector2(box.x - 152, 166) if showing_log else drop_origin + Vector2(DROPS_WIDTH - 116, 0)
	previous.size = Vector2(116, 106)
	next.size = previous.size
	_layout_selection()
	board.queue_redraw()


func _layout_selection() -> void:
	var count := pages[page].size()
	for i in range(count):
		cells[i].position = drop_origin + Vector2(i * 234 + (4 - count) * 117, 145 if wide else 130)
		cells[i].size = Vector2(216, 224 if wide else 212)
	var width := (DROPS_WIDTH - 20) * 0.5 if color_button.visible else DROPS_WIDTH
	equip_button.position = Vector2(drop_origin.x, board.size.y - 155)
	equip_button.size = Vector2(width, 119)
	color_button.position = equip_button.position + Vector2(width + 20, 0)
	color_button.size = Vector2(width, 119)


func _button(id: String, caption: String, tint: Color, call_action: Callable) -> RaisedButton:
	var button := RaisedButton.new()
	button.name = id
	button.setup(game, caption, tint, call_action)
	board.add_child(button)
	return button


func _layout_ground() -> void:
	ground_points.clear()
	ground_uvs.clear()
	var box := Rect2(Vector2.ZERO, preview.size).grow(-3.0)
	var radius := 25.0
	var inset := box.grow(-radius)
	var corners := [inset.end, Vector2(inset.position.x, inset.end.y), inset.position, Vector2(inset.end.x, inset.position.y)]
	# Crop the training ground at a fixed aspect ratio inside the rounded frame.
	var span := backdrop.get_size() / backdrop.get_height() * box.size.y
	for i in 4:
		for j in 9:
			var p: Vector2 = corners[i] + Vector2.from_angle((i + j / 8.0) * PI / 2.0) * radius
			ground_points.append(p)
			ground_uvs.append(Vector2(0.425, 0.5) + (p - box.get_center()) / span)
	preview.queue_redraw()


func _process(delta: float) -> void:
	time += delta
	if not showing_log and is_instance_valid(preview) and (outfit.has("cape") or outfit.has("companion")): preview.queue_redraw()

func _draw_hero() -> void:
	if ground_points.is_empty(): return
	preview.draw_colored_polygon(ground_points, Color.WHITE, ground_uvs, backdrop)
	preview.draw_style_box(preview_frame, Rect2(Vector2.ZERO, preview.size))
	var scale_factor := 1.12 if wide else 1.43
	var ground := Vector2(preview.size.x * (0.59 if outfit.has("companion") or outfit.has("cape") else 0.54), preview.size.y * 0.875)
	var body := Transform2D(0.0, Vector2.ONE * scale_factor, 0.0, ground)
	preview.draw_set_transform(body * Vector2(-11,-2), 0, Vector2(1.0,0.18))
	for radius in [92,75,54]:
		preview.draw_circle(Vector2.ZERO, radius * scale_factor, Color(0.12,0.07,0.01,0.16))
	preview.draw_set_transform_matrix(Transform2D.IDENTITY)
	GearArt.companion(preview, outfit, body * Vector2(0,-93), scale_factor, 1.0, time, 0.0, 103.0)
	GearArt.back(preview, outfit, body, GearArt.Pose.PREVIEW, time)
	var box := Rect2(Vector2(-148.76,-272.73), PREVIEW_POSE.size * 0.49587)
	if outfit.has("boots"):
		var region := Rect2(PREVIEW_POSE.position / guard.get_size(), PREVIEW_POSE.size / guard.get_size())
		GearArt.body_with_boots(preview, outfit, body, GearArt.Pose.PREVIEW, guard, box, region)
	else:
		preview.draw_set_transform_matrix(body)
		preview.draw_texture_rect_region(guard, box, PREVIEW_POSE)
		preview.draw_set_transform_matrix(Transform2D.IDENTITY)
	GearArt.front(preview, outfit, body, GearArt.Pose.PREVIEW)


func _label(caption: String, point: Vector2, font_size: int, fill: Color, outline := 0, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	var font: Font = game.app_bold_font
	var width := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var offset := -width * 0.5 if align == HORIZONTAL_ALIGNMENT_CENTER else (-width if align == HORIZONTAL_ALIGNMENT_RIGHT else 0.0)
	var start := point + Vector2(offset, (font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5)
	if outline > 0: board.draw_string_outline(font, start, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, outline, INK)
	board.draw_string(font, start, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, fill)


func _draw_board() -> void:
	var item := _item()
	board.draw_style_box(_frame(RED, 8, 36), Rect2(5,5,board.size.x - 10,137))
	if showing_log:
		_draw_log()
		return
	_draw_totals()
	if wide:
		board.draw_line(Vector2(542,164),Vector2(542,974),INK,6,true)
	else:
		board.draw_line(Vector2(36,703),Vector2(954,703),INK,6,true)
	_label(item.arena if item.odds else "Previous Gear", drop_origin + Vector2(DROPS_WIDTH * 0.5, 47), 64, INK)
	_draw_selection(item)


func _set_view(target: View) -> void:
	if view == target: return
	if view == View.GEAR: log_page = page
	view = target
	_fit()
	_refresh()


func _update_navigation() -> void:
	var index := log_page if showing_log else page
	rates_button.disabled = gear.items[pages[index][0]].odds == 0
	gear_tab.selected = view == View.GEAR
	log_button.selected = view == View.LOG
	rates_button.selected = view == View.RATES
	for button in [gear_tab, log_button, rates_button]:
		button.queue_redraw()


func _update_log() -> void:
	if view == View.LOG: board.queue_redraw()


func _draw_log() -> void:
	var keys := pages[log_page]
	var first: Dictionary = gear.items[keys[0]]
	var width := board.size.x
	var with_kills := view == View.LOG and int(first.odds) > 0
	_label(first.arena if first.odds else "Previous Gear", Vector2(width * 0.5, 201 if with_kills else 215), 64, INK)
	var step := 157.0 if wide else 244.0
	var top := 370.0
	if with_kills:
		var count: int = gear.kills.get(first.action, 0)
		_label(GameFormatting.grouped_digits(count) + " KC", Vector2(width * 0.5, 275), 52, Color("#625448"))
		top += 28.0 if wide else KC_ROW_HEIGHT
		if wide: step -= 7.0
	var tile := 130.0 if wide else (176.0 if view == View.RATES else 202.0)
	var name_x := 36.0 + tile + 30.0
	var columns := [width - 716, width - 514, width - 314, width - 118] if wide else [341, 523, 699, 877]
	var headings := ["Normal", "Shiny", "Shiny+", "Total"]
	if view == View.RATES:
		columns = [740, 1000, 1300] if wide else [320, 548, 812]
		_label("Per roll", Vector2(124, 328), 52, INK)
	for i in columns.size():
		_label(headings[i], Vector2(columns[i], top - 42), 52, INK)
	for i in keys.size():
		var key: String = keys[i]
		var item: Dictionary = gear.items[key]
		var counts: Dictionary = gear.drop_log.get(key, {})
		var amounts := [counts.get("normal", 0), counts.get("shiny", 0), counts.get("shiny_plus", 0)]
		var total := int(amounts[0]) + int(amounts[1]) + int(amounts[2])
		amounts.append(total)
		var center := top + (i + 0.5) * step
		var tint: Color = COLORS[gear.rules.rarities.find(item.rarity)]
		var icon := Rect2(36, center - tile * 0.5, tile, tile)
		board.draw_line(Vector2(36, center - step * 0.5), Vector2(width - 36, center - step * 0.5), INK, 5, true)
		board.draw_style_box(_frame(tint.lightened(0.52) if total == 0 else tint, 7, 24), icon)
		var pic: Texture2D = gear.art.mystery(item) if total == 0 else gear.picture(key, gear.owned[key])
		board.draw_texture_rect(pic, icon.grow(-10), false)
		var title: String = item.name
		if total == 0: title = item.rarity if view == View.RATES else GameFormatting.drop_rate(item.odds)
		_label(title, Vector2(name_x, center if wide else center - (70 if view == View.RATES else 54)), 52 if wide else 60, INK, 0, HORIZONTAL_ALIGNMENT_LEFT)
		if view == View.RATES:
			for j in columns.size():
				var rank: int = [gear.STANDARD, gear.SHINY, gear.SHINY_PLUS][j]
				var value := GameFormatting.grouped_digits(item.rates[rank])
				var point := Vector2(columns[j], center - 32 if wide else center)
				_label("1 in", point, 48, Color("#625448"))
				_label(value, point + Vector2(0, 60), 52, INK)
			continue
		for j in amounts.size():
			var amount := int(amounts[j])
			var point := Vector2(columns[j], center if wide else center + 49)
			var color_value := Color("#857869") if amount == 0 else INK
			var shine := amount > 0 and (j == 1 or j == 2)
			if shine: color_value = GOLD if j == 1 else GearArt.PLUS_TINT
			var text := str(amount) if amount < 100000 else GameFormatting.compact_number(amount)
			_label(text, point, 52, color_value, 13 if shine else 0)


func _draw_totals() -> void:
	var left := 54.0 if wide else 510.0
	var right := 500.0 if wide else 944.0
	var mid := (left + right) * 0.5
	var at := 501.0 if wide else 196.0
	for stat in ["HP", "Damage", "Speed"]:
		var amount: float = gear.bonus(stat)
		_label(stat, Vector2(left, at), 52, INK, 0, HORIZONTAL_ALIGNMENT_LEFT)
		_label("+%s%%" % String.num(amount, 0 if is_equal_approx(amount, round(amount)) else 1), Vector2(right, at), 52, Color("#347628") if amount > 0 else INK, 0, HORIZONTAL_ALIGNMENT_RIGHT)
		at += 54.0 if wide else 67.0
	var bonus: int = gear.burst_bonus()
	var hits := int(gear.rules.burst_hits)
	_label("Power Burst", Vector2(mid, 683 if wide else 425), 60, Color("#ffda55"), 17)
	var effect := "+%d%% every %d hits" % [bonus, hits] if bonus > 0 else "Equip any item"
	_label(effect, Vector2(mid, 738 if wide else 497), 52, INK)


func _draw_selection(item: Dictionary) -> void:
	var x := drop_origin.x
	var y := drop_origin.y + (444 if wide else 405)
	if not gear.owned.has(item.key):
		var center := Vector2(x + DROPS_WIDTH * 0.5, (board.size.y + y - 48) * 0.5)
		_label("Undiscovered", center - Vector2(0, 104), 64, INK)
		_label(GameFormatting.drop_rate(item.odds), center - Vector2(0, 6), 68, GOLD, 17)
		_label("%d / %d found" % [gear.count_for(item.action), pages[page].size()], center + Vector2(0, 94), 52, INK)
		return
	var badge := Rect2(x + 576,y - 37,342,80)
	board.draw_style_box(_frame(COLORS[gear.rules.rarities.find(item.rarity)],6,28),badge)
	_label(item.rarity, badge.get_center(), 52, Color.WHITE, 15)
	_label(item.name, Vector2(x + 4, y), 60, INK, 0, HORIZONTAL_ALIGNMENT_LEFT)
	var stat := "+%s%% %s" % [_number(item.bonus), item.stat]
	var stat_at := Vector2(x + 4, y + 80)
	_label(stat, stat_at, 52, INK, 0, HORIZONTAL_ALIGNMENT_LEFT)
	if item.odds and not gear.colors.has(item.key):
		_label(GameFormatting.drop_rate(item.odds), Vector2(badge.get_center().x, stat_at.y), 52, INK)
	var compare: Dictionary = gear.comparison(item.key)
	var base := Vector2(x + 4, y + 166)
	if compare.is_empty():
		var status := "Equipped" if gear.equipped.get(item.slot) == item.key else "Empty slot"
		_label(status, base, 52, Color("#347628") if status == "Equipped" else INK, 0, HORIZONTAL_ALIGNMENT_LEFT)
	else:
		_label("Wearing " + str(compare.name), base, 52, INK, 0, HORIZONTAL_ALIGNMENT_LEFT)
		_label("+%s%%" % _number(compare.bonus), Vector2(x + DROPS_WIDTH - 12, base.y), 52, INK, 0, HORIZONTAL_ALIGNMENT_RIGHT)
		var delta := float(compare.delta)
		var delta_text := ("+" if delta > 0.0 else "") + _number(delta) + "%"
		var tint := Color("#347628") if delta > 0.0 else (Color("#af2832") if delta < 0.0 else INK)
		var font: Font = game.app_bold_font
		var stat_width := font.get_string_size(stat, HORIZONTAL_ALIGNMENT_LEFT, -1, 52).x
		_label("(" + delta_text + ")", stat_at + Vector2(stat_width + 20, 0), 52, tint, 0, HORIZONTAL_ALIGNMENT_LEFT)


func _number(value: float) -> String:
	return String.num(value, 0 if is_equal_approx(value, round(value)) else 1)


func _item() -> Dictionary:
	return gear.items[pages[page][selected]]

func _focus_find() -> void:
	selected = 0
	var keys: Array = pages[page]
	for i in range(keys.size()):
		if gear.owned.has(keys[i]):
			selected = i
			break
	for i in range(keys.size()):
		if gear.unseen.has(keys[i]): selected = i
	_choose(selected)

func _browse(direction: int) -> void:
	if showing_log:
		# Looking up totals never acknowledges a find or changes the selected item.
		log_page = posmod(log_page + direction, pages.size())
		# Retired pieces still have historical counts, but cannot drop.
		if gear.items[pages[log_page][0]].odds == 0: view = View.LOG
		_update_navigation()
		_update_log()
		return
	page = posmod(page + direction, pages.size())
	_focus_find()

func _choose(index: int) -> void:
	selected = index
	gear.mark_seen(_item().key)
	_refresh()

func _refresh() -> void:
	_update_navigation()
	preview.visible = not showing_log
	auto_equip_button.visible = not showing_log
	mode_button.visible = not showing_log
	if showing_log:
		for cell in cells: cell.hide()
		color_button.hide()
		equip_button.hide()
		_update_log()
		return
	outfit = gear.art.outfit(gear)
	var item := _item()
	var key: String = item.key
	for i in range(cells.size()):
		var button = cells[i]
		button.visible = i < pages[page].size()
		if not button.visible: continue
		var id: String = pages[page][i]
		button.face_color = COLORS[gear.rules.rarities.find(gear.items[id].rarity)]
		button.inset_marker = true
		button.worn = gear.equipped.get(gear.items[id].slot) == id
		button.locked = not gear.owned.has(id)
		if button.locked: button.face_color = button.face_color.lightened(0.35)
		button.picture = gear.art.mystery(gear.items[id]) if button.locked else gear.picture(id)
		button.selected = selected == i
		button.marked = gear.unseen.has(id)
		button.sparkles = int(gear.owned.get(id, gear.STANDARD)) - gear.STANDARD
		button.queue_redraw()
	mode_button.caption = gear.mode_name()
	mode_button.face_color = ARROW if gear.auto_equip_mode == gear.RAREST else (Color("#897869") if gear.auto_equip_mode == gear.MANUAL else GREEN)
	mode_button.queue_redraw()
	auto_equip_button.disabled = gear.owned.is_empty()
	equip_button.visible = gear.owned.has(key)
	var wearing: bool = gear.equipped.get(item.slot) == key
	equip_button.caption = "Remove" if wearing else "Equip"
	equip_button.face_color = RED if wearing else GREEN
	color_button.visible = int(gear.owned.get(key, 0)) >= gear.SHINY
	var color_rank: int = gear.colors.get(key, gear.STANDARD)
	color_button.caption = gear.LABELS[color_rank]
	color_button.face_color = BLUE
	if color_rank == gear.SHINY: color_button.face_color = Color("#e39922")
	if color_rank == gear.SHINY_PLUS: color_button.face_color = Color("#0cb6c9")
	_layout_selection()
	equip_button.queue_redraw()
	color_button.queue_redraw()
	preview.queue_redraw()
	board.queue_redraw()

func _equip() -> void:
	gear.toggle(_item().key)

func _color() -> void:
	gear.toggle_color(_item().key)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed or event is InputEventScreenTouch and event.pressed:
		accept_event()
		close()

func close() -> void:
	if not visible: return
	# A profile can change while the dismissed panel is waiting for queue_free.
	if gear.changed.is_connected(_refresh): gear.changed.disconnect(_refresh)
	if gear.drops_logged.is_connected(_update_log): gear.drops_logged.disconnect(_update_log)
	hide()
	game._input_routing_shell()._block_background_input_briefly()
	queue_free()
