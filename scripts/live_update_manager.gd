extends Node
class_name EarthforgeLiveUpdateManager
## Version-aware live content updater. It downloads only when the published commit changes.
## Content PCK updates do not require reinstalling the APK; native/APK changes still do.

signal status_changed(message: String)

const RELEASE_API := "https://api.github.com/repos/simpleedits121-ui/Earthforge/releases/tags/mobile-content-latest"
const PACK_NAME := "earthforge-content.pck"
const UPDATE_PATH := "user://earthforge-live-update.pck"
const VERSION_PATH := "user://earthforge-live-update-version.txt"

var _request: HTTPRequest
var _phase := ""
var _expected_digest := ""
var _target_commit := ""
var _busy := false
var _poll_timer: Timer

func _ready() -> void:
	_request = HTTPRequest.new()
	_request.timeout = 120.0
	_request.max_redirects = 8
	add_child(_request)
	_request.request_completed.connect(_on_request_completed)
	_poll_timer = Timer.new()
	_poll_timer.name = "LiveUpdatePollTimer"
	_poll_timer.wait_time = 60.0
	_poll_timer.one_shot = false
	add_child(_poll_timer)
	_poll_timer.timeout.connect(refresh)
	_poll_timer.start(5.0)

func refresh() -> void:
	if _busy:
		return
	_busy = true
	_phase = "release"
	_expected_digest = ""
	_target_commit = ""
	status_changed.emit("Checking GitHub for a new EARTHFORGE build…")
	var request_url := RELEASE_API + "?nocache=" + str(Time.get_ticks_msec())
	var error := _request.request(request_url, [
		"Accept: application/vnd.github+json",
		"X-GitHub-Api-Version: 2022-11-28",
		"Cache-Control: no-cache"
	])
	if error != OK:
		_phase = ""
		_busy = false
		status_changed.emit("Update check could not start. Check your connection.")

func _installed_commit() -> String:
	if not FileAccess.file_exists(VERSION_PATH):
		return ""
	var file := FileAccess.open(VERSION_PATH, FileAccess.READ)
	if file == null:
		return ""
	return file.get_as_text().strip_edges()

func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		_phase = ""
		_busy = false
		if result == HTTPRequest.RESULT_CANT_CONNECT or response_code == 0:
			status_changed.emit("Offline: GitHub could not be reached. Your current world is unaffected.")
		else:
			status_changed.emit("GitHub update check unavailable (HTTP %d). Your current world is unaffected." % response_code)
		return
	if _phase == "release":
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		if not (parsed is Dictionary):
			_phase = ""
			_busy = false
			status_changed.emit("GitHub returned an invalid update record.")
			return
		var release_body := String(parsed.get("body", ""))
		var marker := "Commit: "
		var marker_at := release_body.find(marker)
		if marker_at < 0:
			_phase = ""
			_busy = false
			status_changed.emit("Published update has no commit version. Keeping current game.")
			return
		_target_commit = release_body.substr(marker_at + marker.length(), 40).strip_edges()
		if _target_commit.length() != 40:
			_phase = ""
			_busy = false
			status_changed.emit("Published update version is invalid.")
			return
		if _target_commit == _installed_commit():
			_phase = ""
			_busy = false
			status_changed.emit("You're already on the latest game build. Auto-check remains active ✓")
			return
		var assets: Array = parsed.get("assets", [])
		var download_url := ""
		for asset_value in assets:
			if asset_value is Dictionary and String(asset_value.get("name", "")) == PACK_NAME:
				download_url = String(asset_value.get("browser_download_url", ""))
				_expected_digest = String(asset_value.get("digest", ""))
				break
		if download_url.is_empty():
			_phase = ""
			_busy = false
			status_changed.emit("No live content pack is published for this build.")
			return
		_phase = "download"
		status_changed.emit("New build found. Downloading game changes…")
		download_url += ("&" if download_url.contains("?") else "?") + "nocache=" + str(Time.get_ticks_msec())
		var error := _request.request(download_url, ["Accept: application/octet-stream", "Cache-Control: no-cache"])
		if error != OK:
			_phase = ""
			_busy = false
			status_changed.emit("Content download could not start.")
		return
	if _phase == "download":
		if body.is_empty():
			_phase = ""
			_busy = false
			status_changed.emit("Downloaded content pack was empty.")
			return
		var file := FileAccess.open(UPDATE_PATH, FileAccess.WRITE)
		if file == null:
			_phase = ""
			_busy = false
			status_changed.emit("Cannot save the update pack on this device.")
			return
		file.store_buffer(body)
		file.close()
		if _expected_digest.begins_with("sha256:"):
			var actual := FileAccess.get_sha256(UPDATE_PATH)
			if actual.to_lower() != _expected_digest.trim_prefix("sha256:").to_lower():
				_phase = ""
				_busy = false
				DirAccess.remove_absolute(ProjectSettings.globalize_path(UPDATE_PATH))
				status_changed.emit("Update verification failed. Existing game was not changed.")
				return
		status_changed.emit("Verifying and mounting update…")
		if not ProjectSettings.load_resource_pack(UPDATE_PATH, true):
			_phase = ""
			_busy = false
			status_changed.emit("Update pack could not be mounted. Existing game was not changed.")
			return
		var version_file := FileAccess.open(VERSION_PATH, FileAccess.WRITE)
		if version_file == null:
			_phase = ""
			_busy = false
			status_changed.emit("Update mounted, but version could not be saved. Refresh may repeat.")
			return
		version_file.store_string(_target_commit)
		version_file.close()
		_phase = ""
		_busy = false
		status_changed.emit("Update loaded ✓ Restarting the game scene…")
		get_tree().call_deferred("reload_current_scene")
