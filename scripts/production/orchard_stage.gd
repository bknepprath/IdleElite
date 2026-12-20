extends Control

const RaisedButton := preload("res://scripts/ui/raised_icon_button.gd")
const INK := Color("#171615")
const TITLES := ["Basket", "Hive", "Picker"]
const KEYS := ["basket", "hive", "picker"]
const TINTS := [Color("#df7b2b"), Color("#f8b821"), Color("#d7473c")]
const FIELD := "res://assets/content/woodcutting/orchard/orchard.png"
const BUILD_ICON := "res://assets/content/icons/skill-symbols/build.png"
const MATERIALS := ["berries", "honey", "wooden-parts", "empty-bottle", "lens"]
const FIRST_Y := 319.0
const ROW_STEP := 76.0
const BUTTON_Y := 610.0
const CART_Y := 539.0
const BUTTON_H := 161.0
const SECONDS_PER_STEP := 0.049
const FLIGHT := 0.38
const POP := 0.16

var host
var orchard
var regular_layout := true
var icons := []
var materials := {}
var buttons: Array[RaisedButton] = []
var field_frame := StyleBoxFlat.new()
var confirm: RaisedButton
var back: RaisedButton
var choice := ""
var elapsed := 0.0
var harvest_age := 10.0
var last_row := -1
var first_pick := 0
var pick_count := 0
var berries := 0
var honey := 0
var machine := false
var levels_signature := ""
var spark := ""
var spark_age := 2.0
var polling := 0.0
var animating := false
var rows := 4
var columns := 8

static func texture_paths(owner) -> Array:
	var paths := [FIELD, BUILD_ICON, preload("res://scripts/ui/wisdom_panel.gd").BOOK_ICON]
	for id in MATERIALS:
		paths.append(owner.material_runtime.icon_path(id))
	return paths

static func attach(owner, record: Dictionary) -> void:
	var stage = load("res://scripts/production/orchard_stage.gd").new()
	stage.host = owner
	stage.orchard = owner._production_runtime().orchard
	stage.name = "OrchardStage"
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.z_index = 225
	record.pop.add_child(stage)
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	record["production_stage"] = stage
	stage.setup()

func setup() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	rows = int(orchard.rules.rows)
	columns = int(orchard.rules.bushes_per_row)
	materials["build"] = host.visual_texture_cache._texture_or_visual_fallback(BUILD_ICON)
	var source: Texture2D = host.visual_texture_cache._texture_or_visual_fallback(FIELD)
	var side := source.get_width() / 3
	for i in range(9):
		var icon := AtlasTexture.new()
		icon.atlas = source
		icon.region = Rect2(i % 3 * side, i / 3 * side, side, side)
		icon.filter_clip = true
		icons.append(icon)
	for id in MATERIALS:
		materials[id] = host.visual_texture_cache._texture_or_visual_fallback(host.material_runtime.icon_path(id))
	for i in range(3):
		var b := _button(TITLES[i], TINTS[i], _select.bind(KEYS[i]))
		b.name = TITLES[i]
		b.picture = icons[6+i]
		b.font_size = 48
		buttons.append(b)
	confirm = _button("Build",Color("#63b336"),_confirm)
	confirm.name = "BuildOrchardUpgrade"
	back = _button("",Color("#d6453c"),_select.bind(""))
	back.name = "Back"
	back.symbol = -1
	back.visible = false
	confirm.visible = false
	field_frame.bg_color = Color("#fff5df")
	field_frame.set_corner_radius_all(25)
	field_frame.set_border_width_all(8)
	field_frame.border_color = INK
	resized.connect(_layout)
	orchard.harvested.connect(_harvested)
	orchard.improved.connect(_improved)
	_layout()
	_refresh()

func _button(title: String, tint: Color, callback: Callable) -> RaisedButton:
	var b := RaisedButton.new()
	b.setup(host,title,tint,callback,true)
	add_child(b)
	return b

func _layout() -> void:
	if not is_instance_valid(confirm) or size.x < 100.0: return
	var w := (size.x - 86.0) / 3.0
	for i in range(3):
		buttons[i].position = Vector2(30.0 + (w + 13.0) * i, BUTTON_Y)
		buttons[i].size = Vector2(w,BUTTON_H)
	back.position = Vector2(46,BUTTON_Y+22)
	back.size = Vector2(98,115)
	confirm.position = Vector2(size.x-255,BUTTON_Y+22)
	confirm.size = Vector2(208,115)
	queue_redraw()

func _select(key: String) -> void:
	if not key.is_empty() and not orchard.accessible(): return
	if key == "picker" and orchard.upgrades.has(key):
		orchard.toggle()
		return
	if not key.is_empty() and orchard.cost(key).is_empty(): return
	choice = key
	levels_signature = ""
	_refresh()

func _confirm() -> void:
	if choice.is_empty(): return
	var price: Dictionary = orchard.cost(choice)
	if price.is_empty(): return
	var wheel: bool = orchard.requires_wheel(choice)
	var production = host._production_runtime()
	if wheel or not production.available_inputs(price):
		var action: String = "repair-waterwheel" if wheel else orchard.MATERIAL_SOURCES[price.keys()[0]]
		_select("")
		production.navigate_to_action("build",action)
		return
	orchard.upgrade(choice)

func _improved(key: String) -> void:
	spark = key
	spark_age = 0.0
	_select("")

func _refresh() -> void:
	var ready: bool = orchard.accessible()
	var available: bool = host._production_runtime().available_inputs(orchard.cost(choice))
	var signature := str([ready,choice,orchard.upgrades,orchard.enabled,orchard.full(),orchard.requires_wheel("picker"),available])
	if signature == levels_signature: return
	levels_signature = signature
	for i in range(3):
		var b := buttons[i]
		b.visible = choice.is_empty() and ready
		var key: String = KEYS[i]
		var price: Dictionary = orchard.cost(key)
		b.detail_picture = null
		b.face_color = TINTS[i]
		if not price.is_empty():
			var mat: String = price.keys()[0]
			b.detail_picture = materials[mat]
			b.detail = str(int(price[mat]))
		elif key == "picker":
			b.detail = ("Full" if orchard.full() else "On") if orchard.enabled else "Off"
			b.face_color = Color("#57ac36") if orchard.enabled else TINTS[i]
		else:
			b.detail_picture = materials.berries if i == 0 else materials.honey
			b.detail = "×%d" % orchard.pick_width() if i == 0 else "+%d" % int(orchard.upgrades.hive)
		b.disabled = price.is_empty() and key != "picker"
		b.queue_redraw()
	back.visible = not choice.is_empty() and ready
	confirm.visible = back.visible
	if confirm.visible:
		var missing: bool = not available or orchard.requires_wheel(choice)
		confirm.caption = "Find" if missing else "Build"
		confirm.face_color = Color("#408ae5") if missing else Color("#61b537")
		confirm.queue_redraw()
	queue_redraw()

func _harvested(index: int, amount: int, jars: int, automatic: bool, first: int, count: int) -> void:
	if not is_visible_in_tree(): return
	last_row = index
	first_pick = first
	pick_count = count
	machine = automatic
	berries = amount
	honey = jars
	harvest_age = 0.0
	queue_redraw()

func _process(delta: float) -> void:
	if not is_visible_in_tree(): return
	polling += delta
	elapsed += delta
	harvest_age += delta
	spark_age += delta
	if polling >= 0.25:
		polling = 0.0
		_refresh()
	var active: bool = harvest_age < 1.8 or spark_age < 1.2 or orchard.pruning() or (orchard.enabled and not orchard.full())
	if active or animating: queue_redraw()
	animating = active

func _bush(index: int, column: int) -> Vector2:
	return Vector2(83.0 + column * (size.x - 306.0) / (columns-1) + 9.0 * (index % 2), FIRST_Y + index * ROW_STEP)

func _order(index: int, column: int) -> int:
	return column if index % 2 == 0 else columns - 1 - column

func _stamp(icon: Texture2D, at: Vector2, side: float, angle := 0.0) -> void:
	if side <= 0.0 or not icon: return
	var box := Vector2.ONE * side
	draw_set_transform(at,angle,Vector2.ONE)
	draw_texture_rect(icon, Rect2(-box * 0.5,box),false)
	draw_set_transform(Vector2.ZERO,0,Vector2.ONE)

func _shadow(at: Vector2, radius: float) -> void:
	draw_set_transform(at,0.0, Vector2(1,0.24))
	draw_circle(Vector2.ZERO,radius,Color(0.10,0.18,0.04,0.29),true,-1,true)
	draw_set_transform(Vector2.ZERO,0.0,Vector2.ONE)

func _label(title: String, at: Vector2, pixels: int, color: Color, outline := 13) -> void:
	var font: Font = host.app_bold_font
	var width := font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x
	var baseline := at + Vector2(-width,(font.get_ascent(pixels)-font.get_descent(pixels)))*0.5
	if outline > 0: draw_string_outline(font,baseline,title,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,outline,INK)
	draw_string(font,baseline,title,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,color)

func _draw() -> void:
	if icons.size() < 9 or size.x < 320: return
	var basket := Vector2(size.x-106,421)
	var moving: bool = orchard.pruning() or (orchard.enabled and not orchard.full())
	var next_end: int = orchard.picked + orchard.next_count()
	var completed := last_row == rows - 1 and first_pick + pick_count == columns
	for r in range(rows):
		for c in range(columns):
			var at := _bush(r,c)
			var order := _order(r,c)
			var in_pick := last_row == r and order >= first_pick and order < first_pick + pick_count
			var t := harvest_age - SECONDS_PER_STEP * (order - first_pick)
			var picked: bool = r < orchard.row or (r == orchard.row and order < orchard.picked)
			if in_pick and t < 0.0: picked = false
			var grow := 1.0
			if completed:
				var age := harvest_age - 0.77 - 0.077*r - 0.028*c
				if age < 0.0: picked = not in_pick or t >= 0.0
				else: grow = clampf(age / POP,0.0,1.0)
			var rise := 0.0
			if moving and r == orchard.row and order >= orchard.picked and order < next_end and not picked:
				rise = 4.5 * sin(elapsed * 4.8 - c * 0.56)
			if grow < 1.0: rise -= 15.0 * sin(grow * PI)
			if in_pick and t < 0.0 and t > -0.1: rise -= 10.0*sin(-t*PI/0.1)
			_shadow(at+Vector2(0,37),32 if picked else 45)
			if picked:
				_stamp(icons[2],at+Vector2(0,7),95.0)
			else:
				var ripe := 1 if r == rows-1 else 0
				_stamp(icons[ripe],at+Vector2(0,rise),96.0,0.038*sin(c*2.54+r))
	var since_arrival := harvest_age - FLIGHT
	var duration := 0.16 + (pick_count - 1) * SECONDS_PER_STEP
	var bounce := 0.0
	if berries > 0 and since_arrival >= 0.0 and since_arrival < duration:
		bounce = 7.0 * sin(since_arrival * 39.0) * (1.0 - smoothstep(duration - 0.12, duration, since_arrival))
	var top := basket + Vector2(0,bounce)
	_shadow(basket+Vector2(0,57),62)
	_stamp(icons[6],top,145)
	var layers: int = orchard.row + int(orchard.picked > 0)
	if last_row >= 0 and harvest_age < FLIGHT: layers = last_row + int(first_pick > 0)
	for i in range(mini(layers, 3)):
		_stamp(icons[3],top+Vector2((i%2-0.5)*43 if i < 2 else 0,-34 if i<2 else -57),61)
	if orchard.upgrades.has("hive"):
		var hive := Vector2(size.x-105,317)
		_shadow(hive+Vector2(0,42),45)
		_stamp(icons[7],hive,104)
	if orchard.upgrades.has("picker"):
		var cart := Vector2(size.x-110,CART_Y)
		if machine and harvest_age < 0.91:
			var step := clampf(harvest_age / SECONDS_PER_STEP, 0.0, pick_count - 1)
			var start := _bush(last_row, _order(last_row, first_pick))
			var finish := _bush(last_row, _order(last_row, first_pick + pick_count - 1))
			var lane := start.lerp(finish, step / maxi(pick_count - 1, 1))
			var release := 0.12 + SECONDS_PER_STEP * (pick_count - 1)
			cart = lane.lerp(cart,smoothstep(release,release+0.42,harvest_age))
		if orchard.enabled and not orchard.pruning():
			var progress: float = orchard.elapsed / orchard.rules.passive_seconds
			if not orchard.full():
				draw_arc(Vector2(size.x-110,CART_Y),64,-PI/2,TAU*progress-PI/2,50,INK,19,true)
				draw_arc(Vector2(size.x-110,CART_Y),64,-PI/2,TAU*progress-PI/2,50,Color("#ffe451"),10,true)
		_shadow(cart+Vector2(0,46),46)
		_stamp(icons[8],cart,99)
	if last_row >= 0 and harvest_age < 1.64: _draw_harvest(top)
	if confirm.visible: _draw_purchase()
	if spark_age < 0.52:
		var anchor := buttons[KEYS.find(spark)].get_rect().get_center()
		for i in range(7):
			var dir := Vector2.from_angle(-PI+0.24+i*0.44)
			var point := anchor+dir*(80.0 + 107*spark_age)
			_flash(point,1-spark_age/0.52)

func _flash(at: Vector2, amount: float) -> void:
	# Skip the subpixel tips of the flash before the polygon collapses.
	if amount < 0.04: return
	var p := Vector2(18,0)*amount
	var q := Vector2(0,20)*amount
	var color := Color("#ffeb57")
	draw_colored_polygon(PackedVector2Array([at-p,at-q*0.27,at+p,at+q*0.27]),color)
	draw_colored_polygon(PackedVector2Array([at-q,at-p*0.27,at+q,at+p*0.27]),color)

func _draw_harvest(basket: Vector2) -> void:
	var golden := last_row == rows - 1
	for i in range(pick_count):
		var c := _order(last_row, first_pick + i)
		var t := (harvest_age - SECONDS_PER_STEP * i) / FLIGHT
		if t < 0.0 or t > 1.0: continue
		var start := _bush(last_row,c)
		if berries == 0:
			# On a hive-only run, send pollen to the hive without showing a berry reward.
			var pollen := start.lerp(Vector2(size.x-105,317),t*t)
			pollen.y -= 60.0*sin(PI*t)
			_flash(pollen, sin(PI*t))
			continue
		var point := start.lerp(basket-Vector2(0,40), t*t)
		point.y -= (25.0 + last_row * 17.0 + 3.0*(c%3))*sin(t*PI)
		for side in [-1,1]:
			var seed_pos := start + Vector2(side*(27+c%4*8)*t, -31.0*sin(t*PI)+16*t)
			_stamp(icons[5],seed_pos,34.0*(1.0-t),t*side*5.0)
		_stamp(icons[4 if golden else 3],point,61.0+14.0*sin(t*PI),sin(PI*t)*0.35)
		if golden: _flash(point+Vector2(-26,12),sin(PI*t))
	if harvest_age > 0.57 and harvest_age < 1.54:
		var fade := 1.0 - smoothstep(1.28,1.54,harvest_age)
		var at := basket+Vector2(0,-27.0-32.0*(harvest_age-0.57))
		var fill := Color("#ffeb57") if golden else Color.WHITE
		var lift := 16.0*sin(clampf((harvest_age-0.57)/0.25,0.0,1.0)*PI)
		if fade > 0.0:
			draw_set_transform(at+Vector2(0,-lift),0,Vector2.ONE*fade)
			if berries > 0: _label("+%d" % berries,Vector2.ZERO,60,fill,17)
			if honey > 0: _label("+%d" % honey,Vector2(0,-101),52,Color("#ffea5c"))
			draw_set_transform(Vector2.ZERO,0,Vector2.ONE)

func _draw_purchase() -> void:
	var price: Dictionary = orchard.cost(choice)
	if price.is_empty(): return
	var id: String = price.keys()[0]
	draw_style_box(field_frame,Rect2(30,BUTTON_Y,size.x-60,BUTTON_H))
	var center := Vector2((145+size.x-255)*0.5,BUTTON_Y+45)
	var detail := "%d berries per pick" % orchard.pick_width(true)
	if choice == "hive": detail = "%d honey per field" % (int(orchard.upgrades.get("hive", 0)) + 1)
	if choice == "picker": detail = "Auto-pick every %ds" % int(orchard.rules.passive_seconds)
	_label(detail,center,48,INK,0)
	var needs_wheel: bool = orchard.requires_wheel(choice)
	var source_id: String = "repair-waterwheel" if needs_wheel else orchard.MATERIAL_SOURCES[id]
	var unlock := int(host._action_data("build", source_id).get("unlock",1))
	if needs_wheel:
		_stamp(materials.build,center+Vector2(-199,64),58)
		_label("Lv %d Waterwheel" % unlock,center+Vector2(33,64),48,INK,0)
	else:
		var owned := mini(int(host.material_runtime.amount(id)),int(price[id]))
		var shift := -108 if owned < int(price[id]) else 0
		_stamp(materials[id],center+Vector2(-96+shift,64),64)
		_label("%d / %d" % [owned, int(price[id])],center+Vector2(41+shift,64),48,INK,0)
		if shift:
			_stamp(materials.build,center+Vector2(75,64),58)
			_label("Lv %d" % unlock,center+Vector2(170,64),48,INK,0)
