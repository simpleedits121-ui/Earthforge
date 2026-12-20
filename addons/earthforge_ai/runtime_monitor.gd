extends Node
## Reusable Godot runtime telemetry and local test-control receiver.

const UDP_PORT := 43127
const LOG_PATH := "user://earthforge_ai/diagnostics.jsonl"
const SCREENSHOT_PATH := "user://earthforge_ai/latest_viewport.png"
var _server := UDPServer.new()
var _cockpit_peer := PacketPeerUDP.new()
var _peer: PacketPeerUDP
var _log: FileAccess
var _sample_elapsed := 0.0
var _sample_frame_time := 0.0
var _sample_frame_count := 0
var _session_id := ""
var _project_name := ""
var _project_id := ""
var _listen_error := OK
var _test_session_active := false
var _test_session_started_at := 0.0

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://earthforge_ai"))
	_log = FileAccess.open(LOG_PATH, FileAccess.READ_WRITE)
	if _log != null:
		_log.seek_end()
	_listen_error = _server.listen(UDP_PORT, "127.0.0.1")
	_cockpit_peer.set_dest_address("127.0.0.1", 43128)
	_project_name = str(ProjectSettings.get_setting("application/config/name", "Unnamed Godot Game"))
	_project_id = str(hash(ProjectSettings.globalize_path("res://")))
	_write_event("monitor_started", {
		"project_version": str(ProjectSettings.get_setting("application/config/version", "unspecified")),
		"engine": "godot",
		"adapter_version": "0.3.0",
		"engine_version": Engine.get_version_info(),
		"platform": OS.get_name(),
		"device_model": OS.get_model(),
		"processor": OS.get_processor_name(),
		"renderer": str(RenderingServer.get_video_adapter_name()),
		"udp_port": UDP_PORT,
		"listen_error": _listen_error
	})

func _process(delta: float) -> void:
	_server.poll()
	while _server.is_connection_available():
		_peer = _server.take_connection()
	if _peer != null:
		while _peer.get_available_packet_count() > 0:
			_handle_command(_peer.get_packet().get_string_from_utf8())
	_sample_elapsed += delta
	_sample_frame_time += delta
	_sample_frame_count += 1
	if _sample_elapsed >= 1.0:
		var sample_duration := _sample_elapsed
		var average_frame_time := (_sample_frame_time * 1000.0) / float(maxi(1, _sample_frame_count))
		_sample_elapsed = 0.0
		_sample_frame_time = 0.0
		_sample_frame_count = 0
		var values := {
			"fps": Engine.get_frames_per_second(),
			"average_frame_time_ms": average_frame_time,
			"sample_duration_seconds": sample_duration,
			"static_memory_bytes": Performance.get_monitor(Performance.MEMORY_STATIC),
			"object_count": Performance.get_monitor(Performance.OBJECT_COUNT),
			"node_count": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
			"test_session_active": _test_session_active
		}
		_write_event("telemetry", values)

func report_error(message: String, context: String = "") -> void:
	_write_event("reported_error", {"message": message, "context": context})

func _handle_command(command: String) -> void:
	match command.strip_edges():
		"start_test_session":
			if not _test_session_active:
				_test_session_active = true
				_session_id = str(Time.get_unix_time_from_system()) + "-" + str(randi())
				_test_session_started_at = Time.get_unix_time_from_system()
				_write_event("test_session_started", {})
		"stop_test_session":
			if _test_session_active:
				var duration := Time.get_unix_time_from_system() - _test_session_started_at
				_test_session_active = false
				_write_event("test_session_stopped", {"duration_seconds": duration})
				_session_id = ""
		"reload_scene":
			_write_event("command", {"name": "reload_scene", "accepted": true})
			get_tree().call_deferred("reload_current_scene")
		"capture_screenshot":
			var image := get_viewport().get_texture().get_image()
			var result := image.save_png(SCREENSHOT_PATH)
			_write_event("screenshot", {"path": SCREENSHOT_PATH, "error": result})
		_:
			_write_event("unknown_command", {"value": command})

func _write_event(event_name: String, values: Dictionary = {}) -> void:
	var record := values.duplicate(true)
	record["schema_version"] = 1
	record["event"] = event_name
	record["unix_time"] = Time.get_unix_time_from_system()
	record["project_id"] = _project_id
	record["project_name"] = _project_name
	if not _session_id.is_empty():
		record["session_id"] = _session_id
	var encoded := JSON.stringify(record)
	# The cockpit bridge must remain usable even if the optional local log cannot be opened.
	if _log != null:
		_log.store_line(encoded)
		_log.flush()
	_cockpit_peer.put_packet(encoded.to_utf8_buffer())

func _exit_tree() -> void:
	_server.stop()
	if _log != null:
		_log.close()
