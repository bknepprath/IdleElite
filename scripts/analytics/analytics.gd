extends Node

const Config = preload("res://scripts/analytics/analytics_config.gd")
const STATE_PATH := "user://analytics-milestones.json"
const MAX_PENDING := 128
var sdk: Object
var enabled := false
var pending: Array = []
var milestones := {}
var session_started_msec := 0
var sample_elapsed := 0.0
var slow_samples := 0
var total_samples := 0
var last_screen := "unknown"
var last_action := "unknown"
var session_active := false
var initial_skills_recorded := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if OS.is_debug_build() or Config.GA_GAME_KEY.strip_edges().is_empty() or Config.GA_SECRET_KEY.strip_edges().is_empty():
		return
	if not Engine.has_singleton("GameAnalytics"):
		return
	sdk = Engine.get_singleton("GameAnalytics")
	if sdk == null or not sdk.has_method("init") or not sdk.has_method("addDesignEvent"):
		return
	_load_milestones()
	if sdk.has_method("configureBuild"):
		sdk.call("configureBuild", str(ProjectSettings.get_setting("application/config/version", "unknown")))
	sdk.call("init", Config.GA_GAME_KEY, Config.GA_SECRET_KEY)
	enabled = true
	start_session()
	once("first_open", {"platform": OS.get_name(), "version": str(ProjectSettings.get_setting("application/config/version", "unknown"))})

func event(name: String, fields: Dictionary = {}) -> void:
	if not enabled or name.is_empty() or pending.size() >= MAX_PENDING:
		return
	pending.append({"name": name, "fields": fields.duplicate(true)})

func once(name: String, fields: Dictionary = {}) -> void:
	if not enabled or milestones.has(name) or pending.size() >= MAX_PENDING:
		return
	milestones[name] = true
	event(name, fields)
	call_deferred("_save_milestones")

func skill_level(skill_id: String, level: int) -> void:
	for threshold in [1, 5, 10]:
		if level >= threshold:
			once("skill_%s_%s" % [skill_id, threshold], {"skill": skill_id, "level": threshold})

func start_session() -> void:
	if not enabled or session_active:
		return
	session_active = true
	session_started_msec = Time.get_ticks_msec()
	slow_samples = 0
	total_samples = 0
	event("session_start")

func end_session() -> void:
	if not enabled or not session_active:
		return
	session_active = false
	_capture_context()
	event("session_end", {"seconds": int((Time.get_ticks_msec() - session_started_msec) / 1000), "slow_samples": slow_samples, "samples": total_samples, "screen": last_screen, "action": last_action})
	_flush()

func _process(delta: float) -> void:
	if not enabled:
		return
	if session_active:
		sample_elapsed += delta
		if sample_elapsed >= 5.0:
			sample_elapsed = 0.0
			_capture_context()
			var scene = get_tree().current_scene
			if not initial_skills_recorded and is_instance_valid(scene) and scene.has_method("_performance_runtime") and scene.startup_initialized:
				initial_skills_recorded = true
				for skill_id in scene.skills:
					var state = scene.skills[skill_id]
					if typeof(state) == TYPE_DICTIONARY:
						skill_level(str(skill_id), int(state.get("level", 1)))
			if is_instance_valid(scene) and scene.has_method("_performance_runtime"):
				var perf = scene.call("_performance_runtime")
				var cap: int = int(perf.battery_governor_applied_fps) if perf != null else 0
				if cap <= 0:
					cap = Engine.max_fps
				if cap > 0:
					total_samples += 1
					if Engine.get_frames_per_second() < cap * 0.75:
						slow_samples += 1
	_flush()

func note_action(action_id: String) -> void:
	if enabled and not action_id.is_empty():
		last_action = action_id

func _capture_context() -> void:
	var scene = get_tree().current_scene
	if not is_instance_valid(scene) or not scene.has_method("_performance_runtime"):
		return
	last_screen = str(scene.current_screen)
	var action := str(scene.running_action_id)
	if not action.is_empty():
		last_action = action

func _flush() -> void:
	if not enabled or not is_instance_valid(sdk) or not sdk.has_method("addDesignEvent"):
		return
	# The SDK persists and batches submitted events and retries network delivery.
	var batch := pending.slice(0, 16)
	pending = pending.slice(batch.size())
	for item in batch:
		sdk.call("addDesignEvent", str(item.name), {"fields": JSON.stringify(item.fields)})

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		end_session()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		start_session()

func _load_milestones() -> void:
	if not FileAccess.file_exists(STATE_PATH):
		return
	var file := FileAccess.open(STATE_PATH, FileAccess.READ)
	if file == null:
		return
	var data = JSON.parse_string(file.get_as_text())
	if typeof(data) == TYPE_DICTIONARY:
		milestones = data

func _save_milestones() -> void:
	var file := FileAccess.open(STATE_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(milestones))
