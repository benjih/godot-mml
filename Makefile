ROOT := $(CURDIR)
GODOT_ENV := XDG_DATA_HOME="$(ROOT)/.cache/godot/data" XDG_CONFIG_HOME="$(ROOT)/.cache/godot/config" XDG_CACHE_HOME="$(ROOT)/.cache/godot/cache"

.PHONY: import lint test build web site clean

import:
	$(GODOT_ENV) godot --headless --path "$(ROOT)" --import

lint: import
	$(GODOT_ENV) godot --headless --path "$(ROOT)" --script "$(ROOT)/scripts/godot-check.gd"

test: import
	$(GODOT_ENV) godot --headless --path "$(ROOT)" --script "$(ROOT)/tests/run_tests.gd"

# Packages the standalone addon archive under build/godot-mml.zip.
# Pass VERSION=x.y.z (a leading "v" is stripped) to stamp that version into
# the packaged plugin.cfg; otherwise the version in the source tree is kept.
VERSION ?=
STAGE := build/stage

build: lint
	rm -rf $(STAGE) build/godot-mml.zip
	mkdir -p $(STAGE)/addons
	cp -r addons/mml $(STAGE)/addons/mml
	cp LICENSE README.md $(STAGE)/
	@if [ -n "$(VERSION)" ]; then \
		version="$(VERSION)"; version="$${version#v}"; \
		sed -i -E "s/^version=\".*\"$$/version=\"$$version\"/" $(STAGE)/addons/mml/plugin.cfg; \
		grep -qx "version=\"$$version\"" $(STAGE)/addons/mml/plugin.cfg || { echo "failed to set version in plugin.cfg" >&2; exit 1; }; \
		echo "Stamped plugin.cfg version=$$version"; \
	fi
	cd $(STAGE) && zip -r ../godot-mml.zip addons/mml LICENSE README.md
	rm -rf $(STAGE)

# Exports the example viewer for the browser into build/web/. Uses the
# single-threaded Web template so it runs without cross-origin isolation
# headers (which GitHub Pages cannot set).
web: import
	$(GODOT_ENV) scripts/install-web-templates.sh
	rm -rf build/web
	mkdir -p build/web
	$(GODOT_ENV) godot --headless --path "$(ROOT)" --export-release "Web" "$(ROOT)/build/web/index.html"

# Assembles the GitHub Pages site into build/site/: the static pages from
# site/ plus the web export under demo/.
site: web
	rm -rf build/site
	cp -r site build/site
	cp -r build/web build/site/demo

clean:
	rm -rf build .cache .godot
