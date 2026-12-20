extends SceneTree

const ActionArt = preload("res://scripts/ui/action_art_ui.gd")
const Main = preload("res://scripts/main.gd")
const Onboarding = preload("res://scripts/tutorial/onboarding_runtime.gd")

var failures := 0

class TapHost extends Node:
	var selected_skill_id := "fight"
	var current_screen := "skill"
	var screen_render_in_progress := true
	var starts := 0

	func _navigation_shell():
		return self

	func _tutorial_overlay_surface():
		return self

	func _action_runtime():
		return self

	func _tutorial_target_action_id() -> String:
		return "push-ups"

	func _start_action_from_card_tap(_skill: String, _action: String) -> void:
		starts += 1


func _init() -> void:
	call_deferred("_run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	var game := Main.new()
	game.activity_data_catalog.load_action_data(game)
	var saves = game._save_runtime()
	var intro = game._onboarding_runtime()
	saves._init_state()
	intro.prepare_tutorial_state()
	var fresh: Dictionary = JSON.parse_string(JSON.stringify(saves._save_payload(game._unix_now())))
	for changes in [{}, {"tutorial_active": false}, {"activity_start_count": 1},
			{"onboarding_tutorial_complete": true}, {"activity_completion_count": 1},
			{"skills": {"fight": {"xp": 1}}}, {"skills": {"fishing": {"level": 2}}},
			{"onboarding_swipe_navigation_unlocked": true}, {"onboarding_first_module_center_released": true},
			{"onboarding_fight_summary_revealed": true}, {"running_action_id": "push-ups"}, {"tutorial_step": 2}]:
		var payload := fresh.merged(changes, true)
		var resume: bool = changes.is_empty()
		saves._init_state()
		intro.onboarding_first_module_center_release_pending = true
		intro.onboarding_starter_action_completion_count = 3
		saves._restore_boot_render_save_fields(payload)
		check(not intro.onboarding_first_module_center_release_pending, "Boot retained a deferred reveal")
		check(intro.onboarding_starter_action_completion_count == 0, "Boot retained prior completions")
		check(intro.tutorial_active == resume and intro.onboarding_tutorial_complete != resume, "Boot %s" % [changes])
		intro.onboarding_first_module_center_release_pending = true
		saves._restore_onboarding_progression_from_save(payload)
		check(not intro.onboarding_first_module_center_release_pending, "Restore retained a deferred reveal")
		check(intro.tutorial_active == resume and intro.onboarding_tutorial_complete != resume, "Restore %s" % [changes])
		if resume:
			check(intro.tutorial_step == 1 and game.selected_skill_id == game.TUTORIAL_STARTER_SKILL_ID, "Resume starter")
			check(not intro.onboarding_swipe_navigation_unlocked, "Preserve first tap")
	saves._restore_onboarding_progression_from_save({"onboarding_tutorial_complete": true, "onboarding_starter_action_completion_count": 0})
	check(intro.onboarding_starter_action_completion_count == 0, "Skipping must not grant a starter completion")
	saves._restore_onboarding_progression_from_save({})
	check(not intro.tutorial_active, "Legacy saves stay graduated")
	game.free()

	# Prebuilt cards receive their material before entering the tree.
	var art := ActionArt.ActionArtAnimationRect.new()
	art.set_art_framing({})
	art.size = Vector2(188, 188)
	art.radius = 24.0
	root.add_child(art)
	check(art.material.get_shader_parameter("control_size") == art.size, "Cached portrait mask uses mounted size")
	check(art.material.get_shader_parameter("radius_px") == art.radius, "Cached portrait mask uses mounted corners")
	art.free()

	var tap := TapHost.new()
	root.add_child(tap)
	var flow := Onboarding.new(tap)
	flow.tutorial_step = 1
	flow.tutorial_active = true
	flow._activate_tutorial_target()
	flow.tutorial_active = false
	tap.screen_render_in_progress = false
	await process_frame
	check(tap.starts == 0, "Skip cancels queued tap")
	flow.tutorial_active = true
	tap.screen_render_in_progress = true
	flow._activate_tutorial_target()
	tap.selected_skill_id = "fishing"
	tap.screen_render_in_progress = false
	await process_frame
	check(tap.starts == 0, "Tap cannot transfer to another skill")
	tap.screen_render_in_progress = true
	flow._activate_tutorial_target()
	flow._activate_tutorial_target()
	tap.screen_render_in_progress = false
	await process_frame
	check(tap.starts == 1, "Only one queued tap starts an activity")
	tap.free()
	if failures == 0:
		print("tutorial-resume-ok")
	quit(int(failures > 0))
