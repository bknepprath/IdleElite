extends "res://scripts/ui/skill_choice.gd"

var lens
var choices := {}
var bonus := ""


func setup(game, source: Control, skill: String) -> void:
	begin(game, source, skill, "MedalLens", "LensReward")
	lens = host._production_runtime().lens
	var minutes := roundi(float(lens.rules.training_seconds) / 60.0)
	bonus = "+%d%% medal XP" % roundi(float(lens.rules.medal_xp_bonus) * 100.0)
	var header := HBoxContainer.new()
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	header.add_theme_constant_override("separation", 12)
	header.add_child(image_icon(host, host.material_runtime.icon_path("lens"), 164))
	header.add_child(outlined(host, "Use 1 lens", 84))
	stack.add_child(header)
	stack.add_child(outlined(host, "%s for %d min of training" % [bonus, minutes], 52))
	for entry: Dictionary in host.skill_defs:
		var id := str(entry.id)
		var button := add_skill(entry, "Use", "Lens_", 202)
		button.pressed.connect(_choose.bind(id))
		choices[id] = button
		_update(id, lens.seconds_left(id))
	lens.time_changed.connect(_update)
	add_cancel("CancelLens")


func _update(id: String, seconds: int) -> void:
	if not choices.has(id): return
	var button: Button = choices[id]
	var label: Label = buttons[id]
	var blocked: bool = seconds > 0 or not lens.has_medals_left(id)
	label.text = GameFormatting.countdown(seconds) if seconds > 0 else ("Max" if blocked else "Use")
	button.disabled = blocked
	button.self_modulate = Color.WHITE.darkened(0.35) if blocked else Color.WHITE
	button.modulate = Color(0.77, 0.80, 0.86) if blocked else Color.WHITE
	button.accessibility_name = "%s, %s" % [SkillState.skill_name(host.skill_defs, id), label.text]


func _choose(id: String) -> void:
	if closing: return
	if not lens.use(id):
		if host.material_runtime.amount("lens") < 1: close()
		else: _update(id, lens.seconds_left(id))
		return
	close()
	show_reward(id, bonus, 78, true)
