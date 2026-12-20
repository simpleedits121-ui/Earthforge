@tool
extends VBoxContainer

const REPORT_PATH := "user://earthforge_ai/diagnostics.jsonl"
const PROPOSAL_PATH := "res://.earthforge_ai/pending_proposal.json"
const HISTORY_DIR := "user://earthforge_ai/proposals"
const UDP_PORT := 43127
var _status: Label
var _log: TextEdit
var _proposal_summary: RichTextLabel
var _approve_button: Button
var _reject_button: Button
var _timer: Timer
var _proposal: Dictionary = {}

func _ready() -> void:
	custom_minimum_size = Vector2(320, 480)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var title := Label.new()
	title.text = "EARTHFORGE AI COCKPIT"
	title.add_theme_font_size_override("font_size", 18)
	add_child(title)
	_status = Label.new()
	_status.text = "Runtime bridge: waiting for game"
	add_child(_status)
	var row := HBoxContainer.new()
	add_child(row)
	_add_button(row, "Reload game", "reload_scene")
	_add_button(row, "Game screenshot", "capture_screenshot")
	var tools_row := HBoxContainer.new()
	add_child(tools_row)
	var refresh := Button.new()
	refresh.text = "Refresh"
	refresh.pressed.connect(_refresh_all)
	tools_row.add_child(refresh)
	var copy := Button.new()
	copy.text = "Copy diagnostics"
	copy.pressed.connect(_copy_report)
	tools_row.add_child(copy)
	var proposal_title := Label.new()
	proposal_title.text = "AI CHANGE REVIEW"
	proposal_title.add_theme_font_size_override("font_size", 15)
	add_child(proposal_title)
	_proposal_summary = RichTextLabel.new()
	_proposal_summary.custom_minimum_size = Vector2(0, 110)
	_proposal_summary.fit_content = true
	_proposal_summary.bbcode_enabled = false
	_proposal_summary.text = "No pending AI proposal."
	add_child(_proposal_summary)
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
	log_title.text = "RUNTIME DIAGNOSTICS"
	add_child(log_title)
	_log = TextEdit.new()
	_log.editable = false
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log.placeholder_text = "Runtime telemetry and reported errors appear here."
	add_child(_log)
	var safety := Label.new()
	safety.text = "No AI file changes are applied without pressing Approve. Approved files are backed up first."
	safety.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(safety)
	_timer = Timer.new()
	_timer.wait_time = 1.5
	_timer.timeout.connect(_refresh_all)
	add_child(_timer)
	_timer.start()
	_refresh_all()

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
		_status.text = "Sent runtime command: %s" % command
	else:
		_status.text = "Runtime command failed: %s" % error_string(error)

func _refresh_all() -> void:
	_refresh_logs()
	_load_proposal()

func _refresh_logs() -> void:
	if not FileAccess.file_exists(REPORT_PATH):
		_status.text = "Runtime bridge: waiting for game telemetry"
		return
	var file := FileAccess.open(REPORT_PATH, FileAccess.READ)
	if file == null:
		_status.text = "Diagnostics file could not be opened"
		return
	var lines: PackedStringArray = file.get_as_text().split("\n", false)
	file.close()
	var start := maxi(0, lines.size() - 100)
	_log.text = "\n".join(lines.slice(start))
	_status.text = "Runtime diagnostics · %d records" % lines.size()

func _load_proposal() -> void:
	_proposal.clear()
	_approve_button.disabled = true
	_reject_button.disabled = true
	if not FileAccess.file_exists(PROPOSAL_PATH):
		_proposal_summary.text = "No pending AI proposal. Waiting for .earthforge_ai/pending_proposal.json."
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
	var valid := _is_safe_target(target) and content is String and not str(_proposal.get("proposal_id", "")).is_empty()
	_proposal_summary.text = "Proposal: %s\nTarget: %s\n\n%s\n\n%s" % [str(_proposal.get("proposal_id", "unnamed")), target, summary, "Ready for your review." if valid else "Invalid or unsafe proposal."]
	_approve_button.disabled = not valid
	_reject_button.disabled = not valid

func _is_safe_target(path: String) -> bool:
	if not path.begins_with("res://") or path.contains("..") or path.contains("\\"):
		return false
	if path == "res://project.godot" or path.begins_with("res://.godot/"):
		return false
	return path.get_extension() in ["gd", "tscn", "tres", "gdshader", "cfg", "json", "md"]

func _approve_proposal() -> void:
	var target := str(_proposal.get("target_path", ""))
	var content: Variant = _proposal.get("content", null)
	if not _is_safe_target(target) or not content is String or not FileAccess.file_exists(target):
		_status.text = "Approval blocked: invalid target or proposal."
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(HISTORY_DIR))
	var stamp := str(Time.get_unix_time_from_system())
	var backup_path := HISTORY_DIR.path_join(stamp + "_" + target.get_file() + ".bak")
	var old_file := FileAccess.open(target, FileAccess.READ)
	if old_file == null:
		_status.text = "Approval failed: original file could not be read."
		return
	var old_content := old_file.get_as_text()
	old_file.close()
	var backup := FileAccess.open(backup_path, FileAccess.WRITE)
	if backup == null:
		_status.text = "Approval failed: backup could not be created."
		return
	backup.store_string(old_content)
	backup.close()
	var replacement := FileAccess.open(target, FileAccess.WRITE)
	if replacement == null:
		_status.text = "Approval failed: target is not writable."
		return
	replacement.store_string(content)
	replacement.close()
	_archive_proposal("approved_" + stamp + ".json")
	_status.text = "Approved and applied. Backup: %s" % backup_path
	_proposal.clear()
	_refresh_all()

func _reject_proposal() -> void:
	var stamp := str(Time.get_unix_time_from_system())
	_archive_proposal("rejected_" + stamp + ".json")
	_proposal.clear()
	_status.text = "Proposal rejected. No project files changed."
	_refresh_all()

func _archive_proposal(filename: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(HISTORY_DIR))
	var destination := HISTORY_DIR.path_join(filename)
	DirAccess.rename_absolute(ProjectSettings.globalize_path(PROPOSAL_PATH), ProjectSettings.globalize_path(destination))

func _copy_report() -> void:
	_refresh_logs()
	DisplayServer.clipboard_set(_log.text)
	_status.text = "Visible diagnostics copied"
