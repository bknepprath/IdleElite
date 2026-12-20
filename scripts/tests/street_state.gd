extends SceneTree

const Street := preload("res://scripts/thieving/street.gd")
const DATABASE := "res://docs/activity-database.json"
const STEP_LIMIT := 200

var failures: Array[String] = []
var definition := {}


func _initialize() -> void:
	definition = _load_definition()
	check(not definition.is_empty(), "The activity database defines the street")
	if not definition.is_empty():
		_test_idle()
		_test_active()
		_test_links()
		_test_retargeting()
		_test_order()
		_test_upgrades()
		_test_restore_every_step()
		_test_old_and_malformed_saves()
		_test_rollback()
		_test_berries()
		_test_rules()
	print("STREET_STATE failures=", failures)
	quit(0 if failures.is_empty() else 1)


func check(passed: bool, message: String) -> void:
	if passed: return
	failures.append(message)
	push_error(message)


func _load_definition() -> Dictionary:
	var database: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATABASE))
	if not database is Dictionary: return {}
	for skill: Dictionary in database.skills:
		for action: Dictionary in skill.actions:
			if action.id == Street.ACTION: return action.street
	return {}


func _street(save: Variant = {}) -> Street:
	var street := Street.new()
	street.configure(definition)
	street.restore(save)
	return street


func _through_json(save: Dictionary) -> Variant:
	return JSON.parse_string(JSON.stringify(save))


# Plays one street and adds its events together, as an offline summary would.
func _finish(street: Street, pull_loose := false) -> Dictionary:
	var total := {"steps": 0, "stolen": [], "rewards": {}, "cleared": false, "upgrade": false}
	while not total.cleared and total.steps < STEP_LIMIT:
		var event := street.advance()
		total.steps += 1
		_add(total, event)
		if pull_loose and event.loose: _add(total, street.pull(event.target))
	check(total.cleared, "A street always finishes")
	return total


func _add(total: Dictionary, event: Dictionary) -> void:
	total.stolen.append_array(event.stolen)
	total.cleared = total.cleared or event.cleared
	total.upgrade = total.upgrade or event.upgrade
	for item: String in event.rewards:
		total.rewards[item] = int(total.rewards.get(item, 0)) + int(event.rewards[item])


func _work_until_loose(street: Street, id: String) -> void:
	check(street.choose(id), "Can choose " + id)
	for step in STEP_LIMIT:
		if street.loose(id): return
		street.advance()
	check(false, "%s must come loose" % id)


func _test_idle() -> void:
	var street := _street()
	check(street.target == "sign", "The sign comes first")
	var event := street.advance()
	check(event == {"target": "sign", "loose": true, "stolen": [], "cleared": false, "rewards": {}, "upgrade": false}, "The first success loosens the sign")
	check(street.loose("sign") and street.target == "sign", "A loose sign waits")
	event = street.advance()
	check(event.stolen == ["sign"] and not event.loose, "The next success takes it")

	street.reset()
	var first := _finish(street)
	check(first.stolen == ["sign", "awning", "crate", "pot", "door", "lamp", "bush", "shop", "sun"], "First idle route: %s" % [first.stolen])
	check(first.steps == 22, "The first idle street is short: %d" % first.steps)
	check(first.rewards == {"berries": 3, "scrapwood": 4}, "Payout and one combo: %s" % [first.rewards])
	check(street.clears == 1 and street.target == "sign" and street.taken.is_empty() and street.work.is_empty(), "A clear starts a fresh street")
	var second := _finish(street)
	var third := _finish(street)
	check(second.steps == 31, "The second street uses full work: %d" % second.steps)
	check(second.stolen.slice(0, 3) == ["sign", "lamp", "door"], "The second street shows another combo")
	check(third.stolen.slice(0, 3) == ["sign", "bush", "pot"], "The third street shows the last combo")
	check(third.rewards == {"berries": 3, "scrapwood": 4}, "Each street pays separately")


func _test_active() -> void:
	var street := _street()
	check(street.pull("sign").is_empty() and street.pull("sun").is_empty() and street.pull("ufo").is_empty(), "Only a loose object can be pulled")
	check(street.for_save() == _street().for_save(), "A refused pull changes nothing")
	street.advance()
	var event := street.pull("sign")
	check(event.stolen == ["sign"] and event.rewards.is_empty(), "Pulling takes the loose sign")
	check(street.pull("sign").is_empty(), "One object cannot be pulled twice")
	check(_finish(_street(), true).steps == 14, "Each pull saves a success")


func _test_links() -> void:
	var street := _street({"clears": 1})
	var links: Dictionary = definition.links
	var berries := 0
	for leader: String in links:
		_work_until_loose(street, leader)
		var event := street.pull(leader)
		check(event.stolen == [leader, links[leader]] and event.rewards == {"berries": 1}, "%s brings its partner" % leader)
		berries += int(event.rewards.get("berries", 0))
	check(berries == links.size() and berries == 3, "Three links give three berries")

	street = _street({"clears": 1})
	_work_until_loose(street, "crate")
	street.pull("crate")
	_work_until_loose(street, "awning")
	var late := street.pull("awning")
	check(late.stolen == ["awning"] and late.rewards.is_empty(), "Taking the partner first loses the combo")

	street = _street({"clears": 1})
	_work_until_loose(street, "awning")
	street.choose("crate")
	street.pull("awning")
	check(street.taken.has("crate") and street.can_target(street.target), "A combo can take the current target")


func _test_retargeting() -> void:
	var street := _street({"clears": 1})
	street.choose("door")
	street.advance()
	street.advance()
	_work_until_loose(street, "pot")
	check(street.choose("crate"), "Can leave a loose object")
	street.advance()
	check(street.work.door == 2 and street.work.crate == 1 and street.loose("pot"), "Work and loose objects stay")
	street.pull("pot")
	check(street.target == "crate", "Pulling elsewhere keeps the target")
	street.choose("door")
	street.advance()
	check(street.work.door == 3, "Work continues where it stopped")
	_work_until_loose(street, "lamp")
	street.choose("sign")
	var rest := _finish(street)
	check(rest.stolen.count("lamp") == 1 and rest.stolen.size() == Street.ORDER.size() - 1, "Idle play collects abandoned loose objects")


func _test_order() -> void:
	var street := _street()
	check(not street.choose("shop") and not street.choose("sun") and not street.choose("ufo"), "The shop and sun must wait")
	check(street.target == "sign", "A refused choice keeps the target")
	for id: String in Street.PROPS:
		if street.taken.has(id): continue
		check(not street.can_target("shop"), "The shop waits for " + id)
		_work_until_loose(street, id)
		street.pull(id)
	check(street.target == "shop" and not street.can_target("sun"), "The shop comes before the sun")
	_work_until_loose(street, "shop")
	street.pull("shop")
	check(street.target == "sun", "The sun is last")


func _test_upgrades() -> void:
	var expected := {
		0: [1, 1, 2, 2, 2, 2, 2, 3, 1],
		1: [1, 2, 3, 4, 3, 4, 3, 5, 2],
		3: [1, 2, 3, 4, 3, 4, 3, 4, 2],
		12: [1, 2, 3, 3, 3, 3, 3, 3, 2],
		30: [1, 2, 2, 2, 2, 2, 2, 2, 2],
	}
	for count: int in expected:
		var street := _street({"clears": count})
		var actual := []
		for id: String in Street.ORDER: actual.append(street.needs(id))
		check(actual == expected[count], "Work after %d streets: %s" % [count, actual])
	var level := 0
	for boundary: int in [3, 12, 30]:
		var street := _street({"clears": boundary - 2})
		check(not _finish(street).upgrade and street.upgrade_level() == level, "No upgrade before street %d" % boundary)
		check(_finish(street).upgrade and street.upgrade_level() == level + 1, "Upgrade at street %d" % boundary)
		check(not _finish(street).upgrade, "Street %d upgrades once" % boundary)
		level += 1


# Compares a continuous run with one reloaded after every success and pull.
func _test_restore_every_step() -> void:
	var steady := _street()
	var reloaded := _street()
	var steps := 0
	while steady.clears < 32 and steps < 32 * STEP_LIMIT:
		steps += 1
		var before := steady.for_save()
		var event := steady.advance()
		var copy := reloaded.advance()
		if event.loose and steps % 3 == 0:
			event = steady.pull(event.target)
			copy = reloaded.pull(copy.target)
		var after := steady.for_save()
		var valid: bool = event == copy and after == reloaded.for_save()
		var forward: bool = not Street.regresses(before, after) and Street.regresses(after, before)
		reloaded = _street(_through_json(after))
		if not valid or not forward or reloaded.for_save() != after:
			check(false, "Reload differs at step %d: %s" % [steps, after])
			return
	check(steady.clears == 32, "Long play keeps clearing streets")


func _test_old_and_malformed_saves() -> void:
	var fresh := _street().for_save()
	var all := {}
	for id: String in Street.ORDER: all[id] = true
	for save: Variant in [null, {}, [], "street", 7,
			{"clears": -1}, {"clears": 1.5}, {"clears": "9"}, {"clears": NAN}, {"clears": INF}, {"clears": true},
			{"taken": ["sign"], "work": 4, "target": 3},
			{"taken": {"ufo": true, "sign": 1, "pot": "true", "shop": true, "sun": true}},
			{"work": {"ufo": 2, "sign": -1, "pot": 0.5, "crate": "3", "shop": 5, "sun": 2}, "target": "sun"}]:
		check(_street(save).for_save() == fresh, "Bad data starts clean: %s" % [save])
		check(not Street.regresses(save, fresh), "Repaired data can be saved: %s" % [save])

	var street := _street({"clears": 1, "taken": all, "work": {"sun": 99}})
	check(street.clears == 1 and street.target == "sun" and not street.taken.has("sun"), "Loading never clears a street")
	check(street.loose("sun"), "Extra work only makes an object loose")
	check(not Street.regresses({"clears": 1, "taken": all, "work": {"sun": 99}}, street.for_save()), "Extra work can be saved again")
	var event := street.advance()
	check(event.cleared and event.rewards == {"scrapwood": 4, "berries": 2}, "The remaining object pays one street")
	_finish(street)

	street = _street({"clears": 2, "taken": {"sign": true}, "target": "sign"})
	check(street.target == "bush", "A taken target moves to the next object")
	check(_street({"clears": 1e30}).clears == Street.MAX_CLEARS, "Huge counts stay bounded")


func _test_rollback() -> void:
	var street := _street({"clears": 4, "taken": {"sign": true}, "work": {"pot": 1}})
	var save := street.for_save()
	var moved := save.duplicate(true)
	moved.target = "door"
	check(not Street.regresses(save, save) and not Street.regresses(save, moved), "Changing target is not a rollback")
	for older: Variant in [null, {}, {"clears": 3}, {"clears": 4}, {"clears": 4, "taken": {"sign": true}}, {"clears": 4, "work": {"pot": 1}}]:
		check(Street.regresses(save, older), "Rollback is refused: %s" % [older])
	check(not Street.regresses(save, {"clears": 4, "taken": {"sign": true, "pot": true}}), "Taking a worked object is progress")
	check(not Street.regresses(save, {"clears": 5}), "A clear may empty the street")
	check(not Street.regresses(null, save) and not Street.regresses(null, null), "Old saves accept the new street")
	var alternate := {"clears":4, "taken":{"door":true}, "work":{"lamp":1}}
	check(not Street.regresses(save, alternate) and not Street.regresses(alternate, save), "Different routes on two devices defer to the rest of the profile")


func _test_berries() -> void:
	var street := _street()
	street.choose("lamp")
	street.advance()
	check(street.advance(true).loose, "A berry can loosen the lamp")
	street = _street(_through_json(street.for_save()))
	check(street.pull("lamp").rewards == {"berries":2}, "Boost survives a save and a manual pull")
	check(street.boosted.is_empty() and street.pull("lamp").is_empty(), "No leftover boost and no second payout")
	var all := {}
	for id: String in Street.PROPS: all[id] = true
	all.shop = true
	for use_first in [false, true]:
		for use_second in [false, true]:
			street = _street({"taken":all, "target":"sun"})
			street.advance(use_first)
			var event := street.advance(use_second)
			var expected := {"berries":4, "scrapwood":8} if use_first or use_second else {"berries":2, "scrapwood":4}
			check(event.cleared and event.rewards == expected, "Automatic pulls double at most once")
			check(street.boosted.is_empty(), "A used berry never rolls into another street")


func _test_rules() -> void:
	var source := definition.duplicate(true)
	var street := Street.new()
	street.configure(source)
	source.work.sign = 50
	source.payout.scrapwood = 500
	check(street.needs("sign") == 1 and street.rules.payout.scrapwood == 4, "Rules are copied")
	var other := _street()
	other.rules.work.sign = 9
	check(street.rules.work.sign == 1, "Streets do not share rules")
	street.advance()
	var rules := street.rules.duplicate(true)
	street.reset()
	check(street.rules == rules and street.for_save() == _street().for_save(), "Reset clears progress and keeps rules")
	var save := street.for_save()
	save.taken.sign = true
	check(street.taken.is_empty(), "Saved data is a copy")
	var broken := Street.new()
	broken.configure({"work": [], "links": {"sign": "sun", "pot": "pot", "bush": 4}, "payout": {"berries": -2}, "upgrade_at": "soon"})
	check(broken.rules.links.is_empty() and _finish(broken).rewards.is_empty(), "Bad rules stay playable and pay nothing")
