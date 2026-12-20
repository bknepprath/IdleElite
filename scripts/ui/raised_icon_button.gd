extends Button

const INK := Color("#171615")
var face_color: Color
var caption := ""
var picture: Texture2D
var detail := ""
var detail_picture: Texture2D
var glyph_color := Color.WHITE
var font: Font
var font_size := 52
var pressed_in := false
var selected := false
var marked := false
var sparkles := 0
var inset_marker := false
var worn := false
var locked := false
var symbol := -2
var tile := false
var layer := StyleBoxFlat.new()
var backing := StyleBoxFlat.new()

func setup(game, title: String, tint: Color, callback: Callable, activity := false) -> void:
	font = game.app_bold_font if game.app_bold_font != null else get_theme_default_font()
	face_color = tint
	caption = title
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	begin_bulk_theme_override()
	for style_name in ["normal", "pressed", "hover", "focus", "disabled", "hover_pressed"]:
		add_theme_stylebox_override(style_name, game.empty_style_cache)
	end_bulk_theme_override()
	for style in [layer, backing]:
		style.set_corner_radius_all(24)
		style.set_border_width_all(7)
		style.border_color = INK
	button_down.connect(_depress.bind(true))
	button_up.connect(_depress.bind(false))
	if activity: add_to_group("production_controls")
	pressed.connect(func():
		if disabled: return
		if activity:
			if not get_meta("production_valid_tap", false): return
			remove_meta("production_valid_tap")
			game._audio_director().play_production_tap()
		callback.call()
	)

func _depress(down: bool) -> void:
	pressed_in = down
	queue_redraw()

func _draw() -> void:
	if size.x < 1 or size.y < 1 or font == null: return
	var depth := 13.0 if size.y > 110 else 10.0
	var tint := face_color.lerp(Color("#98948c"), 0.56) if disabled else face_color
	backing.bg_color = tint.darkened(0.44)
	layer.bg_color = tint.darkened(0.12) if pressed_in else tint
	layer.border_color = Color("#ffe75d") if selected else INK
	draw_style_box(backing,Rect2(Vector2.ZERO,size))
	var offset := 8.0 if pressed_in else 0.0
	var rect := Rect2(Vector2(0,offset),size-Vector2(0,depth))
	draw_style_box(layer,rect.grow(-6) if selected else rect)
	var mid := rect.get_center()
	if not detail.is_empty():
		var title_center := Vector2(mid.x, mid.y - 33)
		var detail_center := Vector2(mid.x, mid.y + 33)
		_line(caption, title_center, picture, font_size, 70)
		_line(detail, detail_center, detail_picture, 48, 58)
	elif picture or not caption.is_empty():
		var extent := minf(rect.size.y,rect.size.x) - (26.0 if tile else 16.0)
		_line(caption, mid - Vector2(27,0) if symbol == 2 else mid, picture, font_size, extent)
	if symbol != -2: _draw_symbol(symbol)
	if sparkles > 0:
		var center := rect.position + Vector2(44,44)
		_sparkle(center, 27.0, Color("#ffed53") if sparkles == 1 else Color("#6ff9fc"))
		if sparkles == 2: _sparkle(center + Vector2(41,-10), 17.0, Color.WHITE)
	if worn:
		var check := rect.end - Vector2(46,46)
		draw_circle(check, 31, INK, true, -1, true)
		draw_circle(check, 25, Color("#60b539"), true, -1, true)
		_stroke(check + Vector2(-13,-1), check + Vector2(-4,9), Color.WHITE, 9)
		_stroke(check + Vector2(-4,9), check + Vector2(14,-11), Color.WHITE, 9)
	elif locked:
		var center := rect.end - Vector2(44,44)
		draw_arc(center + Vector2(0,-6), 13, PI, TAU, 18, INK, 9, true)
		draw_rect(Rect2(center - Vector2(23,9), Vector2(46,34)), INK)
		draw_rect(Rect2(center - Vector2(17,3), Vector2(34,22)), Color("#ffd04a"))
		draw_circle(center + Vector2(0,7), 6, INK, true, -1, true)
	if marked:
		var dot := rect.position + Vector2(rect.size.x - 12, 11)
		if inset_marker: dot = rect.position + Vector2(rect.size.x - 40, 40)
		draw_circle(dot,23,INK)
		draw_circle(dot,17,Color("#ffd43a"))

func _sparkle(center: Vector2, reach: float, tint: Color) -> void:
	var rays := PackedVector2Array()
	for i in 8:
		var radius := reach * (0.88 if i % 2 == 0 else 0.30)
		rays.append(center + Vector2.from_angle(i * PI / 4.0) * radius)
	draw_colored_polygon(rays, tint)
	rays.append(rays[0])
	draw_polyline(rays, INK, 4.0, true)
	draw_circle(center, reach * 0.20, Color.WHITE, true, -1, true)

func _line(title: String, mid: Vector2, icon: Texture2D, pixels: int, extent: float) -> void:
	var width := font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x
	var gap := 7.0 if width > 0 else 0.0
	if icon:
		var x := mid.x - (extent + gap + width) * 0.5
		draw_texture_rect(icon,Rect2(x,mid.y - extent * 0.5,extent,extent),false,glyph_color)
		mid.x += (extent + gap) * 0.5
	if title.is_empty(): return
	var baseline := mid + Vector2(-width * 0.5,(font.get_ascent(pixels) - font.get_descent(pixels)) * 0.5)
	draw_string_outline(font,baseline,title,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,14,INK)
	draw_string(font,baseline,title,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,Color.WHITE)

func _draw_symbol(direction: int) -> void:
	var center := size * 0.5 + Vector2(0, 3 if pressed_in else -5)
	for width in [26,14]:
		var ink := INK if width > 14 else Color.WHITE
		if direction == 2:
			var at := Vector2(size.x - 52, center.y)
			for d in [-1,1]:
				_stroke(at + Vector2(-14, d * 7), at + Vector2(0, d * 21), ink, width - 4)
				_stroke(at + Vector2(0, d * 21), at + Vector2(14, d * 7), ink, width - 4)
		elif direction == 0:
			for d in [-1,1]:
				_stroke(center+Vector2(-15,-15*d),center+Vector2(15,15*d),ink,width)
		else:
			for d in [-1,1]:
				_stroke(center+Vector2(-9*direction,18*d),center+Vector2(10*direction,0),ink,width)

func _stroke(a: Vector2, b: Vector2, ink: Color, width: int) -> void:
	draw_line(a,b,ink,width,true)
	draw_circle(a,width*0.5,ink,true,-1,true)
	draw_circle(b,width*0.5,ink,true,-1,true)
