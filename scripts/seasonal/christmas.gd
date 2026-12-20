extends RefCounted

signal lamp_access_changed

const ACTION_ID := "search-santas-workshop"
const WORKSHOP_TEXTURES := {
	"cabinet": "res://assets/content/events/christmas/cabinet.png",
	"gifts": "res://assets/content/events/christmas/gifts.png",
	"toys": "res://assets/content/events/christmas/toys.png",
	"supplies": "res://assets/content/events/christmas/supplies.png",
}
const MAX_SEARCHES := 12
const PAIRS := 6
const HARD_PAIRS := 18
var hard := false
var other_matched := 0
var other_earned := 0
const SkillState = preload("res://scripts/progression/skill_state.gd")
var picker: CanvasLayer
var lamps := 0:
	set(value):
		if value == lamps: return
		lamps = value
		lamp_access_changed.emit()
var workshop_action: Dictionary = {}
var searches := 0
var first_day := 0
var last_day := 0
var day := 0
var matched := 0
var earned := 0
var cards: Array[int] = []
var offline_date_override := 0


func picker_visible() -> bool:
	return is_instance_valid(picker) and not picker.is_queued_for_deletion()


func configure(events: Variant) -> void:
	var event: Variant = events.get("christmas-2026") if events is Dictionary else null
	first_day = 0
	last_day = 0
	workshop_action = {}
	if event is Dictionary and event.get("enabled") == true:
		first_day = int(event.get("first_day", 0))
		last_day = int(event.get("last_day", 0))


func today() -> int:
	var date := Time.get_date_dict_from_system()
	return date.year * 10000 + date.month * 100 + date.day


func active_date() -> int:
	return offline_date_override if offline_date_override > 0 else today()


func date_for_unix(unix_time: int) -> int:
	var tz := Time.get_time_zone_from_system()
	var bias_seconds := int(tz.get("bias", 0)) * 60
	var date := Time.get_date_dict_from_unix_time(unix_time + bias_seconds)
	return int(date.year) * 10000 + int(date.month) * 100 + int(date.day)


func available(date: int) -> bool:
	return first_day > 0 and date >= first_day and date <= last_day and date >= day


func sync_expiry(host) -> void:
	# The offline simulation must settle pre-midnight work before the live cutoff.
	if offline_date_override > 0 or host._save_runtime().pending_post_load_saved_at >= 0: return
	var active := available(today())
	if not active: searches = 0
	if host.activity_data_catalog.sync_seasonal_action(host, "build", workshop_action, active):
		lamp_access_changed.emit()


func open_lamp(host, source: Control, callback := Callable()) -> void:
	if lamps <= 0 or picker_visible(): return
	picker = preload("res://scripts/seasonal/xp_lamp.gd").new()
	host.add_child(picker)
	picker.setup(host, source, callback)


func pair_count() -> int:
	return HARD_PAIRS if hard else PAIRS


func other_complete() -> bool:
	# Normal draws six different symbols from eight, so its mask isn't fixed.
	# Count matches even when candy storage was full at the time of the win.
	var mask := other_matched
	var pairs := 0
	while mask > 0:
		mask &= mask - 1
		pairs += 1
	return pairs >= (PAIRS if hard else HARD_PAIRS)


func can_train_on(date: int) -> bool:
	return start(date) and count() < pair_count()


func can_train() -> bool:
	return can_train_on(active_date())


func switch_board() -> void:
	var old_mask := matched
	var old_earned := earned
	matched = other_matched
	earned = other_earned
	other_matched = old_mask
	other_earned = old_earned
	hard = not hard
	cards.clear()
	start(day)


func start(date: int) -> bool:
	if not available(date): return false
	if day == date and not cards.is_empty(): return true
	if day != date:
		other_matched = 0
		other_earned = 0
		matched = 0
		earned = 0
		searches = 0
	day = date
	# Rebuild the same puzzle after a restart without touching gameplay RNG.
	var rng := RandomNumberGenerator.new()
	rng.seed = day
	var icons := range(1, HARD_PAIRS + 1 if hard else 9)
	cards.clear()
	for i in pair_count():
		var icon: int = icons.pop_at(rng.randi_range(0, icons.size() - 1))
		cards.append(icon)
		cards.append(icon)
	for i in range(cards.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap := cards[i]
		cards[i] = cards[j]
		cards[j] = swap
	return true


func grant_search_for_date(date: int) -> void:
	if can_train_on(date) and searches < MAX_SEARCHES:
		searches += 1


func grant_search() -> void:
	grant_search_for_date(active_date())


func sync_to_date(date: int) -> void:
	if available(date):
		if day != date:
			start(date)
	else:
		# Expired past last_day: never carry prior-day searches forward; preserve lamps.
		searches = 0


func solved(index: int) -> bool:
	return (matched & (1 << (cards[index] - 1))) != 0


func count() -> int:
	var total := 0
	for i in cards.size():
		if solved(i): total += 1
	return total >> 1


func match_pair(a: int, b: int, date: int) -> int:
	if date != day or not available(date): return 0
	if a < 0 or b < 0 or a >= cards.size() or b >= cards.size(): return 0
	if a == b or solved(a) or solved(b) or searches <= 0: return 0
	searches -= 1
	if cards[a] != cards[b]: return 0
	matched |= 1 << (cards[a] - 1)
	if count() == pair_count(): lamps += 2 if hard else 1
	return 1


func lamp_xp(host, skill: String) -> int:
	if not host.skills.has(skill) or not SkillState.has_skill_id(host.skill_defs, skill): return 0
	return 10 * SkillState.host_skill_level(host, skill)


func redeem(host, skill: String) -> int:
	if lamps <= 0: return 0
	var amount := lamp_xp(host, skill)
	if amount <= 0: return 0
	lamps -= 1
	host._action_runtime()._apply_xp_reward_map(skill, {skill: amount})
	SkillState.recalculate_level(host, skill)
	host._passive_modules_runtime().sync_passive_module_unlocks(host._unix_now())
	host._mark_save_dirty("Christmas XP lamp")
	host.save_game()
	host._update_ui(0.0, true)
	return amount


# Offline replay can use the definition without putting a retired card back on screen.
func offline_workshop(saved_at_unix: int) -> Dictionary:
	if saved_at_unix <= 0 or not available(date_for_unix(saved_at_unix)): return {}
	return workshop_action


func for_save() -> Dictionary:
	return {"lamps": lamps, "day": day, "searches": searches, "hard": hard,
		"matched": other_matched if hard else matched, "earned": other_earned if hard else earned,
		"hard_matched": matched if hard else other_matched, "hard_earned": earned if hard else other_earned}


func restore(raw: Variant) -> void:
	day = 0
	hard = false
	other_matched = 0
	other_earned = 0
	lamps = 0
	searches = 0
	earned = 0
	matched = 0
	cards.clear()
	if not raw is Dictionary: return
	var date: Variant = raw.get("day")
	var mask: Variant = raw.get("matched")
	if typeof(date) not in [TYPE_INT, TYPE_FLOAT] or typeof(mask) not in [TYPE_INT, TYPE_FLOAT]: return
	if date >= 20261201 and date <= 20261231 and mask >= 0 and mask <= 255:
		day = int(date)
		var remaining: Variant = raw.get("lamps")
		if typeof(remaining) in [TYPE_INT, TYPE_FLOAT]:
			lamps = clampi(int(remaining), 0, 57)
		var bank: Variant = raw.get("searches")
		if typeof(bank) in [TYPE_INT, TYPE_FLOAT]:
			searches = clampi(int(bank), 0, MAX_SEARCHES)
		matched = int(mask)
		var saved: Variant = raw.get("earned")
		if typeof(saved) in [TYPE_INT, TYPE_FLOAT]:
			earned = clampi(int(saved), 0, PAIRS)
		var hard_mask: Variant = raw.get("hard_matched")
		var hard_saved: Variant = raw.get("hard_earned")
		if typeof(hard_mask) in [TYPE_INT, TYPE_FLOAT]:
			other_matched = clampi(int(hard_mask), 0, (1 << HARD_PAIRS) - 1)
		if typeof(hard_saved) in [TYPE_INT, TYPE_FLOAT]:
			other_earned = clampi(int(hard_saved), 0, HARD_PAIRS)
		if raw.get("hard", false) == true: switch_board()
