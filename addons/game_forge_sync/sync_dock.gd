@tool
extends VBoxContainer

const OWNER_DEFAULT := "simpleedits121-ui"
const REPO_DEFAULT := "Earthforge"
const BRANCH_DEFAULT := "feature/game-forge-live-sync"
const STATE_PATH := "user://game_forge_sync_state.json"
const ALLOWED_EXTENSIONS := ["gd", "tscn", "tres", "gdshader", "godot", "cfg", "json", "md", "png", "jpg", "jpeg", "webp", "svg", "ttf", "ogg", "wav"]

var owner_edit: LineEdit
var repo_edit: LineEdit
var branch_edit: LineEdit
var status_label: Label
var sync_button: Button
var request_node: HTTPRequest
var pending: Array[Dictionary] = []
var remote_shas: Dictionary = {}
var local_state: Dictionary = {}
var changed_count := 0
var skipped_count := 0
var failed_count := 0
var tree_sha := ""
var request_stage := "idle"

func _ready() -> void:
	custom_minimum_size = Vector2(320, 250)
	var title := Label.new()
	title.text = "GAME FORGE · LIVE GITHUB SYNC"
	title.add_theme_font_size_override("font_size", 16)
	add_child(title)
	owner_edit = _field("GitHub owner", OWNER_DEFAULT)
	repo_edit = _field("Repository", REPO_DEFAULT)
	branch_edit = _field("Branch", BRANCH_DEFAULT)
	sync_button = Button.new()
	sync_button.text = "SYNC INTO THIS OPEN PROJECT"
	sync_button.pressed.connect(_start_sync)
	add_child(sync_button)
	status_label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.text = "Incremental sync · only changed files are downloaded."
	add_child(status_label)
	request_node = HTTPRequest.new()
	request_node.timeout = 30.0
	request_node.request_completed.connect(_on_request_completed)
	add_child(request_node)
	_load_state()

func _field(caption: String, value: String) -> LineEdit:
	var label := Label.new()
	label.text = caption
	add_child(label)
	var field := LineEdit.new()
	field.text = value
	field.clear_button_enabled = true
	add_child(field)
	return field

func _start_sync() -> void:
	if request_node.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		status_label.text = "A sync request is already running."
		return
	var owner := owner_edit.text.strip_edges()
	var repo := repo_edit.text.strip_edges()
	var branch := branch_edit.text.strip_edges()
	if owner.is_empty() or repo.is_empty() or branch.is_empty() or owner.contains("/") or repo.contains("/") or branch.contains(".."):
		status_label.text = "Enter a valid owner, repository and branch."
		return
	pending.clear()
	remote_shas.clear()
	changed_count = 0
	failed_count = 0
	status_label.text = "Checking GitHub branch…"
	request_stage = "commit_list"
	var url := "https://api.github.com/repos/%s/%s/commits?sha=%s&per_page=1" % [owner.uri_encode(), repo.uri_encode(), branch.uri_encode()]
	var error := request_node.request(url, PackedStringArray(["Accept: application/vnd.github+json", "User-Agent: Game-Forge-Godot-Plugin"]))
	if error != OK:
		status_label.text = "Could not start request: " + error_string(error)

func _on_request_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		status_label.text = "GitHub request failed (HTTP %d, result %d)." % [code, result]
		sync_button.disabled = false
		return
	if request_stage == "commit_list":
		var commits = JSON.parse_string(body.get_string_from_utf8())
		if not commits is Array or commits.is_empty():
			status_label.text = "GitHub branch has no readable commit."
			sync_button.disabled = false
			return
		var commit_sha := str(commits[0].get("sha", ""))
		request_stage = "commit_detail"
		var url := "https://api.github.com/repos/%s/%s/commits/%s" % [owner_edit.text.uri_encode(), repo_edit.text.uri_encode(), commit_sha]
		var error := request_node.request(url, PackedStringArray(["Accept: application/vnd.github+json", "User-Agent: Game-Forge-Godot-Plugin"]))
		if error != OK:
			status_label.text = "Could not read commit details: " + error_string(error)
			sync_button.disabled = false
		return
	if request_stage == "commit_detail":
		var commit_data = JSON.parse_string(body.get_string_from_utf8())
		if not commit_data is Dictionary or not commit_data.has("commit"):
			status_label.text = "GitHub returned invalid commit details."
			sync_button.disabled = false
			return
		tree_sha = str(commit_data.commit.tree.sha)
		request_stage = "tree"
		var url := "https://api.github.com/repos/%s/%s/git/trees/%s?recursive=1" % [owner_edit.text.uri_encode(), repo_edit.text.uri_encode(), tree_sha]
		var error := request_node.request(url, PackedStringArray(["Accept: application/vnd.github+json", "User-Agent: Game-Forge-Godot-Plugin"]))
		if error != OK:
			status_label.text = "Could not read Git tree: " + error_string(error)
			sync_button.disabled = false
		return
	if request_stage == "tree":
		var parsed = JSON.parse_string(body.get_string_from_utf8())
		if not parsed is Dictionary or not parsed.has("tree"):
			status_label.text = "GitHub returned an invalid tree."
			sync_button.disabled = false
			return
		request_stage = "download"
		for entry in parsed.tree:
			if entry.get("type", "") != "blob":
				continue
			var path := str(entry.get("path", ""))
			if not _safe_repo_path(path):
				continue
			var blob_sha := str(entry.get("sha", ""))
			remote_shas[path] = blob_sha
			if str(local_state.get(path, "")) != blob_sha:
				pending.append({"path": path, "sha": blob_sha})
		if pending.is_empty():
			tree_sha = ""
			status_label.text = "Already up to date. No files downloaded."
			sync_button.disabled = false
			return
		status_label.text = "Downloading %d changed files…" % pending.size()
		_download_next()
		return
	var active: Dictionary = pending.pop_front()
	var path := str(active.path)
	var destination := "res://" + path
	var absolute := ProjectSettings.globalize_path(destination)
	var mkdir_error := DirAccess.make_dir_recursive_absolute(absolute.get_base_dir())
	if mkdir_error != OK and mkdir_error != ERR_ALREADY_EXISTS:
		failed_count += 1
	else:
		var file := FileAccess.open(destination, FileAccess.WRITE)
		if file == null:
			failed_count += 1
		else:
			file.store_buffer(body)
			var write_error := file.get_error()
			file.close()
			if write_error == OK:
				changed_count += 1
				local_state[path] = str(active.sha)
			else:
				failed_count += 1
	_download_next()

func _download_next() -> void:
	if pending.is_empty():
		tree_sha = ""
		request_stage = "idle"
		_save_state()
		EditorInterface.get_resource_filesystem().scan()
		status_label.text = "Sync complete · %d changed · %d failed. Same project folder rescanned." % [changed_count, failed_count]
		sync_button.disabled = false
		return
	var item: Dictionary = pending[0]
	var path_parts := PackedStringArray()
	for part in str(item.path).split("/"):
		path_parts.append(part.uri_encode())
	var encoded_path := "/".join(path_parts)
	var branch_path := branch_edit.text.strip_edges().replace(" ", "%20")
	var url := "https://raw.githubusercontent.com/%s/%s/%s/%s" % [owner_edit.text.strip_edges(), repo_edit.text.strip_edges(), branch_path, encoded_path]
	status_label.text = "Syncing %d remaining · %s" % [pending.size(), item.path]
	var error := request_node.request(url, PackedStringArray(["User-Agent: Game-Forge-Godot-Plugin"]))
	if error != OK:
		pending.pop_front()
		failed_count += 1
		_download_next()

func _safe_repo_path(path: String) -> bool:
	if path.is_empty() or path.begins_with("/") or path.contains("..") or path.contains("\\") or path.begins_with(".git/") or path.begins_with(".godot/"):
		return false
	return path.get_extension().to_lower() in ALLOWED_EXTENSIONS

func _load_state() -> void:
	if not FileAccess.file_exists(STATE_PATH):
		return
	var file := FileAccess.open(STATE_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if parsed is Dictionary:
		local_state = parsed.get("files", {})

func _save_state() -> void:
	var file := FileAccess.open(STATE_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify({"files": local_state, "branch": branch_edit.text.strip_edges(), "repo": owner_edit.text.strip_edges() + "/" + repo_edit.text.strip_edges()}))
	file.close()
