#!/usr/bin/env bash
# Installs the single-threaded Web export templates that match the `godot`
# binary on PATH into $XDG_DATA_HOME/godot/export_templates/<version>/.
#
# Only the Web templates are extracted from the (~1.3 GB) official template
# archive, which is kept in .cache/downloads/ so repeated runs are offline.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
data_home="${XDG_DATA_HOME:-$HOME/.local/share}"

# `godot --version` prints e.g. "4.7.2.stable.nixpkgs.ed1daf0bf"; templates are
# keyed by "4.7.2.stable" and published under the "4.7.2-stable" release tag.
version="$(godot --headless --version | grep -oE '^[0-9]+(\.[0-9]+)+\.[a-z0-9]+' | head -n1)"
if [ -z "$version" ]; then
	echo "could not determine Godot version" >&2
	exit 1
fi
tag="${version%.*}-${version##*.}"

dest="$data_home/godot/export_templates/$version"
files=(web_nothreads_release.zip web_nothreads_debug.zip)

missing=0
for f in "${files[@]}"; do
	[ -f "$dest/$f" ] || missing=1
done
if [ "$missing" = 0 ]; then
	echo "Web export templates for $version already installed"
	exit 0
fi

archive="$root/.cache/downloads/Godot_v${tag}_export_templates.tpz"
if [ ! -f "$archive" ]; then
	mkdir -p "$(dirname "$archive")"
	url="https://github.com/godotengine/godot/releases/download/${tag}/Godot_v${tag}_export_templates.tpz"
	echo "Downloading $url"
	curl -fSL --retry 3 -o "$archive.part" "$url"
	mv "$archive.part" "$archive"
fi

mkdir -p "$dest"
for f in "${files[@]}" version.txt; do
	unzip -o -j -q "$archive" "templates/$f" -d "$dest"
done
echo "Installed Web export templates for $version into $dest"
