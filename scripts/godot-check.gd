extends SceneTree

# Compiles every GDScript and loads every scene in the project, then exits
# non-zero if any failed.


func _initialize() -> void:
	var files: Array[String] = []
	_collect("res://", files)
	var failed: Array[String] = []
	for path in files:
		var resource := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if resource == null:
			failed.append(path)
		elif resource is GDScript and not (resource as GDScript).can_instantiate():
			failed.append(path)
	if failed.is_empty():
		print("godot-check: %d files OK" % files.size())
		quit(0)
		return
	for path in failed:
		printerr("godot-check: failed to load %s" % path)
	quit(1)


func _collect(dir_path: String, files: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for sub in dir.get_directories():
		if sub.begins_with(".") or sub == "build" or (dir_path == "res://" and sub == "scripts"):
			continue
		_collect(dir_path.path_join(sub), files)
	for file in dir.get_files():
		if file.get_extension() in ["gd", "tscn"]:
			files.append(dir_path.path_join(file))
