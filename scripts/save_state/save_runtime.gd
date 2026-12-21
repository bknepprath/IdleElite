extends RefCounted

const SaveStateNormalizers = preload("res://scripts/save_state/normalizers.gd")
const AdBonus = preload("res://scripts/monetization/ad_bonus.gd")
const LeaderboardProfile = preload("res://scripts/leaderboard/profile.gd")
const LeaderboardState = preload("res://scripts/leaderboard/state.gd")
const ProfileChatOverlaySurface = preload("res://scripts/ui/profile_chat_overlay_surface.gd")
const SkillDetailSurface = preload("res://scripts/ui/skill_detail_surface.gd")
const HubRuntime = preload("res://scripts/gameplay/hub_runtime.gd")
const BuildableModules = preload("res://scripts/gameplay/buildable_modules.gd")
const AchievementState = preload("res://scripts/achievements/state.gd")
const MasteryState = preload("res://scripts/progression/mastery_state.gd")
const SkillState = preload("res://scripts/progression/skill_state.gd")
const FishingState = preload("res://scripts/fishing/state.gd")
const ModuleUiRuntime = preload("res://scripts/module_ui/runtime.gd")
const GameFormatting = preload("res://scripts/core/formatting.gd")
const ActionRuntime = preload("res://scripts/gameplay/action_runtime.gd")
const WebStorageGuard = preload("res://scripts/save_state/web_storage_guard.gd")
const IdentitySafety = preload("res://scripts/online/identity_safety.gd")

const SAVE_PATH := "user://idle_elite_save.json"
const SAVE_TEMP_PATH := "user://idle_elite_save.tmp.json"
const SAVE_BACKUP_PATH := "user://idle_elite_save.backup.json"
const SAVE_BACKUP_2_PATH := "user://idle_elite_save.backup-2.json"
const SAVE_BACKUP_3_PATH := "user://idle_elite_save.backup-3.json"
const SAVE_RECOVERY_SNAPSHOT_PATH := "user://idle_elite_save.recovery.json"
const SAVE_JOURNAL_PATH := "user://idle_elite_save.journal.json"
const SAVE_JOURNAL_TEMP_PATH := "user://idle_elite_save.journal.tmp.json"
const SAVE_JOURNAL_MAX_EVENTS := 32
# Minimum content age before backup tiers 1-3 are refreshed: ~1 minute, 1 hour, 1 day.
const SAVE_BACKUP_MIN_AGE_SECONDS := [60, 3600, 86400]
const BACKUP_TIMESTAMP_ROUNDING_SECONDS := 2
const SAVE_ENVELOPE_VERSION := 1
const SAVE_SCHEMA_VERSION := 2
const SAVE_PROFILE_DISPLAY_NAME_MAX_CHARS := 16
const SAVE_PROFILE_NAME_KEY_MAX_CHARS := 16
const SAVE_PROFILE_GUEST_NAME_PREFIX := "guest"
const TRUSTED_DESTRUCTIVE_REPAIR_MARKER := "idle-elite:destructive-save-repair:v1"
const TRUSTED_DESTRUCTIVE_REPAIR_KEY := "save_destructive_repair_authorization"
const AUTOSAVE_INTERVAL_SECONDS := 15.0
const SAVE_RECOVERY_BLOCK_MESSAGE := "Save recovery required.\nYour save files are preserved.\nDo not reinstall or clear app data.\nContact support."
const SAVE_STORAGE_BLOCK_MESSAGE := "Save storage could not be initialized.\nRestart the game before playing."
const WEB_CHECKPOINT_BLOCK_REASON := "browser checkpoint could not be secured"

var host
var last_save_unix_time := 0
var suspend_saved_at_unix := -1
var last_save_monotonic_msec := -1
var save_dirty := false
var save_dirty_reason := ""
var allow_next_save_progress_regression := false
var disabled_activity_progress := {}
var next_save_identity_transition_source_uid := ""
var next_save_identity_transition_target_uid := ""
var next_save_identity_transition_provider := "google"
var next_save_vetted_progress_repair_source := {}
var next_save_vetted_progress_repair_payload := {}
var next_save_vetted_identity_repair_source := {}
var next_save_vetted_identity_repair_payload := {}
var next_save_vetted_identity_repair_requires_exact_claim := false
var save_reset_generation := 0
var save_repair_generation := 0
var save_revision := 0
var save_writes_blocked := false
var save_writes_blocked_reason := ""
var web_storage_guard := WebStorageGuard.new()
var _keep_web_recovery_snapshot := false
var _web_checkpoint_unchecked := false
var pending_post_load_saved_at := -1
# When live play began after launch; the launch absence ends there. -1 means now.
var pending_post_load_until_unix := -1
var pending_save_restore_data := {}
var pending_save_has_achievement_toast_seen_ids := false
var achievement_toast_seen_ids := {}
var fishing_help_seen := false
var save_repaired_this_boot := false
var boot_post_load_simulation_scheduled := false
# Background saving: see save_game_in_background().
class _BackgroundSaveChannel extends RefCounted:
	var mutex := Mutex.new()
	var wake := Semaphore.new()
	var finished := Semaphore.new()
	var stop := false
	var has_job := false
	var pending_job := {}
	var completed := false
	var result := {}

var background_saves_enabled := false
var _background_save_thread: Thread = null
var _bg_channel: _BackgroundSaveChannel = null
var _background_save_in_flight := false
var _background_save_follow_up := false
var _background_save_worker_starts := 0
var background_save_test_delay_msec := 0
var _cached_worker_skill_defs: Array = []
var _cached_worker_skill_defs_count := -1
var _cached_worker_action_id_aliases: Dictionary = {}
var last_export_save_error := ""
# The parse cache and the journal batch are the only state the save functions
# share between the main thread and the background save.
static var _save_io_mutex := Mutex.new()
static var _boot_candidate_read_count := 0


static func read_text(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return ""
	var text := file.get_as_text()
	file.close()
	return text


static func write_text(path: String, text: String) -> bool:
	if WebStorageGuard.writes_disabled: return false
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null: return false
	file.store_string(text)
	file.flush()
	var write_error := file.get_error()
	file.close()
	return write_error == OK


static func write_bytes(path: String, bytes: PackedByteArray) -> bool:
	if WebStorageGuard.writes_disabled: return false
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null: return false
	file.store_buffer(bytes)
	file.flush()
	var write_error := file.get_error()
	file.close()
	return write_error == OK


static func read_bytes_result(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"data": PackedByteArray(), "error": "open_failed"}
	var bytes := file.get_buffer(file.get_length())
	var read_error := file.get_error()
	file.close()
	if read_error != OK:
		return {"data": PackedByteArray(), "error": "read_failed"}
	return {"data": bytes, "error": ""}


static func load_dictionary(path: String) -> Dictionary:
	return load_dictionary_result(path).get("data", {}) as Dictionary


static func load_dictionary_result(path: String) -> Dictionary:
	return _load_dictionary_result(path, false)


# One save used to parse, checksum and validate eleven files, most of them
# byte-for-byte what the previous save had already read or written. A parse is
# remembered by the exact bytes it came from, so only new content is parsed.
# shared = true hands back the remembered parse itself: for callers that only read.
const PARSED_SAVE_CACHE_MAX := 6
static var _parsed_save_cache: Array[Dictionary] = []


static func _load_dictionary_result(path: String, shared: bool) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"data": {}, "error": "open_failed"}
	var bytes := file.get_buffer(file.get_length())
	var read_error := file.get_error()
	file.close()
	if read_error != OK:
		return {"data": {}, "error": "read_failed"}
	var parsed := {}
	_save_io_mutex.lock()
	for index in range(_parsed_save_cache.size() - 1, -1, -1):
		var entry := _parsed_save_cache[index]
		var entry_bytes := entry["bytes"] as PackedByteArray
		if entry_bytes.size() == bytes.size() and entry_bytes == bytes:
			parsed = entry["result"] as Dictionary
			if index != _parsed_save_cache.size() - 1:
				_parsed_save_cache.remove_at(index)
				_parsed_save_cache.append(entry)
			break
	_save_io_mutex.unlock()
	if parsed.is_empty():
		parsed = _parse_save_text(bytes.get_string_from_utf8())
		if not str(parsed.get("error", "")).is_empty(): return parsed
		_save_io_mutex.lock()
		_parsed_save_cache.append({"bytes": bytes, "result": parsed})
		while _parsed_save_cache.size() > PARSED_SAVE_CACHE_MAX:
			_parsed_save_cache.pop_front()
		_save_io_mutex.unlock()
	if shared: return parsed
	var result := parsed.duplicate()
	result["data"] = (parsed["data"] as Dictionary).duplicate(true)
	return result


# The comparison form of a remembered parse is as fixed as the parse itself.
static func _canonical_comparison_payload(payload: Dictionary, action_id_aliases: Variant) -> Dictionary:
	_save_io_mutex.lock()
	for entry in _parsed_save_cache:
		if not is_same((entry["result"] as Dictionary)["data"], payload): continue
		var aliases_hash := hash(action_id_aliases)
		if not entry.has("canonical") or int(entry.get("canonical_aliases", 0)) != aliases_hash:
			entry["canonical"] = SaveStateNormalizers.payload_with_canonical_action_keys(payload, action_id_aliases)
			entry["canonical_aliases"] = aliases_hash
		var remembered := entry["canonical"] as Dictionary
		_save_io_mutex.unlock()
		return remembered
	_save_io_mutex.unlock()
	return SaveStateNormalizers.payload_with_canonical_action_keys(payload, action_id_aliases)


static func _parse_save_text(raw: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(raw) != OK:
		return {"data": {}, "error": "invalid_json", "raw": raw}
	var save_payload: Variant = json.data
	if typeof(save_payload) != TYPE_DICTIONARY:
		return {"data": {}, "error": "invalid_root", "raw": raw}
	var parsed := save_payload as Dictionary
	var enveloped := parsed.has("save_envelope_version")
	if enveloped:
		if not _finite_save_number(parsed.get("save_envelope_version")) or float(parsed.get("save_envelope_version", 0)) != SAVE_ENVELOPE_VERSION:
			return {"data": {}, "error": "unsupported_envelope", "raw": raw}
		var payload_text_value = parsed.get("payload_json", null)
		var checksum_value = parsed.get("checksum", null)
		if typeof(payload_text_value) != TYPE_STRING or typeof(checksum_value) != TYPE_STRING:
			return {"data": {}, "error": "invalid_envelope", "raw": raw}
		var payload_text := str(payload_text_value)
		if payload_text.is_empty() or str(checksum_value) != payload_text.sha256_text():
			return {"data": {}, "error": "checksum_failed", "raw": raw}
		var payload_json := JSON.new()
		if payload_json.parse(payload_text) != OK or typeof(payload_json.data) != TYPE_DICTIONARY:
			return {"data": {}, "error": "invalid_envelope_payload", "raw": raw}
		parsed = payload_json.data as Dictionary
	var schema_value = parsed.get("save_schema_version", 0)
	if not _finite_save_number(schema_value) or float(schema_value) != floorf(float(schema_value)) or float(schema_value) > 2147483647:
		return {"data": {}, "error": "invalid_schema", "raw": raw}
	var schema_version := int(schema_value)
	if schema_version < 0:
		return {"data": {}, "error": "invalid_schema", "raw": raw}
	if schema_version > SAVE_SCHEMA_VERSION:
		return {
			"data": {},
			"error": "future_schema",
			"schema_version": schema_version,
			"raw": raw,
		}
	var semantic_error := _payload_semantic_error(parsed, schema_version)
	if not semantic_error.is_empty():
		return {"data": {}, "error": semantic_error, "schema_version": schema_version, "raw": raw}
	return {
		"data": parsed,
		"error": "",
		"schema_version": schema_version,
		"raw": raw,
		"enveloped": enveloped,
	}


static func _payload_semantic_error(payload: Dictionary, schema_version: int) -> String:
	var value_error := _payload_number_error(payload)
	if not value_error.is_empty(): return value_error
	var skills_value = payload.get("skills", null)
	if typeof(skills_value) != TYPE_DICTIONARY:
		return "missing_skills"
	var skills := skills_value as Dictionary
	# Schema-zero fixtures and historical desktop saves may legitimately contain an
	# empty skills dictionary. Every save emitted by schema v1 or later contains at
	# least one skill, so an empty current save is an incomplete write.
	if schema_version >= 1 and skills.is_empty():
		return "empty_skills"
	for raw_skill_id in skills.keys():
		if str(raw_skill_id).strip_edges().is_empty():
			return "invalid_skill_id"
		var skill_value = skills.get(raw_skill_id, null)
		if typeof(skill_value) != TYPE_DICTIONARY:
			return "invalid_skill_state"
		var skill_state := skill_value as Dictionary
		if not skill_state.has("xp") or typeof(skill_state.get("xp")) not in [TYPE_INT, TYPE_FLOAT] or float(skill_state.get("xp", 0)) < 0.0:
			return "invalid_skill_xp"
	if schema_version >= 1:
		# Schema v1 and later are always emitted as complete gameplay payloads. A
		# fragment that happens to contain one valid skill is an interrupted/truncated
		# write, not a save that can safely be filled from current defaults.
		for required_dictionary in ["mastery", "stamina", "stamina_bank", "mats"]:
			if typeof(payload.get(required_dictionary, null)) != TYPE_DICTIONARY:
				return "missing_%s" % required_dictionary
		for required_number in ["save_reset_generation", "saved_at"]:
			if typeof(payload.get(required_number, null)) not in [TYPE_INT, TYPE_FLOAT]:
				return "missing_%s" % required_number
		if typeof(payload.get("selected_skill_id", null)) != TYPE_STRING:
			return "missing_selected_skill_id"
	# Identity names and account metadata can be repaired independently. Rejecting the whole payload
	# here would make intact gameplay unavailable because of a damaged profile.
	return ""


static func _finite_save_number(value: Variant) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value))


static func _payload_number_error(payload: Dictionary) -> String:
	# Missing fields are normal in old saves. Present fields must be safe before
	# migration, candidate ranking, or any int()/float() conversion runs.
	for key in ["save_revision", "save_reset_generation", "save_repair_generation", "saved_at", "action_progress", "event_action_progress", "hub_mission_cooldown_until_unix", "honey_stamina_seconds_remaining", "log_currency", "ad_bonus_seconds_remaining", "music_volume", "sfx_volume", "audio_settings_version", "activity_start_count", "activity_completion_count", "guaranteed_success_action_completions", "onboarding_starter_action_completion_count", "tutorial_step", "flow_heat", "flow_active_action_seconds", "stamina_gauge_pre_tip_hold_seconds"]:
		if payload.has(key) and not _finite_save_number(payload[key]):
			return "invalid_number_%s" % key
	for key in ["blue_guy_health", "blue_guy_health_bank", "fish_currency", "fishing_net_stored_fish", "fishing_net_successes", "fishing_net_stored_xp", "fishing_net_stored_mastery", "fishing_net_stored_food", "fishing_net_stored_food_fish", "fishing_boat_stored_fish", "fishing_boat_successes", "fishing_boat_stored_xp", "fishing_boat_stored_mastery", "fishing_boat_stored_food", "fishing_boat_stored_food_fish", "offline_clock_guard_last_rejected_unix", "module_ui_collapse_save_version"]:
		if payload.has(key) and not _finite_save_number(payload[key]):
			return "invalid_number_%s" % key
	for key in ["leaderboard_avatar_index", "leaderboard_last_submitted_score", "leaderboard_last_submitted_total_xp", "leaderboard_last_submit_unix", "leaderboard_repair_publish_version", "leaderboard_auth_retry_after_unix"]:
		if payload.has(key) and not _finite_save_number(payload[key]):
			return "invalid_number_%s" % key
	for key in ["stamina", "stamina_bank", "mats", "wisdom", "leaderboard_last_submitted_scores_by_category", "leaderboard_fetch_retry_unix_by_category"]:
		if not payload.has(key): continue
		# Early Wisdom saves used one shared numeric balance before skill balances.
		if key == "wisdom" and _finite_save_number(payload[key]): continue
		if typeof(payload[key]) != TYPE_DICTIONARY:
			return "invalid_%s" % key
		for value in payload[key].values():
			if not _finite_save_number(value):
				return "invalid_number_%s" % key
	for key in ["skills", "mastery", "hub_modules", "passive_modules", "convergence_modules"]:
		if not payload.has(key): continue
		if typeof(payload[key]) != TYPE_DICTIONARY:
			return "invalid_%s" % key
		for state in payload[key].values():
			if typeof(state) != TYPE_DICTIONARY:
				return "invalid_%s_state" % key
			for field in ["xp", "level", "build_started_unix_msec", "build_started_msec", "build_started_unix", "completions", "last_update", "started_unix", "burned_scrapwood", "cooling_bonus", "cooling_started_unix", "stored", "time_seconds", "yield", "capacity"]:
				if state.has(field) and not _finite_save_number(state[field]):
					return "invalid_number_%s_%s" % [key, field]
	if payload.has("hub_missions"):
		if typeof(payload.hub_missions) != TYPE_ARRAY:
			return "invalid_hub_missions"
		for mission in payload.hub_missions:
			if typeof(mission) != TYPE_DICTIONARY:
				return "invalid_hub_mission"
			for field in ["target", "count", "remaining", "assigned_unix", "rep_balance_version"]:
				if mission.has(field) and not _finite_save_number(mission[field]):
					return "invalid_number_hub_mission_%s" % field
	return ""


static func encoded_payload(payload: Dictionary) -> String:
	var payload_text := JSON.stringify(payload)
	# Keep a complete flat copy for rollback builds whose loader predates the
	# envelope. Current builds ignore this compatibility copy and verify the
	# checksummed payload_json before returning any save data.
	# Only three top-level keys are added, so a shallow copy serializes the same.
	var encoded := payload.duplicate()
	encoded["save_envelope_version"] = SAVE_ENVELOPE_VERSION
	encoded["checksum"] = payload_text.sha256_text()
	encoded["payload_json"] = payload_text
	return JSON.stringify(encoded)


# The browser checkpoint contains gameplay only. A browser origin may also host
# other games. Never copy credentials, chat, or account authority into Web Storage
# or take them from it when rebuilding a save.
static func _checkpoint_excluded(key: String) -> bool:
	return (
		key.begins_with("leaderboard_") or key.begins_with("cloud_") or key.begins_with("chat_")
		or key.begins_with("analytics_") or key.begins_with("god_mode_")
		or key in ["last_result", TRUSTED_DESTRUCTIVE_REPAIR_KEY, "web_checkpoint_owner", "web_checkpoint_guest"]
		or IdentitySafety.SECRET_SAVE_KEYS.has(key)
	)


static func _checkpoint_owner(payload: Dictionary) -> String:
	return JSON.stringify([
		str(payload.get("leaderboard_player_id", "")),
		str(payload.get("leaderboard_auth_bound_uid", "")),
		str(payload.get("leaderboard_auth_provider", "")),
		SaveStateNormalizers.save_reset_generation(payload),
		SaveStateNormalizers.save_repair_generation(payload),
	]).sha256_text()


static func _web_unclaimed_guest(payload: Dictionary) -> bool:
	return (
		not bool(payload.get("leaderboard_profile_claimed", false))
		and not bool(payload.get("leaderboard_name_claim_verified", false))
		and str(payload.get("leaderboard_auth_provider", "")) != "google"
		and not bool(payload.get("leaderboard_auth_recovery_required", false))
	)


static func _web_recovery_guest(payload: Dictionary) -> bool:
	return _web_unclaimed_guest(payload) and SaveStateNormalizers.save_reset_generation(payload) == 0 and SaveStateNormalizers.save_repair_generation(payload) == 0


static func _web_checkpoint_text(payload: Dictionary) -> String:
	if bool(payload.get("god_mode_enabled", false)) or bool(payload.get("god_mode_save_tainted", false)):
		return ""
	var gameplay := payload.duplicate()
	for key in gameplay.keys():
		if _checkpoint_excluded(key): gameplay.erase(key)
	gameplay["web_checkpoint_owner"] = _checkpoint_owner(payload)
	gameplay["web_checkpoint_guest"] = _web_unclaimed_guest(payload)
	# Use the same checksum and parser as user:// without its legacy flat copy.
	var text := JSON.stringify(IdentitySafety.cloud_safe_payload(gameplay))
	return JSON.stringify({
		"save_envelope_version": SAVE_ENVELOPE_VERSION,
		"payload_json": text,
		"checksum": text.sha256_text(),
	})


static func _web_checkpoint_candidate(raw: String, current: Dictionary, skill_defs: Array, aliases: Dictionary, allow_missing_guest: bool) -> Dictionary:
	if raw.is_empty(): return {}
	return _matching_web_checkpoint(_parse_save_text(raw), current, skill_defs, aliases, allow_missing_guest)


static func _matching_web_checkpoint(result: Dictionary, current: Dictionary, skill_defs: Array, aliases: Dictionary, allow_missing_guest: bool) -> Dictionary:
	if bool(current.get("god_mode_enabled", false)) or bool(current.get("god_mode_save_tainted", false)): return {}
	if not result.get("enveloped", false): return {}
	var data: Dictionary = result["data"]
	if int(data.get("save_revision", 0)) <= int(current.get("save_revision", 0)): return {}
	if current.is_empty():
		if not allow_missing_guest or data.get("web_checkpoint_guest") != true: return {}
	else:
		if data.get("web_checkpoint_owner") != _checkpoint_owner(current): return {}
		if SaveStateNormalizers.save_reset_generation(data) != SaveStateNormalizers.save_reset_generation(current): return {}
		if SaveStateNormalizers.save_repair_generation(data) != SaveStateNormalizers.save_repair_generation(current): return {}
	# An upload can change the save format while the last write is still in
	# flight. Use the same migration as the primary, after verifying ownership.
	if int(data.get("save_schema_version", 0)) < SAVE_SCHEMA_VERSION:
		data = _migrate_save_to_current_schema(data)
		if data.is_empty() or not _payload_semantic_error(data, SAVE_SCHEMA_VERSION).is_empty(): return {}
	else:
		data = data.duplicate()
	for key in data.keys():
		if _checkpoint_excluded(key): data.erase(key)
	var candidate: Dictionary = IdentitySafety.cloud_safe_payload(data)
	for key in current:
		if _checkpoint_excluded(key): candidate[key] = current[key]
	# Recency by itself must never trump a reset, a valid backup, or a
	# permanent unlock. Consumables that the player spent may legitimately fall.
	if not current.is_empty() and SaveStateNormalizers.payload_regresses_progress(
		_canonical_comparison_payload(current, aliases),
		_canonical_comparison_payload(candidate, aliases),
		skill_defs
	): return {}
	return candidate


# Gameplay only: also drops the profile fingerprint that the archive retains.
static func _web_recovery_export_text(raw: String) -> String:
	var result := _parse_save_text(raw)
	if not result.get("enveloped", false): return ""
	var gameplay: Dictionary = result.data
	for key in gameplay.keys():
		if _checkpoint_excluded(str(key)): gameplay.erase(key)
	return encoded_payload(IdentitySafety.cloud_safe_payload(gameplay))


# A working but empty filesystem may mean the browser lost it. Returns false, with
# saving blocked, unless a new save can no longer destroy the last checkpoint.
func _secure_unmatched_web_checkpoint(result: Dictionary) -> bool:
	# IndexedDB can be writable while access to localStorage is disabled. Let
	# the guest save there, but check for an older backup once access returns.
	if not web_storage_guard.checkpoint_storage_available():
		_web_checkpoint_unchecked = true
		return true
	var unreadable := web_storage_guard.checkpoint_read_failed()
	var raw := str(result.get("raw", ""))
	# An older tab cannot make a usable export of a newer version's only
	# checkpoint. Leave the original where the newer game will look for it.
	var needs_update := str(result.get("error", "")) in ["future_schema", "unsupported_envelope"]
	if not unreadable and not needs_update:
		if not result.get("enveloped", false): return true
		if web_storage_guard.archive_checkpoint(raw):
			append_save_journal_event("browser_checkpoint", {"source": "browser_checkpoint", "result": "archived"})
			_show_web_recovery_notice(raw)
			return true
	# No new save is written, so the next launch finds the same state and retries.
	web_storage_guard.preserve_checkpoint()
	save_writes_blocked = true
	save_writes_blocked_reason = WEB_CHECKPOINT_BLOCK_REASON
	host.last_result = "Save recovery required. The earlier browser save was not changed."
	var export_text := "" if unreadable or needs_update else _web_recovery_export_text(raw)
	var message := "Your earlier save is protected. Download it, then free up storage and retry. Keep this site's data."
	if unreadable:
		message = "Could not read the browser backup. Reload to try again."
	elif export_text.is_empty():
		message = "Your earlier save is protected. Update Idle Elite to read it. Keep this site's data."
	web_storage_guard.show_recovery_notice(message, export_text)
	return false


func _show_web_recovery_notice(archived: String) -> void:
	# Keep the more urgent warning when this browser cannot store saves at all.
	if archived.is_empty() or not OS.is_userfs_persistent(): return
	var export_text := _web_recovery_export_text(archived)
	web_storage_guard.show_recovery_notice(
		"An earlier save was found. Download the backup, then select that file to restore your progress."
		if not export_text.is_empty() else "An earlier save was kept separately. Update Idle Elite to read it.",
		export_text,
		archived,
		import_save_text
	)


static func save_journal_events() -> Array:
	if not FileAccess.file_exists(SAVE_JOURNAL_PATH): return []
	var journal_json := JSON.new()
	if journal_json.parse(read_text(SAVE_JOURNAL_PATH)) != OK or typeof(journal_json.data) != TYPE_ARRAY:
		return []
	return (journal_json.data as Array).duplicate(true)


# A save records several events (requested, backup rotation, result). Between
# begin and end they are collected and written to the journal file once, in order,
# instead of rewriting the file for each one.
static var _journal_batch_open := false
static var _journal_batch_events: Array = []


static func begin_save_journal_batch() -> void:
	_save_io_mutex.lock()
	# A batch that was never closed (a save cut short) must not hold back what it
	# collected or swallow what comes next.
	if _journal_batch_open:
		end_save_journal_batch()
	_journal_batch_open = true
	_save_io_mutex.unlock()


static func end_save_journal_batch() -> void:
	_save_io_mutex.lock()
	_journal_batch_open = false
	var pending := _journal_batch_events
	_journal_batch_events = []
	if not pending.is_empty():
		_write_save_journal_events(pending)
	_save_io_mutex.unlock()


static func _write_save_journal_events(new_events: Array) -> void:
	_save_io_mutex.lock()
	var events := save_journal_events()
	events.append_array(new_events)
	while events.size() > SAVE_JOURNAL_MAX_EVENTS:
		events.pop_front()
	if write_text(SAVE_JOURNAL_TEMP_PATH, JSON.stringify(events)):
		_replace_with_staged_file(SAVE_JOURNAL_TEMP_PATH, SAVE_JOURNAL_PATH)
	_save_io_mutex.unlock()


static func append_save_journal_event(event_name: String, details := {}) -> void:
	var event := {
		"at": int(Time.get_unix_time_from_system()),
		"event": event_name.strip_edges().substr(0, 48),
	}
	if typeof(details) == TYPE_DICTIONARY:
		var source := details as Dictionary
		# This whitelist intentionally excludes payload contents, profile values,
		# tokens, display names, and arbitrary error bodies.
		for key in ["source", "result", "schema", "revision", "migration_from", "migration_to", "trigger", "stage", "rotation"]:
			if not source.has(key): continue
			var value = source.get(key)
			if key in ["schema", "revision", "migration_from", "migration_to"]:
				event[key] = int(value)
			else:
				var clean_value := str(value).strip_edges().substr(0, 96)
				if key == "source":
					clean_value = clean_value.get_file()
				event[key] = clean_value
	_save_io_mutex.lock()
	if _journal_batch_open:
		_journal_batch_events.append(event)
		_save_io_mutex.unlock()
		return
	_save_io_mutex.unlock()
	_write_save_journal_events([event])


static func _remove_file_if_present(path: String) -> bool:
	if not FileAccess.file_exists(path): return true
	if WebStorageGuard.writes_disabled: return false
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK


static func _replace_with_staged_file(staging_path: String, destination_path: String) -> bool:
	if not FileAccess.file_exists(staging_path) or WebStorageGuard.writes_disabled:
		return false
	var staging_absolute := ProjectSettings.globalize_path(staging_path)
	var destination_absolute := ProjectSettings.globalize_path(destination_path)
	# A failed replacement must preserve both the old destination and staging.
	# Never unlink the last committed file as a fallback for a failed rename.
	return DirAccess.rename_absolute(staging_absolute, destination_absolute) == OK


static func copy_valid_save(source_path: String, destination_path: String, staging_path := "") -> bool:
	if not FileAccess.file_exists(source_path): return true
	var source_result := _load_dictionary_result(source_path, true)
	if not str(source_result.get("error", "")).is_empty(): return false
	var source_text := str(source_result.get("raw", ""))
	if source_text.is_empty(): return false
	var copy_staging_path := staging_path
	if copy_staging_path.is_empty():
		copy_staging_path = destination_path + ".copying"
	if not write_text(copy_staging_path, source_text): return false
	var staged_result := _load_dictionary_result(copy_staging_path, true)
	if not str(staged_result.get("error", "")).is_empty() or str(staged_result.get("raw", "")) != source_text:
		return false
	if not _replace_with_staged_file(copy_staging_path, destination_path): return false
	var destination_result := _load_dictionary_result(destination_path, true)
	return (
		str(destination_result.get("error", "")).is_empty()
		and str(destination_result.get("raw", "")) == source_text
	)


static func quarantine_invalid_save(path: String) -> bool:
	if not FileAccess.file_exists(path): return false
	var result := load_dictionary_result(path)
	if str(result.get("error", "")).is_empty(): return false
	if not result.has("raw"):
		# Open/read failures cannot be copied safely. Leave the original in place so
		# boot recovery will remain fail-closed.
		append_save_journal_event("quarantine", {"source": path, "result": "unavailable"})
		return false
	var raw := str(result.get("raw", ""))
	var bytes_result := read_bytes_result(path)
	if not str(bytes_result.get("error", "")).is_empty():
		append_save_journal_event("quarantine", {"source": path, "result": "unavailable"})
		return false
	var source_bytes := bytes_result.get("data", PackedByteArray()) as PackedByteArray
	var base_path := path.trim_suffix(".json")
	var quarantine_path := "%s.corrupt-%s.json" % [base_path, raw.sha256_text().left(16)]
	if FileAccess.file_exists(quarantine_path):
		var existing_matches := FileAccess.get_file_as_bytes(quarantine_path) == source_bytes
		append_save_journal_event("quarantine", {"source": path, "result": "preserved" if existing_matches else "collision"})
		return existing_matches
	var preserved := (
		write_bytes(quarantine_path, source_bytes)
		and FileAccess.file_exists(quarantine_path)
		and FileAccess.get_file_as_bytes(quarantine_path) == source_bytes
	)
	append_save_journal_event("quarantine", {"source": path, "result": "preserved" if preserved else "failed"})
	return preserved


static func write_payload_atomically(
	payload: Dictionary,
	save_path: String,
	temp_path: String,
	backup_path: String,
	backup_2_path := "",
	backup_3_path := "",
	backup_min_age_seconds: Array = SAVE_BACKUP_MIN_AGE_SECONDS
) -> bool:
	var resolved_backup_2_path := backup_2_path if not backup_2_path.is_empty() else backup_path + ".2"
	var resolved_backup_3_path := backup_3_path if not backup_3_path.is_empty() else backup_path + ".3"
	var payload_text := encoded_payload(payload)
	var revision := maxi(0, int(payload.get("save_revision", 0)))
	if not write_text(temp_path, payload_text):
		append_save_journal_event("write_result", {"source": save_path, "result": "failed", "stage": "temp_write", "revision": revision})
		return false
	var temp_result := _load_dictionary_result(temp_path, true)
	if not str(temp_result.get("error", "")).is_empty() or str(temp_result.get("raw", "")) != payload_text:
		append_save_journal_event("write_result", {"source": save_path, "result": "failed", "stage": "temp_verify", "revision": revision})
		return false
	var primary_moved_to_backup := false
	if FileAccess.file_exists(save_path):
		var existing_result := _load_dictionary_result(save_path, true)
		if not str(existing_result.get("error", "")).is_empty():
			quarantine_invalid_save(save_path)
			append_save_journal_event("write_result", {"source": save_path, "result": "blocked", "stage": "primary_verify", "revision": revision})
			return false
		var rotation := _rotate_backup_tiers(save_path, [backup_path, resolved_backup_2_path, resolved_backup_3_path], backup_min_age_seconds)
		if not bool(rotation.get("ok", false)):
			append_save_journal_event("write_result", {"source": save_path, "result": "failed", "stage": str(rotation.get("stage", "backup")), "revision": revision})
			return false
		primary_moved_to_backup = bool(rotation.get("primary_moved", false))
	if not _replace_with_staged_file(temp_path, save_path):
		if primary_moved_to_backup and not FileAccess.file_exists(save_path):
			copy_valid_save(backup_path, save_path, save_path + ".restoring")
		append_save_journal_event("write_result", {"source": save_path, "result": "failed", "stage": "primary_promote", "revision": revision})
		return false
	var final_result := _load_dictionary_result(save_path, true)
	if not str(final_result.get("error", "")).is_empty() or str(final_result.get("raw", "")) != payload_text:
		quarantine_invalid_save(save_path)
		if FileAccess.file_exists(backup_path):
			copy_valid_save(backup_path, save_path, save_path + ".restoring")
		append_save_journal_event("write_result", {"source": save_path, "result": "failed", "stage": "primary_verify", "revision": revision})
		return false
	append_save_journal_event("write_result", {"source": save_path, "result": "ok", "stage": "complete", "revision": revision, "schema": int(payload.get("save_schema_version", 0))})
	return true


# Backups are age tiers, not a copy chain. Each tier is only refreshed once its
# content is older than that tier's minimum age. Older tiers rename the next-newer
# backup; the newest tier copies the primary. An interrupted write only touches the
# newest copies; the hour-old and day-old copies stay untouched on disk.
static func _rotate_backup_tiers(save_path: String, tiers: Array, min_age_seconds: Array) -> Dictionary:
	var now := int(Time.get_unix_time_from_system())
	var primary_moved := false
	for index in range(tiers.size() - 1, -1, -1):
		var destination := str(tiers[index])
		var source := save_path if index == 0 else str(tiers[index - 1])
		if not FileAccess.file_exists(source): continue
		if FileAccess.file_exists(destination):
			var min_age := int(min_age_seconds[index]) if index < min_age_seconds.size() else 0
			var age := now - int(FileAccess.get_modified_time(destination))
			# FAT and exFAT round a new file's time up by as much as two seconds, so
			# a tier written a moment ago can look as if it came from the future.
			# That is a new file, age zero.
			if age < 0 and age >= -BACKUP_TIMESTAMP_ROUNDING_SECONDS:
				age = 0
			# Any other negative age means the clock moved backwards; refresh rather
			# than freezing the tier until the clock catches up.
			if age >= 0 and age < min_age: continue
		if not str(_load_dictionary_result(source, true).get("error", "")).is_empty():
			append_save_journal_event("backup_rotation", {"source": source, "result": "source_invalid", "rotation": destination.get_file()})
			continue
		# Keep the primary committed file present throughout backup rotation.
		var rotated := copy_valid_save(source, destination) if index == 0 else _replace_with_staged_file(source, destination)
		if not rotated:
			append_save_journal_event("backup_rotation", {"source": source, "result": "failed", "rotation": destination.get_file()})
			return {"ok": false, "stage": "backup_%s" % (index + 1)}
		append_save_journal_event("backup_rotation", {"source": source, "result": "ok", "rotation": destination.get_file()})
	return {"ok": true, "primary_moved": primary_moved}


static func best_dictionary_from_paths(paths: Array, skill_defs: Array, action_id_aliases := {}) -> Dictionary:
	return best_dictionary_result_from_paths(paths, skill_defs, action_id_aliases).get("data", {}) as Dictionary


static func best_dictionary_result_from_candidates(candidates: Array, skill_defs: Array, action_id_aliases := {}) -> Dictionary:
	var best_save := {}
	var best_path := ""
	var best_raw := ""
	for raw_entry in candidates:
		if typeof(raw_entry) != TYPE_DICTIONARY: continue
		var entry := raw_entry as Dictionary
		var candidate_save := entry.get("data", {}) as Dictionary
		if candidate_save.is_empty(): continue
		if should_replace_best_save(best_save, candidate_save, skill_defs, action_id_aliases):
			best_save = candidate_save
			best_path = str(entry.get("path", ""))
			best_raw = str(entry.get("raw", ""))
	return {"data": best_save, "path": best_path, "raw": best_raw}


# shared = true returns the remembered parse of the winning file instead of a
# private copy. Only for callers that compare it and never change it.
static func best_dictionary_result_from_paths(paths: Array, skill_defs: Array, action_id_aliases := {}, shared := false) -> Dictionary:
	var best_save := {}
	var best_path := ""
	var best_raw := ""
	for path in paths:
		if not FileAccess.file_exists(path): continue
		var result := _load_dictionary_result(path, shared)
		var candidate_save := result.get("data", {}) as Dictionary
		if candidate_save.is_empty(): continue
		if should_replace_best_save(best_save, candidate_save, skill_defs, action_id_aliases):
			best_save = candidate_save
			best_path = str(path)
			best_raw = str(result.get("raw", ""))
	return {"data": best_save, "path": best_path, "raw": best_raw}


static func should_replace_best_save(best_save: Dictionary, candidate: Dictionary, skill_defs: Array, action_id_aliases := {}) -> bool:
	if candidate.is_empty(): return false
	if best_save.is_empty(): return true
	var candidate_reset_generation := SaveStateNormalizers.save_reset_generation(candidate)
	var best_reset_generation := SaveStateNormalizers.save_reset_generation(best_save)
	if candidate_reset_generation != best_reset_generation:
		return candidate_reset_generation > best_reset_generation
	var best_comparison := _canonical_comparison_payload(best_save, action_id_aliases)
	var candidate_comparison := _canonical_comparison_payload(candidate, action_id_aliases)
	var candidate_identity_regresses := SaveStateNormalizers.payload_regresses_identity(best_comparison, candidate_comparison)
	var best_identity_regresses := SaveStateNormalizers.payload_regresses_identity(candidate_comparison, best_comparison)
	var stable_account_boundary := SaveStateNormalizers.payloads_share_stable_account_boundary(best_comparison, candidate_comparison)
	var candidate_repair_generation := SaveStateNormalizers.save_repair_generation(candidate_comparison)
	var best_repair_generation := SaveStateNormalizers.save_repair_generation(best_comparison)
	var candidate_repairs_incomplete_claim := _candidate_repairs_incomplete_claimed_identity(best_comparison, candidate_comparison)
	var candidate_is_vetted_identity_repair := (
		stable_account_boundary
		and candidate_repair_generation > best_repair_generation
		and SaveStateNormalizers.vetted_identity_repair_is_safe(best_comparison, candidate_comparison)
	)
	var best_is_vetted_identity_repair := (
		stable_account_boundary
		and best_repair_generation > candidate_repair_generation
		and SaveStateNormalizers.vetted_identity_repair_is_safe(candidate_comparison, best_comparison)
	)
	if (
		SaveStateNormalizers.claimed_name_boundary_changes(best_comparison, candidate_comparison)
		and not candidate_is_vetted_identity_repair
	):
		# A repair generation is never authority to rename a claimed profile. Keep the
		# caller's path ordering until an explicit identity transition is persisted.
		return false
	# A newer repair generation may cross an identity guard only when it is exactly
	# the constrained normalization accepted by vetted_identity_repair_is_safe().
	# A complete identity from an older backup is grafted onto the selected gameplay
	# payload separately; it must never make the entire older payload win here.
	if candidate_is_vetted_identity_repair: return true
	if best_is_vetted_identity_repair: return false
	if candidate_identity_regresses != best_identity_regresses and not candidate_repairs_incomplete_claim:
		return not candidate_identity_regresses
	if candidate_identity_regresses and best_identity_regresses:
		# Never use recency to cross an established account boundary. The caller's
		# path order remains the deterministic authority for conflicting identities.
		return false
	if stable_account_boundary and candidate_repair_generation != best_repair_generation:
		return candidate_repair_generation > best_repair_generation
	var candidate_progress_regresses := SaveStateNormalizers.payload_regresses_game_progress(best_comparison, candidate_comparison, skill_defs)
	var best_progress_regresses := SaveStateNormalizers.payload_regresses_game_progress(candidate_comparison, best_comparison, skill_defs)
	if candidate_progress_regresses != best_progress_regresses:
		return not candidate_progress_regresses
	var candidate_revision := maxi(0, int(candidate.get("save_revision", 0)))
	var best_revision := maxi(0, int(best_save.get("save_revision", 0)))
	if candidate_revision != best_revision and (candidate_revision > 0 or best_revision > 0):
		return candidate_revision > best_revision
	var candidate_xp := SaveStateNormalizers.total_skill_xp_evidence(candidate, skill_defs)
	var best_xp := SaveStateNormalizers.total_skill_xp_evidence(best_save, skill_defs)
	if candidate_xp != best_xp:
		return candidate_xp > best_xp
	var candidate_progress := SaveStateNormalizers.progress_evidence_score(candidate, skill_defs)
	var best_progress := SaveStateNormalizers.progress_evidence_score(best_save, skill_defs)
	if candidate_progress != best_progress:
		return candidate_progress > best_progress
	return int(candidate.get("saved_at", 0)) > int(best_save.get("saved_at", 0))


static func _candidate_repairs_incomplete_claimed_identity(existing_payload: Dictionary, candidate_payload: Dictionary) -> bool:
	if not SaveStateNormalizers.payload_has_recoverable_identity_inconsistency(existing_payload):
		return false
	if SaveStateNormalizers.payload_has_recoverable_identity_inconsistency(candidate_payload):
		return false
	if not bool(candidate_payload.get("leaderboard_profile_claimed", false)) or not bool(candidate_payload.get("leaderboard_name_claim_verified", false)):
		return false
	if not SaveStateNormalizers.payloads_share_stable_account_boundary(existing_payload, candidate_payload):
		return false
	var candidate_display_name := str(candidate_payload.get("leaderboard_display_name", "")).strip_edges()
	var candidate_name_key := str(candidate_payload.get("leaderboard_name_key", "")).strip_edges()
	if LeaderboardProfile.is_default_display_name(candidate_display_name, SAVE_PROFILE_DISPLAY_NAME_MAX_CHARS) or LeaderboardProfile.is_guest_display_name(candidate_display_name, SAVE_PROFILE_GUEST_NAME_PREFIX, SAVE_PROFILE_DISPLAY_NAME_MAX_CHARS):
		return false
	if LeaderboardProfile.sanitize_display_name(candidate_display_name, SAVE_PROFILE_DISPLAY_NAME_MAX_CHARS) != candidate_display_name:
		return false
	if LeaderboardProfile.sanitize_name_key(candidate_name_key, SAVE_PROFILE_NAME_KEY_MAX_CHARS) != candidate_name_key:
		return false
	if LeaderboardProfile.make_name_key(candidate_display_name, SAVE_PROFILE_DISPLAY_NAME_MAX_CHARS, SAVE_PROFILE_NAME_KEY_MAX_CHARS) != candidate_name_key:
		return false
	for key in ["leaderboard_display_name", "leaderboard_name_key"]:
		var existing_value := str(existing_payload.get(key, "")).strip_edges()
		if key == "leaderboard_display_name" and (
			LeaderboardProfile.is_default_display_name(existing_value, SAVE_PROFILE_DISPLAY_NAME_MAX_CHARS)
			or LeaderboardProfile.is_guest_display_name(existing_value, SAVE_PROFILE_GUEST_NAME_PREFIX, SAVE_PROFILE_DISPLAY_NAME_MAX_CHARS)
		):
			continue
		if not existing_value.is_empty() and str(candidate_payload.get(key, "")).strip_edges() != existing_value:
			return false
	# The candidate supplies only these validated claim fields. Its older token,
	# provider, recovery markers, gameplay, and revision never enter the repaired
	# payload, so legacy v1 candidates may safely omit newer identity metadata.
	return true


static func payload_with_recovered_claimed_identity(existing_payload: Dictionary, candidate_payload: Dictionary) -> Dictionary:
	if not _candidate_repairs_incomplete_claimed_identity(existing_payload, candidate_payload):
		return existing_payload
	var repaired := existing_payload.duplicate(true)
	# Copy only the server-validated claim boundary. Gameplay, save revision, repair
	# generation, currencies, credentials, and every other local field remain from
	# the selected primary so username recovery can never roll progress back. Force
	# one canonical server check before online writes resume.
	for key in ["leaderboard_display_name", "leaderboard_name_key", "leaderboard_profile_claimed", "leaderboard_name_claim_verified"]:
		repaired[key] = candidate_payload.get(key)
	repaired["leaderboard_auth_recovery_required"] = true
	if str(repaired.get("leaderboard_auth_recovery_reason", "")).strip_edges().is_empty():
		repaired["leaderboard_auth_recovery_reason"] = "Recovered saved username needs server verification."
	return repaired


func _init(host_ref) -> void:
	host = host_ref
	background_saves_enabled = _background_saves_supported()


func _notification(what: int) -> void:
	# A thread must be joined before it is dropped.
	if what == NOTIFICATION_PREDELETE and _background_save_thread != null:
		shutdown_background_save_worker(true)


static func _background_saves_supported(periodic := false) -> bool:
	if OS.has_feature("web"):
		# A web save ends with a file-system sync that has to follow the write.
		return false
	var override := OS.get_environment("IDLE_ELITE_BACKGROUND_SAVES")
	if override == "1": return true
	if override == "0": return false
	# A timer has no synchronous reader. Tools can still read directly after
	# an explicit save, and blocking saves join any periodic write first.
	return periodic or DisplayServer.get_name() != "headless"


func _init_state(reset_online_state := true) -> void:
	disabled_activity_progress.clear()
	fishing_help_seen = false
	SkillState.invalidate_stat_caches(host)
	host._app_lifecycle_runtime().clear_lazy_overlay_registry()
	host.skills.clear()
	host.mastery.clear()
	host._project_runtime().clear()
	host.christmas.restore({})
	host._halloween_runtime().restore({})
	host.stamina.clear()
	host.stamina_bank.clear()
	host.honey_stamina_seconds_remaining = 0.0
	host._production_runtime().reset()
	host._rockslide_runtime().reset()
	host._grove_runtime().reset()
	host._slingshot_range_runtime().reset()
	host._scene_runtime().reset()
	host.canceled_action_progress_by_key.clear()
	host._action_runtime().auto_eat_fish_after_spend_due_msec_by_skill.clear()
	host.material_runtime.legacy_softwood_amount = 0
	host.material_runtime.wallet.clear()
	host.material_runtime.wisdom_by_skill = {}
	host.auto_unlock_lockpads_enabled = true
	host._navigation_shell()._restore_nav_symbol_seen_ids({})
	host.offline_progress_cap_notifications_enabled = false
	host.module_ui_runtime.reset()
	host._navigation_shell().module_utility_collapsed = false
	host.god_mode_enabled = false
	host.god_mode_save_tainted = false
	host.fishing_runtime.reset()
	host._fishing_ui_surface()._clear_fishing_tool_circle_menu()
	host.passive_modules.clear()
	host.convergence_modules.clear()
	host._temporary_event_runtime().reset()
	host.thieving_state.reset()
	host._fighting_runtime().reset()
	host.built_modules.clear()
	host.material_runtime.berry_prep = {}
	host._activity_queue_runtime().activity_queue.clear()
	host._activity_queue_runtime()._stop_activity_queue_runtime(false)
	host._hub_runtime().hub_modules.clear()
	host._hub_runtime().hub_selected_module_id = "pond"
	host._hub_surface().hub_module_positions.clear()
	host._hub_surface().hub_decor_layout.clear()
	host._hub_runtime().hub_missions.clear()
	host._hub_runtime().hub_mission_cooldown_until_unix = 0
	host._hub_runtime().hub_mission_cooldowns.clear()
	host._hub_surface().hub_tutorial_tip_seen = false
	host._hub_surface().hub_tutorial_host = null
	host._hub_surface().hub_tutorial_tip_root = null
	host._hub_surface().hub_tutorial_info_button = null
	host._hub_surface()._kill_hub_tutorial_tip_tween()
	host.manual_activity_unlocks.clear()
	host.manual_activity_requirement_unlocks.clear()
	host._activity_unlock_runtime()._invalidate_manual_activity_unlock_trust()
	host.plank_boost_enabled = false
	host.activity_crit_seen = false
	host.activity_mega_crit_seen = false
	achievement_toast_seen_ids.clear()
	host._onboarding_runtime().activity_start_tip_seen = false
	host._action_runtime().reset_activity_counts()
	host._onboarding_runtime().reset_progress(true)
	host._onboarding_runtime().lock_click_tip_seen = false
	host._onboarding_runtime().passive_module_tip_seen = false
	host._onboarding_runtime().soft_interactions_seen.clear()
	host._onboarding_runtime().silver_opportunity_tip_seen = false
	host._onboarding_runtime().silver_opportunity_tip_action_key = ""
	host.stamina_gauge_pre_tip_hold_seconds = 0.0
	host.show_stamina_decimal = false
	host.stamina_gauge_tip_root = null
	host._tutorial_overlay_surface().reset_onboarding_tip_state()
	host._activity_unlock_runtime().set_pending_readiness_pages({})
	var unlock_ceremony = host._activity_unlock_ceremony_surface()
	unlock_ceremony.ceremony_count = 0
	unlock_ceremony.ceremony_action_key = ""
	unlock_ceremony.preview_after_ceremony_id = ""
	unlock_ceremony.heist_preview_after_ceremony_id = ""
	unlock_ceremony.center_scroll_target = -1
	unlock_ceremony.detail_refresh_done = false
	unlock_ceremony.clear_preview_reveal_guards()
	if reset_online_state:
		var leaderboard_state = host.leaderboard_state
		leaderboard_state.reset_submission_metadata()
		host.leaderboard_profile.reset(host.PROFILE_GUEST_NAME_PREFIX)
		leaderboard_state.rows_by_category.clear()
		leaderboard_state.fetch_unix_by_category.clear()
		leaderboard_state.fetch_retry_unix_by_category.clear()
		leaderboard_state.status_message = ""
		host._online_runtime().reset_cloud_save_state()
		host._online_runtime().reset_leaderboard_runtime_state()
		host._online_runtime().reset_chat_runtime_state()
	host.last_passive_process_unix = host._unix_now()
	host._ad_bonus_runtime().seconds_remaining = 0.0
	for def in host.skill_defs:
		var skill_id = str(def["id"])
		host.skills[skill_id] = {"xp": 0, "level": 1}
		host.stamina[skill_id] = float(host.BASE_MAX_STAMINA)
		host.stamina_bank[skill_id] = 0.0
	SkillState.invalidate_stat_caches(host)


func reset_data(feedback_button: Button = null) -> void:
	if save_writes_blocked or not web_storage_guard.can_write():
		host.last_result = "Hard reset blocked while save recovery is required."
		return
	web_storage_guard.clear_recovery_notice()
	_web_checkpoint_unchecked = false
	host.save_restore_complete = false
	cancel_next_identity_transition_save()
	_clear_pending_save_restore_work()
	host._navigation_shell().reset_navigation_render_state()
	host._skill_swipe_activity_surface()._apply_skill_swipe_drag_offset(0.0)
	host._navigation_shell().screen_render_in_progress = false
	host._navigation_shell().screen_render_target_key = ""
	host._navigation_shell().pending_screen_render_request.clear()
	host._navigation_shell().pending_skill_detail_refresh_request.clear()
	host._settings_surface()._clear_reset_data_buttons_for_rebuild()
	_init_state()
	host._audio_director().reset_music_flow_state()
	host._navigation_shell()._reset_page_control_refs()
	host._action_runtime().clear_running_action()
	host.canceled_action_progress_by_key.clear()
	host.selected_skill_id = host.TUTORIAL_STARTER_SKILL_ID
	host.desktop_layout.restore_preferences({})
	if host.settings_overlay != null:
		host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(host.settings_overlay, false)
		host._profile_chat_overlay_surface()._hide_profile_overlay()
	host._achievement_overlay_surface().hide_overlay_without_sfx()
	host._achievement_overlay_surface().hide_offline_summary_immediate()
	if host._profile_chat_overlay_surface().chat_overlay_visible():
		host._profile_chat_overlay_surface()._close_chat_overlay(false)
	host._boot_warmup_runtime().prepare_selected_skill_for_render(false)
	host.last_result = "Data wiped."
	_keep_web_recovery_snapshot = false
	save_reset_generation = maxi(save_reset_generation + 1, int(round(Time.get_unix_time_from_system() * 1000.0)))
	allow_next_save_progress_regression = true
	host.save_restore_complete = true
	host._onboarding_runtime()._start_tutorial()
	host._update_ui(0.0, true)
	save_game()
	var feedback_button_id := feedback_button.get_instance_id() if feedback_button != null and is_instance_valid(feedback_button) else 0
	host._settings_surface().call_deferred("_play_reset_data_wiped_feedback_by_id", feedback_button_id)


func _mark_save_dirty(reason = "") -> void:
	save_dirty = true
	if not reason.is_empty():
		save_dirty_reason = reason


func allow_next_identity_transition_save(source_uid: String, target_uid: String, target_provider := "google") -> bool:
	# This capability is reserved for a completed, user-initiated account switch.
	# Refresh, anonymous signup, and background auth must never call it. Exact UID
	# anchors prevent it from authorizing any different in-memory transition.
	cancel_next_identity_transition_save()
	var clean_source_uid := LeaderboardProfile.sanitize_player_id(source_uid)
	var clean_target_uid := LeaderboardProfile.sanitize_player_id(target_uid)
	if clean_source_uid.is_empty() or clean_target_uid.is_empty(): return false
	next_save_identity_transition_source_uid = clean_source_uid
	next_save_identity_transition_target_uid = clean_target_uid
	next_save_identity_transition_provider = target_provider
	return true


func cancel_next_identity_transition_save() -> void:
	next_save_identity_transition_source_uid = ""
	next_save_identity_transition_target_uid = ""
	next_save_identity_transition_provider = "google"


func _consume_next_identity_transition_save() -> Dictionary:
	var capability := {}
	if not next_save_identity_transition_source_uid.is_empty() and not next_save_identity_transition_target_uid.is_empty():
		capability = {
			"source_uid": next_save_identity_transition_source_uid,
			"target_uid": next_save_identity_transition_target_uid,
			"target_provider": next_save_identity_transition_provider,
		}
	cancel_next_identity_transition_save()
	return capability


func _allow_next_vetted_progress_repair_save(source_payload: Dictionary, repaired_payload: Dictionary) -> void:
	next_save_vetted_progress_repair_source = source_payload.duplicate(true)
	next_save_vetted_progress_repair_payload = repaired_payload.duplicate(true)


func _allow_next_vetted_identity_repair_save(
	source_payload: Dictionary,
	repaired_payload: Dictionary,
	require_exact_claim := false
) -> void:
	next_save_vetted_identity_repair_source = source_payload.duplicate(true)
	next_save_vetted_identity_repair_payload = repaired_payload.duplicate(true)
	next_save_vetted_identity_repair_requires_exact_claim = require_exact_claim


func _clear_vetted_save_repair_capabilities() -> void:
	next_save_vetted_progress_repair_source = {}
	next_save_vetted_progress_repair_payload = {}
	next_save_vetted_identity_repair_source = {}
	next_save_vetted_identity_repair_payload = {}
	next_save_vetted_identity_repair_requires_exact_claim = false


# Before the launch rewards are settled, a save must still owe the original
# absence, but not the live play already stored in its XP and timers. A save
# made during suspension must also owe all the seconds since suspension.
func _unsettled_since(at_unix: int) -> int:
	if suspend_saved_at_unix >= 0: at_unix = mini(at_unix, suspend_saved_at_unix)
	if pending_post_load_saved_at <= 0: return at_unix
	var live := 0 if pending_post_load_until_unix < 0 else maxi(0, at_unix - pending_post_load_until_unix)
	return mini(at_unix, pending_post_load_saved_at + live)


func save_game(refresh_recent_backup := false) -> bool:
	# A background save still in flight goes to disk first, so saves stay in order.
	flush_background_save()
	# Identity-transition authority is one-shot. Consume it before every exit path,
	# including storage failures, so a later unrelated save cannot inherit it.
	var identity_transition_capability := _consume_next_identity_transition_save()
	if OS.get_environment("IDLE_ELITE_DISABLE_SAVE_WRITES") == "1":
		save_dirty = false
		save_dirty_reason = ""
		return false
	if save_writes_blocked or not web_storage_guard.can_write():
		save_dirty = true
		save_dirty_reason = save_writes_blocked_reason
		host.last_result = "Save protected: %s" % save_writes_blocked_reason
		return false
	if not host.save_restore_complete:
		save_dirty = true
		save_dirty_reason = "save restore is incomplete"
		return false
	var payload = _save_payload(host._unix_now())
	payload["save_revision"] = maxi(save_revision, _highest_local_save_revision()) + 1
	# Everything this save records reaches the journal file in one write.
	begin_save_journal_batch()
	append_save_journal_event("save_requested", {
		"trigger": save_dirty_reason if not save_dirty_reason.is_empty() else "direct",
		"revision": int(payload.get("save_revision", 0)),
		"schema": SAVE_SCHEMA_VERSION,
	})
	if not _save_payload_can_replace_existing_save(payload, identity_transition_capability):
		append_save_journal_event("write_result", {"result": "blocked", "stage": "progress_guard", "revision": payload["save_revision"]})
		end_save_journal_batch()
		save_dirty = true
		save_dirty_reason = "progress regression blocked"
		host.last_result = "Save protected: progress regression blocked."
		push_warning(
			"Idle Elite blocked a save that would reduce progress at %s" % ProjectSettings.globalize_path(SAVE_PATH)
		)
		return false
	if allow_next_save_progress_regression:
		allow_next_save_progress_regression = false
	var written := _write_save_payload_atomically(payload, refresh_recent_backup)
	end_save_journal_batch()
	if not written:
		save_dirty = true
		save_dirty_reason = "save file write failed"
		host.last_result = "Save failed."
		push_warning(
			"Idle Elite save failed at %s" % ProjectSettings.globalize_path(SAVE_PATH)
		)
		return false
	save_revision = int(payload.get("save_revision", save_revision + 1))
	_sync_web_userfs_after_save(payload)
	if host._online_runtime()._cloud_save_account_ready():
		host._online_runtime().mark_cloud_save_dirty()
		host._online_runtime().upload_cloud_save()
	save_dirty = false
	save_dirty_reason = ""
	allow_next_save_progress_regression = false
	_clear_vetted_save_repair_capabilities()
	return true


# save_game() holds its caller for the progress guard, the encode, the write, its
# verification, the backup rotation and the journal: several frames on a phone,
# on every autosave and on every tap that saves. Here only the snapshot is taken
# on the calling thread; the rest runs on a worker thread against its own copy.
# One save is in flight at most, and requests that arrive meanwhile become one
# follow-up. Whatever needs the file on disk before it carries on (pause, quit,
# reset, restore, account changes) calls save_game(), which waits for the save in
# flight first.
func _worker_skill_defs_snapshot() -> Array:
	var source: Array = host.skill_defs as Array
	if _cached_worker_skill_defs.is_empty() or _cached_worker_skill_defs_count != source.size():
		var snapshot: Array = []
		for raw_def in source:
			if typeof(raw_def) == TYPE_DICTIONARY:
				snapshot.append({"id": str((raw_def as Dictionary).get("id", ""))})
		_cached_worker_skill_defs = snapshot
		_cached_worker_skill_defs_count = source.size()
	return _cached_worker_skill_defs


func _worker_action_id_aliases_snapshot() -> Dictionary:
	var source: Dictionary = host.FISHING_ACTION_ID_ALIASES as Dictionary
	if _cached_worker_action_id_aliases.size() != source.size():
		_cached_worker_action_id_aliases = source.duplicate(true)
	return _cached_worker_action_id_aliases


func _ensure_background_save_worker() -> bool:
	if _background_save_thread != null and _bg_channel != null:
		return true
	var channel := _BackgroundSaveChannel.new()
	var thread := Thread.new()
	if thread.start(Callable(get_script(), "_run_background_save_worker").bind(channel)) != OK:
		return false
	_bg_channel = channel
	_background_save_thread = thread
	_background_save_worker_starts += 1
	return true


func shutdown_background_save_worker(for_predelete := false) -> void:
	if not for_predelete:
		flush_background_save()
	elif _background_save_in_flight and _bg_channel != null:
		_bg_channel.finished.wait()
		_background_save_in_flight = false
	if _background_save_thread != null:
		if _bg_channel != null:
			_bg_channel.mutex.lock()
			_bg_channel.stop = true
			_bg_channel.mutex.unlock()
			_bg_channel.wake.post()
		_background_save_thread.wait_to_finish()
		_background_save_thread = null
		_bg_channel = null


func save_game_in_background(periodic := false) -> bool:
	var enabled := _background_saves_supported(true) if periodic else background_saves_enabled
	if not enabled or not _background_save_can_start(): return save_game()
	if _background_save_in_flight and _bg_channel != null:
		_bg_channel.mutex.lock()
		var done := _bg_channel.completed
		_bg_channel.mutex.unlock()
		if not done:
			_background_save_follow_up = true
			save_dirty = true
			if save_dirty_reason.is_empty():
				save_dirty_reason = "background save follow-up"
			return true
		_collect_background_save()
	if not _ensure_background_save_worker():
		return save_game()
	# _save_payload() builds fresh detached containers for every mutable field;
	# skill_defs and action_id_aliases are immutable cached read-only snapshots.
	var job := {
		"payload": _save_payload(host._unix_now()),
		"save_revision": save_revision,
		"trigger": save_dirty_reason if not save_dirty_reason.is_empty() else "direct",
		"paths": _local_save_paths(),
		"skill_defs": _worker_skill_defs_snapshot(),
		"action_id_aliases": _worker_action_id_aliases_snapshot(),
		"test_delay_msec": background_save_test_delay_msec,
	}
	_bg_channel.mutex.lock()
	_bg_channel.pending_job = job
	_bg_channel.has_job = true
	_bg_channel.completed = false
	_bg_channel.result = {}
	_bg_channel.mutex.unlock()
	_background_save_in_flight = true
	_background_save_follow_up = false
	# Anything that changes from here on marks the save dirty again.
	save_dirty = false
	save_dirty_reason = ""
	_bg_channel.wake.post()
	return true


# Persistent worker loop. Reads only the immutable job handed across the channel.
static func _run_background_save_worker(channel: _BackgroundSaveChannel) -> void:
	while true:
		channel.wake.wait()
		var job := {}
		var should_stop := false
		channel.mutex.lock()
		if channel.has_job:
			job = channel.pending_job
			channel.pending_job = {}
			channel.has_job = false
		elif channel.stop:
			should_stop = true
		channel.mutex.unlock()
		if should_stop:
			return
		if job.is_empty():
			continue
		var delay_msec := int(job.get("test_delay_msec", 0))
		if delay_msec > 0:
			OS.delay_msec(delay_msec)
		var outcome := _run_background_save(job)
		channel.mutex.lock()
		channel.result = outcome
		channel.completed = true
		channel.mutex.unlock()
		channel.finished.post()


# The cases save_game() treats specially stay with save_game().
func _background_save_can_start() -> bool:
	if OS.get_environment("IDLE_ELITE_DISABLE_SAVE_WRITES") == "1" or save_writes_blocked or WebStorageGuard.writes_disabled or not host.save_restore_complete:
		return false
	if allow_next_save_progress_regression: return false
	if not next_save_identity_transition_source_uid.is_empty() or not next_save_identity_transition_target_uid.is_empty():
		return false
	return (
		next_save_vetted_progress_repair_source.is_empty()
		and next_save_vetted_progress_repair_payload.is_empty()
		and next_save_vetted_identity_repair_source.is_empty()
		and next_save_vetted_identity_repair_payload.is_empty()
	)


# The worker. It is static and reads only its job, never the game.
static func _run_background_save(job: Dictionary) -> Dictionary:
	var payload := job["payload"] as Dictionary
	var paths := job["paths"] as Array
	var revision := maxi(int(job["save_revision"]), _highest_save_revision_in_paths(paths)) + 1
	payload["save_revision"] = revision
	begin_save_journal_batch()
	append_save_journal_event("save_requested", {
		"trigger": str(job["trigger"]),
		"revision": revision,
		"schema": SAVE_SCHEMA_VERSION,
	})
	if not _payload_can_replace_saves_on_disk(payload, paths, job["skill_defs"] as Array, job["action_id_aliases"]):
		end_save_journal_batch()
		return {"ok": false, "blocked": true, "revision": revision}
	var written := write_payload_atomically(
		payload,
		SAVE_PATH,
		SAVE_TEMP_PATH,
		SAVE_BACKUP_PATH,
		SAVE_BACKUP_2_PATH,
		SAVE_BACKUP_3_PATH
	)
	if written and FileAccess.file_exists(SAVE_RECOVERY_SNAPSHOT_PATH) and not _remove_file_if_present(SAVE_RECOVERY_SNAPSHOT_PATH):
		append_save_journal_event("recovery_snapshot", {"source": SAVE_RECOVERY_SNAPSHOT_PATH, "result": "cleanup_failed"})
	end_save_journal_batch()
	return {"ok": written, "blocked": false, "revision": revision, "saved_at": int(payload.get("saved_at", 0))}


# Called once a frame: picks up a finished background save and starts the
# follow-up if one was asked for meanwhile.
func poll_background_save() -> void:
	if not _background_save_in_flight or _bg_channel == null: return
	_bg_channel.mutex.lock()
	var done := _bg_channel.completed
	_bg_channel.mutex.unlock()
	if not done: return
	var follow_up := _background_save_follow_up
	_background_save_follow_up = false
	_collect_background_save()
	if follow_up:
		save_game_in_background(true)


# Blocks until the save in flight, if any, is on disk and accounted for.
func flush_background_save() -> void:
	if _background_save_follow_up:
		# Preserve any coalesced follow-up as dirty so the caller (lifecycle
		# suspend/quit or blocking save) writes the latest state to disk.
		_background_save_follow_up = false
		save_dirty = true
		if save_dirty_reason.is_empty():
			save_dirty_reason = "background save follow-up"
	if not _background_save_in_flight or _bg_channel == null: return
	_collect_background_save()


func _collect_background_save() -> void:
	if not _background_save_in_flight or _bg_channel == null: return
	_bg_channel.finished.wait()
	_bg_channel.mutex.lock()
	var result: Variant = _bg_channel.result
	_bg_channel.result = {}
	_bg_channel.completed = false
	_bg_channel.mutex.unlock()
	_background_save_in_flight = false
	var outcome := {}
	if typeof(result) == TYPE_DICTIONARY:
		outcome = result as Dictionary
	if not bool(outcome.get("ok", false)):
		save_dirty = true
		if bool(outcome.get("blocked", false)):
			save_dirty_reason = "progress regression blocked"
			host.last_result = "Save protected: progress regression blocked."
			push_warning(
				"Idle Elite blocked a save that would reduce progress at %s" % ProjectSettings.globalize_path(SAVE_PATH)
			)
		else:
			save_dirty_reason = "save file write failed"
			host.last_result = "Save failed."
			push_warning(
				"Idle Elite save failed at %s" % ProjectSettings.globalize_path(SAVE_PATH)
			)
		return
	save_revision = maxi(save_revision, int(outcome.get("revision", save_revision)))
	last_save_unix_time = int(outcome.get("saved_at", last_save_unix_time))
	last_save_monotonic_msec = Time.get_ticks_msec()
	if host._online_runtime()._cloud_save_account_ready():
		host._online_runtime().mark_cloud_save_dirty()
		host._online_runtime().upload_cloud_save()


func _write_save_payload_atomically(payload: Dictionary, refresh_recent_backup := false) -> bool:
	# At a clean pause/exit also keep the last verified commit, even in a
	# short session. Leave autosaves and the hourly/daily tiers throttled.
	var ages := SAVE_BACKUP_MIN_AGE_SECONDS.duplicate()
	if refresh_recent_backup: ages[0] = 0
	if not write_payload_atomically(
		payload,
		SAVE_PATH,
		SAVE_TEMP_PATH,
		SAVE_BACKUP_PATH,
		SAVE_BACKUP_2_PATH,
		SAVE_BACKUP_3_PATH,
		ages
	):
		return false
	last_save_unix_time = int(payload.get("saved_at", host._unix_now()))
	last_save_monotonic_msec = Time.get_ticks_msec()
	# IDBFS lists files before its asynchronous transaction reads them. Deleting
	# the snapshot during the same boot can abort that sync with ENOENT.
	# A later clean boot from the durable primary can retire the snapshot.
	if not _keep_web_recovery_snapshot and FileAccess.file_exists(SAVE_RECOVERY_SNAPSHOT_PATH) and not _remove_file_if_present(SAVE_RECOVERY_SNAPSHOT_PATH):
		append_save_journal_event("recovery_snapshot", {"source": SAVE_RECOVERY_SNAPSHOT_PATH, "result": "cleanup_failed"})
	return true


func _save_payload_can_replace_existing_save(next_payload: Dictionary, identity_transition_capability := {}) -> bool:
	if allow_next_save_progress_regression: return true
	return _payload_can_replace_saves_on_disk(next_payload, _local_save_paths(), host.skill_defs, host.FISHING_ACTION_ID_ALIASES, {
		"identity_transition": identity_transition_capability,
		"identity_repair_source": next_save_vetted_identity_repair_source,
		"identity_repair_payload": next_save_vetted_identity_repair_payload,
		"identity_repair_requires_exact_claim": next_save_vetted_identity_repair_requires_exact_claim,
		"progress_repair_source": next_save_vetted_progress_repair_source,
		"progress_repair_payload": next_save_vetted_progress_repair_payload,
	})


# The guard itself. Everything it reads arrives as an argument, so the background
# save can run it on its worker thread, where no one-shot authority applies.
static func _payload_can_replace_saves_on_disk(next_payload: Dictionary, paths: Array, skill_defs: Array, action_id_aliases: Variant, authority := {}) -> bool:
	var identity_transition_capability: Variant = authority.get("identity_transition", {})
	var identity_repair_source := authority.get("identity_repair_source", {}) as Dictionary
	var identity_repair_payload := authority.get("identity_repair_payload", {}) as Dictionary
	var identity_repair_requires_exact_claim := bool(authority.get("identity_repair_requires_exact_claim", false))
	var progress_repair_source := authority.get("progress_repair_source", {}) as Dictionary
	var progress_repair_payload := authority.get("progress_repair_payload", {}) as Dictionary
	# Read-only from here on: the remembered parse is compared, never changed.
	var existing = best_dictionary_result_from_paths(paths, skill_defs, action_id_aliases, true).get("data", {}) as Dictionary
	var existing_comparison := _canonical_comparison_payload(existing, action_id_aliases)
	var next_comparison := SaveStateNormalizers.payload_with_canonical_action_keys(next_payload, action_id_aliases)
	var existing_reset_generation := SaveStateNormalizers.save_reset_generation(existing)
	var next_reset_generation := SaveStateNormalizers.save_reset_generation(next_payload)
	if next_reset_generation > existing_reset_generation: return true
	if next_reset_generation < existing_reset_generation: return false
	if (
		SaveStateNormalizers.payloads_share_stable_account_boundary(existing_comparison, next_comparison)
		and SaveStateNormalizers.save_repair_generation(next_payload) < SaveStateNormalizers.save_repair_generation(existing)
	):
		return false
	if SaveStateNormalizers.payload_regresses_identity(existing_comparison, next_comparison):
		var exact_identity_transition := _identity_transition_capability_matches(
			existing_comparison,
			next_comparison,
			identity_transition_capability
		)
		var vetted_normalization := (
			not identity_repair_requires_exact_claim
			and SaveStateNormalizers.vetted_identity_repair_is_safe(existing, next_payload)
		)
		var vetted_claim_recovery := (
			identity_repair_requires_exact_claim
			and _identity_repair_matches_expected_claim(next_payload, identity_repair_payload)
			and _vetted_claimed_identity_recovery_is_safe(existing, next_payload, identity_repair_payload)
		)
		var vetted_identity_repair := (
			not identity_repair_source.is_empty()
			and not identity_repair_payload.is_empty()
			and existing == identity_repair_source
			and (vetted_normalization or vetted_claim_recovery)
		)
		if not exact_identity_transition and not vetted_identity_repair: return false
	if not SaveStateNormalizers.payload_regresses_game_progress(existing_comparison, next_comparison, skill_defs):
		return true
	if progress_repair_source.is_empty() or progress_repair_payload.is_empty(): return false
	return not SaveStateNormalizers.payload_regresses_outside_vetted_progress_repair(
		existing,
		next_payload,
		progress_repair_source,
		progress_repair_payload,
		skill_defs
	)


static func _identity_repair_matches_expected_claim(next_payload: Dictionary, expected_payload: Dictionary) -> bool:
	for key in ["leaderboard_display_name", "leaderboard_name_key", "leaderboard_profile_claimed", "leaderboard_name_claim_verified"]:
		if next_payload.get(key, null) != expected_payload.get(key, null): return false
	return true


static func _vetted_claimed_identity_recovery_is_safe(existing_payload: Dictionary, next_payload: Dictionary, expected_payload: Dictionary) -> bool:
	var expected_repair := payload_with_recovered_claimed_identity(existing_payload, expected_payload)
	if expected_repair == existing_payload or not bool(expected_repair.get("leaderboard_auth_recovery_required", false)):
		return false
	if not _identity_repair_matches_expected_claim(next_payload, expected_repair): return false
	# The backup authorizes only the claimed name fields. The selected primary's
	# UID, credentials, provider, and recovery/transfer anchors must still survive.
	return not SaveStateNormalizers.payload_regresses_identity(expected_repair, next_payload)


static func _identity_transition_capability_matches(existing_payload: Dictionary, next_payload: Dictionary, capability: Variant) -> bool:
	if typeof(capability) != TYPE_DICTIONARY: return false
	var source := capability as Dictionary
	var expected_source_uid := LeaderboardProfile.sanitize_player_id(str(source.get("source_uid", "")))
	var expected_target_uid := LeaderboardProfile.sanitize_player_id(str(source.get("target_uid", "")))
	if expected_source_uid.is_empty() or expected_target_uid.is_empty(): return false
	var existing_uid := LeaderboardProfile.sanitize_player_id(str(existing_payload.get("leaderboard_player_id", "")))
	var existing_bound_uid := LeaderboardProfile.sanitize_player_id(str(existing_payload.get("leaderboard_auth_bound_uid", "")))
	var next_uid := LeaderboardProfile.sanitize_player_id(str(next_payload.get("leaderboard_player_id", "")))
	var next_bound_uid := LeaderboardProfile.sanitize_player_id(str(next_payload.get("leaderboard_auth_bound_uid", "")))
	var next_provider := str(next_payload.get("leaderboard_auth_provider", "")).strip_edges()
	return (
		existing_uid == expected_source_uid
		and (existing_bound_uid.is_empty() or existing_bound_uid == expected_source_uid)
		and next_uid == expected_target_uid
		and next_bound_uid == expected_target_uid
		and next_provider == str(source.get("target_provider", "google"))
	)


func _highest_local_save_revision() -> int:
	return _highest_save_revision_in_paths(_local_save_paths())


static func _highest_save_revision_in_paths(paths: Array) -> int:
	var highest := 0
	for path in paths:
		if not FileAccess.file_exists(path): continue
		var result := _load_dictionary_result(path, true)
		if not str(result.get("error", "")).is_empty(): continue
		var data := result.get("data", {}) as Dictionary
		highest = maxi(highest, int(data.get("save_revision", 0)))
	return highest


func _save_payload_regresses_progress(existing_payload: Dictionary, next_payload: Dictionary) -> bool:
	return SaveStateNormalizers.payload_regresses_progress(existing_payload, next_payload, host.skill_defs)


func _save_reset_generation(data: Dictionary) -> int:
	return SaveStateNormalizers.save_reset_generation(data)


func _save_total_skill_xp_evidence(data: Dictionary) -> int:
	return SaveStateNormalizers.total_skill_xp_evidence(data, host.skill_defs)


func _save_for_hidden_web_page() -> void:
	# Mobile browsers may discard a hidden tab without further notice.
	if host.save_restore_complete and not save_writes_blocked:
		host._app_lifecycle_runtime()._save_for_app_suspend()


func _resume_visible_web_page() -> void:
	if not save_writes_blocked:
		host._app_lifecycle_runtime()._resume_from_app_suspend()


func _stop_writes_for_other_web_tab() -> void:
	save_writes_blocked = true
	save_writes_blocked_reason = "another browser tab owns this save"
	host.get_tree().paused = true


func _sync_web_userfs_after_save(payload := {}) -> void:
	if not OS.has_feature("web") or not web_storage_guard.can_write(): return
	# Imports and account switches deliberately replace the active save. Retire
	# the outgoing revision even when the imported save is for the same user.
	if payload.is_empty():
		web_storage_guard.write_checkpoint("")
	else:
		web_storage_guard.write_checkpoint(_web_checkpoint_text(payload))
	JavaScriptBridge.force_fs_sync()


func _running_action_id_for_save() -> String:
	if host.running_skill_id.is_empty() or host.running_action_id.is_empty(): return ""
	var action: Dictionary = host._action_data(host.running_skill_id, host.running_action_id)
	if action.is_empty(): return ""
	return str(action.get("id", ModuleUiRuntime.canonical_action_id(host.running_skill_id, host.running_action_id, host.FISHING_ACTION_ID_ALIASES)))


func _event_running_action_id_for_save() -> String:
	var temporary_events = host._temporary_event_runtime()
	if temporary_events.event_running_skill_id.is_empty() or temporary_events.event_running_action_id.is_empty():
		return ""
	var action: Dictionary = host._action_data(temporary_events.event_running_skill_id, temporary_events.event_running_action_id)
	if action.is_empty() or not host._is_event_action(action): return ""
	return str(action.get("id", temporary_events.event_running_action_id))


func _selected_skill_id_for_save() -> String:
	if SkillState.has_skill_id(host.skill_defs, host.selected_skill_id):
		return host.selected_skill_id
	return _default_skill_id_for_save()


func _running_skill_id_for_save() -> String:
	var action_id := _running_action_id_for_save()
	if action_id.is_empty() or not SkillState.has_skill_id(host.skill_defs, host.running_skill_id):
		return ""
	return host.running_skill_id


func _event_running_skill_id_for_save() -> String:
	var temporary_events = host._temporary_event_runtime()
	var action_id := _event_running_action_id_for_save()
	if action_id.is_empty() or not SkillState.has_skill_id(host.skill_defs, temporary_events.event_running_skill_id):
		return ""
	return temporary_events.event_running_skill_id


func _default_skill_id_for_save() -> String:
	if SkillState.has_skill_id(host.skill_defs, "fight"):
		return "fight"
	if not host.skill_defs.is_empty():
		return str((host.skill_defs[0] as Dictionary).get("id", ""))
	return ""


func _action_progress_for_save() -> float:
	return _normalized_action_progress(host.action_progress)


func _event_action_progress_for_save() -> float:
	return _normalized_action_progress(host._temporary_event_runtime().event_action_progress)


func _normalized_action_progress(value: Variant) -> float:
	return clampf(float(value), 0.0, 0.999)


func _action_key_for_save(key: String) -> String:
	return _canonical_action_key(key)


# Every save and load asks this for each medal. An activity from the game's own
# catalog always gets the same answer, so that answer is remembered. Event
# activities come and go and are looked up every time.
var _canonical_action_key_memo := {}
var _canonical_action_key_memo_catalog_size := -1


func _canonical_action_key(key: String) -> String:
	# Retain retired seasonal progress so removal cannot look like save regression.
	if key in ["thieving:trick-or-treat", "build:" + host.christmas.ACTION_ID]: return key
	var catalog: Dictionary = host.actions_by_key
	if catalog.size() != _canonical_action_key_memo_catalog_size:
		_canonical_action_key_memo.clear()
		_canonical_action_key_memo_catalog_size = catalog.size()
	var remembered: Variant = _canonical_action_key_memo.get(key, null)
	if remembered != null: return remembered
	var separator := key.find(":")
	if separator < 0: return ""
	var skill_id := key.substr(0, separator)
	var action_id := key.substr(separator + 1)
	if skill_id.is_empty() or action_id.is_empty(): return ""
	var action: Dictionary = host._action_data(skill_id, action_id)
	if action.is_empty() or host._passive_modules_runtime().is_passive_action(action):
		return ""
	var canonical: String = host._action_key(skill_id, str(action.get("id", action_id)))
	if catalog.has(host._action_key(skill_id, action_id)):
		_canonical_action_key_memo[key] = canonical
	return canonical


# Pass the real time. Every copy of the game made here, local, cloud or stashed,
# records the time its rewards are paid up to, and judges jail terms by that time.
# Do not pass an adjusted time: the live seconds would be taken off twice.
func _save_payload(now: int) -> Dictionary:
	var unsettled_since := _unsettled_since(now)
	var payload := {
		"save_schema_version": SAVE_SCHEMA_VERSION,
		"save_reset_generation": save_reset_generation,
		"save_repair_generation": save_repair_generation,
		"save_revision": save_revision,
		"skills": SkillState.skills_for_save(host.skill_defs, host.skills),
		"activity_projects": host._project_runtime().for_save(),
		"christmas_2026": host.christmas.for_save(),
		"halloween_2026": host._halloween_runtime().for_save(),
		"mastery": MasteryState.for_save(host.mastery, Callable(self, "_canonical_action_key"), host.MASTERY_MAX_LEVEL),
		"stamina": SkillState.stamina_for_save(host.skill_defs, host.stamina, Callable(SkillState, "host_max_stamina").bind(host)),
		"stamina_bank": SkillState.stamina_bank_for_save(host.skill_defs, host.stamina, host.stamina_bank, Callable(SkillState, "host_max_stamina").bind(host)),
		"honey_stamina_seconds_remaining": clampf(host.honey_stamina_seconds_remaining, 0.0, SkillState.HONEY_STAMINA_SECONDS_PER_CONSUMPTION),
		"production": host._production_runtime().for_save(),
		"rockslide": host._rockslide_runtime().for_save(),
		"groves": host._grove_runtime().for_save(),
		"slingshot_range": host._slingshot_range_runtime().for_save(),
		"scenes": host._scene_runtime().for_save(),
		"blue_guy_health": host._fighting_runtime().blue_guy_health_value(),
		"blue_guy_health_bank": host._fighting_runtime().blue_guy_health_bank_for_save(),
		"mats": host.material_runtime.save_wallet(),
		"wisdom": host.material_runtime.wisdom_by_skill.duplicate(),
		"log_currency": maxi(0, host.material_runtime.legacy_softwood_amount),
		"auto_eat_fish_enabled": not host.fishing_runtime.auto_eat_fish_enabled_by_skill_for_save(host).is_empty(),
		"auto_eat_fish_enabled_by_skill": host.fishing_runtime.auto_eat_fish_enabled_by_skill_for_save(host),
		"passive_modules": host._passive_modules_runtime().for_save(),
		"convergence_modules": host._convergence_runtime()._convergence_modules_for_save(),
		"built_modules": BuildableModules.normalized_for_save(host.built_modules, Callable(host, "_action_data"), Callable(host, "_action_key")),
		"completed_bosses": host._fighting_runtime().completed_bosses_for_save(),
		"arena_gear": host._fighting_runtime().gear.for_save(),
		"temporary_events": host._temporary_event_runtime()._temporary_events_for_save(),
		"thieving_trophies": host.thieving_state.trophies_for_save(),
		"thieving_street": host.thieving_state.street.for_save(),
		"thieving_action_jails": host.thieving_state.action_jails_for_save(unsettled_since, func(skill_id: String, action_id: String) -> String: return ModuleUiRuntime.canonical_action_id(skill_id, action_id, host.FISHING_ACTION_ID_ALIASES), Callable(host, "_action_data")),
		"hub_modules": host._hub_runtime().modules_for_save(),
		"hub_selected_module_id": host._hub_runtime().selected_module_id_for_save(),
		"hub_module_positions": host._hub_surface()._hub_module_positions_for_save(),
		"hub_decor_layout": host._hub_surface()._normalized_hub_decor_layout(host._hub_surface().hub_decor_layout),
		"hub_missions": host._hub_runtime().missions_for_save(),
		"hub_mission_cooldowns": host._hub_runtime().hub_mission_cooldowns.duplicate(),
		"hub_mission_cooldown_until_unix": maxi(0, host._hub_runtime().hub_mission_cooldown_until_unix),
		"fishing_help_seen": fishing_help_seen,
		"hub_tutorial_tip_seen": host._hub_surface().hub_tutorial_tip_seen,
		"manual_activity_unlocks": host._activity_unlock_runtime()._manual_activity_unlocks_for_save(),
		"manual_activity_requirement_unlocks": host._activity_unlock_runtime()._manual_activity_requirement_unlocks_for_save(),
		"berry_prep": host.material_runtime.berry_prep_for_save(Callable(host, "_action_data")),
		"plank_boost_enabled": bool(host.plank_boost_enabled),
		"activity_crit_seen": host.activity_crit_seen,
		"activity_mega_crit_seen": host.activity_mega_crit_seen,
		"achievement_toast_seen_ids": AchievementState.normalized_seen_ids(achievement_toast_seen_ids),
		"ad_bonus_seconds_remaining": clampf(host._ad_bonus_runtime().seconds_remaining, 0.0, float(AdBonus.AD_BONUS_MAX_SECONDS)),
		"shop_rate_prompt_dismissed": host._shop_surface().rate_prompt_dismissed_for_save(),
		"selected_skill_id": _selected_skill_id_for_save(),
		"running_skill_id": _running_skill_id_for_save(),
		"running_action_id": _running_action_id_for_save(),
		"action_progress": _action_progress_for_save(),
		"event_running_skill_id": _event_running_skill_id_for_save(),
		"event_running_action_id": _event_running_action_id_for_save(),
		"event_action_progress": _event_action_progress_for_save(),
		"activity_queue": host._activity_queue_runtime()._activity_queue_for_save(),
		"module_ui_pinned_order": host.module_ui_runtime.pinned_order_for_save(Callable(host._skill_detail_surface(), "_module_ui_key_allows_pin_or_collapse")),
		"module_ui_pin_color_paths": host.module_ui_runtime.pin_color_paths_for_save(ModuleUiRuntime.MODULE_PIN_COLOR_TEXTURES, Callable(host._skill_detail_surface(), "_module_ui_key_allows_pin_or_collapse")),
		"module_ui_collapsed": host.module_ui_runtime.collapsed_for_save(Callable(host._skill_detail_surface(), "_module_ui_key_allows_pin_or_collapse")),
		"module_ui_collapse_save_version": ModuleUiRuntime.COLLAPSE_SAVE_VERSION,
		"module_ui_sort_mode": host.module_ui_runtime.sort_mode_for_save(),
		"module_ui_combo_first": host.module_ui_runtime.combo_first,
		"module_ui_collection_first": host.module_ui_runtime.collection_first,
		"audio_settings_version": host.AudioDirector.AUDIO_SETTINGS_VERSION,
		"music_volume": clampf(host._audio_director().music_volume, 0.0, 1.0),
		"sfx_volume": clampf(host._audio_director().sfx_volume, 0.0, 1.0),
		"music_muted": host._audio_director().music_muted,
		"sfx_muted": host._audio_director().sfx_muted,
		"show_stamina_decimal": host.show_stamina_decimal,
		"offline_progress_cap_notifications_enabled": host.offline_progress_cap_notifications_enabled,
		"dark_mode_enabled": host.dark_mode_enabled,
		"desktop_layout": host.desktop_layout.saved_preferences(),
		"offline_progress_enabled": host.offline_progress_enabled,
		"auto_unlock_lockpads_enabled": host.auto_unlock_lockpads_enabled,
		"nav_symbol_seen_ids": host._navigation_shell()._nav_symbol_seen_ids_for_save(),
		"god_mode_enabled": host.god_mode_enabled and host._test_state_runtime()._god_mode_available(),
		"god_mode_save_tainted": host.god_mode_save_tainted,
		"activity_start_tip_seen": host._onboarding_runtime().activity_start_tip_seen,
		"activity_start_count": maxi(0, host._action_runtime().activity_start_count),
		"activity_completion_count": maxi(0, host._action_runtime().activity_completion_count),
		"guaranteed_success_action_completions": clampi(host._action_runtime().guaranteed_success_action_completions, 0, ActionRuntime.GUARANTEED_SUCCESS_ACTION_COMPLETIONS),
		"onboarding_starter_action_completion_count": maxi(0, host._onboarding_runtime().onboarding_starter_action_completion_count),
		"onboarding_first_module_center_released": host._onboarding_runtime().onboarding_first_module_center_released,
		"onboarding_header_reveal_after_progress": host._onboarding_runtime().onboarding_header_reveal_after_progress,
		"onboarding_swipe_tip_eligible": host._onboarding_runtime().onboarding_swipe_tip_eligible,
		"onboarding_swipe_navigation_unlocked": host._onboarding_runtime().onboarding_swipe_navigation_unlocked,
		"skill_swipe_tip_seen": host._onboarding_runtime().skill_swipe_tip_seen,
		"onboarding_explore_tip_seen": host._onboarding_runtime().onboarding_explore_tip_seen,
		"onboarding_tutorial_complete": host._onboarding_runtime().onboarding_tutorial_complete,
		"tutorial_active": host._onboarding_runtime().tutorial_active,
		"tutorial_step": host._onboarding_runtime().tutorial_step,
		"tutorial_gate_latch_only_until_swipe": false,
		"stamina_gauge_tip_seen": host._onboarding_runtime().stamina_gauge_tip_seen,
		"onboarding_fight_summary_revealed": host._onboarding_runtime().onboarding_fight_summary_revealed,
		"onboarding_fight_auto_run_message_shown": host._onboarding_runtime().onboarding_fight_auto_run_message_shown,
		"onboarding_fight_stamina_revealed": host._onboarding_runtime().onboarding_fight_stamina_revealed,
		"onboarding_fight_action_stats_revealed": host._onboarding_runtime().onboarding_fight_action_stats_revealed,
		"onboarding_medal_tip_shown": host._tutorial_overlay_surface().onboarding_medal_tip_shown,
		"lock_click_tip_seen": host._onboarding_runtime().lock_click_tip_seen,
		"passive_module_tip_seen": host._onboarding_runtime().passive_module_tip_seen,
		"soft_interactions_seen": SaveStateNormalizers.normalized_soft_interactions(host._onboarding_runtime().soft_interactions_seen),
		"silver_opportunity_tip_seen": host._onboarding_runtime().silver_opportunity_tip_seen,
		"silver_opportunity_tip_action_key": _action_key_for_save(host._onboarding_runtime().silver_opportunity_tip_action_key),
		"detail_pull_recent_tip_texts": SaveStateNormalizers.normalized_recent_tip_texts(host._skill_detail_surface().detail_pull_recent_tip_texts, SkillDetailSurface.DETAIL_PULL_TIP_TEXTS),
		"stamina_gauge_pre_tip_hold_seconds": clampf(host.stamina_gauge_pre_tip_hold_seconds, 0.0, host.STAMINA_TIP_DISCOVERY_HOLD_SECONDS),
		"music_start_chance_unlocked": host._audio_director().music_start_chance_unlocked,
		"flow_heat": clampf(host._audio_director().flow_heat, 0.0, 36.0),
		"flow_active_action_seconds": maxf(0.0, host._audio_director().flow_active_action_seconds),
		"leaderboard_last_submitted_score": maxi(0, int(host.leaderboard_state.last_submitted_score)),
		"leaderboard_last_submitted_total_xp": maxi(0, int(host.leaderboard_state.last_submitted_total_xp)),
		"leaderboard_last_submitted_scores_by_category": host.leaderboard_state.last_submitted_scores_for_save(),
		"leaderboard_last_submit_unix": maxi(0, int(host.leaderboard_state.last_submit_unix)),
		"leaderboard_repair_publish_version": clampi(int(host.leaderboard_state.repair_publish_version), 0, LeaderboardState.REPAIR_PUBLISH_VERSION),
		"leaderboard_display_name": LeaderboardProfile.display_name_for_save(host, host.PROFILE_DISPLAY_NAME_MAX_CHARS),
		"leaderboard_name_key": LeaderboardProfile.name_key_for_save(host, host.PROFILE_GUEST_NAME_PREFIX, host.PROFILE_DISPLAY_NAME_MAX_CHARS, host.PROFILE_NAME_KEY_MAX_CHARS),
		"leaderboard_avatar_index": LeaderboardProfile.avatar_index_for_save(host, ProfileChatOverlaySurface.PROFILE_AVATAR_COUNT),
		"leaderboard_profile_claimed": LeaderboardProfile.profile_claimed_for_save(host, host.PROFILE_GUEST_NAME_PREFIX, host.PROFILE_DISPLAY_NAME_MAX_CHARS, host.PROFILE_NAME_KEY_MAX_CHARS),
		"leaderboard_name_claim_verified": LeaderboardProfile.name_claim_verified_for_save(host, host.PROFILE_GUEST_NAME_PREFIX, host.PROFILE_DISPLAY_NAME_MAX_CHARS, host.PROFILE_NAME_KEY_MAX_CHARS),
		"leaderboard_player_id": LeaderboardProfile.player_id_for_save(host),
		"leaderboard_auth_provider": LeaderboardProfile.auth_provider_for_save_host(host),
		"cloud_save_base_revision": host._online_runtime().cloud_save_base_revision,
		"cloud_save_base_signature": host._online_runtime().cloud_save_base_signature,
		"leaderboard_auth_refresh_token": LeaderboardProfile.auth_refresh_token_for_save(host),
		"leaderboard_auth_retry_after_unix": maxi(0, int(host._online_runtime().leaderboard_auth_retry_after_unix)),
		"leaderboard_fetch_retry_unix_by_category": host.leaderboard_state.fetch_retry_unix_by_category_for_save(),
		# Chat rows are not saved; the realtime stream is reopened only while the skills chat strip is visible.
		"last_result": host.last_result,
		"saved_at": unsettled_since
	}
	var online_runtime = host._online_runtime()
	if online_runtime.has_method("auth_identity_metadata_for_save"):
		var auth_identity_metadata = online_runtime.call("auth_identity_metadata_for_save")
		if typeof(auth_identity_metadata) == TYPE_DICTIONARY:
			payload.merge(auth_identity_metadata as Dictionary, true)
	payload.merge(online_runtime.chat_metadata_for_save(now), true)
	payload.merge(host.fishing_runtime.save_payload(
		FishingState.FISHING_NET_HAUL_THRESHOLD,
		FishingState.FISHING_BOAT_HAUL_THRESHOLD,
		Callable(host.fishing_runtime, "tool_is_unlocked"),
		Callable(host.fishing_runtime, "area_metadata_loaded"),
		Callable(host.fishing_runtime, "location_id_valid").bind(FishingState.FISHING_LOCATION_DEFS)
	), true)
	for field in disabled_activity_progress:
		payload[field].merge(disabled_activity_progress[field].duplicate(true))
	# A recovery notice follows only the new local guest created at the loss.
	# Never select some other player's archive by enumerating browser storage.
	if OS.has_feature("web") and _web_recovery_guest(payload):
		if _web_checkpoint_unchecked: payload["web_checkpoint_unchecked"] = true
		if not web_storage_guard.recovery_id().is_empty(): payload["web_recovery_archive_id"] = web_storage_guard.recovery_id()
	return payload


func _autosave_if_needed() -> void:
	if save_dirty or _autosave_has_live_state_changes():
		save_game_in_background(true)


func _autosave_has_live_state_changes() -> bool:
	if not host.startup_initialized: return false
	if not host.running_skill_id.is_empty(): return true
	if not host.thieving_state.action_jails.is_empty(): return true
	if host._ad_bonus_runtime().seconds_remaining > 0.0: return true
	for raw_module_id in HubRuntime.HUB_MODULE_ORDER:
		if host._hub_surface()._hub_module_building(str(raw_module_id)): return true
	for raw_module_id in host.convergence_modules.keys():
		if host._convergence_runtime()._convergence_is_building(str(raw_module_id)):
			return true
	for raw_skill_id in host.skills.keys():
		var skill_id = str(raw_skill_id)
		if SkillState.host_stamina_value(skill_id, host) < float(SkillState.max_stamina(host, skill_id)) - 0.0001:
			return true
	if not host._fighting_runtime().blue_guy_health_full(): return true
	if host.offline_progress_enabled:
		for raw_action in host.actions_by_skill.get("woodcutting", []):
			if typeof(raw_action) != TYPE_DICTIONARY: continue
			var action = raw_action as Dictionary
			if not host._passive_modules_runtime().is_passive_action(action): continue
			var module_id = str(action.get("id", host._passive_modules_runtime().WOODCUTTING_LOG_MODULE_ID))
			if host._passive_modules_runtime().is_passive_module_unlocked(module_id):
				return true
	return false
func _trusted_offline_seconds(saved_at_unix_time: int, now_unix_time: int) -> int:
	if saved_at_unix_time <= 0: return 0
	var wall_elapsed = now_unix_time - saved_at_unix_time
	return 0 if wall_elapsed <= 0 else int(clamp(wall_elapsed, 0, host._hub_surface()._hub_offline_cap_seconds()))
func _apply_offline_progress(saved_at_unix_time: int, until_unix := -1) -> int:
	var now: int = host._unix_now()
	last_save_unix_time = now
	# Anything after until_unix has already been played live.
	if until_unix >= 0: now = mini(now, until_unix)
	var offline = _trusted_offline_seconds(saved_at_unix_time, now)
	if offline <= 0: return 0
	# A Thieving action that was sitting in jail when the game went away picks up
	# where it left off: free when its timer ran out, working from then on.
	var jail_wait: float = host._thieving_surface()._resume_jailed_action_freed_while_away(saved_at_unix_time, now)
	if not host.offline_progress_enabled:
		preload("res://scripts/analytics/analytics_events.gd").once(host, "first_offline_return", {"seconds": offline, "xp": 0, "completions": 0})
		host._ad_bonus_runtime().seconds_remaining = maxf(0.0, host._ad_bonus_runtime().seconds_remaining - float(offline))
		return 0
	var action_seconds := float(offline)
	host._production_runtime().offline_tracking = true
	host._production_runtime().offline_advanced = 0.0
	host._passive_modules_runtime().begin_offline(saved_at_unix_time)
	var waited := 0.0
	if jail_wait > 0.0:
		waited = minf(jail_wait, action_seconds)
		host._action_runtime()._apply_offline_rest(waited)
		action_seconds -= waited
	var sim_start_unix := saved_at_unix_time + int(round(waited))
	var active_result = host._action_runtime()._apply_offline_active_action(action_seconds, sim_start_unix)
	if host.christmas.day > 0 or host.running_action_id == host.christmas.ACTION_ID:
		host.christmas.sync_to_date(host.christmas.today())
		host.christmas.sync_expiry(host)
	# Nothing ran, or the shrine did (it costs no stamina): every skill simply rests.
	if not bool(active_result.get("handled", false)) or bool(active_result.get("convergence", false)):
		host._action_runtime()._apply_offline_rest(action_seconds)
	# Health recovers every frame in live play whatever else is running.
	host._fighting_runtime().apply_blue_guy_health_regen_seconds(float(offline))
	host._action_runtime()._advance_offline_world(maxf(0.0,float(offline)-host._production_runtime().offline_advanced))
	host._production_runtime().offline_tracking = false
	host._passive_modules_runtime().end_offline(now)
	preload("res://scripts/analytics/analytics_events.gd").once(host, "first_offline_return", {"seconds": offline, "xp": int(active_result.get("xp", 0)), "completions": int(active_result.get("completions", 0)), "mastery": float(active_result.get("mastery", 0.0)), "fish": float(active_result.get("fish", 0.0))})
	_set_offline_result_text(float(offline), active_result)
	host._achievement_overlay_surface()._maybe_show_offline_summary(float(offline), active_result)
	return offline
func _set_offline_result_text(offline_seconds: float, active_result: Dictionary) -> void:
	if not bool(active_result.get("handled", false)): return
	var completions := int(active_result.get("completions", 0))
	var action_name := str(active_result.get("action_name", "activity"))
	var arena: Dictionary = active_result.get("arena", {})
	var duration := GameFormatting.duration(offline_seconds).trim_suffix(" 0m")
	if completions <= 0 and arena.is_empty():
		host.last_result = "Away %s: %s waited for stamina." % [duration, action_name]
		return
	var parts := ["Away %s: %s x%s" % [duration, action_name, completions]]
	if not arena.is_empty():
		parts[0] = "Away %s: %s, %s KC, %s %s" % [duration, action_name, GameFormatting.grouped_digits(arena.kills), GameFormatting.grouped_digits(arena.drops), "drop" if arena.drops == 1 else "drops"]
	var xp_total := int(active_result.get("xp", 0))
	var streets := int(active_result.get("streets", 0))
	if streets > 0: parts.append("%s %s stolen" % [GameFormatting.grouped_digits(streets), "street" if streets == 1 else "streets"])
	if not str(active_result.get("scene", "")).is_empty(): parts.append(str(active_result.scene))
	if xp_total > 0:
		parts.append("+%s XP" % xp_total)
	var mastery_total := float(active_result.get("mastery", 0.0))
	if mastery_total > 0.0:
		parts.append("+%s mastery" % GameFormatting.significant_digits(mastery_total))
	var fish_total := float(active_result.get("fish", 0.0))
	if fish_total > 0.0:
		parts.append("+%s food" % GameFormatting.compact_number(maxf(0.0, fish_total), 3))
	var logs_spent := int(active_result.get("logs_spent", 0))
	if logs_spent > 0:
		parts.append("%s Softwood spent" % logs_spent)
	if bool(active_result.get("convergence", false)):
		parts.append("all-skill shrine XP")
	else:
		parts.append("offline XP and mastery at %s%%" % int(round(ActionRuntime.OFFLINE_XP_MULT * 100.0)))
	host.last_result = ", ".join(parts) + "."
func load_game() -> void:
	web_storage_guard.clear_recovery_notice()
	_web_checkpoint_unchecked = false
	web_storage_guard.setup(_save_for_hidden_web_page, _stop_writes_for_other_web_tab, _resume_visible_web_page)
	host.loaded_save_this_boot = false
	host.save_restore_complete = false
	save_writes_blocked = false
	save_writes_blocked_reason = ""
	cancel_next_identity_transition_save()
	_clear_vetted_save_repair_capabilities()
	pending_save_restore_data = {}
	pending_save_has_achievement_toast_seen_ids = false
	var account_store = load("res://scripts/save_state/account_save_store.gd")
	if not web_storage_guard.can_write() or not account_store.recover(get_script()):
		save_writes_blocked = true
		save_writes_blocked_reason = "Account switch recovery required"
		return
	var boot_save = _boot_save_dictionary()
	var boot_error := str(boot_save.get("error", ""))
	if not boot_error.is_empty():
		save_writes_blocked = true
		save_writes_blocked_reason = boot_error
		host.last_result = "Save recovery required. Existing save files were preserved."
		push_warning("Idle Elite blocked save writes: %s" % boot_error)
		return
	var save_data = boot_save.get("data", {}) as Dictionary
	if OS.has_feature("web"):
		var raw_checkpoint := web_storage_guard.read_checkpoint()
		var parsed := _parse_save_text(raw_checkpoint) if not raw_checkpoint.is_empty() else {}
		var checkpoint := {} if boot_save.has("identity_repair_source") else _matching_web_checkpoint(
			parsed, save_data, host.skill_defs, host.FISHING_ACTION_ID_ALIASES,
			bool(ProjectSettings.get_setting("application/config/itch_browser", false))
			and not bool(ProjectSettings.get_setting("application/config/web_accounts", false))
		)
		if not checkpoint.is_empty():
			save_data = checkpoint
			boot_save["recovered"] = true
			append_save_journal_event("load_selected", {
				"source": "browser_checkpoint", "result": "recovered", "revision": save_data["save_revision"]
			})
		elif str(parsed.get("error", "")) in ["future_schema", "unsupported_envelope"]:
			if not _secure_unmatched_web_checkpoint(parsed): return
		elif save_data.is_empty() and not raw_checkpoint.is_empty() and not OS.is_userfs_persistent():
			web_storage_guard.preserve_checkpoint()
		elif save_data.is_empty() or (save_data.get("web_checkpoint_unchecked", false) == true and _web_recovery_guest(save_data)):
			if not _secure_unmatched_web_checkpoint(parsed): return
		if save_data.has("web_recovery_archive_id") and _web_recovery_guest(save_data):
			_show_web_recovery_notice(web_storage_guard.pending_recovery(str(save_data.web_recovery_archive_id)))
	if save_data.is_empty():
		_start_new_save_file()
		return
	var repair_source_payload := save_data.duplicate(true)
	var boot_identity_repair_source := boot_save.get("identity_repair_source", {}) as Dictionary
	var boot_identity_repair_payload := boot_save.get("identity_repair_payload", {}) as Dictionary
	var identity_needed_repair := SaveStateNormalizers.payload_has_recoverable_identity_inconsistency(save_data)
	var recovered_save = bool(boot_save.get("recovered", false))
	var loaded_schema_version := int(save_data.get("save_schema_version", 0))
	var migrated_save := _migrate_save_to_current_schema(save_data)
	if migrated_save.is_empty():
		append_save_journal_event("migration", {"result": "failed", "migration_from": loaded_schema_version, "migration_to": SAVE_SCHEMA_VERSION})
		save_writes_blocked = true
		save_writes_blocked_reason = "save migration failed"
		host.last_result = "Save recovery required. Existing save files were preserved."
		return
	save_data = migrated_save
	append_save_journal_event("migration", {
		"result": "unchanged" if loaded_schema_version == SAVE_SCHEMA_VERSION else "ok",
		"migration_from": loaded_schema_version,
		"migration_to": SAVE_SCHEMA_VERSION,
		"revision": int(save_data.get("save_revision", 0)),
	})
	var save_needed_repair = _repair_save_for_regular_play(save_data)
	var save_repair_reduces_progress := save_needed_repair and SaveStateNormalizers.payload_regresses_game_progress(repair_source_payload, save_data, host.skill_defs)
	var repair_has_stable_account_boundary := not SaveStateNormalizers.stable_account_uid(repair_source_payload).is_empty()
	if not boot_identity_repair_source.is_empty() and not boot_identity_repair_payload.is_empty():
		_allow_next_vetted_identity_repair_save(boot_identity_repair_source, boot_identity_repair_payload, true)
	elif identity_needed_repair:
		_allow_next_vetted_identity_repair_save(repair_source_payload, save_data)
	if save_repair_reduces_progress:
		_allow_next_vetted_progress_repair_save(repair_source_payload, save_data)
	save_repaired_this_boot = recovered_save or save_needed_repair or identity_needed_repair or loaded_schema_version < SAVE_SCHEMA_VERSION
	_load_game_core(save_data)
	if repair_has_stable_account_boundary and (save_repair_reduces_progress or identity_needed_repair):
		save_repair_generation = SaveStateNormalizers.save_repair_generation(save_data) + 1
	pending_save_has_achievement_toast_seen_ids = save_data.has("achievement_toast_seen_ids")
	pending_save_restore_data = save_data
	host.loaded_save_this_boot = true
	_restore_boot_render_save_fields(save_data)
	if not host.running_skill_id.is_empty() and host.skills.has(host.running_skill_id) and not host._action_data(host.running_skill_id, host.running_action_id).is_empty():
		host.selected_skill_id = host.running_skill_id
func _clear_pending_save_restore_work() -> void:
	pending_save_restore_data = {}
	pending_save_has_achievement_toast_seen_ids = false
	pending_post_load_saved_at = -1
	pending_post_load_until_unix = -1
	boot_post_load_simulation_scheduled = false
	save_repaired_this_boot = false
	_clear_vetted_save_repair_capabilities()


func _load_game_secondary_restore() -> void:
	if pending_save_restore_data.is_empty(): return
	var restored_save := pending_save_restore_data
	# Restore account identity before any subsystem that can initiate an online
	# request. Keep the pending payload until every restore step has completed so a
	# runtime error cannot turn a partial restore into a saveable state.
	host.leaderboard_state.restore_submission_metadata_from_save(restored_save)
	LeaderboardProfile.restore_profile_metadata_from_save(host, restored_save, host.PROFILE_GUEST_NAME_PREFIX, host.PROFILE_DISPLAY_NAME_MAX_CHARS, host.PROFILE_NAME_KEY_MAX_CHARS, ProfileChatOverlaySurface.PROFILE_AVATAR_COUNT)
	LeaderboardProfile.restore_auth_metadata_from_save(host, restored_save)
	var online_runtime = host._online_runtime()
	if online_runtime.has_method("restore_auth_identity_metadata_from_save"):
		online_runtime.call("restore_auth_identity_metadata_from_save", restored_save)
	achievement_toast_seen_ids = AchievementState.normalized_seen_ids(restored_save.get("achievement_toast_seen_ids", {}))
	if not pending_save_has_achievement_toast_seen_ids:
		AchievementState.mark_completed_seen_ids(AchievementState.milestones(host, false), achievement_toast_seen_ids, ["activity-crit", "activity-mega-crit"])
	pending_save_has_achievement_toast_seen_ids = false
	_restore_thieving_trophies_from_save(restored_save)
	_restore_activity_crit_metadata_from_save(restored_save)
	if not _save_needs_fishing_restore(restored_save):
		host._restore_fishing_state_from_save(restored_save)
	host._passive_modules_runtime().restore_from_save(restored_save, true)
	if host.convergence_modules.is_empty():
		host._convergence_runtime()._restore_convergence_modules_from_save(restored_save)
	host._hub_runtime().restore_modules(restored_save.get("hub_modules", {}))
	host._hub_runtime().restore_selected_module_id(restored_save)
	var pre_migration_layout := int(restored_save.get("save_schema_version", 0)) < SAVE_SCHEMA_VERSION
	host._hub_surface()._restore_hub_module_positions(restored_save.get("hub_module_positions", {}), pre_migration_layout)
	host._hub_surface()._restore_hub_decor_layout(restored_save.get("hub_decor_layout", []), pre_migration_layout)
	host._hub_runtime().restore_missions(restored_save.get("hub_missions", []))
	host._hub_runtime().restore_mission_cooldown(restored_save)
	_restore_boot_visible_tip_flags_from_save(restored_save)
	host.plank_boost_enabled = SaveStateNormalizers.bool_value(restored_save, "plank_boost_enabled")
	host._ad_bonus_runtime().restore_seconds_from_save(restored_save)
	host._action_runtime().activity_start_count = SaveStateNormalizers.nonnegative_int(restored_save, "activity_start_count")
	host._action_runtime().activity_completion_count = SaveStateNormalizers.nonnegative_int(restored_save, "activity_completion_count")
	host._action_runtime().guaranteed_success_action_completions = SaveStateNormalizers.clamped_int(restored_save, "guaranteed_success_action_completions", 0, ActionRuntime.GUARANTEED_SUCCESS_ACTION_COMPLETIONS, host._action_runtime().activity_completion_count)
	_restore_onboarding_progression_from_save(restored_save)
	_restore_tip_metadata_from_save(restored_save)
	host.stamina_gauge_pre_tip_hold_seconds = SaveStateNormalizers.clamped_float(restored_save, "stamina_gauge_pre_tip_hold_seconds", 0.0, host.STAMINA_TIP_DISCOVERY_HOLD_SECONDS)
	host._audio_director().restore_music_flow_state(restored_save)
	host.leaderboard_state.restore_fetch_metadata_from_save(restored_save)
	online_runtime.restore_chat_metadata_from_save(restored_save)
	_apply_legacy_clock_guard_leaderboard_forgiveness(restored_save)
	host._navigation_shell()._refresh_shop_nav_unlock_state()
	pending_save_restore_data = {}
	pending_save_has_achievement_toast_seen_ids = false
	host.save_restore_complete = true
	if save_repaired_this_boot:
		save_repaired_this_boot = false
		host.last_result = "Save repaired. Progress will save normally."
		save_game()


func _schedule_boot_post_load_simulation() -> void:
	if boot_post_load_simulation_scheduled or pending_post_load_saved_at < 0: return
	boot_post_load_simulation_scheduled = true
	call_deferred("_apply_boot_post_load_simulation_after_cards")


func _save_needs_fishing_restore(data: Dictionary) -> bool:
	var selected := str(data.get("selected_skill_id", host.selected_skill_id))
	var running := str(data.get("running_skill_id", ""))
	return selected == "fishing" or running == "fishing" or _save_references_fishing_areas(data)


# Fishing area pins, collapsed modules and queue entries are checked against the
# fishing tools (the Space area needs the mirror) as they are restored.
func _save_references_fishing_areas(data: Dictionary) -> bool:
	for save_key in ["module_ui_pinned_order", "module_ui_collapsed", "activity_queue"]:
		var value: Variant = data.get(save_key, [])
		var keys: Array = []
		if typeof(value) == TYPE_DICTIONARY:
			keys = (value as Dictionary).keys()
		elif typeof(value) == TYPE_ARRAY:
			keys = value as Array
		for raw_key in keys:
			if ModuleUiRuntime.normalize(raw_key).begins_with(ModuleUiRuntime.PREFIX_FISHING_AREA):
				return true
	return false


func _legacy_clock_guard_was_saved(data: Dictionary) -> bool:
	return bool(data.get("offline_clock_guard_tainted", false)) or int(data.get("offline_clock_guard_last_rejected_unix", 0)) > 0


func _apply_legacy_clock_guard_leaderboard_forgiveness(data: Dictionary) -> void:
	if not _legacy_clock_guard_was_saved(data): return
	host.leaderboard_state.last_submitted_score = 0
	host.leaderboard_state.last_submitted_total_xp = 0
	host.leaderboard_state.last_submitted_scores_by_category.clear()
	host.leaderboard_state.last_submit_unix = 0
	var leaderboard_state = host.leaderboard_state
	leaderboard_state.fetch_retry_unix_by_category.clear()
	host._online_runtime().leaderboard_auth_retry_after_unix = 0
	host._online_runtime().clear_chat_clock_guard_metadata()
	var old_result := str(host.last_result)
	if old_result.to_lower().find("clock") >= 0:
		host.last_result = ""
	leaderboard_state.status_message = ""
	_mark_save_dirty("legacy clock guard forgiven")


func _apply_boot_post_load_simulation_after_cards() -> void:
	var wait_started_msec := Time.get_ticks_msec()
	while (
		host.is_inside_tree()
		and pending_post_load_saved_at >= 0
		and (host.boot_detail_render_in_progress or host.boot_detail_scroll_locked or not host.boot_detail_render_queue.is_empty())
	):
		if Time.get_ticks_msec() - wait_started_msec >= 5000: break
		await host.get_tree().process_frame
	if not host.is_inside_tree(): return
	# Suspended before the launch absence was played: resuming settles both at once.
	if pending_post_load_saved_at >= 0 and host._app_lifecycle_runtime().suspended_at_unix >= 0: return
	boot_post_load_simulation_scheduled = false
	_apply_post_load_simulation()


# The app was suspended, or stalled, from away_from_unix with the launch absence
# still unplayed. Both are played as one absence ending now, so they share one
# limit and one summary, and the live seconds between them are not paid again.
func _settle_launch_absence_after_suspend(away_from_unix: int) -> void:
	if pending_post_load_saved_at < 0: return
	pending_post_load_saved_at = _unsettled_since(away_from_unix)
	pending_post_load_until_unix = -1
	_apply_post_load_simulation()


# Call before anything replaces, stops or completes the running activity. The
# launch absence belongs to the activity that was saved, so it is played first.
# Returns true if it was played now, so callers can re-read the running activity.
# The pending time is cleared before the simulation starts, so nested calls and
# the deferred boot callback do nothing.
func settle_launch_absence() -> bool:
	if pending_post_load_saved_at < 0: return false
	# Input can arrive between revealing the game and scheduling the callback.
	if not boot_post_load_simulation_scheduled and pending_post_load_until_unix < 0: return false
	if not host.startup_initialized or not host.save_restore_complete: return false
	# Resuming settles the launch absence and the suspension together.
	if host._app_lifecycle_runtime().suspended_at_unix >= 0: return false
	_apply_post_load_simulation()
	return true


func _apply_post_load_simulation() -> void:
	if pending_post_load_saved_at < 0: return
	var saved_at := pending_post_load_saved_at
	var until_unix := pending_post_load_until_unix
	pending_post_load_saved_at = -1
	pending_post_load_until_unix = -1
	boot_post_load_simulation_scheduled = false
	var offline_seconds := _apply_offline_progress(saved_at, until_unix)
	if host.running_action_id == host.christmas.ACTION_ID and not host.christmas.available(host.christmas.today()):
		host._action_runtime().clear_running_action()
	host.christmas.sync_expiry(host)
	var now: int = host._unix_now()
	host._passive_modules_runtime().sync_passive_module_unlocks(now)
	if host.offline_progress_enabled:
		host._passive_modules_runtime().apply_passive_module_production(now)
		host._passive_modules_runtime().apply_firepit_fuel(now)
	else:
		host._passive_modules_runtime().reset_passive_module_timestamps(now)
	host.last_passive_process_unix = now
	host.thieving_state.ensure_all_trophy_state()
	host._hub_runtime().sync_trophy_level_from_thieving()
	host._hub_surface()._validate_hub_module_positions()
	host._hub_runtime().sync_missions()
	if not host._audio_director().music_start_chance_unlocked and host._audio_director()._saved_music_groove_floor() >= host._audio_director().MUSIC_BASE_ACTION_THRESHOLD:
		host._audio_director().music_start_chance_unlocked = true
	host._audio_director()._maybe_start_music_cycle_on_launch()
	SkillState.invalidate_stat_caches(host)
	host._update_ui(0.0, true)
	# Cold start must commit elapsed boost time even when offline XP is disabled.
	if offline_seconds > 0 or (saved_at > 0 and now > saved_at):
		host.save_game()


func _boot_save_dictionary() -> Dictionary:
	_boot_candidate_read_count = 0
	var any_save_file_exists := false
	var local_save_candidates: Array[Dictionary] = []
	var recovery_candidates: Array[Dictionary] = []
	var primary_present := false
	var primary_data := {}
	var primary_error := ""
	for path in _local_save_paths():
		if not FileAccess.file_exists(path): continue
		any_save_file_exists = true
		_boot_candidate_read_count += 1
		var result := _load_dictionary_result(path, true)
		var error := str(result.get("error", ""))
		var data := result.get("data", {}) as Dictionary
		append_save_journal_event("load_candidate", {
			"source": path,
			"result": "ok" if error.is_empty() else error,
			"schema": int(result.get("schema_version", 0)),
			"revision": int(data.get("save_revision", 0)),
		})
		if error in ["future_schema", "unsupported_envelope"]:
			return {"data": {}, "error": "a newer app version is required"}
		if path == SAVE_PATH:
			primary_present = true
			primary_error = error
			if error.is_empty():
				primary_data = data
		if not error.is_empty():
			quarantine_invalid_save(path)
		elif not data.is_empty():
			var candidate_entry := {"path": path, "data": data, "raw": str(result.get("raw", ""))}
			local_save_candidates.append(candidate_entry)
			if path != SAVE_PATH:
				recovery_candidates.append(candidate_entry)
	# Reuse the already-validated candidates in exact recovery precedence order
	# instead of re-reading every file from disk.
	var recovery_result := best_dictionary_result_from_candidates(
		recovery_candidates,
		host.skill_defs,
		host.FISHING_ACTION_ID_ALIASES
	)
	var recovery_data := recovery_result.get("data", {}) as Dictionary
	var recovery_path := str(recovery_result.get("path", ""))
	var selected_data := {}
	var selected_path := ""
	var selected_recovered := false
	if primary_present:
		if should_replace_best_save(primary_data, recovery_data, host.skill_defs, host.FISHING_ACTION_ID_ALIASES):
			selected_data = recovery_data
			selected_path = recovery_path
			selected_recovered = true
		if not primary_data.is_empty():
			if selected_data.is_empty():
				selected_data = primary_data
				selected_path = SAVE_PATH
	if selected_data.is_empty() and not recovery_data.is_empty():
		selected_data = recovery_data
		selected_path = recovery_path
		selected_recovered = true
	if not selected_data.is_empty():
		# Duplicate only the winning candidate so cached shared parses stay immutable.
		selected_data = selected_data.duplicate(true)

	# A valid but brand-new/current blank save must not hide a progressed save from
	# the former desktop project directory during an in-place application update.
	var legacy_save = _legacy_desktop_save_for_recovery(selected_data)
	if not legacy_save.is_empty():
		var legacy_identity_repair_source := legacy_save.duplicate(true)
		var legacy_identity_recovery := _recover_claimed_identity_from_local_candidates(legacy_save, local_save_candidates)
		legacy_save = legacy_identity_recovery.get("data", legacy_save) as Dictionary
		var legacy_identity_recovered := bool(legacy_identity_recovery.get("recovered", false))
		if not _preserve_payload_as_recovery_snapshot(legacy_save):
			return {"data": {}, "error": "the legacy recovery save could not be snapshotted"}
		if FileAccess.file_exists(SAVE_PATH):
			var legacy_primary_result := load_dictionary_result(SAVE_PATH)
			if not str(legacy_primary_result.get("error", "")).is_empty():
				if not quarantine_invalid_save(SAVE_PATH) or not _remove_file_if_present(SAVE_PATH):
					return {"data": {}, "error": "the invalid primary save could not be isolated"}
		append_save_journal_event("load_selected", {"source": "legacy_desktop", "result": "recovered", "schema": int(legacy_save.get("save_schema_version", 0)), "revision": int(legacy_save.get("save_revision", 0))})
		var legacy_boot_result := {"data": legacy_save, "recovered": true}
		if legacy_identity_recovered:
			legacy_boot_result["identity_repair_source"] = legacy_identity_repair_source
			legacy_boot_result["identity_repair_payload"] = legacy_save.duplicate(true)
		return legacy_boot_result
	if not selected_data.is_empty():
		var selected_identity_repair_source := selected_data.duplicate(true)
		var identity_recovery := _recover_claimed_identity_from_local_candidates(selected_data, local_save_candidates)
		selected_data = identity_recovery.get("data", selected_data) as Dictionary
		var identity_recovered := bool(identity_recovery.get("recovered", false))
		if identity_recovered:
			append_save_journal_event("identity_recovery", {
				"source": str(identity_recovery.get("source", "")),
				"result": "grafted",
				"revision": int(selected_data.get("save_revision", 0)),
			})
		if selected_recovered:
			if not _preserve_recovery_candidate(selected_path):
				return {"data": {}, "error": "the recovery save could not be snapshotted"}
			_keep_web_recovery_snapshot = OS.has_feature("web")
			if not primary_error.is_empty():
				if not quarantine_invalid_save(SAVE_PATH):
					return {"data": {}, "error": "the primary save could not be quarantined"}
				if not _remove_file_if_present(SAVE_PATH):
					return {"data": {}, "error": "the quarantined primary save could not be isolated"}
		append_save_journal_event("load_selected", {
			"source": selected_path,
			"result": "identity_recovered" if identity_recovered else ("recovered" if selected_recovered else "primary"),
			"schema": int(selected_data.get("save_schema_version", 0)),
			"revision": int(selected_data.get("save_revision", 0)),
		})
		var boot_result := {"data": selected_data, "recovered": selected_recovered or identity_recovered}
		if identity_recovered:
			boot_result["identity_repair_source"] = selected_identity_repair_source
			boot_result["identity_repair_payload"] = selected_data.duplicate(true)
		return boot_result
	if any_save_file_exists:
		return {"data": {}, "error": "all local save copies are unreadable or incomplete"}
	return {"data": {}, "recovered": false}


func _recover_claimed_identity_from_local_candidates(selected_data: Dictionary, candidates: Array[Dictionary]) -> Dictionary:
	for candidate_entry in candidates:
		var candidate_data := candidate_entry.get("data", {}) as Dictionary
		var repaired := payload_with_recovered_claimed_identity(selected_data, candidate_data)
		if repaired != selected_data:
			return {
				"data": repaired,
				"recovered": true,
				"source": str(candidate_entry.get("path", "")),
			}
	return {"data": selected_data, "recovered": false, "source": ""}


func _start_new_save_file() -> void:
	if _any_local_save_file_exists():
		save_writes_blocked = true
		save_writes_blocked_reason = "existing save files require recovery"
		host.last_result = "Save recovery required. Existing save files were preserved."
		return
	save_reset_generation = 0
	save_repair_generation = 0
	save_revision = 0
	host.selected_skill_id = host.TUTORIAL_STARTER_SKILL_ID
	host.current_screen = "skill"
	host._onboarding_runtime().prepare_tutorial_state()
	var now: int = host._unix_now()
	var payload := _save_payload(now)
	payload["save_revision"] = 1
	append_save_journal_event("save_requested", {"trigger": "new_install", "revision": 1, "schema": SAVE_SCHEMA_VERSION})
	if not _write_save_payload_atomically(payload):
		save_writes_blocked = true
		save_writes_blocked_reason = "initial save write failed"
		host.last_result = "Save failed. Existing recovery files were preserved."
		return
	save_revision = 1
	save_dirty = false
	save_dirty_reason = ""
	_sync_web_userfs_after_save(payload)
	host.save_restore_complete = true


func _recovery_save_result() -> Dictionary:
	return best_dictionary_result_from_paths(
		[SAVE_TEMP_PATH, SAVE_BACKUP_PATH, SAVE_BACKUP_2_PATH, SAVE_BACKUP_3_PATH, SAVE_RECOVERY_SNAPSHOT_PATH],
		host.skill_defs,
		host.FISHING_ACTION_ID_ALIASES
	)


func _preserve_recovery_candidate(source_path: String) -> bool:
	if source_path.is_empty(): return false
	if source_path == SAVE_RECOVERY_SNAPSHOT_PATH:
		return str(load_dictionary_result(source_path).get("error", "")).is_empty()
	var preserved := copy_valid_save(source_path, SAVE_RECOVERY_SNAPSHOT_PATH, SAVE_RECOVERY_SNAPSHOT_PATH + ".staging")
	append_save_journal_event("recovery_snapshot", {"source": source_path, "result": "preserved" if preserved else "failed"})
	return preserved


func _preserve_payload_as_recovery_snapshot(payload: Dictionary) -> bool:
	var encoded := encoded_payload(payload)
	var staging_path := SAVE_RECOVERY_SNAPSHOT_PATH + ".staging"
	if not write_text(staging_path, encoded): return false
	var result := load_dictionary_result(staging_path)
	if not str(result.get("error", "")).is_empty() or str(result.get("raw", "")) != encoded:
		return false
	var preserved := _replace_with_staged_file(staging_path, SAVE_RECOVERY_SNAPSHOT_PATH)
	append_save_journal_event("recovery_snapshot", {"source": "legacy_desktop", "result": "preserved" if preserved else "failed"})
	return preserved


func _local_save_paths() -> Array:
	return [SAVE_PATH, SAVE_TEMP_PATH, SAVE_BACKUP_PATH, SAVE_BACKUP_2_PATH, SAVE_BACKUP_3_PATH, SAVE_RECOVERY_SNAPSHOT_PATH]


func _any_local_save_file_exists() -> bool:
	for path in _local_save_paths():
		if FileAccess.file_exists(path): return true
	return false


func boot_storage_failure_blocks_restore() -> bool:
	return save_writes_blocked


func boot_recovery_blocks_reveal() -> bool:
	return save_writes_blocked or not bool(host.save_restore_complete)


func boot_recovery_status_text() -> String:
	# The browser dialog already shows the reason and recovery actions.
	if save_writes_blocked_reason == WEB_CHECKPOINT_BLOCK_REASON: return ""
	if _any_local_save_file_exists(): return SAVE_RECOVERY_BLOCK_MESSAGE
	return SAVE_STORAGE_BLOCK_MESSAGE


const SAVE_IMPORT_STAGING_PATH := "user://idle_elite_import.staging.json"


func export_save_result() -> Dictionary:
	last_export_save_error = ""
	# Downloads may happen between autosaves. Commit live state safely first when
	# writes are active; a protected/read-only profile exports its best verified copy
	# across primary, backup, temp, and recovery candidates without writing.
	var can_commit: bool = (
		not save_writes_blocked
		and not WebStorageGuard.writes_disabled
		and host.save_restore_complete
		and OS.get_environment("IDLE_ELITE_DISABLE_SAVE_WRITES") != "1"
	)
	if can_commit:
		if not save_game(true):
			last_export_save_error = "Could not save before export."
			return {"text": "", "error": last_export_save_error, "source": ""}
		var primary_result := _load_dictionary_result(SAVE_PATH, true)
		if str(primary_result.get("error", "")).is_empty() and not str(primary_result.get("raw", "")).is_empty():
			return {"text": str(primary_result.get("raw", "")), "error": "", "source": SAVE_PATH}
		last_export_save_error = "Verified save could not be read."
		return {"text": "", "error": last_export_save_error, "source": ""}
	var best := best_dictionary_result_from_paths(
		_local_save_paths(),
		host.skill_defs,
		host.FISHING_ACTION_ID_ALIASES,
		true
	)
	var best_raw := str(best.get("raw", ""))
	if not best_raw.is_empty():
		return {"text": best_raw, "error": "", "source": str(best.get("path", ""))}
	last_export_save_error = "No verified save backup found."
	return {"text": "", "error": last_export_save_error, "source": ""}


func export_save_text() -> String:
	return str(export_save_result().get("text", ""))


func _restore_archived_save_files(archive_dir: String, moved_files: Array) -> bool:
	if archive_dir.is_empty(): return true
	var restored_all := true
	for index in range(moved_files.size() - 1, -1, -1):
		var file_name := str(moved_files[index])
		var archived := ProjectSettings.globalize_path("%s/%s" % [archive_dir, file_name])
		var target := ProjectSettings.globalize_path("user://%s" % file_name)
		if FileAccess.file_exists("%s/%s" % [archive_dir, file_name]):
			if DirAccess.rename_absolute(archived, target) != OK:
				restored_all = false
	if restored_all:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(archive_dir))
	return restored_all


func _archive_local_saves_with_rollback() -> Dictionary:
	var base_dir := "user://save-archive-%s" % int(Time.get_unix_time_from_system())
	var archive_dir := base_dir
	var suffix := 1
	while DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(archive_dir)):
		archive_dir = "%s-%d" % [base_dir, suffix]
		suffix += 1
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(archive_dir)) != OK:
		return {"ok": false, "archive_dir": "", "moved_files": [], "rollback_failed": false}
	var user_dir := DirAccess.open("user://")
	if user_dir == null:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(archive_dir))
		return {"ok": false, "archive_dir": "", "moved_files": [], "rollback_failed": false}
	var moved_files: Array[String] = []
	for file_name in user_dir.get_files():
		if not str(file_name).begins_with("idle_elite_save."): continue
		var source := ProjectSettings.globalize_path("user://%s" % file_name)
		var destination := ProjectSettings.globalize_path("%s/%s" % [archive_dir, file_name])
		if DirAccess.rename_absolute(source, destination) != OK:
			append_save_journal_event("fresh_start_archive", {"source": str(file_name), "result": "failed"})
			var rolled_back := _restore_archived_save_files(archive_dir, moved_files)
			return {"ok": false, "archive_dir": archive_dir, "moved_files": moved_files, "rollback_failed": not rolled_back}
		moved_files.append(str(file_name))
	if _any_local_save_file_exists():
		append_save_journal_event("fresh_start_archive", {"source": archive_dir, "result": "incomplete"})
		var rolled_back := _restore_archived_save_files(archive_dir, moved_files)
		return {"ok": false, "archive_dir": archive_dir, "moved_files": moved_files, "rollback_failed": not rolled_back}
	append_save_journal_event("fresh_start_archive", {"source": archive_dir, "result": "ok" if not moved_files.is_empty() else "empty"})
	return {"ok": true, "archive_dir": archive_dir, "moved_files": moved_files, "rollback_failed": false}


func _install_imported_save_staging() -> bool:
	if not _replace_with_staged_file(SAVE_IMPORT_STAGING_PATH, SAVE_PATH):
		return false
	var installed := load_dictionary_result(SAVE_PATH)
	return str(installed.get("error", "")).is_empty() and not (installed.get("data", {}) as Dictionary).is_empty()


func _stop_outgoing_online_activity_for_reload() -> void:
	if host.online_runtime == null or not is_instance_valid(host.online_runtime): return
	for child in host.online_runtime.get_children():
		if child is HTTPRequest:
			(child as HTTPRequest).cancel_request()
	host.online_runtime.set_process(false)


# Replaces the current save with an exported file the player chose. The current
# files are archived first, so an import can always be undone by support.
func import_save_text(text: String) -> String:
	if save_writes_blocked or not web_storage_guard.can_write() or not host.save_restore_complete:
		return "Save is protected."
	flush_background_save()
	if not write_text(SAVE_IMPORT_STAGING_PATH, text):
		return "Could not read that save file."
	var result := load_dictionary_result(SAVE_IMPORT_STAGING_PATH)
	var error := str(result.get("error", ""))
	if error == "future_schema":
		_remove_file_if_present(SAVE_IMPORT_STAGING_PATH)
		return "That save is from a newer version of Idle Elite."
	if not error.is_empty():
		_remove_file_if_present(SAVE_IMPORT_STAGING_PATH)
		return "That file is not a valid Idle Elite save."
	var archive := _archive_local_saves_with_rollback()
	if not bool(archive.get("ok", false)):
		_remove_file_if_present(SAVE_IMPORT_STAGING_PATH)
		if bool(archive.get("rollback_failed", false)):
			save_writes_blocked = true
			save_writes_blocked_reason = "Save archive recovery required"
		return "Could not archive the current save."
	if not _install_imported_save_staging():
		_remove_file_if_present(SAVE_PATH)
		_remove_file_if_present(SAVE_IMPORT_STAGING_PATH)
		var rolled_back := _restore_archived_save_files(
			str(archive.get("archive_dir", "")),
			archive.get("moved_files", []) as Array
		)
		if not rolled_back:
			save_writes_blocked = true
			save_writes_blocked_reason = "Import rollback failed; recovery required"
		append_save_journal_event("import", {"result": "rollback_ok" if rolled_back else "rollback_failed"})
		return "Could not install the imported save."
	# Only the replacement scene may save after a successful import. The
	# outgoing scene calls its lifecycle save synchronously during reload.
	save_writes_blocked = true
	save_writes_blocked_reason = "reloading imported save"
	_stop_outgoing_online_activity_for_reload()
	append_save_journal_event("import", {"result": "ok", "revision": int((result.get("data", {}) as Dictionary).get("save_revision", 0))})
	_sync_web_userfs_after_save()
	if host.get_tree().reload_current_scene() != OK:
		return "Reopen the game to load the imported save."
	return ""


func boot_recovery_can_start_fresh() -> bool:
	# A save from a newer app version is intact; the fix is updating, not a reset.
	return save_writes_blocked and _any_local_save_file_exists() and save_writes_blocked_reason != "a newer app version is required"


func support_save_export_text() -> String:
	var lines := ["Idle Elite save export", "reason: %s" % save_writes_blocked_reason]
	for path in _local_save_paths() + [SAVE_JOURNAL_PATH]:
		if not FileAccess.file_exists(path): continue
		lines.append("== %s ==" % str(path).get_file())
		lines.append(read_text(path))
	return "
".join(lines)


# Moves every local save file into a timestamped archive folder so a blocked boot
# can start a new game without destroying anything support might still recover.
func archive_local_saves_for_fresh_start() -> bool:
	if not web_storage_guard.can_write() or not bool(_archive_local_saves_with_rollback().get("ok", false)): return false
	web_storage_guard.write_checkpoint("")
	return true


static func _migrate_save_to_current_schema(data: Dictionary) -> Dictionary:
	var migrated := data.duplicate(true)
	var schema_version := int(migrated.get("save_schema_version", 0))
	if schema_version < 0 or schema_version > SAVE_SCHEMA_VERSION: return {}
	while schema_version < SAVE_SCHEMA_VERSION:
		match schema_version:
			0:
				# Pre-versioned flat saves already use the v1 field layout.
				schema_version = 1
			1:
				# v2 adds storage metadata only; gameplay and profile values remain
				# byte-for-byte equivalent after JSON decoding.
				if not migrated.has("save_revision"):
					migrated["save_revision"] = 0
				schema_version = 2
			_:
				return {}
		migrated["save_schema_version"] = schema_version
	if SaveStateNormalizers.payload_has_recoverable_identity_inconsistency(migrated):
		migrated["leaderboard_auth_recovery_required"] = true
		if str(migrated.get("leaderboard_auth_recovery_reason", "")).strip_edges().is_empty():
			migrated["leaderboard_auth_recovery_reason"] = "Saved online identity needs recovery."
	return migrated


func _legacy_desktop_save_for_recovery(current_data: Dictionary) -> Dictionary:
	for path in _legacy_desktop_save_paths():
		if not FileAccess.file_exists(path): continue
		var legacy_data = load_dictionary(path)
		if _save_should_use_legacy_desktop_recovery(current_data, legacy_data):
			return _prepare_legacy_desktop_save_for_recovery(legacy_data)
	return {}


func _legacy_desktop_save_paths() -> Array:
	if OS.has_feature("web"): return []
	var user_dir = ProjectSettings.globalize_path("user://")
	while user_dir.ends_with("/") or user_dir.ends_with("\\"):
		user_dir = user_dir.substr(0, user_dir.length() - 1)
	if user_dir.is_empty(): return []
	var app_userdata_dir = user_dir.get_base_dir()
	if app_userdata_dir.is_empty() or app_userdata_dir == user_dir: return []
	return [
		app_userdata_dir.path_join("Idle Elite").path_join("idle_elite_save.json"),
		app_userdata_dir.path_join("Idle Slop").path_join("idle_elite_save.json"),
	]


func _save_should_use_legacy_desktop_recovery(current_data: Dictionary, legacy_data: Dictionary) -> bool:
	if legacy_data.is_empty() or not SaveStateNormalizers.has_known_skill_progress(legacy_data, host.skill_defs):
		return false
	# A deliberate reset remains authoritative even while the new game has no XP.
	# Otherwise legacy recovery can resurrect pre-reset progress which the save
	# guard then correctly refuses to write over the newer reset on disk.
	if SaveStateNormalizers.save_reset_generation(legacy_data) < SaveStateNormalizers.save_reset_generation(current_data):
		return false
	if SaveStateNormalizers.has_known_skill_progress(current_data, host.skill_defs):
		return false
	var current_uid := SaveStateNormalizers.stable_account_uid(current_data)
	var legacy_uid := SaveStateNormalizers.stable_account_uid(legacy_data)
	# An established blank account may be new gameplay, but it is still an account
	# boundary. Only import a legacy candidate into it when the UID proves ownership.
	if not current_uid.is_empty() and legacy_uid != current_uid: return false
	return true


func _prepare_legacy_desktop_save_for_recovery(data: Dictionary) -> Dictionary:
	var prepared = data.duplicate(true)
	_normalize_legacy_desktop_skill_levels(prepared)
	return prepared


func _normalize_legacy_desktop_skill_levels(data: Dictionary) -> void:
	var loaded_skills = data.get("skills", {})
	if typeof(loaded_skills) != TYPE_DICTIONARY: return
	var source = loaded_skills as Dictionary
	for raw_def in host.skill_defs:
		var skill_def = raw_def as Dictionary
		var skill_id = str(skill_def.get("id", ""))
		if skill_id.is_empty() or not source.has(skill_id): continue
		var skill_state = source.get(skill_id, {})
		if typeof(skill_state) != TYPE_DICTIONARY: continue
		var state = skill_state as Dictionary
		var saved_level = clampi(int(state.get("level", 1)), 1, host.GOD_MODE_TARGET_LEVEL)
		var saved_xp = state.get("xp", null)
		if typeof(saved_xp) not in [TYPE_INT, TYPE_FLOAT] or float(saved_xp) < 0.0:
			state["xp"] = SkillState.xp_for_level(saved_level)
		else:
			# XP is the authoritative accumulated-progress value. Replacing a valid
			# legacy value with the floor for its cached level loses within-level XP.
			state["xp"] = maxi(0, int(saved_xp))
		state["level"] = saved_level
		source[skill_id] = state
	data["skills"] = source


func _repair_save_for_regular_play(data: Dictionary) -> bool:
	var repaired = _repair_onboarding_progress_mismatch(data)
	var test_save := bool(data.get("god_mode_save_tainted", false)) or bool(data.get("god_mode_enabled", false))
	if test_save and host._test_state_runtime()._god_mode_available(): return repaired
	if test_save:
		data["god_mode_enabled"] = false
		data["god_mode_save_tainted"] = false
		repaired = true
	if str(data.get(TRUSTED_DESTRUCTIVE_REPAIR_KEY, "")) != TRUSTED_DESTRUCTIVE_REPAIR_MARKER:
		return repaired
	# Destructive historical heuristics are support-authorized only. Requirement
	# thresholds, XP curves, and offline progression have all changed over time, so
	# none of these shapes proves corruption in an ordinary player save.
	data.erase(TRUSTED_DESTRUCTIVE_REPAIR_KEY)
	repaired = true
	if _repair_manual_activity_unlock_corruption(data):
		repaired = true
	if _repair_impossible_thieving_trophies(data):
		repaired = true
	if _save_has_unmarked_maxed_skills(data):
		_repair_maxed_skill_progression(data)
		data.erase("manual_activity_unlocks")
		data.erase("manual_activity_requirement_unlocks")
	return repaired

func _repair_impossible_thieving_trophies(data: Dictionary) -> bool:
	var loaded_trophies = data.get("thieving_trophies", {})
	if typeof(loaded_trophies) != TYPE_DICTIONARY: return false
	var trophies = loaded_trophies as Dictionary
	var thieving_level = _saved_skill_level_for_repair(data, "thieving")
	var repaired = false
	for raw_heist in host.thieving_state.HEIST_DEFS:
		if typeof(raw_heist) != TYPE_DICTIONARY: continue
		var heist = raw_heist as Dictionary
		var heist_id = str(heist.get("id", ""))
		if heist_id.is_empty() or not trophies.has(heist_id): continue
		var raw_state = trophies.get(heist_id, {})
		var stolen = false
		if typeof(raw_state) == TYPE_DICTIONARY:
			stolen = bool((raw_state as Dictionary).get("stolen", false))
		elif typeof(raw_state) == TYPE_BOOL:
			stolen = bool(raw_state)
		if not stolen or thieving_level >= int(heist.get("unlock", 1)): continue
		if typeof(raw_state) == TYPE_DICTIONARY:
			var state = (raw_state as Dictionary).duplicate(true)
			state["stolen"] = false
			state["cooldown_until_unix"] = 0
			trophies[heist_id] = state
		else:
			trophies[heist_id] = {"stolen": false, "cooldown_until_unix": 0}
		repaired = true
	if repaired:
		data["thieving_trophies"] = trophies
	return repaired

func _saved_skill_level_for_repair(data: Dictionary, skill_id: String) -> int:
	var loaded_skills = data.get("skills", {})
	if typeof(loaded_skills) != TYPE_DICTIONARY: return 1
	var skill_state = (loaded_skills as Dictionary).get(skill_id, {})
	if typeof(skill_state) != TYPE_DICTIONARY: return 1
	var state = skill_state as Dictionary
	if state.has("xp"):
		return SkillState.skill_level_for_xp(maxi(0, int(state.get("xp", 0))))
	return clampi(int(state.get("level", 1)), 1, host.GOD_MODE_TARGET_LEVEL)

func _repair_onboarding_progress_mismatch(data: Dictionary) -> bool:
	if bool(data.get("onboarding_tutorial_complete", false)): return false
	if not SaveStateNormalizers.has_progress_beyond_onboarding(data, host.skill_defs, host.TUTORIAL_STARTER_SKILL_ID):
		return false
	SaveStateNormalizers.mark_onboarding_complete(data)
	return true

func _repair_manual_activity_unlock_corruption(data: Dictionary) -> bool:
	var raw_manual = data.get("manual_activity_unlocks", {})
	if typeof(raw_manual) != TYPE_DICTIONARY: return false
	var manual = raw_manual as Dictionary
	if manual.is_empty(): return false
	var valid = {}
	var impossible_count = 0
	var manual_count = 0
	for raw_key in manual.keys():
		if manual.get(raw_key, false) != true: continue
		var key = host._activity_unlock_runtime()._canonical_manual_activity_unlock_key(str(raw_key))
		if key.is_empty(): continue
		manual_count += 1
		var action_ref = _action_ref_from_key(key)
		if action_ref.is_empty():
			valid[key] = true
			continue
		var skill_id = str(action_ref.get("skill_id", ""))
		var action = action_ref.get("action", {}) as Dictionary
		if _save_action_requirements_met(data, skill_id, action):
			valid[key] = true
		else:
			impossible_count += 1
	if manual_count <= 0: return false
	var bulk_corruption = manual_count >= 50 and impossible_count >= maxi(12, int(float(manual_count) * 0.45))
	if bulk_corruption:
		data["manual_activity_unlocks"] = {}
		return true
	if impossible_count <= 0: return false
	data["manual_activity_unlocks"] = valid
	return true

func _action_ref_from_key(key: String) -> Dictionary:
	var parts = key.split(":", false, 2)
	if parts.size() < 2: return {}
	var skill_id = str(parts[0])
	var action_id = str(parts[1])
	if skill_id.is_empty() or action_id.is_empty(): return {}
	for raw_action in host.actions_by_skill.get(skill_id, []):
		if typeof(raw_action) != TYPE_DICTIONARY: continue
		var action = raw_action as Dictionary
		if str(action.get("id", "")) == action_id:
			return {"skill_id": skill_id, "action": action}
	return {}


func _save_action_requirements_met(data: Dictionary, skill_id: String, action: Dictionary) -> bool:
	if action.is_empty(): return false
	for raw_requirement in host._activity_unlock_runtime()._action_unlock_requirements(skill_id, action):
		if typeof(raw_requirement) != TYPE_DICTIONARY: return false
		var requirement = raw_requirement as Dictionary
		var requirement_skill = str(requirement.get("skill", skill_id))
		if _save_skill_level(data, requirement_skill) < int(requirement.get("level", 1)):
			return false
	return true


func _save_skill_level(data: Dictionary, skill_id: String) -> int:
	var loaded_skills = data.get("skills", {})
	if typeof(loaded_skills) != TYPE_DICTIONARY: return 1
	var skill_state = (loaded_skills as Dictionary).get(skill_id, {})
	if typeof(skill_state) != TYPE_DICTIONARY: return 1
	var state = skill_state as Dictionary
	var xp = maxi(0, int(state.get("xp", 0)))
	return maxi(1, maxi(int(state.get("level", 1)), SkillState.skill_level_for_xp(xp)))


func _repair_maxed_skill_progression(data: Dictionary) -> void:
	var loaded_skills = data.get("skills", {})
	if typeof(loaded_skills) != TYPE_DICTIONARY: return
	var source = loaded_skills as Dictionary
	var target_xp = SkillState.xp_for_level(host.GOD_MODE_TARGET_LEVEL)
	for raw_def in host.skill_defs:
		if typeof(raw_def) != TYPE_DICTIONARY: continue
		var skill_def = raw_def as Dictionary
		var skill_id = str(skill_def.get("id", ""))
		if skill_id.is_empty() or not source.has(skill_id): continue
		var skill_state = source.get(skill_id, {})
		if typeof(skill_state) != TYPE_DICTIONARY: continue
		var state = skill_state as Dictionary
		var xp = maxi(0, int(state.get("xp", 0)))
		var level = maxi(int(state.get("level", 0)), SkillState.skill_level_for_xp(xp))
		if level < host.GOD_MODE_TARGET_LEVEL and xp < target_xp: continue
		var repaired_xp = _estimated_repaired_skill_xp(data, skill_id)
		state["xp"] = repaired_xp
		state["level"] = SkillState.skill_level_for_xp(repaired_xp)
		source[skill_id] = state
	data["skills"] = source


func _estimated_repaired_skill_xp(data: Dictionary, skill_id: String) -> int:
	var evidence_xp = 0
	var mastery_data = data.get("mastery", {})
	if typeof(mastery_data) == TYPE_DICTIONARY:
		var mastery_source = mastery_data as Dictionary
		for raw_key in mastery_source.keys():
			var key = str(raw_key)
			if not key.begins_with("%s:" % skill_id): continue
			var entry = mastery_source.get(raw_key, {})
			if typeof(entry) != TYPE_DICTIONARY: continue
			var mastery_entry = entry as Dictionary
			if int(mastery_entry.get("level", 0)) >= host.MASTERY_MAX_LEVEL: continue
			evidence_xp += maxi(0, int(mastery_entry.get("xp", 0)))
	if skill_id == host.TUTORIAL_STARTER_SKILL_ID:
		evidence_xp = maxi(evidence_xp, _save_activity_completion_evidence(data))
	return clampi(evidence_xp, 0, SkillState.xp_for_level(20))


func _save_has_unmarked_maxed_skills(data: Dictionary) -> bool:
	var loaded_skills = data.get("skills", {})
	if typeof(loaded_skills) != TYPE_DICTIONARY: return false
	var source = loaded_skills as Dictionary
	var target_xp = SkillState.xp_for_level(host.GOD_MODE_TARGET_LEVEL)
	var known_skill_count = 0
	var maxed_skill_count = 0
	var exact_god_mode_xp_count = 0
	for raw_def in host.skill_defs:
		var skill_def = raw_def as Dictionary
		var skill_id = str(skill_def.get("id", ""))
		if skill_id.is_empty() or not source.has(skill_id): continue
		var skill_state = source.get(skill_id, {})
		if typeof(skill_state) != TYPE_DICTIONARY: continue
		var state = skill_state as Dictionary
		var xp = maxi(0, int(state.get("xp", 0)))
		var level = maxi(int(state.get("level", 0)), SkillState.skill_level_for_xp(xp))
		known_skill_count += 1
		if level >= host.GOD_MODE_TARGET_LEVEL or xp >= target_xp:
			maxed_skill_count += 1
		if xp == target_xp:
			exact_god_mode_xp_count += 1
	if known_skill_count < 3 or maxed_skill_count < known_skill_count: return false
	if exact_god_mode_xp_count >= known_skill_count: return true
	return _save_activity_completion_evidence(data) < host.UNMARKED_MAXED_SAVE_COMPLETION_LIMIT


func _save_activity_completion_evidence(data: Dictionary) -> int:
	return maxi(maxi(0, int(data.get("activity_completion_count", 0))), maxi(0, int(data.get("onboarding_starter_action_completion_count", 0))))


func _restore_thieving_trophies_from_save(data: Dictionary) -> void:
	host.thieving_state.street.restore(data.get("thieving_street", {}))
	host.thieving_state.restore_trophies(data.get("thieving_trophies", {}), true)


func _restore_activity_crit_metadata_from_save(data: Dictionary) -> void:
	host.activity_crit_seen = bool(data.get("activity_crit_seen", false))
	host.activity_mega_crit_seen = bool(data.get("activity_mega_crit_seen", false))
	if host.activity_mega_crit_seen:
		host.activity_crit_seen = true
	# Crit chance reads the cached achievement bonuses, and these two flags are
	# what earns that bonus.
	SkillState.invalidate_stat_caches(host)


func _restore_boot_visible_tip_flags_from_save(data: Dictionary) -> void:
	host._onboarding_runtime().activity_start_tip_seen = bool(data.get("activity_start_tip_seen", false))
	fishing_help_seen = data.get("fishing_help_seen", false) == true
	host._hub_surface().hub_tutorial_tip_seen = bool(data.get("hub_tutorial_tip_seen", false))


func _restore_boot_render_save_fields(data: Dictionary) -> void:
	_restore_thieving_trophies_from_save(data)
	_restore_boot_visible_tip_flags_from_save(data)
	_restore_opening(data)
	_restore_tip_metadata_from_save(data)


func _restore_tip_metadata_from_save(data: Dictionary) -> void:
	var tip_metadata := SaveStateNormalizers.restored_tip_metadata(data, SkillDetailSurface.DETAIL_PULL_TIP_TEXTS, Callable(self, "_action_key_for_save"))
	host._onboarding_runtime().lock_click_tip_seen = bool(tip_metadata.get("lock_click_tip_seen", false))
	host._onboarding_runtime().passive_module_tip_seen = bool(tip_metadata.get("passive_module_tip_seen", false))
	host._onboarding_runtime().soft_interactions_seen = tip_metadata.get("soft_interactions_seen", {}).duplicate()
	host._onboarding_runtime().silver_opportunity_tip_seen = bool(tip_metadata.get("silver_opportunity_tip_seen", false))
	host._onboarding_runtime().silver_opportunity_tip_action_key = str(tip_metadata.get("silver_opportunity_tip_action_key", ""))
	host._skill_detail_surface().detail_pull_recent_tip_texts = tip_metadata.get("detail_pull_recent_tip_texts", []) as Array


func _restore_opening(data: Dictionary) -> void:
	var intro = host._onboarding_runtime()
	if SaveStateNormalizers.should_resume_opening(data, host.skill_defs):
		intro.prepare_tutorial_state()
		host.selected_skill_id = host.TUTORIAL_STARTER_SKILL_ID
		host.current_screen = "skill"
	else:
		intro.reset_progress(true)


func _restore_onboarding_progression_from_save(data: Dictionary) -> void:
	_restore_opening(data)
	var intro = host._onboarding_runtime()
	var starter: Dictionary = host.skills.get(host.TUTORIAL_STARTER_SKILL_ID, {})
	var count := maxi(0, int(data.get("onboarding_starter_action_completion_count", 0)))
	intro.onboarding_first_module_center_released = bool(data.get(
		"onboarding_first_module_center_released",
		count > 0 or int(starter.get("xp", 0)) >= host._activity_unlock_runtime().LOCKED_ACTIVITY_PREVIEW_XP_THRESHOLD
	))
	# A skip reveals controls too. Only backfill from a saved legacy message.
	if not data.has("onboarding_starter_action_completion_count") and data.get("onboarding_fight_auto_run_message_shown", false) == true:
		count = maxi(count, 1)
	intro.onboarding_starter_action_completion_count = count
	host._tutorial_overlay_surface().restore_onboarding_tip_flags(data)


# Preserve earned credit for disabled catalog entries on disk only. Never
# re-enable retired actions, resume old recipes or transfer credit across saves.
func _remember_disabled_activity_progress(data: Dictionary) -> void:
	disabled_activity_progress.clear()
	var disabled: Dictionary = host.activity_data_catalog.disabled_action_keys
	for field in ["manual_activity_unlocks", "manual_activity_requirement_unlocks", "mastery", "built_modules"]:
		var source: Variant = data.get(field, {})
		if not source is Dictionary: continue
		var saved := {}
		for key in source:
			if not key is String: continue
			var action_key: String = key
			if field == "manual_activity_requirement_unlocks":
				var parts := action_key.split(":")
				if parts.size() != 4 or not host.skills.has(parts[2]) or not parts[3].is_valid_int(): continue
				action_key = parts[0] + ":" + parts[1]
			if not disabled.has(action_key): continue
			if field == "mastery":
				var entry: Variant = source[key]
				if not entry is Dictionary: continue
				saved[key] = {"xp": entry.get("xp", 0), "level": entry.get("level", 0)}
			elif source[key] == true:
				saved[key] = true
		if not saved.is_empty(): disabled_activity_progress[field] = saved


func _load_game_core(data: Dictionary) -> void:
	_remember_disabled_activity_progress(data)
	host._online_runtime().cloud_save_base_revision = maxi(0, int(data.get("cloud_save_base_revision", 0)))
	host._online_runtime().cloud_save_base_signature = str(data.get("cloud_save_base_signature", ""))
	save_reset_generation = _save_reset_generation(data)
	save_repair_generation = SaveStateNormalizers.save_repair_generation(data)
	save_revision = maxi(0, int(data.get("save_revision", 0)))
	host.selected_skill_id = str(data.get("selected_skill_id", host.selected_skill_id))
	host.running_skill_id = str(data.get("running_skill_id", ""))
	host.running_action_id = ModuleUiRuntime.canonical_action_id(host.running_skill_id, str(data.get("running_action_id", "")), host.FISHING_ACTION_ID_ALIASES)
	host.action_progress = _normalized_action_progress(data.get("action_progress", 0.0))
	var temporary_events = host._temporary_event_runtime()
	temporary_events.event_running_skill_id = str(data.get("event_running_skill_id", ""))
	temporary_events.event_running_action_id = ModuleUiRuntime.canonical_action_id(temporary_events.event_running_skill_id, str(data.get("event_running_action_id", "")), host.FISHING_ACTION_ID_ALIASES)
	temporary_events.event_action_progress = _normalized_action_progress(data.get("event_action_progress", 0.0))
	var loaded_skills = data.get("skills", {})
	if typeof(loaded_skills) == TYPE_DICTIONARY:
		for skill_id in loaded_skills.keys():
			if host.skills.has(skill_id) and typeof(loaded_skills[skill_id]) == TYPE_DICTIONARY:
				host.skills[skill_id]["xp"] = maxi(0, int(loaded_skills[skill_id].get("xp", 0)))
	# Events, pins, collapsed modules and the queue are filtered by "is this
	# activity unlocked" as they are restored. Restore everything that check reads
	# first: levels, unlock flags, built modules and mastery (the legacy project
	# grant reads both), Wisdom, bosses, projects and trophies.
	for skill_id in host.skills.keys():
		SkillState.recalculate_level(host, str(skill_id), false)
	var has_manual_activity_unlocks = data.has("manual_activity_unlocks")
	host._activity_unlock_runtime()._restore_manual_activity_unlocks(data.get("manual_activity_unlocks", {}))
	host._activity_unlock_runtime()._restore_manual_activity_requirement_unlocks(data.get("manual_activity_requirement_unlocks", {}))
	host.built_modules = BuildableModules.restored_from_save(data.get("built_modules", {}), Callable(host, "_action_data"), Callable(host, "_action_key"))
	host.mastery = MasteryState.restored_from_save(data.get("mastery", {}), Callable(self, "_canonical_action_key"), host.MASTERY_MAX_LEVEL)
	host.material_runtime.legacy_softwood_amount = maxi(0, int(data.get("log_currency", host.material_runtime.legacy_softwood_amount)))
	host.material_runtime.restore_wallet(data)
	host._production_runtime().restore(data.get("production", {}))
	host._rockslide_runtime().restore(data.get("rockslide", {}))
	host._grove_runtime().restore(data.get("groves", {}))
	host._slingshot_range_runtime().restore(data.get("slingshot_range", {}))
	host._scene_runtime().restore(data.get("scenes", {}))
	host._fighting_runtime().restore_completed_bosses_from_save(data.get("completed_bosses", {}))
	host._fighting_runtime().gear.restore(data.get("arena_gear", {}))
	host._project_runtime().restore(data)
	host.christmas.restore(data.get("christmas_2026", {}))
	host._halloween_runtime().restore(data.get("halloween_2026", {}))
	_restore_thieving_trophies_from_save(data)
	if not has_manual_activity_unlocks:
		host._activity_unlock_runtime().sync_legacy_manual_activity_unlocks_from_levels()
	else:
		# A module this save has never heard of must not become a lock behind its player.
		if not data.has("thieving_street"): host._activity_unlock_runtime().unlock_street_for_existing_players()
		if not data.has("scenes"): host._activity_unlock_runtime().unlock_scenes_for_existing_players()
	host._temporary_event_runtime()._restore_temporary_events_from_save(data.get("temporary_events", {}))
	var restored_running_action = host._action_data(host.running_skill_id, host.running_action_id)
	if restored_running_action.is_empty() and host.running_skill_id == "build" and host.running_action_id == host.christmas.ACTION_ID:
		restored_running_action = host.christmas.offline_workshop(int(data.get("saved_at", 0)))
	if restored_running_action.is_empty() and (not host.running_skill_id.is_empty() or not host.running_action_id.is_empty()):
		host._action_runtime().clear_running_action()
	elif BuildableModules.is_buildable(restored_running_action) and not BuildableModules.is_built(host.built_modules, host.running_skill_id, restored_running_action, Callable(host, "_action_key")):
		host._action_runtime().clear_running_action()
	if not restored_running_action.is_empty() and host._is_event_action(restored_running_action):
		if temporary_events.event_running_skill_id.is_empty():
			temporary_events.event_running_skill_id = host.running_skill_id
			temporary_events.event_running_action_id = host.running_action_id
			temporary_events.event_action_progress = host.action_progress
		host._action_runtime().clear_running_action()
	if not temporary_events.event_running_skill_id.is_empty():
		temporary_events.event_running_action_id = str(host._action_data(temporary_events.event_running_skill_id, temporary_events.event_running_action_id).get("id", temporary_events.event_running_action_id))
		if temporary_events.event_running_action_id.is_empty() or not host._is_event_action(host._action_data(temporary_events.event_running_skill_id, temporary_events.event_running_action_id)):
			temporary_events.event_running_skill_id = ""
			temporary_events.event_running_action_id = ""
			temporary_events.event_action_progress = 0.0
	host.thieving_state.restore_action_jails(data.get("thieving_action_jails", {}), host._unix_now(), func(skill_id: String, action_id: String) -> String: return ModuleUiRuntime.canonical_action_id(skill_id, action_id, host.FISHING_ACTION_ID_ALIASES), Callable(host, "_action_data"))
	if host.running_skill_id == "thieving" and host._thieving_surface()._thieving_action_is_jailed(host.running_action_id):
		host._action_runtime().clear_running_action()
	var loaded_stamina = data.get("stamina", {})
	if typeof(loaded_stamina) == TYPE_DICTIONARY:
		for skill_id in loaded_stamina.keys():
			if host.stamina.has(skill_id):
				host.stamina[skill_id] = clampf(float(loaded_stamina[skill_id]), 0.0, float(SkillState.max_stamina(host, str(skill_id))) + 15.0)
	var loaded_bank = data.get("stamina_bank", {})
	if typeof(loaded_bank) == TYPE_DICTIONARY:
		for skill_id in loaded_bank.keys():
			if host.stamina_bank.has(skill_id):
				host.stamina_bank[skill_id] = float(loaded_bank[skill_id])
				SkillState.host_sync_stamina_bank(str(skill_id), host)
	host.honey_stamina_seconds_remaining = clampf(float(data.get("honey_stamina_seconds_remaining", 0.0)), 0.0, SkillState.HONEY_STAMINA_SECONDS_PER_CONSUMPTION)
	host._fighting_runtime().restore_blue_guy_health_from_save(data)
	if _save_needs_fishing_restore(data):
		host._restore_fishing_state_from_save(data)
	host.offline_progress_enabled = bool(data.get("offline_progress_enabled", true))
	host.auto_unlock_lockpads_enabled = bool(data.get("auto_unlock_lockpads_enabled", true))
	host._navigation_shell()._restore_nav_symbol_seen_ids(data.get("nav_symbol_seen_ids", {}))
	if host.module_ui_runtime.restore_from_save(
		data,
		ModuleUiRuntime.MODULE_PIN_COLOR_TEXTURES,
		ModuleUiRuntime.MODULE_PIN_ICON_TEXTURE,
		Callable(host._skill_detail_surface(), "_module_ui_key_allows_pin_or_collapse")
	):
		host._mark_save_dirty("module collapse migration")
	host._activity_queue_runtime()._restore_activity_queue_from_save(data)
	host.material_runtime.restore_berry_prep(data.get("berry_prep", {}), Callable(host, "_action_data"), Callable(host, "_action_key"))
	host._shop_surface().restore_rate_prompt_from_save(data)
	host.god_mode_enabled = bool(data.get("god_mode_enabled", false)) and host._test_state_runtime()._god_mode_available()
	host.god_mode_save_tainted = bool(data.get("god_mode_save_tainted", false))
	host._action_runtime().guaranteed_success_action_completions = SaveStateNormalizers.clamped_int(data, "guaranteed_success_action_completions", 0, ActionRuntime.GUARANTEED_SUCCESS_ACTION_COMPLETIONS, data.get("activity_completion_count", 0))
	host._audio_director().apply_settings_from_save(data)
	host._audio_director().music_muted = bool(data.get("music_muted", false))
	host._audio_director().sfx_muted = bool(data.get("sfx_muted", false))
	host.show_stamina_decimal = bool(data.get("show_stamina_decimal", false))
	host.offline_progress_cap_notifications_enabled = bool(data.get("offline_progress_cap_notifications_enabled", data.get("notifications_enabled", false)))
	host.dark_mode_enabled = bool(data.get("dark_mode_enabled", false))
	host.desktop_layout.restore_preferences(data.get("desktop_layout", {}))
	host.last_result = str(data.get("last_result", host.last_result))
	host._audio_director()._apply_audio_bus_volumes()
	host._settings_surface().apply_dark_mode_visual()
	pending_post_load_saved_at = int(data.get("saved_at", host._unix_now()))
	pending_post_load_until_unix = -1
	last_save_unix_time = pending_post_load_saved_at
	last_save_monotonic_msec = -1
	host._passive_modules_runtime().restore_from_save(data)
	if host.selected_skill_id == "build" or host.running_skill_id == "build":
		host._convergence_runtime()._restore_convergence_modules_from_save(data)
	# The unlock-flag trust verdict is cached. Recompute it from the fully restored
	# state rather than from whatever the first check during this load saw.
	host._activity_unlock_runtime()._invalidate_manual_activity_unlock_trust()
