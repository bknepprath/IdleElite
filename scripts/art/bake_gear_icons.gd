extends SceneTree

# Rebuild after changing a gear sheet, cell assignment or shiny palette.
const Gear := preload("res://scripts/gameplay/arena_gear.gd")
const Art := preload("res://scripts/ui/arena_gear_art.gd")


func _init() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://docs/activity-database.json"))
	var gear := Gear.new(null)
	gear.configure(data.global_rules.arena_gear)
	var updated := 0
	for variant in Art.PAGES:
		var folder := Art.ICON_DIR.path_join(variant)
		var err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
		if err != OK:
			push_error(error_string(err))
			quit(1)
			return
		for action in gear.arenas:
			var path := Art.page_path(action, variant)
			var page := Theme.new()
			for key in gear.arenas[action]:
				var item: Dictionary = gear.items[key]
				page.set_icon(Art.icon_name(item), Art.ICON_TYPE, gear.art.make_variant(item, variant))
			if ResourceLoader.exists(path) and _same_page(load(path) as Theme, page): continue
			err = ResourceSaver.save(page, path, ResourceSaver.FLAG_COMPRESS)
			if err != OK:
				push_error("Cannot save %s (%s)" % [path, error_string(err)])
				quit(1)
				return
			updated += 1
	print("Arena icon pages ", gear.arenas.size() * Art.PAGES.size(), " updated ", updated)
	quit(0)


func _same_page(previous: Theme, page: Theme) -> bool:
	if previous == null: return false
	var names := page.get_icon_list(Art.ICON_TYPE)
	if names.size() != previous.get_icon_list(Art.ICON_TYPE).size(): return false
	for icon in names:
		if not previous.has_icon(icon, Art.ICON_TYPE): return false
		var old := previous.get_icon(icon, Art.ICON_TYPE).get_image()
		var fresh := page.get_icon(icon, Art.ICON_TYPE).get_image()
		if old.get_size() != fresh.get_size() or old.get_data() != fresh.get_data(): return false
	return true
