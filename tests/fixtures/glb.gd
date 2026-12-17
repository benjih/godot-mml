extends RefCounted

# Builders for small test scenes and their GLB bytes, made with Godot's own
# glTF exporter so tests exercise real GLB parsing without binary fixtures.


static func glb_bytes(scene: Node) -> PackedByteArray:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_scene(scene, state)
	if err != OK:
		push_error("GLTF export of test scene failed: %s" % error_string(err))
	# generate_buffer still reads the live AnimationPlayer, so free afterwards.
	var bytes := doc.generate_buffer(state)
	scene.free()
	return bytes


static func write_file(path: String, data: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(data)


# Skeleton with Hips (rest y=1) and a hand_r child. Bones must be bound in a
# skin to come back as Skeleton3D bones after a glTF round-trip.
static func make_rig(scene: Node3D) -> Skeleton3D:
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	scene.add_child(skel)
	skel.owner = scene
	var hips := skel.add_bone("Hips")
	skel.set_bone_rest(hips, Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)))
	var hand := skel.add_bone("hand_r")
	skel.set_bone_parent(hand, hips)
	skel.set_bone_rest(hand, Transform3D(Basis.IDENTITY, Vector3(0.5, 0.3, 0)))
	skel.reset_bone_poses()
	return skel


# A 0.5 x 2.0 x 0.3 m box skinned to Hips, offset so its bounds are
# x[0.25, 0.75] y[0, 2]: off-centre on x so _finalize centring is observable.
static func make_body_scene(with_embedded_anim: bool) -> Node3D:
	var scene := Node3D.new()
	scene.name = "Body"
	var skel := make_rig(scene)
	add_skinned_box(scene, skel)
	if with_embedded_anim:
		add_anim_player(scene, "Walking")
	return scene


# Adds the 0.5 x 2.0 x 0.3 m box mesh, skinned to Hips, under `skel`.
static func add_skinned_box(scene: Node3D, skel: Skeleton3D) -> void:
	var box := BoxMesh.new()
	box.size = Vector3(0.5, 2.0, 0.3)
	var arrays := box.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	for i in verts.size():
		verts[i] += Vector3(0.5, 1.0, 0.0)
		bones.append_array([0, 0, 0, 0])
		weights.append_array([1.0, 0.0, 0.0, 0.0])
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.name = "BodyMesh"
	mi.mesh = mesh
	skel.add_child(mi)
	mi.owner = scene
	mi.skeleton = NodePath("..")
	var skin := Skin.new()
	for b in skel.get_bone_count():
		skin.add_named_bind(skel.get_bone_name(b), skel.get_bone_global_rest(b).affine_inverse())
	mi.skin = skin


static func make_prop_scene() -> Node3D:
	var scene := Node3D.new()
	scene.name = "Sword"
	var mi := MeshInstance3D.new()
	mi.name = "Blade"
	var box := BoxMesh.new()
	box.size = Vector3(0.05, 0.8, 0.02)
	mi.mesh = box
	scene.add_child(mi)
	mi.owner = scene
	return scene


# Animation-only GLB. Its bones are unskinned, so they import as plain nodes
# with no Skeleton3D: fine for merging clips, but it cannot be retargeted.
static func make_anim_scene(clip_name: String) -> Node3D:
	var scene := Node3D.new()
	scene.name = "Anim"
	make_rig(scene)
	add_anim_player(scene, clip_name)
	return scene


# Animation GLB with a skinned mesh, so it imports with a Skeleton3D and can be
# used as a retargeting source. Every clip has length `length`.
static func make_rigged_anim_scene(clip_names: Array, length := 1.0) -> Node3D:
	var scene := Node3D.new()
	scene.name = "RiggedAnim"
	var skel := make_rig(scene)
	add_skinned_box(scene, skel)
	for clip_name in clip_names:
		add_anim_player(scene, clip_name, length)
	return scene


# Adds a clip rotating Hips to the scene's AnimationPlayer (created if needed).
static func add_anim_player(scene: Node3D, clip_name: String, length := 1.0) -> void:
	var player := scene.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if player == null:
		player = AnimationPlayer.new()
		player.name = "AnimationPlayer"
		scene.add_child(player)
		player.owner = scene
		player.add_animation_library(&"", AnimationLibrary.new())
	var anim := Animation.new()
	anim.length = length
	var t := anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(t, NodePath("Skeleton3D:Hips"))
	anim.rotation_track_insert_key(t, 0.0, Quaternion.IDENTITY)
	anim.rotation_track_insert_key(t, 1.0, Quaternion(Vector3.UP, 0.5))
	player.get_animation_library(&"").add_animation(clip_name, anim)
