extends RefCounted

# Base class for test suites run by tests/run_tests.gd.
#
# Every method named `test_*` is run in declaration order. Override
# before_all()/after_all() for suite-wide setup and teardown. Use `tree.root`
# when a test needs a Node in the scene tree.

var tree: SceneTree
var passed := 0
var failed := 0


func suite_name() -> String:
	return (get_script() as Script).resource_path.get_file().get_basename().trim_prefix("test_")


func run() -> void:
	before_all()
	for method in get_method_list():
		var method_name := str(method.name)
		if method_name.begins_with("test_"):
			call(method_name)
	after_all()


func before_all() -> void:
	pass


func after_all() -> void:
	pass


func _expect(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		printerr("FAIL [%s]: %s" % [suite_name(), msg])
