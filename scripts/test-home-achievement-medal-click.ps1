$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot "lib\godot-processes.ps1")

$runner = Join-Path $projectRoot "run-godot-safe.ps1"
$testDir = Join-Path $projectRoot ".codex-tmp\home-achievement-medal-click"
$testScript = Join-Path $testDir "home_achievement_medal_click.gd"
$capturePath = Join-Path $testDir "home-achievement-medal-popover.png"

Assert-True (Test-Path -LiteralPath $runner) "Missing run-godot-safe.ps1."

if (Test-Path -LiteralPath $testDir) {
    Remove-Item -LiteralPath $testDir -Recurse -Force
}
New-Item -ItemType Directory -Path $testDir -Force | Out-Null

$previousTimeout = $env:GODOT_RUN_TIMEOUT_SECONDS
$previousCapturePath = $env:IDLE_ELITE_HOME_ACHIEVEMENT_MEDAL_CLICK_PNG
$env:GODOT_RUN_TIMEOUT_SECONDS = "120"
$env:IDLE_ELITE_HOME_ACHIEVEMENT_MEDAL_CLICK_PNG = $capturePath

$baselineHeadlessProcessIds = @{}
foreach ($process in @(Get-HeadlessGodotProcesses)) {
    $baselineHeadlessProcessIds[[int]$process.ProcessId] = $true
}

try {
    @'
extends SceneTree

const BOOT_TIMEOUT_FRAMES := 720
const AchievementPresentation := preload("res://scripts/achievements/presentation.gd")
const MasteryState := preload("res://scripts/progression/mastery_state.gd")

var failures: Array[String] = []
var watchdog_frames := 0


func _init() -> void:
	process_frame.connect(_watchdog)
	call_deferred("_run")


func _watchdog() -> void:
	watchdog_frames += 1
	if watchdog_frames > BOOT_TIMEOUT_FRAMES * 2:
		_fail("home achievement medal click smoke timed out")


func _run() -> void:
	print("home-achievement-medal-click-start")
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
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
	if not await _wait_for_boot_hidden(scene):
		_fail("boot splash did not hide before home achievement medal test")
		return
	scene.call("_achievement_overlay_surface").call("_close_offline_summary_overlay")
	scene.call("_test_state_runtime")._god_mode_unlock_onboarding_state()
	scene.call("_test_state_runtime")._god_mode_max_skills_state()
	scene.call("_test_state_runtime")._god_mode_unlock_actions_state()
	scene.call("_test_state_runtime")._god_mode_max_medals_state()
	scene.call("_navigation_shell").call("_show_home")
	if not await _wait_for_home_medals(scene):
		_fail("home medals did not become visible")
		return

	var icon := _first_visible_home_medal_icon(scene)
	if icon == null:
		_fail("no visible home medal icon found")
		return
	if not _check_elite_medal_geometry(icon):
		return
	var elite_platinum_state := {"test": {"xp": MasteryState.xp_for_level(14), "level": 14}}
	if MasteryState.is_maxed(elite_platinum_state, "test", 20):
		_fail("Elite Platinum must remain progressable below level 20")
		return
	var featured_icon := (scene.call("_achievement_overlay_surface") as Object).get("achievement_best_medal") as TextureRect
	if (
		featured_icon == null
		or not is_instance_valid(featured_icon)
		or not featured_icon.visible
		or not featured_icon.is_visible_in_tree()
	):
		_fail("no visible featured achievement medal icon found")
		return
	var home_page := scene.get("home_page") as Control
	var skills_page := scene.get("skills_page") as Control
	if home_page == null or not home_page.is_visible_in_tree():
		_fail("home page was not visible before medal click")
		return
	if skills_page != null and skills_page.visible:
		_fail("skills page should be hidden while the home medal strip is visible")
		return

	if not await _click_icon_expect_home_popover(scene, featured_icon, home_page, "featured home medal"):
		return
	(scene.call("_achievement_overlay_surface") as Object).call("_hide_achievement_medal_popovers")
	await process_frame
	if not await _check_medal_stack(scene, icon, home_page):
		return
	await scene._app_lifecycle_runtime().shutdown()
	scene.queue_free()
	await process_frame
	if failures.is_empty():
		print("home-achievement-medal-click-ok")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _check_medal_stack(scene: Node, first: TextureRect, home_page: Control) -> bool:
	var strip = first.get_parent()
	var icons: Array = strip.medal_icons
	var initial: Array[Rect2] = []
	for icon: TextureRect in icons:
		var rect := icon.get_global_rect()
		if strip.icon_at(rect.get_center()) != icon:
			_fail("a medal center was not selectable")
			return false
		initial.append(rect)
	var end: int = strip.rows[0].y
	if end < 3 or end >= icons.size() or not initial[0].intersects(initial[1]) or not initial[0].intersects(initial[end]):
		_fail("earned medals should overlap horizontally and vertically")
		return false
	var mid := end >> 1
	var start := initial[mid].get_center()
	scene.call("_input", _mouse_button_event(start, true))
	scene.call("_input", _mouse_button_event(start + Vector2(0, -90), false))
	if strip.selected != -1 or is_instance_valid(scene._achievement_overlay_surface().medal_popover):
		_fail("a drag starting on a medal opened a card")
		return false
	for index in [0, mid, end - 1]:
		var icon: TextureRect = icons[index]
		if not await _click_icon_expect_home_popover(scene, icon, home_page, "skill row medal %d" % index):
			return false
		var popup := _single_visible_medal_popover(scene)
		if strip.selected != index or icon.scale.x <= 1.0 or icon.z_index < 1 or popup.get_global_rect().intersects(strip.get_global_rect()):
			_fail("the selected medal must lift clear of the others with its row still visible")
			return false
		var bounds: Rect2 = strip.get_global_rect().grow(1.0)
		for other: TextureRect in icons:
			if not bounds.encloses(other.get_global_rect()):
				_fail("opening a medal pushed an icon past the strip")
				return false
			if other != icon and icon.get_global_rect().grow(4.0).intersects(other.get_global_rect()):
				_fail("a neighboring medal still covered the selection")
				return false
		if index == mid and (
			icons[mid - 1].get_global_rect().position.x >= initial[mid - 1].position.x
			or icons[mid + 1].get_global_rect().position.x <= initial[mid + 1].position.x
		):
			_fail("the medals around a selection did not move apart")
			return false
	if not await _capture_if_possible():
		print("home-achievement-medal-click-capture skipped")
	# A desktop press also emits a touch. The matching mouse press must
	# not dismiss the open card and immediately re-open it on release.
	var point: Vector2 = icons[end - 1].get_global_rect().get_center()
	for down in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = point
		touch.pressed = down
		root.push_input(touch, true)
		root.push_input(_mouse_button_event(point, down), true)
		await process_frame
	await create_timer(0.26).timeout
	if strip.selected != -1 or _single_visible_medal_popover(scene, false) != null:
		_fail("a second tap on the same medal should dismiss its card")
		return false
	for i in icons.size():
		if initial[i] != icons[i].get_global_rect() or icons[i].z_index != 0:
			_fail("medal sizes or positions drifted after selection")
			return false
	return true


func _check_elite_medal_geometry(icon: TextureRect) -> bool:
	var strip := icon.get_parent() as Control
	if strip == null or not strip.has_method("_layout_icons"):
		_fail("home medal icon was not attached to its production strip")
		return false
	var original_level := int(icon.get_meta("achievement_medal_level", 0))
	icon.set_meta("achievement_medal_level", 8)
	strip.call("_layout_icons")
	var normal_size := icon.size.x
	icon.set_meta("achievement_medal_level", 14)
	strip.call("_layout_icons")
	if not is_equal_approx(icon.size.x, normal_size * AchievementPresentation.ELITE_MEDAL_DISPLAY_SCALE):
		_fail("plain elite medal did not use the shared display scale")
		return false
	for winged_level in [9, 10, 19, 20]:
		icon.set_meta("achievement_medal_level", winged_level)
		strip.call("_layout_icons")
		if not is_equal_approx(icon.size.x, normal_size * AchievementPresentation.mastery_medal_display_scale(winged_level)):
			_fail("winged medal %s did not size from its center body" % winged_level)
			return false
	icon.set_meta("achievement_medal_level", original_level)
	strip.call("_layout_icons")
	return true


func _wait_for_boot_ready(scene: Node) -> bool:
	for _frame in range(BOOT_TIMEOUT_FRAMES):
		await process_frame
		if not is_instance_valid(scene):
			return false
		var queue := scene.get("boot_detail_render_queue") as Array
		if (
			scene.get("startup_initialized") == true
			and scene.get("boot_detail_render_in_progress") != true
			and scene.get("boot_detail_scroll_locked") != true
			and (queue == null or queue.is_empty())
		):
			return true
	return false


func _wait_for_boot_hidden(scene: Node) -> bool:
	for _frame in range(BOOT_TIMEOUT_FRAMES):
		await process_frame
		var overlay := scene.get("boot_warmup_overlay") as Control
		if scene.get("boot_warmup_active") != true and (overlay == null or not overlay.visible or overlay.modulate.a <= 0.01):
			return true
	return false


func _wait_for_home_medals(scene: Node) -> bool:
	for _frame in range(240):
		scene.call("_update_ui", 0.016, false)
		await process_frame
		if scene._input_routing_shell()._modal_blocks_background_input(): continue
		if _first_visible_home_medal_icon(scene) != null and _visible_featured_home_medal_icon(scene) != null:
			return true
	return false


func _visible_featured_home_medal_icon(scene: Node) -> TextureRect:
	var featured_icon := (scene.call("_achievement_overlay_surface") as Object).get("achievement_best_medal") as TextureRect
	if (
		featured_icon != null
		and is_instance_valid(featured_icon)
		and featured_icon.visible
		and featured_icon.is_visible_in_tree()
		and int(featured_icon.get_meta("achievement_medal_level", 0)) > 0
		and not str(featured_icon.get_meta("achievement_skill_id", "")).is_empty()
	):
		return featured_icon
	return null


func _first_visible_home_medal_icon(scene: Node) -> TextureRect:
	var achievement_surface := scene.call("_achievement_overlay_surface") as Object
	var icon_rows_by_skill := achievement_surface.get("achievement_medal_slot_icons") as Dictionary
	if icon_rows_by_skill == null:
		return null
	for raw_skill_id in icon_rows_by_skill.keys():
		var rows := icon_rows_by_skill.get(raw_skill_id, []) as Array
		for raw_row in rows:
			var row := raw_row as Array
			for raw_icon in row:
				var icon := raw_icon as TextureRect
				if (
					icon != null
					and is_instance_valid(icon)
					and icon.visible
					and icon.is_visible_in_tree()
					and int(icon.get_meta("achievement_medal_level", 0)) > 0
				):
					return icon
	return null


func _single_visible_medal_popover(scene: Node, record_failure := true) -> Control:
	var visible_popovers: Array[Control] = []
	for raw_popover in scene.get_tree().get_nodes_in_group("achievement_medal_popovers"):
		var popover := raw_popover as Control
		if popover != null and is_instance_valid(popover) and popover.visible and popover.is_visible_in_tree():
			visible_popovers.append(popover)
	if visible_popovers.size() != 1:
		if record_failure:
			_record("expected exactly one visible medal popover, found %s" % visible_popovers.size())
		return null
	return visible_popovers[0]


func _click_icon_expect_home_popover(scene: Node, icon: TextureRect, home_page: Control, context: String) -> bool:
	if int(icon.get_meta("achievement_medal_level", 0)) <= 0:
		_fail("%s missing achievement_medal_level metadata" % context)
		return false
	var click_point := icon.get_global_rect().get_center()
	scene.call("_input", _mouse_button_event(click_point, true))
	await process_frame
	scene.call("_input", _mouse_button_event(click_point, false))
	var strip = icon.get_parent()
	if strip.has_method("_layout_icons") and (strip.motion == null or not strip.motion.is_running()):
		_fail("%s should begin animating on release" % context)
		return false
	await create_timer(0.30).timeout
	for _frame in range(8):
		scene.call("_update_ui", 0.016, false)
		await process_frame
	var popover := _single_visible_medal_popover(scene)
	if popover == null:
		_fail("%s click did not create a visible popover" % context)
		return false
	var labels := popover.find_children("*", "Label", true, false)
	if labels.is_empty() or labels.front().text != icon.get_meta("achievement_action_name"):
		_fail("%s showed details for a different activity" % context)
		return false
	if popover.get_parent() != home_page:
		_fail("%s popover parent was %s instead of home_page" % [context, str(popover.get_parent())])
		return false
	if not popover.get_global_rect().has_point(popover.get_global_rect().get_center()):
		_fail("%s popover global rect was invalid" % context)
		return false
	return true


func _mouse_button_event(point: Vector2, pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = point
	event.global_position = point
	return event


func _capture_if_possible() -> bool:
	var capture_path := OS.get_environment("IDLE_ELITE_HOME_ACHIEVEMENT_MEDAL_CLICK_PNG")
	if capture_path.is_empty():
		return false
	if DisplayServer.get_name() == "headless":
		return false
	await process_frame
	var texture := root.get_texture()
	if texture == null:
		return false
	var image := texture.get_image()
	if image == null or image.is_empty():
		return false
	var result := image.save_png(capture_path)
	if result == OK:
		print("home-achievement-medal-click-capture path=%s size=%sx%s" % [
			capture_path,
			image.get_width(),
			image.get_height()
		])
		return true
	print("home-achievement-medal-click-capture failed code=%s" % result)
	return false


func _record(message: String) -> void:
	failures.append(message)


func _fail(message: String) -> void:
	push_error("home-achievement-medal-click-fail: %s" % message)
	quit(1)
'@ | Set-Content -LiteralPath $testScript -Encoding UTF8

    $output = & $runner --headless --path $projectRoot --script $testScript 2>&1
    $output | Out-Host
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
    Assert-True (($output -join "`n") -match "home-achievement-medal-click-ok") "Home achievement medal click smoke did not report success."

    Assert-NoUnexpectedGodotErrors $output "home achievement medal click" -RequireCleanShutdown
    $newHeadless = @()
    for ($attempt = 1; $attempt -le 30; $attempt++) {
        $newHeadless = @(Get-HeadlessGodotProcesses | Where-Object { -not $baselineHeadlessProcessIds.ContainsKey([int]$_.ProcessId) })
        if ($newHeadless.Count -eq 0) {
            break
        }
        Start-Sleep -Milliseconds 500
    }
    if ($newHeadless.Count -gt 0) {
        $newHeadless | Format-Table ProcessId, Name, CommandLine -AutoSize | Out-String | Write-Output
        throw "A new headless Godot process is still running after home achievement medal click smoke."
    }
} finally {
    if ($null -eq $previousTimeout) {
        Remove-Item Env:\GODOT_RUN_TIMEOUT_SECONDS -ErrorAction SilentlyContinue
    } else {
        $env:GODOT_RUN_TIMEOUT_SECONDS = $previousTimeout
    }
    if ($null -eq $previousCapturePath) {
        Remove-Item Env:\IDLE_ELITE_HOME_ACHIEVEMENT_MEDAL_CLICK_PNG -ErrorAction SilentlyContinue
    } else {
        $env:IDLE_ELITE_HOME_ACHIEVEMENT_MEDAL_CLICK_PNG = $previousCapturePath
    }
    if (Test-Path -LiteralPath $testDir) {
        Remove-Item -LiteralPath $testDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
