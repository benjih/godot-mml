class_name MMLLoader
extends RefCounted

# Async loader that fetches MML character documents (or direct GLB URLs),
# instantiates them with GLTFDocument, attaches nested <m-model> sockets,
# merges external <m-character anim="..."> / <m-animation> clips, and
# optionally grounds & normalizes the resulting Node3D to a target height.

const MAX_MML_BYTES := 65536
const MAX_GLB_BYTES := 50 * 1024 * 1024
const DEFAULT_TARGET_HEIGHT := 1.67
# Animation library holding clips from the "animation_sources" option.
const GAME_LIBRARY := &"game"


# Loads an MML character URL (or direct .glb URL) asynchronously. `url` may
# also be a local res:// or user:// path to a .mml or .glb file.
# Options Dictionary (all optional):
#   - "normalize_height": bool (default true)
#   - "target_height": float (default 1.67)
#   - "bypass_cache": bool (default false)
#   - "animation_sources": Array of GLB URLs or res:// / user:// paths supplied
#     by the game (default []). Local paths are allowed whatever the MML's
#     origin, because the game chose them, not the MML. Their clips are
#     retargeted onto the avatar's skeleton into a "game" animation library;
#     on a name clash the first listed source wins. Sources that cannot be
#     fetched or have no Skeleton3D + AnimationPlayer are skipped.
# Calls `callback(ok: bool, model: Node3D, error: String)`.
static func load_character(host: Node, url: String, callback: Callable, options := {}) -> void:
	var clean := url.strip_edges()
	if not (MMLParser.is_valid_url(clean) or MMLParser.is_local_path(clean)):
		callback.call(false, null, "URL must start with http://, https://, res:// or user://.")
		return
	var bypass := bool(options.get("bypass_cache", false))
	MMLCache.fetch(host, clean, MAX_GLB_BYTES, func(ok: bool, data: PackedByteArray, err: String) -> void:
		if not is_instance_valid(host):
			return
		if not ok:
			callback.call(false, null, err)
			return
		if is_glb(data):
			var node := instantiate_glb(data)
			if node == null:
				callback.call(false, null, "Could not decode GLB model.")
				return
			_apply_animation_sources(host, _finalize(node, Vector3.ONE, options), options, callback)
			return
		if data.size() > MAX_MML_BYTES:
			callback.call(false, null, "MML document exceeds maximum size.")
			return
		var spec := MMLParser.parse_character(data.get_string_from_utf8(), clean)
		if str(spec.get("error", "")) != "":
			callback.call(false, null, str(spec.error))
			return
		_load_spec(host, spec, options, callback)
	, bypass)


# Returns true if `bytes` begins with the binary glTF ("glTF") magic header.
static func is_glb(bytes: PackedByteArray) -> bool:
	return bytes.size() >= 12 and bytes[0] == 0x67 and bytes[1] == 0x6C and bytes[2] == 0x54 and bytes[3] == 0x46


# Decodes a binary GLB buffer into a Node3D scene tree using Godot's GLTFDocument.
static func instantiate_glb(bytes: PackedByteArray) -> Node3D:
	if bytes.is_empty():
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_buffer(bytes, "", state) != OK:
		return null
	var scene := doc.generate_scene(state)
	if scene is Node3D:
		return scene as Node3D
	if scene != null:
		scene.free()
	return null


# Computes the merged local-space AABB of all MeshInstance3D nodes under `root`.
static func mesh_bounds(root: Node3D) -> AABB:
	var merged := AABB()
	var found := false
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.mesh == null:
			continue
		var local := _mesh_to_root(root, mesh) * mesh.get_aabb()
		merged = local if not found else merged.merge(local)
		found = true
	return merged if found else AABB(Vector3(-0.4, 0.0, -0.4), Vector3(0.8, DEFAULT_TARGET_HEIGHT, 0.8))


static func _load_spec(host: Node, spec: Dictionary, options: Dictionary, callback: Callable) -> void:
	var base := str(spec.get("base_url", ""))
	var urls: Array[String] = [str(spec.src)]
	var anim_url := str(spec.get("anim", ""))
	if MMLParser.is_allowed_src(anim_url, base) and not urls.has(anim_url):
		urls.append(anim_url)
	for anim_entry in spec.get("animations", []):
		var asrc := str(anim_entry.src)
		if MMLParser.is_allowed_src(asrc, base) and not urls.has(asrc):
			urls.append(asrc)
	for entry in spec.get("models", []):
		var msrc := str(entry.src)
		if MMLParser.is_allowed_src(msrc, base) and not urls.has(msrc):
			urls.append(msrc)

	var bypass := bool(options.get("bypass_cache", false))
	var results := {}
	var state := {"remaining": urls.size(), "failed": false}
	for u in urls:
		MMLCache.fetch(host, u, MAX_GLB_BYTES, func(ok: bool, data: PackedByteArray, err: String) -> void:
			if not is_instance_valid(host) or state.failed:
				return
			if not ok:
				if u == str(spec.src):
					state.failed = true
					callback.call(false, null, "Failed to download character model: %s" % err)
					return
				results[u] = PackedByteArray()
			else:
				results[u] = data
			state.remaining -= 1
			if state.remaining == 0:
				var built := _build_from_spec(spec, results, options)
				if built == null:
					callback.call(false, null, "Could not decode character GLB.")
				else:
					_apply_animation_sources(host, built, options, callback)
		, bypass)


static func _build_from_spec(spec: Dictionary, blobs: Dictionary, options: Dictionary) -> Node3D:
	var main_bytes: PackedByteArray = blobs.get(str(spec.src), PackedByteArray())
	var model := instantiate_glb(main_bytes)
	if model == null:
		return null

	var skeleton := MMLSkeleton.find_skeleton(model)

	for entry in spec.get("models", []):
		var bytes: PackedByteArray = blobs.get(str(entry.src), PackedByteArray())
		if bytes.is_empty():
			continue
		var part := instantiate_glb(bytes)
		if part == null:
			continue
		part.transform = entry.transform as Transform3D
		var socket := str(entry.get("socket", ""))
		if not socket.is_empty() and skeleton != null and skeleton.find_bone(socket) >= 0:
			var attachment := BoneAttachment3D.new()
			attachment.bone_name = socket
			skeleton.add_child(attachment)
			attachment.add_child(part)
		else:
			model.add_child(part)

	var anim_urls: Array[String] = []
	var primary_anim := str(spec.get("anim", ""))
	if not primary_anim.is_empty():
		anim_urls.append(primary_anim)
	for anim_entry in spec.get("animations", []):
		var asrc := str(anim_entry.src)
		if not asrc.is_empty() and not anim_urls.has(asrc):
			anim_urls.append(asrc)

	for i in anim_urls.size():
		var anim_bytes: PackedByteArray = blobs.get(anim_urls[i], PackedByteArray())
		if not anim_bytes.is_empty():
			_merge_animation_glb(model, anim_bytes, "mml_%d" % i if i > 0 else "mml")

	var char_scale: Vector3 = spec.get("scale", Vector3.ONE)
	return _finalize(model, char_scale, options)


# Fetches options.animation_sources, retargets their clips onto `root`'s
# skeleton into the GAME_LIBRARY animation library, then calls back with `root`.
static func _apply_animation_sources(host: Node, root: Node3D, options: Dictionary, callback: Callable) -> void:
	var urls: Array[String] = []
	for source in options.get("animation_sources", []):
		var u := str(source).strip_edges()
		if (MMLParser.is_valid_url(u) or MMLParser.is_local_path(u)) and not urls.has(u):
			urls.append(u)
	var skeleton := MMLSkeleton.find_skeleton(root)
	if urls.is_empty() or skeleton == null:
		callback.call(true, root, "")
		return

	var bypass := bool(options.get("bypass_cache", false))
	var blobs := {}
	var state := {"remaining": urls.size()}
	for u in urls:
		MMLCache.fetch(host, u, MAX_GLB_BYTES, func(ok: bool, data: PackedByteArray, _err: String) -> void:
			if not is_instance_valid(host):
				if is_instance_valid(root):
					root.free()
				return
			blobs[u] = data if ok else PackedByteArray()
			state.remaining -= 1
			if state.remaining > 0:
				return
			var player := MMLSkeleton.find_or_create_player(root)
			var skel_path := MMLSkeleton.skeleton_path(player, root, skeleton)
			var lib := AnimationLibrary.new()
			for url in urls: # listed order, so the first source wins on a name clash
				_add_retargeted_clips(lib, blobs[url], skeleton, skel_path)
			if lib.get_animation_list().is_empty():
				if player.get_animation_library_list().is_empty():
					player.free() # created above and not needed
			else:
				if player.has_animation_library(GAME_LIBRARY):
					player.remove_animation_library(GAME_LIBRARY)
				player.add_animation_library(GAME_LIBRARY, lib)
			callback.call(true, root, "")
		, bypass)


# Adds clips from an animation GLB, retargeted onto `skeleton`, to `lib`
# (skipping names already present). Does nothing if `bytes` is not a GLB with
# a Skeleton3D and an AnimationPlayer.
static func _add_retargeted_clips(lib: AnimationLibrary, bytes: PackedByteArray, skeleton: Skeleton3D, skel_path: NodePath) -> void:
	if not is_glb(bytes):
		return
	var scene := instantiate_glb(bytes)
	if scene == null:
		return
	var src_skel := MMLSkeleton.find_skeleton(scene)
	var players := scene.find_children("*", "AnimationPlayer", true, false)
	if src_skel != null and not players.is_empty():
		var clips := MMLSkeleton.retarget_library(src_skel, players[0] as AnimationPlayer, skeleton, skel_path)
		for clip_name in clips.get_animation_list():
			if not lib.has_animation(clip_name):
				lib.add_animation(clip_name, clips.get_animation(clip_name))
	scene.free()


static func _merge_animation_glb(target: Node3D, anim_bytes: PackedByteArray, lib_hint: String) -> void:
	var anim_scene := instantiate_glb(anim_bytes)
	if anim_scene == null:
		return
	var src_players := anim_scene.find_children("*", "AnimationPlayer", true, false)
	if src_players.is_empty():
		anim_scene.free()
		return
	var src_player := src_players[0] as AnimationPlayer
	var dst_players := target.find_children("*", "AnimationPlayer", true, false)
	var dst_player: AnimationPlayer
	if dst_players.is_empty():
		dst_player = AnimationPlayer.new()
		dst_player.name = "AnimationPlayer"
		target.add_child(dst_player)
	else:
		dst_player = dst_players[0] as AnimationPlayer

	var lib := AnimationLibrary.new()
	for anim_name in src_player.get_animation_list():
		var clip := src_player.get_animation(anim_name)
		if clip != null:
			lib.add_animation(anim_name, clip.duplicate())
	if lib.get_animation_list().size() > 0:
		var lib_name := StringName(lib_hint) if dst_player.has_animation_library(&"") else &""
		dst_player.add_animation_library(lib_name, lib)
	anim_scene.free()


static func _finalize(model: Node3D, mml_scale: Vector3, options: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "MMLModelRoot"
	root.add_child(model)

	var normalize := bool(options.get("normalize_height", true))
	var target_height := float(options.get("target_height", DEFAULT_TARGET_HEIGHT))
	if not normalize:
		model.scale = mml_scale
		return root

	var bounds := mesh_bounds(model)
	var height := maxf(bounds.size.y, 0.05)
	var uniform := target_height / height
	var sx := maxf(absf(mml_scale.x), 0.01)
	var sy := maxf(absf(mml_scale.y), 0.01)
	var sz := maxf(absf(mml_scale.z), 0.01)
	var aspect := Vector3(sx / sy, 1.0, sz / sy)
	model.scale = Vector3.ONE * uniform * aspect
	var center_x := (bounds.position.x + bounds.end.x) * 0.5
	var center_z := (bounds.position.z + bounds.end.z) * 0.5
	model.position = Vector3(
		-center_x * model.scale.x,
		-bounds.position.y * model.scale.y,
		-center_z * model.scale.z
	)
	return root


# Transform from a mesh's vertex space to `root` space, as the renderer applies it.
# A skinned mesh is drawn through its skeleton (bone rest pose * inverse bind
# matrix), not through its own node transform. These differ when the rig has a
# unit-conversion node (e.g. an "Armature" scaled 0.01 for centimetres) between
# the skeleton and the mesh, so using the node transform would mis-measure it.
static func _mesh_to_root(root: Node3D, mesh: MeshInstance3D) -> Transform3D:
	if mesh.skin != null:
		var skeleton := mesh.get_node_or_null(mesh.skeleton) as Skeleton3D
		if skeleton != null:
			var skin := mesh.skin
			for i in skin.get_bind_count():
				var bone := skin.get_bind_bone(i)
				if bone < 0:
					bone = skeleton.find_bone(skin.get_bind_name(i))
				if bone >= 0 and bone < skeleton.get_bone_count():
					return _local_transform(root, skeleton) * skeleton.get_bone_global_rest(bone) * skin.get_bind_pose(i)
	return _local_transform(root, mesh)


static func _local_transform(root: Node3D, node: Node3D) -> Transform3D:
	var xform := Transform3D.IDENTITY
	var current: Node = node
	while current != null and current != root:
		if current is Node3D:
			xform = (current as Node3D).transform * xform
		current = current.get_parent()
	return xform
