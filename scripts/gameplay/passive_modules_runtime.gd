extends RefCounted

const SaveStateNormalizers = preload("res://scripts/save_state/normalizers.gd")
const WOODCUTTING_LOG_MODULE_ID := "stack-logs-1"
const WOODCUTTING_LOG_MODULE_UNLOCK_LEVEL := 2
const WOODCUTTING_FIREPIT_MODULE_ID := "woodcutting-firepit"
const WOODCUTTING_FIREPIT_UNLOCK_LEVEL := 2
const FIREPIT_SCRAPWOOD_PER_SECOND := 1.0 / 30.0
const FIREPIT_MINIMUM_START_SCRAPWOOD := 0.2
const FIREPIT_HEAT_TIER_SECONDS := 60.0
const FIREPIT_MAX_HEAT_TIER := 15
const FIREPIT_STAMINA_REGEN_PER_TIER := 0.04
const FIREPIT_WOODCUTTING_XP_PER_SCRAPWOOD := 2
const FIREPIT_START_SCRAPWOOD_COST := 1.0
const FIREPIT_REGEN_DECAY_SECONDS_PER_PERCENT := 5.0
const PLANK_BUILD_XP_MULT := 0.05
const PASSIVE_TIME_START := 240
const PASSIVE_TIME_MAX := 30
const PASSIVE_YIELD_START := 2
const PASSIVE_YIELD_MAX := 18
const PASSIVE_CAPACITY_START := 20
const PASSIVE_CAPACITY_MAX := 1000

# Tolerance for summed offline steps that land on a whole second.
const OFFLINE_SECOND_EPSILON := 0.002

var host
# While time away is being played, the Firepit follows this clock, not the wall.
var offline_start_unix := -1
var offline_elapsed := 0.0
var offline_scrapwood_burned := 0


func _init(host_node) -> void:
	host = host_node


func begin_offline(start_unix: int) -> void:
	offline_start_unix = start_unix
	offline_elapsed = 0.0
	offline_scrapwood_burned = 0
	apply_firepit_fuel(start_unix)


func advance_offline(seconds: float) -> void:
	if offline_start_unix < 0 or seconds <= 0.0: return
	var before := _offline_second()
	offline_elapsed += seconds
	if _offline_second() == before or not _firepit_has_heat(): return
	apply_firepit_fuel(_offline_second())


func end_offline(now: int) -> void:
	if offline_start_unix < 0: return
	offline_start_unix = -1
	# Time past the offline limit burns nothing, but a fire that is out keeps cooling.
	var state := ensure_firepit_state(now)
	state["last_update"] = now
	if offline_scrapwood_burned > 0: _show_firepit_burn(offline_scrapwood_burned)
	offline_scrapwood_burned = 0


# Fuel updates already normalized this state. A long absence can have thousands
# of completions, so read the same state without repeating unlock and save checks.
func offline_firepit_bonus() -> float:
	if offline_start_unix < 0 or not _firepit_has_heat(): return 0.0
	return _firepit_bonus_from_state(host.passive_modules[WOODCUTTING_FIREPIT_MODULE_ID], _offline_second())


# The next change is a heat tier, the last fuel, or a second of cooling.
func offline_change_seconds() -> float:
	if offline_start_unix < 0 or not _firepit_has_heat(): return INF
	var second := _offline_second()
	var state: Dictionary = host.passive_modules[WOODCUTTING_FIREPIT_MODULE_ID]
	var next := second + 1
	if bool(state.get("active", false)):
		var fuel_seconds := int(floorf(_unburned_scrapwood(state) / FIREPIT_SCRAPWOOD_PER_SECOND + 0.0001))
		next = maxi(next, int(state["last_update"]) + fuel_seconds)
		var started_unix := int(state.get("started_unix", 0))
		if started_unix > 0 and second - started_unix < (FIREPIT_MAX_HEAT_TIER - 1) * FIREPIT_HEAT_TIER_SECONDS:
			var full_tiers := int(floorf(maxf(0.0, float(second - started_unix)) / FIREPIT_HEAT_TIER_SECONDS))
			next = mini(next, started_unix + int(float(full_tiers + 1) * FIREPIT_HEAT_TIER_SECONDS))
	return maxf(0.001, float(next - offline_start_unix) - offline_elapsed)


func _offline_second() -> int:
	return offline_start_unix + int(floorf(offline_elapsed + OFFLINE_SECOND_EPSILON))


func _simulated_now(now: int) -> int:
	return now if offline_start_unix < 0 else _offline_second()


func _firepit_has_heat() -> bool:
	var state = host.passive_modules.get(WOODCUTTING_FIREPIT_MODULE_ID, {})
	return typeof(state) == TYPE_DICTIONARY and (bool(state.get("active", false)) or float(state.get("cooling_bonus", 0.0)) > 0.0)


# The launch absence has not been played yet, so no live tick may spend it.
func _launch_absence_is_scheduled() -> bool:
	if offline_start_unix >= 0: return false
	var save_runtime = host._save_runtime()
	return save_runtime.boot_post_load_simulation_scheduled and save_runtime.pending_post_load_saved_at >= 0


func is_passive_action(action: Dictionary) -> bool:
	return str(action.get("kind", "activity")) == "passive_item_collect"


func is_firepit_module(module_id: String) -> bool:
	return module_id == WOODCUTTING_FIREPIT_MODULE_ID or module_id == "firepit"


func save_state_normalizer_limits() -> Dictionary:
	return {
		"passive_capacity_max": PASSIVE_CAPACITY_MAX,
		"passive_time_start": PASSIVE_TIME_START,
		"passive_time_max": PASSIVE_TIME_MAX,
		"passive_yield_start": PASSIVE_YIELD_START,
		"passive_yield_max": PASSIVE_YIELD_MAX,
		"passive_capacity_start": PASSIVE_CAPACITY_START,
		"firepit_max_cooling_bonus": FIREPIT_STAMINA_REGEN_PER_TIER * float(FIREPIT_MAX_HEAT_TIER)
	}


func normalized_passive_modules(loaded_modules: Variant, now: int) -> Dictionary:
	return SaveStateNormalizers.normalized_passive_modules(loaded_modules, Callable(self, "is_firepit_module"), now, save_state_normalizer_limits())


func restore_from_save(data: Dictionary, preserve_existing := false) -> void:
	var loaded_passive_modules = normalized_passive_modules(data.get("passive_modules", {}), host._unix_now())
	for raw_module_id in loaded_passive_modules.keys():
		var module_id := str(raw_module_id)
		if preserve_existing and host.passive_modules.has(module_id): continue
		host.passive_modules[module_id] = loaded_passive_modules.get(raw_module_id, {}) as Dictionary


func for_save() -> Dictionary:
	return normalized_passive_modules(host.passive_modules, host._unix_now())


func firepit_state_from_save(loaded_module: Dictionary, now: int) -> Dictionary:
	return SaveStateNormalizers.firepit_state(loaded_module, now, save_state_normalizer_limits())


func firepit_state(now: int) -> Dictionary:
	return ensure_firepit_state(now)


func ensure_firepit_state(now: int) -> Dictionary:
	now = _simulated_now(now)
	if not host.passive_modules.has(WOODCUTTING_FIREPIT_MODULE_ID) or typeof(host.passive_modules[WOODCUTTING_FIREPIT_MODULE_ID]) != TYPE_DICTIONARY:
		host.passive_modules[WOODCUTTING_FIREPIT_MODULE_ID] = {
			"active": false,
			"igniting": false,
			"last_update": now,
			"started_unix": 0,
			"burned_scrapwood": 0.0,
			"cooling_bonus": 0.0,
			"cooling_started_unix": 0,
			"shutdown_reason": ""
		}
	var state := host.passive_modules[WOODCUTTING_FIREPIT_MODULE_ID] as Dictionary
	state["active"] = bool(state.get("active", false))
	state["igniting"] = bool(state.get("igniting", false)) and not bool(state.get("active", false))
	var last_update := int(state.get("last_update", now))
	if last_update <= 0 or last_update > now + 60:
		last_update = now
	state["last_update"] = last_update
	state["started_unix"] = maxi(0, int(state.get("started_unix", 0)))
	state["burned_scrapwood"] = maxf(0.0, float(state.get("burned_scrapwood", 0.0)))
	state["cooling_bonus"] = clampf(float(state.get("cooling_bonus", 0.0)), 0.0, FIREPIT_STAMINA_REGEN_PER_TIER * float(FIREPIT_MAX_HEAT_TIER))
	state["cooling_started_unix"] = maxi(0, int(state.get("cooling_started_unix", 0)))
	# Until the launch absence is played, keep the saved warmth and its start time.
	var absence_unplayed: bool = offline_start_unix < 0 and host._save_runtime().pending_post_load_saved_at >= 0
	if not absence_unplayed and not bool(state.get("active", false)) and float(state.get("cooling_bonus", 0.0)) > 0.0:
		var decayed_bonus := firepit_decayed_cooling_bonus_from_state(state, now)
		state["cooling_bonus"] = decayed_bonus
		if decayed_bonus <= 0.0001:
			state["cooling_bonus"] = 0.0
			state["cooling_started_unix"] = 0
		else:
			state["cooling_started_unix"] = now
	state["shutdown_reason"] = str(state.get("shutdown_reason", ""))
	host.passive_modules[WOODCUTTING_FIREPIT_MODULE_ID] = state
	return state


func firepit_active(now: int) -> bool:
	return bool(firepit_state(now).get("active", false)) and is_passive_module_unlocked(WOODCUTTING_FIREPIT_MODULE_ID)


func firepit_heat_seconds(now: int) -> float:
	now = _simulated_now(now)
	if not firepit_active(now): return 0.0
	var state := firepit_state(now)
	var started_unix := int(state.get("started_unix", 0))
	if started_unix <= 0: return 0.0
	return maxf(0.0, float(now - started_unix))


func firepit_heat_tier(now: int) -> int:
	if not firepit_active(now): return 0
	var tier := int(floor(firepit_heat_seconds(now) / FIREPIT_HEAT_TIER_SECONDS)) + 1
	return clampi(tier, 1, FIREPIT_MAX_HEAT_TIER)


func firepit_active_regen_bonus(now: int) -> float:
	return float(firepit_heat_tier(now)) * FIREPIT_STAMINA_REGEN_PER_TIER


func _firepit_bonus_from_state(state: Dictionary, now: int) -> float:
	if bool(state.get("active", false)):
		var started_unix := int(state.get("started_unix", 0))
		if started_unix <= 0: return FIREPIT_STAMINA_REGEN_PER_TIER
		var heat_seconds := maxf(0.0, float(now - started_unix))
		var tier := clampi(int(floor(heat_seconds / FIREPIT_HEAT_TIER_SECONDS)) + 1, 1, FIREPIT_MAX_HEAT_TIER)
		return float(tier) * FIREPIT_STAMINA_REGEN_PER_TIER
	return firepit_decayed_cooling_bonus_from_state(state, now)


func firepit_decayed_cooling_bonus_from_state(state: Dictionary, now: int) -> float:
	var cooling_bonus := clampf(float(state.get("cooling_bonus", 0.0)), 0.0, FIREPIT_STAMINA_REGEN_PER_TIER * float(FIREPIT_MAX_HEAT_TIER))
	if cooling_bonus <= 0.0: return 0.0
	var cooling_started_unix := maxi(0, int(state.get("cooling_started_unix", 0)))
	if cooling_started_unix <= 0: return cooling_bonus
	var decay_per_second := 0.01 / maxf(0.001, FIREPIT_REGEN_DECAY_SECONDS_PER_PERCENT)
	var elapsed := maxf(0.0, float(now - cooling_started_unix))
	return maxf(0.0, cooling_bonus - elapsed * decay_per_second)


func firepit_cooling_regen_bonus(now: int) -> float:
	now = _simulated_now(now)
	var state := ensure_firepit_state(now)
	if bool(state.get("active", false)): return 0.0
	return firepit_decayed_cooling_bonus_from_state(state, now)


func set_firepit_cooling_from_bonus(state: Dictionary, now: int, bonus: float) -> Dictionary:
	var clamped_bonus := clampf(bonus, 0.0, FIREPIT_STAMINA_REGEN_PER_TIER * float(FIREPIT_MAX_HEAT_TIER))
	state["cooling_bonus"] = clamped_bonus
	state["cooling_started_unix"] = now if clamped_bonus > 0.0001 else 0
	return state


func firepit_restart_heat_offset_seconds(cooling_bonus: float) -> float:
	if cooling_bonus <= 0.0001: return 0.0
	var preserved_tier := clampi(int(ceil(cooling_bonus / FIREPIT_STAMINA_REGEN_PER_TIER)), 1, FIREPIT_MAX_HEAT_TIER)
	return float(preserved_tier - 1) * FIREPIT_HEAT_TIER_SECONDS


func firepit_comfort_text(heat_tier: int) -> String:
	if heat_tier >= FIREPIT_MAX_HEAT_TIER:
		return "Feels perfect"
	if heat_tier >= 12:
		return "Feels powerful"
	if heat_tier >= 8:
		return "Feels wonderful"
	if heat_tier >= 4:
		return "Feels steady"
	if heat_tier > 0:
		return "Feels good"
	return "Fire is out"


func firepit_stamina_regen_bonus(skill_id: String, now: int) -> float:
	if skill_id != "woodcutting": return 0.0
	if offline_start_unix >= 0: return offline_firepit_bonus()
	var state := ensure_firepit_state(now)
	if state.active and not is_passive_module_unlocked(WOODCUTTING_FIREPIT_MODULE_ID): return 0.0
	return _firepit_bonus_from_state(state, now)


func award_firepit_burn_xp(scrapwood_burned: int, animate := true) -> void:
	if scrapwood_burned <= 0 or not host.skills.has("woodcutting"): return
	var xp_reward := scrapwood_burned * FIREPIT_WOODCUTTING_XP_PER_SCRAPWOOD
	host.skills["woodcutting"]["xp"] = int(host.skills["woodcutting"].get("xp", 0)) + xp_reward
	SkillState.recalculate_level(host, "woodcutting")
	host._mark_save_dirty("firepit xp")
	if animate: _show_firepit_burn(scrapwood_burned)


func _show_firepit_burn(scrapwood_burned: int) -> void:
	if host.startup_initialized or host.action_cards.has(host._action_key("woodcutting", WOODCUTTING_FIREPIT_MODULE_ID)):
		host._passive_firepit_surface()._hold_firepit_next_scrapwood_ring_empty()
		host._passive_firepit_surface()._animate_firepit_scrapwood_to_fire(scrapwood_burned)


func toggle_plank_boost() -> void:
	host.plank_boost_enabled = not host.plank_boost_enabled
	host.save_game()
	host._update_ui(0.0, false)
func plank_bonus_applies(skill_id: String) -> bool:
	return skill_id == "build" and host.plank_boost_enabled and host.material_runtime.amount("softwood") >= 1.0
func firepit_seconds_available(scrapwood: float) -> float:
	return maxf(0.0, scrapwood) / FIREPIT_SCRAPWOOD_PER_SECOND
func firepit_heat_bonus_progress_pct(now: int) -> float:
	var max_bonus := FIREPIT_STAMINA_REGEN_PER_TIER * float(FIREPIT_MAX_HEAT_TIER)
	if not firepit_active(now):
		return clampf(firepit_cooling_regen_bonus(now) / max_bonus * 100.0, 0.0, 100.0)
	var state := firepit_state(now)
	var started_unix := int(state.get("started_unix", 0))
	if started_unix <= 0: return 0.0
	var max_heat_seconds := FIREPIT_HEAT_TIER_SECONDS * float(FIREPIT_MAX_HEAT_TIER)
	var live_heat_seconds := maxf(0.0, Time.get_unix_time_from_system() - float(started_unix))
	var smooth_heat_seconds := clampf(FIREPIT_HEAT_TIER_SECONDS + live_heat_seconds, FIREPIT_HEAT_TIER_SECONDS, max_heat_seconds)
	return clampf(smooth_heat_seconds / max_heat_seconds * 100.0, 0.0, 100.0)
func firepit_next_scrapwood_progress_pct(state: Dictionary, now: int) -> float:
	if not firepit_active(now): return 0.0
	var burned := maxf(0.0, float(state.get("burned_scrapwood", 0.0)))
	var last_update := int(state.get("last_update", now))
	var live_elapsed := maxf(0.0, Time.get_unix_time_from_system() - float(last_update))
	burned += live_elapsed * FIREPIT_SCRAPWOOD_PER_SECOND
	var partial := fposmod(burned, 1.0)
	return clampf((1.0 - partial) * 100.0, 0.0, 100.0)
func _shutdown_firepit_state(state: Dictionary, now: int, reason: String) -> Dictionary:
	var cooling_bonus := _firepit_bonus_from_state(state, now)
	state["active"] = false
	state["igniting"] = false
	state["last_update"] = now
	state["started_unix"] = 0
	state["burned_scrapwood"] = 0.0
	state = set_firepit_cooling_from_bonus(state, now, cooling_bonus)
	state["shutdown_reason"] = reason
	return state
func _activate_firepit_state(state: Dictionary, now: int) -> Dictionary:
	state["active"] = true
	state["igniting"] = false
	state["started_unix"] = now - int(firepit_restart_heat_offset_seconds(firepit_decayed_cooling_bonus_from_state(state, now)))
	state["last_update"] = now
	state["burned_scrapwood"] = 0.0
	state["cooling_bonus"] = 0.0
	state["cooling_started_unix"] = 0
	state["shutdown_reason"] = ""
	return state
func passive_module_state(module_id: String, now: int) -> Dictionary:
	return ensure_passive_module_state(module_id, now)
func ensure_passive_module_state(module_id: String, now: int) -> Dictionary:
	if module_id.is_empty():
		module_id = WOODCUTTING_LOG_MODULE_ID
	if is_firepit_module(module_id):
		return ensure_firepit_state(now)
	if not host.passive_modules.has(module_id) or typeof(host.passive_modules[module_id]) != TYPE_DICTIONARY:
		host.passive_modules[module_id] = {
			"stored": 0,
			"time_seconds": PASSIVE_TIME_START,
			"yield": PASSIVE_YIELD_START,
			"capacity": PASSIVE_CAPACITY_START,
			"seeded": false,
			"last_update": now
		}
	var state := host.passive_modules[module_id] as Dictionary
	state["time_seconds"] = clampi(int(state.get("time_seconds", PASSIVE_TIME_START)), PASSIVE_TIME_MAX, PASSIVE_TIME_START)
	state["yield"] = clampi(int(state.get("yield", PASSIVE_YIELD_START)), PASSIVE_YIELD_START, PASSIVE_YIELD_MAX)
	state["capacity"] = clampi(int(state.get("capacity", PASSIVE_CAPACITY_START)), PASSIVE_CAPACITY_START, PASSIVE_CAPACITY_MAX)
	state["stored"] = clampi(int(state.get("stored", 0)), 0, int(state["capacity"]))
	state["seeded"] = bool(state.get("seeded", false))
	var last_update := int(state.get("last_update", now))
	if last_update <= 0 or last_update > now + 60:
		last_update = now
	state["last_update"] = last_update
	host.passive_modules[module_id] = state
	return state
func is_passive_module_unlocked(module_id: String) -> bool:
	var action: Dictionary = host._action_data("woodcutting", module_id)
	if action.is_empty():
		if is_firepit_module(module_id):
			return SkillState.host_skill_level(host, "woodcutting") >= WOODCUTTING_FIREPIT_UNLOCK_LEVEL
		return SkillState.host_skill_level(host, "woodcutting") >= WOODCUTTING_LOG_MODULE_UNLOCK_LEVEL
	return host._activity_unlock_runtime()._is_action_unlocked("woodcutting", action)
func sync_passive_module_unlocks(now: int) -> void:
	for action in host.actions_by_skill.get("woodcutting", []):
		var action_data := action as Dictionary
		if not is_passive_action(action_data): continue
		var module_id := str(action_data.get("id", WOODCUTTING_LOG_MODULE_ID))
		var state := ensure_passive_module_state(module_id, now)
		if is_firepit_module(module_id):
			if not is_passive_module_unlocked(module_id):
				state["active"] = false
				state["igniting"] = false
				state["last_update"] = now
				state["started_unix"] = 0
				state["burned_scrapwood"] = 0.0
				state["cooling_bonus"] = 0.0
				state["cooling_started_unix"] = 0
			host.passive_modules[module_id] = state
			continue
		if is_passive_module_unlocked(module_id):
			if not bool(state.get("seeded", false)):
				state["stored"] = mini(int(state.get("capacity", PASSIVE_CAPACITY_START)), int(state.get("stored", 0)) + 3)
				state["seeded"] = true
				state["last_update"] = now
		else:
			state["last_update"] = now
		host.passive_modules[module_id] = state


func process_passive_modules(now: int) -> void:
	if now == host.last_passive_process_unix or _launch_absence_is_scheduled(): return
	host.last_passive_process_unix = now
	sync_passive_module_unlocks(now)
	apply_passive_module_production(now)
	apply_firepit_fuel(now)


func reset_passive_module_timestamps(now: int) -> void:
	for action in host.actions_by_skill.get("woodcutting", []):
		var action_data := action as Dictionary
		if not is_passive_action(action_data): continue
		var module_id := str(action_data.get("id", WOODCUTTING_LOG_MODULE_ID))
		var state := ensure_passive_module_state(module_id, now)
		# Skipped time burns no fuel, so it cannot raise the fire's warmth either.
		if is_firepit_module(module_id) and bool(state.get("active", false)) and int(state.get("started_unix", 0)) > 0:
			state["started_unix"] = mini(now, int(state["started_unix"]) + maxi(0, now - int(state["last_update"])))
		state["last_update"] = now
		host.passive_modules[module_id] = state


func apply_passive_module_production(now: int) -> void:
	for action in host.actions_by_skill.get("woodcutting", []):
		var action_data := action as Dictionary
		if not is_passive_action(action_data): continue
		var module_id := str(action_data.get("id", WOODCUTTING_LOG_MODULE_ID))
		if is_firepit_module(module_id): continue
		var state := ensure_passive_module_state(module_id, now)
		if not is_passive_module_unlocked(module_id):
			state["last_update"] = now
			host.passive_modules[module_id] = state
			continue
		var capacity := int(state.get("capacity", PASSIVE_CAPACITY_START))
		var stored := clampi(int(state.get("stored", 0)), 0, capacity)
		if stored >= capacity:
			state["stored"] = capacity
			state["last_update"] = now
			host.passive_modules[module_id] = state
			continue
		var interval := maxi(PASSIVE_TIME_MAX, int(state.get("time_seconds", PASSIVE_TIME_START)))
		var last_update := int(state.get("last_update", now))
		var elapsed := maxi(0, mini(host._hub_surface()._hub_offline_cap_seconds(), now - last_update))
		if elapsed < interval:
			host.passive_modules[module_id] = state
			continue
		var cycles := int(floor(float(elapsed) / float(interval)))
		var produced := cycles * maxi(1, int(state.get("yield", PASSIVE_YIELD_START)))
		var next_stored := mini(capacity, stored + produced)
		var gained := next_stored - stored
		state["stored"] = next_stored
		state["last_update"] = now if next_stored >= capacity else last_update + cycles * interval
		host.passive_modules[module_id] = state
		if gained > 0:
			host._passive_firepit_surface()._float_passive_production_feedback(module_id, gained)

func passive_production_progress_pct(module_id: String, state: Dictionary, unlocked: bool, now: int) -> float:
	if not unlocked or not is_passive_module_unlocked(module_id): return 0.0
	var capacity := maxi(1, int(state.get("capacity", PASSIVE_CAPACITY_START)))
	var stored := clampi(int(state.get("stored", 0)), 0, capacity)
	if stored >= capacity: return 100.0
	var interval := maxi(PASSIVE_TIME_MAX, int(state.get("time_seconds", PASSIVE_TIME_START)))
	var elapsed := maxf(0.0, float(now) - float(state.get("last_update", now)))
	return clampf(float(elapsed) / float(interval) * 100.0, 0.0, 99.0)

# Burned past the last whole tenth, so not yet taken from the wallet.
func _firepit_fuel_due(burned: float, available_fuel: float) -> float:
	return clampf(burned - floorf(burned * 10.0 + 0.000001) / 10.0, 0.0, available_fuel)


func _unburned_scrapwood(state: Dictionary) -> float:
	var available_fuel: float = host.material_runtime.amount("scrapwood")
	return available_fuel - _firepit_fuel_due(maxf(0.0, float(state.get("burned_scrapwood", 0.0))), available_fuel)


func apply_firepit_fuel(now: int) -> void:
	if _launch_absence_is_scheduled(): return
	now = _simulated_now(now)
	var state := ensure_firepit_state(now)
	if not bool(state.get("active", false)):
		state["last_update"] = now
		host.passive_modules[WOODCUTTING_FIREPIT_MODULE_ID] = state
		return
	if not is_passive_module_unlocked(WOODCUTTING_FIREPIT_MODULE_ID):
		state = _shutdown_firepit_state(state, now, "locked")
		host.passive_modules[WOODCUTTING_FIREPIT_MODULE_ID] = state
		SkillState.invalidate_stat_caches(host)
		return
	var last_update := int(state.get("last_update", now))
	var elapsed := maxi(0, mini(host._hub_surface()._hub_offline_cap_seconds(), now - last_update))
	if elapsed <= 0:
		host.passive_modules[WOODCUTTING_FIREPIT_MODULE_ID] = state
		return
	var requested_fuel := float(elapsed) * FIREPIT_SCRAPWOOD_PER_SECOND
	var available_fuel: float = host.material_runtime.amount("scrapwood")
	if available_fuel <= 0.0001:
		# The last fuel was gone at the previous update; cooling began then.
		state = _shutdown_firepit_state(state, last_update, "no_fuel")
		state["last_update"] = now
		host.passive_modules[WOODCUTTING_FIREPIT_MODULE_ID] = state
		SkillState.invalidate_stat_caches(host)
		host._mark_save_dirty("firepit empty")
		return
	# The wallet holds Scrapwood in tenths, and a one-second tick burns a thirtieth.
	# Charging each tick on its own rounded that away (or up to a full tenth), so
	# the cost depended on how often this ran. The wallet is charged in whole
	# tenths of the burn total instead: one Scrapwood per 30 seconds at any tick
	# size. What has burned past the last whole tenth is still owed; it is read
	# from the burn total, which is saved, so closing the game cannot forgive it.
	var burned_before := maxf(0.0, float(state.get("burned_scrapwood", 0.0)))
	var fuel_due := _firepit_fuel_due(burned_before, available_fuel)
	var unburned_fuel := available_fuel - fuel_due
	var burned := requested_fuel if requested_fuel <= unburned_fuel + 0.000001 else unburned_fuel
	# Whole Scrapwood are counted with the same allowance as the charge, so the XP
	# for one arrives on the tick that pays for it, not the tick after.
	var previous_whole_scrapwood_burned := int(floorf(burned_before + 0.000001))
	# Go out on the tick that uses the last fuel, including an exact final tick.
	var exhausted := unburned_fuel <= requested_fuel + 0.000001
	if exhausted:
		host.material_runtime.set_amount("scrapwood", 0.0)
	else:
		var charge := floorf((fuel_due + burned) * 10.0 + 0.000001) / 10.0
		host.material_runtime.set_amount("scrapwood", available_fuel - charge)
	state["burned_scrapwood"] = burned_before + burned
	var whole_scrapwood_burned := int(floorf(burned_before + burned + 0.000001))
	var newly_burned_whole_scrapwood := maxi(0, whole_scrapwood_burned - previous_whole_scrapwood_burned)
	if newly_burned_whole_scrapwood > 0:
		award_firepit_burn_xp(newly_burned_whole_scrapwood, offline_start_unix < 0)
		if offline_start_unix >= 0: offline_scrapwood_burned += newly_burned_whole_scrapwood
	if exhausted:
		# Warmth is judged and starts to fade when the fuel ran out, not now.
		var burned_out_unix := last_update + int(floorf(burned / FIREPIT_SCRAPWOOD_PER_SECOND + 0.0001))
		state = _shutdown_firepit_state(state, burned_out_unix, "no_fuel")
		SkillState.invalidate_stat_caches(host)
		host._mark_save_dirty("firepit empty")
	else:
		state["shutdown_reason"] = ""
	state["last_update"] = now
	host.passive_modules[WOODCUTTING_FIREPIT_MODULE_ID] = state

func toggle_firepit_pressed(module_id: String, now: int) -> void:
	host._skill_swipe_activity_surface()._cancel_skill_swipe_feedback(false)
	host._passive_firepit_surface()._clear_passive_button_press()
	if not is_firepit_module(module_id) or not is_passive_module_unlocked(module_id): return
	host._onboarding_runtime().acknowledge_soft_interaction("firepit")
	host._save_runtime().settle_launch_absence()
	apply_firepit_fuel(now)
	if firepit_active(now):
		host.last_result = "Hold the firepit to put the fire out."
	else:
		begin_firepit_ignition(now)

func start_firepit(now: int) -> bool:
	if host.material_runtime.amount("scrapwood") < FIREPIT_MINIMUM_START_SCRAPWOOD:
		host.last_result = "You need one scrap wood to light the fire."
		return false
	var state := ensure_firepit_state(now)
	state = _activate_firepit_state(state, now)
	host.passive_modules[WOODCUTTING_FIREPIT_MODULE_ID] = state
	host.last_result = "Firepit lit."
	SkillState.invalidate_stat_caches(host)
	host._audio_director()._play_firepit_toggle_sfx(true)
	host._mark_save_dirty("firepit lit")
	host.save_game()
	host._update_ui(0.0, false)
	return true

func begin_firepit_ignition(now: int) -> bool:
	if host.material_runtime.amount("scrapwood") + 0.0001 < FIREPIT_START_SCRAPWOOD_COST:
		host.last_result = "You need one scrap wood to light the fire."
		host._passive_firepit_surface()._float_firepit_need_scrapwood()
		return false
	var state := ensure_firepit_state(now)
	if bool(state.get("igniting", false)): return false
	var cooling_bonus := firepit_decayed_cooling_bonus_from_state(state, now)
	state["active"] = false
	state["igniting"] = true
	state["started_unix"] = 0
	state["last_update"] = now
	state["burned_scrapwood"] = 0.0
	state = set_firepit_cooling_from_bonus(state, now, cooling_bonus)
	state["shutdown_reason"] = "igniting"
	host.passive_modules[WOODCUTTING_FIREPIT_MODULE_ID] = state
	host.last_result = "Feeding Scrapwood into the firepit..."
	host._mark_save_dirty("firepit ignition")
	host._update_ui(0.0, false)
	host._passive_firepit_surface().call_deferred("_launch_firepit_ignition_flyer")
	return true


func finish_firepit_ignition(now: int) -> void:
	var state := ensure_firepit_state(now)
	if not bool(state.get("igniting", false)) or bool(state.get("active", false)): return
	if host.material_runtime.amount("scrapwood") + 0.0001 < FIREPIT_START_SCRAPWOOD_COST:
		state = _shutdown_firepit_state(state, now, "no_fuel")
		host.passive_modules[WOODCUTTING_FIREPIT_MODULE_ID] = state
		host.last_result = "You need one scrap wood to light the fire."
		host._passive_firepit_surface()._float_firepit_need_scrapwood()
		host._update_ui(0.0, false)
		return
	host.material_runtime.set_amount("scrapwood", host.material_runtime.amount("scrapwood") - FIREPIT_START_SCRAPWOOD_COST)
	award_firepit_burn_xp(1, false)
	state = _activate_firepit_state(state, now)
	host.passive_modules[WOODCUTTING_FIREPIT_MODULE_ID] = state
	host.last_result = "Firepit lit."
	SkillState.invalidate_stat_caches(host)
	host._audio_director()._play_firepit_toggle_sfx(true)
	host._passive_firepit_surface()._float_firepit_xp_reward_from_fire()
	host._mark_save_dirty("firepit lit")
	host.save_game()
	host._update_ui(0.0, false)


func extinguish_firepit(now: int) -> void:
	host._save_runtime().settle_launch_absence()
	var state := ensure_firepit_state(now)
	state = _shutdown_firepit_state(state, now, "manual")
	host.passive_modules[WOODCUTTING_FIREPIT_MODULE_ID] = state
	host.last_result = "Warmth fading." if state.cooling_bonus > 0.0 else "Firepit stopped."
	SkillState.invalidate_stat_caches(host)
	host._audio_director()._play_firepit_toggle_sfx(false)
	host._mark_save_dirty("firepit stopped")
	host.save_game()
	host._update_ui(0.0, false)


func collect_passive_module(module_id: String, now: int) -> void:
	if not is_passive_module_unlocked(module_id): return
	var state := passive_module_state(module_id, now)
	var stored := maxi(0, int(state.get("stored", 0)))
	if stored <= 0: return
	var visible_logs_before := int(floor(host.material_runtime.amount("softwood") + 0.0001))
	var collected_amount: float = host.material_runtime.buffed_log_collection_amount_for_host("softwood", float(stored), host)
	host.material_runtime.add_amount("softwood", collected_amount)
	var visible_logs_gained := maxi(1, int(floor(host.material_runtime.amount("softwood") + 0.0001)) - visible_logs_before)
	state["stored"] = 0
	host.passive_modules[module_id] = state
	host._passive_firepit_surface()._float_log_currency_feedback(module_id, visible_logs_gained)
	host.save_game()
	host._update_ui(0.0, false)


func upgrade_passive_module(module_id: String, stat_type: String, now: int) -> bool:
	if stat_type not in ["time", "yield", "capacity"]: return false
	if not is_passive_module_unlocked(module_id): return false
	if passive_upgrade_maxed(module_id, stat_type, now): return false
	var cost := passive_upgrade_cost(module_id, stat_type, now)
	if host.material_runtime.amount("softwood") + 0.0001 < float(cost): return false
	var state := passive_module_state(module_id, now)
	var old_value := passive_upgrade_value(module_id, stat_type, now)
	var new_value := passive_next_upgrade_value(module_id, stat_type, now)
	if not bool(host.material_runtime.spend_amount("softwood", float(cost))): return false
	if stat_type == "time":
		state["time_seconds"] = new_value
	elif stat_type == "yield":
		state["yield"] = new_value
	elif stat_type == "capacity":
		state["capacity"] = new_value
		state["stored"] = mini(int(state.get("stored", 0)), int(state.get("capacity", PASSIVE_CAPACITY_START)))
	host.passive_modules[module_id] = state
	host._audio_director()._play_passive_upgrade_sfx()
	host._passive_firepit_surface()._pop_passive_upgrade_button(module_id, stat_type)
	host._passive_firepit_surface()._float_passive_upgrade_feedback(module_id, stat_type, cost, old_value, new_value)
	host.save_game()
	host._update_ui(0.0, false)
	return true


func passive_upgrade_value(module_id: String, stat_type: String, now: int) -> int:
	var state := passive_module_state(module_id, now)
	if stat_type == "time":
		return int(state.get("time_seconds", PASSIVE_TIME_START))
	if stat_type == "yield":
		return int(state.get("yield", PASSIVE_YIELD_START))
	return int(state.get("capacity", PASSIVE_CAPACITY_START))


func passive_upgrade_maxed(module_id: String, stat_type: String, now: int) -> bool:
	var value := passive_upgrade_value(module_id, stat_type, now)
	if stat_type == "time":
		return value <= PASSIVE_TIME_MAX
	if stat_type == "yield":
		return value >= PASSIVE_YIELD_MAX
	return value >= PASSIVE_CAPACITY_MAX


func passive_next_upgrade_value(module_id: String, stat_type: String, now: int) -> int:
	var value := passive_upgrade_value(module_id, stat_type, now)
	if stat_type == "time":
		return maxi(PASSIVE_TIME_MAX, value - 5)
	if stat_type == "yield":
		return mini(PASSIVE_YIELD_MAX, value + 1)
	if value < 80:
		return mini(80, value + 10)
	if value < 200:
		return mini(200, value + 20)
	return mini(PASSIVE_CAPACITY_MAX, value + 50)


func passive_upgrade_step_index(module_id: String, stat_type: String, now: int) -> int:
	var value := passive_upgrade_value(module_id, stat_type, now)
	if stat_type == "time":
		return int(round(float(PASSIVE_TIME_START - value) / 5.0))
	if stat_type == "yield":
		return value - PASSIVE_YIELD_START
	if value < 80:
		return int(round(float(value - PASSIVE_CAPACITY_START) / 10.0))
	if value < 200:
		return 6 + int(round(float(value - 80) / 20.0))
	return 12 + int(round(float(value - 200) / 50.0))


func passive_upgrade_cost(module_id: String, stat_type: String, now: int) -> int:
	if passive_upgrade_maxed(module_id, stat_type, now): return 0
	var step_index := passive_upgrade_step_index(module_id, stat_type, now)
	if step_index < 6:
		return 1 + int(step_index / 2.0)
	return int(floor(4.0 + pow(float(step_index - 5), 1.58) * 2.75))
