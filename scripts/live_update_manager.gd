extends Node
class_name EarthforgeLiveUpdateManager
## Downloads the latest public GitHub release content PCK and mounts it at runtime.
## Native engine/APK changes still require a new installation.

signal status_changed(message: String)

const RELEASE_API := "https://api.github.com/repos/simpleedits121-ui/Earthforge/releases/tags/mobile-content-latest"
const PACK_NAME := "earthforge-content.pck"
const UPDATE_PATH := "user://earthforge-live-update.pck"

var _request: HTTPRequest
var _phase := ""
var _expected_digest := ""

func _ready() -> void:
	_request = HTTPRequest.new()
	_request.timeout = 120.0
	_request.max_redirects = 8
	add_child(_request)
	_request.request_completed.connect(_on_request_completed)

func refresh() -> void:
	if _request.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		status_changed.emit("An update request is already running.")
		return
	_phase = "release"
	_expected_digest = ""
	status_changed.emit("Checking GitHub for the latest EARTHFORGE content…")
	var request_url := RELEASE_API + "?nocache=" + str(Time.get_ticks_msec())
	var error := _request.request(request_url, [
		"Accept: application/vnd.github+json",
		"X-GitHub-Api-Version: 2022-11-28"
	])
	if error != OK:
		_phase = ""
		status_changed.emit("Update check could not start. Check your connection.")

func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		_phase = ""
		status_changed.emit("GitHub update request failed (HTTP %d)." % response_code)
		return
	if _phase == "release":
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		if not (parsed is Dictionary):
			_phase = ""
			status_changed.emit("GitHub returned an invalid update record.")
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
			status_changed.emit("No live content pack is published yet.")
			return
		_phase = "download"
		status_changed.emit("Downloading latest world and gameplay content…")
		download_url += ("&" if download_url.contains("?") else "?") + "nocache=" + str(Time.get_ticks_msec())
		var error := _request.request(download_url, ["Accept: application/octet-stream"])
		if error != OK:
			_phase = ""
			status_changed.emit("Content download could not start.")
		return
	if _phase == "download":
		if body.is_empty():
			_phase = ""
			status_changed.emit("Downloaded content pack was empty.")
			return
		var file := FileAccess.open(UPDATE_PATH, FileAccess.WRITE)
		if file == null:
			_phase = ""
			status_changed.emit("Cannot save the update pack on this device.")
			return
		file.store_buffer(body)
		file.close()
		if _expected_digest.begins_with("sha256:"):
			var actual := FileAccess.get_sha256(UPDATE_PATH)
			if actual.to_lower() != _expected_digest.trim_prefix("sha256:").to_lower():
				_phase = ""
				DirAccess.remove_absolute(ProjectSettings.globalize_path(UPDATE_PATH))
				status_changed.emit("Update verification failed. Existing game was not changed.")
				return
		status_changed.emit("Loading verified update…")
		if not ProjectSettings.load_resource_pack(UPDATE_PATH, true):
			_phase = ""
			status_changed.emit("Update pack could not be mounted. Existing game was not changed.")
			return
		ResourceLoader.reload_cached_resources()
		_phase = ""
		status_changed.emit("Update loaded successfully. Restarting the game scene…")
		get_tree().call_deferred("reload_current_scene")
