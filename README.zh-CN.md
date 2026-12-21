# KTrade

[English](README.md) · **简体中文** · [在线官网](https://kense-labs.github.io/ktrade/) · [MIT](LICENSE)

**KTrade** 是面向 **Kense OS** 打造的 100% 纯 [K](https://github.com/kense-labs/klang)（`>= 0.8.3`）原生 GPU 金融图表平台，基于 **KGPUI**（`kense-labs/KGPUI`）与 **k-gfx**（Metal / Vulkan / D3D12）构建。零 `vendor/` 拷贝、零 Rust/Go/Node 运行时胶水——一份声明式 `k.kcl` 工程即可驱动亚毫秒级多图 GPU 渲染、78 个内置技术指标、Pine 子集实时脚本引擎、79 种交互式绘图工具、K 线回放、GPU 流动性热力图、实时交易所行情以及 8 种语言国际化界面。

![KTrade 多图工作区暗色界面](website/assets/screenshots/06_workspace_2x2.png)

[核心特性](#核心特性) · [架构分层](#架构分层) · [快速开始](#快速开始) · [独立官网](#独立官网) · [界面预览](#界面预览)

## 核心特性

- **100% 纯 K 语言，零 `vendor/` 拷贝**：所有依赖（`kgpui`、`gfx`、`ui`）均在 [`k.kcl`](k.kcl) 中声明并通过 [`k.lock`](k.lock) 锁定（通过 `k audit` 校验）。
- **原生 GPU 图表渲染引擎（`src/renderer/`）**：
  - 通过 `embed_shader` 编译嵌入 5 套 GLSL 450 着色器（SDF 圆角矩形/边框/渐变、解析高斯投影、解析逐顶点抗锯齿折线与圆形、单图集 TrueType 字形 + RGBA8 纹理、柔和径向光晕）。
  - **10 种价格样式**：K 线（Candles）、空心 K 线（Hollow Candles）、美国线（Bars/OHLC）、折线（Line）、带标记折线（Line with Markers）、阶梯线（Step Line）、面积图（Area）、基准线（Baseline）、柱状图（Columns）、平均 K 线（Heikin-Ashi）。
  - **4 种坐标模式**：线性、对数（Log）、百分比（`%`）、基准 100，支持以光标为锚点的缩放、惯性平移、自动缩放及价格轴手动拖拽。
  - **多副图与多图表工作区**：支持 `1×1` 至 `4×4`（最多 16 视图）自由网格布局，支持拖拽调整副图高度与网格分隔线（双击复位）、十字光标/品种/周期/时间范围联动及悬停副图控制栏。
  - **亚毫秒级性能**：10,000 根 K 线全工作区渲染配合三级 LOD，单帧平均耗时约 `0.14 ms`（`make bench`）。
- **78 个内置指标 + 纯 K Pine 子集脚本引擎（`src/core/indicators/`、`src/core/scripting/`）**：
  - 完整覆盖 8 大经典技术分析分类（内置、均线、通道/带、震荡、趋势、波动率、成交量、主图叠加），内置成交量柱、VPVR（右对齐筹码分布 + POC + 70% 价值区间）与多品种对比叠加。
  - 内置 Pine 子集实时解释器（支持 `indicator`、`plot`、`hline`、`ta.sma/ema/rma/wma/rsi/stdev/highest/lowest/crossover/crossunder`），提供精确行号诊断与事务式回滚。
- **79 种绘图工具、精细化图标弹窗、K 线回放与流动性热力图（`src/core/drawings/`、`src/ui/`、`src/core/replay/`、`src/core/heatmap/`）**：
  - 覆盖 6 大绘图工具组（趋势/射线、斐波那契/江恩、形态/谐波/波浪、几何图形、文字标注、测量/多空仓位/订单块/FVG/流动性），支持 OHLC 弱/强磁吸吸附、命中检测、拖拽移动与锚点编辑、撤销/重做历史以及 JSON 往返持久化。
  - 自研纯 K GPU 矢量图标库（`src/ui/icons.k`），为全部弹层与模态框配备圆角描边图标徽章、分组浮层、可交互收藏星标与统一的暗/浅色主题交互反馈。
  - 零未来数据泄露的逐根 K 线回放（播放/暂停、前进步进/后退、倍速调节）以及 GPU 光栅化盘口/流动性热力图（`Default`、`Inferno`、`Viridis`、`Plasma`）。
- **8 种语言国际化（`src/core/i18n/`）**：
  - 原生支持 **English**、**简体中文**、**繁體中文**、**日本語**、**한국어**、**Español**、**Français**、**Deutsch**，支持完整 UTF-8 解码、Inter 拉丁扩展字符及系统 CJK TrueType 字体自动回退并烘焙至共享 GPU 字体图集。
  - 支持在顶部栏语言菜单、设置 → 外观与语言，或通过 CLI 参数 `--lang <en|zh|zh-TW|ja|ko|es|fr|de>` 实时切换。
- **实时交易所行情 + 确定性离线演示数据（`src/data/`）**：
  - 基于 K 标准库 `http.client` 直连 **Binance（现货/美站/永续 `.P`）**、**Coinbase Exchange** 与 **Hyperliquid 永续合约**，支持实时倒计时与定时刷新。
  - 内置多品种确定性演示数据集（`BTCUSDT`、`BNBUSDT`、`ETHUSDT`、`HYPEUSDT.P`、`SOLUSDT`、`XRPUSDT`、`NVDA`、`AAPL`），便于离线演示与可复现像素回归验证。

## 架构分层

| 模块目录 | 职责说明 |
| --- | --- |
| [`src/core/model/`](src/core/model/) | OHLCV K 线结构、序列缓冲、`IndicatorArena`、价格样式与坐标状态 |
| [`src/core/indicators/`](src/core/indicators/) | 8 大分类共 78 个内置指标及 VPVR、品种对比计算引擎 |
| [`src/core/scripting/`](src/core/scripting/) | 纯 K Pine 子集词法/语法分析、执行引擎与结构化错误诊断 |
| [`src/core/drawings/`](src/core/drawings/) | 79 种绘图工具定义、OHLC 磁吸、命中测试、撤销/重做与 JSON 编解码 |
| [`src/core/replay/`](src/core/replay/) 与 [`src/core/heatmap/`](src/core/heatmap/) | 零未来函数 K 线回放引擎与 GPU 流动性热力图光栅化器 |
| [`src/core/i18n/`](src/core/i18n/) 与 [`src/core/theme/`](src/core/theme/) | 8 语言翻译表、UTF-8/CJK 排版测宽、深浅色语义化设计 Token |
| [`src/renderer/`](src/renderer/) | GLSL 450 GPU 渲染后端、单图集字体渲染、三级 LOD K 线/指标/绘图渲染器 |
| [`src/ui/`](src/ui/) | 工作区控制器、顶部/底部/侧边工具栏、GPU 矢量图标库、浮层菜单与模态框 |
| [`src/data/`](src/data/) | Binance / Coinbase / Hyperliquid 实时 HTTPS 数据源与离线演示数据集 |
| [`website/`](website/) | Kense 风格中英文双语独立官网与纯 K 非阻塞静态 HTTP 服务（[`server.k`](website/server.k)） |

## 快速开始

需提前安装 [K](https://github.com/kense-labs/klang) 编译器（`>= 0.8.3`）。

```bash
# 校验锁定依赖与静态类型检查（0 警告）
k audit
make check

# 运行全部 6 套纯 K 测试（核心引擎、渲染器、指标、绘图、UI 端到端、实时数据源）
make test

# 启动原生交互式桌面应用（离线确定性演示模式）
k task dev
# 指定浅色主题或简体中文界面：
k task dev -- --light --lang zh

# 启动实时行情模式（Binance / Coinbase / Hyperliquid）
k task live
# 指定初始品种：
k task live -- ETHUSDT

# 渲染 12 场景无头 GPU 截图矩阵并运行像素一致性校验
make pixel-diff

# 运行 10,000 根 K 线全工作区 GPU 帧耗时基准测试
make bench
```

## 独立官网

可直接在线访问部署于 GitHub Pages 的 KTrade 双语交互官网：**[https://kense-labs.github.io/ktrade/](https://kense-labs.github.io/ktrade/)**（英文入口：**[https://kense-labs.github.io/ktrade/en/](https://kense-labs.github.io/ktrade/en/)**），也可在本地通过纯 K 非阻塞 HTTP 服务启动预览：

```bash
k task site
# -> http://127.0.0.1:4173/
```

## 界面预览

| 暗色工作区 | 浅色主题 |
| :---: | :---: |
| ![暗色工作区](website/assets/screenshots/01_default_dark.png) | ![浅色主题](website/assets/screenshots/02_default_light.png) |

| 多指标与 VPVR 筹码分布 | 指标选择器弹窗 |
| :---: | :---: |
| ![多指标与 VPVR](website/assets/screenshots/04_indicators_vpvr.png) | ![指标选择器](website/assets/screenshots/10_indicator_picker.png) |

| 绘图工具与订单块 | 多语言设置界面（简体中文） |
| :---: | :---: |
| ![绘图工具展示](website/assets/screenshots/05_drawings_showcase.png) | ![中文设置界面](website/assets/screenshots/zh_settings.png) |

## 资源与开源协议

本项目基于 [MIT License](LICENSE) 开源。内置字体（`Inter` 与 `FiraCode`）遵循 OFL-1.1 协议存放于 `assets/fonts/`。为 **Kense OS** 构建。
