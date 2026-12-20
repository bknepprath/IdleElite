extends "res://scripts/tests/action_art_oct22.gd"

# Foot positions on the original drawings, in the 1080px viewport. Keep
# these independent of the attachment table. The prone feet overlap.
const FOOT_CONTACTS := {
	"guard": [Vector2i(-26,20), Vector2i(14,24)],
	"jab": [Vector2i(-21,24), Vector2i(19,24)],
	"uppercut": [Vector2i(28,1), Vector2i(9,-12)],
	"thrown": [Vector2i(-18,-20)],
	"landed": [Vector2i(-45,-17)],
	"fall-1": [Vector2i(28,20), Vector2i(-16,24)],
	"fall-2": [Vector2i(30,24), Vector2i(-14,24)],
	"fall-3": [Vector2i(23,24), Vector2i(-16,24)],
	"fall-4": [Vector2i(29,20), Vector2i(-15,24)],
	"fall-5": [Vector2i(37,20), Vector2i(-2,24)],
	"fall-6": [Vector2i(44,21)],
	"recovering": [Vector2i(29,20), Vector2i(-15,24)],
}


func quick_tap(point: Vector2) -> void:
	for down in [true,false]:
		var event:=InputEventScreenTouch.new()
		event.index=0
		event.position=point
		event.pressed=down
		root.push_input(event,true)
		await process_frame

func audit_action_art() -> void:
	create_timer(100.0).timeout.connect(func(): quit(1))
	while not game.save_restore_complete or game._boot_warmup_runtime().active or game._navigation_shell().screen_render_in_progress:
		await process_frame
	game._audio_director().music_muted = true
	game._audio_director().sfx_muted = true
	game._audio_director()._apply_audio_bus_volumes()
	AudioServer.set_bus_mute(0, true)
	check(AudioServer.is_bus_mute(0) and AudioServer.get_driver_name() == "Dummy", "Muted game")
	await settle(1.25)
	if game.current_screen != "menu":
		game.current_screen = "menu"
		await game._navigation_shell()._render_screen()
		await settle(0.8)
	for material in game.material_runtime.material_defs: game.material_runtime.set_amount(str(material),1000)
	var projects = game._project_runtime()
	for definition in projects.definitions.values():
		projects.work[str(definition.project.id)] = {projects.CREDIT: projects.FULL}
	var runtime=game._grove_runtime()
	runtime.reset()
	runtime.rng.seed=625
	await open_notes_skill("woodcutting")
	for id in runtime.IDS:
		var card:=await notes_card(id)
		if card.is_empty():
			quit(1)
			return
		await align_notes_card(card)
		var stage: Control=card.grove_stage
		check(not card.bg.visible,"No rectangular ground background")
		for child in card.pop.get_parent().get_children():
			if child.name in ["NormalActivityCardBackFace","NormalActivityCardPrismConnectors"]:
				check(not child.visible,"No surrounding rectangular shell")
		check(stage.axe_button.size==Vector2(148,148),"Compact Lv circle retains a generous touch target")
		for widget in stage.arena_widgets:
			check(is_equal_approx(widget.title_label.position.y,widget.value_label.position.y),"Upgrade name and value share one row")
			check(widget.title_label.position.x>=12 and widget.value_label.position.x+widget.value_label.size.x<=widget.size.x-12,"Upgrade row fits without wrapping or clipping")
			check(widget.normal_style.bg_color.is_equal_approx(ThemeStyles.skill_theme_color("woodcutting",Color.WHITE)),"Arena upgrades use the actual woodcutting theme color")
		await capture(id+"-inactive")
	var card:=await notes_card("grove-birch")
	await align_notes_card(card)
	var stage: Control=card.grove_stage
	var state: Dictionary=runtime.state("grove-birch")
	runtime.axe_xp=20*11*11
	stage.queue_redraw()
	await settle(.1)
	check(runtime.axe_level()==12,"Two-digit badge fixture uses level 12")
	await capture("axe-lv-12")
	runtime.axe_xp=0
	game.stamina.woodcutting=100
	var before: int=runtime.felled
	var point: Vector2=stage.get_global_transform_with_canvas()*stage.world_point(450,.91)
	await quick_tap(point)
	await settle(.12)
	check(game.running_action_id=="grove-birch","Oval starts through actual input")
	check(runtime.worker_opacity("grove-birch")>0 and runtime.worker_opacity("grove-birch")<1,"Worker fades in")
	check(is_equal_approx(float(state.x),450) and is_equal_approx(float(state.y),.91),"Worker enters front center before walking")
	check(runtime.felled==before,"Fade-in cannot grant a harvest")
	await capture("worker-fading-in")
	await settle(.55)
	check(runtime.worker_opacity("grove-birch")==1 and not runtime.worker_entering("grove-birch"),"Worker fully appears and starts walking")
	await capture("worker-walking")
	game._action_runtime()._stop_running_action("woodcutting","grove-birch")
	await settle(.12)
	check(runtime.worker_opacity("grove-birch")>0 and runtime.worker_opacity("grove-birch")<1,"Worker fades out")
	await capture("worker-fading-out")
	await settle(.45)
	check(runtime.worker_opacity("grove-birch")==0,"Inactive worker disappears")
	await capture("worker-inactive")
	await quick_tap(point)
	await settle(.12)
	check(is_equal_approx(float(state.x),450) and is_equal_approx(float(state.y),.91),"Reactivation returns to front center")
	await capture("worker-returning")
	await settle(.6)
	for button in stage.arena_buttons: await click(button.get_global_rect().get_center(),true)
	check(runtime.tree_capacity("grove-birch")==3 and runtime.regrowth_seconds("grove-birch")<20 and runtime.rare_chance("grove-birch")==12,"Clearer three-row controls buy their actual capacity, regrowth and rarity upgrades")
	await capture("grove-upgrades-purchased")
	await click(stage.axe_button.get_global_rect().get_center(),true)
	check(stage.shop.visible,"Smaller LV badge still opens the component shop")
	await click(stage.shop.close_button.get_global_rect().get_center(),true)
	check(not stage.shop.visible,"Component shop still closes")
	await open_notes_skill("fight")
	await check_regen_tip()
	await check_arena_portraits()
	await check_worn_gear()
	game._rockslide_runtime().reset()
	game.stamina.fight=100
	card=await notes_card("clear-rockslide")
	await align_notes_card(card)
	stage=card.rockslide_stage
	check(not is_instance_valid(card.get("medal")),"Rockslide has no medal control")
	for index in 3:
		var button: Button=stage.buttons[index]
		var title: Label=button.get_node("UpgradeName")
		var value: Label=button.get_node("UpgradeEffect")
		check(absf((title.position.x+value.position.x+value.size.x)*.5-button.size.x*.5)<1,"Upgrade name and value centered together")
		var icon: TextureRect=stage.price_icons[index]
		var price: Label=stage.price_labels[index]
		check(absf((icon.position.x+price.position.x+price.size.x)*.5-button.size.x*.5)<1,"Material icon and price centered together")
	await capture("rockslide-ready")
	await quick_tap(card.pop.get_global_rect().position+Vector2(450,280))
	var poses: Dictionary={}
	for frame in 900:
		await RenderingServer.frame_post_draw
		var pose: int=stage.animation_frame()
		if pose in [0,3,4,5,7] and not poses.has(pose):
			poses[pose]=true
			root.get_texture().get_image().save_png(capture_dir+"/rockslide-pose-"+str(pose)+".png")
		if poses.size()==5: break
	check(poses.size()==5,"Slower draw, release, recoil and recovery all appear")
	await click(stage.buttons[1].get_global_rect().get_center(),true)
	check(int(game._rockslide_runtime().upgrades.speed)==1,"Centered Speed button buys an upgrade")
	await capture("rockslide-speed-upgraded")
	print("ARENA_POLISH failures=",JSON.stringify(failures))
	var report:=FileAccess.open(capture_dir+"/result.json",FileAccess.WRITE)
	report.store_string(JSON.stringify({"failures":failures}))
	report.close()
	game._app_lifecycle_runtime()._prepare_for_shutdown()
	game.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)


func check_regen_tip() -> void:
	# Sampling the value alone would miss a minimum length in the draw code.
	var gauge = game._skill_detail_surface().detail_regen_circle
	var previous_stamina: float = game.stamina.fight
	var previous_bank: float = game.stamina_bank.fight
	var running: bool = game.is_processing()
	game.set_process(false)
	game.stamina.fight = 25.0
	var samples := {}
	for fraction in [0.0, 0.0002, 0.005, 1.0]:
		game.stamina_bank.fight = fraction * SkillState.STAMINA_REGEN_SECONDS
		gauge.sync_for_skill(game, "fight", true)
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		var center: Vector2 = gauge.size * 0.5
		var screen: Transform2D = gauge.get_global_transform_with_canvas()
		samples[fraction] = {}
		for distance in [0, 2, 16]:
			var point := Vector2i(screen * (center + Vector2(distance, -center.y * 0.945)))
			samples[fraction][distance] = frame.get_pixelv(point)
	game.stamina.fight = previous_stamina
	game.stamina_bank.fight = previous_bank
	gauge.sync_for_skill(game, "fight", true)
	game.set_process(running)
	var blank: Dictionary = samples[0.0]
	var full: Dictionary = samples[1.0]
	var first_ink := absf(samples[0.0002][0].g - blank[0].g)
	check(blank[2] != full[2] and blank[16] != full[16], "Stamina ring sample points inside its stroke")
	check(first_ink > 0.0 and first_ink < 0.4 * absf(full[0].g - blank[0].g), "First pixel fades in at twelve")
	check(absf(samples[0.005][2].g - full[2].g) < 0.20, "Four-pixel stroke at half a percent")
	check(samples[0.005][16] == blank[16], "No minimum segment at low stamina progress")


func check_arena_portraits() -> void:
	for id in game._fighting_runtime().gear.arenas:
		var card := await notes_card(id)
		if card.is_empty(): continue
		await align_notes_card(card)
		var arena = card.blue_guy_chicken_stage
		check(not arena.active and arena.cover_open_amount == 0.0, "Closed cover on " + id)
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		check(frame.get_size() == Vector2i(1080,1920), "Portrait viewport")
		check(frame.save_png(capture_dir + "/" + id + "-idle.png") == OK, "Save " + id)
		var corners: PackedVector2Array = arena._diamond_arena_points()
		var screen: Transform2D = arena.get_global_transform_with_canvas()
		for side in range(corners.size()):
			var start := screen * corners[side]
			var finish := screen * corners[(side + 1) % corners.size()]
			# The floor's outside half can survive even when the portrait
			# paints over the inside half. Check both sides of the stroke.
			var normal := (finish - start).normalized().orthogonal()
			for sample in range(4, 17):
				var center := start.lerp(finish, sample / 20.0)
				for offset in [-1.5, 1.5]:
					var point := Vector2i(center + normal * float(offset))
					var ink := Rect2i(Vector2i.ZERO, frame.get_size()).has_point(point) and frame.get_pixelv(point).v < 0.22
					check(ink, "%s outline on edge %d at %s" % [id, side, point])


func check_worn_gear() -> void:
	var gear = game._fighting_runtime().gear
	var previous: Dictionary = gear.for_save()
	gear.reset()
	for key in ["fight-vampires:charm", "fight-dragons:companion", "fight-guys:cape", "fight-chickens:cap",
			"fight-guys:gloves", "fight-chickens:boots", "fight-dragons:shield"]:
		check(gear.collect(key, gear.SHINY), "Collect " + key)
		gear.toggle_color(key)
	var card := await notes_card("fight-giants")
	await align_notes_card(card)
	game.stamina.fight = 100.0
	await click(card.pop.get_global_rect().get_center(), true)
	await settle(0.7)
	var stage = card.blue_guy_chicken_stage
	check(stage.active and gear.equipped.size() == 7, "Start Giants wearing every type")
	var running: bool = game.is_processing()
	game.set_process(false)
	stage.set_process(false)
	for giant in stage.chickens:
		giant.pos = Vector2(0.18, 0.48)
		giant.render_pos = giant.pos
	stage.hero_pos = Vector2(0.45, 0.55)
	stage.hero_facing = 1
	stage.companion_side = 1.0
	stage.hero_attack_timer = 0.0
	stage.hero_attack_is_uppercut = false
	stage.hero_attack_dir = Vector2.RIGHT
	stage.hero_purple_buff_punches = 0
	stage.hero_attack_purple_buffed = false
	await _check_outfit_frame(stage, gear, "guard")
	stage.hero_attack_timer = 0.13
	await _check_outfit_frame(stage, gear, "jab")
	stage.hero_attack_timer = 0.22
	stage.hero_attack_is_uppercut = true
	await _check_outfit_frame(stage, gear, "uppercut")
	stage._start_hero_toss(Vector2(0.20, 0.55))
	stage._step_hero_toss(0.19)
	await _check_outfit_frame(stage, gear, "thrown")
	stage._step_hero_toss(0.36)
	await _check_outfit_frame(stage, gear, "landed")
	stage._step_hero_toss(stage.GIANT_TOSS_DURATION)
	stage.hero_pos = stage.HERO_START
	stage.hero_facing = -1
	stage.companion_side = -1.0
	stage.hero_hp = 0.0
	for index in 6:
		stage.hero_ko_timer = stage.HERO_KO_DURATION - (index + 0.5) * stage.HERO_KO_FALL_SECONDS / 6.0
		await _check_outfit_frame(stage, gear, "fall-" + str(index + 1))
	stage.hero_ko_timer = stage.HERO_KO_STAND_SECONDS * 0.5
	await _check_outfit_frame(stage, gear, "recovering")
	gear.toggle("fight-dragons:shield")
	await _check_outfit_frame(stage, gear, "gloves-recovering")
	stage.hero_ko_timer = 0.0
	stage.hero_hp = stage._hero_max_hp()
	await _check_outfit_frame(stage, gear, "gloves-guard")
	stage.set_process(true)
	game.set_process(running)
	game._action_runtime()._stop_running_action("fight", "fight-giants")
	gear.restore(previous)
	await settle(0.3)


func _check_outfit_frame(stage, gear, label: String) -> void:
	# Freeze just this pose in the active card. Changing only one item's
	# palette must change visible pixels on the fighter, even when prone.
	stage.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	var center: Vector2 = stage.get_global_transform_with_canvas() * stage._norm_to_stage(stage.hero_pos)
	var region := Rect2i(Vector2i(center) - Vector2i(120, 162), Vector2i(240, 226))
	check(frame.get_size() == Vector2i(1080, 1920), "Gear viewport")
	check(frame.save_png(capture_dir + "/worn-" + label + ".png") == OK, "Save " + label)
	await process_frame
	await RenderingServer.frame_post_draw
	check(not _palette_changed(frame, root.get_texture().get_image(), region), "Stable pose " + label)
	for key in gear.equipped.values():
		gear.toggle_color(key)
		await process_frame
		await RenderingServer.frame_post_draw
		var next := root.get_texture().get_image()
		check(_palette_changed(frame, next, region), "Visible %s during %s" % [key, label])
		if key == gear.equipped.boots:
			for foot in FOOT_CONTACTS.get(label, []):
				var toe := Rect2i(Vector2i(center) + foot - Vector2i(6,6), Vector2i(12,12))
				check(_palette_changed(frame, next, toe), "Boot on foot %s during %s" % [foot, label])
		frame = next


func _palette_changed(before: Image, after: Image, region: Rect2i) -> bool:
	if not Rect2i(Vector2i.ZERO, before.get_size()).encloses(region): return false
	var changed := 0
	for y in range(region.position.y, region.end.y):
		for x in range(region.position.x, region.end.x):
			var diff := after.get_pixel(x, y) - before.get_pixel(x, y)
			if absf(diff.r) + absf(diff.g) + absf(diff.b) > 0.12:
				changed += 1
				if changed >= 18: return true
	return false
