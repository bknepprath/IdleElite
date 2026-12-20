extends SceneTree

var failures: Array[String]=[]
var game
const Appearance=preload("res://scripts/ui/axe_appearance.gd")
const Geometry=preload("res://scripts/gameplay/grove_geometry.gd")

func _init() -> void: call_deferred("run")

func check(ok: bool,message: String) -> void:
	if not ok: failures.append(message); push_error(message)

func force_roll(runtime,low: bool) -> void:
	for seed_value in 10000:
		runtime.rng.seed=seed_value
		var roll: float=runtime.rng.randf()*100
		if (roll<.01 if low else roll>99):
			runtime.rng.seed=seed_value
			return
	check(false,"Deterministic low/high roll exists")

func swing(runtime,s: Dictionary,low: bool) -> void:
	s.phase="chopping"
	s.age=runtime.swing_seconds("grove-birch")*.54-.01
	s.contact=false
	force_roll(runtime,low)
	runtime.advance(.02)

func check_close_trees(runtime,id: String) -> void:
	for dt in [1.0/60.0,.1]:
		runtime.reset()
		var s: Dictionary=runtime.state(id)
		runtime.active_grove_id=id
		runtime.worker_presence[id]={"alpha":1.0,"entering":false}
		game.running_skill_id="woodcutting"
		game.running_action_id=id
		game.stamina.woodcutting=100
		s.x=450.0
		s.y=.9
		for i in s.trees.size():
			s.trees[i].phase="standing" if i<2 else "stump"
			s.trees[i].x=370.0+160*i
			s.trees[i].y=.9
		for frame in ceili(4.0/dt):
			runtime.advance(dt)
			if s.swings>0: break
		check(s.swings>0 and s.trees[0].chops==1,"Worker strikes one of two equidistant trees in "+id+" dt="+str(dt))

func check_rest(runtime,id: String) -> void:
	runtime.reset()
	var s: Dictionary=runtime.state(id)
	runtime.active_grove_id=id
	runtime.worker_presence[id]={"alpha":1.0,"entering":false}
	game.running_skill_id="woodcutting"
	game.running_action_id=id
	game.fishing_runtime.fish_currency=0
	game.fishing_runtime.set_auto_eat_fish_enabled_for_skill(game,"woodcutting",false)
	game.stamina.woodcutting=0
	game.stamina_bank.woodcutting=0
	var position:=Vector2(float(s.x),float(s.y))
	runtime.advance(.1)
	check(bool(s.get("resting",false)) and Vector2(float(s.x),float(s.y))==position,"Low stamina pauses walking: "+id)
	s.trees[1].phase="stump"
	s.trees[1].age=runtime.regrowth_seconds(id)-.05
	runtime.advance(.1)
	check(s.trees[1].phase=="standing" and bool(s.resting),"Trees continue regrowing while the worker rests: "+id)
	var cost: float=game._action_runtime()._effective_stamina("woodcutting",game._action_data("woodcutting",id))
	game.stamina.woodcutting=cost-.001
	runtime.advance(.1)
	check(bool(s.resting),"Recovery needs the actual fractional stamina cost: "+id)
	game.stamina.woodcutting=cost
	runtime.advance(.1)
	check(not bool(s.resting) and game.stamina.woodcutting==cost,"Recovery resumes without an early stamina charge: "+id)
	s.phase="chopping"
	s.age=.2
	s.contact=false
	s.target=0
	s.trees[0].chops=4
	game.stamina.woodcutting=0
	runtime.advance(.1)
	check(bool(s.resting) and s.age==.2 and int(s.trees[0].chops)==4,"Rest preserves the current chop and attempts: "+id)
	s.phase="falling"
	s.age=.9
	s.trees[0].phase="falling"
	s.trees[0].hp=0
	runtime.advance(.1)
	check(not bool(s.resting) and float(s.age)>.9,"An already falling tree finishes its animation first: "+id)
	for tick in 4: runtime.advance(.1)
	check(bool(s.resting) and s.trees[0].phase=="falling","An unpaid fall waits without granting wood: "+id)
	var saved: Dictionary=runtime.for_save()
	runtime.restore(saved)
	check(runtime.state(id).phase=="falling" and int(runtime.state(id).trees[0].chops)==4,"Resting unpaid work survives saving: "+id)
	runtime.active_grove_id=id
	runtime.worker_presence[id]={"alpha":1.0,"entering":false}
	game.stamina.woodcutting=100
	var felled_before: int=runtime.felled
	runtime.advance(.1)
	check(runtime.felled==felled_before+1 and not bool(runtime.state(id).resting),"Recovered stamina pays a pending fall exactly once: "+id)
	check(not runtime.harvest(id),"Recovery cannot duplicate a pending reward: "+id)

func run() -> void:
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES","1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS","1")
	AudioServer.set_bus_mute(0,true)
	game=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.activity_data_catalog.load_action_data(game)
	game._save_runtime()._init_state()
	game._audio_director().music_muted=true
	game._audio_director().sfx_muted=true
	AudioServer.set_bus_mute(0,true)
	var runtime=game._grove_runtime()
	for frame in 8:
		check(is_equal_approx(Appearance.worker_attachment(false,frame).x.length(),.5),"Carried equipment keeps its canonical scale")
	for frame in 3:
		check(is_equal_approx(Appearance.worker_attachment(true,frame).x.length(),.5),"Swing equipment keeps its canonical scale")
	for frame in 6:
		var pose: Transform2D=Appearance.worker_attachment(false,frame,true)
		check(is_equal_approx(pose.x.length(),.5) and is_equal_approx((pose*Appearance.REST_FLOOR_ANCHOR).y,600),"Rest equipment keeps its scale and floor anchor")
	check((Appearance.worker_attachment(true,1)*Appearance.CANONICAL_CONTACT).distance_to(Geometry.AXE_CONTACT)<.2,"Stance uses the equipped axe's authored contact point")
	runtime.reset()
	var normal: Dictionary={"source_id":"grove-birch","chops":0}
	var curve: Array=[5,9,14,21,27,33,39,45,50]
	check(runtime.felling_chance("grove-birch",normal)==0,"No attempt means no felling chance")
	for index in curve.size():
		check(is_equal_approx(runtime.felling_chance("grove-birch",normal,index+1),float(curve[index])),"Baseline chance on chop "+str(index+1))
	for count in [10,50,1000000]:
		check(runtime.felling_chance("grove-birch",normal,count)==50,"Long attempts retain a 50 percent cap")
	var last:=INF
	for id in runtime.IDS:
		var chance: float=runtime.felling_chance(id,{"source_id":id},1)
		check(chance>0 and chance<=last,"Stronger trees reduce the chance without forbidding a first-chop fall: "+id)
		last=chance
		check(is_equal_approx(runtime.felling_chance(id,{"source_id":id,"rare":true,"bountiful":true},1),chance),"Gold-leaf trees keep their normal strength: "+id)
		check(runtime.felling_chance(id,{"source_id":id},1000)==50,"Even the strongest tree eventually reaches the cap: "+id)
	runtime.axe_xp=20
	check(runtime.axe_level()==2 and runtime.felling_chance("grove-birch",normal,1)>5,"Axe level increases actual felling odds")
	var before_grip: float=runtime.felling_chance("grove-birch",normal,1)
	runtime.upgrades.grip=1
	check(is_equal_approx(runtime.felling_chance("grove-birch",normal,1),before_grip*1.02),"Grip increases felling odds by its advertised relative bonus")
	runtime.reset()
	var id: String="grove-birch"
	var s: Dictionary=runtime.state(id)
	var tree: Dictionary=s.trees[0]
	s.target=0
	s.x=450.0
	s.y=.8
	runtime.active_grove_id=id
	runtime.worker_presence[id]={"alpha":1.0,"entering":false}
	game.running_skill_id="woodcutting"
	game.running_action_id=id
	game.stamina.woodcutting=100
	game.stamina_bank.woodcutting=0
	var xp_before: int=game.skills.woodcutting.xp
	var wood_before: float=game.material_runtime.amount("softwood")
	for count in 12:
		swing(runtime,s,false)
		check(tree.phase=="standing" and int(tree.chops)==count+1,"An unsuccessful roll leaves a struck tree standing and preserves its attempt count")
		check(int(tree.hp)==runtime.tree_health(id,tree),"Tree health no longer counts down toward a fixed number of hits")
		check(float(tree.hit)>0,"Every swing has physical contact feedback")
		var attempts: int=tree.chops
		runtime.advance(.01)
		check(int(tree.chops)==attempts,"One swing rolls only once at contact")
	check(game.skills.woodcutting.xp==xp_before and game.material_runtime.amount("softwood")==wood_before,"Standing-tree contacts grant no harvest rewards")
	var save: Dictionary=runtime.for_save()
	runtime.restore(JSON.parse_string(JSON.stringify(save)))
	s=runtime.state(id)
	tree=s.trees[0]
	check(int(tree.chops)==12 and is_equal_approx(runtime.felling_chance(id,tree),50),"Attempt count and odds survive saving")
	var legacy: Dictionary=save.duplicate(true)
	legacy.version=5
	legacy.groves[id].trees[0].erase("chops")
	legacy.groves[id].trees[0].hp=1
	runtime.restore(legacy)
	check(int(runtime.state(id).trees[0].chops)==2,"Older tree damage migrates into completed chop attempts")
	runtime.restore(save)
	s=runtime.state(id)
	tree=s.trees[0]
	runtime.active_grove_id=id
	runtime.worker_presence[id]={"alpha":1.0,"entering":false}
	swing(runtime,s,true)
	check(tree.phase=="falling" and int(tree.chops)==13,"A successful roll triggers the existing fall animation")
	game.stamina.woodcutting=0
	game.fishing_runtime.fish_currency=0
	check(not runtime.harvest(id) and tree.phase=="falling","A successful roll cannot bypass stamina payment")
	var pending: Dictionary=runtime.for_save()
	runtime.restore(pending)
	s=runtime.state(id)
	tree=s.trees[0]
	check(s.phase=="falling" and int(tree.chops)==13,"An unpaid falling tree survives reload")
	game.stamina.woodcutting=100
	check(runtime.harvest(id),"A completed fall grants its paid harvest")
	check(not runtime.harvest(id),"A completed fall cannot grant twice")
	check(game.skills.woodcutting.xp>xp_before and game.material_runtime.amount("softwood")>wood_before,"Existing wood and XP rewards still arrive after the fall")
	var fresh: Dictionary=runtime.new_tree(id,[])
	check(int(fresh.chops)==0 and runtime.felling_chance(id,fresh,1)==5,"New trees restart the chance curve")
	s.trees[0]=fresh
	s.target=0
	runtime.active_grove_id=id
	runtime.worker_presence[id]={"alpha":1.0,"entering":false}
	swing(runtime,s,true)
	check(fresh.phase=="falling" and int(fresh.chops)==1,"A fresh tree really can fall on the first chop")
	for grove_id in runtime.IDS:
		check_rest(runtime,grove_id)
		check_close_trees(runtime,grove_id)
	print("GROVE_FELLING failures=",JSON.stringify(failures))
	game._app_lifecycle_runtime()._prepare_for_shutdown()
	quit(0 if failures.is_empty() else 1)
