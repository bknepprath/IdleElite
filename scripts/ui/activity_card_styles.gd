extends RefCounted

const UiLayout = preload("res://scripts/ui/ui_layout.gd")
const RoundedTextureRect = preload("res://scripts/ui/rounded_texture_rect.gd")
const ActivityProgressRail = preload("res://scripts/ui/activity_progress_rail.gd")
const ActivityCardBorder = preload("res://scripts/ui/activity_card_border.gd")
const ActivityCardDepth = preload("res://scripts/ui/activity_card_depth.gd")
const RecoveryModules = preload("res://scripts/gameplay/recovery_modules.gd")

const NORMAL_ACTIVITY_CARD_DEPTH_OFFSET := Vector2(0.0, 18.0)
const WISDOM_REQUIREMENT_HEIGHT := 96.0
const WISDOM_REQUIREMENT_LAYOUT_HEIGHT := WISDOM_REQUIREMENT_HEIGHT
const RECOVERY_ACTIVITY_CARD_DEPTH_OFFSET := Vector2(0.0, 36.0)
const RECOVERY_ACTIVITY_CONTENT_EXTRA_HEIGHT := 48.0
const NORMAL_ACTIVITY_CARD_PRESS_OFFSET := NORMAL_ACTIVITY_CARD_DEPTH_OFFSET
const RECOVERY_WIDE_U_BOTTOM_RISE := 36.0
const RECOVERY_WIDE_U_SHOULDER_RATIO := 0.285
const RECOVERY_WIDE_U_RAIL_HEIGHT := 110.0
# The room a rest activity keeps under what opens on it, for its curved bar.
const RECOVERY_INFORMATION_SURROUND := 160.0
const ACTION_CARD_STROKE_WIDTH := 6.0
const ACTIVITY_CARD_TITLE_FONT_SIZE := 41
const ACTIVITY_CARD_TITLE_WIDTH := 590.0
const ACTIVITY_CARD_TITLE_SIDE_INSET := 24.0
const ACTIVITY_CARD_TITLE_WIDTH_AXIS := 75
const ACTIVITY_CARD_TITLE_WEIGHT_AXIS := 700
const ACTIVITY_CARD_TITLE_EMBOLDEN := 0.6
const PRISM_OVERLAY_META_KEYS: Array[StringName] = [&"activity_card_connector_node_id", &"activity_card_fill_node_id"]

static var activity_shade_style_cache := {}
static var action_art_style_cache: StyleBoxFlat
static var action_art_border_style_cache: StyleBoxFlat

class LockedModuleShade extends Panel:
	var shade_style := StyleBoxFlat.new()

	func _init() -> void:
		shade_style.bg_color = Color(0.50, 0.50, 0.50, 0.42)
		shade_style.set_corner_radius_all(27)
		shade_style.anti_aliasing = true
		add_theme_stylebox_override("panel", shade_style)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_wash_alpha(next_alpha: float) -> void:
		shade_style.bg_color.a = clampf(0.30 + next_alpha * 0.60, 0.0, 0.72)


class DepthFaceControl extends Control:
	var side := ""
	var ink_color := Color("#171615")
	var stroke_width := ACTION_CARD_STROKE_WIDTH
	var radius := 33.0
	var diagonal_radius := 16.0
	var diagonal_width := 48.0
	var arrow_edge_width := 38.0
	var arrow_corner_radius := 13.0
	var draw_fill := true
	var depth_offset := Vector2.ZERO
	var face_offset := Vector2.ZERO

	func set_face_offset(next_offset: Vector2) -> void:
		var clamped_offset := ActivityCardDepth.clamp_face_offset(next_offset, depth_offset)
		if face_offset.is_equal_approx(clamped_offset): return
		face_offset = clamped_offset
		queue_redraw()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()

	func _arrow_shape_points(face_size: Vector2) -> PackedVector2Array:
		var w := face_size.x
		var h := face_size.y
		var arrow := minf(arrow_edge_width, w * 0.34)
		var vertices := PackedVector2Array()
		if side == "right":
			vertices.append(Vector2(0.0, h * 0.5))
			vertices.append(Vector2(arrow, 0.0))
			vertices.append(Vector2(w, 0.0))
			vertices.append(Vector2(w, h))
			vertices.append(Vector2(arrow, h))
		else:
			vertices.append(Vector2(0.0, 0.0))
			vertices.append(Vector2(w - arrow, 0.0))
			vertices.append(Vector2(w, h * 0.5))
			vertices.append(Vector2(w - arrow, h))
			vertices.append(Vector2(0.0, h))
		return _rounded_polygon(vertices)

	func _rounded_polygon(vertices: PackedVector2Array) -> PackedVector2Array:
		var rounded := PackedVector2Array()
		var count := vertices.size()
		if count < 3: return rounded
		for index in range(count):
			var previous := vertices[(index - 1 + count) % count]
			var current := vertices[index]
			var next := vertices[(index + 1) % count]
			var incoming := previous - current
			var outgoing := next - current
			if incoming.length_squared() <= 0.01 or outgoing.length_squared() <= 0.01:
				ActivityCardDepth.append_unique_point(rounded, current)
				continue
			var corner_radius := _corner_radius(index)
			var max_radius := minf(incoming.length(), outgoing.length()) * 0.46
			var r := clampf(corner_radius, 0.0, max_radius)
			var start := current + incoming.normalized() * r
			var finish := current + outgoing.normalized() * r
			ActivityCardDepth.append_unique_point(rounded, start)
			for step in range(1, 8):
				var t := float(step) / 8.0
				var a := start.lerp(current, t)
				var b := current.lerp(finish, t)
				ActivityCardDepth.append_unique_point(rounded, a.lerp(b, t))
			ActivityCardDepth.append_unique_point(rounded, finish)
		return rounded

	func _is_diagonal_corner(index: int) -> bool:
		if side == "right":
			return index == 2 or index == 3
		return index == 0 or index == 4

	func _corner_radius(index: int) -> float:
		if not side.is_empty(): return arrow_corner_radius
		if _is_diagonal_corner(index): return diagonal_radius
		return radius

	func _extreme_shape_point_along(points: PackedVector2Array, direction: Vector2) -> Vector2:
		var best := points[0]
		var best_score := best.dot(direction)
		for point in points:
			var score := point.dot(direction)
			if score > best_score:
				best = point
				best_score = score
		return best


class PageSwitchButtonFace extends DepthFaceControl:
	var fill_color := Color("#32c5bd")
	var draw_stroke := true
	var draw_depth_connectors := false

	func _init() -> void:
		stroke_width = 5.0

	func _draw() -> void:
		if size.x <= 1.0 or size.y <= 1.0: return
		var points := _shape_points()
		if points.size() < 3: return
		if draw_fill and draw_stroke:
			draw_polygon(points, PackedColorArray([ink_color]))
			var inset_polygons := Geometry2D.offset_polygon(points, -stroke_width, Geometry2D.JOIN_ROUND)
			if not inset_polygons.is_empty():
				draw_polygon(inset_polygons[0], PackedColorArray([fill_color]))
		elif draw_fill:
			draw_polygon(points, PackedColorArray([fill_color]))
		if draw_depth_connectors:
			_draw_depth_connectors(points)
		if draw_stroke and not draw_fill:
			var stroke_polygons := Geometry2D.offset_polygon(points, -stroke_width * 0.5, Geometry2D.JOIN_ROUND)
			if stroke_polygons.is_empty(): return
			var closed := PackedVector2Array(stroke_polygons[0])
			closed.append(closed[0])
			draw_polyline(closed, ink_color, stroke_width, true)
			for point in stroke_polygons[0]:
				draw_circle(point, stroke_width * 0.5, ink_color, true, -1.0, true)

	func _draw_depth_connectors(points: PackedVector2Array) -> void:
		var connector_offset := face_offset - depth_offset
		if connector_offset.length_squared() <= 0.25: return
		var width := maxf(3.0, stroke_width * 0.72)
		var top_right := _extreme_shape_point(points, 1.0)
		var bottom_left := _extreme_shape_point(points, -1.0)
		draw_line(top_right + connector_offset, top_right, ink_color, width, true)
		draw_line(bottom_left + connector_offset, bottom_left, ink_color, width, true)

	func _extreme_shape_point(points: PackedVector2Array, direction: float) -> Vector2:
		var axis_sign := signf(direction)
		return _extreme_shape_point_along(points, Vector2(axis_sign, -axis_sign))

	func _shape_points() -> PackedVector2Array:
		return _arrow_shape_points(size)


class PrismConnectorOverlay extends DepthFaceControl:
	var side_fill_color := Color("#8f521f")
	var bottom_fill_color := Color("#c8792c")
	var segment_theme_colors: Array[Color] = []
	var face_gutter := 0.0
	var face_bottom_inset := 0.0
	var draw_strokes := true

	func _draw() -> void:
		var face_size := _connector_face_size()
		if face_size.x <= 1.0 or face_size.y <= 1.0: return
		var travel := depth_offset - face_offset
		if travel.length_squared() <= 0.25: return
		var points := _connector_points()
		if points.size() != 2: return
		if draw_fill:
			if side.is_empty():
				_draw_rounded_prism_fill(travel)
			else:
				_draw_side_faces(travel)
		if draw_strokes:
			if side.is_empty():
				_draw_rounded_prism_outline(points, travel)
			else:
				_draw_side_face_outline(travel)

	func _connector_points() -> PackedVector2Array:
		if side.is_empty(): return _rounded_rect_connector_points()
		var shape_points := _diagonal_shape_points()
		if shape_points.size() < 3: return PackedVector2Array()
		return _diagonal_connector_points(shape_points)

	func _diagonal_connector_points(_points: PackedVector2Array) -> PackedVector2Array:
		var origin := _connector_face_origin()
		var top_right := _extreme_shape_point(_points, Vector2(1.0, -1.0))
		var bottom_left := _extreme_shape_point(_points, Vector2(-1.0, 1.0))
		return PackedVector2Array([
			origin + top_right,
			origin + bottom_left,
		])

	func _draw_rounded_prism_outline(connectors: PackedVector2Array, travel: Vector2) -> void:
		var half := stroke_width * 0.5
		var direction := travel.normalized()
		var back_perimeter := _rounded_visible_perimeter(_connector_face_origin() + travel, _connector_face_size(), half, travel)
		var path := PackedVector2Array([connectors[0] + direction * half])
		path.append_array(back_perimeter)
		path.append(connectors[1] + direction * half)
		draw_polyline(path, ink_color, stroke_width, false)

	func _draw_rounded_prism_fill(travel: Vector2) -> void:
		var fill_inset := stroke_width / 3.0
		var front_perimeter := _rounded_visible_perimeter(_connector_face_origin(), _connector_face_size(), fill_inset, travel)
		var back_perimeter := _rounded_visible_perimeter(_connector_face_origin() + travel, _connector_face_size(), fill_inset, travel)
		var polygon := PackedVector2Array(front_perimeter)
		for index in range(back_perimeter.size() - 1, -1, -1):
			polygon.append(back_perimeter[index])
		if segment_theme_colors.size() <= 1:
			draw_polygon(polygon, PackedColorArray([side_fill_color]))
			return
		var origin := _connector_face_origin()
		var face_size := _connector_face_size()
		for segment in range(segment_theme_colors.size()):
			var left := origin.x + face_size.x * segment / segment_theme_colors.size()
			var right := origin.x + face_size.x * (segment + 1) / segment_theme_colors.size()
			if segment == 0: left -= absf(travel.x) + stroke_width
			if segment == segment_theme_colors.size() - 1: right += absf(travel.x) + stroke_width
			var clip := PackedVector2Array([Vector2(left, -100), Vector2(right, -100), Vector2(right, size.y + 100), Vector2(left, size.y + 100)])
			for piece in Geometry2D.intersect_polygons(polygon, clip):
				draw_colored_polygon(piece, segment_theme_colors[segment].darkened(0.42))

	func _rounded_visible_perimeter(origin: Vector2, face_size: Vector2, inset: float, travel: Vector2) -> PackedVector2Array:
		var corner_radius := maxf(0.0, minf(radius, minf(face_size.x, face_size.y) * 0.5 - inset))
		var tangent_normal := Vector2(travel.y, -travel.x).normalized()
		var top_right_center := origin + Vector2(face_size.x - inset - corner_radius, inset + corner_radius)
		var bottom_right_center := origin + Vector2(face_size.x - inset - corner_radius, face_size.y - inset - corner_radius)
		var bottom_left_center := origin + Vector2(inset + corner_radius, face_size.y - inset - corner_radius)
		var start_angle := atan2(tangent_normal.y, tangent_normal.x)
		var finish_angle := atan2(-tangent_normal.y, -tangent_normal.x)
		var perimeter := PackedVector2Array([top_right_center + tangent_normal * corner_radius])
		_append_prism_arc(perimeter, top_right_center, corner_radius, start_angle, 0.0)
		perimeter.append(bottom_right_center + Vector2(corner_radius, 0.0))
		_append_prism_arc(perimeter, bottom_right_center, corner_radius, 0.0, PI * 0.5)
		perimeter.append(bottom_left_center + Vector2(0.0, corner_radius))
		_append_prism_arc(perimeter, bottom_left_center, corner_radius, PI * 0.5, finish_angle)
		return perimeter

	func _append_prism_arc(path: PackedVector2Array, center: Vector2, arc_radius: float, start_angle: float, finish_angle: float) -> void:
		ActivityCardDepth.append_arc_points(path, center, arc_radius, start_angle, finish_angle, 8)

	func _rounded_rect_connector_points() -> PackedVector2Array:
		var origin := _connector_face_origin()
		var face_size := _connector_face_size()
		if face_size.x <= stroke_width or face_size.y <= stroke_width:
			return PackedVector2Array()
		var half := stroke_width * 0.5
		var corner_radius := maxf(0.0, minf(radius, minf(face_size.x, face_size.y) * 0.5 - half))
		var travel := depth_offset - face_offset
		var tangent_normal := Vector2(travel.y, -travel.x).normalized()
		var top_right_center := Vector2(face_size.x - half - corner_radius, half + corner_radius)
		var bottom_left_center := Vector2(half + corner_radius, face_size.y - half - corner_radius)
		var top_right := origin + top_right_center + tangent_normal * corner_radius
		var bottom_left := origin + bottom_left_center - tangent_normal * corner_radius
		return PackedVector2Array([top_right, bottom_left])

	func _diagonal_shape_points() -> PackedVector2Array:
		return _arrow_shape_points(_connector_face_size())

	func _draw_side_faces(travel: Vector2) -> void:
		var points := _diagonal_shape_points() if not side.is_empty() else _rounded_rect_shape_points()
		if points.size() < 3: return
		var origin := _connector_face_origin()
		for index in range(points.size()):
			var p0 := points[index]
			var p1 := points[(index + 1) % points.size()]
			var normal := _edge_outward_normal(p0, p1)
			if not _side_face_visible(normal, travel): continue
			var face := PackedVector2Array([
				origin + p0,
				origin + p1,
				origin + p1 + travel,
				origin + p0 + travel,
			])
			draw_polygon(face, PackedColorArray([_side_face_color(normal)]))

	func _draw_side_face_outline(travel: Vector2) -> void:
		var points := _diagonal_shape_points() if not side.is_empty() else _rounded_rect_shape_points()
		if points.size() < 3: return
		var inset_polygons := Geometry2D.offset_polygon(points, -stroke_width * 0.5, Geometry2D.JOIN_ROUND)
		if inset_polygons.is_empty(): return
		points = inset_polygons[0]
		var origin := _connector_face_origin()
		var visible := PackedByteArray()
		for index in range(points.size()):
			visible.append(1 if _side_face_visible(_edge_outward_normal(points[index], points[(index + 1) % points.size()]), travel) else 0)
		var start_index := -1
		for index in range(points.size()):
			if visible[index] == 1 and visible[(index - 1 + points.size()) % points.size()] == 0:
				start_index = index
				break
		if start_index < 0: return
		var direction := travel.normalized()
		var outline := PackedVector2Array([
			origin + points[start_index] + direction * stroke_width * 0.5,
			origin + points[start_index] + travel,
		])
		var index := start_index
		while visible[index] == 1:
			outline.append(origin + points[(index + 1) % points.size()] + travel)
			index = (index + 1) % points.size()
			if index == start_index: break
		var back_end := outline[outline.size() - 1]
		outline.append(back_end - travel + direction * stroke_width * 0.5)
		draw_polyline(outline, ink_color, stroke_width, true)
		for point in outline:
			draw_circle(point, stroke_width * 0.5, ink_color, true, -1.0, true)

	func _rounded_rect_shape_points() -> PackedVector2Array:
		var face_size := _connector_face_size()
		return _rounded_polygon(PackedVector2Array([
			Vector2(0.0, 0.0),
			Vector2(face_size.x, 0.0),
			Vector2(face_size.x, face_size.y),
			Vector2(0.0, face_size.y),
		]))

	func _edge_outward_normal(p0: Vector2, p1: Vector2) -> Vector2:
		var edge := p1 - p0
		if edge.length_squared() <= 0.001: return Vector2.ZERO
		return Vector2(edge.y, -edge.x).normalized()

	func _side_face_visible(normal: Vector2, travel: Vector2) -> bool:
		if normal.length_squared() <= 0.001 or normal.dot(travel) <= 0.15: return false
		if absf(travel.x) <= 0.01:
			return normal.y > 0.01
		return normal.x > 0.08 or normal.y > 0.56

	func _side_face_color(normal: Vector2) -> Color:
		var positive_x := maxf(0.0, normal.x)
		var positive_y := maxf(0.0, normal.y)
		var bottom_weight := positive_y / maxf(0.001, positive_x + positive_y)
		return side_fill_color.lerp(bottom_fill_color, bottom_weight)

	func _connector_face_origin() -> Vector2:
		return Vector2(face_gutter, 0.0) + face_offset

	func _connector_face_size() -> Vector2:
		return Vector2(
			maxf(0.0, size.x - face_gutter * 2.0),
			maxf(0.0, size.y - face_bottom_inset)
		)

	func _extreme_shape_point(points: PackedVector2Array, direction: Vector2) -> Vector2:
		return _extreme_shape_point_along(points, direction)


class ActionArtMasteryRing extends Control:
	var ring_color := Color("#ffd02f")
	var empty_color := Color("#862d2d")
	var ring_shadow_color := Color("#171615")
	var stroke_width := 20.0
	var shadow_width := 32.0
	var radius := 29.0
	var inset := 1.0
	var gap_start_fraction := 0.10
	var gap_finish_fraction := 0.84
	var progress := 0.5
	# Mastery gained fills the ring with an ease in and out instead of a jump.
	const FILL_SECONDS := 0.55
	const LEVEL_UP_FILL_SECONDS := 0.3
	var shown_key := ""
	var shown_level := -1
	var target_progress := -1.0
	var fill_tween: Tween

	func set_progress(next_progress: float) -> void:
		var clamped := clampf(next_progress, 0.0, 1.0)
		if absf(progress - clamped) <= 0.001: return
		progress = clamped
		queue_redraw()

	# key names whose mastery this is and level is its medal level. The ring
	# animates only when the same activity gains mastery while it is on screen;
	# anything else (first sight, another activity, a reset) is shown at once. A
	# new medal level runs the ring to full and then starts it again from empty.
	func show_mastery(key: String, level: int, next_progress: float, animate: bool) -> void:
		var clamped := clampf(next_progress, 0.0, 1.0)
		if key == shown_key and level == shown_level and absf(clamped - target_progress) <= 0.001:
			return
		var gained := key == shown_key and (level > shown_level or (level == shown_level and clamped > target_progress))
		var leveled_up := gained and level > shown_level
		shown_key = key
		shown_level = level
		target_progress = clamped
		if fill_tween != null and fill_tween.is_valid():
			fill_tween.kill()
		fill_tween = null
		if not animate or not gained or not is_visible_in_tree():
			set_progress(clamped)
			return
		fill_tween = create_tween()
		var start_progress := progress
		if leveled_up:
			fill_tween.tween_method(set_progress, progress, 1.0, LEVEL_UP_FILL_SECONDS).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
			fill_tween.tween_callback(set_progress.bind(0.0))
			start_progress = 0.0
		fill_tween.tween_method(set_progress, start_progress, clamped, FILL_SECONDS).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()

	func _draw() -> void:
		if size.x <= 1.0 or size.y <= 1.0: return
		var points := _rounded_rect_points()
		var start := gap_start_fraction
		var finish := gap_finish_fraction
		_draw_path_segment(points, ring_shadow_color, shadow_width, start, finish)
		_draw_path_segment(points, empty_color, stroke_width, start, finish)
		_draw_path_segment(points, ring_color, stroke_width, start, lerpf(start, finish, clampf(progress, 0.0, 1.0)))

	func _rounded_rect_points() -> PackedVector2Array:
		var margin := inset + shadow_width * 0.5
		var right := size.x - margin
		var bottom := size.y - margin
		var r := minf(radius, minf(right - margin, bottom - margin) * 0.5)
		var path := PackedVector2Array([Vector2(margin + r, margin), Vector2(right - r, margin)])
		_append_arc_points(path, Vector2(right - r, margin + r), r, -PI * 0.5, 0.0)
		path.append(Vector2(right, bottom - r))
		_append_arc_points(path, Vector2(right - r, bottom - r), r, 0.0, PI * 0.5)
		path.append(Vector2(margin + r, bottom))
		_append_arc_points(path, Vector2(margin + r, bottom - r), r, PI * 0.5, PI)
		path.append(Vector2(margin, margin + r))
		_append_arc_points(path, Vector2(margin + r, margin + r), r, PI, PI * 1.5)
		path.append(path[0])
		return path

	func _append_arc_points(path: PackedVector2Array, center: Vector2, arc_radius: float, start_angle: float, end_angle: float) -> void:
		ActivityCardDepth.append_arc_points(path, center, arc_radius, start_angle, end_angle, 24)

	func _draw_path_segment(points: PackedVector2Array, color: Color, width: float, start_fraction: float, finish_fraction: float) -> void:
		if points.size() < 2 or finish_fraction <= start_fraction: return
		var total := _path_length(points)
		var start_distance := total * clampf(start_fraction, 0.0, 1.0)
		var finish_distance := total * clampf(finish_fraction, 0.0, 1.0)
		var drawn := 0.0
		var visible_path := PackedVector2Array()
		for index in range(points.size() - 1):
			var segment_start := points[index]
			var segment_finish := points[index + 1]
			var length := segment_start.distance_to(segment_finish)
			var next_drawn := drawn + length
			if next_drawn <= start_distance:
				drawn = next_drawn
				continue
			if drawn >= finish_distance: break
			var a := maxf(start_distance, drawn)
			var b := minf(finish_distance, next_drawn)
			var local_start := segment_start.lerp(segment_finish, (a - drawn) / length)
			var local_finish := segment_start.lerp(segment_finish, (b - drawn) / length)
			ActivityCardDepth.append_unique_point(visible_path, local_start)
			visible_path.append(local_finish)
			drawn = next_drawn
		if visible_path.size() >= 2:
			draw_polyline(visible_path, color, width, true)
			draw_circle(visible_path[0], width * 0.5, color)
			draw_circle(visible_path[visible_path.size() - 1], width * 0.5, color)

	func _path_length(points: PackedVector2Array) -> float:
		var total := 0.0
		for index in range(points.size() - 1):
			total += points[index].distance_to(points[index + 1])
		return total


static func cached_shade(alpha: float) -> StyleBoxFlat:
	var key := int(round(alpha * 1000.0))
	if activity_shade_style_cache.has(key):
		return activity_shade_style_cache[key] as StyleBoxFlat
	var style := shade(alpha)
	activity_shade_style_cache[key] = style
	return style


static func cached_action_art(surface_style: Callable) -> StyleBoxFlat:
	if action_art_style_cache != null: return action_art_style_cache
	action_art_style_cache = action_art(surface_style)
	return action_art_style_cache


static func cached_action_art_border(surface_style: Callable) -> StyleBoxFlat:
	if action_art_border_style_cache != null: return action_art_border_style_cache
	action_art_border_style_cache = action_art_border(cached_action_art(surface_style))
	return action_art_border_style_cache


static func clear_cache() -> void:
	activity_shade_style_cache.clear()
	action_art_style_cache = null
	action_art_border_style_cache = null


static func featured_art(surface_style: Callable, line_color: Color) -> StyleBoxFlat:
	var style := surface_style.call(Color("#fffaf0"), 12, 4, true) as StyleBoxFlat
	style.border_color = line_color
	style.set_border_width_all(2)
	UiLayout.content_margins(style, 4, 4, 4, 4)
	return style


static func shade(alpha: float) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.5, 0.5, 0.5, alpha)
	style.set_corner_radius_all(27)
	return style


static func activity_card_title_z_index(unlocked: bool, title: CanvasItem = null, module_title_over_pin_z_index := 0) -> int:
	if unlocked: return module_title_over_pin_z_index
	if is_instance_valid(title) and title.has_meta("activity_card_locked_title_z_index"):
		return int(title.get_meta("activity_card_locked_title_z_index"))
	return 0


static func activity_card_title_text(raw_title: String) -> String:
	return raw_title.replace("\u2009", "").replace(" - ", "-").replace("-", "\u2009–\u2009")


static func configure_activity_card_title(title: Label, layout := "") -> void:
	if title == null: return
	title.add_theme_font_size_override("font_size", ACTIVITY_CARD_TITLE_FONT_SIZE)
	var base_font := title.get_theme_font("font")
	if base_font != null:
		var compact_bold_font := FontVariation.new()
		compact_bold_font.base_font = base_font
		compact_bold_font.variation_opentype = {&"wdth": ACTIVITY_CARD_TITLE_WIDTH_AXIS, &"wght": ACTIVITY_CARD_TITLE_WEIGHT_AXIS}
		compact_bold_font.variation_embolden = ACTIVITY_CARD_TITLE_EMBOLDEN
		title.add_theme_font_override("font", compact_bold_font)
	# The medal and converter stats share the top edge with the title.
	var available_width := 450.0 if layout == "activity" else ACTIVITY_CARD_TITLE_WIDTH
	var font := title.get_theme_font("font")
	var size := ACTIVITY_CARD_TITLE_FONT_SIZE
	while size > 36 and font.get_string_size(title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > available_width:
		size -= 1
	if size != ACTIVITY_CARD_TITLE_FONT_SIZE:
		title.add_theme_font_size_override("font_size", size)
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.max_lines_visible = 1
	title.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	title.clip_text = false
	title.custom_minimum_size.y = 60
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER


static func sync_activity_card_title_layer(card: Dictionary, unlocked: bool, module_title_over_pin_z_index := 0) -> void:
	var title := _valid_canvas_item_ref(card.get("title"))
	if title == null: return
	var next_z_index := activity_card_title_z_index(unlocked, title, module_title_over_pin_z_index)
	if title.z_index != next_z_index:
		title.z_index = next_z_index


static func root_height(expanded: bool, action_card_height: float, action_card_expanded_height: float, depth_offset_y: float) -> float:
	var face_height := action_card_expanded_height if expanded else action_card_height
	return float(face_height) + depth_offset_y


static func root_height_for_action(action: Dictionary, expanded: bool, uses_diamond_arena: bool, action_card_height: float, expanded_height: float, diamond_height: float, depth_offset_y: float, host: Node = null) -> float:
	if uses_diamond_arena:
		return float(diamond_height) + depth_offset_y
	var wisdom_height := WISDOM_REQUIREMENT_LAYOUT_HEIGHT if int(action.get("wisdom_required", 0)) > 0 else 0.0
	var actual_depth := RECOVERY_ACTIVITY_CARD_DEPTH_OFFSET.y if RecoveryModules.uses_rest_card(action) else depth_offset_y
	var base := expanded_height if expanded else action_card_height
	return face_height_for_action(action, base, host) + actual_depth + wisdom_height + (preload("res://scripts/ui/timed_event_header.gd").HEIGHT if action.get("kind") == "event_activity" else 0.0)


static func face_height_for_action(action: Dictionary, base_height: float, host: Node = null) -> float:
	if not action.get("presentation", {}).is_empty():
		if action.presentation.has("built_height") and host != null and host._production_runtime().state.wheel_built:
			return maxf(base_height, float(action.presentation.built_height))
		return maxf(base_height,float(action.presentation.get("height",520)))
	return base_height + (RECOVERY_ACTIVITY_CONTENT_EXTRA_HEIGHT if RecoveryModules.uses_rest_card(action) else 0.0)


# On an activity with a Wisdom row the progress bar stays under the picture and
# the row opens below it. A rest activity that gives Wisdom and asks for none is
# laid out as every other rest activity instead: its curved bar is the foot of
# the card, and its Wisdom note opens above the bar. Left under the picture, the
# bar and the card's own curved foot showed as two curved bars.
static func wisdom_opens_above_bar(action: Dictionary) -> bool:
	return RecoveryModules.uses_rest_card(action) and int(action.get("wisdom_required", 0)) == 0


static func mat_collection_layout_height(skill_id: String, action: Dictionary, has_mat_rewards: bool, running_skill_id: String, running_action_id: String, mat_collection_area_height: float) -> float:
	var action_id := str(action.get("id", ""))
	if action_id.is_empty() or not has_mat_rewards: return 0.0
	return mat_collection_area_height if running_skill_id == skill_id and running_action_id == action_id else 0.0


static func preview_root_height(card: Dictionary, passive_height: float, default_root_height: float) -> float:
	if bool(card.get("passive", false)): return passive_height
	return default_root_height


static func _valid_canvas_item_ref(value) -> CanvasItem:
	if value == null: return null
	if typeof(value) != TYPE_OBJECT or not is_instance_valid(value): return null
	return value as CanvasItem


static func activity_card_depth_layer(theme_color: Color, depth_offset: Vector2, radius: float, gutter: float) -> ActivityCardDepth:
	var depth := ActivityCardDepth.new()
	depth.depth_offset = depth_offset
	depth.radius = radius
	depth.back_color = theme_color.darkened(0.52)
	depth.draw_lip_lines = false
	depth.draw_back_plate_bottom_outline = true
	depth.set_anchors_preset(Control.PRESET_FULL_RECT, true)
	UiLayout.offsets(depth, gutter, 0.0, -gutter + depth_offset.x, 0.0)
	depth.mouse_filter = Control.MOUSE_FILTER_IGNORE
	depth.z_index = 0
	return depth


static func apply_normal_activity_card_depth(depth: ActivityCardDepth, theme_color := Color("#e84d4d")) -> void:
	if depth == null: return
	depth.back_color = theme_color.darkened(0.42)
	depth.draw_lip_lines = false
	depth.draw_back_plate_bottom_outline = false


static func normal_activity_card_bottom_base(radius: float, ink: Color, theme_color := Color("#e84d4d")) -> StyleBoxFlat:
	var style := UiLayout.panel_style(theme_color.darkened(0.42), ink, int(ACTION_CARD_STROKE_WIDTH), int(round(radius)))
	style.border_width_top = 0
	style.anti_aliasing = true
	style.anti_aliasing_size = 1.25
	return style


static func normal_activity_card_body(radius: float, ink: Color, theme_color := Color("#e84d4d")) -> StyleBoxFlat:
	var style := UiLayout.panel_style(theme_color.darkened(0.42), ink, int(ACTION_CARD_STROKE_WIDTH), int(round(radius)))
	style.anti_aliasing = true
	style.anti_aliasing_size = 1.5
	return style


static func action_art_mastery_ring(theme_color := Color("#e84d4d")) -> ActionArtMasteryRing:
	var ring := ActionArtMasteryRing.new()
	ring.empty_color = theme_color.darkened(0.42)
	ring.set_anchors_preset(Control.PRESET_FULL_RECT)
	UiLayout.offsets(ring, -18.0, -18.0, 18.0, 18.0)
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return ring


static func page_switch_button_face() -> PageSwitchButtonFace:
	return PageSwitchButtonFace.new()


static func is_page_switch_button_face(control: Object) -> bool:
	return control is PageSwitchButtonFace


static func prism_connector_overlay(depth_offset: Vector2, radius: float, side: String, stroke_width: float, ink_color: Color) -> PrismConnectorOverlay:
	var connector := PrismConnectorOverlay.new()
	connector.side = side
	connector.depth_offset = depth_offset
	connector.radius = radius
	connector.diagonal_radius = 16.0
	connector.stroke_width = stroke_width
	connector.ink_color = ink_color
	connector.set_anchors_preset(Control.PRESET_FULL_RECT)
	connector.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return connector


static func is_prism_connector_overlay(control: Object) -> bool:
	return control is PrismConnectorOverlay


static func activity_card_pop_base_bottom_offset(pop: Control) -> float:
	if not is_instance_valid(pop): return 0.0
	var bottom_inset := 0.0
	if pop.has_meta("activity_card_depth_bottom_inset"):
		bottom_inset = float(pop.get_meta("activity_card_depth_bottom_inset"))
	return -bottom_inset


static func set_activity_card_depth_face_offset_from_pop(pop: Control, offset: Vector2, action_card_pop_gutter: float, action_card_depth_offset_y: float) -> void:
	if not is_instance_valid(pop) or not pop.has_meta("activity_card_depth_node_id"): return
	var depth_id := int(pop.get_meta("activity_card_depth_node_id"))
	var depth := instance_from_id(depth_id)
	if not is_instance_valid(depth): return
	if depth is ActivityCardDepth:
		(depth as ActivityCardDepth).set_face_offset(offset)
	elif depth is DepthFaceControl:
		(depth as DepthFaceControl).set_face_offset(offset)
	for meta_key in PRISM_OVERLAY_META_KEYS:
		if pop.has_meta(meta_key):
			var overlay := instance_from_id(int(pop.get_meta(meta_key))) as PrismConnectorOverlay
			if is_instance_valid(overlay):
				overlay.set_face_offset(offset)
	if pop.has_meta("activity_card_outline_node_id"):
		var outline_id := int(pop.get_meta("activity_card_outline_node_id"))
		var outline = instance_from_id(outline_id)
		if outline is Control and is_instance_valid(outline):
			var outline_control := outline as Control
			var gutter := float(pop.get_meta("activity_button_gutter", action_card_pop_gutter))
			var bottom_inset := float(pop.get_meta("activity_button_depth_bottom_inset", action_card_depth_offset_y))
			UiLayout.offsets(outline_control, gutter + offset.x, offset.y, -gutter + offset.x, -bottom_inset + offset.y)


static func activity_card_shade_layer(pop_card: Control, alpha := 0.20) -> Panel:
	if pop_card == null: return null
	var shade_panel := LockedModuleShade.new()
	shade_panel.set_wash_alpha(alpha)
	shade_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade_panel.visible = false
	shade_panel.z_index = 279
	var inset := float(pop_card.get_meta("activity_card_depth_bottom_inset", 0.0))
	UiLayout.offsets(shade_panel, ACTION_CARD_STROKE_WIDTH, ACTION_CARD_STROKE_WIDTH,
			-ACTION_CARD_STROKE_WIDTH, inset - ACTION_CARD_STROKE_WIDTH)
	pop_card.add_child(shade_panel)
	return shade_panel


static func ensure_activity_card_shade(card: Dictionary, alpha := 0.20) -> Panel:
	var existing_panel := card.get("shade") as Panel
	if is_instance_valid(existing_panel): return existing_panel
	var pop_card := card.get("pop") as Control
	if not is_instance_valid(pop_card): return null
	var shade_panel := activity_card_shade_layer(pop_card, alpha)
	card["shade"] = shade_panel
	return shade_panel


static func action_art(surface_style: Callable) -> StyleBoxFlat:
	var style := surface_style.call(Color.WHITE, 28, 8, true) as StyleBoxFlat
	style.border_color = Color("#171615")
	style.set_border_width_all(6)
	style.shadow_color = Color.TRANSPARENT
	style.shadow_size = 0
	style.shadow_offset = Vector2.ZERO
	UiLayout.content_margins(style, 8, 7, 8, 7)
	return style


static func action_art_border(action_art_style: StyleBoxFlat) -> StyleBoxFlat:
	var style := action_art_style.duplicate() as StyleBoxFlat
	style.draw_center = false
	return style


static func art_glow(color: Color) -> StyleBoxFlat:
	var style := UiLayout.panel_style(Color(color.r, color.g, color.b, 0.28), Color(color.r, color.g, color.b, 0.95), 12, 28)
	return style


static func _shadowed_panel_style(
		fill: Color, border: Color, border_width: int, corner_radius: int,
		shadow_color: Color, shadow_size: int, shadow_offset := Vector2.ZERO, draw_center := true
) -> StyleBoxFlat:
	var style := UiLayout.panel_style(fill, border, border_width, corner_radius)
	style.draw_center = draw_center
	style.shadow_color = shadow_color
	style.shadow_size = shadow_size
	style.shadow_offset = shadow_offset
	return style


static func bonus_emphasis(flash_color: Color) -> StyleBoxFlat:
	return _shadowed_panel_style(Color(flash_color, 0.20), Color(flash_color, 0.88), 9, 19, Color(flash_color, 0.42), 9)


static func bonus_bottom_highlight(flash_color: Color) -> StyleBoxFlat:
	return _shadowed_panel_style(Color(flash_color, 0.28), Color(flash_color, 0.95), 7, 999, Color(flash_color, 0.34), 8)


static func tutorial_target_ring() -> StyleBoxFlat:
	return _shadowed_panel_style(Color(1.0, 0.89, 0.24, 0.0), Color("#ffd94d"), 6, 27, Color(0.0, 0.0, 0.0, 0.24), 9, Vector2(0, 4), false)


static func crit_glow(mega_crit := false) -> StyleBoxFlat:
	var fill := Color("#fff052") if mega_crit else Color("#67b8ff")
	var border := Color("#ffbf1f") if mega_crit else Color("#1f9dff")
	var shadow := Color(1.0, 0.70, 0.0, 0.82) if mega_crit else Color(0.10, 0.58, 1.0, 0.62)
	return _shadowed_panel_style(
			Color(fill, 0.34 if mega_crit else 0.31), Color(border, 1.0 if mega_crit else 0.96),
			34 if mega_crit else 23, 41 if mega_crit else 33, shadow, 34 if mega_crit else 21)


static func button_face(fill: Color, radius: float) -> StyleBoxFlat:
	var style := UiLayout.panel_style(fill, Color.TRANSPARENT, 0, int(round(radius)))
	style.anti_aliasing = true
	style.anti_aliasing_size = 1.25
	return style


static func apply_recovery_progress_rail_shape(host, bar: ActivityProgressRail, action: Dictionary) -> void:
	if bar == null or not RecoveryModules.uses_rest_card(action): return
	bar.offset_top = -RECOVERY_WIDE_U_RAIL_HEIGHT
	bar.offset_bottom = -host.ACTION_PROGRESS_RAIL_INSET
	bar.bottom_radius = host.ACTION_CARD_FACE_RADIUS
	bar.bottom_shape = "wide_u"
	bar.wide_u_bottom_rise = RECOVERY_WIDE_U_BOTTOM_RISE
	bar.wide_u_shoulder_ratio = RECOVERY_WIDE_U_SHOULDER_RATIO
	bar.queue_redraw()
	bar._queue_opportunity_overlay_redraw()


static func apply_recovery_card_depth_shape(depth: ActivityCardDepth, action: Dictionary) -> void:
	if depth == null or not RecoveryModules.uses_rest_card(action): return
	depth.bottom_shape = "wide_u"
	depth.draw_lip_lines = true
	depth.wide_u_bottom_rise = RECOVERY_WIDE_U_BOTTOM_RISE
	depth.wide_u_shoulder_ratio = RECOVERY_WIDE_U_SHOULDER_RATIO
	depth.queue_redraw()


static func apply_recovery_card_background_shape(bg: Control, action: Dictionary) -> void:
	if bg == null or not RecoveryModules.uses_rest_card(action): return
	var rounded_bg := bg as RoundedTextureRect
	if rounded_bg == null: return
	rounded_bg.bottom_shape = "wide_u"
	rounded_bg.wide_u_bottom_rise = RECOVERY_WIDE_U_BOTTOM_RISE
	rounded_bg.wide_u_shoulder_ratio = RECOVERY_WIDE_U_SHOULDER_RATIO
	rounded_bg.queue_redraw()


static func add_recovery_border(parent: Control, z_index: int) -> ActivityCardBorder:
	var border := ActivityCardBorder.new()
	border.set_anchors_preset(Control.PRESET_FULL_RECT)
	border.mouse_filter = Control.MOUSE_FILTER_IGNORE
	border.z_index = z_index
	border.bottom_shape = "wide_u"
	border.wide_u_bottom_rise = RECOVERY_WIDE_U_BOTTOM_RISE
	border.wide_u_shoulder_ratio = RECOVERY_WIDE_U_SHOULDER_RATIO
	parent.add_child(border)
	return border
