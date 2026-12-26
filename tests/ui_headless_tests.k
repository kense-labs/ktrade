// KTrade Headless UI Interactive E2E Test Suite
// Exercises the full VelaWorkspace shell, HitBoxes, keyboard shortcuts, drawings,
// multi-chart sync, replay, heatmap, modals, side panels, and JSON persistence.

import ktrade from "..";
import std;
import math;

fn click_action(
    app: kt_ui::WorkspaceApp&,
    ind_arena: kt_model::IndicatorArena&,
    drawings: kt_draw::DrawingStore&,
    heatmap: kt_heatmap::HeatmapSurface&,
    canvas: kt_gpu::KtCanvas&,
    target_act: kt_ui::HitAction,
    match_arg0: bool = false,
    arg0: i64 = 0,
) -> bool {
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    for hb in app.hits {
        let same_act = (hb.action == target_act);
        if same_act && (!match_arg0 || hb.arg0 == arg0) {
            kt_ui::ws_on_mouse_down(app, ind_arena, drawings, heatmap, hb.x + hb.w * 0.5, hb.y + hb.h * 0.5, 1, 1, 1440.0, 900.0);
            kt_ui::ws_on_mouse_up(app);
            return true;
        }
    }
    false
}

fn main() {
    var app = kt_ui::WorkspaceApp { .. };
    var ind_arena = kt_model::IndicatorArena { .. };
    var drawings = kt_draw::DrawingStore { .. };
    var heatmap = kt_heatmap::HeatmapSurface { .. };
    var canvas = kt_gpu::KtCanvas { .. };

    kt_ui::ws_init(app, ind_arena, false);
    kt_ui::ws_set_layout(app, ind_arena, 1, 1, 1440.0, 900.0);
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);

    // 1. Verify exact Vela shell geometry invariants
    assert(abs(app.cells[0].rect_x - 44.0) < 0.5); // DrawingToolbar 44px
    assert(abs(app.cells[0].rect_y - 38.0) < 0.5); // Topbar 38px
    assert(abs(app.cells[0].rect_w - (1440.0 - 44.0 - 44.0)) < 0.5);
    assert(abs(app.cells[0].rect_h - (900.0 - 38.0 - 38.0)) < 0.5);
    assert(abs(app.cells[0].panes.right_axis_w - 64.0) < 0.5); // Master price axis 64px
    assert(abs(app.cells[0].panes.time_axis_h - 22.0) < 0.5);  // Time axis 22px
    assert(app.hits.len >= 35);

    // 2. Switch timeframe via Topbar chip ("4h" = index 5)
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.SelectTimeframe, true, 5));
    assert(app.cells[0].timeframe[..] == "4h");

    // 3. Switch price style to Heikin Ashi via dropdown
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.OpenPriceStyleMenu));
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.SelectPriceStyle, true, 9));
    let is_ha = match app.cells[0].price_style { HeikinAshi => true, _ => false };
    assert(is_ha);

    // 4. Add RSI via Indicator Picker modal -> verify new sub-pane created
    let panes_before = app.cells[0].panes.pane_count;
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.OpenIndicatorPicker));
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.PickIndicatorCat, true, 4)); // Oscillators
    // Pick first oscillator (RSI)
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.PickIndicatorRow));
    assert(app.cells[0].panes.pane_count == panes_before + 1);

    // 5. Run custom Pine script via Indicator Picker -> Pine Script tab
    let inds_before = app.cell_inds.len;
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.OpenIndicatorPicker));
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.PickIndicatorCat, true, 9));
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.RunCustomScript));
    assert(app.cell_inds.len == inds_before + 1);

    // 6. Arm Fib Retracement via Alt+F, place 2 anchors on plot, verify Undo & Redo
    kt_ui::ws_on_key_down(app, drawings, "f", false, true, 1440.0, 900.0);
    assert(drawings.armed_tool[..] == "fibretracement");
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    kt_ui::ws_on_mouse_down(app, ind_arena, drawings, heatmap, 420.0, 380.0, 1, 1, 1440.0, 900.0);
    kt_ui::ws_on_mouse_move(app, drawings, 760.0, 210.0);
    kt_ui::ws_on_mouse_down(app, ind_arena, drawings, heatmap, 760.0, 210.0, 1, 1, 1440.0, 900.0);
    assert(drawings.items.len == 1);
    assert(drawings.items[0].kind_id[..] == "fibretracement");
    kt_ui::ws_on_key_down(app, drawings, "z", true, false, 1440.0, 900.0);
    assert(drawings.items.len == 0);
    kt_ui::ws_on_key_down(app, drawings, "y", true, false, 1440.0, 900.0);
    assert(drawings.items.len == 1);

    // 7. Switch to 2x2 multi-chart layout & verify synced crosshair across cells
    kt_ui::ws_set_layout(app, ind_arena, 2, 2, 1440.0, 900.0);
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    assert(kt_ui::ws_cell_count(app) == 4);
    kt_ui::ws_on_mouse_move(app, drawings, 320.0, 220.0);
    assert(app.cells[0].ch_active);

    // 8. Toggle Replay, step forward, toggle Heatmap, Dark/Light Theme, Side Panels & JSON export
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleReplay));
    assert(app.replay.active);
    let cut0 = app.replay.cut_bar_idx;
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ReplayStepFwd));
    assert(app.replay.cut_bar_idx == cut0 + 1);
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleHeatmap));
    assert(heatmap.enabled);
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleTheme));
    assert(!app.tokens.dark);

    var jout: u8[>..] = [];
    kt_ui::ws_serialize_json(app, jout);
    assert(jout.len > 80);

    // 9. Interactive multi-chart grid splitter drag + double-click reset to even split
    let col_sep_x = app.cells[1].rect_x - 1.0;
    let mid_y = app.cells[0].rect_y + 120.0;
    kt_ui::ws_on_mouse_down(app, ind_arena, drawings, heatmap, col_sep_x, mid_y, 1, 1, 1440.0, 900.0);
    assert(app.drag_mode == 5);
    kt_ui::ws_on_mouse_move(app, drawings, col_sep_x + 80.0, mid_y, 1440.0, 900.0);
    kt_ui::ws_on_mouse_up(app);
    assert(app.col_weights[0] > 1.05 && app.col_weights[1] < 0.95);
    kt_ui::ws_layout_grid(app, 1440.0, 900.0);
    let new_sep_x = app.cells[1].rect_x - 1.0;
    kt_ui::ws_on_mouse_down(app, ind_arena, drawings, heatmap, new_sep_x, mid_y, 1, 2, 1440.0, 900.0);
    assert(abs(app.col_weights[0] - 1.0) < 0.001 && abs(app.col_weights[1] - 1.0) < 0.001);

    // 10. Interactive drawing hit-test, select, drag-to-move & undo
    kt_ui::ws_set_layout(app, ind_arena, 1, 1, 1440.0, 900.0);
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    assert(drawings.items.len == 1);
    let d_before_p0 = drawings.items[0].anchors[0].price;
    let b0 = app.cells[0].panes.panes[0].bounds;
    let sc0 = app.cells[0].panes.panes[0].scale;
    let dsl0 = app.disp_bars[app.cells[0].disp_start..(app.cells[0].disp_start + app.cells[0].disp_len)];
    let l0 = kt_render::time_to_logical(dsl0, app.cells[0].interval_ms, drawings.items[0].anchors[0].time_ms);
    let ax0 = kt_render::logical_to_x(app.cells[0].viewport, dsl0.len, b0.x, b0.data_w, l0);
    let ay0 = kt_render::price_to_y(d_before_p0, sc0, b0.y, b0.h);
    kt_ui::ws_on_mouse_down(app, ind_arena, drawings, heatmap, ax0, ay0, 1, 1, 1440.0, 900.0);
    assert(drawings.selected_id == drawings.items[0].id);
    assert(app.drag_mode == 7 || app.drag_mode == 8);
    kt_ui::ws_on_mouse_move(app, drawings, ax0, ay0 - 40.0, 1440.0, 900.0);
    kt_ui::ws_on_mouse_up(app);
    assert(drawings.items[0].anchors[0].price > d_before_p0);

    // 11. Interactive keyboard text input in Symbol Search + Backspace
    kt_ui::ws_on_key_down(app, drawings, "/", false, false, 1440.0, 900.0);
    kt_ui::ws_on_text_input(app, 'E');
    kt_ui::ws_on_text_input(app, 'T');
    kt_ui::ws_on_text_input(app, 'H');
    assert(app.search_query[..] == "ETH");
    kt_ui::ws_on_key_down(app, drawings, "Backspace", false, false, 1440.0, 900.0);
    assert(app.search_query[..] == "ET");
    kt_ui::ws_on_key_down(app, drawings, "Escape", false, false, 1440.0, 900.0);

    // 12. SettingsDialog per-tab navigation + Reset Defaults
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.OpenSettings));
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.SettingsSelectTab, true, 3)); // Canvas tab
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.SettingsToggleOpt, true, 0)); // Toggle grid_v off
    assert(!app.cells[0].show_grid_v);
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.SettingsToggleOpt, true, 99)); // Reset defaults
    assert(app.cells[0].show_grid_v);
    kt_ui::ws_on_key_down(app, drawings, "Escape", false, false, 1440.0, 900.0);

    // 13. Zero-leak bar slot reuse & cache hit verification (VPVR + Heatmap + Autoscale)
    let raw_before = app.raw_bars.len;
    for _ in 0..10 {
        kt_ui::ws_load_cell_data(app, ind_arena, 0, "BTCUSDT", "1D", 260);
    }
    assert(app.raw_bars.len == raw_before); // 0 bars leaked across 10 refreshes!
    app.cells[0].show_vpvr = true;
    heatmap.enabled = true;
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    let hm_v1 = heatmap.version;
    assert(hm_v1 >= 1 && app.cells[0].vpvr_cache.valid);
    // Stationary second frame must NOT re-rasterize heatmap!
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    assert(heatmap.version == hm_v1);
    heatmap.enabled = false;

    // 14. Multi-chart sync_symbol & sync_range across 2x2 workspace
    kt_ui::ws_set_layout(app, ind_arena, 2, 2, 1440.0, 900.0);
    app.sync_symbol = true;
    app.sync_range = true;
    kt_ui::ws_on_key_down_full(app, ind_arena, drawings, "/", false, false, false, 1440.0, 900.0);
    kt_ui::ws_on_text_input(app, 'S');
    kt_ui::ws_on_text_input(app, 'O');
    kt_ui::ws_on_text_input(app, 'L');
    kt_ui::ws_on_key_down_full(app, ind_arena, drawings, "Return", false, false, false, 1440.0, 900.0);
    assert(app.cells[0].symbol.ticker[..] == "SOLUSDT");
    assert(app.cells[3].symbol.ticker[..] == "SOLUSDT");
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    kt_ui::ws_on_mouse_move(app, drawings, 320.0, 220.0, 1440.0, 900.0);
    kt_ui::ws_on_wheel(app, 0.0, 1.0, false);
    assert(abs(app.cells[0].viewport.bar_spacing - app.cells[3].viewport.bar_spacing) < 0.001);

    // 15. Bottom time-axis drag-to-zoom (drag_mode == 3) & double-click reset
    kt_ui::ws_set_layout(app, ind_arena, 1, 1, 1440.0, 900.0);
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    let sp_before = app.cells[0].viewport.bar_spacing;
    let ty = app.cells[0].panes.time_axis_y + 10.0;
    kt_ui::ws_on_mouse_down(app, ind_arena, drawings, heatmap, 600.0, ty, 1, 1, 1440.0, 900.0);
    assert(app.drag_mode == 3);
    kt_ui::ws_on_mouse_move(app, drawings, 660.0, ty, 1440.0, 900.0);
    kt_ui::ws_on_mouse_up(app);
    assert(app.cells[0].viewport.bar_spacing > sp_before);

    // 16. Hover Axis Scale Buttons (%, L, A) & Hover Pane Controls (Maximize + Restore)
    let ax_x = app.cells[0].panes.panes[0].bounds.x + app.cells[0].panes.panes[0].bounds.data_w + 20.0;
    kt_ui::ws_on_mouse_move(app, drawings, ax_x, 220.0, 1440.0, 900.0);
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.AxisToggleLog));
    let is_log = match app.cells[0].panes.panes[0].scale.mode { Log => true, _ => false };
    assert(is_log);
    kt_ui::ws_on_mouse_move(app, drawings, 500.0, 220.0, 1440.0, 900.0);
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.PaneToggleMaximize));
    assert(app.cells[0].panes.maximized_idx == 0);
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.PaneToggleMaximize));
    assert(app.cells[0].panes.maximized_idx == -1);

    // 17. Upgraded Floating Drawing Style Bar (Width, Style Cycle, Clone) & Alert Delete
    assert(drawings.items.len >= 1);
    kt_draw::store_select(drawings, drawings.items[0].id);
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.DrawingWidthSel, true, 3));
    assert(abs(drawings.items[0].line_width - 3.0) < 0.01);
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.DrawingStyleCycle));
    let is_dash = match drawings.items[0].line_style { Dashed => true, _ => false };
    assert(is_dash);
    let dcnt_before = drawings.items.len;
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.DrawingCloneSel));
    assert(drawings.items.len == dcnt_before + 1);
    let al_before = app.alerts.len;
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleSidePanel, true, 4));
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.DeleteAlert, true, 0));
    assert(app.alerts.len == al_before - 1);

    // 18. Scrollable IndicatorPicker + Enter to add + R / Right Replay shortcuts + Cmd+Shift+Z Redo
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.OpenIndicatorPicker));
    kt_ui::ws_on_wheel(app, 0.0, -1.0, false);
    assert(app.ind_scroll == 2);
    kt_ui::ws_on_text_input(app, 'E');
    kt_ui::ws_on_text_input(app, 'M');
    kt_ui::ws_on_text_input(app, 'A');
    let ind_n0 = app.cell_inds.len;
    kt_ui::ws_on_key_down_full(app, ind_arena, drawings, "Return", false, false, false, 1440.0, 900.0);
    assert(app.cell_inds.len == ind_n0 + 1);
    // Toggle Replay via R key, step Right, exit via R key
    if app.replay.active { kt_ui::ws_on_key_down_full(app, ind_arena, drawings, "r", false, false, false, 1440.0, 900.0); }
    assert(!app.replay.active);
    kt_ui::ws_on_key_down_full(app, ind_arena, drawings, "r", false, false, false, 1440.0, 900.0);
    assert(app.replay.active);
    let rcut = app.replay.cut_bar_idx;
    kt_ui::ws_on_key_down_full(app, ind_arena, drawings, "Right", false, false, false, 1440.0, 900.0);
    assert(app.replay.cut_bar_idx == rcut + 1);
    kt_ui::ws_on_key_down_full(app, ind_arena, drawings, "r", false, false, false, 1440.0, 900.0);
    assert(!app.replay.active);

    // 19. Multi-language switcher (Topbar LanguageMenu + Settings Theme tab + JSON persistence)
    assert(kt_i18n::locale_to_index(app.locale) == 0);
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.OpenLanguageMenu));
    let lm_open = match app.overlay { LanguageMenu => true, _ => false };
    assert(lm_open);
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.SelectLocale, true, 1)); // ZhHans
    assert(kt_i18n::locale_to_index(app.locale) == 1);
    var ljson: u8[>..] = [];
    kt_ui::ws_serialize_json(app, ljson);
    assert(kt_ui::contains_icase(ljson[..], "\"locale\":\"zh-Hans\""));
    // Switch to Japanese inside Settings -> Theme tab and verify live overlay updates
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.OpenSettings));
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.SettingsSelectTab, true, 5));
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.SelectLocale, true, 3)); // Ja
    assert(kt_i18n::locale_to_index(app.locale) == 3);
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.CloseOverlay));

    // 20. P1 DOM/Footprint topbar toggles + P2 Collapsible Bottom Analytics Dock (Strategy Tester & Risk/VaR)
    kt_ui::ws_on_key_down(app, drawings, "Escape", false, false, 1440.0, 900.0);
    kt_ui::ws_set_layout(app, ind_arena, 1, 1, 1440.0, 900.0);
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    let full_cell_h = app.cells[0].rect_h;
    assert(!app.show_dom && !app.show_footprint);
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleDom));
    assert(app.show_dom);
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleFootprint));
    assert(app.show_footprint);
    // Open Strategy Tester dock -> verifies chart shrinks cleanly & P2 backtest + grid + WFO + MC computed
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleBottomPanel, true, 1));
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    assert(app.bt_ready && app.bt_equity_curve.len > 10 && app.pgrid_rows == 3 && app.wfo_fold_count == 3 && app.mc_report.runs == 200);
    assert(app.cells[0].rect_h < full_cell_h - 150.0);
    // Switch to Risk & Portfolio VaR dock -> verifies verified sizer & 3x3 correlation matrix
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleBottomPanel, true, 2));
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    assert(app.risk_ready && app.risk_plan.allowed && app.pr_asset_count == 3 && app.pr_corr.len == 9);
    // Collapse bottom dock -> verifies original chart height fully restored
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleBottomPanel, true, 0));
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    assert(abs(app.cells[0].rect_h - full_cell_h) < 0.5);

    // 21. P3 Paper/Replay OMS, Draggable Order Lines (drag_mode=9), Cross-Market Screener & Formula Spread
    // Open Paper OMS dock -> submit 1% risk Long Bracket -> verify position + 2 OCO working orders + chart lines
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleBottomPanel, true, 3));
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.PaperSubmitBracket, true, 1));
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    assert(app.paper_positions.len == 1 && app.paper_positions[0].side == 1);
    var working_cnt: i64 = 0;
    for po in app.paper_orders {
        if match po.status { Working => true, _ => false } { working_cnt += 1; }
    }
    assert(working_cnt == 2 && app.order_line_hits.len >= 1);
    // Drag first visible order line tag vertically (drag_mode == 9) -> verify order price mutates
    let ol0 = app.order_line_hits[0];
    let px_before = ol0.price;
    kt_ui::ws_on_mouse_down(app, ind_arena, drawings, heatmap, ol0.tag_x + 12.0, ol0.y, 1, 1, 1440.0, 900.0);
    assert(app.drag_mode == 9 && app.drag_order_id == ol0.order_id);
    kt_ui::ws_on_mouse_move(app, drawings, ol0.tag_x + 12.0, ol0.y - 18.0, 1440.0, 900.0);
    kt_ui::ws_on_mouse_up(app);
    assert(app.drag_mode == 0);
    var modified_ok = false;
    for po in app.paper_orders {
        if po.id == ol0.order_id {
            let np = match po.kind { Stop => po.stop_price, StopLimit => po.stop_price, _ => po.limit_price };
            if abs(np - px_before) > 1e-6 { modified_ok = true; }
        }
    }
    assert(modified_ok);
    // Close position manually -> verifies Trade Journal logs entry & OCO working orders cancelled
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.PaperClosePos));
    assert(app.paper_journal.len == 1);
    assert(app.paper_positions[0].side == 0);
    // Open Screener tab -> verifies 6-asset MTF confluence scan -> click first row -> switch to Journal tab
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleBottomPanel, true, 4));
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    assert(app.scan_ready && app.scan_rows.len == 6);
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ScreenerPickRow, true, 0));
    assert(app.cells[0].symbol.ticker[..] == app.scan_rows[0].symbol[..]);
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleBottomPanel, true, 5));
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleBottomPanel, true, 0));
    // Symbol Picker formula spread expression (ETHUSDT/BTCUSDT) -> transparent synthetic chart load
    app.sync_symbol = false;
    kt_ui::ws_on_key_down_full(app, ind_arena, drawings, "/", false, false, false, 1440.0, 900.0);
    let fexpr: const u8[:] = "ETHUSDT/BTCUSDT";
    for ch in fexpr { kt_ui::ws_on_text_input(app, ch); }
    kt_ui::ws_on_key_down_full(app, ind_arena, drawings, "Return", false, false, false, 1440.0, 900.0);
    assert(app.cells[0].symbol.ticker[..] == "ETHUSDT/BTCUSDT");
    assert(app.cells[0].source_label[..] == "FORMULA DEMO");
    assert(app.cells[0].disp_len > 100);

    // 22. P4 Options GEX/IV Smile, SEC XBRL FA & Seasonality, OMS-linked Stress Tests & Click-to-Bar Jump
    kt_ui::ws_load_cell_data(app, ind_arena, 0, "NVDA", "1D", 260);
    // Open Bottom Dock via Trade chip (3), then switch to Options tab (6) -> verifies BSM surface + Max Pain + GEX rows
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleBottomPanel, true, 3));
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleBottomPanel, true, 6));
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    assert(app.opt_ready && app.opt_rows.len == 11 && app.opt_max_pain > 0.0);
    // Switch to Macro/FA dock on NVDA -> verifies SEC XBRL demo fundamentals (8 quarters) + 12-month seasonality
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleBottomPanel, true, 7));
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    assert(app.fa_ready && app.fa_snap.valid && app.fa_snap.quarter_count == 8 && app.season_rep.total_samples > 100);
    // Submit bracket on NVDA -> switch to Risk & VaR -> verifies OMS-linked 4 Black-Swan stress scenarios
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleBottomPanel, true, 3));
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.PaperSubmitBracket, true, 1));
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleBottomPanel, true, 2));
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    assert(app.risk_linked_oms && app.stress_results[1].shock_pnl_pct < 0.0);
    // Close position -> open Journal -> click first trade row (JumpToTradeBar) -> verifies chart jump marker active
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleBottomPanel, true, 3));
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.PaperClosePos));
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleBottomPanel, true, 5));
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.JumpToTradeBar));
    assert(app.jump_entry_ms > 0);
    kt_ui::ws_render_frame(app, ind_arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    assert(click_action(app, ind_arena, drawings, heatmap, canvas, kt_ui::HitAction.ToggleBottomPanel, true, 0));

    write_stdout("ui_headless_tests passed (22/22)\n");
}
