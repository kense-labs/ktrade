// KTrade UI — Multi-Chart VelaWorkspace State, Layout Engine & Hit-Test Registry
// Mirrors LuxAlgo/Vela (`src/workspace/VelaWorkspace.ts`, `layouts.ts`, `ChartCell.ts`, `sync.ts`).
// Uses flat arena storage (zero nested root structs) supporting up to 16 cells (4×4 grid).

namespace kt_ui;

import std;
import os;
import math;
import src.core.theme.palette;
import src.core.theme.tokens;
import src.core.i18n.i18n;
import src.core.model.ohlcv;
import src.core.price_styles.transform;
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
import src.renderer.chart_painter;

const MAX_CELLS: i64 = 16;

enum OverlayKind {
    None,
    TimeframeMenu,
    PriceStyleMenu,
    LayoutPicker,
    DrawingFlyout,
    TimezoneMenu,
    SessionMenu,
    ContextMenu,
    SymbolPicker,
    IndicatorPicker,
    SettingsDialog,
    ShortcutsModal,
    LanguageMenu,
    IndicatorSettings,
    DrawingTextEdit,
}

enum SidePanelTab {
    None,
    ObjectTree,
    DataWindow,
    Watchlist,
    Alerts,
}

enum SettingsTab {
    Symbol,
    StatusLine,
    Scales,
    Canvas,
    Trading,
    Theme,
}

// Immediate-mode interactive hit target registered during layout/paint
enum HitAction {
    None,
    OpenSymbolPicker,
    SelectTimeframe,     // arg0 = index in TF list
    OpenTimeframeMenu,
    OpenPriceStyleMenu,
    SelectPriceStyle,    // arg0 = PriceStyle ordinal
    OpenLayoutPicker,
    SelectLayoutGrid,    // arg0 = rows, arg1 = cols
    ToggleSyncFlag,      // arg0 = 0:crosshair, 1:symbol, 2:tf, 3:range
    OpenIndicatorPicker,
    ToggleCompare,
    ToggleReplay,
    UndoDrawing,
    RedoDrawing,
    ToggleHeatmap,
    ToggleSidePanel,     // arg0 = SidePanelTab ordinal
    TakeScreenshot,
    OpenSettings,
    ToggleTheme,
    OpenShortcuts,
    ArmDrawingTool,      // arg0 = catalog index (or -1 for pointer)
    OpenDrawingFlyout,   // arg0 = ToolGroupId ordinal
    ToggleMagnet,
    ToggleStayDraw,
    ToggleLockAll,
    ToggleHideAll,
    ClearDrawings,
    ToggleToolbarCollapse,
    SelectRangePreset,   // arg0 = preset index 0..8
    OpenTimezoneMenu,
    SelectTimezone,      // arg0 = tz index
    OpenSessionMenu,
    SelectSession,       // arg0 = session ordinal
    ToggleScalePercent,
    ToggleScaleLog,
    ResetAutoScale,
    LegendToggleVis,     // arg0 = cell_idx, arg1 = inst_idx
    LegendRemoveInd,     // arg0 = cell_idx, arg1 = inst_idx
    LegendCollapse,      // arg0 = cell_idx
    PickSymbolRow,       // arg0 = symbol index
    PickIndicatorRow,    // arg0 = catalog index
    PickIndicatorCat,    // arg0 = category index
    RunCustomScript,
    SettingsSelectTab,   // arg0 = SettingsTab ordinal
    SettingsToggleOpt,   // arg0 = option id
    ReplayPlayPause,
    ReplayStepBack,
    ReplayStepFwd,
    ReplaySpeedCycle,
    ReplayExit,
    DrawingDeleteSel,
    DrawingLockSel,
    DrawingColorSel,     // arg0 = palette idx
    ContextAction,       // arg0 = ctx menu item idx
    CloseOverlay,
    ActivateCell,        // arg0 = cell_idx
    ObjectTreeToggleVis, // arg0 = is_drawing (0/1), arg1 = idx
    ObjectTreeDelete,    // arg0 = is_drawing (0/1), arg1 = idx
    AddQuickAlert,
    DeleteAlert,         // arg0 = alert_idx
    PaneToggleCollapse,  // arg0 = cell_idx, arg1 = pane_idx
    PaneToggleMaximize,  // arg0 = cell_idx, arg1 = pane_idx
    PaneMoveUp,          // arg0 = cell_idx, arg1 = pane_idx
    PaneMoveDown,        // arg0 = cell_idx, arg1 = pane_idx
    PaneRemove,          // arg0 = cell_idx, arg1 = pane_idx
    DrawingWidthSel,     // arg0 = width (1/2/3)
    DrawingStyleCycle,   // cycle Solid -> Dashed -> Dotted
    DrawingCloneSel,     // clone selected drawing slightly offset
    AxisToggleAuto,      // arg0 = cell_idx, arg1 = pane_idx
    AxisToggleLog,       // arg0 = cell_idx, arg1 = pane_idx
    AxisTogglePercent,   // arg0 = cell_idx, arg1 = pane_idx
    OpenLanguageMenu,
    SelectLocale,        // arg0 = locale index 0..7
    ToggleDrawingFav,    // arg0 = draw_catalog index
    LegendEditInd,       // arg0 = cell_idx, arg1 = slot_idx
    IndParamStep,        // arg0 = param_idx (0..2), arg1 = delta (-1|+1)
    IndColorPick,        // arg0 = color_idx (0..7)
    DrawingEditText,     // open inline text editor for selected drawing
    DrawingTextCommit,   // commit draw_text_buf onto selected drawing
    SelectCustomTf,      // arg0 = custom timeframe index (0..4)
}

struct HitBox {
    x:      f32 = 0.0,
    y:      f32 = 0.0,
    w:      f32 = 0.0,
    h:      f32 = 0.0,
    action: HitAction = HitAction.None,
    arg0:   i64 = 0,
    arg1:   i64 = 0,
    layer:  i32 = 0, // 0 = base chrome, 1 = panel/statusline, 2 = flyout/menu/modal
}

struct CellMeta {
    symbol:          kt_model::SymbolInfo = kt_model::SymbolInfo { .. },
    timeframe:       u8[..16] = "1D",
    source_label:    u8[..24] = "BINANCE",
    price_style:     kt_model::PriceStyle = kt_model::PriceStyle.Candles,
    viewport:        kt_render::ViewportState = kt_render::ViewportState { .. },
    panes:           kt_render::PaneLayout = kt_render::PaneLayout { .. },
    bars_start:      i64 = 0,
    bars_len:        i64 = 0,
    disp_start:      i64 = 0,
    disp_len:        i64 = 0,
    interval_ms:     i64 = 86400000,
    show_volume:     bool = true,
    show_vpvr:       bool = false,
    show_heatmap:    bool = false,
    show_grid_v:     bool = true,
    show_grid_h:     bool = true,
    show_watermark:  bool = true,
    show_price_line: bool = true,
    show_countdown:  bool = true,
    show_session_bg: bool = false,
    show_glow:       bool = false,
    legend_collapsed:bool = false,
    // Cell screen rectangle computed from workspace grid
    rect_x:          f32 = 0.0,
    rect_y:          f32 = 0.0,
    rect_w:          f32 = 800.0,
    rect_h:          f32 = 500.0,
    // Crosshair local state
    ch_active:       bool = false,
    ch_x:            f32 = 0.0,
    ch_y:            f32 = 0.0,
    ch_bar_idx:      i64 = -1,
    // Indicator instance range inside cell_ind_map & zero-alloc VPVR cache
    next_pane_id:    i32 = 1,
    vpvr_cache:      kt_render::VpvrCache = kt_render::VpvrCache { .. },
}

// Per-cell indicator assignment stored in workspace flat list
struct CellIndicatorSlot {
    cell_idx: i32 = 0,
    inst:     kt_model::IndicatorInstance = kt_model::IndicatorInstance { .. },
}

root struct WorkspaceApp {
    // Theme, Locale & Visual Config
    theme_mode:        kt_theme::ThemeMode = kt_theme::ThemeMode.Dark,
    tokens:            kt_theme::VelaTokens = kt_theme::VelaTokens { .. },
    locale:            kt_i18n::Locale = kt_i18n::Locale.En,
    live_mode:         bool = false,
    sim_ticks:         bool = false,
    rng_state:         u64 = 0x51A7BEEFCAFEBABE,

    // Multi-Chart Grid Layout (1×1 .. 4×4, up to 16 cells)
    grid_rows:         i32 = 1,
    grid_cols:         i32 = 1,
    col_weights:       f32[4] = [1.0, 1.0, 1.0, 1.0],
    row_weights:       f32[4] = [1.0, 1.0, 1.0, 1.0],
    active_cell:       i32 = 0,
    sync_crosshair:    bool = true,
    sync_symbol:       bool = false,
    sync_timeframe:    bool = false,
    sync_range:        bool = false,

    // Cells + Flat Bar & Indicator Metadata
    cells:             CellMeta[16] = [CellMeta { .. }; 16],
    raw_bars:          kt_model::OHLCV[>..] = [],
    disp_bars:         kt_model::OHLCV[>..] = [],
    cell_inds:         CellIndicatorSlot[>..] = [],
    next_ind_uid:      i64 = 1,

    // Replay State (value struct)
    replay:            kt_replay::ReplayState = kt_replay::ReplayState { .. },

    // Shell Chrome States
    toolbar_collapsed: bool = false,
    side_panel:        SidePanelTab = SidePanelTab.None,
    side_panel_w:      f32 = kt_theme::SIDE_PANEL_W,
    overlay:           OverlayKind = OverlayKind.None,
    flyout_group:      i32 = 0,
    flyout_y:          f32 = 80.0,
    ctx_menu_x:        f32 = 0.0,
    ctx_menu_y:        f32 = 0.0,
    settings_tab:      SettingsTab = SettingsTab.Symbol,
    active_range_idx:  i32 = 6, // "1Y"
    tz_idx:            i32 = 0, // 0 = UTC
    session:           kt_model::MarketSession = kt_model::MarketSession.All,

    // Modal Search, Scroll & Custom Pine Script Buffers
    search_query:      u8[..64] = "",
    ind_cat_idx:       i32 = 0,
    ind_scroll:        i64 = 0,
    flyout_scroll:     i64 = 0,
    side_scroll:       i64 = 0,
    script_editor_buf: u8[..512] = "indicator(\"Custom EMA\", overlay=true)\nplot(ta.ema(close, 20), title=\"EMA 20\", color=#ff9800, linewidth=2)",
    script_err_msg:    u8[..128] = "",
    last_backtest:     kt_script::BacktestReport = kt_script::BacktestReport { .. },
    edit_ind_slot:     i64 = -1,
    draw_text_buf:     u8[..64] = "",

    // Atomic local workspace persistence & scrollback state
    persist_path:      u8[..256] = "",
    persist_enabled:   bool = false,
    persist_dirty:     bool = false,
    scrollback_busy:   bool = false,

    // Cached static catalogs (built once in ws_init -> zero per-frame allocations in overlays!)
    ind_catalog:       kt_ind::IndicatorSpec[>..] = [],
    draw_catalog:      kt_draw::DrawingToolSpec[>..] = [],
    fav_drawings:      bool[96] = [false; 96],

    // Watchlist, Alerts & Toast
    watchlist:         kt_model::SymbolInfo[>..] = [],
    alerts:            kt_model::PriceAlert[>..] = [],
    next_alert_id:     i64 = 1,
    toast_text:        u8[..128] = "",
    toast_ttl:         f32 = 0.0,

    // Pointer / Drag Interaction State
    mouse_x:           f32 = 0.0,
    mouse_y:           f32 = 0.0,
    drag_mode:         i32 = 0, // 0:none, 1:pan, 2:price_scale, 3:time_scale, 4:pane_sep, 5:grid_col_sep, 6:grid_row_sep, 7:draw_move, 8:draw_anchor
    drag_cell:         i32 = 0,
    drag_pane:         i32 = 0,
    drag_sep_idx:      i32 = 0,
    drag_draw_id:      i64 = 0,
    drag_anchor_idx:   i32 = -1,
    hover_grid_col_sep:i32 = -1,
    hover_grid_row_sep:i32 = -1,
    drag_last_x:       f32 = 0.0,
    drag_last_y:       f32 = 0.0,
    hovered_hit:       i64 = -1,
    hits:              HitBox[>..] = [],
    screenshot_req:    bool = false,
    quit_requested:    bool = false,
    now_epoch_ms:      i64 = 1788542166000,
    countdown_sec:     i64 = 24234,
    live_poll_accum:   f32 = 0.0,
    stream_retry_ns:   i64 = 0,
    scroll_retry_sec:  f32 = 0.0,
    anim_clock:        f32 = 0.0,
}

fn ws_cell_count(app: const WorkspaceApp&) -> i32 {
    clamp(app.grid_rows * app.grid_cols, 1, 16)
}

fn ws_toast(app: WorkspaceApp&, msg: const u8[:]) {
    app.toast_text.clear();
    let n = min(msg.len, 128);
    if n > 0 { app.toast_text.append(msg[0..n]); }
    app.toast_ttl = 3.0;
}

fn ws_push_hit(app: WorkspaceApp&, x: f32, y: f32, w: f32, h: f32, act: HitAction, a0: i64 = 0, a1: i64 = 0, layer: i32 = 0) -> bool {
    let idx = app.hits.len;
    app.hits.push(HitBox { x: x, y: y, w: w, h: h, action: act, arg0: a0, arg1: a1, layer: layer });
    app.hovered_hit == idx
}

fn ws_hit_test(app: const WorkspaceApp&, mx: f32, my: f32) -> i64 {
    var best: i64 = -1;
    var best_layer: i32 = -1;
    for i in 0..app.hits.len {
        let hb = app.hits[i];
        if mx >= hb.x && mx <= hb.x + hb.w && my >= hb.y && my <= hb.y + hb.h {
            if hb.layer >= best_layer {
                best_layer = hb.layer;
                best = i;
            }
        }
    }
    best
}

// Each bar buffer holds one contiguous span per non-empty cell. Move
// the suffix in the safe direction and rebase the affected cells when
// a span grows or shrinks. Empty spans always point to the start of the
// buffer, so slicing them stays valid after unrelated cells shrink.
fn resize_bar_slot(bars: kt_model::OHLCV[>..]&, cells: CellMeta[16]&, ci: i64,
                   count: i64, display: bool) -> i64 {
    let old = if display { cells[ci].disp_len } else { cells[ci].bars_len };
    let start = if old == 0 { bars.len }
                else if display { cells[ci].disp_start } else { cells[ci].bars_start };
    let end = start + old;
    let delta = count - old;
    let size = bars.len;
    if delta > 0 {
        bars.resize(size + delta, kt_model::OHLCV { .. });
        for k in 0..(size - end) {
            let src = size - 1 - k;
            bars[src + delta] = bars[src];
        }
    } else if delta < 0 {
        for src in end..size { bars[src + delta] = bars[src]; }
        bars.resize(size + delta);
    }
    if delta != 0 {
        for i in 0..16 {
            if i == ci { continue; }
            if display {
                if cells[i].disp_len > 0 && cells[i].disp_start >= end { cells[i].disp_start += delta; }
            } else {
                if cells[i].bars_len > 0 && cells[i].bars_start >= end { cells[i].bars_start += delta; }
            }
        }
    }
    let offset = if count == 0 { 0 } else { start };
    if display {
        cells[ci].disp_start = offset;
        cells[ci].disp_len = count;
    } else {
        cells[ci].bars_start = offset;
        cells[ci].bars_len = count;
    }
    offset
}

// Recompute all cell display bars & evaluate all attached indicators cleanly into ind_arena
fn ws_recompute_cell_indicators(app: WorkspaceApp&, ind_arena: kt_model::IndicatorArena&, cell_idx: i32) {
    // Rebuild display bars for cell_idx
    let cell = app.cells[cell_idx];
    let raw_all = app.raw_bars[cell.bars_start..(cell.bars_start + cell.bars_len)];
    let raw_eff = if cell_idx == app.active_cell && app.replay.active {
        kt_replay::replay_visible_slice(app.replay, raw_all)
    } else {
        raw_all
    };

    // Transform only the visible slice, including the replay cutoff.
    var tmp_disp: kt_model::OHLCV[>..] = [];
    kt_styles::resolve_display_bars(cell.price_style, raw_eff, tmp_disp);
    let dest = resize_bar_slot(app.disp_bars, app.cells, cell_idx, tmp_disp.len, true);
    for i in 0..tmp_disp.len { app.disp_bars[dest + i] = tmp_disp[i]; }

    // Re-evaluate all indicators across cells into persistent ind_arena (zero per-frame recomputation!)
    app.cells[cell_idx].vpvr_cache.valid = false;
    app.cells[cell_idx].panes.scale_rev += 1;
    kt_model::indicator_arena_clear_outputs(ind_arena);
    ind_arena.instances.clear();
    for ci in 0..app.cell_inds.len {
        let cidx = app.cell_inds[ci].cell_idx;
        let cm = app.cells[cidx];
        let dslice = app.disp_bars[cm.disp_start..(cm.disp_start + cm.disp_len)];
        app.cell_inds[ci].inst.cell_idx = cidx;
        if app.cell_inds[ci].inst.is_script {
            let _ = kt_script::run_pine_script(app.script_editor_buf[..], dslice, app.cell_inds[ci].inst, ind_arena);
        } else {
            kt_ind::evaluate_indicator_instance(app.cell_inds[ci].inst, dslice, ind_arena);
        }
        ind_arena.instances.push(app.cell_inds[ci].inst);
    }
}

fn ws_load_cell_data(app: WorkspaceApp&, ind_arena: kt_model::IndicatorArena&, cell_idx: i32, ticker: const u8[:], tf: const u8[:], bar_count: i64 = 260) {
    let same_market = app.cells[cell_idx].symbol.ticker[..] == ticker &&
                       app.cells[cell_idx].timeframe[..] == tf;
    let info = kt_data::find_symbol_info(ticker);
    app.cells[cell_idx].symbol = info;
    app.cells[cell_idx].timeframe.clear();
    app.cells[cell_idx].timeframe.append(tf[0..min(tf.len, 16)]);
    app.cells[cell_idx].interval_ms = kt_model::timeframe_ms(tf);

    var fetched: kt_model::OHLCV[>..] = [];
    var src_lbl: u8[>..] = [];
    kt_data::load_bars_with_fallback(ticker, tf, bar_count, app.live_mode, fetched, src_lbl);
    app.cells[cell_idx].source_label.clear();
    app.cells[cell_idx].source_label.append(src_lbl[0..min(src_lbl.len, 24)]);
    if same_market && fetched.len == 0 { return; }
    if !same_market && app.replay.active && cell_idx == app.active_cell { kt_replay::replay_exit(app.replay); }

    let dest = resize_bar_slot(app.raw_bars, app.cells, cell_idx, fetched.len, false);
    for i in 0..fetched.len { app.raw_bars[dest + i] = fetched[i]; }

    // Keep Watchlist price & change synced whenever cell bars refresh (demo or live)
    if fetched.len > 0 {
        let last_b = fetched[fetched.len - 1];
        let pct = if last_b.open > 1e-9 { ((last_b.close - last_b.open) / last_b.open) * 100.0 } else { 0.0 };
        for wi in 0..app.watchlist.len {
            if app.watchlist[wi].ticker[..] == ticker {
                app.watchlist[wi].last_price = last_b.close;
                app.watchlist[wi].change_pct = pct;
            }
        }
    }

    ws_recompute_cell_indicators(app, ind_arena, cell_idx);
    let data_w = max(200.0, app.cells[cell_idx].panes.panes[0].bounds.data_w);
    kt_render::fit_bars(app.cells[cell_idx].viewport, app.cells[cell_idx].disp_len, data_w, 115, 8.0);
    app.cells[cell_idx].panes.panes[0].scale.manual = false;
    app.cells[cell_idx].panes.scale_rev += 1;
}

fn ws_add_indicator_to_cell(app: WorkspaceApp&, ind_arena: kt_model::IndicatorArena&, cell_idx: i32, spec_id: const u8[:]) {
    if spec_id == "volume" {
        app.cells[cell_idx].show_volume = !app.cells[cell_idx].show_volume;
        return;
    }
    if spec_id == "vpvr" {
        app.cells[cell_idx].show_vpvr = !app.cells[cell_idx].show_vpvr;
        return;
    }
    let sp, ok = kt_ind::find_indicator_spec(spec_id);
    if !ok { return; }
    var pane_id: i32 = 0;
    if !sp.overlay {
        pane_id = app.cells[cell_idx].next_pane_id;
        app.cells[cell_idx].next_pane_id += 1;
        let _ = kt_render::pane_layout_ensure_pane(app.cells[cell_idx].panes, pane_id, sp.short_name[..]);
    }
    var inst = kt_model::IndicatorInstance {
        uid:     app.next_ind_uid,
        overlay: sp.overlay,
        pane_id: pane_id,
        visible: true,
        is_compare: (spec_id == "compare"),
        param0:  sp.p0,
        param1:  sp.p1,
        param2:  sp.p2,
        color0:  sp.color0,
        color1:  sp.color1,
        color2:  sp.color2,
        ..
    };
    app.next_ind_uid += 1;
    inst.spec_id.clear(); inst.spec_id.append(sp.id[..]);
    inst.title.clear(); inst.title.append(sp.name[..]);
    inst.short_title.clear(); inst.short_title.append(sp.short_name[..]);
    app.cell_inds.push(CellIndicatorSlot { cell_idx: cell_idx, inst: inst });
    ws_recompute_cell_indicators(app, ind_arena, cell_idx);
}

fn ws_remove_indicator_slot(app: WorkspaceApp&, ind_arena: kt_model::IndicatorArena&, slot_idx: i64) {
    if slot_idx < 0 || slot_idx >= app.cell_inds.len { return; }
    let cidx = app.cell_inds[slot_idx].cell_idx;
    let pid = app.cell_inds[slot_idx].inst.pane_id;
    for i in slot_idx..(app.cell_inds.len - 1) {
        app.cell_inds[i] = app.cell_inds[i + 1];
    }
    app.cell_inds.resize(app.cell_inds.len - 1);
    if pid > 0 {
        var still_used = false;
        for sl in app.cell_inds {
            if sl.cell_idx == cidx && sl.inst.pane_id == pid { still_used = true; break; }
        }
        if !still_used {
            kt_render::pane_layout_remove_pane(app.cells[cidx].panes, pid);
        }
    }
    ws_recompute_cell_indicators(app, ind_arena, cidx);
}

// Resize neighboring workspace grid tracks by pixel delta (pure port of Vela splitters.ts, MIN_TRACK_FRAC = 0.1)
fn ws_resize_tracks(weights: f32[4]&, count: i32, idx: i32, delta_px: f32, size_px: f32) {
    if idx < 0 || idx + 1 >= count || size_px <= 1.0 { return; }
    var total: f32 = 0.0;
    for i in 0..(count as i64) { total += max(0.1, weights[i]); }
    let min_w = total * 0.1;
    let a = weights[idx];
    let b = weights[idx + 1];
    var dfr = (delta_px / size_px) * total;
    dfr = max(dfr, min_w - a);
    dfr = min(dfr, b - min_w);
    weights[idx] = a + dfr;
    weights[idx + 1] = b - dfr;
}

// Hit-test internal multi-chart grid splitters (returns col_sep_idx, row_sep_idx; -1 if none)
fn ws_hit_test_grid_splitters(app: const WorkspaceApp&, mx: f32, my: f32, win_w: f32, win_h: f32) -> i32, i32 {
    let rows = clamp(app.grid_rows, 1, 4);
    let cols = clamp(app.grid_cols, 1, 4);
    if rows <= 1 && cols <= 1 { return -1, -1; }
    let left_w: f32 = if app.toolbar_collapsed { 14.0 } else { kt_theme::DRAWING_TOOLBAR_W };
    let dock_w: f32 = match app.side_panel { None => 0.0, _ => app.side_panel_w };
    let right_x = win_w - kt_theme::SIDEBAR_W - dock_w;
    if mx < left_w || mx > right_x || my < kt_theme::TOPBAR_H || my > win_h - kt_theme::BOTTOMBAR_H {
        return -1, -1;
    }
    var hit_col: i32 = -1;
    for c in 1..(cols as i64) {
        let sx = app.cells[c].rect_x - 1.0;
        if abs(mx - sx) <= 4.5 { hit_col = (c - 1) as i32; break; }
    }
    var hit_row: i32 = -1;
    for r in 1..(rows as i64) {
        let sy = app.cells[r * (cols)].rect_y - 1.0;
        if abs(my - sy) <= 4.5 { hit_row = (r - 1) as i32; break; }
    }
    return hit_col, hit_row;
}

// Compute pixel rectangles of all active cells inside the workspace plot area
fn ws_layout_grid(app: WorkspaceApp&, win_w: f32, win_h: f32) {
    let left_w: f32 = if app.toolbar_collapsed { 14.0 } else { kt_theme::DRAWING_TOOLBAR_W };
    let right_dock: f32 = match app.side_panel { None => 0.0, _ => app.side_panel_w };
    let grid_x = left_w;
    let grid_y = kt_theme::TOPBAR_H;
    let grid_w = max(160.0, win_w - left_w - kt_theme::SIDEBAR_W - right_dock);
    let grid_h = max(120.0, win_h - kt_theme::TOPBAR_H - kt_theme::BOTTOMBAR_H);

    let rows = clamp(app.grid_rows, 1, 4);
    let cols = clamp(app.grid_cols, 1, 4);
    let gap: f32 = 2.0;

    var col_sum: f32 = 0.0;
    for c in 0..(cols as i64) { col_sum += max(0.2, app.col_weights[c]); }
    var row_sum: f32 = 0.0;
    for r in 0..(rows as i64) { row_sum += max(0.2, app.row_weights[r]); }

    let avail_w = max(80.0, grid_w - gap * ((cols - 1)));
    let avail_h = max(80.0, grid_h - gap * ((rows - 1)));

    var cy = grid_y;
    for r in 0..(rows as i64) {
        let rh = avail_h * (max(0.2, app.row_weights[r]) / row_sum);
        var cx = grid_x;
        for c in 0..(cols as i64) {
            let cw = avail_w * (max(0.2, app.col_weights[c]) / col_sum);
            let idx = r * (cols) + c;
            app.cells[idx].rect_x = cx;
            app.cells[idx].rect_y = cy;
            app.cells[idx].rect_w = cw;
            app.cells[idx].rect_h = rh;
            kt_render::pane_layout_compute(app.cells[idx].panes, cx, cy, cw, rh);
            cx += cw + gap;
        }
        cy += rh + gap;
    }
}

fn ws_init(app: WorkspaceApp&, ind_arena: kt_model::IndicatorArena&, live: bool = false) {
    app.theme_mode = kt_theme::ThemeMode.Dark;
    app.tokens = kt_theme::tokens_for_mode(kt_theme::ThemeMode.Dark);
    app.live_mode = live;
    app.stream_retry_ns = 0;
    app.scroll_retry_sec = 0.0;
    app.live_poll_accum = 0.0;
    app.replay = kt_replay::ReplayState { .. };
    app.active_cell = 0;
    app.grid_rows = 1;
    app.grid_cols = 1;
    app.raw_bars.clear();
    app.disp_bars.clear();
    app.cell_inds.clear();
    app.alerts.clear();
    app.ind_scroll = 0;
    app.flyout_scroll = 0;
    app.side_scroll = 0;
    if app.ind_catalog.len == 0 { kt_ind::indicator_catalog(app.ind_catalog); }
    if app.draw_catalog.len == 0 { kt_draw::drawing_catalog(app.draw_catalog); }
    kt_data::default_symbols(app.watchlist);

    // Initialize 4 rich default cells (matching Vela's iconic 4-chart gallery: BTC, BNB, ETH, HYPE.P)
    let def_syms: (const u8[:])[4] = ["BTCUSDT", "BNBUSDT", "ETHUSDT", "HYPEUSDT.P"];
    let def_tfs:  (const u8[:])[4] = ["1D", "22m", "22m", "22m"];
    for i in 0..16 {
        app.cells[i] = CellMeta { .. };
        app.cells[i].panes = kt_render::pane_layout_init();
        app.cells[i].viewport = kt_render::default_viewport();
        app.cells[i].show_volume = true;
    }
    for i in 0..4 {
        ws_load_cell_data(app, ind_arena, i as i32, def_syms[i], if live && i > 0 { "1h" } else { def_tfs[i] }, 280);
    }
    // Cell 0 default: Bollinger Bands + Elder Ray sub-pane (like Vela's official hero screenshot!)
    ws_add_indicator_to_cell(app, ind_arena, 0, "bb");
    ws_add_indicator_to_cell(app, ind_arena, 0, "elder_ray");
    // Cell 1 default: SuperTrend
    ws_add_indicator_to_cell(app, ind_arena, 1, "supertrend");
    // Cell 2 default: EMA 9 + EMA 21
    ws_add_indicator_to_cell(app, ind_arena, 2, "ema_cross");
    // Cell 3 default: VPVR enabled + BB
    app.cells[3].show_vpvr = true;
    app.cells[3].show_volume = false;
    ws_add_indicator_to_cell(app, ind_arena, 3, "bb");

    // Seed 1 sample price alert
    var al = kt_model::PriceAlert { id: 1, price: 82500.0, above: true, active: true, .. };
    kt_model::copy_str32(al.symbol, "BTCUSDT");
    kt_model::copy_str64(al.note, "Breakout above 82,500");
    app.alerts.push(al);
    app.next_alert_id = 2;

    // Sync watchlist last_price & change_pct with loaded cell bars so Watchlist & Statusline match 100%
    for ci in 0..4 {
        let dl = app.cells[ci].disp_len;
        if dl > 0 {
            let b = app.disp_bars[app.cells[ci].disp_start + dl - 1];
            let pct = if b.open > 1e-9 { ((b.close - b.open) / b.open) * 100.0 } else { 0.0 };
            for wi in 0..app.watchlist.len {
                if app.watchlist[wi].ticker[..] == app.cells[ci].symbol.ticker[..] {
                    app.watchlist[wi].last_price = b.close;
                    app.watchlist[wi].change_pct = pct;
                }
            }
        }
    }

    ws_layout_grid(app, 1440.0, 900.0);
    for i in 0..4 {
        let dw = app.cells[i].panes.panes[0].bounds.data_w;
        let r_margin: f32 = if app.cells[i].show_vpvr { 28.0 } else { 8.0 };
        kt_render::fit_bars(app.cells[i].viewport, app.cells[i].disp_len, dw, 120, r_margin);
    }
}

fn ws_set_layout(app: WorkspaceApp&, ind_arena: kt_model::IndicatorArena&, rows: i32, cols: i32, win_w: f32, win_h: f32) {
    let nr = clamp(rows, 1, 4);
    let nc = clamp(cols, 1, 4);
    app.grid_rows = nr;
    app.grid_cols = nc;
    for i in 0..4 { app.col_weights[i] = 1.0; app.row_weights[i] = 1.0; }
    let total = nr * nc;
    for i in 0..(total as i64) {
        if app.cells[i].bars_len == 0 {
            let sym_idx = i % app.watchlist.len;
            ws_load_cell_data(app, ind_arena, i as i32, app.watchlist[sym_idx].ticker[..], "1h", 240);
        }
    }
    if app.active_cell >= total { app.active_cell = 0; }
    ws_layout_grid(app, win_w, win_h);
}

// Serialize workspace state JSON for persistence
fn ws_serialize_json(app: const WorkspaceApp&, out: u8[>..]&) {
    out.clear();
    out.append("{\"theme\":\"");
    out.append(if app.tokens.dark { "dark" } else { "light" });
    out.append("\",\"locale\":\"");
    out.append(kt_i18n::locale_code(app.locale));
    out.append("\",\"grid\":[");
    format(out, app.grid_rows);
    out.push(',');
    format(out, app.grid_cols);
    out.append("],\"activeCell\":");
    format(out, app.active_cell);
    out.append(",\"cells\":[");
    let cnt = ws_cell_count(app) as i64;
    for i in 0..cnt {
        if i > 0 { out.push(','); }
        out.append("{\"symbol\":\"");
        out.append(app.cells[i].symbol.ticker[..]);
        out.append("\",\"tf\":\"");
        out.append(app.cells[i].timeframe[..]);
        out.append("\",\"vpvr\":");
        out.append(if app.cells[i].show_vpvr { "true" } else { "false" });
        out.push('}');
    }
    out.append("]}");
}

fn custom_tf_at(idx: i64) -> const u8[:] {
    if idx == 0 { return "3m"; }
    if idx == 1 { return "45m"; }
    if idx == 2 { return "2h"; }
    if idx == 3 { return "6h"; }
    "12h"
}

// Prepend strictly older historical bars onto `cell_idx` (infinite left scrollback) without shifting user view
fn ws_prepend_older_bars(app: WorkspaceApp&, ind_arena: kt_model::IndicatorArena&, cell_idx: i32, count: i64 = 120) -> i64 {
    let ci = clamp(cell_idx as i64, 0, 15);
    let old_len = app.cells[ci].bars_len;
    if old_len <= 0 || app.scrollback_busy { return 0; }
    if app.live_mode && app.cells[ci].source_label[..] != "BINANCE LIVE" { return 0; }
    app.scrollback_busy = true;
    defer { app.scrollback_busy = false; }

    let first_bar = app.raw_bars[app.cells[ci].bars_start];
    let step_ms = max(1000, app.cells[ci].interval_ms);
    var older: kt_model::OHLCV[>..] = [];
    if app.live_mode {
        var err: u8[>..] = [];
        if !kt_data::fetch_binance_bars_before(
            app.cells[ci].symbol.ticker[..], app.cells[ci].timeframe[..],
            first_bar.time, count, older, err
        ) { return 0; }
    } else {
        // Deterministic strictly-older fixture continuation anchored smoothly to `first_bar.open`
        let n = clamp(count, 10, 240);
        var rng = kt_data::seed_for_symbol(app.cells[ci].symbol.ticker[..], app.cells[ci].timeframe[..]) ^ (first_bar.time as! u64);
        var px = first_bar.open;
        var rev: kt_model::OHLCV[>..] = [];
        for k in 0..n {
            let t_ms = first_bar.time - ((k + 1) * step_ms);
            let r1 = (kt_data::next_rand(rng) - 0.5) * 0.012;
            let r2 = kt_data::next_rand(rng) * 0.006;
            let r3 = kt_data::next_rand(rng) * 0.006;
            let c_px = max(0.01, px);
            let o_px = max(0.01, c_px * (1.0 - r1));
            let hi = max(o_px, c_px) * (1.0 + r2);
            let lo = max(0.005, min(o_px, c_px) * (1.0 - r3));
            let vol = 400.0 + kt_data::next_rand(rng) * 1800.0;
            rev.push(kt_model::OHLCV { time: t_ms, open: o_px, high: hi, low: lo, close: c_px, volume: vol });
            px = o_px;
        }
        for k in 0..rev.len { older.push(rev[rev.len - 1 - k]); }
    }

    var store = kt_data::BarStore { .. };
    kt_data::bar_store_set(store, app.raw_bars[app.cells[ci].bars_start..(app.cells[ci].bars_start + old_len)]);
    let added = kt_data::bar_store_prepend(store, older[..]);
    if added > 0 {
        let dest = resize_bar_slot(app.raw_bars, app.cells, ci, store.bars.len, false);
        for i in 0..store.bars.len { app.raw_bars[dest + i] = store.bars[i]; }
        app.cells[ci].interval_ms = store.interval_ms;
        if app.replay.active && ci == app.active_cell {
            app.replay.total_bars = store.bars.len;
            app.replay.cut_bar_idx = clamp(app.replay.cut_bar_idx + added, 0, max(0, store.bars.len - 1));
        }
        ws_recompute_cell_indicators(app, ind_arena, cell_idx);
    }
    added
}

// Upsert one live WebSocket kline tick into the active cell while respecting Replay no-lookahead
fn ws_apply_live_kline(app: WorkspaceApp&, ind_arena: kt_model::IndicatorArena&, cell_idx: i32, bar: kt_model::OHLCV) -> bool {
    let ci = clamp(cell_idx as i64, 0, 15);
    if !kt_data::valid_candle(bar) { return false; }
    if app.live_mode && app.cells[ci].source_label[..] != "BINANCE LIVE" { return false; }
    let cur_len = app.cells[ci].bars_len;
    if cur_len <= 0 { return false; }
    let start = app.cells[ci].bars_start;
    let last_idx = start + cur_len - 1;
    let last_t = app.raw_bars[last_idx].time;
    if bar.time < last_t { return false; }
    if bar.time == last_t {
        app.raw_bars[last_idx] = bar;
    } else {
        let dest = resize_bar_slot(app.raw_bars, app.cells, ci, cur_len + 1, false);
        app.raw_bars[dest + cur_len] = bar;
        if app.replay.active && ci == app.active_cell {
            app.replay.total_bars = app.cells[ci].bars_len;
        }
    }
    // Always re-evaluate display bars & indicators (Replay slice strictly caps visible bars at cut_bar_idx!)
    ws_recompute_cell_indicators(app, ind_arena, cell_idx);
    true
}

fn ws_capture_persisted(app: const WorkspaceApp&, st: kt_store::PersistedState&) {
    st = kt_store::PersistedState { .. };
    st.dark_theme = app.tokens.dark;
    let lc = kt_i18n::locale_code(app.locale);
    st.locale_code.clear(); st.locale_code.append(lc[0..min(lc.len, 16)]);
    st.grid_rows = app.grid_rows;
    st.grid_cols = app.grid_cols;
    let ac = clamp(app.active_cell as i64, 0, 15);
    st.active_symbol.clear(); st.active_symbol.append(app.cells[ac].symbol.ticker[..]);
    st.active_timeframe.clear(); st.active_timeframe.append(app.cells[ac].timeframe[..]);
    st.price_style_ord = match app.cells[ac].price_style {
        Candles => 0, HollowCandles => 1, Bars => 2, Line => 3, LineMarkers => 4,
        StepLine => 5, Area => 6, Baseline => 7, Columns => 8, HeikinAshi => 9,
    };
    st.tz_idx = app.tz_idx;
    st.session_ord = match app.session { Regular => 0, Extended => 1, All => 2 };
    st.show_volume = app.cells[ac].show_volume;
    st.show_vpvr = app.cells[ac].show_vpvr;
    st.show_grid_v = app.cells[ac].show_grid_v;
    st.show_grid_h = app.cells[ac].show_grid_h;
    st.show_watermark = app.cells[ac].show_watermark;
    for i in 0..96 { st.fav_drawings[i] = app.fav_drawings[i]; }
    let acnt = min(app.alerts.len, 16);
    st.alert_count = acnt as i32;
    for i in 0..acnt {
        st.alerts[i] = app.alerts[i];
    }
}

fn ws_apply_persisted(app: WorkspaceApp&, ind_arena: kt_model::IndicatorArena&, st: const kt_store::PersistedState&) {
    app.theme_mode = if st.dark_theme { kt_theme::ThemeMode.Dark } else { kt_theme::ThemeMode.Light };
    app.tokens = kt_theme::tokens_for_mode(app.theme_mode);
    app.locale = kt_i18n::locale_from_code(st.locale_code[..]);
    app.tz_idx = clamp(st.tz_idx, 0, 5);
    app.session = if st.session_ord == 0 { kt_model::MarketSession.Regular }
                  else if st.session_ord == 1 { kt_model::MarketSession.Extended }
                  else { kt_model::MarketSession.All };
    for i in 0..96 { app.fav_drawings[i] = st.fav_drawings[i]; }

    if st.grid_rows != app.grid_rows || st.grid_cols != app.grid_cols {
        ws_set_layout(app, ind_arena, st.grid_rows, st.grid_cols, 1440.0, 900.0);
    }
    if st.active_symbol.len > 0 && st.active_timeframe.len > 0 {
        ws_load_cell_data(app, ind_arena, 0, st.active_symbol[..], st.active_timeframe[..], 260);
    }
    app.cells[0].price_style = if st.price_style_ord == 1 { kt_model::PriceStyle.HollowCandles }
                               else if st.price_style_ord == 2 { kt_model::PriceStyle.Bars }
                               else if st.price_style_ord == 3 { kt_model::PriceStyle.Line }
                               else if st.price_style_ord == 4 { kt_model::PriceStyle.LineMarkers }
                               else if st.price_style_ord == 5 { kt_model::PriceStyle.StepLine }
                               else if st.price_style_ord == 6 { kt_model::PriceStyle.Area }
                               else if st.price_style_ord == 7 { kt_model::PriceStyle.Baseline }
                               else if st.price_style_ord == 8 { kt_model::PriceStyle.Columns }
                               else if st.price_style_ord == 9 { kt_model::PriceStyle.HeikinAshi }
                               else { kt_model::PriceStyle.Candles };
    app.cells[0].show_volume = st.show_volume;
    app.cells[0].show_vpvr = st.show_vpvr;
    app.cells[0].show_grid_v = st.show_grid_v;
    app.cells[0].show_grid_h = st.show_grid_h;
    app.cells[0].show_watermark = st.show_watermark;
    ws_recompute_cell_indicators(app, ind_arena, 0);

    app.alerts.clear();
    let acnt = clamp(st.alert_count, 0, 16);
    for i in 0..acnt {
        var al = st.alerts[i];
        al.id = app.next_alert_id;
        app.next_alert_id += 1;
        app.alerts.push(al);
    }
}

fn ws_save_workspace(app: WorkspaceApp&, drawings: const kt_draw::DrawingStore&) -> bool {
    if !app.persist_enabled || app.persist_path.len == 0 { return false; }
    var st = kt_store::PersistedState { .. };
    ws_capture_persisted(app, st);
    let ok = kt_store::save_workspace_atomic(app.persist_path[..], st, drawings);
    if ok { app.persist_dirty = false; }
    ok
}

fn ws_load_workspace(app: WorkspaceApp&, ind_arena: kt_model::IndicatorArena&, drawings: kt_draw::DrawingStore&) -> bool {
    if !app.persist_enabled || app.persist_path.len == 0 { return false; }
    var st = kt_store::PersistedState { .. };
    if !kt_store::load_workspace_file(app.persist_path[..], st, drawings) {
        // Never replace a corrupt or newer workspace with defaults during auto-save on exit.
        if file_exists(app.persist_path[..]) {
            app.persist_enabled = false;
            ws_toast(app, "Workspace unreadable. Auto-save disabled.");
        }
        return false;
    }
    ws_apply_persisted(app, ind_arena, st);
    app.persist_dirty = false;
    true
}
