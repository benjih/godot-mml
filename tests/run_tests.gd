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


# Counts GDScript runtime errors as test failures. A script error stops only
# the function it happens in, so without this a test that errors before its
# assertions would pass silently. Engine errors (ERROR_TYPE_ERROR, including
# push_error) are not counted: some tests trigger them deliberately.
class ScriptErrorCatcher extends Logger:
	var runner: Object

	func _log_error(
		function: String,
		file: String,
		line: int,
		code: String,
		_rationale: String,
		_editor_notify: bool,
		error_type: int,
		_script_backtraces: Array[ScriptBacktrace]
	) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			runner.on_script_error("%s (%s:%d in %s)" % [code, file, line, function])

	func _log_message(_message: String, _error: bool) -> void:
		pass


var _suite: RefCounted
var _suite_errors := 0
var _passed := 0
var _failed := 0


func _initialize() -> void:
	var catcher := ScriptErrorCatcher.new()
	catcher.runner = self
	OS.add_logger(catcher)
	# Kept in a separate function: a script error there stops only that
	# function, so we still reach quit() below instead of hanging.
	_run_suites()
	OS.remove_logger(catcher)

	print("godot-mml tests: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _run_suites() -> void:
	for script in SUITES:
		_suite = script.new()
		_suite_errors = 0
		_suite.tree = self
		_suite.run()
		var failed: int = _suite.failed + _suite_errors
		print("  %s: %d passed, %d failed" % [_suite.suite_name(), _suite.passed, failed])
		_passed += _suite.passed
		_failed += _suite.failed
		_suite = null


# Counted here rather than in the suite, so errors still count when the suite
# itself is broken (e.g. does not extend test_suite.gd).
func on_script_error(message: String) -> void:
	_failed += 1
	_suite_errors += 1
	var where := "runner"
	if _suite != null and _suite.has_method("location"):
		where = _suite.location()
	printerr("FAIL [%s]: script error: %s" % [where, message])
