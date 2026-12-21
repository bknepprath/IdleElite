extends SceneTree

const Rules = preload("res://scripts/scenes/scene_rules.gd")

var failures: Array[String] = []
var reached := false


func _init() -> void:
	for part in ["round", "growth_and_upgrades", "tap", "duel", "wave", "climb", "stock", "search", "rest", "timelines", "builders", "tank", "praise", "worth", "saves", "revision", "guard"]:
		reached = false
		call("_check_" + part)
		check(reached, "The %s check ran to its end" % part)
	print("LIVING_SCENE_RULES failures=", failures)
	quit(0 if failures.is_empty() else 1)


func check(ok: bool, message: String) -> void:
	if ok: return
	failures.append(message)
	push_error(message)


func near(left: float, right: float) -> bool:
	return absf(left - right) < 0.0005


func make(source: Dictionary) -> Rules:
	var scene := Rules.new()
	scene.configure("build", "test", source)
	return scene


func repeat(scene: Rules, times: int, success := true) -> Dictionary:
	var event := {}
	for i in times: event = scene.advance(success)
	return event


func _check_round() -> void:
	var scene := make({"steps": 3, "bonus_xp": 2, "payout": {"glass": 2}})
	check(near(scene.next_bonus(), 1.0), "The first step pays no bonus")
	repeat(scene, 2)
	check(near(scene.next_bonus(), 3.0), "The finishing step announces its bonus")
	var miss := scene.advance(false)
	check(near(scene.step, 2.0) and not miss.done, "A miss costs nothing in a round")
	var event := scene.advance(true)
	check(event.done and event.round == 0 and scene.rounds == 1 and near(scene.step, 0.0), "The third success finishes the round")
	check(near(event.rewards.glass, 2.0), "A finished round pays its materials")
	repeat(scene, 2)
	check(near(scene.advance(true, true).rewards.glass, 4.0), "A boosted finish doubles the materials")
	reached = true


func _check_growth_and_upgrades() -> void:
	var scene := make({"steps": 4, "growth": 2, "steps_cap": 7, "round_xp": 0.01, "upgrades": [
		{"id": "tool", "effect": "step", "amount": 0.5, "costs": [["glass", 3], ["glass", 6]]},
		{"id": "book", "effect": "xp", "amount": 0.05, "costs": [["glass", 3]]}]})
	check(near(scene.need(), 4.0), "First round size")
	repeat(scene, 4)
	check(near(scene.need(), 6.0) and near(scene.xp_multiplier(), 1.01), "The next round is bigger and XP grew")
	repeat(scene, 6)
	check(near(scene.need(), 7.0), "Round size stops at its cap")
	check(scene.cost("tool") == {"id": "glass", "amount": 3} and scene.buy("tool") and scene.cost("tool").amount == 6, "The first level is bought and the next one costs more")
	check(near(scene.gain(), 1.5), "A better tool does more per success")
	check(scene.buy("tool") and not scene.buy("tool") and scene.cost("tool").is_empty(), "Upgrades end at their last level")
	check(scene.buy("book") and near(scene.xp_multiplier(), 1.07), "XP upgrades add up with finished rounds")
	check(not scene.buy("missing"), "Unknown upgrades are refused")
	scene.rounds = 500
	check(near(scene.xp_multiplier(), 1.30), "Growth from rounds stops at 25 percent")
	reached = true


func _check_tap() -> void:
	var scene := make({"steps": 10, "tap": {"from": 0.6, "to": 0.9, "bonus": 1}})
	check(not scene.tap(0.3) and near(scene.gain(), 1.0), "A bad tap gives nothing")
	check(not scene.tap(0.7), "Only one try per cycle")
	scene.advance(true)
	check(scene.tap(0.7) and near(scene.gain(), 2.0), "A good tap waits for the success")
	scene.advance(false)
	check(near(scene.gain(), 2.0) and near(scene.step, 1.0), "A miss keeps the good tap")
	check(scene.advance(true).tapped and near(scene.step, 3.0) and near(scene.gain(), 1.0), "The next success uses it up")
	check(not make({}).tap(0.5), "Scenes without a timed tap ignore it")
	scene.tap(0.7)
	scene.forget_tap()
	check(near(scene.gain(), 1.0) and scene.tap(0.7), "Whoever leaves and comes back starts with a new try")
	reached = true


func _check_duel() -> void:
	var scene := make({"mode": "duel", "steps": 5, "slip": 1, "upgrades": [{"id": "grip", "effect": "grip", "amount": 0.5, "costs": [["glass", 1]]}]})
	repeat(scene, 3)
	scene.advance(false)
	check(near(scene.step, 2.0), "A miss loses ground")
	scene.buy("grip")
	scene.advance(false)
	check(near(scene.step, 1.5), "Grip softens a miss")
	repeat(scene, 5, false)
	check(near(scene.step, 0.0), "A duel never goes below its start")
	reached = true


func _check_wave() -> void:
	var scene := make({"mode": "wave", "steps": 4, "guard": 2})
	repeat(scene, 3)
	check(not scene.advance(false).lost and scene.hurt == 1 and near(scene.step, 3.0), "One gets through")
	check(scene.advance(false).lost and scene.hurt == 0 and near(scene.step, 0.0) and scene.rounds == 0, "Too many misses end the wave")
	check(repeat(scene, 4).done and scene.rounds == 1, "A clean wave counts")
	reached = true


func _check_climb() -> void:
	var scene := make({"mode": "climb", "mark": 5, "mark_xp": 0.02, "mark_xp_cap": 0.05, "slip": 2, "bonus_xp": 1, "payout": {"glass": 1}})
	repeat(scene, 4)
	check(near(scene.next_bonus(), 2.0), "The step onto a mark pays a bonus")
	var event := scene.advance(true)
	check(event.done and event.mark == 1 and near(event.rewards.glass, 1.0) and near(scene.xp_multiplier(), 1.02), "A mark pays and raises XP")
	scene.advance(true)
	repeat(scene, 3, false)
	check(near(scene.step, 5.0) and near(scene.best, 6.0), "A fall ends at the last mark and keeps the record")
	repeat(scene, 40)
	check(near(scene.xp_multiplier(), 1.05), "The climb bonus is capped")
	reached = true


func _check_stock() -> void:
	var scene := make({"mode": "stock", "slots": 2, "fill": 100, "tend": 10, "bonus_xp": 1, "payout": {"glass": 1}, "upgrades": [
		{"id": "room", "effect": "slots", "amount": 1, "costs": [["glass", 1]]},
		{"id": "speed", "effect": "fill", "amount": 1, "costs": [["glass", 1]]}]})
	check(scene.stock.size() == 2 and scene.ready_slot() == -1 and near(scene.next_bonus(), 1.0), "Nothing is ready at the start")
	var event := scene.advance(true)
	check(event.tended == 0 and near(scene.stock[0], 10.0) and not event.done, "A success helps the closest slot along")
	check(scene.tick(90) and scene.full_slots() == 1 and near(scene.next_bonus(), 2.0), "Slots fill by themselves")
	event = scene.advance(true)
	check(event.done and event.slot == 0 and near(scene.stock[0], 0.0) and scene.rounds == 1, "A success collects the full slot")
	scene.tick(100000)
	check(scene.full_slots() == 2 and not scene.tick(5), "Full slots wait")
	check(scene.choose(1) and scene.ready_slot() == 1, "The player picks the slot")
	check(scene.advance(true).slot == 1, "The chosen slot is emptied first")
	scene.buy("room")
	check(scene.stock.size() == 3, "More room adds a slot")
	scene.buy("speed")
	scene.tick(50)
	check(near(scene.stock[1], 100.0) and near(scene.stock[2], 100.0), "Faster filling")
	# A long absence and many short ticks give the same result.
	var one := make({"mode": "stock", "slots": 3, "fill": 300})
	var many := make({"mode": "stock", "slots": 3, "fill": 300})
	one.tick(250)
	for i in 500: many.tick(0.5)
	check(near(one.stock[2], many.stock[2]), "Time away counts like time played")
	reached = true


func _check_search() -> void:
	var scene := make({"mode": "search", "spots": 4, "bonus_xp": 1, "finds": [
		{"name": "Lint", "weight": 3}, {"name": "Coin", "weight": 1, "rare": true, "payout": {"glass": 2}}]})
	check(scene.choose(2) and scene.next_spot() == 2, "The tapped spot is next")
	var event := scene.advance(true)
	check(event.spot == 2 and event.find >= 0 and event.new and scene.opened == [2], "It opens and something is inside")
	check(not scene.choose(2), "An open spot cannot be chosen again")
	repeat(scene, 2)
	check(near(scene.next_bonus(), 2.0), "The last spot pays the bonus")
	check(scene.advance(true).done and scene.opened.is_empty() and scene.rounds == 1, "A full search starts over")
	var counts := [0, 0]
	for i in 4000: counts[scene.advance(true).find] += 1
	check(counts[1] > 800 and counts[1] < 1200, "Rare finds appear at their listed rate: %d of 4000" % counts[1])
	reached = true


func _check_rest() -> void:
	var scene := make({"mode": "rest", "upgrades": [
		{"id": "a", "effect": "comfort", "amount": 0.15, "costs": [["glass", 1]]},
		{"id": "b", "effect": "comfort", "amount": 0.15, "costs": [["glass", 1]]}]})
	check(near(scene.rest_multiplier(), 1.0), "A bare rest gives what the card lists")
	repeat(scene, 9)
	check(scene.comfort == 5 and near(scene.rest_multiplier(), 1.5), "Comfort builds up to five")
	scene.tick(130, true)
	check(scene.comfort == 5, "It stays while somebody rests")
	scene.tick(119)
	check(scene.comfort == 5, "It lasts for two minutes")
	check(scene.tick(2) and scene.comfort == 4, "Then it fades one step at a time")
	scene.buy("a")
	check(near(scene.rest_multiplier(), 1.55) and not scene.furnished(), "Furniture is permanent")
	scene.buy("b")
	scene.tick(100000)
	check(scene.furnished() and scene.comfort == 4, "A fully furnished place never gets cold")
	reached = true


func _check_timelines() -> void:
	var scene := make({"mode": "timelines", "payout": {"glass": 1}, "timelines": [
		{"name": "Past", "wood": 2, "bonus_xp": 5}, {"name": "Now", "wood": 2, "bonus_xp": 1}, {"name": "Later", "wood": 2, "bonus_xp": 2, "payout": {"sand": 1}}]})
	check(scene.timeline() == 2, "The far tree goes first")
	scene.advance(true)
	check(near(scene.next_bonus(), 3.0), "Its last cut pays its own bonus")
	var event := scene.advance(true)
	check(event.felled == 2 and event.paradox.is_empty() and near(event.rewards.sand, 1.0) and not event.done, "One tree down, no paradox")
	scene.choose(0)
	repeat(scene, 1)
	event = scene.advance(true)
	check(event.felled == 0 and event.paradox == [1] and event.done and scene.rounds == 1, "Felling the past removes what grew from it")
	check(scene.trees == [2.0, 2.0, 2.0], "All timelines grow back")
	# A better axe leaves fractions. Of a felled tree nothing may stay, else its picture stands up again.
	scene = make({"mode": "timelines", "timelines": [{"wood": 2}, {"wood": 3}, {"wood": 4}, {"wood": 5}],
		"upgrades": [{"id": "clock", "effect": "step", "amount": 0.2, "costs": [["glass", 1], ["glass", 1], ["glass", 1]]}]})
	for level in 4:
		for i in 60:
			event = scene.advance(true)
			check(event.done or not event.has("felled") or scene.trees[event.felled] == 0.0, "Nothing is left of a felled tree: %s" % [scene.trees])
		scene.buy("clock")
	reached = true


func _check_builders() -> void:
	var scene := make({"mode": "builders", "crew_cost": 2, "crew_max": 3})
	var finished := false
	var count := 0
	while not finished and count < 100:
		finished = scene.advance(true).done
		count += 1
	check(finished and count < 9 and scene.crew == 0 and scene.rounds == 1, "Every builder speeds up the next one: %d" % count)
	reached = true


func _check_tank() -> void:
	var scene := make({"mode": "tank", "steps": 1, "names": ["Carp", "Eel"]})
	var event := scene.advance(true)
	check(event.find == 0 and event.new and scene.species() == 1 and near(scene.xp_multiplier(), 1.02), "The first fish moves in")
	check(scene.advance(true).find == 1 and scene.species() == 2, "New kinds come before known ones")
	check(not scene.advance(true).new and scene.species() == 2, "Then the crowd grows")
	reached = true


func _check_praise() -> void:
	var scene := make({"mode": "praise", "steps": 100, "names": ["Nice hat"]})
	repeat(scene, 20)
	check(scene.combo == 10 and near(scene.xp_multiplier(), 1.5), "Confidence stops at ten")
	scene.advance(false)
	check(scene.combo == 5, "One rejection halves it")
	reached = true


# However small a goal or a payout is, every level somebody paid for has to help.
func _check_worth() -> void:
	const TOOL := {"id": "tool", "effect": "step", "amount": 0.15, "costs": [["glass", 1], ["glass", 1], ["glass", 1]]}
	const BAG := {"id": "bag", "effect": "payout", "amount": 0.1, "costs": [["glass", 1], ["glass", 1], ["glass", 1]]}
	for source: Dictionary in [{"steps": 4}, {"mode": "duel", "steps": 5}, {"mode": "wave", "steps": 5}, {"mode": "tank", "steps": 4, "names": ["A"]},
		{"mode": "praise", "steps": 6, "names": ["A"]}, {"mode": "timelines", "timelines": [{"wood": 2}, {"wood": 3}]}, {"mode": "builders", "crew_cost": 2, "crew_max": 6}]:
		var before := 0
		for level in 4:
			var scene := make(source.merged({"upgrades": [TOOL]}))
			for i in level: scene.buy("tool")
			repeat(scene, 600)
			check(scene.rounds > before, "%s: level %d of a tool finishes more, %d after %d" % [scene.mode, level, scene.rounds, before])
			before = scene.rounds
	for level in 4:
		var scene := make({"steps": 1, "payout": {"glass": 3, "fish": 0.5}, "upgrades": [BAG]})
		for i in level: scene.buy("bag")
		var paid := {"glass": 0.0, "fish": 0.0}
		for i in 100:
			var rewards: Dictionary = scene.advance(true).rewards
			check(near(rewards.glass, roundf(rewards.glass)), "Materials stay whole")
			for item: String in paid: paid[item] += rewards[item]
		check(absf(paid.glass - 300.0 * (1.0 + 0.1 * level)) <= 1.0 and near(paid.fish, 50.0 * (1.0 + 0.1 * level)), "Level %d of a bag pays its share: %s" % [level, paid])
	# A double hit on the last step counts for the next round, on every kind of goal.
	var scene := make({"steps": 4, "tap": {"from": 0.0, "to": 1.0, "bonus": 1}})
	repeat(scene, 3)
	scene.tap(0.5)
	check(scene.advance(true).done and near(scene.step, 1.0), "Too much is never wasted")
	# The cards show whole steps, so fractions have to add up to them.
	for tenths in range(1, 10):
		scene = make({"steps": 100, "upgrades": [{"id": "tool", "effect": "step", "amount": tenths / 10.0, "costs": [["glass", 1]]}]})
		scene.buy("tool")
		repeat(scene, 10)
		check(floori(scene.step) == 10 + tenths, "Ten times %s is %d, not %s" % [scene.gain(), 10 + tenths, var_to_str(scene.step)])
	reached = true


func _check_saves() -> void:
	for source: Dictionary in [
		{"mode": "round", "steps": 9, "upgrades": [{"id": "a", "effect": "xp", "amount": 0.1, "costs": [["glass", 1]]}]},
		{"mode": "climb", "mark": 5}, {"mode": "stock", "slots": 3, "fill": 60}, {"mode": "search", "spots": 5, "finds": [{"name": "A"}, {"name": "B"}]},
		{"mode": "rest"}, {"mode": "timelines", "timelines": [{"wood": 3}, {"wood": 3}]}, {"mode": "builders", "crew_max": 5}, {"mode": "tank", "names": ["A", "B"]}, {"mode": "praise", "names": ["A"]}]:
		var scene := make(source)
		check(scene.for_save().keys().all(func(key): return key in ["stock", "trees"]), "A fresh %s saves next to nothing" % scene.mode)
		repeat(scene, 7)
		scene.buy("a")
		scene.tick(20)
		var saved: Dictionary = JSON.parse_string(JSON.stringify(scene.for_save()))
		var loaded := make(source)
		loaded.restore(saved)
		check(JSON.stringify(loaded.for_save()) == JSON.stringify(scene.for_save()), "%s survives saving: %s / %s" % [scene.mode, scene.for_save(), loaded.for_save()])
		for bad: Variant in [null, 5, [], {"step": "x", "stock": [INF, -4], "trees": 3, "found": {"-1": 2, "b": 1}, "levels": {"a": 99}, "opened": [1, 1, 99]}, {"rounds": -4, "step": -1.0, "combo": 1e30, "crew": 900}]:
			loaded.restore(bad)
			for i in 40: loaded.advance(i % 3 != 0)
			check(loaded.step >= 0.0 and is_finite(loaded.step) and loaded.rounds >= 0, "%s survives a broken save" % scene.mode)
	# Another version may sell more, or under another name. What was paid for stays
	# in the save, else the guard below would refuse every save from then on.
	var walls := make({"mode": "wave", "steps": 5, "guard": 2, "upgrades": [{"id": "wall", "effect": "guard", "amount": 1, "costs": [["glass", 1], ["glass", 1]]}]})
	var richer := {"rounds": 3.0, "step": 4.0, "hurt": 3.0, "levels": {"wall": 5.0, "moat": 2.0}}
	walls.restore(richer)
	check(walls.level("wall") == 2 and walls.level("moat") == 0 and walls.guard() == 4 and walls.cost("wall").is_empty(), "Only what this version sells counts")
	check(walls.hurt == 3, "A better wall is still as damaged after loading")
	check(not Rules.regresses(richer, walls.for_save()), "Loading loses nothing that was bought: %s" % walls.for_save())
	reached = true


# Pictures watch this number to notice what happened while nobody looked.
func _check_revision() -> void:
	var scene := make({"mode": "stock", "slots": 1, "fill": 100, "tend": 10, "upgrades": [{"id": "a", "effect": "slots", "amount": 1, "costs": [["glass", 1]]}]})
	var last := scene.revision
	for change: Callable in [scene.advance.bind(true), scene.advance.bind(false), scene.tick.bind(200.0), scene.buy.bind("a"), scene.restore.bind({"rounds": 2}), scene.reset]:
		change.call()
		check(scene.revision > last, "%s is noticed" % change)
		last = scene.revision
	var place := make({"mode": "rest"})
	repeat(place, 2)
	last = place.revision
	check(place.tick(200) and place.revision > last, "Fading comfort is noticed")
	reached = true


func _check_guard() -> void:
	check(not Rules.regresses({}, {}) and not Rules.regresses({"step": 4.0, "comfort": 5}, {"step": 0.0}), "Progress inside a round never blocks a sync")
	check(Rules.regresses({"rounds": 2}, {"rounds": 1}), "Finished rounds do not disappear")
	check(Rules.regresses({"best": 20.0}, {}), "Records do not disappear")
	check(Rules.regresses({"levels": {"a": 2}}, {"levels": {"a": 1}}), "Upgrades do not disappear")
	check(Rules.regresses({"found": {"1": 1}}, {"found": {}}), "Finds do not disappear")
	reached = true
