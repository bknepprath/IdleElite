extends SceneTree

# Regenerate the Queue, Workshop and XP lamp buttons from the shared renderer.
const Game = preload("res://scripts/main.gd")
const QueueUI = preload("res://scripts/ui/activity_queue_surface.gd")
const Styles = preload("res://scripts/ui/paper_button_styles.gd")
const Lamp = preload("res://scripts/seasonal/xp_lamp.gd")
const SkillTheme = preload("res://scripts/ui/theme_styles.gd")
var page := Theme.new()


func _init() -> void:
	for color in [QueueUI.QUEUE_SET_BUTTON_COLOR, QueueUI.QUEUE_CLEAR_BUTTON_COLOR]:
		add_pair(color)
		add_icon((color as Color).lightened(QueueUI.MODULE_UTILITY_BUTTON_HOVER_LIGHTEN))
	add_icon(QueueUI.QUEUE_SET_BUTTON_COLOR, false, Game.COLOR_BLUE)
	for color in [Lamp.GOLD, Lamp.PLAY_COLOR, Lamp.CANCEL_COLOR, Lamp.MODE_COLOR]:
		add_pair(color)
	for color in SkillTheme.SKILL_THEME_COLORS.values():
		add_pair(color)
	var path := Styles.BUTTON_PAGE
	if ResourceLoader.exists(path) and matches(load(path) as Theme):
		print("Matched ", page.get_icon_list(Styles.BUTTON_TYPE).size(), " activity button textures including mipmaps")
	elif "--check" in OS.get_cmdline_user_args():
		push_error("Rebuild " + path + " with scripts/art/bake_activity_buttons.gd")
		quit(1)
		return
	else:
		var err := ResourceSaver.save(page, path, ResourceSaver.FLAG_COMPRESS)
		if err != OK:
			push_error("Cannot save %s (%s)" % [path, error_string(err)])
			quit(1)
			return
		print("Saved ", page.get_icon_list(Styles.BUTTON_TYPE).size(), " activity button textures")
	quit(0)


func add_pair(color: Color) -> void:
	add_icon(color)
	add_icon(color, true)


func add_icon(color: Color, pressed := false, outline := Game.COLOR_INK) -> void:
	var radius := QueueUI.MODULE_UTILITY_BUTTON_RADIUS
	var image := Styles.chunky_button_image(color, radius, pressed, outline)
	image.generate_mipmaps()
	page.set_icon(Styles.chunky_texture_key(color, radius, pressed, outline), Styles.BUTTON_TYPE, ImageTexture.create_from_image(image))


func matches(previous: Theme) -> bool:
	var names := page.get_icon_list(Styles.BUTTON_TYPE)
	if previous == null or previous.get_icon_list(Styles.BUTTON_TYPE).size() != names.size(): return false
	for key in names:
		if not previous.has_icon(key, Styles.BUTTON_TYPE): return false
		var old := previous.get_icon(key, Styles.BUTTON_TYPE).get_image()
		var fresh := page.get_icon(key, Styles.BUTTON_TYPE).get_image()
		if old.get_size() != fresh.get_size() or old.get_data() != fresh.get_data(): return false
	return true
