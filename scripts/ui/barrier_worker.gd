extends Control

const SHEETS := {
	"woodcutting": "axe-overhead",
	"build": "hammer",
	"fight": "punch",
	"thieving": "crowbar",
	"fishing": "rod",
}
const CONTACT := {
	"woodcutting": Vector2(208, 145),
	"build": Vector2(201, 180),
	"fight": Vector2(196, 95),
	"thieving": Vector2(215, 143),
	"fishing": Vector2(222, 156),
}
# Rod tip locations in the same local space as the barrier attachment.
const ROD_TIPS := [Vector2(203, 65), Vector2(219, 104), Vector2(233, 138),
	Vector2(190, 70), Vector2(188, 15), Vector2(192, 62)]
const CELL := 600
const BOX := Rect2(0, -22, 240, 240)
const ENTER_SECONDS := 0.24
const LEAVE_SECONDS := 0.20
const SLIDE_DISTANCE := 52.0

var presence := 0.0
var slide := 0.0
var skill: String
var sheet: Texture2D
var grove: Texture2D
var frame := 0
var burst := 1.0
var jab_age := 1.0

func setup(host, owner_skill: String) -> void:
	skill = owner_skill
	mouse_filter = MOUSE_FILTER_IGNORE
	sheet = host.visual_texture_cache._texture("res://assets/content/barriers/workers/%s.png" % SHEETS[skill])
	if skill == "woodcutting":
		grove = host.visual_texture_cache._texture("res://assets/content/woodcutting/groves/chop-grounded.png")
		frame = 1

func strike() -> void:
	animate(0.0, 0.0)

func set_presence(value: float) -> void:
	presence = value
	visible = presence > 0.0
	self_modulate.a = smoothstep(0.0, 0.72, presence)
	slide = SLIDE_DISTANCE * (1.0 - smoothstep(0.0, 1.0, presence))
	queue_redraw()

func advance(working: bool, phase: float, age: float, delta: float) -> void:
	# Reverse in place on a quick restart. Give a hit in progress its contact frame.
	var target := 1.0 if working else 0.0
	if presence != target:
		var step := delta / ENTER_SECONDS if working else clampf(age - 0.10, 0.0, delta) / LEAVE_SECONDS
		set_presence(move_toward(presence, target, step))
	if visible:
		animate(phase, age, delta)

# Windup follows skill speed. Contact starts only when the game awards
# progress. Recovery continues on pause, but leaves time to reset the stance
# before a fast high-level cycle begins its next windup.
func _pose(phase: float, age: float) -> int:
	match skill:
		"woodcutting":
			# Return to the low ready pose once, without replaying contact.
			if age < 0.125: return 2
			if phase >= 0.92: return 3
			return 0 if phase >= 0.56 else 1
		"build":
			if age < 0.10: return 4
			if age < 0.18: return 5
			if phase >= 0.935: return 3
			if phase >= 0.63: return 2
			return 1 if phase >= 0.39 else 0
		"fight":
			if age < 0.115: return 3
			if age < 0.18: return 4
			if age < 0.235: return 5
			if phase >= 0.78: return 2
			if phase >= 0.64: return 0
			return 1 if phase >= 0.50 else 0
		"thieving":
			if age < 0.12: return 4
			if age < 0.22: return 5
			if phase >= 0.90: return 3
			if phase >= 0.64: return 2
			return 1 if phase >= 0.46 else 0
		"fishing":
			if age < 0.10: return 4
			if age < 0.20: return 5
			if phase >= 0.89: return 3
			if phase >= 0.64: return 2
			return 1 if phase >= 0.46 else 0
	return 0

func animate(phase: float, age: float, delta := 0.0) -> void:
	var next := _pose(phase, age)
	if skill == "fight" and next == 1:
		jab_age = 0.0 if frame != 1 else jab_age + delta
	elif frame == next and burst >= 0.26 and age >= 0.26: return
	frame = next
	burst = age
	queue_redraw()

func _draw() -> void:
	var fighting := skill == "fight"
	# Mirroring the worker mirrors the slide. Keep the shadow inside the list
	# and the fishing line and hit effects attached to the stationary slab.
	var offset := Vector2.LEFT * slide
	draw_set_transform(Vector2(110 if fighting else 108, 198) + offset * 0.7, 0.0, Vector2(1, 0.15))
	draw_circle(Vector2.ZERO, 68 if fighting else 82, Color(0.12, 0.07, 0.02, 0.22), true, -1, true)
	draw_set_transform(Vector2.ZERO)
	if skill == "fishing":
		var anchor: Vector2 = CONTACT[skill]
		draw_line(ROD_TIPS[frame] + offset, anchor, Color.BLACK, 4.0, true)
		draw_circle(anchor, 7.0, Color.BLACK, true, -1, true)
		draw_circle(anchor, 3.5, Color("#e0ebf0"), true, -1, true)
	draw_set_transform(offset)
	if grove != null and frame != 3:
		# Exclude the fleck in the original strike cell's left gutter.
		var gutter := 96 if frame == 2 else 8
		var source := Rect2(frame * 640 + gutter, 0, 632 - gutter, 640)
		var target := Rect2(Vector2(-6 + gutter * 0.375, -26), source.size * 0.375)
		draw_texture_rect_region(grove, target, source)
	else:
		var cell := 0 if grove != null else frame
		var origin := Vector2(cell % 3, floori(cell / 3.0)) * CELL
		var target := BOX
		if fighting:
			target = Rect2(-24, -65, 288, 288)
		elif skill == "fishing" or skill == "thieving":
			target = Rect2(0, -66, 288, 288)
		elif grove != null:
			target.position += Vector2(6, 1)
		draw_texture_rect_region(sheet, target, Rect2(origin, Vector2.ONE * CELL))
	draw_set_transform(Vector2.ZERO)
	if fighting and frame == 1:
		_draw_sparks(Vector2(180, 95), jab_age / 0.12, 0.48)
	elif burst < 0.26:
		_draw_sparks(CONTACT[skill], burst / 0.26, 0.90 if fighting else 1.0)

func _draw_sparks(contact: Vector2, t: float, spark_scale: float) -> void:
	if t >= 1.0: return
	for i in range(5):
		var direction := Vector2.RIGHT.rotated(i * 0.72 - 1.44)
		var start := contact + direction * (10 + 29 * t) * spark_scale
		draw_line(start, start + direction * (1.0 - t) * 21 * spark_scale, Color("#fff3ad"), 8 * (1.0 - t), true)
