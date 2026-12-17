extends "res://tests/test_suite.gd"

# MMLParser: URL validation/resolution, local paths, <m-character> parsing.


func test_url_validation() -> void:
	_expect(MMLParser.is_valid_url("https://example.com/0.mml"), "https URL valid")
	_expect(MMLParser.is_valid_url("http://127.0.0.1:8080/a.glb"), "http URL valid")
	_expect(not MMLParser.is_valid_url(""), "empty URL invalid")
	_expect(not MMLParser.is_valid_url("javascript:alert(1)"), "javascript scheme invalid")
	_expect(not MMLParser.is_valid_url("file:///etc/passwd"), "file scheme invalid")
	_expect(not MMLParser.is_valid_url("https://example.com/bad url.mml"), "spaces invalid")
	_expect(not MMLParser.is_valid_url("https://example.com/a\nb"), "newline invalid")


func test_url_validation_requires_host() -> void:
	for url in ["https://", "http://", "https:///a.glb", "https://?q=1", "https://#frag", "https://:8080/a.glb", "https://user@/a.glb", "https://[]/a.glb"]:
		_expect(not MMLParser.is_valid_url(url), "URL without host invalid: %s" % url)
	for url in ["https://a", "https://example.com", "https://example.com?v=1", "https://example.com#top", "https://example.com:8443/a.glb", "https://user@example.com/a.glb", "http://[::1]:8080/a.glb"]:
		_expect(MMLParser.is_valid_url(url), "URL with host valid: %s" % url)


func test_url_resolution() -> void:
	var base := "https://cdn.example.com/avatars/hero.mml?v=2"
	_expect(
		MMLParser.resolve_url(base, "https://other.example/x.glb") == "https://other.example/x.glb",
		"absolute href unchanged"
	)
	_expect(
		MMLParser.resolve_url(base, "/shared/sword.glb") == "https://cdn.example.com/shared/sword.glb",
		"root-relative href resolved"
	)
	_expect(
		MMLParser.resolve_url(base, "body.glb") == "https://cdn.example.com/avatars/body.glb",
		"relative href resolved without query"
	)


func test_url_resolution_ignores_base_query_and_fragment() -> void:
	# [base, href, expected]
	var cases := [
		["https://x.com/d/a.mml#frag/x", "b.glb", "https://x.com/d/b.glb"],
		["https://x.com/d/a.mml#frag/x", "/b.glb", "https://x.com/b.glb"],
		["https://x.com/d/a.mml?v=1#frag/x", "b.glb", "https://x.com/d/b.glb"],
		["https://x.com/d/a.mml#f?q=/y", "b.glb", "https://x.com/d/b.glb"],
		["https://x.com#frag/x", "b.glb", "https://x.com/b.glb"],
		["https://x.com?p=/b", "/a.glb", "https://x.com/a.glb"],
		["https://x.com?p=/b", "a.glb", "https://x.com/a.glb"],
		["https://x.com/", "a.glb", "https://x.com/a.glb"],
		["https://x.com/d/", "a.glb#part", "https://x.com/d/a.glb#part"],
		# Any scheme marks an absolute URL, even ones that are not allowed;
		# is_allowed_src rejects those later.
		["https://x.com/d/a.mml", "ftp://bad.example/a.glb", "ftp://bad.example/a.glb"],
		["https://x.com/d/a.mml", "javascript:alert(1)", "javascript:alert(1)"],
		["https://x.com/d/a.mml", "HTTPS://x.com/b.glb", "HTTPS://x.com/b.glb"],
		# Colons later in a relative path are not schemes.
		["https://x.com/d/a.mml", "parts/a:b.glb", "https://x.com/d/parts/a:b.glb"],
	]
	for c in cases:
		var got := MMLParser.resolve_url(c[0], c[1])
		_expect(got == c[2], "resolve_url(%s, %s) == %s (got %s)" % [c[0], c[1], c[2], got])


func test_parse_simple_character() -> void:
	var xml := '<m-character src="https://example.com/avatars/0.glb"></m-character>'
	var spec := MMLParser.parse_character(xml, "https://example.com/avatars/0.mml")
	_expect(spec.error == "", "simple character parsed without error")
	_expect(spec.src == "https://example.com/avatars/0.glb", "simple src matches")
	_expect(spec.anim == "", "simple anim empty")
	_expect(spec.anim_loop == true, "default anim_loop true")
	_expect(spec.anim_enabled == true, "default anim_enabled true")
	_expect(spec.models.is_empty(), "no child models")


func test_parse_nested_models_groups_and_anims() -> void:
	var xml := """
		<m-character src="body.glb" anim="idle.glb" anim-loop="false" sx="2" sy="2" sz="2">
			<m-group x="1" y="2" z="3">
				<m-model socket="hand_r" src="/weapons/sword.glb" x="0.5" ry="90" sx="0.5" sy="0.5" sz="0.5"></m-model>
			</m-group>
			<m-animation src="run.glb" weight="0.8" loop="true"></m-animation>
		</m-character>
	"""
	var spec := MMLParser.parse_character(xml, "https://example.com/chars/knight.mml")
	_expect(spec.error == "", "nested character parsed without error")
	_expect(spec.src == "https://example.com/chars/body.glb", "nested body src")
	_expect(spec.anim == "https://example.com/chars/idle.glb", "nested primary anim")
	_expect(spec.anim_loop == false, "anim-loop false parsed")
	_expect(spec.scale == Vector3(2, 2, 2), "character scale parsed")
	_expect(spec.models.size() == 1, "one child model parsed")
	if spec.models.size() == 1:
		var m: Dictionary = spec.models[0]
		_expect(m.socket == "hand_r", "socket parsed")
		_expect(m.src == "https://example.com/weapons/sword.glb", "root-relative child model src")
		_expect((m.transform as Transform3D).origin.is_equal_approx(Vector3(1.5, 2.0, 3.0)), "group+model offset combined")
	_expect(spec.animations.size() == 1, "one m-animation parsed")
	if spec.animations.size() == 1:
		_expect(spec.animations[0].src == "https://example.com/chars/run.glb", "m-animation src")
		_expect(is_equal_approx(float(spec.animations[0].weight), 0.8), "m-animation weight")


func test_parse_errors() -> void:
	var no_char := MMLParser.parse_character("<m-cube color='red'></m-cube>")
	_expect(no_char.error != "", "missing m-character returns error")
	var no_src := MMLParser.parse_character("<m-character></m-character>")
	_expect(no_src.error != "", "missing src returns error")
	var bad_src := MMLParser.parse_character('<m-character src="ftp://bad.example/a.glb"></m-character>')
	_expect(bad_src.error != "", "non-http src returns error")


func test_local_paths() -> void:
	_expect(MMLParser.is_local_path("res://examples/avatar.mml"), "res:// path is local")
	_expect(MMLParser.is_local_path("user://avatars/a.mml"), "user:// path is local")
	_expect(not MMLParser.is_local_path("res://"), "bare res:// is not a path")
	_expect(not MMLParser.is_local_path("https://example.com/a.mml"), "https URL is not local")
	_expect(not MMLParser.is_local_path("/etc/passwd"), "absolute OS path is not local")

	var base := "res://examples/chars/hero.mml"
	_expect(MMLParser.resolve_url(base, "body.glb") == "res://examples/chars/body.glb", "res:// relative resolution")
	_expect(MMLParser.resolve_url(base, "/shared/sword.glb") == "res://shared/sword.glb", "res:// root-relative resolution")
	_expect(MMLParser.resolve_url("https://example.com/a.mml", "res://x.glb") == "res://x.glb", "res:// href kept as-is")

	var local_xml := '<m-character src="body.glb"><m-model src="/weapons/sword.glb"></m-model><m-animation src="https://example.com/run.glb"></m-animation></m-character>'
	var local_spec := MMLParser.parse_character(local_xml, base)
	_expect(local_spec.error == "", "local doc with local src parses")
	_expect(local_spec.src == "res://examples/chars/body.glb", "local doc src resolved")
	_expect(local_spec.models.size() == 1 and local_spec.models[0].src == "res://weapons/sword.glb", "local doc keeps local child model")
	_expect(local_spec.animations.size() == 1, "local doc keeps remote animation")
	_expect(local_spec.base_url == base, "spec records base_url")

	var remote := MMLParser.parse_character('<m-character src="res://secret.glb"></m-character>', "https://example.com/a.mml")
	_expect(remote.error != "", "remote doc cannot use res:// src")
	var remote_child := MMLParser.parse_character(
		'<m-character src="https://example.com/b.glb"><m-model src="user://x.glb"></m-model></m-character>',
		"https://example.com/a.mml"
	)
	_expect(remote_child.error == "" and remote_child.models.is_empty(), "remote doc drops user:// child model")


# The anim attribute must obey the same is_allowed_src rule as src, <m-model>
# and <m-animation>: a remote document may not reference local files.
func test_anim_attribute_must_be_allowed() -> void:
	var remote_base := "https://example.com/chars/a.mml"
	var body := 'src="https://example.com/body.glb"'
	for anim in ["res://secret.glb", "user://save.dat", "ftp://bad.example/a.glb"]:
		var spec := MMLParser.parse_character('<m-character %s anim="%s"></m-character>' % [body, anim], remote_base)
		_expect(spec.error == "" and spec.anim == "", "remote doc drops disallowed anim %s (got '%s')" % [anim, spec.anim])

	# A dropped anim behaves as if absent: the first <m-animation> becomes the primary anim.
	var fallback := MMLParser.parse_character(
		'<m-character %s anim="res://secret.glb"><m-animation src="run.glb"></m-animation></m-character>' % body,
		remote_base
	)
	_expect(fallback.anim == "https://example.com/chars/run.glb", "dropped anim falls back to first m-animation (got '%s')" % fallback.anim)

	# Allowed anims are unchanged.
	var relative := MMLParser.parse_character('<m-character %s anim="idle.glb"></m-character>' % body, remote_base)
	_expect(relative.anim == "https://example.com/chars/idle.glb", "remote doc keeps relative http anim (got '%s')" % relative.anim)
	var local := MMLParser.parse_character('<m-character src="body.glb" anim="idle.glb"></m-character>', "res://chars/a.mml")
	_expect(local.anim == "res://chars/idle.glb", "local doc keeps local anim (got '%s')" % local.anim)
