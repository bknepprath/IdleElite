extends RefCounted

static func rounded(color: Color, radius: int, border := 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.corner_detail = 16
	style.set_border_width_all(border)
	style.border_color = Color("#140e12")
	return style


var pill := rounded(Color("#622438"), 60, 6)
var track := rounded(Color("#291724"), 15, 4)
var fill := rounded(Color("#ffce46"), 11)


func draw(canvas: Control, font: Font, center: Vector2, remaining: float, duration: float) -> void:
	if remaining <= 0.0 or duration <= 0.0: return
	var width := minf(530.0, canvas.size.x - 24.0)
	var bounds := Rect2(center - Vector2(width * 0.5, 60), Vector2(width, 120))
	canvas.draw_style_box(pill, bounds)
	var text := "Knocked out  %ds" % ceili(remaining)
	var origin := center + Vector2(-font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 52).x * 0.5, 0)
	canvas.draw_string_outline(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 52, 12, Color("#140e12"))
	canvas.draw_string(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 52, Color.WHITE)
	var bar := Rect2(bounds.position + Vector2(52, 74), Vector2(width - 104, 30))
	canvas.draw_style_box(track, bar)
	var level := bar.grow(-4)
	level.size.x *= clampf(remaining / duration, 0.0, 1.0)
	if level.size.x >= 1.0:
		canvas.draw_style_box(fill, level)
