$ErrorActionPreference = "Stop"
$projectRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot "lib\godot-processes.ps1")
$runner = Join-Path $projectRoot "run-godot-safe.ps1"
$testDir = Join-Path $projectRoot ".codex-tmp\action-card-medal-ceremony-cleanup"
$testScript = Join-Path $testDir "action_card_medal_ceremony_cleanup.gd"

Assert-True (Test-Path -LiteralPath $runner) "Missing run-godot-safe.ps1."

if (Test-Path -LiteralPath $testDir) {
    Remove-Item -LiteralPath $testDir -Recurse -Force
}
New-Item -ItemType Directory -Path $testDir -Force | Out-Null

$previousTimeout = $env:GODOT_RUN_TIMEOUT_SECONDS
$env:GODOT_RUN_TIMEOUT_SECONDS = "60"

$baselineHeadlessProcessIds = @{}
foreach ($process in @(Get-HeadlessGodotProcesses)) {
    $baselineHeadlessProcessIds[[int]$process.ProcessId] = $true
}

try {
    @'
extends SceneTree

var failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("action-card-medal-ceremony-cleanup-start")
	var packed := load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		_fail("main scene did not load")
		return
	var scene := packed.instantiate()
	root.add_child(scene)

	var stale_ceremony_tween := Node.new()
	var stale_outgoing_tween := Node.new()
	var stale_outgoing := Node.new()
	var stale_tap_tween := Node.new()
	var stale_tap_effect := Node.new()
	var stale_medal := TextureRect.new()
	root.add_child(stale_ceremony_tween)
	root.add_child(stale_outgoing_tween)
	root.add_child(stale_outgoing)
	root.add_child(stale_tap_tween)
	root.add_child(stale_tap_effect)
	root.add_child(stale_medal)

	var card := {
		"medal_ceremony_tween": stale_ceremony_tween,
		"medal_outgoing_tween": stale_outgoing_tween,
		"medal_outgoing": stale_outgoing,
		"medal_tap_tweens": [stale_tap_tween],
		"medal_tap_effects": [stale_tap_effect],
		"medal": stale_medal,
	}

	stale_ceremony_tween.free()
	stale_outgoing_tween.free()
	stale_outgoing.free()
	stale_tap_tween.free()
	stale_tap_effect.free()
	stale_medal.free()

	scene.get("activity_card_feedback").call("_clear_action_card_medal_ceremony", card)
	if card.has("medal_ceremony_tween"):
		_record("medal_ceremony_tween was not erased")
	if card.has("medal_outgoing_tween"):
		_record("medal_outgoing_tween was not erased")
	if card.has("medal_outgoing"):
		_record("medal_outgoing was not erased")
	if card.has("medal_tap_tweens"):
		_record("medal_tap_tweens was not erased")
	if card.has("medal_tap_effects"):
		_record("medal_tap_effects was not erased")

	var medal_surface: RefCounted = scene.get("activity_card_feedback")
	if not (medal_surface.call("_action_card_medal_size", 1) as Vector2).is_equal_approx(Vector2(92.34, 92.34)):
		_record("Standard action-card medal did not use its expected size")

	var replacement_parent := Control.new()
	root.add_child(replacement_parent)
	var replacement_medal := TextureRect.new()
	replacement_medal.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	replacement_medal.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	replacement_parent.add_child(replacement_medal)
	var replacement_card := {"card_key": "test:replacement", "medal": replacement_medal}
	medal_surface.call("_place_action_card_medal", replacement_card, replacement_medal, 8)
	var outgoing_texture := GradientTexture2D.new()
	outgoing_texture.width = 512
	outgoing_texture.height = 512
	replacement_medal.texture = outgoing_texture
	var outgoing_origin := replacement_medal.position
	var outgoing_size := replacement_medal.size
	medal_surface.call("_play_new_medal_ceremony", replacement_card, replacement_medal, outgoing_texture, true, 9)
	var outgoing := replacement_card.get("medal_outgoing") as TextureRect
	if outgoing == null:
		_record("Replacement ceremony did not create an outgoing medal")
	else:
		if not outgoing.position.is_equal_approx(outgoing_origin):
			_record("Outgoing medal did not begin falling from its existing position")
		if not outgoing.size.is_equal_approx(outgoing_size):
			_record("Outgoing medal changed size before beginning its fall")
	medal_surface.call("_clear_action_card_medal_ceremony", replacement_card)
	replacement_parent.queue_free()
	var medal := TextureRect.new()
	medal.position = Vector2(180, 220)
	medal.size = Vector2(190, 190)
	medal.visible = true
	root.add_child(medal)
	var skill_id := "fight"
	var action_id := "test-elite-heavenly-medal"
	var mastery_state := {}
	mastery_state[scene.call("_action_key", skill_id, action_id)] = {"level": 20, "xp": 0}
	scene.set("mastery", mastery_state)
	var elite_heavenly_card := {
		"medal": medal,
		"skill_id": skill_id,
		"action_id": action_id,
	}
	var medal_center := medal.get_global_rect().get_center()
	var medal_positions: Array[Vector2] = [medal_center]
	if not bool(scene.call("_skill_detail_surface").call("_event_positions_inside_activity_stat_box", elite_heavenly_card, "__medal__", medal_positions)):
		_record("Elite Heavenly medal release was not accepted as a medal hit")
	var off_medal_positions: Array[Vector2] = [Vector2(20, 20)]
	if bool(scene.call("_skill_detail_surface").call("_event_positions_inside_activity_stat_box", elite_heavenly_card, "__medal__", off_medal_positions)):
		_record("Off-medal release was incorrectly accepted as a medal hit")
	medal.queue_free()
	var scroll_script := load("res://scripts/ui/mobile_scroll_container.gd")
	var detail_scroll := scroll_script.new() as Control
	detail_scroll.position = Vector2.ZERO
	detail_scroll.size = Vector2(900, 900)
	detail_scroll.visible = true
	root.add_child(detail_scroll)
	scene.set("detail_actions_scroll", detail_scroll)
	scene.set("current_screen", "skill")
	scene.set("selected_skill_id", "fishing")
	var fishing_button := Button.new()
	fishing_button.position = Vector2(80, 80)
	fishing_button.size = Vector2(500, 500)
	fishing_button.visible = true
	root.add_child(fishing_button)
	var fishing_medal := TextureRect.new()
	fishing_medal.position = Vector2.ZERO
	fishing_medal.size = Vector2(190, 190)
	fishing_medal.visible = true
	fishing_button.add_child(fishing_medal)
	var fishing_action_id := "test-fishing-medal"
	var fishing_mastery_state := scene.get("mastery") as Dictionary
	fishing_mastery_state[scene.call("_action_key", "fishing", fishing_action_id)] = {"level": 20, "xp": 0}
	scene.set("mastery", fishing_mastery_state)
	var fishing_method_card := {
		"is_fishing_method": true,
		"fixed_layout": true,
		"skill_id": "fishing",
		"action_id": fishing_action_id,
		"medal": fishing_medal,
		"method_button": fishing_button,
		"method_hit_control": fishing_button,
	}
	scene.get("activity_card_feedback").call("_place_action_card_medal", fishing_method_card, fishing_medal, 20)
	var fishing_medal_corner_center := fishing_medal.position + fishing_medal.size * 0.5
	if not fishing_medal_corner_center.is_equal_approx(Vector2(12, 9)):
		_record("Fishing medal did not use the normal action-card corner alignment: center=%s position=%s size=%s" % [fishing_medal_corner_center, fishing_medal.position, fishing_medal.size])
	var action_cards := {}
	action_cards[scene.call("_action_key", "fishing", fishing_action_id)] = fishing_method_card
	scene.set("action_cards", action_cards)
	scene.call("_fishing_ui_surface")._activate_fishing_method_button(fishing_method_card)
	var medal_button := fishing_medal.get_node("MedalButton") as Button
	medal_button.pressed.emit()
	if not fishing_method_card.has("medal_tap_tweens"):
		_record("Fishing medal release did not start medal tap ceremony")
	# A location can live inside an area row. The active column can also
	# change before the medal lands, leaving a different card at this key.
	var feedback = scene.get("activity_card_feedback")
	scene.set("action_cards", {})
	_finish_shine(fishing_method_card)
	feedback._play_new_medal_ceremony(fishing_method_card, fishing_medal, fishing_medal.texture, true, 20)
	var other := {"medal_ceremony_tween": "other column", "medal_outgoing": "other column"}
	scene.set("action_cards", {"": other})
	for key in ["medal_outgoing_tween", "medal_ceremony_tween"]:
		if not fishing_method_card.has(key):
			_record("Location award did not start " + key)
			continue
		fishing_method_card[key].custom_step(1.0)
	for key in ["medal_ceremony_tween", "medal_outgoing", "medal_outgoing_tween"]:
		if fishing_method_card.has(key): _record("Location award retained " + key)
	if not fishing_method_card.has("medal_tap_tweens"):
		_record("Location medal did not shine on landing")
	if not other.has("medal_ceremony_tween") or not other.has("medal_outgoing"):
		_record("Location medal affected the other column")
	_finish_shine(fishing_method_card)
	feedback._play_new_medal_ceremony(fishing_method_card, fishing_medal, fishing_medal.texture, true, 20)
	feedback._clear_action_card_medal_ceremony(fishing_method_card)
	if fishing_medal.has_meta("medal_feedback_owner"):
		_record("Cancelled medal retained its card")
	scene.set("action_cards", {})
	detail_scroll.queue_free()
	fishing_button.queue_free()
	if failures.is_empty():
		print("action-card-medal-ceremony-cleanup-ok")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _finish_shine(card: Dictionary) -> void:
	for effect in card.get("medal_tap_effects", []):
		if effect.get_parent() != card.medal and effect.size.x > card.medal.size.y * 0.4:
			_record("Sparkle obscures the medal")
	for tween in card.get("medal_tap_tweens", []).duplicate():
		tween.custom_step(3.0)
	if card.has("medal_tap_effects") or card.has("medal_tap_tweens"):
		_record("Finished medal retained effects or tweens")


func _record(message: String) -> void:
	failures.append(message)


func _fail(message: String) -> void:
	push_error("action-card-medal-ceremony-cleanup-fail: %s" % message)
	quit(1)


func _mouse_button_event(point: Vector2, pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = point
	event.global_position = point
	return event
'@ | Set-Content -LiteralPath $testScript -Encoding UTF8

    $output = & $runner --headless --path $projectRoot --script $testScript 2>&1
    $output | Out-Host
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
    $joinedOutput = $output -join "`n"
    Assert-True ($joinedOutput -match "action-card-medal-ceremony-cleanup-ok") "Action card medal ceremony cleanup smoke did not report success."
    Assert-True ($joinedOutput -notmatch "Trying to cast a freed object") "Action card medal ceremony cleanup tried to cast a freed object."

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
        throw "A new headless Godot process is still running after action card medal ceremony cleanup smoke."
    }
} finally {
    if ($null -eq $previousTimeout) {
        Remove-Item Env:\GODOT_RUN_TIMEOUT_SECONDS -ErrorAction SilentlyContinue
    } else {
        $env:GODOT_RUN_TIMEOUT_SECONDS = $previousTimeout
    }
    if (Test-Path -LiteralPath $testDir) {
        Remove-Item -LiteralPath $testDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
