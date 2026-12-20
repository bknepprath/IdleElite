extends RefCounted

signal changed
signal drops_logged

const GearArt := preload("res://scripts/ui/arena_gear_art.gd")
const STANDARD := 1
const SHINY := 2
const SHINY_PLUS := 3
const LOG_KEYS := {STANDARD:"normal", SHINY:"shiny", SHINY_PLUS:"shiny_plus"}
const LABELS := {STANDARD:"Normal", SHINY:"Shiny", SHINY_PLUS:"Shiny+"}
const PALETTES := {STANDARD:"", SHINY:GearArt.SHINY, SHINY_PLUS:GearArt.SHINY_PLUS}
const BEST_IN_SLOT := "best_in_slot"
const RAREST := "rarest"
const MANUAL := "manual"
const MODES := [BEST_IN_SLOT, RAREST, MANUAL]
const MODE_NAMES := {BEST_IN_SLOT:"Best in Slot", RAREST:"Rarest", MANUAL:"Manual"}

var host
var art := GearArt.new()
var panel: Control
var rules := {}
var items := {}
var arenas := {}
var _roll_tables := {}
var auto_equip_mode := BEST_IN_SLOT
var auto_equip_new_drops: bool:
	get: return auto_equip_mode != MANUAL
var _legacy_items := {}
var owned := {}
# Count actual finds separately from the appearances each one unlocks.
var drop_log := {}
# Only the primary enemies which award a roll count. Summons, clear dice and
# manually granted items cannot be inferred from the equipment collection.
var kills := {}
var offline_credit := {}
# Preserve valid unlocks from a different catalog without using unknown art or stats.
var _unlisted_owned := {}
var equipped := {}
var colors := {}
var unseen := {}
var rng := RandomNumberGenerator.new()

func _init(game) -> void:
	host = game

func configure(definition: Dictionary) -> void:
	rules = definition
	items.clear()
	_legacy_items.clear()
	arenas.clear()
	_roll_tables.clear()
	for index in range(rules.sets.size()):
		var entry: Dictionary = rules.sets[index]
		var keys := []
		for tier in range(entry.drops.size()):
			var item := _make_item(entry, index, entry.drops[tier], rules.rarities[tier])
			keys.append(item.key)
			items[item.key] = item
		arenas[str(entry.action)] = keys
		_roll_tables[entry.action] = _roll_table(keys)
		# Old preview items stay wearable. They never enter a drop roll.
		for old in entry.get("legacy", []):
			var item := _make_item(entry, index, old, old.rarity)
			_legacy_items[item.key] = item
			if owned.has(item.key): items[item.key] = item

func _make_item(entry: Dictionary, index: int, drop: Dictionary, rarity: String) -> Dictionary:
	var odds := int(drop.get("odds", 0))
	var shiny := odds * int(rules.shiny_multiplier)
	return {
		"key": str(entry.action) + ":" + str(drop.slot),
		"action": entry.action, "index": index, "arena": entry.name,
		"name": drop.name, "slot": drop.slot, "cell": int(drop.cell),
		"rarity": rarity, "stat": rules.stats[drop.slot],
		"odds": odds, "bonus": float(drop.bonus),
		"rates": {STANDARD:odds, SHINY:shiny, SHINY_PLUS:shiny * int(rules.shiny_plus_multiplier)}
	}

# Keep every normal and shiny interval in place. Shiny+ takes only previous
# misses. Defeats and all four clear dice consume one random number each.
func _roll_table(keys: Array) -> Array[Dictionary]:
	var table: Array[Dictionary] = []
	var end := 0.0
	for ranks in [[STANDARD, SHINY], [SHINY_PLUS]]:
		for key in keys:
			for rank in ranks:
				end += 1.0 / float(items[key].rates[rank])
				table.append({"end":end, "key":key, "rank":rank})
	return table

func reset() -> void:
	if showing(): panel.close()
	for key in _legacy_items: items.erase(key)
	auto_equip_mode = BEST_IN_SLOT
	owned.clear()
	drop_log.clear()
	kills.clear()
	offline_credit.clear()
	_unlisted_owned.clear()
	equipped.clear()
	colors.clear()
	unseen.clear()

func showing() -> bool:
	return is_instance_valid(panel) and panel.visible and not panel.is_queued_for_deletion()

func open(action_id := "") -> void:
	if showing() or arenas.is_empty(): return
	panel = preload("res://scripts/ui/arena_gear_panel.gd").new()
	host.add_child(panel)
	panel.setup(host, self, action_id)

func for_save() -> Dictionary:
	return {"version":5, "auto_equip_new_drops":auto_equip_new_drops,
			"kills":kills.duplicate(), "offline_credit":offline_credit.duplicate(true),
			"auto_equip_mode":auto_equip_mode, "drop_log":drop_log.duplicate(true),
			"owned":owned.merged(_unlisted_owned), "equipped":equipped.duplicate(),
			"colors":colors.duplicate(), "unseen":unseen.keys()}

static func _rank(value: Variant) -> int:
	if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)): return 0
	return int(value) if value >= STANDARD and value <= SHINY_PLUS and value == int(value) else 0

static func _counter(value: Variant) -> int:
	if typeof(value) not in [TYPE_FLOAT, TYPE_INT]: return 0
	# Limit to whole numbers that round-trip through JSON.
	if not is_finite(float(value)) or value < 0 or value > 9007199254740991: return 0
	return int(value) if value == int(value) else 0

static func _counts(log_data: Variant, key: String, rank: int) -> Dictionary:
	var row: Variant = log_data.get(key) if log_data is Dictionary else null
	var counts := {}
	for tier in LOG_KEYS:
		var name: String = LOG_KEYS[tier]
		var count := _counter(row.get(name)) if row is Dictionary else 0
		# A higher tier can be the first find. Seed only the confirmed tier
		# for older saves that predate the log.
		counts[name] = maxi(1, count) if tier == rank else count
	return counts

static func regresses(previous: Variant, current: Variant) -> bool:
	if not previous is Dictionary: return false
	if previous.get("kills") is Dictionary:
		var latest: Dictionary = current.kills if current is Dictionary and current.get("kills") is Dictionary else {}
		for id in previous.kills:
			if id is String and not id.is_empty() and _counter(previous.kills[id]) > _counter(latest.get(id)): return true
	if not previous.get("owned") is Dictionary: return false
	var newer: Dictionary = current.owned if current is Dictionary and current.get("owned") is Dictionary else {}
	for key in previous.owned:
		if not key is String or key.is_empty(): continue
		var rank := _rank(previous.owned[key])
		if rank == 0: continue
		var next_rank := _rank(newer.get(key, 0))
		if rank > next_rank: return true
		if previous.get("drop_log") is Dictionary and previous.drop_log.has(key):
			var before := _counts(previous.drop_log, key, rank)
			var after := _counts(current.get("drop_log"), key, next_rank)
			for name in before:
				if after[name] < before[name]: return true
	return false

func restore(data: Variant) -> void:
	reset()
	if not data is Dictionary:
		changed.emit()
		return
	if data.get("auto_equip_mode") is String and data.auto_equip_mode in MODES:
		auto_equip_mode = data.auto_equip_mode
	elif data.get("auto_equip_new_drops") is bool and not data.auto_equip_new_drops:
		auto_equip_mode = MANUAL
	if data.get("kills") is Dictionary:
		for id in data.kills:
			if not id is String or id.is_empty(): continue
			var n := _counter(data.kills[id])
			if n > 0: kills[id] = n
	if data.get("offline_credit") is Dictionary:
		for id in arenas:
			var credit: Variant = data.offline_credit.get(id)
			if credit is Array and credit.size() == 2 and _fraction(credit[0]) and _fraction(credit[1]):
				offline_credit[id] = credit.duplicate()
	var saved: Dictionary = data.owned if data.get("owned") is Dictionary else {}
	var palette: Dictionary = data.colors if data.get("colors") is Dictionary else {}
	for key in saved:
		if not key is String or key.is_empty(): continue
		var rank := _rank(saved[key])
		if rank < STANDARD: continue
		drop_log[key] = _counts(data.get("drop_log"), key, rank)
		if _legacy_items.has(key): items[key] = _legacy_items[key]
		if not items.has(key):
			_unlisted_owned[key] = rank
			continue
		owned[key] = rank
		# Versions 1-3 saved the selected shiny palette as true.
		var color: Variant = palette.get(key)
		var selected := SHINY if color is bool and color else _rank(color)
		if selected > STANDARD and selected <= rank: colors[key] = selected
	if data.get("equipped") is Dictionary:
		for slot in rules.get("stats", {}):
			var key: Variant = data.equipped.get(slot)
			if key is String and owned.has(key) and items[key].slot == slot: equipped[slot] = key
	if data.get("unseen") is Array:
		for key in data.unseen:
			if key is String and owned.has(key): unseen[key] = true
	changed.emit()

static func _fraction(value: Variant) -> bool:
	return typeof(value) in [TYPE_FLOAT, TYPE_INT] and value >= 0.0 and value < 1.0

# Kills and final clear rolls use the same mutually exclusive loot table.
func draw_drop(action_id: String, roll: float) -> Dictionary:
	if not arenas.has(action_id) or roll < 0.0 or roll >= 1.0: return {}
	for outcome in _roll_tables[action_id]:
		if roll < outcome.end: return {"key":outcome.key, "rank":outcome.rank}
	return {}

func repeat_xp(key: String, rank := STANDARD) -> int:
	if not items.has(key) or _legacy_items.has(key): return 0
	var odds := float(items[key].rates[rank])
	return maxi(1, roundi(sqrt(odds / float(rules.repeat_xp_odds_unit))))

func _roll(action_id: String) -> Dictionary:
	var drop := draw_drop(action_id, rng.randf())
	if not drop.is_empty():
		drop.fresh = _claim(drop.key, drop.rank)
		drop.xp = 0 if drop.fresh else repeat_xp(drop.key, drop.rank)
	return drop

func on_defeat(action_id: String) -> Dictionary:
	if not arenas.has(action_id): return {}
	kills[action_id] = int(kills.get(action_id, 0)) + 1
	var drop := _roll(action_id)
	_record_drops(not drop.is_empty() and drop.fresh)
	return drop

func roll_clear_bonus(action_id: String) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	if not arenas.has(action_id): return results
	var found := false
	var fresh := false
	for i in range(int(rules.clear_bonus_rolls)):
		# Resolve in order so a second copy within one clear is already a repeat.
		var drop := _roll(action_id)
		if not drop.is_empty():
			found = true
			if drop.fresh: fresh = true
		results.append(drop)
	if found: _record_drops(fresh)
	return results

func _record_drops(fresh: bool) -> void:
	if fresh: _save_change()
	else:
		# Misses and repeats only refresh the log. A kill can pay zero XP.
		if host != null: host._mark_save_dirty("arena log")
		drops_logged.emit()

func collect(key: String, rank := STANDARD) -> bool:
	if not items.has(key) or _legacy_items.has(key) or not LOG_KEYS.has(rank): return false
	var fresh := _claim(key, rank)
	_record_drops(fresh)
	return fresh

func _claim(key: String, rank: int) -> bool:
	if not drop_log.has(key): drop_log[key] = {"normal":0, "shiny":0, "shiny_plus":0}
	drop_log[key][LOG_KEYS[rank]] += 1
	if int(owned.get(key, 0)) >= rank: return false
	var first_find := not owned.has(key)
	owned[key] = rank
	unseen[key] = true
	var slot: String = items[key].slot
	# Respect deliberate overrides in every other slot. Only a newly found
	# winner may change the current slot. Keep the worn piece on ties.
	if auto_equip_new_drops and _best_in_slot(slot, auto_equip_mode) == key:
		equipped[slot] = key
	if rank > STANDARD and (first_find or (auto_equip_new_drops and equipped.get(slot) == key)):
		colors[key] = rank
	return true

func set_auto_equip_new_drops(enabled: bool) -> void:
	if enabled != auto_equip_new_drops:
		set_auto_equip_mode(BEST_IN_SLOT if enabled else MANUAL)

func set_auto_equip_mode(mode: String) -> void:
	if mode not in MODES or mode == auto_equip_mode: return
	auto_equip_mode = mode
	_save_change()

func cycle_auto_equip_mode() -> void:
	set_auto_equip_mode(MODES[(MODES.find(auto_equip_mode) + 1) % MODES.size()])

func mode_name() -> String:
	return MODE_NAMES[auto_equip_mode]

func _find_odds(key: String) -> int:
	return items[key].rates[owned[key]]

func _preferred(key: String, current: String, mode: String) -> bool:
	if current.is_empty(): return true
	if mode == RAREST:
		var odds := _find_odds(key)
		var other := _find_odds(current)
		if odds != other: return odds > other
	return items[key].bonus > items[current].bonus

func _best_in_slot(slot: String, mode: String) -> String:
	var best: String = equipped.get(slot, "")
	for key in owned:
		if items[key].slot == slot and _preferred(key, best, mode): best = key
	return best

func equip_best() -> void:
	# One-tap equip follows the chosen mode. In Manual this is a one-time
	# strongest outfit without enabling automatic replacements.
	var best := {}
	for slot in rules.stats:
		var key := _best_in_slot(slot, auto_equip_mode)
		if not key.is_empty(): best[slot] = key
	if best == equipped: return
	equipped = best
	_save_change()

func comparison(key: String) -> Dictionary:
	if not owned.has(key): return {}
	var item: Dictionary = items[key]
	var current := equipped_item(item.slot)
	if current.is_empty() or current.key == key: return {}
	return {"name":current.name, "bonus":current.bonus, "delta":float(item.bonus) - float(current.bonus)}

func previous_items() -> Array:
	return _legacy_items.keys().filter(func(key): return owned.has(key))

func toggle(key: String) -> void:
	if not owned.has(key): return
	var slot: String = items[key].slot
	if equipped.get(slot) == key: equipped.erase(slot)
	else: equipped[slot] = key
	unseen.erase(key)
	_save_change()

func picture(key: String, rank := 0) -> Texture2D:
	if rank == 0: rank = colors.get(key, STANDARD)
	return art.texture(items[key], PALETTES[rank])

func toggle_color(key: String) -> void:
	var highest := int(owned.get(key, 0))
	if highest <= STANDARD: return
	var selected := int(colors.get(key, STANDARD))
	if selected == highest: colors.erase(key)
	else: colors[key] = selected + 1
	unseen.erase(key)
	_save_change()

func mark_seen(key: String) -> void:
	if unseen.erase(key): _save_change()

func _save_change() -> void:
	if host != null: host._mark_save_dirty("arena gear")
	changed.emit()

func bonus(stat: String) -> float:
	var total := 0.0
	for key in equipped.values():
		if items[key].stat == stat:
			total += float(items[key].bonus)
	return total

func burst_bonus() -> int:
	return 0 if equipped.is_empty() else int(rules.burst_bonus) + int(bonus("Burst"))

func equipped_item(slot: String) -> Dictionary:
	return items.get(equipped.get(slot, ""), {})

func count_for(action_id: String) -> int:
	var total := 0
	for key in arenas.get(action_id, []):
		if owned.has(key): total += 1
	return total
