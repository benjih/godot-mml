extends RefCounted

# Base class for test suites run by tests/run_tests.gd.
#
# Every method named `test_*` is run in declaration order. Override
# before_all()/after_all() for suite-wide setup and teardown. Use `tree.root`
# when a test needs a Node in the scene tree.
#
# A script error inside a test stops that test function early. The runner
# catches it and counts it as a failure (see run_tests.gd).

var tree: SceneTree
var passed := 0
var failed := 0
var current_test := ""


func suite_name() -> String:
	return (get_script() as Script).resource_path.get_file().get_basename().trim_prefix("test_")


func run() -> void:
	current_test = "before_all"
	before_all()
	for method in get_method_list():
		var method_name := str(method.name)
		if method_name.begins_with("test_"):
			current_test = method_name
			call(method_name)
	current_test = "after_all"
	after_all()
	current_test = ""


func before_all() -> void:
	pass


func after_all() -> void:
	pass


func _expect(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		printerr("FAIL [%s]: %s" % [location(), msg])


# "suite/test_name" for failure messages.
func location() -> String:
	return suite_name() if current_test.is_empty() else "%s/%s" % [suite_name(), current_test]
