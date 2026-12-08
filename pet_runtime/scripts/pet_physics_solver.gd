extends SkeletonModifier3D

## High-performance typed BoneCloth / SpringBone XPBD solver for Polyglot Pet Runtime.
## Features statically typed structs, zero per-tick allocations, AABB & centerline-first
## collision culling, adaptive sub-iterations, universal quality_level (Off / Lite / Full),
## and live cursor brush + soft spring grab APIs for interactive cloth, hair, and tail touch.

const SUB_ITERATIONS_ACTIVE: int = 4
const SUB_ITERATIONS_IDLE: int = 2
const FIXED_DT: float = 1.0 / 60.0
const TELEPORT_DIST: float = 0.55
const TELEPORT_ANGLE_RAD: float = 1.65 # ~95 deg
const RAD_26: float = 0.4537856055
const RAD_34: float = 0.5934119457
const RAD_38: float = 0.6632251158
const RAD_64: float = 1.1170107213
const RAD_98: float = 1.7104226670
const RAD_108: float = 1.8849555922
const RAD_720: float = 12.5663706144

const GRP_CLOTH: int = 0
const GRP_SKIRT: int = 1
const GRP_HAIR: int = 2
const GRP_TAIL: int = 3
const GRP_EAR: int = 4
const GRP_TASSEL: int = 5
const GRP_RIBBON: int = 6

var simulation_enabled: bool = true
var quality_level: int = 2 # 0 = Off, 1 = Lite (30Hz / 2 iters), 2 = Full (60Hz / adaptive 2-4 iters)
var external_wind: Vector3 = Vector3.ZERO
var gravity_scale: float = 1.0
var inertia_scale: float = 1.0

# Interactive cursor grab state (soft spring tether enforced BEFORE colliders/length constraints)
var _grab_ci: int = -1
var _grab_k: int = -1
var _grab_target_sk: Vector3 = Vector3.ZERO
var _grab_strength: float = 0.42


class ClothCollider extends RefCounted:
	var id: String = ""
	var name: String = ""
	var bone_idx: int = -1
	var is_capsule: bool = true
	var is_leg: bool = false
	var is_torso: bool = false
	var p0_local: Vector3 = Vector3.ZERO
	var p1_local: Vector3 = Vector3.ZERO
	var sr: float = 0.06
	var er: float = 0.06
	var p0_sk: Vector3 = Vector3.ZERO
	var p1_sk: Vector3 = Vector3.ZERO
	var ab_sk: Vector3 = Vector3.ZERO
	var ab_len2: float = 0.0
	var inv_ab_len2: float = 0.0
	var ab_dir: Vector3 = Vector3.DOWN
	var mid_sk: Vector3 = Vector3.ZERO
	var bound_r: float = 0.06
	var dr: float = 0.0
	var max_r: float = 0.06
	var min_sk: Vector3 = Vector3.ZERO
	var max_sk: Vector3 = Vector3.ZERO


class TailCapsule extends RefCounted:
	var b0: int = -1
	var b1: int = -1
	var sim_ci0: int = -1
	var sim_k0: int = -1
	var sim_ci1: int = -1
	var sim_k1: int = -1
	var is_tip_ext: bool = false
	var tip_ext_len: float = 0.055
	var sr: float = 0.10
	var er: float = 0.10
	var dr: float = 0.0
	var max_r: float = 0.10
	var anim_p0_sk: Vector3 = Vector3.ZERO
	var anim_p1_sk: Vector3 = Vector3.ZERO
	var p0_sk: Vector3 = Vector3.ZERO
	var p1_sk: Vector3 = Vector3.ZERO
	var ab_sk: Vector3 = Vector3.ZERO
	var ab_len2: float = 0.0
	var inv_ab_len2: float = 0.0
	var mid_sk: Vector3 = Vector3.ZERO
	var bound_r: float = 0.15
	var min_sk: Vector3 = Vector3.ZERO
	var max_sk: Vector3 = Vector3.ZERO


class AnchorBlendEntry extends RefCounted:
	var bone_idx: int = -1
	var w: float = 0.0
	var local_rest: Array[Transform3D] = []


class ClothChain extends RefCounted:
	var bone_indices: PackedInt32Array = PackedInt32Array()
	var root_name: String = ""
	var n_bones: int = 0
	var n_pts: int = 0
	var n_segs: int = 0
	var extend_end: bool = false
	var end_length: float = 0.06
	var end_local_dir: Vector3 = Vector3(1.0, 0.0, 0.0)
	var bone_lengths: PackedFloat32Array = PackedFloat32Array()
	var total_len: float = 0.0
	var rest_positions: Array[Vector3] = []
	var backstop_ref_bones: PackedInt32Array = PackedInt32Array()
	var backstop_local_norms: Array[Vector3] = []
	var collider_indices: PackedInt32Array = PackedInt32Array()
	var col_pen_biases: Array[PackedFloat32Array] = []
	var col_mid_biases: Array[PackedFloat32Array] = []
	var has_leg_col: bool = false
	var decouple_hips_idx: int = -1
	var hips_local_rest: Array[Transform3D] = []
	var hips_lat_local: Vector3 = Vector3(1.0, 0.0, 0.0)
	var hips_lat_sk: Vector3 = Vector3(1.0, 0.0, 0.0)
	var dec_bone_local_offsets: Array[Basis] = []
	var is_front_tabard: bool = false
	var rib_ref_idx: int = -1
	var rib_lat_local: Vector3 = Vector3(1.0, 0.0, 0.0)
	var rib_fwd_local: Vector3 = Vector3(0.0, 0.0, 1.0)
	var rib_lat_sk: Vector3 = Vector3(1.0, 0.0, 0.0)
	var rib_fwd_sk: Vector3 = Vector3(0.0, 0.0, 1.0)
	var rib_bone_local_offsets: Array[Basis] = []
	var anchor_blend: Array[AnchorBlendEntry] = []
	var group: String = "cloth"
	var group_id: int = GRP_CLOTH
	var node_name: String = ""
	var is_cloak: bool = false
	var is_mid_cloak: bool = false
	var is_wing_c: bool = false
	var cloak_side: int = 0
	var cloak_panel: String = ""
	var cloak_layer: int = 1
	var cloak_decouple_mode: int = 0
	var cloak_root_local_origin: Vector3 = Vector3.ZERO
	var cloak_par_local_rest: Array[Transform3D] = []
	var cloak_ref_out_loc: Vector3 = Vector3(0.0, 0.82, -0.57)
	var cloak_bone_local_offsets: Array[Basis] = []
	var cloak_lat_offs: PackedFloat32Array = PackedFloat32Array()
	var cloak_edge_scales: PackedFloat32Array = PackedFloat32Array()
	var cloak_pad_r: float = 0.030
	var cloak_max_lat: float = 0.0
	var parent_bone_idx: int = -1
	var parent_is_cloak: bool = false
	var parent_origin_sk: Vector3 = Vector3.ZERO
	# Mutable per-frame working arrays (typed Array[Vector3] = pass-by-reference, zero COW copies!)
	var pos: Array[Vector3] = []
	var sim_pos: Array[Vector3] = []
	var prev_sim_pos: Array[Vector3] = []
	var vel: Array[Vector3] = []
	var anim_pos: Array[Vector3] = []
	var anim_dirs: Array[Vector3] = []
	var anim_poses: Array[Transform3D] = []
	var out_norm: Array[Vector3] = []
	var raw_out_norm: Array[Vector3] = []
	var prev_local: Array[Vector3] = []
	var cflags: PackedByteArray = PackedByteArray()
	var cpush: Array[Vector3] = []
	var prev_root: Vector3 = Vector3.ZERO
	var aabb_min: Vector3 = Vector3.ZERO
	var aabb_max: Vector3 = Vector3.ZERO
	var max_rel_c_rad: float = 0.6981317
	var lat_zero_idx: int = 0
	# Tuned simulation parameters
	var raw_stiffness: float = 0.20
	var stiffness_tip_ratio: float = 0.30
	var min_restore: float = 0.04
	var vel_atten: float = 0.80
	var raw_damping: float = 0.06
	var damp_factor: float = 0.916
	var raw_gravity: float = 4.5
	var gravity_falloff: float = 0.85
	var radius: float = 0.020
	var is_front_hair: bool = false
	var is_long_hair: bool = false
	var hair_hangs_down: bool = false
	var is_lower_cloth: bool = false
	var do_mid_col: bool = false
	var wind: float = 0.25
	var wind_scale: float = 0.08
	var steady_drag: float = 0.28
	var use_backstop: bool = false
	var backstop_margin: float = 0.014
	var use_max_distance: bool = true
	var max_distance: float = 0.28
	var max_distance_sq: float = 0.0784
	var use_angle_limit: bool = true
	var limit_angle_rad: float = 0.8378
	var limit_angle_root_ratio: float = 0.28
	var world_inertia: float = 1.0
	var depth_inertia: float = 0.50
	var inertia_smoothing: float = 0.40
	var move_speed_limit: float = 5.0
	var rot_speed_limit_rad: float = 12.566
	var particle_speed_limit: float = 4.0
	var friction: float = 0.08


class SkirtLink extends RefCounted:
	var a: int = 0
	var b: int = 0
	var ka: int = 1
	var kb: int = 1
	var rest_dist: float = 0.10
	var is_dec_pair: bool = false
	var leg_cols: PackedInt32Array = PackedInt32Array()
	var edge_pads: PackedFloat32Array = PackedFloat32Array()


class WingLink extends RefCounted:
	var a: int = 0
	var b: int = 0
	var ka: int = 1
	var kb: int = 1
	var rest_dist: float = 0.10
	var min_d: float = 0.09
	var max_d: float = 0.11


class CloakPanelPair extends RefCounted:
	var a: int = 0
	var b: int = 0
	var min_r: float = 0.072
	var min_r2: float = 0.005184
	var is_mid_rear: bool = false
	var is_rear_rear: bool = false
	var is_wing_outer: bool = false
	var outer_layer: int = 2
	var inner_layer: int = 1
	var start_ka_wo: int = 1
	var start_sb: int = 0
	var seg_lo_mr: int = 0
	var best_lift_e: PackedFloat32Array = PackedFloat32Array()


class SelfColPair extends RefCounted:
	var a: int = 0
	var b: int = 0
	var min_r: float = 0.024
	var min_r2: float = 0.000576


class SoftBust extends RefCounted:
	var bone_idx: int = -1
	var parent_idx: int = -1
	var rest_local: Transform3D = Transform3D.IDENTITY
	var apex_in_parent: Vector3 = Vector3.ZERO
	var rest_grav_local: Vector3 = Vector3.DOWN
	var parent_gp: Transform3D = Transform3D.IDENTITY
	var apex_sk: Vector3 = Vector3.ZERO
	var b_world_basis: Basis = Basis.IDENTITY
	var prev_world: Vector3 = Vector3.ZERO
	var smooth_vel_w: Vector3 = Vector3.ZERO
	var smooth_acc_w: Vector3 = Vector3.ZERO
	var disp: Vector3 = Vector3.ZERO
	var prev_disp: Vector3 = Vector3.ZERO
	var vel: Vector3 = Vector3.ZERO


class WristRing extends RefCounted:
	var bone_idx: int = -1
	var parent_idx: int = -1
	var name: String = ""
	var rest_local: Transform3D = Transform3D.IDENTITY
	var ring_basis_loc: Basis = Basis.IDENTITY
	var ring_basis_loc_inv: Basis = Basis.IDENTITY
	var com_ring: Vector3 = Vector3.ZERO
	var slide_min: float = -0.011
	var slide_max: float = 0.0012
	var rx_max: float = 0.0010
	var ry_max: float = 0.0016
	var max_tilt_x: float = 0.1309
	var max_tilt_y: float = 0.1047
	var max_twist_z: float = 0.2443
	var off: Vector3 = Vector3.ZERO
	var prev_off: Vector3 = Vector3.ZERO
	var vel_off: Vector3 = Vector3.ZERO
	var rot: Vector3 = Vector3.ZERO
	var prev_rot: Vector3 = Vector3.ZERO
	var vel_rot: Vector3 = Vector3.ZERO
	var prev_wrist_w: Vector3 = Vector3.ZERO
	var smooth_vel_w: Vector3 = Vector3.ZERO
	var smooth_acc_w: Vector3 = Vector3.ZERO
	var anim_gp: Transform3D = Transform3D.IDENTITY
	var parent_gp: Transform3D = Transform3D.IDENTITY


class CloakShoulderGuard extends RefCounted:
	var bone_idx: int = -1
	var parent_idx: int = -1
	var child_idx: int = -1
	var pair_idx: int = -1 # sibling A01 <-> B01 on same arm (-1 if none)
	var descendants: PackedInt32Array = PackedInt32Array()
	var desc_parents: PackedInt32Array = PackedInt32Array()
	var desc_rest_pos: Array[Vector3] = []
	var rest_local_pos: Vector3 = Vector3.ZERO
	var child_rest_pos: Vector3 = Vector3.ZERO
	var rest_do_s: float = 0.011
	var spine1_idx: int = -1
	var shoulder_idx: int = -1
	var arm_idx: int = -1
	var forearm_idx: int = -1
	var is_a01: bool = false
	var s_up_loc: Vector3 = Vector3.UP
	var s_fwd_loc: Vector3 = Vector3.BACK
	var s_out_loc: Vector3 = Vector3.RIGHT
	var smooth_off_s1: Vector3 = Vector3.ZERO
	var smooth_dq_s1: Quaternion = Quaternion.IDENTITY
	# Pre-allocated scratch per guard
	var cand_off_s1: Vector3 = Vector3.ZERO
	var cand_dq_s1: Quaternion = Quaternion.IDENTITY
	var cand_cur_gp: Transform3D = Transform3D.IDENTITY
	var cand_s1_b: Basis = Basis.IDENTITY
	var cand_s1_q: Quaternion = Quaternion.IDENTITY


class CloakUpperGuard extends RefCounted:
	var parent_idx: int = -1
	var guard_bones: PackedInt32Array = PackedInt32Array()
	var guard_rest_pos: Array[Vector3] = []
	var descendants: PackedInt32Array = PackedInt32Array()
	var desc_parents: PackedInt32Array = PackedInt32Array()
	var desc_rest_pos: Array[Vector3] = []
	var is_mid: bool = false
	var side: int = 0
	var smooth_angs: PackedFloat32Array = PackedFloat32Array()


var _colliders: Array[ClothCollider] = []
var _leg_collider_indices: PackedInt32Array = PackedInt32Array()
var _collider_id_to_idx: Dictionary = {}
var _chains: Array[ClothChain] = []
var _cloak_chain_indices: PackedInt32Array = PackedInt32Array()
var _skirt_chain_indices: PackedInt32Array = PackedInt32Array()
var _skirt_links: Array[SkirtLink] = []
var _self_col_pairs: Array[SelfColPair] = []
var _tail_capsules: Array[TailCapsule] = []
var _cloak_wing_links: Array[WingLink] = []
var _cloak_panel_pairs: Array[CloakPanelPair] = []
var _cloak_upper_guards: Array[CloakUpperGuard] = []
var _wrist_rings: Array[WristRing] = []
var _soft_busts: Array[SoftBust] = []
var _cloak_shoulder_guards: Array[CloakShoulderGuard] = []

# Pre-allocated zero-GC solver scratch buffers
var _active_col_slots: PackedInt32Array = PackedInt32Array()
var _act_cols: Array[ClothCollider] = []
var _act_pb: Array[PackedFloat32Array] = []
var _act_mb: Array[PackedFloat32Array] = []
var _dirty_marks: PackedInt32Array = PackedInt32Array()
var _dirty_list: PackedInt32Array = PackedInt32Array()
var _dirty_stamp: int = 0
var _tail_bound_center: Vector3 = Vector3.ZERO
var _tail_bound_radius: float = 0.0
var _tail_aabb_min: Vector3 = Vector3.ZERO
var _tail_aabb_max: Vector3 = Vector3.ZERO
var _mr_ea0: Array[Vector3] = []
var _mr_ev: Array[Vector3] = []
var _mr_ev_sag: Array[Vector3] = []
var _mr_inv_ev2: PackedFloat32Array = PackedFloat32Array()

var _spine1_bone_idx: int = -1
var _spine1_up_loc: Vector3 = Vector3(0.0, 1.0, 0.0)
var _spine1_back_loc: Vector3 = Vector3(0.0, 0.0, -1.0)
var _spine1_left_loc: Vector3 = Vector3(1.0, 0.0, 0.0)
var _spine1_origin_sk: Vector3 = Vector3.ZERO
var _spine1_up_sk: Vector3 = Vector3(0.0, 1.0, 0.0)
var _spine1_back_sk: Vector3 = Vector3(0.0, 0.0, -1.0)
var _spine1_back_horiz_sk: Vector3 = Vector3(0.0, 0.0, -1.0)
var _spine1_left_sk: Vector3 = Vector3(1.0, 0.0, 0.0)
var _spine1_basis_sk: Basis = Basis.IDENTITY
var _prev_spine1_q_sk: Quaternion = Quaternion.IDENTITY
var _prev_spine1_origin_sk: Vector3 = Vector3.ZERO
var _spine1_omega_sk: Vector3 = Vector3.ZERO
var _spine1_vel_sk: Vector3 = Vector3.ZERO

var _initialized: bool = false
var _accum: float = 0.0
var _sim_elapsed_dt: float = 0.0
var _sim_time: float = 0.0
var _prev_skel_xform: Transform3D = Transform3D.IDENTITY
var _smooth_vel_w: Vector3 = Vector3.ZERO
var _smooth_acc_w: Vector3 = Vector3.ZERO
var _smooth_dq_sk: Quaternion = Quaternion.IDENTITY
var _centerline_bones: PackedInt32Array = PackedInt32Array()


static func _group_to_id(grp: String) -> int:
	match grp:
		"skirt":
			return GRP_SKIRT
		"hair":
			return GRP_HAIR
		"tail":
			return GRP_TAIL
		"ear":
			return GRP_EAR
		"tassel":
			return GRP_TASSEL
		"ribbon":
			return GRP_RIBBON
		_:
			return GRP_CLOTH


func configure_from_physics_dict(skel: Skeleton3D, phys_entry: Dictionary) -> Dictionary:
	_colliders.clear()
	_leg_collider_indices = PackedInt32Array()
	_collider_id_to_idx.clear()
	_chains.clear()
	_cloak_chain_indices = PackedInt32Array()
	_skirt_chain_indices = PackedInt32Array()
	_skirt_links.clear()
	_self_col_pairs.clear()
	_tail_capsules.clear()
	_cloak_wing_links.clear()
	_cloak_panel_pairs.clear()
	_cloak_upper_guards.clear()
	_wrist_rings.clear()
	_soft_busts.clear()
	_cloak_shoulder_guards.clear()
	_centerline_bones = PackedInt32Array()
	_spine1_bone_idx = -1
	_initialized = false

	if skel == null:
		return {"chains": 0, "colliders": 0}

	for cname in ["Hips", "LowerBack", "Spine", "Spine1", "Spine2", "Neck", "Head"]:
		var bi: int = skel.find_bone(cname)
		if bi >= 0:
			_centerline_bones.append(bi)

	_spine1_bone_idx = skel.find_bone("Spine1")
	if _spine1_bone_idx < 0:
		_spine1_bone_idx = skel.find_bone("Spine")
	if _spine1_bone_idx < 0:
		_spine1_bone_idx = skel.find_bone("Hips")
	if _spine1_bone_idx >= 0:
		var s1_inv_b: Basis = skel.get_bone_global_rest(_spine1_bone_idx).basis.inverse()
		_spine1_up_loc = (s1_inv_b * Vector3(0.0, 1.0, 0.0)).normalized()
		_spine1_back_loc = (s1_inv_b * Vector3(0.0, 0.0, -1.0)).normalized()
		_spine1_left_loc = (s1_inv_b * Vector3(1.0, 0.0, 0.0)).normalized()

	# 1. Register exact tapered capsules & spheres
	var cols_raw: Array = phys_entry.get("colliders", [])
	for cd_v in cols_raw:
		if not (cd_v is Dictionary):
			continue
		var cd: Dictionary = cd_v
		var bname: String = String(cd.get("bone", ""))
		var bidx: int = skel.find_bone(bname)
		if bidx == -1:
			continue
		var cid: String = String(cd.get("id", ""))
		var ctype: String = String(cd.get("type", "capsule"))
		var p0_a: Array = cd.get("p0", cd.get("pos", [0.0, 0.0, 0.0]))
		var p1_a: Array = cd.get("p1", cd.get("pos", [0.0, 0.0, 0.0]))
		var sr: float = float(cd.get("start_radius", cd.get("radius", 0.06)))
		var er: float = float(cd.get("end_radius", cd.get("radius", 0.06)))

		var idx: int = _colliders.size()
		var bname_low: String = bname.to_lower()
		var is_leg: bool = bname_low.contains("upleg") or bname_low.contains("thigh") or bname_low.contains("leg")
		var is_torso: bool = bname_low.contains("spine") or bname_low.contains("lowerback") or bname_low.contains("chest") or bname_low == "hips"
		var col := ClothCollider.new()
		col.id = cid
		col.name = String(cd.get("name", ctype))
		col.bone_idx = bidx
		col.is_capsule = (ctype == "capsule")
		col.is_leg = is_leg
		col.is_torso = is_torso
		col.p0_local = Vector3(float(p0_a[0]), float(p0_a[1]), float(p0_a[2]))
		col.p1_local = Vector3(float(p1_a[0]), float(p1_a[1]), float(p1_a[2]))
		col.sr = sr
		col.er = er
		_colliders.append(col)
		if is_leg:
			_leg_collider_indices.append(idx)
		if cid != "":
			_collider_id_to_idx[cid] = idx

	# Synthesize fallback thigh capsules if a hero has no leg colliders registered in JSON
	if _leg_collider_indices.is_empty():
		for side_pair in [["LeftUpLegAdjust", "LeftUpLeg", "LeftLeg"], ["RightUpLegAdjust", "RightUpLeg", "RightLeg"]]:
			var up_i: int = skel.find_bone(String(side_pair[0]))
			if up_i == -1:
				up_i = skel.find_bone(String(side_pair[1]))
			var knee_i: int = skel.find_bone(String(side_pair[2]))
			if up_i >= 0 and knee_i >= 0:
				var up_r: Transform3D = skel.get_bone_global_rest(up_i)
				var kn_r: Transform3D = skel.get_bone_global_rest(knee_i)
				var p1_loc: Vector3 = up_r.affine_inverse() * kn_r.origin
				var fidx: int = _colliders.size()
				var fcol := ClothCollider.new()
				fcol.id = "fallback_%s" % String(side_pair[1])
				fcol.name = "FallbackThigh_%s" % String(side_pair[1])
				fcol.bone_idx = up_i
				fcol.is_capsule = true
				fcol.is_leg = true
				fcol.p0_local = Vector3.ZERO
				fcol.p1_local = p1_loc * 0.92
				fcol.sr = 0.074
				fcol.er = 0.064
				_colliders.append(fcol)
				_leg_collider_indices.append(fidx)

	# 2. Register all BoneCloth & non-breast BoneSpring chains
	var chains_raw: Array = phys_entry.get("chains", [])
	for ch_v in chains_raw:
		if not (ch_v is Dictionary):
			continue
		var ch_d: Dictionary = ch_v
		var grp: String = String(ch_d.get("group", "cloth"))
		var grp_id: int = _group_to_id(grp)
		var rb_name: String = String(ch_d.get("root", ""))
		var eb_name: String = String(ch_d.get("end", ""))
		var ext_end: bool = bool(ch_d.get("extend_end", false))

		var low_rb_chk: String = rb_name.to_lower()
		if grp == "chest" or low_rb_chk.contains("breast") or eb_name.to_lower().contains("breast") or low_rb_chk.contains("forearm") or low_rb_chk == "lefthand" or low_rb_chk == "righthand":
			continue

		var rb_idx: int = skel.find_bone(rb_name)
		var eb_idx: int = skel.find_bone(eb_name)
		if rb_idx == -1 or eb_idx == -1:
			continue

		# Auto-upgrade structured multi-panel cloak chains (ClothCloakA/B/C/D/E) to full-length supple cloth
		var cloak_decouple_mode: int = 0
		if grp_id == GRP_CLOTH and low_rb_chk.contains("clothcloak"):
			var is_panel_de: bool = low_rb_chk.contains("clothcloakd") or low_rb_chk.contains("clothcloake")
			var is_panel_ab: bool = low_rb_chk.contains("clothcloaka") or low_rb_chk.contains("clothcloakb")
			var is_panel_c: bool = low_rb_chk.contains("clothcloakc")
			if is_panel_de:
				var pref_de: String = low_rb_chk.substr(0, low_rb_chk.length() - 2) if low_rb_chk.length() >= 3 else low_rb_chk
				var up_b: int = rb_idx
				for _u in range(8):
					var p_up: int = skel.get_bone_parent(up_b)
					if p_up < 0:
						break
					if skel.get_bone_name(p_up).to_lower().begins_with(pref_de):
						up_b = p_up
					else:
						break
				rb_idx = up_b
				rb_name = skel.get_bone_name(rb_idx)
				low_rb_chk = rb_name.to_lower()
				cloak_decouple_mode = 1
			elif is_panel_ab:
				var target_02: int = skel.find_bone(rb_name.substr(0, rb_name.length() - 2) + "02")
				if target_02 >= 0:
					rb_idx = target_02
					rb_name = skel.get_bone_name(rb_idx)
					low_rb_chk = rb_name.to_lower()
					cloak_decouple_mode = 2
			elif is_panel_c:
				var pref_c: String = low_rb_chk.substr(0, low_rb_chk.length() - 2) if low_rb_chk.length() >= 3 else low_rb_chk
				var up_c: int = rb_idx
				for _uc in range(8):
					var p_uc: int = skel.get_bone_parent(up_c)
					if p_uc < 0:
						break
					if skel.get_bone_name(p_uc).to_lower().begins_with(pref_c):
						up_c = p_uc
					else:
						break
				rb_idx = up_c
				rb_name = skel.get_bone_name(rb_idx)
				low_rb_chk = rb_name.to_lower()
				cloak_decouple_mode = 2

		# Build ordered bone index chain from rb_idx down to eb_idx
		var rev_chain: Array[int] = []
		var cur: int = eb_idx
		var guard: int = 0
		var valid_path: bool = false
		while cur >= 0 and guard < 48:
			rev_chain.append(cur)
			if cur == rb_idx:
				valid_path = true
				break
			cur = skel.get_bone_parent(cur)
			guard += 1
		if not valid_path:
			continue
		rev_chain.reverse()
		var n_bones: int = rev_chain.size()
		if n_bones < 2 and not ext_end:
			continue
		var bone_indices := PackedInt32Array()
		bone_indices.resize(n_bones)
		for bi_k in range(n_bones):
			bone_indices[bi_k] = rev_chain[bi_k]

		var rest_positions: Array[Vector3] = []
		var rest_bases: Array[Basis] = []
		for bi_k in range(n_bones):
			var gr: Transform3D = skel.get_bone_global_rest(bone_indices[bi_k])
			rest_positions.append(gr.origin)
			rest_bases.append(gr.basis)

		var ch := ClothChain.new()
		ch.bone_indices = bone_indices
		ch.root_name = rb_name
		ch.n_bones = n_bones
		ch.group = grp
		ch.group_id = grp_id
		ch.node_name = String(ch_d.get("node_name", ""))
		ch.cloak_decouple_mode = cloak_decouple_mode
		ch.end_length = float(ch_d.get("end_length", 0.06))

		if grp_id == GRP_RIBBON:
			var r_par: int = skel.get_bone_parent(bone_indices[0])
			if r_par >= 0:
				ch.rib_ref_idx = r_par
				var rr_b_inv: Basis = skel.get_bone_global_rest(r_par).basis.inverse()
				ch.rib_lat_local = (rr_b_inv * Vector3(1.0, 0.0, 0.0)).normalized()
				ch.rib_fwd_local = (rr_b_inv * Vector3(0.0, 0.0, 1.0)).normalized()
		if grp_id == GRP_SKIRT:
			var rp_idx: int = skel.get_bone_parent(bone_indices[0])
			if rp_idx >= 0:
				var rp_low: String = skel.get_bone_name(rp_idx).to_lower()
				if rp_low.contains("upleg") or rp_low.contains("thigh"):
					var hi: int = skel.find_bone("Hips")
					if hi >= 0:
						ch.decouple_hips_idx = hi
						var h_rest: Transform3D = skel.get_bone_global_rest(hi)
						var h_rest_inv: Transform3D = h_rest.affine_inverse()
						ch.hips_lat_local = (h_rest.basis.inverse() * Vector3(1.0, 0.0, 0.0)).normalized()
						if n_bones == 2 and (low_rb_chk.contains("skrita") or low_rb_chk.contains("skritb")):
							var sign_x: float = 1.0 if low_rb_chk.begins_with("left") else -1.0
							ch.is_front_tabard = low_rb_chk.contains("skrita")
							if ch.is_front_tabard:
								rest_positions[0] = Vector3(sign_x * 0.076, 0.882, 0.082)
								rest_positions[1] = Vector3(sign_x * 0.076, 0.774, 0.078)
								ext_end = true
								ch.end_length = 0.116
							else:
								rest_positions[0] = Vector3(sign_x * 0.076, 0.880, -0.056)
								rest_positions[1] = Vector3(sign_x * 0.076, 0.782, -0.074)
								ext_end = true
								ch.end_length = 0.106
							for k_hl in range(n_bones):
								var custom_gr: Transform3D = Transform3D(rest_bases[k_hl], rest_positions[k_hl])
								ch.hips_local_rest.append(h_rest_inv * custom_gr)
						else:
							for bi_k in range(n_bones):
								ch.hips_local_rest.append(h_rest_inv * skel.get_bone_global_rest(bone_indices[bi_k]))

		var raw_ab: Variant = ch_d.get("anchor_blend", [])
		if raw_ab is Array and not (raw_ab as Array).is_empty():
			var w_sum: float = 0.0
			for abe_v in (raw_ab as Array):
				if not (abe_v is Dictionary):
					continue
				var abe: Dictionary = abe_v
				var abi: int = skel.find_bone(String(abe.get("bone", "")))
				var abw: float = float(abe.get("w", 0.0))
				if abi >= 0 and abw > 0.0001:
					var ab_rest_inv: Transform3D = skel.get_bone_global_rest(abi).affine_inverse()
					var ent := AnchorBlendEntry.new()
					ent.bone_idx = abi
					ent.w = abw
					for bi_k in range(n_bones):
						ent.local_rest.append(ab_rest_inv * skel.get_bone_global_rest(bone_indices[bi_k]))
					ch.anchor_blend.append(ent)
					w_sum += abw
			if w_sum > 1e-5:
				for ent in ch.anchor_blend:
					ent.w /= w_sum
			else:
				ch.anchor_blend.clear()

		ch.extend_end = ext_end
		if ext_end:
			var tip_dir_sk: Vector3
			if ch.decouple_hips_idx >= 0 and n_bones == 2 and (low_rb_chk.contains("skrita") or low_rb_chk.contains("skritb")):
				tip_dir_sk = Vector3(0.0, -1.0, -0.02 if ch.is_front_tabard else -0.05)
			elif n_bones >= 2:
				tip_dir_sk = rest_positions[n_bones - 1] - rest_positions[n_bones - 2]
			else:
				var p_idx: int = skel.get_bone_parent(bone_indices[0])
				tip_dir_sk = (rest_positions[0] - skel.get_bone_global_rest(p_idx).origin) if p_idx >= 0 else Vector3.DOWN
			if tip_dir_sk.length_squared() < 1e-6:
				tip_dir_sk = Vector3.DOWN
			tip_dir_sk = tip_dir_sk.normalized()
			ch.end_local_dir = (rest_bases[n_bones - 1].inverse() * tip_dir_sk).normalized()
			rest_positions.append(rest_positions[n_bones - 1] + tip_dir_sk * ch.end_length)

		var n_pts: int = rest_positions.size()
		var n_segs: int = n_pts - 1
		ch.n_pts = n_pts
		ch.n_segs = n_segs
		ch.rest_positions = rest_positions
		ch.bone_lengths.resize(n_segs)
		var tot_l: float = 0.0
		for k in range(n_segs):
			var bl: float = maxf(rest_positions[k + 1].distance_to(rest_positions[k]), 0.008)
			ch.bone_lengths[k] = bl
			tot_l += bl
		ch.total_len = tot_l

		if ch.decouple_hips_idx >= 0:
			for k in range(n_bones):
				var rd_k: Vector3 = (rest_positions[mini(k + 1, n_pts - 1)] - rest_positions[mini(k, n_pts - 2)]).normalized()
				var y_r: Vector3 = -rd_k
				var x_r: Vector3 = (Vector3(1.0, 0.0, 0.0) - y_r * y_r.x).normalized()
				var z_r: Vector3 = x_r.cross(y_r).normalized()
				ch.dec_bone_local_offsets.append(Basis(x_r, y_r, z_r).inverse() * rest_bases[k])
		elif grp_id == GRP_RIBBON:
			for k in range(n_bones):
				var rd_r: Vector3 = (rest_positions[mini(k + 1, n_pts - 1)] - rest_positions[mini(k, n_pts - 2)]).normalized()
				var yr_r: Vector3 = -rd_r
				var xr_r: Vector3 = (Vector3(1.0, 0.0, 0.0) - yr_r * yr_r.x).normalized()
				var zr_r: Vector3 = xr_r.cross(yr_r).normalized()
				ch.rib_bone_local_offsets.append(Basis(xr_r, yr_r, zr_r).inverse() * rest_bases[k])

		# Outward body-away Backstop normals bound to closest centerline bone
		ch.backstop_ref_bones.resize(n_pts)
		ch.backstop_local_norms.resize(n_pts)
		for k in range(n_pts):
			var rp: Vector3 = rest_positions[k]
			var best_ref: int = -1
			var best_dy: float = 1e9
			var best_origin: Vector3 = Vector3(0.0, rp.y, 0.0)
			for cbi in _centerline_bones:
				var co: Vector3 = skel.get_bone_global_rest(cbi).origin
				var dy: float = absf(co.y - rp.y)
				if dy < best_dy:
					best_dy = dy
					best_ref = cbi
					best_origin = co
			var out_v: Vector3 = Vector3(rp.x - best_origin.x, 0.0, rp.z - best_origin.z)
			if ch.decouple_hips_idx >= 0 and (low_rb_chk.contains("skrita") or low_rb_chk.contains("skritb")):
				out_v = Vector3(0.0, 0.0, 1.0 if ch.is_front_tabard else -1.0)
			elif out_v.length_squared() < 1e-5:
				out_v = Vector3(0.0, 0.0, 1.0)
			else:
				out_v = out_v.normalized()
			if best_ref >= 0:
				var ref_basis_inv: Basis = skel.get_bone_global_rest(best_ref).basis.inverse()
				ch.backstop_ref_bones[k] = best_ref
				ch.backstop_local_norms[k] = (ref_basis_inv * out_v).normalized()
			else:
				ch.backstop_ref_bones[k] = -1
				ch.backstop_local_norms[k] = out_v

		var col_list: Array[int] = []
		var cid_list: Array = ch_d.get("collider_ids", [])
		for cid_v in cid_list:
			var cid_s: String = String(cid_v)
			if _collider_id_to_idx.has(cid_s):
				var ci: int = int(_collider_id_to_idx[cid_s])
				if not col_list.has(ci):
					col_list.append(ci)

		var is_cloak: bool = (grp_id == GRP_CLOTH) and (low_rb_chk.contains("cloak") or low_rb_chk.contains("cape"))
		ch.is_cloak = is_cloak
		if is_cloak:
			if low_rb_chk.begins_with("left") or (not low_rb_chk.begins_with("mid") and rest_positions[0].x > 0.02):
				ch.cloak_side = 1
			elif low_rb_chk.begins_with("right") or (not low_rb_chk.begins_with("mid") and rest_positions[0].x < -0.02):
				ch.cloak_side = -1
			else:
				ch.cloak_side = 0
			if ch.cloak_side == 0 or low_rb_chk.contains("cloake"):
				ch.cloak_panel = "mid"
				ch.cloak_layer = 3
				ch.is_mid_cloak = true
			elif low_rb_chk.contains("cloakd"):
				ch.cloak_panel = "rear_l" if ch.cloak_side > 0 else "rear_r"
				ch.cloak_layer = 2
			elif low_rb_chk.contains("cloaka") or low_rb_chk.contains("cloakb") or low_rb_chk.contains("cloakc"):
				ch.cloak_panel = "wing_l" if ch.cloak_side > 0 else "wing_r"
				ch.cloak_layer = 1
				ch.is_wing_c = low_rb_chk.contains("cloakc")
			else:
				ch.cloak_panel = "panel_l" if ch.cloak_side > 0 else "panel_r"
				ch.cloak_layer = 2

			# Precompute tail-projection width probe offsets & edge scales ONCE (zero per-frame allocations!)
			if ch.is_mid_cloak:
				ch.cloak_pad_r = 0.038
				ch.cloak_lat_offs = PackedFloat32Array([0.0, 0.075, -0.075, 0.135, -0.135])
				ch.cloak_edge_scales = PackedFloat32Array([1.0, 0.92, 0.92, 0.88, 0.88])
				ch.cloak_max_lat = 0.135
			elif ch.cloak_layer == 2:
				ch.cloak_pad_r = 0.044
				ch.cloak_lat_offs = PackedFloat32Array([0.0, 0.075, -0.075, 0.155, -0.155])
				ch.cloak_edge_scales = PackedFloat32Array([1.0, 0.92, 0.92, 0.88, 0.88])
				ch.cloak_max_lat = 0.155
			elif ch.is_wing_c:
				ch.cloak_pad_r = 0.044
				ch.cloak_lat_offs = PackedFloat32Array([0.0, 0.065, -0.065])
				ch.cloak_edge_scales = PackedFloat32Array([1.0, 0.92, 0.92])
				ch.cloak_max_lat = 0.065
			else:
				ch.cloak_pad_r = 0.030
				ch.cloak_lat_offs = PackedFloat32Array([0.0])
				ch.cloak_edge_scales = PackedFloat32Array([1.0])
				ch.cloak_max_lat = 0.0

			for ci_b in range(_colliders.size()):
				var c_bname: String = skel.get_bone_name(_colliders[ci_b].bone_idx).to_lower()
				var want_col: bool = (c_bname == "lowerback" or c_bname == "spine" or c_bname == "hips" or c_bname == "spine1")
				if ch.cloak_layer >= 2 and _colliders[ci_b].is_leg:
					want_col = true
				if want_col and not col_list.has(ci_b):
					col_list.append(ci_b)

		var par_root_bi: int = skel.get_bone_parent(bone_indices[0])
		var par_root_low: String = skel.get_bone_name(par_root_bi).to_lower() if par_root_bi >= 0 else ""
		ch.parent_bone_idx = par_root_bi
		ch.parent_is_cloak = par_root_low.contains("cloak") or par_root_low.contains("cape")
		ch.parent_origin_sk = skel.get_bone_global_rest(par_root_bi).origin if par_root_bi >= 0 else rest_positions[0]

		if cloak_decouple_mode == 1 and par_root_bi >= 0 and _spine1_bone_idx >= 0:
			var par_r_inv: Transform3D = skel.get_bone_global_rest(par_root_bi).affine_inverse()
			ch.cloak_root_local_origin = par_r_inv * rest_positions[0]
			var ref_out_r: Vector3 = Vector3(0.0, 0.82, -0.57).normalized() if ch.cloak_layer == 3 else Vector3(float(ch.cloak_side) * 0.30, 0.80, -0.52).normalized()
			var s1_r_inv_b: Basis = skel.get_bone_global_rest(_spine1_bone_idx).basis.inverse()
			ch.cloak_ref_out_loc = (s1_r_inv_b * ref_out_r).normalized()
			for k_c in range(n_bones):
				var seg_c: int = mini(k_c, n_segs - 1)
				var rd_c: Vector3 = (rest_positions[seg_c + 1] - rest_positions[seg_c]).normalized()
				var yc_r: Vector3 = -rd_c
				var zc_r: Vector3 = (ref_out_r - yc_r * ref_out_r.dot(yc_r)).normalized()
				var xc_r: Vector3 = yc_r.cross(zc_r).normalized()
				ch.cloak_bone_local_offsets.append(Basis(xc_r, yc_r, zc_r).inverse() * rest_bases[k_c])
		elif cloak_decouple_mode == 2 and par_root_bi >= 0:
			var par_w_inv: Transform3D = skel.get_bone_global_rest(par_root_bi).affine_inverse()
			for bi_k in range(n_bones):
				ch.cloak_par_local_rest.append(par_w_inv * skel.get_bone_global_rest(bone_indices[bi_k]))

		var has_leg_col: bool = false
		for ci_chk in col_list:
			if _colliders[ci_chk].is_leg:
				has_leg_col = true
				break
		if grp_id == GRP_SKIRT and not has_leg_col and not _leg_collider_indices.is_empty():
			for lci in _leg_collider_indices:
				if not col_list.has(lci):
					col_list.append(lci)
			has_leg_col = true
		ch.has_leg_col = has_leg_col
		ch.collider_indices.resize(col_list.size())
		for cj_i in range(col_list.size()):
			ch.collider_indices[cj_i] = col_list[cj_i]

		# Pre-allocate all mutable particle buffers ONCE (zero per-frame heap allocations!)
		ch.pos.resize(n_pts)
		ch.sim_pos.resize(n_pts)
		ch.prev_sim_pos.resize(n_pts)
		ch.vel.resize(n_pts)
		ch.anim_pos.resize(n_pts)
		ch.anim_dirs.resize(n_pts)
		ch.out_norm.resize(n_pts)
		ch.raw_out_norm.resize(n_pts)
		ch.prev_local.resize(n_pts)
		ch.cflags.resize(n_pts)
		ch.cpush.resize(n_pts)
		ch.anim_poses.resize(n_bones)
		for k in range(n_pts):
			ch.pos[k] = rest_positions[k]
			ch.sim_pos[k] = rest_positions[k]
			ch.prev_sim_pos[k] = rest_positions[k]
			ch.vel[k] = Vector3.ZERO
			ch.anim_pos[k] = rest_positions[k]
			ch.anim_dirs[k] = Vector3.DOWN
			ch.out_norm[k] = Vector3.FORWARD
			ch.raw_out_norm[k] = Vector3.FORWARD
			ch.prev_local[k] = rest_positions[k]
			ch.cflags[k] = 0
			ch.cpush[k] = Vector3.ZERO
		ch.prev_root = rest_positions[0]
		ch.max_rel_c_rad = deg_to_rad(50.0 if cloak_decouple_mode == 1 else (46.0 if cloak_decouple_mode == 2 else (38.0 if ch.cloak_layer >= 2 else 40.0)))
		ch.lat_zero_idx = 0
		for lzi in range(ch.cloak_lat_offs.size()):
			if absf(ch.cloak_lat_offs[lzi]) < 1e-6:
				ch.lat_zero_idx = lzi
				break

		var raw_stiff: float = clampf(float(ch_d.get("raw_stiffness", 0.20)), 0.06, 0.85)
		var stiff_tip: float = clampf(float(ch_d.get("stiffness_tip_ratio", 0.30)), 0.12, 1.0)
		var raw_damp: float = clampf(float(ch_d.get("raw_damping", 0.06)), 0.03, 0.45)
		var raw_grav: float = clampf(float(ch_d.get("raw_gravity", 4.5)), 0.0, 12.0)
		var grav_falloff: float = clampf(float(ch_d.get("gravity_falloff", 0.85 if (grp_id == GRP_HAIR or grp_id == GRP_CLOTH) else 0.40)), 0.0, 1.0)
		var use_ang_lim: bool = bool(ch_d.get("use_angle_limit", grp_id != GRP_SKIRT))
		var lim_deg: float = float(ch_d.get("limit_angle", 48.0))
		if lim_deg <= 1.0:
			lim_deg = 48.0
		var lim_root_ratio: float = clampf(float(ch_d.get("limit_angle_root_ratio", 0.28)), 0.15, 1.0)
		var max_dist_v: float = clampf(float(ch_d.get("max_distance", 0.28)), 0.12, 0.48)
		var is_front_hair: bool = false
		var is_long_hair: bool = false
		var hair_hangs_down: bool = false
		var steady_drag: float = 0.28
		var eff_radius: float = clampf(float(ch_d.get("radius", 0.020)), 0.012, 0.050)

		if grp_id == GRP_SKIRT:
			steady_drag = 0.22
			lim_deg = clampf(maxf(lim_deg, 72.0), 60.0, 80.0)
			lim_root_ratio = maxf(lim_root_ratio, 0.78)
			max_dist_v = maxf(max_dist_v, 0.44)
			if ch.decouple_hips_idx >= 0:
				raw_stiff = 0.018
				stiff_tip = 0.22
				raw_damp = 0.048
				raw_grav = 17.5
				grav_falloff = 0.0
				steady_drag = 0.36
				eff_radius = 0.024
				use_ang_lim = true
				lim_deg = 98.0
				lim_root_ratio = 0.92
				max_dist_v = 0.52
		elif grp_id == GRP_HAIR:
			use_ang_lim = true
			var low_nn: String = ch.node_name.to_lower()
			is_front_hair = low_rb_chk.contains("front") or low_rb_chk.contains("bang") or low_nn.contains("_lh") or low_nn.contains("_bj")
			hair_hangs_down = (rest_positions[n_pts - 1].y - rest_positions[0].y) < -0.02
			is_long_hair = (not is_front_hair) and (n_segs >= 3 or ch.total_len >= 0.22)
			if is_front_hair:
				steady_drag = 0.16
				lim_deg = clampf(lim_deg, 16.0, 26.0)
				lim_root_ratio = maxf(lim_root_ratio, 0.45)
				eff_radius = clampf(eff_radius * 0.45, 0.006, 0.012)
			elif is_long_hair:
				steady_drag = 0.44
				lim_deg = clampf(lim_deg, 45.0, 68.0)
				lim_root_ratio = maxf(lim_root_ratio, 0.52)
				raw_damp = clampf(raw_damp, 0.04, 0.12)
			else:
				# Short non-front locks, hanging hair-clip tassels, and upward ahoge tufts
				steady_drag = 0.34
				lim_deg = clampf(lim_deg, 28.0, 52.0)
				lim_root_ratio = maxf(lim_root_ratio, 0.50)
				if hair_hangs_down and raw_grav < 1.5:
					raw_grav = 3.2
					grav_falloff = 0.15
		elif grp_id == GRP_CLOTH:
			steady_drag = 0.34
			if is_cloak and cloak_decouple_mode == 1:
				raw_stiff = 0.044 if ch.cloak_layer == 3 else 0.036
				stiff_tip = 0.14 if ch.cloak_layer == 3 else 0.12
				raw_damp = 0.052
				raw_grav = 9.5 if ch.cloak_layer == 3 else 10.8
				grav_falloff = 0.08
				steady_drag = 0.56
				eff_radius = 0.026
				use_ang_lim = true
				lim_deg = 88.0
				lim_root_ratio = 0.65
			elif is_cloak and cloak_decouple_mode == 2:
				raw_stiff = 0.095
				stiff_tip = 0.24
				raw_damp = 0.075
				raw_grav = 5.5
				grav_falloff = 0.45
				steady_drag = 0.42
				eff_radius = 0.022
				use_ang_lim = true
				lim_deg = 52.0
				lim_root_ratio = 0.50
			elif has_leg_col:
				lim_deg = clampf(maxf(lim_deg, 68.0), 45.0, 76.0)
				lim_root_ratio = maxf(lim_root_ratio, 0.70)
				max_dist_v = maxf(max_dist_v, 0.40)
			elif is_cloak:
				use_ang_lim = true
				lim_deg = 56.0 if ch.cloak_layer >= 2 else 48.0
				lim_root_ratio = maxf(lim_root_ratio, 0.58)
				raw_damp = maxf(raw_damp, 0.09)
				raw_stiff = clampf(raw_stiff, 0.10, 0.16)
				eff_radius = maxf(eff_radius, 0.024)
			else:
				use_ang_lim = true
				lim_deg = minf(lim_deg, 45.0)
		elif grp_id == GRP_TAIL:
			use_ang_lim = true
			steady_drag = 0.24
			lim_deg = minf(lim_deg, 55.0)
			grav_falloff = 1.0
		elif grp_id == GRP_EAR:
			use_ang_lim = true
			steady_drag = 0.10
			lim_deg = minf(lim_deg, 25.0)
			grav_falloff = 1.0
		elif grp_id == GRP_TASSEL:
			raw_stiff = 0.018
			stiff_tip = 0.25
			raw_damp = 0.042
			raw_grav = 14.0
			grav_falloff = 0.10
			steady_drag = 0.58
			eff_radius = clampf(float(ch_d.get("radius", 0.0065)), 0.005, 0.014)
			use_ang_lim = true
			lim_deg = clampf(lim_deg, 45.0, 62.0)
			lim_root_ratio = maxf(lim_root_ratio, 0.78)
			max_dist_v = 0.08
		elif grp_id == GRP_RIBBON:
			raw_stiff = 0.010
			stiff_tip = 0.16
			raw_damp = 0.056
			raw_grav = 24.0
			grav_falloff = 0.0
			steady_drag = 0.34
			eff_radius = clampf(float(ch_d.get("radius", 0.0045)), 0.003, 0.012)
			use_ang_lim = true
			lim_deg = clampf(lim_deg, 48.0, 58.0)
			lim_root_ratio = maxf(lim_root_ratio, 0.78)
			max_dist_v = 0.18

		# Precompute per-particle rest-pose collider clearance bias
		for ci_j in ch.collider_indices:
			var col_r: ClothCollider = _colliders[ci_j]
			var is_leg_col: bool = col_r.is_leg
			var bt_r: Transform3D = skel.get_bone_global_rest(col_r.bone_idx)
			var cp0_r: Vector3 = bt_r * col_r.p0_local
			var cp1_r: Vector3 = bt_r * col_r.p1_local
			var ab_r: Vector3 = cp1_r - cp0_r
			var ab2_r: float = ab_r.length_squared()
			var csr_r: float = col_r.sr
			var cer_r: float = col_r.er
			var pb := PackedFloat32Array()
			var mb := PackedFloat32Array()
			pb.resize(n_pts)
			mb.resize(n_pts)
			pb[0] = 0.0
			mb[0] = 0.0
			var leg_protect: bool = is_leg_col and (grp_id == GRP_SKIRT or grp_id == GRP_CLOTH or grp_id == GRP_TASSEL)
			var leg_min_pad: float = 0.014 if ch.decouple_hips_idx >= 0 else (0.006 if grp_id == GRP_TASSEL else 0.004)
			var max_pb_leg: float = maxf(0.0, eff_radius - leg_min_pad)
			var max_mb_leg: float = maxf(0.0, eff_radius * 0.70 - (0.010 if ch.decouple_hips_idx >= 0 else (0.004 if grp_id == GRP_TASSEL else 0.003)))
			for k in range(1, n_pts):
				var rp_k: Vector3 = rest_positions[k]
				var t_r: float = clampf((rp_k - cp0_r).dot(ab_r) / ab2_r, 0.0, 1.0) if ab2_r > 1e-8 else 0.0
				var r_nom: float = lerpf(csr_r, cer_r, t_r) + eff_radius
				var d_rest: float = rp_k.distance_to(cp0_r + ab_r * t_r)
				var pb_raw: float = maxf(0.0, r_nom - d_rest + 0.002)
				pb[k] = minf(pb_raw, max_pb_leg) if leg_protect else pb_raw
				var mid_r: Vector3 = (rest_positions[k - 1] + rp_k) * 0.5
				var tm_r: float = clampf((mid_r - cp0_r).dot(ab_r) / ab2_r, 0.0, 1.0) if ab2_r > 1e-8 else 0.0
				var rm_nom: float = lerpf(csr_r, cer_r, tm_r) + eff_radius * 0.70
				var dm_rest: float = mid_r.distance_to(cp0_r + ab_r * tm_r)
				var mb_raw: float = maxf(0.0, rm_nom - dm_rest + 0.002)
				mb[k] = minf(mb_raw, max_mb_leg) if leg_protect else mb_raw
			ch.col_pen_biases.append(pb)
			ch.col_mid_biases.append(mb)

		ch.raw_stiffness = raw_stiff
		ch.stiffness_tip_ratio = stiff_tip
		ch.min_restore = 0.0022 if ch.decouple_hips_idx >= 0 else (0.0020 if grp_id == GRP_RIBBON else (0.004 if (grp_id == GRP_TASSEL or is_long_hair) else (0.0045 if cloak_decouple_mode == 1 else (0.016 if cloak_decouple_mode == 2 else (0.020 if grp_id == GRP_HAIR else 0.04)))))
		ch.vel_atten = 0.90 if (ch.decouple_hips_idx >= 0 or cloak_decouple_mode == 1) else (0.88 if (cloak_decouple_mode == 2 or is_long_hair) else (0.85 if grp_id == GRP_RIBBON else (0.91 if grp_id == GRP_TASSEL else clampf(float(ch_d.get("vel_atten", 0.80)), 0.45, 0.96))))
		ch.raw_damping = raw_damp
		ch.damp_factor = clampf(1.0 - raw_damp * 1.10, 0.78, 0.965) if grp_id == GRP_HAIR else clampf(1.0 - raw_damp * 1.4, 0.55, 0.97)
		ch.raw_gravity = raw_grav
		ch.gravity_falloff = grav_falloff
		ch.radius = eff_radius
		ch.is_front_hair = is_front_hair
		ch.is_long_hair = is_long_hair
		ch.hair_hangs_down = hair_hangs_down
		ch.is_lower_cloth = (grp_id == GRP_SKIRT or grp_id == GRP_CLOTH or grp_id == GRP_TASSEL)
		ch.do_mid_col = (grp_id == GRP_SKIRT or grp_id == GRP_CLOTH or grp_id == GRP_TASSEL or grp_id == GRP_RIBBON or (grp_id == GRP_HAIR and not is_front_hair))
		ch.wind = 0.95 if (ch.decouple_hips_idx >= 0 or grp_id == GRP_RIBBON) else (0.72 if cloak_decouple_mode == 1 else (0.62 if cloak_decouple_mode == 2 else clampf(float(ch_d.get("wind", 0.25)), 0.0, 1.2)))
		ch.wind_scale = ch.wind * (0.58 if ch.decouple_hips_idx >= 0 else (0.60 if grp_id == GRP_RIBBON else (0.52 if grp_id == GRP_TASSEL else (0.55 if cloak_decouple_mode >= 1 else 0.32))))
		ch.steady_drag = steady_drag
		ch.use_backstop = bool(ch_d.get("use_backstop", grp_id == GRP_SKIRT)) and (grp_id == GRP_SKIRT or grp_id == GRP_RIBBON)
		ch.backstop_margin = float(ch_d.get("backstop_margin", 0.002)) if grp_id == GRP_RIBBON else (0.016 if ch.decouple_hips_idx >= 0 else maxf(float(ch_d.get("backstop_margin", 0.014)), 0.014))
		ch.use_max_distance = false if cloak_decouple_mode >= 1 else bool(ch_d.get("use_max_distance", true))
		ch.max_distance = max_dist_v
		ch.max_distance_sq = max_dist_v * max_dist_v
		ch.use_angle_limit = use_ang_lim
		ch.limit_angle_rad = deg_to_rad(clampf(lim_deg, 12.0, 92.0 if cloak_decouple_mode >= 1 else 80.0))
		ch.limit_angle_root_ratio = lim_root_ratio
		ch.world_inertia = 1.05 if (ch.decouple_hips_idx >= 0 or cloak_decouple_mode == 1) else (0.92 if cloak_decouple_mode == 2 else (0.72 if grp_id == GRP_RIBBON else clampf(float(ch_d.get("world_inertia", 1.0)), 0.0, 1.1)))
		ch.depth_inertia = clampf(float(ch_d.get("depth_inertia", 0.50)), 0.0, 1.0)
		ch.inertia_smoothing = clampf(float(ch_d.get("inertia_smoothing", 0.40)), 0.0, 0.85)
		ch.move_speed_limit = clampf(float(ch_d.get("speed_limit", 5.0)), 1.0, 10.0)
		ch.rot_speed_limit_rad = deg_to_rad(clampf(float(ch_d.get("rot_speed_limit", 720.0)), 90.0, 1440.0))
		ch.particle_speed_limit = 2.6 if grp_id == GRP_RIBBON else (4.6 if cloak_decouple_mode >= 1 else clampf(float(ch_d.get("particle_speed_limit", 4.0)), 1.0, 8.0))
		ch.friction = 0.22 if grp_id == GRP_RIBBON else (0.12 if cloak_decouple_mode >= 1 else clampf(float(ch_d.get("friction", 0.08)), 0.0, 0.50))

		var new_ci: int = _chains.size()
		_chains.append(ch)
		if is_cloak:
			_cloak_chain_indices.append(new_ci)
		if grp_id == GRP_SKIRT:
			_skirt_chain_indices.append(new_ci)

	# Pre-allocate zero-GC scratch arrays sized to collider & chain counts
	var n_col_cap: int = maxi(_colliders.size(), 16)
	_active_col_slots.resize(n_col_cap)
	_act_cols.resize(n_col_cap)
	_act_pb.resize(n_col_cap)
	_act_mb.resize(n_col_cap)
	_dirty_marks.resize(maxi(_chains.size(), 1))
	_dirty_marks.fill(0)
	_dirty_list.resize(maxi(_chains.size(), 1))
	_dirty_stamp = 0
	_mr_ea0.resize(16)
	_mr_ev.resize(16)
	_mr_ev_sag.resize(16)
	_mr_inv_ev2.resize(16)

	# 3. Build Lateral Ring Coupling, Live Tail Capsules, Layered Cloak Constraints & Self-Collision Pairs
	_register_tail_capsules(skel)
	_build_skirt_lateral_links(skel)
	_build_cloak_constraints()
	_build_self_collision_pairs()

	# 4. Auto-detect rigid wrist bangles, procedural type-03 soft busts & cloak anti-clipping guards
	_register_wrist_rings(skel)
	_register_soft_busts(skel)
	_register_cloak_shoulder_guards(skel)
	_register_cloak_upper_guards(skel)

	return {"chains": _chains.size() + _wrist_rings.size() + _soft_busts.size(), "colliders": _colliders.size()}


func _register_soft_busts(skel: Skeleton3D) -> void:
	for bname in ["LeftBreast03", "RightBreast03"]:
		var bi_b: int = skel.find_bone(bname)
		if bi_b < 0:
			continue
		var p_b: int = skel.get_bone_parent(bi_b)
		if p_b < 0:
			continue
		var rest_loc: Transform3D = skel.get_bone_rest(bi_b)
		var g_rest: Transform3D = skel.get_bone_global_rest(bi_b)
		var sb := SoftBust.new()
		sb.bone_idx = bi_b
		sb.parent_idx = p_b
		sb.rest_local = rest_loc
		sb.apex_in_parent = rest_loc.origin + rest_loc.basis * Vector3(0.0, -0.004, 0.034)
		sb.rest_grav_local = (g_rest.basis.inverse() * Vector3.DOWN).normalized()
		_soft_busts.append(sb)


func _register_cloak_shoulder_guards(skel: Skeleton3D) -> void:
	var s1_idx: int = skel.find_bone("Spine1")
	if s1_idx < 0:
		return
	var s1_rest: Transform3D = skel.get_bone_global_rest(s1_idx)
	var s1_inv_b: Basis = s1_rest.basis.inverse()
	var s_up_loc: Vector3 = (s1_inv_b * Vector3(0.0, 1.0, 0.0)).normalized()
	var s_fwd_loc: Vector3 = (s1_inv_b * Vector3(0.0, 0.0, 1.0)).normalized()

	var n_bones: int = skel.get_bone_count()
	for bi in range(n_bones):
		var bname: String = skel.get_bone_name(bi)
		var blow: String = bname.to_lower()
		if not (blow.contains("clothcloaka01") or blow.contains("clothcloakb01")):
			continue
		var par_i: int = skel.get_bone_parent(bi)
		if par_i < 0:
			continue
		var plow: String = skel.get_bone_name(par_i).to_lower()
		if not (plow == "leftarm" or plow == "rightarm"):
			continue
		var is_left: bool = plow.begins_with("left")
		var sign_x: float = 1.0 if is_left else -1.0
		var is_a01: bool = blow.contains("cloaka01")
		var sh_i: int = skel.find_bone("LeftShoulder" if is_left else "RightShoulder")
		var arm_adj_i: int = skel.find_bone("LeftArmAdjust" if is_left else "RightArmAdjust")
		if arm_adj_i < 0:
			arm_adj_i = par_i
		var fa_i: int = skel.find_bone("LeftForeArm" if is_left else "RightForeArm")

		var child_i: int = -1
		var desc_ids: Array[int] = []
		var desc_pars: Array[int] = []
		var desc_rp: Array[Vector3] = []
		var q: Array[int] = [bi]
		while not q.is_empty():
			var cur_b: int = q.pop_front()
			for ci in range(n_bones):
				if skel.get_bone_parent(ci) == cur_b:
					if cur_b == bi and child_i == -1:
						child_i = ci
					desc_ids.append(ci)
					desc_pars.append(cur_b)
					desc_rp.append(skel.get_bone_rest(ci).origin)
					q.append(ci)

		var g := CloakShoulderGuard.new()
		g.bone_idx = bi
		g.parent_idx = par_i
		g.child_idx = child_i
		g.descendants.resize(desc_ids.size())
		g.desc_parents.resize(desc_ids.size())
		for dk in range(desc_ids.size()):
			g.descendants[dk] = desc_ids[dk]
			g.desc_parents[dk] = desc_pars[dk]
		g.desc_rest_pos = desc_rp
		g.rest_local_pos = skel.get_bone_rest(bi).origin
		g.child_rest_pos = skel.get_bone_rest(child_i).origin if child_i >= 0 else Vector3.ZERO
		g.s_up_loc = s_up_loc
		g.s_fwd_loc = s_fwd_loc
		g.s_out_loc = (s1_inv_b * Vector3(sign_x, 0.0, 0.0)).normalized()
		var rest_rel_s1: Vector3 = s1_inv_b * (skel.get_bone_global_rest(bi).origin - skel.get_bone_global_rest(arm_adj_i).origin)
		g.rest_do_s = rest_rel_s1.dot(g.s_out_loc)
		g.spine1_idx = s1_idx
		g.shoulder_idx = sh_i
		g.arm_idx = arm_adj_i
		g.forearm_idx = fa_i
		g.is_a01 = is_a01
		_cloak_shoulder_guards.append(g)

	# Pre-link A01 <-> B01 siblings on the same arm
	var n_g: int = _cloak_shoulder_guards.size()
	for gi in range(n_g):
		var g: CloakShoulderGuard = _cloak_shoulder_guards[gi]
		for gj in range(n_g):
			if gj != gi and _cloak_shoulder_guards[gj].parent_idx == g.parent_idx:
				g.pair_idx = gj
				break


func _apply_cloak_shoulder_guards(skel: Skeleton3D, dt: float = 0.0) -> void:
	if _cloak_shoulder_guards.is_empty():
		return
	var sm_up: float = (1.0 - exp(-dt * 42.0)) if dt > 0.0 else 1.0
	var sm_dn: float = (1.0 - exp(-dt * 20.0)) if dt > 0.0 else 1.0
	var n_g: int = _cloak_shoulder_guards.size()

	# Pass 1: compute true-anatomy deltoid clearance targets for each shoulder anchor (A01 & B01)
	for gi in range(n_g):
		var g: CloakShoulderGuard = _cloak_shoulder_guards[gi]
		var s1_gp: Transform3D = skel.get_bone_global_pose(g.spine1_idx)
		var s1_b: Basis = s1_gp.basis
		var s1_b_inv: Basis = s1_b.inverse()
		var s1_q: Quaternion = s1_b.get_rotation_quaternion().normalized()
		g.cand_s1_b = s1_b
		g.cand_s1_q = s1_q
		var s_up: Vector3 = (s1_b * g.s_up_loc).normalized()
		var s_fwd: Vector3 = (s1_b * g.s_fwd_loc).normalized()
		var s_out: Vector3 = (s1_b * g.s_out_loc).normalized()

		var arm_p: Vector3 = skel.get_bone_global_pose(g.arm_idx).origin
		var fa_p: Vector3 = skel.get_bone_global_pose(g.forearm_idx).origin if g.forearm_idx >= 0 else (arm_p - s_up * 0.22)
		var arm_dir: Vector3 = (fa_p - arm_p).normalized() if fa_p.distance_squared_to(arm_p) > 1e-6 else (-s_up)
		var arm_fwd: float = smoothstep(0.08, 0.80, arm_dir.dot(s_fwd))
		var arm_raise: float = smoothstep(-0.72, 0.25, arm_dir.dot(s_up))
		var bulge: float = clampf(maxf(arm_fwd, arm_raise), 0.0, 1.0)
		var delt_c: Vector3 = arm_p + s_up * (0.006 + 0.008 * bulge) - s_out * (0.006 - 0.003 * bulge) + s_fwd * (0.003 + 0.008 * arm_fwd)

		var par_gp: Transform3D = skel.get_bone_global_pose(g.parent_idx)
		var anim_loc_q: Quaternion = skel.get_bone_pose_rotation(g.bone_idx)
		var cur_gp: Transform3D = par_gp * Transform3D(Basis(anim_loc_q), g.rest_local_pos)
		g.cand_cur_gp = cur_gp
		var p_orig: Vector3 = cur_gp.origin
		var p_target: Vector3 = p_orig
		var up_bias: Vector3 = (s_up * 0.78 + s_out * 0.44 + s_fwd * (0.44 if g.is_a01 else 0.16)).normalized()

		var rel: Vector3 = p_target - arm_p
		var du: float = rel.dot(s_up)
		var df: float = rel.dot(s_fwd)
		var do_s: float = rel.dot(s_out)
		if g.is_a01:
			var df_min: float = lerpf(0.014, 0.020, bulge)
			var du_min: float = lerpf(0.022, 0.030, bulge)
			var pen_f: float = maxf(0.0, df_min - df)
			var pen_o: float = maxf(0.0, -0.014 - do_s)
			var pen_u: float = maxf(0.0, du_min - du)
			p_target += s_fwd * pen_f + s_up * (pen_f * 0.30 + pen_u) + s_out * pen_o
		else:
			var du_min_b: float = lerpf(0.026, 0.034, bulge)
			var do_min_b: float = lerpf(minf(0.010, g.rest_do_s), 0.018, bulge)
			var pen_u_b: float = maxf(0.0, du_min_b - du)
			var pen_o_b: float = maxf(0.0, do_min_b - do_s)
			var pen_f_b: float = maxf(0.0, -0.018 - df)
			p_target += s_up * pen_u_b + s_out * pen_o_b + s_fwd * (pen_f_b * 0.50)

		var d_vec: Vector3 = p_target - delt_c
		var d_len: float = d_vec.length()
		var r_orig_clear: float = (0.040 if g.is_a01 else 0.038) + 0.008 * bulge
		if d_len < r_orig_clear:
			var pen_r: float = r_orig_clear - d_len
			var dn: Vector3 = (d_vec / d_len) if d_len > 1e-5 else up_bias
			var p_dir: Vector3 = dn.lerp(up_bias, smoothstep(0.0, 0.020, pen_r) * 0.55).normalized()
			p_target += p_dir * pen_r

		var raw_off: Vector3 = (p_target - p_orig).limit_length(0.022)
		var p_chk: Vector3 = p_orig + raw_off

		var raw_dq: Quaternion = Quaternion.IDENTITY
		if g.child_idx >= 0:
			var child_p_clean: Vector3 = cur_gp * g.child_rest_pos
			var seg_v: Vector3 = child_p_clean - p_orig
			var seg_len: float = seg_v.length()
			if seg_len > 0.015:
				var seg_dir: Vector3 = seg_v / seg_len
				var lift_dir: Vector3 = seg_dir
				var arm_ab: Vector3 = fa_p - arm_p
				var arm_ab2: float = maxf(arm_ab.length_squared(), 1e-6)
				var r_mid_d: float = 0.044 + 0.008 * bulge
				var r_arm: float = 0.036 + 0.006 * bulge
				for frac in [0.38, 0.72]:
					var sp: Vector3 = p_chk + lift_dir * (seg_len * frac)
					var dd: Vector3 = sp - delt_c
					var dd_len: float = dd.length()
					if dd_len < r_mid_d:
						var pen_d: float = r_mid_d - dd_len
						var dn_m: Vector3 = (dd / dd_len) if dd_len > 1e-5 else up_bias
						var pdir_d: Vector3 = dn_m.lerp(up_bias, smoothstep(0.0, 0.018, pen_d) * 0.55).normalized()
						sp += pdir_d * pen_d
						lift_dir = (sp - p_chk).normalized()
					var t_a: float = clampf((sp - arm_p).dot(arm_ab) / arm_ab2, 0.0, 0.55)
					var cl_a: Vector3 = arm_p + arm_ab * t_a
					var da: Vector3 = sp - cl_a
					var da_len: float = da.length()
					if da_len < r_arm:
						var pen_a: float = r_arm - da_len
						var dn_a: Vector3 = (da / da_len) if da_len > 1e-5 else up_bias
						var pdir_a: Vector3 = dn_a.lerp(up_bias, smoothstep(0.0, 0.018, pen_a) * 0.50).normalized()
						sp += pdir_a * pen_a
						lift_dir = (sp - p_chk).normalized()
				if seg_dir.dot(lift_dir) < 0.99999:
					var l_ang: float = seg_dir.angle_to(lift_dir)
					var max_l_ang: float = deg_to_rad(14.0)
					if l_ang > max_l_ang:
						lift_dir = seg_dir.slerp(lift_dir, max_l_ang / l_ang).normalized()
					raw_dq = Quaternion(seg_dir, lift_dir).normalized()

		g.cand_off_s1 = s1_b_inv * raw_off
		var dq_s1: Quaternion = (s1_q.inverse() * raw_dq * s1_q).normalized()
		if dq_s1.w < 0.0:
			dq_s1 = -dq_s1
		g.cand_dq_s1 = dq_s1

	# Pass 2: Coherent A01 <-> B01 wing-seam synchronization on the same arm
	for gi in range(n_g):
		var g: CloakShoulderGuard = _cloak_shoulder_guards[gi]
		var off_s1_tgt: Vector3 = g.cand_off_s1
		var dq_s1_tgt: Quaternion = g.cand_dq_s1
		if g.pair_idx >= 0:
			var sib: CloakShoulderGuard = _cloak_shoulder_guards[g.pair_idx]
			off_s1_tgt = off_s1_tgt.lerp(sib.cand_off_s1, 0.40)
			dq_s1_tgt = dq_s1_tgt.slerp(sib.cand_dq_s1, 0.40).normalized()

		var a_off: float = sm_up if off_s1_tgt.length_squared() > g.smooth_off_s1.length_squared() else sm_dn
		var a_dq: float = sm_up if dq_s1_tgt.get_angle() > g.smooth_dq_s1.get_angle() else sm_dn
		g.smooth_off_s1 = g.smooth_off_s1.lerp(off_s1_tgt, a_off)
		g.smooth_dq_s1 = g.smooth_dq_s1.slerp(dq_s1_tgt, a_dq).normalized()

		var final_off: Vector3 = g.cand_s1_b * g.smooth_off_s1
		var final_dq: Quaternion = (g.cand_s1_q * g.smooth_dq_s1 * g.cand_s1_q.inverse()).normalized()
		var new_basis: Basis = (Basis(final_dq) * g.cand_cur_gp.basis).orthonormalized()
		var new_gp: Transform3D = Transform3D(new_basis, g.cand_cur_gp.origin + final_off)

		skel.set_bone_global_pose(g.bone_idx, new_gp)
		var n_desc: int = g.descendants.size()
		for dk in range(n_desc):
			var di: int = g.descendants[dk]
			var dp: int = g.desc_parents[dk]
			var dloc: Transform3D = Transform3D(Basis(skel.get_bone_pose_rotation(di)), g.desc_rest_pos[dk])
			skel.set_bone_global_pose(di, skel.get_bone_global_pose(dp) * dloc)


func _register_wrist_rings(skel: Skeleton3D) -> void:
	var n_bones: int = skel.get_bone_count()
	for bi in range(n_bones):
		var bname: String = skel.get_bone_name(bi)
		var blow: String = bname.to_lower()
		if not (blow.contains("bracelet") or blow.contains("bangle")):
			continue
		var has_child: bool = false
		for ci in range(n_bones):
			if skel.get_bone_parent(ci) == bi:
				has_child = true
				break
		if has_child:
			continue
		var par_i: int = skel.get_bone_parent(bi)
		if par_i < 0:
			continue
		var plow: String = skel.get_bone_name(par_i).to_lower()
		if not (plow.contains("forearm") or plow.contains("wrist") or plow.contains("arm")):
			continue
		var br_rest: Transform3D = skel.get_bone_global_rest(bi)
		var par_rest: Transform3D = skel.get_bone_global_rest(par_i)
		var is_left: bool = blow.begins_with("left") or plow.begins_with("left")
		var hand_i: int = skel.find_bone("LeftHand" if is_left else "RightHand")
		var fa_i: int = skel.find_bone("LeftForeArmAdjust" if is_left else "RightForeArmAdjust")
		if fa_i < 0:
			fa_i = skel.find_bone("LeftForeArm" if is_left else "RightForeArm")
		var axis_loc: Vector3 = Vector3(0.0, 0.0, 1.0)
		if hand_i >= 0 and fa_i >= 0:
			var fa_dir_sk: Vector3 = (skel.get_bone_global_rest(hand_i).origin - skel.get_bone_global_rest(fa_i).origin).normalized()
			var cand: Vector3 = (br_rest.basis.inverse() * fa_dir_sk).normalized()
			if cand.length_squared() > 0.5:
				axis_loc = cand
		var ref_up: Vector3 = Vector3(0.0, 1.0, 0.0) if absf(axis_loc.y) < 0.85 else Vector3(1.0, 0.0, 0.0)
		var ax_x: Vector3 = ref_up.cross(axis_loc).normalized()
		var ax_y: Vector3 = axis_loc.cross(ax_x).normalized()
		var ring_basis_loc: Basis = Basis(ax_x, ax_y, axis_loc)
		var wr := WristRing.new()
		wr.bone_idx = bi
		wr.parent_idx = par_i
		wr.name = bname
		wr.rest_local = par_rest.affine_inverse() * br_rest
		wr.ring_basis_loc = ring_basis_loc
		wr.ring_basis_loc_inv = ring_basis_loc.inverse()
		wr.com_ring = Vector3(-0.0064 if is_left else 0.0064, 0.0073, 0.0047)
		wr.anim_gp = br_rest
		wr.parent_gp = par_rest
		_wrist_rings.append(wr)


func _register_tail_capsules(skel: Skeleton3D) -> void:
	var start_bi: int = skel.find_bone("MidTailWeibaA01")
	if start_bi < 0:
		var n_b: int = skel.get_bone_count()
		for bi in range(n_b):
			var blow: String = skel.get_bone_name(bi).to_lower()
			if (blow.contains("tailweiba") or blow.contains("tailroot") or (blow.contains("tail") and not blow.contains("cloth"))) and blow.ends_with("01"):
				start_bi = bi
				break
	if start_bi < 0:
		return

	var n_bones: int = skel.get_bone_count()
	var t_bones: Array[int] = [start_bi]
	var cur: int = start_bi
	for _step in range(24):
		var next_b: int = -1
		for bi in range(n_bones):
			if skel.get_bone_parent(bi) == cur:
				var bn: String = skel.get_bone_name(bi).to_lower()
				if bn.contains("tail") or bn.contains("weiba"):
					next_b = bi
					break
		if next_b < 0:
			break
		t_bones.append(next_b)
		cur = next_b

	var m: int = t_bones.size()
	if m < 3:
		return

	var is_fluffy_weiba: bool = skel.get_bone_name(start_bi).to_lower().contains("weiba")
	var node_radii := PackedFloat32Array()
	node_radii.resize(m)
	for i in range(m):
		var u: float = float(i) / float(m - 1)
		if is_fluffy_weiba:
			if u <= 0.20:
				node_radii[i] = lerpf(0.095, 0.142, u / 0.20)
			elif u <= 0.40:
				node_radii[i] = lerpf(0.142, 0.158, (u - 0.20) / 0.20)
			elif u <= 0.60:
				node_radii[i] = lerpf(0.158, 0.146, (u - 0.40) / 0.20)
			elif u <= 0.80:
				node_radii[i] = lerpf(0.146, 0.112, (u - 0.60) / 0.20)
			else:
				node_radii[i] = lerpf(0.112, 0.072, (u - 0.80) / 0.20)
		else:
			node_radii[i] = 0.042 + 0.036 * sin(u * PI)

	var sim_map_ci := PackedInt32Array()
	var sim_map_k := PackedInt32Array()
	sim_map_ci.resize(m)
	sim_map_k.resize(m)
	for i in range(m):
		sim_map_ci[i] = -1
		sim_map_k[i] = -1
		var tb: int = t_bones[i]
		for ci in range(_chains.size()):
			var idx_in: int = _chains[ci].bone_indices.find(tb)
			if idx_in >= 0:
				sim_map_ci[i] = ci
				sim_map_k[i] = idx_in
				break

	for i in range(m - 1):
		var p0_r: Vector3 = skel.get_bone_global_rest(t_bones[i]).origin
		var p1_r: Vector3 = skel.get_bone_global_rest(t_bones[i + 1]).origin
		var tc := TailCapsule.new()
		tc.b0 = t_bones[i]
		tc.b1 = t_bones[i + 1]
		tc.sim_ci0 = sim_map_ci[i]
		tc.sim_k0 = sim_map_k[i]
		tc.sim_ci1 = sim_map_ci[i + 1]
		tc.sim_k1 = sim_map_k[i + 1]
		tc.is_tip_ext = false
		tc.sr = node_radii[i]
		tc.er = node_radii[i + 1]
		tc.dr = tc.er - tc.sr
		tc.max_r = maxf(tc.sr, tc.er)
		tc.anim_p0_sk = p0_r
		tc.anim_p1_sk = p1_r
		tc.p0_sk = p0_r
		tc.p1_sk = p1_r
		_tail_capsules.append(tc)

	var p_prev_r: Vector3 = skel.get_bone_global_rest(t_bones[m - 2]).origin
	var p_last_r: Vector3 = skel.get_bone_global_rest(t_bones[m - 1]).origin
	var tip_dir_r: Vector3 = (p_last_r - p_prev_r).normalized() if p_last_r.distance_squared_to(p_prev_r) > 1e-6 else Vector3(0.0, 0.0, -1.0)
	var tip_len: float = 0.055 if is_fluffy_weiba else 0.035
	var tc_tip := TailCapsule.new()
	tc_tip.b0 = t_bones[m - 1]
	tc_tip.b1 = t_bones[m - 2]
	tc_tip.sim_ci0 = sim_map_ci[m - 1]
	tc_tip.sim_k0 = sim_map_k[m - 1]
	tc_tip.sim_ci1 = sim_map_ci[m - 2]
	tc_tip.sim_k1 = sim_map_k[m - 2]
	tc_tip.is_tip_ext = true
	tc_tip.tip_ext_len = tip_len
	tc_tip.sr = node_radii[m - 1]
	tc_tip.er = 0.036 if is_fluffy_weiba else 0.022
	tc_tip.dr = tc_tip.er - tc_tip.sr
	tc_tip.max_r = maxf(tc_tip.sr, tc_tip.er)
	tc_tip.anim_p0_sk = p_last_r
	tc_tip.anim_p1_sk = p_last_r + tip_dir_r * tip_len
	tc_tip.p0_sk = tc_tip.anim_p0_sk
	tc_tip.p1_sk = tc_tip.anim_p1_sk
	_tail_capsules.append(tc_tip)


func _update_tail_capsules_anim(skel: Skeleton3D) -> void:
	for tc in _tail_capsules:
		if tc.is_tip_ext:
			var p_last: Vector3 = skel.get_bone_global_pose(tc.b0).origin
			var p_prev: Vector3 = skel.get_bone_global_pose(tc.b1).origin
			var dv: Vector3 = p_last - p_prev
			var ddir: Vector3 = dv.normalized() if dv.length_squared() > 1e-6 else _spine1_back_sk
			var p_tip: Vector3 = p_last + ddir * tc.tip_ext_len
			tc.anim_p0_sk = p_last
			tc.anim_p1_sk = p_tip
			tc.p0_sk = p_last
			tc.p1_sk = p_tip
		else:
			var p0: Vector3 = skel.get_bone_global_pose(tc.b0).origin
			var p1: Vector3 = skel.get_bone_global_pose(tc.b1).origin
			tc.anim_p0_sk = p0
			tc.anim_p1_sk = p1
			tc.p0_sk = p0
			tc.p1_sk = p1


func _sync_tail_capsules_from_sim() -> void:
	var n_tc: int = _tail_capsules.size()
	if n_tc == 0:
		return
	var c_sum: Vector3 = Vector3.ZERO
	var tmin_x: float = 1e9
	var tmin_y: float = 1e9
	var tmin_z: float = 1e9
	var tmax_x: float = -1e9
	var tmax_y: float = -1e9
	var tmax_z: float = -1e9
	for i in range(n_tc):
		var tc: TailCapsule = _tail_capsules[i]
		var ci0: int = tc.sim_ci0
		var ci1: int = tc.sim_ci1
		var p0: Vector3
		var p1: Vector3
		if tc.is_tip_ext:
			var p_last: Vector3 = _chains[ci0].pos[tc.sim_k0] if ci0 >= 0 else tc.anim_p0_sk
			if ci1 < 0:
				p0 = p_last
				p1 = p_last + (tc.anim_p1_sk - tc.anim_p0_sk)
			else:
				var p_prev: Vector3 = _chains[ci1].pos[tc.sim_k1]
				var dv: Vector3 = p_last - p_prev
				var ddir: Vector3 = dv.normalized() if dv.length_squared() > 1e-6 else _spine1_back_sk
				p0 = p_last
				p1 = p_last + ddir * tc.tip_ext_len
		else:
			p0 = _chains[ci0].pos[tc.sim_k0] if ci0 >= 0 else tc.anim_p0_sk
			p1 = _chains[ci1].pos[tc.sim_k1] if ci1 >= 0 else tc.anim_p1_sk
		tc.p0_sk = p0
		tc.p1_sk = p1
		var ab: Vector3 = p1 - p0
		var ab2: float = ab.length_squared()
		tc.ab_sk = ab
		tc.ab_len2 = ab2
		tc.inv_ab_len2 = (1.0 / ab2) if ab2 > 1e-8 else 0.0
		tc.mid_sk = (p0 + p1) * 0.5
		var mr: float = tc.max_r
		tc.bound_r = sqrt(ab2) * 0.5 + mr
		var x0: float = minf(p0.x, p1.x) - mr
		var y0: float = minf(p0.y, p1.y) - mr
		var z0: float = minf(p0.z, p1.z) - mr
		var x1: float = maxf(p0.x, p1.x) + mr
		var y1: float = maxf(p0.y, p1.y) + mr
		var z1: float = maxf(p0.z, p1.z) + mr
		tc.min_sk = Vector3(x0, y0, z0)
		tc.max_sk = Vector3(x1, y1, z1)
		if x0 < tmin_x: tmin_x = x0
		if y0 < tmin_y: tmin_y = y0
		if z0 < tmin_z: tmin_z = z0
		if x1 > tmax_x: tmax_x = x1
		if y1 > tmax_y: tmax_y = y1
		if z1 > tmax_z: tmax_z = z1
		c_sum += tc.mid_sk
	_tail_aabb_min = Vector3(tmin_x, tmin_y, tmin_z)
	_tail_aabb_max = Vector3(tmax_x, tmax_y, tmax_z)
	var tc_center: Vector3 = c_sum / float(n_tc)
	var max_r: float = 0.0
	for i in range(n_tc):
		var tc: TailCapsule = _tail_capsules[i]
		max_r = maxf(max_r, tc_center.distance_to(tc.mid_sk) + tc.bound_r)
	_tail_bound_center = tc_center
	_tail_bound_radius = max_r


func _build_cloak_constraints() -> void:
	var n_clk: int = _cloak_chain_indices.size()
	if n_clk < 2:
		return

	for wing_panel in ["wing_l", "wing_r"]:
		var strands: Array[Vector2i] = []
		for ci in _cloak_chain_indices:
			var ch: ClothChain = _chains[ci]
			if ch.cloak_panel != wing_panel:
				continue
			var rlow: String = ch.root_name.to_lower()
			var ord_v: int = 0 if rlow.contains("cloaka") else (1 if rlow.contains("cloakb") else 2)
			strands.append(Vector2i(ord_v, ci))
		strands.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x < b.x)
		for i in range(strands.size() - 1):
			var ca: int = strands[i].y
			var cb: int = strands[i + 1].y
			var ra: Array[Vector3] = _chains[ca].rest_positions
			var rb: Array[Vector3] = _chains[cb].rest_positions
			for ka in range(1, ra.size()):
				var best_kb: int = -1
				var best_d: float = 0.34
				for kb in range(1, rb.size()):
					var d: float = ra[ka].distance_to(rb[kb])
					if d < best_d:
						best_d = d
						best_kb = kb
				if best_kb >= 1 and best_d > 0.02:
					var wlk := WingLink.new()
					wlk.a = ca
					wlk.b = cb
					wlk.ka = ka
					wlk.kb = best_kb
					wlk.rest_dist = best_d
					wlk.min_d = best_d * 0.90
					wlk.max_d = best_d * 1.10
					_cloak_wing_links.append(wlk)

	for i in range(n_clk):
		var ca: int = _cloak_chain_indices[i]
		var ch_a: ClothChain = _chains[ca]
		var ra: Array[Vector3] = ch_a.rest_positions
		for j in range(i + 1, n_clk):
			var cb: int = _cloak_chain_indices[j]
			var ch_b: ClothChain = _chains[cb]
			if ch_a.cloak_panel == ch_b.cloak_panel:
				continue
			var rb: Array[Vector3] = ch_b.rest_positions
			var rest_min_d: float = 999.0
			for sa in range(ra.size() - 1):
				for sb in range(rb.size() - 1):
					var st_r: Vector2 = _closest_seg_seg_params(ra[sa], ra[sa + 1], rb[sb], rb[sb + 1])
					var dr: float = ra[sa].lerp(ra[sa + 1], st_r.x).distance_to(rb[sb].lerp(rb[sb + 1], st_r.y))
					rest_min_d = minf(rest_min_d, dr)
			var outer_c: int = ca if ch_a.cloak_layer >= ch_b.cloak_layer else cb
			var inner_c: int = cb if ch_a.cloak_layer >= ch_b.cloak_layer else ca
			var outer_l: int = maxi(ch_a.cloak_layer, ch_b.cloak_layer)
			var inner_l: int = mini(ch_a.cloak_layer, ch_b.cloak_layer)
			var is_mid_rear: bool = (outer_l == 3 and inner_l == 2)
			var is_rear_rear: bool = (outer_l == 2 and inner_l == 2)
			var is_wing_outer: bool = (inner_l == 1 and outer_l >= 2)
			var nom_r: float = 0.115 if is_mid_rear else (0.105 if is_rear_rear else (0.082 if is_wing_outer else 0.072))
			var eff_r: float = minf(nom_r, maxf(0.024, rest_min_d - 0.008))
			var ch_out: ClothChain = _chains[outer_c]
			var ch_in: ClothChain = _chains[inner_c]
			var same_side: bool = (ch_out.cloak_side != 0 and ch_out.cloak_side == ch_in.cloak_side)
			var pp := CloakPanelPair.new()
			pp.a = outer_c
			pp.b = inner_c
			pp.min_r = eff_r
			pp.min_r2 = eff_r * eff_r
			pp.is_mid_rear = is_mid_rear
			pp.is_rear_rear = is_rear_rear
			pp.is_wing_outer = is_wing_outer
			pp.outer_layer = outer_l
			pp.inner_layer = inner_l
			pp.start_ka_wo = 2 if (ch_out.cloak_decouple_mode == 1 and same_side) else 1
			pp.start_sb = 1 if (ch_in.cloak_decouple_mode == 2 and same_side) else (-1 if ch_in.parent_is_cloak else 0)
			pp.seg_lo_mr = -1 if ch_out.parent_is_cloak else 0
			if is_mid_rear:
				pp.best_lift_e.resize(ch_out.n_pts)
				pp.best_lift_e.fill(0.0)
			_cloak_panel_pairs.append(pp)

	_cloak_panel_pairs.sort_custom(func(p1: CloakPanelPair, p2: CloakPanelPair) -> bool:
		return (p1.inner_layer * 10 + p1.outer_layer) < (p2.inner_layer * 10 + p2.outer_layer)
	)


func _register_cloak_upper_guards(skel: Skeleton3D) -> void:
	if _spine1_bone_idx < 0:
		return
	var sim_roots: Dictionary = {}
	for ci in _cloak_chain_indices:
		sim_roots[_chains[ci].bone_indices[0]] = ci

	var n_bones: int = skel.get_bone_count()
	for bi in range(n_bones):
		var blow: String = skel.get_bone_name(bi).to_lower()
		var is_mid: bool = blow.contains("clothcloake01")
		var is_rear: bool = blow.contains("clothcloakd01")
		if not (is_mid or is_rear) or sim_roots.has(bi):
			continue
		var par_i: int = skel.get_bone_parent(bi)
		if par_i < 0:
			continue
		var side: int = 0 if is_mid else (1 if blow.begins_with("left") else -1)
		var g_bones: Array[int] = [bi]
		var g_rpos: Array[Vector3] = [skel.get_bone_rest(bi).origin]
		var cur: int = bi
		var found_sim_root: bool = false
		for _step in range(8):
			var next_b: int = -1
			for cj in range(n_bones):
				if skel.get_bone_parent(cj) == cur:
					next_b = cj
					break
			if next_b < 0:
				break
			g_bones.append(next_b)
			g_rpos.append(skel.get_bone_rest(next_b).origin)
			cur = next_b
			if sim_roots.has(cur):
				found_sim_root = true
				break
		if not found_sim_root or g_bones.size() < 3:
			continue
		var desc_ids: Array[int] = []
		var desc_pars: Array[int] = []
		var desc_rp: Array[Vector3] = []
		var q: Array[int] = [g_bones[g_bones.size() - 1]]
		while not q.is_empty():
			var cb: int = q.pop_front()
			for cj in range(n_bones):
				if skel.get_bone_parent(cj) == cb:
					desc_ids.append(cj)
					desc_pars.append(cb)
					desc_rp.append(skel.get_bone_rest(cj).origin)
					q.append(cj)
		var gu := CloakUpperGuard.new()
		gu.parent_idx = par_i
		gu.guard_bones.resize(g_bones.size())
		for gk in range(g_bones.size()):
			gu.guard_bones[gk] = g_bones[gk]
		gu.guard_rest_pos = g_rpos
		gu.descendants.resize(desc_ids.size())
		gu.desc_parents.resize(desc_ids.size())
		for dk in range(desc_ids.size()):
			gu.descendants[dk] = desc_ids[dk]
			gu.desc_parents[dk] = desc_pars[dk]
		gu.desc_rest_pos = desc_rp
		gu.is_mid = is_mid
		gu.side = side
		gu.smooth_angs.resize(g_bones.size() - 1)
		gu.smooth_angs.fill(0.0)
		_cloak_upper_guards.append(gu)


func _apply_cloak_upper_guards(skel: Skeleton3D, dt: float) -> void:
	if _cloak_upper_guards.is_empty() or _tail_capsules.is_empty() or _spine1_bone_idx < 0:
		return
	var s_back: Vector3 = _spine1_back_sk
	var s_left: Vector3 = _spine1_left_sk
	var sm_up: float = (1.0 - exp(-dt * 24.0)) if dt > 0.0 else 1.0
	var sm_dn: float = (1.0 - exp(-dt * 12.0)) if dt > 0.0 else 1.0

	for g in _cloak_upper_guards:
		var n_g: int = g.guard_bones.size()
		var cur_gps: Array[Transform3D] = []
		cur_gps.resize(n_g)
		var run_gp: Transform3D = skel.get_bone_global_pose(g.parent_idx)
		for i in range(n_g):
			var bi: int = g.guard_bones[i]
			run_gp = run_gp * Transform3D(Basis(skel.get_bone_pose_rotation(bi)), g.guard_rest_pos[i])
			cur_gps[i] = run_gp

		var hinge_ax: Vector3 = s_left if g.is_mid else (s_left * 0.72 - s_back * (float(g.side) * 0.69)).normalized()
		var pad_r: float = 0.028 if g.is_mid else 0.024

		for j in range(n_g - 1):
			var piv: Vector3 = cur_gps[j].origin
			var max_req_ang: float = 0.0
			var share: float = 0.45 if j < n_g - 2 else 0.90
			for m in range(j + 1, n_g):
				var p_node: Vector3 = cur_gps[m].origin
				var p_mid: Vector3 = (cur_gps[m - 1].origin + p_node) * 0.5
				var probes: Array[Vector3] = [p_node, p_mid]
				if g.is_mid and m >= 2:
					probes.append(p_node + s_left * 0.085)
					probes.append(p_node - s_left * 0.085)
				for probe in probes:
					var lever: float = maxf(probe.distance_to(piv), 0.08)
					var max_pen: float = 0.0
					for tc in _tail_capsules:
						var ab: Vector3 = tc.anim_p1_sk - tc.anim_p0_sk
						var ab2: float = ab.length_squared()
						var u: float = clampf((probe - tc.anim_p0_sk).dot(ab) / ab2, 0.0, 1.0) if ab2 > 1e-8 else 0.0
						var r_req: float = lerpf(tc.sr, tc.er, u) + pad_r
						var d: float = probe.distance_to(tc.anim_p0_sk + ab * u)
						if d < r_req:
							max_pen = maxf(max_pen, r_req - d)
					if max_pen > 1e-4:
						max_req_ang = maxf(max_req_ang, clampf((max_pen / lever) * share, 0.0, deg_to_rad(22.0)))

			var prev_ang: float = g.smooth_angs[j]
			var a_s: float = sm_up if max_req_ang > prev_ang else sm_dn
			var cur_ang: float = lerpf(prev_ang, max_req_ang, a_s)
			g.smooth_angs[j] = cur_ang
			if cur_ang > 1e-4:
				var rot_b: Basis = Basis(hinge_ax, cur_ang)
				cur_gps[j] = Transform3D((rot_b * cur_gps[j].basis).orthonormalized(), piv)
				for m2 in range(j + 1, n_g):
					var bi2: int = g.guard_bones[m2]
					cur_gps[m2] = cur_gps[m2 - 1] * Transform3D(Basis(skel.get_bone_pose_rotation(bi2)), g.guard_rest_pos[m2])

		for i in range(n_g):
			skel.set_bone_global_pose(g.guard_bones[i], cur_gps[i])
		for dk in range(g.descendants.size()):
			var di: int = g.descendants[dk]
			var dp: int = g.desc_parents[dk]
			skel.set_bone_global_pose(di, skel.get_bone_global_pose(dp) * Transform3D(Basis(skel.get_bone_pose_rotation(di)), g.desc_rest_pos[dk]))


func _build_self_collision_pairs() -> void:
	var has_tail_caps: bool = not _tail_capsules.is_empty()
	var eligible: Array[int] = []
	for ci in range(_chains.size()):
		var ch: ClothChain = _chains[ci]
		if (ch.group_id == GRP_HAIR and not ch.is_front_hair) or ch.group_id == GRP_CLOTH or ch.group_id == GRP_TAIL:
			eligible.append(ci)
	var n: int = eligible.size()
	for i in range(n):
		var ca: int = eligible[i]
		var ch_a: ClothChain = _chains[ca]
		var ra: Array[Vector3] = ch_a.rest_positions
		var mid_a: Vector3 = ra[ra.size() / 2]
		for j in range(i + 1, n):
			var cb: int = eligible[j]
			var ch_b: ClothChain = _chains[cb]
			var rb: Array[Vector3] = ch_b.rest_positions
			var mid_b: Vector3 = rb[rb.size() / 2]
			if ch_a.is_cloak and ch_b.is_cloak:
				continue
			if has_tail_caps and ((ch_a.is_cloak and ch_b.group_id == GRP_TAIL) or (ch_b.is_cloak and ch_a.group_id == GRP_TAIL)):
				continue
			if ch_a.group_id == GRP_CLOTH and ch_b.group_id == GRP_CLOTH and ch_a.node_name == ch_b.node_name:
				continue
			var root_d: float = ra[0].distance_to(rb[0])
			var mid_d: float = mid_a.distance_to(mid_b)
			if root_d > 0.03 and mid_d < 0.55:
				var nom_r: float = clampf((ch_a.radius + ch_b.radius) * 0.90, 0.020, 0.055)
				var rest_min_d: float = 999.0
				for ka in range(1, ra.size()):
					for kb in range(1, rb.size()):
						rest_min_d = minf(rest_min_d, ra[ka].distance_to(rb[kb]))
				var eff_r: float = minf(nom_r, maxf(0.0, rest_min_d - 0.004))
				if eff_r >= 0.012:
					var sp := SelfColPair.new()
					sp.a = ca
					sp.b = cb
					sp.min_r = eff_r
					sp.min_r2 = eff_r * eff_r
					_self_col_pairs.append(sp)


func _build_skirt_lateral_links(skel: Skeleton3D) -> void:
	var skirt_idxs: Array[int] = []
	for ci in _skirt_chain_indices:
		var rlow: String = _chains[ci].root_name.to_lower()
		if rlow.contains("sleeve") or rlow.contains("ribbon") or rlow.contains("bell") or rlow.contains("bow") or rlow.contains("tassel") or rlow.contains("collar") or rlow.contains("strap"):
			continue
		skirt_idxs.append(ci)
	if skirt_idxs.size() < 3:
		return

	var by_comp: Dictionary = {}
	for ci in skirt_idxs:
		var key: String = _chains[ci].node_name
		if key == "":
			key = "skirt_default"
		if not by_comp.has(key):
			by_comp[key] = []
		(by_comp[key] as Array).append(ci)

	var primary_key: String = ""
	var primary_cnt: int = 0
	for k_v in by_comp.keys():
		var cnt: int = (by_comp[k_v] as Array).size()
		if cnt > primary_cnt:
			primary_cnt = cnt
			primary_key = String(k_v)

	if primary_key != "":
		var merged_keys: Array[String] = []
		for k_v in by_comp.keys():
			var ks: String = String(k_v)
			if ks != primary_key and (by_comp[ks] as Array).size() < 4:
				for ci_m in by_comp[ks]:
					(by_comp[primary_key] as Array).append(ci_m)
				merged_keys.append(ks)
		for mk in merged_keys:
			by_comp.erase(mk)

	for key in by_comp.keys():
		var idxs: Array = by_comp[key]
		if idxs.size() < 3:
			continue
		var center: Vector3 = Vector3.ZERO
		for ci_v in idxs:
			center += _chains[int(ci_v)].rest_positions[0]
		center /= float(idxs.size())

		var ring: Array[Vector2] = []
		for ci_v in idxs:
			var ci: int = int(ci_v)
			var d: Vector3 = _chains[ci].rest_positions[0] - center
			ring.append(Vector2(atan2(d.x, d.z), float(ci)))
		ring.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)

		var n_ring: int = ring.size()
		for i in range(n_ring):
			var c_a: int = int(ring[i].y)
			var c_b: int = int(ring[(i + 1) % n_ring].y)
			var ch_a: ClothChain = _chains[c_a]
			var ch_b: ClothChain = _chains[c_b]
			var rps_a: Array[Vector3] = ch_a.rest_positions
			var rps_b: Array[Vector3] = ch_b.rest_positions
			var dec_a: bool = ch_a.decouple_hips_idx >= 0
			var dec_b: bool = ch_b.decouple_hips_idx >= 0
			if dec_a or dec_b:
				if (rps_a[0].z - center.z) * (rps_b[0].z - center.z) < 0.0:
					continue
			var leg_list: Array[int] = []
			for lci in ch_a.collider_indices:
				if _colliders[lci].is_leg and not leg_list.has(lci):
					leg_list.append(lci)
			for lci in ch_b.collider_indices:
				if _colliders[lci].is_leg and not leg_list.has(lci):
					leg_list.append(lci)
			for lci in _leg_collider_indices:
				if not leg_list.has(lci):
					leg_list.append(lci)
			var leg_cols := PackedInt32Array()
			leg_cols.resize(leg_list.size())
			for li in range(leg_list.size()):
				leg_cols[li] = leg_list[li]

			for ka in range(1, rps_a.size()):
				var best_kb: int = -1
				var best_dy: float = 0.14
				if rps_a.size() == rps_b.size() and absf(rps_a[ka].y - rps_b[ka].y) < 0.10:
					best_kb = ka
				else:
					for kb in range(1, rps_b.size()):
						var dy: float = absf(rps_a[ka].y - rps_b[kb].y)
						if dy < best_dy:
							best_dy = dy
							best_kb = kb
				if best_kb < 1:
					continue
				var rd: float = rps_a[ka].distance_to(rps_b[best_kb])
				if rd > 0.015 and rd < 0.42:
					var edge_pads := PackedFloat32Array()
					edge_pads.resize(leg_cols.size())
					for lji in range(leg_cols.size()):
						var lcol: ClothCollider = _colliders[leg_cols[lji]]
						var lbt: Transform3D = skel.get_bone_global_rest(lcol.bone_idx)
						var lcp0: Vector3 = lbt * lcol.p0_local
						var lcp1: Vector3 = lbt * lcol.p1_local
						var st_r: Vector2 = _closest_seg_seg_params(rps_a[ka], rps_b[best_kb], lcp0, lcp1)
						var pe_r: Vector3 = rps_a[ka].lerp(rps_b[best_kb], st_r.x)
						var pc_r: Vector3 = lcp0.lerp(lcp1, st_r.y)
						var col_r_rest: float = lerpf(lcol.sr, lcol.er, st_r.y)
						var rest_gap: float = pe_r.distance_to(pc_r) - col_r_rest
						var base_ep: float = clampf(rest_gap - 0.001, 0.003, 0.014)
						edge_pads[lji] = maxf(base_ep, 0.020) if (dec_a and dec_b) else base_ep
					var slk := SkirtLink.new()
					slk.a = c_a
					slk.b = c_b
					slk.ka = ka
					slk.kb = best_kb
					slk.rest_dist = rd
					slk.is_dec_pair = (dec_a and dec_b)
					slk.leg_cols = leg_cols
					slk.edge_pads = edge_pads
					_skirt_links.append(slk)


func reset_simulation() -> void:
	_initialized = false
	_accum = 0.0
	_sim_elapsed_dt = 0.0
	_smooth_vel_w = Vector3.ZERO
	_smooth_acc_w = Vector3.ZERO
	_smooth_dq_sk = Quaternion.IDENTITY
	_spine1_omega_sk = Vector3.ZERO
	_spine1_vel_sk = Vector3.ZERO
	for g in _cloak_shoulder_guards:
		g.smooth_off_s1 = Vector3.ZERO
		g.smooth_dq_s1 = Quaternion.IDENTITY
	for gu in _cloak_upper_guards:
		gu.smooth_angs.fill(0.0)
	for sb in _soft_busts:
		sb.disp = Vector3.ZERO
		sb.prev_disp = Vector3.ZERO
		sb.vel = Vector3.ZERO
		sb.smooth_vel_w = Vector3.ZERO
		sb.smooth_acc_w = Vector3.ZERO


func _eval_anchor_blend_poses(ch: ClothChain, skel: Skeleton3D, out_poses: Array[Transform3D], out_pts: Array[Vector3]) -> void:
	var ab_list: Array[AnchorBlendEntry] = ch.anchor_blend
	var n_bones: int = ch.n_bones
	var n_ab: int = ab_list.size()
	for k in range(n_bones):
		var pos_sum: Vector3 = Vector3.ZERO
		var qx: float = 0.0
		var qy: float = 0.0
		var qz: float = 0.0
		var qw: float = 0.0
		var q_ref: Quaternion = Quaternion.IDENTITY
		for ai in range(n_ab):
			var abe: AnchorBlendEntry = ab_list[ai]
			var w: float = abe.w
			var gp_i: Transform3D = skel.get_bone_global_pose(abe.bone_idx) * abe.local_rest[k]
			pos_sum += gp_i.origin * w
			var qi: Quaternion = gp_i.basis.get_rotation_quaternion().normalized()
			if ai == 0:
				q_ref = qi
			elif q_ref.dot(qi) < 0.0:
				qi = -qi
			qx += qi.x * w
			qy += qi.y * w
			qz += qi.z * w
			qw += qi.w * w
		var q_len: float = sqrt(qx * qx + qy * qy + qz * qz + qw * qw)
		var q_fin: Quaternion = Quaternion(qx / q_len, qy / q_len, qz / q_len, qw / q_len) if q_len > 1e-6 else q_ref
		var gp_f: Transform3D = Transform3D(Basis(q_fin).orthonormalized(), pos_sum)
		out_poses[k] = gp_f
		out_pts[k] = pos_sum


func _process_modification_with_delta(delta: float) -> void:
	if _chains.is_empty() and _wrist_rings.is_empty() and _soft_busts.is_empty():
		return
	var skel: Skeleton3D = get_skeleton()
	if skel == null:
		return
	if not simulation_enabled:
		_apply_cloak_shoulder_guards(skel, 0.0)
		for ch in _chains:
			if ch.decouple_hips_idx >= 0 or not ch.anchor_blend.is_empty():
				if not ch.anchor_blend.is_empty():
					_eval_anchor_blend_poses(ch, skel, ch.anim_poses, ch.anim_pos)
				else:
					var hips_gp: Transform3D = skel.get_bone_global_pose(ch.decouple_hips_idx)
					for k in range(ch.n_bones):
						ch.anim_poses[k] = hips_gp * ch.hips_local_rest[k]
				for k in range(ch.n_bones):
					skel.set_bone_global_pose(ch.bone_indices[k], ch.anim_poses[k])
		for wr in _wrist_rings:
			skel.set_bone_global_pose(wr.bone_idx, skel.get_bone_global_pose(wr.parent_idx) * wr.rest_local)
		for sb in _soft_busts:
			skel.set_bone_global_pose(sb.bone_idx, skel.get_bone_global_pose(sb.parent_idx) * sb.rest_local)
			sb.disp = Vector3.ZERO
			sb.prev_disp = Vector3.ZERO
			sb.vel = Vector3.ZERO
		return

	var frame_dt: float = clampf(delta, 0.0005, 0.05)
	var cur_xform: Transform3D = skel.get_global_transform_interpolated()
	var cur_basis_inv: Basis = cur_xform.basis.inverse()

	# 1. Compute live Spine1 torso frame & animated tail capsules FIRST, then apply cloak guards
	if _spine1_bone_idx >= 0:
		var s1_live: Transform3D = skel.get_bone_global_pose(_spine1_bone_idx)
		_spine1_origin_sk = s1_live.origin
		_spine1_basis_sk = s1_live.basis
		_spine1_up_sk = (s1_live.basis * _spine1_up_loc).normalized()
		_spine1_back_sk = (s1_live.basis * _spine1_back_loc).normalized()
		_spine1_left_sk = (s1_live.basis * _spine1_left_loc).normalized()
		var bh_tmp: Vector3 = Vector3(_spine1_back_sk.x, clampf(_spine1_back_sk.y, -0.35, 0.14), _spine1_back_sk.z)
		_spine1_back_horiz_sk = bh_tmp.normalized() if bh_tmp.length_squared() > 1e-4 else _spine1_back_sk
	_update_tail_capsules_anim(skel)
	_apply_cloak_shoulder_guards(skel, frame_dt)
	_apply_cloak_upper_guards(skel, frame_dt)

	# Update live collider geometry & precompute segment/AABB/reciprocal fields ONCE per frame
	for col in _colliders:
		var bt: Transform3D = skel.get_bone_global_pose(col.bone_idx)
		var p0: Vector3 = bt * col.p0_local
		var p1: Vector3 = bt * col.p1_local
		col.p0_sk = p0
		col.p1_sk = p1
		var ab: Vector3 = p1 - p0
		var ab2: float = ab.length_squared()
		col.ab_sk = ab
		col.ab_len2 = ab2
		var mr_c: float = maxf(col.sr, col.er)
		col.dr = col.er - col.sr
		col.max_r = mr_c
		if ab2 > 1e-8:
			var ab_len: float = sqrt(ab2)
			col.inv_ab_len2 = 1.0 / ab2
			col.ab_dir = ab / ab_len
			col.bound_r = ab_len * 0.5 + mr_c
		else:
			col.inv_ab_len2 = 0.0
			col.ab_dir = Vector3.DOWN
			col.bound_r = mr_c
		col.mid_sk = (p0 + p1) * 0.5
		col.min_sk = Vector3(minf(p0.x, p1.x) - mr_c, minf(p0.y, p1.y) - mr_c, minf(p0.z, p1.z) - mr_c)
		col.max_sk = Vector3(maxf(p0.x, p1.x) + mr_c, maxf(p0.y, p1.y) + mr_c, maxf(p0.z, p1.z) + mr_c)

	for ch in _chains:
		if ch.parent_bone_idx >= 0:
			ch.parent_origin_sk = skel.get_bone_global_pose(ch.parent_bone_idx).origin
		var n_bones: int = ch.n_bones
		var n_pts: int = ch.n_pts
		var anim_pts: Array[Vector3] = ch.anim_pos
		var anim_poses: Array[Transform3D] = ch.anim_poses
		var out_norms: Array[Vector3] = ch.out_norm
		var raw_out_norms: Array[Vector3] = ch.raw_out_norm

		if not ch.anchor_blend.is_empty():
			_eval_anchor_blend_poses(ch, skel, anim_poses, anim_pts)
		elif ch.decouple_hips_idx >= 0:
			var hips_gp: Transform3D = skel.get_bone_global_pose(ch.decouple_hips_idx)
			ch.hips_lat_sk = (hips_gp.basis * ch.hips_lat_local).normalized()
			for k in range(n_bones):
				var gp: Transform3D = hips_gp * ch.hips_local_rest[k]
				anim_poses[k] = gp
				anim_pts[k] = gp.origin
		elif ch.cloak_decouple_mode == 1 and ch.parent_bone_idx >= 0 and _spine1_bone_idx >= 0:
			var par_gp_c: Transform3D = skel.get_bone_global_pose(ch.parent_bone_idx)
			var side_c: float = float(ch.cloak_side)
			var is_mid_c: bool = ch.is_mid_cloak
			anim_pts[0] = par_gp_c * ch.cloak_root_local_origin
			anim_poses[0] = Transform3D(Basis.IDENTITY, anim_pts[0])
			var dr1: Vector3 = (Vector3.DOWN * 0.78 + _spine1_back_horiz_sk * 0.62).normalized() if is_mid_c else (_spine1_left_sk * (side_c * 0.22) + Vector3.DOWN * 0.79 + _spine1_back_horiz_sk * 0.56).normalized()
			var dr2: Vector3 = (Vector3.DOWN * 0.72 + _spine1_back_horiz_sk * 0.69).normalized() if is_mid_c else (_spine1_left_sk * (side_c * 0.24) + Vector3.DOWN * 0.82 + _spine1_back_horiz_sk * 0.52).normalized()
			for k in range(1, n_pts):
				anim_pts[k] = anim_pts[k - 1] + (dr1 if k == 1 else dr2) * ch.bone_lengths[k - 1]
				if k < n_bones:
					anim_poses[k] = Transform3D(Basis.IDENTITY, anim_pts[k])
		elif ch.cloak_decouple_mode == 2 and ch.parent_bone_idx >= 0:
			var par_gp_w: Transform3D = skel.get_bone_global_pose(ch.parent_bone_idx)
			for k in range(n_bones):
				var gp_w: Transform3D = par_gp_w * ch.cloak_par_local_rest[k]
				anim_poses[k] = gp_w
				anim_pts[k] = gp_w.origin
		else:
			for k in range(n_bones):
				var gp: Transform3D = skel.get_bone_global_pose(ch.bone_indices[k])
				anim_poses[k] = gp
				anim_pts[k] = gp.origin

		if ch.rib_ref_idx >= 0:
			var r_gp: Transform3D = skel.get_bone_global_pose(ch.rib_ref_idx)
			ch.rib_lat_sk = (r_gp.basis * ch.rib_lat_local).normalized()
			ch.rib_fwd_sk = (r_gp.basis * ch.rib_fwd_local).normalized()
		if ch.extend_end:
			var last_gp: Transform3D = anim_poses[n_bones - 1]
			anim_pts[n_pts - 1] = last_gp.origin + (last_gp.basis * ch.end_local_dir).normalized() * ch.end_length

		var is_dec_hips: bool = ch.decouple_hips_idx >= 0
		var last_rbi: int = -2
		var last_rb_basis: Basis = Basis.IDENTITY
		for k in range(n_pts):
			var rbi: int = ch.backstop_ref_bones[k]
			if rbi >= 0:
				if rbi != last_rbi:
					last_rbi = rbi
					last_rb_basis = skel.get_bone_global_pose(rbi).basis
				var raw_on: Vector3 = last_rb_basis * ch.backstop_local_norms[k]
				raw_out_norms[k] = raw_on
				if is_dec_hips:
					var h_on: Vector3 = Vector3(raw_on.x, 0.0, raw_on.z)
					if h_on.length_squared() > 1e-4:
						h_on = h_on.normalized()
					else:
						h_on = Vector3(0.0, 0.0, 1.0 if ch.is_front_tabard else -1.0)
					var pitch_fwd: float = clampf(-raw_on.y, 0.0, 0.85)
					var up_lift: float = lerpf(0.04, 0.26, smoothstep(0.15, 0.58, pitch_fwd)) if ch.is_front_tabard else lerpf(0.04, 0.22, smoothstep(0.15, 0.58, pitch_fwd))
					out_norms[k] = (h_on + Vector3.UP * up_lift).normalized()
				else:
					out_norms[k] = raw_on
			else:
				var ln: Vector3 = ch.backstop_local_norms[k]
				raw_out_norms[k] = ln
				out_norms[k] = ln

	for wr in _wrist_rings:
		var pgp_w: Transform3D = skel.get_bone_global_pose(wr.parent_idx)
		wr.parent_gp = pgp_w
		wr.anim_gp = pgp_w * wr.rest_local

	for sb in _soft_busts:
		var pgp_s: Transform3D = skel.get_bone_global_pose(sb.parent_idx)
		sb.parent_gp = pgp_s
		sb.apex_sk = pgp_s * sb.apex_in_parent
		sb.b_world_basis = (cur_xform.basis * pgp_s.basis * sb.rest_local.basis).orthonormalized()

	# 2. Check initialization or world teleport
	var teleported: bool = not _initialized
	if _initialized:
		var raw_dp_chk: Vector3 = cur_xform.origin - _prev_skel_xform.origin
		var cur_q_chk: Quaternion = cur_xform.basis.get_rotation_quaternion().normalized()
		var prev_q_chk: Quaternion = _prev_skel_xform.basis.get_rotation_quaternion().normalized()
		var rel_q_chk: Quaternion = (prev_q_chk.inverse() * cur_q_chk).normalized()
		if rel_q_chk.w < 0.0:
			rel_q_chk = -rel_q_chk
		if raw_dp_chk.length() > TELEPORT_DIST or rel_q_chk.get_angle() > TELEPORT_ANGLE_RAD:
			teleported = true

	if teleported:
		_accum = 0.0
		_sim_elapsed_dt = 0.0
		_smooth_vel_w = Vector3.ZERO
		_smooth_acc_w = Vector3.ZERO
		_smooth_dq_sk = Quaternion.IDENTITY
		_prev_skel_xform = cur_xform
		_prev_spine1_q_sk = _spine1_basis_sk.get_rotation_quaternion().normalized()
		_prev_spine1_origin_sk = _spine1_origin_sk
		_spine1_omega_sk = Vector3.ZERO
		_spine1_vel_sk = Vector3.ZERO
		for ch in _chains:
			var pts: Array[Vector3] = ch.pos
			var s_pts: Array[Vector3] = ch.sim_pos
			var ps_pts: Array[Vector3] = ch.prev_sim_pos
			var vels: Array[Vector3] = ch.vel
			var anim_pts: Array[Vector3] = ch.anim_pos
			ch.prev_root = anim_pts[0]
			for k in range(ch.n_pts):
				if ch.decouple_hips_idx >= 0 and k > 0:
					var out_t: Vector3 = ch.out_norm[k]
					var init_d: Vector3 = (Vector3.DOWN + Vector3(out_t.x, 0.0, out_t.z) * 0.25).normalized()
					pts[k] = pts[k - 1] + init_d * ch.bone_lengths[k - 1]
				else:
					pts[k] = anim_pts[k]
				s_pts[k] = pts[k]
				ps_pts[k] = pts[k]
				vels[k] = Vector3.ZERO
		for _t_iter in range(SUB_ITERATIONS_ACTIVE):
			for ch in _chains:
				_project_chain_colliders(ch, false)
			_project_skirt_edges_vs_legs(false)
			_sync_tail_capsules_from_sim()
			_project_cloak_vs_tail(false, 0.65)
			_solve_cloak_panel_separation(false, 0.45)
		for ch in _chains:
			for k in range(ch.n_pts):
				ch.sim_pos[k] = ch.pos[k]
				ch.prev_sim_pos[k] = ch.pos[k]
			_apply_chain_to_skeleton(ch, skel)
		for wr in _wrist_rings:
			wr.prev_wrist_w = cur_xform * wr.anim_gp.origin
			wr.smooth_vel_w = Vector3.ZERO
			wr.smooth_acc_w = Vector3.ZERO
			wr.off = Vector3.ZERO
			wr.prev_off = Vector3.ZERO
			wr.vel_off = Vector3.ZERO
			wr.rot = Vector3.ZERO
			wr.prev_rot = Vector3.ZERO
			wr.vel_rot = Vector3.ZERO
		for sb in _soft_busts:
			sb.prev_world = cur_xform * sb.apex_sk
			sb.smooth_vel_w = Vector3.ZERO
			sb.smooth_acc_w = Vector3.ZERO
			sb.disp = Vector3.ZERO
			sb.prev_disp = Vector3.ZERO
			sb.vel = Vector3.ZERO
			_apply_soft_bust_to_skeleton(sb, skel, 1.0)
		_initialized = true
		return

	# 3. Fixed-step XPBD Accumulator (60Hz in Full, 30Hz in Lite)
	var step_dt: float = FIXED_DT * 2.0 if quality_level <= 1 else FIXED_DT
	_accum += frame_dt
	_sim_elapsed_dt += frame_dt
	var steps_to_run: int = mini(int(_accum / step_dt), 2)
	if steps_to_run > 0:
		_accum = fmod(_accum, step_dt)
		var eff_elapsed: float = maxf(_sim_elapsed_dt, step_dt)
		var raw_dp_w: Vector3 = cur_xform.origin - _prev_skel_xform.origin
		var cur_q: Quaternion = cur_xform.basis.get_rotation_quaternion().normalized()
		var prev_q: Quaternion = _prev_skel_xform.basis.get_rotation_quaternion().normalized()
		var rel_q: Quaternion = (prev_q.inverse() * cur_q).normalized()
		if rel_q.w < 0.0:
			rel_q = -rel_q
		var raw_ang: float = rel_q.get_angle()

		var inst_vel_w: Vector3 = (raw_dp_w / eff_elapsed).limit_length(5.5)
		var prev_vel_w: Vector3 = _smooth_vel_w
		_smooth_vel_w = _smooth_vel_w.lerp(inst_vel_w, 0.55)
		var raw_acc_w: Vector3 = ((_smooth_vel_w - prev_vel_w) / eff_elapsed).limit_length(14.0)
		_smooth_acc_w = _smooth_acc_w.lerp(raw_acc_w, 0.55)
		var root_vel_sk: Vector3 = cur_basis_inv * _smooth_vel_w
		var root_acc_sk: Vector3 = cur_basis_inv * _smooth_acc_w

		var step_ang: float = raw_ang / float(steps_to_run)
		var max_ang: float = deg_to_rad(720.0) * FIXED_DT
		var dq_sk: Quaternion = Quaternion.IDENTITY
		if raw_ang > 1e-5:
			dq_sk = Quaternion.IDENTITY.slerp(rel_q, minf(step_ang, max_ang) / raw_ang).normalized()
		_smooth_dq_sk = _smooth_dq_sk.slerp(dq_sk, 0.55).normalized()

		_prev_skel_xform = cur_xform
		_sim_elapsed_dt = 0.0

		var cur_s1_q: Quaternion = _spine1_basis_sk.get_rotation_quaternion().normalized()
		var dq_s1_sk: Quaternion = (cur_s1_q * _prev_spine1_q_sk.inverse()).normalized()
		if dq_s1_sk.w < 0.0:
			dq_s1_sk = -dq_s1_sk
		var ang_s1: float = dq_s1_sk.get_angle()
		var dp_s1: Vector3 = _spine1_origin_sk - _prev_spine1_origin_sk
		if ang_s1 > 1.25 or dp_s1.length() > 0.28:
			_spine1_omega_sk = Vector3.ZERO
			_spine1_vel_sk = Vector3.ZERO
		else:
			var inst_omega_s1: Vector3 = (dq_s1_sk.get_axis() * (ang_s1 / eff_elapsed)).limit_length(12.0) if ang_s1 > 1e-4 else Vector3.ZERO
			_spine1_omega_sk = _spine1_omega_sk.lerp(inst_omega_s1, 0.52)
			var inst_vel_s1: Vector3 = (dp_s1 / eff_elapsed).limit_length(4.5)
			_spine1_vel_sk = _spine1_vel_sk.lerp(inst_vel_s1, 0.52)
		_prev_spine1_q_sk = cur_s1_q
		_prev_spine1_origin_sk = _spine1_origin_sk

		var inv_dq_sk: Quaternion = _smooth_dq_sk.inverse()
		var down_sk: Vector3 = (cur_basis_inv * Vector3.DOWN).normalized()
		var wind_sk_base: Vector3 = cur_basis_inv * external_wind

		for wr in _wrist_rings:
			var cur_w: Vector3 = cur_xform * wr.anim_gp.origin
			var raw_v: Vector3 = ((cur_w - wr.prev_wrist_w) / eff_elapsed).limit_length(7.0)
			var pv: Vector3 = wr.smooth_vel_w
			var nv: Vector3 = pv.lerp(raw_v, 0.58)
			var raw_a: Vector3 = ((nv - pv) / eff_elapsed).limit_length(18.0)
			wr.prev_wrist_w = cur_w
			wr.smooth_vel_w = nv
			wr.smooth_acc_w = wr.smooth_acc_w.lerp(raw_a, 0.58)

		for sb in _soft_busts:
			var cur_bw: Vector3 = cur_xform * sb.apex_sk
			var dp_bw: Vector3 = cur_bw - sb.prev_world
			if dp_bw.length() > 0.18:
				sb.prev_world = cur_bw
				sb.smooth_vel_w = Vector3.ZERO
				sb.smooth_acc_w = Vector3.ZERO
				continue
			var raw_bv: Vector3 = (dp_bw / eff_elapsed).limit_length(7.0)
			var pbv: Vector3 = sb.smooth_vel_w
			var nbv: Vector3 = pbv.lerp(raw_bv, 0.56)
			var raw_ba: Vector3 = ((nbv - pbv) / eff_elapsed).limit_length(22.0)
			sb.prev_world = cur_bw
			sb.smooth_vel_w = nbv
			sb.smooth_acc_w = sb.smooth_acc_w.lerp(raw_ba, 0.56)

		for _st in range(steps_to_run):
			for ch in _chains:
				var s_pts: Array[Vector3] = ch.sim_pos
				var ps_pts: Array[Vector3] = ch.prev_sim_pos
				var pts: Array[Vector3] = ch.pos
				for k in range(ch.n_pts):
					var sp: Vector3 = s_pts[k]
					ps_pts[k] = sp
					pts[k] = sp
			_step_fixed_xpbd(step_dt, root_vel_sk, root_acc_sk, inv_dq_sk, down_sk, wind_sk_base)
			for ch in _chains:
				var s_pts: Array[Vector3] = ch.sim_pos
				var pts: Array[Vector3] = ch.pos
				for k in range(ch.n_pts):
					s_pts[k] = pts[k]
			_step_wrist_rings_fixed(step_dt, cur_basis_inv)
			_step_soft_busts_fixed(step_dt)

	# 4. Smooth Render-Frame Interpolation (strictly continuous at all FPS: 30/60/120/240+ Hz)
	var alpha: float = clampf(_accum / step_dt, 0.0, 1.0)
	for ch in _chains:
		var n_pts: int = ch.n_pts
		var pts: Array[Vector3] = ch.pos
		var s_pts: Array[Vector3] = ch.sim_pos
		var ps_pts: Array[Vector3] = ch.prev_sim_pos
		var anim_pts: Array[Vector3] = ch.anim_pos
		var interp_root: Vector3 = ps_pts[0].lerp(s_pts[0], alpha)
		var root_corr: Vector3 = anim_pts[0] - interp_root
		pts[0] = anim_pts[0]
		for k in range(1, n_pts):
			pts[k] = ps_pts[k].lerp(s_pts[k], alpha) + root_corr
		_reclamp_chain_lengths(ch)

	# Fast AABB-culled collider guard ONLY for chains that can clip moving limbs/tail between 60Hz ticks
	for ch in _chains:
		if ch.is_lower_cloth or ch.is_cloak or ch.group_id == GRP_RIBBON:
			_project_chain_colliders(ch, false)
	if not _skirt_links.is_empty():
		_project_skirt_edges_vs_legs(false)
		for sci in _skirt_chain_indices:
			_project_chain_colliders(_chains[sci], false)
	if not _tail_capsules.is_empty() and not _cloak_chain_indices.is_empty():
		_sync_tail_capsules_from_sim()
		_project_cloak_vs_tail(false, 0.92)

	for ch in _chains:
		_apply_chain_to_skeleton(ch, skel)
	for wr in _wrist_rings:
		_apply_wrist_ring_to_skeleton(wr, skel, alpha)
	for sb in _soft_busts:
		_apply_soft_bust_to_skeleton(sb, skel, alpha)


func _step_soft_busts_fixed(dt: float) -> void:
	for sb in _soft_busts:
		var disp: Vector3 = sb.disp
		var vel: Vector3 = sb.vel
		sb.prev_disp = disp
		var b_inv: Basis = sb.b_world_basis.inverse()
		var acc_loc: Vector3 = b_inv * (-sb.smooth_acc_w)
		var grav_loc: Vector3 = (b_inv * Vector3.DOWN).normalized()
		var grav_delta: Vector3 = (grav_loc - sb.rest_grav_local) * 0.55
		var force_in := Vector3(
			(acc_loc.x + grav_delta.x) * 0.14,
			(acc_loc.y + grav_delta.y) * 0.20,
			(acc_loc.z + grav_delta.z) * 0.12
		)
		var sub_dt: float = dt * 0.5
		for _sub in range(2):
			var ax: float = force_in.x - 420.25 * disp.x - 9.43 * vel.x
			var ay: float = force_in.y - 529.00 * disp.y - 9.20 * vel.y
			var az: float = force_in.z - 600.25 * disp.z - 12.25 * vel.z
			vel += Vector3(ax, ay, az) * sub_dt
			disp += vel * sub_dt
			disp.x = clampf(disp.x, -0.0055, 0.0055)
			disp.y = clampf(disp.y, -0.0075, 0.0068)
			disp.z = clampf(disp.z, -0.0030, 0.0052)
		sb.disp = disp
		sb.vel = vel


func _apply_soft_bust_to_skeleton(sb: SoftBust, skel: Skeleton3D, alpha: float) -> void:
	var rl: Transform3D = sb.rest_local
	var d_raw: Vector3 = sb.prev_disp.lerp(sb.disp, alpha)
	var sy: float = 0.0046 if d_raw.y >= 0.0 else 0.0052
	var sz: float = 0.0034 if d_raw.z >= 0.0 else 0.0020
	var d_eff := Vector3(
		tanh(d_raw.x / 0.0036) * 0.0036,
		tanh(d_raw.y / sy) * sy,
		tanh(d_raw.z / sz) * sz
	)
	var pitch_rad: float = clampf(-d_eff.y * 16.5, -0.10, 0.11)
	var yaw_rad: float = clampf(d_eff.x * 12.5, -0.06, 0.06)
	var out_disp := Vector3(d_eff.x, d_eff.y, d_eff.z + absf(d_eff.y) * 0.12)
	var loc_xf := Transform3D(
		(rl.basis * Basis.from_euler(Vector3(pitch_rad, yaw_rad, 0.0))).orthonormalized(),
		rl.origin + rl.basis * out_disp
	)
	skel.set_bone_global_pose(sb.bone_idx, sb.parent_gp * loc_xf)


func _step_wrist_rings_fixed(dt: float, cur_basis_inv: Basis) -> void:
	for wr in _wrist_rings:
		var off: Vector3 = wr.off
		var vel_off: Vector3 = wr.vel_off
		var rot: Vector3 = wr.rot
		var vel_rot: Vector3 = wr.vel_rot
		wr.prev_off = off
		wr.prev_rot = rot

		var f_eff_w: Vector3 = Vector3(0.0, -9.81 * gravity_scale, 0.0) - wr.smooth_acc_w * (0.95 * inertia_scale)
		var f_ring: Vector3 = wr.ring_basis_loc_inv * (wr.anim_gp.basis.inverse() * (cur_basis_inv * f_eff_w))

		var f_z: float = f_ring.z
		if absf(f_z) > 1.25:
			f_z -= signf(f_z) * 1.25
		else:
			f_z = 0.0
		vel_off.z = (vel_off.z + f_z * 0.85 * dt) * 0.88
		off.z += vel_off.z * dt
		if off.z < wr.slide_min:
			off.z = wr.slide_min
			if vel_off.z < 0.0:
				vel_off.z *= -0.18
		elif off.z > wr.slide_max:
			off.z = wr.slide_max
			if vel_off.z > 0.0:
				vel_off.z *= -0.18

		var taper: float = clampf(1.0 + off.z / 0.055, 0.56, 1.04)
		var rx_m: float = wr.rx_max * taper
		var ry_m: float = wr.ry_max * taper

		vel_off.x = (vel_off.x + f_ring.x * 0.14 * dt) * 0.80
		vel_off.y = (vel_off.y + f_ring.y * 0.14 * dt) * 0.80
		off.x += vel_off.x * dt
		off.y += vel_off.y * dt
		var ex: float = off.x / maxf(rx_m, 1e-5)
		var ey: float = off.y / maxf(ry_m, 1e-5)
		var e_len: float = sqrt(ex * ex + ey * ey)
		if e_len > 1.0:
			off.x /= e_len
			off.y /= e_len
			var nx: float = ex / e_len
			var ny: float = ey / e_len
			var v_out: float = vel_off.x * nx + vel_off.y * ny
			if v_out > 0.0:
				vel_off.x -= nx * v_out * 1.15
				vel_off.y -= ny * v_out * 1.15

		var tau: Vector3 = wr.com_ring.cross(f_ring) * 38.0
		tau.x += f_ring.z * 0.35
		tau.y -= f_ring.x * 0.22
		vel_rot = (vel_rot + (tau - rot * 24.0) * dt) * 0.84
		rot += vel_rot * dt

		var mtx: float = wr.max_tilt_x * taper
		var mty: float = wr.max_tilt_y * taper
		var mtz: float = wr.max_twist_z
		if rot.x < -mtx or rot.x > mtx:
			rot.x = clampf(rot.x, -mtx, mtx)
			vel_rot.x *= -0.15
		if rot.y < -mty or rot.y > mty:
			rot.y = clampf(rot.y, -mty, mty)
			vel_rot.y *= -0.15
		if rot.z < -mtz or rot.z > mtz:
			rot.z = clampf(rot.z, -mtz, mtz)
			vel_rot.z *= -0.15

		wr.off = off
		wr.vel_off = vel_off
		wr.rot = rot
		wr.vel_rot = vel_rot


func _apply_wrist_ring_to_skeleton(wr: WristRing, skel: Skeleton3D, alpha: float) -> void:
	var ioff: Vector3 = wr.prev_off.lerp(wr.off, alpha)
	var irot: Vector3 = wr.prev_rot.lerp(wr.rot, alpha)
	var delta_basis_loc: Basis = wr.ring_basis_loc * Basis(Quaternion.from_euler(irot)) * wr.ring_basis_loc_inv
	var final_gp: Transform3D = wr.anim_gp * Transform3D(delta_basis_loc.orthonormalized(), wr.ring_basis_loc * ioff)
	var final_loc: Transform3D = wr.parent_gp.affine_inverse() * final_gp
	skel.set_bone_pose_position(wr.bone_idx, final_loc.origin)
	skel.set_bone_pose_rotation(wr.bone_idx, final_loc.basis.get_rotation_quaternion().normalized())
	skel.set_bone_global_pose(wr.bone_idx, final_gp)


func _step_fixed_xpbd(dt: float, root_vel_sk: Vector3, root_acc_sk: Vector3, inv_dq_sk: Quaternion, down_sk: Vector3, wind_sk_base: Vector3) -> void:
	_sim_time += dt
	var n_chains: int = _chains.size()
	var wind_base_len: float = wind_sk_base.length()
	var root_vel_clamped: Vector3 = root_vel_sk.limit_length(5.5)
	var omega_mag: float = _spine1_omega_sk.length()
	var has_spin: bool = omega_mag > 0.25
	var omega_dir: Vector3 = (_spine1_omega_sk / omega_mag) if has_spin else Vector3.UP
	var cent_base: float = minf(omega_mag * omega_mag * 0.068, 7.8) if has_spin else 0.0
	var scoop_base: float = minf(omega_mag * 0.16, 1.4) if has_spin else 0.0
	var has_s1_vel: bool = _spine1_vel_sk.length_squared() > 0.04
	var max_root_step_sq: float = 0.0

	# PHASE 2 (PREDICT): Zero-allocation 60Hz Skeleton-local XPBD integration
	for ci in range(n_chains):
		var ch: ClothChain = _chains[ci]
		var n_pts: int = ch.n_pts
		var n_segs: int = ch.n_segs
		var pts: Array[Vector3] = ch.pos
		var vels: Array[Vector3] = ch.vel
		var anim_pts: Array[Vector3] = ch.anim_pos
		var prev_p: Array[Vector3] = ch.prev_local
		var cpush: Array[Vector3] = ch.cpush

		var root_step: Vector3 = anim_pts[0] - ch.prev_root
		ch.prev_root = anim_pts[0]
		var rs_sq: float = root_step.length_squared()
		if rs_sq > max_root_step_sq:
			max_root_step_sq = rs_sq
		if rs_sq > 0.0196: # 0.14^2
			var rs_85: Vector3 = root_step * 0.85
			for k_j in range(1, n_pts):
				pts[k_j] += rs_85
				vels[k_j] *= 0.25

		pts[0] = anim_pts[0]
		vels[0] = Vector3.ZERO
		prev_p[0] = pts[0]
		ch.cflags.fill(0)
		cpush[0] = Vector3.ZERO

		var w_inert: float = ch.world_inertia * inertia_scale
		var step_inv_dq: Quaternion = Quaternion.IDENTITY.slerp(inv_dq_sk, clampf(0.55 * w_inert, 0.0, 0.75)).normalized()
		var damp: float = ch.damp_factor
		var base_grav: float = ch.raw_gravity * gravity_scale * 0.42
		var grav_fo: float = ch.gravity_falloff
		var is_dec_ch: bool = ch.decouple_hips_idx >= 0
		var grp_id: int = ch.group_id
		var clk_dec_ch: int = ch.cloak_decouple_mode

		var wind_accel: Vector3 = wind_sk_base * ch.wind_scale
		if is_dec_ch:
			var r0: Vector3 = ch.rest_positions[0]
			var out0_w: Vector3 = ch.out_norm[0]
			var lat0_w: Vector3 = ch.hips_lat_sk
			var w_mag: float = maxf(wind_base_len, 0.24)
			var ph: float = _sim_time * 3.4 + r0.x * 18.0 + r0.z * 9.0
			var gust: float = sin(ph) * 0.50 + cos(_sim_time * 5.6 - r0.x * 13.0) * 0.25
			wind_accel -= lat0_w * (wind_accel.dot(lat0_w) * 0.78)
			wind_accel += (out0_w * (gust * 0.42) + Vector3.UP * (0.04 * absf(gust))) * w_mag
		elif clk_dec_ch >= 1:
			var r0_c: Vector3 = ch.rest_positions[0]
			var w_mag_c: float = maxf(wind_base_len, 0.32)
			var ph_c: float = _sim_time * 2.6 + r0_c.x * 9.5 + r0_c.z * 6.0
			var gust_c: float = sin(ph_c) * 0.48 + cos(_sim_time * 4.3 - r0_c.x * 11.0) * 0.26
			var lat_gust_c: float = sin(_sim_time * 1.9 + r0_c.x * 7.0) * 0.22
			wind_accel += (_spine1_back_sk * (0.28 + gust_c * 0.45) + _spine1_left_sk * lat_gust_c) * w_mag_c
		elif grp_id == GRP_RIBBON:
			var out0_r: Vector3 = ch.rib_fwd_sk
			var lat_r_w: Vector3 = ch.rib_lat_sk
			var w_mag_r: float = maxf(wind_base_len, 0.24)
			var ph_r: float = _sim_time * 3.6
			wind_accel -= lat_r_w * (wind_accel.dot(lat_r_w) * 0.55)
			wind_accel += (lat_r_w * (sin(ph_r * 0.85) * 0.14) + out0_r * ((0.24 + 0.24 * cos(ph_r * 1.25)) * 0.52)) * w_mag_r
		elif grp_id == GRP_TASSEL:
			var r0_t: Vector3 = ch.rest_positions[0]
			var w_mag_t: float = maxf(wind_base_len, 0.22)
			var ph_t: float = _sim_time * 4.2 + r0_t.x * 26.0
			wind_accel += Vector3(sin(ph_t * 0.8) * 0.16, 0.0, cos(ph_t) * 0.34) * w_mag_t

		var w_clamp: float = clampf(w_inert, 0.0, 1.15)
		var aero_accel: Vector3 = -root_vel_clamped * (ch.steady_drag * w_clamp)
		var inert_accel: Vector3 = -root_acc_sk * (0.42 * w_clamp)
		if is_dec_ch:
			var out0: Vector3 = ch.out_norm[0]
			var lat0: Vector3 = ch.hips_lat_sk
			aero_accel -= lat0 * (aero_accel.dot(lat0) * 0.78)
			inert_accel -= lat0 * (inert_accel.dot(lat0) * 0.78)
			var inward_aero: float = aero_accel.dot(-out0)
			if inward_aero > 0.0:
				aero_accel += out0 * (inward_aero * 0.92)
			var inward_inert: float = inert_accel.dot(-out0)
			if inward_inert > 0.0:
				inert_accel += out0 * (inward_inert * 0.80)
			var outward_inert: float = inert_accel.dot(out0)
			if outward_inert > 0.0:
				inert_accel -= out0 * (outward_inert * 0.84)
		elif grp_id == GRP_RIBBON:
			var rfwd: Vector3 = ch.rib_fwd_sk
			var rlat: Vector3 = ch.rib_lat_sk
			aero_accel -= rlat * (aero_accel.dot(rlat) * 0.48)
			inert_accel -= rlat * (inert_accel.dot(rlat) * 0.48)
			var in_aero_r: float = aero_accel.dot(-rfwd)
			if in_aero_r > 0.0:
				aero_accel += rfwd * (in_aero_r * 0.76)
			var in_inert_r: float = inert_accel.dot(-rfwd)
			if in_inert_r > 0.0:
				inert_accel += rfwd * (in_inert_r * 0.48)
			var out_inert_r: float = inert_accel.dot(rfwd)
			if out_inert_r > 0.0:
				inert_accel -= rfwd * (out_inert_r * 0.86)
			var fall_spd: float = clampf(-root_vel_sk.y, 0.0, 6.0)
			if fall_spd > 0.2:
				aero_accel += (Vector3.UP * 1.15 + rfwd * 0.65) * (fall_spd * 0.62)

		var env_accel: Vector3 = wind_accel + aero_accel + inert_accel
		var inv_n_segs: float = 1.0 / float(n_segs)
		var fallback_rad_dir: Vector3 = (_spine1_back_horiz_sk * 0.75 + _spine1_left_sk * (float(ch.cloak_side) * 0.66)).normalized() if clk_dec_ch == 1 else Vector3.ZERO
		var do_spin: bool = (clk_dec_ch == 1) and (has_spin or has_s1_vel)
		var anim_dirs: Array[Vector3] = ch.anim_dirs

		for k in range(1, n_pts):
			cpush[k] = Vector3.ZERO
			var depth_t: float = float(k) * inv_n_segs
			var old_p: Vector3 = pts[0] + step_inv_dq * (pts[k] - pts[0])
			var old_v: Vector3 = step_inv_dq * vels[k]
			prev_p[k] = old_p

			var cur_seg_v: Vector3 = old_p - pts[k - 1]
			var anim_seg_v: Vector3 = anim_pts[k] - anim_pts[k - 1]
			var anim_seg_l2: float = anim_seg_v.length_squared()
			var anim_dir_k: Vector3 = (anim_seg_v / sqrt(anim_seg_l2)) if anim_seg_l2 > 1e-8 else Vector3.DOWN
			anim_dirs[k] = down_sk if is_dec_ch else anim_dir_k
			var rest_dot: float = 1.0
			var cur_seg_l2: float = cur_seg_v.length_squared()
			if cur_seg_l2 > 1e-8 and anim_seg_l2 > 1e-8:
				rest_dot = clampf((cur_seg_v / sqrt(cur_seg_l2)).dot(anim_dir_k), 0.0, 1.0)
			var hem_grav_mul: float = 1.45 if (is_dec_ch and k >= 2) else 1.0
			var grav_accel: Vector3
			if grp_id == GRP_HAIR and ch.is_long_hair and ch.hair_hangs_down:
				# Long hanging hair/braids/ponytails respond to real world gravity so they drape
				# vertically when the head tilts or pitches instead of sticking out rigidly.
				var g_long: float = maxf(ch.raw_gravity, 4.8) * gravity_scale * 0.92
				var seg_g_w: float = 0.48 if k == 1 else 1.0
				grav_accel = down_sk * (g_long * seg_g_w)
			elif grp_id == GRP_HAIR and ch.hair_hangs_down:
				# Short downward locks & hanging hair tassels: attenuate gravity only when the
				# animated segment is already aligned with world down (not when head tilts!).
				var anim_down_dot: float = clampf(anim_dir_k.dot(down_sk), 0.0, 1.0)
				grav_accel = down_sk * (base_grav * (1.0 - grav_fo * anim_down_dot))
			else:
				grav_accel = down_sk * (base_grav * hem_grav_mul * (1.0 - grav_fo * rest_dot))
			if is_dec_ch and k >= 2 and cur_seg_l2 > 1e-8:
				var up_tilt: float = maxf(0.0, (cur_seg_v.y / sqrt(cur_seg_l2)) + 0.52)
				if up_tilt > 0.0:
					grav_accel += down_sk * (up_tilt * 32.0)
			elif grp_id == GRP_RIBBON and cur_seg_l2 > 1e-8:
				var up_tilt_r: float = maxf(0.0, (cur_seg_v.y / sqrt(cur_seg_l2)) + 0.89)
				if up_tilt_r > 0.0:
					grav_accel += down_sk * (up_tilt_r * 34.0)

			var depth_w: float = 0.45 + 0.55 * depth_t
			var total_accel: Vector3 = grav_accel + env_accel * depth_w
			if do_spin:
				if has_spin:
					var rel_ax: Vector3 = old_p - _spine1_origin_sk
					var rad_v: Vector3 = rel_ax - omega_dir * rel_ax.dot(omega_dir)
					var rad_dir: Vector3 = rad_v.normalized() if rad_v.length_squared() > 0.0025 else fallback_rad_dir
					var tang_drag: Vector3 = (-_spine1_omega_sk.cross(rel_ax)).limit_length(5.5) * (0.68 * depth_t)
					total_accel += rad_dir * (cent_base * depth_t) + tang_drag + Vector3.UP * (scoop_base * depth_t)
				if has_s1_vel:
					total_accel += (-_spine1_vel_sk) * (0.42 * depth_w)

			var pred_v: Vector3 = old_v * damp + total_accel * dt
			pts[k] = old_p + pred_v * dt

	# Adaptive sub-iterations: 2 during calm Idle (or Lite mode), full 4 during active motion/grab!
	var motion_energy: float = root_vel_sk.length() + omega_mag + _spine1_vel_sk.length() * 2.0
	var active_iters: int
	if quality_level <= 1:
		active_iters = SUB_ITERATIONS_IDLE
	elif _grab_ci >= 0:
		active_iters = SUB_ITERATIONS_ACTIVE
	else:
		active_iters = SUB_ITERATIONS_IDLE if (motion_energy < 0.35 and max_root_step_sq < 0.000064) else SUB_ITERATIONS_ACTIVE
	var has_skirts: bool = not _skirt_links.is_empty()
	var has_wings: bool = not _cloak_wing_links.is_empty()
	var has_self_col: bool = not _self_col_pairs.is_empty()
	var has_cloak_post: bool = (not _tail_capsules.is_empty()) or (not _cloak_panel_pairs.is_empty())
	var inv_iters: float = 1.0 / float(maxi(active_iters, 1))

	# PHASE 3 (SOLVE): Exact 60Hz XPBD Constraint Order
	for _iter in range(active_iters):
		# Interactive soft spring grab tether (applied BEFORE constraints & colliders so it never stretches or clips!)
		if _grab_ci >= 0 and _grab_ci < n_chains:
			var gch: ClothChain = _chains[_grab_ci]
			if _grab_k >= 1 and _grab_k < gch.n_pts:
				var gpts: Array[Vector3] = gch.pos
				var pull: Vector3 = (_grab_target_sk - gpts[_grab_k]).limit_length(0.08) * _grab_strength
				gpts[_grab_k] += pull
				if _grab_k - 1 >= 1:
					gpts[_grab_k - 1] += pull * 0.42
				if _grab_k + 1 < gch.n_pts:
					gpts[_grab_k + 1] += pull * 0.52
		# (A) AngleRestoration, optional AngleLimit, Distance, MotionConstraint
		for ci in range(n_chains):
			var ch: ClothChain = _chains[ci]
			var n_pts: int = ch.n_pts
			var n_segs: int = ch.n_segs
			var bone_lengths: PackedFloat32Array = ch.bone_lengths
			var pts: Array[Vector3] = ch.pos
			var anim_pts: Array[Vector3] = ch.anim_pos
			var out_norms: Array[Vector3] = ch.out_norm

			var use_bs: bool = ch.use_backstop
			var bs_margin: float = ch.backstop_margin
			var use_md: bool = ch.use_max_distance
			var max_d: float = ch.max_distance
			var max_d2: float = ch.max_distance_sq
			var use_ang_lim: bool = ch.use_angle_limit
			var lim_ang_max: float = ch.limit_angle_rad
			var lim_root_r: float = ch.limit_angle_root_ratio
			var raw_stiff: float = ch.raw_stiffness
			var stiff_tip_r: float = ch.stiffness_tip_ratio
			var min_restore: float = ch.min_restore
			var grp_id: int = ch.group_id
			var is_dec_stiff: bool = ch.decouple_hips_idx >= 0
			var is_cloak_ch: bool = ch.is_cloak
			var cloak_layer_ch: int = ch.cloak_layer
			var clk_dec_s: int = ch.cloak_decouple_mode
			var max_rel_c: float = ch.max_rel_c_rad
			var inv_denom_dt: float = 1.0 / float(maxi(n_segs - 1, 1))
			var inv_n_segs_s: float = 1.0 / float(maxi(n_segs, 1))
			var anim_dirs: Array[Vector3] = ch.anim_dirs
			var is_hair_ch: bool = (grp_id == GRP_HAIR)
			var is_long_hair_ch: bool = ch.is_long_hair
			var is_front_hair_ch: bool = ch.is_front_hair
			var grav_fo_s: float = ch.gravity_falloff

			var parent_dq: Quaternion = Quaternion.IDENTITY
			for k in range(1, n_pts):
				var p_prev: Vector3 = pts[k - 1]
				var seg_len: float = bone_lengths[k - 1]
				# Hair chains evaluate MagicaCloth2 curves at true particle depth k / n_segs
				# (prevents 2-point locks/bangs/tassels and braid roots from freezing at depth=0).
				var depth_t: float = (float(k) * inv_n_segs_s) if is_hair_ch else (float(k - 1) * inv_denom_dt)
				var anim_dir: Vector3 = anim_dirs[k]
				var target_dir: Vector3
				if k == 1:
					target_dir = anim_dir
				else:
					var prop_w: float = 0.38 if is_long_hair_ch else (0.50 if is_hair_ch else 0.35)
					var partial_dq: Quaternion = Quaternion.IDENTITY.slerp(parent_dq, prop_w).normalized()
					target_dir = (partial_dq * anim_dir).normalized()

				var cur_vec: Vector3 = pts[k] - p_prev
				var cur_dir: Vector3 = cur_vec.normalized() if cur_vec.length_squared() > 1e-8 else target_dir

				var stiff_curve: float = lerpf(1.0, stiff_tip_r, depth_t)
				var restore_a: float
				if is_hair_ch:
					# MagicaCloth2-calibrated quadratic restoration, invariant to sub-iteration count
					var step_restore: float
					if is_long_hair_ch:
						var s_k: float = raw_stiff * stiff_curve
						var tilt_relax: float = 1.0 - 0.38 * grav_fo_s * (1.0 - clampf(anim_dir.dot(down_sk), 0.0, 1.0))
						step_restore = clampf(s_k * s_k * 2.0 * tilt_relax, min_restore, 0.12)
					elif is_front_hair_ch:
						step_restore = clampf(raw_stiff * stiff_curve * 0.48, 0.032, 0.12)
					else:
						step_restore = clampf(raw_stiff * stiff_curve * 0.36, 0.024, 0.12)
					restore_a = 1.0 - pow(1.0 - step_restore, inv_iters)
				else:
					restore_a = clampf(raw_stiff * 0.85, 0.16, 0.48) if grp_id == GRP_EAR else clampf(raw_stiff * stiff_curve * 0.72, min_restore, 0.36)
				cur_dir = cur_dir.lerp(target_dir, restore_a).normalized()

				if use_ang_lim:
					var lim_k: float = (RAD_98 if k == 1 else RAD_108) if is_dec_stiff else (lerpf(lim_root_r, 1.0, depth_t) * lim_ang_max)
					var lim_ref: Vector3 = target_dir if is_hair_ch else anim_dir
					var ang_anim: float = lim_ref.angle_to(cur_dir)
					if ang_anim > lim_k and ang_anim > 1e-5:
						var axis: Vector3 = lim_ref.cross(cur_dir)
						if axis.length_squared() > 1e-8:
							cur_dir = lim_ref.rotated(axis.normalized(), lim_k).normalized()

				if (is_dec_stiff or grp_id == GRP_RIBBON) and k >= 2:
					var prev_seg_v: Vector3 = pts[k - 1] - pts[k - 2]
					if prev_seg_v.length_squared() > 1e-8:
						var prev_seg_dir: Vector3 = prev_seg_v.normalized()
						if grp_id == GRP_RIBBON:
							var lat_rb: Vector3 = ch.rib_lat_sk
							var prev_lat_d: float = prev_seg_dir.dot(lat_rb)
							var cur_lat_d: float = cur_dir.dot(lat_rb)
							var tgt_lat_d: float = lerpf(cur_lat_d, prev_lat_d, 0.76)
							var cur_sag: Vector3 = cur_dir - lat_rb * cur_lat_d
							if cur_sag.length_squared() > 1e-6:
								var sag_scale: float = sqrt(maxf(0.05, 1.0 - clampf(tgt_lat_d * tgt_lat_d, 0.0, 0.45)))
								cur_dir = (cur_sag.normalized() * sag_scale + lat_rb * tgt_lat_d).normalized()
						var rel_ang: float = prev_seg_dir.angle_to(cur_dir)
						var max_rel: float = RAD_26 if grp_id == GRP_RIBBON else RAD_64
						if rel_ang > max_rel and rel_ang > 1e-5:
							var r_ax: Vector3 = prev_seg_dir.cross(cur_dir)
							if r_ax.length_squared() > 1e-8:
								cur_dir = prev_seg_dir.rotated(r_ax.normalized(), max_rel).normalized()

				if grp_id == GRP_RIBBON:
					var w_ang: float = down_sk.angle_to(cur_dir)
					var w_max: float = RAD_34 if k == 1 else RAD_38
					if w_ang > w_max and w_ang > 1e-5:
						var w_ax: Vector3 = down_sk.cross(cur_dir)
						if w_ax.length_squared() > 1e-8:
							cur_dir = down_sk.rotated(w_ax.normalized(), lerpf(w_ang, w_max, 0.48)).normalized()

				if is_cloak_ch and (k >= 2 or (clk_dec_s != 1 and ch.parent_is_cloak)):
					var prev_seg_c: Vector3 = (pts[0] - ch.parent_origin_sk) if k == 1 else (pts[k - 1] - pts[k - 2])
					if prev_seg_c.length_squared() > 1e-6:
						var prev_c_dir: Vector3 = prev_seg_c.normalized()
						var rel_ang_c: float = prev_c_dir.angle_to(cur_dir)
						if rel_ang_c > max_rel_c and rel_ang_c > 1e-5:
							var r_ax_c: Vector3 = prev_c_dir.cross(cur_dir)
							if r_ax_c.length_squared() > 1e-8:
								cur_dir = prev_c_dir.rotated(r_ax_c.normalized(), max_rel_c).normalized()

				var p_cur: Vector3 = p_prev + cur_dir * seg_len

				if clk_dec_s == 1 and _spine1_bone_idx >= 0:
					var rel_s1_c: Vector3 = p_cur - _spine1_origin_sk
					var b_cur_c: float = rel_s1_c.dot(_spine1_back_horiz_sk)
					if cloak_layer_ch == 3:
						var b_min_e: float = 0.062 + 0.028 * float(k)
						if b_cur_c < b_min_e:
							p_cur += _spine1_back_horiz_sk * (b_min_e - b_cur_c)
					else:
						var l_abs_c: float = absf(rel_s1_c.dot(_spine1_left_sk))
						if l_abs_c < 0.28:
							var b_min_d: float = 0.068 + 0.022 * float(k)
							if b_cur_c < b_min_d:
								p_cur += _spine1_back_horiz_sk * ((b_min_d - b_cur_c) * smoothstep(0.28, 0.14, l_abs_c))

				if use_bs:
					var onrm: Vector3 = out_norms[k]
					if is_dec_stiff:
						if ch.is_front_tabard:
							var h_bs: Vector3 = Vector3(onrm.x, 0.0, onrm.z)
							onrm = h_bs.normalized() if h_bs.length_squared() > 1e-4 else onrm
							var ref_bs: Vector3 = pts[0] + down_sk * (pts[0].y - p_cur.y)
							var pen_d: float = (ref_bs - p_cur).dot(onrm) - bs_margin
							if pen_d > 0.0:
								p_cur += onrm * pen_d
						else:
							var bk_onrm: Vector3 = ch.raw_out_norm[k]
							var pen_bk: float = (anim_pts[k] - p_cur).dot(bk_onrm) - 0.0015
							if pen_bk > 0.0:
								p_cur += bk_onrm * pen_bk
					else:
						var pen: float = (anim_pts[k] - p_cur).dot(onrm) - bs_margin
						if pen > 0.0:
							p_cur += onrm * pen
				if use_md and not is_dec_stiff:
					var moff: Vector3 = p_cur - anim_pts[k]
					if moff.length_squared() > max_d2:
						p_cur = anim_pts[k] + moff.normalized() * max_d
				if is_dec_stiff:
					var lat_ax: Vector3 = ch.hips_lat_sk
					var lat_err: float = (p_cur - anim_pts[k]).dot(lat_ax)
					var soft_lat: float = clampf(lat_err * (0.80 if k == 1 else 0.88), -0.024 if k == 1 else -0.040, 0.024 if k == 1 else 0.040)
					p_cur += lat_ax * (soft_lat - lat_err)
				elif grp_id == GRP_RIBBON:
					var lat_ra: Vector3 = ch.rib_lat_sk
					var lat_er: float = (p_cur - anim_pts[k]).dot(lat_ra)
					if k == 1:
						var soft_b: float = clampf(lat_er * 0.72, -0.0038, 0.0038)
						p_cur += lat_ra * (soft_b - lat_er)
					else:
						var max_lr: float = 0.0040 + 0.0130 * float(k - 1)
						var soft_lr: float = clampf(lat_er * 0.96, -max_lr, max_lr)
						p_cur += lat_ra * (soft_lr - lat_er)

				var final_vec: Vector3 = p_cur - p_prev
				var final_dir: Vector3 = final_vec.normalized() if final_vec.length_squared() > 1e-8 else target_dir
				pts[k] = p_prev + final_dir * seg_len
				parent_dq = Quaternion(anim_dir, final_dir)

		# (B) BoneCloth Lateral Ring Coupling between adjacent skirt chains
		if has_skirts:
			for lk in _skirt_links:
				var ch_a: ClothChain = _chains[lk.a]
				var ch_b: ClothChain = _chains[lk.b]
				var pts_a: Array[Vector3] = ch_a.pos
				var pts_b: Array[Vector3] = ch_b.pos
				var ka: int = lk.ka
				var kb: int = lk.kb
				var rd: float = lk.rest_dist
				var delta_v: Vector3 = pts_b[kb] - pts_a[ka]
				var dist: float = delta_v.length()
				if dist > 1e-5:
					var is_dec_pair: bool = lk.is_dec_pair
					var target_d: float = clampf(dist, rd * (0.86 if is_dec_pair else 0.90), rd * (1.14 if is_dec_pair else 1.18))
					var corr: Vector3 = delta_v * (((target_d - dist) / dist) * (0.24 if is_dec_pair else 0.36))
					pts_a[ka] -= corr
					pts_b[kb] += corr
					if is_dec_pair:
						var h_fwd_lk: Vector3 = ch_a.hips_lat_sk.cross(Vector3.UP)
						if h_fwd_lk.length_squared() > 1e-4:
							h_fwd_lk = h_fwd_lk.normalized()
							var za_f: float = pts_a[ka].dot(h_fwd_lk)
							var zb_f: float = pts_b[kb].dot(h_fwd_lk)
							var z_avg_f: float = (za_f + zb_f) * 0.5
							var w_f: float = 0.09 if ka == 1 else 0.06
							pts_a[ka] += h_fwd_lk * ((z_avg_f - za_f) * w_f)
							pts_b[kb] += h_fwd_lk * ((z_avg_f - zb_f) * w_f)
			for sci in _skirt_chain_indices:
				_reclamp_chain_lengths(_chains[sci])

		# (B2) Intra-Wing Cloak Sheet Coupling (zero-GC monotonic dirty stamp!)
		if has_wings:
			_dirty_stamp += 1
			var stamp_w: int = _dirty_stamp
			var n_dirty_w: int = 0
			for wlk in _cloak_wing_links:
				var pts_aw: Array[Vector3] = _chains[wlk.a].pos
				var pts_bw: Array[Vector3] = _chains[wlk.b].pos
				var dv_w: Vector3 = pts_bw[wlk.kb] - pts_aw[wlk.ka]
				var dist_w: float = dv_w.length()
				if dist_w > 1e-5:
					var tgt_dw: float = clampf(dist_w, wlk.min_d, wlk.max_d)
					if absf(tgt_dw - dist_w) > 1e-5:
						var corr_w: Vector3 = dv_w * (((tgt_dw - dist_w) / dist_w) * 0.38)
						pts_aw[wlk.ka] -= corr_w
						pts_bw[wlk.kb] += corr_w
						if _dirty_marks[wlk.a] != stamp_w:
							_dirty_marks[wlk.a] = stamp_w
							_dirty_list[n_dirty_w] = wlk.a
							n_dirty_w += 1
						if _dirty_marks[wlk.b] != stamp_w:
							_dirty_marks[wlk.b] = stamp_w
							_dirty_list[n_dirty_w] = wlk.b
							n_dirty_w += 1
			for di in range(n_dirty_w):
				_reclamp_chain_lengths(_chains[_dirty_list[di]])

		# (C) Bounding-sphere-culled Chain-to-Chain Self-Collision Repulsion
		if has_self_col:
			_dirty_stamp += 1
			var stamp_s: int = _dirty_stamp
			var n_dirty_s: int = 0
			for pair in _self_col_pairs:
				var ch_a: ClothChain = _chains[pair.a]
				var ch_b: ClothChain = _chains[pair.b]
				var pts_a: Array[Vector3] = ch_a.pos
				var pts_b: Array[Vector3] = ch_b.pos
				var r_cull_s: float = ch_a.total_len + ch_b.total_len + pair.min_r
				if pts_a[0].distance_squared_to(pts_b[0]) > r_cull_s * r_cull_s:
					continue
				var min_r: float = pair.min_r
				var min_r2: float = pair.min_r2
				var na: int = ch_a.n_pts
				var nb: int = ch_b.n_pts
				var hit: bool = false
				for ka in range(1, na):
					var pa_k: Vector3 = pts_a[ka]
					for kb in range(1, nb):
						var diff_s: Vector3 = pts_b[kb] - pa_k
						var d2: float = diff_s.length_squared()
						if d2 < min_r2 and d2 > 1e-8:
							var d: float = sqrt(d2)
							var push: Vector3 = (diff_s / d) * ((min_r - d) * 0.38)
							pa_k -= push
							pts_a[ka] = pa_k
							pts_b[kb] += push
							hit = true
				if hit:
					if _dirty_marks[pair.a] != stamp_s:
						_dirty_marks[pair.a] = stamp_s
						_dirty_list[n_dirty_s] = pair.a
						n_dirty_s += 1
					if _dirty_marks[pair.b] != stamp_s:
						_dirty_marks[pair.b] = stamp_s
						_dirty_list[n_dirty_s] = pair.b
						n_dirty_s += 1
			for di in range(n_dirty_s):
				_reclamp_chain_lengths(_chains[_dirty_list[di]])

		# (D) FINAL MONOTONIC COLLIDER PROJECTION (Body -> Live Tail Capsules -> One-Way Wing/Rear/Mid Layer DAG)
		for ci in range(n_chains):
			_project_chain_colliders(_chains[ci], true)
		if has_skirts:
			_project_skirt_edges_vs_legs(true)
			for sci in _skirt_chain_indices:
				_project_chain_colliders(_chains[sci], true)
		if has_cloak_post:
			_sync_tail_capsules_from_sim()
			_project_cloak_vs_tail(true, 0.75)
			_solve_cloak_panel_separation(true, 0.52)

	# PHASE 4 (UPDATE 60Hz VELOCITIES with Contact-Projection Velocity Damping)
	var inv_dt: float = 1.0 / dt
	for ci in range(n_chains):
		var ch: ClothChain = _chains[ci]
		var pts: Array[Vector3] = ch.pos
		var vels: Array[Vector3] = ch.vel
		var prev_p: Array[Vector3] = ch.prev_local
		var cpush: Array[Vector3] = ch.cpush
		var v_atten: float = ch.vel_atten
		var fric_mul: float = 1.0 - ch.friction
		var p_slim: float = ch.particle_speed_limit
		for k in range(1, ch.n_pts):
			var new_v: Vector3 = ((pts[k] - prev_p[k]) - cpush[k] * 0.85) * (inv_dt * v_atten)
			if ch.cflags[k] != 0:
				new_v *= fric_mul
			vels[k] = new_v.limit_length(p_slim)


static func _closest_seg_seg_params(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> Vector2:
	var d2: Vector3 = q2 - p2
	return _closest_seg_seg_precomp(p1, q1, p2, d2, d2.dot(d2))


static func _closest_seg_seg_precomp(p1: Vector3, q1: Vector3, p2: Vector3, d2: Vector3, e: float) -> Vector2:
	var d1: Vector3 = q1 - p1
	var r: Vector3 = p1 - p2
	var a: float = d1.dot(d1)
	var f: float = d2.dot(r)
	var s: float = 0.0
	var t: float = 0.0
	if a <= 1e-8 and e <= 1e-8:
		return Vector2.ZERO
	if a <= 1e-8:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c: float = d1.dot(r)
		if e <= 1e-8:
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b: float = d1.dot(d2)
			var denom: float = a * e - b * b
			s = clampf((b * f - c * e) / denom, 0.0, 1.0) if denom > 1e-8 else 0.0
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	return Vector2(s, t)


func _reclamp_chain_lengths(ch: ClothChain) -> void:
	var pts: Array[Vector3] = ch.pos
	var blens: PackedFloat32Array = ch.bone_lengths
	for k in range(1, ch.n_pts):
		var prev: Vector3 = pts[k - 1]
		var dv: Vector3 = pts[k] - prev
		var l2: float = dv.length_squared()
		if l2 > 1e-8:
			pts[k] = prev + dv * (blens[k - 1] / sqrt(l2))


static func _outward_push_capsule(diff: Vector3, ab_dir: Vector3, r_target: float, out_hint: Vector3, bias_thresh: float) -> Vector3:
	var d: float = diff.length()
	var pen: float = maxf(0.0, r_target - d)
	if pen <= 1e-6:
		return Vector3.ZERO
	var u_out: Vector3 = out_hint - ab_dir * out_hint.dot(ab_dir)
	if u_out.length_squared() > 1e-4:
		u_out = u_out.normalized()
		var diff_perp: Vector3 = diff - ab_dir * diff.dot(ab_dir)
		var signed_out: float = diff_perp.dot(u_out)
		if signed_out < r_target * bias_thresh:
			var lat_v: Vector3 = diff_perp - u_out * signed_out
			var surf_out: float = sqrt(maxf(0.0, r_target * r_target - lat_v.length_squared()))
			var raw_push: float = maxf(0.0, surf_out - signed_out)
			return u_out * minf(raw_push, pen * 2.6)
	var nrm: Vector3 = (diff / d) if d > 1e-6 else out_hint
	return nrm * pen


func _project_chain_colliders(ch: ClothChain, write_flags: bool) -> void:
	var col_idxs: PackedInt32Array = ch.collider_indices
	var n_cols: int = col_idxs.size()
	if n_cols == 0:
		return
	var pts: Array[Vector3] = ch.pos
	var n_pts: int = ch.n_pts
	var part_rad: float = ch.radius

	# Tight chain AABB expanded by part_rad + 0.04m push safety margin (culls ~75-85% of colliders in 6 compares!)
	var p0_v: Vector3 = pts[0]
	var cmin_x: float = p0_v.x
	var cmin_y: float = p0_v.y
	var cmin_z: float = p0_v.z
	var cmax_x: float = p0_v.x
	var cmax_y: float = p0_v.y
	var cmax_z: float = p0_v.z
	for k_b in range(1, n_pts):
		var pk_b: Vector3 = pts[k_b]
		if pk_b.x < cmin_x: cmin_x = pk_b.x
		elif pk_b.x > cmax_x: cmax_x = pk_b.x
		if pk_b.y < cmin_y: cmin_y = pk_b.y
		elif pk_b.y > cmax_y: cmax_y = pk_b.y
		if pk_b.z < cmin_z: cmin_z = pk_b.z
		elif pk_b.z > cmax_z: cmax_z = pk_b.z
	var aabb_pad: float = part_rad + 0.04
	cmin_x -= aabb_pad; cmin_y -= aabb_pad; cmin_z -= aabb_pad
	cmax_x += aabb_pad; cmax_y += aabb_pad; cmax_z += aabb_pad

	var col_pen_biases: Array[PackedFloat32Array] = ch.col_pen_biases
	var col_mid_biases: Array[PackedFloat32Array] = ch.col_mid_biases
	var n_act: int = 0
	for cj in range(n_cols):
		var col_c: ClothCollider = _colliders[col_idxs[cj]]
		var mn: Vector3 = col_c.min_sk
		var mx: Vector3 = col_c.max_sk
		if cmax_y >= mn.y and cmin_y <= mx.y and cmax_x >= mn.x and cmin_x <= mx.x and cmax_z >= mn.z and cmin_z <= mx.z:
			_act_cols[n_act] = col_c
			_act_pb[n_act] = col_pen_biases[cj]
			_act_mb[n_act] = col_mid_biases[cj]
			n_act += 1
	if n_act == 0:
		return

	var bone_lengths: PackedFloat32Array = ch.bone_lengths
	var anim_pts: Array[Vector3] = ch.anim_pos
	var out_norms: Array[Vector3] = ch.out_norm
	var is_lower_cloth: bool = ch.is_lower_cloth
	var is_long_hair_c: bool = ch.is_long_hair
	var do_mid_col: bool = ch.do_mid_col
	var is_dec_col: bool = ch.decouple_hips_idx >= 0
	var lat_c: Vector3 = ch.hips_lat_sk
	var part_rad_m: float = part_rad * 0.70

	for k in range(1, n_pts):
		var p_prev: Vector3 = pts[k - 1]
		var seg_len: float = bone_lengths[k - 1]
		var p_cur: Vector3 = pts[k]
		var out_k: Vector3 = out_norms[k]
		var hit_k: bool = false

		for ai in range(n_act):
			var col: ClothCollider = _act_cols[ai]
			var mn: Vector3 = col.min_sk
			var mx: Vector3 = col.max_sk

			if p_cur.y + part_rad >= mn.y and p_cur.y - part_rad <= mx.y and p_cur.x + part_rad >= mn.x and p_cur.x - part_rad <= mx.x and p_cur.z + part_rad >= mn.z and p_cur.z - part_rad <= mx.z:
				var cp0: Vector3 = col.p0_sk
				var ab: Vector3 = col.ab_sk
				var inv_ab2: float = col.inv_ab_len2
				var t: float = clampf((p_cur - cp0).dot(ab) * inv_ab2, 0.0, 1.0) if inv_ab2 > 0.0 else 0.0
				var closest: Vector3 = cp0 + ab * t
				var r_sum: float = maxf(0.0, col.sr + col.dr * t + part_rad - _act_pb[ai][k])
				var diff: Vector3 = p_cur - closest
				var d2: float = diff.length_squared()
				if r_sum > 1e-4 and d2 < r_sum * r_sum:
					if col.is_leg and is_lower_cloth:
						var pv_c: Vector3 = _outward_push_capsule(diff, col.ab_dir, r_sum, out_k, 0.25)
						if is_dec_col:
							var pv_lat: float = pv_c.dot(lat_c)
							pv_c -= lat_c * (pv_lat * 0.82)
							pv_c += (out_k * 0.90 + Vector3.UP * 0.28).normalized() * (absf(pv_lat) * 0.55)
						p_cur += pv_c
					elif is_long_hair_c and col.is_torso:
						# Keep front-draping braids on the chest front and back ponytails on the back
						p_cur += _outward_push_capsule(diff, col.ab_dir, r_sum, out_k, 0.14)
					else:
						var d: float = sqrt(d2)
						var nrm: Vector3 = (diff / d) if d > 1e-6 else out_k
						p_cur = closest + nrm * r_sum
					hit_k = true

			if do_mid_col:
				var mid_p: Vector3 = (p_prev + p_cur) * 0.5
				if mid_p.y + part_rad_m >= mn.y and mid_p.y - part_rad_m <= mx.y and mid_p.x + part_rad_m >= mn.x and mid_p.x - part_rad_m <= mx.x and mid_p.z + part_rad_m >= mn.z and mid_p.z - part_rad_m <= mx.z:
					var cp0_m: Vector3 = col.p0_sk
					var ab_m: Vector3 = col.ab_sk
					var inv_ab2_m: float = col.inv_ab_len2
					var tm: float = clampf((mid_p - cp0_m).dot(ab_m) * inv_ab2_m, 0.0, 1.0) if inv_ab2_m > 0.0 else 0.0
					var closest_m: Vector3 = cp0_m + ab_m * tm
					var r_sum_m: float = maxf(0.0, col.sr + col.dr * tm + part_rad_m - _act_mb[ai][k])
					var diff_m: Vector3 = mid_p - closest_m
					var dm2: float = diff_m.length_squared()
					if r_sum_m > 1e-4 and dm2 < r_sum_m * r_sum_m:
						if col.is_leg and is_lower_cloth:
							var pvm_c: Vector3 = _outward_push_capsule(diff_m, col.ab_dir, r_sum_m, out_k, 0.25) * 1.10
							if is_dec_col:
								var pvm_lat: float = pvm_c.dot(lat_c)
								pvm_c -= lat_c * (pvm_lat * 0.82)
								pvm_c += (out_k * 0.90 + Vector3.UP * 0.28).normalized() * (absf(pvm_lat) * 0.55)
							p_cur += pvm_c
						elif is_long_hair_c and col.is_torso:
							var hair_mid_w: float = 0.55 if k == 1 else 0.78
							p_cur += _outward_push_capsule(diff_m, col.ab_dir, r_sum_m, out_k, 0.14) * hair_mid_w
						else:
							var dm: float = sqrt(dm2)
							var nrm_m: Vector3 = (diff_m / dm) if dm > 1e-6 else out_k
							var mid_w: float = 0.50 if (is_long_hair_c and k == 1) else 0.85
							p_cur += nrm_m * ((r_sum_m - dm) * mid_w)
						hit_k = true

		if hit_k:
			if write_flags:
				ch.cflags[k] = 1
			var fv: Vector3 = p_cur - p_prev
			var fl2: float = fv.length_squared()
			if fl2 > 1e-8:
				pts[k] = p_prev + fv * (seg_len / sqrt(fl2))
			else:
				pts[k] = p_prev + (anim_pts[k] - anim_pts[k - 1]).normalized() * seg_len
		elif k > 1:
			# Previous particle may have shifted; re-enforce exact segment length cheaply
			var fv2: Vector3 = p_cur - p_prev
			var fl2_b: float = fv2.length_squared()
			if fl2_b > 1e-8 and absf(fl2_b - seg_len * seg_len) > 1e-6:
				pts[k] = p_prev + fv2 * (seg_len / sqrt(fl2_b))


func _project_skirt_edges_vs_legs(write_flags: bool) -> void:
	if _skirt_links.is_empty():
		return
	_dirty_stamp += 1
	var stamp: int = _dirty_stamp
	var n_dirty: int = 0

	for lk in _skirt_links:
		var ch_a: ClothChain = _chains[lk.a]
		var ch_b: ClothChain = _chains[lk.b]
		var pts_a: Array[Vector3] = ch_a.pos
		var pts_b: Array[Vector3] = ch_b.pos
		var ka: int = lk.ka
		var kb: int = lk.kb
		var out_e: Vector3 = ch_a.out_norm[ka] + ch_b.out_norm[kb]
		out_e = out_e.normalized() if out_e.length_squared() > 1e-6 else ch_a.out_norm[ka]
		var leg_cols: PackedInt32Array = lk.leg_cols
		var edge_pads: PackedFloat32Array = lk.edge_pads
		var is_dec_p: bool = lk.is_dec_pair

		for lji in range(leg_cols.size()):
			var col: ClothCollider = _colliders[leg_cols[lji]]
			var pa: Vector3 = pts_a[ka]
			var pb: Vector3 = pts_b[kb]
			var st: Vector2 = _closest_seg_seg_precomp(pa, pb, col.p0_sk, col.ab_sk, col.ab_len2)
			var s: float = st.x
			var t: float = st.y
			var pe: Vector3 = pa.lerp(pb, s)
			var pc: Vector3 = col.p0_sk + col.ab_sk * t
			var r_edge: float = lerpf(col.sr, col.er, t) + edge_pads[lji]
			var diff: Vector3 = pe - pc
			if diff.length_squared() < r_edge * r_edge:
				var push_v: Vector3 = _outward_push_capsule(diff, col.ab_dir, r_edge, out_e, 0.45)
				if is_dec_p:
					var lat_e: Vector3 = ch_a.hips_lat_sk
					var pv_el: float = push_v.dot(lat_e)
					push_v -= lat_e * (pv_el * 0.82)
					push_v += (out_e * 0.90 + Vector3.UP * 0.28).normalized() * (absf(pv_el) * 0.55)
				var wa: float = 1.0 - s
				var wb: float = s
				var inv_den: float = 1.0 / maxf(wa * wa + wb * wb, 0.5)
				pts_a[ka] = pa + push_v * (wa * inv_den)
				pts_b[kb] = pb + push_v * (wb * inv_den)
				if _dirty_marks[lk.a] != stamp:
					_dirty_marks[lk.a] = stamp
					_dirty_list[n_dirty] = lk.a
					n_dirty += 1
				if _dirty_marks[lk.b] != stamp:
					_dirty_marks[lk.b] = stamp
					_dirty_list[n_dirty] = lk.b
					n_dirty += 1
				if write_flags:
					ch_a.cflags[ka] = 1
					ch_b.cflags[kb] = 1

	for di in range(n_dirty):
		_reclamp_chain_lengths(_chains[_dirty_list[di]])


func _project_cloak_vs_tail(record_contact: bool, relax: float = 0.75) -> void:
	var n_tc: int = _tail_capsules.size()
	if n_tc == 0 or _cloak_chain_indices.is_empty():
		return
	var max_step: float = 0.048
	var tmin: Vector3 = _tail_aabb_min
	var tmax: Vector3 = _tail_aabb_max

	for ci in _cloak_chain_indices:
		var ch: ClothChain = _chains[ci]
		var pts: Array[Vector3] = ch.pos
		var n_pts: int = ch.n_pts
		var pad_r: float = ch.cloak_pad_r
		var max_lat: float = ch.cloak_max_lat
		var seg_pad: float = max_lat + pad_r

		# Tight chain AABB vs whole tail AABB cull (instant reject for arms/wings/distant strands!)
		var p0_c: Vector3 = pts[0]
		var cmin_x: float = p0_c.x; var cmin_y: float = p0_c.y; var cmin_z: float = p0_c.z
		var cmax_x: float = p0_c.x; var cmax_y: float = p0_c.y; var cmax_z: float = p0_c.z
		for kb in range(1, n_pts):
			var pkb: Vector3 = pts[kb]
			if pkb.x < cmin_x: cmin_x = pkb.x
			elif pkb.x > cmax_x: cmax_x = pkb.x
			if pkb.y < cmin_y: cmin_y = pkb.y
			elif pkb.y > cmax_y: cmax_y = pkb.y
			if pkb.z < cmin_z: cmin_z = pkb.z
			elif pkb.z > cmax_z: cmax_z = pkb.z
		var ch_pad: float = seg_pad + 0.05
		if cmax_y + ch_pad < tmin.y or cmin_y - ch_pad > tmax.y or cmax_x + ch_pad < tmin.x or cmin_x - ch_pad > tmax.x or cmax_z + ch_pad < tmin.z or cmin_z - ch_pad > tmax.z:
			continue

		var is_mid: bool = ch.is_mid_cloak
		var side_f: float = float(ch.cloak_side)
		var layer: int = ch.cloak_layer
		var out_hint: Vector3
		if is_mid:
			out_hint = (_spine1_back_horiz_sk * 0.68 + Vector3.UP * 0.73).normalized()
		elif layer == 2:
			out_hint = (_spine1_back_horiz_sk * 0.58 + Vector3.UP * 0.42 + _spine1_left_sk * (side_f * 0.70)).normalized()
		else:
			out_hint = (_spine1_back_horiz_sk * 0.42 + Vector3.UP * 0.46 + _spine1_left_sk * (side_f * 0.78)).normalized()

		var ref_out_live: Vector3 = (_spine1_back_horiz_sk * 0.57 + Vector3.UP * 0.82).normalized() if is_mid else ((_spine1_left_sk * (side_f * 0.30) + _spine1_back_horiz_sk * 0.52 + Vector3.UP * 0.80).normalized() if ch.cloak_decouple_mode == 1 else out_hint)
		var lat_offs: PackedFloat32Array = ch.cloak_lat_offs
		var edge_scales: PackedFloat32Array = ch.cloak_edge_scales
		var n_lat: int = lat_offs.size()
		var lat_zero_i: int = ch.lat_zero_idx
		var pad_r0: float = pad_r * edge_scales[lat_zero_i]
		var cpush: Array[Vector3] = ch.cpush
		var dirty: bool = false

		for k in range(1, n_pts):
			var pk0: Vector3 = pts[k - 1]
			var pk1: Vector3 = pts[k]
			var smin_x: float = minf(pk0.x, pk1.x) - seg_pad
			var smin_y: float = minf(pk0.y, pk1.y) - seg_pad
			var smin_z: float = minf(pk0.z, pk1.z) - seg_pad
			var smax_x: float = maxf(pk0.x, pk1.x) + seg_pad
			var smax_y: float = maxf(pk0.y, pk1.y) + seg_pad
			var smax_z: float = maxf(pk0.z, pk1.z) + seg_pad
			if smax_y < tmin.y or smin_y > tmax.y or smax_x < tmin.x or smin_x > tmax.x or smax_z < tmin.z or smin_z > tmax.z:
				continue

			var d1: Vector3 = pk1 - pk0
			var a: float = d1.dot(d1)
			var inv_a: float = (1.0 / a) if a > 1e-8 else 0.0
			var x_panel: Vector3 = _spine1_left_sk
			if layer >= 2 and a > 1e-6:
				var yc_p: Vector3 = -d1 / sqrt(a)
				var zc_p: Vector3 = ref_out_live - yc_p * ref_out_live.dot(yc_p)
				if zc_p.length_squared() > 1e-4:
					x_panel = yc_p.cross(zc_p.normalized()).normalized()
			var d1_dot_x: float = d1.dot(x_panel) if n_lat > 1 else 0.0

			var best_pen: float = 0.0
			var best_nrm: Vector3 = out_hint
			var best_s: float = 1.0

			for tci in range(n_tc):
				var tc: TailCapsule = _tail_capsules[tci]
				var tmn: Vector3 = tc.min_sk
				var tmx: Vector3 = tc.max_sk
				if smax_y < tmn.y or smin_y > tmx.y or smax_x < tmn.x or smin_x > tmx.x or smax_z < tmn.z or smin_z > tmx.z:
					continue

				var tp0: Vector3 = tc.p0_sk
				var ab: Vector3 = tc.ab_sk
				var e: float = tc.ab_len2
				var inv_e: float = tc.inv_ab_len2
				var csr: float = tc.sr
				var dr: float = tc.dr

				# Shared segment-segment algebra across centerline + all lateral width probes (100% bit-exact!)
				var b: float = d1.dot(ab)
				var denom: float = a * e - b * b
				var inv_denom: float = (1.0 / denom) if denom > 1e-8 else 0.0
				var r0: Vector3 = pk0 - tp0
				var c0: float = d1.dot(r0)
				var f0: float = ab.dot(r0)

				# Evaluate centerline probe (lat = 0.0) first
				var s0: float = 0.0
				var t0: float = 0.0
				if a <= 1e-8:
					if inv_e > 0.0:
						t0 = clampf(f0 * inv_e, 0.0, 1.0)
				elif inv_e <= 0.0:
					s0 = clampf(-c0 * inv_a, 0.0, 1.0)
				else:
					s0 = clampf((b * f0 - c0 * e) * inv_denom, 0.0, 1.0) if denom > 1e-8 else 0.0
					t0 = (b * s0 + f0) * inv_e
					if t0 < 0.0:
						t0 = 0.0
						s0 = clampf(-c0 * inv_a, 0.0, 1.0)
					elif t0 > 1.0:
						t0 = 1.0
						s0 = clampf((b - c0) * inv_a, 0.0, 1.0)
				var diff0: Vector3 = r0 + d1 * s0 - ab * t0
				var d2_0: float = diff0.length_squared()
				var r_req0: float = csr + dr * t0 + pad_r0
				if d2_0 < r_req0 * r_req0:
					var d0: float = sqrt(d2_0)
					var pen0: float = r_req0 - d0
					if pen0 > best_pen:
						best_pen = pen0
						var n_rad0: Vector3 = (diff0 / d0) if d0 > 1e-5 else out_hint
						var out_d0: float = n_rad0.dot(out_hint)
						if out_d0 < 0.25:
							var tang_t0: Vector3 = n_rad0 - out_hint * out_d0
							best_nrm = (tang_t0 + out_hint * (0.55 + 0.45 * clampf(-out_d0, 0.0, 1.0))).normalized()
						else:
							best_nrm = n_rad0
						best_s = s0

				# Exact triangle-inequality early-out: if centerline is beyond max_r + pad_r + max_lat,
				# NO lateral probe can possibly intersect this tail capsule!
				if n_lat <= 1:
					continue
				var r_bound: float = tc.max_r + seg_pad
				if d2_0 >= r_bound * r_bound:
					continue

				var ab_dot_x: float = ab.dot(x_panel)
				for li in range(n_lat):
					if li == lat_zero_i:
						continue
					var lat: float = lat_offs[li]
					var c: float = c0 + d1_dot_x * lat
					var f: float = f0 + ab_dot_x * lat
					var s: float = 0.0
					var t: float = 0.0
					if a <= 1e-8:
						if inv_e > 0.0:
							t = clampf(f * inv_e, 0.0, 1.0)
					elif inv_e <= 0.0:
						s = clampf(-c * inv_a, 0.0, 1.0)
					else:
						s = clampf((b * f - c * e) * inv_denom, 0.0, 1.0) if denom > 1e-8 else 0.0
						t = (b * s + f) * inv_e
						if t < 0.0:
							t = 0.0
							s = clampf(-c * inv_a, 0.0, 1.0)
						elif t > 1.0:
							t = 1.0
							s = clampf((b - c) * inv_a, 0.0, 1.0)
					var diff: Vector3 = r0 + x_panel * lat + d1 * s - ab * t
					var d2: float = diff.length_squared()
					var r_req: float = csr + dr * t + pad_r * edge_scales[li]
					if d2 < r_req * r_req:
						var d: float = sqrt(d2)
						var pen: float = r_req - d
						if pen > best_pen:
							best_pen = pen
							var n_rad: Vector3 = (diff / d) if d > 1e-5 else out_hint
							var out_d: float = n_rad.dot(out_hint)
							if out_d < 0.25:
								var tang_t: Vector3 = n_rad - out_hint * out_d
								best_nrm = (tang_t + out_hint * (0.55 + 0.45 * clampf(-out_d, 0.0, 1.0))).normalized()
							else:
								best_nrm = n_rad
							best_s = s

			if best_pen > 1e-5:
				var push_v: Vector3 = best_nrm * minf(best_pen * relax, max_step)
				if k == 1 or best_s >= 0.85:
					pts[k] += push_v
					if record_contact:
						cpush[k] += push_v
				else:
					var wa: float = 1.0 - best_s
					var wb: float = best_s
					var inv_den: float = 1.0 / maxf(wa * wa + wb * wb, 0.5)
					var pa_push: Vector3 = push_v * (wa * inv_den)
					var pb_push: Vector3 = push_v * (wb * inv_den)
					pts[k - 1] += pa_push
					pts[k] += pb_push
					if record_contact:
						cpush[k - 1] += pa_push
						cpush[k] += pb_push
				dirty = true
				if record_contact:
					ch.cflags[k] = 1

		if dirty:
			_reclamp_chain_lengths(ch)


func _solve_cloak_panel_separation(record_contact: bool, relax: float = 0.52) -> void:
	if _cloak_panel_pairs.is_empty():
		return
	_dirty_stamp += 1
	var stamp: int = _dirty_stamp
	var n_dirty: int = 0
	var max_step: float = 0.018

	# Precompute tight chain AABBs once for the ~9 cloak strands
	for ci_ab in _cloak_chain_indices:
		var ch_ab: ClothChain = _chains[ci_ab]
		var pts_ab: Array[Vector3] = ch_ab.pos
		var p0_ab: Vector3 = pts_ab[0]
		var mnx: float = p0_ab.x; var mny: float = p0_ab.y; var mnz: float = p0_ab.z
		var mxx: float = p0_ab.x; var mxy: float = p0_ab.y; var mxz: float = p0_ab.z
		if ch_ab.parent_is_cloak:
			var pp_ab: Vector3 = ch_ab.parent_origin_sk
			if pp_ab.x < mnx: mnx = pp_ab.x
			elif pp_ab.x > mxx: mxx = pp_ab.x
			if pp_ab.y < mny: mny = pp_ab.y
			elif pp_ab.y > mxy: mxy = pp_ab.y
			if pp_ab.z < mnz: mnz = pp_ab.z
			elif pp_ab.z > mxz: mxz = pp_ab.z
		for kab in range(1, ch_ab.n_pts):
			var pk_ab: Vector3 = pts_ab[kab]
			if pk_ab.x < mnx: mnx = pk_ab.x
			elif pk_ab.x > mxx: mxx = pk_ab.x
			if pk_ab.y < mny: mny = pk_ab.y
			elif pk_ab.y > mxy: mxy = pk_ab.y
			if pk_ab.z < mnz: mnz = pk_ab.z
			elif pk_ab.z > mxz: mxz = pk_ab.z
		ch_ab.aabb_min = Vector3(mnx, mny, mnz)
		ch_ab.aabb_max = Vector3(mxx, mxy, mxz)

	for pair in _cloak_panel_pairs:
		var ca: int = pair.a
		var cb: int = pair.b
		var ch_a: ClothChain = _chains[ca]
		var ch_b: ClothChain = _chains[cb]
		var min_r: float = pair.min_r
		var pad_ab: float = 0.30 if pair.is_mid_rear else (min_r + 0.03)
		var amn: Vector3 = ch_a.aabb_min
		var amx: Vector3 = ch_a.aabb_max
		var bmn: Vector3 = ch_b.aabb_min
		var bmx: Vector3 = ch_b.aabb_max
		if amx.y + pad_ab < bmn.y or amn.y - pad_ab > bmx.y or amx.x + pad_ab < bmn.x or amn.x - pad_ab > bmx.x or amx.z + pad_ab < bmn.z or amn.z - pad_ab > bmx.z:
			continue

		var pts_a: Array[Vector3] = ch_a.pos
		var pts_b: Array[Vector3] = ch_b.pos
		var min_r2: float = pair.min_r2
		var na: int = ch_a.n_pts
		var nb: int = ch_b.n_pts
		var cpush_a: Array[Vector3] = ch_a.cpush
		var cpush_b: Array[Vector3] = ch_b.cpush

		if pair.is_wing_outer:
			var start_sb: int = pair.start_sb
			for ka in range(pair.start_ka_wo, na):
				var a0: Vector3 = pts_a[ka - 1]
				var a1: Vector3 = pts_a[ka]
				var ax0: float = minf(a0.x, a1.x) - min_r; var ax1: float = maxf(a0.x, a1.x) + min_r
				var ay0: float = minf(a0.y, a1.y) - min_r; var ay1: float = maxf(a0.y, a1.y) + min_r
				var az0: float = minf(a0.z, a1.z) - min_r; var az1: float = maxf(a0.z, a1.z) + min_r
				if ay1 < bmn.y or ay0 > bmx.y or ax1 < bmn.x or ax0 > bmx.x or az1 < bmn.z or az0 > bmx.z:
					continue
				var best_pen: float = 0.0
				var best_nrm: Vector3 = _spine1_back_sk
				var best_sb: int = -1
				var best_tb: float = 0.5
				for sb in range(start_sb, nb - 1):
					var b0: Vector3 = ch_b.parent_origin_sk if sb < 0 else pts_b[sb]
					var b1: Vector3 = pts_b[0] if sb < 0 else pts_b[sb + 1]
					if ay1 < minf(b0.y, b1.y) or ay0 > maxf(b0.y, b1.y) or ax1 < minf(b0.x, b1.x) or ax0 > maxf(b0.x, b1.x) or az1 < minf(b0.z, b1.z) or az0 > maxf(b0.z, b1.z):
						continue
					var bd: Vector3 = b1 - b0
					var st: Vector2 = _closest_seg_seg_precomp(a0, a1, b0, bd, bd.dot(bd))
					var diff: Vector3 = a0.lerp(a1, st.x) - (b0 + bd * st.y)
					var d2: float = diff.length_squared()
					if d2 < min_r2:
						var d: float = sqrt(d2)
						var pen: float = min_r - d
						if pen > best_pen:
							best_pen = pen
							var n_rad: Vector3 = (diff / d) if d > 1e-5 else _spine1_back_sk
							if n_rad.dot(_spine1_back_sk) < 0.20:
								n_rad = (n_rad + _spine1_back_sk * 0.85).normalized()
							best_nrm = n_rad
							best_sb = sb
							best_tb = st.y
				if best_pen > 1e-5:
					var step_v: Vector3 = best_nrm * minf(best_pen * relax, max_step)
					var wa_w: float = 1.0 if best_sb < 0 else 0.88
					var push_a: Vector3 = step_v * wa_w
					pts_a[ka] += push_a
					if _dirty_marks[ca] != stamp:
						_dirty_marks[ca] = stamp; _dirty_list[n_dirty] = ca; n_dirty += 1
					if record_contact:
						cpush_a[ka] += push_a
						ch_a.cflags[ka] = 1
					if best_sb >= 0 and wa_w < 1.0:
						var push_b: Vector3 = -step_v * (1.0 - wa_w)
						if best_sb == 0:
							pts_b[1] += push_b
							if record_contact:
								cpush_b[1] += push_b
						else:
							pts_b[best_sb] += push_b * (1.0 - best_tb)
							pts_b[best_sb + 1] += push_b * best_tb
							if record_contact:
								cpush_b[best_sb] += push_b * (1.0 - best_tb)
								cpush_b[best_sb + 1] += push_b * best_tb
						if _dirty_marks[cb] != stamp:
							_dirty_marks[cb] = stamp; _dirty_list[n_dirty] = cb; n_dirty += 1

		elif pair.is_rear_rear:
			var sep_base: Vector3 = _spine1_left_sk * float(ch_b.cloak_side - ch_a.cloak_side)
			var has_sep_base: bool = sep_base.length_squared() > 1e-4
			if has_sep_base:
				sep_base = sep_base.normalized()
			for sa in range(0, na - 1):
				var a0: Vector3 = pts_a[sa]
				var a1: Vector3 = pts_a[sa + 1]
				var ax0: float = minf(a0.x, a1.x) - min_r; var ax1: float = maxf(a0.x, a1.x) + min_r
				var ay0: float = minf(a0.y, a1.y) - min_r; var ay1: float = maxf(a0.y, a1.y) + min_r
				var az0: float = minf(a0.z, a1.z) - min_r; var az1: float = maxf(a0.z, a1.z) + min_r
				if ay1 < bmn.y or ay0 > bmx.y or ax1 < bmn.x or ax0 > bmx.x or az1 < bmn.z or az0 > bmx.z:
					continue
				for sb in range(0, nb - 1):
					var b0: Vector3 = pts_b[sb]
					var b1: Vector3 = pts_b[sb + 1]
					if ay1 < minf(b0.y, b1.y) or ay0 > maxf(b0.y, b1.y) or ax1 < minf(b0.x, b1.x) or ax0 > maxf(b0.x, b1.x) or az1 < minf(b0.z, b1.z) or az0 > maxf(b0.z, b1.z):
						continue
					var bd: Vector3 = b1 - b0
					var st: Vector2 = _closest_seg_seg_precomp(a0, a1, b0, bd, bd.dot(bd))
					var diff: Vector3 = (b0 + bd * st.y) - a0.lerp(a1, st.x)
					var d2: float = diff.length_squared()
					if d2 < min_r2:
						var pen: float = min_r - sqrt(d2)
						var sep_dir: Vector3 = sep_base if has_sep_base else (diff.normalized() if d2 > 1e-8 else _spine1_left_sk)
						var half_push: Vector3 = sep_dir * minf(pen * relax * 0.50, max_step * 0.75)
						if sa == 0:
							pts_a[1] -= half_push
							if record_contact: cpush_a[1] -= half_push
						else:
							pts_a[sa] -= half_push * (1.0 - st.x)
							pts_a[sa + 1] -= half_push * st.x
							if record_contact:
								cpush_a[sa] -= half_push * (1.0 - st.x)
								cpush_a[sa + 1] -= half_push * st.x
						if sb == 0:
							pts_b[1] += half_push
							if record_contact: cpush_b[1] += half_push
						else:
							pts_b[sb] += half_push * (1.0 - st.y)
							pts_b[sb + 1] += half_push * st.y
							if record_contact:
								cpush_b[sb] += half_push * (1.0 - st.y)
								cpush_b[sb + 1] += half_push * st.y
						if _dirty_marks[ca] != stamp:
							_dirty_marks[ca] = stamp; _dirty_list[n_dirty] = ca; n_dirty += 1
						if _dirty_marks[cb] != stamp:
							_dirty_marks[cb] = stamp; _dirty_list[n_dirty] = cb; n_dirty += 1
						if record_contact:
							ch_a.cflags[sa + 1] = 1
							ch_b.cflags[sb + 1] = 1

		elif pair.is_mid_rear and ch_b.cloak_side != 0:
			var side_bf: float = float(ch_b.cloak_side)
			var e_parent: Vector3 = ch_a.parent_origin_sk
			var seg_lo: int = pair.seg_lo_mr
			var n_mr: int = (na - 1) - seg_lo
			if n_mr > _mr_ea0.size():
				_mr_ea0.resize(n_mr)
				_mr_ev.resize(n_mr)
				_mr_ev_sag.resize(n_mr)
				_mr_inv_ev2.resize(n_mr)
			var s_left_mr: Vector3 = _spine1_left_sk
			for mri in range(n_mr):
				var sa: int = seg_lo + mri
				var ea0: Vector3 = e_parent if sa < 0 else pts_a[sa]
				var ea1: Vector3 = pts_a[0] if sa < 0 else pts_a[sa + 1]
				var ev: Vector3 = ea1 - ea0
				var ev_sag: Vector3 = ev - s_left_mr * ev.dot(s_left_mr)
				var ev2: float = ev_sag.length_squared()
				_mr_ea0[mri] = ea0
				_mr_ev[mri] = ev
				_mr_ev_sag[mri] = ev_sag
				_mr_inv_ev2[mri] = (1.0 / ev2) if ev2 > 1e-6 else 0.0

			pair.best_lift_e.fill(0.0)
			var any_lift_e: bool = false

			for kb in range(1, nb):
				var pb_k: Vector3 = pts_b[kb]
				var best_sag2: float = 1e9
				var best_pe: Vector3 = pts_a[0]
				var best_seg_a: int = -1
				var best_u_a: float = 0.0
				for mri in range(n_mr):
					var ea0_m: Vector3 = _mr_ea0[mri]
					var ev_sag_m: Vector3 = _mr_ev_sag[mri]
					var inv_ev2_m: float = _mr_inv_ev2[mri]
					var r0: Vector3 = pb_k - ea0_m
					var r0_sag: Vector3 = r0 - s_left_mr * r0.dot(s_left_mr)
					var u_s: float = clampf(r0_sag.dot(ev_sag_m) * inv_ev2_m, 0.0, 1.0) if inv_ev2_m > 0.0 else 0.0
					var sag_d2: float = (r0_sag - ev_sag_m * u_s).length_squared()
					if sag_d2 < best_sag2:
						best_sag2 = sag_d2
						best_pe = ea0_m + _mr_ev[mri] * u_s
						best_seg_a = seg_lo + mri
						best_u_a = u_s

				var rel_s: Vector3 = pb_k - best_pe
				var signed_lat: float = rel_s.dot(s_left_mr) * side_bf
				var lat_abs: float = absf(signed_lat)
				var up_abs: float = absf(rel_s.dot(_spine1_up_sk))
				if lat_abs < 0.24 and up_abs < 0.22:
					var back_gap: float = rel_s.dot(_spine1_back_sk)
					var env_up: float = smoothstep(0.22, 0.07, up_abs)
					var env: float = smoothstep(0.24, 0.11, lat_abs) * env_up
					var req_gap: float = lerpf(0.016, 0.042, smoothstep(1.0, 3.0, float(kb)))
					if back_gap > -req_gap:
						var excess: float = (back_gap + req_gap) * env
						if excess > 1e-4:
							var lat_push_b: Vector3 = s_left_mr * (side_bf * minf(excess * relax * 0.72, max_step))
							pts_b[kb] += lat_push_b
							if _dirty_marks[cb] != stamp:
								_dirty_marks[cb] = stamp; _dirty_list[n_dirty] = cb; n_dirty += 1
							if record_contact:
								cpush_b[kb] += lat_push_b
								ch_b.cflags[kb] = 1
							var lift_req: float = minf(excess * relax * 0.88, max_step)
							any_lift_e = true
							if best_seg_a < 0:
								pair.best_lift_e[1] = maxf(pair.best_lift_e[1], lift_req * 0.65)
							elif best_seg_a == 0:
								pair.best_lift_e[1] = maxf(pair.best_lift_e[1], lift_req)
							else:
								pair.best_lift_e[best_seg_a] = maxf(pair.best_lift_e[best_seg_a], lift_req * (1.0 - best_u_a))
								pair.best_lift_e[best_seg_a + 1] = maxf(pair.best_lift_e[best_seg_a + 1], lift_req * best_u_a)
					var min_lat_sep: float = lerpf(0.080, 0.115, smoothstep(1.0, 3.0, float(kb)))
					if kb >= 2 and signed_lat < min_lat_sep:
						var lat_c: float = minf((min_lat_sep - signed_lat) * smoothstep(0.22, 0.06, up_abs) * relax * 0.62, max_step)
						if lat_c > 1e-4:
							var lp_c: Vector3 = s_left_mr * (side_bf * lat_c)
							pts_b[kb] += lp_c
							if _dirty_marks[cb] != stamp:
								_dirty_marks[cb] = stamp; _dirty_list[n_dirty] = cb; n_dirty += 1
							if record_contact:
								cpush_b[kb] += lp_c

			if any_lift_e:
				for ka in range(1, na):
					var le: float = pair.best_lift_e[ka]
					if le > 1e-5:
						var pv_e: Vector3 = _spine1_back_sk * le
						pts_a[ka] += pv_e
						if _dirty_marks[ca] != stamp:
							_dirty_marks[ca] = stamp; _dirty_list[n_dirty] = ca; n_dirty += 1
						if record_contact:
							cpush_a[ka] += pv_e
							ch_a.cflags[ka] = 1

		else:
			for sa in range(0, na - 1):
				var a0: Vector3 = pts_a[sa]
				var a1: Vector3 = pts_a[sa + 1]
				var ax0: float = minf(a0.x, a1.x) - min_r; var ax1: float = maxf(a0.x, a1.x) + min_r
				var ay0: float = minf(a0.y, a1.y) - min_r; var ay1: float = maxf(a0.y, a1.y) + min_r
				var az0: float = minf(a0.z, a1.z) - min_r; var az1: float = maxf(a0.z, a1.z) + min_r
				if ay1 < bmn.y or ay0 > bmx.y or ax1 < bmn.x or ax0 > bmx.x or az1 < bmn.z or az0 > bmx.z:
					continue
				for sb in range(0, nb - 1):
					var b0: Vector3 = pts_b[sb]
					var b1: Vector3 = pts_b[sb + 1]
					if ay1 < minf(b0.y, b1.y) or ay0 > maxf(b0.y, b1.y) or ax1 < minf(b0.x, b1.x) or ax0 > maxf(b0.x, b1.x) or az1 < minf(b0.z, b1.z) or az0 > maxf(b0.z, b1.z):
						continue
					var bd: Vector3 = b1 - b0
					var st: Vector2 = _closest_seg_seg_precomp(a0, a1, b0, bd, bd.dot(bd))
					var diff: Vector3 = (b0 + bd * st.y) - a0.lerp(a1, st.x)
					var d2: float = diff.length_squared()
					if d2 < min_r2 and d2 > 1e-8:
						var d: float = sqrt(d2)
						var half_p: Vector3 = (diff / d) * minf((min_r - d) * relax * 0.45, max_step * 0.70)
						if sa == 0:
							pts_a[1] -= half_p
						else:
							pts_a[sa] -= half_p * (1.0 - st.x)
							pts_a[sa + 1] -= half_p * st.x
						if sb == 0:
							pts_b[1] += half_p
						else:
							pts_b[sb] += half_p * (1.0 - st.y)
							pts_b[sb + 1] += half_p * st.y
						if _dirty_marks[ca] != stamp:
							_dirty_marks[ca] = stamp; _dirty_list[n_dirty] = ca; n_dirty += 1
						if _dirty_marks[cb] != stamp:
							_dirty_marks[cb] = stamp; _dirty_list[n_dirty] = cb; n_dirty += 1

	for di in range(n_dirty):
		_reclamp_chain_lengths(_chains[_dirty_list[di]])


func _apply_chain_to_skeleton(ch: ClothChain, skel: Skeleton3D) -> void:
	var bone_indices: PackedInt32Array = ch.bone_indices
	var n_bones: int = ch.n_bones
	var n_segs: int = ch.n_segs
	var pts: Array[Vector3] = ch.pos
	var anim_pts: Array[Vector3] = ch.anim_pos
	var anim_poses: Array[Transform3D] = ch.anim_poses
	var is_dec_tabard: bool = ch.decouple_hips_idx >= 0
	var is_dec_cloak: bool = ch.cloak_decouple_mode == 1
	var is_rib_chain: bool = ch.group_id == GRP_RIBBON
	var clk_ref_out: Vector3 = Vector3(0.0, 0.82, -0.57)
	if is_dec_cloak:
		clk_ref_out = (_spine1_back_horiz_sk * 0.57 + Vector3.UP * 0.82).normalized() if ch.is_mid_cloak else (_spine1_left_sk * (float(ch.cloak_side) * 0.30) + _spine1_back_horiz_sk * 0.52 + Vector3.UP * 0.80).normalized()

	var accum_rot: Quaternion = Quaternion.IDENTITY
	for k in range(n_bones):
		var b_idx: int = bone_indices[k]
		var new_basis: Basis
		if is_dec_tabard and k < ch.dec_bone_local_offsets.size() and k < n_segs:
			var y_live: Vector3 = -(pts[k + 1] - pts[k]).normalized()
			var x_live: Vector3 = ch.hips_lat_sk - y_live * ch.hips_lat_sk.dot(y_live)
			x_live = x_live.normalized() if x_live.length_squared() > 1e-6 else Vector3(1.0, 0.0, 0.0)
			new_basis = (Basis(x_live, y_live, x_live.cross(y_live).normalized()) * ch.dec_bone_local_offsets[k]).orthonormalized()
		elif is_dec_cloak and k < ch.cloak_bone_local_offsets.size():
			var seg_c: int = mini(k, n_segs - 1)
			var yc_live: Vector3 = -(pts[seg_c + 1] - pts[seg_c]).normalized()
			var zc_live: Vector3 = clk_ref_out - yc_live * clk_ref_out.dot(yc_live)
			if zc_live.length_squared() > 1e-4:
				zc_live = zc_live.normalized()
			else:
				zc_live = _spine1_back_sk - yc_live * _spine1_back_sk.dot(yc_live)
				zc_live = zc_live.normalized() if zc_live.length_squared() > 1e-4 else Vector3(0.0, 0.0, -1.0)
			new_basis = (Basis(yc_live.cross(zc_live).normalized(), yc_live, zc_live) * ch.cloak_bone_local_offsets[k]).orthonormalized()
		elif is_rib_chain and k < ch.rib_bone_local_offsets.size():
			var seg_i: int = mini(k, n_segs - 1)
			var yr_live: Vector3 = -(pts[seg_i + 1] - pts[seg_i]).normalized()
			var xr_live: Vector3 = ch.rib_lat_sk - yr_live * ch.rib_lat_sk.dot(yr_live)
			xr_live = xr_live.normalized() if xr_live.length_squared() > 1e-6 else Vector3(1.0, 0.0, 0.0)
			new_basis = (Basis(xr_live, yr_live, xr_live.cross(yr_live).normalized()) * ch.rib_bone_local_offsets[k]).orthonormalized()
		else:
			if k < n_segs:
				var base_dir: Vector3 = (anim_pts[k + 1] - anim_pts[k]).normalized()
				var cur_dir: Vector3 = (accum_rot * base_dir).normalized()
				var solved_dir: Vector3 = (pts[k + 1] - pts[k]).normalized()
				if cur_dir.length_squared() > 1e-6 and solved_dir.length_squared() > 1e-6:
					accum_rot = (Quaternion(cur_dir, solved_dir) * accum_rot).normalized()
			new_basis = Basis(accum_rot) * anim_poses[k].basis
		skel.set_bone_global_pose(b_idx, Transform3D(new_basis.orthonormalized(), pts[k]))


# ==============================================================================
# INTERACTIVE DESKTOP PET PHYSICS MANIPULATION API (Brush, Grab, Group Impulse)
# ==============================================================================

func apply_cursor_brush(ray_orig_w: Vector3, ray_dir_w: Vector3, cursor_vel_w: Vector3, radius_m: float = 0.14) -> Dictionary:
	var skel: Skeleton3D = get_skeleton()
	if skel == null or _chains.is_empty() or not simulation_enabled:
		return {"hit": false}
	var inv_xf: Transform3D = skel.global_transform.affine_inverse()
	var r_orig: Vector3 = inv_xf * ray_orig_w
	var r_dir: Vector3 = (inv_xf.basis * ray_dir_w).normalized()
	var vel_sk: Vector3 = (inv_xf.basis * cursor_vel_w).limit_length(5.5)
	if vel_sk.length_squared() < 0.0025:
		return {"hit": false}

	var best_d: float = radius_m
	var best_ci: int = -1
	var best_k: int = -1
	var best_grp: String = ""
	var best_wp: Vector3 = Vector3.ZERO
	var r2: float = radius_m * radius_m
	var hit_any: bool = false

	for ci in range(_chains.size()):
		var ch: ClothChain = _chains[ci]
		var pts: Array[Vector3] = ch.pos
		var vels: Array[Vector3] = ch.vel
		for k in range(1, ch.n_pts):
			var p: Vector3 = pts[k]
			var to_p: Vector3 = p - r_orig
			var proj: float = maxf(to_p.dot(r_dir), 0.0)
			var perp: Vector3 = to_p - r_dir * proj
			var d2: float = perp.length_squared()
			if d2 < r2:
				var d: float = sqrt(d2)
				var falloff: float = 1.0 - (d / radius_m)
				falloff = falloff * falloff
				var gain: float = 0.65 if ch.group_id == GRP_TAIL else (0.55 if ch.is_cloak else 0.45)
				vels[k] = (vels[k] + vel_sk * (falloff * gain)).limit_length(ch.particle_speed_limit)
				hit_any = true
				if d < best_d:
					best_d = d
					best_ci = ci
					best_k = k
					best_grp = ch.group
					best_wp = skel.global_transform * p

	if not hit_any:
		return {"hit": false}
	return {"hit": true, "group": best_grp, "chain_idx": best_ci, "particle_k": best_k, "world_pos": best_wp}


func begin_grab(ray_orig_w: Vector3, ray_dir_w: Vector3, max_dist_m: float = 0.14) -> Dictionary:
	var skel: Skeleton3D = get_skeleton()
	if skel == null or _chains.is_empty() or not simulation_enabled:
		return {"hit": false}
	var inv_xf: Transform3D = skel.global_transform.affine_inverse()
	var r_orig: Vector3 = inv_xf * ray_orig_w
	var r_dir: Vector3 = (inv_xf.basis * ray_dir_w).normalized()

	var best_score: float = max_dist_m
	var best_ci: int = -1
	var best_k: int = -1
	var best_grp: String = ""
	var best_p_sk: Vector3 = Vector3.ZERO

	for ci in range(_chains.size()):
		var ch: ClothChain = _chains[ci]
		# Prioritize grabbable appendages & free cloth/tail/hair/ribbons (skip tiny ears on click-grab)
		if ch.group_id == GRP_EAR:
			continue
		var pts: Array[Vector3] = ch.pos
		for k in range(1, ch.n_pts):
			var p: Vector3 = pts[k]
			var to_p: Vector3 = p - r_orig
			var proj: float = maxf(to_p.dot(r_dir), 0.0)
			var d: float = (to_p - r_dir * proj).length()
			# Slight preference for outer/lower cloth/tail tips over interior roots
			var score: float = d * (0.85 if (ch.is_cloak or ch.group_id == GRP_TAIL or ch.group_id == GRP_RIBBON) else 1.0)
			if score < best_score:
				best_score = score
				best_ci = ci
				best_k = k
				best_grp = ch.group
				best_p_sk = p

	if best_ci < 0:
		return {"hit": false}
	_grab_ci = best_ci
	_grab_k = best_k
	_grab_target_sk = best_p_sk
	var wp: Vector3 = skel.global_transform * best_p_sk
	return {"hit": true, "group": best_grp, "chain_idx": best_ci, "particle_k": best_k, "world_pos": wp}


func update_grab(target_world_pos: Vector3) -> void:
	if _grab_ci < 0:
		return
	var skel: Skeleton3D = get_skeleton()
	if skel == null:
		return
	_grab_target_sk = skel.global_transform.affine_inverse() * target_world_pos


func end_grab() -> void:
	_grab_ci = -1
	_grab_k = -1


func is_grabbing() -> bool:
	return _grab_ci >= 0


func apply_group_impulse(group_name: String, impulse_sk: Vector3) -> void:
	var gid: int = _group_to_id(group_name)
	for ch in _chains:
		if ch.group_id == gid:
			var vels: Array[Vector3] = ch.vel
			var inv_n: float = 1.0 / float(maxi(ch.n_segs, 1))
			for k in range(1, ch.n_pts):
				var w: float = float(k) * inv_n
				vels[k] = (vels[k] + impulse_sk * w).limit_length(ch.particle_speed_limit)


func apply_soft_bust_impulse(impulse_local: Vector3) -> void:
	for sb in _soft_busts:
		sb.vel = (sb.vel + impulse_local).limit_length(0.45)
