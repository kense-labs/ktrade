export PATH := /opt/homebrew/bin:/usr/local/bin:$(HOME)/.local/bin:$(PATH)

.DEFAULT_GOAL := build

.PHONY: prepare deps lock lock-all audit build build-plugin site-build site check check-all test test-all test-aot smoke dump-matrix pixel-diff viewport-e2e site-e2e workspace-e2e e2e verify verify-all packages-status acceptance bench dev live clean

PYTHON ?= python3
BIN := build/ktrade
SITE_BIN := build/ktrade-site
SHOT_DIR := build/screenshots
SUBMODULES := ktrade-core ktrade-data ktrade-render ktrade-plugin-service

deps:
	@set -e; for dir in . $(addprefix packages/,$(SUBMODULES)); do \
		if [ -f "$$dir/k.lock" ]; then (cd "$$dir" && k install --locked); fi; \
	done

lock:
	k lock

lock-all:
	@set -e; for pkg in $(SUBMODULES); do \
		echo "=== Locking packages/$$pkg ==="; \
		(cd packages/$$pkg && k lock); \
	done
	k lock

packages-status:
	git submodule status

prepare:
	mkdir -p build
	k install --locked
	k audit --offline --locked
	k build --offline --locked --dry-run -o $(BIN) main.k >build/native-plan.log 2>&1
	$(PYTHON) -B scripts/prepare_native.py

audit:
	k audit --offline --locked

build:
	mkdir -p build
	k build --offline --locked -o $(BIN) main.k

build-plugin:
	mkdir -p build
	(cd packages/ktrade-plugin-service && k build --offline --locked -o ../../build/ktrade-plugin-service main.k)
	(cd packages/ktrade-plugin-service && k build --offline --locked -o ../../build/ktrade-cli cli_main.k)

site-build:
	mkdir -p build
	k build --offline --locked -o $(SITE_BIN) website/server.k

site: site-build
	$(SITE_BIN) --port 4173 --dir website

check:
	k check --offline --locked main.k
	k check --offline --locked website/server.k
	k check --offline --locked tests/process/workspace.k

check-all: check
	(cd packages/ktrade-core && k check ktrade_core.k)
	(cd packages/ktrade-data && k check --offline --locked ktrade_data.k)
	(cd packages/ktrade-render && k check --offline --locked ktrade_render.k)
	(cd packages/ktrade-plugin-service && k check --offline --locked main.k && k check --offline --locked cli_main.k)

test:
	k test --offline --locked --debug --timeout 300 --require-tests -v tests/*.k

test-all: test
	(cd packages/ktrade-core && k test --require-tests -v tests/core_pkg_test.k)
	(cd packages/ktrade-data && k test --offline --locked --require-tests -v tests/data_pkg_test.k)
	(cd packages/ktrade-render && mkdir -p build && k build --locked -o build/offscreen_render_test tests/offscreen_render_test.k && ./build/offscreen_render_test && rm -rf build)
	(cd packages/ktrade-plugin-service && k test --offline --locked --require-tests -v tests/service_test.k)

test-aot:
	k test --offline --locked --debug --build --timeout 600 --require-tests -v tests/*.k

smoke: build
	mkdir -p $(SHOT_DIR)
	$(BIN) --smoke --screenshot default_dark $(SHOT_DIR)/smoke.png

dump-matrix: build
	mkdir -p $(SHOT_DIR)
	$(BIN) --dump-matrix $(SHOT_DIR)

pixel-diff: dump-matrix
	$(PYTHON) -B scripts/pixel_diff.py $(SHOT_DIR)

viewport-e2e: build
	$(PYTHON) -B scripts/viewport_e2e.py $(BIN)

site-e2e: site-build
	$(PYTHON) -B scripts/site_e2e.py $(SITE_BIN)

workspace-e2e:
	mkdir -p build
	k build --offline --locked --debug -o build/ktrade-workspace tests/process/workspace.k
	$(PYTHON) -B scripts/workspace_e2e.py build/ktrade-workspace

# All eight test executables, including live REST, WSS and workspace recovery.
e2e: test-aot smoke pixel-diff viewport-e2e site-e2e workspace-e2e

verify:
	$(PYTHON) -B verification/run_formal.py

verify-all: verify
	(cd packages/ktrade-core && k verify ktrade_core.k --solver builtin --stats)
	(cd packages/ktrade-data && k verify --offline --locked ktrade_data.k --solver builtin --stats)
	(cd packages/ktrade-render && k verify --offline --locked ktrade_render.k --solver builtin --stats)
	(cd packages/ktrade-plugin-service && k verify --offline --locked main.k --solver builtin --stats)

acceptance: audit check test verify e2e bench

bench: build
	$(BIN) --bench

dev: build
	$(BIN) --demo

live: build
	$(BIN) --live BTCUSDT

clean:
	rm -rf build
