extends Control

const Formatting = preload("res://scripts/core/formatting.gd")
const HEIGHT := 226.0

var host
var action_id: String
var expires: int
var last_second := -1
var running := false
var completed := false
var reward := 0
var panel := StyleBoxFlat.new()


func setup(owner_game, action: Dictionary) -> void:
	host = owner_game
	name = "TimedEventHeader"
	action_id = action.id
	expires = int(action.get("active_event", {}).get("expires_unix", 0))
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_right = 1.0
	offset_left = host.ACTION_CARD_POP_GUTTER
	offset_right = -host.ACTION_CARD_POP_GUTTER
	offset_bottom = HEIGHT
	panel.bg_color = Color("#62308d")
	panel.border_color = Color("#18141b")
	panel.set_border_width_all(6)
	panel.set_corner_radius_all(32)
	panel.corner_detail = 12


func _process(_delta: float) -> void:
	if completed or not is_visible_in_tree(): return
	var now: int = host._unix_now()
	var active: bool = host._temporary_event_runtime().event_running_action_id == action_id
	if now == last_second and active == running: return
	last_second = now
	running = active
	queue_redraw()


func finish(xp: int) -> void:
	reward = xp
	completed = true
	panel.bg_color = Color("#176745")
	queue_redraw()


func _draw() -> void:
	if not is_instance_valid(host) or host.app_bold_font == null: return
	draw_style_box(panel, Rect2(0, 0, size.x, HEIGHT + 60))
	if completed:
		line("Event complete", Vector2(32, 82), 60, Color.WHITE)
		line("+%s XP" % Formatting.compact_number(reward, 4), Vector2(32, 171), 64, Color("#ffdb5b"))
		return
	var seconds := maxi(0, expires - int(host._unix_now()))
	var clock := Formatting.countdown(seconds) + " left" if seconds > 0 else "Ended"
	var title := "Event active" if running else "Timed event"
	line(title, Vector2(32, 67), 60, Color.WHITE)
	var clock_width: float = host.app_bold_font.get_string_size(clock, HORIZONTAL_ALIGNMENT_LEFT, -1, 56).x
	line(clock, Vector2(size.x - 34 - clock_width, 67), 56, Color("#ffdb5b"))
	line("Runs alongside your training", Vector2(32, 135), 52, Color.WHITE)
	line("Each automatic retry costs stamina", Vector2(32, 197), 52, Color.WHITE)


func line(text: String, origin: Vector2, font_size: int, color: Color) -> void:
	draw_string_outline(host.app_bold_font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 12, Color("#19121e"))
	draw_string(host.app_bold_font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
