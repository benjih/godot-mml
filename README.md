# godot-mml

Load and display **Metaverse Markup Language (MML)** content in Godot 4, written in pure GDScript.

**[Try the live web demo →](https://benjih.github.io/godot-mml/)**

[MML](https://mml.io) is an open, HTML-like markup language for describing 3D content: `<m-character>`, `<m-model>`, `<m-cube>`, `<m-light>` and so on. Because an MML document is just text at a URL, the same content can be shared between engines, web clients and platforms instead of being locked into one game's asset pipeline.

`godot-mml` lets a Godot game consume that content at runtime. Its main use today is **portable avatars**: give `MMLCharacter` a URL and it downloads the avatar and any attached models, caches them, scales the avatar to a consistent height, and animates it. Even rigs from different ecosystems (UE5, Mixamo, VRM) can be animated with your game's existing animations. That means players can bring an avatar they already own or made elsewhere, and you don't need to bundle every character with your game.

Because it is pure GDScript, there is no GDExtension or native binary to build. Drop the addon into your project and it uses only built-in engine APIs (`HTTPRequest`, `GLTFDocument`, `XMLParser`).

See [mml.io/docs](https://mml.io/docs) for the MML specification, and [Support](#support) for what is implemented so far.

## Support

✅ Supported · ⚠️ Partial · ❌ Not yet supported

### Elements

Elements are currently only recognized inside an `<m-character>`; standalone MML scenes are not yet supported.

| Element | Status | Notes |
| --- | --- | --- |
| `<m-character>` | ⚠️ | `src`, `anim`, and `sx`/`sy`/`sz` are applied. Position (`x`/`y`/`z`), rotation (`rx`/`ry`/`rz`), and `anim-loop`, `anim-enabled`, `anim-start-time`, `anim-pause-time` are parsed but not applied yet. Only the first `<m-character>` in a document is used. |
| `<m-model>` | ✅ | `src`, transform attributes, and `socket` (attached to a bone via `BoneAttachment3D`). Up to 32 child models. |
| `<m-group>` | ✅ | Transforms (`x`/`y`/`z`, `rx`/`ry`/`rz`, `sx`/`sy`/`sz`) are applied to nested models. |
| `<m-animation>` | ⚠️ | `src` clips are loaded and played (up to 16). `weight`, `loop`, and `ratio` are parsed but not applied yet. |
| `<m-cube>`, `<m-sphere>`, `<m-cylinder>`, `<m-plane>` | ❌ | |
| `<m-label>`, `<m-image>`, `<m-video>`, `<m-audio>` | ❌ | |
| `<m-light>` | ❌ | |
| `<m-attr-anim>`, `<m-attr-lerp>` | ❌ | |
| Other elements (`<m-frame>`, `<m-interaction>`, `<m-prompt>`, etc.) | ❌ | |

### Sources and features

| Feature | Status | Notes |
| --- | --- | --- |
| Remote `.mml` documents (`http(s)://`) | ✅ | |
| Direct `.glb` URLs | ✅ | |
| Local `res://` / `user://` files | ✅ | Relative paths resolve next to the document. |
| Asset caching | ✅ | Memory + disk (`user://mml_cache/`) with in-flight request deduplication. |
| Height normalization | ✅ | |
| Animation retargeting | ✅ | UE5 (Manny/Quinn), Mixamo, VRM/glTF, and Godot Humanoid rigs. |
| Procedural locomotion fallback | ✅ | Used when an avatar has no animations and no retarget source. |
| Networked DOM (`wss://`) live documents | ❌ | |
| Scripting (`<script>`) | ❌ | |

## Installation

Copy `addons/mml/` into your Godot 4 project's `addons/` folder (or install from a release zip) and enable **Godot MML** in **Project → Project Settings → Plugins**.

## Quick Start

```gdscript
var avatar := MMLCharacter.new()
avatar.fallback_scene = preload("res://models/default_character.glb")
avatar.target_height = 1.67
avatar.url = "https://example.com/avatars/my-avatar.mml" # or a direct .glb URL
add_child(avatar)

avatar.loaded.connect(func(loaded_url: String) -> void:
	print("MML avatar ready: ", loaded_url)
)
avatar.load_failed.connect(func(failed_url: String, error: String) -> void:
	push_warning("MML load failed (%s): %s" % [failed_url, error])
)
```

`url` can also be a local `res://` or `user://` path to a `.mml` or `.glb` file, e.g. `res://avatars/hero.mml`. A local document can reference other local files (relative paths resolve next to it) as well as `http(s)://` URLs. A remote document can only reference `http(s)://` URLs. Godot leaves `.mml` files out of exports by default, so add `*.mml` to **Filters to export non-resource files** in your export preset.

Drive locomotion in `_process(delta)`:

```gdscript
avatar.set_moving(is_moving, delta)
```

### Retargeting Your Game's Animations

If your game ships its own humanoid animations (e.g., Mixamo clips), you can retarget them onto any loaded MML avatar (including UE5 Manny/Quinn or VRM rigs). Point `animation_sources` at GLB files containing a rigged skeleton and its clips:

```gdscript
avatar.animation_sources = ["res://animations/locomotion.glb"]
```

Or, if the clips are already in your scene on a default character, pass its skeleton and `AnimationPlayer`:

```gdscript
avatar.set_retarget_source(default_skeleton, default_animation_player)
```

Your game's clips take priority over any the avatar ships with, so movement looks consistent across avatars. For example, `game/Running` plays instead of the avatar's own `Running`.

`animation_sources` may use `res://` or `user://` paths even when the MML itself came from the internet, because your game chose them. An MML from the internet can only reference `http(s)://` files itself, so it can't make your game read local files.

If an MML avatar has no animations and no retarget source is set, `MMLCharacter` automatically falls back to a smooth procedural humanoid run cycle (configurable via `enable_procedural_locomotion`).

## Running the Example

The repository is a Godot project and the main scene is an avatar viewer (`examples/avatar_viewer.tscn`). The viewer has a URL field: paste any `http(s)://` or `res://`/`user://` `.mml` or `.glb` URL and click **Load**. The **Run** toggle switches between idle and locomotion, and **Spin** toggles the turntable. By default it loads `examples/avatar.mml`, which points to a remote avatar, so you need a network connection.

Run it directly:

```bash
devbox run -- godot --path .
```

Or open the project in the editor (`devbox run -- godot -e --path .`, or import `project.godot` from the Godot Project Manager) and press **F5**.

## Development

```bash
devbox run -- make lint   # Headless Godot import & script/scene compile check
devbox run -- make test   # Headless GDScript unit tests
devbox run -- make build  # Builds build/godot-mml.zip addon archive
devbox run -- make web    # Exports the example viewer for the browser into build/web/
devbox run -- make site   # Assembles the GitHub Pages site (site/ + web export) into build/site/
```

`make web` uses the single-threaded Web template, so the demo runs on plain static hosting without cross-origin isolation headers. The first run downloads the official export template archive (~1.3 GB) into `.cache/downloads/` and keeps only the Web templates. To preview the site locally, run `python3 -m http.server -d build/site`.

The site is deployed by `.github/workflows/pages.yml` on every push to `main`. The landing page drives the demo with `?url=` and `window.godotMmlLoad(url)`, which `examples/avatar_viewer.gd` exposes in web builds.
