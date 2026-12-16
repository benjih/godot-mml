extends "res://tests/test_suite.gd"

# MMLSkeleton: humanoid bone mapping, retargeting, procedural rig.


func test_skeleton_mapping_and_retargeting() -> void:
	# Build a minimal Mixamo-named source skeleton and UE5-named target skeleton
	# with different rest orientations to verify retargeting math.
	var src_skel := Skeleton3D.new()
	src_skel.name = "MixamoSkel"
	var s_hips := src_skel.add_bone("mixamorig_Hips")
	src_skel.set_bone_rest(s_hips, Transform3D(Basis.IDENTITY, Vector3(0, 1.0, 0)))
	var s_thigh := src_skel.add_bone("mixamorig_LeftUpLeg")
	src_skel.set_bone_parent(s_thigh, s_hips)
	src_skel.set_bone_rest(s_thigh, Transform3D(Basis.IDENTITY, Vector3(0.1, 0, 0)))

	var dst_skel := Skeleton3D.new()
	dst_skel.name = "UE5Skel"
	var d_hips := dst_skel.add_bone("pelvis")
	# Rotated 90 deg around Z in rest pose (like UE5 Manny/Quinn)
	dst_skel.set_bone_rest(d_hips, Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(0, 0.5, 0)))
	var d_thigh := dst_skel.add_bone("thigh_l")
	dst_skel.set_bone_parent(d_thigh, d_hips)
	dst_skel.set_bone_rest(d_thigh, Transform3D(Basis.IDENTITY, Vector3(0, -0.1, 0)))

	var src_map := MMLSkeleton.map_humanoid_bones(src_skel)
	var dst_map := MMLSkeleton.map_humanoid_bones(dst_skel)
	_expect(src_map.get("Hips", -1) == s_hips and src_map.get("LeftUpperLeg", -1) == s_thigh, "Mixamo bones mapped")
	_expect(dst_map.get("Hips", -1) == d_hips and dst_map.get("LeftUpperLeg", -1) == d_thigh, "UE5 bones mapped")

	# Create an animation rotating LeftUpLeg +45 deg around +X (character right).
	var anim := Animation.new()
	anim.length = 1.0
	var track := anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(track, NodePath("MixamoSkel:mixamorig_LeftUpLeg"))
	anim.rotation_track_insert_key(track, 0.0, Quaternion.IDENTITY)
	anim.rotation_track_insert_key(track, 0.5, Quaternion(Vector3.RIGHT, PI * 0.25))

	var retargeted := MMLSkeleton.retarget_animation(anim, src_skel, dst_skel, NodePath("UE5Skel"))
	_expect(retargeted != null and retargeted.get_track_count() == 1, "retargeted animation created")
	if retargeted != null and retargeted.get_track_count() == 1:
		_expect(str(retargeted.track_get_path(0)) == "UE5Skel:thigh_l", "retargeted track path points to thigh_l")
		# At t=0.0, target should be at its exact rest rotation.
		var q0 := retargeted.rotation_track_interpolate(0, 0.0)
		var t_rest := dst_skel.get_bone_rest(d_thigh).basis.get_rotation_quaternion()
		_expect(q0.is_equal_approx(t_rest), "retargeted t=0 matches target rest rotation")
		# At t=0.5, world-space delta should match +45 deg around +X.
		var q1 := retargeted.rotation_track_interpolate(0, 0.5)
		var t_glob := dst_skel.get_bone_global_rest(d_thigh).basis.get_rotation_quaternion()
		var d_local := t_rest.inverse() * q1
		var d_world := t_glob * d_local * t_glob.inverse()
		var expected := Quaternion(Vector3.RIGHT, PI * 0.25)
		_expect(d_world.is_equal_approx(expected) or d_world.is_equal_approx(-expected), "retargeted t=0.5 preserves world-space rotation")

	# Verify procedural rig builds and applies cleanly.
	var rig := MMLSkeleton.build_procedural_rig(dst_skel)
	_expect(rig.has("Hips") and rig.has("LeftUpperLeg"), "procedural rig built for UE5 skeleton")
	MMLSkeleton.apply_procedural_locomotion(dst_skel, rig, 0.7, 1.0)

	src_skel.free()
	dst_skel.free()
