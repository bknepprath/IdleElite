extends Control

const Street = preload("res://scripts/thieving/street.gd")
const ART := "res://assets/content/thieving/street/"
const HeaderStats = preload("res://scripts/ui/activity_header_stats.gd")
const INK := Color("#17151a")
const GOLD := Color("#ffdb41")
const VIEW := Vector2(900, 780)
const SACK := Vector2(782, 618)
const SACK_MOUTH := Vector2(782, 563)
const WORKER_SIDE := 236.0
const WORKER_ANCHOR := Vector2(203, 540)
# Authored rope ties at the silver bend in each of the six crowbar poses.
const HOOKS := [Vector2(434, 424), Vector2(438, 421), Vector2(451, 413),
	Vector2(435, 396), Vector2(435, 395), Vector2(444, 397)]
const FLIGHT := 0.63
const LANDING := 1.0
const ROUND_TIME := 1.88
const STARS := [
	Vector3(60, 207, 13), Vector3(138, 311, 19), Vector3(208, 234, 11),
	Vector3(262, 368, 13), Vector3(314, 206, 24), Vector3(379, 298, 10),
	Vector3(446, 255, 17), Vector3(545, 184, 12), Vector3(562, 347, 21),
	Vector3(611, 232, 11), Vector3(690, 283, 17), Vector3(772, 201, 15),
	Vector3(858, 342, 13)
]
# These rectangles describe the authored atlas. Nothing is scaled from alpha.
const REGIONS := {
	"sign": Rect2(54, 26, 335, 394), "pot": Rect2(458, 37, 314, 380),
	"crate": Rect2(830, 46, 391, 367), "door": Rect2(46, 441, 332, 367),
	"awning": Rect2(406, 497, 444, 236), "lamp": Rect2(938, 423, 193, 398),
	"bush": Rect2(23, 864, 385, 350), "sun": Rect2(435, 829, 387, 382),
	"sack": Rect2(841, 855, 381, 371), "shop": Rect2(25, 38, 1486, 956)
}
# Centers and widths in the shared scene. The door, canopy and sign belong
# to the building, so only an empty storefront can fly off as a whole.
const PLACES := {
	"sun": Vector3(774, 246, 134),
	"shop": Vector3(445, 388, 542),
	"door": Vector3(564, 468, 164),
	"awning": Vector3(352, 377, 252),
	"sign": Vector3(221, 297, 113),
	"lamp": Vector3(83, 424, 125),
	"pot": Vector3(218, 523, 112),
	"crate": Vector3(389, 523, 143),
	"bush": Vector3(746, 485, 146),
}
const STATS := ["xp", "stamina", "time", "success"]
const STAT_POSITIONS := [167, 333, 532, 735]

var host
var card: Dictionary
var street: Street
var regular_layout := false
var buttons := {}
var props: Texture2D
var shop: Texture2D
var worker: Texture2D
var icons := {}
var flights: Array[Dictionary] = []
var last_rewards := {}
var scroll: ScrollContainer
var clock := 0.0
var impact_age := 2.0
var impact_id := ""
var sack_age := 2.0
var clear_age := ROUND_TIME
var upgraded := false
var actor_x := 282.0
var actor_left := false
var display_target := ""
var last_active := false
var last_version := -1
var unit := 1.0
var origin := Vector2.ZERO
var chain_seconds := 0.0
var cast_age := 0.0


static func attach(owner, record: Dictionary, body: Dictionary) -> void:
	var stage = new()
	stage.host = owner
	stage.card = record
	stage.street = owner.thieving_state.street
	stage.name = "StreetStage"
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.z_index = 225
	stage.clip_contents = true
	stage.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	record.pop.add_child(stage)
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# The stat panel expands the parent below the picture. Never move the
	# street, its target buttons or its worker down into that panel.
	stage.anchor_bottom = 0.0
	stage.offset_bottom = float(record.action.presentation.height) + record.bg.offset_bottom
	(body.margin as Control).hide()
	record.title.hide()
	record.progress.hide()
	record.bg.texture = owner.visual_texture_cache._texture(ART + "lane.png")
	record.bg.aspect_mode = 0
	record.bg.corner_mask_mode = 0
	record.bg.show()
	record["production_stage"] = stage
	record["street_stage"] = stage
	# Retain the real medal and its help button on the visible card face.
	if is_instance_valid(record.medal):
		record.medal.reparent(record.pop, false)
	stage._setup()


func _setup() -> void:
	var ancestor := get_parent()
	while ancestor != null and not ancestor is ScrollContainer: ancestor = ancestor.get_parent()
	scroll = ancestor as ScrollContainer
	var cache = host.visual_texture_cache
	props = cache._texture(ART + "props.png")
	shop = cache._texture(ART + "shop.png")
	worker = cache._texture("res://assets/content/barriers/workers/crowbar.png")
	for key: String in STATS:
		icons[key] = cache._texture(HeaderStats.SYMBOLS[key])
	for key: String in ["berries", "scrapwood"]:
		icons[key] = cache._texture(host.material_runtime.icon_path(key))
	for id: String in Street.ORDER:
		_make_button(id, _pressed.bind(id))
		buttons[id].set_meta("hold_to_stop_action", Street.ACTION)
	for key: String in STATS:
		_make_button(key, _stat_pressed.bind(key))
	host.thieving_state.street_changed.connect(_on_street_changed)
	resized.connect(_layout)
	_layout()
	_sync_buttons()


func _make_button(id: String, action: Callable) -> void:
	var button := Button.new()
	button.name = id.to_pascal_case()
	button.accessibility_name = id.capitalize() if id in STATS else "Steal " + id
	button.add_to_group("production_controls")
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	host._apply_empty_button_style(button)
	button.gui_input.connect(func(event: InputEvent):
		if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
			button.set_meta("production_valid_tap", true)
	)
	button.pressed.connect(func():
		if not button.get_meta("production_valid_tap", false): return
		button.set_meta("production_valid_tap", false)
		if not _playable(): return
		action.call()
	)
	add_child(button)
	buttons[id] = button


func _playable() -> bool:
	return is_instance_valid(card.get("button")) and not card.button.disabled and not host.queue_selection_mode and host.current_screen == "skill"


func _sync_buttons() -> void:
	var enabled := _playable()
	for id: String in buttons:
		buttons[id].visible = enabled and (id in STATS or (clear_age >= ROUND_TIME and street.can_target(id)))


func _stat_pressed(kind: String) -> void:
	host._skill_detail_surface()._toggle_activity_stat_popup_for_card(card, "thieving", Street.ACTION, kind)


func _pressed(id: String) -> void:
	if clear_age < ROUND_TIME or not street.can_target(id): return
	if host.thieving_state.street_running() and not host._material_collection_surface().berry_mode_enabled:
		host._audio_director().play_production_tap()
	host.thieving_state.tap_street_prop(id)


func _center(id: String) -> Vector2:
	var spot: Vector3 = PLACES[id]
	return Vector2(spot.x, spot.y)


func _span(id: String) -> Vector2:
	var source: Rect2 = REGIONS[id]
	return source.size * (float(PLACES[id].z) / source.size.x)


func _layout() -> void:
	if size.x < 1.0 or buttons.is_empty(): return
	unit = minf(size.x / VIEW.x, size.y / VIEW.y)
	origin = (size - VIEW * unit) * 0.5
	for id: String in Street.ORDER:
		var extent := _span(id)
		var button: Button = buttons[id]
		button.position = origin + (_center(id) - extent * 0.5) * unit
		button.size = extent * unit
	for i in STATS.size():
		var button: Button = buttons[STATS[i]]
		button.position = origin + Vector2(STAT_POSITIONS[i] - 83, 101) * unit
		button.size = Vector2(166, 68) * unit
	queue_redraw()


func _on_screen() -> bool:
	return is_visible_in_tree() and get_global_rect().intersects(scroll.get_global_rect() if is_instance_valid(scroll) else get_viewport_rect())


func _on_street_changed(event: Dictionary) -> void:
	if not _on_screen(): return
	_sync_buttons()
	if event.has("selected"):
		queue_redraw()
		return
	impact_age = 0.0
	impact_id = event.target
	if not event.rewards.is_empty(): last_rewards = event.rewards
	var count := 0
	for id: String in event.stolen:
		flights.append({"id":id, "age":-0.12 * count})
		count += 1
	if event.cleared:
		clear_age = 0.0
		upgraded = event.upgrade
		_sync_buttons()
	elif count > 1:
		chain_seconds = 1.45
	queue_redraw()


func _process(delta: float) -> void:
	if not is_instance_valid(host) or not is_inside_tree(): return
	if not _on_screen():
		if last_version >= 0:
			flights.clear()
			impact_age = 2.0
			chain_seconds = 0.0
			clear_age = ROUND_TIME
			last_version = -1
			card.bg.self_modulate = Color.WHITE
		return
	var active: bool = host.thieving_state.street_running()
	var version: int = host._action_runtime().stat_cache_version
	var changed := active != last_active or version != last_version or street.target != display_target
	# The regular card owns lock, queue and unlock animations.
	if changed or buttons.xp.visible != _playable(): _sync_buttons()
	last_active = active
	last_version = version
	if not active and not changed and flights.is_empty() and clear_age >= ROUND_TIME and chain_seconds <= 0.0 and impact_age >= 0.35 and sack_age >= 0.36: return
	clock += delta
	impact_age += delta
	sack_age += delta
	chain_seconds = maxf(0.0, chain_seconds - delta)
	cast_age = cast_age + delta if active and display_target == street.target else 0.0
	if clear_age < ROUND_TIME:
		clear_age = minf(clear_age + delta, ROUND_TIME)
		if clear_age >= ROUND_TIME: _sync_buttons()
	for i in range(flights.size() - 1, -1, -1):
		flights[i].age += delta
		if flights[i].age >= FLIGHT:
			sack_age = 0.0
			flights.remove_at(i)
			host._audio_director().play_production_delivery()
	var light := _night()
	card.bg.self_modulate = Color.WHITE.lerp(Color("#514395"), light)
	if impact_age >= 0.18 or display_target.is_empty():
		display_target = street.target
		var spot := _center(display_target)
		actor_left = spot.x < 370.0
		var destination := clampf(spot.x + (104.0 if actor_left else -112.0), 143.0, 524.0)
		actor_x = lerpf(actor_x, destination, 1.0 - exp(-delta * 11.0)) if active else destination
	queue_redraw()


func _night() -> float:
	return smoothstep(0.06, 0.52, clear_age) * (1.0 - smoothstep(LANDING, 1.66, clear_age))


func _draw() -> void:
	if not is_instance_valid(host) or props == null or size.x < 100 or host.app_bold_font == null: return
	_reset()
	var light := _night()
	if light > 0.0:
		for star: Vector3 in STARS:
			var size_factor := 1.0 + 0.18 * sin(clear_age * 9.0 + star.x)
			_star(Vector2(star.x, star.y), star.z * light * size_factor, Color("#fff7c5"))
	for id: String in PLACES:
		if street.taken.has(id): continue
		var growth := _growth(id)
		if growth <= 0.0: continue
		_draw_prop(id, growth)
	var active: bool = host.thieving_state.street_running()
	var target: String = street.target
	if clear_age >= ROUND_TIME and active and flights.is_empty():
		_draw_target(target)
	_draw_worker(active)
	for shot in flights: _draw_flight(shot)
	_draw_sack()
	_draw_header()
	_draw_status(active)
	draw_set_transform(Vector2.ZERO)


func _reset() -> void:
	draw_set_transform(origin, 0.0, Vector2.ONE * unit)


func _sprite(id: String, at: Vector2, span: Vector2, angle := 0.0) -> void:
	draw_set_transform(origin + at * unit, angle, Vector2.ONE * unit)
	draw_texture_rect_region(shop if id == "shop" else props, Rect2(-span * 0.5, span), REGIONS[id])
	_reset()


func _shadow(at: Vector2, width: float) -> void:
	draw_set_transform(origin + at * unit, 0.0, Vector2(1.0, minf(0.19, 21.0 / maxf(1.0, width))) * unit)
	draw_circle(Vector2.ZERO, width, Color(0.29, 0.13, 0.03, 0.20), true, -1.0, true)
	_reset()


func _growth(id: String) -> float:
	if clear_age >= ROUND_TIME: return 1.0
	var delay := LANDING + (0.0 if id == "shop" else 0.05 * (1 + Street.ORDER.find(id)))
	var t := clampf((clear_age - delay) / 0.36, 0.0, 1.0)
	return 1.0 + pow(t - 1.0, 2.0) * (2.8 * (t - 1.0) + 1.8)


func _draw_prop(id: String, growth: float) -> void:
	var span := _span(id)
	var center := _center(id)
	var floor_y := center.y + 0.5 * span.y
	if id in ["shop", "bush", "crate", "pot", "lamp"]:
		_shadow(Vector2(center.x, floor_y - 4), 0.49 * span.x * growth)
	var angle := 0.0
	if growth < 1.0: center.y += (1.0 - growth) * 0.5 * span.y
	if id == impact_id and impact_age < 0.29:
		var kick := sin(impact_age * 44.0) * (1.0 - impact_age / 0.29)
		center += Vector2(9, -8) * kick
		angle += kick * 0.065
	if street.loose(id):
		center.y -= 11 + 5 * sin(clock * 6.0)
		angle += sin(clock * 9.0) * 0.085
		for side in [-1, 1]:
			var point := center + Vector2(side * span.x * 0.49, -0.31 * span.y)
			_star(point, 16.0 + 5.0 * sin(clock * 5.0 + side), Color.WHITE)
	_sprite(id, center, span * growth, angle)


func _draw_target(id: String) -> void:
	var spot := _center(id)
	var lift := _span(id).y * 0.5
	var sideways := id in ["sun", "sign", "shop"]
	var arrow := Vector2(spot.x, spot.y - lift - 43)
	if sideways: arrow = spot - Vector2(_span(id).x * 0.5 + 44, 24 if id == "sign" else 0)
	var loose := street.loose(id)
	var partner: String = street.rules.links.get(id, "")
	if not partner.is_empty() and street.can_target(partner):
		var end := _center(partner)
		for i in range(1, 7):
			var p := spot.lerp(end, (float(i) + fmod(clock * 2.0, 1.0)) / 8)
			draw_circle(p, 7.0, INK, true, -1, true)
			draw_circle(p, 4.0, GOLD, true, -1, true)
	var n := street.needs(id)
	var progress := float(street.work.get(id, 0))
	var direction := Vector2.RIGHT if sideways else Vector2.DOWN
	arrow += direction * (5.0 * sin(clock * 6.0) - (11.0 if loose else 0.0))
	var angle := -PI * 0.5 if sideways else 0.0
	draw_set_transform(origin + arrow * unit, angle, Vector2.ONE * unit)
	var head := PackedVector2Array([Vector2(-24,-10), Vector2(24,-10), Vector2(0,16)])
	draw_colored_polygon(head, Color("#a0ff53") if loose else GOLD)
	head.append(head[0])
	draw_polyline(head, INK, 7, true)
	_reset()
	if loose: return
	# Each pip represents a successful pry. Only the pending one follows
	# the live action cycle. A miss leaves earned pips intact.
	var row := arrow - direction * 29.0
	if id == "sun": row = spot + Vector2(0, 91)
	for i in n:
		var axis := Vector2.DOWN if id == "shop" else Vector2.RIGHT
		var p := row + axis * ((i - (n - 1) * 0.5) * 28)
		draw_circle(p, 13, INK, true, -1, true)
		draw_circle(p, 8.5, Color("#fff3cf") if i >= progress else GOLD, true, -1, true)
		if i == progress and host.action_progress > 0.0:
			draw_arc(p, 6.0, -PI * 0.5, TAU * host.action_progress - PI * 0.5, 26, Color("#ee7b00"), 6, true)


func _draw_worker(active: bool) -> void:
	var phase: float = host.action_progress if active else 0.0
	var pose := 0
	if impact_age < 0.13: pose = 4
	elif impact_age < 0.24: pose = 5
	elif phase > 0.90: pose = 3
	elif phase > 0.64: pose = 2
	elif phase > 0.45: pose = 1
	var foot := Vector2(actor_x, 681)
	_shadow(foot, 66.0)
	var direction := -1.0 if actor_left else 1.0
	if active and clear_age >= ROUND_TIME and display_target == street.target and not street.loose(display_target):
		var hook: Vector2 = (HOOKS[pose] - WORKER_ANCHOR) * WORKER_SIDE / 600.0
		var near := foot + Vector2(hook.x * direction, hook.y)
		var far := _center(display_target)
		far.y += minf(48.0, _span(display_target).y * 0.19)
		var throw_t := smoothstep(0.11, 0.38, cast_age)
		if throw_t > 0.01:
			far = near.lerp(far, throw_t)
			var line := PackedVector2Array()
			var slack := Vector2(18.0 * direction, 12.0) * (1.0 - smoothstep(0.58, 0.94, phase))
			for i in 15:
				var f := i / 14.0
				line.append(near.lerp(far, f) + slack * sin(f * PI) * throw_t)
			draw_polyline(line, INK, 8, true)
			draw_polyline(line, Color("#f7b445"), 3, true)
			draw_circle(far, 10, INK, true, -1, true)
			draw_circle(far, 5, GOLD, true, -1, true)
	draw_set_transform(origin + foot * unit, 0.0, Vector2(direction, 1.0) * unit)
	var cell := Vector2(pose % 3, floori(pose / 3.0)) * 600.0
	var box := Rect2(-WORKER_ANCHOR * (WORKER_SIDE / 600.0), Vector2.ONE * WORKER_SIDE)
	draw_texture_rect_region(worker, box, Rect2(cell, Vector2(600, 600)))
	_reset()


func _draw_sack() -> void:
	var thump := sin(PI * clampf(sack_age / 0.33, 0.0, 1.0))
	var span := Vector2(167.0 + 26.0 * thump, 163.0 - 19.0 * thump)
	_shadow(SACK + Vector2(0, 78), 77.0)
	_sprite("sack", SACK + Vector2(0, 9.5 * thump), span)
	var count := street.taken.size() if clear_age >= LANDING else Street.ORDER.size()
	_label("%d/%d" % [count - flights.size(), Street.ORDER.size()], SACK + Vector2(0, 41), 48)
	if sack_age < 0.33: _burst(SACK_MOUTH, sack_age / 0.33)


func _draw_flight(shot: Dictionary) -> void:
	var t := clampf(float(shot.age) / FLIGHT, 0.0, 1.0)
	var start := _center(shot.id)
	var radius := minf(186.0, start.y - 155.0)
	var arc := start.lerp(SACK_MOUTH, 0.60) + Vector2(-48.0, -radius * 1.55)
	var p := t * (1.28 - t * 0.28)
	var at := start.lerp(arc, p).lerp(arc.lerp(SACK_MOUTH, p), p)
	var zoom := 1.0 + 0.15 * sin(PI * minf(1.0, t * 4.0)) - 0.95 * smoothstep(0.1, 1.0, t)
	_sprite(shot.id, at, _span(shot.id) * zoom, 0.5 * sin(p * PI * 1.4) - p * p)
	if t < 0.62: _burst(start, t / 0.62)


func _burst(at: Vector2, t: float) -> void:
	for i in 7:
		var v := Vector2.UP.rotated(TAU * i / 7.0) * (55 + (i * 29) % 68)
		_star(at + v * t + Vector2(0, 47 * t * t), (1.0 - t) * 23.0, Color.WHITE if i % 2 else GOLD)


func _star(at: Vector2, radius: float, color: Color) -> void:
	if radius < 1.0: return
	var points := PackedVector2Array()
	for n in 8: points.append(at + Vector2.UP.rotated(n * PI / 4) * (radius if n % 2 == 0 else radius * 0.32))
	draw_colored_polygon(points, color)


func _draw_header() -> void:
	_label(str(card.action.name), Vector2(450, 57), 60)
	for i in STATS.size():
		var key: String = STATS[i]
		var text := str(card.get("last_" + key + "_text", ""))
		var width: float = host.app_bold_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 48).x
		var x: float = STAT_POSITIONS[i]
		_icon(key, Vector2(x - 0.5 * (width + 8), 135), 52.0)
		_label(text, Vector2(x + 30, 135), 48)


func _draw_status(active: bool) -> void:
	if clear_age < ROUND_TIME:
		if upgraded and clear_age > 0.85:
			_label("Crowbar Lv %d" % (1 + street.upgrade_level()), Vector2(450, 728), 52, GOLD)
		else:
			var i := 0
			for key: String in last_rewards:
				_icon(key, Vector2(310 + 185 * i, 728), 68)
				_label("+%d" % int(last_rewards[key]), Vector2(394 + 185 * i, 728), 52, GOLD)
				i += 1
		return
	if chain_seconds > 0.0:
		_label("Double steal", Vector2(333, 729), 52, GOLD)
		_icon("berries", Vector2(540, 728), 66)
		_label("+%d" % int(last_rewards.get("berries", 1)), Vector2(623, 729), 52, GOLD)
	elif street.clears == 0:
		var message := "Tap an item"
		if active:
			message = "Pull now" if street.loose(street.target) else "Tap when it shakes"
		_label(message, Vector2(450, 730), 52, GOLD if active and street.loose(street.target) else Color.WHITE)
	else:
		_label("Crowbar Lv %d" % (street.upgrade_level() + 1), Vector2(241, 732), 52)
		var steps: Array = street.rules.upgrade_at
		var total := GameFormatting.compact_inventory_number(street.clears)
		var text := "%s streets" % total
		if street.upgrade_level() < steps.size(): text = "%s/%d streets" % [total, steps[street.upgrade_level()]]
		_label(text, Vector2(646, 732), 52, GOLD)


func _label(text: String, center: Vector2, pixels: int, color := Color.WHITE) -> void:
	var font: Font = host.app_bold_font
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	var point := (center + Vector2(-width, font.get_ascent(pixels) - font.get_descent(pixels)) * 0.5).round()
	draw_string_outline(font, point, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, 15, INK)
	draw_string(font, point, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)


func _icon(key: String, center: Vector2, side: float) -> void:
	var icon: Texture2D = icons[key]
	if not icon: return
	var extent := icon.get_size()
	var span := extent * (side / maxf(extent.x, extent.y))
	draw_texture_rect(icon, Rect2(center - span * 0.5, span), false)
