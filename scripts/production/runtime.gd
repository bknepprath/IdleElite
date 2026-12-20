extends RefCounted

signal order_completed(action_id: String)
signal order_selected(action_id: String)
signal recipe_completed(action_id: String, outputs: Dictionary)

const Orchard := preload("res://scripts/production/orchard.gd")
const RiverNet := preload("res://scripts/production/river_net.gd")
const MedalLens := preload("res://scripts/production/medal_lens.gd")
const BAIT_RECIPE := "mix-fishing-bait"
const QUEUE_RECIPE_IDS := ["melt-sand","shape-bottles","grind-lens","carve-spyglass-tube","make-candles","mix-fishing-bait"]

var host
var rules: Dictionary = {}
var inactive_recipe_ids: Array[String] = []
var state: Dictionary = {}
var orchard: Orchard
var river_net: RiverNet
var lens: MedalLens
var automation := {"recipes":[], "targets":[]}
var selected_order := ""
var retry_in := 0.0
var offline_tracking := false
var offline_advanced := 0.0

func _init(owner) -> void:
	host = owner
	orchard = Orchard.new(host)
	river_net = RiverNet.new(host)
	lens = MedalLens.new(host)
	reset()

func configure(database: Dictionary) -> void:
	rules = database.get("global_rules", {}).get("production", {}).duplicate(true)
	orchard.rules = rules.get("orchard", {})
	lens.rules = rules.get("medal_lens", {})
	river_net.rules = rules.get("waterwheel", {}).get("river_net", {})
	var config: Dictionary = rules.get("waterwheel", {}).get("automation", {})
	automation.recipes = config.get("recipes", [])
	automation.targets = config.get("targets", []).map(func(n): return int(n))
	inactive_recipe_ids.clear()
	for skill in database.get("skills",[]):
		for action in skill.get("actions",[]):
			var id: String=str(action.get("production",{}).get("recipe",""))
			if not bool(action.get("enabled",true)) and not id.is_empty() and id not in inactive_recipe_ids:
				inactive_recipe_ids.append(id)
	host.material_runtime.configure_production(rules.get("materials", {}))

func reset() -> void:
	orchard.reset()
	river_net.reset()
	lens.restore({})
	selected_order = ""
	retry_in = 0.0
	state = {"version":3,"targets":{},"cursor":0,"bottling":false,"use_bottled_honey":false,"bottles_seen":false,"legacy_honey_bottles":0,"partial_honey":0,"activated_units":0,"escrow":{},"wheel_clearance":0,"wheel_progress":0,"wheel_built":false,"queue":[],"next_job":1,"bait_locations":{},"scout_index":0,"light_charges":0,"selective_net":false}

func recipe(action: Dictionary) -> Dictionary:
	return rules.get("recipes", {}).get(str(action.get("production", {}).get("recipe", "")), {})

func recipe_key(action: Dictionary) -> String:
	return str(action.get("id", ""))

func available_inputs(inputs: Dictionary) -> bool:
	for id in inputs:
		if host.material_runtime.amount(str(id)) + 0.0001 < float(inputs[id]): return false
	return true

func reserve(key: String, inputs: Dictionary) -> bool:
	if state.escrow.has(key): return true
	if not available_inputs(inputs): return false
	for id in inputs: host.material_runtime.spend_amount(str(id), float(inputs[id]))
	state.escrow[key] = inputs.duplicate()
	return true

func missing_inputs(action: Dictionary) -> Dictionary:
	var definition := recipe(action)
	var inputs: Dictionary = definition.get("inputs", {})
	if bool(action.get("production", {}).get("waterwheel", false)): inputs = rules.get("waterwheel", {}).get("cost", {})
	var missing := {}
	for id in inputs:
		var needed := maxf(0.0, float(inputs[id]) - host.material_runtime.amount(str(id)))
		if needed > 0.0001: missing[id] = needed
	return missing

# Read-only: a paid batch or a stored light charge counts as available, and
# nothing is reserved. Use this to look ahead; cycle_ready() pays for the cycle.
func cycle_available(action: Dictionary) -> bool:
	return _check_cycle(action, false)

func cycle_ready(action: Dictionary) -> bool:
	return _check_cycle(action, true)

func _check_cycle(action: Dictionary, pay: bool) -> bool:
	if recipe_key(action) in inactive_recipe_ids: return false
	var production: Dictionary = action.get("production", {})
	if bool(production.get("waterwheel", false)):
		if state.wheel_built or int(state.wheel_clearance) < int(rules.get("waterwheel", {}).get("work", 8)): return false
		var cost: Dictionary = rules.get("waterwheel", {}).get("cost", {})
		return reserve("waterwheel", cost) if pay else state.escrow.has("waterwheel") or available_inputs(cost)
	var definition := recipe(action)
	if definition.is_empty(): return true
	if int(definition.get("limit", 0)) > 0:
		for id in definition.get("outputs", {}):
			if host.material_runtime.amount(str(id)) >= float(definition.limit): return false
	if bool(definition.get("light", false)) and int(state.light_charges) > 0: return true
	var key := recipe_key(action)
	var inputs: Dictionary = definition.get("inputs", {})
	return reserve(key, inputs) if pay else state.escrow.has(key) or available_inputs(inputs)

func award_outputs(outputs: Dictionary) -> void:
	var first_bait: bool = outputs.has("bait") and host.material_runtime.amount("bait") < 1
	for id in outputs: host.material_runtime.add_amount(str(id), float(outputs[id]))
	if first_bait: host._action_runtime().invalidate_stat_cache()

func complete(action: Dictionary) -> void:
	if recipe_key(action) in inactive_recipe_ids: return
	var production: Dictionary = action.get("production", {})
	if bool(production.get("waterwheel", false)) and state.escrow.has("waterwheel"):
		state.wheel_progress = mini(8, int(state.wheel_progress) + 1)
		if int(state.wheel_progress) == 8:
			state.wheel_built = true
			state.escrow.erase("waterwheel")
	var definition := recipe(action)
	if definition.is_empty(): return
	var key := recipe_key(action)
	if bool(definition.get("light", false)):
		if int(state.light_charges) <= 0 and state.escrow.has(key):
			state.light_charges = 3 if host.material_runtime.amount("lantern") >= 1 else 1
		if int(state.light_charges) <= 0: return
		state.light_charges = int(state.light_charges) - 1
	elif not state.escrow.has(key): return
	state.escrow.erase(key)
	award_outputs(definition.get("outputs", {}))
	if not offline_tracking:
		recipe_completed.emit(str(action.get("id", "")), definition.get("outputs", {}))

func bottles_available() -> bool:
	if not state.bottles_seen and (host.material_runtime.amount("empty-bottle") >= 1 or host.material_runtime.amount("bottled-honey") >= 1):
		state.bottles_seen = true
		host._mark_save_dirty("bottles discovered")
	return bool(state.bottles_seen)

func honey_output_id() -> String:
	return "bottled-honey" if bool(state.bottling) and host.material_runtime.amount("empty-bottle") >= 1 else "honey"

func divert_honey(amount: float, feedback_key := "", harvest_count := 1) -> float:
	if not bool(state.bottling): return amount
	var bottles := mini(int(floor(maxf(0, amount))), int(floor(host.material_runtime.amount("empty-bottle"))))
	if bottles <= 0: return amount
	if not host.material_runtime.spend_amount("empty-bottle", bottles): return amount
	host.material_runtime.collect_amount("bottled-honey", bottles, feedback_key, harvest_count)
	bottles_available()
	return amount - bottles

func open_honey() -> bool:
	if not host.material_runtime.spend_amount("bottled-honey", 1): return false
	host.material_runtime.add_amount("empty-bottle", 1)
	var units := maxi(1, int(float(rules.get("honey_seconds_per_bottle", 10)) / 10.0))
	if int(state.legacy_honey_bottles) > 0:
		state.legacy_honey_bottles = int(state.legacy_honey_bottles) - 1
		units = 6
	state.activated_units = int(state.activated_units) + units
	host._mark_save_dirty("bottled honey opened")
	return true

func honey_available() -> bool:
	return int(state.activated_units) > 0 or host.material_runtime.amount("honey") >= 1 or enabled_bottled_seconds() > 0

func bottled_honey_enabled_for_task() -> bool:
	return bool(state.use_bottled_honey) and (not str(host.running_action_id).is_empty() or not str(host._temporary_event_runtime().event_running_action_id).is_empty())

func enabled_bottled_seconds() -> float:
	if not bottled_honey_enabled_for_task(): return 0
	var count := int(floor(host.material_runtime.amount("bottled-honey")))
	var legacy := mini(count, int(state.legacy_honey_bottles))
	return float(legacy * 60 + (count - legacy) * 10)

func spend_honey() -> bool:
	if int(state.activated_units) <= 0 and bottled_honey_enabled_for_task(): open_honey()
	if int(state.activated_units) > 0:
		state.activated_units = int(state.activated_units) - 1
		return true
	return host.material_runtime.spend_amount("honey", 1)

func activated_seconds() -> float:
	return int(state.activated_units) * 10.0

func spend_offline_units(units: int) -> int:
	var remaining := units
	while remaining > 0:
		if int(state.activated_units) <= 0 and (not bottled_honey_enabled_for_task() or not open_honey()): break
		var take := mini(remaining, int(state.activated_units))
		state.activated_units = int(state.activated_units) - take
		remaining -= take
	return remaining

func scouting_target(action_id: String) -> String:
	if host.material_runtime.amount("spyglass") < 1: return ""
	return str(rules.get("scouting", {}).get(action_id, ""))

func bait_active(action_id: String) -> bool:
	return not scouting_target(action_id).is_empty() and bool(state.bait_locations.get(action_id, false)) and host.material_runtime.amount("bait") >= 1

func fishing_food_multiplier(action_id: String) -> float:
	var action: Dictionary = host._action_data("fishing", action_id)
	var tier := AchievementState.action_tier(host, action)
	var food_bonus := AchievementState.tier_support_bonus(host, "fishing", tier, "food")
	return (0.5 if bait_active(action_id) else 1.0) * (1.0 + food_bonus)

func fishing_success(action_id: String) -> void:
	if not bait_active(action_id) or not host.material_runtime.spend_amount("bait", 1): return
	var amount := 2 if bool(state.selective_net) and host.material_runtime.amount("precision-net") >= 1 and host.fishing_runtime.equipped_tool_id == "net" else 1
	host.material_runtime.add_amount(scouting_target(action_id), amount)
	host._action_runtime().invalidate_stat_cache()

func toggle_bait(action_id: String) -> void:
	if scouting_target(action_id).is_empty(): return
	state.bait_locations[action_id] = not bool(state.bait_locations.get(action_id, false))
	host._action_runtime().invalidate_stat_cache()
	host._mark_save_dirty("fishing bait choice")

func supports_queue(action_id: String) -> bool:
	return action_id in QUEUE_RECIPE_IDS and action_id not in inactive_recipe_ids

func can_queue(action_id: String) -> bool:
	if not bool(state.wheel_built) or not supports_queue(action_id): return false
	var action: Dictionary = host._action_data("build", action_id)
	if action.is_empty() or recipe(action).is_empty(): return false
	if not host._activity_unlock_runtime()._is_action_unlocked("build", action): return false
	return preload("res://scripts/gameplay/buildable_modules.gd").is_built(host.built_modules,"build",action,Callable(host,"_action_key"))

func queue_full() -> bool:
	return state.queue.size() >= int(rules.get("waterwheel", {}).get("queue_capacity", 12))

func enqueue(action_id: String) -> bool:
	return _queue_batch(action_id, false)

func _queue_batch(action_id: String, fresh_honey: bool) -> bool:
	if queue_full(): return false
	if not can_queue(action_id): return false
	var key := "queue:%s" % int(state.next_job)
	while state.escrow.has(key):
		state.next_job = int(state.next_job) + 1
		key = "queue:%s" % int(state.next_job)
	var inputs: Dictionary = rules.recipes[action_id].inputs
	if fresh_honey:
		# The picker supplied the honey at harvest. Pay for the other
		# ingredients, then record the complete recipe for save validation.
		var remaining := inputs.duplicate()
		remaining.erase("honey")
		if not reserve(key, remaining): return false
		state.escrow[key] = inputs.duplicate()
	elif not reserve(key, inputs): return false
	state.next_job = int(state.next_job) + 1
	state.queue.append({"id":action_id,"key":key,"elapsed":0.0})
	host._mark_save_dirty("waterwheel queue")
	return true

func target(action_id: String) -> int:
	return int(state.targets.get(action_id, 0))

# An explicit bait order has first use of newly harvested honey, even with
# the net paused. Never unseal a bottle or convert existing stock.
func hive_honey_for_bait() -> int:
	var recipe_id := BAIT_RECIPE
	var goal := target(recipe_id)
	if goal == 0 or not can_queue(recipe_id): return 0
	var mats = host.material_runtime
	var recipe_data: Dictionary = rules.recipes[recipe_id]
	var per_batch := float(recipe_data.outputs.bait)
	var batches := ceili((float(goal) - mats.amount("bait")) / per_batch)
	if state.escrow.has(recipe_id): batches -= 1
	for job: Dictionary in state.queue:
		if job.id == recipe_id: batches -= 1
	return maxi(0, batches * int(recipe_data.inputs.honey) - int(mats.amount("honey")))

# A shelf full of sealed bottles has no space for a loose jar. Only work
# around it for an explicit order that can immediately use the new honey.
func can_feed_bait_directly() -> bool:
	if not state.queue.is_empty() or target(BAIT_RECIPE) <= 0: return false
	var inputs: Dictionary = rules.recipes[BAIT_RECIPE].inputs
	return host.material_runtime.amount("honey") < inputs.honey and host.material_runtime.amount("berries") >= inputs.berries and hive_honey_for_bait() >= int(inputs.honey)

func feed_bait_directly(fresh_honey: int) -> bool:
	if fresh_honey < int(rules.recipes[BAIT_RECIPE].inputs.honey) or not can_feed_bait_directly(): return false
	return _queue_batch(BAIT_RECIPE, true)

func set_target(action_id: String, amount: int) -> bool:
	if action_id not in automation.recipes or amount not in automation.targets: return false
	if amount == 0:
		state.targets.erase(action_id)
	elif can_queue(action_id):
		state.targets[action_id] = amount
	else: return false
	retry_in = 0.0
	host._mark_save_dirty("waterwheel target")
	return true

func _below_target(id: String) -> bool:
	var needed := target(id)
	if needed <= 0: return false
	var outputs: Dictionary = rules.recipes[id].outputs
	var material: String = outputs.keys()[0]
	var stock: float = host.material_runtime.amount(material)
	if state.escrow.has(id): stock += float(outputs[material])
	return stock < needed

# One bottle uses one pane, a lens uses four. Alternate their turns even
# across hauls, saves and unrelated orders so bottles can't eat every pane.
func _other_glass_order_waiting(id: String) -> bool:
	if not river_net.enabled or id != state.get("last_glass_order", ""): return false
	for other: String in automation.recipes:
		if other != id and rules.recipes[other].inputs.has("glass") and _below_target(other) and can_queue(other):
			return true
	return false

# Pay one batch at a time. Manual orders always go before the next automatic
# batch. A finished batch may exceed the desired minimum by its normal yield.
func _start_order() -> void:
	if not state.queue.is_empty() or state.targets.is_empty() or not state.wheel_built: return
	var recipes: Array = automation.recipes
	for i in range(recipes.size()):
		var index := posmod(int(state.cursor) + i, recipes.size())
		var id: String = recipes[index]
		if not _below_target(id) or _other_glass_order_waiting(id): continue
		var definition: Dictionary = rules.recipes[id]
		if not available_inputs(definition.inputs):
			# Only the linked wheel can start a smelting job on behalf of a
			# bottle or lens. Keep its turn until the glass has been made.
			if river_net.enabled and definition.inputs.has("glass") and can_queue(id) and enqueue("melt-sand"):
				state.cursor = index
				return
			continue
		if not enqueue(id): continue
		if river_net.enabled and definition.inputs.has("glass"): state.last_glass_order = id
		state.cursor = (index + 1) % recipes.size()
		return
	retry_in = 0.25

func open_wheel(action_id: String) -> void:
	if not state.wheel_built or action_id not in automation.recipes: return
	selected_order = action_id
	order_selected.emit(selected_order)
	navigate_to_action("build","repair-waterwheel")

func current_order() -> String:
	return "" if state.queue.is_empty() else str(state.queue[0].id)

func order_progress() -> float:
	if state.queue.is_empty(): return 0.0
	var duration := maxf(1.0, float(host._action_data("build", current_order()).get("seconds",6)))
	return clampf(float(state.queue[0].elapsed) / duration, 0.0, 1.0)

func _finish_job() -> void:
	var job: Dictionary = state.queue.pop_front()
	if not state.escrow.has(job.key): return
	var inactive := str(job.id) in inactive_recipe_ids
	var outputs: Dictionary = verified_refund_inputs(str(job.id), state.escrow[job.key]) if inactive else rules.recipes[job.id].outputs
	state.escrow.erase(job.key)
	award_outputs(outputs)
	if not inactive and not offline_tracking:
		order_completed.emit(str(job.id))
		recipe_completed.emit(str(job.id),outputs)
	host._mark_save_dirty("waterwheel finished recipe")

# The picker, wheel and net share one clock. A delivery may supply work
# later in an absence, never work from before the delivery.
func advance_queue(seconds: float) -> void:
	if not is_finite(seconds) or seconds <= 0.0: return
	if offline_tracking: offline_advanced += seconds
	if not state.wheel_built or (state.queue.is_empty() and state.targets.is_empty() and not orchard.enabled and not river_net.enabled):
		_advance_offline_firepit(seconds)
		return
	retry_in = maxf(0.0, retry_in - seconds)
	var remaining := seconds
	while remaining > 0.0:
		if retry_in <= 0.0 or offline_tracking: _start_order()
		var wheel_time := _job_seconds()
		var pick_time: float = orchard.next_seconds()
		var net_time := river_net.next_seconds()
		var event_time := minf(wheel_time, minf(pick_time, net_time))
		if is_inf(event_time):
			_advance_offline_firepit(remaining)
			return
		# One computed deadline can be a fraction of a microsecond below
		# another. A rounding tail must not prepay an extra job at time zero.
		var step := remaining if absf(remaining - event_time) < 0.000001 else minf(remaining, event_time)
		remaining -= step
		_advance_offline_firepit(step)
		if not is_inf(wheel_time):
			state.queue[0].elapsed += step
			if step + 0.000001 >= wheel_time: _finish_job()
		if not is_inf(pick_time):
			orchard.elapsed += step
			if step + 0.000001 >= pick_time:
				orchard.finish_pick(not offline_tracking)
				retry_in = 0.0
		if not is_inf(net_time):
			river_net.elapsed += step
			if step + 0.000001 >= net_time:
				river_net.finish_haul(not offline_tracking)
				retry_in = 0.0

# Orders and the Firepit draw on the same Scrapwood, so away time moves them together.
func _advance_offline_firepit(seconds: float) -> void:
	if offline_tracking: host._passive_modules_runtime().advance_offline(seconds)

func _job_seconds() -> float:
	if state.queue.is_empty(): return INF
	var job: Dictionary = state.queue[0]
	if str(job.id) in inactive_recipe_ids: return 0.0
	return maxf(0.0,maxf(1.0, float(host._action_data("build",str(job.id)).get("seconds",6))) - float(job.elapsed))

func next_queue_seconds() -> float:
	if not state.wheel_built: return INF
	_start_order()
	return maxf(0.001, minf(_job_seconds(), minf(orchard.next_seconds(), river_net.next_seconds())))

func finished(action: Dictionary) -> bool:
	if recipe_key(action) in inactive_recipe_ids: return true
	if bool(action.get("production", {}).get("waterwheel",false)): return bool(state.wheel_built)
	var definition := recipe(action)
	if int(definition.get("limit",0)) > 0:
		for id in definition.get("outputs", {}):
			if host.material_runtime.amount(str(id)) >= float(definition.limit): return true
	return false

func for_save() -> Dictionary:
	var data := state.duplicate(true)
	data.orchard = orchard.for_save()
	data.river_net = river_net.for_save()
	if not lens.remaining.is_empty(): data.medal_lens = lens.remaining.duplicate()
	return data

func navigate_to_action(skill: String, action_id: String) -> void:
	# Keep this continuation off the stage that navigation removes. Wait for
	# layout and scrolling to become ready, including Fishing location aliases.
	# This jump owns the scroll position. A deferred restore to zero can
	# otherwise undo the jump when the target starts partly in view.
	host._navigation_shell()._select_skill_with_initial_scroll(skill, false, -1)
	for frame in 120:
		await host.get_tree().process_frame
		if host.current_screen!="skill" or host.selected_skill_id!=skill: return
		if host._navigation_shell().screen_render_in_progress or host.boot_detail_render_in_progress: continue
		var detail=host._skill_detail_surface()
		var entry: Dictionary = detail._detail_lazy_entry_for_track_id(action_id)
		# A missing factory can be behind a project or the next level lock.
		# Show the obstacle without exposing activities past that point.
		if entry.is_empty() and skill == "build":
			for row in detail.detail_lazy_plan:
				if row.kind == "project":
					entry = row
					break
			if entry.is_empty():
				var blocked: String = host._activity_unlock_runtime()._first_locked_action_id(skill)
				entry = detail._detail_lazy_entry_for_track_id(blocked)
		var slot: Control = entry.get("stack_host")
		var scroll = detail.detail_actions_scroll
		if not is_instance_valid(slot) or not is_instance_valid(scroll) or slot.size.y <= 0 or scroll.size.y <= 1: continue
		if scroll.drag_scrolling: return
		var target: int = detail._detail_actions_scroll_target_for_card(slot, true)
		if target < 0: continue
		scroll.scroll_to_vertical(target, 0.0)
		await host.get_tree().process_frame
		if host.current_screen!="skill" or host.selected_skill_id!=skill: return
		if not is_instance_valid(scroll) or scroll != detail.detail_actions_scroll: return
		# A partially visible row can be behind the utility bar. Recheck
		# the centered position after the list has sorted its new children.
		if not is_instance_valid(slot) or scroll.drag_scrolling: return
		if abs(scroll.scroll_vertical - detail._detail_actions_scroll_target_for_card(slot, true)) <= 1: return

static func permanent_progress_regresses(before: Dictionary, after: Dictionary) -> bool:
	if RiverNet.saved_level(before) > RiverNet.saved_level(after): return true
	if Orchard.regresses(before.get("orchard", {}), after.get("orchard", {})): return true
	if before.get("wheel_built") is bool and before.wheel_built:
		if not after.get("wheel_built") is bool or not after.wheel_built: return true
	# Use the same normalization as restore. An invalid counter cannot lock out
	# every subsequent valid save, even at the final repair step.
	for key in ["wheel_clearance", "wheel_progress"]:
		if bounded_int(before.get(key), 8) > bounded_int(after.get(key), 8): return true
	return false

static func bounded_int(value: Variant, maximum: int) -> int:
	if typeof(value) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(value)): return 0
	return clampi(int(value),0,maximum)

func _historical_prototype_inputs() -> Dictionary:
	return {
		"melt-sand":{"sand":2,"scrapwood":1},
		"assemble-spyglass":{"lens":2,"spyglass-tube":1},
		"assemble-lantern":{"glass":3,"hardwood":2},
		"weave-selective-net":{"pearl-scale":12,"softwood":6},
		"waterwheel":{"softwood":30,"glass":4}
	}

func verified_refund_inputs(recipe_id: String, saved: Variant) -> Dictionary:
	var current: Dictionary = rules.get("recipes", {}).get(recipe_id, {}).get("inputs", {})
	if not current.is_empty() and matching_inputs(saved, current):
		return current.duplicate()
	var previous := _historical_prototype_inputs()
	if previous.has(recipe_id) and matching_inputs(saved, previous[recipe_id]):
		return (previous[recipe_id] as Dictionary).duplicate()
	return {}

func restored_inputs(key: String, saved: Variant) -> Variant:
	# Preserve already paid prototype work without charging the new recipe again.
	var previous := _historical_prototype_inputs()
	if previous.has(key) and matching_inputs(saved,previous[key]):
		if key == "waterwheel": return rules.get("waterwheel",{}).get("cost",{}).duplicate()
		return rules.get("recipes",{}).get(key,{}).get("inputs",{}).duplicate()
	return saved

func matching_inputs(saved: Variant, expected: Dictionary) -> bool:
	if not saved is Dictionary or saved.size() != expected.size(): return false
	for key in expected:
		var amount: Variant=saved.get(key)
		if typeof(amount) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(amount)): return false
		if float(amount) != float(expected[key]): return false
	return true

func restore(value: Variant) -> void:
	reset()
	if not value is Dictionary: return
	for key in ["bottling","use_bottled_honey","bottles_seen","wheel_built","selective_net"]: state[key] = value.get(key) is bool and value[key]
	state.legacy_honey_bottles = mini(int(host.material_runtime.amount("bottled-honey")), bounded_int(value.get("legacy_honey_bottles", 0), 10000000))
	if bounded_int(value.get("version", 1), 1000) < 2:
		state.legacy_honey_bottles = int(host.material_runtime.amount("bottled-honey"))
	# Older saves counted every press. Keep the selected spot even after
	# more than 100 presses instead of truncating to the generic stat cap.
	var locations := maxi(1, rules.get("scouting", {}).size())
	state.scout_index = bounded_int(value.get("scout_index"), 1000000000) % locations
	for key in ["partial_honey","activated_units","wheel_clearance","wheel_progress","light_charges","next_job"]:
		state[key] = bounded_int(value.get(key,0), {"partial_honey":5,"activated_units":10000000,"wheel_clearance":8,"wheel_progress":8,"light_charges":3,"next_job":1000000000}.get(key,100))
	state.next_job = maxi(1, int(state.next_job))
	orchard.restore(value.get("orchard", {}))
	river_net.restore(value)
	lens.restore(value.get("medal_lens", {}))
	if state.wheel_built and value.get("targets") is Dictionary:
		state.cursor = bounded_int(value.get("cursor", 0), maxi(0, automation.recipes.size() - 1))
		var last: Variant = value.get("last_glass_order")
		if last is String and last in automation.recipes and rules.recipes[last].inputs.has("glass"):
			state.last_glass_order = last
		for id in automation.recipes:
			var n: Variant = value.targets.get(id)
			if typeof(n) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(n): continue
			if supports_queue(id) and n > 0 and n == int(n) and int(n) in automation.targets:
				state.targets[id] = int(n)
	if int(state.partial_honey) > 0:
		# Old partial jars had already paid one empty bottle. Return that bottle
		# and its honey without manufacturing a complete 60-second jar.
		host.material_runtime.add_amount("empty-bottle", 1)
		host.material_runtime.add_amount("honey", int(state.partial_honey))
		state.partial_honey = 0
	var saved_bait: Variant=value.get("bait_locations",{})
	var saved_escrow: Variant=value.get("escrow",{})
	var saved_queue: Variant=value.get("queue",[])
	if saved_bait is Dictionary:
		for id in rules.get("scouting", {}): state.bait_locations[id] = saved_bait.get(id,false) == true
	var refunded_retired_escrow := false
	var refunded_direct_recipes := {}
	if saved_escrow is Dictionary:
		for raw_key in saved_escrow:
			var key := str(raw_key)
			if key in inactive_recipe_ids:
				if not refunded_direct_recipes.has(key):
					var refund := verified_refund_inputs(key, saved_escrow[raw_key])
					if not refund.is_empty():
						award_outputs(refund)
						refunded_direct_recipes[key] = true
						refunded_retired_escrow = true
				continue
			var inputs: Dictionary = {}
			if key == "waterwheel": inputs = rules.get("waterwheel", {}).get("cost", {})
			elif rules.get("recipes", {}).has(key): inputs = rules.recipes[key].get("inputs", {})
			if not inputs.is_empty() and matching_inputs(restored_inputs(key,saved_escrow[raw_key]),inputs):
				state.escrow[key] = inputs.duplicate()
	if saved_queue is Array and saved_escrow is Dictionary:
		var queue_capacity := maxi(1, int(rules.get("waterwheel", {}).get("queue_capacity", 12)))
		var seen_queue_keys := {}
		var processed_queue_jobs := 0
		for raw in saved_queue:
			if processed_queue_jobs >= queue_capacity: break
			if not raw is Dictionary: continue
			var job_id := str(raw.get("id", ""))
			if job_id not in QUEUE_RECIPE_IDS: continue
			var key := str(raw.get("key", ""))
			if not key.begins_with("queue:") or state.escrow.has(key) or seen_queue_keys.has(key): continue
			if job_id in inactive_recipe_ids:
				var refund := verified_refund_inputs(job_id, saved_escrow.get(key, {}))
				if not refund.is_empty():
					award_outputs(refund)
					seen_queue_keys[key] = true
					processed_queue_jobs += 1
					refunded_retired_escrow = true
				continue
			var inputs: Dictionary = rules.get("recipes", {}).get(job_id, {}).get("inputs", {})
			if not matching_inputs(restored_inputs(job_id,saved_escrow.get(key, {})),inputs): continue
			var elapsed := float(raw.get("elapsed",0)) if typeof(raw.get("elapsed",0)) in [TYPE_INT,TYPE_FLOAT] else 0.0
			if not is_finite(elapsed): elapsed = 0.0
			seen_queue_keys[key] = true
			processed_queue_jobs += 1
			state.escrow[key] = inputs.duplicate()
			state.queue.append({"id":job_id,"key":key,"elapsed":clampf(elapsed,0.0,60.0)})
	if refunded_retired_escrow:
		host._mark_save_dirty("retired production escrow refunded")
	# Paid or finished repairs already passed clearance in older saves.
	if state.wheel_built or int(state.wheel_progress) > 0 or state.escrow.has("waterwheel"):
		state.wheel_clearance = 8
