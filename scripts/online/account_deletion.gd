extends Node
## Deletes the player's online account from inside the iPhone app. App Review guideline
## 5.1.1(v) requires that, guest accounts included.
##
## The player's data goes first, because only the login can prove who owns it. That is one
## write: either all of it is gone or nothing changed. The login goes second. After each
## step this device forgets the same thing, so a failed attempt can simply be repeated.
##
## Reports the player sent stay for the moderators, and public/privacy.html says so.
##
## Works once the delete rules in firebase-realtime-database.rules.json are deployed.

const LeaderboardProfile = preload("res://scripts/leaderboard/profile.gd")
const LOGIN_WAIT_SECONDS := 20.0
const REQUEST_TIMEOUT_SECONDS := 20.0
const NO_CONNECTION := "Couldn't reach your online account. Check your connection and try again."
const BUSY := "Your account is still saving. Try again in a moment."
const NOT_DELETED := "Couldn't delete your account. Try again, or email us and we'll do it."

var online
var app
var running := false
var delete_login_url := "https://identitytoolkit.googleapis.com/v1/accounts:delete?key=%s"

func setup(owner) -> void:
	online = owner
	app = owner.app

func account_exists() -> bool:
	return not online.leaderboard_auth_refresh_token.is_empty()

## Returns "" once everything is gone, or a message for the player.
func run() -> String:
	if running: return BUSY
	running = true
	var problem: String = await _delete_account()
	running = false
	app._profile_chat_overlay_surface()._rebuild_profile_overlay_if_visible()
	app.leaderboard_presentation.update_sync_status()
	return problem

func _delete_account() -> String:
	if not await _login_ready(): return NO_CONNECTION
	if online.leaderboard_submit_in_flight or online.leaderboard_name_claim_in_flight or online.profile_reference_update_in_flight or online.chat_send_in_flight:
		return BUSY
	var uid: String = app.leaderboard_profile.player_id
	var auth: String = online._leaderboard_authenticated_query()

	# The server knows the claimed username even if this device's save is behind.
	var name_key: String = app.leaderboard_profile.name_key
	var profile := await _request(online._leaderboard_firebase_url("profiles_by_uid/%s" % uid, auth))
	if profile.code == 0: return NO_CONNECTION
	if profile.code == 200:
		name_key = str(profile.data.get("name_key", "")) if profile.data is Dictionary else ""
	var messages := await _request(online._chat_firebase_url("messages", "orderBy=%%22sender_id%%22&equalTo=%%22%s%%22&%s" % [uid, auth]))
	if messages.code == 0: return NO_CONNECTION
	if messages.code != 200: return NOT_DELETED

	var removals := {
		"leaderboards/v1/profiles_by_uid/%s" % uid: null,
		"leaderboards/v1/player_write_gates/%s" % uid: null,
		"leaderboards/v1/name_recovery_gates/%s" % uid: null,
		"global_chat/v1/user_write_gates/%s" % uid: null
	}
	if not name_key.is_empty():
		removals["leaderboards/v1/name_claims/%s" % name_key] = null
	for category in app.leaderboard_state.categories():
		removals["leaderboards/v1/scores/%s/%s" % [online._leaderboard_category_key(str(category.id)), uid]] = null
	if messages.data is Dictionary:
		for message_id in messages.data:
			removals["global_chat/v1/messages/%s" % message_id] = null
	var removed := await _request(online._firebase_database_url("", "", "print=silent&%s" % auth), HTTPClient.METHOD_PATCH, removals)
	if removed.code == 0: return NO_CONNECTION
	if removed.code < 200 or removed.code >= 300: return NOT_DELETED
	_forget_profile()

	var login := await _request(delete_login_url % online._leaderboard_firebase_api_key().uri_encode(), HTTPClient.METHOD_POST, {"idToken": online.leaderboard_auth_id_token})
	if login.code == 0: return NO_CONNECTION
	if login.code != 200 and not str(login.data).contains("USER_NOT_FOUND"): return NOT_DELETED
	_forget_login()
	return ""

func _login_ready() -> bool:
	online.leaderboard_auth_retry_after_unix = 0
	var give_up := Time.get_ticks_msec() + int(LOGIN_WAIT_SECONDS * 1000.0)
	while not online._leaderboard_ensure_auth():
		if not online.leaderboard_auth_in_flight or Time.get_ticks_msec() > give_up: return false
		await get_tree().create_timer(0.1).timeout
	return true

func _forget_profile() -> void:
	var player_id: String = app.leaderboard_profile.player_id
	app.leaderboard_profile.reset(app.PROFILE_GUEST_NAME_PREFIX)
	app.leaderboard_profile.player_id = player_id
	app.leaderboard_state.reset_submission_metadata()
	app.leaderboard_state.rows_by_category.clear()
	app.leaderboard_state.fetch_unix_by_category.clear()
	online.leaderboard_fresh_start_profile_confirmed_uid = ""
	online.public_player_stats_cache.clear()
	online._chat_stream_disconnect(false)
	online.reset_chat_runtime_state()
	_save()

func _forget_login() -> void:
	app.leaderboard_profile.player_id = LeaderboardProfile.make_player_id()
	online.reset_leaderboard_runtime_state()
	online.reset_cloud_save_state()
	_save()

func _save() -> void:
	var saves = app._save_runtime()
	# Hard Reset's mechanism. An older backup must never bring the deleted account back.
	saves.save_reset_generation = maxi(saves.save_reset_generation + 1, int(round(Time.get_unix_time_from_system() * 1000.0)))
	saves.allow_next_save_progress_regression = true
	app.save_game_now()

func _request(url: String, method := HTTPClient.METHOD_GET, payload = null) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = REQUEST_TIMEOUT_SECONDS
	add_child(http)
	var body := "" if payload == null else JSON.stringify(payload)
	var reply := [HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray()]
	if http.request(url, PackedStringArray(["Content-Type: application/json", "Accept: application/json"]), method, body) == OK:
		reply = await http.request_completed
	http.queue_free()
	return {
		"code": int(reply[1]) if int(reply[0]) == HTTPRequest.RESULT_SUCCESS else 0,
		"data": online._parse_json_silent((reply[3] as PackedByteArray).get_string_from_utf8())
	}
