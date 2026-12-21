// KTrade Package Facade — exposes core, data, renderer, and UI modules cleanly.

namespace ktrade;

import src.core.theme.palette;
import src.core.theme.tokens;
import src.core.i18n.i18n;
import src.core.model.ohlcv;
import src.core.format.format;
import src.core.price_styles.transform;
import src.core.indicators.vpvr;
import src.core.indicators.math_ops;
import src.core.indicators.catalog;
import src.core.scripting.engine;
import src.core.drawings.drawings;
import src.core.replay.replay;
import src.core.heatmap.heatmap;
import src.core.storage.persistence;
import src.data.bar_store;
import src.data.fixture_provider;
import src.data.live_providers;
import src.data.ws_stream;
import src.renderer.coord_system;
import src.renderer.scene_graph;
import src.renderer.gpu_backend;
import src.renderer.chart_painter;
import src.renderer.drawing_painter;
import src.ui.icons;
import src.ui.workspace_state;
import src.ui.chrome_bars;
import src.ui.overlays;
import src.ui.app_controller;
