extends RefCounted

## Character-agnostic facial blendshape, auto-blink, and blush reaction controller.
## Works with any glTF/VRM character exposing morph targets and/or stylized face materials.

var _shape_map: Dictionary = {} # lower_name -> Array[Dictionary{mi, idx}]
var _face_mats: Array[ShaderMaterial] = []
var _cur_weights: Dictionary = {}

# Matched canonical morph keys (auto-discovered from any character's blendshape names)
var _blink_keys: Array[String] = []
var _happy_eye_keys: Array[String] = []
var _smile_mouth_keys: Array[String] = []
var _surprise_keys: Array[String] = []
var _pout_keys: Array[String] = []
var _shy_brow_keys: Array[String] = []

# Reaction state
var _reaction_name: String = ""
var _reaction_timer: float = 0.0
var _reaction_strength: float = 0.0
var _blush_cur: float = 0.0
var _blush_target: float = 0.0
var _agent_state: String = "idle"

# Natural auto-blink state
var _rng := RandomNumberGenerator.new()
var _blink_cooldown: float = 2.4
var _blink_phase: float = -1.0
var _double_blink_pending: bool = false


func setup(model_root: Node3D, face_mats: Array[ShaderMaterial]) -> void:
	_rng.randomize()
	_shape_map.clear()
	_cur_weights.clear()
	_face_mats = face_mats
	_blink_keys.clear()
	_happy_eye_keys.clear()
	_smile_mouth_keys.clear()
	_surprise_keys.clear()
	_pout_keys.clear()
	_shy_brow_keys.clear()

	if model_root == null:
		return
	var q: Array[Node] = [model_root]
	while not q.is_empty():
		var nd: Node = q.pop_front()
		if nd is MeshInstance3D:
			var mi := nd as MeshInstance3D
			if mi.mesh is ArrayMesh:
				var am := mi.mesh as ArrayMesh
				var bc: int = am.get_blend_shape_count()
				for bi in range(bc):
					var raw: String = am.get_blend_shape_name(bi)
					var low: String = raw.to_lower()
					if not _shape_map.has(low):
						_shape_map[low] = []
						_cur_weights[low] = 0.0
					(_shape_map[low] as Array).append({"mi": mi, "idx": bi})
		for ch in nd.get_children():
			q.append(ch)

	# Auto-classify common anime / VRM / glTF morph target naming patterns
	for k_v in _shape_map.keys():
		var k: String = String(k_v)
		if (k.contains("blink") or ((k.contains("eye") or k.contains("eyelash")) and k.contains("close"))) and not k.contains("half") and not k.contains("smile"):
			_blink_keys.append(k)
		if (k.contains("eye") and (k.contains("smile") or k.contains("happy") or k.contains("joy") or k.contains("laugh") or k.contains("squint") or k.contains("wink"))) or k == "joy" or k == "fun":
			_happy_eye_keys.append(k)
		if (k.contains("mouth") and (k.contains("smile") or k.contains("happy") or k.contains("grin"))) or k == "smile":
			_smile_mouth_keys.append(k)
		if k.contains("surprise") or k.contains("amaze") or k.contains("shock") or k == "mouth_o" or (k.contains("mouth") and k.contains("open")):
			_surprise_keys.append(k)
		if k.contains("anger") or k.contains("angry") or k.contains("pout") or k.contains("frown") or k == "mouth_sad":
			_pout_keys.append(k)
		if k.contains("brow") and (k.contains("shy") or k.contains("sad") or k.contains("worry") or k.contains("happy")):
			_shy_brow_keys.append(k)

	# Fallback exact matches for numbered eye/mouth morph conventions if generic names weren't found
	if _blink_keys.is_empty():
		for k_v in _shape_map.keys():
			var k: String = String(k_v)
			if k.contains("eye_bi") or k.contains("eyelid") or k == "close":
				_blink_keys.append(k)


func set_agent_state(state_name: String) -> void:
	_agent_state = state_name
	match state_name:
		"done":
			trigger_reaction("happy", 2.4)
		"needs_permission":
			trigger_reaction("surprised", 1.8)
		"error":
			trigger_reaction("pout", 2.2)


func trigger_reaction(name: String, duration_sec: float = 1.6) -> void:
	_reaction_name = name
	_reaction_timer = maxf(_reaction_timer, duration_sec)


func get_shape_count() -> int:
	return _shape_map.size()


func update(delta: float) -> void:
	var dt: float = clampf(delta, 0.001, 0.05)

	if _reaction_timer > 0.0:
		_reaction_timer = maxf(0.0, _reaction_timer - dt)
		_reaction_strength = lerpf(_reaction_strength, 1.0, clampf(dt * 10.0, 0.0, 1.0))
	else:
		_reaction_strength = lerpf(_reaction_strength, 0.0, clampf(dt * 5.0, 0.0, 1.0))
		if _reaction_strength < 0.01:
			_reaction_name = ""

	# Blush target driven by friendly/shy reactions
	_blush_target = 0.0
	if _reaction_name == "happy" or _reaction_name == "shy":
		_blush_target = 0.85 * _reaction_strength
	elif _reaction_name == "surprised" or _reaction_name == "pout":
		_blush_target = 0.45 * _reaction_strength
	_blush_cur = lerpf(_blush_cur, _blush_target, clampf(dt * 7.0, 0.0, 1.0))
	for fm in _face_mats:
		if fm != null:
			fm.set_shader_parameter("blush_strength", _blush_cur)

	if _shape_map.is_empty():
		return

	# Auto-blink timer
	var suppress_blink: bool = (_reaction_name == "happy" and _reaction_strength > 0.5 and not _happy_eye_keys.is_empty())
	var blink_w: float = 0.0
	if not suppress_blink:
		if _blink_phase < 0.0:
			_blink_cooldown -= dt
			if _blink_cooldown <= 0.0:
				_blink_phase = 0.0
				_double_blink_pending = (_rng.randf() < 0.22)
		if _blink_phase >= 0.0:
			_blink_phase += dt
			if _blink_phase < 0.065:
				blink_w = _blink_phase / 0.065
			elif _blink_phase < 0.105:
				blink_w = 1.0
			elif _blink_phase < 0.22:
				blink_w = 1.0 - (_blink_phase - 0.105) / 0.115
			else:
				_blink_phase = -1.0
				if _double_blink_pending:
					_double_blink_pending = false
					_blink_cooldown = 0.14
				else:
					_blink_cooldown = _rng.randf_range(2.6, 5.2)

	var targets: Dictionary = {}
	for k in _blink_keys:
		targets[k] = blink_w

	if _reaction_strength > 0.01:
		match _reaction_name:
			"happy":
				for k in _happy_eye_keys:
					targets[k] = maxf(float(targets.get(k, 0.0)), 0.85 * _reaction_strength)
				if _happy_eye_keys.is_empty():
					for k in _blink_keys:
						targets[k] = maxf(float(targets.get(k, 0.0)), 0.65 * _reaction_strength)
				for k in _smile_mouth_keys:
					targets[k] = maxf(float(targets.get(k, 0.0)), 0.72 * _reaction_strength)
			"shy":
				for k in _shy_brow_keys:
					targets[k] = maxf(float(targets.get(k, 0.0)), 0.70 * _reaction_strength)
				for k in _smile_mouth_keys:
					targets[k] = maxf(float(targets.get(k, 0.0)), 0.40 * _reaction_strength)
			"surprised":
				for k in _surprise_keys:
					targets[k] = maxf(float(targets.get(k, 0.0)), 0.65 * _reaction_strength)
			"pout":
				for k in _pout_keys:
					targets[k] = maxf(float(targets.get(k, 0.0)), 0.75 * _reaction_strength)

	# Smoothly apply weights to all bound morphs
	var blend_r: float = clampf(dt * 14.0, 0.0, 1.0)
	for k_v in _cur_weights.keys():
		var k: String = String(k_v)
		var tgt: float = float(targets.get(k, 0.0))
		var cur: float = lerpf(float(_cur_weights[k]), tgt, blend_r)
		if absf(cur - float(_cur_weights[k])) > 0.0005 or absf(cur - tgt) > 0.0005:
			_cur_weights[k] = cur
			var bindings: Array = _shape_map[k]
			for b in bindings:
				var mi: MeshInstance3D = b["mi"]
				if is_instance_valid(mi):
					mi.set_blend_shape_value(int(b["idx"]), cur)
