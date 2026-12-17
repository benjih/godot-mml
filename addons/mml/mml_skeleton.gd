class_name MMLSkeleton
extends RefCounted

# Humanoid skeleton utilities for MML characters:
#   1. Canonical humanoid bone mapping across UE5 (Manny/Quinn), Mixamo,
#      VRM/glTF, and Godot's SkeletonProfileHumanoid naming conventions.
#   2. Runtime animation retargeting between any two humanoid Skeleton3D rigs
#      (e.g., driving a UE5 MML avatar with a Mixamo Running/Idle clip).
#   3. Procedural humanoid run/idle fallback when no animation clips exist.

# Canonical role -> lowercase alias candidates.
const HUMANOID_ALIASES := {
	"Hips": ["hips", "pelvis", "mixamorig:hips", "mixamorig_hips", "hip"],
	"Spine": ["spine", "spine_01", "mixamorig:spine", "mixamorig_spine"],
	"Chest": ["chest", "spine_02", "spine1", "mixamorig:spine1", "mixamorig_spine1"],
	"UpperChest": ["upperchest", "spine_03", "spine2", "mixamorig:spine2", "mixamorig_spine2"],
	"Neck": ["neck", "neck_01", "mixamorig:neck", "mixamorig_neck"],
	"Head": ["head", "mixamorig:head", "mixamorig_head"],
	"LeftShoulder": ["leftshoulder", "clavicle_l", "mixamorig:leftshoulder", "mixamorig_leftshoulder", "shoulder_l"],
	"LeftUpperArm": ["leftupperarm", "upperarm_l", "leftarm", "mixamorig:leftarm", "mixamorig_leftarm", "arm_l"],
	"LeftLowerArm": ["leftlowerarm", "lowerarm_l", "leftforearm", "mixamorig:leftforearm", "mixamorig_leftforearm", "forearm_l"],
	"LeftHand": ["lefthand", "hand_l", "mixamorig:lefthand", "mixamorig_lefthand"],
	"RightShoulder": ["rightshoulder", "clavicle_r", "mixamorig:rightshoulder", "mixamorig_rightshoulder", "shoulder_r"],
	"RightUpperArm": ["rightupperarm", "upperarm_r", "rightarm", "mixamorig:rightarm", "mixamorig_rightarm", "arm_r"],
	"RightLowerArm": ["rightlowerarm", "lowerarm_r", "rightforearm", "mixamorig:rightforearm", "mixamorig_rightforearm", "forearm_r"],
	"RightHand": ["righthand", "hand_r", "mixamorig:righthand", "mixamorig_righthand"],
	"LeftUpperLeg": ["leftupperleg", "thigh_l", "leftupleg", "mixamorig:leftupleg", "mixamorig_leftupleg", "upperleg_l", "leg_l"],
	"LeftLowerLeg": ["leftlowerleg", "calf_l", "leftleg", "mixamorig:leftleg", "mixamorig_leftleg", "lowerleg_l", "shin_l"],
	"LeftFoot": ["leftfoot", "foot_l", "mixamorig:leftfoot", "mixamorig_leftfoot"],
	"RightUpperLeg": ["rightupperleg", "thigh_r", "rightupleg", "mixamorig:rightupleg", "mixamorig_rightupleg", "upperleg_r", "leg_r"],
	"RightLowerLeg": ["rightlowerleg", "calf_r", "rightleg", "mixamorig:rightleg", "mixamorig_rightleg", "lowerleg_r", "shin_r"],
	"RightFoot": ["rightfoot", "foot_r", "mixamorig:rightfoot", "mixamorig_rightfoot"],
}


# Finds the first Skeleton3D under `root`, or null if none exists.
static func find_skeleton(root: Node) -> Skeleton3D:
	if root == null:
		return null
	if root is Skeleton3D:
		return root as Skeleton3D
	var found := root.find_children("*", "Skeleton3D", true, false)
	return found[0] as Skeleton3D if not found.is_empty() else null


# Maps canonical humanoid roles -> bone index on `skel`.
static func map_humanoid_bones(skel: Skeleton3D) -> Dictionary:
	var result := {}
	if skel == null:
		return result
	var by_lower := {}
	for i in skel.get_bone_count():
		by_lower[skel.get_bone_name(i).to_lower()] = i
	for role in HUMANOID_ALIASES:
		for alias in HUMANOID_ALIASES[role]:
			if by_lower.has(alias):
				result[role] = int(by_lower[alias])
				break
	return result


# Builds a reverse lookup: lowercase bone name -> canonical humanoid role.
static func bone_to_role(skel: Skeleton3D) -> Dictionary:
	var role_to_idx := map_humanoid_bones(skel)
	var out := {}
	for role in role_to_idx:
		var idx: int = role_to_idx[role]
		out[skel.get_bone_name(idx).to_lower()] = role
	return out


# Retargets `source_anim` from `source_skel` onto `target_skel` using rest-pose
# character-space basis conversion. `target_skel_path` is the NodePath from the
# target AnimationPlayer's root_node to `target_skel`.
static func retarget_animation(
	source_anim: Animation,
	source_skel: Skeleton3D,
	target_skel: Skeleton3D,
	target_skel_path: NodePath
) -> Animation:
	if source_anim == null or source_skel == null or target_skel == null:
		return null
	var src_roles := bone_to_role(source_skel)
	var dst_map := map_humanoid_bones(target_skel)
	if src_roles.is_empty() or dst_map.is_empty():
		return null

	var out := Animation.new()
	out.length = source_anim.length
	out.loop_mode = source_anim.loop_mode
	out.step = source_anim.step

	var skel_path_str := str(target_skel_path)
	var src_hips_y := _hips_height(source_skel, map_humanoid_bones(source_skel))
	var dst_hips_y := _hips_height(target_skel, dst_map)
	var height_ratio := dst_hips_y / maxf(src_hips_y, 0.05)

	for t in source_anim.get_track_count():
		var ttype := source_anim.track_get_type(t)
		if ttype != Animation.TYPE_ROTATION_3D and ttype != Animation.TYPE_POSITION_3D:
			continue
		var path := source_anim.track_get_path(t)
		if path.get_subname_count() == 0:
			continue
		var src_bone_name := str(path.get_subname(0))
		var role := str(src_roles.get(src_bone_name.to_lower(), ""))
		if role.is_empty() or not dst_map.has(role):
			continue
		var src_idx := source_skel.find_bone(src_bone_name)
		var dst_idx: int = dst_map[role]
		if src_idx < 0 or dst_idx < 0:
			continue
		var dst_bone_name := target_skel.get_bone_name(dst_idx)

		if ttype == Animation.TYPE_ROTATION_3D:
			var s_rest := source_skel.get_bone_rest(src_idx).basis.get_rotation_quaternion()
			var s_glob := source_skel.get_bone_global_rest(src_idx).basis.get_rotation_quaternion()
			var t_rest := target_skel.get_bone_rest(dst_idx).basis.get_rotation_quaternion()
			var t_glob := target_skel.get_bone_global_rest(dst_idx).basis.get_rotation_quaternion()
			var dst_track := out.add_track(Animation.TYPE_ROTATION_3D)
			out.track_set_path(dst_track, NodePath("%s:%s" % [skel_path_str, dst_bone_name]))
			out.track_set_interpolation_type(dst_track, source_anim.track_get_interpolation_type(t))
			for k in source_anim.track_get_key_count(t):
				var time := source_anim.track_get_key_time(t, k)
				var q_src := source_anim.rotation_track_interpolate(t, time)
				var d_local := s_rest.inverse() * q_src
				var d_world := s_glob * d_local * s_glob.inverse()
				var d_target := t_glob.inverse() * d_world * t_glob
				var q_dst := (t_rest * d_target).normalized()
				out.rotation_track_insert_key(dst_track, time, q_dst)
		elif ttype == Animation.TYPE_POSITION_3D and role == "Hips":
			var s_rest_pos := source_skel.get_bone_rest(src_idx).origin
			var t_rest_pos := target_skel.get_bone_rest(dst_idx).origin
			var s_parent_glob := _parent_global_rot(source_skel, src_idx)
			var t_parent_glob := _parent_global_rot(target_skel, dst_idx)
			var dst_track := out.add_track(Animation.TYPE_POSITION_3D)
			out.track_set_path(dst_track, NodePath("%s:%s" % [skel_path_str, dst_bone_name]))
			out.track_set_interpolation_type(dst_track, source_anim.track_get_interpolation_type(t))
			for k in source_anim.track_get_key_count(t):
				var time := source_anim.track_get_key_time(t, k)
				var p_src := source_anim.position_track_interpolate(t, time)
				var delta_world := s_parent_glob * (p_src - s_rest_pos)
				var delta_target := t_parent_glob.inverse() * (delta_world * height_ratio)
				out.position_track_insert_key(dst_track, time, t_rest_pos + delta_target)

	return out if out.get_track_count() > 0 else null


# Retargets every animation in `source_player` from `source_skel` onto `target_skel`
# and installs them into an AnimationPlayer under `target_root`.
static func retarget_player(
	source_skel: Skeleton3D,
	source_player: AnimationPlayer,
	target_root: Node3D,
	target_skel: Skeleton3D,
	library_name := &"retargeted"
) -> AnimationPlayer:
	if source_skel == null or source_player == null or target_root == null or target_skel == null:
		return null
	var dst_player := find_or_create_player(target_root)
	var lib := retarget_library(source_skel, source_player, target_skel, skeleton_path(dst_player, target_root, target_skel))
	if lib.get_animation_list().is_empty():
		return null
	var lib_key := library_name if dst_player.has_animation_library(&"") else &""
	if dst_player.has_animation_library(lib_key):
		dst_player.remove_animation_library(lib_key)
	dst_player.add_animation_library(lib_key, lib)
	return dst_player


# Retargets every animation in `source_player` onto `target_skel` and returns
# them in a new AnimationLibrary (empty if none could be retargeted). Library
# prefixes are dropped from clip names. `target_skel_path` is as for
# retarget_animation().
static func retarget_library(
	source_skel: Skeleton3D,
	source_player: AnimationPlayer,
	target_skel: Skeleton3D,
	target_skel_path: NodePath
) -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	for anim_name in source_player.get_animation_list():
		var src_clip := source_player.get_animation(anim_name)
		var retargeted := retarget_animation(src_clip, source_skel, target_skel, target_skel_path)
		var short_name := anim_name.get_slice("/", anim_name.get_slice_count("/") - 1)
		if retargeted != null and not lib.has_animation(short_name):
			lib.add_animation(short_name, retargeted)
	return lib


# Returns the first AnimationPlayer under `root`, adding one if there is none.
static func find_or_create_player(root: Node3D) -> AnimationPlayer:
	var players := root.find_children("*", "AnimationPlayer", true, false)
	if not players.is_empty():
		return players[0] as AnimationPlayer
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	root.add_child(player)
	return player


# NodePath from `player`'s root_node to `skel`, for animation track paths.
static func skeleton_path(player: AnimationPlayer, fallback_root: Node, skel: Skeleton3D) -> NodePath:
	var anim_root := player.get_node_or_null(player.root_node)
	if anim_root == null:
		anim_root = fallback_root
	return anim_root.get_path_to(skel)


# Precomputes rest poses and character-space axes for procedural locomotion.
static func build_procedural_rig(skel: Skeleton3D) -> Dictionary:
	var mapped := map_humanoid_bones(skel)
	var rig := {}
	for role in ["Hips", "Spine", "LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg", "LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm"]:
		if not mapped.has(role):
			continue
		var idx: int = mapped[role]
		var rest := skel.get_bone_rest(idx)
		var global_rest := skel.get_bone_global_rest(idx)
		var inv := global_rest.basis.inverse()
		rig[role] = {
			"idx": idx,
			"rest_rot": rest.basis.get_rotation_quaternion(),
			"rest_pos": rest.origin,
			"right": (inv * Vector3.RIGHT).normalized(),
			"up": (inv * Vector3.UP).normalized(),
		}
	return rig


# Applies a smooth procedural humanoid run/idle pose to `skel` using `rig` from build_procedural_rig().
static func apply_procedural_locomotion(skel: Skeleton3D, rig: Dictionary, phase: float, weight: float) -> void:
	if skel == null or rig.is_empty():
		return
	var s := sin(phase)
	var thigh_swing := 0.62 * weight
	var arm_swing := 0.52 * weight
	_pose_axis(skel, rig, "LeftUpperLeg", -s * thigh_swing)
	_pose_axis(skel, rig, "RightUpperLeg", s * thigh_swing)
	_pose_axis(skel, rig, "LeftLowerLeg", maxf(0.0, sin(phase + 0.5)) * 0.78 * weight)
	_pose_axis(skel, rig, "RightLowerLeg", maxf(0.0, -sin(phase + 0.5)) * 0.78 * weight)
	_pose_axis(skel, rig, "LeftUpperArm", s * arm_swing)
	_pose_axis(skel, rig, "RightUpperArm", -s * arm_swing)
	_pose_axis(skel, rig, "LeftLowerArm", -0.35 * weight)
	_pose_axis(skel, rig, "RightLowerArm", -0.35 * weight)
	_pose_axis(skel, rig, "Spine", 0.12 * weight)
	if rig.has("Hips"):
		var b: Dictionary = rig["Hips"]
		var bob := absf(sin(phase)) * 0.045 * weight
		var twist := Quaternion(b.up as Vector3, s * 0.08 * weight)
		skel.set_bone_pose_rotation(int(b.idx), (b.rest_rot as Quaternion) * twist)
		skel.set_bone_pose_position(int(b.idx), (b.rest_pos as Vector3) + Vector3(0.0, bob, 0.0))


static func _pose_axis(skel: Skeleton3D, rig: Dictionary, role: String, angle: float) -> void:
	if not rig.has(role):
		return
	var b: Dictionary = rig[role]
	skel.set_bone_pose_rotation(int(b.idx), (b.rest_rot as Quaternion) * Quaternion(b.right as Vector3, angle))


static func _hips_height(skel: Skeleton3D, role_map: Dictionary) -> float:
	if not role_map.has("Hips"):
		return 1.0
	return maxf(skel.get_bone_global_rest(int(role_map["Hips"])).origin.y, 0.05)


static func _parent_global_rot(skel: Skeleton3D, bone_idx: int) -> Quaternion:
	var parent := skel.get_bone_parent(bone_idx)
	if parent < 0:
		return Quaternion.IDENTITY
	return skel.get_bone_global_rest(parent).basis.get_rotation_quaternion()
