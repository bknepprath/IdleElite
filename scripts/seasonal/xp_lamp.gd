extends "res://scripts/ui/skill_choice.gd"

const LAMP := "res://assets/content/events/christmas/xp-lamp.png"
const PLAY_COLOR := Color("#5eae38")
const GOLD := Color("#f6a926")
const MODE_COLOR := Color("#ae3862")
var shown_xp: Dictionary = {}
var selected: Callable


# A saved lamp belongs to the player even after the Workshop closes.
class LampLink extends MarginContainer:
	var button := preload("res://scripts/ui/raised_icon_button.gd").new()

	func _init(game, in_building := false) -> void:
		size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		button.name = "BuildingLamp" if in_building else "InventoryLamp"
		button.custom_minimum_size = Vector2(780, 132) if in_building else Vector2(628, 119)
		if in_building:
			preload("res://scripts/ui/ui_layout.gd").padding(self, 0, 24, 0, 19)
			button.font_size = 60
			button.add_to_group("skill_header_controls")
		button.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		button.setup(game, "", GOLD, game.christmas.open_lamp.bind(game, button), in_building)
		add_child(button)
		game.christmas.lamp_access_changed.connect(_refresh.bind(game, in_building))
		_refresh(game, in_building)

	func _refresh(game, in_building: bool) -> void:
		var count: int = game.christmas.lamps
		visible = count > 0 and not (in_building and game.actions_by_key.has(game._action_key("build", game.christmas.ACTION_ID)))
		if not visible: return
		if not button.picture: button.picture = game.visual_texture_cache._texture_or_visual_fallback(LAMP)
		button.caption = "Open XP lamp" if count == 1 else "Open XP lamp (%d)" % count
		button.queue_redraw()


func setup(game, source: Control, callback: Callable) -> void:
	selected = callback
	begin(game, source, "build", "ChristmasLamp", "LampReward")
	var header := HBoxContainer.new()
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	header.add_theme_constant_override("separation", 34)
	header.add_child(image_icon(game, LAMP, 204))
	header.add_child(outlined(game, "Choose a skill", 84))
	stack.add_child(header)
	for skill in host.skill_defs:
		var id := str(skill.id)
		var amount: int = host.christmas.lamp_xp(host, id)
		if amount <= 0: continue
		var button := add_skill(skill, "+%d XP" % amount, "Lamp_", 220)
		shown_xp[id] = amount
		button.pressed.connect(_claim.bind(id))
	add_cancel("CancelLamp")


func _claim(id: String) -> void:
	if closing or host.christmas.lamps <= 0: return
	var amount: int = host.christmas.lamp_xp(host, id)
	if amount != shown_xp[id]:
		shown_xp[id] = amount
		buttons[id].text = "+%d XP" % amount
		return
	close()
	var granted: int = host.christmas.redeem(host, id)
	if granted <= 0: return
	if selected.is_valid(): selected.call()
	show_reward(id, "+%d XP" % granted, 98)
