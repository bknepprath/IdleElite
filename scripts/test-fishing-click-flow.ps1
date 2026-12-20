param(
    [switch]$VisibleGame
)

$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot "lib\godot-processes.ps1")
$runner = Join-Path $projectRoot "run-godot-safe.ps1"
$testDir = Join-Path $projectRoot ".codex-tmp\fishing-click-flow"
$testScript = Join-Path $testDir "fishing_click_flow.gd"
$captureDir = Join-Path $testDir "capture"
$testUserDataDir = Join-Path $testDir "user-data"

function Restore-EnvironmentValue {
    param([string]$Name, [AllowNull()][string]$Value)
    if ($null -eq $Value) {
        Remove-Item -LiteralPath "Env:$Name" -ErrorAction SilentlyContinue
    } else {
        Set-Item -LiteralPath "Env:$Name" -Value $Value
    }
}

Assert-True (Test-Path -LiteralPath $runner) "Missing run-godot-safe.ps1."
$sourceText = Get-Content -LiteralPath $PSCommandPath -Raw
$generatedScriptMatch = [regex]::Match($sourceText, "(?s)@'\r?\n(?<gd>.*)\r?\n'@ \| Set-Content")
Assert-True $generatedScriptMatch.Success "Fishing click flow generated script could not be located for preflight."
$corruptionPattern = 'procecc|ccene|falce|fiching|rec://|run-godot-cafe|ic_inctance|\.cet\(|\.cize\(|\.valuec\(|\.keyc\(|%c|\bac\b|ctr\('
Assert-True (-not [regex]::IsMatch($generatedScriptMatch.Groups["gd"].Value, $corruptionPattern)) "Fishing click flow contains a known historical corruption signature."

if (Test-Path -LiteralPath $testDir) {
    Remove-Item -LiteralPath $testDir -Recurse -Force
}
New-Item -ItemType Directory -Path $testDir -Force | Out-Null
New-Item -ItemType Directory -Path $testUserDataDir -Force | Out-Null
$previousTestUserDataDir = $env:IDLE_ELITE_TEST_USER_DATA_DIR
$previousDisableSaveWrites = $env:IDLE_ELITE_DISABLE_SAVE_WRITES
$previousCaptureDir = $env:IDLE_ELITE_FISHING_CLICK_FLOW_CAPTURE_DIR
$previousVisibleAutoOnly = $env:IDLE_ELITE_FISHING_CLICK_FLOW_VISIBLE_AUTO_ONLY
$env:IDLE_ELITE_TEST_USER_DATA_DIR = $testUserDataDir
$env:IDLE_ELITE_DISABLE_SAVE_WRITES = "1"
if ($VisibleGame) {
    New-Item -ItemType Directory -Path $captureDir -Force | Out-Null
    $env:IDLE_ELITE_FISHING_CLICK_FLOW_CAPTURE_DIR = $captureDir
    $env:IDLE_ELITE_FISHING_CLICK_FLOW_VISIBLE_AUTO_ONLY = "1"
} else {
    Remove-Item Env:IDLE_ELITE_FISHING_CLICK_FLOW_CAPTURE_DIR -ErrorAction SilentlyContinue
    Remove-Item Env:IDLE_ELITE_FISHING_CLICK_FLOW_VISIBLE_AUTO_ONLY -ErrorAction SilentlyContinue
}

$baselineHeadlessProcessIds = @{}
foreach ($process in @(Get-HeadlessGodotProcesses)) {
    $baselineHeadlessProcessIds[[int]$process.ProcessId] = $true
}

try {
    @'
extends SceneTree

const BOOT_FRAMES := 240
const FISHING_LOCATION_UNLOCK_SEQUENCE := [
	"shallows",
	"rocks",
	"dock-edge",
	"piling-line",
	"river-bend",
	"rapids",
	"drain-gate",
	"tunnel-pool",
	"reef-pot",
	"ice-hole",
	"reef-cage",
	"rowboat",
	"open-water",
	"night-reef",
	"storm-ripple",
	"chum-line",
	"pearl-bed",
	"storm-line",
	"wreck-drop",
	"abyss",
	"deep-trench",
	"starlight",
	"reflection",
]

func _capture_if_requested(label: String) -> void:
	var capture_dir := OS.get_environment("IDLE_ELITE_FISHING_CLICK_FLOW_CAPTURE_DIR")
	if capture_dir.is_empty():
		return
	if DisplayServer.get_name() == "headless":
		print("fishing-click-flow-capture skipped=headless label=%s" % label)
		return
	var texture := root.get_texture()
	if texture == null:
		print("fishing-click-flow-capture skipped=no-texture label=%s display=%s" % [label, DisplayServer.get_name()])
		return
	var image := texture.get_image()
	if image == null or image.is_empty():
		print("fishing-click-flow-capture skipped=empty-image label=%s display=%s" % [label, DisplayServer.get_name()])
		return
	var safe_label := label.replace(" ", "-").replace("/", "-").replace("\\", "-")
	var path := "%s/%s-pressed.png" % [capture_dir, safe_label]
	var result := image.save_png(path)
	print("fishing-click-flow-capture path=%s result=%s size=%sx%s display=%s" % [
		path,
		str(result),
		str(image.get_width()),
		str(image.get_height()),
		DisplayServer.get_name()
	])
func _init() -> void:
	call_deferred("_run")

func _mouse_button_event(point: Vector2, pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = point
	event.global_position = point
	return event

func _screen_touch_event(point: Vector2, pressed: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.index = 0
	event.pressed = pressed
	event.position = point
	return event

func _screen_drag_event(point: Vector2) -> InputEventScreenDrag:
	var event := InputEventScreenDrag.new()
	event.index = 0
	event.position = point
	event.relative = Vector2(0, 96)
	return event

func _find_page_switch_button(root_node: Node, target_skill_id: String) -> Button:
	if root_node == null:
		return null
	var button := root_node as Button
	if (
		button != null
		and button.is_inside_tree()
		and button.is_visible_in_tree()
		and str(button.get_meta("page_switch_target_skill_id", "")) == target_skill_id
	):
		return button
	for child in root_node.get_children():
		var found := _find_page_switch_button(child, target_skill_id)
		if found != null:
			return found
	return null

func _click_page_switch_button(scene: Node, target_skill_id: String, label: String) -> bool:
	var navigation = scene.call("_navigation_shell")
	scene.call("_skill_detail_surface").call("_sync_detail_actions_scroll_limit")
	var detail_scroll := scene.get("detail_actions_scroll") as ScrollContainer
	if detail_scroll != null and is_instance_valid(detail_scroll):
		var max_scroll: int = detail_scroll.get_max_scroll_vertical()
		detail_scroll.scroll_vertical = max_scroll
		detail_scroll.set("drag_scroll_position", float(max_scroll))
	for _frame in range(8):
		await process_frame
	var page_switch_button := _find_page_switch_button(scene, target_skill_id)
	if page_switch_button == null:
		push_error("Fishing click flow could not find %s page switch button for skill: %s" % [label, target_skill_id])
		return false
	var page_switch_point := page_switch_button.get_global_rect().get_center()
	var direct_hit := scene.call("_input_routing_shell").call("_page_switch_button_at_position", page_switch_point) as Button
	scene.call("_input", _mouse_button_event(page_switch_point, true))
	for _frame in range(3):
		await process_frame
	if not bool(page_switch_button.get_meta("page_switch_press_active", false)):
		var scroll_debug := ""
		if detail_scroll != null and is_instance_valid(detail_scroll):
			var detail_surface = scene.call("_skill_detail_surface")
			var visible_content := detail_surface.call("_detail_authoritative_scrollable_module_bottom") as Dictionary
			scroll_debug = " scroll=%s max=%s viewport=%s" % [
				str(detail_scroll.scroll_vertical),
				str(detail_scroll.get_max_scroll_vertical()),
				str(detail_scroll.get_global_rect())
			]
			scroll_debug += " visible_bottom=%s visible_count=%s page_switch_bottom=%s effective_viewport=%s bottom_pad=%s inset=%s" % [
				str(visible_content.get("bottom", "?")),
				str(visible_content.get("count", "?")),
				str(detail_surface.call("_detail_stack_page_switch_bottom")),
				str(detail_surface.call("_detail_actions_scroll_viewport_height")),
				str(detail_surface.call("_skill_detail_bottom_scroll_pad", str(scene.get("selected_skill_id")))),
				str(scene.call("_navigation_shell").call("_skills_content_bottom_inset_for_screen"))
			]
		push_error("Fishing %s page-switch button did not receive press. target=%s point=%s rect=%s current=%s%s" % [
			label,
			target_skill_id,
			str(page_switch_point),
			str(page_switch_button.get_global_rect()) + " direct_hit=" + str(direct_hit == page_switch_button),
			str(scene.get("selected_skill_id")),
			scroll_debug
		])
		return false
	var pop := instance_from_id(int(page_switch_button.get_meta("activity_button_pop_id", 0))) as Control
	if pop == null or not is_instance_valid(pop):
		push_error("Fishing %s page-switch button has no animated shell pop control." % label)
		return false
	var pressed_offset := scene.get("activity_card_feedback").call("_activity_button_pop_depth_offset", pop) as Vector2
	if pressed_offset.length() <= 0.5:
		push_error("Fishing %s page-switch button did not show press animation. offset=%s target=%s" % [
			label,
			str(pressed_offset),
			str(page_switch_button.get_meta("activity_button_depth_offset", Vector2.ZERO))
		])
		return false
	await _capture_if_requested(label)
	scene.call("_input", _mouse_button_event(page_switch_point, false))
	for _frame in range(90):
		await process_frame
		if str(scene.get("current_screen")) == "skill" and str(scene.get("selected_skill_id")) == target_skill_id:
			break
	if str(scene.get("selected_skill_id")) != target_skill_id:
		push_error("Fishing %s page-switch button release did not navigate. target=%s selected=%s screen=%s cover=%s" % [
			label,
			target_skill_id,
			str(scene.get("selected_skill_id")),
			str(scene.get("current_screen")),
			str(navigation.call("_page_switch_scroll_cover_active")) + " global_active=" + str(navigation.get("page_switch_press_active")) + " pending=" + str(navigation.get("page_switch_pending_transition")) + " release_wait=" + str(navigation.get("page_switch_release_when_render_idle")) + " render=" + str(navigation.get("screen_render_in_progress")) + " request=" + str(navigation.get("pending_screen_render_request"))
		])
		return false
	for _frame in range(90):
		await process_frame
		if not bool(navigation.call("_page_switch_scroll_cover_active")) and int(navigation.get("page_switch_transition_button_id")) == 0:
			break
	if bool(navigation.call("_page_switch_scroll_cover_active")) or int(navigation.get("page_switch_transition_button_id")) != 0:
		push_error("Fishing %s page-switch transition did not release before the next click. cover=%s lock=%s" % [
			label,
			str(navigation.call("_page_switch_scroll_cover_active")),
			str(navigation.get("page_switch_transition_button_id"))
		])
		return false
	return true

func _click_module_utility_button(scene: Node, button_name: String, button: Button) -> bool:
	if button == null or not is_instance_valid(button) or not button.is_inside_tree() or not button.is_visible_in_tree():
		push_error("Fishing utility %s button was not visible." % button_name)
		return false
	var click_point := button.get_global_rect().get_center()
	scene.call("_input", _mouse_button_event(click_point, true))
	for _frame in range(2):
		await process_frame
	scene.call("_input", _mouse_button_event(click_point, false))
	for _frame in range(12):
		scene.call("_update_ui", 0.016, false)
		await process_frame
	return true

func _restore_skill_page(scene: Node, skill_id: String) -> void:
	scene.set("current_screen", "skill")
	scene.set("selected_skill_id", skill_id)
	scene.set("_last_rendered_screen_key", "")
	var render_result = scene.call("_navigation_shell").call("_render_screen", false, -1, false)
	if render_result != null:
		await render_result
	for _frame in range(8):
		scene.call("_update_ui", 0.016, false)
		await process_frame
	scene.call("_navigation_shell").call("_sync_module_utility_row_visibility")

func _restore_fishing_page(scene: Node) -> void:
	await _restore_skill_page(scene, "fishing")


func _check_full_fishing_unlock_sequence(scene: Node) -> void:
	print("fishing-unlock-sequence-begin")
	_configure_fishing_unlock_sequence_state(scene)
	print("fishing-unlock-sequence-configured")
	await _render_fishing_sequence_page(scene)
	print("fishing-unlock-sequence-rendered-initial")
	var first_card := _visible_fishing_sequence_method_card(scene, FISHING_LOCATION_UNLOCK_SEQUENCE[0])
	if first_card.is_empty():
		push_error("Fishing unlock sequence did not show first location %s." % FISHING_LOCATION_UNLOCK_SEQUENCE[0])
		quit(1)
		return
	var first_action := scene.call("_action_data", "fishing", FISHING_LOCATION_UNLOCK_SEQUENCE[0]) as Dictionary
	var unlock_runtime = scene.call("_activity_unlock_runtime")
	var fishing_ui = scene.call("_fishing_ui_surface")
	if not bool(unlock_runtime.call("_is_action_unlocked", "fishing", first_action)):
		push_error("Fishing unlock sequence expected first location %s to be unlocked by level 1 requirements." % FISHING_LOCATION_UNLOCK_SEQUENCE[0])
		quit(1)
		return
	if _visible_fishing_sequence_method_card(scene, FISHING_LOCATION_UNLOCK_SEQUENCE[1]).is_empty():
		push_error("Fishing unlock sequence did not show initial locked teaser %s." % FISHING_LOCATION_UNLOCK_SEQUENCE[1])
		quit(1)
		return
	for index in range(1, FISHING_LOCATION_UNLOCK_SEQUENCE.size()):
		var action_id := str(FISHING_LOCATION_UNLOCK_SEQUENCE[index])
		print("fishing-unlock-sequence-step %s" % action_id)
		var action := scene.call("_action_data", "fishing", action_id) as Dictionary
		if action.is_empty():
			push_error("Fishing unlock sequence action was missing: %s." % action_id)
			quit(1)
			return
		if _visible_fishing_sequence_method_card(scene, action_id).is_empty():
			push_error("Fishing unlock sequence action %s was not visible before unlock. previous=%s" % [
				action_id,
				str(FISHING_LOCATION_UNLOCK_SEQUENCE[index - 1])
			])
			quit(1)
			return
		if bool(unlock_runtime.call("_is_action_unlocked", "fishing", action)):
			push_error("Fishing unlock sequence action %s was already unlocked before its padlock step." % action_id)
			quit(1)
			return
		if not bool(unlock_runtime.call("_can_unlock_action", "fishing", action)):
			push_error("Fishing unlock sequence action %s should be eligible in max-level state." % action_id)
			quit(1)
			return
		fishing_ui.call("_on_fishing_method_lock_pressed", "fishing", action_id)
		var unlocked := await _wait_for_fishing_sequence_action_unlocked(scene, action_id)
		if not unlocked:
			push_error("Fishing unlock sequence action %s did not unlock after pressing its padlock." % action_id)
			quit(1)
			return
		if index + 1 >= FISHING_LOCATION_UNLOCK_SEQUENCE.size():
			continue
		await _render_fishing_sequence_page(scene)
		if index + 1 < FISHING_LOCATION_UNLOCK_SEQUENCE.size():
			var next_action_id := str(FISHING_LOCATION_UNLOCK_SEQUENCE[index + 1])
			if _visible_fishing_sequence_method_card(scene, next_action_id).is_empty():
				_debug_fishing_unlock_sequence_failure(scene, action_id, next_action_id)
				push_error("Fishing unlock sequence did not reveal next locked location %s after unlocking %s." % [next_action_id, action_id])
				quit(1)
				return
			var next_action := scene.call("_action_data", "fishing", next_action_id) as Dictionary
			if bool(unlock_runtime.call("_is_action_unlocked", "fishing", next_action)):
				push_error("Fishing unlock sequence next location %s should be visible but still locked immediately after %s." % [next_action_id, action_id])
				quit(1)
				return
	print("fishing-unlock-sequence-complete checked=%d" % FISHING_LOCATION_UNLOCK_SEQUENCE.size())


func _check_visible_auto_unlock_whole_fishing_page(scene: Node) -> void:
	print("fishing-auto-visible-chain-begin")
	var unlock_runtime = scene.call("_activity_unlock_runtime")
	_configure_fishing_auto_unlock_chain_state(scene)
	await _render_fishing_sequence_page(scene)
	await _capture_if_requested("auto-chain-start")
	var initial_next := str(FISHING_LOCATION_UNLOCK_SEQUENCE[1])
	if _visible_fishing_sequence_method_card(scene, initial_next).is_empty():
		OS.set_environment("IDLE_ELITE_FISHING_CLICK_FLOW_FAILED", "1")
		push_error("Fishing visible auto chain did not show the first locked teaser %s before level gain." % initial_next)
		quit(1)
		return
	var skills := scene.get("skills") as Dictionary
	var fishing := (skills.get("fishing", {}) as Dictionary).duplicate(true)
	fishing["xp"] = SkillState.xp_for_level(95)
	skills["fishing"] = fishing
	scene.set("skills", skills)
	SkillState.recalculate_level(scene, "fishing", true)
	var confirmed_index := 0
	var captured_middle := false
	for _frame in range(7200):
		scene.call("_update_ui", 0.016, false)
		await process_frame
		if confirmed_index + 1 < FISHING_LOCATION_UNLOCK_SEQUENCE.size():
			var candidate_action_id := str(FISHING_LOCATION_UNLOCK_SEQUENCE[confirmed_index + 1])
			var candidate_action := scene.call("_action_data", "fishing", candidate_action_id) as Dictionary
			if bool(unlock_runtime.call("_is_action_unlocked", "fishing", candidate_action)):
				confirmed_index += 1
				print("fishing-auto-visible-chain-unlocked index=%d action=%s" % [confirmed_index, candidate_action_id])
				if confirmed_index + 1 < FISHING_LOCATION_UNLOCK_SEQUENCE.size():
					var next_action_id := str(FISHING_LOCATION_UNLOCK_SEQUENCE[confirmed_index + 1])
					for _settle in range(240):
						scene.call("_update_ui", 0.016, false)
						await process_frame
						if not _visible_fishing_sequence_method_card(scene, next_action_id).is_empty():
							break
					if _visible_fishing_sequence_method_card(scene, next_action_id).is_empty():
						_debug_fishing_unlock_sequence_failure(scene, candidate_action_id, next_action_id)
						OS.set_environment("IDLE_ELITE_FISHING_CLICK_FLOW_FAILED", "1")
						push_error("Fishing visible auto chain unlocked %s but did not visibly load next location %s." % [candidate_action_id, next_action_id])
						quit(1)
						return
					if not captured_middle and confirmed_index >= 7:
						await _capture_if_requested("auto-chain-mid")
						captured_middle = true
		if confirmed_index >= FISHING_LOCATION_UNLOCK_SEQUENCE.size() - 1 and _ceremony_count(scene) <= 0:
			break
	if confirmed_index < FISHING_LOCATION_UNLOCK_SEQUENCE.size() - 1:
		OS.set_environment("IDLE_ELITE_FISHING_CLICK_FLOW_FAILED", "1")
		push_error("Fishing visible auto chain stopped at %d/%d. pending=%s ceremony=%s preview=%s" % [
			confirmed_index,
			FISHING_LOCATION_UNLOCK_SEQUENCE.size() - 1,
			str(unlock_runtime.get("pending_activity_unlock_ceremony")),
			str(_ceremony_count(scene)),
			str(scene.call("_activity_unlock_ceremony_surface").get("preview_after_ceremony_id"))
		])
		quit(1)
		return
	await _capture_if_requested("auto-chain-complete")
	print("fishing-auto-visible-chain-complete checked=%d" % FISHING_LOCATION_UNLOCK_SEQUENCE.size())


func _debug_fishing_unlock_sequence_failure(scene: Node, unlocked_action_id: String, next_action_id: String) -> void:
	var fishing_runtime = scene.get("fishing_runtime")
	print("fishing-unlock-sequence-debug unlocked=%s next=%s" % [unlocked_action_id, next_action_id])
	print("fishing-unlock-sequence-debug equipped_tool=%s level=%d manual=%s" % [
		str(fishing_runtime.get("equipped_tool_id")),
		SkillState.skill_level(scene.get("skills"), "fishing"),
		str((scene.get("manual_activity_unlocks") as Dictionary).keys())
	])
	for area_id in ["beach", "pier", "river", "sewers", "winter_lake", "reef", "sea", "stormy_sea", "deep_sea", "space"]:
		print("fishing-unlock-sequence-debug area=%s started=%s next_key=%s" % [
			area_id,
			str(fishing_runtime.location_area_is_unlocked(scene, area_id, FishingState.FISHING_LOCATION_DEFS, FishingState.FISHING_TOOL_LOCATION_ACTIONS)),
			str(fishing_runtime.next_locked_location_preview_key(scene, FishingState.FISHING_LOCATION_DEFS, FishingState.FISHING_TOOL_LOCATION_ACTIONS))
		])
	var modules := scene.call("_fishing_ui_surface").call("render_area_modules", "fishing") as Array
	for raw_module in modules:
		var module := raw_module as Dictionary
		print("fishing-unlock-sequence-debug module id=%s index=%d method_ids=%s locations=%s" % [
			str(module.get("id", "")),
			int(module.get("module_index", 0)),
			str(scene.call("_fishing_ui_surface").call("area_module_method_ids", "fishing", module)),
			str(module.get("locations", []))
		])
	var live_plan := scene.call("_skill_detail_surface").get("detail_lazy_plan") as Array
	for plan_index in range(live_plan.size()):
		var live_entry := live_plan[plan_index] as Dictionary
		print("fishing-unlock-sequence-debug live_plan index=%d kind=%s track=%s mounted=%s methods=%s" % [
			plan_index,
			str(live_entry.get("kind", "")),
			str(live_entry.get("track_id", "")),
			str(live_entry.get("mounted", false)),
			str(live_entry.get("method_ids", []))
		])
	var card_summaries := []
	for raw_card in (scene.get("action_cards") as Dictionary).values():
		if typeof(raw_card) != TYPE_DICTIONARY:
			continue
		var card := raw_card as Dictionary
		if not bool(card.get("is_fishing_area", false)):
			continue
		card_summaries.append("%s:%s" % [str(card.get("area_id", "")), str(card.get("method_ids", []))])
	print("fishing-unlock-sequence-debug cards=%s" % str(card_summaries))


func _configure_fishing_auto_unlock_chain_state(scene: Node) -> void:
	_configure_fishing_unlock_state(scene, 1, true, ["shallows"])


func _configure_fishing_unlock_sequence_state(scene: Node) -> void:
	_configure_fishing_unlock_state(scene, 99, false)


func _configure_fishing_unlock_state(scene: Node, level: int, auto_unlock: bool, unlocked_action_ids: Array = []) -> void:
	var skills := scene.get("skills") as Dictionary
	var fishing := (skills.get("fishing", {}) as Dictionary).duplicate(true)
	fishing["level"] = level
	fishing["xp"] = SkillState.xp_for_level(level)
	skills["fishing"] = fishing
	scene.set("skills", skills)
	var stamina := scene.get("stamina") as Dictionary
	stamina["fishing"] = float(SkillState.max_stamina(scene, "fishing"))
	scene.set("stamina", stamina)
	var fishing_runtime = scene.get("fishing_runtime")
	for property in ["net_collected", "rod_collected", "reinforced_rod_collected", "star_rod_collected", "boat_built", "mirror_collected"]:
		fishing_runtime.set(property, true)
	fishing_runtime.set("equipped_tool_id", "hands")
	scene.set("auto_unlock_lockpads_enabled", auto_unlock)
	var manual := scene.get("manual_activity_unlocks") as Dictionary
	for raw_key in manual.keys().duplicate():
		if str(raw_key).begins_with("fishing:"):
			manual.erase(raw_key)
	scene.set("manual_activity_unlocks", manual)
	var unlock_runtime = scene.call("_activity_unlock_runtime")
	unlock_runtime.call("_invalidate_manual_activity_unlock_trust")
	for action_id in unlocked_action_ids:
		unlock_runtime.call("_mark_action_manually_unlocked", "fishing", action_id)
	# Since 0.7.0 an unlock project (Lures and the like) gates an activity beside
	# its level. This test walks the level sequence, so every project is filled.
	var project_runtime = scene.call("_project_runtime")
	for definition in project_runtime.definitions.values():
		var project_work := {}
		for step in definition.project.steps:
			project_work[str(step.id)] = int(step.target)
		if not (definition.project.get("cost", {}) as Dictionary).is_empty():
			project_work["materials"] = 1
		project_runtime.work[str(definition.project.id)] = project_work
	scene.call("_test_state_runtime").call("_god_mode_unlock_onboarding_state")
	scene.call("_test_state_runtime").call("_clear_running_activity_for_test_mode")
	scene.set("current_screen", "skill")
	scene.set("selected_skill_id", "fishing")
	scene.set("module_ui_sort_mode", "level")
	scene.set("module_ui_pinned_order", [])
	scene.set("module_ui_collapsed", {})


func _render_fishing_sequence_page(scene: Node) -> void:
	scene.set("_last_rendered_screen_key", "")
	var render_result = scene.call("_navigation_shell").call("_render_screen", false, -1, false)
	if render_result != null:
		await render_result
	for _frame in range(30):
		scene.call("_update_ui", 0.016, false)
		await process_frame
	scene.call("_skill_detail_surface").call("_sync_detail_lazy_visible_cards", true, -1)
	await process_frame


func _preview_fade_active(card: Dictionary) -> bool:
	var tween = card.get("preview_fade_tween")
	return (
		bool(card.get("fade_in_pending", false))
		or bool(card.get("unlock_next_preview_pending", false))
		or (tween is Tween and is_instance_valid(tween) and tween.is_valid())
	)


func _ceremony_count(scene: Node) -> int:
	return int(scene.call("_activity_unlock_ceremony_surface").get("ceremony_count"))


func _wait_for_fishing_sequence_action_unlocked(scene: Node, action_id: String) -> bool:
	var unlock_runtime = scene.call("_activity_unlock_runtime")
	for _frame in range(240):
		scene.call("_update_ui", 0.016, false)
		await process_frame
		var action := scene.call("_action_data", "fishing", action_id) as Dictionary
		if bool(unlock_runtime.call("_is_action_unlocked", "fishing", action)) and _ceremony_count(scene) <= 0:
			return true
	return false


func _visible_fishing_sequence_method_card(scene: Node, action_id: String) -> Dictionary:
	var area_card := scene.call("_fishing_ui_surface").call("_fishing_area_card_for_action", "fishing", action_id) as Dictionary
	if area_card.is_empty():
		return {}
	var root := area_card.get("root", null) as Control
	if root == null or not is_instance_valid(root) or not root.is_inside_tree():
		return {}
	for raw_method_card in (area_card.get("method_slots", {}) as Dictionary).values():
		var method_card := raw_method_card as Dictionary
		if str(method_card.get("action_id", "")) != action_id:
			continue
		var method_button := method_card.get("method_button", null) as Control
		if method_button == null or not is_instance_valid(method_button) or not method_button.is_inside_tree():
			return {}
		return method_card
	return {}


func _check_fishing_bottom_utility_buttons(scene: Node) -> bool:
	var navigation = scene.call("_navigation_shell")
	navigation.set("module_utility_collapsed", false)
	navigation.call("_sync_module_utility_row_visibility")
	var settings_button := scene.get("settings_tab") as Button
	if not await _click_module_utility_button(scene, "settings", settings_button):
		return false
	if str(scene.get("current_screen")) != "settings":
		push_error("Fishing bottom nav settings button did not open settings. screen=%s" % str(scene.get("current_screen")))
		return false
	if not await _click_module_utility_button(scene, "settings red x", settings_button):
		return false
	if str(scene.get("current_screen")) != "skill" or str(scene.get("selected_skill_id")) != "fishing":
		push_error("Fishing settings red X returned to the wrong detail page. screen=%s selected=%s" % [
			str(scene.get("current_screen")),
			str(scene.get("selected_skill_id"))
		])
		return false
	await _restore_fishing_page(scene)

	await _restore_skill_page(scene, "thieving")
	settings_button = scene.get("settings_tab") as Button
	if not await _click_module_utility_button(scene, "settings from thieving", settings_button):
		return false
	if str(scene.get("current_screen")) != "settings":
		push_error("Thieving bottom nav settings button did not open settings. screen=%s" % str(scene.get("current_screen")))
		return false
	if not await _click_module_utility_button(scene, "settings red x from thieving", settings_button):
		return false
	if str(scene.get("current_screen")) != "skill" or str(scene.get("selected_skill_id")) != "thieving":
		push_error("Thieving settings red X returned to the wrong detail page. screen=%s selected=%s" % [
			str(scene.get("current_screen")),
			str(scene.get("selected_skill_id"))
		])
		return false
	await _restore_fishing_page(scene)

	var sort_button := navigation.get("sort_utility_tab") as Button
	if not await _click_module_utility_button(scene, "sort", sort_button):
		return false
	var sort_menu := navigation.get("module_sort_menu") as Control
	if sort_menu == null or not is_instance_valid(sort_menu) or not sort_menu.visible:
		push_error("Fishing utility sort button did not open the module sort menu.")
		return false
	navigation.call("_hide_module_sort_menu", false)
	for _frame in range(4):
		await process_frame

	var skills_button := navigation.get("skills_utility_tab") as Button
	if not await _click_module_utility_button(scene, "skills", skills_button):
		return false
	if str(scene.get("current_screen")) != "menu":
		push_error("Fishing utility skills button did not open the full skill page. screen=%s" % str(scene.get("current_screen")))
		return false
	await _restore_fishing_page(scene)

	var pinned_button := navigation.get("pinned_utility_tab") as Button
	if not await _click_module_utility_button(scene, "pinned", pinned_button):
		return false
	for _frame in range(90):
		scene.call("_update_ui", 0.016, false)
		await process_frame
		if str(scene.get("current_screen")) == "pinned":
			break
	if str(scene.get("current_screen")) != "pinned":
		push_error("Fishing utility pinned button did not open the pinned page. screen=%s" % str(scene.get("current_screen")))
		return false
	await _restore_fishing_page(scene)
	return true

func _check_fishing_page_switch_buttons(scene: Node) -> bool:
	var page_neighbors := scene.call("_skill_swipe_activity_surface").call("_skill_page_neighbor_ids", "fishing") as Dictionary
	var previous_skill_id := str(page_neighbors.get("previous", ""))
	var next_skill_id := str(page_neighbors.get("next", ""))
	if previous_skill_id.is_empty() or next_skill_id.is_empty():
		push_error("Fishing page-switch neighbors were missing: %s" % str(page_neighbors))
		return false
	if not await _click_page_switch_button(scene, previous_skill_id, "left Woodcutting"):
		return false
	await _restore_fishing_page(scene)
	if not await _click_page_switch_button(scene, next_skill_id, "right Fighting"):
		return false
	await _restore_fishing_page(scene)
	return true

func _run() -> void:
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE_SECONDS", "180")
	var packed := load("res://scenes/main.tscn") as PackedScene
	var scene := packed.instantiate()
	root.add_child(scene)
	for _frame in range(BOOT_FRAMES):
		await process_frame
	var unlock_runtime = scene.call("_activity_unlock_runtime")
	var fishing_ui = scene.call("_fishing_ui_surface")
	var test_state = scene.call("_test_state_runtime")
	var navigation = scene.call("_navigation_shell")
	var detail_surface = scene.call("_skill_detail_surface")
	var input_routing = scene.call("_input_routing_shell")
	var swipe_surface = scene.call("_skill_swipe_activity_surface")
	var fishing_runtime = scene.get("fishing_runtime")
	var activity_catalog = scene.get("activity_data_catalog")
	var save_runtime = scene.call("_save_runtime")
	if OS.get_environment("IDLE_ELITE_FISHING_CLICK_FLOW_VISIBLE_AUTO_ONLY") == "1":
		OS.set_environment("IDLE_ELITE_FISHING_CLICK_FLOW_FAILED", "")
		await _check_visible_auto_unlock_whole_fishing_page(scene)
		if OS.get_environment("IDLE_ELITE_FISHING_CLICK_FLOW_FAILED") == "1":
			return
		print("fishing-click-flow-ok")
		await scene._app_lifecycle_runtime().shutdown()
		scene.queue_free()
		await process_frame
		quit(0)
		return
	await _check_full_fishing_unlock_sequence(scene)
	activity_catalog.call("load_action_data", scene)
	save_runtime.call("_init_state")
	await _check_visible_auto_unlock_whole_fishing_page(scene)
	activity_catalog.call("load_action_data", scene)
	save_runtime.call("_init_state")
	scene.set("auto_unlock_lockpads_enabled", false)
	var skills := scene.get("skills") as Dictionary
	var fishing := (skills.get("fishing", {}) as Dictionary).duplicate(true)
	fishing["level"] = 1
	fishing["xp"] = 0
	skills["fishing"] = fishing
	scene.set("skills", skills)
	scene.set("current_screen", "skill")
	scene.set("selected_skill_id", "fishing")
	fishing_runtime.set("equipped_tool_id", "hands")
	fishing_runtime.set("selected_locations", {"beach": "rocky"})
	scene.set("module_ui_sort_mode", "level")
	scene.set("module_ui_pinned_order", [])
	scene.set("module_ui_collapsed", {})
	test_state.call("_god_mode_unlock_onboarding_state")
	unlock_runtime.call("_mark_action_manually_unlocked", "fishing", "shallows")
	test_state.call("_clear_running_activity_for_test_mode")
	var render_result = navigation.call("_render_screen", false, -1, false)
	if render_result != null:
		await render_result
	for _frame in range(30):
		await process_frame
	detail_surface.call("_sync_detail_lazy_visible_cards", true, -1)
	if not await _check_fishing_bottom_utility_buttons(scene):
		quit(1)
		return
	if not await _check_fishing_page_switch_buttons(scene):
		quit(1)
		return
	var area_card := {}
	for raw_card in (scene.get("action_cards") as Dictionary).values():
		var card := raw_card as Dictionary
		if bool(card.get("is_fishing_area", false)) and str(card.get("area_id", "")) == "beach":
			area_card = card
			break
	if area_card.is_empty():
		push_error("Fishing click flow could not find the rendered Beach area card.")
		quit(1)
		return
	for raw_card in (scene.get("action_cards") as Dictionary).values():
		var fishing_area_card := raw_card as Dictionary
		if not bool(fishing_area_card.get("is_fishing_area", false)):
			continue
		if not str(fishing_area_card.get("action_id", "")).is_empty():
			push_error("Fishing area card inherited a fake action id and can grow a duplicate generic lock: %s" % str(fishing_area_card.get("action_id", "")))
			quit(1)
			return
		if not (fishing_area_card.get("lock_overlay", {}) as Dictionary).is_empty():
			push_error("Fishing area card created a generic activity lock overlay on top of method padlocks.")
			quit(1)
			return
	var method_card := {}
	for raw_method_card in (area_card.get("method_slots", {}) as Dictionary).values():
		var candidate := raw_method_card as Dictionary
		if str(candidate.get("action_id", "")) == "shallows":
			method_card = candidate
			break
	var button := method_card.get("method_button", null) as Button
	if button == null or not is_instance_valid(button) or button.disabled:
		push_error("Fishing click flow could not find an enabled rendered Shallows button.")
		quit(1)
		return
	var click_point := button.get_global_rect().get_center()
	var method_hit_control := method_card.get("method_hit_control", null) as Control
	if method_hit_control == null or not is_instance_valid(method_hit_control):
		push_error("Fishing click flow could not find the Shallows method hit control.")
		quit(1)
		return
	var image_hit_control := method_card.get("method_image_hit_control", null) as Control
	if image_hit_control == null or not is_instance_valid(image_hit_control):
		push_error("Fishing click flow could not find the Shallows image hit control.")
		quit(1)
		return
	var method_rect := button.get_global_rect()
	var image_rect := image_hit_control.get_global_rect()
	var ring := method_card.get("mastery_ring") as Control
	var title := method_card.get("method_title") as Control
	if not is_instance_valid(ring) or not is_instance_valid(title):
		push_error("Fishing click flow could not find the Shallows title and mastery ring.")
		quit(1)
		return
	if not method_rect.encloses(method_hit_control.get_global_rect()) or not method_rect.encloses(ring.get_global_rect()) or method_rect.size.y <= image_rect.size.y + 32.0:
		push_error("Fishing click flow Shallows method button does not cover the whole visible column. method=%s image=%s" % [
			str(method_rect),
			str(image_rect)
		])
		quit(1)
		return
	var title_click_point := title.get_global_rect().get_center()
	var mastery_click_point := Vector2(image_rect.get_center().x, image_rect.end.y + 8.0)
	var side_click_point := Vector2(image_rect.position.x - 8.0, image_rect.get_center().y)
	for point in [title_click_point, mastery_click_point, side_click_point]:
		var method_hit := fishing_ui.call("_fishing_method_button_hit", point) as Dictionary
		if method_hit.is_empty():
			push_error("Fishing click flow Shallows visible column point is outside the method hit route: %s method=%s image=%s" % [
				str(point),
				str(method_rect),
				str(image_rect)
			])
			quit(1)
			return
		if not (scene.call("_skill_detail_surface").call("_module_action_circle_at_direct_position", point) as Dictionary).is_empty():
			push_error("Fishing click flow Shallows visible column point is blocked by a direct module action zone: %s" % str(point))
			quit(1)
			return
	var top_image_click_point := Vector2(image_rect.position.x + image_rect.size.x * 0.5, image_rect.position.y + 18.0)
	var upper_left_image_click_point := Vector2(image_rect.position.x + 52.0, image_rect.position.y + 52.0)
	var top_image_hit := fishing_ui.call("_fishing_method_button_hit", top_image_click_point) as Dictionary
	if top_image_hit.is_empty():
		push_error("Fishing click flow top-image point is outside the fishing method hit route: %s" % str(top_image_click_point))
		quit(1)
		return
	var image_module_action_hit := scene.call("_skill_detail_surface").call("_module_action_circle_at_position", upper_left_image_click_point) as Dictionary
	if not image_module_action_hit.is_empty():
		push_error("Fishing click flow upper-left Shallows image point is still blocked by a module action zone: %s" % str(image_module_action_hit))
		quit(1)
		return
	for raw_zone in (area_card.get("module_action_zones", {}) as Dictionary).values():
		var zone := raw_zone as Control
		if zone != null and is_instance_valid(zone) and zone.get_global_rect().has_point(upper_left_image_click_point):
			push_error("Fishing click flow upper-left Shallows image point is physically covered by module zone %s rect=%s point=%s" % [
				str(zone.name),
				str(zone.get_global_rect()),
				str(upper_left_image_click_point)
			])
			quit(1)
			return
	if bool(scene.call("_skill_detail_surface").call("_route_module_action_zone_input", _mouse_button_event(upper_left_image_click_point, true))):
		push_error("Fishing click flow upper-left Shallows image point was consumed by the module action zone route.")
		quit(1)
		return
	var area_pop := area_card.get("pop") as Control
	if area_pop == null or not is_instance_valid(area_pop):
		push_error("Fishing click flow could not find the fishing area card host.")
		quit(1)
		return
	var area_pop_rect := area_pop.get_global_rect()
	var pin_zone := (area_card.get("module_action_zones", {}) as Dictionary).get("pin") as Control
	if pin_zone == null or not is_instance_valid(pin_zone):
		push_error("Fishing click flow could not find the fishing area pin zone.")
		quit(1)
		return
	var pin_point := pin_zone.get_global_rect().get_center()
	if image_rect.has_point(pin_point) or method_rect.has_point(pin_point):
		push_error("Fishing click flow fishing area pin point overlaps Shallows button. pin=%s method=%s image=%s" % [
			str(pin_point),
			str(method_rect),
			str(image_rect)
		])
		quit(1)
		return
	var pin_corner_hit := detail_surface.call("_fishing_area_pin_corner_hit", pin_point) as Dictionary
	if pin_corner_hit.is_empty():
		push_error("Fishing click flow fishing area pin corner was not recognized. pin=%s area=%s" % [
			str(pin_point),
			str(area_pop_rect)
		])
		quit(1)
		return
	var upper_left_corner_hit := detail_surface.call("_fishing_area_pin_corner_hit", upper_left_image_click_point) as Dictionary
	if not upper_left_corner_hit.is_empty():
		push_error("Fishing click flow upper-left Shallows image point was mistaken for the fishing pin corner. hit=%s point=%s area=%s" % [
			str(upper_left_corner_hit),
			str(upper_left_image_click_point),
			str(area_pop_rect)
		])
		quit(1)
		return
	if bool(detail_surface.call("_route_fishing_area_pin_corner_input", _mouse_button_event(upper_left_image_click_point, true))):
		push_error("Fishing click flow upper-left Shallows image point was consumed by the fishing pin-corner route.")
		quit(1)
		return
	if not bool(detail_surface.call("_route_fishing_area_pin_corner_input", _mouse_button_event(pin_point, true))):
		push_error("Fishing click flow fishing area pin corner did not route through the explicit pin-corner path. pin=%s area=%s" % [
			str(pin_point),
			str(area_pop_rect)
		])
		quit(1)
		return
	if not (fishing_ui.call("_fishing_method_button_hit", pin_point) as Dictionary).is_empty():
		push_error("Fishing click flow fishing area pin corner was consumed by the fishing priority press path.")
		quit(1)
		return
	detail_surface.call("_route_fishing_area_pin_corner_input", _mouse_button_event(pin_point, false))
	await process_frame
	var area_module_key := str(area_pop.get_meta("module_ui_key", ""))
	if not bool(scene.get("module_ui_runtime").call("is_pinned", area_module_key, Callable(scene.call("_skill_detail_surface"), "_module_ui_key_allows_pin_or_collapse"))):
		push_error("Fishing click flow fishing area pin corner did not pin the module. key=%s pin=%s area=%s" % [
			area_module_key,
			str(pin_point),
			str(area_pop_rect)
		])
		quit(1)
		return
	var pin_area_pop_id := area_pop.get_instance_id()
	scene.call("_skill_detail_surface").call("_unpin_module_ui_key", area_module_key, pin_area_pop_id)
	await process_frame
	test_state.call("_clear_running_activity_for_test_mode")
	swipe_surface.set("skill_swipe_tracking", false)
	root.push_input(_screen_touch_event(upper_left_image_click_point, true), true)
	if not root.is_input_handled():
		push_error("Fishing click flow upper-left Shallows image point did not route through the fishing priority press path.")
		quit(1)
		return
	if bool(swipe_surface.get("skill_swipe_tracking")):
		push_error("Fishing priority press started skill-swipe tracking before any horizontal swipe.")
		quit(1)
		return
	if str(scene.get("running_skill_id")) != "" or str(scene.get("running_action_id")) != "":
		push_error("Fishing priority press started Shallows before release. running=%s:%s" % [
			str(scene.get("running_skill_id")),
			str(scene.get("running_action_id"))
		])
		quit(1)
		return
	var drag_point := upper_left_image_click_point + Vector2(0, 180)
	var method_drag := _screen_drag_event(drag_point)
	method_drag.relative = drag_point - upper_left_image_click_point
	root.push_input(method_drag, true)
	if not root.is_input_handled():
		push_error("Fishing method vertical drag did not hand off to the scroll container.")
		quit(1)
		return
	var method_drag_scroll := scene.get("detail_actions_scroll") as ScrollContainer
	if method_drag_scroll == null or not method_drag_scroll.has_method("is_child_click_suppressed") or not bool(method_drag_scroll.call("is_child_click_suppressed")):
		push_error("Fishing method vertical drag did not suppress the active tap through scroll handoff.")
		quit(1)
		return
	if bool(swipe_surface.get("skill_swipe_tracking")):
		push_error("Fishing method vertical drag started skill-swipe tracking.")
		quit(1)
		return
	root.push_input(_screen_touch_event(drag_point, false), true)
	await process_frame
	if str(scene.get("running_skill_id")) != "" or str(scene.get("running_action_id")) != "":
		push_error("Fishing drag from Shallows image started an action. running=%s:%s" % [
			str(scene.get("running_skill_id")),
			str(scene.get("running_action_id"))
		])
		quit(1)
		return
	test_state.call("_clear_running_activity_for_test_mode")
	method_rect = button.get_global_rect()
	image_rect = image_hit_control.get_global_rect()
	click_point = method_rect.get_center()
	upper_left_image_click_point = image_rect.position + Vector2(52.0, 52.0)
	if not bool(input_routing.call("_position_inside_detail_actions_viewport", click_point)):
		push_error("Fishing click flow Shallows click point is outside the activity viewport: %s" % str(click_point))
		quit(1)
		return
	if not bool(input_routing.call("_position_inside_detail_actions_viewport", upper_left_image_click_point)):
		push_error("Fishing click flow Shallows image click point is outside the activity viewport: %s" % str(upper_left_image_click_point))
		quit(1)
		return

	swipe_surface.call("_clear_skill_swipe_button_suppression")
	root.push_input(_mouse_button_event(upper_left_image_click_point, true), true)
	for _frame in range(3):
		await process_frame
	root.push_input(_mouse_button_event(upper_left_image_click_point, false), true)
	scene.call("_update_ui", 0.016, false)
	await process_frame
	var active_location_art := method_card.get("art", null) as Control
	if active_location_art == null or not is_instance_valid(active_location_art):
		push_error("Fishing click flow could not inspect the active location art.")
		quit(1)
		return
	var first_active_zoom := float(active_location_art.get("sample_zoom"))
	var target_active_zoom := float(method_card.get("active_camera_zoom", 0.0))
	if target_active_zoom > 1.0 and first_active_zoom >= target_active_zoom - 0.001:
		push_error("Fishing location active camera zoom snapped to full zoom on the first frame. zoom=%s target=%s" % [
			str(first_active_zoom),
			str(target_active_zoom)
		])
		quit(1)
		return
	var hands_init_seconds := float(area_card.get("active_tool_init_seconds", -1.0))
	if hands_init_seconds > 0.0:
		push_error("Bare-hands fishing startup should not play the gear drop-in initialization. init_seconds=%s" % str(hands_init_seconds))
		quit(1)
		return
	for _frame in range(29):
		scene.call("_update_ui", 0.016, false)
		await process_frame
	var active_layer := area_card.get("active_tool_layer") as Control
	var water := active_layer.get("pool_surface") as Control if is_instance_valid(active_layer) else null
	var selected_locations := fishing_runtime.get("selected_locations") as Dictionary
	if str(scene.get("running_skill_id")) != "fishing" or str(scene.get("running_action_id")) != "shallows":
		push_error("Fishing click flow did not start Shallows. running=%s:%s" % [str(scene.get("running_skill_id")), str(scene.get("running_action_id"))])
		quit(1)
		return
	if str(selected_locations.get("beach", "")) != "shallows":
		push_error("Fishing click flow did not update selected Beach location: %s" % str(selected_locations))
		quit(1)
		return
	if active_layer == null or not is_instance_valid(active_layer) or not active_layer.visible:
		push_error("Fishing click flow did not show the active fishing tool animation layer.")
		quit(1)
		return
	if not is_instance_valid(water) or not water.is_visible_in_tree() or water.material == null:
		push_error("Fishing click flow did not show the animated water surface.")
		quit(1)
		return
	var warning_box := area_card.get("area_warning_box") as Control
	if warning_box != null and is_instance_valid(warning_box) and warning_box.is_inside_tree() and warning_box.visible:
		push_error("Fishing area duplicate warning chip is visible and can hang outside the card.")
		quit(1)
		return
	var area_body_pop := area_card.get("pop") as Control
	if area_body_pop == null or not is_instance_valid(area_body_pop):
		push_error("Fishing click flow could not find the Beach area body.")
		quit(1)
		return
	var stat_column := area_card.get("stat_column") as Control
	if stat_column != null and is_instance_valid(stat_column):
		var area_bottom := area_body_pop.get_global_rect().end.y
		for raw_child in stat_column.get_children():
			var stat_child := raw_child as Control
			if stat_child == null or not stat_child.visible:
				continue
			if stat_child.get_global_rect().end.y > area_bottom + 1.0:
				push_error("Fishing stat chip hangs below the area card. chip=%s chip_rect=%s area_rect=%s" % [
					str(stat_child.name),
					str(stat_child.get_global_rect()),
					str(area_body_pop.get_global_rect())
				])
				quit(1)
				return
	var area_rect := area_body_pop.get_global_rect()
	var area_hold_point := Vector2.ZERO
	var area_hold_candidates := [
		Vector2(area_rect.position.x + area_rect.size.x * 0.52, area_rect.position.y + area_rect.size.y * 0.52),
		Vector2(area_rect.position.x + area_rect.size.x * 0.38, area_rect.position.y + area_rect.size.y * 0.68),
		Vector2(area_rect.position.x + area_rect.size.x * 0.28, area_rect.position.y + area_rect.size.y * 0.74),
	]
	for candidate in area_hold_candidates:
		var area_hit := input_routing.call("_fishing_area_card_at_position", candidate) as Dictionary
		if not area_hit.is_empty():
			area_hold_point = candidate
			break
	if area_hold_point == Vector2.ZERO:
		push_error("Fishing click flow could not find a holdable Beach area body point. rect=%s" % str(area_rect))
		quit(1)
		return
	test_state.call("_clear_running_activity_for_test_mode")
	swipe_surface.set("skill_swipe_tracking", false)
	scene.call("_input", _screen_touch_event(area_hold_point, true))
	await process_frame
	if bool(swipe_surface.get("skill_swipe_tracking")):
		push_error("Fishing area background press started skill-swipe tracking.")
		quit(1)
		return
	if str(scene.get("running_skill_id")) != "" or str(scene.get("running_action_id")) != "":
		push_error("Fishing area background tap press started an action. running=%s:%s hold_point=%s" % [
			str(scene.get("running_skill_id")),
			str(scene.get("running_action_id")),
			str(area_hold_point)
		])
		quit(1)
		return
	scene.call("_input", _screen_touch_event(area_hold_point, false))
	await process_frame
	if str(scene.get("running_skill_id")) != "" or str(scene.get("running_action_id")) != "":
		push_error("Fishing area background tap release started an action. running=%s:%s hold_point=%s" % [
			str(scene.get("running_skill_id")),
			str(scene.get("running_action_id")),
			str(area_hold_point)
		])
		quit(1)
		return
	var area_drag_point := area_hold_point + Vector2(0, 220)
	swipe_surface.set("skill_swipe_tracking", false)
	scene.call("_input", _screen_touch_event(area_hold_point, true))
	await process_frame
	scene.call("_input", _screen_drag_event(area_drag_point))
	for _frame in range(8):
		scene.call("_update_ui", 0.016, false)
		await process_frame
	if bool(swipe_surface.get("skill_swipe_tracking")):
		push_error("Fishing area background vertical drag started skill-swipe tracking.")
		quit(1)
		return
	scene.call("_input", _screen_touch_event(area_drag_point, false))
	await process_frame
	if str(scene.get("running_skill_id")) != "" or str(scene.get("running_action_id")) != "":
		push_error("Fishing area background drag started an action. running=%s:%s hold_point=%s drag_point=%s" % [
			str(scene.get("running_skill_id")),
			str(scene.get("running_action_id")),
			str(area_hold_point),
			str(area_drag_point)
		])
		quit(1)
		return

	var level_four_skills := scene.get("skills") as Dictionary
	var level_four_fishing := (level_four_skills.get("fishing", {}) as Dictionary).duplicate(true)
	level_four_fishing["level"] = 4
	level_four_fishing["xp"] = SkillState.xp_for_level(4)
	level_four_skills["fishing"] = level_four_fishing
	scene.set("skills", level_four_skills)
	var level_four_manual_unlocks := scene.get("manual_activity_unlocks") as Dictionary
	for raw_key in level_four_manual_unlocks.keys().duplicate():
		if str(raw_key).begins_with("fishing:"):
			level_four_manual_unlocks.erase(raw_key)
	scene.set("manual_activity_unlocks", level_four_manual_unlocks)
	unlock_runtime.call("_invalidate_manual_activity_unlock_trust")
	unlock_runtime.call("_mark_action_manually_unlocked", "fishing", "shallows")
	unlock_runtime.call("_mark_action_manually_unlocked", "fishing", "rocks")
	unlock_runtime.call("clear_pending_readiness_for_skill", "fishing")
	test_state.call("_clear_running_activity_for_test_mode")
	scene.set("current_screen", "skill")
	scene.set("selected_skill_id", "fishing")
	scene.set("auto_unlock_lockpads_enabled", false)
	scene.set("module_ui_sort_mode", "level")
	scene.set("module_ui_pinned_order", [])
	scene.set("module_ui_collapsed", {})
	scene.set("_last_rendered_screen_key", "")
	var level_four_render_result = navigation.call("_render_screen", false, -1, false)
	if level_four_render_result != null:
		await level_four_render_result
	for _frame in range(20):
		scene.call("_update_ui", 0.016, false)
		await process_frame
	detail_surface.call("_sync_detail_lazy_visible_cards", true, -1)
	var level_four_pier_card := fishing_ui.call("_fishing_area_card_for_action", "fishing", "dock-edge") as Dictionary
	if level_four_pier_card.is_empty():
		push_error("Fishing Lv 4 reveal regression: Dock Edge/Pier did not load after Rocks unlocked.")
		quit(1)
		return
	var level_four_dock_card := {}
	for raw_method_card in (level_four_pier_card.get("method_slots", {}) as Dictionary).values():
		var candidate_level_four_dock := raw_method_card as Dictionary
		if str(candidate_level_four_dock.get("action_id", "")) == "dock-edge":
			level_four_dock_card = candidate_level_four_dock
			break
	if level_four_dock_card.is_empty():
		push_error("Fishing Lv 4 reveal regression: Pier card loaded without the Dock Edge locked teaser.")
		quit(1)
		return
	var level_four_dock_action := scene.call("_action_data", "fishing", "dock-edge") as Dictionary
	if bool(unlock_runtime.call("_is_action_unlocked", "fishing", level_four_dock_action)) or bool(unlock_runtime.call("_can_unlock_action", "fishing", level_four_dock_action)):
		push_error("Fishing Lv 4 reveal regression: Dock Edge should be visible but still locked until Lv 7. unlocked=%s can_unlock=%s" % [
			str(unlock_runtime.call("_is_action_unlocked", "fishing", level_four_dock_action)),
			str(unlock_runtime.call("_can_unlock_action", "fishing", level_four_dock_action))
		])
		quit(1)
		return

	var level_four_unlock_flow_skills := scene.get("skills") as Dictionary
	var level_four_unlock_flow_fishing := (level_four_unlock_flow_skills.get("fishing", {}) as Dictionary).duplicate(true)
	level_four_unlock_flow_fishing["level"] = 4
	level_four_unlock_flow_fishing["xp"] = SkillState.xp_for_level(4)
	level_four_unlock_flow_skills["fishing"] = level_four_unlock_flow_fishing
	scene.set("skills", level_four_unlock_flow_skills)
	var level_four_unlock_flow_manual := scene.get("manual_activity_unlocks") as Dictionary
	for raw_key in level_four_unlock_flow_manual.keys().duplicate():
		if str(raw_key).begins_with("fishing:"):
			level_four_unlock_flow_manual.erase(raw_key)
	scene.set("manual_activity_unlocks", level_four_unlock_flow_manual)
	unlock_runtime.call("_invalidate_manual_activity_unlock_trust")
	unlock_runtime.call("_mark_action_manually_unlocked", "fishing", "shallows")
	unlock_runtime.call("clear_pending_readiness_for_skill", "fishing")
	test_state.call("_clear_running_activity_for_test_mode")
	scene.set("current_screen", "skill")
	scene.set("selected_skill_id", "fishing")
	scene.set("module_ui_sort_mode", "level")
	scene.set("module_ui_pinned_order", [])
	scene.set("module_ui_collapsed", {})
	scene.set("_last_rendered_screen_key", "")
	var level_four_unlock_flow_render_result = navigation.call("_render_screen", false, -1, false)
	if level_four_unlock_flow_render_result != null:
		await level_four_unlock_flow_render_result
	for _frame in range(20):
		scene.call("_update_ui", 0.016, false)
		await process_frame
	detail_surface.call("_sync_detail_lazy_visible_cards", true, -1)
	var rocks_action := scene.call("_action_data", "fishing", "rocks") as Dictionary
	if bool(unlock_runtime.call("_is_action_unlocked", "fishing", rocks_action)) or not bool(unlock_runtime.call("_can_unlock_action", "fishing", rocks_action)):
		push_error("Fishing Lv 4 unlock-flow regression setup failed: Rocks should be locked but ready. unlocked=%s can_unlock=%s" % [
			str(unlock_runtime.call("_is_action_unlocked", "fishing", rocks_action)),
			str(unlock_runtime.call("_can_unlock_action", "fishing", rocks_action))
		])
		quit(1)
		return
	fishing_ui.call("_on_fishing_method_lock_pressed", "fishing", "rocks")
	var level_four_unlock_flow_reveal_faded := false
	var level_four_unlock_flow_reveal_debug := []
	for _frame in range(180):
		scene.call("_update_ui", 0.016, false)
		await process_frame
		if bool(unlock_runtime.call("_is_action_unlocked", "fishing", rocks_action)) and _ceremony_count(scene) <= 0:
			var dock_after_rocks_unlock := fishing_ui.call("_fishing_area_card_for_action", "fishing", "dock-edge") as Dictionary
			if not dock_after_rocks_unlock.is_empty():
				var dock_after_rocks_root := dock_after_rocks_unlock.get("root", null) as Control
				level_four_unlock_flow_reveal_debug.append("frame=%d fade=%s pending=%s tween=%s mod=%s visible=%s" % [
					_frame,
					str(dock_after_rocks_unlock.get("fade_in_pending", "<missing>")),
					str(dock_after_rocks_unlock.get("unlock_next_preview_pending", "<missing>")),
					str(_preview_fade_active(dock_after_rocks_unlock)),
					str(dock_after_rocks_root.modulate if dock_after_rocks_root != null and is_instance_valid(dock_after_rocks_root) else "<no-root>"),
					str(dock_after_rocks_root.visible if dock_after_rocks_root != null and is_instance_valid(dock_after_rocks_root) else "<no-root>")
				])
				level_four_unlock_flow_reveal_faded = (
					bool(dock_after_rocks_unlock.get("fade_in_pending", false))
					or bool(dock_after_rocks_unlock.get("unlock_next_preview_pending", false))
					or _preview_fade_active(dock_after_rocks_unlock)
				)
				break
	if not bool(unlock_runtime.call("_is_action_unlocked", "fishing", rocks_action)):
		push_error("Fishing Lv 4 unlock-flow regression: Rocks did not unlock after its ready padlock was pressed.")
		quit(1)
		return
	var dock_after_level_four_rocks_unlock := fishing_ui.call("_fishing_area_card_for_action", "fishing", "dock-edge") as Dictionary
	if dock_after_level_four_rocks_unlock.is_empty():
		push_error("Fishing Lv 4 unlock-flow regression: Dock Edge/Pier did not load after Rocks padlock ceremony.")
		quit(1)
		return
	if not level_four_unlock_flow_reveal_faded:
		push_error("Fishing Lv 4 unlock-flow regression: Dock Edge/Pier loaded without the preview fade ceremony. observed=%s" % str(level_four_unlock_flow_reveal_debug))
		quit(1)
		return

	var live_click_unlock_skills := scene.get("skills") as Dictionary
	var live_click_unlock_fishing := (live_click_unlock_skills.get("fishing", {}) as Dictionary).duplicate(true)
	live_click_unlock_fishing["level"] = 4
	live_click_unlock_fishing["xp"] = SkillState.xp_for_level(4)
	live_click_unlock_skills["fishing"] = live_click_unlock_fishing
	scene.set("skills", live_click_unlock_skills)
	var live_click_unlock_manual := scene.get("manual_activity_unlocks") as Dictionary
	for raw_key in live_click_unlock_manual.keys().duplicate():
		if str(raw_key).begins_with("fishing:"):
			live_click_unlock_manual.erase(raw_key)
	scene.set("manual_activity_unlocks", live_click_unlock_manual)
	unlock_runtime.call("_invalidate_manual_activity_unlock_trust")
	unlock_runtime.call("_mark_action_manually_unlocked", "fishing", "shallows")
	unlock_runtime.call("clear_pending_readiness_for_skill", "fishing")
	test_state.call("_clear_running_activity_for_test_mode")
	scene.set("auto_unlock_lockpads_enabled", false)
	scene.set("current_screen", "skill")
	scene.set("selected_skill_id", "fishing")
	scene.set("module_ui_sort_mode", "level")
	scene.set("module_ui_pinned_order", [])
	scene.set("module_ui_collapsed", {})
	scene.set("_last_rendered_screen_key", "")
	var live_click_render_result = navigation.call("_render_screen", false, -1, false)
	if live_click_render_result != null:
		await live_click_render_result
	for _frame in range(20):
		scene.call("_update_ui", 0.016, false)
		await process_frame
	var live_click_rocks_action := scene.call("_action_data", "fishing", "rocks") as Dictionary
	if bool(unlock_runtime.call("_is_action_unlocked", "fishing", live_click_rocks_action)) or not bool(unlock_runtime.call("_can_unlock_action", "fishing", live_click_rocks_action)):
		push_error("Fishing live-click unlock setup failed: Rocks should be locked but ready. unlocked=%s can_unlock=%s" % [
			str(unlock_runtime.call("_is_action_unlocked", "fishing", live_click_rocks_action)),
			str(unlock_runtime.call("_can_unlock_action", "fishing", live_click_rocks_action))
		])
		quit(1)
		return
	var live_click_pier_before := fishing_ui.call("_fishing_area_card_for_action", "fishing", "dock-edge") as Dictionary
	if not live_click_pier_before.is_empty():
		push_error("Fishing live-click unlock setup force-mounted Pier before Rocks was clicked.")
		quit(1)
		return
	fishing_ui.call("_on_fishing_method_lock_pressed", "fishing", "rocks")
	for _frame in range(240):
		scene.call("_update_ui", 0.016, false)
		await process_frame
		if bool(unlock_runtime.call("_is_action_unlocked", "fishing", live_click_rocks_action)) and _ceremony_count(scene) <= 0:
			var live_click_pier_after := fishing_ui.call("_fishing_area_card_for_action", "fishing", "dock-edge") as Dictionary
			if not live_click_pier_after.is_empty():
				break
	if not bool(unlock_runtime.call("_is_action_unlocked", "fishing", live_click_rocks_action)):
		push_error("Fishing live-click unlock did not unlock Rocks after clicking its ready lock.")
		quit(1)
		return
	var live_click_pier_after_unlock := fishing_ui.call("_fishing_area_card_for_action", "fishing", "dock-edge") as Dictionary
	if live_click_pier_after_unlock.is_empty():
		push_error("Fishing live-click unlock unlocked Rocks but did not load Dock Edge/Pier afterward.")
		quit(1)
		return

	var level_gain_auto_unlock_skills := scene.get("skills") as Dictionary
	var level_gain_auto_unlock_fishing := (level_gain_auto_unlock_skills.get("fishing", {}) as Dictionary).duplicate(true)
	level_gain_auto_unlock_fishing["level"] = 6
	level_gain_auto_unlock_fishing["xp"] = SkillState.xp_for_level(6)
	level_gain_auto_unlock_skills["fishing"] = level_gain_auto_unlock_fishing
	scene.set("skills", level_gain_auto_unlock_skills)
	var level_gain_auto_unlock_manual := scene.get("manual_activity_unlocks") as Dictionary
	for raw_key in level_gain_auto_unlock_manual.keys().duplicate():
		if str(raw_key).begins_with("fishing:"):
			level_gain_auto_unlock_manual.erase(raw_key)
	scene.set("manual_activity_unlocks", level_gain_auto_unlock_manual)
	unlock_runtime.call("_invalidate_manual_activity_unlock_trust")
	unlock_runtime.call("_mark_action_manually_unlocked", "fishing", "shallows")
	unlock_runtime.call("_mark_action_manually_unlocked", "fishing", "rocks")
	scene.set("auto_unlock_lockpads_enabled", true)
	unlock_runtime.call("clear_pending_readiness_for_skill", "fishing")
	test_state.call("_clear_running_activity_for_test_mode")
	scene.set("current_screen", "skill")
	scene.set("selected_skill_id", "fishing")
	scene.set("module_ui_sort_mode", "level")
	scene.set("module_ui_pinned_order", [])
	scene.set("module_ui_collapsed", {})
	scene.set("_last_rendered_screen_key", "")
	var level_gain_auto_unlock_render_result = navigation.call("_render_screen", false, -1, false)
	if level_gain_auto_unlock_render_result != null:
		await level_gain_auto_unlock_render_result
	for _frame in range(20):
		scene.call("_update_ui", 0.016, false)
		await process_frame
	detail_surface.call("_sync_detail_lazy_visible_cards", true, -1)
	var level_gain_dock_action := scene.call("_action_data", "fishing", "dock-edge") as Dictionary
	if bool(unlock_runtime.call("_is_action_unlocked", "fishing", level_gain_dock_action)) or bool(unlock_runtime.call("_can_unlock_action", "fishing", level_gain_dock_action)):
		push_error("Fishing level-gain auto-unlock setup failed: Dock Edge should be locked and not ready at Lv 6. unlocked=%s can_unlock=%s" % [
			str(unlock_runtime.call("_is_action_unlocked", "fishing", level_gain_dock_action)),
			str(unlock_runtime.call("_can_unlock_action", "fishing", level_gain_dock_action))
		])
		quit(1)
		return
	var level_gain_skills_after_training := scene.get("skills") as Dictionary
	var level_gain_fishing_after_training := (level_gain_skills_after_training.get("fishing", {}) as Dictionary).duplicate(true)
	level_gain_fishing_after_training["xp"] = SkillState.xp_for_level(7)
	level_gain_skills_after_training["fishing"] = level_gain_fishing_after_training
	scene.set("skills", level_gain_skills_after_training)
	SkillState.recalculate_level(scene, "fishing", true)
	for _frame in range(240):
		scene.call("_update_ui", 0.016, false)
		await process_frame
		if bool(unlock_runtime.call("_is_action_unlocked", "fishing", level_gain_dock_action)) and _ceremony_count(scene) <= 0:
			var barrier_after_level_gain := detail_surface.call("_detail_lazy_entry_for_track_id", "project:fishing-piling-line") as Dictionary
			if not barrier_after_level_gain.is_empty():
				break
	if not bool(unlock_runtime.call("_is_action_unlocked", "fishing", level_gain_dock_action)):
		push_error("Fishing level-gain auto-unlock did not unlock Dock Edge after training from Lv 6 to Lv 7 with auto unlock enabled.")
		quit(1)
		return
	# This profile was reset after the level sequence. Dock Edge reveals
	# the intact barrier first, with the other half of Pier still hidden.
	var pier_plan := detail_surface.get("detail_lazy_plan") as Array
	if pier_plan.is_empty() or pier_plan.back().get("track_id", "") != "project:fishing-piling-line":
		push_error("Fishing level-gain auto-unlock did not reveal the Piling Line barrier after Dock Edge.")
		quit(1)
		return
	if not (detail_surface.call("_detail_lazy_entry_for_track_id", "piling-line") as Dictionary).is_empty() or not (fishing_ui.call("_fishing_area_card_for_action", "fishing", "piling-line") as Dictionary).is_empty():
		push_error("Fishing level-gain auto-unlock exposed Piling Line before clearing its barrier.")
		quit(1)
		return

	_configure_fishing_unlock_state(scene, 14, false, ["shallows", "rocks", "dock-edge", "river-bend"])
	unlock_runtime.call("clear_pending_readiness_for_skill", "fishing")
	scene.set("_last_rendered_screen_key", "")
	var multi_area_render_result = navigation.call("_render_screen", false, -1, false)
	if multi_area_render_result != null:
		await multi_area_render_result
	for _frame in range(20):
		scene.call("_update_ui", 0.016, false)
		await process_frame
	detail_surface.call("_sync_detail_lazy_visible_cards", true, -1)
	var multi_area_piling_card := fishing_ui.call("_fishing_area_card_for_action", "fishing", "piling-line") as Dictionary
	if multi_area_piling_card.is_empty():
		push_error("Fishing next-teaser regression: Piling Line should be the only visible next locked tile.")
		quit(1)
		return
	var multi_area_rapids_card := fishing_ui.call("_fishing_area_card_for_action", "fishing", "rapids") as Dictionary
	if not multi_area_rapids_card.is_empty():
		push_error("Fishing next-teaser regression: River Rapids appeared before the earlier Piling Line lockpad was cleared.")
		quit(1)
		return
	var multi_area_piling_action := scene.call("_action_data", "fishing", "piling-line") as Dictionary
	var multi_area_rapids_action := scene.call("_action_data", "fishing", "rapids") as Dictionary
	if bool(unlock_runtime.call("_is_action_unlocked", "fishing", multi_area_piling_action)) or bool(unlock_runtime.call("_is_action_unlocked", "fishing", multi_area_rapids_action)):
		push_error("Fishing next-teaser regression setup accidentally unlocked one of the next locked tiles.")
		quit(1)
		return
	fishing_ui.call("_on_fishing_method_lock_pressed", "fishing", "piling-line")
	if not await _wait_for_fishing_sequence_action_unlocked(scene, "piling-line"):
		push_error("Fishing next-teaser regression could not unlock Piling Line before checking River Rapids reveal.")
		quit(1)
		return
	await _render_fishing_sequence_page(scene)
	multi_area_rapids_card = fishing_ui.call("_fishing_area_card_for_action", "fishing", "rapids") as Dictionary
	if multi_area_rapids_card.is_empty():
		push_error("Fishing next-teaser regression: River Rapids did not appear after the earlier Piling Line teaser unlocked.")
		quit(1)
		return

	_configure_fishing_unlock_state(scene, 7, false, ["shallows", "rocks"])
	await _render_fishing_sequence_page(scene)
	var level_seven_pier_card := {}
	for raw_card in (scene.get("action_cards") as Dictionary).values():
		var candidate_pier := raw_card as Dictionary
		if bool(candidate_pier.get("is_fishing_area", false)) and str(candidate_pier.get("area_id", "")) == "pier":
			var candidate_root := candidate_pier.get("root", null) as Control
			if candidate_root != null and is_instance_valid(candidate_root) and candidate_root.is_inside_tree():
				level_seven_pier_card = candidate_pier
				break
	if level_seven_pier_card.is_empty():
		push_error("Fishing unlock regression could not find Pier at level 7.")
		quit(1)
		return
	var dock_edge_card := {}
	for raw_method_card in (level_seven_pier_card.get("method_slots", {}) as Dictionary).values():
		var candidate_dock := raw_method_card as Dictionary
		if str(candidate_dock.get("action_id", "")) == "dock-edge":
			dock_edge_card = candidate_dock
			break
	if dock_edge_card.is_empty():
		push_error("Fishing unlock regression could not find Dock Edge as the level 7 locked teaser.")
		quit(1)
		return
	if not (level_seven_pier_card.get("method_slots", {}) as Dictionary).has("dock-edge"):
		push_error("Fishing unlock regression Pier card did not contain Dock Edge before unlock.")
		quit(1)
		return
	if (level_seven_pier_card.get("method_slots", {}) as Dictionary).has("piling-line"):
		push_error("Fishing unlock regression Piling Line appeared before Dock Edge was unlocked.")
		quit(1)
		return
	var dock_action := scene.call("_action_data", "fishing", "dock-edge") as Dictionary
	if bool(unlock_runtime.call("_is_action_unlocked", "fishing", dock_action)) or not bool(unlock_runtime.call("_can_unlock_action", "fishing", dock_action)):
		push_error("Fishing unlock regression Dock Edge was not in the locked-but-ready level 7 state. unlocked=%s can_unlock=%s" % [
			str(unlock_runtime.call("_is_action_unlocked", "fishing", dock_action)),
			str(unlock_runtime.call("_can_unlock_action", "fishing", dock_action))
		])
		quit(1)
		return
	fishing_ui.call("_on_fishing_method_lock_pressed", "fishing", "dock-edge")
	var dock_unlock_deadline_msec := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < dock_unlock_deadline_msec:
		scene.call("_update_ui", 0.016, false)
		await process_frame
		if not bool(unlock_runtime.call("_action_has_pending_unlock_readiness", "dock-edge")) and _ceremony_count(scene) <= 0:
			var refreshed_pier_card := fishing_ui.call("_fishing_area_card_for_action", "fishing", "piling-line") as Dictionary
			if not refreshed_pier_card.is_empty():
				break
	var pier_after_dock_unlock := fishing_ui.call("_fishing_area_card_for_action", "fishing", "piling-line") as Dictionary
	if pier_after_dock_unlock.is_empty():
		push_error("Fishing unlock regression did not reveal Piling Line after the level 7 Dock Edge padlock fell.")
		quit(1)
		return
	var piling_after_unlock := {}
	for raw_method_card in (pier_after_dock_unlock.get("method_slots", {}) as Dictionary).values():
		var candidate_piling := raw_method_card as Dictionary
		if str(candidate_piling.get("action_id", "")) == "piling-line":
			piling_after_unlock = candidate_piling
			break
	if piling_after_unlock.is_empty():
		push_error("Fishing unlock regression Pier card exists after Dock Edge unlock but lacks Piling Line method slot.")
		quit(1)
		return
	var piling_action := scene.call("_action_data", "fishing", "piling-line") as Dictionary
	if bool(unlock_runtime.call("_is_action_unlocked", "fishing", piling_action)) or bool(unlock_runtime.call("_can_unlock_action", "fishing", piling_action)):
		push_error("Fishing unlock regression Piling Line is not shown as the next locked future method after Dock Edge unlock. unlocked=%s can_unlock=%s" % [
			str(unlock_runtime.call("_is_action_unlocked", "fishing", piling_action)),
			str(unlock_runtime.call("_can_unlock_action", "fishing", piling_action))
		])
		quit(1)
		return

	_configure_fishing_unlock_state(scene, 11, true, ["shallows", "rocks", "dock-edge"])
	await _render_fishing_sequence_page(scene)
	unlock_runtime.call("_auto_unlock_retroactive_lockpads")
	var auto_unlock_reveal_faded := false
	var piling_unlock_deadline_msec := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < piling_unlock_deadline_msec:
		scene.call("_update_ui", 0.016, false)
		await process_frame
		if bool(unlock_runtime.call("_is_action_unlocked", "fishing", piling_action)) and _ceremony_count(scene) <= 0:
			var river_preview_card := fishing_ui.call("_fishing_area_card_for_action", "fishing", "river-bend") as Dictionary
			if not river_preview_card.is_empty():
				auto_unlock_reveal_faded = _preview_fade_active(river_preview_card)
				break
	if not bool(unlock_runtime.call("_is_action_unlocked", "fishing", piling_action)):
		push_error("Fishing auto-unlock did not unlock Piling Line while its padlock was ready on the visible fishing page.")
		quit(1)
		return
	var river_after_auto_unlock := fishing_ui.call("_fishing_area_card_for_action", "fishing", "river-bend") as Dictionary
	if river_after_auto_unlock.is_empty():
		push_error("Fishing auto-unlock did not refresh/reveal the next River Bend area after Piling Line unlocked.")
		quit(1)
		return
	if not auto_unlock_reveal_faded:
		push_error("Fishing auto-unlock revealed River Bend without the preview fade ceremony.")
		quit(1)
		return

	_configure_fishing_unlock_state(scene, 22, true, [
		"shallows",
		"rocks",
		"dock-edge",
		"piling-line",
		"river-bend",
		"rapids"
	])
	await _render_fishing_sequence_page(scene)
	var drain_gate_action := scene.call("_action_data", "fishing", "drain-gate") as Dictionary
	if bool(unlock_runtime.call("_is_action_unlocked", "fishing", drain_gate_action)) or not bool(unlock_runtime.call("_can_unlock_action", "fishing", drain_gate_action)):
		push_error("Fishing Sewer auto-unlock setup failed: Drain Gate should be locked but ready. unlocked=%s can_unlock=%s" % [
			str(unlock_runtime.call("_is_action_unlocked", "fishing", drain_gate_action)),
			str(unlock_runtime.call("_can_unlock_action", "fishing", drain_gate_action))
		])
		quit(1)
		return
	unlock_runtime.call("_auto_unlock_retroactive_lockpads")
	var sewer_auto_unlock_reveal_faded := false
	var drain_unlock_deadline_msec := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < drain_unlock_deadline_msec:
		scene.call("_update_ui", 0.016, false)
		await process_frame
		if bool(unlock_runtime.call("_is_action_unlocked", "fishing", drain_gate_action)) and _ceremony_count(scene) <= 0:
			var tunnel_pool_preview_card := fishing_ui.call("_fishing_area_card_for_action", "fishing", "tunnel-pool") as Dictionary
			if not tunnel_pool_preview_card.is_empty():
				sewer_auto_unlock_reveal_faded = _preview_fade_active(tunnel_pool_preview_card)
				break
	if not bool(unlock_runtime.call("_is_action_unlocked", "fishing", drain_gate_action)):
		push_error("Fishing Sewer auto-unlock did not unlock Drain Gate while its padlock was ready.")
		quit(1)
		return
	var tunnel_pool_after_auto_unlock := fishing_ui.call("_fishing_area_card_for_action", "fishing", "tunnel-pool") as Dictionary
	if tunnel_pool_after_auto_unlock.is_empty():
		push_error("Fishing Sewer auto-unlock did not reveal Tunnel Pool after Drain Gate unlocked.")
		quit(1)
		return
	var tunnel_pool_action := scene.call("_action_data", "fishing", "tunnel-pool") as Dictionary
	if bool(unlock_runtime.call("_is_action_unlocked", "fishing", tunnel_pool_action)) or bool(unlock_runtime.call("_can_unlock_action", "fishing", tunnel_pool_action)):
		push_error("Fishing Sewer auto-unlock should reveal Tunnel Pool as locked until Lv 26. unlocked=%s can_unlock=%s" % [
			str(unlock_runtime.call("_is_action_unlocked", "fishing", tunnel_pool_action)),
			str(unlock_runtime.call("_can_unlock_action", "fishing", tunnel_pool_action))
		])
		quit(1)
		return
	if not sewer_auto_unlock_reveal_faded:
		push_error("Fishing Sewer auto-unlock revealed Tunnel Pool without the preview fade ceremony.")
		quit(1)
		return
	scene.set("auto_unlock_lockpads_enabled", false)

	var advanced_skills := scene.get("skills") as Dictionary
	var advanced_fishing := (advanced_skills.get("fishing", {}) as Dictionary).duplicate(true)
	advanced_fishing["level"] = 11
	advanced_fishing["xp"] = SkillState.xp_for_level(11)
	advanced_skills["fishing"] = advanced_fishing
	scene.set("skills", advanced_skills)
	var advanced_stamina := scene.get("stamina") as Dictionary
	advanced_stamina["fishing"] = float(SkillState.max_stamina(scene, "fishing"))
	scene.set("stamina", advanced_stamina)
	for unlocked_id in ["shallows", "rocks", "dock-edge", "piling-line"]:
		unlock_runtime.call("_mark_action_manually_unlocked", "fishing", unlocked_id)
	test_state.call("_clear_running_activity_for_test_mode")
	scene.set("current_screen", "skill")
	scene.set("selected_skill_id", "fishing")
	scene.set("module_ui_sort_mode", "level")
	scene.set("module_ui_pinned_order", [])
	scene.set("module_ui_collapsed", {})
	scene.set("_last_rendered_screen_key", "")
	var advanced_render_result = navigation.call("_render_screen", false, -1, false)
	if advanced_render_result != null:
		await advanced_render_result
	for _frame in range(20):
		scene.call("_update_ui", 0.016, false)
		await process_frame
	detail_surface.call("_sync_detail_lazy_visible_cards", true, -1)
	var pier_area_card := {}
	for raw_card in (scene.get("action_cards") as Dictionary).values():
		var candidate_area := raw_card as Dictionary
		if bool(candidate_area.get("is_fishing_area", false)) and str(candidate_area.get("area_id", "")) == "pier":
			var candidate_pier_root := candidate_area.get("root", null) as Control
			if candidate_pier_root == null or not is_instance_valid(candidate_pier_root) or not candidate_pier_root.is_inside_tree():
				continue
			pier_area_card = candidate_area
			break
	if pier_area_card.is_empty():
		push_error("Fishing click flow could not find the rendered Pier area card after level 11 unlocks.")
		quit(1)
		return
	var piling_method_card := {}
	for raw_method_card in (pier_area_card.get("method_slots", {}) as Dictionary).values():
		var candidate_method := raw_method_card as Dictionary
		if str(candidate_method.get("action_id", "")) == "piling-line":
			piling_method_card = candidate_method
			break
	var piling_button := piling_method_card.get("method_button", null) as Button
	var piling_image := piling_method_card.get("method_image_hit_control", null) as Control
	if piling_button == null or not is_instance_valid(piling_button) or piling_button.disabled or piling_image == null or not is_instance_valid(piling_image):
		push_error("Fishing click flow could not find an enabled Piling Line button/image hit control.")
		quit(1)
		return
	var piling_click_point := piling_image.get_global_rect().get_center()
	if not bool(scene.call("_input_routing_shell").call("_position_inside_detail_actions_viewport", piling_click_point)):
		push_error("Fishing Piling Line click point is outside the activity viewport: %s rect=%s" % [
			str(piling_click_point),
			str(piling_image.get_global_rect())
		])
		quit(1)
		return
	if (fishing_ui.call("_fishing_method_button_hit", piling_click_point) as Dictionary).is_empty():
		push_error("Fishing Piling Line click point is outside the fishing method hit route: %s rect=%s" % [
			str(piling_click_point),
			str(piling_image.get_global_rect())
		])
		quit(1)
		return
	scene.call("_skill_swipe_activity_surface").call("_clear_skill_swipe_button_suppression")
	var advanced_detail_scroll := scene.get("detail_actions_scroll") as ScrollContainer
	if advanced_detail_scroll != null and advanced_detail_scroll.has_method("prepare_child_tap"):
		advanced_detail_scroll.call("prepare_child_tap")
	root.push_input(_mouse_button_event(piling_click_point, true), true)
	var piling_press_routed := root.is_input_handled()
	root.push_input(_mouse_button_event(piling_click_point, false), true)
	for _frame in range(20):
		scene.call("_update_ui", 0.016, false)
		await process_frame
	if not piling_press_routed:
		push_error("Fishing Piling Line press did not route through the fishing method tile.")
		quit(1)
		return
	if str(scene.get("selected_skill_id")) != "fishing":
		push_error("Fishing Piling Line tap navigated away from fishing to %s." % str(scene.get("selected_skill_id")))
		quit(1)
		return
	if str(scene.get("running_skill_id")) != "fishing" or str(scene.get("running_action_id")) != "piling-line":
		push_error("Fishing Piling Line tap did not start Piling Line. running=%s:%s" % [
			str(scene.get("running_skill_id")),
			str(scene.get("running_action_id"))
		])
		quit(1)
		return
	scene.call("_skill_swipe_activity_surface").set("skill_swipe_tracking", false)
	scene.call("_skill_swipe_activity_surface").call("_clear_skill_swipe_button_suppression")
	scene.call("_input", _screen_touch_event(area_hold_point, true))
	await process_frame
	var horizontal_drag_point := area_hold_point + Vector2(-360, 0)
	scene.call("_input", _screen_drag_event(horizontal_drag_point))
	await process_frame
	if not bool(scene.call("_skill_swipe_activity_surface").get("skill_swipe_tracking")):
		push_error("Fishing area background horizontal drag did not start skill-swipe tracking.")
		quit(1)
		return
	scene.call("_input", _screen_touch_event(horizontal_drag_point, false))
	for _frame in range(120):
		scene.call("_update_ui", 0.016, false)
		if str(scene.get("selected_skill_id")) != "fishing" and not bool(scene.call("_skill_swipe_loading_transition_active")):
			break
		await process_frame
	if str(scene.get("selected_skill_id")) == "fishing":
		push_error("Fishing area background horizontal swipe did not navigate away from fishing.")
		quit(1)
		return
	print("fishing-click-flow-ok")
	await scene._app_lifecycle_runtime().shutdown()
	scene.queue_free()
	await process_frame
	quit(0)
'@ | Set-Content -LiteralPath $testScript -Encoding UTF8

    $runnerArgs = @("--path", $projectRoot, "--script", $testScript)
    if ($VisibleGame) {
        $runnerArgs = @("--visible-game") + $runnerArgs
    } else {
        $runnerArgs = @("--headless") + $runnerArgs
    }
    $output = & $runner @runnerArgs 2>&1
    $output | Out-Host
    Assert-NoUnexpectedGodotErrors $output "fishing click flow" -RequireCleanShutdown
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
    if ($VisibleGame) {
        $visibleLog = Join-Path $testUserDataDir "Godot\app_userdata\Idle Elite\logs\godot.log"
        Assert-True (Test-Path -LiteralPath $visibleLog) "Visible fishing click flow did not create a Godot log."
        $visibleLogText = Get-Content -LiteralPath $visibleLog -Raw
        Assert-True ($visibleLogText -match "fishing-auto-visible-chain-complete" -and $visibleLogText -match "fishing-click-flow-ok") "Visible fishing auto-unlock chain did not report success."
    } else {
        Assert-True (($output -join "`n") -match "fishing-click-flow-ok") "Fishing click flow did not report success."
    }
}
finally {
    Restore-EnvironmentValue "IDLE_ELITE_TEST_USER_DATA_DIR" $previousTestUserDataDir
    Restore-EnvironmentValue "IDLE_ELITE_DISABLE_SAVE_WRITES" $previousDisableSaveWrites
    Restore-EnvironmentValue "IDLE_ELITE_FISHING_CLICK_FLOW_CAPTURE_DIR" $previousCaptureDir
    Restore-EnvironmentValue "IDLE_ELITE_FISHING_CLICK_FLOW_VISIBLE_AUTO_ONLY" $previousVisibleAutoOnly
    $headless = @(Get-HeadlessGodotProcesses | Where-Object { -not $baselineHeadlessProcessIds.ContainsKey([int]$_.ProcessId) })
    if ($headless.Count -gt 0) {
        $headless | Format-Table ProcessId, Name, CommandLine -AutoSize | Out-String | Write-Output
        throw "A headless Godot process is still running after fishing click flow validation."
    }
}
