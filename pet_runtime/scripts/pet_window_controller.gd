extends Node

const PetConfig = preload("res://scripts/pet_config.gd")

## Manages the floating desktop pet window:
## - Borderless, always-on-top, per-pixel transparent placement
## - Zero-GPU-stall 2D silhouette mouse passthrough (projected skeleton/AABB hull @ 15 Hz)
## - Smooth window drag-to-carry with world-space drag velocity for cloth/hair inertia
## - Adaptive idle FPS throttling & minimized/occluded sleep

signal activity_detected
signal drag_velocity_changed(vel_world: Vector3)

var _cfg: PetConfig
var _window: Window
var _camera: Camera3D
var _target_root: Node3D
var _target_skel: Skeleton3D

var _dragging: bool = false
var _drag_offset: Vector2i = Vector2i.ZERO
var _prev_win_pos: Vector2i = Vector2i.ZERO
var _smooth_drag_vel: Vector3 = Vector3.ZERO

var _last_activity_msec: int = 0
var _is_idle_throttled: bool = false
var _menu_open: bool = false
var _passthrough_timer: float = 0.0
var _last_cursor_screen: Vector2i = Vector2i.ZERO


func setup(cfg: PetConfig, window: Window, camera: Camera3D) -> void:
	_cfg = cfg
	_window = window
	_camera = camera
	_last_activity_msec = Time.get_ticks_msec()
	_last_cursor_screen = DisplayServer.mouse_get_position()
	apply_window_settings()


func set_target(model_root: Node3D, skel: Skeleton3D) -> void:
	_target_root = model_root
	_target_skel = skel
	_passthrough_timer = 1.0 # refresh immediately


func set_menu_open(open: bool) -> void:
	_menu_open = open
	if open:
		_clear_passthrough()
	else:
		_passthrough_timer = 1.0


func apply_window_settings() -> void:
	if _window == null or _cfg == null:
		return
	_window.transparent_bg = true
	_window.transparent = true
	_window.borderless = _cfg.frameless
	_window.always_on_top = _cfg.always_on_top
	_window.msaa_3d = _cfg.msaa_3d
	_window.scaling_3d_scale = _cfg.render_scale

	if not _cfg.capture_mode:
		DisplayServer.window_set_size(_cfg.window_size)
		var screen_idx: int = DisplayServer.window_get_current_screen()
		var usable: Rect2i = DisplayServer.screen_get_usable_rect(screen_idx)
		var pos := Vector2i(
			usable.position.x + usable.size.x - _cfg.window_size.x - 20,
			usable.position.y + usable.size.y - _cfg.window_size.y - 12
		)
		DisplayServer.window_set_position(pos)
		_prev_win_pos = pos
	else:
		_prev_win_pos = DisplayServer.window_get_position()

	Engine.max_fps = _cfg.active_fps
	_is_idle_throttled = false
	if not _cfg.click_through_empty:
		_clear_passthrough()


func apply_performance_settings() -> void:
	if _window == null or _cfg == null:
		return
	_window.msaa_3d = _cfg.msaa_3d
	_window.scaling_3d_scale = _cfg.render_scale
	Engine.max_fps = _cfg.idle_fps if _is_idle_throttled else _cfg.active_fps


func notify_activity() -> void:
	_last_activity_msec = Time.get_ticks_msec()
	if _is_idle_throttled:
		_is_idle_throttled = false
		if _cfg != null:
			Engine.max_fps = _cfg.active_fps
	activity_detected.emit()


func begin_drag() -> void:
	if _cfg != null and _cfg.capture_mode:
		return
	_dragging = true
	var mouse_scr: Vector2i = DisplayServer.mouse_get_position()
	var win_pos: Vector2i = DisplayServer.window_get_position()
	_drag_offset = mouse_scr - win_pos
	_prev_win_pos = win_pos
	_clear_passthrough()
	notify_activity()


func end_drag() -> void:
	if not _dragging:
		return
	_dragging = false
	_passthrough_timer = 1.0


func is_dragging() -> bool:
	return _dragging


func _process(delta: float) -> void:
	if _cfg == null or _window == null:
		return

	# 1. Minimized / hidden sleep -> ~0% CPU & GPU
	var mode: int = DisplayServer.window_get_mode()
	if mode == DisplayServer.WINDOW_MODE_MINIMIZED:
		if Engine.max_fps != 4:
			Engine.max_fps = 4
		return

	# 2. Drag-to-carry window & compute world-space inertia velocity for cloth/hair
	var cur_mouse_scr: Vector2i = DisplayServer.mouse_get_position()
	if cur_mouse_scr != _last_cursor_screen:
		_last_cursor_screen = cur_mouse_scr
		var win_rect := Rect2i(DisplayServer.window_get_position(), DisplayServer.window_get_size())
		if win_rect.has_point(cur_mouse_scr):
			notify_activity()

	if _dragging:
		var target_pos: Vector2i = cur_mouse_scr - _drag_offset
		DisplayServer.window_set_position(target_pos)
		var dpx: Vector2i = target_pos - _prev_win_pos
		_prev_win_pos = target_pos
		var safe_dt: float = maxf(delta, 0.004)
		# Map screen-pixel velocity (px/s) to natural meters/sec inertia in character world space
		var inst_vel := Vector3(
			clampf(float(dpx.x) / safe_dt * 0.0045, -6.5, 6.5),
			clampf(-float(dpx.y) / safe_dt * 0.0045, -6.5, 6.5),
			0.0
		)
		_smooth_drag_vel = _smooth_drag_vel.lerp(inst_vel, clampf(delta * 18.0, 0.0, 1.0))
		drag_velocity_changed.emit(_smooth_drag_vel)
	elif _smooth_drag_vel.length_squared() > 1e-4:
		_smooth_drag_vel = _smooth_drag_vel.lerp(Vector3.ZERO, clampf(delta * 12.0, 0.0, 1.0))
		if _smooth_drag_vel.length_squared() <= 1e-4:
			_smooth_drag_vel = Vector3.ZERO
		drag_velocity_changed.emit(_smooth_drag_vel)

	# 3. Idle FPS throttle (smoothly drop 60 -> 30/20 FPS when untouched)
	if not _cfg.capture_mode and _cfg.idle_fps < _cfg.active_fps:
		var idle_sec: float = float(Time.get_ticks_msec() - _last_activity_msec) * 0.001
		if not _is_idle_throttled and idle_sec >= _cfg.idle_after_sec:
			_is_idle_throttled = true
			Engine.max_fps = _cfg.idle_fps
		elif not _is_idle_throttled and Engine.max_fps != _cfg.active_fps:
			Engine.max_fps = _cfg.active_fps

	# 4. Zero-stall 2D silhouette click-through mask updated @ ~15 Hz
	if _cfg.click_through_empty and not _dragging and not _menu_open and not _cfg.capture_mode:
		_passthrough_timer += delta
		if _passthrough_timer >= 0.066:
			_passthrough_timer = 0.0
			_update_passthrough_hull()


func _clear_passthrough() -> void:
	DisplayServer.window_set_mouse_passthrough(PackedVector2Array())


func _update_passthrough_hull() -> void:
	if _camera == null or _target_root == null:
		return
	var vp_size: Vector2 = _window.get_visible_rect().size
	if vp_size.x < 10.0 or vp_size.y < 10.0:
		return

	var pts_2d: PackedVector2Array = PackedVector2Array()
	var pad: float = 20.0

	if _target_skel != null and _target_skel.get_bone_count() > 0:
		var sk_xf: Transform3D = _target_skel.global_transform
		var n_bones: int = _target_skel.get_bone_count()
		var step: int = maxi(1, n_bones / 48)
		for bi in range(0, n_bones, step):
			var wp: Vector3 = sk_xf * _target_skel.get_bone_global_pose(bi).origin
			if not _camera.is_position_behind(wp):
				var sp: Vector2 = _camera.unproject_position(wp)
				pts_2d.append(sp + Vector2(-pad, -pad))
				pts_2d.append(sp + Vector2(pad, -pad))
				pts_2d.append(sp + Vector2(pad, pad))
				pts_2d.append(sp + Vector2(-pad, pad))
	else:
		var aabb: AABB = _compute_world_aabb(_target_root)
		if aabb.size.length_squared() > 1e-5:
			for ci in range(8):
				var corner: Vector3 = aabb.get_endpoint(ci)
				if not _camera.is_position_behind(corner):
					var sp: Vector2 = _camera.unproject_position(corner)
					pts_2d.append(sp + Vector2(-pad, -pad))
					pts_2d.append(sp + Vector2(pad, pad))

	if pts_2d.size() < 3:
		_clear_passthrough()
		return

	var hull: PackedVector2Array = Geometry2D.convex_hull(pts_2d)
	if hull.size() < 3:
		_clear_passthrough()
		return
	for i in range(hull.size()):
		hull[i] = Vector2(clampf(hull[i].x, 0.0, vp_size.x), clampf(hull[i].y, 0.0, vp_size.y))
	DisplayServer.window_set_mouse_passthrough(hull)


static func _compute_world_aabb(root_node: Node3D) -> AABB:
	var has_any: bool = false
	var acc := AABB()
	var q: Array[Node] = [root_node]
	while not q.is_empty():
		var nd: Node = q.pop_front()
		if nd is MeshInstance3D:
			var mi := nd as MeshInstance3D
			if mi.visible and mi.mesh != null:
				var local_aabb: AABB = mi.mesh.get_aabb()
				var xf: Transform3D = mi.global_transform
				for i in range(8):
					var wp: Vector3 = xf * local_aabb.get_endpoint(i)
					if not has_any:
						acc = AABB(wp, Vector3.ZERO)
						has_any = true
					else:
						acc = acc.expand(wp)
		for ch in nd.get_children():
			q.append(ch)
	return acc
