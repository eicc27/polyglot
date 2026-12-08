extends Node

const PetConfig = preload("res://scripts/pet_config.gd")
const PetLoader = preload("res://scripts/pet_loader.gd")
const PetPhysicsSolver = preload("res://scripts/pet_physics_solver.gd")
const PetExpressionDriver = preload("res://scripts/pet_expression_driver.gd")
const PetSampleFox = preload("res://scripts/pet_sample_fox.gd")

## Character-agnostic body-part & cloth interaction controller for Polyglot Pet Runtime.
## Features:
##   - Procedural Neck + Head + Eye cursor look-at (runs BEFORE cloth physics so hair/ears react!)
##   - Hover brush impulse on cloth, cloak, hair, ribbons, and fluffy tails
##   - Click-and-drag soft spring grab & release on cloth/tail/hair
##   - Anatomical hit-zone reactions: headpat rub, tail fluff/touch, cheek poke, gentle torso/bust tap
##   - Automatic zone discovery on any humanoid/anime rig + optional pet.json zone overrides

signal zone_reacted(zone_id: String, reaction_name: String)
signal drag_window_requested
signal drag_window_ended

class LookAtModifier extends SkeletonModifier3D:
	var head_idx: int = -1
	var neck_idx: int = -1
	var eye_l_idx: int = -1
	var eye_r_idx: int = -1
	var look_yaw: float = 0.0
	var look_pitch: float = 0.0
	var head_nod: float = 0.0
	var head_recoil_yaw: float = 0.0
	var head_tilt_roll: float = 0.0
	var enabled_look: bool = true

	func _process_modification_with_delta(_delta: float) -> void:
		var skel: Skeleton3D = get_skeleton()
		if skel == null:
			return
		var yaw: float = (look_yaw if enabled_look else 0.0) + head_recoil_yaw
		var pitch: float = (look_pitch if enabled_look else 0.0) + head_nod
		var roll: float = head_tilt_roll
		if absf(yaw) < 1e-4 and absf(pitch) < 1e-4 and absf(roll) < 1e-4:
			return
		if neck_idx >= 0:
			var q_n: Quaternion = Quaternion.from_euler(Vector3(pitch * 0.35, yaw * 0.35, roll * 0.30))
			skel.set_bone_pose_rotation(neck_idx, (skel.get_bone_pose_rotation(neck_idx) * q_n).normalized())
		if head_idx >= 0:
			var q_h: Quaternion = Quaternion.from_euler(Vector3(pitch * 0.65, yaw * 0.65, roll * 0.70))
			skel.set_bone_pose_rotation(head_idx, (skel.get_bone_pose_rotation(head_idx) * q_h).normalized())
		if enabled_look:
			var q_e: Quaternion = Quaternion.from_euler(Vector3(pitch * 0.28, yaw * 0.32, 0.0))
			if eye_l_idx >= 0:
				skel.set_bone_pose_rotation(eye_l_idx, (skel.get_bone_pose_rotation(eye_l_idx) * q_e).normalized())
			if eye_r_idx >= 0:
				skel.set_bone_pose_rotation(eye_r_idx, (skel.get_bone_pose_rotation(eye_r_idx) * q_e).normalized())


class HitZone extends RefCounted:
	var id: String = ""
	var bone_idx: int = -1
	var local_offset: Vector3 = Vector3.ZERO
	var radius: float = 0.14
	var reaction: String = "happy"


var _cfg: PetConfig
var _camera: Camera3D
var _skel: Skeleton3D
var _physics: PetPhysicsSolver
var _expr: PetExpressionDriver
var _fox: PetSampleFox
var _look_mod: LookAtModifier

var _zones: Array[HitZone] = []
var _prev_mouse_vp: Vector2 = Vector2.ZERO
var _have_prev_mouse: bool = false

# Active interaction state
var _left_down: bool = false
var _press_pos_vp: Vector2 = Vector2.ZERO
var _press_time_msec: int = 0
var _active_mode: String = "" # "grab_cloth" | "headpat" | "drag_window" | "pending_click"
var _grab_depth: float = 2.0
var _headpat_accum: float = 0.0
var _tail_cooldown: float = 0.0

# Smooth procedural look-at & spring head reactions
var _cur_look: Vector2 = Vector2.ZERO
var _nod_val: float = 0.0
var _nod_vel: float = 0.0
var _recoil_val: float = 0.0
var _recoil_vel: float = 0.0
var _tilt_target: float = 0.0
var _tilt_cur: float = 0.0


func setup(cfg: PetConfig, camera: Camera3D, pet: PetLoader.LoadedPet, expr: PetExpressionDriver) -> void:
	_cfg = cfg
	_camera = camera
	_skel = pet.skeleton
	_physics = pet.physics_sim
	_expr = expr
	_fox = pet.root as PetSampleFox if pet.is_sample_fox else null
	_zones.clear()

	if _look_mod != null and is_instance_valid(_look_mod):
		_look_mod.queue_free()
		_look_mod = null

	if _skel != null:
		_look_mod = LookAtModifier.new()
		_look_mod.name = "PetLookAtModifier"
		_look_mod.head_idx = _find_bone_matching(_skel, ["head"])
		_look_mod.neck_idx = _find_bone_matching(_skel, ["neck"])
		_look_mod.eye_l_idx = _find_bone_matching(_skel, ["lefteye", "eye_l", "l_eye", "eye.l"])
		_look_mod.eye_r_idx = _find_bone_matching(_skel, ["righteye", "eye_r", "r_eye", "eye.r"])
		_skel.add_child(_look_mod)
		# Place BEFORE PetPhysicsSolver so hair/ears/braids naturally react to head look-at!
		_skel.move_child(_look_mod, 0)
		_build_hit_zones(_skel, pet.manifest)


func set_agent_state(state_name: String) -> void:
	match state_name:
		"thinking":
			_tilt_target = 0.14
		"error":
			_tilt_target = -0.10
		"done":
			_tilt_target = 0.0
			_nod_vel += 1.8
		_:
			_tilt_target = 0.0


func _build_hit_zones(skel: Skeleton3D, manifest: Dictionary) -> void:
	var custom_zones: Variant = manifest.get("zones", [])
	if custom_zones is Array and not (custom_zones as Array).is_empty():
		for zd_v in (custom_zones as Array):
			if not (zd_v is Dictionary):
				continue
			var zd: Dictionary = zd_v
			var bi: int = skel.find_bone(String(zd.get("bone", "")))
			if bi >= 0:
				var hz := HitZone.new()
				hz.id = String(zd.get("id", "body"))
				hz.bone_idx = bi
				var off_v: Variant = zd.get("offset", [0.0, 0.0, 0.0])
				if off_v is Array and (off_v as Array).size() == 3:
					hz.local_offset = Vector3(float(off_v[0]), float(off_v[1]), float(off_v[2]))
				hz.radius = float(zd.get("radius", 0.14))
				hz.reaction = String(zd.get("reaction", "happy"))
				_zones.append(hz)
		if not _zones.is_empty():
			return

	# Auto-discover standard anatomical zones on any humanoid / anime skeleton
	var head_b: int = _find_bone_matching(skel, ["head"])
	if head_b >= 0:
		var z_top := HitZone.new()
		z_top.id = "head"; z_top.bone_idx = head_b; z_top.local_offset = Vector3(0.0, 0.12, 0.0); z_top.radius = 0.14; z_top.reaction = "happy"
		_zones.append(z_top)
		var z_chk := HitZone.new()
		z_chk.id = "cheek"; z_chk.bone_idx = head_b; z_chk.local_offset = Vector3(0.0, 0.02, 0.08); z_chk.radius = 0.10; z_chk.reaction = "shy"
		_zones.append(z_chk)

	var chest_b: int = _find_bone_matching(skel, ["spine2", "upperchest", "spine1", "chest"])
	if chest_b >= 0:
		var z_ch := HitZone.new()
		z_ch.id = "chest"; z_ch.bone_idx = chest_b; z_ch.local_offset = Vector3(0.0, 0.05, 0.08); z_ch.radius = 0.13; z_ch.reaction = "shy"
		_zones.append(z_ch)

	var hips_b: int = _find_bone_matching(skel, ["hips", "pelvis", "spine"])
	if hips_b >= 0:
		var z_bd := HitZone.new()
		z_bd.id = "body"; z_bd.bone_idx = hips_b; z_bd.local_offset = Vector3(0.0, 0.08, 0.0); z_bd.radius = 0.18; z_bd.reaction = "happy"
		_zones.append(z_bd)

	# Auto-detect fluffy tail bones
	var n_bones: int = skel.get_bone_count()
	for bi in range(n_bones):
		var blow: String = skel.get_bone_name(bi).to_lower()
		if (blow.contains("tail") or blow.contains("weiba")) and not blow.contains("cloth") and (blow.ends_with("02") or blow.ends_with("04") or blow.ends_with("05")):
			var z_t := HitZone.new()
			z_t.id = "tail"; z_t.bone_idx = bi; z_t.radius = 0.16; z_t.reaction = "surprised"
			_zones.append(z_t)


static func _find_bone_matching(skel: Skeleton3D, patterns: Array[String]) -> int:
	var n: int = skel.get_bone_count()
	for pat in patterns:
		for bi in range(n):
			if skel.get_bone_name(bi).to_lower() == pat:
				return bi
	for pat in patterns:
		for bi in range(n):
			var low: String = skel.get_bone_name(bi).to_lower()
			if low.contains(pat) and not low.contains("cloth") and not low.contains("hair"):
				return bi
	return -1


func handle_input(event: InputEvent) -> bool:
	if _cfg == null or _camera == null:
		return false

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			if mb.pressed:
				_active_mode = "drag_window"
				drag_window_requested.emit()
			else:
				if _active_mode == "drag_window":
					_active_mode = ""
					drag_window_ended.emit()
			return true

		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_left_down = true
				_press_pos_vp = mb.position
				_press_time_msec = Time.get_ticks_msec()
				_headpat_accum = 0.0

				if mb.alt_pressed:
					_active_mode = "drag_window"
					drag_window_requested.emit()
					return true

				if _cfg.interaction_level != PetConfig.InteractionLevel.FULL:
					_active_mode = "drag_window"
					drag_window_requested.emit()
					return true

				var ray_o: Vector3 = _camera.project_ray_origin(mb.position)
				var ray_d: Vector3 = _camera.project_ray_normal(mb.position)
				var zone_id: String = _raycast_zone(ray_o, ray_d)

				# 1. Head click/drag -> headpat!
				if zone_id == "head" or zone_id == "ears":
					_active_mode = "headpat"
					return true

				# 2. Shift+drag or grabbing free cloth / tail / hair -> soft spring tether!
				if _physics != null and (mb.shift_pressed or zone_id == "" or zone_id == "tail"):
					var gres: Dictionary = _physics.begin_grab(ray_o, ray_d, 0.16)
					if bool(gres.get("hit", false)):
						_active_mode = "grab_cloth"
						var wp: Vector3 = gres["world_pos"]
						_grab_depth = maxf(0.4, (wp - ray_o).dot(ray_d))
						if String(gres.get("group", "")) == "tail":
							_trigger_zone_reaction("tail", 0.7)
						return true

				# 3. Otherwise wait briefly: quick tap -> zone reaction, drag -> carry pet window!
				_active_mode = "pending_click"
				return true
			else:
				var was_mode: String = _active_mode
				_left_down = false
				_active_mode = ""
				if was_mode == "grab_cloth" and _physics != null:
					_physics.end_grab()
				elif was_mode == "drag_window":
					drag_window_ended.emit()
				elif was_mode == "pending_click" or (was_mode == "headpat" and _headpat_accum < 28.0):
					var elapsed_ms: int = Time.get_ticks_msec() - _press_time_msec
					if elapsed_ms < 320 and mb.position.distance_to(_press_pos_vp) < 14.0:
						var ro: Vector3 = _camera.project_ray_origin(mb.position)
						var rd: Vector3 = _camera.project_ray_normal(mb.position)
						var zid: String = _raycast_zone(ro, rd)
						if zid != "":
							_trigger_zone_reaction(zid, 1.0)
				return true

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _active_mode == "pending_click" and _left_down:
			if mm.position.distance_to(_press_pos_vp) >= 8.0:
				_active_mode = "drag_window"
				drag_window_requested.emit()
				return true
		elif _active_mode == "grab_cloth" and _physics != null and _physics.is_grabbing():
			var ro_g: Vector3 = _camera.project_ray_origin(mm.position)
			var rd_g: Vector3 = _camera.project_ray_normal(mm.position)
			_physics.update_grab(ro_g + rd_g * _grab_depth)
			return true
		elif _active_mode == "headpat" and _left_down:
			_headpat_accum += mm.relative.length()
			if _headpat_accum >= 22.0:
				_headpat_accum = 0.0
				_trigger_zone_reaction("head", 0.85)
			return true
		elif not _left_down and _cfg.interaction_level == PetConfig.InteractionLevel.FULL:
			_handle_hover_brush(mm.position, mm.relative)

	return false


func _handle_hover_brush(vp_pos: Vector2, rel_px: Vector2) -> void:
	var spd_px: float = rel_px.length()
	if spd_px < 1.5:
		return
	var ro: Vector3 = _camera.project_ray_origin(vp_pos)
	var rd: Vector3 = _camera.project_ray_normal(vp_pos)

	if _physics != null:
		var right_w: Vector3 = _camera.global_transform.basis.x
		var up_w: Vector3 = _camera.global_transform.basis.y
		var vel_w: Vector3 = (right_w * rel_px.x - up_w * rel_px.y) * 0.14
		var bres: Dictionary = _physics.apply_cursor_brush(ro, rd, vel_w, 0.14)
		if bool(bres.get("hit", false)) and String(bres.get("group", "")) == "tail" and _tail_cooldown <= 0.0 and spd_px > 9.0:
			_tail_cooldown = 1.4
			_trigger_zone_reaction("tail", 0.65)
	elif _fox != null and spd_px > 10.0 and _tail_cooldown <= 0.0:
		var zid: String = _raycast_zone(ro, rd)
		if zid == "tail" or zid == "head":
			_tail_cooldown = 0.9
			_trigger_zone_reaction(zid, 0.6)


func _raycast_zone(ray_o: Vector3, ray_d: Vector3) -> String:
	var best_t: float = 1e9
	var best_id: String = ""
	if _fox != null:
		for zd in _fox.get_hit_zones():
			var p: Vector3 = zd["pos"]
			var r: float = float(zd["radius"])
			var to_p: Vector3 = p - ray_o
			var t: float = maxf(to_p.dot(ray_d), 0.0)
			var d: float = (to_p - ray_d * t).length()
			if d <= r and t < best_t:
				best_t = t
				best_id = String(zd["id"])
		return best_id

	if _skel == null:
		return ""
	var sk_xf: Transform3D = _skel.global_transform
	for hz in _zones:
		var wp: Vector3 = sk_xf * (_skel.get_bone_global_pose(hz.bone_idx) * hz.local_offset)
		var to_p: Vector3 = wp - ray_o
		var t: float = maxf(to_p.dot(ray_d), 0.0)
		var d: float = (to_p - ray_d * t).length()
		if d <= hz.radius and t < best_t:
			best_t = t
			best_id = hz.id
	return best_id


func _trigger_zone_reaction(zone_id: String, intensity: float) -> void:
	var react_name: String = "happy"
	match zone_id:
		"head", "ears":
			react_name = "happy"
			_nod_vel += 2.6 * intensity
			if _physics != null:
				_physics.apply_group_impulse("ear", Vector3(0.0, -0.85 * intensity, 0.0))
				_physics.apply_group_impulse("hair", Vector3(0.0, -0.35 * intensity, 0.15 * intensity))
		"tail":
			react_name = "surprised"
			_recoil_vel += 2.2 * intensity
			if _physics != null:
				var dir_x: float = 1.6 if (Time.get_ticks_msec() % 2 == 0) else -1.6
				_physics.apply_group_impulse("tail", Vector3(dir_x * intensity, 0.6 * intensity, -0.5 * intensity))
		"cheek":
			react_name = "shy"
			_recoil_vel -= 2.8 * intensity
		"chest":
			react_name = "shy"
			_nod_vel += 1.0 * intensity
			if _physics != null:
				_physics.apply_soft_bust_impulse(Vector3(0.0, 0.14 * intensity, -0.10 * intensity))
		_:
			react_name = "happy"
			_nod_vel += 1.2 * intensity

	if _expr != null:
		_expr.trigger_reaction(react_name, 1.8)
	if _fox != null:
		_fox.trigger_reaction(zone_id, intensity)
	zone_reacted.emit(zone_id, react_name)


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.001, 0.05)
	_tail_cooldown = maxf(0.0, _tail_cooldown - dt)

	# Damped harmonic springs for headpat nod, cheek-poke recoil, and thinking tilt
	var nod_acc: float = -48.0 * _nod_val - 9.5 * _nod_vel
	_nod_vel += nod_acc * dt
	_nod_val = clampf(_nod_val + _nod_vel * dt, -0.26, 0.28)

	var rec_acc: float = -42.0 * _recoil_val - 8.5 * _recoil_vel
	_recoil_vel += rec_acc * dt
	_recoil_val = clampf(_recoil_val + _recoil_vel * dt, -0.34, 0.34)

	_tilt_cur = lerpf(_tilt_cur, _tilt_target, clampf(dt * 6.0, 0.0, 1.0))

	# Live cursor look-at (works smoothly across the entire desktop screen!)
	var want_look: bool = (_cfg != null and _cfg.interaction_level != PetConfig.InteractionLevel.OFF)
	var tgt_look := Vector2.ZERO
	if want_look:
		var m_scr: Vector2 = Vector2(DisplayServer.mouse_get_position())
		var w_pos: Vector2 = Vector2(DisplayServer.window_get_position())
		var w_sz: Vector2 = Vector2(DisplayServer.window_get_size())
		var head_scr: Vector2 = w_pos + Vector2(w_sz.x * 0.5, w_sz.y * 0.28)
		var d_scr: Vector2 = (m_scr - head_scr) / maxf(w_sz.y * 0.85, 220.0)
		var dist_len: float = d_scr.length()
		if dist_len < 3.6:
			tgt_look = Vector2(clampf(d_scr.x, -1.0, 1.0), clampf(d_scr.y, -1.0, 1.0))
	_cur_look = _cur_look.lerp(tgt_look, clampf(dt * 7.5, 0.0, 1.0))

	if _fox != null:
		_fox.set_look_target(_cur_look)

	if _look_mod != null:
		_look_mod.enabled_look = want_look
		_look_mod.look_yaw = _cur_look.x * 0.38
		_look_mod.look_pitch = _cur_look.y * 0.22
		_look_mod.head_nod = _nod_val
		_look_mod.head_recoil_yaw = _recoil_val
		_look_mod.head_tilt_roll = _tilt_cur
