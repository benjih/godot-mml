class_name MMLCache
extends RefCounted

# Memory + optional disk cache for fetched MML documents and GLB assets,
# with in-flight request deduplication so concurrent loads of the same URL
# only issue a single HTTP request.

const DEFAULT_TIMEOUT := 20.0
const DEFAULT_DISK_DIR := "user://mml_cache"

static var disk_cache_enabled := true
static var disk_cache_dir := DEFAULT_DISK_DIR

static var _memory: Dictionary = {} # url -> PackedByteArray
static var _inflight: Dictionary = {} # url -> Array[Callable]


# Clears the in-memory cache and (if `include_disk` is true) deletes cached files on disk.
static func clear(include_disk := false) -> void:
	_memory.clear()
	if include_disk:
		_clear_disk()


# Removes a single URL from memory and disk cache.
static func evict(url: String) -> void:
	_memory.erase(url)
	var bin_path := _disk_path(url)
	if FileAccess.file_exists(bin_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(bin_path))


# Stores bytes in the cache (useful for preloading or unit tests).
static func put(url: String, data: PackedByteArray) -> void:
	_memory[url] = data
	if disk_cache_enabled:
		_write_disk(url, data)


# Returns cached bytes for `url` if present in memory or on disk, else empty.
static func peek(url: String) -> PackedByteArray:
	if _memory.has(url):
		return _memory[url] as PackedByteArray
	if disk_cache_enabled:
		var disk := _read_disk(url)
		if not disk.is_empty():
			_memory[url] = disk
			return disk
	return PackedByteArray()


# Fetches `url` asynchronously, serving from memory/disk cache unless `bypass_cache` is true.
# Local res:// and user:// paths are read straight from disk and never cached.
# Calls `callback(ok: bool, data: PackedByteArray, error: String)`.
static func fetch(
	host: Node,
	url: String,
	max_bytes: int,
	callback: Callable,
	bypass_cache := false,
	timeout := DEFAULT_TIMEOUT
) -> void:
	if MMLParser.is_local_path(url):
		_read_local(url, max_bytes, callback)
		return
	if not bypass_cache:
		var cached := peek(url)
		if not cached.is_empty():
			callback.call(true, cached, "")
			return

	if _inflight.has(url):
		(_inflight[url] as Array).append(callback)
		return
	_inflight[url] = [callback]

	var http := HTTPRequest.new()
	http.timeout = timeout
	http.body_size_limit = max_bytes
	var parent: Node = host.get_tree().root if host.is_inside_tree() else host
	# Deferred so callers can fetch from _ready() while the root is still
	# adding the main scene; `start` below waits for the node's ready signal.
	parent.add_child.call_deferred(http)

	http.request_completed.connect(func(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
		http.queue_free()
		var waiters: Array = _inflight.get(url, [])
		_inflight.erase(url)
		var ok := result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300 and not body.is_empty()
		var err := ""
		if ok:
			put(url, body)
		elif result != HTTPRequest.RESULT_SUCCESS:
			err = "Network error (%d)." % result
		else:
			err = "HTTP %d." % code
		for cb in waiters:
			if cb is Callable and (cb as Callable).is_valid():
				(cb as Callable).call(ok, body if ok else PackedByteArray(), err)
	)

	var start := func() -> void:
		if not is_instance_valid(http):
			return
		var start_err := http.request(url)
		if start_err != OK:
			http.queue_free()
			var waiters: Array = _inflight.get(url, [])
			_inflight.erase(url)
			for cb in waiters:
				if cb is Callable and (cb as Callable).is_valid():
					(cb as Callable).call(false, PackedByteArray(), "Could not start request.")
	if http.is_node_ready():
		start.call()
	else:
		http.ready.connect(start, CONNECT_ONE_SHOT)


static func _read_local(path: String, max_bytes: int, callback: Callable) -> void:
	if not FileAccess.file_exists(path):
		callback.call(false, PackedByteArray(), "File not found: %s" % path)
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		callback.call(false, PackedByteArray(), "Could not open %s." % path)
		return
	if max_bytes > 0 and file.get_length() > max_bytes:
		callback.call(false, PackedByteArray(), "File exceeds maximum size.")
		return
	var data := file.get_buffer(file.get_length())
	if data.is_empty():
		callback.call(false, PackedByteArray(), "File is empty: %s" % path)
		return
	callback.call(true, data, "")


static func _disk_path(url: String) -> String:
	return disk_cache_dir.path_join(url.sha256_text() + ".bin")


static func _read_disk(url: String) -> PackedByteArray:
	var path := _disk_path(url)
	if not FileAccess.file_exists(path):
		return PackedByteArray()
	return FileAccess.get_file_as_bytes(path)


static func _write_disk(url: String, data: PackedByteArray) -> void:
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(disk_cache_dir)) != OK:
		return
	var file := FileAccess.open(_disk_path(url), FileAccess.WRITE)
	if file != null:
		file.store_buffer(data)


static func _clear_disk() -> void:
	var abs_dir := ProjectSettings.globalize_path(disk_cache_dir)
	var dir := DirAccess.open(abs_dir)
	if dir == null:
		return
	for file in dir.get_files():
		if file.ends_with(".bin"):
			dir.remove(file)
