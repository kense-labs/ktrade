export PATH := /opt/homebrew/bin:/usr/local/bin:$(HOME)/.local/bin:$(PATH)

.PHONY: lock audit build site-build site check test smoke dump-matrix pixel-diff e2e verify bench dev live clean

BIN := build/ktrade
SITE_BIN := build/ktrade-site
SHOT_DIR := build/screenshots

lock:
	k lock

audit:
	k audit

build:
	mkdir -p build
	k build --locked -o $(BIN) main.k

site-build:
	mkdir -p build
	k build --locked -o $(SITE_BIN) website/server.k

site: site-build
	$(SITE_BIN) --port 4173 --dir website

check:
	k check --locked main.k
	k check --locked website/server.k

test:
	k test --locked tests/*.k

smoke: build
	mkdir -p $(SHOT_DIR)
	$(BIN) --smoke --screenshot default_dark $(SHOT_DIR)/smoke.png

dump-matrix: build
	mkdir -p $(SHOT_DIR)
	$(BIN) --dump-matrix $(SHOT_DIR)

pixel-diff: dump-matrix
	python3 scripts/pixel_diff.py $(SHOT_DIR)

e2e:
	k test --locked tests/live_provider_e2e.k
	k test --locked tests/roadmap_e2e_tests.k

verify:
	python3 verification/run_formal.py

bench: build
	$(BIN) --bench

dev: build
	$(BIN) --demo

live: build
	$(BIN) --live BTCUSDT

clean:
	rm -rf build
