extends RefCounted

# Rules and state of one living scene. The standard activity cycle drives it:
# every success or miss, live or while away, goes through advance(). Stages only
# read this state, so a scene plays the same with nobody looking.

const MODES := ["round", "duel", "wave", "climb", "stock", "search", "rest", "timelines", "builders", "tank", "praise"]
const MAX_COUNT := 1_000_000_000
const EPS := 0.0001
const COMFORT_MAX := 5
const COMFORT_FADE_SECONDS := 120.0
const COMFORT_STEP := 0.1
const COMBO_MAX := 10

var skill := ""
var id := ""
var kind := ""
var mode := "round"
var rules := {}

# Steps in this round, the height of a climb, or what a felled tree left over.
var step := 0.0
var rounds := 0
var hurt := 0
var best := 0.0
var levels := {}
# Finds by number. Keys are strings because JSON has no other kind.
var found := {}
var choice := -1
var opened := []
# Seconds each slot has been filling.
var stock := []
# Wood left in each timeline.
var trees := []
var crew := 0
var comfort := 0
var comfort_age := 0.0
var combo := 0
# A well timed tap waits here for the next success. Neither value is saved.
var tapped := false
var tap_spent := false
# Fractions of materials that are still to be paid. They need no saving either.
var owed := {}
# Counts every change, so a picture notices what happened while nobody looked.
var revision := 0


func configure(skill_id: String, action_id: String, source: Dictionary) -> void:
	skill = skill_id
	id = action_id
	kind = str(source.get("kind", ""))
	mode = str(source.get("mode", "round"))
	if not MODES.has(mode): mode = "round"
	rules = {
		"steps": maxf(1.0, _number(source.get("steps"), 10.0)),
		"growth": maxf(0.0, _number(source.get("growth"))),
		"bonus_xp": maxf(0.0, _number(source.get("bonus_xp"))),
		"round_xp": maxf(0.0, _number(source.get("round_xp"))),
		"round_xp_cap": maxf(0.0, _number(source.get("round_xp_cap"), 0.25)),
		"slip": maxf(0.0, _number(source.get("slip"), 1.0)),
		"guard": maxi(1, int(_number(source.get("guard"), 3.0))),
		"mark": maxf(1.0, _number(source.get("mark"), 10.0)),
		"mark_xp": maxf(0.0, _number(source.get("mark_xp"), 0.01)),
		"mark_xp_cap": maxf(0.0, _number(source.get("mark_xp_cap"), 1.0)),
		"slots": clampi(int(_number(source.get("slots"), 3.0)), 1, 12),
		"fill": maxf(1.0, _number(source.get("fill"), 300.0)),
		"tend": maxf(0.0, _number(source.get("tend"), 20.0)),
		"spots": clampi(int(_number(source.get("spots"), 6.0)), 1, 24),
		"crew_cost": maxf(1.0, _number(source.get("crew_cost"), 2.0)),
		"crew_max": clampi(int(_number(source.get("crew_max"), 12.0)), 1, 60),
		"tap_bonus": 0.0,
		"tap_from": 0.0,
		"tap_to": 0.0,
		"payout": _amounts(source.get("payout")),
		"finds": [],
		"timelines": [],
		"upgrades": [],
		"names": [],
		"tally": _array(source.get("tally")),
		"skin": _dictionary(source.get("skin")).duplicate(true),
	}
	rules["steps_cap"] = maxf(float(rules.steps), _number(source.get("steps_cap"), float(rules.steps)))
	var tap := _dictionary(source.get("tap"))
	if not tap.is_empty():
		rules.tap_from = clampf(_number(tap.get("from")), 0.0, 1.0)
		rules.tap_to = clampf(_number(tap.get("to"), 1.0), float(rules.tap_from), 1.0)
		rules.tap_bonus = maxf(0.0, _number(tap.get("bonus"), 1.0))
	for raw: Variant in _array(source.get("names")): rules.names.append(str(raw))
	for raw: Variant in _array(source.get("finds")):
		var find := _dictionary(raw)
		rules.finds.append({
			"name": str(find.get("name", "")),
			"weight": maxf(0.0, _number(find.get("weight"), 1.0)),
			"payout": _amounts(find.get("payout")),
			"art": str(find.get("art", "")),
			"rare": find.get("rare") == true,
		})
	for raw: Variant in _array(source.get("timelines")):
		var tree := _dictionary(raw)
		rules.timelines.append({
			"name": str(tree.get("name", "")),
			"wood": maxf(1.0, _number(tree.get("wood"), 1.0)),
			"bonus_xp": maxf(0.0, _number(tree.get("bonus_xp"))),
			"payout": _amounts(tree.get("payout")),
		})
	for raw: Variant in _array(source.get("upgrades")):
		var listed := _dictionary(raw)
		var costs := []
		for price: Variant in _array(listed.get("costs")):
			if price is Array and price.size() == 2 and _number(price[1]) > 0.0: costs.append({"id": str(price[0]), "amount": int(_number(price[1]))})
		rules.upgrades.append({
			"id": str(listed.get("id", "")),
			"name": str(listed.get("name", "")),
			"effect": str(listed.get("effect", "")),
			"amount": _number(listed.get("amount")),
			"costs": costs,
		})
	reset()


func reset() -> void:
	step = 0.0
	rounds = 0
	hurt = 0
	best = 0.0
	levels = {}
	found = {}
	choice = -1
	opened = []
	stock = []
	trees = []
	crew = 0
	comfort = 0
	comfort_age = 0.0
	combo = 0
	forget_tap()
	owed = {}
	revision += 1
	_settle()


# ---- Reading -----------------------------------------------------------------

# A save may hold more than this version sells. It keeps that, but it does not count.
func level(upgrade_id: String) -> int:
	var entry := upgrade(upgrade_id)
	return mini(int(levels.get(upgrade_id, 0)), entry.costs.size()) if not entry.is_empty() else 0


func effect(name: String) -> float:
	var total := 0.0
	for entry: Dictionary in rules.upgrades:
		if entry.effect == name: total += float(entry.amount) * level(entry.id)
	return total


func upgrade(upgrade_id: String) -> Dictionary:
	for entry: Dictionary in rules.upgrades:
		if entry.id == upgrade_id: return entry
	return {}


# The next level's price, or an empty dictionary when nothing is left to buy.
func cost(upgrade_id: String) -> Dictionary:
	var entry := upgrade(upgrade_id)
	if entry.is_empty() or level(upgrade_id) >= entry.costs.size(): return {}
	return entry.costs[level(upgrade_id)]


func need() -> float:
	return minf(float(rules.steps) + float(rules.growth) * rounds, float(rules.steps_cap))


func gain() -> float:
	return 1.0 + effect("step") + (float(rules.tap_bonus) if tapped else 0.0)


func has_tap() -> bool:
	return float(rules.tap_bonus) > 0.0


func in_tap_window(progress: float) -> bool:
	return progress >= float(rules.tap_from) and progress <= float(rules.tap_to)


func guard() -> int:
	return int(rules.guard) + int(effect("guard"))


# Ground that a miss costs. Grip takes its share off.
func slip() -> float:
	return float(rules.slip) * maxf(0.0, 1.0 - effect("grip"))


func slot_count() -> int:
	return mini(12, int(rules.slots) + int(effect("slots")))


func fill_seconds() -> float:
	return float(rules.fill)


func slot_full(index: int) -> bool:
	return index >= 0 and index < stock.size() and float(stock[index]) >= fill_seconds() - EPS


func full_slots() -> int:
	var count := 0
	for i in stock.size():
		if slot_full(i): count += 1
	return count


# The slot a success would empty: the chosen one, else the first full one.
func ready_slot() -> int:
	if slot_full(choice): return choice
	for i in stock.size():
		if slot_full(i): return i
	return -1


func marks() -> int:
	return int(floorf(step / float(rules.mark) + EPS))


func species() -> int:
	return found.size()


# Everything ever finished here. A climb counts its checkpoints.
func finished() -> int:
	return marks() if mode == "climb" else rounds


# "3 safes opened" for the summary after time away. Rest places stay silent.
func tally_text(count: int) -> String:
	if count <= 0 or rules.tally.size() != 2: return ""
	return "%s %s" % [GameFormatting.grouped_digits(count), rules.tally[0 if count == 1 else 1]]


func next_spot() -> int:
	if choice >= 0 and choice < int(rules.spots) and not opened.has(choice): return choice
	# A fixed shuffle for every round looks lively and stays repeatable.
	var free := []
	for i in int(rules.spots):
		if not opened.has(i): free.append(i)
	if free.is_empty(): return -1
	return free[_seeded("spot", opened.size()) % free.size()]


func find_at(spot: int) -> int:
	var total := 0.0
	var luck := 1.0 + effect("luck")
	for find: Dictionary in rules.finds: total += float(find.weight) * (luck if find.rare else 1.0)
	if total <= 0.0: return -1
	var roll := float(_seeded("find", spot) % 100_000) / 100_000.0 * total
	for i in rules.finds.size():
		var find: Dictionary = rules.finds[i]
		roll -= float(find.weight) * (luck if find.rare else 1.0)
		if roll < 0.0: return i
	return rules.finds.size() - 1


func timeline() -> int:
	if choice >= 0 and choice < trees.size() and float(trees[choice]) > EPS: return choice
	# The far future first: felling a later tree never costs an earlier one.
	for i in range(trees.size() - 1, -1, -1):
		if float(trees[i]) > EPS: return i
	return -1


func furnished() -> bool:
	for entry: Dictionary in rules.upgrades:
		if level(entry.id) < entry.costs.size(): return false
	return not rules.upgrades.is_empty()


# What one completed rest gives, as a multiple of the listed stamina.
func rest_multiplier() -> float:
	return 1.0 + COMFORT_STEP * comfort + effect("comfort")


# The growth that is always there and always shown on the card.
func xp_multiplier() -> float:
	var total := 1.0 + effect("xp") + minf(float(rules.round_xp_cap), float(rules.round_xp) * rounds)
	match mode:
		"climb": total += minf(float(rules.mark_xp_cap), float(rules.mark_xp) * marks())
		"praise": total += 0.05 * combo
		"tank": total += 0.02 * species()
	return total


# What the next success pays on top because it finishes something. Read before
# advance(), so the XP and the picture always agree.
func next_bonus() -> float:
	var bonus := float(rules.bonus_xp)
	match mode:
		"round", "duel", "wave", "tank", "praise":
			return 1.0 + bonus if step + gain() >= need() - EPS else 1.0
		"climb":
			return 1.0 + bonus if floorf((step + gain()) / float(rules.mark) + EPS) > marks() else 1.0
		"stock":
			return 1.0 + bonus if ready_slot() >= 0 else 1.0
		"search":
			return 1.0 + bonus if opened.size() + 1 >= int(rules.spots) else 1.0
		"timelines":
			var tree := timeline()
			if tree >= 0 and float(trees[tree]) <= step + gain() + EPS: return 1.0 + float(rules.timelines[tree].bonus_xp)
		"builders":
			if _crew_after(gain()).done: return 1.0 + bonus
	return 1.0


# ---- Playing -----------------------------------------------------------------

# Only one try per cycle. A good one is paid with the next success.
func tap(progress: float) -> bool:
	if not has_tap() or tap_spent: return false
	tap_spent = true
	if not in_tap_window(progress): return false
	tapped = true
	return true


# A tap belongs to the cycle it was made in, not to the next visit.
func forget_tap() -> void:
	tapped = false
	tap_spent = false


func choose(index: int) -> bool:
	match mode:
		"stock":
			if index < 0 or index >= stock.size(): return false
		"search":
			if index < 0 or index >= int(rules.spots) or opened.has(index): return false
		"timelines":
			if index < 0 or index >= trees.size() or float(trees[index]) <= EPS: return false
		_:
			if index < 0 or index >= maxi(1, int(rules.spots)): return false
	choice = index
	return true


func buy(upgrade_id: String) -> bool:
	if cost(upgrade_id).is_empty(): return false
	levels[upgrade_id] = level(upgrade_id) + 1
	revision += 1
	_settle()
	return true


func advance(success: bool, boosted := false) -> Dictionary:
	var event := {"success": success, "gain": 0.0, "done": false, "lost": false, "rewards": {}, "tapped": success and tapped}
	tap_spent = false
	revision += 1
	match mode:
		"rest": _rest(success)
		"climb": _climb(success, event)
		"stock": _stock(success, event)
		"search": _search(success, event)
		"timelines": _timelines(success, event)
		"builders": _builders(success, event)
		"praise": _praise(success, event)
		_: _round(success, event)
	# Better tools add fractions. Five times 1.4 has to be 7, not a hair less.
	step = snappedf(step, EPS)
	if success: tapped = false
	if boosted:
		for item: String in event.rewards: event.rewards[item] *= 2.0
	return event


# Background time. It also runs while the game is closed.
func tick(seconds: float, resting := false) -> bool:
	if seconds <= 0.0: return false
	if mode == "stock":
		var changed := false
		var speed := 1.0 + effect("fill")
		for i in stock.size():
			if slot_full(i): continue
			stock[i] = minf(fill_seconds(), float(stock[i]) + seconds * speed)
			if slot_full(i): changed = true
		if changed: revision += 1
		return changed
	if mode == "rest":
		if resting or comfort <= 0 or furnished():
			comfort_age = 0.0
			return false
		comfort_age += seconds
		var lost := int(comfort_age / COMFORT_FADE_SECONDS)
		if lost <= 0: return false
		comfort = maxi(0, comfort - lost)
		comfort_age = fmod(comfort_age, COMFORT_FADE_SECONDS)
		revision += 1
		return true
	return false


func _round(success: bool, event: Dictionary) -> void:
	if not success:
		if mode == "duel":
			step = maxf(0.0, step - slip())
		elif mode == "wave":
			hurt += 1
			if hurt >= guard():
				hurt = 0
				step = 0.0
				event.lost = true
		return
	event.gain = gain()
	step += float(event.gain)
	if step < need() - EPS: return
	var over := step - need()
	hurt = 0
	if mode == "tank":
		var fish := _next_fish()
		event["find"] = fish
		event["new"] = not found.has(str(fish))
		_record(fish)
	_finish(event)
	_carry(over)


func _climb(success: bool, event: Dictionary) -> void:
	var before := marks()
	if not success:
		step = maxf(before * float(rules.mark), step - slip())
		return
	event.gain = gain()
	step = minf(step + float(event.gain), float(MAX_COUNT))
	best = maxf(best, step)
	var passed := marks() - before
	if passed <= 0: return
	event.done = true
	event["mark"] = marks()
	_pay(event, rules.payout, passed)


func _stock(success: bool, event: Dictionary) -> void:
	if not success or stock.is_empty(): return
	var slot := ready_slot()
	if slot < 0:
		# Nothing is ready: help the slot that is closest to it.
		var nearest := 0
		for i in stock.size():
			if float(stock[i]) > float(stock[nearest]): nearest = i
		stock[nearest] = minf(fill_seconds(), float(stock[nearest]) + float(rules.tend) * gain())
		event["tended"] = nearest
		return
	stock[slot] = 0.0
	choice = -1
	event["slot"] = slot
	_finish(event)


func _search(success: bool, event: Dictionary) -> void:
	if not success: return
	var spot := next_spot()
	if spot < 0: return
	opened.append(spot)
	choice = -1
	event["spot"] = spot
	var index := find_at(spot)
	event["find"] = index
	if index >= 0:
		event["new"] = not found.has(str(index))
		event["rare"] = rules.finds[index].rare
		_record(index)
		_pay(event, rules.finds[index].payout)
	if opened.size() < int(rules.spots): return
	opened = []
	_finish(event)


func _timelines(success: bool, event: Dictionary) -> void:
	if not success: return
	var tree := timeline()
	if tree < 0: return
	event.gain = gain()
	event["tree"] = tree
	var left := float(trees[tree]) - step - float(event.gain)
	step = maxf(0.0, -left) if left < -EPS else 0.0
	trees[tree] = snappedf(left, EPS) if left > EPS else 0.0
	if left > EPS: return
	event["felled"] = tree
	_pay(event, rules.timelines[tree].payout)
	# A tree cut in the past never grows up, so every later one vanishes unpaid.
	var vanished := []
	for later in range(tree + 1, trees.size()):
		if float(trees[later]) > EPS: vanished.append(later)
		trees[later] = 0.0
	event["paradox"] = vanished
	choice = -1
	for wood: float in trees:
		if wood > EPS: return
	_finish(event)
	trees = []
	_settle()


func _builders(success: bool, event: Dictionary) -> void:
	if not success: return
	event.gain = gain()
	var next := _crew_after(float(event.gain))
	event["hired"] = int(next.crew) - crew
	step = float(next.step)
	crew = int(next.crew)
	if not next.done: return
	step = 0.0
	crew = 0
	_finish(event)


# Every builder adds a step, so the last ones arrive in a rush.
func _crew_after(gained: float) -> Dictionary:
	var total := step + gained * (1.0 + crew * 0.5)
	var hired := crew
	while hired < int(rules.crew_max) and total >= float(rules.crew_cost) + hired - EPS:
		total -= float(rules.crew_cost) + hired
		hired += 1
	return {"step": total, "crew": hired, "done": hired >= int(rules.crew_max)}


func _praise(success: bool, event: Dictionary) -> void:
	if not success:
		combo = floori(combo * 0.5)
		return
	combo = mini(COMBO_MAX, combo + 1)
	event.gain = gain()
	if not rules.names.is_empty():
		var index: int = _seeded("praise", int(step)) % rules.names.size()
		event["find"] = index
		event["new"] = not found.has(str(index))
		_record(index)
	step += float(event.gain)
	if step < need() - EPS: return
	var over := step - need()
	_finish(event)
	_carry(over)


func _rest(success: bool) -> void:
	if not success: return
	rounds = mini(MAX_COUNT, rounds + 1)
	comfort = mini(COMFORT_MAX, comfort + 1)
	comfort_age = 0.0


func _finish(event: Dictionary) -> void:
	event.done = true
	event["round"] = rounds
	rounds = mini(MAX_COUNT, rounds + 1)
	_pay(event, rules.payout)


# What the last success did too much starts the next round. Every level of a
# better tool is worth its price that way, even when a goal is only four steps.
func _carry(over: float) -> void:
	step = minf(over, maxf(0.0, need() - EPS)) if over > EPS else 0.0


func _pay(event: Dictionary, amounts: Dictionary, times := 1) -> void:
	for item: String in amounts:
		var amount := _whole_things(item, float(amounts[item]) * times * (1.0 + effect("payout")))
		if amount > 0.0: event.rewards[item] = float(event.rewards.get(item, 0.0)) + amount


# Materials are whole things, food is not. A fraction waits for a later payout,
# so three and a half sacks are three, then four.
func _whole_things(item: String, amount: float) -> float:
	if item == "fish": return amount
	amount += float(owed.get(item, 0.5))
	var paid := floorf(amount + EPS)
	owed[item] = amount - paid
	return paid


func _record(index: int) -> void:
	if index < 0: return
	found[str(index)] = mini(MAX_COUNT, int(found.get(str(index), 0)) + 1)


# New kinds first, in the order the tank lists them. Then the crowd grows.
func _next_fish() -> int:
	var known: int = rules.names.size()
	for i in known:
		if not found.has(str(i)): return i
	return _seeded("fish", rounds) % maxi(1, known)


func _seeded(what: String, number: int) -> int:
	return absi(hash("%s|%s|%d|%d" % [id, what, rounds, number]))


# Fits slot and tree lists to the rules after a load, an upgrade or a reset.
func _settle() -> void:
	if mode == "stock":
		while stock.size() > slot_count(): stock.pop_back()
		while stock.size() < slot_count(): stock.append(0.0)
	if mode == "timelines":
		var standing := false
		for wood: float in trees:
			if wood > EPS: standing = true
		if trees.size() != rules.timelines.size() or not standing:
			trees = []
			for tree: Dictionary in rules.timelines: trees.append(float(tree.wood))


# ---- Saving ------------------------------------------------------------------

func for_save() -> Dictionary:
	var data := {}
	if step > 0.0: data["step"] = step
	if rounds > 0: data["rounds"] = rounds
	if hurt > 0: data["hurt"] = hurt
	if best > 0.0: data["best"] = best
	if crew > 0: data["crew"] = crew
	if comfort > 0: data["comfort"] = comfort
	if comfort_age > 0.0: data["comfort_age"] = comfort_age
	if combo > 0: data["combo"] = combo
	if choice >= 0: data["choice"] = choice
	if not levels.is_empty(): data["levels"] = levels.duplicate()
	if not found.is_empty(): data["found"] = found.duplicate()
	if not opened.is_empty(): data["opened"] = opened.duplicate()
	if mode == "stock": data["stock"] = stock.duplicate()
	if mode == "timelines": data["trees"] = trees.duplicate()
	return data


func restore(raw: Variant) -> void:
	reset()
	var data := _dictionary(raw)
	rounds = _whole(data.get("rounds"))
	step = maxf(0.0, _number(data.get("step")))
	best = maxf(0.0, _number(data.get("best")))
	crew = mini(_whole(data.get("crew")), int(rules.crew_max) - 1)
	comfort = mini(_whole(data.get("comfort")), COMFORT_MAX)
	comfort_age = clampf(_number(data.get("comfort_age")), 0.0, COMFORT_FADE_SECONDS)
	combo = mini(_whole(data.get("combo")), COMBO_MAX)
	var saved_choice: Variant = data.get("choice")
	choice = _whole(saved_choice) if saved_choice is int or saved_choice is float else -1
	var saved_levels := _dictionary(data.get("levels"))
	for upgrade_id: Variant in saved_levels:
		var bought := _whole(saved_levels[upgrade_id])
		if bought > 0: levels[str(upgrade_id)] = bought
	hurt = mini(_whole(data.get("hurt")), guard() - 1)
	var saved_found := _dictionary(data.get("found"))
	for key: Variant in saved_found:
		var count := _whole(saved_found[key])
		if str(key).is_valid_int() and int(str(key)) >= 0 and count > 0: found[str(int(str(key)))] = count
	for spot: Variant in _array(data.get("opened")):
		var index := _whole(spot)
		if index < int(rules.spots) and not opened.has(index) and opened.size() + 1 < int(rules.spots): opened.append(index)
	stock = []
	for seconds: Variant in _array(data.get("stock")): stock.append(clampf(_number(seconds), 0.0, fill_seconds()))
	var saved_trees := _array(data.get("trees"))
	if mode == "timelines" and saved_trees.size() == rules.timelines.size():
		trees = []
		for i in saved_trees.size(): trees.append(clampf(_number(saved_trees[i]), 0.0, float(rules.timelines[i].wood)))
	if mode != "climb": step = minf(step, maxf(0.0, need() - EPS)) if mode != "builders" else step
	else: best = maxf(best, step)
	_settle()


# Finished work, records, upgrades and finds are permanent. Everything else may
# move both ways and never blocks a sync.
static func regresses(before: Variant, after: Variant) -> bool:
	var old := _dictionary(before)
	var fresh := _dictionary(after)
	if _whole(fresh.get("rounds")) < _whole(old.get("rounds")): return true
	if _number(fresh.get("best")) < _number(old.get("best")) - EPS: return true
	for key: String in ["levels", "found"]:
		var old_counts := _dictionary(old.get(key))
		var fresh_counts := _dictionary(fresh.get(key))
		for name: Variant in old_counts:
			if _whole(fresh_counts.get(name)) < _whole(old_counts[name]): return true
	return false


static func _dictionary(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func _array(value: Variant) -> Array:
	return value if value is Array else []


static func _number(value: Variant, fallback := 0.0) -> float:
	return clampf(float(value), -1.0e12, 1.0e12) if (value is int or value is float) and is_finite(float(value)) else fallback


static func _whole(value: Variant) -> int:
	return clampi(int(_number(value)), 0, MAX_COUNT)


static func _amounts(value: Variant) -> Dictionary:
	var amounts := {}
	var source := _dictionary(value)
	for item: Variant in source:
		if _number(source[item]) > 0.0: amounts[str(item)] = _number(source[item])
	return amounts
