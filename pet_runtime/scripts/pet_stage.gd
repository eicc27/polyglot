extends Node3D

const PetConfig = preload("res://scripts/pet_config.gd")
const PetLoader = preload("res://scripts/pet_loader.gd")
const PetWindowController = preload("res://scripts/pet_window_controller.gd")
const PetInteractionController = preload("res://scripts/pet_interaction.gd")
const PetExpressionDriver = preload("res://scripts/pet_expression_driver.gd")
const PetIpcBridge = preload("res://scripts/pet_ipc_bridge.gd")
const PetSampleFox = preload("res://scripts/pet_sample_fox.gd")

## Main orchestrator for the Polyglot 3D Desktop Pet Runtime.
## Combines:
##   - Wallpaper-proof 2-light portrait studio rig (zero GI/OmniLight bloat)
##   - Portrait 30 deg camera framing (Full-Body <-> Upper-Body toggle + gentle wheel zoom)
##   - Generic .glb / .zip pet loader + built-in Sample Fox fallback
##   - Live body/cloth interaction controller + expression driver + window controller
##   - Minimal right-click context menu for host-level performance presets & framing

var _cfg: PetConfig
var _pet: PetLoader.LoadedPet
var _loader: PetLoader
var _win_ctrl: PetWindowController
var _interact: PetInteractionController
var _expr: PetExpressionDriver
var _ipc: PetIpcBridge

var _camera: Camera3D
var _world_env: WorldEnvironment
var _env: Environment
var _key_light: DirectionalLight3D
var _rim_light: DirectionalLight3D
var _pet_anchor: Node3D
var _context_menu: PopupMenu
var _anim_submenu: PopupMenu
var _state_submenu: PopupMenu

var _cam_dist: float = 2.6
var _cam_target_y: float = 0.78
var _cam_yaw: float = 0.0
var _zoom_mul: float = 1.0
var _breeze_t: float = 0.0
var _drag_vel_world: Vector3 = Vector3.ZERO
var _agent_state: String = "idle"
var _idle_anim: String = ""


func _ready() -> void:
	_cfg = PetConfig.from_cmdline()
	_build_stage()
	_setup_subsystems()
	_load_configured_pet()
	_build_context_menu()


func _build_stage() -> void:
	# Wallpaper-proof transparent environment (zero SDFGI / SSIL / SSAO / VolFog overhead!)
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color(0.0, 0.0, 0.0, 0.0)
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.84, 0.87, 0.96)
	_env.ambient_light_energy = 0.72
	_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_env.glow_enabled = _cfg.glow_enabled
	_env.glow_intensity = 0.35
	_env.glow_bloom = 0.12

	_world_env = WorldEnvironment.new()
	_world_env.name = "PetEnvironment"
	_world_env.environment = _env
	add_child(_world_env)

	# Single calibrated portrait key light (paired with ambient_light_disabled + shader Fresnel rim):
	# prevents double-exposed pale skin while keeping silhouettes crisp on dark & white wallpapers.
	_key_light = DirectionalLight3D.new()
	_key_light.name = "PortraitKeyLight"
	_key_light.light_color = Color(1.0, 0.98, 0.96)
	_key_light.light_energy = 1.0
	_key_light.rotation_degrees = Vector3(-26.0, 22.0, 0.0)
	_key_light.shadow_enabled = _cfg.shadows_enabled
	add_child(_key_light)

	_rim_light = DirectionalLight3D.new()
	_rim_light.name = "PortraitRimLight"
	_rim_light.light_color = Color(0.82, 0.90, 1.0)
	_rim_light.light_energy = 0.0 # Rim is computed directly in the toon shader for zero over-exposure
	_rim_light.visible = false
	add_child(_rim_light)

	_pet_anchor = Node3D.new()
	_pet_anchor.name = "PetAnchor"
	add_child(_pet_anchor)

	_camera = Camera3D.new()
	_camera.name = "PetCamera"
	_camera.fov = _cfg.fov_deg
	_camera.near = 0.05
	_camera.far = 30.0
	_camera.current = true
	add_child(_camera)


func _setup_subsystems() -> void:
	_loader = PetLoader.new()
	_expr = PetExpressionDriver.new()

	_win_ctrl = PetWindowController.new()
	_win_ctrl.name = "PetWindowController"
	add_child(_win_ctrl)
	_win_ctrl.setup(_cfg, get_window(), _camera)
	_win_ctrl.drag_velocity_changed.connect(_on_drag_velocity_changed)

	_interact = PetInteractionController.new()
	_interact.name = "PetInteractionController"
	add_child(_interact)
	_interact.drag_window_requested.connect(_win_ctrl.begin_drag)
	_interact.drag_window_ended.connect(_win_ctrl.end_drag)
	_interact.zone_reacted.connect(_on_zone_reacted)

	_ipc = PetIpcBridge.new()
	_ipc.name = "PetIpcBridge"
	add_child(_ipc)
	_ipc.agent_state_received.connect(_on_agent_state)
	_ipc.config_patch_received.connect(_on_config_patch)
	if _cfg.ipc_port > 0:
		_ipc.start_listening(_cfg.ipc_port)


func _load_configured_pet() -> void:
	if _pet != null and _pet.root != null and is_instance_valid(_pet.root):
		_pet.root.queue_free()
	_pet = _loader.load_pet(_cfg)
	_pet_anchor.add_child(_pet.root)

	_win_ctrl.set_target(_pet.root, _pet.skeleton)
	_expr.setup(_pet.root, _pet.face_materials)
	_interact.setup(_cfg, _camera, _pet, _expr)

	_idle_anim = _pick_default_idle(_pet.anim_names)
	var start_anim: String = _cfg.initial_anim if (_cfg.initial_anim != "" and _pet.anim_player != null and _pet.anim_player.has_animation(_cfg.initial_anim)) else _idle_anim
	if start_anim != "":
		_play_animation(start_anim, true)

	_update_camera_framing(true)
	print("[PolyglotPet] Loaded '%s' | preset=%s | anims=%d | shapes=%d | physics=%s" % [
		_pet.display_name, _cfg.preset_name(), _pet.anim_names.size(), _expr.get_shape_count(),
		"enabled" if _pet.physics_sim != null else "none"
	])


func _pick_default_idle(names: PackedStringArray) -> String:
	if names.is_empty():
		return ""
	for pref in ["Base_Idle", "Idle", "idle", "Stand", "stand", "Wait", "Breath"]:
		for n in names:
			if n == pref:
				return n
	for pref in ["idle", "stand", "wait", "breath"]:
		for n in names:
			if n.to_lower().contains(pref):
				return n
	return names[0]


func _play_animation(anim_name: String, loop_mode: bool = true) -> void:
	if _pet == null or _pet.anim_player == null or not _pet.anim_player.has_animation(anim_name):
		return
	var anim: Animation = _pet.anim_player.get_animation(anim_name)
	if anim != null:
		anim.loop_mode = Animation.LOOP_LINEAR if loop_mode else Animation.LOOP_NONE
	_pet.anim_player.play(anim_name, 0.20)
	_win_ctrl.notify_activity()


func _update_camera_framing(snap: bool = false) -> void:
	if _pet == null or _camera == null:
		return
	var h: float = maxf(_pet.bounds.size.y, 0.6)
	var min_y: float = _pet.bounds.position.y
	var fov_rad: float = deg_to_rad(_cfg.fov_deg)
	var tan_half: float = tan(fov_rad * 0.5)

	var tgt_y: float
	var dist: float
	if _cfg.upper_body_mode:
		tgt_y = min_y + h * 0.78
		dist = (h * 0.30) / maxf(tan_half, 0.1)
	else:
		tgt_y = min_y + h * 0.51
		dist = (h * 0.56) / maxf(tan_half, 0.1)
	dist *= _zoom_mul

	if snap:
		_cam_target_y = tgt_y
		_cam_dist = dist
	else:
		_cam_target_y = lerpf(_cam_target_y, tgt_y, 0.18)
		_cam_dist = lerpf(_cam_dist, dist, 0.18)

	var cam_pos := Vector3(sin(_cam_yaw) * _cam_dist, _cam_target_y + 0.04, cos(_cam_yaw) * _cam_dist)
	_camera.global_position = cam_pos
	_camera.look_at(Vector3(0.0, _cam_target_y, 0.0), Vector3.UP)


func _build_context_menu() -> void:
	_context_menu = PopupMenu.new()
	_context_menu.name = "PetContextMenu"
	add_child(_context_menu)
	_context_menu.id_pressed.connect(_on_menu_id)
	_context_menu.popup_hide.connect(func() -> void: _win_ctrl.set_menu_open(false))

	_anim_submenu = PopupMenu.new()
	_anim_submenu.name = "AnimSubmenu"
	_anim_submenu.id_pressed.connect(_on_anim_menu_id)
	_context_menu.add_child(_anim_submenu)

	_state_submenu = PopupMenu.new()
	_state_submenu.name = "StateSubmenu"
	_state_submenu.id_pressed.connect(_on_state_menu_id)
	_context_menu.add_child(_state_submenu)
	for st_name in ["idle", "thinking", "talking", "working", "needs_permission", "done", "error"]:
		_state_submenu.add_item(st_name)

	_rebuild_menu_items()


func _rebuild_menu_items() -> void:
	if _context_menu == null:
		return
	_context_menu.clear()
	_context_menu.add_item("Framing: %s  [F]" % ("Upper Body" if _cfg.upper_body_mode else "Full Body"), 10)
	_context_menu.add_separator()
	_context_menu.add_radio_check_item("Preset: Eco (30 FPS)", 20)
	_context_menu.add_radio_check_item("Preset: Balanced (60 FPS)", 21)
	_context_menu.add_radio_check_item("Preset: High (1.25x Scale)", 22)
	_context_menu.set_item_checked(_context_menu.get_item_index(20), _cfg.preset == PetConfig.Preset.ECO)
	_context_menu.set_item_checked(_context_menu.get_item_index(21), _cfg.preset == PetConfig.Preset.BALANCED)
	_context_menu.set_item_checked(_context_menu.get_item_index(22), _cfg.preset == PetConfig.Preset.HIGH)
	_context_menu.add_separator()
	_context_menu.add_check_item("Always on Top", 30)
	_context_menu.set_item_checked(_context_menu.get_item_index(30), _cfg.always_on_top)
	_context_menu.add_check_item("Interactive Touch & Cloth", 31)
	_context_menu.set_item_checked(_context_menu.get_item_index(31), _cfg.interaction_level == PetConfig.InteractionLevel.FULL)
	_context_menu.add_check_item("Secondary Physics", 32)
	_context_menu.set_item_checked(_context_menu.get_item_index(32), _cfg.physics_level != PetConfig.PhysicsLevel.OFF)
	_context_menu.add_separator()
	if _pet != null and not _pet.anim_names.is_empty():
		_anim_submenu.clear()
		var lim: int = mini(_pet.anim_names.size(), 24)
		for i in range(lim):
			_anim_submenu.add_item(_pet.anim_names[i], i)
		_context_menu.add_submenu_node_item("Animations", _anim_submenu)
	_context_menu.add_submenu_node_item("Preview Agent State", _state_submenu)
	_context_menu.add_separator()
	_context_menu.add_item("Reset Position & Zoom  [R]", 40)
	_context_menu.add_item("Quit Pet Runtime  [Esc]", 99)


func _on_menu_id(id: int) -> void:
	match id:
		10:
			_cfg.upper_body_mode = not _cfg.upper_body_mode
		20:
			_apply_runtime_preset(PetConfig.Preset.ECO)
		21:
			_apply_runtime_preset(PetConfig.Preset.BALANCED)
		22:
			_apply_runtime_preset(PetConfig.Preset.HIGH)
		30:
			_cfg.always_on_top = not _cfg.always_on_top
			get_window().always_on_top = _cfg.always_on_top
		31:
			_cfg.interaction_level = PetConfig.InteractionLevel.LOOK_AT_ONLY if _cfg.interaction_level == PetConfig.InteractionLevel.FULL else PetConfig.InteractionLevel.FULL
		32:
			_cfg.physics_level = PetConfig.PhysicsLevel.OFF if _cfg.physics_level != PetConfig.PhysicsLevel.OFF else PetConfig.PhysicsLevel.FULL
			_sync_physics_settings()
		40:
			_zoom_mul = 1.0
			_cam_yaw = 0.0
			_win_ctrl.apply_window_settings()
		99:
			get_tree().quit()
	_rebuild_menu_items()
	_win_ctrl.notify_activity()


func _on_anim_menu_id(idx: int) -> void:
	if _pet != null and idx >= 0 and idx < _pet.anim_names.size():
		_play_animation(_pet.anim_names[idx], true)


func _on_state_menu_id(idx: int) -> void:
	var st_name: String = _state_submenu.get_item_text(idx)
	_on_agent_state(st_name, "manual_preview")


func _apply_runtime_preset(p: int) -> void:
	_cfg.apply_preset(p)
	_key_light.shadow_enabled = _cfg.shadows_enabled
	_env.glow_enabled = _cfg.glow_enabled
	_win_ctrl.apply_performance_settings()
	_sync_physics_settings()


func _sync_physics_settings() -> void:
	if _pet != null and _pet.physics_sim != null:
		_pet.physics_sim.quality_level = _cfg.physics_level
		_pet.physics_sim.simulation_enabled = (_cfg.physics_level != PetConfig.PhysicsLevel.OFF)


func _on_drag_velocity_changed(vel_world: Vector3) -> void:
	_drag_vel_world = vel_world
	if _pet != null and _pet.is_sample_fox and _pet.root is PetSampleFox:
		(_pet.root as PetSampleFox).set_drag_velocity(vel_world)


func _on_zone_reacted(_zone_id: String, _reaction_name: String) -> void:
	_win_ctrl.notify_activity()


func _on_agent_state(state_name: String, _detail: String) -> void:
	_agent_state = state_name
	_win_ctrl.notify_activity()
	_expr.set_agent_state(state_name)
	_interact.set_agent_state(state_name)
	if _pet != null and _pet.is_sample_fox and _pet.root is PetSampleFox:
		(_pet.root as PetSampleFox).set_agent_state(state_name)


func _on_config_patch(patch: Dictionary) -> void:
	if patch.has("preset"):
		match String(patch["preset"]).to_lower():
			"eco": _apply_runtime_preset(PetConfig.Preset.ECO)
			"high": _apply_runtime_preset(PetConfig.Preset.HIGH)
			_: _apply_runtime_preset(PetConfig.Preset.BALANCED)
	if patch.has("physics"):
		match String(patch["physics"]).to_lower():
			"off": _cfg.physics_level = PetConfig.PhysicsLevel.OFF
			"lite": _cfg.physics_level = PetConfig.PhysicsLevel.LITE
			_: _cfg.physics_level = PetConfig.PhysicsLevel.FULL
		_sync_physics_settings()
	if patch.has("interaction"):
		match String(patch["interaction"]).to_lower():
			"off": _cfg.interaction_level = PetConfig.InteractionLevel.OFF
			"look", "look_at": _cfg.interaction_level = PetConfig.InteractionLevel.LOOK_AT_ONLY
			_: _cfg.interaction_level = PetConfig.InteractionLevel.FULL
	if patch.has("upper_body"):
		_cfg.upper_body_mode = bool(patch["upper_body"])
	_rebuild_menu_items()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_rebuild_menu_items()
			_win_ctrl.set_menu_open(true)
			var scr_p: Vector2i = DisplayServer.mouse_get_position()
			_context_menu.position = scr_p
			_context_menu.popup()
			return
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_mul = clampf(_zoom_mul * 0.92, 0.55, 1.75)
			_win_ctrl.notify_activity()
			return
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_mul = clampf(_zoom_mul * 1.08, 0.55, 1.75)
			_win_ctrl.notify_activity()
			return

	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc: int = (event as InputEventKey).keycode
		match kc:
			KEY_F:
				_cfg.upper_body_mode = not _cfg.upper_body_mode
				_rebuild_menu_items()
				return
			KEY_R:
				_zoom_mul = 1.0
				_cam_yaw = 0.0
				_win_ctrl.apply_window_settings()
				return
			KEY_1:
				_apply_runtime_preset(PetConfig.Preset.ECO); _rebuild_menu_items(); return
			KEY_2:
				_apply_runtime_preset(PetConfig.Preset.BALANCED); _rebuild_menu_items(); return
			KEY_3:
				_apply_runtime_preset(PetConfig.Preset.HIGH); _rebuild_menu_items(); return
			KEY_ESCAPE:
				get_tree().quit()
				return

	if _interact != null and _interact.handle_input(event):
		_win_ctrl.notify_activity()


func _process(delta: float) -> void:
	_breeze_t += delta
	_update_camera_framing(false)
	_expr.update(delta)

	# Feed subtle ambient breeze + window drag inertia into cloth/hair/tail physics
	if _pet != null and _pet.physics_sim != null:
		var gentle_breeze := Vector3(
			sin(_breeze_t * 1.3) * 0.22,
			0.04 * cos(_breeze_t * 2.1),
			-0.18 + cos(_breeze_t * 0.9) * 0.14
		)
		_pet.physics_sim.external_wind = gentle_breeze - _drag_vel_world * 1.65
