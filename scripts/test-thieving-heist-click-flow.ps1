$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot "lib\godot-processes.ps1")
$runner = Join-Path $projectRoot "run-godot-safe.ps1"
$testDir = Join-Path $projectRoot ".codex-tmp\thieving-heist-click-flow"
$testScript = Join-Path $testDir "thieving_heist_click_flow.gd"

# run-godot-safe.ps1 gives every headless run its own user data folder, so this
# test never sees the real desktop save and must not copy, restore or delete it.

Assert-True (Test-Path -LiteralPath $runner) "Missing run-godot-safe.ps1."

New-Item -ItemType Directory -Path $testDir -Force | Out-Null

$previousTimeout = $env:GODOT_RUN_TIMEOUT_SECONDS
$env:GODOT_RUN_TIMEOUT_SECONDS = "180"

try {
    @'
extends SceneTree

const SkillState := preload("res://scripts/progression/skill_state.gd")

const BOOT_TIMEOUT_FRAMES := 720
const TARGET_HEIST_ID := "complimentary_spoon"

var failed := false
var pinned := OS.get_cmdline_user_args().has("pinned")
var touch := pinned or OS.get_cmdline_user_args().has("touch")


func _init() -> void:
	call_deferred("_run")


func _mouse_button_event(point: Vector2, pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = point
	event.global_position = point
	return event


func _send_button(point: Vector2, pressed: bool, canceled := false, index := 0) -> void:
	if touch:
		var event := InputEventScreenTouch.new()
		event.position = point
		event.index = index
		event.pressed = pressed
		event.canceled = canceled
		root.push_input(event, true)
		if index == 0:
			var echo := _mouse_button_event(point, pressed)
			echo.device = InputEvent.DEVICE_ID_EMULATION
			echo.canceled = canceled
			root.push_input(echo, true)
	else:
		var event := _mouse_button_event(point, pressed)
		event.canceled = canceled
		root.push_input(event, true)


func _send_motion(point: Vector2, movement: Vector2) -> void:
	if touch:
		var event := InputEventScreenDrag.new()
		event.position = point
		event.relative = movement
		root.push_input(event, true)
	else:
		var event := InputEventMouseMotion.new()
		event.position = point
		event.global_position = point
		event.relative = movement
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(event, true)


# A canceled drag can still flick the list. Aim at the live button again
# so later gestures can't pass or fail by hitting the bottom controls.
func _steal_point(scene: Node, button: Button) -> Vector2:
	var routing = scene._input_routing_shell()
	var scroll = scene.content_scroll if pinned else scene._skill_detail_surface().detail_actions_scroll
	for attempt in range(16):
		if not is_instance_valid(button) or not button.is_visible_in_tree() or button.disabled:
			_fail("STEAL disappeared or became disabled while positioning a tap")
			return Vector2.INF
		var point := button.get_global_rect().get_center()
		if not routing._position_inside_bottom_interactive_ui(point):
			if not routing._position_inside_detail_actions_viewport(point):
				_fail("STEAL is outside the activity viewport at %s" % str(point))
				return Vector2.INF
			return point
		scroll.scroll_to_vertical(scroll.scroll_vertical + 120, 0.0)
		for _frame in range(4):
			await process_frame
	_fail("Could not scroll STEAL clear of the bottom bars")
	return Vector2.INF


func _tap_with_movement(scene: Node, point: Vector2, success: bool) -> void:
	_send_button(point, true)
	await process_frame
	for offset in [Vector2(3, 1), Vector2(6, 0), Vector2(2, 1)]:
		point += offset
		_send_motion(point, offset)
		await process_frame
	# Pick a reproducible roll without altering the live heist or its odds.
	var heist: Dictionary = scene.thieving_state.heist_def(TARGET_HEIST_ID)
	var chance: float = scene._thieving_surface()._thieving_heist_success_chance(heist)
	for trial_seed in range(1, 1000):
		seed(trial_seed)
		if (randf() * 100.0 <= chance) == success:
			seed(trial_seed)
			break
	_send_button(point, false)
	for _frame in range(15):
		await process_frame


func _swipe_during_reward(scene: Node, card: Dictionary, expected_xp: int) -> void:
	var canvas: CanvasLayer = scene._fishing_ui_surface()._fishing_collection_canvas()
	var source := card.root as Control
	# Leave once during the flight and once while the completed card is fading.
	for attempt in range(100):
		if not is_instance_valid(source): break
		if touch and canvas.has_node("HeistReward"): break
		if not touch and source.clip_contents and source.modulate.a < 1.0: break
		await create_timer(0.06).timeout
	var flight := canvas.get_node_or_null("HeistReward") as Control
	if not is_instance_valid(source) or (touch and flight == null) or (not touch and not source.clip_contents):
		_fail("Heist did not reach the expected animation phase")
		return
	var swipe = scene._skill_swipe_activity_surface()
	var point := Vector2(818, 562)
	_send_button(point, true)
	await process_frame
	var step := Vector2(-40, 0)
	for count in range(14):
		point += step
		_send_motion(point, step)
		await process_frame
		if touch and count == 6:
			if not is_instance_valid(flight) or absf(flight.position.x) < 100.0 or absf(flight.position.x - swipe.skill_swipe_drag_offset_x) > 1.0:
				_fail("The trophy and XP did not travel with Thieving")
				return
	_send_button(point, false)
	await create_timer(0.60).timeout
	if scene.selected_skill_id != "build" or canvas.has_node("HeistReward"):
		_fail("The trophy remained visible outside Thieving or blocked navigation")
		return
	var scroll = scene._skill_detail_surface().detail_actions_scroll
	var destination := int(scroll.scroll_vertical)
	await create_timer(1.1).timeout
	if scene.selected_skill_id != "build" or int(scroll.scroll_vertical) != destination:
		_fail("The completed heist moved a different skill")
		return
	if int(scene.skills.thieving.xp) != expected_xp or not scene.thieving_state.pending_trophy_reward_float.is_empty():
		_fail("Switching skills changed the reward or left it pending")
		return
	print("heist-navigation-ok phase=", "flight" if touch else "fade")


func _run() -> void:
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE_SECONDS", "14")
	# A headless window is 64 x 64 and the layout that follows from it puts the
	# heist button under the bottom bar. Lay the game out as a phone does.
	root.content_scale_size = Vector2i(1080, 1920)
	root.size = Vector2i(1080, 1920)
	var packed := load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		_fail("main scene did not load")
		return
	var scene := packed.instantiate()
	root.add_child(scene)
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "0")
	if not await _wait_for_boot_ready(scene):
		_fail("boot did not become ready")
		return

	# These used to live on main.gd; each now belongs to the runtime or surface named here.
	scene.call("_save_runtime").call("_clear_pending_save_restore_work")
	scene.call("_save_runtime").call("_init_state")
	# Level 8 arrives all at once here; without this the automatic lock openings
	# for every activity below it run their ceremonies under the click.
	scene.set("auto_unlock_lockpads_enabled", false)
	scene.set("current_screen", "skill")
	scene.set("selected_skill_id", "thieving")
	# This run has its own empty profile, so the game starts in the tutorial, which
	# takes every tap that is not on its starter activity. Finish it the way the
	# other tests do.
	scene.call("_test_state_runtime")._god_mode_unlock_onboarding_state()
	scene.module_ui_runtime.reset()
	var skills := scene.get("skills") as Dictionary
	var thieving := (skills.get("thieving", {}) as Dictionary).duplicate(true)
	thieving["xp"] = SkillState.xp_for_level(8)
	thieving["level"] = 8
	skills["thieving"] = thieving
	scene.set("skills", skills)
	SkillState.recalculate_level(scene, "thieving")
	scene.thieving_state.ensure_all_trophy_state()
	scene.call("_hub_runtime").sync_trophy_level_from_thieving()
	scene.call("_test_state_runtime")._clear_running_activity_for_test_mode()
	var render_result = scene.call("_navigation_shell").call("_render_screen", false, -1, false)
	if render_result != null:
		await render_result
	for _frame in range(40):
		await process_frame
	scene.call("_skill_detail_surface").call("_detail_lazy_mount_thieving_heists_sync", true)
	for _frame in range(10):
		await process_frame

	var card_key := "thieving_heist:%s" % TARGET_HEIST_ID
	if pinned:
		scene.module_ui_runtime.pinned_order = [card_key]
		scene.current_screen = "pinned"
		await scene._navigation_shell()._render_screen(false, -1, false)
		for _frame in range(12):
			await process_frame
		card_key = scene._navigation_shell()._pinned_page_card_key(card_key)
	var cards := scene.get("action_cards") as Dictionary
	if not cards.has(card_key):
		_fail("rendered heist action card was not registered")
		return
	var card := cards.get(card_key, {}) as Dictionary
	var button := card.get("button") as Button
	if button == null or not is_instance_valid(button):
		_fail("rendered heist card has no button")
		return
	if button.disabled:
		_fail("rendered heist STEAL button is disabled")
		return
	for _frame in range(20):
		await process_frame
	var click_point := Vector2.INF

	var xp_before := int(scene.skills.thieving.xp)
	# Crossing either drag threshold cancels, even on a return to the button.
	for away in [Vector2(0, -85), Vector2(85, 0)]:
		click_point = await _steal_point(scene, button)
		if failed: return
		_send_button(click_point, true)
		await process_frame
		if scene._thieving_surface()._pressed_heist_button != button:
			_fail("Drag did not start on STEAL")
			return
		_send_motion(click_point + away, away)
		await process_frame
		_send_motion(click_point, -away)
		await process_frame
		_send_button(click_point, false)
		await create_timer(0.7).timeout
		if not is_instance_valid(button) or not button.is_visible_in_tree():
			_fail("Lost STEAL after cancelling a drag")
			return
		if int(scene.skills.thieving.xp) != xp_before or button.disabled:
			_fail("A drag across STEAL triggered a heist")
			return
	click_point = await _steal_point(scene, button)
	if failed: return
	_send_button(click_point, true)
	await process_frame
	if scene._thieving_surface()._pressed_heist_button != button:
		_fail("Canceled press did not start on STEAL")
		return
	if touch:
		_send_button(click_point, false, false, 1)
		await process_frame
	_send_button(click_point, false, true)
	await process_frame
	if int(scene.skills.thieving.xp) != xp_before or button.disabled:
		_fail("A canceled press or a second finger triggered a heist")
		return

	click_point = await _steal_point(scene, button)
	if failed: return
	await _tap_with_movement(scene, click_point, false)
	var trophy: Dictionary = scene.thieving_state.ensure_trophy_state(TARGET_HEIST_ID)
	var jailed_until := int(trophy.get("cooldown_until_unix", 0))
	if int(scene.skills.thieving.xp) != xp_before + 50 or trophy.stolen or jailed_until <= scene._unix_now():
		_fail("Expected exactly one failed spoon attempt with 50 XP and one cooldown")
		return
	card = scene.action_cards.get(card_key, {})
	button = card.get("button") as Button
	var jail := card.get("jail_overlay") as Control
	if not is_instance_valid(button) or not button.disabled or not is_instance_valid(jail) or not jail.is_visible_in_tree():
		_fail("Failed attempt left STEAL enabled or the jail countdown hidden")
		return
	var jail_point := jail.get_global_rect().get_center()
	_send_button(jail_point, true)
	_send_button(jail_point, false)
	await process_frame
	if int(scene.thieving_state.trophies[TARGET_HEIST_ID].cooldown_until_unix) != jailed_until - 1:
		_fail("A real tap must remove one second from jail, including with mouse emulation")
		return
	# Skip the rest of the minute. Exercise the final tap, then retry normally.
	scene.thieving_state.trophies[TARGET_HEIST_ID].cooldown_until_unix = scene._unix_now() + 1
	_send_button(jail_point, true)
	_send_button(jail_point, false)
	await create_timer(0.33).timeout
	if jail.is_visible_in_tree() or button.disabled or int(scene.skills.thieving.xp) != xp_before + 50:
		_fail("Jail did not clear cleanly for the next attempt")
		return
	click_point = await _steal_point(scene, button)
	if failed: return
	await _tap_with_movement(scene, click_point, true)
	trophy = scene.thieving_state.ensure_trophy_state(TARGET_HEIST_ID)
	if not trophy.stolen or int(trophy.cooldown_until_unix) != 0 or int(scene.skills.thieving.xp) != xp_before + 300:
		_fail("Expected one 250 XP spoon after one 50 XP failure")
		return
	if pinned:
		await create_timer(5.75).timeout
		if not scene.thieving_state.pending_trophy_reward_float.is_empty() or scene.action_cards.has(card_key) or scene.action_card_keys.has(card_key) or not scene.module_ui_runtime.pinned_order.is_empty():
			_fail("The completed heist remained on the pinned page after the trophy flight")
			return
	else:
		await _swipe_during_reward(scene, card, xp_before + 300)
		if failed: return
	var source := "pinned" if pinned else ("touch" if touch else "mouse")
	print("thieving-heist-click-flow-ok ", source, " jail=50 retry=250")
	await scene._app_lifecycle_runtime().shutdown()
	scene.queue_free()
	await process_frame
	quit(0)


func _wait_for_boot_ready(scene: Node) -> bool:
	for _frame in range(BOOT_TIMEOUT_FRAMES):
		var queue = scene.get("boot_detail_render_queue")
		if (
			bool(scene.get("startup_initialized"))
			and not bool(scene.get("boot_detail_render_in_progress"))
			and not bool(scene.get("boot_detail_scroll_locked"))
			and (queue == null or (queue is Array and (queue as Array).is_empty()))
		):
			return true
		await process_frame
	return false


func _fail(message: String) -> void:
	if failed:
		return
	failed = true
	push_error(message)
	quit(1)
'@ | Set-Content -LiteralPath $testScript -Encoding UTF8

    foreach ($pointer in @("mouse", "touch", "pinned")) {
        $before = Get-HeadlessGodotProcesses
        $output = & $runner --path $projectRoot --script $testScript '--' $pointer 2>&1
        $exitCode = $LASTEXITCODE
        $output | ForEach-Object { Write-Output $_ }
        Assert-NoUnexpectedGodotErrors -Output $output -Context "Thieving heist click flow test"
        Assert-True ($exitCode -eq 0) "Thieving heist click flow test exited with code $exitCode."
        Assert-True (($output -join "`n") -match "thieving-heist-click-flow-ok $pointer") "Thieving heist click flow test did not report success."
        $after = Get-HeadlessGodotProcesses
        $beforeIds = @($before | ForEach-Object { $_.ProcessId })
        $leftovers = @($after | Where-Object { $beforeIds -notcontains $_.ProcessId })
        $testLeftovers = @($leftovers | Where-Object { $_.CommandLine -match 'thieving_heist_click_flow\.gd' })
        $leftoverIds = (@($testLeftovers | ForEach-Object { [string]$_.ProcessId }) -join ', ')
        Assert-True ($testLeftovers.Count -eq 0) "Headless Godot process left behind after Thieving heist click flow test: $leftoverIds"
    }
}
finally {
    if ($null -eq $previousTimeout) {
        Remove-Item Env:\GODOT_RUN_TIMEOUT_SECONDS -ErrorAction SilentlyContinue
    } else {
        $env:GODOT_RUN_TIMEOUT_SECONDS = $previousTimeout
    }
}
