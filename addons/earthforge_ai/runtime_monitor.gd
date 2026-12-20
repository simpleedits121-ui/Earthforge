extends Node
## Lightweight runtime telemetry and local scene-reload/screenshot command receiver.
## Commands are accepted only from the device loopback interface.

const UDP_PORT := 43127
const LOG_PATH := "user://earthforge_ai/diagnostics.jsonl"
const SCREENSHOT_PATH := "user://earthforge_ai/latest_viewport.png"
var _server := UDPServer.new()
var _peer: PacketPeerUDP
var _log: FileAccess
var _sample_elapsed := 0.0
var _listen_error := OK

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://earthforge_ai"))
	_log = FileAccess.open(LOG_PATH, FileAccess.READ_WRITE)
	if _log != null:
		_log.seek_end()
	_listen_error = _server.listen(UDP_PORT, "127.0.0.1")
	_write_event("monitor_started", {"udp_port": UDP_PORT, "listen_error": _listen_error})

func _process(delta: float) -> void:
	_server.poll()
	while _server.is_connection_available():
		_peer = _server.take_connection()
	if _peer != null:
		while _peer.get_available_packet_count() > 0:
			_handle_command(_peer.get_packet().get_string_from_utf8())
	_sample_elapsed += delta
	if _sample_elapsed >= 1.0:
		_sample_elapsed = 0.0
		_write_event("telemetry", {
			"fps": Engine.get_frames_per_second(),
			"frame_time_ms": delta * 1000.0,
			"static_memory_bytes": Performance.get_monitor(Performance.MEMORY_STATIC),
			"object_count": Performance.get_monitor(Performance.OBJECT_COUNT),
			"node_count": Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
		})

func report_error(message: String, context: String = "") -> void:
	_write_event("reported_error", {"message": message, "context": context})

func _handle_command(command: String) -> void:
	match command.strip_edges():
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
	if _log == null:
		return
	var record := values.duplicate(true)
	record["event"] = event_name
	record["unix_time"] = Time.get_unix_time_from_system()
	_log.store_line(JSON.stringify(record))
	_log.flush()

func _exit_tree() -> void:
	_server.stop()
	if _log != null:
		_log.close()
