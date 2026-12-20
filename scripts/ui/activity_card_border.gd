extends Control

const UiLayout = preload("res://scripts/ui/ui_layout.gd")
const ActivityCardDepth = preload("res://scripts/ui/activity_card_depth.gd")

const FAST_ARC_SEGMENTS := 8

var border_color := Color("#171615")
var border_width := 6.0
var radius := 33.0
var anti_aliasing := true
var bottom_shape := "round"
var wide_u_bottom_rise := 29.0
var wide_u_shoulder_ratio := 0.285

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()

func _draw() -> void:
	if bottom_shape == "production_v":
		var points := preload("res://scripts/ui/production_building_shape.gd").outline(Rect2(Vector2.ZERO, size), border_width * 0.5)
		draw_polyline(points, border_color, border_width, anti_aliasing)
		return
	if bottom_shape != "wide_u":
		var style := UiLayout.panel_style(Color.TRANSPARENT, border_color, int(round(border_width)), int(round(radius)))
		style.anti_aliasing = anti_aliasing
		style.anti_aliasing_size = 1.5
		draw_style_box(style, Rect2(Vector2.ZERO, size))
		return
	var points := ActivityCardDepth.wide_u_outline_points(
			Rect2(Vector2.ZERO, size), border_width, radius, wide_u_bottom_rise,
			wide_u_shoulder_ratio, FAST_ARC_SEGMENTS, ActivityCardDepth.Outline.BORDER)
	if not points.is_empty():
		draw_polyline(points, border_color, border_width, true)
