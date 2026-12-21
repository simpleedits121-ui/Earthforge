extends SceneTree
func _initialize() -> void:
 var script: Script = load("res://scripts/expedition_progression.gd")
 if script == null:
  push_error("Progression script failed to load")
  quit(1)
  return
 var progression: Node = script.new()
 root.add_child(progression)
 progression.record_event("harvest", 2)
 if int(progression.current_objective().get("progress", -1)) != 2:
  push_error("Objective progress did not advance")
  quit(1)
  return
 progression.record_event("harvest", 2)
 var saved: Dictionary = progression.export_state()
 if not bool(saved.get("completed", {}).get("first_harvest", false)):
  push_error("Milestone did not complete")
  quit(1)
  return
 var restored: Node = script.new()
 root.add_child(restored)
 restored.import_state(saved)
 if not bool(restored.export_state().get("completed", {}).get("first_harvest", false)):
  push_error("Progression persistence failed")
  quit(1)
  return
 restored.free()
 progression.free()
 print("EARTHFORGE PROGRESSION TESTS PASSED")
 quit(0)
