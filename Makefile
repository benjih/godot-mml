ROOT := $(CURDIR)
GODOT_ENV := XDG_DATA_HOME="$(ROOT)/.cache/godot/data" XDG_CONFIG_HOME="$(ROOT)/.cache/godot/config" XDG_CACHE_HOME="$(ROOT)/.cache/godot/cache"

.PHONY: import lint test build clean

import:
	$(GODOT_ENV) godot --headless --path "$(ROOT)" --import

lint: import
	$(GODOT_ENV) godot --headless --path "$(ROOT)" --script "$(ROOT)/scripts/godot-check.gd"

test: import
	$(GODOT_ENV) godot --headless --path "$(ROOT)" --script "$(ROOT)/tests/run_tests.gd"

# Packages the standalone addon archive under build/godot-mml.zip.
build: lint
	mkdir -p build
	rm -f build/godot-mml.zip
	zip -r build/godot-mml.zip addons/mml LICENSE README.md

clean:
	rm -rf build .cache .godot
