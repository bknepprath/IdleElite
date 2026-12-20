extends SceneTree

const Skills = preload("res://scripts/progression/skill_state.gd")
const Normalizers = preload("res://scripts/save_state/normalizers.gd")
const Save = preload("res://scripts/save_state/save_runtime.gd")
const ArenaGear = preload("res://scripts/gameplay/arena_gear.gd")
const ArenaOffline = preload("res://scripts/gameplay/arena_offline.gd")
const CHICKENS := "fight-chickens"

var game
var gear
var runtime
var failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
		push_error(label)


func _run() -> void:
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	AudioServer.set_bus_mute(0, true)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.activity_data_catalog.load_action_data(game)
	game._save_runtime()._init_state()
	game._test_state_runtime()._god_mode_unlock_onboarding_state()
	game._test_state_runtime()._god_mode_unlock_actions_state()
	runtime = game._action_runtime()
	gear = game._fighting_runtime().gear
	for skill in game.skills:
		game.skills[skill] = {"xp":Skills.xp_for_level(99), "level":99}
	_check_live_kills()
	for id in gear.arenas:
		_check_catch_up(id)
	_check_segments()
	_check_gates()
	_check_saves()
	_check_recovery()
	game.free()
	print("ARENA_AFK failures=", JSON.stringify(failures))
	quit(0 if failures.is_empty() else 1)


func _prepare(id: String) -> void:
	gear.reset()
	gear.rng.seed = 72682
	gear.set_auto_equip_mode(ArenaGear.MANUAL)
	game.running_skill_id = "fight"
	game.running_action_id = id
	game.built_modules["fight:" + id] = true
	game._activity_unlock_runtime()._mark_action_manually_unlocked("fight", id)
	game.action_progress = 0.0
	game.stamina.fight = 100.0
	game.stamina_bank.fight = 0.0


func _check_live_kills() -> void:
	_prepare(CHICKENS)
	var initial: int = gear.rng.state
	gear.on_defeat("push-ups")
	check(gear.kills.is_empty() and gear.rng.state == initial, "Non-arena targets cannot roll")
	for i in 100: gear.on_defeat(CHICKENS)
	check(gear.kills == {CHICKENS:100} and not gear.drop_log.is_empty(), "Count eligible kills whether or not they dropped gear")
	gear.roll_clear_bonus(CHICKENS)
	gear.collect(gear.arenas[CHICKENS][0])
	gear.on_defeat("fight-goblins")
	check(gear.kills == {CHICKENS:100,"fight-goblins":1}, "KC excludes clear dice and grants and stays separate by arena")


func _check_catch_up(id: String) -> void:
	_prepare(id)
	var pace: Array = gear.rules.offline_pace[id].back()
	var kills := floori(float(pace[1]) * 0.30)
	var clears := floori(float(pace[2]) * 0.30)
	var reference := ArenaGear.new(null)
	reference.configure(gear.rules)
	reference.set_auto_equip_mode(ArenaGear.MANUAL)
	reference.rng.seed = gear.rng.seed
	var repeat_xp := 0
	for i in kills:
		repeat_xp += int(reference.on_defeat(id).get("xp", 0))
	for i in clears:
		for result in reference.roll_clear_bonus(id):
			repeat_xp += int(result.get("xp", 0))
	var before := int(game.skills.fight.xp)
	var result: Dictionary = runtime._apply_offline_active_action(3600.0)
	var stats: Dictionary = result.get("arena", {})
	check(result.handled and stats.get("kills") == kills and stats.get("clears") == clears, "One hour at 30% in " + id)
	check(gear.kills == {id:kills} and gear.equipped.is_empty(), "Only eligible defeats count, Manual remains Manual: " + id)
	check(reference.rng.state == gear.rng.state and reference.drop_log == gear.drop_log, "Live odds and exactly four extra rolls per clear: " + id)
	check(reference.owned == gear.owned and reference.unseen == gear.unseen, "Offline finds remain new: " + id)
	check(stats.get("repeat_xp") == repeat_xp and int(game.skills.fight.xp) - before == result.xp, "Repeat XP paid once and shown: " + id)
	var total := 0
	for counts in gear.drop_log.values():
		for n in counts.values(): total += int(n)
	check(stats.get("drops") == total and total >= int(stats.get("new", 0)), "Summary matches all finds: " + id)
	var saved: Dictionary = game._save_runtime()._save_payload(game._unix_now()).arena_gear
	gear.restore(JSON.parse_string(JSON.stringify(saved)))
	check(gear.kills == {id:kills} and gear.drop_log == reference.drop_log, "Save and reload: " + id)


func _check_segments() -> void:
	_prepare(CHICKENS)
	var once := ArenaOffline.new(gear, CHICKENS)
	once.advance(99, 1080.0)
	var summary := once.finish()
	var log: Dictionary = gear.drop_log.duplicate(true)
	var state: int = gear.rng.state
	_prepare(CHICKENS)
	for i in 60:
		var minute := ArenaOffline.new(gear, CHICKENS)
		minute.advance(99, 18.0)
		minute.finish()
		gear.restore(JSON.parse_string(JSON.stringify(gear.for_save())))
	check(gear.kills.get(CHICKENS) == summary.kills and gear.rng.state == state and gear.drop_log == log, "Short absences and reloads retain fractional kills and clears")
	_prepare(CHICKENS)
	gear.set_auto_equip_mode(ArenaGear.BEST_IN_SLOT)
	runtime._apply_offline_active_action(3600)
	check(not gear.equipped.is_empty() and not gear.unseen.is_empty(), "New gear discovered away uses the selected equip policy")


func _check_gates() -> void:
	_prepare(CHICKENS)
	var save = game._save_runtime()
	var now: int = game._unix_now()
	var start: int = gear.rng.state
	game.offline_progress_enabled = false
	save._apply_offline_progress(now - 3600)
	game.offline_progress_enabled = true
	save._apply_offline_progress(now + 20)
	save._apply_offline_progress(now, now)
	check(gear.kills.is_empty() and gear.rng.state == start and gear.offline_credit.is_empty(), "Disabled, zero and negative intervals cannot grant loot")
	game.running_action_id = "push-ups"
	runtime._apply_offline_active_action(60)
	check(gear.kills.is_empty() and gear.rng.state == start, "Ordinary Fighting training has no gear")
	game.running_action_id = "fight-guys"
	var old_stats: Dictionary = game.skills.fight
	game.skills.fight = {"xp":0, "level":1}
	Skills.invalidate_stat_caches(game)
	var locked: Dictionary = runtime._apply_offline_active_action(3600)
	check(not locked.handled and gear.kills.is_empty() and gear.rng.state == start, "A locked arena cannot grant KC or drops")
	game.skills.fight = old_stats
	Skills.invalidate_stat_caches(game)
	check(save._trusted_offline_seconds(now - 604800, now) == game._hub_surface()._hub_offline_cap_seconds(), "Long absences respect the existing offline cap")


func _check_saves() -> void:
	_prepare(CHICKENS)
	gear.collect(gear.arenas[CHICKENS][0])
	var prior: Dictionary = gear.for_save()
	prior.version = 4
	prior.erase("kills")
	prior.erase("offline_credit")
	gear.restore(prior)
	check(gear.kills.is_empty() and gear.drop_log == prior.drop_log, "No fabricated history for saves without KC")
	gear.restore({"kills":{CHICKENS:2.5,"other":-5},"offline_credit":{CHICKENS:[1.5,0],"push-ups":[0.9,0.9]}})
	check(gear.kills.is_empty() and gear.offline_credit.is_empty(), "Reject malformed or spendable carry")
	gear.kills[CHICKENS] = 14
	var before := {"arena_gear":gear.for_save()}
	gear.kills[CHICKENS] = 13
	check(Normalizers.payload_regresses_game_progress(before, {"arena_gear":gear.for_save()}, game.skill_defs), "Protect KC even if no equipment has dropped")
	gear.reset()
	check(gear.kills.is_empty() and gear.offline_credit.is_empty(), "No KC leaks across profiles")


func _check_recovery() -> void:
	_prepare(CHICKENS)
	gear.on_defeat(CHICKENS)
	var disk: Dictionary = game._save_runtime()._save_payload(game._unix_now())
	disk.save_revision = 7
	gear.on_defeat("fight-goblins")
	gear.collect(gear.arenas[CHICKENS][0])
	gear.offline_credit[CHICKENS] = [0.25, 0.75]
	var live: Dictionary = game._save_runtime()._save_payload(game._unix_now())
	live.save_revision = 8
	var text := Save._web_checkpoint_text(live)
	var recovered := Save._web_checkpoint_candidate(text, disk, game.skill_defs, game.FISHING_ACTION_ID_ALIASES, false)
	var parsed_disk: Dictionary = Save._parse_save_text(Save.encoded_payload(disk)).data
	var reopened := Save._web_checkpoint_candidate(text, parsed_disk, game.skill_defs, game.FISHING_ACTION_ID_ALIASES, false)
	var backup := Save._parse_save_text(Save._web_recovery_export_text(text))
	var online = game._online_runtime()
	var record: Dictionary = online._cloud_save_record(live, game._unix_now(), 3)
	record.uid = "arena-recovery-test"
	var cloud: Dictionary = online._cloud_save_payload_from_record(record, false, record.uid)
	var copies := {"live checkpoint":recovered, "reopened checkpoint":reopened, "export":backup.data, "cloud":cloud}
	for source in copies:
		gear.restore(copies[source].get("arena_gear", {}))
		check(gear.kills == {CHICKENS:1, "fight-goblins":1} and gear.drop_log == live.arena_gear.drop_log, "Keep both arenas through " + source)
		check(gear.offline_credit.get(CHICKENS) == [0.25, 0.75], "Keep fractional progress through " + source)
	check(not online._cloud_progress_regresses(live, cloud), "A parsed copy of the same cloud save keeps live progress")
	var stale := live.duplicate(true)
	stale.save_revision = 9
	stale.arena_gear.kills.erase(CHICKENS)
	var stale_text := Save._web_checkpoint_text(stale)
	check(Save._web_checkpoint_candidate(stale_text, live, game.skill_defs, game.FISHING_ACTION_ID_ALIASES, false).is_empty(), "A newer browser checkpoint cannot remove a single arena's KC")
	check(online._cloud_progress_regresses(live, stale), "A cloud save with fewer kills loses progress")
