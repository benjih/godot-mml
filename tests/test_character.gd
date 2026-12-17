extends "res://tests/test_suite.gd"

# MMLCharacter node lifecycle and animation selection.

const GLB := preload("res://tests/fixtures/glb.gd")
const BASE := "https://char-test.example/"

var _prev_disk_cache := true


func before_all() -> void:
	_prev_disk_cache = MMLCache.disk_cache_enabled
	MMLCache.disk_cache_enabled = false
	MMLCache.clear()
	MMLCache.put(BASE + "body.glb", GLB.glb_bytes(GLB.make_body_scene(false)))
	# The avatar's own clips, shipped by the MML.
	MMLCache.put(BASE + "own_run.glb", GLB.glb_bytes(GLB.make_anim_scene("Running")))
	MMLCache.put(BASE + "own_idle.glb", GLB.glb_bytes(GLB.make_anim_scene("Idle")))
	MMLCache.put(BASE + "avatar.mml", (
		'<m-character src="body.glb" anim="own_run.glb"><m-animation src="own_idle.glb"></m-animation></m-character>'
	).to_utf8_buffer())
	# The game's clips, with the same names.
	MMLCache.put(BASE + "game.glb", GLB.glb_bytes(GLB.make_rigged_anim_scene(["Running", "Idle"])))


func after_all() -> void:
	MMLCache.clear()
	MMLCache.disk_cache_enabled = _prev_disk_cache


func test_mml_character_lifecycle() -> void:
	var avatar := MMLCharacter.new()
	avatar.auto_load = false
	tree.root.add_child(avatar)
	var failed_called := {"flag": false}
	avatar.load_failed.connect(func(_u: String, _e: String) -> void: failed_called.flag = true)
	avatar.load_url("not-a-url")
	_expect(failed_called.flag, "invalid URL emits load_failed")
	avatar.set_moving(true, 0.016)
	avatar.set_idle()
	avatar.set_preview_pose()
	avatar.free()


func test_avatar_plays_own_clips_by_default() -> void:
	var avatar := _load_avatar([])
	if avatar == null:
		return
	avatar.set_moving(true, 0.016)
	_expect(_current(avatar) == "Running", "moving plays the avatar's own run clip (got '%s')" % _current(avatar))
	avatar.set_idle()
	_expect(_current(avatar) == "mml_1/Idle", "idle plays the avatar's own idle clip (got '%s')" % _current(avatar))
	avatar.free()


func test_animation_sources_take_priority() -> void:
	var avatar := _load_avatar([BASE + "game.glb"])
	if avatar == null:
		return
	avatar.set_moving(true, 0.016)
	_expect(_current(avatar) == "game/Running", "moving prefers the game's run clip (got '%s')" % _current(avatar))
	avatar.set_idle()
	_expect(_current(avatar) == "game/Idle", "idle prefers the game's idle clip (got '%s')" % _current(avatar))
	avatar.free()


func test_retarget_source_takes_priority() -> void:
	var avatar := _load_avatar([])
	if avatar == null:
		return
	var source := GLB.make_rigged_anim_scene(["Running", "Idle"])
	tree.root.add_child(source)
	avatar.set_retarget_source(source.get_node("Skeleton3D"), source.get_node("AnimationPlayer"))
	avatar.set_moving(true, 0.016)
	_expect(_current(avatar) == "retargeted/Running", "moving prefers set_retarget_source clips (got '%s')" % _current(avatar))
	avatar.free()
	source.free()


# Loads BASE/avatar.mml into a new MMLCharacter in the tree. Everything is
# cached, so loading completes before load_url returns.
func _load_avatar(sources: Array[String]) -> MMLCharacter:
	var avatar := MMLCharacter.new()
	avatar.auto_load = false
	avatar.animation_sources = sources
	tree.root.add_child(avatar)
	var result := {"loaded": false, "err": ""}
	avatar.loaded.connect(func(_u: String) -> void: result.loaded = true)
	avatar.load_failed.connect(func(_u: String, e: String) -> void: result.err = e)
	avatar.load_url(BASE + "avatar.mml")
	_expect(result.loaded, "avatar loads (%s)" % result.err)
	if not result.loaded:
		avatar.free()
		return null
	return avatar


func _current(avatar: MMLCharacter) -> String:
	var player := avatar.get_animation_player()
	return str(player.current_animation) if player != null else "<no AnimationPlayer>"
