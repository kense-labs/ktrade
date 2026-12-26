// KTrade — 100% Pure-K KGPUI + Metal/Vulkan/D3D12 Financial Charting Platform
// Pixel-accurate replica of LuxAlgo/Vela (https://github.com/LuxAlgo/Vela).

import std;
import os;
import time;
import gfx;
import ui;
import kgpui;
import kgpui.desktop;
import ktrade_core;
import ktrade_data;
import ktrade_render;
import src.ui.workspace_state;
import src.ui.chrome_bars;
import src.ui.overlays;
import src.ui.app_controller;

fn setup_showcase_scene(
    app: kt_ui::WorkspaceApp&,
    ind_arena: kt_model::IndicatorArena&,
    drawings: kt_draw::DrawingStore&,
    heatmap: kt_heatmap::HeatmapSurface&,
    idx: i64,
    win_w: f32,
    win_h: f32,
) -> const u8[:] {
    kt_ui::ws_init(app, ind_arena, false);
    drawings.items.clear();
    drawings.selected_id = 0;
    app.replay.active = false;
    heatmap.enabled = false;
    app.side_panel = kt_ui::SidePanelTab.None;
    app.overlay = kt_ui::OverlayKind.None;

    let n = app.cells[0].disp_len;

    if idx == 0 {
        kt_ui::ws_set_layout(app, ind_arena, 1, 1, win_w, win_h);
        app.cells[0].ch_active = true;
        app.cells[0].ch_x = 920.0;
        app.cells[0].ch_y = 320.0;
        app.cells[0].ch_bar_idx = max(0, n - 24);
        return "01_default_dark.png";
    }
    if idx == 1 {
        kt_ui::ws_set_layout(app, ind_arena, 1, 1, win_w, win_h);
        app.theme_mode = kt_theme::ThemeMode.Light;
        app.tokens = kt_theme::tokens_for_mode(kt_theme::ThemeMode.Light);
        return "02_default_light.png";
    }
    if idx == 2 {
        kt_ui::ws_set_layout(app, ind_arena, 2, 2, win_w, win_h);
        app.cells[0].price_style = kt_model::PriceStyle.HollowCandles;
        app.cells[1].price_style = kt_model::PriceStyle.HeikinAshi;
        app.cells[2].price_style = kt_model::PriceStyle.Area;
        app.cells[3].price_style = kt_model::PriceStyle.Baseline;
        for c in 0..4 { kt_ui::ws_recompute_cell_indicators(app, ind_arena, c as i32); }
        return "03_price_styles.png";
    }
    if idx == 3 {
        kt_ui::ws_set_layout(app, ind_arena, 1, 1, win_w, win_h);
        app.cells[0].show_vpvr = true;
        kt_ui::ws_add_indicator_to_cell(app, ind_arena, 0, "ichimoku");
        kt_ui::ws_add_indicator_to_cell(app, ind_arena, 0, "rsi");
        kt_ui::ws_add_indicator_to_cell(app, ind_arena, 0, "macd");
        kt_render::fit_bars(app.cells[0].viewport, app.cells[0].disp_len, app.cells[0].panes.panes[0].bounds.data_w, 110, 26.0);
        return "04_indicators_vpvr.png";
    }
    if idx == 4 {
        kt_ui::ws_set_layout(app, ind_arena, 1, 1, win_w, win_h);
        let dsl = app.disp_bars[app.cells[0].disp_start..(app.cells[0].disp_start + n)];
        if n > 104 {
            // Left: Bullish Order Block (cleanly separated from Fib & Position)
            var ob = kt_draw::Drawing { anchor_count: 2, color: kt_theme::col_bullish(), visible: true, .. };
            kt_model::copy_str32(ob.kind_id, "orderblock");
            kt_model::copy_str64(ob.text, "Bullish OB");
            ob.anchors[0] = kt_draw::DrawingAnchor { time_ms: dsl[n - 102].time, price: dsl[n - 102].low * 0.994 };
            ob.anchors[1] = kt_draw::DrawingAnchor { time_ms: dsl[n - 74].time, price: dsl[n - 102].high * 1.008 };
            let _ = kt_draw::store_add(drawings, ob);

            // Middle: Fibonacci Retracement spanning full local swing low -> swing high
            var sw_lo = dsl[n - 68].low;
            var sw_hi = dsl[n - 68].high;
            for k in (n - 68)..(n - 28) {
                if dsl[k].low < sw_lo { sw_lo = dsl[k].low; }
                if dsl[k].high > sw_hi { sw_hi = dsl[k].high; }
            }
            var fib = kt_draw::Drawing { anchor_count: 2, color: kt_theme::col_info(), visible: true, .. };
            kt_model::copy_str32(fib.kind_id, "fibretracement");
            fib.anchors[0] = kt_draw::DrawingAnchor { time_ms: dsl[n - 68].time, price: sw_lo * 0.992 };
            fib.anchors[1] = kt_draw::DrawingAnchor { time_ms: dsl[n - 28].time, price: sw_hi * 1.008 };
            let _ = kt_draw::store_add(drawings, fib);

            // Right: Long Position (ample headroom inside canvas)
            var pos = kt_draw::Drawing { anchor_count: 3, color: kt_theme::col_bullish(), visible: true, .. };
            kt_model::copy_str32(pos.kind_id, "position");
            let ep = dsl[n - 22].close;
            pos.anchors[0] = kt_draw::DrawingAnchor { time_ms: dsl[n - 22].time, price: ep };
            pos.anchors[1] = kt_draw::DrawingAnchor { time_ms: dsl[n - 3].time,  price: ep * 1.042 };
            pos.anchors[2] = kt_draw::DrawingAnchor { time_ms: dsl[n - 3].time,  price: ep * 0.972 };
            let pid = kt_draw::store_add(drawings, pos);
            kt_draw::store_select(drawings, pid);
        }
        return "05_drawings_showcase.png";
    }
    if idx == 5 {
        kt_ui::ws_set_layout(app, ind_arena, 2, 2, win_w, win_h);
        app.active_cell = 1;
        let b1 = app.disp_bars[app.cells[1].disp_start..(app.cells[1].disp_start + app.cells[1].disp_len)];
        if b1.len > 64 {
            var sw_lo = b1[b1.len - 62].low;
            var sw_hi = b1[b1.len - 62].high;
            for k in (b1.len - 62)..(b1.len - 3) {
                if b1[k].low < sw_lo { sw_lo = b1[k].low; }
                if b1[k].high > sw_hi { sw_hi = b1[k].high; }
            }
            var fib = kt_draw::Drawing { anchor_count: 2, color: kt_theme::col_info(), visible: true, .. };
            kt_model::copy_str32(fib.kind_id, "fibretracement");
            fib.anchors[0] = kt_draw::DrawingAnchor { time_ms: b1[b1.len - 62].time, price: sw_lo * 0.998 };
            fib.anchors[1] = kt_draw::DrawingAnchor { time_ms: b1[b1.len - 3].time,  price: sw_hi * 0.990 };
            let _ = kt_draw::store_add(drawings, fib);
        }
        return "06_workspace_2x2.png";
    }
    if idx == 6 {
        kt_ui::ws_set_layout(app, ind_arena, 1, 1, win_w, win_h);
        kt_replay::replay_enter(app.replay, app.cells[0].bars_len, 185);
        kt_ui::ws_recompute_cell_indicators(app, ind_arena, 0);
        kt_render::fit_bars(app.cells[0].viewport, app.cells[0].disp_len, app.cells[0].panes.panes[0].bounds.data_w, 120, 10.0);
        return "07_replay_mode.png";
    }
    if idx == 7 {
        kt_ui::ws_set_layout(app, ind_arena, 1, 1, win_w, win_h);
        heatmap.enabled = true;
        heatmap.ramp = kt_heatmap::HeatmapRamp.Vela;
        return "08_heatmap_overlay.png";
    }
    if idx == 8 {
        kt_ui::ws_set_layout(app, ind_arena, 1, 1, win_w, win_h);
        app.side_panel = kt_ui::SidePanelTab.DataWindow;
        app.cells[0].ch_active = true;
        app.cells[0].ch_x = 760.0;
        app.cells[0].ch_y = 300.0;
        app.cells[0].ch_bar_idx = max(0, n - 18);
        return "09_side_panels.png";
    }
    if idx == 9 {
        kt_ui::ws_set_layout(app, ind_arena, 1, 1, win_w, win_h);
        app.overlay = kt_ui::OverlayKind.IndicatorPicker;
        app.ind_cat_idx = 0;
        return "10_indicator_picker.png";
    }
    if idx == 10 {
        kt_ui::ws_set_layout(app, ind_arena, 1, 1, win_w, win_h);
        app.overlay = kt_ui::OverlayKind.SettingsDialog;
        return "11_settings_dialog.png";
    }
    kt_ui::ws_set_layout(app, ind_arena, 1, 1, win_w, win_h);
    app.side_panel = kt_ui::SidePanelTab.Watchlist;
    app.overlay = kt_ui::OverlayKind.LayoutPicker;
    "12_layout_and_watchlist.png"
}

fn run_dump_matrix(out_dir: const u8[:], w: i64, h: i64) {
    guard gfx::open_headless(w, h) else {
        write_stdout("ktrade: failed to open headless GPU device\n");
        exit(1);
    }
    defer gfx::close();

    var gpu = kt_gpu::KtGpuRenderer { .. };
    guard kt_gpu::gpu_init(gpu, 1.0) else {
        write_stdout("ktrade: failed to init GPU renderer\n");
        exit(1);
    }
    defer kt_gpu::gpu_destroy(gpu);

    var app = kt_ui::WorkspaceApp { .. };
    var ind_arena = kt_model::IndicatorArena { .. };
    var drawings = kt_draw::DrawingStore { .. };
    var heatmap = kt_heatmap::HeatmapSurface { .. };
    var canvas = kt_gpu::KtCanvas { .. };

    for idx in 0..12 {
        let fname = setup_showcase_scene(app, ind_arena, drawings, heatmap, idx, w, h);
        guard gfx::frame() else { exit(1); }
        kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, w, h, 1.0);
        kt_gpu::gpu_render(gpu, canvas);
        gfx::flush();

        var full_p: u8[>..] = [];
        full_p.append(out_dir);
        full_p.push('/');
        full_p.append(fname);
        let ok = gfx::save_png(gfx::screen(), full_p[..]);
        if !ok { write_stdout("ktrade: PNG export failed\n"); exit(1); }
        write_stdout(str("rendered ", full_p[..], " (", canvas.tri_verts.len, " verts, ", canvas.ops.len, " ops)\n"));
    }
}

fn run_bench() {
    let w: i64 = 1440;
    let h: i64 = 900;
    guard gfx::open_headless(w, h) else { exit(1); }
    defer gfx::close();
    var gpu = kt_gpu::KtGpuRenderer { .. };
    guard kt_gpu::gpu_init(gpu, 1.0) else { exit(1); }
    defer kt_gpu::gpu_destroy(gpu);

    var app = kt_ui::WorkspaceApp { .. };
    var ind_arena = kt_model::IndicatorArena { .. };
    var drawings = kt_draw::DrawingStore { .. };
    var heatmap = kt_heatmap::HeatmapSurface { .. };
    var canvas = kt_gpu::KtCanvas { .. };

    // Benchmark 1: Full VelaWorkspace + 10,000 bars (500 visible + BB + Elder Ray + VPVR)
    kt_ui::ws_init(app, ind_arena, false);
    kt_ui::ws_load_cell_data(app, ind_arena, 0, "BTCUSDT", "1h", 10000);
    app.cells[0].show_vpvr = true;
    kt_ui::ws_set_layout(app, ind_arena, 1, 1, w, h);
    kt_render::fit_bars(app.cells[0].viewport, app.cells[0].disp_len, app.cells[0].panes.panes[0].bounds.data_w, 500, 8.0);
    guard gfx::frame() else { exit(1); }
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, w, h, 1.0);
    kt_gpu::gpu_render(gpu, canvas);
    gfx::flush();

    let frames: i64 = 60;
    let t0 = time::monotonic_ns();
    for _ in 0..frames {
        guard gfx::frame() else { exit(1); }
        kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, w, h, 1.0);
        kt_gpu::gpu_render(gpu, canvas);
    }
    gfx::flush();
    let avg1 = (((time::monotonic_ns() - t0) as f64) / 1000000.0) / frames;
    write_stdout(str("[BENCH 1] 1x1 + 10,000 bars (500 vis + BB + ElderRay + VPVR): avg ", avg1, " ms/frame (", canvas.tri_verts.len, " verts, ", canvas.ops.len, " ops)\n"));

    // Benchmark 2: Extreme Zoom-Out LOD Stress (ALL 10,000 bars visible simultaneously!)
    kt_render::fit_bars(app.cells[0].viewport, app.cells[0].disp_len, app.cells[0].panes.panes[0].bounds.data_w, 10000, 2.0);
    let t1 = time::monotonic_ns();
    for _ in 0..frames {
        guard gfx::frame() else { exit(1); }
        kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, w, h, 1.0);
        kt_gpu::gpu_render(gpu, canvas);
    }
    gfx::flush();
    let avg2 = (((time::monotonic_ns() - t1) as f64) / 1000000.0) / frames;
    write_stdout(str("[BENCH 2] 1x1 + ALL 10,000 bars visible (3-tier Candle/Vol/Line LOD): avg ", avg2, " ms/frame (", canvas.tri_verts.len, " verts, ", canvas.ops.len, " ops)\n"));

    // Benchmark 3: 4x4 (16-Cell) Multi-Chart Workspace Stress
    kt_ui::ws_init(app, ind_arena, false);
    kt_ui::ws_set_layout(app, ind_arena, 4, 4, w, h);
    let t2 = time::monotonic_ns();
    for _ in 0..frames {
        guard gfx::frame() else { exit(1); }
        kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, w, h, 1.0);
        kt_gpu::gpu_render(gpu, canvas);
    }
    gfx::flush();
    let avg3 = (((time::monotonic_ns() - t2) as f64) / 1000000.0) / frames;
    write_stdout(str("[BENCH 3] 4x4 (16-Cell) Multi-Chart Workspace: avg ", avg3, " ms/frame (", canvas.tri_verts.len, " verts, ", canvas.ops.len, " ops)\n"));
}

fn run_interactive_desktop(live: bool, light: bool, start_sym: const u8[:], start_loc: kt_i18n::Locale, cfg_override: const u8[:]) {
    guard gfx::open("KTrade", 1440, 900, gfx::WINDOW_RESIZABLE) else {
        write_stdout("ktrade: failed to open desktop window\n");
        exit(1);
    }
    defer gfx::close();
    gfx::text_input(true);

    let scale = max(1.0, gfx::display_scale());
    var gpu = kt_gpu::KtGpuRenderer { .. };
    guard kt_gpu::gpu_init(gpu, scale) else {
        write_stdout("ktrade: failed to init GPU renderer\n");
        exit(1);
    }
    defer kt_gpu::gpu_destroy(gpu);

    var app = kt_ui::WorkspaceApp { .. };
    var ind_arena = kt_model::IndicatorArena { .. };
    var drawings = kt_draw::DrawingStore { .. };
    var heatmap = kt_heatmap::HeatmapSurface { .. };
    var ws_stream = kt_data::WsKlineStream { .. };
    var of_stream = kt_data::WsOrderflowStream { .. };
    var live_ob = kt_orderflow::OrderBookL2 { .. };
    var depth_ring = kt_heatmap::DepthHistoryRing { .. };
    var live_trades: kt_model::AggTrade[>..] = [];
    var fp_store = kt_orderflow::FootprintStore { .. };
    var of_sym: u8[..32] = "";
    app.locale = start_loc;
    kt_ui::ws_init(app, ind_arena, live);
    // Enable atomic local workspace persistence (`~/.config/ktrade/workspace.json` or `--config`)
    var cfg_p: u8[>..] = [];
    if cfg_override.len > 0 {
        cfg_p.append(cfg_override);
    } else {
        let _ = kt_store::default_config_path(cfg_p);
    }
    if cfg_p.len > 256 { write_stdout("ktrade: configuration path exceeds 256 bytes\n"); exit(2); }
    if cfg_p.len > 0 {
        app.persist_path.clear();
        app.persist_path.append(cfg_p[..]);
        app.persist_enabled = true;
        let _ = kt_ui::ws_load_workspace(app, ind_arena, drawings);
    }
    var jrn_p: u8[>..] = [];
    if kt_store::default_journal_path(jrn_p) && jrn_p.len <= 256 {
        app.journal_path.clear();
        app.journal_path.append(jrn_p[..]);
        let _ = kt_ui::ws_paper_load_file(app);
    }
    if light {
        app.theme_mode = kt_theme::ThemeMode.Light;
        app.tokens = kt_theme::tokens_for_mode(kt_theme::ThemeMode.Light);
    }
    if start_sym.len > 0 {
        kt_ui::ws_load_cell_data(app, ind_arena, 0, start_sym, "1h", 260);
    }
    defer {
        kt_data::ws_stream_close(ws_stream);
        kt_data::ws_orderflow_close(of_stream);
        let _ = kt_ui::ws_save_workspace(app, drawings);
    }
    var canvas = kt_gpu::KtCanvas { .. };
    var last_ns = time::monotonic_ns();

    while gfx::frame() {
        if app.quit_requested { break; }
        let now_ns = time::monotonic_ns();
        let dt_sec = clamp((((now_ns - last_ns)) / 1000000000.0) as f32, 0.001, 0.05);
        last_ns = now_ns;
        app.now_epoch_ms = time::wall_ns() / 1000000;

        let sc = gfx::screen_size();
        let pd = max(1.0, gfx::pixel_density());
        let lw = (sc.x) / pd;
        let lh = (sc.y) / pd;

        let evs = gfx::events();
        for ev in evs {
            if ev.kind == gfx::EVENT_MOUSE_MOTION {
                kt_ui::ws_on_mouse_move(app, drawings, ev.x / pd, ev.y / pd, lw, lh);
            } else if ev.kind == gfx::EVENT_MOUSE_BUTTON {
                if ev.down {
                    let mx_l = ev.x / pd;
                    let my_l = ev.y / pd;
                    let no_ov = match app.overlay { None => true, _ => false };
                    let ac_d = clamp(app.active_cell as i64, 0, 15);
                    var dom_placed = false;
                    if ev.button == 1 && no_ov && app.show_dom && live_ob.synced {
                        let dpx, is_bid, dhit = kt_render::dom_hit_price_at_y(
                            app.cells[ac_d].panes.panes[0].bounds,
                            app.cells[ac_d].panes.panes[0].scale,
                            live_ob, mx_l, my_l,
                        );
                        if dhit {
                            let oid = kt_ui::ws_paper_submit_limit_at(app, is_bid, dpx);
                            kt_ui::ws_toast(app, if oid > 0 { "DOM Limit Order Placed" } else { "DOM Order Rejected" });
                            dom_placed = true;
                        }
                    }
                    if !dom_placed {
                        kt_ui::ws_on_mouse_down(app, ind_arena, drawings, heatmap, mx_l, my_l, ev.button, ev.clicks, lw, lh);
                    }
                } else {
                    kt_ui::ws_on_mouse_up(app);
                }
            } else if ev.kind == gfx::EVENT_MOUSE_WHEEL {
                let sh = (ev.mods & gfx::MOD_SHIFT) != 0;
                kt_ui::ws_on_wheel(app, ev.x, ev.y, sh);
            } else if ev.kind == gfx::EVENT_TEXT {
                kt_ui::ws_on_text_input(app, ev.codepoint);
            } else if ev.kind == gfx::EVENT_KEY && ev.down {
                let name = gfx::key_name(ev.scancode);
                let cm = ((ev.mods & gfx::MOD_CTRL) != 0) || ((ev.mods & gfx::MOD_GUI) != 0);
                let al = (ev.mods & gfx::MOD_ALT) != 0;
                let sh = (ev.mods & gfx::MOD_SHIFT) != 0;
                kt_ui::ws_on_key_down_full(app, ind_arena, drawings, name, cm, al, sh, lw, lh);
            }
        }

        if kt_ui::ws_pump_live_stream(app, ind_arena, ws_stream) {
            kt_ui::ws_paper_step_active_bar(app);
        }
        if live && (heatmap.enabled || app.show_dom) {
            let ac = clamp(app.active_cell as i64, 0, 15);
            let sym = app.cells[ac].symbol.ticker[..];
            if of_sym[..] != sym {
                kt_data::ws_orderflow_close(of_stream);
                kt_orderflow::ob_clear(live_ob);
                kt_heatmap::depth_ring_clear(depth_ring);
                live_trades.clear();
                var ob_src: u8[>..] = [];
                var ob_err: u8[>..] = [];
                if kt_data::fetch_live_orderbook(sym, live_ob, ob_src, ob_err) {
                    kt_heatmap::depth_ring_record(depth_ring, live_ob);
                    let _ = kt_data::ws_orderflow_connect(of_stream, sym);
                }
                of_sym.clear();
                of_sym.append(sym[0..min(sym.len, 32)]);
            }
            if of_stream.connected {
                let of_rc = kt_data::ws_orderflow_poll(of_stream, live_ob, live_trades);
                if of_rc == 1 {
                    kt_heatmap::depth_ring_record(depth_ring, live_ob);
                } else if of_rc < 0 {
                    // Fail closed on sequence gap: resync clean L2 snapshot
                    var ob_src: u8[>..] = [];
                    var ob_err: u8[>..] = [];
                    if kt_data::fetch_live_orderbook(sym, live_ob, ob_src, ob_err) {
                        kt_heatmap::depth_ring_record(depth_ring, live_ob);
                    }
                }
            }
            if heatmap.enabled && depth_ring.count > 0 {
                let c_meta = app.cells[ac];
                let dsl = app.disp_bars[c_meta.disp_start..(c_meta.disp_start + c_meta.disp_len)];
                let main_b = c_meta.panes.panes[0].bounds;
                if dsl.len > 0 {
                    let i0, i1 = kt_render::visible_bar_range(c_meta.viewport, dsl.len, main_b.data_w);
                    let sc0 = c_meta.panes.panes[0].scale;
                    kt_heatmap::rebuild_heatmap_from_l2(heatmap, depth_ring, dsl, i0, i1, sc0.min_v, sc0.max_v);
                }
            }
        }
        let _ = kt_ui::ws_step_frame(app, ind_arena, dt_sec);
        if app.persist_dirty && app.drag_mode == 0 {
            let _ = kt_ui::ws_save_workspace(app, drawings);
        }
        kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, lw, lh, pd);
        let ac_ov = clamp(app.active_cell as i64, 0, 15);
        if app.show_dom {
            if !live_ob.synced && !app.live_mode && app.cells[ac_ov].disp_len > 0 {
                let ref_b = app.disp_bars[app.cells[ac_ov].disp_start + app.cells[ac_ov].disp_len - 1];
                let step_p = max(0.01, ref_b.close * 0.0005);
                var sbids: kt_orderflow::OrderBookLevel[>..] = [];
                var sasks: kt_orderflow::OrderBookLevel[>..] = [];
                for lv in 1..12 {
                    sbids.push(kt_orderflow::OrderBookLevel { price: ref_b.close - step_p * lv, qty: 8.0 + ((lv * 7) % 19), orders: lv as i32 });
                    sasks.push(kt_orderflow::OrderBookLevel { price: ref_b.close + step_p * lv, qty: 7.0 + ((lv * 11) % 21), orders: lv as i32 });
                }
                let _ = kt_orderflow::ob_apply_snapshot(live_ob, app.cells[ac_ov].symbol.ticker[..], 1, ref_b.time, sbids[..], sasks[..]);
            }
            if live_ob.synced {
                kt_render::paint_dom_ladder(canvas, app.tokens, app.cells[ac_ov].panes.panes[0].bounds, app.cells[ac_ov].panes.panes[0].scale, live_ob);
            }
        }
        if app.show_footprint && app.cells[ac_ov].disp_len > 0 {
            let c_m = app.cells[ac_ov];
            let dsl = app.disp_bars[c_m.disp_start..(c_m.disp_start + c_m.disp_len)];
            let main_b = c_m.panes.panes[0].bounds;
            let i0, i1 = kt_render::visible_bar_range(c_m.viewport, dsl.len, main_b.data_w);
            if fp_store.bars.len == 0 {
                var ftrades: kt_model::AggTrade[>..] = [];
                let f_start = max(0, dsl.len - 40);
                for bi in f_start..dsl.len {
                    let b = dsl[bi];
                    let buy_q = if b.taker_buy_vol > 0.0 { b.taker_buy_vol } else { b.volume * 0.52 };
                    let sell_q = max(0.0, b.volume - buy_q);
                    ftrades.push(kt_model::AggTrade { time_ms: b.time + 1000, price: b.low + (b.high - b.low) * 0.25, qty: sell_q * 0.5, is_buyer_maker: true, trade_id: bi * 4 + 1 });
                    ftrades.push(kt_model::AggTrade { time_ms: b.time + 2000, price: b.low + (b.high - b.low) * 0.50, qty: sell_q * 0.5, is_buyer_maker: true, trade_id: bi * 4 + 2 });
                    ftrades.push(kt_model::AggTrade { time_ms: b.time + 3000, price: b.low + (b.high - b.low) * 0.50, qty: buy_q * 0.5, is_buyer_maker: false, trade_id: bi * 4 + 3 });
                    ftrades.push(kt_model::AggTrade { time_ms: b.time + 4000, price: b.low + (b.high - b.low) * 0.75, qty: buy_q * 0.5, is_buyer_maker: false, trade_id: bi * 4 + 4 });
                }
                kt_orderflow::build_footprints_from_trades(dsl, max(60000, c_m.interval_ms), ftrades[..], 0.0, 2.5, fp_store);
            }
            kt_render::paint_footprint_cells(canvas, app.tokens, c_m.viewport, main_b, c_m.panes.panes[0].scale, dsl.len, fp_store, i0, i1);
        }
        kt_gpu::gpu_render(gpu, canvas);

        if app.screenshot_req {
            app.screenshot_req = false;
            gfx::flush();
            let _ = gfx::save_png(gfx::screen(), "build/ktrade_capture.png");
        }
    }
}

fn viewport_dimension(arg: const u8[:], lower: i64, upper: i64) -> i64 {
    if arg.len == 0 || arg.len > 4 { return 0; }
    var n: i64 = 0;
    for c in arg {
        if c < '0' || c > '9' { return 0; }
        n = n * 10 + (c - '0');
    }
    if n < lower || n > upper { return 0; }
    n
}

fn main() {
    let argv = args();
    var smoke = false;
    var bench = false;
    var live = false;
    var light = false;
    var width: i64 = 1440;
    var height: i64 = 900;
    var viewport_set = false;
    var shot_preset: i64 = 0;
    var out_png: u8[..256] = [];
    var dump_dir: u8[..256] = [];
    var start_sym: u8[..32] = [];
    var cfg_path: u8[..256] = [];
    var start_loc = kt_i18n::Locale.En;
    var extra_overlay: i64 = 0; // 1=lang_menu, 2=drawing_flyout_text, 3=price_style_menu, 4=context_menu

    var i: i64 = 1;
    while i < argv.len {
        let a = argv[i];
        if a == "--smoke" { smoke = true; i += 1; }
        else if a == "--bench" { bench = true; i += 1; }
        else if a == "--light" { light = true; i += 1; }
        else if a == "--viewport" && i + 2 < argv.len {
            width = viewport_dimension(argv[i + 1], 1024, 3840);
            height = viewport_dimension(argv[i + 2], 720, 2160);
            if width == 0 || height == 0 {
                write_stdout("ktrade: expected --viewport WIDTH HEIGHT from 1024x720 to 3840x2160\n");
                exit(2);
            }
            viewport_set = true;
            i += 3;
        } else if a == "--lang" && i + 1 < argv.len {
            start_loc = kt_i18n::locale_from_code(argv[i + 1]);
            i += 2;
        } else if a == "--live" {
            live = true;
            if i + 1 < argv.len && (argv[i + 1].len == 0 || argv[i + 1][0] != '-') {
                if !kt_data::valid_instrument(argv[i + 1]) { write_stdout("ktrade: invalid live symbol\n"); exit(2); }
                start_sym.clear(); start_sym.append(argv[i + 1]);
                i += 2;
            } else { i += 1; }
        } else if a == "--config" && i + 1 < argv.len {
            if argv[i + 1].len == 0 || argv[i + 1].len > 256 { write_stdout("ktrade: invalid config path\n"); exit(2); }
            cfg_path.clear(); cfg_path.append(argv[i + 1]);
            i += 2;
        } else if a == "--demo" { live = false; i += 1; }
        else if a == "--screenshot" && i + 2 < argv.len {
            if out_png.len > 0 || argv[i + 2].len == 0 || argv[i + 2].len > 256 {
                write_stdout("ktrade: expected one screenshot path, at most 256 bytes\n");
                exit(2);
            }
            if argv[i + 1] == "default_dark" { shot_preset = 0; }
            else if argv[i + 1] == "default_light" { shot_preset = 1; }
            else if argv[i + 1] == "workspace_2x2" { shot_preset = 5; }
            else if argv[i + 1] == "drawings" { shot_preset = 4; }
            else if argv[i + 1] == "indicators" { shot_preset = 9; }
            else if argv[i + 1] == "settings" { shot_preset = 10; }
            else if argv[i + 1] == "settings_symbol" { shot_preset = 10; extra_overlay = 5; }
            else if argv[i + 1] == "timeframe_menu" { shot_preset = 0; extra_overlay = 6; }
            else if argv[i + 1] == "shortcuts_modal" { shot_preset = 0; extra_overlay = 7; }
            else if argv[i + 1] == "lang_menu" { shot_preset = 0; extra_overlay = 1; }
            else if argv[i + 1] == "drawing_flyout" { shot_preset = 0; extra_overlay = 2; }
            else if argv[i + 1] == "price_styles_menu" { shot_preset = 0; extra_overlay = 3; }
            else if argv[i + 1] == "context_menu" { shot_preset = 0; extra_overlay = 4; }
            else if argv[i + 1] == "ind_settings" { shot_preset = 0; extra_overlay = 8; }
            else if argv[i + 1] == "draw_text_edit" { shot_preset = 4; extra_overlay = 9; }
            else { write_stdout("ktrade: unknown screenshot preset\n"); exit(2); }
            out_png.clear(); out_png.append(argv[i + 2]);
            i += 3;
        } else if a == "--dump-matrix" && i + 1 < argv.len {
            if argv[i + 1].len == 0 || argv[i + 1].len > 256 { write_stdout("ktrade: invalid output directory\n"); exit(2); }
            dump_dir.clear(); dump_dir.append(argv[i + 1]);
            i += 2;
        } else { write_stdout("ktrade: unknown option or missing argument\n"); exit(2); }
    }

    let single_frame = smoke || out_png.len > 0;
    if (viewport_set && !single_frame && dump_dir.len == 0) ||
       (bench && (live || single_frame || dump_dir.len > 0)) ||
       (dump_dir.len > 0 && (live || single_frame)) ||
       (live && single_frame && (shot_preset > 1 || extra_overlay != 0)) {
        write_stdout("ktrade: incompatible rendering options\n");
        exit(2);
    }
    if bench {
        run_bench();
        return;
    }
    if dump_dir.len > 0 {
        run_dump_matrix(dump_dir[..], width, height);
        return;
    }
    if single_frame {
        guard gfx::open_headless(width, height) else { exit(1); }
        defer gfx::close();
        var gpu = kt_gpu::KtGpuRenderer { .. };
        guard kt_gpu::gpu_init(gpu, 1.0) else { exit(1); }
        defer kt_gpu::gpu_destroy(gpu);

        var app = kt_ui::WorkspaceApp { .. };
        var ind_arena = kt_model::IndicatorArena { .. };
        var drawings = kt_draw::DrawingStore { .. };
        var heatmap = kt_heatmap::HeatmapSurface { .. };
        app.locale = start_loc;
        let _ = setup_showcase_scene(app, ind_arena, drawings, heatmap, shot_preset, width, height);
        if light {
            app.theme_mode = kt_theme::ThemeMode.Light;
            app.tokens = kt_theme::tokens_for_mode(app.theme_mode);
        }
        if live {
            app.live_mode = true;
            let symbol = if start_sym.len > 0 { start_sym[..] } else { "BTCUSDT" };
            kt_ui::ws_load_cell_data(app, ind_arena, 0, symbol, "1h", 260);
            let cell = app.cells[0];
            if cell.bars_len == 0 || cell.source_label[..] == "UNAVAILABLE" {
                write_stdout("ktrade: live candles unavailable\n");
                exit(1);
            }
            app.cells[0].ch_active = false;
            write_stdout(str("live ", symbol, " ", cell.source_label[..], " ", cell.bars_len, " bars\n"));
        }
        if extra_overlay == 1 { app.overlay = kt_ui::OverlayKind.LanguageMenu; }
        else if extra_overlay == 2 {
            app.overlay = kt_ui::OverlayKind.DrawingFlyout;
            app.flyout_group = 4; // Annotations (TEXT / ARROWS / MARKS)
            app.flyout_y = 240.0;
            app.fav_drawings[67] = true; // Star Callout
            kt_model::copy_str32(drawings.armed_tool, "callout");
        } else if extra_overlay == 3 {
            app.overlay = kt_ui::OverlayKind.PriceStyleMenu;
        } else if extra_overlay == 4 {
            app.overlay = kt_ui::OverlayKind.ContextMenu;
            app.ctx_menu_x = 560.0;
            app.ctx_menu_y = 260.0;
        } else if extra_overlay == 6 {
            app.overlay = kt_ui::OverlayKind.TimeframeMenu;
        } else if extra_overlay == 7 {
            app.overlay = kt_ui::OverlayKind.ShortcutsModal;
        } else if extra_overlay == 8 {
            if app.cell_inds.len > 0 {
                app.edit_ind_slot = 0;
                app.overlay = kt_ui::OverlayKind.IndicatorSettings;
            }
        } else if extra_overlay == 9 {
            app.draw_text_buf.clear();
            app.draw_text_buf.append("Breakout Target $84,500");
            app.overlay = kt_ui::OverlayKind.DrawingTextEdit;
        }
        if shot_preset == 10 {
            app.settings_tab = if extra_overlay == 5 { kt_ui::SettingsTab.Symbol } else { kt_ui::SettingsTab.Theme };
        }
        var canvas = kt_gpu::KtCanvas { .. };
        guard gfx::frame() else { exit(1); }
        kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, width, height, 1.0);
        kt_gpu::gpu_render(gpu, canvas);
        gfx::flush();
        if out_png.len > 0 {
            let ok = gfx::save_png(gfx::screen(), out_png[..]);
            if !ok { write_stdout("ktrade: PNG export failed\n"); exit(1); }
        }
        write_stdout("ktrade smoke ok\n");
        return;
    }

    run_interactive_desktop(live, light, start_sym[..], start_loc, cfg_path[..]);
}
