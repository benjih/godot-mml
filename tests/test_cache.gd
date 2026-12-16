extends "res://tests/test_suite.gd"

# MMLCache: memory/disk caching and local file reads.


func test_cache_memory_and_disk() -> void:
	var prev_dir := MMLCache.disk_cache_dir
	MMLCache.disk_cache_dir = "user://mml_cache_test"
	MMLCache.disk_cache_enabled = true
	MMLCache.clear(true)

	var url := "https://example.com/cache-test.mml"
	var payload := "hello-mml".to_utf8_buffer()
	_expect(MMLCache.peek(url).is_empty(), "cache starts empty")
	MMLCache.put(url, payload)
	_expect(MMLCache.peek(url) == payload, "memory cache returns stored bytes")

	# Clear memory only; peek should reload from disk.
	MMLCache.clear(false)
	_expect(MMLCache.peek(url) == payload, "disk cache reloads bytes after memory clear")

	MMLCache.evict(url)
	_expect(MMLCache.peek(url).is_empty(), "evict removes from memory and disk")
	MMLCache.clear(true)
	MMLCache.disk_cache_dir = prev_dir


func test_local_file_reads() -> void:
	var got := {}
	MMLCache.fetch(tree.root, "res://examples/avatar.mml", 65536, func(ok: bool, data: PackedByteArray, err: String) -> void:
		got.ok = ok
		got.text = data.get_string_from_utf8()
		got.err = err
	)
	_expect(got.get("ok", false), "cache reads local res:// file")
	_expect(str(got.get("text", "")).contains("<m-character"), "local file contents returned")
	MMLCache.fetch(tree.root, "res://examples/missing.mml", 65536, func(ok: bool, _d: PackedByteArray, err: String) -> void:
		got.missing_ok = ok
		got.missing_err = err
	)
	_expect(not got.get("missing_ok", true) and str(got.missing_err).contains("not found"), "missing local file reports error")
	_expect(MMLCache.peek("res://examples/avatar.mml").is_empty(), "local files are not cached")
