extends Control

# Working river, net controls and preview of the next paid upgrade.
const RaisedButton = preload("res://scripts/ui/raised_icon_button.gd")
const ActivityCardDepth = preload("res://scripts/ui/activity_card_depth.gd")
const Formatting = preload("res://scripts/core/formatting.gd")
const RoundedTextureRect = preload("res://scripts/ui/rounded_texture_rect.gd")
const HOURGLASS := "res://assets/content/ui/event-hourglass-badge.png"
const SURFACE_Y := 334.0
const WHEEL_SIZE := 264.0
const INK := Color("#171615")
const BLUE := Color("#387cc3")
const GREEN := Color("#61b338")
const GOLD := Color("#ffd64c")
const RED := Color("#d54338")
const BAIT := "mix-fishing-bait"

var host: Node
var stage: Control
var production
var net
var select_recipe: Callable
var upgrade: RaisedButton
var toggle: RaisedButton
var recipe := Control.new()
var timer := Control.new()
var last_fill := Vector2i(-1, -1)
var panel := StyleBoxFlat.new()
var track := StyleBoxFlat.new()
var preview := false
var clock := 0.0
var age := 5.0
var catch_items := {}
var ticker := 0.0
var rotating := false
var angle := 0.0
var signature := ""


func setup(parent_stage: Control, choose: Callable) -> void:
	stage = parent_stage
	host = stage.host
	production = host._production_runtime()
	net = production.river_net
	select_recipe = choose
	name = "RiverNet"
	mouse_filter = MOUSE_FILTER_IGNORE
	panel.bg_color = Color("#fff1ce") if not host.dark_mode_enabled else Color("#2a3749")
	panel.border_color = INK
	panel.set_border_width_all(8)
	panel.set_corner_radius_all(31)
	track.bg_color = Color("#193a56")
	track.border_color = INK
	track.set_corner_radius_all(28)
	track.set_border_width_all(6)
	# Retain the recipe and its prices while the paddles turn. The countdown
	# changes independently of the artwork, including while a job is paused.
	for layer in [recipe, timer]:
		layer.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(layer)
		layer.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	recipe.draw.connect(_draw_recipe)
	timer.draw.connect(_draw_timer)
	upgrade = RaisedButton.new()
	upgrade.name = "NetUpgrade"
	upgrade.setup(host, "Build", GREEN, _upgrade, true)
	add_child(upgrade)
	toggle = RaisedButton.new()
	toggle.name = "NetToggle"
	toggle.setup(host, "Start", GREEN, _toggle, true)
	add_child(toggle)
	net.hauled.connect(_hauled)
	net.changed.connect(_refresh)
	_refresh()


func layout_controls() -> void:
	if size.x < 400: return
	var left := size.x - 476
	toggle.visible = net.level > 0
	if net.level == 0:
		upgrade.position = Vector2(left + 52, 315)
		upgrade.size = Vector2(333, 98)
	else:
		toggle.position = Vector2(left, 315)
		toggle.size = Vector2(120 if preview else 171, 98)
		upgrade.position = Vector2(left + toggle.size.x + 12, 315)
		upgrade.size = Vector2(size.x - 42 - upgrade.position.x, 98)
	recipe.queue_redraw()
	timer.visible = not preview and net.level > 0
	timer.queue_redraw()
	queue_redraw()


func _toggle() -> void:
	if preview:
		preview = false
	else:
		net.toggle()
		if net.enabled and (production.target(BAIT) == 0 or not net.has_bait()):
			select_recipe.call(BAIT)
	_refresh()


func _upgrade() -> void:
	if net.next_upgrade().is_empty():
		production.navigate_to_action(production.orchard.SKILL, production.orchard.ACTION)
		return
	if net.level > 0 and not preview:
		preview = true
	else:
		var price: Dictionary = net.next_upgrade().cost
		for material in price:
			if host.material_runtime.amount(material) < price[material]:
				select_recipe.call(production.orchard.MATERIAL_SOURCES[material])
				return
		preview = false
		if not net.upgrade(): return
	_refresh()


func _refresh() -> void:
	var cost: Dictionary = net.next_upgrade().get("cost", {})
	var ready: bool = production.available_inputs(cost)
	var state := str([net.level, net.enabled, preview, ready, net.has_bait(), net.full(), host.dark_mode_enabled])
	for id in ["sand", "softwood", "lens", "wooden-parts", "berries", "honey"]:
		state += "|" + str(int(host.material_runtime.amount(id)))
	state += str([production.target(BAIT), production.current_order(), int(host.material_runtime.amount("bait"))])
	if state == signature: return
	signature = state
	panel.bg_color = Color("#fff1ce") if not host.dark_mode_enabled else Color("#2a3749")
	if preview or net.level == 0:
		upgrade.caption = ("Build" if net.level == 0 else "Upgrade") if ready else "Find"
		upgrade.face_color = GREEN if ready else BLUE
	else:
		upgrade.caption = "Orchard" if cost.is_empty() else "Upgrade"
		upgrade.face_color = BLUE if cost.is_empty() else Color("#e38a29")
	upgrade.accessibility_name = "Orchard" if cost.is_empty() else upgrade.caption + " River Net"
	upgrade.queue_redraw()
	toggle.caption = "" if preview else ("Stop" if net.enabled else "Start")
	toggle.symbol = -1 if preview else -2
	toggle.accessibility_name = "Back" if preview else toggle.caption + " River Net"
	toggle.face_color = RED if preview or net.enabled else GREEN
	toggle.queue_redraw()
	layout_controls()


func _hauled(items: Dictionary) -> void:
	if not _on_screen(): return
	catch_items = items
	age = 0.0
	_refresh()


func _on_screen() -> bool:
	return is_visible_in_tree() and get_global_rect().intersects(get_viewport_rect()) and not stage.card.get("preview_only", false)


func _process(delta: float) -> void:
	if not _on_screen(): return
	ticker += delta
	if ticker >= 0.2:
		ticker = 0.0
		_refresh()
	var fishing := not is_inf(net.next_seconds())
	var working: bool = not production.state.queue.is_empty() or fishing
	if timer.visible and (fishing or rotating):
		var fill := Vector2i(roundi(414.0 * net.progress()), ceili(net.duration() - net.elapsed))
		if fill != last_fill:
			last_fill = fill
			timer.queue_redraw()
	if working or rotating or age < 1.75:
		clock += delta
		# The bottom paddle travels downstream to the right.
		if working: angle = fposmod(angle - delta * (1.64 if not production.state.queue.is_empty() else 0.45), TAU)
		age += delta
		rotating = working
		queue_redraw()


func wheel_center() -> Vector2:
	# Fixed to the foundation, under the mill's window. Only the meadow
	# behind the net grows with a wider desktop column.
	return Vector2(136, 246)


func _text(canvas: Control, line: String, at: Vector2, pixels := 52, tint := Color.WHITE, outline := 13) -> void:
	var font: Font = host.app_bold_font
	var w := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	var base := (at + Vector2(-w, font.get_ascent(pixels) - font.get_descent(pixels)) * 0.5).round()
	if outline > 0: canvas.draw_string_outline(font, base, line, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, outline, INK)
	canvas.draw_string(font, base, line, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, tint)


func _icon(canvas: Control, id: String, at: Vector2, span: float, tilt := 0.0) -> void:
	var texture: Texture2D = stage.tex(id)
	canvas.draw_set_transform(at, tilt)
	canvas.draw_texture_rect(texture, Rect2(-Vector2.ONE * span * 0.5, Vector2.ONE * span), false)
	canvas.draw_set_transform(Vector2.ZERO)


func _draw() -> void:
	if size.x < 400: return
	_scene()


func _scene() -> void:
	var wheel := wheel_center()
	var x := size.x - 587
	var arm := Vector2(x, 135)
	var waiting := is_inf(net.next_seconds())
	var lift := 1.0
	if not waiting:
		lift = maxf(1.0 - smoothstep(0.1, 1.1, net.elapsed), smoothstep(0.0, 1.0, 1.0 - float(net.next_seconds()) / 1.15))
	if age < 1.0: lift = 1.0 - smoothstep(0.2, 1.0, age)
	var basket := Vector2(x, 292 - lift * 61 + (3 * sin(clock * 3.8) if not waiting else 0.0))
	# The bracket bolts onto the timber corner of the mill. With no net
	# purchased the mill is still a complete, working building.
	if net.level > 0:
		var post := Vector2(268 + (size.x - 940) * 0.18, arm.y)
		_beam(post + Vector2(0, 68), arm - Vector2(19, 0), 26)
		_beam(post, arm, 35)
		draw_circle(post, 9, INK, true, -1, true)
		draw_circle(post, 5, Color("#d7e0eb"), true, -1, true)
		var ring := basket - Vector2(0, 63)
		draw_line(arm, ring, INK, 14, true)
		draw_line(arm, ring, Color("#ffbf56"), 6, true)
		draw_circle(arm, 17, INK, true, -1, true)
		draw_circle(arm, 10, GOLD, true, -1, true)
		_icon(self, "river-net", basket, 154)
	var rim: Texture2D = stage.tex("wheel")
	var box := Rect2(-Vector2.ONE * WHEEL_SIZE * 0.5, Vector2.ONE * WHEEL_SIZE)
	draw_set_transform(wheel + Vector2(6, 10), angle)
	draw_texture_rect(rim, box, false, Color(0.10, 0.04, 0.03, 0.35))
	draw_set_transform(wheel, angle)
	draw_texture_rect(rim, box, false)
	draw_set_transform(Vector2.ZERO)
	_axle(wheel)
	_waterline(wheel.x, x, clampf((basket.y + 74.0 - SURFACE_Y) / 20.0, 0.0, 1.0) if net.level > 0 else 0.0)
	if age < 1.75: _delivery(basket)


func _stock_position(index: int) -> Vector2:
	return Vector2(49 + (size.x - 504) * 0.5 * index, 392)


# The illustrated wheel has an off-axis cap. The bearing fixed to the wall
# stays concentric even as the rim and its cast shadow rotate behind it.
func _axle(at: Vector2) -> void:
	draw_circle(at, 33, INK, true, -1, true)
	draw_circle(at, 29, Color("#454458"), true, -1, true)
	draw_circle(at - Vector2(0, 3), 26, Color("#7b8295"), true, -1, true)
	for i in 4:
		var bolt := at + Vector2.UP.rotated(i * PI * 0.5) * 21
		draw_circle(bolt, 4.6, INK, true, -1, true)
		draw_circle(bolt, 2.7, Color("#e1eff7"), true, -1, true)
	draw_circle(at, 15, INK, true, -1, true)
	draw_circle(at, 11, Color("#bc651d"), true, -1, true)
	draw_circle(at - Vector2(1, 2), 9, GOLD, true, -1, true)


func _beam(a: Vector2, b: Vector2, width: float) -> void:
	var shine := (b - a).normalized().orthogonal() * (width * 0.5 - 10)
	for layer in [[width, INK], [width - 10, Color("#84401e")], [width - 19, Color("#bb692a")]]:
		var w: float = layer[0]
		var hue: Color = layer[1]
		draw_line(a, b, hue, w, true)
		draw_circle(a, w * 0.5, hue, true, -1, true)
		draw_circle(b, w * 0.5, hue, true, -1, true)
	draw_line(a + shine, b + shine, Color("#ffbc51"), 4, true)


func _waterline(axle: float, rope: float, immersion: float) -> void:
	# Match the horizontal slices of the mill exactly on both layouts. The
	# water in front of the wheel hides the ends of the paddles and the net.
	var bg: Control = stage.card.bg
	if not is_instance_valid(bg) or bg.texture == null or bg.size.x < 1.0: return
	var texture: Texture2D = bg.texture
	var slice := RoundedTextureRect.SIDE_FRACTION
	var edge := minf(bg.size.y * texture.get_width() / texture.get_height() * slice, bg.size.x * 0.45)
	var water := PackedVector2Array()
	var uv := PackedVector2Array()
	var left := maxf(10, axle - 130)
	var right := rope + 80.0
	for i in 33:
		var x := lerpf(left, right, i / 32.0)
		var y := SURFACE_Y + 3 * sin(x * 0.067 - clock * 3.7) + 2 * sin(x * 0.131 - clock * 4.2)
		water.append(Vector2(x, y))
	water.append(Vector2(right, 388))
	water.append(Vector2(left, 388))
	for p in water:
		var u := p.x / edge * slice if p.x < edge else slice + (p.x - edge) * (1.0 - 2.0 * slice) / (bg.size.x - 2.0 * edge)
		uv.append(Vector2(u, p.y / bg.size.y))
	draw_polygon(water, PackedColorArray([Color.WHITE]), uv, texture)
	_wake(axle, 94.0, 1.0)
	if immersion > 0.01: _wake(rope, 71, immersion)
	if not rotating: return
	# One entry splash and one smaller trailing splash per paddle.
	for i in 2:
		var t := fposmod((2.42 - angle) * 8.0 / TAU + i * 0.66, 1.0)
		var side := -1 if i == 0 else 1
		for j in 3:
			var phase := clampf(t * 1.42 - j * 0.14, 0.0, 1.0)
			var radius := (8 - j * 1.3) * sin(phase * PI)
			if radius < 0.8: continue
			var pos := Vector2(axle + side * (67 + phase * (33 - j * 9)), SURFACE_Y - 7 - (33 - j * 8) * sin(PI * phase))
			draw_circle(pos, radius, Color("#116789"), true, -1, true)
			draw_circle(pos, radius * 0.68, Color("#d9fcff"), true, -1, true)


func _wake(x: float, radius: float, depth: float) -> void:
	var r := radius * sqrt(depth)
	# Work in local pixels, including antialiasing at the ends of the ellipse.
	draw_set_transform(Vector2(x, SURFACE_Y + 5), 0, Vector2(1, 15 * depth / r))
	draw_circle(Vector2.ZERO, r, Color("#0070a8cc"), true, -1, true)
	draw_set_transform(Vector2.ZERO)
	# Taper the edges, and break the downstream curl into glints.
	for i in 3:
		var foam := PackedVector2Array()
		var lower := PackedVector2Array()
		var start: float = [-1.05, -0.57, 0.52][i]
		var finish: float = [1.04, 0.29, 0.99][i]
		for n in 25:
			var u := n / 24.0
			var v := lerpf(start, finish, u)
			var dx := r * v
			var y := SURFACE_Y + (6.0 if i == 0 else 20.0) * (1.0 - v * v)
			y += 2.8 * sin((x + dx) * 0.067 - clock * 3.7 + i) + 1.6 * sin((x + dx) * 0.131 - clock * 4.2)
			var width := (5.0 if i == 0 else 2.5) * depth * pow(maxf(0.0, sin(u * PI)), 0.46)
			foam.append(Vector2(x + dx, y - width))
			if n > 0 and n < 24: lower.append(Vector2(x + dx, y + width))
		lower.reverse()
		foam.append_array(lower)
		draw_colored_polygon(foam, Color("#ecffff") if i == 0 else Color("#72ecff"))


func _delivery(start: Vector2) -> void:
	for i in 2:
		var id: String = ["sand", "softwood"][i]
		if not catch_items.has(id): continue
		var t := clampf((age - i * 0.13) / 1.5, 0.0, 1.0)
		if t <= 0.0 or t >= 1.0: continue
		var dest := _stock_position(i)
		var mid := Vector2(dest.x + 26, 236)
		var at := start.lerp(mid, smoothstep(0.0, 0.29, t)).lerp(dest, smoothstep(0.69, 1.0, t))
		at.y -= 47.0 * sin(PI * t)
		_icon(self, id, at, 113, 0.22 * sin(TAU * t))
		if t > 0.16 and t < 0.88: _text(self, "+%d" % int(catch_items[id]), at + Vector2(76, -7), 58, GOLD)


func _draw_recipe() -> void:
	if size.x < 400: return
	if net.level == 0 or preview:
		var next: Dictionary = net.next_upgrade()
		var left := size.x - 498
		var clock_icon: Texture2D = host.visual_texture_cache._texture_or_visual_fallback(HOURGLASS)
		recipe.draw_texture_rect(clock_icon, Rect2(left * 0.12 - 45, 349, 90, 90), false)
		_text(recipe, Formatting.countdown(int(next.seconds)), Vector2(left * 0.31, 394))
		_text(recipe, "Max %d" % int(next.limit), Vector2(left * 0.71, 394))
	else:
		for i in 2:
			var item: String = ["sand", "softwood"][i]
			var center := _stock_position(i)
			_icon(recipe, item, center, 85)
			var count := int(host.material_runtime.amount(item))
			var limit := int(net.spec().limit)
			var stock := "%d/%d" % [count, limit] if count <= limit else str(host.material_runtime.amount_text_for_host(item, count, host))
			_text(recipe, stock, center + Vector2(97, 0), 48)
	var x := size.x - 498
	var c := x + 237
	var ink := Color.WHITE if host.dark_mode_enabled else INK
	var buying: bool = preview or net.level == 0
	var spec: Dictionary = net.next_upgrade() if buying else net.spec()
	recipe.draw_style_box(panel, Rect2(x, 96, 474, 334))
	_icon(recipe, "river-net", Vector2(x + 64, 139), 67)
	_text(recipe, "River Net %d" % (net.level + int(buying)), Vector2(c + 39, 141), 60, ink, 0)
	_icon(recipe, "bait", Vector2(x + 55, 211), 68)
	_text(recipe, str(int(net.rules.input.bait)), Vector2(x + 109, 211), 48, ink, 0)
	var head := Vector2(x + 175, 211)
	for a in [Vector2(-39, 0), Vector2(-17, 16), Vector2(-17, -16)]:
		recipe.draw_line(head + a, head, ink, 10, true)
		recipe.draw_circle(head + a, 5, ink, true, -1, true)
	recipe.draw_circle(head, 5, ink, true, -1, true)
	_icon(recipe, "sand", Vector2(x + 234, 211), 92)
	_text(recipe, str(int(spec.catch.sand)), Vector2(x + 290, 211), 48, ink, 0)
	_text(recipe, "+", Vector2(x + 331, 211), 49, ink, 0)
	_icon(recipe, "softwood", Vector2(x + 384, 211), 78)
	_text(recipe, str(int(spec.catch.softwood)), Vector2(x + 438, 211), 48, ink, 0)
	if buying:
		for i in 2:
			var id: String = ["wooden-parts", "lens"][i]
			var at := Vector2(x + 66 + i * 225, 279)
			var cost := int(spec.cost[id])
			var available := mini(int(host.material_runtime.amount(id)), cost)
			_icon(recipe, id, at, 79)
			_text(recipe, "%d/%d" % [available, cost], at + Vector2(104, 0), 48, ink, 0)


func _draw_timer() -> void:
	if size.x < 400 or net.level == 0 or preview: return
	var x := size.x - 498
	var spec: Dictionary = net.spec()
	var bar := Rect2(x + 24, 246, 426, 62)
	timer.draw_style_box(track, bar)
	var part := bar.grow(-6)
	if net.progress() > 0:
		ActivityCardDepth.draw_rounded_rect_scanlines(timer, part, part.position.x,
			part.position.x + part.size.x * net.progress(), Color("#1aa8ed"), 22, int(part.size.y))
	var label := Formatting.countdown(ceili(net.duration() - net.elapsed))
	if not net.enabled: label = Formatting.countdown(int(spec.seconds)) + " per haul"
	elif net.full(): label = "Full"
	elif not net.has_bait():
		label = "Needs hooks"
		if host.material_runtime.amount("bait") >= net.rules.input.bait:
			label = "For Fishing"
		elif production.target(BAIT) > 0:
			if production.current_order() == BAIT: label = "Making hooks"
			elif host.material_runtime.amount("berries") < 1: label = "Needs berries"
			elif host.material_runtime.amount("honey") < 1: label = "Needs honey"
	_text(timer, label, bar.get_center(), 52)
