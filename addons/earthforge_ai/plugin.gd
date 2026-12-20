@tool
extends EditorPlugin

const DOCK_SCRIPT = preload("res://addons/earthforge_ai/editor_dock.gd")
var _dock: Control

func _enter_tree() -> void:
	_dock = DOCK_SCRIPT.new()
	_dock.name = "Game Test Cockpit"
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, _dock)

func _exit_tree() -> void:
	if is_instance_valid(_dock):
		remove_control_from_docks(_dock)
		_dock.queue_free()
