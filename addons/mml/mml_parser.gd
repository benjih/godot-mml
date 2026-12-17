class_name MMLParser
extends RefCounted

# Parses static MML (<m-character>) documents into a structured specification.
# Spec reference: https://mml.io/docs/reference/elements/m-character
#
# Supported elements:
#   - <m-character src="..." anim="..." anim-loop="..." anim-enabled="..."
#                  anim-start-time="..." anim-pause-time="..."
#                  x/y/z rx/ry/rz sx/sy/sz>
#   - Nested <m-group x/y/z rx/ry/rz sx/sy/sz>
#   - Nested <m-model src="..." socket="..." x/y/z rx/ry/rz sx/sy/sz>
#   - Nested <m-animation src="..." weight="..." loop="..." ratio="...">

const MAX_URL_LENGTH := 1024
const MAX_CHILD_MODELS := 32
const MAX_ANIMATIONS := 16


# Returns true if `url` is a well-formed http:// or https:// URL.
static func is_valid_url(url: String, max_length := MAX_URL_LENGTH) -> bool:
	var trimmed := url.strip_edges()
	if trimmed.is_empty() or trimmed.length() > max_length:
		return false
	if not (trimmed.begins_with("https://") or trimmed.begins_with("http://")):
		return false
	for i in trimmed.length():
		var code := trimmed.unicode_at(i)
		if code <= 32 or code == 127:
			return false
	return not _url_host(trimmed).is_empty()


# Returns the host of a "scheme://..." URL, or "" if it has none: the authority
# (up to the first / ? or #) without any "user@" prefix or ":port" suffix.
# Bracketed IPv6 literals keep their brackets.
static func _url_host(url: String) -> String:
	var start := url.find("://") + 3
	var end := url.length()
	for sep in ["/", "?", "#"]:
		var i := url.find(sep, start)
		if i >= 0 and i < end:
			end = i
	var authority := url.substr(start, end - start)
	authority = authority.substr(authority.rfind("@") + 1)
	if authority.begins_with("["):
		var close := authority.find("]")
		return authority.substr(0, close + 1) if close > 1 else ""
	var colon := authority.find(":")
	return authority if colon < 0 else authority.substr(0, colon)


# Returns true if `path` is a Godot resource or user-data path (res:// or user://).
static func is_local_path(path: String, max_length := MAX_URL_LENGTH) -> bool:
	var trimmed := path.strip_edges()
	if trimmed.length() > max_length:
		return false
	if not (trimmed.begins_with("res://") or trimmed.begins_with("user://")):
		return false
	if trimmed.length() <= trimmed.find("://") + 3:
		return false
	for i in trimmed.length():
		var code := trimmed.unicode_at(i)
		if code <= 32 or code == 127:
			return false
	return true


# Returns true if a document loaded from `base_url` may load `src`.
# Any document may reference http(s) URLs; only local documents (res:// or
# user://) may reference local paths, so a remote document cannot read files.
static func is_allowed_src(src: String, base_url: String) -> bool:
	if is_valid_url(src):
		return true
	return is_local_path(base_url) and is_local_path(src)


# Resolves `href` (absolute, root-relative, or path-relative) against `base_url`.
static func resolve_url(base_url: String, href: String) -> String:
	var trimmed := href.strip_edges()
	if trimmed.is_empty():
		return ""
	if _has_scheme(trimmed):
		return trimmed
	var scheme_end := base_url.find("://")
	if scheme_end < 0:
		return trimmed
	# Drop the base's ?query and #fragment first: either may contain "/", which
	# would otherwise be mistaken for part of the path.
	var clean_base := base_url
	for sep in ["?", "#"]:
		var idx := clean_base.find(sep, scheme_end + 3)
		if idx >= 0:
			clean_base = clean_base.substr(0, idx)
	var origin: String
	if is_local_path(clean_base):
		# res:// and user:// have no host: "/a.glb" means the root of that space.
		origin = clean_base.substr(0, scheme_end + 2)
	else:
		var path_start := clean_base.find("/", scheme_end + 3)
		origin = clean_base if path_start < 0 else clean_base.substr(0, path_start)
	if trimmed.begins_with("/"):
		return origin + trimmed
	var last_slash := clean_base.rfind("/")
	var dir := (clean_base + "/") if last_slash < scheme_end + 3 else clean_base.substr(0, last_slash + 1)
	return dir + trimmed


# Returns true if `href` starts with a URL scheme ("letter *(letter / digit /
# + / - / .) :" per RFC 3986), i.e. it is absolute and must not be resolved.
static func _has_scheme(href: String) -> bool:
	var colon := href.find(":")
	if colon < 1:
		return false
	for i in colon:
		var c := href[i]
		var is_alpha := (c >= "a" and c <= "z") or (c >= "A" and c <= "Z")
		if i == 0 and not is_alpha:
			return false
		if not (is_alpha or (c >= "0" and c <= "9") or c in ["+", "-", "."]):
			return false
	return true


# Parses an MML document string containing an <m-character> element.
# Returns a Dictionary:
#   {
#     "src": String,
#     "anim": String,
#     "anim_loop": bool,
#     "anim_enabled": bool,
#     "anim_start_time": int,
#     "anim_pause_time": int,
#     "pos": Vector3,
#     "rot_deg": Vector3,
#     "scale": Vector3,
#     "models": Array[Dictionary],      # [{"src", "socket", "transform"}]
#     "animations": Array[Dictionary],  # [{"src", "weight", "loop", "ratio"}]
#     "base_url": String,               # the document's own URL or path
#     "error": String,
#   }
static func parse_character(text: String, base_url := "") -> Dictionary:
	var wrapped := "<mml-root>%s</mml-root>" % text.strip_edges()
	var parser := XMLParser.new()
	if parser.open_buffer(wrapped.to_utf8_buffer()) != OK:
		return {"error": "Invalid MML markup."}

	var found_character := false
	var in_character := false
	var char_depth := 0
	var depth := 0

	var src := ""
	var anim := ""
	var anim_loop := true
	var anim_enabled := true
	var anim_start_time := 0
	var anim_pause_time := -1
	var char_pos := Vector3.ZERO
	var char_rot := Vector3.ZERO
	var char_scale := Vector3.ONE
	var models: Array[Dictionary] = []
	var animations: Array[Dictionary] = []
	var group_stack: Array[Transform3D] = []

	while parser.read() == OK:
		var node_type := parser.get_node_type()
		if node_type == XMLParser.NODE_ELEMENT:
			var tag := parser.get_node_name().to_lower()
			var empty := parser.is_empty()
			if not empty:
				depth += 1
			var attrs := _read_attrs(parser)
			if tag == "m-character" and not found_character:
				found_character = true
				in_character = not empty
				char_depth = depth
				src = resolve_url(base_url, str(attrs.get("src", "")))
				anim = resolve_url(base_url, str(attrs.get("anim", "")))
				if not is_allowed_src(anim, base_url):
					anim = ""
				anim_loop = _attr_bool(attrs, "anim-loop", true)
				anim_enabled = _attr_bool(attrs, "anim-enabled", true)
				anim_start_time = int(attrs.get("anim-start-time", "0"))
				anim_pause_time = int(attrs["anim-pause-time"]) if attrs.has("anim-pause-time") else -1
				char_pos = _attr_vec3(attrs, "x", "y", "z", Vector3.ZERO)
				char_rot = _attr_vec3(attrs, "rx", "ry", "rz", Vector3.ZERO)
				char_scale = _attr_vec3(attrs, "sx", "sy", "sz", Vector3.ONE)
			elif in_character and tag == "m-group" and not empty:
				var parent_xform: Transform3D = group_stack.back() if not group_stack.is_empty() else Transform3D.IDENTITY
				group_stack.append(parent_xform * _attrs_transform(attrs))
			elif in_character and tag == "m-model" and models.size() < MAX_CHILD_MODELS:
				var model_src := resolve_url(base_url, str(attrs.get("src", "")))
				if is_allowed_src(model_src, base_url):
					var parent_xform: Transform3D = group_stack.back() if not group_stack.is_empty() else Transform3D.IDENTITY
					models.append({
						"src": model_src,
						"socket": str(attrs.get("socket", "")).strip_edges(),
						"transform": parent_xform * _attrs_transform(attrs),
					})
			elif in_character and tag == "m-animation" and animations.size() < MAX_ANIMATIONS:
				var anim_src := resolve_url(base_url, str(attrs.get("src", "")))
				if is_allowed_src(anim_src, base_url):
					animations.append({
						"src": anim_src,
						"weight": float(attrs.get("weight", "1.0")),
						"loop": _attr_bool(attrs, "loop", true),
						"ratio": float(attrs.get("ratio", "-1.0")),
					})
					if anim.is_empty():
						anim = anim_src
		elif node_type == XMLParser.NODE_ELEMENT_END:
			var tag := parser.get_node_name().to_lower()
			if in_character and tag == "m-group" and not group_stack.is_empty():
				group_stack.pop_back()
			if in_character and tag == "m-character" and depth == char_depth:
				in_character = false
			depth = maxi(depth - 1, 0)

	if not found_character:
		return {"error": "No <m-character> element found in MML."}
	if not is_allowed_src(src, base_url):
		return {"error": "<m-character> is missing a valid src URL."}
	return {
		"src": src,
		"anim": anim,
		"anim_loop": anim_loop,
		"anim_enabled": anim_enabled,
		"anim_start_time": anim_start_time,
		"anim_pause_time": anim_pause_time,
		"pos": char_pos,
		"rot_deg": char_rot,
		"scale": char_scale,
		"models": models,
		"animations": animations,
		"base_url": base_url,
		"error": "",
	}


static func _read_attrs(parser: XMLParser) -> Dictionary:
	var out := {}
	for i in parser.get_attribute_count():
		out[parser.get_attribute_name(i).to_lower()] = parser.get_attribute_value(i)
	return out


static func _attr_bool(attrs: Dictionary, key: String, fallback: bool) -> bool:
	if not attrs.has(key):
		return fallback
	var val := str(attrs[key]).strip_edges().to_lower()
	if val == "false" or val == "0":
		return false
	if val == "true" or val == "1" or val.is_empty():
		return true
	return fallback


static func _attr_vec3(attrs: Dictionary, kx: String, ky: String, kz: String, fallback: Vector3) -> Vector3:
	return Vector3(
		float(attrs[kx]) if attrs.has(kx) else fallback.x,
		float(attrs[ky]) if attrs.has(ky) else fallback.y,
		float(attrs[kz]) if attrs.has(kz) else fallback.z
	)


static func _attrs_transform(attrs: Dictionary) -> Transform3D:
	var pos := _attr_vec3(attrs, "x", "y", "z", Vector3.ZERO)
	var rot := _attr_vec3(attrs, "rx", "ry", "rz", Vector3.ZERO)
	var scl := _attr_vec3(attrs, "sx", "sy", "sz", Vector3.ONE)
	var basis := Basis.from_euler(Vector3(deg_to_rad(rot.x), deg_to_rad(rot.y), deg_to_rad(rot.z)))
	basis = basis.scaled(scl)
	return Transform3D(basis, pos)
