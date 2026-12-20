extends RefCounted
class_name EarthforgeMobileQualityProfile
## Conservative mobile presets. Runtime adaptation should be driven by measured frame time.

static func settings_for_tier(tier: int) -> Dictionary:
	match clampi(tier, 0, 2):
		0:
			return {"shadow_distance": 18.0, "shadow_enabled": false, "foliage_density": 0.45, "lod_bias": 1, "assembly_budget_ms": 1.0, "region_radius": 1, "water_update_hz": 8, "target_fps": 60, "render_scale": 0.78}
		1:
			return {"shadow_distance": 42.0, "shadow_enabled": true, "foliage_density": 0.70, "lod_bias": 0, "assembly_budget_ms": 2.0, "region_radius": 1, "water_update_hz": 15, "target_fps": 60, "render_scale": 0.90}
		_:
			return {"shadow_distance": 65.0, "shadow_enabled": true, "foliage_density": 1.0, "lod_bias": 0, "assembly_budget_ms": 3.0, "region_radius": 2, "water_update_hz": 30, "target_fps": 60, "render_scale": 1.0}

static func label_for_tier(tier: int) -> String:
	return ["LOW", "BALANCED", "HIGH"][clampi(tier, 0, 2)]
