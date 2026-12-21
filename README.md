<picture>
  <source media="(prefers-color-scheme: dark)" srcset="website/assets/kense-mark-dark.svg">
  <img src="website/assets/kense-mark-light.svg" alt="Kense mark for KTrade" width="72" height="72">
</picture>

# KTrade

[![Pages](https://github.com/kense-labs/ktrade/actions/workflows/pages.yml/badge.svg)](https://github.com/kense-labs/ktrade/actions/workflows/pages.yml)
[![Language: K](https://img.shields.io/badge/language-Pure%20K%20%E2%89%A50.8.3-111827)](https://github.com/kense-labs/klang)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Website](https://img.shields.io/badge/site-kense--labs.github.io%2Fktrade-0ea5e9)](https://kense-labs.github.io/ktrade/en/)

**English** · [简体中文](README.zh-CN.md)

[Quick Start](#quick-start) · [Benchmarks](#verified-gpu-benchmarks) · [Capabilities](#capabilities) · [Pine Scripting](#pine-subset-scripting) · [CLI & Shortcuts](#cli-options--shortcuts) · [Architecture](#architecture) · [Scope & Verification](#scope--verification)

**KTrade** is a 100% pure-[K](https://github.com/kense-labs/klang) native GPU financial charting terminal built on **KGPUI** ([`kense-labs/KGPUI`](https://github.com/kense-labs/KGPUI)) and **k-gfx** (Metal / Vulkan / D3D12) for **Kense OS**. It compiles directly to a native binary with zero Electron/browser overhead, zero Rust/Go/Node bridges, and zero `vendor/` copies — delivering sub-millisecond multi-chart rendering, 78 built-in indicators, a live Pine-subset script evaluator, 79 drawing tools, Bar Replay, GPU Liquidity Heatmap, live exchange feeds, and 8-language internationalization.

Explore the interactive showcase at **[kense-labs.github.io/ktrade/en/](https://kense-labs.github.io/ktrade/en/)**.

![KTrade 2x2 multi-chart dark workspace](website/assets/screenshots/06_workspace_2x2.png)

## Quick Start

### Prerequisites

- [K compiler](https://github.com/kense-labs/klang) `>= 0.8.3` (`curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | sh`)
- `make` and a GPU backend supported by `k-gfx` (Metal on macOS, Vulkan on Linux, D3D12 on Windows)

### Clone and launch

```sh
git clone https://github.com/kense-labs/ktrade.git
cd ktrade
k install --locked

# Launch native desktop app with deterministic offline demo data
k task dev

# Launch with live Binance / Coinbase / Hyperliquid market feeds
k task live
```

Pass any CLI flag through `k task`:

```sh
k task dev -- --light --lang zh     # Light theme + Simplified Chinese
k task live -- ETHUSDT              # Live feed starting on ETHUSDT
k task site                         # Serve standalone website at http://127.0.0.1:4173/
```

## Verified GPU Benchmarks

Reproduced via `make bench` (headless 1440×900 Metal GPU pipeline, Apple M6, `build/ktrade --bench`):

| Scenario | Avg Frame Time | Vertices | Draw Ops | Notes |
| :--- | ---: | ---: | ---: | :--- |
| **1×1 · 10,000 bars** (500 visible + BB + Elder Ray + VPVR) | **0.15 ms** | 28,806 | 129 | Full indicator + volume profile |
| **1×1 · ALL 10,000 bars visible** (extreme zoom-out) | **0.31 ms** | 76,986 | 130 | 3-tier candle/volume/line LOD |
| **4×4 · 16-cell multi-chart workspace** | **0.21 ms** | 29,664 | 792 | Independent viewports + legends |

## Capabilities

| Domain | Included in KTrade |
| :--- | :--- |
| **GPU Chart Renderer** | 5 embedded GLSL 450 shaders (`embed_shader`): SDF rounded quads/borders/gradients, analytical Gaussian shadows, analytic per-vertex AA lines & circles, single-atlas TrueType + RGBA8 textures, radial glow |
| **Price Styles (10)** | Candles, Hollow Candles, Bars (OHLC), Line, Line with Markers, Step Line, Area, Baseline, Columns, Heikin-Ashi |
| **Scales & Workspace** | Linear, Logarithmic, Percentage (`%`), Indexed-to-100; cursor-anchored zoom, inertia pan, manual price-axis drag; `1×1`..`4×4` layouts with draggable splitters & crosshair/symbol/interval/range sync |
| **Drawings (79 Tools)** | 6 groups (Lines/Channels/Pitchforks, Fib/Gann/OB/FVG/Liquidity, Patterns/Harmonics/Elliott, Shapes, Annotations, Measure/Position); Weak/Strong OHLC magnet, Undo/Redo, JSON round-trip, framed icon popovers, favorite stars & inline text label editor |
| **Indicators & Editing** | 78 built-in indicators across 8 categories, VPVR with POC + 70% Value Area, Compare overlay, and one-click **Indicator Settings Modal** (live period steppers + color swatches) |
| **Pine Scripting & Backtest** | Live `input.int`/`input.float`, series variables, comparisons/ternary, `ta.crossover`/`ta.crossunder`, and deterministic `strategy.entry`/`strategy.close` backtester with on-chart trade markers & win-rate/PnL/drawdown metrics |
| **Replay & Heatmap** | Zero-leakage Bar-by-Bar Replay (`play/pause`, step back/forward, speed control) and GPU-rasterized Orderbook/Liquidity Heatmap (`Default`, `Inferno`, `Viridis`, `Plasma`) |
| **Live Market Data & Persistence** | Pure-K RFC 6455 + TLS 1.3 **WebSocket** streaming (`src/data/ws_stream.k`), left-edge historical scrollback pagination, HTTPS REST providers (Binance / Coinbase / Hyperliquid), and atomic `~/.config/ktrade/workspace.json` persistence |
| **Internationalization (8)** | **English**, **简体中文**, **繁體中文**, **日本語**, **한국어**, **Español**, **Français**, **Deutsch** — full UTF-8 + system CJK TrueType fallback baked into the shared GPU font atlas |

## Pine-Subset Scripting

Open **Indicators → Pine Script** inside KTrade to evaluate custom indicators live with structured line-number diagnostics and transactional rollback:

```pine
indicator("Dual EMA Crossover", overlay=true)
fast = ta.ema(close, 9)
slow = ta.ema(close, 21)
plot(fast, color=#22C55E, linewidth=2)
plot(slow, color=#F59E0B, linewidth=2)
hline(0, color=#64748B)
```

Supported built-ins: `indicator`, `plot`, `hline`, `ta.sma`, `ta.ema`, `ta.rma`, `ta.wma`, `ta.rsi`, `ta.stdev`, `ta.highest`, `ta.lowest`, `ta.crossover`, `ta.crossunder`.

## CLI Options & Shortcuts

<details>
<summary><strong>CLI flags (<code>./build/ktrade</code>)</strong></summary>

| Flag | Description |
| :--- | :--- |
| `--demo` | Launch interactive desktop window using deterministic fixture data (default) |
| `--live [SYMBOL]` | Fetch live candles from Binance / Coinbase / Hyperliquid (optional starting symbol) |
| `--light` | Start in Light theme (default is Dark `#151619`) |
| `--lang <code>` | Set initial UI locale: `en`, `zh`, `zh-TW`, `ja`, `ko`, `es`, `fr`, `de` |
| `--smoke` | Render one headless GPU frame and exit (`0` on success) |
| `--bench` | Run the 3-workload 10,000-bar / 16-cell GPU benchmark |
| `--dump-matrix <dir>` | Render all 12 headless showcase PNGs into `<dir>` |
| `--screenshot <preset> <png>` | Capture a single headless preset (`workspace_2x2`, `drawings`, `indicators`, `settings`, `settings_symbol`, `drawing_flyout`, `price_styles_menu`, `timeframe_menu`, `context_menu`, `shortcuts_modal`, `lang_menu`) |

</details>

| Shortcut | Action | Shortcut | Action |
| :--- | :--- | :--- | :--- |
| `/` | Open Symbol Search | `Ctrl/Cmd + Z` | Undo Drawing |
| `Alt + T` | Arm Trend Line | `Ctrl/Cmd + Y` | Redo Drawing |
| `Alt + H` | Arm Horizontal Line | `L` | Toggle Logarithmic Scale |
| `Alt + F` | Arm Fib Retracement | `R` | Toggle Bar Replay |
| `Esc` | Cancel Tool / Close Modal | | |

## Architecture

```mermaid
flowchart LR
    Data["Data Layer\n(Binance · Coinbase · Hyperliquid\n+ Offline Fixtures)"] --> Core["Core Engine\n(OHLCV · 78 Indicators · Pine\n79 Drawings · Replay · Heatmap · i18n)"]
    Core --> Renderer["GPU Renderer\n(Scene Graph · 3-Tier LOD\n5 GLSL 450 Shaders · Font Atlas)"]
    UI["Workspace UI\n(Chrome Bars · Vector Icons\nPopovers · Modals · Hit Testing)"] <--> Core
    UI --> Renderer
    Renderer --> Host["KGPUI + k-gfx\n(Metal · Vulkan · D3D12)"]
```

| Directory | Responsibility |
| :--- | :--- |
| [`src/core/model/`](src/core/model/) | OHLCV bars, series buffers, `IndicatorArena`, price styles, and scale state |
| [`src/core/indicators/`](src/core/indicators/) | 78 technical indicators across 8 categories + VPVR & Compare engines |
| [`src/core/scripting/`](src/core/scripting/) | Pine-subset lexer, parser, evaluator, and structured error diagnostics |
| [`src/core/drawings/`](src/core/drawings/) | 79 drawing definitions, OHLC magnet snapping, hit-testing, Undo/Redo, JSON codec |
| [`src/core/replay/`](src/core/replay/) · [`src/core/heatmap/`](src/core/heatmap/) | Zero-leakage Bar Replay engine & GPU liquidity heatmap rasterizer |
| [`src/core/i18n/`](src/core/i18n/) · [`src/core/theme/`](src/core/theme/) | 8-locale tables, UTF-8/CJK layout metrics, and dark/light semantic tokens |
| [`src/renderer/`](src/renderer/) | GLSL 450 GPU backend, single-atlas font renderer, 3-tier LOD chart & drawing painters |
| [`src/ui/`](src/ui/) | Workspace state/controller, chrome bars, pure-K vector icon library, popovers & modals |
| [`src/data/`](src/data/) | Live exchange HTTPS clients & deterministic fixture dataset |
| [`website/`](website/) | Standalone bilingual showcase site + pure-K non-blocking HTTP server ([`server.k`](website/server.k)) |

All package dependencies (`kgpui`, `gfx`, `ui`) are declared in [`k.kcl`](k.kcl) and locked in [`k.lock`](k.lock).

## Gallery

| Dark Workspace | Light Theme |
| :---: | :---: |
| ![Dark Workspace](website/assets/screenshots/01_default_dark.png) | ![Light Theme](website/assets/screenshots/02_default_light.png) |

| Indicators & VPVR | Multi-Language Settings (简体中文) |
| :---: | :---: |
| ![Indicators & VPVR](website/assets/screenshots/04_indicators_vpvr.png) | ![Chinese Settings](website/assets/screenshots/zh_settings.png) |

## Scope & Verification

### Current scope & known limits

- **Market data**: Live feeds connect to public read-only exchange REST & WebSocket endpoints (no API keys required, no order placement / brokerage execution).
- **Persistence**: Atomic `~/.config/ktrade/workspace.json` persistence (`--config <path>` supported) saves theme, locale, layout, active symbol/timeframe/style, visual toggles, favorite stars, alerts, and drawings via crash-safe temp-file rename.
- **Formal verification**: Core numeric/bounds/no-lookahead/backtest/history invariants are formally verified with **Z3 SMT2** (6 theorems + 6 planted mutants) and **TLC TLA+** ([`specs/tla/KTradeSync.tla`](specs/tla/KTradeSync.tla) — 960 base / 8,000 enlarged distinct states, 100% action coverage, 4 planted mutants verified `ABLE TO FAIL`).
- **Standalone website**: [`website/server.k`](website/server.k) binds local loopback (`127.0.0.1:4173`) with a non-blocking `net::poll_read` connection pool; production static hosting is automated via [`.github/workflows/pages.yml`](.github/workflows/pages.yml).

### Verification suite

```sh
k audit           # Verify locked dependency graph (k.kcl / k.lock)
make check        # Static typecheck across desktop app & website server (0 warnings)
make test         # Run all 7 pure-K test suites (core, renderer, indicators, drawings, UI E2E, live providers, roadmap E2E)
make verify       # Run Z3 SMT2 (6 theorems + 6 mutants) & TLC TLA+ (base + enlarged + 4 mutants) formal verification
make pixel-diff   # Render 12 headless GPU scenes & run visual parity checks
make bench        # Reproduce 10,000-bar / 16-cell GPU frame-time metrics
```

## License

Licensed under the [MIT License](LICENSE). Bundled fonts (`Inter` and `FiraCode` in [`assets/fonts/`](assets/fonts/)) are licensed under OFL-1.1. Built for **Kense OS**.
