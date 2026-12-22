extends Node3D
## EARTHFORGE: playable mobile survival slice.
## Procedural terrain, exploration, day/night, hunger, thirst, temperature and touch controls.

const WORLD_SIZE := 160.0
const GRID := 64
const MOVE_SPEED := 6.0
const JUMP_VELOCITY := 5.0
const SPRINT_SPEED := 9.0
const STAMINA_DRAIN := 22.0
const STAMINA_RECOVERY := 14.0
const CAMERA_DEFAULT_OFFSET := Vector3.ZERO
const WORLD_SNAPSHOT_EXPORTER = preload("res://scripts/world_snapshot_exporter.gd")

var player: CharacterBody3D
var camera: Camera3D
var camera_pivot: Node3D
var camera_yaw := 0.0
var left_leg_pivot: Node3D
var right_leg_pivot: Node3D
var left_arm_pivot: Node3D
var right_arm_pivot: Node3D
var equipped_tool_mesh: MeshInstance3D
var walk_phase := 0.0
var idle_phase := 0.0
var sun: DirectionalLight3D
var clock := 0.28
var health := 100.0
var hunger := 100.0
var thirst := 100.0
var warmth := 100.0
var stamina := 100.0
var sprint_toggle := false
var elapsed := 0.0
var active_seed := 481516
var selected_piece_index := 0
var joy_origin := Vector2.ZERO
var joy_vector := Vector2.ZERO
var joy_active := false
var joystick_knob: Control
var joystick_pad: Control
var joystick_center := Vector2.ZERO
var touch_look_id := -1
var joy_touch_id := -1
var jump_requested := false
var last_look := Vector2.ZERO
var status_label: Label
var time_label: Label
var hint_label: Label
var update_status_label: Label
var terrain_material: StandardMaterial3D
var rng := RandomNumberGenerator.new()
var performance_governor: EarthforgePerformanceGovernor
var performance_label: Label
var quality_shadow_enabled := true
var world_streamer: EarthforgeWorldStreamer
var world_save_timer := 0.0
var hud_timer := 0.0
var edit_system: EarthforgeWorldEditSystem
var inventory_label: Label
var spawn_ready := false
var live_update_manager: EarthforgeLiveUpdateManager
var climate_system: EarthforgeClimateSystem
var survival_model: EarthforgeSurvivalModel
var world_environment: Environment
var sky_material: ProceduralSkyMaterial
var weather_particles: GPUParticles3D
var world_day := 0
var world_menu: PopupMenu
var craft_menu: PopupMenu
var world_menu_slots: Dictionary = {}
var craft_menu_recipes: Dictionary = {}
var progression: EarthforgeProgression
var objective_label: Label
var piece_button: Button
var death_overlay: PanelContainer
var death_label: Label
var _milestone_banner_timer := 0.0
var _milestone_banner_text := ""
var _last_condition_warning := ""
var _is_sheltered := false
var _near_campfire := false
var action_buttons: Array[Button] = []
var control_button_size := 58.0
var control_button_opacity := 0.78
var control_buttons_left := false
var control_settings_dialog: AcceptDialog
var control_size_slider: HSlider
var control_opacity_slider: HSlider


func _ready() -> void:
	_load_control_settings()
	_setup_input()
	_build_environment()
	_build_streaming_world()
	world_streamer._delta_store.world_id = world_streamer._delta_store.get_active_slot_id()
	active_seed = _ensure_world_metadata()
	rng.seed = active_seed
	world_streamer.configure(active_seed)
	_build_player()
	_build_edit_system()
	survival_model = EarthforgeSurvivalModel.new()
	survival_model.condition_changed.connect(_on_survival_condition_changed)
	survival_model.player_died.connect(_on_player_died)
	climate_system = EarthforgeClimateSystem.new()
	climate_system.configure(active_seed, world_day)
	add_child(climate_system)
	progression = EarthforgeProgression.new()
	progression.name = "Progression"
	progression.milestone_unlocked.connect(_on_milestone_unlocked)
	add_child(progression)
	_load_world_state()
	var wildlife := preload("res://scripts/wildlife_ecosystem.gd").new()
	wildlife.name = "WildlifeEcosystem"
	add_child(wildlife)
	wildlife.configure(world_streamer, player, active_seed)
	_build_hud()
	_build_performance_governor()
	_update_sky()
	_refresh_hud()
	get_viewport().size_changed.connect(_update_joystick_center)

func _process(delta: float) -> void:
	elapsed += delta
	if _milestone_banner_timer > 0.0:
		_milestone_banner_timer = maxf(0.0, _milestone_banner_timer - delta)
	var previous_clock := clock
	clock = fposmod(clock + delta / 360.0, 1.0)
	if clock < previous_clock:
		world_day += 1
	if is_instance_valid(climate_system):
		climate_system.advance(delta, world_day)
	var climate := climate_system.snapshot() if is_instance_valid(climate_system) else {"hunger_rate": 1.0, "thirst_rate": 1.0, "warmth_modifier": 0.0}
	var daylight := maxf(0.0, sin(clock * TAU))
	var weather_name := String(climate.get("weather", "CLEAR"))
	var biome_name := world_streamer.biome_at(player.global_position) if is_instance_valid(world_streamer) and is_instance_valid(player) else "MEADOW"
	_is_sheltered = is_instance_valid(edit_system) and is_instance_valid(player) and edit_system.has_shelter_near(player.global_position)
	_near_campfire = is_instance_valid(edit_system) and is_instance_valid(player) and edit_system.has_campfire_near(player.global_position)
	if survival_model != null and spawn_ready and survival_model.alive:
		var season_idx := climate_system.season_index() if is_instance_valid(climate_system) else 0
		var weather_idx := climate_system.weather_index if is_instance_valid(climate_system) else 0
		var ambient_c := EarthforgeTerrainRegion.ambient_celsius_for_biome(biome_name, season_idx, daylight, weather_idx)
		if _near_campfire:
			ambient_c += 14.0
		var wetness := 0.85 if weather_name == "RAIN" else (0.25 if weather_name == "FOG" else 0.0)
		if _is_sheltered or _near_campfire:
			wetness *= 0.15
		var shelter := 0.8 if _is_sheltered else (0.45 if _near_campfire else 0.0)
		var speed := Vector2(player.velocity.x, player.velocity.z).length() if is_instance_valid(player) else 0.0
		var exertion := clampf(speed / SPRINT_SPEED, 0.0, 1.0)
		# Keep survival model aligned with action-driven values before stepping.
		survival_model.hunger = hunger
		survival_model.hydration = thirst
		survival_model.stamina = stamina
		survival_model.health = health
		survival_model.tick(delta, ambient_c, wetness, shelter, exertion)
		hunger = maxf(0.0, survival_model.hunger - delta * 0.05 * (float(climate.get("hunger_rate", 1.0)) - 1.0))
		thirst = maxf(0.0, survival_model.hydration - delta * 0.08 * (float(climate.get("thirst_rate", 1.0)) - 1.0))
		health = survival_model.health
		warmth = clampf((survival_model.body_temperature - 31.0) / 7.5 * 100.0, 0.0, 100.0)
	else:
		hunger = maxf(0.0, hunger - delta * 0.08 * float(climate.get("hunger_rate", 1.0)))
		thirst = maxf(0.0, thirst - delta * 0.12 * float(climate.get("thirst_rate", 1.0)))
		warmth = clampf(warmth + (daylight - 0.30 + float(climate.get("warmth_modifier", 0.0)) + (0.65 if _near_campfire else 0.0)) * delta * 0.45, 0.0, 100.0)
	_update_sky()
	_update_weather_presentation(climate)
	world_save_timer += delta
	if world_save_timer >= 30.0:
		world_save_timer = 0.0
		_save_world_state()
	if is_instance_valid(progression):
		progression.update_survival(hunger, thirst, warmth, stamina, world_day)
	hud_timer += delta
	if hud_timer >= 0.1:
		hud_timer = 0.0
		_refresh_hud()

func _refresh_hud() -> void:
	if is_instance_valid(progression) and is_instance_valid(objective_label):
		var objective := progression.current_objective()
		objective_label.text = "EXPEDITION  %s  %d/%d" % [String(objective.get("title", "Explore")), int(objective.get("progress", 0)), int(objective.get("target", 1))]
	if is_instance_valid(status_label):
		var flags := ""
		if _near_campfire:
			flags += "  [FIRE]"
		elif _is_sheltered:
			flags += "  [SHELTER]"
		status_label.text = "HP %03d  FOOD %03d  WATER %03d  WARM %03d  STAM %03d%s" % [int(health), int(hunger), int(thirst), int(warmth), int(stamina), flags]
	if is_instance_valid(performance_label) and is_instance_valid(performance_governor):
		var perf := performance_governor.snapshot()
		var stats := world_streamer.get_streaming_stats() if is_instance_valid(world_streamer) else {"loaded": 0}
		performance_label.text = "PERF  %02d FPS  •  P95 %.1fms  •  %.0fMB  •  %s  •  %dR" % [
			int(perf["fps"]),
			float(perf["p95_frame_ms"]),
			float(perf["memory_mb"]),
			String(perf["label"]),
			int(stats["loaded"])
		]
	if is_instance_valid(inventory_label) and is_instance_valid(edit_system):
		inventory_label.text = edit_system.inventory_text()
		if is_instance_valid(equipped_tool_mesh):
			equipped_tool_mesh.visible = edit_system.tool_durability > 0 or edit_system.axe_durability > 0
	if is_instance_valid(time_label):
		var climate_text := climate_system.display_label() if is_instance_valid(climate_system) else "CLEAR"
		var biome := world_streamer.biome_at(player.global_position) if is_instance_valid(world_streamer) and is_instance_valid(player) else "MEADOW"
		time_label.text = "DAY %d  %02d:%02d  •  %s  •  %s" % [world_day + 1, int(clock * 24.0), int(fposmod(clock * 1440.0, 60.0)), climate_text, biome]
	if is_instance_valid(hint_label) and spawn_ready:
		if _milestone_banner_timer > 0.0:
			hint_label.text = _milestone_banner_text
		elif survival_model != null and not survival_model.alive:
			hint_label.text = "You fell. Tap RESPAWN to continue exploring."
		elif hunger <= 0.0:
			hint_label.text = "Starving! Find green herbs (FORAGE) or press USE."
		elif thirst <= 0.0:
			hint_label.text = "Dehydrated! " + _river_guidance() + " • Tap DRINK at the bank."
		elif thirst < 30.0:
			hint_label.text = "Water running low. " + _river_guidance()
		elif warmth < 20.0:
			hint_label.text = "Cold! Craft/place a CAMPFIRE or tap REST."
		elif not _last_condition_warning.is_empty():
			hint_label.text = _last_condition_warning

func _physics_process(delta: float) -> void:
	if not is_instance_valid(player):
		return
	# Never let gravity run before the streamed tile has built its collision body.
	# Saved X/Z is retained, but Y is always resolved against the authoritative terrain.
	if not spawn_ready:
		if not is_instance_valid(world_streamer):
			player.velocity = Vector3.ZERO
			return
		var ground_height := world_streamer.surface_height_at(player.global_position)
		if is_nan(ground_height):
			player.velocity = Vector3.ZERO
			return
		player.global_position.y = ground_height + 0.03
		player.velocity = Vector3.ZERO
		spawn_ready = true
		if is_instance_valid(hint_label):
			hint_label.text = "Ground contact confirmed. Explore • Survive • Build."
		return
	if survival_model != null and not survival_model.alive:
		player.velocity = Vector3.ZERO
		return
	var input_dir := Vector2(
		Input.get_action_strength("move_right") - Input.get_action_strength("move_left"),
		Input.get_action_strength("move_back") - Input.get_action_strength("move_forward")
	)
	if joy_vector.length() > 0.12:
		input_dir = joy_vector
	input_dir = input_dir.limit_length(1.0)
	_sync_camera_pivot()
	var input_strength := minf(input_dir.length(), 1.0)
	var direction := _camera_relative_move_direction(input_dir)
	if direction.length_squared() > 0.001:
		var target_yaw := atan2(-direction.x, -direction.z)
		player.rotation.y = lerp_angle(player.rotation.y, target_yaw, minf(delta * 12.0, 1.0))
		_sync_camera_pivot()
	var wants_sprint := (sprint_toggle or Input.is_action_pressed("sprint") or input_strength > 0.94) and input_strength > 0.15 and stamina > 1.0
	var movement_speed := (SPRINT_SPEED if wants_sprint else MOVE_SPEED) * input_strength
	if wants_sprint:
		stamina = maxf(0.0, stamina - STAMINA_DRAIN * delta)
	else:
		stamina = minf(100.0, stamina + STAMINA_RECOVERY * delta)
	player.velocity.x = direction.x * movement_speed
	player.velocity.z = direction.z * movement_speed
	if player.is_on_floor():
		if Input.is_action_just_pressed("jump") or jump_requested:
			player.velocity.y = JUMP_VELOCITY
			jump_requested = false
		elif player.velocity.y < 0.0:
			player.velocity.y = 0.0
	else:
		jump_requested = false
		player.velocity.y -= 9.8 * delta
	player.move_and_slide()
	_update_camera_collision()
	_update_character_locomotion(delta)
	# Keep the camera's touch-controlled pitch; looking at the player every frame
	# overwrote drag input and made the mobile camera feel unresponsive.

func _unhandled_input(event: InputEvent) -> void:
	# Handle touch after GUI controls so tapping buttons never hijacks look/move.
	var viewport_size := get_viewport().get_visible_rect().size
	if event is InputEventScreenTouch:
		if event.pressed:
			var joystick_zone := Rect2(Vector2(0.0, viewport_size.y * 0.42), Vector2(viewport_size.x * 0.40, viewport_size.y * 0.58))
			if joystick_zone.has_point(event.position) and joy_touch_id == -1:
				joy_touch_id = event.index
				joy_active = true
				joy_origin = joystick_center if joystick_center != Vector2.ZERO else event.position
				joy_vector = ((event.position - joy_origin) / 62.0).limit_length(1.0)
				_update_joystick_visual()
			elif event.position.x >= viewport_size.x * 0.40 and touch_look_id == -1:
				touch_look_id = event.index
				last_look = event.position
		else:
			if event.index == touch_look_id:
				touch_look_id = -1
			if event.index == joy_touch_id:
				joy_touch_id = -1
				joy_active = false
				joy_vector = Vector2.ZERO
				_update_joystick_visual()
	elif event is InputEventScreenDrag:
		if event.index == touch_look_id and is_instance_valid(player) and is_instance_valid(camera):
			camera_yaw = wrapf(camera_yaw - event.relative.x * 0.005, -PI, PI)
			camera_pivot.rotation.y = camera_yaw - player.rotation.y
			camera.rotate_x(-event.relative.y * 0.0045)
			camera.rotation.x = clampf(camera.rotation.x, -1.05, 0.65)
		elif event.index == joy_touch_id:
			joy_vector = ((event.position - joy_origin) / 62.0).limit_length(1.0)
			_update_joystick_visual()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.is_action_pressed("mine"):
			_mine_resource()
		elif event.is_action_pressed("forage"):
			_forage()
		elif event.is_action_pressed("drink"):
			_drink()
		elif event.is_action_pressed("build"):
			_place_structure()
		elif event.is_action_pressed("remove_structure"):
			_remove_structure()
		elif event.is_action_pressed("craft"):
			_open_craft_menu()
		elif event.is_action_pressed("rest"):
			_rest_at_camp()
		elif event.is_action_pressed("cycle_piece"):
			_cycle_build_piece()
		elif event.is_action_pressed("use_item"):
			_use_healing_item()
		elif event.is_action_pressed("dig"):
			_dig_cave()

func _setup_input() -> void:
	_bind_key("move_forward", KEY_W)
	_bind_key("move_forward", KEY_UP)
	_bind_key("move_back", KEY_S)
	_bind_key("move_back", KEY_DOWN)
	_bind_key("move_left", KEY_A)
	_bind_key("move_left", KEY_LEFT)
	_bind_key("move_right", KEY_D)
	_bind_key("move_right", KEY_RIGHT)
	_bind_key("jump", KEY_SPACE)
	_bind_key("sprint", KEY_SHIFT)
	_bind_key("mine", KEY_E)
	_bind_key("forage", KEY_F)
	_bind_key("drink", KEY_Q)
	_bind_key("build", KEY_B)
	_bind_key("remove_structure", KEY_M)
	_bind_key("craft", KEY_C)
	_bind_key("rest", KEY_R)
	_bind_key("cycle_piece", KEY_V)
	_bind_key("use_item", KEY_G)
	_bind_key("dig", KEY_X)

func _bind_key(action: String, key: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var event := InputEventKey.new()
	event.physical_keycode = key
	InputMap.action_add_event(action, event)


func _build_streaming_world() -> void:
	world_streamer = EarthforgeWorldStreamer.new()
	world_streamer.name = "WorldStreamer"
	world_streamer.region_size = 64.0
	world_streamer.active_radius = 1
	world_streamer.generation_budget = 1
	world_streamer.configure(active_seed)
	add_child(world_streamer)

func _build_edit_system() -> void:
	edit_system = EarthforgeWorldEditSystem.new()
	edit_system.name = "WorldEditSystem"
	add_child(edit_system)
	edit_system.configure(world_streamer, active_seed)

func _build_performance_governor() -> void:
	performance_governor = EarthforgePerformanceGovernor.new()
	performance_governor.tier_changed.connect(_apply_quality_tier)
	add_child(performance_governor)
	_apply_quality_tier(performance_governor.tier, performance_governor.quality_label())

func _apply_quality_tier(tier: int, _label: String) -> void:
	if not is_instance_valid(sun):
		return
	var settings := EarthforgeMobileQualityProfile.settings_for_tier(tier)
	quality_shadow_enabled = bool(settings["shadow_enabled"])
	sun.shadow_enabled = quality_shadow_enabled
	sun.directional_shadow_max_distance = float(settings["shadow_distance"])
	get_viewport().scaling_3d_scale = float(settings["render_scale"])
	# Screen-space effects are tier-gated so the mobile profile remains lightweight.
	if is_instance_valid(world_environment):
		world_environment.glow_enabled = tier >= 1
		world_environment.glow_intensity = 0.28 if tier >= 1 else 0.0
		world_environment.glow_bloom = 0.035 if tier >= 1 else 0.0
		world_environment.ssao_enabled = tier >= 2
		world_environment.ssao_radius = 1.1
		world_environment.ssao_intensity = 1.25
	if is_instance_valid(world_streamer):
		world_streamer.set_quality_tier(tier)

func _build_environment() -> void:
	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_material = ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.145, 0.315, 0.560)
	sky_material.sky_horizon_color = Color(0.630, 0.755, 0.830)
	sky_material.sky_curve = 0.12
	sky_material.ground_bottom_color = Color(0.070, 0.090, 0.075)
	sky_material.ground_horizon_color = Color(0.400, 0.450, 0.400)
	sky_material.sun_angle_max = 12.0
	sky_material.sun_curve = 0.08
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.54, 0.58, 0.52)
	env.ambient_light_energy = 0.78
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.tonemap_white = 1.15
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(0.58, 0.68, 0.72)
	env.fog_density = 0.00125
	env.fog_sky_affect = 0.58
	env.fog_sun_scatter = 0.22
	env.ssr_enabled = false
	env.ssil_enabled = false
	env.ssao_enabled = false
	env.ssao_radius = 1.1
	env.ssao_intensity = 1.25
	env.glow_enabled = false
	env.glow_intensity = 0.28
	env.glow_bloom = 0.035
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.10
	env.adjustment_contrast = 1.08
	env.adjustment_brightness = 1.015
	world_env.environment = env
	world_environment = env
	add_child(world_env)
	_build_weather_effects()
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, 24, 0)
	sun.light_energy = 1.45
	sun.light_color = Color(1.0, 0.91, 0.76)
	sun.shadow_enabled = false
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 42.0
	sun.directional_shadow_fade_start = 0.85
	sun.directional_shadow_blend_splits = true
	sun.shadow_bias = 0.06
	sun.shadow_normal_bias = 1.4
	sun.light_angular_distance = 0.6
	add_child(sun)


func _build_weather_effects() -> void:
	# A single bounded GPU particle emitter provides visible rain without spawning
	# hundreds of physics nodes. It is disabled outside rainy weather.
	weather_particles = GPUParticles3D.new()
	weather_particles.name = "WeatherRain"
	weather_particles.amount = 420
	weather_particles.lifetime = 1.15
	weather_particles.explosiveness = 0.0
	weather_particles.randomness = 0.35
	weather_particles.emitting = false
	var process_material := ParticleProcessMaterial.new()
	process_material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process_material.emission_box_extents = Vector3(28.0, 9.0, 28.0)
	process_material.direction = Vector3(0.08, -1.0, 0.0)
	process_material.spread = 5.0
	process_material.initial_velocity_min = 15.0
	process_material.initial_velocity_max = 21.0
	process_material.gravity = Vector3(0.0, -9.8, 0.0)
	process_material.scale_min = 0.65
	process_material.scale_max = 1.0
	weather_particles.process_material = process_material
	var drop_mesh := QuadMesh.new()
	drop_mesh.size = Vector2(0.025, 0.62)
	var drop_material := StandardMaterial3D.new()
	drop_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop_material.albedo_color = Color(0.68, 0.82, 0.94, 0.72)
	drop_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	drop_mesh.material = drop_material
	weather_particles.draw_pass_1 = drop_mesh
	weather_particles.visibility_aabb = AABB(Vector3(-32.0, -12.0, -32.0), Vector3(64.0, 24.0, 64.0))
	add_child(weather_particles)

func _update_weather_presentation(climate: Dictionary) -> void:
	if not is_instance_valid(world_environment):
		return
	var weather := String(climate.get("weather", "CLEAR"))
	var rainy := weather == "RAIN"
	if is_instance_valid(weather_particles):
		weather_particles.emitting = rainy
		if rainy and is_instance_valid(player):
			weather_particles.global_position = player.global_position + Vector3(0.0, 7.0, 0.0)

# Outdoor surface height always comes from the streamed terrain generator so
# gameplay placement and rendering cannot drift onto separate height formulas.
func _height(x: float, z: float) -> float:
	return EarthforgeTerrainRegion._height_base(x, z, active_seed)

func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.92
	return m

func _build_player() -> void:
	player = CharacterBody3D.new()
	player.name = "Explorer"
	# Character origin is at the feet; floor snap stabilizes contact on streamed triangles.
	player.motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	player.floor_snap_length = 0.65
	player.floor_max_angle = deg_to_rad(50.0)
	player.floor_stop_on_slope = true
	player.floor_constant_speed = true
	player.safe_margin = 0.04
	player.position = Vector3(0, _height(0, 0) + 3.0, 12)
	var shape_node := CollisionShape3D.new()
	shape_node.name = "PlayerCollision"
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.38
	capsule.height = 1.75
	shape_node.shape = capsule
	shape_node.position.y = 0.88
	player.add_child(shape_node)
	var body_mesh := MeshInstance3D.new()
	var capsule_mesh := CapsuleMesh.new()
	capsule_mesh.radius = 0.36
	capsule_mesh.height = 1.7
	body_mesh.mesh = capsule_mesh
	body_mesh.position.y = 0.86
	body_mesh.material_override = _mat(Color(0.68, 0.39, 0.20))
	body_mesh.visible = false
	player.add_child(body_mesh)
	camera_yaw = player.rotation.y
	camera_pivot = Node3D.new()
	camera_pivot.name = "CameraPivot"
	camera_pivot.position = Vector3(0.0, 1.55, 0.0)
	player.add_child(camera_pivot)
	camera = Camera3D.new()
	var head := MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.25
	head_mesh.height = 0.5
	head.mesh = head_mesh
	head.position = Vector3(0.0, 1.88, 0.0)
	head.material_override = _mat(Color(0.72, 0.48, 0.34))
	head.visible = false
	player.add_child(head)
	left_leg_pivot = _make_character_limb("LeftLeg", Vector3(-0.19, 0.58, 0.0), 0.52, 0.15, Color(0.18, 0.22, 0.20))
	right_leg_pivot = _make_character_limb("RightLeg", Vector3(0.19, 0.58, 0.0), 0.52, 0.15, Color(0.18, 0.22, 0.20))
	left_arm_pivot = _make_character_limb("LeftArm", Vector3(-0.48, 1.16, 0.0), 0.48, 0.13, Color(0.58, 0.32, 0.18))
	right_arm_pivot = _make_character_limb("RightArm", Vector3(0.48, 1.16, 0.0), 0.48, 0.13, Color(0.58, 0.32, 0.18))
	equipped_tool_mesh = MeshInstance3D.new()
	var handle := BoxMesh.new()
	handle.size = Vector3(0.08, 0.68, 0.08)
	equipped_tool_mesh.mesh = handle
	equipped_tool_mesh.position = Vector3(0.0, -0.44, -0.22)
	equipped_tool_mesh.rotation.x = deg_to_rad(-52.0)
	equipped_tool_mesh.material_override = _mat(Color(0.42, 0.31, 0.18))
	equipped_tool_mesh.visible = false
	right_arm_pivot.add_child(equipped_tool_mesh)
	# Hide third-person limb meshes and draw lightweight forearms in camera space.
	for limb in [left_arm_pivot, right_arm_pivot, left_leg_pivot, right_leg_pivot]:
		for child in limb.get_children():
			if child is MeshInstance3D:
				(child as MeshInstance3D).visible = false
	var pack := MeshInstance3D.new()
	var pack_mesh := BoxMesh.new()
	pack_mesh.size = Vector3(0.48, 0.58, 0.22)
	pack.mesh = pack_mesh
	pack.position = Vector3(0.0, 1.02, 0.27)
	pack.material_override = _mat(Color(0.16, 0.22, 0.16))
	player.add_child(pack)
	camera.position = Vector3.ZERO
	camera.rotation = Vector3.ZERO
	camera.current = true
	camera.fov = 78.0
	camera.near = 0.05
	camera.far = 420.0
	camera_pivot.add_child(camera)
	var viewmodel := Node3D.new()
	viewmodel.name = "FirstPersonArms"
	camera.add_child(viewmodel)
	for side in [-1.0, 1.0]:
		var forearm := MeshInstance3D.new()
		var arm_mesh := CapsuleMesh.new()
		arm_mesh.radius = 0.105
		arm_mesh.height = 0.58
		forearm.mesh = arm_mesh
		forearm.position = Vector3(0.31 * side, -0.34, -0.48)
		forearm.rotation = Vector3(deg_to_rad(-28.0), 0.0, deg_to_rad(-side * 13.0))
		forearm.material_override = _mat(Color(0.46, 0.27, 0.17))
		viewmodel.add_child(forearm)
	add_child(player)

func _make_character_limb(node_name: String, pivot_position: Vector3, limb_length: float, limb_width: float, limb_color: Color) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = node_name
	pivot.position = pivot_position
	var mesh_instance := MeshInstance3D.new()
	var limb_mesh := CapsuleMesh.new()
	limb_mesh.radius = limb_width
	limb_mesh.height = limb_length
	mesh_instance.mesh = limb_mesh
	mesh_instance.position.y = -limb_length * 0.42
	mesh_instance.material_override = _mat(limb_color)
	pivot.add_child(mesh_instance)
	player.add_child(pivot)
	return pivot

func _update_camera_collision() -> void:
	# First-person camera stays at the eye pivot; third-person collision pullback is disabled.
	return

func _update_character_locomotion(delta: float) -> void:
	if not is_instance_valid(left_leg_pivot) or not is_instance_valid(right_leg_pivot):
		return
	var horizontal_speed := Vector2(player.velocity.x, player.velocity.z).length()
	var grounded := player.is_on_floor()
	var moving := grounded and horizontal_speed > 0.18
	if moving:
		walk_phase = fposmod(walk_phase + delta * (9.0 if horizontal_speed < SPRINT_SPEED * 0.9 else 13.0), TAU)
	else:
		idle_phase = fposmod(idle_phase + delta * 2.1, TAU)
	var swing := sin(walk_phase) * (0.62 if moving else 0.0)
	var arm_swing := sin(walk_phase + PI) * (0.48 if moving else 0.0)
	if not grounded:
		swing = 0.28
		arm_swing = -0.35
	var breathe := sin(idle_phase) * 0.035
	left_leg_pivot.rotation.x = lerpf(left_leg_pivot.rotation.x, swing, minf(delta * 12.0, 1.0))
	right_leg_pivot.rotation.x = lerpf(right_leg_pivot.rotation.x, -swing if grounded else -0.18, minf(delta * 12.0, 1.0))
	left_arm_pivot.rotation.x = lerpf(left_arm_pivot.rotation.x, arm_swing if grounded else -0.35, minf(delta * 10.0, 1.0))
	right_arm_pivot.rotation.x = lerpf(right_arm_pivot.rotation.x, -arm_swing if grounded else -0.35, minf(delta * 10.0, 1.0))
	left_arm_pivot.rotation.z = lerpf(left_arm_pivot.rotation.z, -0.06 + breathe, minf(delta * 6.0, 1.0))
	right_arm_pivot.rotation.z = lerpf(right_arm_pivot.rotation.z, 0.06 - breathe, minf(delta * 6.0, 1.0))

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := PanelContainer.new()
	panel.position = Vector2(18, 18)
	panel.custom_minimum_size = Vector2(380, 62)
	var labels := VBoxContainer.new()
	status_label = Label.new()
	status_label.add_theme_font_size_override("font_size", 18)
	time_label = Label.new()
	time_label.add_theme_font_size_override("font_size", 15)
	labels.add_child(status_label)
	labels.add_child(time_label)
	performance_label = Label.new()
	performance_label.add_theme_font_size_override("font_size", 13)
	labels.add_child(performance_label)
	inventory_label = Label.new()
	inventory_label.add_theme_font_size_override("font_size", 13)
	labels.add_child(inventory_label)
	objective_label = Label.new()
	objective_label.add_theme_font_size_override("font_size", 13)
	objective_label.add_theme_color_override("font_color", Color(0.78, 0.91, 0.68))
	labels.add_child(objective_label)
	panel.add_child(labels)
	layer.add_child(panel)
	hint_label = Label.new()
	hint_label.anchor_left = 0.5
	hint_label.anchor_right = 0.5
	hint_label.anchor_top = 1.0
	hint_label.anchor_bottom = 1.0
	hint_label.offset_left = -260
	hint_label.offset_right = 260
	hint_label.offset_top = -58
	hint_label.offset_bottom = -20
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.add_theme_font_size_override("font_size", 17)
	layer.add_child(hint_label)
	var pad := Panel.new()
	pad.name = "MovementJoystick"
	pad.position = Vector2(28, -340)
	pad.anchor_top = 1.0
	pad.anchor_bottom = 1.0
	pad.size = Vector2(160, 160)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_theme_stylebox_override("panel", _joystick_style(Color(0.08, 0.12, 0.13, 0.34), Color(0.85, 0.91, 0.82, 0.48)))
	layer.add_child(pad)
	var knob := Panel.new()
	knob.position = Vector2(46, 46)
	knob.size = Vector2(68, 68)
	knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	knob.add_theme_stylebox_override("panel", _joystick_style(Color(0.55, 0.68, 0.52, 0.78), Color(0.92, 0.96, 0.86, 0.9)))
	pad.add_child(knob)
	joystick_pad = pad
	joystick_knob = knob
	_update_joystick_center()
	var control_hint := Label.new()
	control_hint.text = "LEFT THUMB: MOVE     RIGHT THUMB: LOOK / ROTATE     JUMP: RIGHT"
	control_hint.anchor_left = 0.5
	control_hint.anchor_right = 0.5
	control_hint.anchor_top = 1.0
	control_hint.anchor_bottom = 1.0
	control_hint.offset_left = -250
	control_hint.offset_right = 250
	control_hint.offset_top = -92
	control_hint.offset_bottom = -66
	control_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	control_hint.add_theme_font_size_override("font_size", 12)
	layer.add_child(control_hint)
	live_update_manager = EarthforgeLiveUpdateManager.new()
	add_child(live_update_manager)
	update_status_label = Label.new()
	update_status_label.anchor_left = 0.5
	update_status_label.anchor_right = 0.5
	update_status_label.offset_left = -300
	update_status_label.offset_right = 300
	update_status_label.offset_top = 82
	update_status_label.offset_bottom = 118
	update_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	update_status_label.add_theme_font_size_override("font_size", 15)
	update_status_label.add_theme_color_override("font_color", Color(0.82, 0.95, 0.78))
	update_status_label.text = "LIVE CONTENT READY • Tap REFRESH to check GitHub"
	layer.add_child(update_status_label)
	live_update_manager.status_changed.connect(func(message: String):
		if is_instance_valid(update_status_label):
			update_status_label.text = message
	)
	var refresh := Button.new()
	refresh.text = "REFRESH"
	refresh.tooltip_text = "Fetch and load the latest game content from GitHub without reinstalling the APK."
	refresh.anchor_left = 1.0
	refresh.anchor_right = 1.0
	refresh.anchor_top = 0.0
	refresh.anchor_bottom = 0.0
	refresh.offset_left = -174
	refresh.offset_right = -20
	refresh.offset_top = 20
	refresh.offset_bottom = 76
	refresh.pressed.connect(func():
		refresh.disabled = true
		live_update_manager.refresh()
	)
	live_update_manager.status_changed.connect(func(message: String):
		if is_instance_valid(refresh):
			refresh.disabled = message.begins_with("Checking") or message.begins_with("Downloading") or message.begins_with("Loading")
	)
	layer.add_child(refresh)
	var save_button := Button.new()
	save_button.text = "SAVE"
	save_button.tooltip_text = "Save player, inventory and world progress now."
	save_button.anchor_left = 1.0
	save_button.anchor_right = 1.0
	save_button.offset_left = -174
	save_button.offset_right = -20
	save_button.offset_top = 84
	save_button.offset_bottom = 136
	save_button.pressed.connect(func():
		var saved := _save_world_state()
		if is_instance_valid(hint_label):
			hint_label.text = ("World saved • " if saved else "Save failed • ") + _active_world_id()
	)
	layer.add_child(save_button)
	var worlds_button := Button.new()
	worlds_button.name = "WorldsButton"
	worlds_button.text = "WORLDS"
	worlds_button.tooltip_text = "Switch or create a persistent world. Current progress is saved first."
	worlds_button.anchor_left = 1.0
	worlds_button.anchor_right = 1.0
	worlds_button.offset_left = -174
	worlds_button.offset_right = -20
	worlds_button.offset_top = 144
	worlds_button.offset_bottom = 196
	worlds_button.pressed.connect(_open_world_menu)
	layer.add_child(worlds_button)
	world_menu = PopupMenu.new()
	world_menu.name = "WorldSelectionMenu"
	world_menu.id_pressed.connect(_on_world_menu_selected)
	layer.add_child(world_menu)
	craft_menu = PopupMenu.new()
	craft_menu.name = "CraftMenu"
	craft_menu.id_pressed.connect(_on_craft_menu_selected)
	layer.add_child(craft_menu)
	# PUBG/Free Fire-inspired circular action cluster. Button geometry is generated
	# from one size setting so controls never overlap when users resize them.
	_make_action_button(layer, "JUMP", Vector2.ZERO, Vector2.ZERO, func(): jump_requested = true)
	piece_button = _make_action_button(layer, "PIECE", Vector2.ZERO, Vector2.ZERO, _cycle_build_piece)
	_make_action_button(layer, "SPRINT", Vector2.ZERO, Vector2.ZERO, _toggle_sprint)
	_make_action_button(layer, "DIG", Vector2.ZERO, Vector2.ZERO, _dig_cave)
	_make_action_button(layer, "MINE", Vector2.ZERO, Vector2.ZERO, _mine_resource)
	_make_action_button(layer, "BUILD", Vector2.ZERO, Vector2.ZERO, _place_structure)
	_make_action_button(layer, "REMOVE", Vector2.ZERO, Vector2.ZERO, _remove_structure)
	_make_action_button(layer, "CRAFT", Vector2.ZERO, Vector2.ZERO, _open_craft_menu)
	_make_action_button(layer, "FORAGE", Vector2.ZERO, Vector2.ZERO, _forage)
	_make_action_button(layer, "USE", Vector2.ZERO, Vector2.ZERO, _use_healing_item)
	_make_action_button(layer, "DRINK", Vector2.ZERO, Vector2.ZERO, _drink)
	_make_action_button(layer, "REST", Vector2.ZERO, Vector2.ZERO, _rest_at_camp)
	_apply_action_button_layout()
	var controls_settings := Button.new()
	controls_settings.name = "ControlsSettingsButton"
	controls_settings.text = "CONTROLS"
	controls_settings.anchor_left = 1.0
	controls_settings.anchor_right = 1.0
	controls_settings.offset_left = -174
	controls_settings.offset_right = -20
	controls_settings.offset_top = 204
	controls_settings.offset_bottom = 256
	controls_settings.pressed.connect(_open_control_settings)
	layer.add_child(controls_settings)
	_build_control_settings_dialog(layer)
	death_overlay = PanelContainer.new()
	death_overlay.name = "DeathOverlay"
	death_overlay.visible = false
	death_overlay.anchor_left = 0.5
	death_overlay.anchor_right = 0.5
	death_overlay.anchor_top = 0.5
	death_overlay.anchor_bottom = 0.5
	death_overlay.offset_left = -190
	death_overlay.offset_right = 190
	death_overlay.offset_top = -80
	death_overlay.offset_bottom = 80
	var death_box := VBoxContainer.new()
	death_label = Label.new()
	death_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	death_label.text = "YOU FELL"
	death_label.add_theme_font_size_override("font_size", 22)
	death_box.add_child(death_label)
	var respawn_button := Button.new()
	respawn_button.text = "RESPAWN"
	respawn_button.custom_minimum_size = Vector2(200, 48)
	respawn_button.pressed.connect(_respawn_player)
	death_box.add_child(respawn_button)
	death_overlay.add_child(death_box)
	layer.add_child(death_overlay)

func _update_joystick_center() -> void:
	var vp := get_viewport().get_visible_rect().size
	joystick_center = Vector2(108.0, vp.y - 260.0)

func _joystick_style(fill: Color, border_color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border_color
	style.set_border_width_all(2)
	style.corner_radius_top_left = 90
	style.corner_radius_top_right = 90
	style.corner_radius_bottom_left = 90
	style.corner_radius_bottom_right = 90
	return style

func _update_joystick_visual() -> void:
	if not is_instance_valid(joystick_knob):
		return
	joystick_knob.position = Vector2(46, 46) + joy_vector * 38.0

func _camera_relative_move_direction(input_dir: Vector2) -> Vector3:
	var forward := Vector3(0.0, 0.0, -1.0).rotated(Vector3.UP, camera_yaw)
	var right := Vector3.RIGHT.rotated(Vector3.UP, camera_yaw)
	return (right * input_dir.x + forward * -input_dir.y).normalized()

func _sync_camera_pivot() -> void:
	if is_instance_valid(camera_pivot) and is_instance_valid(player):
		camera_pivot.rotation.y = camera_yaw - player.rotation.y

func _export_blender_snapshot() -> void:
	if not is_instance_valid(hint_label):
		return
	var output_path := WORLD_SNAPSHOT_EXPORTER.export_loaded_world(self)
	if output_path.is_empty():
		hint_label.text = "3D export failed. Check the Output panel for details."
	else:
		hint_label.text = "Blender-ready world exported: " + output_path

func _toggle_sprint() -> void:
	sprint_toggle = not sprint_toggle
	hint_label.text = "Sprint enabled. Stamina drains while moving." if sprint_toggle else "Sprint disabled."

func _rest_at_camp() -> void:
	if not is_instance_valid(player):
		return
	if player.global_position.y < EarthforgeTerrainRegion.river_level(player.global_position.z) - 0.35:
		hint_label.text = "Find a safe, dry place before resting."
		return
	var fire_bonus := 16.0 if _near_campfire else 0.0
	hunger = maxf(0.0, hunger - (2.5 if _near_campfire else 4.0))
	thirst = maxf(0.0, thirst - (3.5 if _near_campfire else 6.0))
	stamina = 100.0
	warmth = minf(100.0, warmth + 18.0 + fire_bonus)
	if survival_model != null:
		survival_model.rest(30.0)
		survival_model.body_temperature = minf(37.2, survival_model.body_temperature + (1.2 if _near_campfire else 0.4))
		if _near_campfire:
			health = minf(100.0, health + 12.0)
			survival_model.health = health
	progression.record_event("rest", 1)
	hint_label.text = "Rested by the campfire and recovered warmth." if _near_campfire else "You caught your breath and recovered some warmth."

func _forage() -> void:
	if not is_instance_valid(player) or not is_instance_valid(edit_system):
		return
	var result := edit_system.harvest_nearest_detailed(player.global_position, 5.0, "herb")
	if bool(result.get("ok", false)):
		hunger = minf(100.0, hunger + 24.0)
		health = minf(100.0, health + 5.0)
		if survival_model != null:
			survival_model.eat(24.0)
			survival_model.health = health
		progression.record_event("forage", 1)
		progression.record_event("harvest", 1)
		hint_label.text = "Foraged wild herbs. " + String(result.get("message", ""))
	else:
		hint_label.text = "Move close to a visible green herb and forage."

func _use_healing_item() -> void:
	if not is_instance_valid(edit_system):
		return
	if edit_system.use_salve():
		health = minf(100.0, health + 30.0)
		hunger = minf(100.0, hunger + 15.0)
		if survival_model != null:
			survival_model.health = health
			survival_model.eat(15.0)
		hint_label.text = "Applied Herbal Salve (+30 HP, +15 FOOD)."
	elif edit_system.consume_herb():
		hunger = minf(100.0, hunger + 22.0)
		health = minf(100.0, health + 8.0)
		if survival_model != null:
			survival_model.health = health
			survival_model.eat(22.0)
		hint_label.text = "Ate wild herb (+22 FOOD, +8 HP)."
	else:
		hint_label.text = "No herbs or salves. Forage green herbs first."

func _river_guidance() -> String:
	if not is_instance_valid(player):
		return "RIVER LOCATION UNKNOWN"
	var river_center_x := EarthforgeTerrainRegion.river_center_x(player.global_position.z)
	var offset := river_center_x - player.global_position.x
	var distance := absf(offset)
	if distance <= 6.5:
		return "RIVERBANK • TAP DRINK"
	return "RIVER %dm %s" % [roundi(distance), "WEST" if offset < 0.0 else "EAST"]

func _drink() -> void:
	if not is_instance_valid(player) or not is_instance_valid(world_streamer):
		return
	var river_center_x := EarthforgeTerrainRegion.river_center_x(player.global_position.z)
	var river_distance := absf(player.global_position.x - river_center_x)
	var ground := world_streamer.surface_height_at(player.global_position)
	if not is_nan(ground) and river_distance <= 6.5 and player.global_position.y <= ground + 2.2:
		var purified := _near_campfire
		thirst = minf(100.0, thirst + (45.0 if purified else 35.0))
		if survival_model != null:
			survival_model.drink(45.0 if purified else 35.0, 0.0 if purified else 18.0)
			health = survival_model.health
		progression.record_event("drink", 1)
		hint_label.text = "Drank boiled river water (clean)." if purified else "Drank untreated river water (slight risk). Boil near a campfire."
	else:
		hint_label.text = "Move to the riverbank before drinking."

func _update_sky() -> void:
	if not is_instance_valid(sun):
		return
	var angle := clock * TAU
	sun.rotation = Vector3(-angle, deg_to_rad(26.0), 0.0)
	var sun_height := sin(angle)
	var climate_snapshot: Dictionary = climate_system.snapshot() if is_instance_valid(climate_system) else {}
	var daylight := clampf(sun_height * 1.15 + 0.08, 0.025, 1.15)
	daylight *= float(climate_snapshot.get("sunlight_multiplier", 1.0))
	var day_factor := smoothstep(-0.08, 0.22, sun_height)
	var twilight := smoothstep(-0.16, 0.04, sun_height) * (1.0 - smoothstep(0.02, 0.34, sun_height))
	var weather := String(climate_snapshot.get("weather", "CLEAR"))
	var rainy := weather == "RAIN"
	var foggy := weather == "FOG"
	var overcast := rainy or foggy
	sun.light_energy = daylight * (0.55 if overcast else 1.0)
	sun.light_color = Color(1.0, 0.56, 0.34).lerp(Color(1.0, 0.95, 0.84), day_factor)
	sun.shadow_enabled = quality_shadow_enabled and daylight > 0.12
	if not is_instance_valid(world_environment):
		return
	var night_top := Color(0.020, 0.032, 0.075)
	var day_top := Color(0.145, 0.315, 0.560)
	var night_horizon := Color(0.045, 0.060, 0.110)
	var day_horizon := Color(0.630, 0.755, 0.830)
	var dusk_horizon := Color(0.880, 0.460, 0.250)
	var sky_top := night_top.lerp(day_top, day_factor)
	var sky_horizon := night_horizon.lerp(day_horizon, day_factor).lerp(dusk_horizon, twilight * 0.72)
	if overcast:
		var overcast_color := Color(0.42, 0.47, 0.52) * (0.25 + 0.75 * day_factor)
		sky_top = sky_top.lerp(overcast_color, 0.65)
		sky_horizon = sky_horizon.lerp(overcast_color.lightened(0.10), 0.65)
	if is_instance_valid(sky_material):
		sky_material.sky_top_color = sky_top
		sky_material.sky_horizon_color = sky_horizon
		sky_material.ground_horizon_color = sky_horizon.darkened(0.22)
		sky_material.ground_bottom_color = Color(0.035, 0.045, 0.042).lerp(Color(0.070, 0.090, 0.075), day_factor)
	var ambient_night := Color(0.105, 0.140, 0.225)
	var ambient_day := Color(0.560, 0.600, 0.540)
	var ambient := ambient_night.lerp(ambient_day, day_factor)
	if overcast:
		ambient = ambient.lerp(Color(0.44, 0.48, 0.50), 0.45)
	world_environment.ambient_light_color = ambient
	world_environment.ambient_light_energy = lerpf(0.30, 0.82, day_factor) * (0.80 if overcast else 1.0)
	var fog_color := sky_horizon.lerp(Color(0.60, 0.68, 0.72), 0.35 * (1.0 - twilight))
	if foggy:
		fog_color = fog_color.lerp(Color(0.66, 0.71, 0.74), 0.5 * day_factor)
	world_environment.fog_light_color = fog_color
	var base_fog := 0.00125
	if foggy:
		base_fog = 0.0038
	elif rainy:
		base_fog = 0.0020
	# Slightly thicker night air reads as depth; density stays bounded for mobile overdraw.
	world_environment.fog_density = base_fog * lerpf(1.25, 1.0, day_factor)
	world_environment.fog_sky_affect = 0.35 if foggy else 0.58
	world_environment.tonemap_exposure = lerpf(0.95, 1.05, day_factor)

func _dig_cave() -> void:
	if not is_instance_valid(player) or not is_instance_valid(world_streamer) or not is_instance_valid(camera):
		return
	# Target the exact surface under the crosshair. A tap never creates an automatic shaft.
	var ray_start := camera.global_position
	var ray_end := ray_start + (-camera.global_transform.basis.z) * 4.5
	var query := PhysicsRayQueryParameters3D.create(ray_start, ray_end)
	query.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		hint_label.text = "Aim at soil or a cave wall to dig."
		return
	var target: Vector3 = hit["position"]
	var surface_y := world_streamer.surface_height_at(target)
	var underground := not is_nan(surface_y) and player.global_position.y < surface_y - 1.5
	var changed := 0
	if underground:
		changed = world_streamer.carve_cave(target, 1.05)
	else:
		changed = world_streamer.excavate_surface(target, 1.05, 1.15)
	if changed > 0:
		progression.record_event("excavation", 1)
		hint_label.text = "Underground wall chipped away." if underground else "Soil excavated at the target point."
	else:
		hint_label.text = "No editable terrain at that point. Try aiming closer."

func _make_action_button(layer: CanvasLayer, caption: String, _top_left: Vector2, _bottom_right: Vector2, action: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.name = "Action_" + caption.replace(" ", "")
	button.add_theme_font_size_override("font_size", 10)
	button.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 1.0))
	button.pressed.connect(action)
	layer.add_child(button)
	action_buttons.append(button)
	_style_action_button(button)
	return button

func _style_action_button(button: Button) -> void:
	var fill := Color(0.055, 0.085, 0.105, control_button_opacity)
	var edge := Color(0.80, 0.91, 0.78, minf(1.0, control_button_opacity + 0.18))
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = fill if state != "pressed" else fill.lightened(0.20)
		style.border_color = edge
		style.set_border_width_all(2)
		style.corner_radius_top_left = 96
		style.corner_radius_top_right = 96
		style.corner_radius_bottom_left = 96
		style.corner_radius_bottom_right = 96
		style.content_margin_left = 2.0
		style.content_margin_right = 2.0
		style.content_margin_top = 2.0
		style.content_margin_bottom = 2.0
		button.add_theme_stylebox_override(state, style)

func _apply_action_button_layout() -> void:
	var diameter := control_button_size
	var gap := 6.0
	var columns := 4
	var rows := int(ceil(float(action_buttons.size()) / float(columns)))
	for i in range(action_buttons.size()):
		var button := action_buttons[i]
		var col := i % columns
		var row := int(i / columns)
		var x := -12.0 - float(columns - col) * (diameter + gap)
		var y := -18.0 - float(rows - row) * (diameter + gap)
		if control_buttons_left:
			x = 12.0 + float(col) * (diameter + gap)
		button.anchor_left = 0.0 if control_buttons_left else 1.0
		button.anchor_right = button.anchor_left
		button.anchor_top = 1.0
		button.anchor_bottom = 1.0
		button.offset_left = x
		button.offset_right = x + diameter
		button.offset_top = y
		button.offset_bottom = y + diameter
		button.custom_minimum_size = Vector2(diameter, diameter)

func _load_control_settings() -> void:
	var config := ConfigFile.new()
	if config.load("user://controls.cfg") == OK:
		control_button_size = clampf(float(config.get_value("buttons", "size", 58.0)), 48.0, 78.0)
		control_button_opacity = clampf(float(config.get_value("buttons", "opacity", 0.78)), 0.30, 1.0)
		control_buttons_left = bool(config.get_value("buttons", "left_side", false))

func _save_control_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("buttons", "size", control_button_size)
	config.set_value("buttons", "opacity", control_button_opacity)
	config.set_value("buttons", "left_side", control_buttons_left)
	var result := config.save("user://controls.cfg")
	if result != OK:
		push_warning("EARTHFORGE: could not save control preferences")

func _build_control_settings_dialog(layer: CanvasLayer) -> void:
	control_settings_dialog = AcceptDialog.new()
	control_settings_dialog.title = "CUSTOMIZE TOUCH CONTROLS"
	control_settings_dialog.dialog_text = "Adjust the circular action buttons. Changes save automatically."
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	var size_label := Label.new()
	size_label.text = "BUTTON SIZE"
	box.add_child(size_label)
	control_size_slider = HSlider.new()
	control_size_slider.min_value = 48.0
	control_size_slider.max_value = 78.0
	control_size_slider.step = 2.0
	control_size_slider.value = control_button_size
	control_size_slider.value_changed.connect(_on_control_size_changed)
	box.add_child(control_size_slider)
	var opacity_label := Label.new()
	opacity_label.text = "BUTTON OPACITY"
	box.add_child(opacity_label)
	control_opacity_slider = HSlider.new()
	control_opacity_slider.min_value = 0.30
	control_opacity_slider.max_value = 1.0
	control_opacity_slider.step = 0.05
	control_opacity_slider.value = control_button_opacity
	control_opacity_slider.value_changed.connect(_on_control_opacity_changed)
	box.add_child(control_opacity_slider)
	var side_button := CheckButton.new()
	side_button.text = "Place action buttons on left side"
	side_button.button_pressed = control_buttons_left
	side_button.toggled.connect(_on_control_side_changed)
	box.add_child(side_button)
	var reset_button := Button.new()
	reset_button.text = "RESET DEFAULTS"
	reset_button.pressed.connect(_reset_control_settings)
	box.add_child(reset_button)
	control_settings_dialog.add_child(box)
	layer.add_child(control_settings_dialog)

func _open_control_settings() -> void:
	if is_instance_valid(control_settings_dialog):
		control_settings_dialog.popup_centered(Vector2i(360, 320))

func _on_control_size_changed(value: float) -> void:
	control_button_size = value
	_apply_action_button_layout()
	_save_control_settings()

func _on_control_opacity_changed(value: float) -> void:
	control_button_opacity = value
	for button in action_buttons:
		_style_action_button(button)
	_save_control_settings()

func _on_control_side_changed(enabled: bool) -> void:
	control_buttons_left = enabled
	_apply_action_button_layout()
	_save_control_settings()

func _reset_control_settings() -> void:
	control_button_size = 58.0
	control_button_opacity = 0.78
	control_buttons_left = false
	if is_instance_valid(control_size_slider):
		control_size_slider.value = control_button_size
	if is_instance_valid(control_opacity_slider):
		control_opacity_slider.value = control_button_opacity
	_apply_action_button_layout()
	for button in action_buttons:
		_style_action_button(button)
	_save_control_settings()

func _selected_piece() -> String:
	return String(EarthforgeWorldEditSystem.BUILD_PIECES[posmod(selected_piece_index, EarthforgeWorldEditSystem.BUILD_PIECES.size())])

func _piece_button_label() -> String:
	return "PIECE: " + _selected_piece().left(5).to_upper()

func _cycle_build_piece() -> void:
	selected_piece_index = posmod(selected_piece_index + 1, EarthforgeWorldEditSystem.BUILD_PIECES.size())
	if is_instance_valid(piece_button):
		piece_button.text = _piece_button_label()
	var piece := _selected_piece()
	var cost := EarthforgeWorldEditSystem.structure_cost(piece)
	hint_label.text = "Selected %s (%s)." % [piece.capitalize(), JSON.stringify(cost)]

func _mine_resource() -> void:
	if not is_instance_valid(edit_system) or not is_instance_valid(player):
		return
	var result := edit_system.harvest_nearest_detailed(player.global_position)
	if bool(result.get("ok", false)):
		progression.record_event("harvest", 1)
		hint_label.text = "Collected " + String(result.get("message", ""))
	else:
		var message := String(result.get("message", ""))
		hint_label.text = message if not message.is_empty() else "No resource node nearby. Move closer."

func _place_structure() -> void:
	if not is_instance_valid(edit_system) or not is_instance_valid(player):
		return
	var forward := -camera.global_transform.basis.z
	var flat := Vector3(forward.x, 0.0, forward.z).normalized()
	var target := player.global_position + flat * 4.0
	var piece := _selected_piece()
	var result := edit_system.place_structure_detailed(target, piece, camera_yaw)
	if bool(result.get("ok", false)):
		progression.record_event("build", 1)
	hint_label.text = String(result.get("message", "Could not build here."))

func _remove_structure() -> void:
	if not is_instance_valid(edit_system) or not is_instance_valid(player):
		return
	if edit_system.remove_nearest_structure(player.global_position + (-camera.global_transform.basis.z) * 3.0):
		hint_label.text = "Structure dismantled (partial materials refunded)."
	else:
		hint_label.text = "No placed structure close enough."

func _craft_tool() -> void:
	_open_craft_menu()

func _open_craft_menu() -> void:
	if not is_instance_valid(craft_menu) or not is_instance_valid(edit_system):
		return
	craft_menu.clear()
	craft_menu_recipes.clear()
	var idx := 1
	for recipe_id in EarthforgeWorldEditSystem.CRAFT_RECIPES.keys():
		var recipe: Dictionary = EarthforgeWorldEditSystem.CRAFT_RECIPES[recipe_id]
		var affordable := edit_system.can_afford(recipe["costs"])
		var label := String(recipe["label"]) + ("" if affordable else "  [need mats]")
		craft_menu.add_item(label, idx)
		craft_menu.set_item_disabled(craft_menu.item_count - 1, not affordable)
		craft_menu_recipes[idx] = String(recipe_id)
		idx += 1
	craft_menu.popup(Rect2i(Vector2i(get_viewport().get_visible_rect().size * 0.5) - Vector2i(140, 90), Vector2i(280, 180)))

func _on_craft_menu_selected(id: int) -> void:
	if not craft_menu_recipes.has(id) or not is_instance_valid(edit_system):
		return
	var recipe_id := String(craft_menu_recipes[id])
	var result := edit_system.craft_recipe(recipe_id)
	if bool(result.get("ok", false)):
		progression.record_event("craft", 1)
	hint_label.text = String(result.get("message", "Could not craft."))

func _on_survival_condition_changed(condition: String, active: bool) -> void:
	if active:
		_last_condition_warning = "Condition: " + condition.replace("_", " ").to_upper()
	elif _last_condition_warning.contains(condition.replace("_", " ").to_upper()):
		_last_condition_warning = ""

func _on_milestone_unlocked(title: String) -> void:
	_milestone_banner_text = "MILESTONE UNLOCKED: " + title
	_milestone_banner_timer = 5.0

func _on_player_died(cause: String) -> void:
	if is_instance_valid(death_overlay):
		death_overlay.visible = true
	if is_instance_valid(death_label):
		death_label.text = "YOU FELL (%s)" % cause.replace("_", " ").to_upper()

func _respawn_player() -> void:
	if survival_model == null or not is_instance_valid(player):
		return
	survival_model.alive = true
	survival_model.health = 100.0
	survival_model.hunger = 80.0
	survival_model.hydration = 80.0
	survival_model.stamina = 100.0
	survival_model.body_temperature = 37.0
	health = 100.0
	hunger = 80.0
	thirst = 80.0
	stamina = 100.0
	warmth = 80.0
	_last_condition_warning = ""
	var ground := world_streamer.surface_height_at(player.global_position) if is_instance_valid(world_streamer) else NAN
	if not is_nan(ground):
		player.global_position.y = ground + 0.25
	player.velocity = Vector3.ZERO
	if is_instance_valid(death_overlay):
		death_overlay.visible = false
	if is_instance_valid(hint_label):
		hint_label.text = "Respawned safely. Your world and supplies remain intact."
	_save_world_state()

func _open_world_menu() -> void:
	if not is_instance_valid(world_menu) or not is_instance_valid(world_streamer):
		return
	world_menu.clear()
	world_menu_slots.clear()
	world_menu.add_item("＋  Create new world", 1)
	world_menu.add_item("Export 3D snapshot (Blender)", 3)
	world_menu.add_separator()
	var slots := world_streamer._delta_store.list_save_slots()
	var menu_id := 100
	if slots.is_empty():
		world_menu.add_item("No saved worlds found", 2)
		world_menu.set_item_disabled(world_menu.item_count - 1, true)
	for slot in slots:
		var slot_id := String(slot.get("slot_id", ""))
		if slot_id.is_empty():
			continue
		var display_name := String(slot.get("display_name", slot_id))
		var active_mark := "  ✓" if slot_id == _active_world_id() else ""
		world_menu.add_item(display_name + active_mark, menu_id)
		world_menu_slots[menu_id] = slot_id
		menu_id += 1
	world_menu.popup(Rect2i(Vector2i(get_viewport().get_visible_rect().size * 0.5) - Vector2i(150, 120), Vector2i(300, 260)))

func _on_world_menu_selected(id: int) -> void:
	if id == 1:
		_create_new_world()
		return
	if id == 3:
		_export_blender_snapshot()
		return
	if not world_menu_slots.has(id):
		return
	var target_slot := String(world_menu_slots[id])
	if target_slot == _active_world_id():
		hint_label.text = "Already playing " + target_slot
		return
	if not _save_world_state():
		hint_label.text = "World switch cancelled: current world could not be saved."
		return
	if not world_streamer._delta_store.activate_save_slot(target_slot):
		hint_label.text = "World switch failed. Current world remains active."
		return
	hint_label.text = "Loading " + target_slot + "…"
	get_tree().call_deferred("reload_current_scene")

func _create_new_world() -> void:
	if not _save_world_state():
		hint_label.text = "New world cancelled: current world could not be saved."
		return
	var store := world_streamer._delta_store
	var slot_id := "world_%d_%d" % [int(Time.get_unix_time_from_system()), int(Time.get_ticks_usec() % 1000000)]
	var seed_value := int(Time.get_unix_time_from_system()) ^ int(Time.get_ticks_usec())
	if not store.create_save_slot(slot_id, {
		"display_name": "New World",
		"world_seed": seed_value,
		"world_type": "survival"
	}):
		hint_label.text = "Could not create a new world. Existing saves are untouched."
		return
	if not store.activate_save_slot(slot_id):
		hint_label.text = "World created but could not be activated. Existing world remains safe."
		return
	hint_label.text = "Creating your new world…"
	get_tree().call_deferred("reload_current_scene")

func _active_world_id() -> String:
	return world_streamer._delta_store.world_id if is_instance_valid(world_streamer) and is_instance_valid(world_streamer._delta_store) else "survival_01"

func _ensure_world_metadata() -> int:
	if not is_instance_valid(world_streamer):
		return 481516
	var store := world_streamer._delta_store
	var metadata := store.load_world_metadata(_active_world_id())
	if metadata.is_empty():
		store.create_save_slot(_active_world_id(), {
			"display_name": "EARTHFORGE Survival",
			"world_seed": 481516,
			"world_type": "survival"
		})
		return 481516
	var seed_value := int(metadata.get("world_seed", 481516))
	world_streamer.configure(seed_value)
	return seed_value

func _save_world_state() -> bool:
	if not spawn_ready or not is_instance_valid(world_streamer) or not is_instance_valid(player):
		return false
	var store := world_streamer._delta_store
	# Flush region edits before the player snapshot so a reported save means both
	# the world changes and the player's inventory/position are durable.
	store.save_all_dirty()
	if not store._dirty.is_empty():
		push_warning("EARTHFORGE: save paused because one or more region writes failed")
		return false
	var slot_id := _active_world_id()
	var state := store.load_world_state(slot_id)
	var metadata := store.load_world_metadata(slot_id)
	var world_seed := int(metadata.get("world_seed", state.get("world_seed", 481516)))
	state["world_seed"] = world_seed
	var updated_metadata := {
		"display_name": String(metadata.get("display_name", "EARTHFORGE Survival")),
		"world_seed": world_seed,
		"world_type": "survival"
	}
	if not store.save_world_metadata(slot_id, updated_metadata):
		push_warning("EARTHFORGE: world metadata could not be saved")
		return false
	state["clock"] = clock
	state["world_day"] = world_day
	if is_instance_valid(climate_system):
		state["climate"] = climate_system.export_state()
	state["health"] = health
	state["hunger"] = hunger
	state["thirst"] = thirst
	state["warmth"] = warmth
	state["stamina"] = stamina
	state["selected_piece_index"] = selected_piece_index
	if survival_model != null:
		state["body_temperature"] = survival_model.body_temperature
	if is_instance_valid(progression):
		state["progression"] = progression.export_state()
	state["player_position"] = [player.global_position.x, player.global_position.y, player.global_position.z]
	state["player_rotation_y"] = player.rotation.y
	state["camera_yaw"] = camera_yaw
	state["camera_rotation_x"] = camera.rotation.x
	if not store.save_world_state(slot_id, state):
		push_warning("EARTHFORGE: player/world snapshot could not be saved")
		return false
	return true

func _load_world_state() -> void:
	if not is_instance_valid(world_streamer) or not is_instance_valid(player):
		return
	var state := world_streamer._delta_store.load_world_state(_active_world_id())
	if state.is_empty():
		return
	var saved_seed := int(state.get("world_seed", active_seed))
	active_seed = saved_seed
	world_streamer.configure(saved_seed)
	if is_instance_valid(climate_system):
		climate_system.configure(saved_seed, int(state.get("world_day", 0)))
	clock = fposmod(float(state.get("clock", clock)), 1.0)
	world_day = maxi(0, int(state.get("world_day", 0)))
	if is_instance_valid(climate_system):
		climate_system.import_state(state.get("climate", {}), world_day)
	health = clampf(float(state.get("health", health)), 0.0, 100.0)
	hunger = clampf(float(state.get("hunger", hunger)), 0.0, 100.0)
	thirst = clampf(float(state.get("thirst", thirst)), 0.0, 100.0)
	warmth = clampf(float(state.get("warmth", warmth)), 0.0, 100.0)
	stamina = clampf(float(state.get("stamina", stamina)), 0.0, 100.0)
	selected_piece_index = posmod(int(state.get("selected_piece_index", 0)), EarthforgeWorldEditSystem.BUILD_PIECES.size())
	if survival_model != null:
		survival_model.health = health
		survival_model.hunger = hunger
		survival_model.hydration = thirst
		survival_model.stamina = stamina
		survival_model.body_temperature = clampf(float(state.get("body_temperature", 37.0)), 30.0, 40.0)
		survival_model.alive = health > 0.0
	if is_instance_valid(progression):
		progression.import_state(state.get("progression", {}))
	var saved_position = state.get("player_position", [])
	if saved_position is Array and saved_position.size() == 3:
		player.position = Vector3(float(saved_position[0]), float(saved_position[1]), float(saved_position[2]))
	player.rotation.y = float(state.get("player_rotation_y", player.rotation.y))
	camera_yaw = float(state.get("camera_yaw", player.rotation.y))
	_sync_camera_pivot()
	camera.rotation.x = clampf(float(state.get("camera_rotation_x", camera.rotation.x)), -1.05, 0.65)

func _exit_tree() -> void:
	_save_world_state()
