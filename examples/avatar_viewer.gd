extends Node3D

# Minimal interactive viewer for testing MML (<m-character>) URLs.
# Paste an MML URL, click Load, and toggle Run/Idle or turntable spin.

# A local MML document shipped with the example. Paste any http(s) .mml or
# .glb URL, or another res:// / user:// path, to try a different avatar.
const DEFAULT_URL := "res://examples/avatar.mml"

var _avatar: MMLCharacter
var _url_edit: LineEdit
var _status: Label
var _running := false
var _spinning := true
# Kept alive so the browser-side callback isn't garbage collected.
var _js_load_callback: JavaScriptObject


func _ready() -> void:
	_avatar = MMLCharacter.new()
	_avatar.auto_load = false
	add_child(_avatar)
	_avatar.loaded.connect(func(loaded_url: String) -> void:
		_status.text = "Loaded: %s" % loaded_url if not loaded_url.is_empty() else "Cleared."
	)
	_avatar.load_failed.connect(func(_failed_url: String, err: String) -> void:
		_status.text = "Error: %s" % err
	)
	_build_ui()
	if OS.has_feature("web"):
		_setup_web_bridge()
	_load_current()


# In a browser build, `?url=...` on the page picks the initial avatar, and the
# embedding page can call `window.godotMmlLoad(url)` to load another one.
func _setup_web_bridge() -> void:
	var param: Variant = JavaScriptBridge.eval(
		"new URLSearchParams(window.location.search).get('url') || ''", true
	)
	if param is String and not (param as String).is_empty():
		_url_edit.text = param
	_js_load_callback = JavaScriptBridge.create_callback(_on_js_load)
	JavaScriptBridge.get_interface("window").set("godotMmlLoad", _js_load_callback)


func _on_js_load(args: Array) -> void:
	if args.is_empty():
		return
	_url_edit.text = str(args[0])
	_load_current()


func _process(delta: float) -> void:
	if _avatar == null:
		return
	if _spinning:
		_avatar.rotation.y += 0.5 * delta
	_avatar.set_moving(_running, delta)


func _load_current() -> void:
	var target := _url_edit.text.strip_edges()
	_status.text = "Loading..."
	_avatar.load_url(target, true)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	# Span the top of the viewport so long URLs can't widen the UI past it.
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	for side in ["left", "top", "right"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	layer.add_child(margin)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	margin.add_child(box)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)

	var toggles := HBoxContainer.new()
	toggles.add_theme_constant_override("separation", 16)
	box.add_child(toggles)

	_url_edit = LineEdit.new()
	_url_edit.text = DEFAULT_URL
	_url_edit.placeholder_text = "https://.../character.mml or res://.../character.mml"
	_url_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_url_edit.text_submitted.connect(func(_t: String) -> void: _load_current())
	row.add_child(_url_edit)

	var load_btn := Button.new()
	load_btn.text = "Load"
	load_btn.pressed.connect(_load_current)
	row.add_child(load_btn)

	var run_btn := CheckButton.new()
	run_btn.text = "Run"
	run_btn.toggled.connect(func(on: bool) -> void: _running = on)
	toggles.add_child(run_btn)

	var spin_btn := CheckButton.new()
	spin_btn.text = "Spin"
	spin_btn.button_pressed = true
	spin_btn.toggled.connect(func(on: bool) -> void: _spinning = on)
	toggles.add_child(spin_btn)

	_status = Label.new()
	_status.text = "Ready."
	# Truncate instead of growing to fit, which would widen the whole box.
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_child(_status)
