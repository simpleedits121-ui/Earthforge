extends Node
class_name EarthforgeProgression
## Saveable milestone tracker driven by successful gameplay actions.
signal objective_changed(title: String, progress: int, target: int)
signal milestone_unlocked(title: String)
const OBJECTIVES := [
 {"id":"first_harvest","title":"Gather supplies","event":"harvest","target":3,"reward":"A reliable start"},
 {"id":"first_shelter","title":"Establish shelter","event":"build","target":1,"reward":"A place to call home"},
 {"id":"field_tools","title":"Prepare a tool","event":"craft","target":1,"reward":"Ready for deeper exploration"},
 {"id":"underground","title":"Open the underground","event":"excavation","target":1,"reward":"The depths await"}
]
var counters: Dictionary = {}
var completed: Dictionary = {}
var unlocked: Dictionary = {}
var survival_days := 0
var best_stamina := 0.0
func _ready() -> void:
 for objective in OBJECTIVES:
  var objective_id := String(objective.id)
  counters[objective_id] = 0
  completed[objective_id] = false
func record_event(event_name: String, amount: int = 1) -> void:
 if amount <= 0:
  return
 for objective in OBJECTIVES:
  var objective_id := String(objective.id)
  if String(objective.event) != event_name or bool(completed.get(objective_id, false)):
   continue
  var progress := mini(int(objective.target), int(counters.get(objective_id, 0)) + amount)
  counters[objective_id] = progress
  if progress >= int(objective.target):
   completed[objective_id] = true
   unlocked[objective_id] = true
   milestone_unlocked.emit(String(objective.title))
  objective_changed.emit(String(objective.title), progress, int(objective.target))
func update_survival(_hunger: float, _thirst: float, _warmth: float, current_stamina: float, day: int) -> void:
 best_stamina = maxf(best_stamina, current_stamina)
 survival_days = maxi(survival_days, day + 1)
func current_objective() -> Dictionary:
 for objective in OBJECTIVES:
  var objective_id := String(objective.id)
  if not bool(completed.get(objective_id, false)):
   return {"id":objective_id,"title":String(objective.title),"progress":int(counters.get(objective_id, 0)),"target":int(objective.target),"reward":String(objective.reward)}
 return {"id":"complete","title":"Expedition milestones complete","progress":1,"target":1,"reward":"Keep exploring"}
func export_state() -> Dictionary:
 return {"version":1,"counters":counters.duplicate(true),"completed":completed.duplicate(true),"unlocked":unlocked.duplicate(true),"survival_days":survival_days,"best_stamina":best_stamina}
func import_state(data: Dictionary) -> void:
 if int(data.get("version", 0)) != 1:
  return
 var saved_counters: Dictionary = data.get("counters", {})
 var saved_completed: Dictionary = data.get("completed", {})
 var saved_unlocked: Dictionary = data.get("unlocked", {})
 for objective in OBJECTIVES:
  var objective_id := String(objective.id)
  counters[objective_id] = clampi(int(saved_counters.get(objective_id, 0)), 0, int(objective.target))
  completed[objective_id] = bool(saved_completed.get(objective_id, false))
  unlocked[objective_id] = bool(saved_unlocked.get(objective_id, false))
 survival_days = maxi(0, int(data.get("survival_days", 0)))
 best_stamina = clampf(float(data.get("best_stamina", 0.0)), 0.0, 100.0)
