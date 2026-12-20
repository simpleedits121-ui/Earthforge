@tool
extends VBoxContainer

const REPORT_PATH := "user://earthforge_ai/diagnostics.jsonl"
const PROPOSAL_PATH := "res://.earthforge_ai/pending_proposal.json"
const HISTORY_DIR := "user://earthforge_ai/proposals"
const UDP_PORT := 43127
const MAX_PREVIEW_CHARS := 16000

var _status: Label
var _project_label: Label
var _fps_value: Label
var _memory_value: Label
var _errors_value: Label
var _records_value: Label
var _log: TextEdit
var _proposal_summary: RichTextLabel
var _original_preview: TextEdit
var _proposed_preview: TextEdit
var _approve_button: Button
var _reject_button: Button
var _timer: Timer
var _proposal: Dictionary = {}
var _proposal_original_content := ""
var _session_active := false

func _ready() -> void:
	custom_minimum_size = Vector2(340, 520)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var project_name := str(ProjectSettings.get_setting("application/config/name", "Unnamed Godot Game"))
	var heading := Label.new()
	heading.text = "GAME TEST COCKPIT"
	heading.add_theme_font_size_override("font_size", 17)
	add_child(heading)
	_project_label = Label.new()
	_project_label.text = "Project: " + project_name
	_project_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_project_label)
	_status = Label.new()
	_status.text = "Waiting for runtime telemetry"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	var metrics := GridContainer.new()
	metrics.columns = 2
	metrics.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(metrics)
	_fps_value = _metric(metrics, "FPS", "--")
	_memory_value = _metric(metrics, "MEMORY", "--")
	_errors_value = _metric(metrics, "REPORTED ERRORS", "0")
	_records_value = _metric(metrics, "LOG RECORDS", "0")
	var runtime_title := Label.new()
	runtime_title.text = "TEST SESSION CONTROLS"
	add_child(runtime_title)
	var session_row := HBoxContainer.new()
	add_child(session_row)
	_add_button(session_row, "Start test", "start_test_session")
	_add_button(session_row, "Stop test", "stop_test_session")
	var runtime_row := HBoxContainer.new()
	add_child(runtime_row)
	_add_button(runtime_row, "Reload scene", "reload_scene")
	_add_button(runtime_row, "Capture game", "capture_screenshot")
	var utility_row := HBoxContainer.new()
	add_child(utility_row)
	var refresh := Button.new()
	refresh.text = "Refresh"
	refresh.pressed.connect(_refresh_all)
	utility_row.add_child(refresh)
	var copy := Button.new()
	copy.text = "Copy session report"
	copy.pressed.connect(_copy_report)
	utility_row.add_child(copy)
	var proposal_title := Label.new()
	proposal_title.text = "AI CHANGE REVIEW  /  APPROVAL REQUIRED"
	proposal_title.add_theme_font_size_override("font_size", 15)
	add_child(proposal_title)
	_proposal_summary = RichTextLabel.new()
	_proposal_summary.custom_minimum_size = Vector2(0, 92)
	_proposal_summary.fit_content = true
	_proposal_summary.bbcode_enabled = false
	_proposal_summary.text = "No pending proposal."
	add_child(_proposal_summary)
	var preview_tabs := TabContainer.new()
	preview_tabs.custom_minimum_size = Vector2(0, 170)
	preview_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(preview_tabs)
	_original_preview = _make_preview("Original file")
	preview_tabs.add_child(_original_preview)
	_proposed_preview = _make_preview("Proposed file")
	preview_tabs.add_child(_proposed_preview)
	var approval_row := HBoxContainer.new()
	add_child(approval_row)
	_approve_button = Button.new()
	_approve_button.text = "Approve & apply"
	_approve_button.disabled = true
	_approve_button.pressed.connect(_approve_proposal)
	_approve_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	approval_row.add_child(_approve_button)
	_reject_button = Button.new()
	_reject_button.text = "Reject"
	_reject_button.disabled = true
	_reject_button.pressed.connect(_reject_proposal)
	_reject_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	approval_row.add_child(_reject_button)
	var log_title := Label.new()
	log_title.text = "DIAGNOSTIC EVENT STREAM"
	add_child(log_title)
	_log = TextEdit.new()
	_log.editable = false
	_log.custom_minimum_size = Vector2(0, 150)
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log.placeholder_text = "Runtime telemetry and reported errors appear here."
	add_child(_log)
	var safety := Label.new()
	safety.text = "Changes are never applied automatically. Review both file tabs, then approve. A backup is created before replacement."
	safety.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(safety)
	_timer = Timer.new()
	_timer.wait_time = 2.0
	_timer.timeout.connect(_refresh_all)
	add_child(_timer)
	_timer.start()
	_refresh_all()

func _metric(parent: GridContainer, caption: String, initial: String) -> Label:
	var panel := VBoxContainer.new()
	panel.custom_minimum_size = Vector2(120, 48)
	parent.add_child(panel)
	var name_label := Label.new()
	name_label.text = caption
	name_label.add_theme_font_size_override("font_size", 10)
	panel.add_child(name_label)
	var value_label := Label.new()
	value_label.text = initial
	value_label.add_theme_font_size_override("font_size", 18)
	panel.add_child(value_label)
	return value_label

func _make_preview(tab_name: String) -> TextEdit:
	var preview := TextEdit.new()
	preview.name = tab_name
	preview.editable = false
	preview.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview.placeholder_text = "No file loaded."
	return preview

func _add_button(parent: HBoxContainer, caption: String, command: String) -> void:
	var button := Button.new()
	button.text = caption
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(_send_command.bind(command))
	parent.add_child(button)

func _send_command(command: String) -> void:
	var peer := PacketPeerUDP.new()
	var error := peer.set_dest_address("127.0.0.1", UDP_PORT)
	if error == OK:
		peer.put_packet(command.to_utf8_buffer())
		_status.text = "Command sent: %s · waiting for runtime response" % command
	else:
		_status.text = "Command failed: %s" % error_string(error)

func _refresh_all() -> void:
	_refresh_logs()
	_load_proposal()

func _refresh_logs() -> void:
	if not FileAccess.file_exists(REPORT_PATH):
		_status.text = "Runtime telemetry not found. Run the game with the monitor enabled."
		_fps_value.text = "--"
		_memory_value.text = "--"
		_records_value.text = "0"
		return
	var file := FileAccess.open(REPORT_PATH, FileAccess.READ)
	if file == null:
		_status.text = "Diagnostics file could not be opened from this editor context."
		return
	var lines: PackedStringArray = file.get_as_text().split("\n", false)
	file.close()
	var error_count := 0
	var last_fps := "--"
	var last_memory := "--"
	for line in lines:
		var item = JSON.parse_string(line)
		if item is Dictionary:
			if item.get("event", "") == "reported_error":
				error_count += 1
			if item.get("event", "") == "telemetry":
				last_fps = str(item.get("fps", "--"))
				var bytes := int(item.get("static_memory_bytes", 0))
				last_memory = "%.1f MB" % (float(bytes) / 1048576.0) if bytes > 0 else "--"
			if item.get("event", "") == "test_session_started":
				_session_active = true
			elif item.get("event", "") == "test_session_stopped":
				_session_active = false
	var start := maxi(0, lines.size() - 120)
	_log.text = "\n".join(lines.slice(start))
	_fps_value.text = last_fps
	_memory_value.text = last_memory
	_errors_value.text = str(error_count)
	_records_value.text = str(lines.size())
	_status.text = "%s · %d records · %s" % [str(ProjectSettings.get_setting("application/config/name", "Game")), lines.size(), "TEST RUN ACTIVE" if _session_active else "SESSION STOPPED"]

func _load_proposal() -> void:
	_proposal.clear()
	_proposal_original_content = ""
	_approve_button.disabled = true
	_reject_button.disabled = true
	_original_preview.text = ""
	_proposed_preview.text = ""
	if not FileAccess.file_exists(PROPOSAL_PATH):
		_proposal_summary.text = "No pending proposal. Waiting for res://.earthforge_ai/pending_proposal.json."
		return
	var file := FileAccess.open(PROPOSAL_PATH, FileAccess.READ)
	if file == null:
		_proposal_summary.text = "Proposal exists but cannot be read."
		return
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		_proposal_summary.text = "Invalid proposal JSON. Approval disabled."
		return
	_proposal = parsed
	var target := str(_proposal.get("target_path", ""))
	var summary := str(_proposal.get("summary", "No summary supplied"))
	var content: Variant = _proposal.get("content", null)
	var valid := _is_safe_target(target) and content is String and not str(_proposal.get("proposal_id", "")).is_empty() and str(content).length() <= 1000000
	_proposal_summary.text = "ID: %s\nTarget: %s\n\n%s\n\n%s" % [str(_proposal.get("proposal_id", "unnamed")), target, summary, "Review the original and proposed tabs." if valid else "Invalid, oversized or unsafe proposal."]
	if valid:
		var original := FileAccess.open(target, FileAccess.READ)
		if original == null:
			valid = false
			_proposal_summary.text += "\nOriginal file could not be read."
		else:
			var original_content := original.get_as_text()
			_proposal_original_content = original_content
			_original_preview.text = _preview_text(original_content)
			original.close()
			_proposed_preview.text = _preview_text(content)
	_approve_button.disabled = not valid
	_reject_button.disabled = not valid

func _preview_text(value: String) -> String:
	if value.length() <= MAX_PREVIEW_CHARS:
		return value
	return value.left(MAX_PREVIEW_CHARS) + "\n\n[Preview truncated. Full content is retained for approval.]"

func _is_safe_target(path: String) -> bool:
	if not path.begins_with("res://") or path.contains("..") or path.contains("\\"):
		return false
	if path == "res://project.godot" or path.begins_with("res://.godot/"):
		return false
	return path.get_extension() in ["gd", "tscn", "tres", "gdshader", "cfg", "json", "md"]

func _approve_proposal() -> void:
	var target := str(_proposal.get("target_path", ""))
	var content: Variant = _proposal.get("content", null)
	if not _is_safe_target(target) or not content is String or str(content).length() > 1000000 or not FileAccess.file_exists(target):
		_status.text = "Approval blocked: invalid target or proposal."
		return
	var current_file := FileAccess.open(target, FileAccess.READ)
	if current_file == null:
		_status.text = "Approval failed: original file could not be read."
		return
	var current_content := current_file.get_as_text()
	current_file.close()
	if current_content != _proposal_original_content:
		_status.text = "Approval blocked: target changed after preview. Refresh and review the new original."
		_load_proposal()
		return
	var directory_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(HISTORY_DIR))
	if directory_error != OK:
		_status.text = "Approval failed: backup directory could not be created."
		return
	var stamp := str(Time.get_unix_time_from_system())
	var backup_path := HISTORY_DIR.path_join(stamp + "_" + target.get_file() + ".bak")
	var backup := FileAccess.open(backup_path, FileAccess.WRITE)
	if backup == null:
		_status.text = "Approval failed: backup could not be created."
		return
	backup.store_string(current_content)
	var backup_error := backup.get_error()
	backup.close()
	if backup_error != OK:
		_status.text = "Approval failed: backup write was incomplete."
		return
	var temporary_path := target + ".cockpit.tmp"
	var temporary := FileAccess.open(temporary_path, FileAccess.WRITE)
	if temporary == null:
		_status.text = "Approval failed: temporary replacement could not be created."
		return
	temporary.store_string(content)
	var write_error := temporary.get_error()
	temporary.close()
	if write_error != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary_path))
		_status.text = "Approval failed: replacement write was incomplete."
		return
	var rename_error := DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary_path), ProjectSettings.globalize_path(target))
	if rename_error != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary_path))
		_status.text = "Approval failed: atomic replacement failed (%s). Backup retained at %s" % [error_string(rename_error), backup_path]
		return
	var archive_error := _archive_proposal("approved_" + stamp + ".json")
	if archive_error != OK:
		_status.text = "File applied and backup saved, but proposal archival failed (%s). Remove the pending proposal manually to prevent reuse." % error_string(archive_error)
		return
	_status.text = "Approved and applied. Backup: %s" % backup_path
	_proposal.clear()
	_refresh_all()

func _reject_proposal() -> void:
	var stamp := str(Time.get_unix_time_from_system())
	var archive_error := _archive_proposal("rejected_" + stamp + ".json")
	if archive_error != OK:
		_status.text = "Rejection failed: proposal could not be archived (%s)." % error_string(archive_error)
		return
	_proposal.clear()
	_status.text = "Proposal rejected. No project files changed."
	_refresh_all()

func _archive_proposal(filename: String) -> Error:
	var directory_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(HISTORY_DIR))
	if directory_error != OK:
		return directory_error
	var destination := HISTORY_DIR.path_join(filename)
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(PROPOSAL_PATH), ProjectSettings.globalize_path(destination))
func _copy_report() -> void:
	_refresh_logs()
	var project_name := str(ProjectSettings.get_setting("application/config/name", "Unnamed Godot Game"))
	DisplayServer.clipboard_set("GAME TEST SESSION REPORT\nProject: %s\n\n%s" % [project_name, _log.text])
	_status.text = "Session diagnostics copied to clipboard"
