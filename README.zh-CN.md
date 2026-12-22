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
- `make`、CMake、Ninja、C/C++ 编译器与 `k-gfx` 支持的 GPU 后端（macOS Metal / Linux Vulkan / Windows D3D12）

### 克隆并运行

```sh
git clone https://github.com/kense-labs/ktrade.git
cd ktrade
make prepare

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
| `--viewport <width> <height>` | 设置无头截图尺寸，支持 1024×720 至 3840×2160，默认 1440×900。 |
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

- **行情数据**通过公开只读 REST 与 WebSocket 接口获取。[Binance 公共行情接口](https://github.com/binance/binance-spot-api-docs/blob/master/faqs/market_data_only.md)无需凭据。当 [Binance](https://github.com/binance/binance-spot-api-docs/blob/master/rest-api.md#klinecandlestick-data)、[Coinbase](https://docs.cdp.coinbase.com/api-reference/exchange-api/rest-api/products/get-product-candles) 或 [Hyperliquid](https://hyperliquid.gitbook.io/hyperliquid-docs/for-developers/api/info-endpoint#candle-snapshot) 不支持指定周期或刷新失败时，界面标明行情不可用，仅在品种和周期不变时保留原有行情。实时截图取数失败会返回错误。
- **本地持久化**以原子替换方式保存当前图表、偏好设置、最多 16 条告警及 256 个绘图。单个绘图支持 16 个锚点，撤销记录保留 32 份完整快照。解码失败会禁用本次会话的自动保存，保留原文件。多个独立编辑器同时写入仍可能相互覆盖。
- **形式化验证**覆盖 8 项绑定源码的 Z3 证明与 24 个 SAT 反例。两档 TLC 分别有 960 与 8,000 个独立状态，每档均验证 6 个安全反例和 1 个活性反例。详见[证明边界及工具配置](verification/README.md)。
- **独立官网服务**监听本地回环地址，`--port 0` 可分配临时端口。连接池最多容纳 64 个客户端，单个请求头上限 8 KiB，读取时限 2.5 秒。

### 质量门禁与测试

`make prepare` 获取锁定的 K 依赖，并通过锁定的 `k-gfx` CMake 配置下载带校验和的 SDL 和 Nuklear。准备和构建应使用同一环境。将 `K_HOME` 设置为全新目录的绝对路径即可验证冷缓存。构建与测试均使用 `--offline --locked`，真实行情测试在运行时需要联网。

完整验收需要 Java 21、Z3、[已校验的 TLC jar](verification/README.md)、Chrome、Pillow 及 Playwright。请将[上游 Vela 基准图](https://github.com/LuxAlgo/Vela/blob/7486fe6bc1c99915ac10620d491eab029b211fbc/.github/vela-layout.png)保存在仓库外。基准缺失或摘要不匹配会直接失败。

```sh
python3 -m venv build/qa
build/qa/bin/python -m pip install 'Pillow>=9.1' playwright==1.56.0
export KTRADE_VELA_REFERENCE="$(mktemp)"
curl -fsSL https://raw.githubusercontent.com/LuxAlgo/Vela/7486fe6bc1c99915ac10620d491eab029b211fbc/.github/vela-layout.png -o "$KTRADE_VELA_REFERENCE"
make PYTHON=build/qa/bin/python acceptance
```

| 命令 | 验证范围 |
| --- | --- |
| `make audit check` | 锁定依赖图与源码类型检查 |
| `make test` 与 `make test-aot` | 8 套调试测试及预编译二进制测试 |
| `make verify` | Z3 证明、TLC 安全与活性检查及负向反例 |
| `make pixel-diff` | 12 个原生 GPU 场景及 Vela 基准比对 |
| `make viewport-e2e` | 18 种视口主题场景、1 次实时截图与 10 项命令拒绝 |
| `make site-e2e` | 真实 HTTP 服务、Chrome 三种视口下的双语、主题及图表交互 |
| `make workspace-e2e` | 并发读取、写入进程中断及两次重启 |
| `make bench` | 覆盖 10,000 根 K 线及 16 窗格的三项 GPU 性能测试 |

## 开源协议

基于 [MIT License](LICENSE) 开源。[`assets/fonts/`](assets/fonts/) 中内置字体（`Inter` 与 `FiraCode`）遵循 OFL-1.1 协议。为 **Kense OS** 构建。
