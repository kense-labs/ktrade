<picture>
  <source media="(prefers-color-scheme: dark)" srcset="website/assets/kense-mark-dark.svg">
  <img src="website/assets/kense-mark-light.svg" alt="KTrade 的 Kense 标识" width="72" height="72">
</picture>

# KTrade

[![Pages](https://github.com/kense-labs/ktrade/actions/workflows/pages.yml/badge.svg)](https://github.com/kense-labs/ktrade/actions/workflows/pages.yml)
[![Language: K](https://img.shields.io/badge/language-Pure%20K%20%E2%89%A50.8.3-111827)](https://github.com/kense-labs/klang)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Website](https://img.shields.io/badge/site-kense--labs.github.io%2Fktrade-0ea5e9)](https://kense-labs.github.io/ktrade/)

[English](README.md) · **简体中文**

[快速开始](#快速开始) · [性能实测](#gpu-性能实测) · [核心能力](#核心能力) · [Pine 子集脚本](#pine-子集实时脚本) · [CLI 与快捷键](#cli-参数与快捷键) · [架构设计](#架构设计) · [边界与验证](#使用边界与验证)

**KTrade** 是面向 **Kense OS** 打造的 100% 纯 [K](https://github.com/kense-labs/klang) 原生 GPU 金融图表终端，基于 **KGPUI**（[`kense-labs/KGPUI`](https://github.com/kense-labs/KGPUI)）与 **k-gfx**（Metal / Vulkan / D3D12）构建。直接编译为原生二进制程序，无 Electron / 浏览器壳开销、零 Rust/Go/Node 胶水、零 `vendor/` 拷贝，原生提供亚毫秒级多图渲染、78 个内置指标、Pine 子集实时脚本引擎、79 种绘图工具、K 线回放、GPU 流动性热力图、实时交易所行情及 8 语言国际化界面。

在线体验交互式官网：**[kense-labs.github.io/ktrade/](https://kense-labs.github.io/ktrade/)**。

![KTrade 2x2 多图暗色工作区](website/assets/screenshots/06_workspace_2x2.png)

## 快速开始

### 环境准备

- [K 编译器](https://github.com/kense-labs/klang) `>= 0.8.3`（`curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | sh`）
- `make` 与 `k-gfx` 支持的 GPU 后端（macOS Metal / Linux Vulkan / Windows D3D12）

### 克隆并运行

```sh
git clone https://github.com/kense-labs/ktrade.git
cd ktrade
k install --locked

# 启动原生桌面端（内置确定性离线演示行情）
k task dev

# 启动实时行情模式（Binance / Coinbase / Hyperliquid）
k task live
```

可通过 `--` 向桌面端透传启动参数：

```sh
k task dev -- --light --lang zh     # 浅色主题 + 简体中文界面
k task live -- ETHUSDT              # 实时模式并默认打开 ETHUSDT
k task site                         # 使用纯 K 非阻塞服务启动本地官网 http://127.0.0.1:4173/
```

## GPU 性能实测

以下数据由 `make bench` 实测复现（1440×900 无头 Metal GPU 管线，Apple M6，`build/ktrade --bench`）：

| 压测场景 | 平均单帧耗时 | 顶点数 | 绘制指令数 | 说明 |
| :--- | ---: | ---: | ---: | :--- |
| **1×1 · 10,000 根 K 线**（可见 500 根 + BB + Elder Ray + VPVR） | **0.15 ms** | 28,806 | 129 | 全指标 + 筹码分布叠加 |
| **1×1 · 10,000 根 K 线全量可见**（极限缩放到全景） | **0.31 ms** | 76,986 | 130 | 三级 K 线/成交量/折线 LOD |
| **4×4 · 16 窗格多图协同工作区** | **0.21 ms** | 29,664 | 792 | 独立视口 + 图例与坐标轴 |

## 核心能力

| 能力域 | 内置特性 |
| :--- | :--- |
| **GPU 图表引擎** | 5 套 `embed_shader` 编译嵌入的 GLSL 450 着色器：SDF 圆角矩形/描边/渐变、解析高斯投影、解析逐顶点抗锯齿折线与圆形、单图集 TrueType + RGBA8 纹理、径向光晕 |
| **价格样式（10 种）** | K 线、空心 K 线、美国线（OHLC）、折线、带标记折线、阶梯线、面积图、基准线、柱状图、平均 K 线（Heikin-Ashi） |
| **坐标与多图工作区** | 线性、对数（Log）、百分比（`%`）、基准 100；光标锚点缩放、惯性平移、手动拖拽价格轴；`1×1`～`4×4` 网格布局，支持分隔线拖拽与十字光标/品种/周期/区间联动 |
| **绘图工具（79 种）** | 6 大工具组（趋势/通道/干草叉、斐波那契/江恩/订单块/FVG/流动性、形态/谐波/波浪、几何图形、文字标注、测量/多空仓位）；OHLC 弱/强磁吸、撤销/重做、JSON 编解码、圆角图标浮层、收藏星标与文字标签原地编辑 |
| **指标与参数编辑** | 8 大分类共 78 个内置指标、VPVR 筹码分布（POC + 70% 价值区间）、多品种对比，以及图例一键打开的**单指标参数弹窗**（周期步进与配色实时生效） |
| **Pine 脚本与策略回测** | 支持 `input.int`/`input.float`、序列变量、比较与三目运算、`ta.crossover`/`ta.crossunder`，以及零未来函数 `strategy.entry`/`strategy.close` 回测引擎（图上买卖标记 + 胜率/净收益/最大回撤指标） |
| **回放与热力图** | 零未来函数逐根 K 线回放（播放/暂停、前进/后退步进、倍速切换）与 GPU 光栅化盘口/流动性热力图（`Default`、`Inferno`、`Viridis`、`Plasma`） |
| **实时流与本地持久化** | 纯 K RFC 6455 + TLS 1.3 **WebSocket** 实时流（`src/data/ws_stream.k`）、左边界历史分页回拉、HTTPS 交易所行情（Binance / Coinbase / Hyperliquid），以及原子落盘 `~/.config/ktrade/workspace.json` |
| **多语言（8 种）** | **English**、**简体中文**、**繁體中文**、**日本語**、**한국어**、**Español**、**Français**、**Deutsch** —— 完整 UTF-8 解码 + 系统 CJK TrueType 字体回退烘焙至共享 GPU 图集 |

## Pine 子集实时脚本

在桌面端打开 **指标 → Pine 脚本** 即可实时编写并运行自定义指标，支持精确行号报错与失败自动回滚：

```pine
indicator("Dual EMA Crossover", overlay=true)
fast = ta.ema(close, 9)
slow = ta.ema(close, 21)
plot(fast, color=#22C55E, linewidth=2)
plot(slow, color=#F59E0B, linewidth=2)
hline(0, color=#64748B)
```

当前支持内置函数：`indicator`、`plot`、`hline`、`ta.sma`、`ta.ema`、`ta.rma`、`ta.wma`、`ta.rsi`、`ta.stdev`、`ta.highest`、`ta.lowest`、`ta.crossover`、`ta.crossunder`。

## CLI 参数与快捷键

<details>
<summary><strong>命令行参数（<code>./build/ktrade</code>）</strong></summary>

| 参数 | 说明 |
| :--- | :--- |
| `--demo` | 使用内置确定性演示行情启动交互式桌面窗口（默认） |
| `--live [SYMBOL]` | 从 Binance / Coinbase / Hyperliquid 拉取实时 K 线（可选指定初始品种） |
| `--light` | 以浅色主题启动（默认为深色 `#151619`） |
| `--lang <code>` | 指定初始界面语言：`en`、`zh`、`zh-TW`、`ja`、`ko`、`es`、`fr`、`de` |
| `--smoke` | 无头 GPU 渲染单帧后退出（成功返回 `0`） |
| `--bench` | 运行 3 组 10,000 根 K 线 / 16 窗格 GPU 性能基准测试 |
| `--dump-matrix <dir>` | 无头渲染全部 12 个展示场景截图至 `<dir>` |
| `--screenshot <preset> <png>` | 渲染单个预设画面（`workspace_2x2`、`drawings`、`indicators`、`settings`、`settings_symbol`、`drawing_flyout`、`price_styles_menu`、`timeframe_menu`、`context_menu`、`shortcuts_modal`、`lang_menu`） |

</details>

| 快捷键 | 功能 | 快捷键 | 功能 |
| :--- | :--- | :--- | :--- |
| `/` | 打开品种搜索 | `Ctrl/Cmd + Z` | 撤销绘图 |
| `Alt + T` | 切换趋势线工具 | `Ctrl/Cmd + Y` | 重做绘图 |
| `Alt + H` | 切换水平线工具 | `L` | 切换对数坐标 |
| `Alt + F` | 切换斐波那契回撤 | `R` | 开启/关闭 K 线回放 |
| `Esc` | 取消工具 / 关闭弹窗 | | |

## 架构设计

```mermaid
flowchart LR
    Data["数据层\n(Binance · Coinbase · Hyperliquid\n+ 离线确定性演示数据)"] --> Core["核心引擎\n(OHLCV · 78 指标 · Pine 脚本\n79 绘图 · 回放 · 热力图 · i18n)"]
    Core --> Renderer["GPU 渲染层\n(场景图 · 三级 LOD\n5 套 GLSL 450 着色器 · 字体图集)"]
    UI["工作区交互层\n(工具栏 · 矢量图标库\n浮层菜单 · 模态框 · 命中检测)"] <--> Core
    UI --> Renderer
    Renderer --> Host["KGPUI + k-gfx\n(Metal · Vulkan · D3D12)"]
```

| 模块目录 | 职责说明 |
| :--- | :--- |
| [`src/core/model/`](src/core/model/) | OHLCV K 线结构、序列缓冲、`IndicatorArena`、价格样式与坐标状态 |
| [`src/core/indicators/`](src/core/indicators/) | 8 大分类 78 个内置指标及 VPVR、品种对比计算引擎 |
| [`src/core/scripting/`](src/core/scripting/) | Pine 子集词法/语法分析、执行引擎与结构化错误诊断 |
| [`src/core/drawings/`](src/core/drawings/) | 79 种绘图工具定义、OHLC 磁吸、命中测试、撤销/重做与 JSON 编解码 |
| [`src/core/replay/`](src/core/replay/) · [`src/core/heatmap/`](src/core/heatmap/) | 零未来函数 K 线回放引擎与 GPU 流动性热力图光栅化器 |
| [`src/core/i18n/`](src/core/i18n/) · [`src/core/theme/`](src/core/theme/) | 8 语言翻译表、UTF-8/CJK 测宽排版与深浅色语义 Token |
| [`src/renderer/`](src/renderer/) | GLSL 450 GPU 后端、单图集字体渲染器、三级 LOD 图表与绘图渲染器 |
| [`src/ui/`](src/ui/) | 工作区状态/控制器、工具栏、纯 K 矢量图标库、浮层菜单与模态对话框 |
| [`src/data/`](src/data/) | 交易所实时 HTTPS 数据源与离线演示数据集 |
| [`website/`](website/) | 双语独立官网与纯 K 非阻塞静态 HTTP 服务（[`server.k`](website/server.k)） |

所有依赖包（`kgpui`、`gfx`、`ui`）均声明在 [`k.kcl`](k.kcl) 中并通过 [`k.lock`](k.lock) 锁定。

## 界面预览

| 暗色工作区 | 浅色主题 |
| :---: | :---: |
| ![暗色工作区](website/assets/screenshots/01_default_dark.png) | ![浅色主题](website/assets/screenshots/02_default_light.png) |

| 多指标与 VPVR 筹码分布 | 多语言设置界面（简体中文） |
| :---: | :---: |
| ![多指标与 VPVR](website/assets/screenshots/04_indicators_vpvr.png) | ![中文设置界面](website/assets/screenshots/zh_settings.png) |

## 使用边界与验证

### 当前边界与已知限制

- **行情数据**：实时模式直连交易所公开只读 REST 与 WebSocket 接口（无需 API Key，不包含下单或实盘交易执行）。
- **本地持久化**：支持原子化写入 `~/.config/ktrade/workspace.json`（可通过 `--config <path>` 指定路径），自动保存主题、语言、布局、当前品种/周期/样式、视觉开关、收藏星标、价格告警与全部绘图对象。
- **形式化验证**：核心数学与并发不变式通过双层验证——**Z3 SMT2**（6 条定理 + 6 个注入变异体全部击杀）与 **TLC TLA+**（[`specs/tla/KTradeSync.tla`](specs/tla/KTradeSync.tla)，基线 960 / 扩容 8,000 个独立状态 100% 动作覆盖 + 4 个变异体证明可证伪）。
- **独立官网服务**：[`website/server.k`](website/server.k) 默认监听本地回环 `127.0.0.1:4173`（采用 `net::poll_read` 非阻塞连接池）；线上静态站点由 [`.github/workflows/pages.yml`](.github/workflows/pages.yml) 自动发布。

### 质量门禁与测试

```sh
k audit           # 校验锁定依赖图（k.kcl / k.lock）
make check        # 全量静态类型检查（桌面端 + 官网服务，0 警告）
make test         # 运行全部 7 套纯 K 测试（核心引擎、渲染、指标、绘图、UI 端到端、实时源、路线图端到端）
make verify       # 运行 Z3 SMT2（6 定理 + 6 变异体）与 TLC TLA+（基线 + 扩容 + 4 变异体）形式化验证
make pixel-diff   # 渲染 12 个无头 GPU 场景并执行像素一致性校验
make bench        # 复现 10,000 根 K 线 / 16 窗格 GPU 性能数据
```

## 开源协议

基于 [MIT License](LICENSE) 开源。[`assets/fonts/`](assets/fonts/) 中内置字体（`Inter` 与 `FiraCode`）遵循 OFL-1.1 协议。为 **Kense OS** 构建。
