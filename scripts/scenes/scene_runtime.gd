extends RefCounted

# Owns every living scene and connects it to the standard activity cycle:
# completions, taps, upgrades, background time and saves.

signal changed(key: String, event: Dictionary)

const Rules = preload("res://scripts/scenes/scene_rules.gd")
const VERSION := 1
const TICK_SECONDS := 0.5
const STAGE_PATH := "res://scripts/scenes/stages/%s.gd"

var host
var scenes := {}
var timed: Array = []
# Scenes this build does not know, kept so an older build cannot erase them.
var unknown := {}
var waiting := 0.0
var playing := ""
# Drawing code. The background reads one file after the other once the game runs,
# otherwise the first visit to a page compiles ten of them in a single frame.
var unread: Array[String] = []
var reading := ""
var stages: Array[Resource] = []


func _init(main_node) -> void:
	host = main_node


func configure(database: Dictionary) -> void:
	var saved := for_save() if not scenes.is_empty() else {}
	scenes.clear()
	timed.clear()
	for raw_skill: Variant in database.get("skills", []):
		if not raw_skill is Dictionary: continue
		for raw_action: Variant in raw_skill.get("actions", []):
			if not raw_action is Dictionary or not raw_action.get("scene") is Dictionary: continue
			if not bool(raw_action.get("enabled", true)): continue
			var entry := Rules.new()
			entry.configure(str(raw_skill.get("id", "")), str(raw_action.get("id", "")), raw_action.scene)
			scenes[_key(entry.skill, entry.id)] = entry
			if entry.mode in ["stock", "rest"]: timed.append(entry)
			if not unread.has(STAGE_PATH % entry.kind): unread.append(STAGE_PATH % entry.kind)
	if not saved.is_empty(): restore(saved)


static func _key(skill: String, id: String) -> String:
	return "%s:%s" % [skill, id]


func scene(skill: String, id: String) -> Rules:
	return scenes.get(_key(skill, id))


func applies(skill: String, id: String) -> bool:
	return scenes.has(_key(skill, id))


func finished(skill: String, id: String) -> int:
	var entry := scene(skill, id)
	return entry.finished() if entry != null else 0


func tally_text(skill: String, id: String, count: int) -> String:
	var entry := scene(skill, id)
	return entry.tally_text(count) if entry != null else ""


func running(skill: String, id: String) -> bool:
	return host.running_skill_id == skill and host.running_action_id == id


# The growth in the XP or stamina that a card prints. It is part of the card's
# refresh key, so a scene that grows makes nobody else work out a number again.
func growth(skill: String, id: String) -> float:
	var entry := scene(skill, id)
	if entry == null: return 1.0
	return entry.rest_multiplier() if entry.mode == "rest" else entry.xp_multiplier()


# ---- The cycle ---------------------------------------------------------------

func xp_multiplier(skill: String, action: Dictionary) -> float:
	var entry := scene(skill, str(action.get("id", "")))
	return entry.xp_multiplier() if entry != null else 1.0


func add_bonus(skill: String, action: Dictionary, rewards: Dictionary) -> Dictionary:
	var entry := scene(skill, str(action.get("id", "")))
	if entry == null: return rewards
	var bonus := entry.next_bonus()
	if bonus <= 1.0: return rewards
	for reward_skill: Variant in rewards: rewards[reward_skill] = maxi(1, roundi(float(rewards[reward_skill]) * bonus))
	return rewards


# A resting scene gives more than the card lists once it is comfortable.
func rest_action(skill: String, action: Dictionary) -> Dictionary:
	var entry := scene(skill, str(action.get("id", "")))
	if entry == null or entry.mode != "rest" or not action.get("recovery") is Dictionary: return action
	var boosted := action.duplicate()
	boosted["recovery"] = action.recovery.duplicate()
	boosted.recovery["stamina"] = rest_stamina(entry, action)
	return boosted


func rest_stamina(entry: Rules, action: Dictionary) -> float:
	return snappedf(float(action.get("recovery", {}).get("stamina", 0.0)) * entry.rest_multiplier(), 0.1)


func complete(skill: String, action: Dictionary, success: bool, feedback: bool, boosted := false) -> Array:
	var id := str(action.get("id", ""))
	var entry := scene(skill, id)
	if entry == null: return []
	var event := entry.advance(success, boosted)
	var key: String = host._action_key(skill, id)
	var awarded := _award(event.rewards, key if feedback else "")
	if feedback: changed.emit(_key(skill, id), event)
	return awarded


func _award(rewards: Dictionary, key: String) -> Array:
	var awarded := []
	for item: String in rewards:
		var amount := float(rewards[item])
		if item == "fish":
			host.fishing_runtime.award_fish_currency(host, amount)
			continue
		if not host.material_runtime.has_definition(item): continue
		amount = host.material_runtime.collect_amount(item, amount, key)
		if amount > 0.0: awarded.append({"id": item, "amount": amount})
	return awarded


# ---- Time --------------------------------------------------------------------

func advance(delta: float) -> void:
	_read_stages()
	var now := _key(host.running_skill_id, host.running_action_id)
	if now != playing:
		for key: String in [playing, now]:
			if scenes.has(key): scenes[key].forget_tap()
		playing = now
	waiting += maxf(0.0, delta)
	if waiting < TICK_SECONDS: return
	var seconds := waiting
	waiting = 0.0
	_tick(seconds, true)


func _read_stages() -> void:
	if not reading.is_empty():
		var status := ResourceLoader.load_threaded_get_status(reading)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS: return
		if status == ResourceLoader.THREAD_LOAD_LOADED: stages.append(ResourceLoader.load_threaded_get(reading))
		reading = ""
	if unread.is_empty() or DisplayServer.get_name() == "headless": return
	var path: String = unread.pop_front()
	if ResourceLoader.load_threaded_request(path) == OK: reading = path


func advance_offline(seconds: float) -> void:
	_tick(maxf(0.0, seconds), false)


func _tick(seconds: float, feedback: bool) -> void:
	for entry: Rules in timed:
		if entry.mode == "stock" and not _unlocked(entry): continue
		if not entry.tick(seconds, running(entry.skill, entry.id)): continue
		if feedback:
			changed.emit(_key(entry.skill, entry.id), {"ticked": true})
			host._mark_save_dirty("scene")


func _unlocked(entry: Rules) -> bool:
	var action: Dictionary = host._action_data(entry.skill, entry.id)
	return not action.is_empty() and host._activity_unlock_runtime()._is_action_unlocked(entry.skill, action)


# ---- The player --------------------------------------------------------------

# A tap on the scene itself. It starts the activity first, like the card does.
func tap(skill: String, id: String, target := -1) -> String:
	var entry := scene(skill, id)
	if entry == null or host.queue_selection_mode or host.current_screen != "skill": return ""
	if host._material_collection_surface().berry_mode_card_tap_handled(skill, id): return "berries"
	if not running(skill, id):
		if target >= 0: entry.choose(target)
		if not host._action_runtime()._start_action_from_card_tap(skill, id) or not running(skill, id): return ""
		changed.emit(_key(skill, id), {"selected": target})
		return "started"
	if target >= 0:
		if not entry.choose(target): return ""
		host._audio_director().play_production_tap()
		changed.emit(_key(skill, id), {"selected": target})
		host._mark_save_dirty("scene")
		return "chosen"
	if not entry.has_tap() or entry.tap_spent: return ""
	var good := entry.tap(host.action_progress)
	if good: host._audio_director().play_production_tap()
	changed.emit(_key(skill, id), {"tap": good})
	return "good" if good else "missed"


func can_buy(skill: String, id: String, upgrade: String) -> bool:
	var entry := scene(skill, id)
	if entry == null or not _unlocked(entry): return false
	var price := entry.cost(upgrade)
	return not price.is_empty() and host.material_runtime.amount(price.id) + 0.0001 >= float(price.amount)


func buy(skill: String, id: String, upgrade: String) -> bool:
	if not can_buy(skill, id, upgrade): return false
	var entry := scene(skill, id)
	var price := entry.cost(upgrade)
	if not host.material_runtime.spend_amount(price.id, float(price.amount)): return false
	entry.buy(upgrade)
	host._audio_director()._play_passive_upgrade_sfx()
	host._mark_save_dirty("scene upgrade")
	host._update_ui(0.0, false)
	changed.emit(_key(skill, id), {"bought": upgrade})
	return true


# ---- Saving ------------------------------------------------------------------

func reset() -> void:
	unknown.clear()
	waiting = 0.0
	playing = ""
	for key: String in scenes: scenes[key].reset()


func for_save() -> Dictionary:
	var data := unknown.duplicate(true)
	data["version"] = VERSION
	for key: String in scenes:
		var state: Dictionary = scenes[key].for_save()
		if not state.is_empty(): data[key] = state
	return data


func restore(raw: Variant) -> void:
	reset()
	if not raw is Dictionary: return
	for key: Variant in raw:
		if str(key) == "version": continue
		if scenes.has(key): scenes[key].restore(raw[key])
		elif raw[key] is Dictionary: unknown[str(key)] = raw[key].duplicate(true)


static func regresses(before: Variant, after: Variant) -> bool:
	if not before is Dictionary: return false
	var fresh: Dictionary = after if after is Dictionary else {}
	for key: Variant in before:
		if str(key) != "version" and Rules.regresses(before[key], fresh.get(key, {})): return true
	return false
