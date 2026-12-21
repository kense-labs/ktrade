# KTrade

**English** · [简体中文](README.zh-CN.md) · [Live Website](https://kense-labs.github.io/ktrade/) · [MIT](LICENSE)

**KTrade** is a 100% pure-[K](https://github.com/kense-labs/klang) (`>= 0.8.3`) native GPU financial charting platform built on **KGPUI** (`kense-labs/KGPUI`) and **k-gfx** (Metal / Vulkan / D3D12) for **Kense OS**. Zero `vendor/` copies, zero Rust/Go/Node runtime bridges — one declarative `k.kcl` workspace drives sub-millisecond multi-chart GPU rendering, 78 built-in technical indicators, a live Pine-subset scripting engine, 79 interactive drawing tools, Bar Replay, GPU Liquidity Heatmap, live exchange feeds, and 8-language internationalization.

![KTrade Multi-Chart Dark Workspace](website/assets/screenshots/06_workspace_2x2.png)

[Highlights](#highlights) · [Architecture](#architecture) · [Quick Start](#quick-start) · [Interactive Website](#interactive-website) · [Screenshots](#screenshots)

## Highlights

- **100% Pure-K, Zero `vendor/`**: All dependencies (`kgpui`, `gfx`, `ui`) are declared declaratively in [`k.kcl`](k.kcl) and pinned in [`k.lock`](k.lock) (`k audit` verified).
- **Native GPU Chart Engine (`src/renderer/`)**:
  - 5 compiled GLSL 450 shaders via `embed_shader` (SDF rounded quads/borders/gradients, analytical Gaussian box shadows, analytic per-vertex anti-aliased lines & circles, single-atlas TrueType glyph + RGBA8 raster textures, soft radial glow).
  - **10 Price Styles**: Candles, Hollow Candles, Bars (OHLC), Line, Line with Markers, Step Line, Area, Baseline, Columns, Heikin-Ashi.
  - **4 Scale Modes**: Linear, Logarithmic, Percentage (`%`), Indexed-to-100, with cursor-anchored zoom, inertia pan, auto-scale, and manual price-axis drag.
  - **Multi-Pane & Multi-Chart Workspace**: 1×1 up to 4×4 (16 cells), draggable pane separators, draggable grid splitters (double-click to reset), synced crosshair/symbol/interval/range, and hover pane controls.
  - **Sub-Millisecond Performance**: ~0.14 ms/frame on 10,000 bars in full workspace mode with 3-tier LOD (`make bench`).
- **78 Built-in Indicators + Pure-K Pine-Subset Scripting (`src/core/indicators/`, `src/core/scripting/`)**:
  - 8 classic TA categories (Built-ins, Averages, Bands, Oscillators, Trend, Volatility, Volume, Overlays) plus Volume histogram, VPVR (right-aligned volume profile + POC + 70% Value Area), and Compare overlay.
  - Live Pine-subset evaluator (`indicator`, `plot`, `hline`, `ta.sma/ema/rma/wma/rsi/stdev/highest/lowest/crossover/crossunder`) with structured line-number diagnostics and transactional rollback.
- **79 Drawing Tools, Polished Icon Popovers, Bar Replay & Liquidity Heatmap (`src/core/drawings/`, `src/ui/`, `src/core/replay/`, `src/core/heatmap/`)**:
  - Complete 79-tool catalog across 6 groups (Trend/Lines, Fib/Gann, Patterns/Harmonics/Elliott, Shapes, Annotations, Measure/Position/OB/FVG/Liquidity), OHLC Weak/Strong magnet snapping, hit-testing, drag-to-move/anchor-drag, Undo/Redo history, and JSON round-trip persistence.
  - Bespoke GPU vector icon library (`src/ui/icons.k`) with framed rounded-square icon badges, grouped flyout drawers, interactive favorite stars, and uniform popovers/modals across dark and light themes.
  - Zero-leakage Bar-by-Bar Replay (`play/pause`, step back/forward, speed control) and GPU-rasterized Orderbook/Liquidity Heatmap (`Default`, `Inferno`, `Viridis`, `Plasma`).
- **8-Language Internationalization (`src/core/i18n/`)**:
  - Built-in support for **English**, **简体中文**, **繁體中文**, **日本語**, **한국어**, **Español**, **Français**, and **Deutsch** with full UTF-8 decoding, Latin-1 Supplement on Inter, and automatic system CJK TrueType fallback baked into the shared GPU font atlas.
  - Switch live from the topbar language menu, Settings → Theme, or CLI `--lang <en|zh|zh-TW|ja|ko|es|fr|de>`.
- **Live Exchange Feeds + Deterministic Offline Fixtures (`src/data/`)**:
  - Live HTTPS providers over K stdlib `http.client` for **Binance Spot/US/Futures (`.P`)**, **Coinbase Exchange**, and **Hyperliquid Perps**, with live wall-clock bar countdown & periodic refresh.
  - Deterministic multi-symbol fixture dataset (`BTCUSDT`, `BNBUSDT`, `ETHUSDT`, `HYPEUSDT.P`, `SOLUSDT`, `XRPUSDT`, `NVDA`, `AAPL`) for offline demos and reproducible visual regression audits.

## Architecture

| Module | Responsibility |
| --- | --- |
| [`src/core/model/`](src/core/model/) | OHLCV bar structures, series buffers, `IndicatorArena`, price styles, and scale state |
| [`src/core/indicators/`](src/core/indicators/) | 78 built-in TA indicators across 8 categories + VPVR & Compare engines |
| [`src/core/scripting/`](src/core/scripting/) | Pure-K Pine-subset lexer, parser, evaluator, and structured diagnostics |
| [`src/core/drawings/`](src/core/drawings/) | 79 drawing tool definitions, OHLC magnet snapping, hit-testing, Undo/Redo, JSON codec |
| [`src/core/replay/`](src/core/replay/) & [`src/core/heatmap/`](src/core/heatmap/) | Zero-leakage Bar Replay engine & GPU liquidity heatmap rasterizer |
| [`src/core/i18n/`](src/core/i18n/) & [`src/core/theme/`](src/core/theme/) | 8-locale translation tables, UTF-8/CJK width metrics, dark/light semantic tokens |
| [`src/renderer/`](src/renderer/) | GLSL 450 GPU backend, single-atlas font renderer, 3-tier LOD candle/line/VPVR/drawing painters |
| [`src/ui/`](src/ui/) | Workspace controller, top/bottom/side chrome bars, GPU vector icon library, popovers & modals |
| [`src/data/`](src/data/) | Live Binance / Coinbase / Hyperliquid HTTPS providers & deterministic demo fixtures |
| [`website/`](website/) | Standalone Kense-style bilingual web showcase & pure-K non-blocking HTTP server ([`server.k`](website/server.k)) |

## Quick Start

Requires the [K](https://github.com/kense-labs/klang) compiler (`>= 0.8.3`).

```bash
# Audit locked dependencies & typecheck (0 warnings)
k audit
make check

# Run all 6 pure-K test suites (core, renderer, indicators, drawings, UI E2E, live providers)
make test

# Launch native interactive desktop app (deterministic demo mode)
k task dev
# With light theme or Chinese locale:
k task dev -- --light --lang zh

# Launch with live Binance / Coinbase / Hyperliquid market data
k task live
# Or specify a symbol:
k task live -- ETHUSDT

# Render 12-scenario headless GPU showcase matrix & verify pixel parity
make pixel-diff

# Run 10,000-bar full-workspace GPU frame-time benchmark
make bench
```

## Interactive Website

Explore the live KTrade showcase online at **[https://kense-labs.github.io/ktrade/](https://kense-labs.github.io/ktrade/)** (English entry: **[https://kense-labs.github.io/ktrade/en/](https://kense-labs.github.io/ktrade/en/)**), or serve it locally with the built-in pure-K non-blocking HTTP server:

```bash
k task site
# -> http://127.0.0.1:4173/
```

## Screenshots

| Dark Workspace | Light Theme |
| :---: | :---: |
| ![Dark Workspace](website/assets/screenshots/01_default_dark.png) | ![Light Theme](website/assets/screenshots/02_default_light.png) |

| Indicators & VPVR | Indicator Picker |
| :---: | :---: |
| ![Indicators & VPVR](website/assets/screenshots/04_indicators_vpvr.png) | ![Indicator Picker](website/assets/screenshots/10_indicator_picker.png) |

| Drawings & Order Blocks | Multi-Language Settings (简体中文) |
| :---: | :---: |
| ![Drawings Showcase](website/assets/screenshots/05_drawings_showcase.png) | ![Chinese Settings](website/assets/screenshots/zh_settings.png) |

## Assets & Licensing

Licensed under the [MIT License](LICENSE). Embedded fonts (`Inter` and `FiraCode`) are bundled under OFL-1.1 in `assets/fonts/`. Built for **Kense OS**.
