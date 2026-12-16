extends SceneTree

# Headless unit test suite for godot-mml.
# Run via: make test

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_test_url_validation()
	_test_url_resolution()
	_test_parse_simple_character()
	_test_parse_nested_models_groups_and_anims()
	_test_parse_errors()
	_test_local_paths()
	_test_skinned_mesh_bounds()
	_test_cache_memory_and_disk()
	_test_skeleton_mapping_and_retargeting()
	_test_mml_character_lifecycle()

	print("godot-mml tests: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _expect(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: %s" % msg)


func _test_url_validation() -> void:
	_expect(MMLParser.is_valid_url("https://example.com/0.mml"), "https URL valid")
	_expect(MMLParser.is_valid_url("http://127.0.0.1:8080/a.glb"), "http URL valid")
	_expect(not MMLParser.is_valid_url(""), "empty URL invalid")
	_expect(not MMLParser.is_valid_url("javascript:alert(1)"), "javascript scheme invalid")
	_expect(not MMLParser.is_valid_url("file:///etc/passwd"), "file scheme invalid")
	_expect(not MMLParser.is_valid_url("https://example.com/bad url.mml"), "spaces invalid")
	_expect(not MMLParser.is_valid_url("https://example.com/a\nb"), "newline invalid")


func _test_url_resolution() -> void:
	var base := "https://cdn.example.com/avatars/hero.mml?v=2"
	_expect(
		MMLParser.resolve_url(base, "https://other.example/x.glb") == "https://other.example/x.glb",
		"absolute href unchanged"
	)
	_expect(
		MMLParser.resolve_url(base, "/shared/sword.glb") == "https://cdn.example.com/shared/sword.glb",
		"root-relative href resolved"
	)
	_expect(
		MMLParser.resolve_url(base, "body.glb") == "https://cdn.example.com/avatars/body.glb",
		"relative href resolved without query"
	)


func _test_parse_simple_character() -> void:
	var xml := '<m-character src="https://example.com/avatars/0.glb"></m-character>'
	var spec := MMLParser.parse_character(xml, "https://example.com/avatars/0.mml")
	_expect(spec.error == "", "simple character parsed without error")
	_expect(spec.src == "https://example.com/avatars/0.glb", "simple src matches")
	_expect(spec.anim == "", "simple anim empty")
	_expect(spec.anim_loop == true, "default anim_loop true")
	_expect(spec.anim_enabled == true, "default anim_enabled true")
	_expect(spec.models.is_empty(), "no child models")


func _test_parse_nested_models_groups_and_anims() -> void:
	var xml := """
		<m-character src="body.glb" anim="idle.glb" anim-loop="false" sx="2" sy="2" sz="2">
			<m-group x="1" y="2" z="3">
				<m-model socket="hand_r" src="/weapons/sword.glb" x="0.5" ry="90" sx="0.5" sy="0.5" sz="0.5"></m-model>
			</m-group>
			<m-animation src="run.glb" weight="0.8" loop="true"></m-animation>
		</m-character>
	"""
	var spec := MMLParser.parse_character(xml, "https://example.com/chars/knight.mml")
	_expect(spec.error == "", "nested character parsed without error")
	_expect(spec.src == "https://example.com/chars/body.glb", "nested body src")
	_expect(spec.anim == "https://example.com/chars/idle.glb", "nested primary anim")
	_expect(spec.anim_loop == false, "anim-loop false parsed")
	_expect(spec.scale == Vector3(2, 2, 2), "character scale parsed")
	_expect(spec.models.size() == 1, "one child model parsed")
	if spec.models.size() == 1:
		var m: Dictionary = spec.models[0]
		_expect(m.socket == "hand_r", "socket parsed")
		_expect(m.src == "https://example.com/weapons/sword.glb", "root-relative child model src")
		_expect((m.transform as Transform3D).origin.is_equal_approx(Vector3(1.5, 2.0, 3.0)), "group+model offset combined")
	_expect(spec.animations.size() == 1, "one m-animation parsed")
	if spec.animations.size() == 1:
		_expect(spec.animations[0].src == "https://example.com/chars/run.glb", "m-animation src")
		_expect(is_equal_approx(float(spec.animations[0].weight), 0.8), "m-animation weight")


func _test_parse_errors() -> void:
	var no_char := MMLParser.parse_character("<m-cube color='red'></m-cube>")
	_expect(no_char.error != "", "missing m-character returns error")
	var no_src := MMLParser.parse_character("<m-character></m-character>")
	_expect(no_src.error != "", "missing src returns error")
	var bad_src := MMLParser.parse_character('<m-character src="ftp://bad.example/a.glb"></m-character>')
	_expect(bad_src.error != "", "non-http src returns error")


func _test_local_paths() -> void:
	_expect(MMLParser.is_local_path("res://examples/avatar.mml"), "res:// path is local")
	_expect(MMLParser.is_local_path("user://avatars/a.mml"), "user:// path is local")
	_expect(not MMLParser.is_local_path("res://"), "bare res:// is not a path")
	_expect(not MMLParser.is_local_path("https://example.com/a.mml"), "https URL is not local")
	_expect(not MMLParser.is_local_path("/etc/passwd"), "absolute OS path is not local")

	var base := "res://examples/chars/hero.mml"
	_expect(MMLParser.resolve_url(base, "body.glb") == "res://examples/chars/body.glb", "res:// relative resolution")
	_expect(MMLParser.resolve_url(base, "/shared/sword.glb") == "res://shared/sword.glb", "res:// root-relative resolution")
	_expect(MMLParser.resolve_url("https://example.com/a.mml", "res://x.glb") == "res://x.glb", "res:// href kept as-is")

	var local_xml := '<m-character src="body.glb"><m-model src="/weapons/sword.glb"></m-model><m-animation src="https://example.com/run.glb"></m-animation></m-character>'
	var local_spec := MMLParser.parse_character(local_xml, base)
	_expect(local_spec.error == "", "local doc with local src parses")
	_expect(local_spec.src == "res://examples/chars/body.glb", "local doc src resolved")
	_expect(local_spec.models.size() == 1 and local_spec.models[0].src == "res://weapons/sword.glb", "local doc keeps local child model")
	_expect(local_spec.animations.size() == 1, "local doc keeps remote animation")
	_expect(local_spec.base_url == base, "spec records base_url")

	var remote := MMLParser.parse_character('<m-character src="res://secret.glb"></m-character>', "https://example.com/a.mml")
	_expect(remote.error != "", "remote doc cannot use res:// src")
	var remote_child := MMLParser.parse_character(
		'<m-character src="https://example.com/b.glb"><m-model src="user://x.glb"></m-model></m-character>',
		"https://example.com/a.mml"
	)
	_expect(remote_child.error == "" and remote_child.models.is_empty(), "remote doc drops user:// child model")

	var got := {}
	MMLCache.fetch(root, "res://examples/avatar.mml", 65536, func(ok: bool, data: PackedByteArray, err: String) -> void:
		got.ok = ok
		got.text = data.get_string_from_utf8()
		got.err = err
	)
	_expect(got.get("ok", false), "cache reads local res:// file")
	_expect(str(got.get("text", "")).contains("<m-character"), "local file contents returned")
	MMLCache.fetch(root, "res://examples/missing.mml", 65536, func(ok: bool, _d: PackedByteArray, err: String) -> void:
		got.missing_ok = ok
		got.missing_err = err
	)
	_expect(not got.get("missing_ok", true) and str(got.missing_err).contains("not found"), "missing local file reports error")
	_expect(MMLCache.peek("res://examples/avatar.mml").is_empty(), "local files are not cached")


func _test_skinned_mesh_bounds() -> void:
	# Mixamo/Blender-style rig: an "Armature" node scaled 0.01 (centimetres) holds
	# the skeleton and a skinned mesh authored in metres; the inverse bind matrix
	# scales mesh space up to bone space. The renderer draws the mesh at
	# 0.01 * rest * bind * vertex, i.e. 2 m tall here.
	var root := Node3D.new()
	var armature := Node3D.new()
	armature.scale = Vector3.ONE * 0.01
	root.add_child(armature)
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	armature.add_child(skel)
	skel.add_bone("Hips")
	skel.set_bone_rest(0, Transform3D.IDENTITY)
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.5, 2.0, 0.3)
	mesh.mesh = box
	skel.add_child(mesh)
	mesh.skeleton = NodePath("..")
	var skin := Skin.new()
	skin.add_named_bind("Hips", Transform3D.IDENTITY.scaled(Vector3.ONE * 100.0))
	mesh.skin = skin

	var bounds := MMLLoader.mesh_bounds(root)
	_expect(absf(bounds.size.y - 2.0) < 0.001, "skinned mesh measured via skeleton (got %.4f)" % bounds.size.y)

	mesh.skin = null
	var unskinned := MMLLoader.mesh_bounds(root)
	_expect(absf(unskinned.size.y - 0.02) < 0.0001, "unskinned mesh measured via node transform")
	root.free()


func _test_cache_memory_and_disk() -> void:
	var prev_dir := MMLCache.disk_cache_dir
	MMLCache.disk_cache_dir = "user://mml_cache_test"
	MMLCache.disk_cache_enabled = true
	MMLCache.clear(true)

	var url := "https://example.com/cache-test.mml"
	var payload := "hello-mml".to_utf8_buffer()
	_expect(MMLCache.peek(url).is_empty(), "cache starts empty")
	MMLCache.put(url, payload)
	_expect(MMLCache.peek(url) == payload, "memory cache returns stored bytes")

	# Clear memory only; peek should reload from disk.
	MMLCache.clear(false)
	_expect(MMLCache.peek(url) == payload, "disk cache reloads bytes after memory clear")

	MMLCache.evict(url)
	_expect(MMLCache.peek(url).is_empty(), "evict removes from memory and disk")
	MMLCache.clear(true)
	MMLCache.disk_cache_dir = prev_dir


func _test_skeleton_mapping_and_retargeting() -> void:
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


func _test_mml_character_lifecycle() -> void:
	var avatar := MMLCharacter.new()
	avatar.auto_load = false
	root.add_child(avatar)
	var failed_called := {"flag": false}
	avatar.load_failed.connect(func(_u: String, _e: String) -> void: failed_called.flag = true)
	avatar.load_url("not-a-url")
	_expect(failed_called.flag, "invalid URL emits load_failed")
	avatar.set_moving(true, 0.016)
	avatar.set_idle()
	avatar.set_preview_pose()
	avatar.free()
