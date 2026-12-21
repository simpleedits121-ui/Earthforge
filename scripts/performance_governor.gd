extends Node
class_name EarthforgePerformanceGovernor
## Frame-time based quality governor with real rolling metrics and hysteresis.

signal tier_changed(tier: int, label: String)

@export var sample_interval := 1.0
@export var downgrade_fps := 48.0
@export var upgrade_fps := 57.0
@export var minimum_hold_seconds := 10.0
var tier := 0 # Start on the safe mobile profile; earn higher tiers from measured headroom.
var average_fps := 0.0
var avg_frame_ms := 0.0
var p95_frame_ms := 0.0
var peak_frame_ms := 0.0
var _sample_time := 0.0
var _frames := 0
var _frame_samples_ms: PackedFloat32Array = PackedFloat32Array()
var _hold_time := 0.0
var _low_samples := 0
var _high_samples := 0

func _process(delta: float) -> void:
	_sample_time += delta
	_hold_time += delta
	_frames += 1
	_frame_samples_ms.append(maxf(0.0, delta * 1000.0))
	if _sample_time < sample_interval:
		return
	average_fps = float(_frames) / maxf(_sample_time, 0.001)
	avg_frame_ms = (_sample_time * 1000.0) / float(maxi(1, _frames))
	if not _frame_samples_ms.is_empty():
		var sorted := Array(_frame_samples_ms)
		sorted.sort()
		var p95_idx := clampi(int(floor(float(sorted.size() - 1) * 0.95)), 0, sorted.size() - 1)
		p95_frame_ms = float(sorted[p95_idx])
		peak_frame_ms = float(sorted[sorted.size() - 1])
	_frame_samples_ms.clear()
	_sample_time = 0.0
	_frames = 0
	if average_fps < downgrade_fps:
		_low_samples += 1
		_high_samples = 0
	elif average_fps > upgrade_fps:
		_high_samples += 1
		_low_samples = 0
	else:
		_low_samples = 0
		_high_samples = 0
	if _hold_time < minimum_hold_seconds:
		return
	if _low_samples >= 1 and tier > 0:
		_set_tier(tier - 1)
	elif _high_samples >= 12 and tier < 2:
		_set_tier(tier + 1)

func static_memory_mb() -> float:
	return float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)

func snapshot() -> Dictionary:
	return {
		"tier": tier,
		"label": quality_label(),
		"fps": average_fps,
		"avg_frame_ms": avg_frame_ms,
		"p95_frame_ms": p95_frame_ms,
		"peak_frame_ms": peak_frame_ms,
		"memory_mb": static_memory_mb()
	}

func _set_tier(next_tier: int) -> void:
	tier = clampi(next_tier, 0, 2)
	_hold_time = 0.0
	_low_samples = 0
	_high_samples = 0
	var labels := ["LOW", "BALANCED", "HIGH"]
	tier_changed.emit(tier, labels[tier])

func quality_label() -> String:
	return ["LOW", "BALANCED", "HIGH"][tier]
