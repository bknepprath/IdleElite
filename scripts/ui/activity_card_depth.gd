extends Control

const DEFAULT_RADIUS := 33.0
enum Outline { BORDER, BACK_PLATE }
const OUTLINE_ARC_SEGMENTS := 20

var depth_offset := Vector2(18.0, 20.0)
var face_offset := Vector2.ZERO
var radius := DEFAULT_RADIUS
var back_color := Color("#a45f25")
var lip_color := Color("#171615")
var segment_theme_colors: Array[Color] = []
var draw_lip_lines := true
var draw_back_plate_bottom_outline := false
var bottom_shape := "round"
var wide_u_bottom_rise := 29.0
var wide_u_shoulder_ratio := 0.285

static func clamp_face_offset(next_offset: Vector2, max_depth_offset: Vector2) -> Vector2:
	return Vector2(
		clampf(next_offset.x, 0.0, maxf(0.0, max_depth_offset.x)),
		clampf(next_offset.y, 0.0, maxf(0.0, max_depth_offset.y))
	)

static func normalized_color_array(colors: Array) -> Array[Color]:
	var normalized: Array[Color] = []
	for raw_color in colors:
		if raw_color is Color:
			normalized.append(raw_color as Color)
	return normalized

static func color_arrays_equal(current: Array[Color], next: Array[Color]) -> bool:
	if current.size() != next.size(): return false
	for index in range(current.size()):
		if not (current[index] as Color).is_equal_approx(next[index] as Color): return false
	return true

func set_face_offset(next_offset: Vector2) -> void:
	var clamped_offset := clamp_face_offset(next_offset, depth_offset)
	if face_offset.is_equal_approx(clamped_offset): return
	face_offset = clamped_offset
	queue_redraw()

func set_segment_theme_colors(next_colors: Array) -> void:
	var normalized := normalized_color_array(next_colors)
	if color_arrays_equal(segment_theme_colors, normalized): return
	segment_theme_colors = normalized
	queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()

func _draw() -> void:
	if size.x <= depth_offset.x + 2.0 or size.y <= depth_offset.y + 2.0: return
	var face_size := Vector2(size.x - depth_offset.x, size.y - depth_offset.y)
	var front := Vector2(
		clampf(face_offset.x, 0.0, depth_offset.x),
		clampf(face_offset.y, 0.0, depth_offset.y)
	)
	var back := depth_offset
	if not draw_lip_lines:
		_draw_clean_prism_faces(face_size, front, back)
		return
	_draw_fast_back_plate(face_size, back)
	if bottom_shape == "wide_u":
		_draw_wide_u_back_outline(Rect2(back, face_size), lip_color, 6.0)
		return
	_draw_depth_corner_connectors(face_size, front, back)
	_draw_rounded_rect_outline(Rect2(back, face_size), lip_color, 6.0, draw_back_plate_bottom_outline)

func _draw_clean_prism_faces(face_size: Vector2, front: Vector2, back: Vector2) -> void:
	var travel := back - front
	if travel.length_squared() <= 0.25: return
	var lift := travel.y
	if segment_theme_colors.size() > 1:
		_draw_fast_segmented_back_plate(Rect2(Vector2(back.x, back.y - lift), face_size))
		return
	var body_style := StyleBoxFlat.new()
	body_style.bg_color = back_color
	body_style.set_border_width_all(0)
	body_style.set_corner_radius_all(int(round(radius)))
	body_style.anti_aliasing = true
	body_style.anti_aliasing_size = 1.5
	draw_style_box(body_style, Rect2(Vector2(back.x, back.y - lift), face_size))

func _draw_depth_corner_connectors(face_size: Vector2, front: Vector2, back: Vector2) -> void:
	var width := 5.0
	var points := _depth_corner_connector_points(face_size, front, back, width)
	if points.size() != 4: return
	var travel := back - front
	var direction := travel.normalized() if travel.length_squared() > 0.01 else Vector2.ZERO
	points[0] -= direction * 2.0
	points[1] += direction * 2.0
	points[2] -= direction * 2.0
	points[3] += direction * 2.0
	draw_line(points[0], points[1], lip_color, width, true)
	draw_line(points[2], points[3], lip_color, width, true)
	var cap_radius := width * 0.46
	for point in points:
		draw_circle(point, cap_radius, lip_color)

func _depth_corner_connector_points(face_size: Vector2, front: Vector2, back: Vector2, width: float) -> PackedVector2Array:
	if face_size.x <= width or face_size.y <= width: return PackedVector2Array()
	var half := width * 0.5
	var r := maxf(0.0, minf(radius, minf(face_size.x, face_size.y) * 0.5 - half))
	var diagonal := sqrt(0.5)
	var top_right_offset := Vector2(diagonal, -diagonal) * r
	var top_right_center := Vector2(face_size.x - half - r, half + r)
	var bottom_left_center := Vector2(half + r, face_size.y - half - r)
	return PackedVector2Array([
		front + top_right_center + top_right_offset,
		back + top_right_center + top_right_offset,
		front + bottom_left_center - top_right_offset,
		back + bottom_left_center - top_right_offset,
	])

func _draw_fast_back_plate(face_size: Vector2, back: Vector2) -> void:
	var rect := Rect2(back, face_size)
	if bottom_shape == "wide_u":
		_draw_wide_u_back_plate(rect)
		return
	if segment_theme_colors.size() > 1:
		_draw_fast_segmented_back_plate(rect)
		return
	_draw_fast_round_rect(rect, back_color, radius)

func _draw_wide_u_back_plate(rect: Rect2) -> void:
	var points := _wide_u_back_outline_points(rect, 0.0)
	if points.size() < 4: return
	points.resize(points.size() - 1)
	draw_colored_polygon(points, back_color)

func _draw_fast_segmented_back_plate(rect: Rect2) -> void:
	var count := segment_theme_colors.size()
	if count <= 1:
		_draw_fast_round_rect(rect, back_color, radius)
		return
	_draw_fast_round_rect(rect, _segment_depth_back_color(segment_theme_colors[0] as Color), radius)
	var segment_width := rect.size.x / float(count)
	var front_left := rect.position.x - maxf(0.0, depth_offset.x)
	for index in range(1, count):
		var color := _segment_depth_back_color(segment_theme_colors[index] as Color)
		var start_x := front_left + segment_width * float(index)
		var finish_x := front_left + segment_width * float(index + 1)
		if index == count - 1:
			finish_x = rect.end.x
		_draw_depth_scanlines(rect, start_x, finish_x, color, radius, depth_offset)

static func rounded_rect_row_inset(rect: Rect2, y: float, r: float, round_top := true) -> float:
	if r <= 0.0: return 0.0
	var dy := 0.0
	if round_top and y < rect.position.y + r:
		dy = y - (rect.position.y + r)
	elif y > rect.end.y - r:
		dy = y - (rect.end.y - r)
	else:
		return 0.0
	return r - sqrt(maxf(0.0, r * r - dy * dy))

static func draw_rounded_rect_scanlines(
		canvas: CanvasItem, full_rect: Rect2, start_x: float, finish_x: float,
		color: Color, r: float, row_count: int, round_top := true,
		depth_slant_offset := Vector2.ZERO, wide_u_trim_ratio := 0.0
) -> void:
	var row_height := full_rect.size.y / float(row_count)
	var depth_slant := maxf(0.0, depth_slant_offset.x)
	var depth_height := maxf(1.0, depth_slant_offset.y)
	var visible_depth_top := full_rect.end.y - depth_height
	for row in range(row_count):
		var y := full_rect.position.y + (float(row) + 0.5) * row_height
		var slant_offset := 0.0
		if depth_slant > 0.0:
			slant_offset = depth_slant * clampf((y - visible_depth_top) / depth_height, 0.0, 1.0)
		var inset := rounded_rect_row_inset(full_rect, y, r, round_top)
		var left_clip := full_rect.position.x + inset
		var right_clip := full_rect.end.x - inset
		if wide_u_trim_ratio > 0.0:
			var row_progress := clampf((y - full_rect.position.y) / maxf(1.0, full_rect.size.y), 0.0, 1.0)
			var u_side_trim := full_rect.size.x * wide_u_trim_ratio * maxf(0.0, row_progress - 0.50) / 0.50
			left_clip += u_side_trim
			right_clip -= u_side_trim
		var line_left := maxf(left_clip, start_x + slant_offset)
		var line_right := minf(right_clip, finish_x + slant_offset)
		if line_right <= line_left: continue
		canvas.draw_line(Vector2(line_left, y), Vector2(line_right, y), color, row_height + 1.0, false)

func _draw_depth_scanlines(
		rect: Rect2, start_x: float, finish_x: float, color: Color,
		corner_radius: float, slant := Vector2.ZERO
) -> void:
	var rows := maxi(18, mini(72, int(ceil(rect.size.y / 3.0))))
	var r := _fast_round_rect_radius(rect, corner_radius)
	draw_rounded_rect_scanlines(self, rect, start_x, finish_x, color, r, rows, true, slant)

func _segment_depth_back_color(theme_color: Color) -> Color:
	return theme_color.darkened(0.36)

func _draw_fast_round_rect(rect: Rect2, color: Color, corner_radius: float) -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0: return
	if DisplayServer.get_name() == "headless" or bottom_shape == "wide_u":
		_draw_depth_scanlines(rect, rect.position.x, rect.end.x, color, corner_radius)
		return
	var r := _fast_round_rect_radius(rect, corner_radius)
	if r <= 0.5:
		draw_rect(rect, color)
		return
	draw_rect(Rect2(rect.position + Vector2(r, 0.0), Vector2(maxf(0.0, rect.size.x - r * 2.0), rect.size.y)), color)
	draw_rect(Rect2(rect.position + Vector2(0.0, r), Vector2(rect.size.x, maxf(0.0, rect.size.y - r * 2.0))), color)
	draw_circle(rect.position + Vector2(r, r), r, color)
	draw_circle(rect.position + Vector2(rect.size.x - r, r), r, color)
	draw_circle(rect.position + Vector2(rect.size.x - r, rect.size.y - r), r, color)
	draw_circle(rect.position + Vector2(r, rect.size.y - r), r, color)

func _fast_round_rect_radius(rect: Rect2, corner_radius: float) -> float:
	return maxf(0.0, minf(corner_radius, minf(rect.size.x, rect.size.y) * 0.5))

func _draw_wide_u_back_outline(rect: Rect2, color: Color, width: float) -> void:
	var points := _wide_u_back_outline_points(rect, width)
	if points.size() >= 2:
		draw_polyline(points, color, width, true)

static func wide_u_outline_points(
		rect: Rect2, width: float, corner_radius: float, bottom_rise: float,
		shoulder_ratio: float, arc_segments: int, outline: Outline
) -> PackedVector2Array:
	# The border clamps undersized boxes. The back plate also supplies a
	# filled polygon, which needs distinct vertices at the joins.
	var clamp_end := outline == Outline.BORDER
	var deduplicate := outline == Outline.BACK_PLATE
	var half := width * 0.5
	var left := rect.position.x + half
	var right := maxf(left, rect.end.x - half) if clamp_end else rect.end.x - half
	var top := rect.position.y + half
	var bottom := maxf(top, rect.end.y - half) if clamp_end else rect.end.y - half
	var r := maxf(0.0, minf(corner_radius, minf(rect.size.x, rect.size.y) * 0.5 - half))
	var side_y := maxf(top + r, bottom - bottom_rise)
	var shoulder := clampf(shoulder_ratio, 0.0, 0.49)
	var curve_left := lerpf(left, right, shoulder)
	var curve_right := lerpf(left, right, 1.0 - shoulder)
	var points := PackedVector2Array()
	_push_outline_point(points, Vector2(left + r, top), deduplicate)
	_push_outline_point(points, Vector2(right - r, top), deduplicate)
	append_arc_points(points, Vector2(right - r, top + r), r, -PI * 0.5, 0.0, arc_segments, deduplicate)
	_push_outline_point(points, Vector2(right, side_y - r), deduplicate)
	append_arc_points(points, Vector2(right - r, side_y - r), r, 0.0, PI * 0.5, arc_segments, deduplicate)
	_push_outline_point(points, Vector2(curve_right, side_y), deduplicate)
	for index in range(1, 35 if deduplicate else 34):
		var t := float(index) / 34.0
		var curve_weight := sin(t * PI)
		_push_outline_point(points, Vector2(lerpf(curve_right, curve_left, t), lerpf(side_y, bottom, curve_weight * curve_weight)), deduplicate)
	_push_outline_point(points, Vector2(curve_left, side_y), deduplicate)
	_push_outline_point(points, Vector2(left + r, side_y), deduplicate)
	append_arc_points(points, Vector2(left + r, side_y - r), r, PI * 0.5, PI, arc_segments, deduplicate)
	_push_outline_point(points, Vector2(left, top + r), deduplicate)
	append_arc_points(points, Vector2(left + r, top + r), r, PI, PI * 1.5, arc_segments, deduplicate)
	if not points.is_empty():
		_push_outline_point(points, points[0], deduplicate)
	return points

func _wide_u_back_outline_points(rect: Rect2, width: float) -> PackedVector2Array:
	return wide_u_outline_points(rect, width, radius, wide_u_bottom_rise,
			wide_u_shoulder_ratio, OUTLINE_ARC_SEGMENTS, Outline.BACK_PLATE)

static func append_arc_points(
		points: PackedVector2Array, center: Vector2, arc_radius: float,
		start_angle: float, end_angle: float, segments: int, deduplicate := false
) -> void:
	var safe_segments := maxi(1, segments)
	var first_step := 0 if deduplicate else 1
	for step in range(first_step, safe_segments + 1):
		var angle := lerpf(start_angle, end_angle, float(step) / float(safe_segments))
		_push_outline_point(points, center + Vector2(cos(angle), sin(angle)) * arc_radius, deduplicate)

static func append_unique_point(points: PackedVector2Array, point: Vector2) -> void:
	if not points.is_empty() and points[points.size() - 1].distance_squared_to(point) <= 0.01:
		return
	points.append(point)

static func _push_outline_point(points: PackedVector2Array, point: Vector2, deduplicate: bool) -> void:
	if deduplicate:
		append_unique_point(points, point)
	else:
		points.append(point)

func _draw_rounded_rect_outline(rect: Rect2, color: Color, width: float, draw_bottom := true) -> void:
	var half := width * 0.5
	var left := rect.position.x + half
	var right := rect.position.x + rect.size.x - half
	var top := rect.position.y + half
	var bottom := rect.position.y + rect.size.y - half
	var r := maxf(0.0, minf(radius, minf(rect.size.x, rect.size.y) * 0.5 - half))
	draw_line(Vector2(left + r, top), Vector2(right - r, top), color, width, true)
	draw_line(Vector2(left, top + r), Vector2(left, bottom - r), color, width, true)
	draw_line(Vector2(right, top + r), Vector2(right, bottom - r), color, width, true)
	draw_arc(Vector2(left + r, top + r), r, PI, PI * 1.5, OUTLINE_ARC_SEGMENTS, color, width, true)
	draw_arc(Vector2(right - r, top + r), r, PI * 1.5, PI * 2.0, OUTLINE_ARC_SEGMENTS, color, width, true)
	if draw_bottom:
		draw_line(Vector2(left + r, bottom), Vector2(right - r, bottom), color, width, true)
		draw_arc(Vector2(right - r, bottom - r), r, 0.0, PI * 0.5, OUTLINE_ARC_SEGMENTS, color, width, true)
		draw_arc(Vector2(left + r, bottom - r), r, PI * 0.5, PI, OUTLINE_ARC_SEGMENTS, color, width, true)

