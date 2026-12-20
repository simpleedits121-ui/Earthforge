extends Node
class_name EarthforgeClimateSystem
## Deterministic lightweight climate simulation. No per-frame particles or physics bodies.

const WEATHER_NAMES := ["CLEAR", "OVERCAST", "RAIN", "FOG"]
const SEASON_NAMES := ["SPRING", "SUMMER", "AUTUMN", "WINTER"]
const TRANSITION_SECONDS := 180.0

var world_seed := 481516
var weather_index := 0
var transition_count := 0
var transition_elapsed := 0.0
var current_day := 0

func configure(seed_value: int, day_value: int = 0) -> void:
	world_seed = seed_value
	current_day = maxi(0, day_value)
	transition_count = 0
	transition_elapsed = 0.0
	weather_index = posmod(absi(hash(Vector2i(world_seed, current_day))), WEATHER_NAMES.size())

func advance(delta: float, day_value: int) -> void:
	if delta <= 0.0:
		return
	current_day = maxi(0, day_value)
	transition_elapsed += delta
	while transition_elapsed >= TRANSITION_SECONDS:
		transition_elapsed -= TRANSITION_SECONDS
		transition_count += 1
		var selector := absi(hash(Vector3i(world_seed, current_day, transition_count)))
		weather_index = posmod(weather_index + 1 + selector % 3, WEATHER_NAMES.size())

func season_index(day_value: int = -1) -> int:
	var day := current_day if day_value < 0 else maxi(0, day_value)
	return posmod(int(floor(float(day) / 7.0)), SEASON_NAMES.size())

func snapshot() -> Dictionary:
	var result := {
		"weather": WEATHER_NAMES[weather_index],
		"season": SEASON_NAMES[season_index()],
		"hunger_rate": 1.0,
		"thirst_rate": 1.0,
		"warmth_modifier": 0.0,
		"sunlight_multiplier": 1.0
	}
	match weather_index:
		1:
			result["sunlight_multiplier"] = 0.78
			result["warmth_modifier"] = -0.12
			result["thirst_rate"] = 0.92
		2:
			result["sunlight_multiplier"] = 0.62
			result["warmth_modifier"] = -0.42
			result["thirst_rate"] = 0.48
		3:
			result["sunlight_multiplier"] = 0.70
			result["warmth_modifier"] = -0.30
			result["hunger_rate"] = 1.08
	var season := season_index()
	if season == 1:
		result["warmth_modifier"] += 0.18
		result["thirst_rate"] *= 1.12
	elif season == 3:
		result["warmth_modifier"] -= 0.24
		result["hunger_rate"] *= 1.08
	return result

func display_label() -> String:
	var state := snapshot()
	return "%s • %s" % [String(state["season"]), String(state["weather"])]

func export_state() -> Dictionary:
	return {"version": 1, "world_seed": world_seed, "weather_index": weather_index, "transition_count": transition_count, "transition_elapsed": transition_elapsed, "current_day": current_day}

func import_state(data: Variant, day_fallback: int = 0) -> void:
	if not data is Dictionary or int(data.get("version", 0)) != 1:
		configure(world_seed, day_fallback)
		return
	world_seed = int(data.get("world_seed", world_seed))
	current_day = maxi(0, int(data.get("current_day", day_fallback)))
	weather_index = clampi(int(data.get("weather_index", 0)), 0, WEATHER_NAMES.size() - 1)
	transition_count = maxi(0, int(data.get("transition_count", 0)))
	transition_elapsed = clampf(float(data.get("transition_elapsed", 0.0)), 0.0, TRANSITION_SECONDS)
