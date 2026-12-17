extends "res://tests/test_suite.gd"

# MMLLoader: mesh bounds and end-to-end loading of MML documents and GLBs.

# Real GLB bytes are generated from in-memory scenes (see fixtures/glb.gd), then
# served from the memory cache (http URLs) or written under user:// (local
# paths). Both paths complete synchronously, so no network or awaiting needed.

const GLB := preload("res://tests/fixtures/glb.gd")
const E2E_BASE := "https://e2e.example/chars/"
const E2E_DIR := "user://mml_e2e_test"

var _prev_disk_cache := true


func before_all() -> void:
	_prev_disk_cache = MMLCache.disk_cache_enabled
	MMLCache.disk_cache_enabled = false
	MMLCache.clear()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(E2E_DIR))

	var body := GLB.glb_bytes(GLB.make_body_scene(false))
	MMLCache.put(E2E_BASE + "body.glb", body)
	MMLCache.put(E2E_BASE + "body_anim.glb", GLB.glb_bytes(GLB.make_body_scene(true)))
	MMLCache.put(E2E_BASE + "sword.glb", GLB.glb_bytes(GLB.make_prop_scene()))
	MMLCache.put(E2E_BASE + "run.glb", GLB.glb_bytes(GLB.make_anim_scene("Running")))
	MMLCache.put(E2E_BASE + "idle.glb", GLB.glb_bytes(GLB.make_anim_scene("Idle")))
	GLB.write_file(E2E_DIR + "/body.glb", body)
	# Game-supplied animation sources: one local, one remote, overlapping on "Running".
	GLB.write_file(E2E_DIR + "/game_anims.glb", GLB.glb_bytes(GLB.make_rigged_anim_scene(["Running", "Idle"], 1.0)))
	MMLCache.put(E2E_BASE + "game_extra.glb", GLB.glb_bytes(GLB.make_rigged_anim_scene(["Running", "Jump"], 2.0)))


func after_all() -> void:
	MMLCache.clear()
	MMLCache.disk_cache_enabled = _prev_disk_cache
	var dir := DirAccess.open(E2E_DIR)
	if dir != null:
		for f in dir.get_files():
			dir.remove(f)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(E2E_DIR))

func test_skinned_mesh_bounds() -> void:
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


func test_direct_glb() -> void:
	_expect(MMLLoader.is_glb(MMLCache.peek(E2E_BASE + "body.glb")), "generated body bytes are GLB")
	var res := _load(E2E_BASE + "body.glb")
	_expect(res.ok, "direct GLB URL loads (%s)" % res.err)
	if not res.ok:
		return
	var root: Node3D = res.model
	_expect(root.name == "MMLModelRoot" and root.get_child_count() == 1, "loaded model wrapped in MMLModelRoot")
	_expect(MMLSkeleton.find_skeleton(root) != null, "skeleton survives GLB round-trip")
	var b := MMLLoader.mesh_bounds(root)
	_expect(absf(b.size.y - MMLLoader.DEFAULT_TARGET_HEIGHT) < 0.001, "normalized to default height (got %.4f)" % b.size.y)
	_expect(absf(b.position.y) < 0.001, "grounded at y=0 (got %.4f)" % b.position.y)
	var c := b.get_center()
	_expect(absf(c.x) < 0.001 and absf(c.z) < 0.001, "centered on x/z (got %s)" % c)
	root.free()


func test_scale_options() -> void:
	MMLCache.put(E2E_BASE + "scaled.mml", '<m-character src="body.glb" sx="2" sy="2" sz="2"></m-character>'.to_utf8_buffer())
	MMLCache.put(E2E_BASE + "wide.mml", '<m-character src="body.glb" sx="2" sy="1" sz="1"></m-character>'.to_utf8_buffer())

	var raw := _load(E2E_BASE + "scaled.mml", {"normalize_height": false})
	_expect(raw.ok, "scaled MML loads without normalization (%s)" % raw.err)
	if raw.ok:
		var model: Node3D = raw.model.get_child(0)
		_expect(model.scale.is_equal_approx(Vector3(2, 2, 2)), "MML scale applied directly (got %s)" % model.scale)
		var h := MMLLoader.mesh_bounds(raw.model).size.y
		_expect(absf(h - 4.0) < 0.001, "unnormalized 2m mesh scaled to 4m (got %.4f)" % h)
		raw.model.free()

	var tall := _load(E2E_BASE + "scaled.mml", {"target_height": 3.0})
	_expect(tall.ok, "custom target_height loads (%s)" % tall.err)
	if tall.ok:
		var h := MMLLoader.mesh_bounds(tall.model).size.y
		_expect(absf(h - 3.0) < 0.001, "normalized to custom target_height, ignoring uniform MML scale (got %.4f)" % h)
		tall.model.free()

	var wide := _load(E2E_BASE + "wide.mml")
	_expect(wide.ok, "non-uniform MML scale loads (%s)" % wide.err)
	if wide.ok:
		var s: Vector3 = wide.model.get_child(0).scale
		_expect(is_equal_approx(s.x, s.y * 2.0) and is_equal_approx(s.z, s.y), "non-uniform MML scale kept as aspect ratio (got %s)" % s)
		var h := MMLLoader.mesh_bounds(wide.model).size.y
		_expect(absf(h - MMLLoader.DEFAULT_TARGET_HEIGHT) < 0.001, "non-uniform scale still normalized to height (got %.4f)" % h)
		wide.model.free()


func test_sockets_and_animations() -> void:
	var xml := """
		<m-character src="body.glb" anim="run.glb">
			<m-model socket="hand_r" src="sword.glb" x="0.1"></m-model>
			<m-model socket="no_such_bone" src="sword.glb" x="0.2"></m-model>
			<m-model src="sword.glb" x="0.3"></m-model>
			<m-animation src="idle.glb"></m-animation>
		</m-character>
	"""
	MMLCache.put(E2E_BASE + "knight.mml", xml.to_utf8_buffer())
	var res := _load(E2E_BASE + "knight.mml")
	_expect(res.ok, "MML with sockets and animations loads (%s)" % res.err)
	if not res.ok:
		return
	var root: Node3D = res.model
	var model: Node3D = root.get_child(0)
	var skel := MMLSkeleton.find_skeleton(root)

	var socketed: Array[Node3D] = []
	for a in skel.find_children("*", "BoneAttachment3D", true, false):
		if (a as BoneAttachment3D).bone_name == "hand_r":
			for part in a.get_children():
				socketed.append(part as Node3D)
	_expect(socketed.size() == 1, "socketed model attached under hand_r BoneAttachment3D (got %d)" % socketed.size())
	if socketed.size() == 1:
		_expect(is_equal_approx(socketed[0].position.x, 0.1), "socketed model keeps its MML offset")
		_expect(not socketed[0].find_children("*", "MeshInstance3D", true, false).is_empty(), "socketed model has its mesh")

	var unsocketed_x: Array[float] = []
	for child in model.get_children():
		if child is Node3D and child != skel and not child.find_children("*", "MeshInstance3D", true, false).is_empty():
			unsocketed_x.append(snappedf((child as Node3D).position.x, 0.001))
	unsocketed_x.sort()
	_expect(unsocketed_x == [0.2, 0.3], "unknown socket and socketless models attach to model root (got %s)" % [unsocketed_x])

	var players := root.find_children("*", "AnimationPlayer", true, false)
	_expect(players.size() == 1, "one AnimationPlayer after merging animation GLBs")
	if players.size() == 1:
		var p := players[0] as AnimationPlayer
		_expect(p.has_animation("Running"), "primary anim merged into default library (got %s)" % p.get_animation_list())
		_expect(p.has_animation("mml_1/Idle"), "m-animation merged into mml_1 library (got %s)" % p.get_animation_list())
	root.free()


func test_embedded_animation_library() -> void:
	MMLCache.put(E2E_BASE + "embedded.mml", '<m-character src="body_anim.glb" anim="run.glb"></m-character>'.to_utf8_buffer())
	var res := _load(E2E_BASE + "embedded.mml")
	_expect(res.ok, "body with embedded animations loads (%s)" % res.err)
	if not res.ok:
		return
	var players: Array[Node] = res.model.find_children("*", "AnimationPlayer", true, false)
	_expect(players.size() == 1, "embedded AnimationPlayer reused for merged clips")
	if players.size() == 1:
		var p := players[0] as AnimationPlayer
		_expect(p.has_animation("Walking"), "embedded clip kept in default library (got %s)" % p.get_animation_list())
		_expect(p.has_animation("mml/Running"), "primary anim moved to mml library when default is taken (got %s)" % p.get_animation_list())
	res.model.free()


func test_local_and_optional_failures() -> void:
	var direct := _load(E2E_DIR + "/body.glb")
	_expect(direct.ok, "local user:// GLB loads (%s)" % direct.err)
	if direct.ok:
		direct.model.free()

	GLB.write_file(E2E_DIR + "/partial.mml", """
		<m-character src="body.glb" anim="missing_anim.glb">
			<m-model socket="hand_r" src="missing_part.glb"></m-model>
			<m-animation src="missing_extra.glb"></m-animation>
		</m-character>
	""".to_utf8_buffer())
	var partial := _load(E2E_DIR + "/partial.mml")
	_expect(partial.ok, "missing optional assets do not fail the load (%s)" % partial.err)
	if partial.ok:
		var skel := MMLSkeleton.find_skeleton(partial.model)
		var attached := 0
		for a in skel.find_children("*", "BoneAttachment3D", true, false):
			if (a as BoneAttachment3D).bone_name == "hand_r":
				attached += a.get_child_count()
		_expect(attached == 0, "missing socket model is skipped")
		_expect(partial.model.find_children("*", "AnimationPlayer", true, false).is_empty(), "missing animations add no AnimationPlayer")
		partial.model.free()

	GLB.write_file(E2E_DIR + "/nobody.mml", '<m-character src="missing_body.glb"></m-character>'.to_utf8_buffer())
	var nobody := _load(E2E_DIR + "/nobody.mml")
	_expect(not nobody.ok and str(nobody.err).begins_with("Failed to download character model"), "missing main src fails the load (got '%s')" % nobody.err)


func test_errors() -> void:
	var bad_url := _load("ftp://e2e.example/a.glb")
	_expect(not bad_url.ok and bad_url.model == null, "unsupported URL scheme rejected")

	# The two corrupt-GLB cases below make Godot log glTF parse ERRORs; expected.
	var corrupt := "glTF".to_utf8_buffer()
	corrupt.append_array(PackedByteArray([2, 0, 0, 0, 255, 255, 255, 255, 1, 2, 3, 4]))
	MMLCache.put(E2E_BASE + "corrupt.glb", corrupt)
	var c := _load(E2E_BASE + "corrupt.glb")
	_expect(not c.ok and c.err == "Could not decode GLB model.", "corrupt GLB reports decode error (got '%s')" % c.err)

	MMLCache.put(E2E_BASE + "corrupt_body.mml", '<m-character src="corrupt.glb"></m-character>'.to_utf8_buffer())
	var cb := _load(E2E_BASE + "corrupt_body.mml")
	_expect(not cb.ok and cb.err == "Could not decode character GLB.", "MML with corrupt body GLB fails (got '%s')" % cb.err)

	MMLCache.put(E2E_BASE + "nochar.mml", "<m-cube></m-cube>".to_utf8_buffer())
	var nc := _load(E2E_BASE + "nochar.mml")
	_expect(not nc.ok and str(nc.err).contains("m-character"), "non-character MML reports parser error (got '%s')" % nc.err)

	var huge := PackedByteArray()
	huge.resize(MMLLoader.MAX_MML_BYTES + 1)
	huge.fill(32)
	MMLCache.put(E2E_BASE + "huge.mml", huge)
	var h := _load(E2E_BASE + "huge.mml")
	_expect(not h.ok and h.err == "MML document exceeds maximum size.", "oversized MML rejected (got '%s')" % h.err)


# Runs MMLLoader.load_character and returns {ok, model, err}. Every URL used in
# these tests resolves from cache or local disk, so the callback fires before
# load_character returns; `called` guards against that assumption breaking.
func _load(url: String, options := {}) -> Dictionary:
	var out := {"ok": false, "model": null, "err": "callback not called synchronously", "called": false}
	MMLLoader.load_character(tree.root, url, func(ok: bool, model: Node3D, err: String) -> void:
		out.ok = ok
		out.model = model
		out.err = err
		out.called = true
	, options)
	if out.called and not out.ok and out.model != null:
		out.model.free()
		out.model = null
	return out


# --- Game-supplied animation sources -------------------------------------------
# options.animation_sources come from the game, not the MML, so local paths are
# allowed even for a remote MML. Their clips are retargeted onto the avatar's
# skeleton into a "game" library.

func test_animation_sources_retargeted_onto_remote_avatar() -> void:
	MMLCache.put(E2E_BASE + "own_anim.mml", '<m-character src="body.glb" anim="run.glb"></m-character>'.to_utf8_buffer())
	var res := _load(E2E_BASE + "own_anim.mml", {"animation_sources": [E2E_DIR + "/game_anims.glb", E2E_BASE + "game_extra.glb"]})
	_expect(res.ok, "remote MML with local + remote animation sources loads (%s)" % res.err)
	if not res.ok:
		return
	var players: Array[Node] = res.model.find_children("*", "AnimationPlayer", true, false)
	_expect(players.size() == 1, "game clips share the avatar's AnimationPlayer (got %d)" % players.size())
	if players.size() != 1:
		res.model.free()
		return
	var p := players[0] as AnimationPlayer
	_expect(p.has_animation("Running"), "MML's own clip kept (got %s)" % p.get_animation_list())
	for clip in ["game/Running", "game/Idle", "game/Jump"]:
		_expect(p.has_animation(clip), "%s present (got %s)" % [clip, p.get_animation_list()])
	if p.has_animation("game/Running"):
		var run := p.get_animation("game/Running")
		_expect(is_equal_approx(run.length, 1.0), "first listed source wins on name clash (length %.2f)" % run.length)
		var path := run.track_get_path(0)
		var target := p.get_node(p.root_node).get_node_or_null(NodePath(str(path).get_slice(":", 0))) as Skeleton3D
		_expect(target != null and target == MMLSkeleton.find_skeleton(res.model), "game clip targets the avatar's skeleton (path %s)" % path)
		_expect(target != null and target.find_bone(str(path.get_subname(0))) >= 0, "game clip targets an avatar bone (path %s)" % path)
	res.model.free()


func test_animation_sources_on_direct_glb() -> void:
	var res := _load(E2E_BASE + "body.glb", {"animation_sources": [E2E_DIR + "/game_anims.glb"]})
	_expect(res.ok, "direct GLB with animation source loads (%s)" % res.err)
	if res.ok:
		var players: Array[Node] = res.model.find_children("*", "AnimationPlayer", true, false)
		_expect(players.size() == 1 and (players[0] as AnimationPlayer).has_animation("game/Idle"), "direct GLB gets game clips")
		res.model.free()


func test_unusable_animation_sources_ignored() -> void:
	var sources := [
		E2E_DIR + "/missing.glb",          # not found
		"ftp://e2e.example/a.glb",         # unsupported scheme
		E2E_BASE + "run.glb",              # no Skeleton3D, cannot retarget
		E2E_BASE + "nochar.mml",           # not a GLB
	]
	MMLCache.put(E2E_BASE + "nochar.mml", "<m-cube></m-cube>".to_utf8_buffer())
	var res := _load(E2E_BASE + "body.glb", {"animation_sources": sources})
	_expect(res.ok, "unusable animation sources do not fail the load (%s)" % res.err)
	if res.ok:
		var has_game := false
		for p in res.model.find_children("*", "AnimationPlayer", true, false):
			has_game = has_game or (p as AnimationPlayer).has_animation_library(&"game")
		_expect(not has_game, "no game library from unusable sources")
		res.model.free()
