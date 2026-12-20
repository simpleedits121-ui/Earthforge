@tool
extends VBoxContainer

const REPORT_PATH := "user://earthforge_ai/diagnostics.jsonl"
const UDP_PORT := 43127
var _status: Label
var _log: TextEdit
var _timer: Timer

func _ready() -> void:
	custom_minimum_size = Vector2(300, 420)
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
	_add_button(row, "Reload game scene", "reload_scene")
	_add_button(row, "Capture screenshot", "capture_screenshot")
	var tools_row := HBoxContainer.new()
	add_child(tools_row)
	var refresh := Button.new()
	refresh.text = "Refresh logs"
	refresh.pressed.connect(_refresh_logs)
	tools_row.add_child(refresh)
	var copy := Button.new()
	copy.text = "Copy report"
	copy.pressed.connect(_copy_report)
	tools_row.add_child(copy)
	_log = TextEdit.new()
	_log.editable = false
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log.placeholder_text = "Runtime telemetry and reported errors appear here."
	add_child(_log)
	var approval := Label.new()
	approval.text = "AI edits: approval required. ChatGPT connection is not configured yet."
	approval.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(approval)
	_timer = Timer.new()
	_timer.wait_time = 2.0
	_timer.timeout.connect(_refresh_logs)
	add_child(_timer)
	_timer.start()
	_refresh_logs()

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
		_status.text = "Sent command: %s (waiting for runtime)" % command
	else:
		_status.text = "Could not contact runtime bridge: %s" % error_string(error)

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
	_status.text = "Runtime diagnostics connected · %d records" % lines.size()

func _copy_report() -> void:
	_refresh_logs()
	DisplayServer.clipboard_set(_log.text)
	_status.text = "Visible diagnostic report copied"
