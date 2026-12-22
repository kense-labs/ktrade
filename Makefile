export PATH := /opt/homebrew/bin:/usr/local/bin:$(HOME)/.local/bin:$(PATH)

.DEFAULT_GOAL := build

.PHONY: prepare lock audit build site-build site check test test-aot smoke dump-matrix pixel-diff viewport-e2e site-e2e workspace-e2e e2e verify acceptance bench dev live clean

PYTHON ?= python3
BIN := build/ktrade
SITE_BIN := build/ktrade-site
SHOT_DIR := build/screenshots

lock:
	k lock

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

site-build:
	mkdir -p build
	k build --offline --locked -o $(SITE_BIN) website/server.k

site: site-build
	$(SITE_BIN) --port 4173 --dir website

check:
	k check --offline --locked main.k
	k check --offline --locked website/server.k
	k check --offline --locked tests/process/workspace.k

test:
	k test --offline --locked --debug --timeout 300 --require-tests -v tests/*.k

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

acceptance: audit check test verify e2e bench

bench: build
	$(BIN) --bench

dev: build
	$(BIN) --demo

live: build
	$(BIN) --live BTCUSDT

clean:
	rm -rf build
