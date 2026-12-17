class_name MMLCharacter
extends Node3D

# Drop-in Godot 4 Node3D that loads and displays an MML (<m-character>) avatar
# (or falls back to an optional `fallback_scene` while loading or on error).
#
# Supports:
#   - Embedded or external MML animations (<m-character anim="..."> / <m-animation>)
#   - Retargeting a game's own humanoid AnimationPlayer onto loaded MML avatars
#   - Smooth procedural humanoid locomotion fallback when no clips are present

signal loaded(url: String)
signal load_failed(url: String, error: String)
signal model_changed

## Optional MML document URL (<m-character>) or direct .glb URL.
@export var url := ""
## Optional PackedScene shown when `url` is empty, while loading, or on failure.
@export var fallback_scene: PackedScene
## If true, grounds the loaded MML model at y = 0 and scales it to `target_height`.
@export var normalize_height := true
## Target unscaled height in meters when `normalize_height` is enabled.
@export var target_height := MMLLoader.DEFAULT_TARGET_HEIGHT
## Automatically load `url` on _ready().
@export var auto_load := true
## Drive a procedural humanoid run cycle when the loaded model has no animations.
@export var enable_procedural_locomotion := true
## Speed of the procedural run cycle (radians/sec).
@export var procedural_run_speed := 10.5
## The game's own animation GLBs (URLs or res:// / user:// paths) to retarget
## onto every loaded avatar. Local paths work even for remote MMLs, since the
## game chose them. Their clips take priority over the avatar's own.
@export var animation_sources: Array[String] = []

# Animation libraries holding game-supplied clips (set_retarget_source() and
# animation_sources), in priority order. They win over the avatar's own clips.
const PREFERRED_LIBRARIES: Array[String] = ["retargeted", MMLLoader.GAME_LIBRARY]

var is_custom := false

var _model: Node3D
var _anim_player: AnimationPlayer
var _run_anim := ""
var _idle_anim := ""
var _stand_anim := ""
var _skeleton: Skeleton3D
var _procedural_rig: Dictionary = {}
var _phase := 0.0
var _run_blend := 0.0
var _request_id := 0
var _base_model_pos := Vector3.ZERO
var _retarget_src_skel: Skeleton3D
var _retarget_src_player: AnimationPlayer


func _ready() -> void:
	if _model == null and fallback_scene != null:
		_install_fallback()
	if auto_load and not url.strip_edges().is_empty():
		load_url(url, true)


## Loads a new MML URL (empty string reverts to `fallback_scene`).
func load_url(new_url: String, force_reload := false, bypass_cache := false) -> void:
	var clean := new_url.strip_edges()
	if not force_reload and clean == url and _model != null:
		return
	url = clean
	_request_id += 1
	var req_id := _request_id
	if clean.is_empty():
		_install_fallback()
		loaded.emit("")
		return
	if _model == null and fallback_scene != null:
		_install_fallback()
	var opts := {
		"normalize_height": normalize_height,
		"target_height": target_height,
		"bypass_cache": bypass_cache,
		"animation_sources": animation_sources,
	}
	MMLLoader.load_character(self, clean, func(ok: bool, built: Node3D, err: String) -> void:
		if is_queued_for_deletion() or req_id != _request_id:
			if built != null:
				built.queue_free()
			return
		if not ok or built == null:
			if is_custom:
				_install_fallback()
			load_failed.emit(clean, err)
			return
		_install_model(built, true)
		loaded.emit(clean)
	, opts)


## Re-fetches the current `url`, bypassing memory and disk caches.
func reload() -> void:
	if not url.strip_edges().is_empty():
		load_url(url, true, true)


## Clears the current MML URL and reverts to `fallback_scene` (or empty).
func clear() -> void:
	load_url("")


## Registers a source humanoid Skeleton3D + AnimationPlayer whose clips will be
## retargeted onto any loaded MML avatar that has a compatible skeleton.
func set_retarget_source(source_skeleton: Skeleton3D, source_anim_player: AnimationPlayer) -> void:
	_retarget_src_skel = source_skeleton
	_retarget_src_player = source_anim_player
	if is_custom and _model != null and _skeleton != null:
		_apply_retargeting()
		_inspect_animations()


## Updates locomotion animation state (call from _process).
func set_moving(moving: bool, delta: float) -> void:
	if _anim_player != null and not _run_anim.is_empty():
		if moving:
			if _anim_player.current_animation != _run_anim or not _anim_player.is_playing():
				_anim_player.play(_run_anim)
			_anim_player.speed_scale = 1.15
		else:
			set_idle()
		return

	if not enable_procedural_locomotion:
		return
	var target := 1.0 if moving else 0.0
	_run_blend = move_toward(_run_blend, target, 12.0 * delta)
	if _run_blend > 0.001:
		_phase = fmod(_phase + delta * procedural_run_speed, TAU)

	if _skeleton != null and not _procedural_rig.is_empty():
		MMLSkeleton.apply_procedural_locomotion(_skeleton, _procedural_rig, _phase, _run_blend)
	elif _model != null:
		_model.position = _base_model_pos + Vector3(0.0, absf(sin(_phase)) * 0.08 * _run_blend, 0.0)
		_model.rotation.x = 0.08 * _run_blend


## Holds the avatar in an idle pose.
func set_idle() -> void:
	if _anim_player != null:
		if not _idle_anim.is_empty():
			if _anim_player.current_animation != _idle_anim or not _anim_player.is_playing():
				_anim_player.play(_idle_anim)
			_anim_player.speed_scale = 1.0
			return
		var stand := _stand_anim if not _stand_anim.is_empty() else _run_anim
		if not stand.is_empty() and (_anim_player.current_animation != stand or _anim_player.is_playing()):
			_anim_player.play(stand)
			_anim_player.seek(0.0, true)
			_anim_player.pause()
		return
	if _skeleton != null and not _procedural_rig.is_empty():
		MMLSkeleton.apply_procedural_locomotion(_skeleton, _procedural_rig, 0.0, 0.0)
	elif _model != null:
		_model.position = _base_model_pos
		_model.rotation = Vector3.ZERO


## Resets locomotion blend and holds a neutral standing pose (e.g. for UI previews).
func set_preview_pose() -> void:
	_run_blend = 0.0
	_phase = 0.0
	set_idle()


func get_skeleton() -> Skeleton3D:
	return _skeleton


func get_animation_player() -> AnimationPlayer:
	return _anim_player


func get_model_root() -> Node3D:
	return _model


func _install_fallback() -> void:
	if fallback_scene == null:
		if _model != null:
			_model.queue_free()
			_model = null
		is_custom = false
		_anim_player = null
		_skeleton = null
		_procedural_rig.clear()
		model_changed.emit()
		return
	var node := fallback_scene.instantiate() as Node3D
	_install_model(node, false)


func _install_model(model: Node3D, custom: bool) -> void:
	if _model != null:
		_model.queue_free()
	_model = model
	is_custom = custom
	_phase = 0.0
	_run_blend = 0.0
	add_child(_model)
	_base_model_pos = _model.position
	_skeleton = MMLSkeleton.find_skeleton(_model)
	_procedural_rig = MMLSkeleton.build_procedural_rig(_skeleton) if _skeleton != null else {}
	if custom and _skeleton != null and _retarget_src_skel != null and _retarget_src_player != null:
		_apply_retargeting()
	_inspect_animations()
	set_idle()
	model_changed.emit()


func _apply_retargeting() -> void:
	if _model == null or _skeleton == null:
		return
	if not is_instance_valid(_retarget_src_skel) or not is_instance_valid(_retarget_src_player):
		return
	MMLSkeleton.retarget_player(_retarget_src_skel, _retarget_src_player, _model, _skeleton)


# Returns the first clip whose name (ignoring any "library/" prefix) equals
# `exact`, else the first that contains `part`, checking `groups` in order.
# Case-insensitive. Returns "" if nothing matches.
static func _pick_animation(groups: Array[PackedStringArray], exact: String, part: String) -> String:
	for group in groups:
		for n in group:
			if n.get_slice("/", n.get_slice_count("/") - 1).to_lower() == exact:
				return n
		for n in group:
			if n.get_slice("/", n.get_slice_count("/") - 1).to_lower().contains(part):
				return n
	return ""


func _inspect_animations() -> void:
	_anim_player = null
	_run_anim = ""
	_idle_anim = ""
	_stand_anim = ""
	if _model == null:
		return
	var players := _model.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	_anim_player = players[0] as AnimationPlayer
	var names := _anim_player.get_animation_list()
	if names.is_empty():
		return
	# Group clip names by priority: each preferred library, then everything else.
	var groups: Array[PackedStringArray] = []
	var preferred := {}
	for lib in PREFERRED_LIBRARIES:
		var group := PackedStringArray()
		for n in names:
			if n.begins_with(lib + "/"):
				group.append(n)
				preferred[n] = true
		groups.append(group)
	var rest := PackedStringArray()
	for n in names:
		if not preferred.has(n):
			rest.append(n)
	groups.append(rest)

	_run_anim = _pick_animation(groups, "running", "run")
	_stand_anim = _pick_animation(groups, "walking", "walk")
	_idle_anim = _pick_animation(groups, "idle", "idle")
	if _run_anim.is_empty():
		_run_anim = _stand_anim
	if _run_anim.is_empty():
		for group in groups:
			if not group.is_empty():
				_run_anim = group[0]
				break
	var run_clip := _anim_player.get_animation(_run_anim)
	if run_clip != null:
		run_clip.loop_mode = Animation.LOOP_LINEAR
	if not _idle_anim.is_empty():
		var idle_clip := _anim_player.get_animation(_idle_anim)
		if idle_clip != null:
			idle_clip.loop_mode = Animation.LOOP_LINEAR
