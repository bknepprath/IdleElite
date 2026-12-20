extends "res://scripts/tests/action_art_oct22.gd"

const Appearance=preload("res://scripts/ui/axe_appearance.gd")
var hold_low_stamina:=false
var purchases: Array[Dictionary]=[]

func part_point(shop: Control,kind: String) -> Vector2:
	return shop.component_point(kind)

func audit_action_art() -> void:
	var runtime=game._grove_runtime()
	runtime.reset()
	for material in game.material_runtime.material_defs: game.material_runtime.set_amount(str(material),100000)
	await open_notes_skill("woodcutting")
	var card:=await notes_card("grove-birch")
	if card.is_empty(): quit(1); return
	await align_notes_card(card)
	var stage: Control=card.grove_stage
	await click(stage.axe_button.get_global_rect().get_center(),true)
	var shop: Control=stage.shop
	check(shop.visible,"Actual axe button opens the shop")
	await capture("shop-level-0")
	for target in [1,4,8]:
		for kind in ["head","handle","grip","sharpening","gem"]:
			await click(part_point(shop,kind),true)
			check(shop.selected_kind==kind,"Generated part remains selectable: "+kind)
			while int(runtime.upgrades[kind])<target:
				var before: Dictionary=runtime.upgrades.duplicate()
				var cost: Dictionary=runtime.upgrade_cost(kind)
				var owned: float=game.material_runtime.amount(str(cost.id))
				await click(shop.purchase_button.get_global_rect().get_center(),true)
				check(int(runtime.upgrades[kind])==int(before[kind])+1,"Real purchase updates equipped component: "+kind)
				check(game.material_runtime.amount(str(cost.id))==owned-float(cost.amount),"Visual change retains exact upgrade payment")
				for other in runtime.KINDS:
					if other!=kind: check(runtime.upgrades[other]==before[other],"Other component levels remain independent")
				purchases.append({"part":kind,"level":runtime.upgrades[kind],"rank":Appearance.rank_for_level(int(runtime.upgrades[kind]))})
				if runtime.upgrades==before: break
		await click(part_point(shop,"gem"),true)
		await capture("shop-level-"+str(target))
	var paid_levels: Dictionary=runtime.upgrades.duplicate()
	for kind in runtime.KINDS: await click(part_point(shop,kind),true)
	check(runtime.upgrades==paid_levels,"Selecting parts never equips an unpurchased preview")
	var saved: Dictionary=runtime.for_save()
	runtime.restore(JSON.parse_string(JSON.stringify(saved)))
	check(runtime.upgrades==paid_levels,"Equipped component appearance survives save restoration")
	await click(shop.close_button.get_global_rect().get_center(),true)
	var s: Dictionary=runtime.state("grove-birch")
	s.trees[0].x=160.0
	s.trees[0].y=.48
	s.trees[1].x=640.0
	s.trees[1].y=.83
	game.stamina.woodcutting=100
	await click(stage.get_global_transform_with_canvas()*stage.world_point(450,.8),true)
	var chop_poses: Dictionary={}
	for frame in 1200:
		await RenderingServer.frame_post_draw
		if s.phase not in ["chopping","falling"]: continue
		var ratio: float=float(s.age)/runtime.swing_seconds("grove-birch")
		var pose:=2 if s.phase=="falling" else (0 if ratio<.5 else (1 if ratio<.72 else 2))
		if not chop_poses.has(pose):
			chop_poses[pose]=true
			await capture("equipped-chopping-"+str(pose))
		if chop_poses.size()==3: break
	check(chop_poses.size()==3,"Upgraded axe renders windup, contact and follow-through in the production animation")
	game.fishing_runtime.fish_currency=0
	game.fishing_runtime.set_auto_eat_fish_enabled_for_skill(game,"woodcutting",false)
	process_frame.connect(func():
		if hold_low_stamina:
			game.stamina.woodcutting=0
			game.stamina_bank.woodcutting=0
	)
	hold_low_stamina=true
	await settle(.12)
	check(bool(s.get("resting",false)),"Insufficient stamina enters the rest animation")
	var paused_age: float=s.age
	var paused_position:=Vector2(float(s.x),float(s.y))
	var paused_chops: int=s.trees[int(s.target)].get("chops",0)
	var paused_felled: int=runtime.felled
	var seen: Dictionary={}
	for tick in 900:
		await RenderingServer.frame_post_draw
		var frame:=Appearance.rest_frame(float(s.get("rest_age",0)))
		if not seen.has(frame):
			seen[frame]=true
			var image:=root.get_texture().get_image()
			check(image.get_size()==Vector2i(1080,1920),"Rest pose proof is the raw main viewport")
			image.save_png(capture_dir+"/rest-pose-"+str(frame)+".png")
		if seen.size()==6: break
	check(seen.size()==6,"All six lean and brow-wipe poses render")
	check(is_equal_approx(float(s.age),paused_age) and Vector2(float(s.x),float(s.y))==paused_position,"Rest pauses action time and movement")
	check(int(s.trees[int(s.target)].get("chops",0))==paused_chops and runtime.felled==paused_felled,"Rest neither adds attempts nor grants free harvests")
	check(game.running_action_id=="grove-birch","The grove remains active while resting")
	hold_low_stamina=false
	game.stamina.woodcutting=100
	await settle(.22)
	check(not bool(s.get("resting",false)),"Rest ends automatically once stamina can cover the harvest")
	await capture("resumed-chopping")
	game._action_runtime()._stop_running_action("woodcutting","grove-birch")
	await settle(.4)
	check(runtime.worker_opacity("grove-birch")==0,"Stopping still fades the worker out")
	var output:=FileAccess.open(capture_dir+"/result.json",FileAccess.WRITE)
	output.store_string(JSON.stringify({"failures":failures,"purchases":purchases,"rest_frames":seen.keys()}))
	output.close()
	print("AXE_APPEARANCE_REST failures=",JSON.stringify(failures))
	game._app_lifecycle_runtime()._prepare_for_shutdown()
	quit(0 if failures.is_empty() else 1)
