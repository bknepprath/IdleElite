extends Control

const RaisedButton = preload("res://scripts/ui/raised_icon_button.gd")
const RiverStage = preload("res://scripts/production/river_net_stage.gd")
const INK := Color("#171615")
const GOLD := Color("#ffda41")
const BLUE := Color("#387cc3")
const GREEN := Color("#61b338")
const TINTS := [Color("#29a6aa"), Color("#3c83d7"), Color("#9354c6"), Color("#d88030"), Color("#cb4754")]
const STOCK := {"glass": "glass", "empty-bottle": "bottles", "lens": "lenses", "wooden-parts": "parts", "bait": "hooks"}
const BAIT := "mix-fishing-bait"

var stage
var host
var production
var selected := ""
var products := {}
var choices := {}
var order: RaisedButton
var items := {}
var signature := ""
var ticker := 0.0
var active_id := ""
var pop_id := ""
var pop_age := 10.0
var output: Control
var river: RiverStage
var help: Button
var deck := StyleBoxFlat.new()


func setup(owner_stage: Control) -> void:
	stage = owner_stage
	host = stage.host
	production = host._production_runtime()
	name = "Waterwheel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var recipes: Array = production.automation.recipes
	selected = production.selected_order
	if selected not in recipes:
		selected = production.current_order()
		if selected not in recipes: selected = recipes.front()
	host._skill_detail_surface()._apply_activity_card_art_layout(stage.card, stage.card.action, false)
	deck.bg_color = Color("#25588c")
	deck.border_color = INK
	deck.border_width_top = 8
	river = RiverStage.new()
	add_child(river)
	river.setup(stage, _select)
	help = host._skill_detail_surface()._skill_header_info_button("Waterwheel",
		"Queue makes one batch. Keep restocks the amount you choose. Berries and honey make Honeyberry Hooks. Each net haul uses one hook for sand and wood. With the net on, Keep makes glass for bottles and lenses.")
	help.add_theme_font_size_override("font_size", 50)
	help.add_to_group("production_controls")
	help.z_index = 5
	add_child(help)
	order = _action("QueueBatch", "Queue", GREEN, _enqueue)
	for i in recipes.size():
		var id: String = recipes[i]
		var btn := _action(id, "", TINTS[i], _select.bind(id))
		var material: String = production.rules.recipes[id].outputs.keys()[0]
		items[id] = material
		btn.tile = true
		products[id] = btn
	for target in production.automation.targets:
		var btn := _action("Keep" + str(target), "Off" if target == 0 else str(target), BLUE, _choose.bind(target))
		choices[target] = btn
	output = Control.new()
	output.mouse_filter = Control.MOUSE_FILTER_IGNORE
	output.z_index = 3
	add_child(output)
	output.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	output.draw.connect(_draw_output)
	for btn in products.values():
		btn.button_down.connect(output.queue_redraw)
		btn.button_up.connect(output.queue_redraw)
	production.order_completed.connect(_completed)
	production.order_selected.connect(_select)
	resized.connect(_layout)
	_layout()
	_refresh()


func _action(id: String, caption: String, tint: Color, callback: Callable) -> RaisedButton:
	var btn := RaisedButton.new()
	btn.name = id
	btn.setup(host, caption, tint, callback, true)
	add_child(btn)
	return btn


func _layout() -> void:
	if not is_instance_valid(output) or size.x < 400: return
	help.position = Vector2(size.x - 112, 17)
	help.size = Vector2(72, 72)
	river.size = Vector2(size.x, 444)
	river.layout_controls()
	var span := (size.x - 44) / products.size()
	var i := 0
	for btn in products.values():
		btn.size = Vector2(span - 11, 182)
		btn.position = Vector2(28 + span * i, 458)
		i += 1
	order.size = Vector2(229, 105)
	order.position = Vector2(size.x - 259, 647)
	var choice_width := (size.x - 372) / choices.size()
	i = 0
	for btn in choices.values():
		btn.position = Vector2(348 + choice_width * i, 762)
		btn.size = Vector2(choice_width - 9, 99)
		i += 1
	queue_redraw()
	output.queue_redraw()


func _select(id: String) -> void:
	if not products.has(id): return
	selected = id
	production.selected_order = id
	_refresh()


func _choose(n: int) -> void:
	production.set_target(selected, n)
	_refresh()


func _enqueue() -> void:
	# An ingredient made by this very wheel is one tab away. Do not leave
	# Building for another screen just to order some glass.
	var inputs: Dictionary = production.rules.recipes[selected].inputs
	if production.can_queue(selected) and inputs.has("glass") and not production.available_inputs(inputs):
		_select("melt-sand")
		return
	if selected == BAIT and production.can_queue(BAIT) and not production.available_inputs(inputs):
		if production.orchard.accessible() and (host.material_runtime.amount("berries") < 1 or production.orchard.upgrades.has("hive")):
			production.navigate_to_action(production.orchard.SKILL, production.orchard.ACTION)
			return
	stage.queue_batch(selected)
	_refresh()


func _refresh() -> void:
	var can_queue: bool = production.can_queue(selected)
	var inputs: Dictionary = production.rules.recipes[selected].inputs
	var in_stock: bool = production.available_inputs(inputs)
	var full: bool = production.queue_full()
	var state := str([can_queue, in_stock, production.state.queue.size(), selected, production.state.targets, production.current_order()])
	for id in items.values(): state += "|" + str(int(host.material_runtime.amount(id)))
	for id in inputs: state += "|" + str(int(host.material_runtime.amount(id)))
	if signature == state: return
	signature = state
	order.caption = "Build" if not can_queue else ("Full" if full else ("Queue" if in_stock else "Find"))
	order.face_color = GREEN if can_queue and in_stock else BLUE
	order.disabled = full and can_queue
	order.accessibility_name = order.caption + " " + str(STOCK[items[selected]])
	order.queue_redraw()
	for id in products:
		var b: RaisedButton = products[id]
		b.selected = id == selected
		b.accessibility_name = "%s, %d" % [STOCK[items[id]], int(host.material_runtime.amount(items[id]))]
		b.queue_redraw()
	for n in choices:
		var b: RaisedButton = choices[n]
		b.selected = n == production.target(selected)
		b.face_color = (Color("#dc4a42") if n == 0 else GREEN) if b.selected else BLUE
		b.disabled = not can_queue and n != 0
		b.accessibility_name = "Keep %s %s" % [STOCK[items[selected]], b.caption]
		b.queue_redraw()
	queue_redraw()
	output.queue_redraw()


func _completed(id: String) -> void:
	if not products.has(id) or not is_visible_in_tree() or not get_viewport_rect().intersects(get_global_rect()): return
	if not stage.card.get("preview_only", false) and get_viewport_rect().has_point(get_global_rect().get_center()):
		host._audio_director().play_production_delivery()
	pop_id = id
	pop_age = 0.0
	_refresh()


func _process(delta: float) -> void:
	if not is_visible_in_tree() or not get_global_rect().intersects(get_viewport_rect()): return
	ticker += delta
	pop_age += delta
	if ticker >= 0.2:
		ticker = 0.0
		_refresh()
	var order_id: String = production.current_order()
	if not order_id.is_empty() or not active_id.is_empty() or pop_age < 1.2:
		active_id = order_id
		if is_instance_valid(stage.card.progress): stage.card.progress.set_value(100.0 * production.order_progress())
		output.queue_redraw()


func _text(canvas: Control, line: String, middle: Vector2, pixels: int, tint := Color.WHITE) -> void:
	var font: Font = host.app_bold_font
	var w := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	var base := middle + Vector2(-w, font.get_ascent(pixels) - font.get_descent(pixels)) * 0.5
	canvas.draw_string_outline(font, base.round(), line, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, 14, INK)
	canvas.draw_string(font, base.round(), line, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, tint)


func _icon(canvas: Control, texture: Texture2D, point: Vector2, span: float, angle := 0.0) -> void:
	canvas.draw_set_transform(point, angle)
	canvas.draw_texture_rect(texture, Rect2(-Vector2.ONE * span / 2, Vector2.ONE * span), false)
	canvas.draw_set_transform(Vector2.ZERO)


func _draw() -> void:
	if not is_instance_valid(output) or size.x < 400: return
	var count := "%d/%d" % [production.state.queue.size(), production.rules.waterwheel.queue_capacity]
	_text(self, "Queue " + count, Vector2(size.x - 308, 51), 52)
	draw_style_box(deck, Rect2(7, 442, size.x - 14, size.y - 515))
	draw_line(Vector2(11, 452), Vector2(size.x - 11, 452), Color("#458ccb"), 5)
	_draw_formula()
	_text(self, "Keep " + str(STOCK[items[selected]]), Vector2(180, 805), 52)


func _draw_formula() -> void:
	var formula: Dictionary = production.rules.recipes[selected]
	var mid := Vector2((size.x - 228) * 0.5, 692)
	var at := mid - Vector2(256 if formula.inputs.size() == 2 else 140, 0)
	for id in formula.inputs:
		var cost := int(formula.inputs[id])
		var enough: bool = host.material_runtime.amount(id) >= cost
		_icon(self, stage.tex(id), at, 105)
		_text(self, str(cost), at + Vector2(71, 0), 54, Color.WHITE if enough else Color("#ffb395"))
		at.x += 148
		var last: bool = id == formula.inputs.keys().back()
		if not last:
			_text(self, "+", at - Vector2(25, 0), 50)
			at.x += 43
	var arrow := at + Vector2(9, 0)
	for stroke in [24, 11]:
		var color := Color.WHITE if stroke < 20 else INK
		var tip := arrow + Vector2(24, 0)
		for tail in [arrow - Vector2(30, 0), arrow + Vector2(4, -18), arrow + Vector2(4, 18)]:
			draw_line(tail, tip, color, stroke, true)
			draw_circle(tail, stroke * 0.5, color, true, -1, true)
		draw_circle(tip, stroke * 0.5, color, true, -1, true)
	var result := at + Vector2(122, 0)
	_icon(self, stage.tex(items[selected]), result, 105)
	_text(self, str(int(formula.outputs[items[selected]])), result + Vector2(73, 0), 54)


func _draw_output() -> void:
	for id in products:
		var btn: RaisedButton = products[id]
		var center := btn.get_rect().get_center() + Vector2(0, -24 if not btn.pressed_in else -16)
		var target: int = production.target(id)
		var bob: float = sin(PI * production.order_progress()) if id == active_id else 0.0
		var span := 84.0 if items[id] == "bait" else 100.0
		_icon(output, stage.tex(items[id]), center - Vector2(0, 6 * bob), span + bob * 7)
		var n := int(host.material_runtime.amount(items[id]))
		var count := str(n) if n < 10000 else str(host.material_runtime.amount_text_for_host(items[id], n, host))
		if target > 0 and n < 100: count += "/%d" % target
		_text(output, count, center + Vector2(0, 67), 48, GOLD if target > 0 else Color.WHITE)
	if pop_age < 0.92 and products.has(pop_id):
		var t := clampf(pop_age / 0.92, 0.0, 1.0)
		var end: Vector2 = products[pop_id].get_rect().get_center() - Vector2(0, 29)
		# Keep the flight out of the river-net buttons and its price panel.
		var bend := Vector2(minf(319, end.x), 467)
		var spot := river.wheel_center().lerp(bend, smoothstep(0.0, 0.5, t)).lerp(end, smoothstep(0.5, 1.0, t))
		_icon(output, stage.tex(items[pop_id]), spot, 100 + 28 * sin(t * PI), sin(t * PI) * 0.5)
