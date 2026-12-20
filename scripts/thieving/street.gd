extends RefCounted

const ACTION := "steal-the-whole-street"
# The seven street props can go in any order. The shop follows them, then the sun.
const PROPS := ["sign", "pot", "crate", "door", "awning", "lamp", "bush"]
const SHOP := "shop"
const SUN := "sun"
const ORDER := ["sign", "pot", "crate", "door", "awning", "lamp", "bush", "shop", "sun"]
const MAX_WORK := 100
const MAX_CLEARS := 1_000_000_000

var rules := {}
var target := ""
var clears := 0
var taken := {}
# Successes put into each remaining object. An object is loose at needs(id).
var work := {}
# Remember a berry spent on the stroke that loosened an item. Pulling it
# manually before the next cycle must pay just as much as an idle pull.
var boosted := {}


func _init() -> void:
	configure({})
	reset()


# Keeps a cleaned copy, so callers never share rules with this state.
func configure(definition: Dictionary) -> void:
	var costs := {}
	var raw_costs := _dictionary(definition.get("work"))
	for id: String in ORDER:
		costs[id] = maxi(1, _whole(raw_costs.get(id), MAX_WORK))
	var links := {}
	var raw_links := _dictionary(definition.get("links"))
	for id: String in PROPS:
		var partner: Variant = raw_links.get(id)
		if partner is String and partner != id and PROPS.has(partner):
			links[id] = partner
	var payout := {}
	var raw_payout := _dictionary(definition.get("payout"))
	for item: Variant in raw_payout:
		var amount := _whole(raw_payout[item], MAX_CLEARS)
		if item is String and amount > 0: payout[item] = amount
	var upgrade_at := []
	var raw_upgrades: Variant = definition.get("upgrade_at")
	if raw_upgrades is Array:
		for value: Variant in raw_upgrades:
			var threshold := _whole(value, MAX_CLEARS)
			if threshold > 0: upgrade_at.append(threshold)
	rules = {"work": costs, "links": links, "payout": payout, "upgrade_at": upgrade_at}


func reset() -> void:
	restore({})


func for_save() -> Dictionary:
	return {"version": 1, "target": target, "clears": clears, "taken": taken.duplicate(), "work": work.duplicate(), "boosted": boosted.duplicate()}


func restore(data: Variant) -> void:
	var saved := _clean(data)
	clears = saved.clears
	taken = saved.taken
	work = saved.work
	target = saved.target
	boosted.clear()
	for id: String in work:
		if saved.boosted.has(id) and loose(id): boosted[id] = true
	if not can_target(target): target = _next_target()


# Within one street, objects only move toward the sack. A clear starts the next
# street empty, so a higher clear count always wins. Changing target is free.
static func regresses(before: Variant, after: Variant) -> bool:
	var stored := _clean(before)
	var live := _clean(after)
	if live.clears != stored.clears: return live.clears < stored.clears
	# Devices can take different routes through the same street. Only a
	# strictly older state should prevent other progress from syncing.
	return _lost_work(stored, live) and not _lost_work(live, stored)


static func _lost_work(stored: Dictionary, live: Dictionary) -> bool:
	for id: String in stored.taken:
		if not live.taken.has(id): return true
	for id: String in stored.work:
		if not live.taken.has(id) and int(live.work.get(id, 0)) < int(stored.work[id]): return true
	return false


func can_target(id: String) -> bool:
	if not ORDER.has(id) or taken.has(id): return false
	if id == SHOP: return taken.size() >= PROPS.size()
	if id == SUN: return taken.size() > PROPS.size()
	return true


func needs(id: String) -> int:
	if not ORDER.has(id): return 0
	var base: int = rules.work[id]
	if clears == 0: return ceili(base * 0.5)
	# Each crowbar level eases the heaviest objects again and reaches one weight lower.
	var heaviest: int = rules.work.values().max()
	var saved := 0
	for step in upgrade_level():
		if base >= heaviest - step: saved += 1
	return maxi(1, base - saved)


func loose(id: String) -> bool:
	return can_target(id) and int(work.get(id, 0)) >= needs(id)


func choose(id: String) -> bool:
	if not can_target(id): return false
	target = id
	return true


func pull(id: String) -> Dictionary:
	return _take(id) if loose(id) else {}


# Call once for each successful action, live or offline.
func advance(berry_used := false) -> Dictionary:
	if not can_target(target): target = _next_target()
	if loose(target): return _take(target, berry_used)
	work[target] = int(work.get(target, 0)) + 1
	var ready := loose(target)
	if berry_used and ready: boosted[target] = true
	return _event(target, ready)


func upgrade_level() -> int:
	var level := 0
	for threshold: int in rules.upgrade_at:
		if clears >= threshold: level += 1
	return level


func _take(id: String, berry_used := false) -> Dictionary:
	var double_loot := berry_used or boosted.has(id)
	var event := _event(id)
	_steal(id, event)
	var partner: String = rules.links.get(id, "")
	if not partner.is_empty() and not taken.has(partner):
		_steal(partner, event)
		event.rewards["berries"] = 1
	if taken.size() == ORDER.size():
		_clear_street(event)
	elif not can_target(target):
		target = _next_target()
	if double_loot:
		for item in event.rewards: event.rewards[item] *= 2
	return event


func _steal(id: String, event: Dictionary) -> void:
	taken[id] = true
	work.erase(id)
	boosted.erase(id)
	event.stolen.append(id)


func _clear_street(event: Dictionary) -> void:
	var level := upgrade_level()
	clears = mini(clears + 1, MAX_CLEARS)
	taken.clear()
	work.clear()
	boosted.clear()
	target = _next_target()
	event.cleared = true
	event.upgrade = upgrade_level() > level
	for item: String in rules.payout:
		event.rewards[item] = int(event.rewards.get(item, 0)) + int(rules.payout[item])


# ORDER reaches each partner before the object that would drag it along. Moving
# one leader forward gives idle play a single combo, different on each street.
func _next_target() -> String:
	if can_target(ORDER[0]): return ORDER[0]
	var leaders: Array = rules.links.keys()
	if not leaders.is_empty():
		var leader: String = leaders[clears % leaders.size()]
		if can_target(leader): return leader
	for id: String in ORDER:
		if can_target(id): return id
	return ""


static func _event(id: String, is_loose := false) -> Dictionary:
	return {"target": id, "loose": is_loose, "stolen": [], "cleared": false, "rewards": {}, "upgrade": false}


# Restore and rollback checks share this rule-free view. Discarded junk or a
# later balance change must never make a repaired save look like lost progress.
static func _clean(data: Variant) -> Dictionary:
	var source := _dictionary(data)
	var raw_taken := _dictionary(source.get("taken"))
	var raw_work := _dictionary(source.get("work"))
	var raw_boosts := _dictionary(source.get("boosted"))
	var boosts := {}
	var stolen := {}
	for id: String in PROPS:
		if _is_true(raw_taken.get(id)): stolen[id] = true
	if stolen.size() == PROPS.size() and _is_true(raw_taken.get(SHOP)): stolen[SHOP] = true
	# Taking the sun ends the street, so a saved street always still has it.
	var amounts := {}
	for id: String in ORDER:
		if stolen.has(id): continue
		if id == SHOP and stolen.size() < PROPS.size(): continue
		if id == SUN and not stolen.has(SHOP): continue
		var amount := _whole(raw_work.get(id), MAX_WORK)
		if amount > 0: amounts[id] = amount
		if amount > 0 and _is_true(raw_boosts.get(id)): boosts[id] = true
	var saved_target: Variant = source.get("target")
	return {
		"target": saved_target if saved_target is String else "",
		"clears": _whole(source.get("clears"), MAX_CLEARS),
		"taken": stolen,
		"work": amounts,
		"boosted": boosts,
	}


static func _dictionary(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func _is_true(value: Variant) -> bool:
	return value is bool and value


# JSON turns integers into floats. Anything that is not a whole count becomes zero.
static func _whole(value: Variant, limit: int) -> int:
	if not (value is int or value is float): return 0
	if not is_finite(value) or value < 0 or value != floorf(value): return 0
	return int(minf(value, limit))
