// KTrade UI — Complete Workspace Renderer & Interactive Event Controller
// Drives both native Metal/Vulkan/D3D12 interactive desktop windows (60-120fps)
// and deterministic headless screenshot / UI interaction tests.

namespace kt_ui;

import std;
import math;
import time;
import gfx;
import kgpui;
import kgpui.desktop;
import ktrade_core;
import ktrade_data;
import ktrade_render;
import .workspace_state;
import .chrome_bars;
import .overlays;

// Sync active cell's viewport zoom/pan (including smooth animation targets) to sibling cells when Range sync is enabled
fn ws_sync_range_from(app: WorkspaceApp&, src_ci: i32) {
    if !app.sync_range { return; }
    let cnt = ws_cell_count(app);
    if cnt <= 1 { return; }
    let svp = app.cells[src_ci].viewport;
    for oi in 0..cnt {
        if oi == src_ci { continue; }
        app.cells[oi].viewport.bar_spacing = svp.bar_spacing;
        app.cells[oi].viewport.right_offset = svp.right_offset;
        app.cells[oi].viewport.target_bar_spacing = svp.target_bar_spacing;
        app.cells[oi].viewport.target_right_offset = svp.target_right_offset;
        app.cells[oi].viewport.animating = svp.animating;
    }
}

// Render one complete KTrade VelaWorkspace frame into `canvas` (zero per-frame indicator recomputation!)
fn ws_render_frame(
    app: WorkspaceApp&,
    ind_arena: kt_model::IndicatorArena&,
    drawings: const kt_draw::DrawingStore&,
    heatmap: kt_heatmap::HeatmapSurface&,
    c: kt_gpu::KtCanvas&,
    win_w: f32,
    win_h: f32,
    scale: f32,
) {
    app.hits.clear();
    ws_layout_grid(app, win_w, win_h);
    let tok = app.tokens;
    kt_gpu::canvas_begin(c, win_w, win_h, scale, tok.bg);

    let cell_cnt = ws_cell_count(app);
    let is_multi = cell_cnt > 1;
    let tz_off = tz_offset_at(app.tz_idx);
    let no_overlay = match app.overlay { None => true, _ => false };

    // ── 1. Render Every Chart Cell in Grid (directly reading pre-evaluated ind_arena!) ──
    for ci in 0..(cell_cnt as i64) {
        let cell_idx = ci as i32;
        let cell = app.cells[ci];
        let raw_all = app.raw_bars[cell.bars_start..(cell.bars_start + cell.bars_len)];
        let raw_eff = if cell_idx == app.active_cell && app.replay.active {
            kt_replay::replay_visible_slice(app.replay, raw_all)
        } else {
            raw_all
        };
        let disp_sl = app.disp_bars[cell.disp_start..(cell.disp_start + cell.disp_len)];

        kt_render::update_pane_scales(app.cells[ci].panes, app.cells[ci].viewport, disp_sl, ind_arena, cell_idx);

        let bar_sec = max(60, app.cells[ci].interval_ms / 1000);
        let cell_cd = app.countdown_sec % bar_sec;
        let paint_cfg = kt_render::ChartPaintConfig {
            cell_idx:          cell_idx,
            price_style:       app.cells[ci].price_style,
            show_grid_v:       app.cells[ci].show_grid_v,
            show_grid_h:       app.cells[ci].show_grid_h,
            show_watermark:    app.cells[ci].show_watermark,
            show_price_line:   app.cells[ci].show_price_line,
            show_countdown:    app.cells[ci].show_countdown,
            show_volume:       app.cells[ci].show_volume,
            show_vpvr:         app.cells[ci].show_vpvr,
            show_session_bg:   app.cells[ci].show_session_bg,
            show_attribution:  (!is_multi && ci == 0) || (is_multi && ci == (app.grid_rows as i64 - 1) * (app.grid_cols)),
            show_glow:         app.cells[ci].show_glow,
            tz_offset_sec:     tz_off,
            decimals:          app.cells[ci].symbol.decimals,
            countdown_sec:     cell_cd,
            crosshair_active:  app.cells[ci].ch_active,
            crosshair_x:       app.cells[ci].ch_x,
            crosshair_y:       app.cells[ci].ch_y,
            crosshair_bar_idx: app.cells[ci].ch_bar_idx,
            active_cell:       (cell_idx == app.active_cell),
            is_multi_cell:     is_multi,
            ..
        };

        let main_b = app.cells[ci].panes.panes[0].bounds;
        if app.cells[ci].show_vpvr && raw_eff.len > 0 {
            let vi0, vi1 = kt_render::visible_bar_range(app.cells[ci].viewport, disp_sl.len, main_b.data_w);
            kt_render::vpvr_cache_update(app.cells[ci].vpvr_cache, raw_eff, vi0, vi1, paint_cfg.vpvr_rows);
        }

        var hm_x0 = main_b.x;
        var hm_x1 = main_b.x + main_b.data_w;
        if heatmap.enabled && cell_idx == app.active_cell && disp_sl.len > 0 {
            let i0, i1 = kt_render::visible_bar_range(app.cells[ci].viewport, disp_sl.len, main_b.data_w);
            let sc0 = app.cells[ci].panes.panes[0].scale;
            if !heatmap.is_live_l2 {
                kt_heatmap::rebuild_heatmap_texture(heatmap, disp_sl, i0, i1, sc0.min_v, sc0.max_v);
            }
            let half_s = kt_render::px_per_bar(app.cells[ci].viewport) * 0.5;
            hm_x0 = max(main_b.x, kt_render::logical_to_x(app.cells[ci].viewport, disp_sl.len, main_b.x, main_b.data_w, i0) - half_s);
            hm_x1 = min(main_b.x + main_b.data_w, kt_render::logical_to_x(app.cells[ci].viewport, disp_sl.len, main_b.x, main_b.data_w, i1) + half_s);
        }

        kt_render::paint_chart_cell(
            c, tok, app.cells[ci].panes, app.cells[ci].viewport,
            raw_eff, disp_sl, ind_arena,
            app.cells[ci].symbol.ticker[..], app.cells[ci].timeframe[..],
            paint_cfg, app.cells[ci].vpvr_cache, true
        );

        if heatmap.enabled && cell_idx == app.active_cell && heatmap.pixels.len > 0 && hm_x1 > hm_x0 + 1.0 {
            kt_gpu::canvas_push_clip(c, main_b.x, main_b.y, main_b.data_w, main_b.h);
            kt_gpu::canvas_raster(c, hm_x0, main_b.y, hm_x1 - hm_x0, main_b.h, heatmap.width, heatmap.height, heatmap.pixels[..], heatmap.opacity, heatmap.version);
            kt_gpu::canvas_pop_clip(c);
        }

        if cell_idx == app.active_cell {
            kt_render::paint_all_drawings(
                c, tok, drawings, disp_sl, app.cells[ci].interval_ms,
                app.cells[ci].viewport, main_b, app.cells[ci].panes.panes[0].scale,
                0, app.cells[ci].symbol.decimals
            );
            let mark_px = if disp_sl.len > 0 { disp_sl[disp_sl.len - 1].close } else { 0.0 };
            kt_render::paint_position_and_order_lines(
                c, tok, main_b, app.cells[ci].panes.panes[0].scale,
                app.cells[ci].symbol.ticker[..],
                app.paper_positions[..], app.paper_orders[..],
                mark_px, app.cells[ci].symbol.decimals, app.order_line_hits
            );
            for ol in app.order_line_hits {
                let _ = ws_push_hit(app, ol.cancel_x, ol.y - 9.5, ol.cancel_w, 19.0, HitAction.PaperCancelOrder, ol.order_id, 0, 1);
            }
            if app.jump_entry_ms > 0 {
                kt_render::paint_trade_jump_markers(
                    c, tok, app.cells[ci].viewport, main_b, app.cells[ci].panes.panes[0].scale,
                    disp_sl, app.cells[ci].interval_ms,
                    app.jump_entry_ms, app.jump_exit_ms, app.jump_entry_px, app.jump_exit_px, app.jump_side,
                );
            }
            if app.timeline_marks.len > 0 {
                kt_render::paint_timeline_marks(c, tok, app.cells[ci].viewport, main_b, disp_sl, app.timeline_marks[..]);
            }
            if app.has_deriv || (heatmap.enabled && app.live_mode) {
                kt_render::paint_microstructure_strip(c, tok, main_b, app.deriv_snap, app.has_deriv, heatmap.enabled, heatmap.is_live_l2);
            }
        }

        paint_cell_statusline_and_legends(c, app, ind_arena, cell_idx);

        // Hover Pane Controls (upstream Vela PaneControls.ts: Move Up/Down, Collapse, Maximize, Remove)
        if no_overlay && app.cells[ci].panes.pane_count > 1 {
            for pi in 0..app.cells[ci].panes.pane_count {
                let pb = app.cells[ci].panes.panes[pi].bounds;
                if pb.h <= 0.0 { continue; }
                let hov_pane = app.mouse_x >= pb.x && app.mouse_x <= pb.x + pb.data_w && app.mouse_y >= pb.y && app.mouse_y <= pb.y + pb.h;
                if !hov_pane && !app.cells[ci].panes.panes[pi].collapsed { continue; }
                let is_study = pi > 0;
                let can_up = is_study && pi > 1;
                let can_dn = is_study && pi < app.cells[ci].panes.pane_count - 1;
                var n_btns: i64 = 1; // maximize
                if is_study { n_btns += 2; } // collapse + remove
                if can_up { n_btns += 1; }
                if can_dn { n_btns += 1; }
                let pill_w: f32 = 4.0 + n_btns * 22.0;
                let px = pb.x + pb.data_w - pill_w - 6.0;
                let py = pb.y + 4.0;
                kt_gpu::canvas_rounded_rect(c, px, py, pill_w, 22.0, 4.0, kt_theme::rgba(0.0, 0.0, 0.0, 0.65));
                var bx = px + 2.0;
                if can_up {
                    let uh = ws_push_hit(app, bx, py + 2.0, 20.0, 18.0, HitAction.PaneMoveUp, ci, pi, 1);
                    if uh { kt_gpu::canvas_rounded_rect(c, bx, py + 2.0, 20.0, 18.0, 3.0, tok.hover_strong); }
                    draw_icon(c, IconId.ChevronUp, bx + 10.0, py + 11.0, 9.0, tok.fg_bright);
                    bx += 22.0;
                }
                if can_dn {
                    let dh = ws_push_hit(app, bx, py + 2.0, 20.0, 18.0, HitAction.PaneMoveDown, ci, pi, 1);
                    if dh { kt_gpu::canvas_rounded_rect(c, bx, py + 2.0, 20.0, 18.0, 3.0, tok.hover_strong); }
                    draw_icon(c, IconId.ChevronDown, bx + 10.0, py + 11.0, 9.0, tok.fg_bright);
                    bx += 22.0;
                }
                if is_study {
                    let ch_h = ws_push_hit(app, bx, py + 2.0, 20.0, 18.0, HitAction.PaneToggleCollapse, ci, pi, 1);
                    if ch_h { kt_gpu::canvas_rounded_rect(c, bx, py + 2.0, 20.0, 18.0, 3.0, tok.hover_strong); }
                    let clbl = if app.cells[ci].panes.panes[pi].collapsed { "+" } else { "-" };
                    kt_gpu::canvas_text_vcenter(c, bx, py + 2.0, 18.0, clbl, 12.0, kt_gpu::FontWeight.Bold, false, tok.fg_bright, kt_gpu::TextAlign.Center, 20.0);
                    bx += 22.0;
                }
                let is_max = app.cells[ci].panes.maximized_idx == pi;
                let mx_h = ws_push_hit(app, bx, py + 2.0, 20.0, 18.0, HitAction.PaneToggleMaximize, ci, pi, 1);
                if mx_h { kt_gpu::canvas_rounded_rect(c, bx, py + 2.0, 20.0, 18.0, 3.0, tok.hover_strong); }
                kt_gpu::canvas_stroke_rect(c, bx + 5.0, py + 6.0, 10.0, 10.0, 1.3, if is_max { tok.accent_bright } else { tok.fg_bright });
                bx += 22.0;
                if is_study {
                    let rh = ws_push_hit(app, bx, py + 2.0, 20.0, 18.0, HitAction.PaneRemove, ci, pi, 1);
                    if rh { kt_gpu::canvas_rounded_rect(c, bx, py + 2.0, 20.0, 18.0, 3.0, tok.hover_strong); }
                    draw_icon(c, IconId.CloseX, bx + 10.0, py + 11.0, 9.0, if rh { tok.danger } else { tok.fg_bright });
                }
            }
        }

        // Hover Axis Scale Buttons (exact port of Vela AxisScaleButtons.ts: %, L, A at bottom of hovered price axis)
        if no_overlay && app.drag_mode == 0 {
            for pi in 0..app.cells[ci].panes.pane_count {
                let pb = app.cells[ci].panes.panes[pi].bounds;
                if pb.h < 48.0 || app.cells[ci].panes.panes[pi].collapsed { continue; }
                let ax_x = pb.x + pb.data_w;
                if app.mouse_x >= ax_x && app.mouse_x <= ax_x + kt_theme::AXIS_MASTER_W && app.mouse_y >= pb.y && app.mouse_y <= pb.y + pb.h {
                    let strip_h: f32 = 30.0;
                    let sy = pb.y + pb.h - strip_h;
                    kt_gpu::canvas_fill_rect(c, ax_x + 1.0, sy, kt_theme::AXIS_MASTER_W - 1.0, strip_h, tok.bg);
                    let sc = app.cells[ci].panes.panes[pi].scale;
                    let is_p = match sc.mode { Percent => true, _ => false };
                    let is_l = match sc.mode { Log => true, _ => false };
                    let is_a = !sc.manual;
                    let by = sy + 6.0;
                    let bx0 = ax_x + 2.5;
                    let ph = ws_push_hit(app, bx0, by, 18.0, 18.0, HitAction.AxisTogglePercent, ci, pi, 1);
                    kt_gpu::canvas_rounded_rect(c, bx0, by, 18.0, 18.0, 3.0, if is_p { tok.accent } else if ph { tok.hover_strong } else { kt_theme::col_transparent() });
                    kt_gpu::canvas_text_vcenter(c, bx0, by, 18.0, "%", 10.0, kt_gpu::FontWeight.SemiBold, false, if is_p { tok.fg_on_fill } else { tok.fg_bright }, kt_gpu::TextAlign.Center, 18.0);

                    let bx1 = bx0 + 20.5;
                    let lh = ws_push_hit(app, bx1, by, 18.0, 18.0, HitAction.AxisToggleLog, ci, pi, 1);
                    kt_gpu::canvas_rounded_rect(c, bx1, by, 18.0, 18.0, 3.0, if is_l { tok.accent } else if lh { tok.hover_strong } else { kt_theme::col_transparent() });
                    kt_gpu::canvas_text_vcenter(c, bx1, by, 18.0, "L", 10.0, kt_gpu::FontWeight.SemiBold, false, if is_l { tok.fg_on_fill } else { tok.fg_bright }, kt_gpu::TextAlign.Center, 18.0);

                    let bx2 = bx1 + 20.5;
                    let ah = ws_push_hit(app, bx2, by, 18.0, 18.0, HitAction.AxisToggleAuto, ci, pi, 1);
                    kt_gpu::canvas_rounded_rect(c, bx2, by, 18.0, 18.0, 3.0, if is_a { tok.accent } else if ah { tok.hover_strong } else { kt_theme::col_transparent() });
                    kt_gpu::canvas_text_vcenter(c, bx2, by, 18.0, "A", 10.0, kt_gpu::FontWeight.SemiBold, false, if is_a { tok.fg_on_fill } else { tok.fg_bright }, kt_gpu::TextAlign.Center, 18.0);
                }
            }
        }
    }

    // Multi-chart grid divider lines (with Vela hover wash + accent hairline on active/hovered splitters)
    if is_multi {
        let rows = app.grid_rows as i64;
        let cols = app.grid_cols as i64;
        let left_w: f32 = if app.toolbar_collapsed { 14.0 } else { kt_theme::DRAWING_TOOLBAR_W };
        let dock_w: f32 = match app.side_panel { None => 0.0, _ => app.side_panel_w };
        let grid_w = win_w - left_w - kt_theme::SIDEBAR_W - dock_w;
        let grid_h = win_h - kt_theme::TOPBAR_H - kt_theme::BOTTOMBAR_H - ws_bottom_dock_h(app, win_h);
        for c_idx in 1..cols {
            let x = app.cells[c_idx].rect_x - 2.0;
            let active_c = (app.drag_mode == 5 && app.drag_sep_idx == ((c_idx - 1) as i32)) || app.hover_grid_col_sep == ((c_idx - 1) as i32);
            if active_c {
                kt_gpu::canvas_fill_rect(c, x - 2.0, kt_theme::TOPBAR_H, 6.0, grid_h, kt_theme::with_alpha(tok.accent, 0.22));
                kt_gpu::canvas_fill_rect(c, x, kt_theme::TOPBAR_H, 2.0, grid_h, tok.accent);
            } else {
                kt_gpu::canvas_fill_rect(c, x, kt_theme::TOPBAR_H, 2.0, grid_h, tok.border_strong);
            }
        }
        for r_idx in 1..rows {
            let y = app.cells[r_idx * cols].rect_y - 2.0;
            let active_r = (app.drag_mode == 6 && app.drag_sep_idx == ((r_idx - 1) as i32)) || app.hover_grid_row_sep == ((r_idx - 1) as i32);
            if active_r {
                kt_gpu::canvas_fill_rect(c, left_w, y - 2.0, grid_w, 6.0, kt_theme::with_alpha(tok.accent, 0.22));
                kt_gpu::canvas_fill_rect(c, left_w, y, grid_w, 2.0, tok.accent);
            } else {
                kt_gpu::canvas_fill_rect(c, left_w, y, grid_w, 2.0, tok.border_strong);
            }
        }
    }

    // ── 2. Vela Shell Chrome Bars & Docks ──
    paint_topbar(c, app, drawings, heatmap, win_w);
    paint_drawing_toolbar(c, app, drawings, win_h);
    paint_bottombar(c, app, win_w, win_h);
    paint_sidebar_and_dock(c, app, ind_arena, drawings, win_w, win_h);
    paint_bottom_dock(c, app, win_w, win_h);
    paint_floating_bars(c, app, drawings, win_w, win_h);

    // ── 3. Popovers, Modals, Flyouts, Context Menu & Toasts ──
    paint_overlays_and_toasts(c, app, drawings, win_w, win_h);
}

// Execute a registered UI HitAction
fn ws_dispatch_hit(
    app: WorkspaceApp&,
    ind_arena: kt_model::IndicatorArena&,
    drawings: kt_draw::DrawingStore&,
    heatmap: kt_heatmap::HeatmapSurface&,
    hb: HitBox,
    win_w: f32,
    win_h: f32,
) {
    let ac = app.active_cell;
    match hb.action {
        None => {},
        CloseOverlay => { app.overlay = OverlayKind.None; },
        OpenSymbolPicker => {
            app.search_query.clear();
            app.overlay = OverlayKind.SymbolPicker;
        },
        SelectTimeframe => {
            let tf = tf_preset_at(hb.arg0);
            if app.sync_timeframe {
                let cnt = ws_cell_count(app);
                for i in 0..cnt {
                    var sym_copy: u8[..32] = "";
                    sym_copy.append(app.cells[i].symbol.ticker[..]);
                    ws_load_cell_data(app, ind_arena, i, sym_copy[..], tf, 260);
                }
            } else {
                var sym_copy: u8[..32] = "";
                sym_copy.append(app.cells[ac].symbol.ticker[..]);
                ws_load_cell_data(app, ind_arena, ac, sym_copy[..], tf, 260);
            }
            app.overlay = OverlayKind.None;
            ws_toast(app, str("Timeframe: ", tf));
        },
        OpenTimeframeMenu => {
            let was = match app.overlay { TimeframeMenu => true, _ => false };
            app.overlay = if was { OverlayKind.None } else { OverlayKind.TimeframeMenu };
        },
        OpenPriceStyleMenu => {
            let was = match app.overlay { PriceStyleMenu => true, _ => false };
            app.overlay = if was { OverlayKind.None } else { OverlayKind.PriceStyleMenu };
        },
        SelectPriceStyle => {
            let st = kt_model::price_style_from_ord(hb.arg0 as i32);
            app.cells[ac].price_style = st;
            ws_recompute_cell_indicators(app, ind_arena, ac);
            app.overlay = OverlayKind.None;
            ws_toast(app, kt_model::price_style_name(st));
        },
        OpenLayoutPicker => {
            let was = match app.overlay { LayoutPicker => true, _ => false };
            app.overlay = if was { OverlayKind.None } else { OverlayKind.LayoutPicker };
        },
        SelectLayoutGrid => {
            ws_set_layout(app, ind_arena, hb.arg0 as i32, hb.arg1 as i32, win_w, win_h);
            app.overlay = OverlayKind.None;
            ws_toast(app, str("Layout: ", hb.arg0, "x", hb.arg1));
        },
        ToggleSyncFlag => {
            if hb.arg0 == 0 { app.sync_crosshair = !app.sync_crosshair; }
            else if hb.arg0 == 1 { app.sync_symbol = !app.sync_symbol; }
            else if hb.arg0 == 2 { app.sync_timeframe = !app.sync_timeframe; }
            else if hb.arg0 == 3 { app.sync_range = !app.sync_range; }
        },
        OpenIndicatorPicker => {
            app.search_query.clear();
            app.ind_cat_idx = 0;
            app.ind_scroll = 0;
            app.overlay = OverlayKind.IndicatorPicker;
        },
        ToggleCompare => {
            ws_add_indicator_to_cell(app, ind_arena, ac, "compare");
            ws_toast(app, "Added Compare Overlay");
        },
        ToggleReplay => {
            if app.replay.active {
                kt_replay::replay_exit(app.replay);
                ws_recompute_cell_indicators(app, ind_arena, ac);
                ws_toast(app, "Exited Replay");
            } else {
                let total = app.cells[ac].bars_len;
                kt_replay::replay_enter(app.replay, total, max(20, (total * 2) / 3));
                ws_recompute_cell_indicators(app, ind_arena, ac);
                ws_toast(app, "Bar Replay Active");
            }
        },
        UndoDrawing => {
            if kt_draw::store_undo(drawings) { ws_toast(app, "Undo Drawing"); }
        },
        RedoDrawing => {
            if kt_draw::store_redo(drawings) { ws_toast(app, "Redo Drawing"); }
        },
        ToggleHeatmap => {
            heatmap.enabled = !heatmap.enabled;
            ws_toast(app, if heatmap.enabled { "Liquidity Heatmap On" } else { "Liquidity Heatmap Off" });
        },
        ToggleDom => {
            app.show_dom = !app.show_dom;
            ws_toast(app, if app.show_dom { "DOM Order Book On" } else { "DOM Order Book Off" });
        },
        ToggleFootprint => {
            app.show_footprint = !app.show_footprint;
            ws_toast(app, if app.show_footprint { "Footprint Clusters On" } else { "Footprint Clusters Off" });
        },
        ToggleBottomPanel => {
            let cur_ord: i64 = match app.bottom_panel {
                None => 0,
                StrategyTester => 1,
                RiskPortfolio => 2,
                PaperOrders => 3,
                Screener => 4,
                Journal => 5,
                Options => 6,
                MacroFa => 7,
            };
            let target = if hb.arg0 == 1 { BottomPanelTab.StrategyTester }
                         else if hb.arg0 == 2 { BottomPanelTab.RiskPortfolio }
                         else if hb.arg0 == 3 { BottomPanelTab.PaperOrders }
                         else if hb.arg0 == 4 { BottomPanelTab.Screener }
                         else if hb.arg0 == 5 { BottomPanelTab.Journal }
                         else if hb.arg0 == 6 { BottomPanelTab.Options }
                         else if hb.arg0 == 7 { BottomPanelTab.MacroFa }
                         else { BottomPanelTab.None };
            app.bottom_panel = if hb.arg0 == 0 || cur_ord == hb.arg0 { BottomPanelTab.None } else { target };
            match app.bottom_panel {
                StrategyTester => { ws_compute_p2_strategy_lab(app, ind_arena); },
                RiskPortfolio  => { ws_compute_p2_risk_lab(app); },
                Screener       => { if !app.scan_ready { ws_compute_p3_screener(app); } },
                Options        => { ws_compute_p4_options(app); },
                MacroFa        => { ws_compute_p4_macro_fa(app); },
                _ => {},
            }
            ws_layout_grid(app, win_w, win_h);
        },
        RunInstitutionalBacktest => {
            ws_compute_p2_strategy_lab(app, ind_arena);
            ws_toast(app, "Institutional Backtest + WFO + MC Updated");
        },
        PaperSubmitBracket => {
            let is_long = hb.arg0 >= 0;
            let oid = ws_paper_submit_bracket(app, is_long);
            ws_toast(app, if oid > 0 {
                if is_long { "Long Bracket Submitted (1% Risk)" } else { "Short Bracket Submitted (1% Risk)" }
            } else {
                "Bracket Rejected by Risk Gate"
            });
        },
        PaperClosePos => {
            if ws_paper_close_active_pos(app) { ws_toast(app, "Position Closed & Logged"); }
            else { ws_toast(app, "No Open Position on Active Symbol"); }
        },
        PaperCancelOrder => {
            if ws_paper_cancel_order(app, hb.arg0) { ws_toast(app, "Working Order Cancelled"); }
        },
        PaperResetAccount => {
            ws_paper_reset(app);
            ws_toast(app, "Paper Account Reset to $10,000");
        },
        ScreenerPickRow => {
            if hb.arg0 >= 0 && hb.arg0 < app.scan_rows.len {
                var tk: u8[..32] = "";
                tk.append(app.scan_rows[hb.arg0].symbol[..]);
                var tf_c: u8[..16] = "";
                tf_c.append(app.cells[ac].timeframe[..]);
                ws_load_cell_data(app, ind_arena, ac, tk[..], tf_c[..], 260);
                ws_toast(app, str("Screener -> ", tk[..]));
            }
        },
        ScreenerRefresh => {
            ws_compute_p3_screener(app);
            ws_toast(app, "Cross-Market Screener Refreshed");
        },
        JumpToTradeBar => {
            if hb.arg0 == 0 && hb.arg1 >= 0 && hb.arg1 < app.paper_journal.len {
                let je = app.paper_journal[hb.arg1];
                ws_jump_to_trade(app, je.entry_time_ms, je.exit_time_ms, je.entry_price, je.exit_price, je.side);
                ws_toast(app, "Jumped to Journal Trade");
            } else if hb.arg0 == 1 && hb.arg1 >= 0 && hb.arg1 < app.bt_trades.len {
                let bt = app.bt_trades[hb.arg1];
                ws_jump_to_trade(app, bt.entry_time_ms, bt.exit_time_ms, bt.entry_price, bt.exit_price, bt.side);
                ws_toast(app, "Jumped to Backtest Trade");
            }
        },
        RefreshP4Tab => {
            match app.bottom_panel {
                Options => { ws_compute_p4_options(app); ws_toast(app, "Options GEX / IV Surface Refreshed"); },
                MacroFa => { ws_compute_p4_macro_fa(app); ws_toast(app, "Fundamentals & Seasonality Refreshed"); },
                _ => {},
            }
        },
        ToggleSidePanel => {
            let target = if hb.arg0 == 1 { SidePanelTab.ObjectTree }
                         else if hb.arg0 == 2 { SidePanelTab.DataWindow }
                         else if hb.arg0 == 3 { SidePanelTab.Watchlist }
                         else if hb.arg0 == 4 { SidePanelTab.Alerts }
                         else { SidePanelTab.None };
            let cur_ord: i64 = match app.side_panel { None => 0, ObjectTree => 1, DataWindow => 2, Watchlist => 3, Alerts => 4 };
            app.side_panel = if cur_ord == hb.arg0 { SidePanelTab.None } else { target };
            app.side_scroll = 0;
        },
        TakeScreenshot => {
            app.screenshot_req = true;
            ws_toast(app, "Saved PNG Screenshot");
        },
        OpenSettings => {
            app.overlay = OverlayKind.SettingsDialog;
        },
        ToggleTheme => {
            app.theme_mode = match app.theme_mode { Dark => kt_theme::ThemeMode.Light, Light => kt_theme::ThemeMode.Dark };
            app.tokens = kt_theme::tokens_for_mode(app.theme_mode);
            ws_toast(app, if app.tokens.dark { "Dark Theme" } else { "Light Theme" });
        },
        OpenShortcuts => {
            app.overlay = OverlayKind.ShortcutsModal;
        },
        OpenLanguageMenu => {
            let was = match app.overlay { LanguageMenu => true, _ => false };
            app.overlay = if was { OverlayKind.None } else { OverlayKind.LanguageMenu };
        },
        SelectLocale => {
            app.locale = kt_i18n::locale_from_index(hb.arg0);
            let in_settings = match app.overlay { SettingsDialog => true, _ => false };
            if !in_settings { app.overlay = OverlayKind.None; }
            ws_toast(app, kt_i18n::locale_native_name(app.locale));
        },
        ToggleDrawingFav => {
            if hb.arg0 >= 0 && hb.arg0 < 96 {
                app.fav_drawings[hb.arg0] = !app.fav_drawings[hb.arg0];
            }
        },
        ArmDrawingTool => {
            app.overlay = OverlayKind.None;
            drawings.is_drawing = false;
            if hb.arg0 < 0 {
                drawings.armed_tool.clear();
            } else {
                var cat: kt_draw::DrawingToolSpec[>..] = [];
                kt_draw::drawing_catalog(cat);
                if hb.arg0 < cat.len {
                    drawings.armed_tool.clear();
                    drawings.armed_tool.append(cat[hb.arg0].id[..]);
                    ws_toast(app, str("Tool: ", cat[hb.arg0].label[..]));
                }
            }
        },
        OpenDrawingFlyout => {
            let was = match app.overlay { DrawingFlyout => app.flyout_group == (hb.arg0 as i32), _ => false };
            if was {
                app.overlay = OverlayKind.None;
            } else {
                app.flyout_group = hb.arg0 as i32;
                app.flyout_y = hb.arg1;
                app.flyout_scroll = 0;
                app.overlay = OverlayKind.DrawingFlyout;
            }
        },
        ToggleMagnet => {
            drawings.snap_mode = match drawings.snap_mode {
                Off => kt_draw::SnapMode.Weak,
                Weak => kt_draw::SnapMode.Strong,
                Strong => kt_draw::SnapMode.Off,
            };
            let lbl = match drawings.snap_mode { Off => "Magnet: Off", Weak => "Magnet: Weak", Strong => "Magnet: Strong" };
            ws_toast(app, lbl);
        },
        ToggleStayDraw => {
            drawings.stay_in_mode = !drawings.stay_in_mode;
        },
        ToggleLockAll => {
            drawings.all_locked = !drawings.all_locked;
        },
        ToggleHideAll => {
            drawings.all_hidden = !drawings.all_hidden;
        },
        ClearDrawings => {
            kt_draw::store_clear_all(drawings);
            ws_toast(app, "Cleared All Drawings");
        },
        ToggleToolbarCollapse => {
            app.toolbar_collapsed = !app.toolbar_collapsed;
        },
        SelectRangePreset => {
            app.active_range_idx = hb.arg0 as i32;
            let bars_vis: i64[9] = [48, 84, 110, 140, 180, 200, 220, 260, 280];
            let dw = app.cells[ac].panes.panes[0].bounds.data_w;
            kt_render::fit_bars(app.cells[ac].viewport, app.cells[ac].disp_len, dw, bars_vis[clamp(hb.arg0, 0, 8)], 8.0);
            ws_sync_range_from(app, ac);
        },
        OpenTimezoneMenu => {
            let was = match app.overlay { TimezoneMenu => true, _ => false };
            app.overlay = if was { OverlayKind.None } else { OverlayKind.TimezoneMenu };
        },
        SelectTimezone => {
            app.tz_idx = hb.arg0 as i32;
            app.overlay = OverlayKind.None;
        },
        OpenSessionMenu => {
            let was = match app.overlay { SessionMenu => true, _ => false };
            app.overlay = if was { OverlayKind.None } else { OverlayKind.SessionMenu };
        },
        SelectSession => {
            app.session = if hb.arg0 == 0 { kt_model::MarketSession.Regular }
                          else if hb.arg0 == 1 { kt_model::MarketSession.Extended }
                          else { kt_model::MarketSession.All };
            app.cells[ac].show_session_bg = (hb.arg0 != 0);
            app.overlay = OverlayKind.None;
        },
        ToggleScalePercent => {
            let is_p = match app.cells[ac].panes.panes[0].scale.mode { Percent => true, _ => false };
            app.cells[ac].panes.panes[0].scale.mode = if is_p { kt_model::ScaleMode.Normal } else { kt_model::ScaleMode.Percent };
        },
        ToggleScaleLog => {
            let is_l = match app.cells[ac].panes.panes[0].scale.mode { Log => true, _ => false };
            app.cells[ac].panes.panes[0].scale.mode = if is_l { kt_model::ScaleMode.Normal } else { kt_model::ScaleMode.Log };
        },
        ResetAutoScale => {
            app.cells[ac].panes.panes[0].scale.manual = false;
            app.cells[ac].panes.scale_rev += 1;
            let dw = app.cells[ac].panes.panes[0].bounds.data_w;
            kt_render::fit_bars(app.cells[ac].viewport, app.cells[ac].disp_len, dw, 120, 8.0);
        },
        LegendToggleVis => {
            if hb.arg1 >= 0 && hb.arg1 < app.cell_inds.len {
                let nv = !app.cell_inds[hb.arg1].inst.visible;
                app.cell_inds[hb.arg1].inst.visible = nv;
                if hb.arg1 < ind_arena.instances.len { ind_arena.instances[hb.arg1].visible = nv; }
                let cidx = app.cell_inds[hb.arg1].cell_idx;
                app.cells[cidx].panes.scale_rev += 1;
            }
        },
        LegendRemoveInd => {
            ws_remove_indicator_slot(app, ind_arena, hb.arg1);
        },
        LegendCollapse => {
            let ci = clamp(hb.arg0, 0, 15);
            app.cells[ci].legend_collapsed = !app.cells[ci].legend_collapsed;
        },
        PickSymbolRow => {
            if hb.arg0 >= 0 && hb.arg0 < app.watchlist.len {
                var tk: u8[..32] = "";
                tk.append(app.watchlist[hb.arg0].ticker[..]);
                if app.sync_symbol {
                    let cnt = ws_cell_count(app);
                    for i in 0..cnt {
                        var tf_c: u8[..16] = "";
                        tf_c.append(app.cells[i].timeframe[..]);
                        ws_load_cell_data(app, ind_arena, i, tk[..], tf_c[..], 260);
                    }
                } else {
                    var tf_c: u8[..16] = "";
                    tf_c.append(app.cells[ac].timeframe[..]);
                    ws_load_cell_data(app, ind_arena, ac, tk[..], tf_c[..], 260);
                }
                app.overlay = OverlayKind.None;
                ws_toast(app, str("Loaded ", tk[..]));
            }
        },
        PickIndicatorCat => {
            app.ind_cat_idx = hb.arg0 as i32;
            app.ind_scroll = 0;
        },
        PickIndicatorRow => {
            if hb.arg0 >= 0 && hb.arg0 < app.ind_catalog.len {
                ws_add_indicator_to_cell(app, ind_arena, ac, app.ind_catalog[hb.arg0].id[..]);
                app.overlay = OverlayKind.None;
                ws_toast(app, str("Added ", app.ind_catalog[hb.arg0].name[..]));
            }
        },
        RunCustomScript => {
            var tmp_arena = kt_model::IndicatorArena { .. };
            var inst = kt_model::IndicatorInstance { uid: app.next_ind_uid, overlay: true, visible: true, is_script: true, .. };
            let dslice = app.disp_bars[app.cells[ac].disp_start..(app.cells[ac].disp_start + app.cells[ac].disp_len)];
            var rep = kt_script::BacktestReport { .. };
            var ins: kt_script::PineInputSpec[8] = [kt_script::PineInputSpec { .. }; 8];
            var inc: i64 = 0;
            let diag = kt_script::run_pine_script_full(app.script_editor_buf[..], dslice, inst, tmp_arena, rep, ins, inc);
            if diag.ok {
                app.next_ind_uid += 1;
                app.script_err_msg.clear();
                app.last_backtest = rep;
                app.cell_inds.push(CellIndicatorSlot { cell_idx: ac, inst: inst });
                ws_recompute_cell_indicators(app, ind_arena, ac);
                if rep.is_strategy {
                    ws_compute_p2_strategy_lab(app, ind_arena);
                } else {
                    app.overlay = OverlayKind.None;
                }
                ws_toast(app, if rep.is_strategy { "Strategy Backtest Ready" } else { "Pine Script Added" });
            } else {
                app.script_err_msg.clear();
                app.script_err_msg.append(str("Line ", diag.line_num, ": ", diag.message[..]));
            }
        },
        SettingsSelectTab => {
            app.settings_tab = if hb.arg0 == 0 { SettingsTab.Symbol }
                               else if hb.arg0 == 1 { SettingsTab.StatusLine }
                               else if hb.arg0 == 2 { SettingsTab.Scales }
                               else if hb.arg0 == 3 { SettingsTab.Canvas }
                               else if hb.arg0 == 4 { SettingsTab.Trading }
                               else { SettingsTab.Theme };
        },
        SettingsToggleOpt => {
            if hb.arg0 == 0 { app.cells[ac].show_grid_v = !app.cells[ac].show_grid_v; }
            else if hb.arg0 == 1 { app.cells[ac].show_grid_h = !app.cells[ac].show_grid_h; }
            else if hb.arg0 == 2 { app.cells[ac].show_watermark = !app.cells[ac].show_watermark; }
            else if hb.arg0 == 3 { app.cells[ac].show_price_line = !app.cells[ac].show_price_line; }
            else if hb.arg0 == 4 { app.cells[ac].show_countdown = !app.cells[ac].show_countdown; }
            else if hb.arg0 == 5 { app.cells[ac].show_volume = !app.cells[ac].show_volume; }
            else if hb.arg0 == 6 { app.cells[ac].show_vpvr = !app.cells[ac].show_vpvr; }
            else if hb.arg0 == 7 { app.cells[ac].show_session_bg = !app.cells[ac].show_session_bg; }
            else if hb.arg0 == 10 {
                let is_h = match app.cells[ac].price_style { HollowCandles => true, _ => false };
                app.cells[ac].price_style = if is_h { kt_model::PriceStyle.Candles } else { kt_model::PriceStyle.HollowCandles };
                ws_recompute_cell_indicators(app, ind_arena, ac);
            } else if hb.arg0 == 11 {
                let is_ha = match app.cells[ac].price_style { HeikinAshi => true, _ => false };
                app.cells[ac].price_style = if is_ha { kt_model::PriceStyle.Candles } else { kt_model::PriceStyle.HeikinAshi };
                ws_recompute_cell_indicators(app, ind_arena, ac);
            } else if hb.arg0 == 12 { app.cells[ac].show_glow = !app.cells[ac].show_glow; }
            else if hb.arg0 == 13 { app.cells[ac].legend_collapsed = !app.cells[ac].legend_collapsed; }
            else if hb.arg0 == 14 {
                let is_l = match app.cells[ac].panes.panes[0].scale.mode { Log => true, _ => false };
                app.cells[ac].panes.panes[0].scale.mode = if is_l { kt_model::ScaleMode.Normal } else { kt_model::ScaleMode.Log };
            } else if hb.arg0 == 15 {
                let is_p = match app.cells[ac].panes.panes[0].scale.mode { Percent => true, _ => false };
                app.cells[ac].panes.panes[0].scale.mode = if is_p { kt_model::ScaleMode.Normal } else { kt_model::ScaleMode.Percent };
            } else if hb.arg0 == 16 {
                app.cells[ac].panes.panes[0].scale.manual = false;
            } else if hb.arg0 == 17 {
                app.theme_mode = match app.theme_mode { Dark => kt_theme::ThemeMode.Light, Light => kt_theme::ThemeMode.Dark };
                app.tokens = kt_theme::tokens_for_mode(app.theme_mode);
            } else if hb.arg0 == 99 {
                app.cells[ac].price_style = kt_model::PriceStyle.Candles;
                app.cells[ac].show_grid_v = true;
                app.cells[ac].show_grid_h = true;
                app.cells[ac].show_watermark = true;
                app.cells[ac].show_price_line = true;
                app.cells[ac].show_countdown = true;
                app.cells[ac].show_volume = true;
                app.cells[ac].show_vpvr = false;
                app.cells[ac].show_session_bg = false;
                app.cells[ac].show_glow = false;
                app.cells[ac].legend_collapsed = false;
                app.cells[ac].panes.panes[0].scale.mode = kt_model::ScaleMode.Normal;
                app.cells[ac].panes.panes[0].scale.manual = false;
                ws_recompute_cell_indicators(app, ind_arena, ac);
                ws_toast(app, "Settings Reset to Defaults");
            }
        },
        ReplayPlayPause => { app.replay.playing = !app.replay.playing; },
        ReplayStepBack => {
            if kt_replay::replay_step_back(app.replay) { ws_recompute_cell_indicators(app, ind_arena, ac); }
        },
        ReplayStepFwd => {
            if kt_replay::replay_step_forward(app.replay) {
                ws_recompute_cell_indicators(app, ind_arena, ac);
                ws_paper_step_active_bar(app);
            }
        },
        ReplaySpeedCycle => {
            app.replay.speed_bars_sec = if app.replay.speed_bars_sec < 1.0 { 1.0 }
                                        else if app.replay.speed_bars_sec < 2.0 { 2.0 }
                                        else if app.replay.speed_bars_sec < 5.0 { 5.0 }
                                        else if app.replay.speed_bars_sec < 10.0 { 10.0 }
                                        else { 0.5 };
        },
        ReplayExit => {
            kt_replay::replay_exit(app.replay);
            ws_recompute_cell_indicators(app, ind_arena, ac);
        },
        DrawingDeleteSel => {
            let _ = kt_draw::store_remove(drawings, drawings.selected_id);
        },
        DrawingLockSel => {
            for i in 0..drawings.items.len {
                if drawings.items[i].id == drawings.selected_id {
                    drawings.items[i].locked = !drawings.items[i].locked;
                }
            }
        },
        DrawingColorSel => {
            let nc = kt_theme::categorical_at(hb.arg0);
            for i in 0..drawings.items.len {
                if drawings.items[i].id == drawings.selected_id {
                    drawings.items[i].color = nc;
                }
            }
        },
        ContextAction => {
            app.overlay = OverlayKind.None;
            if hb.arg0 == 0 {
                app.cells[ac].panes.panes[0].scale.manual = false;
                kt_render::fit_bars(app.cells[ac].viewport, app.cells[ac].disp_len, app.cells[ac].panes.panes[0].bounds.data_w, 120, 8.0);
            } else if hb.arg0 == 1 {
                ws_add_quick_alert(app);
            } else if hb.arg0 == 2 {
                let is_l = match app.cells[ac].panes.panes[0].scale.mode { Log => true, _ => false };
                app.cells[ac].panes.panes[0].scale.mode = if is_l { kt_model::ScaleMode.Normal } else { kt_model::ScaleMode.Log };
            } else if hb.arg0 == 3 {
                app.cells[ac].show_vpvr = !app.cells[ac].show_vpvr;
            } else if hb.arg0 == 4 {
                heatmap.enabled = !heatmap.enabled;
            } else if hb.arg0 == 5 {
                kt_draw::store_clear_all(drawings);
            } else if hb.arg0 == 6 {
                app.overlay = OverlayKind.SettingsDialog;
            }
        },
        ObjectTreeToggleVis => {
            if hb.arg0 == 0 && hb.arg1 < app.cell_inds.len {
                let nv = !app.cell_inds[hb.arg1].inst.visible;
                app.cell_inds[hb.arg1].inst.visible = nv;
                if hb.arg1 < ind_arena.instances.len { ind_arena.instances[hb.arg1].visible = nv; }
            } else if hb.arg0 == 1 && hb.arg1 < drawings.items.len {
                drawings.items[hb.arg1].visible = !drawings.items[hb.arg1].visible;
            }
        },
        ObjectTreeDelete => {
            if hb.arg0 == 0 { ws_remove_indicator_slot(app, ind_arena, hb.arg1); }
            else if hb.arg0 == 1 && hb.arg1 < drawings.items.len {
                let _ = kt_draw::store_remove(drawings, drawings.items[hb.arg1].id);
            }
        },
        AddQuickAlert => { ws_add_quick_alert(app); },
        DeleteAlert => {
            if hb.arg0 >= 0 && hb.arg0 < app.alerts.len {
                for k in hb.arg0..(app.alerts.len - 1) { app.alerts[k] = app.alerts[k + 1]; }
                app.alerts.resize(app.alerts.len - 1);
                ws_toast(app, "Alert Deleted");
            }
        },
        ActivateCell => { app.active_cell = clamp(hb.arg0 as i32, 0, 15); },
        PaneToggleCollapse => {
            let ci = clamp(hb.arg0, 0, 15);
            let pi = hb.arg1;
            if pi > 0 && pi < app.cells[ci].panes.pane_count {
                app.cells[ci].panes.panes[pi].collapsed = !app.cells[ci].panes.panes[pi].collapsed;
            }
        },
        PaneToggleMaximize => {
            let ci = clamp(hb.arg0, 0, 15);
            let pi = hb.arg1;
            if pi >= 0 && pi < app.cells[ci].panes.pane_count {
                let was_max = app.cells[ci].panes.maximized_idx == pi;
                app.cells[ci].panes.maximized_idx = if was_max { -1 } else { pi };
                for k in 0..app.cells[ci].panes.pane_count {
                    app.cells[ci].panes.panes[k].maximized = (!was_max && k == pi);
                }
            }
        },
        PaneMoveUp => {
            let ci = clamp(hb.arg0, 0, 15);
            let _ = kt_render::pane_layout_move_pane(app.cells[ci].panes, hb.arg1, -1);
        },
        PaneMoveDown => {
            let ci = clamp(hb.arg0, 0, 15);
            let _ = kt_render::pane_layout_move_pane(app.cells[ci].panes, hb.arg1, 1);
        },
        PaneRemove => {
            let ci = clamp(hb.arg0, 0, 15);
            let pi = hb.arg1;
            if pi > 0 && pi < app.cells[ci].panes.pane_count {
                let pid = app.cells[ci].panes.panes[pi].pane_id;
                var si = app.cell_inds.len - 1;
                while si >= 0 {
                    if app.cell_inds[si].cell_idx == (ci as i32) && app.cell_inds[si].inst.pane_id == pid {
                        ws_remove_indicator_slot(app, ind_arena, si);
                    }
                    si -= 1;
                }
            }
        },
        DrawingWidthSel => {
            let nw = clamp(hb.arg0 as f32, 1.0, 4.0);
            for i in 0..drawings.items.len {
                if drawings.items[i].id == drawings.selected_id {
                    drawings.items[i].line_width = nw;
                }
            }
        },
        DrawingStyleCycle => {
            for i in 0..drawings.items.len {
                if drawings.items[i].id == drawings.selected_id {
                    drawings.items[i].line_style = match drawings.items[i].line_style {
                        Solid => kt_model::LineStyle.Dashed,
                        Dashed => kt_model::LineStyle.Dotted,
                        Dotted => kt_model::LineStyle.Solid,
                    };
                }
            }
        },
        DrawingCloneSel => {
            for i in 0..drawings.items.len {
                if drawings.items[i].id == drawings.selected_id {
                    var copy = drawings.items[i];
                    copy.id = 0;
                    copy.locked = false;
                    let iv = app.cells[ac].interval_ms;
                    for a in 0..(copy.anchor_count as i64) {
                        copy.anchors[a].time_ms += iv * 3;
                        copy.anchors[a].price *= 1.004;
                    }
                    let nid = kt_draw::store_add(drawings, copy);
                    if nid == 0 { ws_toast(app, "Drawing limit reached"); break; }
                    kt_draw::store_select(drawings, nid);
                    ws_toast(app, "Cloned Drawing");
                    break;
                }
            }
        },
        AxisToggleAuto => {
            let ci = clamp(hb.arg0, 0, 15);
            let pi = hb.arg1;
            if pi >= 0 && pi < app.cells[ci].panes.pane_count {
                app.cells[ci].panes.panes[pi].scale.manual = !app.cells[ci].panes.panes[pi].scale.manual;
                app.cells[ci].panes.scale_rev += 1;
            }
        },
        AxisToggleLog => {
            let ci = clamp(hb.arg0, 0, 15);
            let pi = hb.arg1;
            if pi >= 0 && pi < app.cells[ci].panes.pane_count {
                let is_l = match app.cells[ci].panes.panes[pi].scale.mode { Log => true, _ => false };
                app.cells[ci].panes.panes[pi].scale.mode = if is_l { kt_model::ScaleMode.Normal } else { kt_model::ScaleMode.Log };
            }
        },
        AxisTogglePercent => {
            let ci = clamp(hb.arg0, 0, 15);
            let pi = hb.arg1;
            if pi >= 0 && pi < app.cells[ci].panes.pane_count {
                let is_p = match app.cells[ci].panes.panes[pi].scale.mode { Percent => true, _ => false };
                app.cells[ci].panes.panes[pi].scale.mode = if is_p { kt_model::ScaleMode.Normal } else { kt_model::ScaleMode.Percent };
            }
        },
        LegendEditInd => {
            if hb.arg1 >= 0 && hb.arg1 < app.cell_inds.len {
                app.edit_ind_slot = hb.arg1;
                app.overlay = OverlayKind.IndicatorSettings;
            }
        },
        IndParamStep => {
            let slot = app.edit_ind_slot;
            if slot >= 0 && slot < app.cell_inds.len {
                let d = hb.arg1 as f64;
                if hb.arg0 == 0 {
                    app.cell_inds[slot].inst.param0 = clamp(app.cell_inds[slot].inst.param0 + d, 1.0, 500.0);
                } else if hb.arg0 == 1 {
                    let step = if abs(app.cell_inds[slot].inst.param1) <= 5.0 && app.cell_inds[slot].inst.param1 != 0.0 { 0.5 } else { 1.0 };
                    app.cell_inds[slot].inst.param1 = clamp(app.cell_inds[slot].inst.param1 + d * step, 0.0, 500.0);
                } else if hb.arg0 == 2 {
                    app.cell_inds[slot].inst.param2 = clamp(app.cell_inds[slot].inst.param2 + d, 0.0, 500.0);
                }
                ws_recompute_cell_indicators(app, ind_arena, app.cell_inds[slot].cell_idx);
                app.persist_dirty = true;
            }
        },
        IndColorPick => {
            let slot = app.edit_ind_slot;
            if slot >= 0 && slot < app.cell_inds.len {
                app.cell_inds[slot].inst.color0 = kt_theme::categorical_at(hb.arg0);
                ws_recompute_cell_indicators(app, ind_arena, app.cell_inds[slot].cell_idx);
                app.persist_dirty = true;
            }
        },
        DrawingEditText => {
            if drawings.selected_id > 0 {
                app.draw_text_buf.clear();
                for di in 0..drawings.items.len {
                    if drawings.items[di].id == drawings.selected_id {
                        app.draw_text_buf.append(drawings.items[di].text[..]);
                        break;
                    }
                }
                app.overlay = OverlayKind.DrawingTextEdit;
            }
        },
        DrawingTextCommit => {
            if drawings.selected_id > 0 {
                kt_draw::store_push_undo(drawings);
                for di in 0..drawings.items.len {
                    if drawings.items[di].id == drawings.selected_id {
                        kt_model::copy_str64(drawings.items[di].text, app.draw_text_buf[..]);
                        break;
                    }
                }
                app.persist_dirty = true;
            }
            app.overlay = OverlayKind.None;
            ws_toast(app, "Drawing Label Updated");
        },
        SelectCustomTf => {
            let tf = custom_tf_at(hb.arg0);
            var sym_c: u8[..32] = "";
            sym_c.append(app.cells[ac].symbol.ticker[..]);
            ws_load_cell_data(app, ind_arena, ac, sym_c[..], tf, 260);
            app.overlay = OverlayKind.None;
            app.persist_dirty = true;
            ws_toast(app, str("Interval ", tf));
        },
    }
    app.persist_dirty = true;
}

fn ws_add_quick_alert(app: WorkspaceApp&) {
    if app.alerts.len >= 16 { ws_toast(app, "Alert limit reached"); return; }
    let cell = app.cells[app.active_cell];
    let dsl = app.disp_bars[cell.disp_start..(cell.disp_start + cell.disp_len)];
    let p = if dsl.len > 0 { dsl[dsl.len - 1].close * 1.01 } else { 100.0 };
    var al = kt_model::PriceAlert { id: app.next_alert_id, price: p, above: true, active: true, .. };
    app.next_alert_id += 1;
    al.symbol.append(cell.symbol.ticker[..]);
    kt_model::copy_str64(al.note, "Price crossing alert");
    app.alerts.push(al);
    ws_toast(app, "Price Alert Created");
}

// Find which chart cell contains (mx, my), returning index or -1
fn cell_at_point(app: const WorkspaceApp&, mx: f32, my: f32) -> i32 {
    let cnt = ws_cell_count(app);
    for i in 0..cnt {
        let c = app.cells[i];
        if mx >= c.rect_x && mx <= c.rect_x + c.rect_w && my >= c.rect_y && my <= c.rect_y + c.rect_h {
            return i;
        }
    }
    -1
}

// Hit-test drawing anchor handles and bodies in active cell (returns drawing_id, anchor_idx)
fn hit_test_drawings(app: const WorkspaceApp&, drawings: const kt_draw::DrawingStore&, ci: i32, mx: f32, my: f32) -> i64, i32 {
    if drawings.all_hidden || drawings.items.len == 0 { return 0, -1; }
    let b0 = app.cells[ci].panes.panes[0].bounds;
    let sc = app.cells[ci].panes.panes[0].scale;
    let vp = app.cells[ci].viewport;
    let dsl = app.disp_bars[app.cells[ci].disp_start..(app.cells[ci].disp_start + app.cells[ci].disp_len)];
    let iv = app.cells[ci].interval_ms;

    // 1. Selected drawing anchor handles have highest hit priority
    if drawings.selected_id > 0 {
        for i in 0..drawings.items.len {
            let d = drawings.items[i];
            if d.id != drawings.selected_id || !d.visible || d.pane_id != 0 { continue; }
            for a in 0..(d.anchor_count as i64) {
                let l = kt_render::time_to_logical(dsl, iv, d.anchors[a].time_ms);
                let ax = kt_render::logical_to_x(vp, dsl.len, b0.x, b0.data_w, l);
                let ay = kt_render::price_to_y(d.anchors[a].price, sc, b0.y, b0.h);
                if abs(mx - ax) <= 9.0 && abs(my - ay) <= 9.0 { return d.id, a as i32; }
            }
        }
    }

    // 2. Scan all visible drawings top-to-bottom for anchor/segment/bounding-box hit
    var ri = drawings.items.len - 1;
    while ri >= 0 {
        let d = drawings.items[ri];
        if d.visible && d.pane_id == 0 && d.anchor_count >= 1 {
            var pxs: f32[16] = [0.0; 16];
            var pys: f32[16] = [0.0; 16];
            var min_x: f32 = 1e9; var max_x: f32 = -1e9;
            var min_y: f32 = 1e9; var max_y: f32 = -1e9;
            for a in 0..(d.anchor_count as i64) {
                let l = kt_render::time_to_logical(dsl, iv, d.anchors[a].time_ms);
                pxs[a] = kt_render::logical_to_x(vp, dsl.len, b0.x, b0.data_w, l);
                pys[a] = kt_render::price_to_y(d.anchors[a].price, sc, b0.y, b0.h);
                if pxs[a] < min_x { min_x = pxs[a]; }
                if pxs[a] > max_x { max_x = pxs[a]; }
                if pys[a] < min_y { min_y = pys[a]; }
                if pys[a] > max_y { max_y = pys[a]; }
                if abs(mx - pxs[a]) <= 8.0 && abs(my - pys[a]) <= 8.0 { return d.id, a as i32; }
            }
            if d.kind_id[..] == "hline" || d.kind_id[..] == "hray" || d.kind_id[..] == "priceline" {
                if abs(my - pys[0]) <= 7.0 { return d.id, -1; }
            } else if d.kind_id[..] == "vline" {
                if abs(mx - pxs[0]) <= 7.0 { return d.id, -1; }
            } else if d.anchor_count >= 2 {
                // Check segments between consecutive anchors
                for a in 0..((d.anchor_count as i64) - 1) {
                    if kt_draw::point_to_segment_dist(mx, my, pxs[a], pys[a], pxs[a + 1], pys[a + 1]) <= 8.0 {
                        return d.id, -1;
                    }
                }
                // Filled/area drawings (Fib, OB, FVG, Box, Position, Channels) hit inside bounding box
                if mx >= min_x - 4.0 && mx <= max_x + 4.0 && my >= min_y - 4.0 && my <= max_y + 4.0 {
                    return d.id, -1;
                }
            }
        }
        ri -= 1;
    }
    return 0, -1;
}

// Interactive pointer move (crosshair + active drags + synced multi-cell crosshair)
fn ws_on_mouse_move(app: WorkspaceApp&, drawings: kt_draw::DrawingStore&, mx: f32, my: f32, win_w: f32 = 1440.0, win_h: f32 = 900.0) {
    let dx = mx - app.drag_last_x;
    let dy = my - app.drag_last_y;
    app.mouse_x = mx;
    app.mouse_y = my;
    app.hovered_hit = ws_hit_test(app, mx, my);

    if app.drag_mode == 1 {
        let ci = app.drag_cell;
        kt_render::pan_by_dx(app.cells[ci].viewport, app.cells[ci].disp_len, app.cells[ci].panes.panes[0].bounds.data_w, dx);
        app.cells[ci].viewport.vel_bars_per_sec = dx / max(1.0, kt_render::px_per_bar(app.cells[ci].viewport)) * 28.0;
        ws_sync_range_from(app, ci);
        app.drag_last_x = mx; app.drag_last_y = my;
        return;
    }
    if app.drag_mode == 2 {
        kt_render::rescale_manual(app.cells[app.drag_cell].panes.panes[app.drag_pane].scale, dy);
        app.drag_last_x = mx; app.drag_last_y = my;
        return;
    }
    if app.drag_mode == 3 {
        // Horizontal drag on bottom time axis -> immediate 1:1 right-anchored horizontal zoom!
        let ci = app.drag_cell;
        let b0 = app.cells[ci].panes.panes[0].bounds;
        let factor = clamp(1.0 + dx * 0.008, 0.75, 1.35);
        kt_render::zoom_at_x(app.cells[ci].viewport, app.cells[ci].disp_len, b0.x, b0.data_w, b0.x + b0.data_w, factor, true);
        ws_sync_range_from(app, ci);
        app.drag_last_x = mx; app.drag_last_y = my;
        return;
    }
    if app.drag_mode == 4 {
        kt_render::drag_pane_separator(app.cells[app.drag_cell].panes, app.drag_sep_idx, dy);
        app.drag_last_x = mx; app.drag_last_y = my;
        return;
    }
    if app.drag_mode == 5 {
        let left_w: f32 = if app.toolbar_collapsed { 14.0 } else { kt_theme::DRAWING_TOOLBAR_W };
        let dock_w: f32 = match app.side_panel { None => 0.0, _ => app.side_panel_w };
        let grid_w = max(160.0, win_w - left_w - kt_theme::SIDEBAR_W - dock_w);
        ws_resize_tracks(app.col_weights, app.grid_cols, app.drag_sep_idx, dx, grid_w);
        app.drag_last_x = mx; app.drag_last_y = my;
        return;
    }
    if app.drag_mode == 6 {
        let grid_h = max(120.0, win_h - kt_theme::TOPBAR_H - kt_theme::BOTTOMBAR_H);
        ws_resize_tracks(app.row_weights, app.grid_rows, app.drag_sep_idx, dy, grid_h);
        app.drag_last_x = mx; app.drag_last_y = my;
        return;
    }
    if app.drag_mode == 7 || app.drag_mode == 8 {
        let ci = app.drag_cell;
        let b0 = app.cells[ci].panes.panes[0].bounds;
        let sc = app.cells[ci].panes.panes[0].scale;
        let dsl = app.disp_bars[app.cells[ci].disp_start..(app.cells[ci].disp_start + app.cells[ci].disp_len)];
        let iv = app.cells[ci].interval_ms;
        for i in 0..drawings.items.len {
            if drawings.items[i].id != app.drag_draw_id { continue; }
            if app.drag_mode == 8 && app.drag_anchor_idx >= 0 && app.drag_anchor_idx < drawings.items[i].anchor_count {
                let l = kt_render::x_to_logical(app.cells[ci].viewport, dsl.len, b0.x, b0.data_w, mx);
                let t = kt_render::logical_to_time(dsl, iv, l);
                var p = kt_render::y_to_price(my, sc, b0.y, b0.h);
                if dsl.len > 0 {
                    let bi = clamp(floor(l + 0.5) as i64, 0, dsl.len - 1);
                    let bar = dsl[bi];
                    let sp, _ = kt_draw::snap_price_to_bar(
                        bar, p, my,
                        kt_render::price_to_y(bar.open, sc, b0.y, b0.h),
                        kt_render::price_to_y(bar.high, sc, b0.y, b0.h),
                        kt_render::price_to_y(bar.low,  sc, b0.y, b0.h),
                        kt_render::price_to_y(bar.close,sc, b0.y, b0.h),
                        drawings.snap_mode
                    );
                    p = sp;
                }
                drawings.items[i].anchors[app.drag_anchor_idx] = kt_draw::DrawingAnchor { time_ms: t, price: p };
            } else if app.drag_mode == 7 {
                let l0 = kt_render::x_to_logical(app.cells[ci].viewport, dsl.len, b0.x, b0.data_w, app.drag_last_x);
                let l1 = kt_render::x_to_logical(app.cells[ci].viewport, dsl.len, b0.x, b0.data_w, mx);
                let dt = trunc((l1 - l0) * iv) as i64;
                let p0 = kt_render::y_to_price(app.drag_last_y, sc, b0.y, b0.h);
                let p1 = kt_render::y_to_price(my, sc, b0.y, b0.h);
                let dp = p1 - p0;
                for a in 0..(drawings.items[i].anchor_count as i64) {
                    drawings.items[i].anchors[a].time_ms += dt;
                    drawings.items[i].anchors[a].price += dp;
                }
            }
            break;
        }
        app.drag_last_x = mx; app.drag_last_y = my;
        return;
    }
    if app.drag_mode == 9 {
        let ci = app.drag_cell;
        let b0 = app.cells[ci].panes.panes[0].bounds;
        let sc = app.cells[ci].panes.panes[0].scale;
        let np = kt_render::y_to_price(my, sc, b0.y, b0.h);
        if is_finite(np) && np > 0.0 {
            let _ = ws_paper_modify_order(app, app.drag_order_id, np);
        }
        app.drag_last_x = mx; app.drag_last_y = my;
        return;
    }

    let hc, hr = ws_hit_test_grid_splitters(app, mx, my, win_w, win_h);
    app.hover_grid_col_sep = hc;
    app.hover_grid_row_sep = hr;

    // Update live draft drawing endpoint while drawing
    if drawings.is_drawing && drawings.draft.anchor_count >= 2 {
        let ci = app.active_cell;
        let b = app.cells[ci].panes.panes[0].bounds;
        let dsl = app.disp_bars[app.cells[ci].disp_start..(app.cells[ci].disp_start + app.cells[ci].disp_len)];
        let l = kt_render::x_to_logical(app.cells[ci].viewport, dsl.len, b.x, b.data_w, mx);
        let t = kt_render::logical_to_time(dsl, app.cells[ci].interval_ms, l);
        let p = kt_render::y_to_price(my, app.cells[ci].panes.panes[0].scale, b.y, b.h);
        let last_a = drawings.draft.anchor_count - 1;
        drawings.draft.anchors[last_a] = kt_draw::DrawingAnchor { time_ms: t, price: p };
    }

    // Update crosshair across hovered cell (and synced sibling cells!)
    let cnt = ws_cell_count(app);
    for i in 0..cnt {
        app.cells[i].ch_active = false;
        app.cells[i].panes.hovered_sep_idx = -1;
    }
    let has_overlay = match app.overlay { None => false, _ => true };
    if has_overlay { return; }

    let hci = cell_at_point(app, mx, my);
    if hci >= 0 {
        let sep = kt_render::hit_test_pane_separator(app.cells[hci].panes, mx, my);
        app.cells[hci].panes.hovered_sep_idx = sep;

        let b0 = app.cells[hci].panes.panes[0].bounds;
        if mx >= b0.x && mx <= b0.x + b0.data_w && my >= app.cells[hci].rect_y && my <= app.cells[hci].panes.time_axis_y {
            let dsl = app.disp_bars[app.cells[hci].disp_start..(app.cells[hci].disp_start + app.cells[hci].disp_len)];
            let l = kt_render::x_to_logical(app.cells[hci].viewport, dsl.len, b0.x, b0.data_w, mx);
            let bi = clamp((floor(l + 0.5)) as i64, 0, max(0, dsl.len - 1));
            let snapped_x = kt_render::logical_to_x(app.cells[hci].viewport, dsl.len, b0.x, b0.data_w, bi);
            app.cells[hci].ch_active = true;
            app.cells[hci].ch_x = snapped_x;
            app.cells[hci].ch_y = my;
            app.cells[hci].ch_bar_idx = bi;

            if app.sync_crosshair && cnt > 1 && dsl.len > 0 {
                let sync_t = dsl[bi].time;
                for oi in 0..cnt {
                    if oi == hci { continue; }
                    let ob = app.cells[oi].panes.panes[0].bounds;
                    let odsl = app.disp_bars[app.cells[oi].disp_start..(app.cells[oi].disp_start + app.cells[oi].disp_len)];
                    let ol = kt_render::time_to_logical(odsl, app.cells[oi].interval_ms, sync_t);
                    let ox = kt_render::logical_to_x(app.cells[oi].viewport, odsl.len, ob.x, ob.data_w, ol);
                    if ox >= ob.x && ox <= ob.x + ob.data_w {
                        app.cells[oi].ch_active = true;
                        app.cells[oi].ch_x = ox;
                        app.cells[oi].ch_y = -1000.0; // vertical time-sync line only
                        app.cells[oi].ch_bar_idx = clamp(floor(ol + 0.5) as i64, 0, max(0, odsl.len - 1));
                    }
                }
            }
        }
    }
}

fn ws_on_mouse_down(
    app: WorkspaceApp&,
    ind_arena: kt_model::IndicatorArena&,
    drawings: kt_draw::DrawingStore&,
    heatmap: kt_heatmap::HeatmapSurface&,
    mx: f32,
    my: f32,
    button: i32,
    clicks: i32,
    win_w: f32,
    win_h: f32,
) {
    app.mouse_x = mx;
    app.mouse_y = my;
    app.drag_last_x = mx;
    app.drag_last_y = my;

    if button == 3 {
        let ci = cell_at_point(app, mx, my);
        if ci >= 0 {
            app.active_cell = ci;
            app.ctx_menu_x = mx;
            app.ctx_menu_y = my;
            app.overlay = OverlayKind.ContextMenu;
        }
        return;
    }

    let hidx = ws_hit_test(app, mx, my);
    if hidx >= 0 {
        let hb = app.hits[hidx];
        ws_dispatch_hit(app, ind_arena, drawings, heatmap, hb, win_w, win_h);
        return;
    }

    let had_ov = match app.overlay { None => false, _ => true };
    if had_ov {
        app.overlay = OverlayKind.None;
        return;
    }

    // Check multi-chart grid splitters (double-click resets weights to even 1.0)
    let hc, hr = ws_hit_test_grid_splitters(app, mx, my, win_w, win_h);
    if hc >= 0 {
        if clicks >= 2 {
            for i in 0..4 { app.col_weights[i] = 1.0; }
        } else {
            app.drag_mode = 5;
            app.drag_sep_idx = hc;
        }
        return;
    }
    if hr >= 0 {
        if clicks >= 2 {
            for i in 0..4 { app.row_weights[i] = 1.0; }
        } else {
            app.drag_mode = 6;
            app.drag_sep_idx = hr;
        }
        return;
    }

    let ci = cell_at_point(app, mx, my);
    if ci < 0 { return; }
    app.active_cell = ci;

    let sep = kt_render::hit_test_pane_separator(app.cells[ci].panes, mx, my);
    if sep >= 1 {
        app.drag_mode = 4;
        app.drag_cell = ci;
        app.drag_sep_idx = sep as i32;
        app.cells[ci].panes.dragging_sep_idx = sep;
        return;
    }

    let b0 = app.cells[ci].panes.panes[0].bounds;
    if mx > b0.x + b0.data_w {
        let pidx = max(0, kt_render::pane_at_point(app.cells[ci].panes, mx, my));
        if clicks >= 2 {
            app.cells[ci].panes.panes[pidx].scale.manual = false;
        } else {
            app.drag_mode = 2;
            app.drag_cell = ci;
            app.drag_pane = pidx as i32;
        }
        return;
    }
    // Bottom time axis drag-to-zoom (double-click resets fit)
    if my >= app.cells[ci].panes.time_axis_y && my <= app.cells[ci].panes.time_axis_y + app.cells[ci].panes.time_axis_h {
        if clicks >= 2 {
            kt_render::fit_bars(app.cells[ci].viewport, app.cells[ci].disp_len, b0.data_w, 120, 8.0);
            ws_sync_range_from(app, ci);
        } else {
            app.drag_mode = 3;
            app.drag_cell = ci;
        }
        return;
    }

    if drawings.armed_tool.len > 0 {
        let dsl = app.disp_bars[app.cells[ci].disp_start..(app.cells[ci].disp_start + app.cells[ci].disp_len)];
        let l = kt_render::x_to_logical(app.cells[ci].viewport, dsl.len, b0.x, b0.data_w, mx);
        let t = kt_render::logical_to_time(dsl, app.cells[ci].interval_ms, l);
        var p = kt_render::y_to_price(my, app.cells[ci].panes.panes[0].scale, b0.y, b0.h);
        if dsl.len > 0 {
            let bi = clamp(floor(l + 0.5) as i64, 0, dsl.len - 1);
            let bar = dsl[bi];
            let sc = app.cells[ci].panes.panes[0].scale;
            let sp, _ = kt_draw::snap_price_to_bar(
                bar, p, my,
                kt_render::price_to_y(bar.open, sc, b0.y, b0.h),
                kt_render::price_to_y(bar.high, sc, b0.y, b0.h),
                kt_render::price_to_y(bar.low,  sc, b0.y, b0.h),
                kt_render::price_to_y(bar.close,sc, b0.y, b0.h),
                drawings.snap_mode
            );
            p = sp;
        }
        let spec, _ = kt_draw::find_tool_spec(drawings.armed_tool[..]);
        if !drawings.is_drawing {
            var dr = kt_draw::Drawing {
                pane_id: 0,
                anchor_count: if spec.anchors_req == 1 { 1 } else { 2 },
                color: spec.def_color,
                fill_color: spec.def_color,
                visible: true,
                ..
            };
            dr.kind_id.append(drawings.armed_tool[..]);
            dr.anchors[0] = kt_draw::DrawingAnchor { time_ms: t, price: p };
            dr.anchors[1] = kt_draw::DrawingAnchor { time_ms: t, price: p };
            if spec.anchors_req == 1 {
                let id = kt_draw::store_add(drawings, dr);
                if id == 0 { ws_toast(app, "Drawing limit reached"); }
                else { kt_draw::store_select(drawings, id); }
                if !drawings.stay_in_mode { drawings.armed_tool.clear(); }
            } else {
                drawings.draft = dr;
                drawings.is_drawing = true;
            }
        } else {
            let last_i = drawings.draft.anchor_count - 1;
            drawings.draft.anchors[last_i] = kt_draw::DrawingAnchor { time_ms: t, price: p };
            if drawings.draft.anchor_count < spec.anchors_req && drawings.draft.anchor_count < 16 {
                let nxt = drawings.draft.anchor_count;
                drawings.draft.anchors[nxt] = kt_draw::DrawingAnchor { time_ms: t, price: p };
                drawings.draft.anchor_count += 1;
            } else {
                let id = kt_draw::store_add(drawings, drawings.draft);
                if id == 0 { ws_toast(app, "Drawing limit reached"); }
                else { kt_draw::store_select(drawings, id); }
                drawings.is_drawing = false;
                if !drawings.stay_in_mode { drawings.armed_tool.clear(); }
            }
        }
        return;
    }

    // Draggable chart SL/TP/Limit order line handles (drag_mode == 9)
    if ci == app.active_cell && app.order_line_hits.len > 0 {
        for ol in app.order_line_hits {
            if mx >= ol.tag_x && mx <= ol.tag_x + ol.tag_w && abs(my - ol.y) <= 10.0 {
                app.drag_mode = 9;
                app.drag_cell = ci;
                app.drag_order_id = ol.order_id;
                return;
            }
        }
    }

    // Interactive drawing hit-test: select + drag anchor handle or move entire drawing
    let hit_did, hit_anc = hit_test_drawings(app, drawings, ci, mx, my);
    if hit_did > 0 {
        kt_draw::store_select(drawings, hit_did);
        var is_locked = drawings.all_locked;
        for i in 0..drawings.items.len {
            if drawings.items[i].id == hit_did && drawings.items[i].locked { is_locked = true; }
        }
        if !is_locked {
            kt_draw::store_push_undo(drawings);
            app.drag_cell = ci;
            app.drag_draw_id = hit_did;
            app.drag_anchor_idx = hit_anc;
            app.drag_mode = if hit_anc >= 0 { 8 } else { 7 };
        }
        return;
    }

    kt_draw::store_select(drawings, 0);
    app.drag_mode = 1;
    app.drag_cell = ci;
    app.cells[ci].viewport.vel_bars_per_sec = 0.0;
}

fn ws_on_mouse_up(app: WorkspaceApp&) {
    if app.drag_mode == 4 {
        app.cells[app.drag_cell].panes.dragging_sep_idx = -1;
    }
    if app.drag_mode == 9 && app.journal_path.len > 0 {
        var acc = kt_exec::PaperAccount { .. };
        ws_paper_to_acc(app, acc);
        let _ = kt_store::save_paper_account_atomic(app.journal_path[..], acc);
    }
    app.drag_mode = 0;
}

fn ws_on_wheel(app: WorkspaceApp&, dx: f32, dy: f32, shift: bool = false) {
    // Scroll active popovers (IndicatorPicker / DrawingFlyout) smoothly with wheel
    let is_ind = match app.overlay { IndicatorPicker => true, _ => false };
    if is_ind && app.ind_cat_idx != 9 {
        let step: i64 = if dy > 0.0 { -2 } else if dy < 0.0 { 2 } else { 0 };
        app.ind_scroll = max(0, app.ind_scroll + step);
        return;
    }
    let is_fly = match app.overlay { DrawingFlyout => true, _ => false };
    if is_fly {
        let step: i64 = if dy > 0.0 { -2 } else if dy < 0.0 { 2 } else { 0 };
        app.flyout_scroll = max(0, app.flyout_scroll + step);
        return;
    }

    // Scroll active side panel dock if pointer is over it
    let has_dock = match app.side_panel { None => false, _ => true };
    if has_dock && app.mouse_x >= (app.cells[0].rect_x + app.cells[0].rect_w) && cell_at_point(app, app.mouse_x, app.mouse_y) < 0 {
        let step: i64 = if dy > 0.0 { -1 } else if dy < 0.0 { 1 } else { 0 };
        app.side_scroll = clamp(app.side_scroll + step, 0, 24);
        return;
    }

    let ci = cell_at_point(app, app.mouse_x, app.mouse_y);
    if ci < 0 { return; }
    let b0 = app.cells[ci].panes.panes[0].bounds;
    if shift && abs(dy) > 0.001 {
        kt_render::pan_by_dx(app.cells[ci].viewport, app.cells[ci].disp_len, b0.data_w, dy * 28.0);
        ws_sync_range_from(app, ci);
        return;
    }
    if abs(dy) > 0.001 {
        let factor = if dy > 0.0 { 1.12 as f32 } else { 0.89 as f32 };
        kt_render::zoom_at_x(app.cells[ci].viewport, app.cells[ci].disp_len, b0.x, b0.data_w, app.mouse_x, factor, false);
        ws_sync_range_from(app, ci);
    }
    if abs(dx) > 0.001 {
        kt_render::pan_by_dx(app.cells[ci].viewport, app.cells[ci].disp_len, b0.data_w, -dx * 16.0);
        ws_sync_range_from(app, ci);
    }
}

// Interactive keyboard text input for Symbol Search, Indicator Search & Pine Script Editor
fn ws_on_text_input(app: WorkspaceApp&, cp: u32) {
    if cp < 32 || cp >= 127 { return; }
    let ch = cp as u8;
    let is_sym = match app.overlay { SymbolPicker => true, _ => false };
    let is_ind = match app.overlay { IndicatorPicker => true, _ => false };
    if is_sym || (is_ind && app.ind_cat_idx != 9) {
        if app.search_query.len < 63 {
            app.search_query.push(ch);
            app.ind_scroll = 0;
        }
        return;
    }
    if is_ind && app.ind_cat_idx == 9 {
        if app.script_editor_buf.len < 4090 {
            app.script_editor_buf.push(ch);
        }
        return;
    }
    let is_dtxt = match app.overlay { DrawingTextEdit => true, _ => false };
    if is_dtxt && app.draw_text_buf.len < 63 {
        app.draw_text_buf.push(ch);
    }
}

fn ws_on_key_down(
    app: WorkspaceApp&,
    drawings: kt_draw::DrawingStore&,
    key: const u8[:],
    ctrl_or_meta: bool,
    alt: bool,
    win_w: f32,
    win_h: f32,
    shift: bool = false,
) {
    let ac = app.active_cell;
    if key == "Escape" {
        app.overlay = OverlayKind.None;
        drawings.armed_tool.clear();
        drawings.is_drawing = false;
        kt_draw::store_select(drawings, 0);
        return;
    }

    // Handle Backspace / Return while typing in SymbolPicker, IndicatorPicker, or Pine Script Editor
    let is_sym = match app.overlay { SymbolPicker => true, _ => false };
    let is_ind = match app.overlay { IndicatorPicker => true, _ => false };
    if is_sym || (is_ind && app.ind_cat_idx != 9) {
        if key == "Backspace" && app.search_query.len > 0 {
            app.search_query.resize(app.search_query.len - 1);
            app.ind_scroll = 0;
        }
        return;
    }
    if is_ind && app.ind_cat_idx == 9 {
        if key == "Backspace" && app.script_editor_buf.len > 0 {
            app.script_editor_buf.resize(app.script_editor_buf.len - 1);
        } else if (key == "Return" || key == "Enter") && app.script_editor_buf.len < 4090 {
            app.script_editor_buf.push('\n');
        }
        return;
    }
    let is_dtxt = match app.overlay { DrawingTextEdit => true, _ => false };
    if is_dtxt {
        if key == "Backspace" && app.draw_text_buf.len > 0 {
            app.draw_text_buf.resize(app.draw_text_buf.len - 1);
        } else if key == "Return" || key == "Enter" {
            if drawings.selected_id > 0 {
                kt_draw::store_push_undo(drawings);
                for di in 0..drawings.items.len {
                    if drawings.items[di].id == drawings.selected_id {
                        kt_model::copy_str64(drawings.items[di].text, app.draw_text_buf[..]);
                        break;
                    }
                }
                app.persist_dirty = true;
            }
            app.overlay = OverlayKind.None;
        }
        return;
    }

    if ctrl_or_meta && shift && (key == "Z" || key == "z") {
        let _ = kt_draw::store_redo(drawings);
        return;
    }
    if ctrl_or_meta && (key == "Z" || key == "z") {
        let _ = kt_draw::store_undo(drawings);
        return;
    }
    if ctrl_or_meta && (key == "Y" || key == "y") {
        let _ = kt_draw::store_redo(drawings);
        return;
    }
    if ctrl_or_meta && (key == "S" || key == "s") {
        app.screenshot_req = true;
        ws_toast(app, "Saved PNG Screenshot");
        return;
    }
    if alt && (key == "T" || key == "t") { drawings.armed_tool.clear(); drawings.armed_tool.append("trendline"); return; }
    if alt && (key == "H" || key == "h") { drawings.armed_tool.clear(); drawings.armed_tool.append("hline"); return; }
    if alt && (key == "V" || key == "v") { drawings.armed_tool.clear(); drawings.armed_tool.append("vline"); return; }
    if alt && (key == "F" || key == "f") { drawings.armed_tool.clear(); drawings.armed_tool.append("fibretracement"); return; }
    if alt && (key == "R" || key == "r") {
        app.cells[ac].panes.panes[0].scale.manual = false;
        let dw = app.cells[ac].panes.panes[0].bounds.data_w;
        kt_render::fit_bars(app.cells[ac].viewport, app.cells[ac].disp_len, dw, 120, 8.0);
        ws_sync_range_from(app, ac);
        return;
    }
    if key == "Slash" || key == "/" {
        if shift {
            app.overlay = OverlayKind.ShortcutsModal;
        } else {
            app.search_query.clear();
            app.overlay = OverlayKind.SymbolPicker;
        }
        return;
    }
    if key == "L" || key == "l" {
        let is_l = match app.cells[ac].panes.panes[0].scale.mode { Log => true, _ => false };
        app.cells[ac].panes.panes[0].scale.mode = if is_l { kt_model::ScaleMode.Normal } else { kt_model::ScaleMode.Log };
        return;
    }
    if key == "Space" && app.replay.active {
        app.replay.playing = !app.replay.playing;
        return;
    }
    if key == "Left" && !app.replay.active {
        let b0 = app.cells[ac].panes.panes[0].bounds;
        kt_render::pan_by_dx(app.cells[ac].viewport, app.cells[ac].disp_len, b0.data_w, 42.0);
        ws_sync_range_from(app, ac);
        return;
    }
    if key == "Right" && !app.replay.active {
        let b0 = app.cells[ac].panes.panes[0].bounds;
        kt_render::pan_by_dx(app.cells[ac].viewport, app.cells[ac].disp_len, b0.data_w, -42.0);
        ws_sync_range_from(app, ac);
        return;
    }
    if key == "Equals" || key == "+" || key == "=" {
        let b0 = app.cells[ac].panes.panes[0].bounds;
        kt_render::zoom_at_x(app.cells[ac].viewport, app.cells[ac].disp_len, b0.x, b0.data_w, b0.x + b0.data_w * 0.5, 1.18, false);
        ws_sync_range_from(app, ac);
        return;
    }
    if key == "Minus" || key == "-" {
        let b0 = app.cells[ac].panes.panes[0].bounds;
        kt_render::zoom_at_x(app.cells[ac].viewport, app.cells[ac].disp_len, b0.x, b0.data_w, b0.x + b0.data_w * 0.5, 0.85, false);
        ws_sync_range_from(app, ac);
        return;
    }
    if key == "Delete" || key == "Backspace" {
        if drawings.selected_id > 0 {
            let _ = kt_draw::store_remove(drawings, drawings.selected_id);
        }
        return;
    }
    let _ = win_w; let _ = win_h;
}

// Extended key handler with ind_arena access for Enter-to-pick in modals & R/Left/Right Replay shortcuts
fn ws_on_key_down_full(
    app: WorkspaceApp&,
    ind_arena: kt_model::IndicatorArena&,
    drawings: kt_draw::DrawingStore&,
    key: const u8[:],
    ctrl_or_meta: bool,
    alt: bool,
    shift: bool,
    win_w: f32,
    win_h: f32,
) {
    let ac = app.active_cell;
    let is_sym = match app.overlay { SymbolPicker => true, _ => false };
    let is_ind = match app.overlay { IndicatorPicker => true, _ => false };
    if is_sym && (key == "Return" || key == "Enter") {
        // Load formula expression directly (e.g. ETHUSDT/BTCUSDT), top watchlist match, or custom ticker
        var matched_sym: u8[..32] = "";
        if !kt_model::is_formula_symbol(app.search_query[..]) {
            for s in app.watchlist {
                if app.search_query.len == 0 || contains_icase(s.ticker[..], app.search_query[..]) || contains_icase(s.description[..], app.search_query[..]) {
                    matched_sym.append(s.ticker[..]);
                    break;
                }
            }
        }
        if matched_sym.len == 0 && app.search_query.len > 0 {
            // Uppercase typed custom ticker (e.g., "dogeusdt" -> "DOGEUSDT")
            for k in 0..min(app.search_query.len, 32) {
                var c = app.search_query[k];
                if c >= 'a' && c <= 'z' { c = c - 32; }
                matched_sym.push(c);
            }
        }
        if matched_sym.len > 0 {
            if app.sync_symbol {
                let cnt = ws_cell_count(app);
                for i in 0..cnt {
                    var tf_c: u8[..16] = "";
                    tf_c.append(app.cells[i].timeframe[..]);
                    ws_load_cell_data(app, ind_arena, i, matched_sym[..], tf_c[..], 260);
                }
            } else {
                var tf_c: u8[..16] = "";
                tf_c.append(app.cells[ac].timeframe[..]);
                ws_load_cell_data(app, ind_arena, ac, matched_sym[..], tf_c[..], 260);
            }
            app.overlay = OverlayKind.None;
            ws_toast(app, str("Loaded ", matched_sym[..]));
        }
        return;
    }
    if is_ind && app.ind_cat_idx != 9 && (key == "Return" || key == "Enter") {
        let cats: (const u8[:])[10] = [
            "All", "Built-ins", "Averages", "Bands", "Oscillators",
            "Trend", "Volatility", "Volume", "Overlays", "Pine Script",
        ];
        let sel_cat = cats[app.ind_cat_idx];
        for sp in app.ind_catalog {
            if app.ind_cat_idx > 0 && sp.category[..] != sel_cat { continue; }
            if app.search_query.len > 0 && !contains_icase(sp.name[..], app.search_query[..]) && !contains_icase(sp.id[..], app.search_query[..]) { continue; }
            ws_add_indicator_to_cell(app, ind_arena, ac, sp.id[..]);
            app.overlay = OverlayKind.None;
            ws_toast(app, str("Added ", sp.name[..]));
            return;
        }
        return;
    }
    let no_ov = match app.overlay { None => true, _ => false };
    if no_ov && !ctrl_or_meta && !alt && (key == "R" || key == "r") {
        if app.replay.active {
            kt_replay::replay_exit(app.replay);
            ws_recompute_cell_indicators(app, ind_arena, ac);
            ws_toast(app, "Exited Replay");
        } else {
            let total = app.cells[ac].bars_len;
            kt_replay::replay_enter(app.replay, total, max(20, (total * 2) / 3));
            ws_recompute_cell_indicators(app, ind_arena, ac);
            kt_render::fit_bars(app.cells[ac].viewport, app.cells[ac].disp_len, app.cells[ac].panes.panes[0].bounds.data_w, 120, 10.0);
            ws_toast(app, "Bar Replay Active");
        }
        return;
    }
    if no_ov && app.replay.active && key == "Right" {
        if kt_replay::replay_step_forward(app.replay) {
            ws_recompute_cell_indicators(app, ind_arena, ac);
            ws_paper_step_active_bar(app);
        }
        return;
    }
    if no_ov && app.replay.active && key == "Left" {
        if kt_replay::replay_step_back(app.replay) { ws_recompute_cell_indicators(app, ind_arena, ac); }
        return;
    }
    ws_on_key_down(app, drawings, key, ctrl_or_meta, alt, win_w, win_h, shift);
}

// Step per-frame animations, replay playback, live countdown/refresh & toast decay
fn ws_step_frame(app: WorkspaceApp&, ind_arena: kt_model::IndicatorArena&, dt_sec: f32) -> bool {
    var dirty = false;
    app.anim_clock += dt_sec;
    let cnt = ws_cell_count(app);
    for i in 0..cnt {
        let dw = app.cells[i].panes.panes[0].bounds.data_w;
        if kt_render::step_viewport_anim(app.cells[i].viewport, app.cells[i].disp_len, dw, dt_sec) {
            if i == app.active_cell { ws_sync_range_from(app, i); }
            dirty = true;
        }
    }
    if app.replay.active && kt_replay::replay_tick(app.replay, dt_sec) {
        ws_recompute_cell_indicators(app, ind_arena, app.active_cell);
        ws_paper_step_active_bar(app);
        dirty = true;
    }
    if app.live_mode {
        let now_s = app.now_epoch_ms / 1000;
        let ac = app.active_cell;
        let bar_s = max(60, app.cells[ac].interval_ms / 1000);
        let rem = bar_s - (now_s % bar_s);
        if rem != app.countdown_sec {
            app.countdown_sec = rem;
            dirty = true;
        }
        app.live_poll_accum += dt_sec;
        if !app.replay.active && app.live_poll_accum >= 15.0 {
            app.live_poll_accum = 0.0;
            var sym_c: u8[..32] = "";
            sym_c.append(app.cells[ac].symbol.ticker[..]);
            var tf_c: u8[..16] = "";
            tf_c.append(app.cells[ac].timeframe[..]);
            let prev_vp = app.cells[ac].viewport;
            ws_load_cell_data(app, ind_arena, ac, sym_c[..], tf_c[..], 260);
            app.cells[ac].viewport = prev_vp;
            dirty = true;
        }
    }
    // Automatic left-edge historical scrollback pagination when user pans near start of loaded bars
    let ac_sb = app.active_cell;
    app.scroll_retry_sec = max(0.0, app.scroll_retry_sec - dt_sec);
    if app.scroll_retry_sec <= 0.0 && app.drag_mode == 0 && !app.replay.active && app.cells[ac_sb].disp_len > 0 && app.cells[ac_sb].bars_len < 2000 {
        let vi0, _ = kt_render::visible_bar_range(app.cells[ac_sb].viewport, app.cells[ac_sb].disp_len, app.cells[ac_sb].panes.panes[0].bounds.data_w);
        if vi0 <= 2 {
            let added = ws_prepend_older_bars(app, ind_arena, ac_sb, 120);
            if added > 0 { dirty = true; }
            else if app.live_mode { app.scroll_retry_sec = 15.0; }
        }
    }
    if app.toast_ttl > 0.0 {
        app.toast_ttl = max(0.0, app.toast_ttl - dt_sec);
        dirty = true;
    }
    dirty
}

// Pump real-time WebSocket stream into active cell when connected
fn ws_pump_live_stream(app: WorkspaceApp&, ind_arena: kt_model::IndicatorArena&, stream: kt_data::WsKlineStream&) -> bool {
    let active = app.cells[app.active_cell];
    let eligible = app.live_mode && active.source_label[..] == "BINANCE LIVE";
    if stream.connected && (!eligible || stream.symbol[..] != active.symbol.ticker[..] ||
                            stream.timeframe[..] != active.timeframe[..]) {
        kt_data::ws_stream_close(stream);
        app.stream_retry_ns = 0;
    }
    if !eligible { return false; }
    if !stream.connected {
        if time::monotonic_ns() < app.stream_retry_ns { return false; }
        if !kt_data::ws_stream_connect(stream, active.symbol.ticker[..], active.timeframe[..]) {
            app.stream_retry_ns = time::monotonic_ns() + 15000000000;
            return false;
        }
    }
    var ws_bar = kt_model::OHLCV { .. };
    var ws_closed = false;
    let wrc = kt_data::ws_stream_poll(stream, ws_bar, ws_closed);
    if wrc < 0 { app.stream_retry_ns = time::monotonic_ns() + 15000000000; }
    if wrc == 1 && ws_apply_live_kline(app, ind_arena, app.active_cell, ws_bar) {
        app.live_poll_accum = 0.0;
        return true;
    }
    false
}
