extends RefCounted
class_name EarthforgeSurvivalModel
## Deterministic, data-oriented survival simulation.
## The caller supplies environmental exposure and actions; no UI dependencies.

signal condition_changed(condition: String, active: bool)
signal player_died(cause: String)

var hunger := 100.0
var hydration := 100.0
var body_temperature := 37.0
var stamina := 100.0
var health := 100.0
var exposure := {"cold": 0.0, "heat": 0.0, "wet": 0.0}
var alive := true
var _conditions: Dictionary = {}

func tick(delta: float, ambient_c: float, wetness: float, shelter: float, exertion: float) -> void:
	if not alive:
		return
	var dt := minf(delta, 1.0)
	hunger = maxf(0.0, hunger - dt * (0.035 + exertion * 0.025))
	hydration = maxf(0.0, hydration - dt * (0.055 + exertion * 0.055 + maxf(ambient_c - 25.0, 0.0) * 0.003))
	stamina = clampf(stamina + dt * (8.0 - exertion * 12.0), 0.0, 100.0)
	exposure.wet = move_toward(float(exposure.wet), wetness, dt * 0.08)
	var insulation := shelter * 0.65 + (100.0 - float(exposure.wet)) * 0.002
	var target_temp := ambient_c + 28.0 + insulation * 0.08 - exertion * 0.8
	body_temperature = move_toward(body_temperature, clampf(target_temp, 30.0, 40.0), dt * 0.012)
	if hunger <= 0.0 or hydration <= 0.0:
		health = maxf(0.0, health - dt * (0.16 if hydration <= 0.0 else 0.08))
	if body_temperature < 35.0 or body_temperature > 39.0:
		health = maxf(0.0, health - dt * 0.12)
	_set_condition("starving", hunger < 20.0)
	_set_condition("dehydrated", hydration < 20.0)
	_set_condition("hypothermia", body_temperature < 35.0)
	_set_condition("heat_stress", body_temperature > 39.0)
	_set_condition("exhausted", stamina < 12.0)
	if health <= 0.0:
		alive = false
		player_died.emit("exposure_or_deprivation")

func _set_condition(name: String, active: bool) -> void:
	if bool(_conditions.get(name, false)) != active:
		_conditions[name] = active
		condition_changed.emit(name, active)

func eat(nutrition: float) -> void:
	if alive:
		hunger = clampf(hunger + nutrition, 0.0, 100.0)

func drink(hydration_value: float, contamination: float = 0.0) -> void:
	if not alive:
		return
	hydration = clampf(hydration + hydration_value, 0.0, 100.0)
	if contamination > 0.0:
		health = maxf(0.0, health - contamination * 0.08)

func rest(seconds: float) -> void:
	if alive:
		stamina = clampf(stamina + seconds * 0.4, 0.0, 100.0)

func snapshot() -> Dictionary:
	return {"hunger": hunger, "hydration": hydration, "body_temperature": body_temperature, "stamina": stamina, "health": health, "alive": alive}
