extends "res://tests/test_suite.gd"

# MMLCharacter node lifecycle.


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
