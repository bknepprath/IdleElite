extends RefCounted

# Browser-only save protection. On the web, user:// is an IndexedDB mirror that
# every Godot game on the same origin shares, the browser may refuse or evict it,
# and each open tab syncs its whole in-memory copy back over the others. This
# guard makes those failure modes visible and stops a stale tab from writing.

const SAVE_OWNER_CHANNEL := "idle-elite-save-owner"
const BANNER_ELEMENT_ID := "idle-elite-save-banner"
const NOT_PERSISTENT_MESSAGE := "Your browser is not keeping Idle Elite saves (private window or blocked site storage). Progress will be lost when this tab closes. Use Settings > Export Save to keep a copy."
const OTHER_TAB_MESSAGE := "Idle Elite was opened in another tab. This tab stopped so it cannot overwrite your newer progress."

# Set once another tab owns the save. Any user:// write would make this tab sync
# its stale in-memory filesystem back over the newer tab's IndexedDB copy.
static var writes_disabled := false

var save_owner := true
var _on_hidden: Callable
var _on_owner_lost: Callable
var _on_visible: Callable
var _on_import_text: Callable
# JavaScript callbacks must stay referenced or the browser side loses them.
var _hidden_callback
var _visible_callback
var _owner_lost_callback
var _import_callback
var _browser_save
var _checkpoint_write_failed := false
var _preserve_checkpoint := false
var _recovery_download_callback
var _recovery_close_callback
var _recovery_restore_callback
var _on_recovery_restore: Callable
var _recovery_export_text := ""
var _recovery_archive_id := ""
var _recovery_downloaded := false


static func is_web() -> bool:
	return OS.has_feature("web")


func setup(on_hidden: Callable, on_owner_lost: Callable, on_visible: Callable = Callable()) -> void:
	if not is_web(): return
	_on_hidden = on_hidden
	_on_owner_lost = on_owner_lost
	_on_visible = on_visible
	if not OS.is_userfs_persistent():
		show_banner(NOT_PERSISTENT_MESSAGE)
	_hidden_callback = JavaScriptBridge.create_callback(_js_page_hidden)
	_visible_callback = JavaScriptBridge.create_callback(_js_page_visible)
	_owner_lost_callback = JavaScriptBridge.create_callback(_js_owner_lost)
	var window = JavaScriptBridge.get_interface("window")
	window.__idleEliteOnHidden = _hidden_callback
	window.__idleEliteOnVisible = _visible_callback
	window.__idleEliteOnOwnerLost = _owner_lost_callback
	JavaScriptBridge.eval("""
		(function () {
			try { if (navigator.storage && navigator.storage.persist) { navigator.storage.persist(); } } catch (e) {}
			if (!window.__idleEliteLifecycleListeners) {
			window.__idleEliteLifecycleListeners = true;
			var notifyHidden = function () { if (window.__idleEliteOnHidden) { window.__idleEliteOnHidden(); } };
			document.addEventListener('visibilitychange', function () {
				if (document.visibilityState === 'hidden') { notifyHidden(); }
				else if (window.__idleEliteOnVisible) { window.__idleEliteOnVisible(); }
			});
			window.addEventListener('pageshow', function () {
				if (document.visibilityState !== 'hidden' && window.__idleEliteOnVisible) { window.__idleEliteOnVisible(); }
			});
			window.addEventListener('pagehide', notifyHidden);
			window.addEventListener('storage', function (e) {
				// Read the current owner, not a queued event from a retired scene.
				var save = window.__idleEliteBrowserSave;
				if (e.key === 'idle-elite:writer:v1' && save && !save.owns() && window.__idleEliteOnOwnerLost) {
					window.__idleEliteOnOwnerLost();
				}
			});
			}
			// The Godot file system is a memory mirror. Its IndexedDB transaction
			// may still be pending when the embedding page replaces this iframe.
			// Store one synchronous gameplay checkpoint per browser storage area,
			// independent of itch's changing /html/<upload>/ path.
			var tabId = Math.random().toString(36).slice(2);
			var ownerKey = 'idle-elite:writer:v1';
			var saveKey = 'idle-elite:checkpoint:v1';
			var storage;
			try { storage = window.localStorage; } catch (e) {}
			var claimed = false;
			try {
				if (storage) {
					storage.setItem(ownerKey, tabId);
					claimed = true;
				}
			} catch (e) {}
			function owns() {
				if (!claimed) { return true; }
				try {
					var owner = storage.getItem(ownerKey);
					return !owner || owner === tabId;
				} catch (e) { return true; }
			}
			// Unmatched checkpoints are kept here, one key per exact content. The
			// game never loads them; they exist only for a player-started download.
			var recoveryPrefix = 'idle-elite:recovery:v1:';
			var recoverySeenPrefix = 'idle-elite:recovery-seen:v1:';
			var readFailed = false;
			window.__idleEliteBrowserSave = {
				owns: owns,
				available: function () { return !!storage; },
				read: function () {
					readFailed = false;
					try { return storage && storage.getItem(saveKey) || ''; } catch (e) { readFailed = true; return ''; }
				},
				readFailed: function () { return readFailed; },
				// True only when the exact current checkpoint is verified in its own
				// key. Never replaces an existing archive or touches the source.
				archive: function (id, text) {
					if (!claimed || readFailed || !id || !text || !owns()) { return false; }
					try {
						if (storage.getItem(saveKey) !== text) { return false; }
						var key = recoveryPrefix + id;
						if (storage.getItem(key) === null) { storage.setItem(key, text); }
						return storage.getItem(key) === text && owns();
					} catch (e) { return false; }
				},
				pendingRecovery: function (id) {
					if (!storage || !id || !owns()) { return ''; }
					try {
						if (storage.getItem(recoverySeenPrefix + id) === null) {
							return storage.getItem(recoveryPrefix + id) || '';
						}
					} catch (e) {}
					return '';
				},
				// Hides the notice on later launches. The archive itself stays.
				acknowledgeRecovery: function (id) {
					if (!storage || !id || !owns()) { return false; }
					try { storage.setItem(recoverySeenPrefix + id, '1'); return true; } catch (e) { return false; }
				},
				write: function (text) {
					if (!claimed || readFailed || !owns()) { return false; }
					try {
						if (text) { storage.setItem(saveKey, text); }
						else { storage.removeItem(saveKey); }
						return true;
					} catch (e) { return false; }
				}
			};
			if (typeof BroadcastChannel === 'undefined') { return; }
			// Account switches reload the scene inside the same tab. Retire its
			// old channel so it cannot mistake the replacement for another tab.
			if (window.__idleEliteSaveChannel) { window.__idleEliteSaveChannel.close(); }
			var channel;
			try { channel = new BroadcastChannel('%s'); } catch (e) { return; }
			channel.onmessage = function (event) {
				var data = event.data || {};
				if (data.type === 'claim' && data.id !== tabId && window.__idleEliteOnOwnerLost) {
					window.__idleEliteOnOwnerLost();
				}
			};
			// The newest tab owns the save; every older tab stops writing.
			channel.postMessage({ type: 'claim', id: tabId });
			window.__idleEliteSaveChannel = channel;
		})();
	""" % SAVE_OWNER_CHANNEL, true)
	_browser_save = window.__idleEliteBrowserSave


func can_write() -> bool:
	if writes_disabled or not save_owner: return false
	# Storage events and BroadcastChannel delivery can lag behind pagehide.
	if _browser_save != null and not _browser_save.owns():
		_js_owner_lost([])
		return false
	return true


func read_checkpoint() -> String:
	if _browser_save == null or not can_write(): return ""
	return str(_browser_save.read())


func preserve_checkpoint() -> void:
	# If the browser temporarily hid an existing profile's filesystem, the
	# blank session must not replace its last good checkpoint on pagehide.
	_preserve_checkpoint = true


# An unreadable checkpoint is not the same as a missing one.
func checkpoint_read_failed() -> bool:
	return _browser_save != null and bool(_browser_save.readFailed())


func checkpoint_storage_available() -> bool:
	return _browser_save != null and bool(_browser_save.available())


func archive_checkpoint(text: String) -> bool:
	if _browser_save == null or text.is_empty() or not can_write(): return false
	return bool(_browser_save.archive(text.sha256_text(), text))


func recovery_id() -> String:
	return _recovery_archive_id


func pending_recovery(id: String) -> String:
	if _browser_save == null or id.length() != 64 or not id.is_valid_hex_number() or not can_write(): return ""
	# Keep the local pointer if storage access is denied for just this launch.
	if not checkpoint_storage_available() or checkpoint_read_failed():
		_recovery_archive_id = id
		return ""
	var raw := str(_browser_save.pendingRecovery(id))
	return raw if not raw.is_empty() and raw.sha256_text() == id else ""


func clear_recovery_notice() -> void:
	_recovery_archive_id = ""
	_recovery_export_text = ""
	_on_recovery_restore = Callable()
	if is_web():
		JavaScriptBridge.eval("""
			document.querySelector('dialog#%s')?.remove();
			window.__idleEliteOnRecoveryDownload = null;
			window.__idleEliteOnRecoveryClose = null;
			window.__idleEliteOnRecoveryRestore = null;
		""" % BANNER_ELEMENT_ID, true)


# Adds a player-started download to the warning banner. An empty archive_text
# means nothing was archived, so that warning cannot be dismissed.
func show_recovery_notice(message: String, export_text: String, archive_text := "", restore := Callable()) -> void:
	if not is_web() or not can_write(): return
	_recovery_export_text = export_text
	_recovery_archive_id = "" if archive_text.is_empty() else archive_text.sha256_text()
	_recovery_downloaded = false
	_on_recovery_restore = restore
	_recovery_download_callback = JavaScriptBridge.create_callback(_js_recovery_download)
	_recovery_close_callback = JavaScriptBridge.create_callback(_js_recovery_close)
	_recovery_restore_callback = JavaScriptBridge.create_callback(_js_recovery_restore)
	var window = JavaScriptBridge.get_interface("window")
	window.__idleEliteOnRecoveryDownload = _recovery_download_callback
	window.__idleEliteOnRecoveryClose = _recovery_close_callback
	window.__idleEliteOnRecoveryRestore = _recovery_restore_callback
	JavaScriptBridge.eval("""
		(function (id, message, canDownload, canClose) {
			document.getElementById(id)?.remove();
			var banner = document.createElement('dialog');
			banner.id = id;
			banner.setAttribute('aria-label', 'Save recovery');
			banner.style.cssText = 'box-sizing:border-box;width:min(23em,94vw);max-height:92vh;margin:auto;padding:1em;border:.2em solid #171615;border-radius:1em;color:#211c18;background:#fff6e5;box-shadow:0 .25em #171615;font:700 clamp(18px,min(4.9vw,2.8vh),53px)/1.35 system-ui,sans-serif;text-align:center;';
			var info = document.createElement('div');
			info.setAttribute('role','status');
			info.textContent = message;
			banner.appendChild(info);
			var row = document.createElement('div');
			row.style.cssText = 'display:grid;gap:.55em;margin-top:1em;';
			function add(label, color, action) {
				var button = document.createElement('button');
				button.type = 'button';
				button.textContent = label;
				button.style.cssText = 'padding:.5em .65em .7em;font:inherit;color:inherit;cursor:pointer;border:.16em solid #171615;border-radius:.65em;box-shadow:inset 0 -.28em #0003;background:'+color;
				button.addEventListener('click', action);
				row.appendChild(button);
			}
			if (canDownload) add('Download backup', '#ffce4a', () => window.__idleEliteOnRecoveryDownload());
			if (canDownload && canClose) add('Restore from file', '#8ed2ff', () => window.__idleEliteOnRecoveryRestore());
			if (canClose) add('Close', '#f4e4c7', () => banner.close());
			else add('Retry', '#f4e4c7', () => location.reload());
			banner.oncancel = e => { if (!canClose) e.preventDefault(); };
			banner.onclose = () => {
				if (banner.isConnected && window.__idleEliteOnRecoveryClose) window.__idleEliteOnRecoveryClose();
				banner.remove();
			};
			banner.appendChild(row);
			document.body.appendChild(banner);
			banner.showModal();
		})('%s', %s, %s, %s);
	""" % [
		BANNER_ELEMENT_ID, JSON.stringify(message),
		"false" if export_text.is_empty() else "true",
		"false" if archive_text.is_empty() else "true",
	], true)


func write_checkpoint(text: String) -> bool:
	if _browser_save == null or not can_write(): return false
	if text.is_empty(): _preserve_checkpoint = false
	if _preserve_checkpoint: return false
	var written := bool(_browser_save.write(text))
	if not written and not _checkpoint_write_failed:
		push_warning("Browser checkpoint unavailable. Retrying on the next save.")
	_checkpoint_write_failed = not written
	return written


func show_banner(message: String) -> void:
	if not is_web(): return
	clear_recovery_notice()
	JavaScriptBridge.eval("""
		(function (text) {
			var banner = document.getElementById('%s');
			if (!banner) {
				banner = document.createElement('div');
				banner.id = '%s';
				banner.style.cssText = 'position:fixed;left:0;right:0;top:0;z-index:2147483647;padding:12px 16px;background:#b3261e;color:#fff;font:600 15px/1.35 system-ui,sans-serif;text-align:center;';
				document.body.appendChild(banner);
			}
			banner.textContent = text;
		})(%s);
	""" % [BANNER_ELEMENT_ID, BANNER_ELEMENT_ID, JSON.stringify(message)], true)


func download_text(file_name: String, text: String) -> void:
	if is_web():
		JavaScriptBridge.download_buffer(text.to_utf8_buffer(), file_name, "application/json")


func request_import(on_import_text: Callable) -> void:
	if not is_web(): return
	_on_import_text = on_import_text
	_import_callback = JavaScriptBridge.create_callback(_js_import_text)
	var window = JavaScriptBridge.get_interface("window")
	window.__idleEliteOnImportText = _import_callback
	JavaScriptBridge.eval("""
		(function () {
			var input = document.createElement('input');
			input.type = 'file';
			input.accept = '.json,application/json,text/plain';
			input.onchange = function () {
				var file = input.files && input.files[0];
				if (!file) { return; }
				var reader = new FileReader();
				reader.onload = function () { window.__idleEliteOnImportText(String(reader.result || '')); };
				reader.readAsText(file);
			};
			input.click();
		})();
	""", true)


func _js_recovery_download(_args: Array) -> void:
	if _recovery_export_text.is_empty() or not can_write(): return
	download_text("idle-elite-recovery-%s.json" % Time.get_date_string_from_system(), _recovery_export_text)
	_recovery_downloaded = true


func _js_recovery_restore(_args: Array) -> void:
	if not _on_recovery_restore.is_valid() or _recovery_export_text.is_empty() or not can_write(): return
	request_import(_restore_selected_backup)


func _restore_selected_backup(text: String) -> void:
	if not _on_recovery_restore.is_valid() or _recovery_export_text.is_empty() or not can_write(): return
	# A newly created guest cannot reach Settings during the tutorial. Offer
	# the normal import here, but only for the file this prompt exported.
	var error := "Choose the backup downloaded here."
	if text == _recovery_export_text:
		error = str(_on_recovery_restore.call(text))
	if error.is_empty():
		clear_recovery_notice()
	else:
		JavaScriptBridge.eval("document.querySelector('dialog#%s [role=status]')?.replaceChildren(%s)" % [BANNER_ELEMENT_ID, JSON.stringify(error)], true)


func _js_recovery_close(_args: Array) -> void:
	# Closing without a download only hides the notice until the next launch.
	if _recovery_downloaded and not _recovery_archive_id.is_empty() and can_write():
		if _browser_save.acknowledgeRecovery(_recovery_archive_id):
			_recovery_archive_id = ""
	_recovery_export_text = ""


func _js_page_hidden(_args: Array) -> void:
	if can_write() and _on_hidden.is_valid():
		_on_hidden.call()


func _js_page_visible(_args: Array) -> void:
	if can_write() and _on_visible.is_valid():
		_on_visible.call()


func _js_owner_lost(_args: Array) -> void:
	if not save_owner: return
	save_owner = false
	writes_disabled = true
	show_banner(OTHER_TAB_MESSAGE)
	if _on_owner_lost.is_valid():
		_on_owner_lost.call()


func _js_import_text(args: Array) -> void:
	if args.is_empty() or not _on_import_text.is_valid() or not can_write(): return
	_on_import_text.call(str(args[0]))
