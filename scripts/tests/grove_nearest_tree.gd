extends "res://scripts/tests/action_art_oct22.gd"

var evidence: Array[Dictionary]=[]

func set_next_roll(runtime,low: bool) -> void:
	for seed_value in 10000:
		runtime.rng.seed=seed_value
		var roll: float=runtime.rng.randf()*100
		if (roll<.01 if low else roll>99):
			runtime.rng.seed=seed_value
			return
	check(false,"A deterministic contact roll is available")

func check_targeting(runtime,id: String) -> void:
	var s: Dictionary=runtime.state(id)
	while s.trees.size()<3: s.trees.append(runtime.new_tree(id,s.trees))
	for tree in s.trees:
		tree.phase="standing"
		tree.age=0.0
		tree.hp=100
	s.x=450.0
	s.y=.91
	s.trees[0].x=455.0
	s.trees[0].y=.32
	s.trees[1].x=520.0
	s.trees[1].y=.85
	s.trees[2].x=140.0
	s.trees[2].y=.5
	check(runtime.nearest_standing_tree(s)==1,"Nearest uses ground depth, not spawn order or horizontal distance: "+id)
	s.trees[1].phase="stump"
	s.trees[0].phase="falling"
	check(runtime.nearest_standing_tree(s)==2,"Stumps and falling trees cannot become new targets: "+id)
	s.trees[0].phase="standing"
	s.trees[1].phase="standing"
	s.target=0
	s.phase="walking"
	s.detour=true
	s.waypoint_x=100.0
	s.waypoint_y=100.0
	runtime.active_grove_id=id
	runtime.worker_presence[id]={"alpha":1.0,"entering":false}
	game.running_skill_id="woodcutting"
	game.running_action_id=id
	runtime.advance(.01)
	check(int(s.target)==1 and not bool(s.detour),"Walking replaces a distant saved target and clears its old detour: "+id)
	s.trees[2].x=float(s.x)+15.0
	s.trees[2].y=s.y
	runtime.advance(.01)
	check(int(s.target)==2,"A nearer newly available tree is selected during the approach: "+id)
	s.phase="chopping"
	s.age=0.0
	s.contact=false
	s.target=1
	runtime.advance(.01)
	check(int(s.target)==1,"A chop already in progress keeps its tree: "+id)
	s.phase="falling"
	s.age=1.1
	s.trees[1].phase="falling"
	s.trees[1].hp=0
	game.stamina.woodcutting=0
	game.stamina_bank.woodcutting=0
	game.fishing_runtime.fish_currency=0
	runtime.advance(.01)
	check(int(s.target)==1 and s.phase=="falling","An unpaid fall is retained instead of retargeted: "+id)
	game.stamina.woodcutting=100
	check(runtime.harvest(id),"Pending fall can still be collected: "+id)
	s.x=450.0
	s.y=.8
	s.trees[0].x=460.0
	s.trees[0].y=.8
	s.trees[2].x=760.0
	s.trees[2].y=.8
	runtime.advance(.01)
	check(int(s.target)==0,"After harvest the worker chooses the closest tree, not the next slot: "+id)
	s.phase="walking"
	for tree in s.trees:
		tree.phase="stump"
		tree.age=0.0
	var before:=Vector2(float(s.x),float(s.y))
	check(runtime.nearest_standing_tree(s)==-1,"An empty grove has no available target: "+id)
	runtime.advance(.01)
	check(Vector2(float(s.x),float(s.y))==before,"Worker waits when every tree is a stump: "+id)
	s.trees[2].age=runtime.regrowth_seconds(id)
	runtime.advance(.01)
	check(s.trees[2].phase=="standing" and int(s.target)==2,"A regrown tree becomes the next available target: "+id)
	game.running_skill_id=""
	game.running_action_id=""

func audit_action_art() -> void:
	var runtime=game._grove_runtime()
	game.set_process(false)
	runtime.reset()
	for id in runtime.IDS: check_targeting(runtime,id)
	runtime.reset()
	game.set_process(true)
	await open_notes_skill("woodcutting")
	var card:=await notes_card("grove-birch")
	if card.is_empty(): quit(1); return
	await align_notes_card(card)
	var stage: Control=card.grove_stage
	var s: Dictionary=runtime.state("grove-birch")
	s.trees[0].x=160.0
	s.trees[0].y=.48
	s.trees[1].x=640.0
	s.trees[1].y=.83
	for tree in s.trees:
		tree.phase="standing"
		tree.hp=100
	game.stamina.woodcutting=100
	await capture("before-nearest-target")
	await click(stage.get_global_transform_with_canvas()*stage.world_point(450,.8),true)
	check(game.running_action_id=="grove-birch","Actual arena tap starts the production grove")
	var seen: Dictionary={}
	for frame in 1200:
		await RenderingServer.frame_post_draw
		if runtime.worker_entering("grove-birch"): continue
		if s.phase=="walking" and not seen.has("walking"):
			check(int(s.target)==1 and float(s.x)>450,"Worker approaches the closer second tree to the right")
			seen.walking=true
			evidence.append({"phase":s.phase,"target":s.target,"x":s.x,"y":s.y})
			await capture("approaching-nearest-tree")
		if s.phase=="chopping":
			check(int(s.target)==1,"Worker reaches and chops the nearer tree")
			seen.chopping=true
			evidence.append({"phase":s.phase,"target":s.target,"x":s.x,"y":s.y})
			await capture("chopping-nearest-tree")
			break
	check(seen.size()==2,"Approach and settled chopping are visible in the real game")
	var selected: Dictionary=s.trees[int(s.target)]
	selected.chops=0
	runtime.axe_xp=0
	s.age=0.0
	s.contact=false
	# A leftover pre-update miss timer must not draw text either.
	s.miss_age=0.0
	set_next_roll(runtime,false)
	for frame in 600:
		await RenderingServer.frame_post_draw
		if int(selected.chops)==0: continue
		check(selected.phase=="standing" and int(selected.chops)==1,"A real unsuccessful contact leaves the tree standing")
		evidence.append({"phase":"contact","chops":selected.chops,"chance":runtime.felling_chance("grove-birch",selected)})
		var image:=root.get_texture().get_image()
		check(image.get_size()==Vector2i(1080,1920),"Contact proof is the raw production viewport")
		image.save_png(capture_dir+"/contact-without-miss.png")
		break
	check(int(selected.chops)==1,"The first visible swing was recorded")
	set_next_roll(runtime,true)
	var fall_seen:=false
	var felled_before: int=runtime.felled
	for frame in 900:
		await RenderingServer.frame_post_draw
		if selected.phase=="falling" and float(selected.age)>.7 and not fall_seen:
			fall_seen=true
			check(int(selected.chops)==2,"The second contact can fell a tree before its former hit count")
			evidence.append({"phase":"falling","chops":selected.chops})
			var image:=root.get_texture().get_image()
			check(image.get_size()==Vector2i(1080,1920),"Fall proof is the raw production viewport")
			image.save_png(capture_dir+"/successful-roll-falling.png")
		if runtime.felled>felled_before:
			await capture("harvest-after-fall")
			break
	check(fall_seen and runtime.felled==felled_before+1,"Visible roll, fall and harvest complete once")
	game._action_runtime()._stop_running_action("woodcutting","grove-birch")
	await click(stage.axe_button.get_global_rect().get_center(),true)
	check(stage.shop.visible,"Actual axe button opens the upgrade shop")
	await click(stage.shop.component_point("grip"),true)
	check(stage.shop.selected_kind=="grip" and stage.shop.effect_label.text=="Felling +2%","Grip describes its current felling bonus")
	await capture("grip-felling-upgrade")
	var output:=FileAccess.open(capture_dir+"/result.json",FileAccess.WRITE)
	output.store_string(JSON.stringify({"failures":failures,"evidence":evidence}))
	output.close()
	print("GROVE_NEAREST_TREE failures=",JSON.stringify(failures))
	game._app_lifecycle_runtime()._prepare_for_shutdown()
	quit(0 if failures.is_empty() else 1)
