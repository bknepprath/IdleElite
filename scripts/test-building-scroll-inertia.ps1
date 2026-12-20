# Regression for Building controls handing a drag to the skill list.
$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot "lib\godot-processes.ps1")
$runner = Join-Path $projectRoot "run-godot-safe.ps1"
$testDir = Join-Path $projectRoot ".codex-tmp\building-scroll-inertia"
$testScript = Join-Path $testDir "building_scroll_inertia_test.gd"
New-Item -ItemType Directory -Force -Path $testDir | Out-Null

@'
extends SceneTree

var failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.content_scale_size = Vector2i(1080, 1920)
	root.size = Vector2i(1080, 1920)
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE_SECONDS", "20")
	var scene: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "0")
	for _i in range(900):
		if bool(scene.get("startup_initialized")) and bool(scene.get("save_restore_complete")):
			break
		await process_frame
	scene.call("_test_state_runtime").call("_apply_art_review_test_unlock_all_state")
	scene.set("selected_skill_id", "build")
	scene.set("current_screen", "skill")
	await scene.call("_navigation_shell").call("_render_screen")
	await _frames(60)
	var detail = scene.call("_skill_detail_surface")

	var scroll = detail.detail_actions_scroll
	scroll.scroll_to_vertical(1200, 0.0)
	await _frames(10)
	var start: Vector2 = scroll.get_global_rect().get_center()
	var initial := int(scroll.scroll_vertical)
	var end := start - Vector2(0, 180)
	scroll.handoff_drag_scroll(start, end, 1)
	var release := InputEventScreenTouch.new()
	release.index = 1
	release.position = end
	release.pressed = false
	scroll._input(release)
	print("handoff delta=", scroll.scroll_vertical - initial, " release=", scroll.velocity)
	if scroll.scroll_vertical - initial != 180 or scroll.velocity != 0.0:
		failures.append("A handoff with no subsequent movement must stop at the finger")
	scroll.drag_tracking = true
	scroll.drag_scrolling = true
	scroll.drag_start = start
	scroll.drag_touch_index = 1
	scroll.handoff_drag_scroll(start, end, 1)
	scroll._input(release)
	if scroll.scroll_vertical - initial != 180:
		failures.append("Repeated handoff replayed drag distance")
	scroll.drag_velocity_samples = [{"position": start, "time": Time.get_ticks_msec() / 1000.0 - 0.05}]
	scroll._apply_release_velocity(end)
	if scroll.velocity != 0.0: failures.append("Lift coordinate launched a fling")
	scroll._apply_drag_delta(-300.0)
	scroll.drag_velocity_samples = [{"position": start, "time": Time.get_ticks_msec() / 1000.0}]
	scroll._apply_release_velocity(end)
	print("batched release=", scroll.velocity)
	if absf(scroll.velocity) > scroll.FLICK_MAX_VELOCITY:
		failures.append("Batched input exceeded the flick speed cap")
	scroll.drag_velocity_samples = [{"position": start, "time": Time.get_ticks_msec() / 1000.0 - 0.10}]
	scroll._record_drag_velocity_sample(end)
	scroll._apply_release_velocity(end)
	print("normal release=", scroll.velocity)
	if absf(scroll.velocity - 1800.0) > 100.0:
		failures.append("A measured flick must preserve its speed")
	scroll.drag_velocity_samples = [{"position": start, "time": Time.get_ticks_msec() / 1000.0 - 0.50}]
	scroll._apply_release_velocity(end)
	if scroll.velocity != 0.0:
		failures.append("A stale sample must not launch a flick")
	var now := Time.get_ticks_msec() / 1000.0
	scroll.drag_velocity_samples = [{"position":start, "time":now - 0.020}, {"position":end, "time":now}]
	scroll._apply_release_velocity(end)
	if scroll.velocity > 2401.0: failures.append("Short batch launched a full-speed fling")
	var previous: int = scroll.scroll_vertical
	scroll._process(0.20)
	if scroll.scroll_vertical - previous > 80: failures.append("Frame stall jumped the list")
	scroll.velocity = 0.0
	previous = scroll.scroll_vertical
	scroll._apply_wheel_step(1)
	for i in range(120): scroll._process(1.0 / 60)
	if abs(scroll.scroll_vertical - previous - scroll.WHEEL_STEP) > 2:
		failures.append("Wheel step amplified")
	previous = scroll.scroll_vertical
	for i in range(4): scroll._apply_wheel_step(-1, 0.25)
	for i in range(120): scroll._process(1.0 / 60)
	if abs(scroll.scroll_vertical - previous + scroll.WHEEL_STEP) > 2:
		failures.append("Fractional events counted as whole wheel steps")
	# An activity can yield a touch after translating the press by a pixel.
	# Its new press point must never restart the entire throw.
	scroll.scroll_to_vertical(1200, 0.0)
	scroll.handoff_drag_scroll(start, end, 1)
	scroll.handoff_drag_scroll(start + Vector2(1, 1), end - Vector2(0, 20), 1)
	if scroll.scroll_vertical != 1400: failures.append("Offset handoff replayed the drag")
	scroll.handoff_drag_scroll(start + Vector2(4, 50), end, 2)
	if scroll.scroll_vertical != 1400 or scroll.drag_touch_index != 1:
		failures.append("Another finger stole the gesture during a handoff")
	scroll._input(release)
	# Fling speed must reflect the last movement, including a stop or reversal.
	now = Time.get_ticks_msec() / 1000.0
	scroll.drag_velocity_samples = [{"position":start, "time":now - 0.125}, {"position":end, "time":now - 0.090}]
	scroll._apply_release_velocity(end)
	if scroll.velocity != 0.0: failures.append("Paused finger launched a fling")
	scroll.drag_velocity_samples = [{"position":start, "time":now - 0.120}, {"position":end, "time":now - 0.090}, {"position":end, "time":now}]
	scroll._apply_release_velocity(end)
	if scroll.velocity != 0.0: failures.append("Stationary drag sample restarted the fling")
	var reverse := end + Vector2(0, 48)
	scroll.drag_velocity_samples = [{"position":start, "time":now - 0.120}, {"position":end, "time":now - 0.045}, {"position":reverse, "time":now}]
	scroll._apply_release_velocity(reverse)
	if scroll.velocity > 0.0: failures.append("Release accelerated in the wrong direction")
	scroll.scroll_to_vertical(1200, 0.0)
	await process_frame
	previous = scroll.scroll_vertical
	for burst in range(30): scroll._apply_wheel_step(1)
	print("wheel burst immediate=", scroll.scroll_vertical - previous, " velocity=", scroll.velocity)
	if scroll.scroll_vertical - previous > scroll.WHEEL_MAX_IMMEDIATE_DELTA:
		failures.append("A wheel burst jumped the viewport in a single frame")
	scroll._apply_wheel_step(-1)
	if scroll.velocity >= 0.0: failures.append("Wheel reversal kept old momentum")
	scroll.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	if scroll.velocity != 0.0: failures.append("Old inertia survived losing focus")
	scroll.scroll_to_vertical(1200, 0.0)
	scroll.handoff_drag_scroll(start, end)
	var hover := InputEventMouseMotion.new()
	hover.position = start
	hover.global_position = start
	hover.button_mask = 0
	scroll._input(hover)
	scroll._process(0.016)
	if scroll.drag_tracking or scroll.scroll_vertical != 1380:
		failures.append("A hover after a missed mouse release kept dragging")
	scroll.scroll_to_vertical(1400, 0.0)
	scroll.keep_position_after_row_shrinks()
	scroll.set_max_scroll_override(1304)
	if scroll.scroll_vertical != 1400: failures.append("A shorter activity shifted the last barrier")
	# Check the synthetic limit before the live skill list resynchronizes its
	# own full content height. Include direction reversals in the same frame.
	scroll.scroll_to_vertical(1352, 0.0)
	scroll.scroll_to_vertical(1400, 0.0)
	if scroll.scroll_vertical != 1352: failures.append("Reversal resurrected the old bottom edge")
	scroll.scroll_to_vertical(1250, 0.0)
	if scroll.get_max_scroll_vertical() != 1304: failures.append("The shorter row left extra scroll range")
	scroll.scroll_to_vertical(1400, 0.0)
	if scroll.scroll_vertical != 1304: failures.append("Scrolled beyond the shorter row")
	await _frames(2)
	if scroll.retained_scroll_position != 0: failures.append("A pending layout restored consumed space")
	scene.queue_free()
	await _frames(4)
	for failure in failures:
		print(failure)
	if failures.is_empty(): print("building-scroll-inertia-ok")
	quit(0 if failures.is_empty() else 1)


func _frames(count: int) -> void:
	for _i in range(count):
		await process_frame
'@ | Set-Content -LiteralPath $testScript -Encoding UTF8

$previousUserData = $env:IDLE_ELITE_TEST_USER_DATA_DIR
try {
    $env:IDLE_ELITE_TEST_USER_DATA_DIR = if ($previousUserData) { $previousUserData } else { Join-Path ([IO.Path]::GetTempPath()) ("idle-elite-tier-banner-" + [guid]::NewGuid().ToString("N")) }
    $output = & $runner --headless --path $projectRoot --script "res://.codex-tmp/building-scroll-inertia/building_scroll_inertia_test.gd" 2>&1
    $runExit = $LASTEXITCODE
    $output | ForEach-Object { Write-Host $_ }
    Assert-True ($runExit -eq 0) "Building inertia test exited with $runExit."
    Assert-NoUnexpectedGodotErrors $output "Building inertia" -RequireCleanShutdown
    Assert-True (($output | Out-String) -match "building-scroll-inertia-ok") "Building scroll inertia failed."
} finally {
    if ($null -eq $previousUserData) {
        Remove-Item Env:\IDLE_ELITE_TEST_USER_DATA_DIR -ErrorAction SilentlyContinue
    } else {
        $env:IDLE_ELITE_TEST_USER_DATA_DIR = $previousUserData
    }
}
