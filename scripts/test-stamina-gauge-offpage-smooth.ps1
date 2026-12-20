$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot "lib\godot-processes.ps1")
$runner = Join-Path $projectRoot "run-godot-safe.ps1"
$testDir = Join-Path $projectRoot ".codex-tmp\stamina-gauge-offpage-smooth"
$testScript = Join-Path $testDir "stamina_gauge_offpage_smooth_test.gd"


Assert-True (Test-Path -LiteralPath $runner) "Missing run-godot-safe.ps1."

if (Test-Path -LiteralPath $testDir) {
    Remove-Item -LiteralPath $testDir -Recurse -Force
}
New-Item -ItemType Directory -Path $testDir -Force | Out-Null

$previousTimeout = $env:GODOT_RUN_TIMEOUT_SECONDS
$env:GODOT_RUN_TIMEOUT_SECONDS = "180"

try {
    @'
extends SceneTree

const SkillState := preload("res://scripts/progression/skill_state.gd")
const BOOT_TIMEOUT_FRAMES := 720
const SETTLE_FRAMES := 120
const SAMPLE_FRAMES := 54
const TEST_FRAME_SECONDS := 1.0 / 120.0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("stamina-gauge-offpage-smooth-start")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE_SECONDS", "14")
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

	scene.call("_test_state_runtime")._god_mode_unlock_onboarding_state()
	scene.call("_test_state_runtime")._god_mode_unlock_actions_state()
	scene.set("current_screen", "skill")
	scene.set("selected_skill_id", "build")
	var render_result = scene.call("_navigation_shell").call("_render_screen", false, -1, false)
	if render_result != null:
		await render_result
	var circle := await _wait_for_regen_circle(scene, "build")
	if circle == null:
		_fail("build stamina gauge did not become ready")
		return

	var max_stamina := float(SkillState.host_max_stamina("build", scene))
	_set_skill_stamina(scene, "build", maxf(0.0, max_stamina - 2.0))
	SkillState.host_sync_stamina_bank("build", scene)
	scene.call("_update_ui", 0.0, true)
	await _wait_test_frame()

	scene.set("running_skill_id", "fight")
	scene.set("running_action_id", "push-ups")
	scene.set("action_progress", 0.0)
	scene.set("ui_static_refresh_elapsed", 0.0)
	scene.set("detail_header_gauge_refresh_elapsed", 0.0)

	var changes := 0
	var last_target := float(circle.get("target_value"))
	for _frame in range(SAMPLE_FRAMES):
		await _wait_test_frame()
		var next_target := float(circle.get("target_value"))
		if absf(next_target - last_target) > 0.0001:
			changes += 1
			last_target = next_target

	if str(scene.get("selected_skill_id")) != "build" or str(scene.get("running_skill_id")) != "fight":
		_fail("test setup drifted: selected=%s running=%s" % [str(scene.get("selected_skill_id")), str(scene.get("running_skill_id"))])
		return
	if changes < 3:
		_fail("visible build regen ring updated too slowly while fight was running: changes=%s target=%.4f" % [str(changes), last_target])
		return

	for fps in [30, 60, 90, 120, 144]:
		for full in [false, true]:
			for speed in [1.0, 3.0, 9.6, 24.0]:
				var failure := _check_regen_cycle(scene, circle, fps, full, speed)
				if not failure.is_empty():
					_fail("%s at %d fps, full %s, speed %.1f" % [failure, fps, full, speed])
					return
	# An immediate skill change must not carry a nearly complete lap or an
	# old fade into the new header, even with no intervening frame.
	_set_skill_stamina(scene, "build", 4.0)
	scene.stamina_bank["build"] = 0.0
	circle.sync_for_skill(scene, "build")
	circle._process(1.0 / 60.0)
	_set_skill_stamina(scene, "fight", 3.0)
	scene.stamina_bank["fight"] = SkillState.STAMINA_REGEN_SECONDS * 0.25
	circle.sync_for_skill(scene, "fight", true)
	if circle._completed_ring_opacity() != 0.0 or circle.value != 0.25:
		_fail("switching skills carried a stale stamina ring into the next header")
		return
	# Wrap Hands, a stamina spend and a fractional balance must each be
	# legible on the award frame while the liquid moves independently.
	circle.set_show_decimal(true)
	for pair in [[6.0, "6.0"], [4.75, "4.7"], [0.0, "0.0"]]:
		_set_skill_stamina(scene, "fight", float(pair[0]))
		circle._process(1.0 / 60.0)
		var parts: Dictionary = circle._stamina_display_number_parts()
		if str(parts.main) + str(parts.suffix) != str(pair[1]) or is_equal_approx(circle.displayed_current, float(pair[0])):
			_fail("the balance should update immediately while the liquid eases")
			return
	# Both values display the same whole number. The candy pattern uses the
	# unrounded balance, even when the gauge was already at capacity.
	var cap: int = SkillState.max_stamina(scene, "fight")
	for extra in [0.0, 0.25, 0.0, 15.0, 0.5, 0.0]:
		_set_skill_stamina(scene, "fight", cap + extra)
		circle.sync_for_skill(scene, "fight")
		circle._process(1.0 / 60.0)
		if circle.candy_overfilled != (extra > 0.0) or circle.value != 1.0 or circle.current != cap + floori(extra):
			_fail("candy overfill should follow the unrounded balance")
			return
	# Allow the preceding Building-to-Fighting color transition to settle.
	for tick in range(90): circle._process(1.0 / 60.0)
	if circle.is_processing():
		_fail("full gauge did not return to idle")
		return
	_set_skill_stamina(scene, "fight", cap - 0.96)
	scene.stamina_bank["fight"] = 0.0
	circle.sync_for_skill(scene, "fight")
	if circle.value != 0.0 or circle._completed_ring_opacity() != 1.0:
		_fail("a sleeping full gauge must begin the handoff on the spend frame")
		return
	circle._process(1.0 / 60.0)
	if circle._completed_ring_opacity() >= 1.0:
		_fail("the completed lap held for an extra frame after waking up")
		return
	circle.set_value(0.0, true)
	circle.set_value(0.0005)
	for i in range(120): circle._process(1.0 / 120.0)
	if circle.value != 0.0005:
		_fail("the first fraction of a pixel was dropped")
		return
	circle.set_value(1.0, true)
	circle.set_value(0.005)
	circle._process(0.05)
	circle.set_value(1.0)
	for i in range(120): circle._process(1.0 / 60.0)
	if circle.value != 1.0 or circle.is_processing():
		_fail("a refill during a reset must settle at full and stop processing")
		return
	print("stamina-ring-motion-ok")
	print("stamina-gauge-offpage-smooth-ok changes=%s target=%.4f" % [str(changes), last_target])
	quit(0)


func _check_regen_cycle(scene: Node, circle, fps: int, start_full: bool, speed: float) -> String:
	# The real bank runs every frame. UI refreshes, including a forced
	# refresh at a reward, must not stop or restart either part of the reset.
	var dt := 1.0 / fps
	var period := SkillState.STAMINA_REGEN_SECONDS
	var capacity: int = SkillState.max_stamina(scene, "build")
	var elapsed := 0.0
	var last_opacity := 1.0
	var fading_frames := 0
	var amount := 4.0
	circle.set_value(0.0, true)
	_set_skill_stamina(scene, "build", capacity if start_full else amount)
	scene.stamina_bank["build"] = 0.0 if start_full else period - 0.5 * dt * speed
	circle.sync_for_skill(scene, "build", true)
	var last_phase: float = circle.value
	var last_liquid: float = circle.displayed_current
	if start_full:
		_set_skill_stamina(scene, "build", amount)
	var refresh := 0.0
	var laps := 0
	for frame in range(fps + 1):
		var step := dt if frame != (fps >> 2) else dt * 2.25
		elapsed += step
		refresh += step
		scene._action_runtime()._bank_stamina_regen("build", speed * step, capacity)
		var phase: float = scene.stamina_bank["build"] / period
		var crossed: bool = phase < last_phase
		if refresh >= 0.05 or frame == 1:
			circle.sync_for_skill(scene, "build", frame == 1)
			refresh = 0.0
		circle._process(step)
		var opacity: float = circle._completed_ring_opacity()
		if not is_equal_approx(float(circle.value), phase): return "the moving tip diverged from live progress"
		if opacity < 0.0 or opacity > 1.0: return "fade left its range"
		var balance: float = scene.stamina["build"]
		if circle._stamina_display_number_parts().main != str(floori(balance)):
			return "stamina count did not change with the crossing"
		var liquid: float = circle.displayed_current
		if liquid < minf(last_liquid, balance) or liquid > maxf(last_liquid, balance):
			return "liquid overshot the current balance"
		if frame <= 1 and (liquid == balance or liquid == last_liquid):
			return "liquid snapped or stalled during a reset"
		last_liquid = liquid
		if crossed:
			laps += 1
			if opacity != 1.0: return "the completed ring did not reach full coverage"
		else:
			if circle.value <= last_phase: return "the new stroke stalled or moved backward"
			if opacity > last_opacity: return "the old lap flashed back on"
			if last_opacity > 0.0 and opacity == last_opacity: return "fade paused"
			if last_opacity - opacity > 1.51 * step / circle.REGEN_FADE_SECONDS: return "abrupt change in coverage"
			if opacity > 0.0: fading_frames += 1
		if not circle.is_processing(): return "the live ring went to sleep between samples"
		last_phase = phase
		last_opacity = opacity
		if elapsed >= 0.42:
			if laps != 1 or fading_frames < 3 or opacity > 0.0: return "incomplete ring handoff"
			break
	_set_skill_stamina(scene, "build", capacity)
	scene.stamina_bank["build"] = 0.0
	circle.sync_for_skill(scene, "build", true)
	circle._process(dt)
	if circle.value != 1.0 or circle._completed_ring_opacity() > 0.0 or circle.is_processing():
		return "a full stamina gauge must stay solid and sleep"
	return ""


func _wait_for_regen_circle(scene: Node, skill_id: String) -> Control:
	for _frame in range(SETTLE_FRAMES * 3):
		await _wait_test_frame()
		if str(scene.get("current_screen")) != "skill" or str(scene.get("selected_skill_id")) != skill_id:
			continue
		var circle := scene._skill_detail_surface().detail_regen_circle as Control
		if circle != null and circle.is_inside_tree() and circle.visible:
			return circle
	return null


func _set_skill_stamina(scene: Node, skill_id: String, value: float) -> void:
	var stamina := scene.get("stamina") as Dictionary
	stamina[skill_id] = value
	scene.set("stamina", stamina)


func _wait_for_boot_ready(scene: Node) -> bool:
	for _frame in range(BOOT_TIMEOUT_FRAMES):
		await _wait_test_frame()
		if not is_instance_valid(scene):
			return false
		var queue := scene.get("boot_detail_render_queue") as Array
		if (
			bool(scene.get("startup_initialized"))
			and not bool(scene.get("boot_detail_render_in_progress"))
			and not bool(scene.get("boot_detail_scroll_locked"))
			and (queue == null or queue.is_empty())
		):
			return true
	return false


func _wait_test_frame() -> void:
	await process_frame
	await create_timer(TEST_FRAME_SECONDS, true, false, true).timeout


func _fail(message: String) -> void:
	push_error("stamina-gauge-offpage-smooth-fail: %s" % message)
	quit(1)
'@ | Set-Content -LiteralPath $testScript -Encoding UTF8

    $output = & $runner --headless --path $projectRoot --script $testScript 2>&1
    $output | Out-Host
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
    Assert-NoUnexpectedGodotErrors $output "stamina gauge off-page smooth validation"
    $successLine = @($output | Select-String -SimpleMatch "stamina-gauge-offpage-smooth-ok")
    if ($successLine.Count -eq 0) {
        throw "Stamina gauge off-page smooth test did not report success."
    }
}
finally {
    if ($null -eq $previousTimeout) {
        Remove-Item Env:GODOT_RUN_TIMEOUT_SECONDS -ErrorAction SilentlyContinue
    }
    else {
        $env:GODOT_RUN_TIMEOUT_SECONDS = $previousTimeout
    }
}
