extends SceneTree

# Headless unit test runner for godot-mml.
# Run via: make test
#
# To add a suite: create tests/test_<name>.gd extending tests/test_suite.gd
# and add it to SUITES below.

const SUITES: Array[Script] = [
	preload("res://tests/test_parser.gd"),
	preload("res://tests/test_cache.gd"),
	preload("res://tests/test_skeleton.gd"),
	preload("res://tests/test_character.gd"),
	preload("res://tests/test_loader.gd"),
]


func _initialize() -> void:
	var passed := 0
	var failed := 0
	for script in SUITES:
		var suite: RefCounted = script.new()
		suite.tree = self
		suite.run()
		print("  %s: %d passed, %d failed" % [suite.suite_name(), suite.passed, suite.failed])
		passed += suite.passed
		failed += suite.failed

	print("godot-mml tests: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)
