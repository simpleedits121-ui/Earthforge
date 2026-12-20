extends CanvasLayer

const LOG_PATH := "user://game_forge/telemetry.jsonl"
const SAMPLE_INTERVAL := 0.5
var elapsed := 0.0
var panel: PanelContainer
var label: Label
var error_count := 0

func _ready() -> void:
	layer = 100
	_build_hud()
	_log_event({"event": "test_started", "time": Time.get_datetime_string_from_system(), "device": OS.get_model_name(), "renderer": str(Engine.get_version_info())})

func _process(delta: float) -> void:
	elapsed += delta
	if elapsed < SAMPLE_INTERVAL:
		return
	elapsed = 0.0
	var fps := Engine.get_frames_per_second()
	var frame_ms := 1000.0 / maxf(float(fps), 1.0)
	var static_mb := float(Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0
	var objects := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	label.text = "GAME FORGE TEST HUD\nFPS  %d     FRAME  %.1f ms\nMEMORY  %.1f MB     OBJECTS  %d\nDEVICE  %s\nERRORS  %d" % [fps, frame_ms, static_mb, objects, OS.get_model_name(), error_count]
	_log_event({"event": "telemetry", "fps": fps, "frame_ms": frame_ms, "static_memory_mb": static_mb, "object_count": objects, "time": Time.get_ticks_msec()})

func report_error(message: String, context: String = "") -> void:
	error_count += 1
	_log_event({"event": "reported_error", "message": message, "context": context, "time": Time.get_datetime_string_from_system()})

func _build_hud() -> void:
	panel = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.position = Vector2(12, 12)
	panel.custom_minimum_size = Vector2(310, 112)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.04, 0.06, 0.82)
	style.border_color = Color(0.2, 0.85, 0.75, 0.8)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 7
	style.content_margin_bottom = 7
	panel.add_theme_stylebox_override("panel", style)
	label = Label.new()
	label.add_theme_color_override("font_color", Color(0.8, 1.0, 0.95))
	label.add_theme_font_size_override("font_size", 13)
	panel.add_child(label)
	add_child(panel)

func _log_event(data: Dictionary) -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://game_forge"))
	if dir_error != OK and dir_error != ERR_ALREADY_EXISTS:
		return
	var file := FileAccess.open(LOG_PATH, FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open(LOG_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.seek_end()
	file.store_line(JSON.stringify(data))
	file.close()
