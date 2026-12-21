extends Control

const Styles := preload("res://scripts/ui/activity_card_styles.gd")
const Recovery := preload("res://scripts/gameplay/recovery_modules.gd")
const Worker := preload("res://scripts/ui/barrier_worker.gd")
var worker: Worker
var on_right := false
var slab_origin := Vector2.ZERO
var tap: Button
const BarrierBar := preload("res://scripts/ui/clean_progress_bar.gd")
var bar: BarrierBar
var fill_motion: Tween
var percentage: Label
var hint: Label
var last_credit := -1
var impact := 1.0
var host
var skill_id: String
var action: Dictionary
var project: Dictionary
var barrier_material: String
var card_root: Control
var fracture: Control
var title: Label
var damage_state := -1
var reveal_started := false
var handoff_started := false
var elapsed := 0.0

static func height_for(data: Dictionary, _focused := true) -> float:
	var material := str((data.get("unlock_project", {}) as Dictionary).get("material", "timber"))
	var cover_clearance := 0.0 if material in ["timber", "stone"] else 96.0
	return cover_clearance + Styles.face_height_for_action(data, 360.0) + (Styles.RECOVERY_ACTIVITY_CARD_DEPTH_OFFSET.y if Recovery.uses_rest_card(data) else Styles.NORMAL_ACTIVITY_CARD_DEPTH_OFFSET.y)

func setup(host_ref, owner_skill: String, data: Dictionary, width: float, _focused := true) -> void:
	host = host_ref
	skill_id = owner_skill
	action = data
	project = data.unlock_project
	name = "Project_" + str(project.id)
	add_to_group("activity_project_panels")
	custom_minimum_size = Vector2(width, height_for(data))
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS
	barrier_material = str(project.get("material", "stone" if skill_id in ["fight", "thieving"] else "timber"))
	card_root = Control.new()
	card_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(card_root)
	card_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fracture = preload("res://scripts/ui/project_fracture.gd").new()
	fracture.setup(barrier_material, host.visual_texture_cache)
	card_root.add_child(fracture)
	on_right = host._project_runtime().worker_on_right(str(project.id))
	title = host._label(str(action.name), 60, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	title.add_theme_font_override("font", host.app_bold_font)
	title.add_theme_constant_override("outline_size", host.ACTION_CARD_TITLE_OUTLINE_SIZE)
	title.add_theme_color_override("font_outline_color", Color.BLACK)
	title.add_theme_constant_override("line_spacing", -22)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_root.add_child(title)
	worker = Worker.new()
	worker.setup(host, skill_id)
	# A remounted active tile is already in progress. Only a new start slides in.
	worker.set_presence(1.0 if host._project_runtime().active_id == str(project.id) else 0.0)
	bar = BarrierBar.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.track_color = Color("#332937")
	bar.border_width = 7.0
	bar.border_color = Color.BLACK
	bar.fill_color = ThemeStyles.skill_theme_color(skill_id, host.COLOR_BLUE)
	card_root.add_child(bar)
	percentage = _caption(52)
	hint = _caption(52)
	card_root.add_child(worker)
	tap = Button.new()
	tap.flat = true
	tap.focus_mode = Control.FOCUS_NONE
	tap.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	tap.add_to_group("feedback_help_buttons")
	tap.set_meta("inside_detail_list", true)
	for state in ["normal", "pressed", "hover", "disabled", "focus"]:
		tap.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	card_root.add_child(tap)
	tap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tap.pressed.connect(_toggle)
	resized.connect(_layout)
	host._project_runtime().changed.connect(_on_changed)
	host._project_runtime().barrier_opening.connect(_break_open)
	_layout()
	sync()

func _caption(points: int) -> Label:
	var label: Label = host._label("", points, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	label.add_theme_font_override("font", host.app_bold_font)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 12)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_root.add_child(label)
	return label

func _toggle() -> void:
	if handoff_started or reveal_started: return
	if host._skill_swipe_activity_surface()._skill_swipe_suppresses_button_action(): return
	host._project_runtime().toggle_barrier(str(project.id))

func _layout() -> void:
	if not is_instance_valid(worker): return
	# Both worker positions share the same full-width cover and text layout.
	var tall := barrier_material not in ["timber", "stone"]
	slab_origin = Vector2(0, -26)
	fracture.position = slab_origin
	fracture.size = size
	var middle := size.y * 0.5 + slab_origin.y
	var center := size.x * 0.5
	var text_width := size.x - 348.0
	var wraps: bool = host.app_bold_font.get_string_size(title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 60).x > text_width
	# Center both lines within the solid face, clear of the chipped corners.
	var title_height := 116.0 if wraps else 70.0
	var title_center := middle - 46.0
	title.size = Vector2(text_width, title_height)
	title.position = Vector2(center - text_width * 0.5, title_center - title_height * 0.5)
	var ground := minf(size.y - 17.0, middle + (237.0 if tall else 196.0))
	if skill_id in ["woodcutting", "build"]:
		ground = middle + (194.0 if tall else 147.0)
	if skill_id in ["fishing", "thieving"]:
		ground -= 33.0 if skill_id == "fishing" else 27.0
	worker.size = Vector2(215, 215)
	worker.scale = Vector2(-1 if on_right else 1, 1)
	var inset := 2.0 if skill_id == "fight" else 14.0
	worker.position = Vector2(size.x - inset if on_right else inset, ground - 199.0)
	bar.size = Vector2(maxf(120, size.x - 496), 72 if wraps else 78)
	bar.position = Vector2(center - bar.size.x * 0.5, title_center + title_height * 0.5 + (5.0 if wraps else 14.0))
	percentage.position = bar.position
	percentage.size = bar.size
	hint.position = Vector2(center - (size.x - 224) * 0.5, middle + (172 if tall else 140))
	hint.size = Vector2(size.x - 224, 76)

func _show_progress(value: float) -> void:
	bar.set_value(value)
	if value > 0.0 and value < 1.0:
		percentage.text = "%.1f%%" % value
	else:
		percentage.text = "%d%%" % floori(value)

func sync() -> void:
	if handoff_started or reveal_started: return
	var runtime = host._project_runtime()
	var credit := int(runtime.amount(str(project.id), runtime.CREDIT))
	var progress: float = runtime.fraction(action)
	if credit != last_credit:
		if is_instance_valid(fill_motion): fill_motion.kill()
		if last_credit >= 0 and credit > last_credit and is_visible_in_tree():
			impact = 0.0
			worker.strike()
			fill_motion = create_tween()
			fill_motion.tween_method(_show_progress, bar.value, progress * 100.0, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		else:
			_show_progress(progress * 100.0)
		last_credit = credit
	_update_damage(clampi(floori(progress * (fracture.last_stage() + 1)), 0, fracture.last_stage()))
	var seconds: int = runtime.seconds_left(action, SkillState.host_skill_level(host, skill_id))
	hint.visible = seconds >= int(runtime.rules.training_hint_seconds)
	hint.text = "Level up to clear faster"
	if runtime.barrier_cleared(skill_id, action) and not reveal_started and is_inside_tree():
		reveal_started = true
		tap.disabled = true
		runtime.refresh_cleared_barrier(skill_id, action)

func _break_open(owner_skill: String) -> void:
	if owner_skill != skill_id or not reveal_started or fracture.broken: return
	for element in [title, percentage, bar, hint, worker]:
		element.hide()
	fracture.position = slab_origin
	fracture.break_open(host, skill_id, on_right)

func reveal_mounted_activity() -> void:
	if handoff_started: return
	handoff_started = true
	_break_open(skill_id)
	remove_from_group("activity_project_panels")
	hide()
	queue_free()

func _update_damage(state: int) -> void:
	if state == damage_state: return
	fracture.set_stage(state, damage_state >= 0 and state > damage_state)
	damage_state = state

func _on_changed(id: String) -> void:
	if id != str(project.id): return
	var runtime = host._project_runtime()
	if not is_visible_in_tree() and not fracture.broken:
		worker.set_presence(1.0 if runtime.active_id == id else 0.0)
	if runtime.active_id == id and (not worker.visible or not is_visible_in_tree()):
		_face_barrier(runtime.worker_on_right(id))
	sync()

func _face_barrier(from_right: bool) -> void:
	if on_right == from_right: return
	on_right = from_right
	_layout()

func _process(delta: float) -> void:
	if not is_visible_in_tree(): return
	var runtime = host._project_runtime()
	var active: bool = runtime.active_id == str(project.id)
	# For a fast restart on the other side, finish sliding out before
	# mirroring the drawing. Never teleport a visible worker across the slab.
	var switching: bool = active and on_right != runtime.worker_on_right(str(project.id))
	if switching and not worker.visible:
		_face_barrier(not on_right)
		switching = false
	if impact < 0.32:
		impact = minf(0.32, impact + delta)
		if skill_id == "thieving":
			# The crowbar lifts the lower edge before the slab settles back.
			var lift := smoothstep(0.0, 0.06, impact) * (1.0 - smoothstep(0.11, 0.23, impact))
			fracture.position = slab_origin + Vector2(4 if on_right else -4, -9) * lift
		else:
			var recoil := -6.0 if skill_id == "fishing" else 7.0
			fracture.position.x = slab_origin.x + (-recoil if on_right else recoil) * sin(impact * 60.0) * (1.0 - impact / 0.32)
	if not fracture.broken:
		# Let the last strike land before the barrier shatters.
		var working := active or (reveal_started and worker.visible)
		if switching:
			worker.advance(false, 0.0, 1.0, delta * 3.0)
		else:
			worker.advance(working, runtime.phase if active else 0.0, impact, delta)
	if skill_id == "fight" and impact >= 0.32:
		var jab := clampf(worker.jab_age / 0.1, 0.0, 1.0) if worker.frame == 1 else 1.0
		fracture.position.x = slab_origin.x + (-3.0 if on_right else 3.0) * sin(jab * PI)
	elapsed += delta
	if elapsed >= (0.15 if active else 0.6):
		elapsed = 0
		sync()

func _exit_tree() -> void:
	if is_instance_valid(fill_motion): fill_motion.kill()
