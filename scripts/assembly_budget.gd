extends Node
class_name EarthforgeAssemblyBudget
## Runs queued main-thread assembly steps under a time and item budget.

@export var max_steps_per_frame := 1
@export var target_budget_ms := 2.0
var _queue: Array[Dictionary] = []
var completed_steps := 0
var last_frame_ms := 0.0

signal step_completed(owner_id: String, step_id: String)
signal job_finished(owner_id: String)

func enqueue(owner_id: String, step_id: String, callback: Callable) -> void:
	# Replace stale queued work for the same region/step (e.g. repeated mining edits).
	for i in range(_queue.size() - 1, -1, -1):
		if String(_queue[i].owner) == owner_id and String(_queue[i].step) == step_id:
			_queue.remove_at(i)
	_queue.append({"owner": owner_id, "step": step_id, "call": callback})

func cancel_owner(owner_id: String) -> void:
	for i in range(_queue.size() - 1, -1, -1):
		if String(_queue[i].owner) == owner_id:
			_queue.remove_at(i)

func _process(_delta: float) -> void:
	var start := Time.get_ticks_usec()
	var steps := 0
	while not _queue.is_empty() and steps < maxi(1, max_steps_per_frame):
		var job: Dictionary = _queue.pop_front()
		var callback: Callable = job.call
		if callback.is_valid():
			callback.call()
		steps += 1
		completed_steps += 1
		step_completed.emit(String(job.owner), String(job.step))
		if Time.get_ticks_usec() - start >= int(target_budget_ms * 1000.0):
			break
	last_frame_ms = float(Time.get_ticks_usec() - start) / 1000.0
	if _queue.is_empty() and steps > 0:
		job_finished.emit("")
