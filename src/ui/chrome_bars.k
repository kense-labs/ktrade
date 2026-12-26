// KTrade UI — Pixel-Exact Vela Shell Chrome
// Renders Topbar (38px), DrawingToolbar (44px), Bottombar (38px), Sidebar (44px),
// SidePanelDock (280px: Object Tree / Data Window / Watchlist / Alerts),
// In-Chart Statusline + Indicator Legends, Replay Floating Bar & Drawing Style Bar.

namespace kt_ui;

import std;
import math;
import ktrade_core;
import ktrade_render;
import .workspace_state;

fn tf_preset_at(idx: i64) -> const u8[:] {
    if idx == 0 { return "1m"; }
    if idx == 1 { return "5m"; }
    if idx == 2 { return "15m"; }
    if idx == 3 { return "22m"; }
    if idx == 4 { return "1h"; }
    if idx == 5 { return "4h"; }
    if idx == 6 { return "1D"; }
    "1W"
}

fn range_preset_label(idx: i64) -> const u8[:] {
    if idx == 0 { return "1D"; }
    if idx == 1 { return "7D"; }
    if idx == 2 { return "1M"; }
    if idx == 3 { return "3M"; }
    if idx == 4 { return "6M"; }
    if idx == 5 { return "YTD"; }
    if idx == 6 { return "1Y"; }
    if idx == 7 { return "5Y"; }
    "ALL"
}

fn tz_label_at(idx: i64) -> const u8[:] {
    if idx == 0 { return "UTC"; }
    if idx == 1 { return "UTC-5"; }
    if idx == 2 { return "UTC-4"; }
    if idx == 3 { return "UTC+1"; }
    if idx == 4 { return "UTC+8"; }
    "UTC+9"
}

fn tz_offset_at(idx: i64) -> i64 {
    if idx == 0 { return 0; }
    if idx == 1 { return -5 * 3600; }
    if idx == 2 { return -4 * 3600; }
    if idx == 3 { return 1 * 3600; }
    if idx == 4 { return 8 * 3600; }
    9 * 3600
}

fn draw_symbol_avatar(c: kt_gpu::KtCanvas&, cx: f32, cy: f32, r: f32, sym: const u8[:]) {
    let col = kt_theme::symbol_brand_color(sym);
    kt_gpu::canvas_circle(c, cx, cy, r, col, 18);
    if sym.len > 0 {
        var ch_buf: u8[2] = [sym[0], 0];
        kt_gpu::canvas_text_vcenter(c, cx, cy - r, r * 2.0, ch_buf[0..1], r * 1.15, kt_gpu::FontWeight.Bold, false, kt_theme::hex(0xFFFFFF), kt_gpu::TextAlign.Center, 0.0);
    }
}

fn draw_topbar_sep(c: kt_gpu::KtCanvas&, x: f32, y: f32, tok: const kt_theme::VelaTokens&) {
    kt_gpu::canvas_fill_rect(c, x, y + 8.0, 1.0, 22.0, tok.border_strong);
}

// ── 1. TOPBAR (Exact 38px height, 30px buttons, Vela composition order) ──────

fn paint_topbar(c: kt_gpu::KtCanvas&, app: WorkspaceApp&, drawings: const kt_draw::DrawingStore&, heatmap: const kt_heatmap::HeatmapSurface&, win_w: f32) {
    let tok = app.tokens;
    let h = kt_theme::TOPBAR_H;
    kt_gpu::canvas_fill_rect(c, 0.0, 0.0, win_w, h, tok.bg);
    kt_gpu::canvas_fill_rect(c, 0.0, h - 1.0, win_w, 1.0, tok.border_soft);

    let cell = app.cells[app.active_cell];
    var x: f32 = 8.0;
    let by: f32 = 4.0;
    let bh: f32 = 30.0;

    // 1) Symbol Picker Trigger
    let sym_w: f32 = max(106.0, (cell.symbol.ticker.len as f32) * 8.2 + 38.0);
    let sym_hov = ws_push_hit(app, x, by, sym_w, bh, HitAction.OpenSymbolPicker, 0, 0, 0);
    if sym_hov { kt_gpu::canvas_rounded_rect(c, x, by, sym_w, bh, tok.radius_sm, tok.hover); }
    draw_symbol_avatar(c, x + 15.0, by + bh * 0.5, 8.5, cell.symbol.ticker[..]);
    kt_gpu::canvas_text_vcenter(c, x + 29.0, by, bh, cell.symbol.ticker[..], 13.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_bright);
    x += sym_w + 2.0;

    // 2) Compare Symbol (+)
    let cmp_hov = ws_push_hit(app, x, by, 30.0, bh, HitAction.ToggleCompare, 0, 0, 0);
    if cmp_hov { kt_gpu::canvas_rounded_rect(c, x, by, 30.0, bh, tok.radius_sm, tok.hover); }
    draw_icon(c, IconId.ComparePlus, x + 15.0, by + 15.0, 16.0, if cmp_hov { tok.fg_bright } else { tok.fg_muted });
    x += 34.0;
    draw_topbar_sep(c, x, 0.0, tok);
    x += 6.0;

    // 3) Favorite Timeframe Chips + Dropdown Caret
    let fav_tfs: i64[6] = [0, 1, 2, 4, 5, 6]; // 1m, 5m, 15m, 1h, 4h, 1D
    for k in 0..6 {
        let tf_idx = fav_tfs[k];
        let lbl = tf_preset_at(tf_idx);
        let cw: f32 = max(28.0, (lbl.len as f32) * 7.2 + 12.0);
        let is_cur = (cell.timeframe[..] == lbl);
        let hov = ws_push_hit(app, x, by, cw, bh, HitAction.SelectTimeframe, tf_idx, 0, 0);
        if is_cur {
            kt_gpu::canvas_rounded_rect(c, x, by, cw, bh, tok.radius_sm, tok.hover_strong);
        } else if hov {
            kt_gpu::canvas_rounded_rect(c, x, by, cw, bh, tok.radius_sm, tok.hover);
        }
        kt_gpu::canvas_text_vcenter(c, x, by, bh, lbl, 12.5, if is_cur { kt_gpu::FontWeight.SemiBold } else { kt_gpu::FontWeight.Medium }, false, if is_cur || hov { tok.fg_bright } else { tok.fg }, kt_gpu::TextAlign.Center, cw);
        x += cw + 2.0;
    }
    let tf_open = match app.overlay { TimeframeMenu => true, _ => false };
    let tfc_hov = ws_push_hit(app, x, by, 18.0, bh, HitAction.OpenTimeframeMenu, 0, 0, 0);
    if tfc_hov || tf_open { kt_gpu::canvas_rounded_rect(c, x, by, 18.0, bh, tok.radius_sm, tok.hover); }
    draw_icon(c, IconId.ChevronDown, x + 9.0, by + 15.0, 12.0, if tfc_hov || tf_open { tok.fg_bright } else { tok.fg_muted });
    x += 22.0;
    draw_topbar_sep(c, x, 0.0, tok);
    x += 6.0;

    // 4) Price Style Dropdown
    let ps_open = match app.overlay { PriceStyleMenu => true, _ => false };
    let ps_hov = ws_push_hit(app, x, by, 38.0, bh, HitAction.OpenPriceStyleMenu, 0, 0, 0);
    if ps_hov || ps_open { kt_gpu::canvas_rounded_rect(c, x, by, 38.0, bh, tok.radius_sm, tok.hover); }
    let ps_icon = match cell.price_style {
        Bars => IconId.Bars,
        Line => IconId.LineChart,
        Area => IconId.AreaChart,
        _ => IconId.Candles,
    };
    draw_icon(c, ps_icon, x + 13.0, by + 15.0, 16.0, if ps_hov || ps_open { tok.fg_bright } else { tok.fg });
    draw_icon(c, IconId.ChevronDown, x + 29.0, by + 15.0, 10.0, tok.fg_muted);
    x += 42.0;
    draw_topbar_sep(c, x, 0.0, tok);
    x += 6.0;

    // 5) Indicators Picker Button
    let ind_lbl = kt_i18n::tr(app.locale, kt_i18n::MsgId.Indicators);
    let ind_w: f32 = max(68.0, kt_i18n::visual_text_width(ind_lbl, 12.5) + 36.0);
    let ind_hov = ws_push_hit(app, x, by, ind_w, bh, HitAction.OpenIndicatorPicker, 0, 0, 0);
    if ind_hov { kt_gpu::canvas_rounded_rect(c, x, by, ind_w, bh, tok.radius_sm, tok.hover); }
    draw_icon(c, IconId.IndicatorsFx, x + 15.0, by + 15.0, 16.0, if ind_hov { tok.fg_bright } else { tok.fg });
    kt_gpu::canvas_text_vcenter(c, x + 28.0, by, bh, ind_lbl, 12.5, kt_gpu::FontWeight.Medium, false, if ind_hov { tok.fg_bright } else { tok.fg });
    x += ind_w + 4.0;
    draw_topbar_sep(c, x, 0.0, tok);
    x += 6.0;

    // 6) Replay Button (consistent 26px inner pill matching timeframe chips)
    let rep_lbl = kt_i18n::tr(app.locale, kt_i18n::MsgId.Replay);
    let rep_w: f32 = max(62.0, kt_i18n::visual_text_width(rep_lbl, 12.5) + 34.0);
    let rep_hov = ws_push_hit(app, x, by, rep_w, bh, HitAction.ToggleReplay, 0, 0, 0);
    if app.replay.active {
        kt_gpu::canvas_rounded_rect(c, x, by + 2.0, rep_w, bh - 4.0, tok.radius_sm, kt_theme::with_alpha(tok.accent, 0.22));
    } else if rep_hov {
        kt_gpu::canvas_rounded_rect(c, x, by + 2.0, rep_w, bh - 4.0, tok.radius_sm, tok.hover);
    }
    let rep_col = if app.replay.active { tok.accent_bright } else if rep_hov { tok.fg_bright } else { tok.fg };
    draw_icon(c, IconId.Replay, x + 14.0, by + 15.0, 14.0, rep_col);
    kt_gpu::canvas_text_vcenter(c, x + 27.0, by, bh, rep_lbl, 12.5, kt_gpu::FontWeight.Medium, false, rep_col);
    x += rep_w + 4.0;
    draw_topbar_sep(c, x, 0.0, tok);
    x += 6.0;

    // 7) Undo / Redo Buttons
    let can_undo = drawings.undo_stack.len > 0;
    let can_redo = drawings.redo_stack.len > 0;
    let u_hov = ws_push_hit(app, x, by, 28.0, bh, HitAction.UndoDrawing, 0, 0, 0);
    if u_hov && can_undo { kt_gpu::canvas_rounded_rect(c, x, by, 28.0, bh, tok.radius_sm, tok.hover); }
    draw_icon(c, IconId.Undo, x + 14.0, by + 15.0, 15.0, if can_undo { (if u_hov { tok.fg_bright } else { tok.fg }) } else { tok.fg_faint });
    x += 30.0;
    let r_hov = ws_push_hit(app, x, by, 28.0, bh, HitAction.RedoDrawing, 0, 0, 0);
    if r_hov && can_redo { kt_gpu::canvas_rounded_rect(c, x, by, 28.0, bh, tok.radius_sm, tok.hover); }
    draw_icon(c, IconId.Redo, x + 14.0, by + 15.0, 15.0, if can_redo { (if r_hov { tok.fg_bright } else { tok.fg }) } else { tok.fg_faint });

    // ── Right Cluster ──
    var rx = win_w - 10.0;

    // Theme toggle (Sun / Moon)
    rx -= 30.0;
    let th_hov = ws_push_hit(app, rx, by, 30.0, bh, HitAction.ToggleTheme, 0, 0, 0);
    if th_hov { kt_gpu::canvas_rounded_rect(c, rx, by, 30.0, bh, tok.radius_sm, tok.hover); }
    draw_icon(c, if tok.dark { IconId.Sun } else { IconId.Moon }, rx + 15.0, by + 15.0, 16.0, if th_hov { tok.fg_bright } else { tok.fg_muted });

    // Language Switcher Pill
    let lang_lbl = kt_i18n::locale_short_label(app.locale);
    let lang_w: f32 = max(32.0, kt_i18n::visual_text_width(lang_lbl, 11.5) + 14.0);
    rx -= lang_w + 2.0;
    let lang_open = match app.overlay { LanguageMenu => true, _ => false };
    let lang_hov = ws_push_hit(app, rx, by, lang_w, bh, HitAction.OpenLanguageMenu, 0, 0, 0);
    if lang_hov || lang_open { kt_gpu::canvas_rounded_rect(c, rx, by, lang_w, bh, tok.radius_sm, if lang_open { tok.hover_strong } else { tok.hover }); }
    kt_gpu::canvas_text_vcenter(c, rx, by, bh, lang_lbl, 11.5, kt_gpu::FontWeight.SemiBold, false, if lang_open || lang_hov { tok.fg_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, lang_w);

    // Settings Gear
    rx -= 32.0;
    let sg_hov = ws_push_hit(app, rx, by, 30.0, bh, HitAction.OpenSettings, 0, 0, 0);
    if sg_hov { kt_gpu::canvas_rounded_rect(c, rx, by, 30.0, bh, tok.radius_sm, tok.hover); }
    draw_icon(c, IconId.Gear, rx + 15.0, by + 15.0, 16.0, if sg_hov { tok.fg_bright } else { tok.fg_muted });

    // Screenshot Camera
    rx -= 32.0;
    let cam_hov = ws_push_hit(app, rx, by, 30.0, bh, HitAction.TakeScreenshot, 0, 0, 0);
    if cam_hov { kt_gpu::canvas_rounded_rect(c, rx, by, 30.0, bh, tok.radius_sm, tok.hover); }
    draw_icon(c, IconId.Camera, rx + 15.0, by + 15.0, 16.0, if cam_hov { tok.fg_bright } else { tok.fg_muted });

    // Layout Grid Picker
    rx -= 40.0;
    let lay_open = match app.overlay { LayoutPicker => true, _ => false };
    let lay_hov = ws_push_hit(app, rx, by, 38.0, bh, HitAction.OpenLayoutPicker, 0, 0, 0);
    if lay_hov || lay_open { kt_gpu::canvas_rounded_rect(c, rx, by, 38.0, bh, tok.radius_sm, tok.hover); }
    draw_icon(c, IconId.LayoutGrid, rx + 13.0, by + 15.0, 15.0, if lay_hov || lay_open || ws_cell_count(app) > 1 { tok.fg_bright } else { tok.fg_muted });
    draw_icon(c, IconId.ChevronDown, rx + 29.0, by + 15.0, 10.0, tok.fg_muted);

    // Heatmap Overlay Toggle
    rx -= 34.0;
    let hm_hov = ws_push_hit(app, rx, by, 30.0, bh, HitAction.ToggleHeatmap, 0, 0, 0);
    if heatmap.enabled {
        kt_gpu::canvas_rounded_rect(c, rx, by, 30.0, bh, tok.radius_sm, kt_theme::with_alpha(tok.accent, 0.22));
    } else if hm_hov {
        kt_gpu::canvas_rounded_rect(c, rx, by, 30.0, bh, tok.radius_sm, tok.hover);
    }
    draw_icon(c, IconId.Heatmap, rx + 15.0, by + 15.0, 15.0, if heatmap.enabled { tok.accent_bright } else if hm_hov { tok.fg_bright } else { tok.fg_muted });

    // Footprint Cluster Overlay Toggle (P1)
    rx -= 30.0;
    let fp_hov = ws_push_hit(app, rx, by + 3.0, 26.0, 24.0, HitAction.ToggleFootprint, 0, 0, 0);
    if app.show_footprint {
        kt_gpu::canvas_rounded_rect(c, rx, by + 3.0, 26.0, 24.0, tok.radius_sm, kt_theme::with_alpha(tok.accent, 0.22));
    } else if fp_hov {
        kt_gpu::canvas_rounded_rect(c, rx, by + 3.0, 26.0, 24.0, tok.radius_sm, tok.hover);
    }
    kt_gpu::canvas_text_vcenter(c, rx, by + 3.0, 24.0, "FP", 10.0, kt_gpu::FontWeight.SemiBold, true, if app.show_footprint { tok.accent_bright } else if fp_hov { tok.fg_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, 26.0);

    // DOM Order Book Ladder Toggle (P1)
    rx -= 36.0;
    let dom_hov = ws_push_hit(app, rx, by + 3.0, 32.0, 24.0, HitAction.ToggleDom, 0, 0, 0);
    if app.show_dom {
        kt_gpu::canvas_rounded_rect(c, rx, by + 3.0, 32.0, 24.0, tok.radius_sm, kt_theme::with_alpha(tok.accent, 0.22));
    } else if dom_hov {
        kt_gpu::canvas_rounded_rect(c, rx, by + 3.0, 32.0, 24.0, tok.radius_sm, tok.hover);
    }
    kt_gpu::canvas_text_vcenter(c, rx, by + 3.0, 24.0, "DOM", 10.0, kt_gpu::FontWeight.SemiBold, true, if app.show_dom { tok.accent_bright } else if dom_hov { tok.fg_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, 32.0);

    // Live / Demo Badge Pill (with subtle pulsing live indicator dot in LIVE mode)
    let is_live = app.live_mode && ends_with(app.cells[app.active_cell].source_label[..], " LIVE");
    let badge_lbl = kt_i18n::tr(app.locale, if is_live { kt_i18n::MsgId.LiveBadge }
                                else if app.live_mode { kt_i18n::MsgId.UnavailableBadge }
                                else { kt_i18n::MsgId.DemoBadge });
    let bw: f32 = max(if is_live { 54.0 } else { 46.0 }, kt_i18n::visual_text_width(badge_lbl, 10.0) + (if is_live { 22.0 } else { 14.0 }));
    rx -= bw + 8.0;
    let bcol = if is_live { tok.up } else if tok.dark { tok.fg } else { kt_theme::hex(0x475569) };
    kt_gpu::canvas_rounded_rect(c, rx, by + 6.0, bw, 18.0, 4.0, kt_theme::with_alpha(bcol, 0.14), kt_theme::with_alpha(bcol, 0.45), 1.0);
    if is_live {
        let pulse = 0.55 + 0.45 * sin(app.anim_clock * 3.5);
        kt_gpu::canvas_circle(c, rx + 10.0, by + 15.0, 3.0, kt_theme::with_alpha(bcol, pulse), 12);
        kt_gpu::canvas_text_vcenter(c, rx + 16.0, by + 6.0, 18.0, badge_lbl, 10.0, kt_gpu::FontWeight.SemiBold, false, bcol, kt_gpu::TextAlign.Left, 0.0);
    } else {
        kt_gpu::canvas_text_vcenter(c, rx, by + 6.0, 18.0, badge_lbl, 10.0, kt_gpu::FontWeight.SemiBold, false, bcol, kt_gpu::TextAlign.Center, bw);
    }
}

// ── 2. LEFT DRAWING TOOLBAR (Exact 44px width, 7 groups + utility controls) ──

fn paint_drawing_toolbar(c: kt_gpu::KtCanvas&, app: WorkspaceApp&, drawings: const kt_draw::DrawingStore&, win_h: f32) {
    let tok = app.tokens;
    let y0 = kt_theme::TOPBAR_H;
    let h = max(100.0, win_h - kt_theme::TOPBAR_H - kt_theme::BOTTOMBAR_H);

    if app.toolbar_collapsed {
        let cw: f32 = 14.0;
        kt_gpu::canvas_fill_rect(c, 0.0, y0, cw, h, tok.bg);
        kt_gpu::canvas_fill_rect(c, cw - 1.0, y0, 1.0, h, tok.border_soft);
        let hov = ws_push_hit(app, 0.0, y0 + h - 34.0, cw, 30.0, HitAction.ToggleToolbarCollapse, 0, 0, 0);
        if hov { kt_gpu::canvas_rounded_rect(c, 1.0, y0 + h - 32.0, cw - 2.0, 26.0, 4.0, tok.hover); }
        draw_icon(c, IconId.ChevronRight, cw * 0.5, y0 + h - 19.0, 10.0, tok.fg_muted);
        return;
    }

    let w = kt_theme::DRAWING_TOOLBAR_W;
    kt_gpu::canvas_fill_rect(c, 0.0, y0, w, h, tok.bg);
    kt_gpu::canvas_fill_rect(c, w - 1.0, y0, 1.0, h, tok.border_soft);

    var y = y0 + 8.0;

    // Crosshair / Pointer mode
    let ptr_active = drawings.armed_tool.len == 0 && !drawings.measure_armed;
    let ptr_hov = ws_push_hit(app, 4.0, y, 36.0, 30.0, HitAction.ArmDrawingTool, -1, 0, 0);
    if ptr_active {
        kt_gpu::canvas_rounded_rect(c, 6.0, y + 2.0, 30.0, 26.0, tok.radius_md, kt_theme::with_alpha(tok.accent, 0.18));
    } else if ptr_hov {
        kt_gpu::canvas_rounded_rect(c, 6.0, y + 2.0, 30.0, 26.0, tok.radius_md, tok.hover);
    }
    draw_icon(c, IconId.Crosshair, 21.0, y + 15.0, 17.0, if ptr_active { tok.accent_bright } else if ptr_hov { tok.fg_bright } else { tok.fg_muted });
    y += 34.0;

    // 6 Tool Groups with main icon + right flyout chevron
    let grp_icons: IconId[6] = [
        IconId.TrendLine, IconId.FibRetrace, IconId.Patterns,
        IconId.Brush, IconId.TextTool, IconId.PositionTool,
    ];
    let grp_default_idx: i64[6] = [0, 17, 39, 50, 61, 73]; // trendline, fibretracement, xabcd, box, text, position

    for g in 0..6 {
        let is_fly = match app.overlay { DrawingFlyout => app.flyout_group == (g as i32), _ => false };
        let ihov = ws_push_hit(app, 3.0, y, 27.0, 30.0, HitAction.ArmDrawingTool, grp_default_idx[g], 0, 0);
        let ahov = ws_push_hit(app, 30.0, y, 12.0, 30.0, HitAction.OpenDrawingFlyout, g, floor(y) as i64, 0);
        if is_fly || ihov {
            kt_gpu::canvas_rounded_rect(c, 5.0, y + 2.0, 26.0, 26.0, tok.radius_md, if is_fly { tok.hover_strong } else { tok.hover });
        }
        if ahov {
            kt_gpu::canvas_rounded_rect(c, 31.0, y + 4.0, 10.0, 22.0, 3.0, tok.hover);
        }
        draw_icon(c, grp_icons[g], 18.0, y + 15.0, 17.0, if is_fly || ihov { tok.fg_bright } else { tok.fg_muted });
        draw_icon(c, IconId.ChevronRight, 35.0, y + 15.0, 8.5, if ahov || is_fly { tok.fg_bright } else { tok.fg_muted });
        y += 34.0;
    }

    // Hairline separator (24px centered)
    kt_gpu::canvas_fill_rect(c, 10.0, y + 2.0, 24.0, 1.0, tok.border_soft);
    y += 10.0;

    // Measure Ruler
    let m_hov = ws_push_hit(app, 4.0, y, 36.0, 30.0, HitAction.ArmDrawingTool, 76, 0, 0); // measurebox
    let m_act = drawings.armed_tool[..] == "measurebox";
    if m_act { kt_gpu::canvas_rounded_rect(c, 6.0, y + 2.0, 30.0, 26.0, tok.radius_md, kt_theme::with_alpha(tok.accent, 0.22)); }
    else if m_hov { kt_gpu::canvas_rounded_rect(c, 6.0, y + 2.0, 30.0, 26.0, tok.radius_md, tok.hover); }
    draw_icon(c, IconId.MeasureRuler, 21.0, y + 15.0, 16.0, if m_act { tok.accent_bright } else if m_hov { tok.fg_bright } else { tok.fg_muted });
    y += 34.0;

    // Magnet Mode (Off / Weak / Strong)
    let mag_hov = ws_push_hit(app, 4.0, y, 36.0, 30.0, HitAction.ToggleMagnet, 0, 0, 0);
    let mag_on = match drawings.snap_mode { Off => false, _ => true };
    let mag_strong = match drawings.snap_mode { Strong => true, _ => false };
    if mag_on {
        kt_gpu::canvas_rounded_rect(c, 6.0, y + 2.0, 30.0, 26.0, tok.radius_md, kt_theme::with_alpha(tok.accent, if mag_strong { 0.32 } else { 0.18 }));
    } else if mag_hov {
        kt_gpu::canvas_rounded_rect(c, 6.0, y + 2.0, 30.0, 26.0, tok.radius_md, tok.hover);
    }
    draw_icon(c, IconId.Magnet, 21.0, y + 15.0, 16.0, if mag_strong { tok.accent_bright } else if mag_on { tok.accent } else if mag_hov { tok.fg_bright } else { tok.fg_muted });
    y += 34.0;

    // Stay in Drawing Mode
    let st_hov = ws_push_hit(app, 4.0, y, 36.0, 30.0, HitAction.ToggleStayDraw, 0, 0, 0);
    if drawings.stay_in_mode { kt_gpu::canvas_rounded_rect(c, 6.0, y + 2.0, 30.0, 26.0, tok.radius_md, kt_theme::with_alpha(tok.accent, 0.22)); }
    else if st_hov { kt_gpu::canvas_rounded_rect(c, 6.0, y + 2.0, 30.0, 26.0, tok.radius_md, tok.hover); }
    draw_icon(c, IconId.StayDraw, 21.0, y + 15.0, 16.0, if drawings.stay_in_mode { tok.accent_bright } else if st_hov { tok.fg_bright } else { tok.fg_muted });
    y += 34.0;

    // Lock All Drawings
    let lk_hov = ws_push_hit(app, 4.0, y, 36.0, 30.0, HitAction.ToggleLockAll, 0, 0, 0);
    if drawings.all_locked { kt_gpu::canvas_rounded_rect(c, 6.0, y + 2.0, 30.0, 26.0, tok.radius_md, kt_theme::with_alpha(tok.accent, 0.22)); }
    else if lk_hov { kt_gpu::canvas_rounded_rect(c, 6.0, y + 2.0, 30.0, 26.0, tok.radius_md, tok.hover); }
    draw_icon(c, if drawings.all_locked { IconId.Lock } else { IconId.Unlock }, 21.0, y + 15.0, 16.0, if drawings.all_locked { tok.accent_bright } else if lk_hov { tok.fg_bright } else { tok.fg_muted });
    y += 34.0;

    // Hide All Drawings
    let hd_hov = ws_push_hit(app, 4.0, y, 36.0, 30.0, HitAction.ToggleHideAll, 0, 0, 0);
    if drawings.all_hidden { kt_gpu::canvas_rounded_rect(c, 6.0, y + 2.0, 30.0, 26.0, tok.radius_md, kt_theme::with_alpha(tok.accent, 0.22)); }
    else if hd_hov { kt_gpu::canvas_rounded_rect(c, 6.0, y + 2.0, 30.0, 26.0, tok.radius_md, tok.hover); }
    draw_icon(c, if drawings.all_hidden { IconId.EyeOff } else { IconId.Eye }, 21.0, y + 15.0, 16.0, if drawings.all_hidden { tok.accent_bright } else if hd_hov { tok.fg_bright } else { tok.fg_muted });
    y += 34.0;

    // Clear All Drawings
    let tr_hov = ws_push_hit(app, 4.0, y, 36.0, 30.0, HitAction.ClearDrawings, 0, 0, 0);
    if tr_hov { kt_gpu::canvas_rounded_rect(c, 6.0, y + 2.0, 30.0, 26.0, tok.radius_md, tok.hover); }
    draw_icon(c, IconId.Trash, 21.0, y + 15.0, 16.0, if tr_hov { tok.danger } else { tok.fg_muted });

    // Bottom Collapse Button (centered horizontally inside 44px rail)
    let cy = y0 + h - 34.0;
    let col_hov = ws_push_hit(app, 4.0, cy, 36.0, 30.0, HitAction.ToggleToolbarCollapse, 0, 0, 0);
    if col_hov { kt_gpu::canvas_rounded_rect(c, 6.0, cy + 2.0, 30.0, 26.0, tok.radius_md, tok.hover); }
    draw_icon(c, IconId.ChevronLeft, 22.0, cy + 15.0, 12.0, if col_hov { tok.fg_bright } else { tok.fg_muted });
}

// ── 3. BOTTOM BAR (Exact 38px height: Range Presets + Live Clock/TZ + Scales) ──

fn paint_bottombar(c: kt_gpu::KtCanvas&, app: WorkspaceApp&, win_w: f32, win_h: f32) {
    let tok = app.tokens;
    let h = kt_theme::BOTTOMBAR_H;
    let y0 = win_h - h;
    kt_gpu::canvas_fill_rect(c, 0.0, y0, win_w, h, tok.bg);
    kt_gpu::canvas_fill_rect(c, 0.0, y0, win_w, 1.0, tok.border_soft);

    // Left: Date-Range Presets (1D 7D 1M 3M 6M YTD 1Y 5Y ALL)
    var x: f32 = 10.0;
    let chip_y = y0 + 7.0;
    let chip_h: f32 = 24.0;
    for i in 0..9 {
        let lbl = range_preset_label(i);
        let cw: f32 = max(30.0, (lbl.len as f32) * 7.2 + 16.0);
        let active = (app.active_range_idx == (i as i32));
        let hov = ws_push_hit(app, x, chip_y, cw, chip_h, HitAction.SelectRangePreset, i, 0, 0);
        if active {
            kt_gpu::canvas_rounded_rect(c, x, chip_y, cw, chip_h, tok.radius_sm, tok.hover_strong);
        } else if hov {
            kt_gpu::canvas_rounded_rect(c, x, chip_y, cw, chip_h, tok.radius_sm, tok.hover);
        }
        kt_gpu::canvas_text_vcenter(c, x, chip_y, chip_h, lbl, 11.5, kt_gpu::FontWeight.SemiBold, false, if active || hov { tok.fg_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, cw);
        x += cw + 2.0;
    }

    // Bottom Dock Toggles: Strategy Tester & Risk/Portfolio (P2)
    kt_gpu::canvas_fill_rect(c, x + 3.0, y0 + 11.0, 1.0, 16.0, tok.border_strong);
    x += 9.0;
    let st_act = match app.bottom_panel { StrategyTester => true, _ => false };
    let st_hov = ws_push_hit(app, x, chip_y, 64.0, chip_h, HitAction.ToggleBottomPanel, 1, 0, 0);
    if st_act {
        kt_gpu::canvas_rounded_rect(c, x, chip_y, 64.0, chip_h, tok.radius_sm, kt_theme::with_alpha(tok.accent, 0.22));
    } else if st_hov {
        kt_gpu::canvas_rounded_rect(c, x, chip_y, 64.0, chip_h, tok.radius_sm, tok.hover);
    }
    kt_gpu::canvas_text_vcenter(c, x, chip_y, chip_h, "Strategy", 11.0, kt_gpu::FontWeight.SemiBold, false, if st_act { tok.accent_bright } else if st_hov { tok.fg_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, 64.0);
    x += 66.0;

    let rk_act = match app.bottom_panel { RiskPortfolio => true, _ => false };
    let rk_hov = ws_push_hit(app, x, chip_y, 40.0, chip_h, HitAction.ToggleBottomPanel, 2, 0, 0);
    if rk_act {
        kt_gpu::canvas_rounded_rect(c, x, chip_y, 40.0, chip_h, tok.radius_sm, kt_theme::with_alpha(tok.accent, 0.22));
    } else if rk_hov {
        kt_gpu::canvas_rounded_rect(c, x, chip_y, 40.0, chip_h, tok.radius_sm, tok.hover);
    }
    kt_gpu::canvas_text_vcenter(c, x, chip_y, chip_h, "Risk", 11.0, kt_gpu::FontWeight.SemiBold, false, if rk_act { tok.accent_bright } else if rk_hov { tok.fg_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, 40.0);
    x += 42.0;

    let tr_act = match app.bottom_panel { PaperOrders => true, Screener => true, Journal => true, _ => false };
    let tr_hov = ws_push_hit(app, x, chip_y, 46.0, chip_h, HitAction.ToggleBottomPanel, 3, 0, 0);
    if tr_act {
        kt_gpu::canvas_rounded_rect(c, x, chip_y, 46.0, chip_h, tok.radius_sm, kt_theme::with_alpha(tok.accent, 0.22));
    } else if tr_hov {
        kt_gpu::canvas_rounded_rect(c, x, chip_y, 46.0, chip_h, tok.radius_sm, tok.hover);
    }
    kt_gpu::canvas_text_vcenter(c, x, chip_y, chip_h, "Trade", 11.0, kt_gpu::FontWeight.SemiBold, false, if tr_act { tok.accent_bright } else if tr_hov { tok.fg_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, 46.0);

    // Right: Clock/TZ | Session | % | log | auto | Gear
    let cell = app.cells[app.active_cell];
    let sc = cell.panes.panes[0].scale;
    let is_pct = match sc.mode { Percent => true, _ => false };
    let is_log = match sc.mode { Log => true, _ => false };
    let is_auto = !sc.manual;

    var rx = win_w - 10.0;

    // Settings gear
    rx -= 28.0;
    let g_hov = ws_push_hit(app, rx, y0 + 6.0, 28.0, 26.0, HitAction.OpenSettings, 0, 0, 0);
    if g_hov { kt_gpu::canvas_rounded_rect(c, rx, y0 + 6.0, 28.0, 26.0, tok.radius_sm, tok.hover); }
    draw_icon(c, IconId.Gear, rx + 14.0, y0 + 19.0, 14.0, if g_hov { tok.fg_bright } else { tok.fg_muted });

    // auto
    let au_lbl = kt_i18n::tr(app.locale, kt_i18n::MsgId.ScaleAuto);
    let au_w: f32 = max(38.0, kt_i18n::visual_text_width(au_lbl, 11.5) + 12.0);
    rx -= au_w + 2.0;
    let au_hov = ws_push_hit(app, rx, chip_y, au_w, chip_h, HitAction.ResetAutoScale, 0, 0, 0);
    if au_hov { kt_gpu::canvas_rounded_rect(c, rx, chip_y, au_w, chip_h, tok.radius_sm, tok.hover); }
    kt_gpu::canvas_text_vcenter(c, rx, chip_y, chip_h, au_lbl, 11.5, kt_gpu::FontWeight.SemiBold, false, if is_auto { tok.accent_bright } else if au_hov { tok.fg_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, au_w);

    // log
    let lg_lbl = kt_i18n::tr(app.locale, kt_i18n::MsgId.ScaleLog);
    let lg_w: f32 = max(30.0, kt_i18n::visual_text_width(lg_lbl, 11.5) + 12.0);
    rx -= lg_w + 2.0;
    let lg_hov = ws_push_hit(app, rx, chip_y, lg_w, chip_h, HitAction.ToggleScaleLog, 0, 0, 0);
    if lg_hov { kt_gpu::canvas_rounded_rect(c, rx, chip_y, lg_w, chip_h, tok.radius_sm, tok.hover); }
    kt_gpu::canvas_text_vcenter(c, rx, chip_y, chip_h, lg_lbl, 11.5, kt_gpu::FontWeight.SemiBold, false, if is_log { tok.accent_bright } else if lg_hov { tok.fg_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, lg_w);

    // %
    rx -= 26.0;
    let pc_hov = ws_push_hit(app, rx, chip_y, 24.0, chip_h, HitAction.ToggleScalePercent, 0, 0, 0);
    if pc_hov { kt_gpu::canvas_rounded_rect(c, rx, chip_y, 24.0, chip_h, tok.radius_sm, tok.hover); }
    kt_gpu::canvas_text_vcenter(c, rx, chip_y, chip_h, "%", 11.5, kt_gpu::FontWeight.SemiBold, false, if is_pct { tok.accent_bright } else if pc_hov { tok.fg_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, 24.0);

    // Sep
    rx -= 9.0;
    kt_gpu::canvas_fill_rect(c, rx + 4.0, y0 + 11.0, 1.0, 16.0, tok.border_strong);

    // Session selector ("24/7" avoids duplicate "ALL" with left date-range bar)
    let sess_lbl = match app.session { Regular => "RTH", Extended => "ETH", All => "24/7" };
    rx -= 44.0;
    let ss_hov = ws_push_hit(app, rx, chip_y, 40.0, chip_h, HitAction.OpenSessionMenu, 0, 0, 0);
    if ss_hov { kt_gpu::canvas_rounded_rect(c, rx, chip_y, 40.0, chip_h, tok.radius_sm, tok.hover); }
    kt_gpu::canvas_text_vcenter(c, rx, chip_y, chip_h, sess_lbl, 11.5, kt_gpu::FontWeight.SemiBold, false, if ss_hov { tok.fg_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, 40.0);

    // Sep
    rx -= 9.0;
    kt_gpu::canvas_fill_rect(c, rx + 4.0, y0 + 11.0, 1.0, 16.0, tok.border_strong);

    // Live Clock + Timezone Trigger
    var clk: u8[>..] = [];
    kt_format::format_clock(clk, app.now_epoch_ms, tz_offset_at(app.tz_idx), tz_label_at(app.tz_idx));
    let clk_w: f32 = 124.0;
    rx -= clk_w + 4.0;
    let tz_hov = ws_push_hit(app, rx, chip_y, clk_w, chip_h, HitAction.OpenTimezoneMenu, 0, 0, 0);
    if tz_hov { kt_gpu::canvas_rounded_rect(c, rx, chip_y, clk_w, chip_h, tok.radius_sm, tok.hover); }
    kt_gpu::canvas_text_vcenter(c, rx, chip_y, chip_h, clk[..], 11.5, kt_gpu::FontWeight.SemiBold, false, if tz_hov { tok.fg_bright } else { tok.fg }, kt_gpu::TextAlign.Center, clk_w);
}

// ── 4. RIGHT SIDEBAR (44px) & EXPANDABLE SIDE PANEL DOCK (280px) ─────────────

fn paint_sidebar_and_dock(c: kt_gpu::KtCanvas&, app: WorkspaceApp&, ind_arena: const kt_model::IndicatorArena&, drawings: const kt_draw::DrawingStore&, win_w: f32, win_h: f32) {
    let tok = app.tokens;
    let y0 = kt_theme::TOPBAR_H;
    let h = max(100.0, win_h - kt_theme::TOPBAR_H - kt_theme::BOTTOMBAR_H);
    let sx = win_w - kt_theme::SIDEBAR_W;

    // Right rail background + left border
    kt_gpu::canvas_fill_rect(c, sx, y0, kt_theme::SIDEBAR_W, h, tok.bg);
    kt_gpu::canvas_fill_rect(c, sx, y0, 1.0, h, tok.border_soft);

    // Top icons: Watchlist & Alerts
    var y = y0 + 8.0;
    let wl_act = match app.side_panel { Watchlist => true, _ => false };
    let wl_hov = ws_push_hit(app, sx + 6.0, y, 32.0, 30.0, HitAction.ToggleSidePanel, 3, 0, 0);
    if wl_act || wl_hov { kt_gpu::canvas_rounded_rect(c, sx + 6.0, y, 32.0, 30.0, tok.radius_sm, if wl_act { tok.hover_strong } else { tok.hover }); }
    draw_icon(c, IconId.Watchlist, sx + 22.0, y + 15.0, 17.0, if wl_act || wl_hov { tok.fg_bright } else { tok.fg_muted });
    y += 36.0;

    let al_act = match app.side_panel { Alerts => true, _ => false };
    let al_hov = ws_push_hit(app, sx + 6.0, y, 32.0, 30.0, HitAction.ToggleSidePanel, 4, 0, 0);
    if al_act || al_hov { kt_gpu::canvas_rounded_rect(c, sx + 6.0, y, 32.0, 30.0, tok.radius_sm, if al_act { tok.hover_strong } else { tok.hover }); }
    draw_icon(c, IconId.Bell, sx + 22.0, y + 15.0, 17.0, if al_act || al_hov { tok.fg_bright } else { tok.fg_muted });
    if app.alerts.len > 0 {
        kt_gpu::canvas_rounded_rect(c, sx + 22.0, y + 3.0, 13.0, 13.0, 6.5, tok.accent);
        var abuf: u8[>..] = [];
        format(abuf, app.alerts.len);
        kt_gpu::canvas_text_vcenter(c, sx + 22.0, y + 3.0, 13.0, abuf[..], 9.0, kt_gpu::FontWeight.Bold, false, tok.fg_on_fill, kt_gpu::TextAlign.Center, 13.0);
    }

    // Bottom icons: Object Tree, Data Window | Shortcuts
    var by = y0 + h - 38.0;
    let kb_hov = ws_push_hit(app, sx + 6.0, by, 32.0, 30.0, HitAction.OpenShortcuts, 0, 0, 0);
    if kb_hov { kt_gpu::canvas_rounded_rect(c, sx + 6.0, by, 32.0, 30.0, tok.radius_sm, tok.hover); }
    draw_icon(c, IconId.Keyboard, sx + 22.0, by + 15.0, 17.0, if kb_hov { tok.fg_bright } else { tok.fg_muted });

    by -= 10.0;
    kt_gpu::canvas_fill_rect(c, sx + 10.0, by + 4.0, 24.0, 1.0, tok.border_soft);

    by -= 34.0;
    let dw_act = match app.side_panel { DataWindow => true, _ => false };
    let dw_hov = ws_push_hit(app, sx + 6.0, by, 32.0, 30.0, HitAction.ToggleSidePanel, 2, 0, 0);
    if dw_act || dw_hov { kt_gpu::canvas_rounded_rect(c, sx + 6.0, by, 32.0, 30.0, tok.radius_sm, if dw_act { tok.hover_strong } else { tok.hover }); }
    draw_icon(c, IconId.DataWindow, sx + 22.0, by + 15.0, 17.0, if dw_act || dw_hov { tok.fg_bright } else { tok.fg_muted });

    by -= 36.0;
    let ot_act = match app.side_panel { ObjectTree => true, _ => false };
    let ot_hov = ws_push_hit(app, sx + 6.0, by, 32.0, 30.0, HitAction.ToggleSidePanel, 1, 0, 0);
    if ot_act || ot_hov { kt_gpu::canvas_rounded_rect(c, sx + 6.0, by, 32.0, 30.0, tok.radius_sm, if ot_act { tok.hover_strong } else { tok.hover }); }
    draw_icon(c, IconId.Layers, sx + 22.0, by + 15.0, 17.0, if ot_act || ot_hov { tok.fg_bright } else { tok.fg_muted });

    // ── Expandable Side Panel Dock (280px) ──
    let is_none = match app.side_panel { None => true, _ => false };
    if is_none { return; }

    let pw = app.side_panel_w;
    let px = sx - pw;
    kt_gpu::canvas_push_clip(c, px, y0, pw, h);
    kt_gpu::canvas_fill_rect(c, px, y0, pw, h, tok.surface);
    kt_gpu::canvas_fill_rect(c, px, y0, 1.0, h, tok.border_soft);

    // Header
    let ptitle = match app.side_panel {
        ObjectTree => kt_i18n::tr(app.locale, kt_i18n::MsgId.PanelObjectTree),
        DataWindow => kt_i18n::tr(app.locale, kt_i18n::MsgId.PanelDataWindow),
        Watchlist  => kt_i18n::tr(app.locale, kt_i18n::MsgId.PanelWatchlist),
        Alerts     => kt_i18n::tr(app.locale, kt_i18n::MsgId.PanelAlerts),
        None       => "",
    };
    kt_gpu::canvas_text_vcenter(c, px + 14.0, y0, 36.0, ptitle, 13.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_bright);
    let cl_hov = ws_push_hit(app, px + pw - 32.0, y0 + 5.0, 26.0, 26.0, HitAction.ToggleSidePanel, 0, 0, 1);
    if cl_hov { kt_gpu::canvas_rounded_rect(c, px + pw - 32.0, y0 + 5.0, 26.0, 26.0, 4.0, tok.hover); }
    draw_icon(c, IconId.CloseX, px + pw - 19.0, y0 + 18.0, 12.0, tok.fg_muted);
    kt_gpu::canvas_fill_rect(c, px, y0 + 36.0, pw, 1.0, tok.border_soft);

    var ry = y0 + 44.0 - app.side_scroll * 28.0;
    let cell = app.cells[app.active_cell];

    match app.side_panel {
        ObjectTree => {
            // Primary Series row
            kt_gpu::canvas_text_vcenter(c, px + 14.0, ry, 20.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.MainPaneHdr), 10.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_muted);
            ry += 22.0;
            kt_gpu::canvas_rounded_rect(c, px + 8.0, ry, pw - 16.0, 28.0, 4.0, tok.hover);
            draw_symbol_avatar(c, px + 22.0, ry + 14.0, 7.0, cell.symbol.ticker[..]);
            kt_gpu::canvas_text_vcenter(c, px + 36.0, ry, 28.0, cell.symbol.ticker[..], 12.0, kt_gpu::FontWeight.Medium, false, tok.fg_bright);
            ry += 32.0;

            // Indicators in active cell
            for si in 0..app.cell_inds.len {
                if app.cell_inds[si].cell_idx != app.active_cell { continue; }
                let inst = app.cell_inds[si].inst;
                let ehov = ws_push_hit(app, px + pw - 56.0, ry + 2.0, 22.0, 22.0, HitAction.ObjectTreeToggleVis, 0, si, 1);
                let dhov = ws_push_hit(app, px + pw - 30.0, ry + 2.0, 22.0, 22.0, HitAction.ObjectTreeDelete, 0, si, 1);
                kt_gpu::canvas_circle(c, px + 18.0, ry + 13.0, 4.0, inst.color0, 10);
                kt_gpu::canvas_text_vcenter(c, px + 28.0, ry, 26.0, inst.title[..], 11.5, kt_gpu::FontWeight.Regular, false, if inst.visible { tok.fg_bright } else { tok.fg_muted });
                if ehov { kt_gpu::canvas_rounded_rect(c, px + pw - 56.0, ry + 2.0, 22.0, 22.0, 4.0, tok.hover); }
                if dhov { kt_gpu::canvas_rounded_rect(c, px + pw - 30.0, ry + 2.0, 22.0, 22.0, 4.0, tok.hover); }
                draw_icon(c, if inst.visible { IconId.Eye } else { IconId.EyeOff }, px + pw - 45.0, ry + 13.0, 13.0, tok.fg_muted);
                draw_icon(c, IconId.Trash, px + pw - 19.0, ry + 13.0, 13.0, if dhov { tok.danger } else { tok.fg_muted });
                ry += 28.0;
            }

            // Drawings section
            ry += 8.0;
            kt_gpu::canvas_text_vcenter(c, px + 14.0, ry, 20.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.DrawingsHdr), 10.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_muted);
            ry += 22.0;
            if drawings.items.len == 0 {
                kt_gpu::canvas_text_vcenter(c, px + 14.0, ry, 22.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.NoDrawings), 11.5, kt_gpu::FontWeight.Regular, false, tok.fg_faint);
            }
            for di in 0..drawings.items.len {
                let d = drawings.items[di];
                let ehov = ws_push_hit(app, px + pw - 56.0, ry + 2.0, 22.0, 22.0, HitAction.ObjectTreeToggleVis, 1, di, 1);
                let dhov = ws_push_hit(app, px + pw - 30.0, ry + 2.0, 22.0, 22.0, HitAction.ObjectTreeDelete, 1, di, 1);
                kt_gpu::canvas_circle(c, px + 18.0, ry + 13.0, 4.0, d.color, 10);
                kt_gpu::canvas_text_vcenter(c, px + 28.0, ry, 26.0, d.kind_id[..], 11.5, kt_gpu::FontWeight.Regular, false, if d.visible { tok.fg_bright } else { tok.fg_muted });
                if ehov { kt_gpu::canvas_rounded_rect(c, px + pw - 56.0, ry + 2.0, 22.0, 22.0, 4.0, tok.hover); }
                if dhov { kt_gpu::canvas_rounded_rect(c, px + pw - 30.0, ry + 2.0, 22.0, 22.0, 4.0, tok.hover); }
                draw_icon(c, if d.visible { IconId.Eye } else { IconId.EyeOff }, px + pw - 45.0, ry + 13.0, 13.0, tok.fg_muted);
                draw_icon(c, IconId.Trash, px + pw - 19.0, ry + 13.0, 13.0, if dhov { tok.danger } else { tok.fg_muted });
                ry += 28.0;
            }
        },
        DataWindow => {
            let dslice = app.disp_bars[cell.disp_start..(cell.disp_start + cell.disp_len)];
            let bidx = if cell.ch_active && cell.ch_bar_idx >= 0 && cell.ch_bar_idx < dslice.len {
                cell.ch_bar_idx
            } else {
                max(0, dslice.len - 1)
            };
            if dslice.len > 0 {
                let b = dslice[bidx];
                let chg = b.close - b.open;
                let pct = if b.open > 1e-9 { (chg / b.open) * 100.0 } else { 0.0 };
                let up_c = if chg >= 0.0 { tok.up } else { tok.down };
                var vbuf: u8[>..] = [];

                let rows_lbl: (const u8[:])[6] = [
                    kt_i18n::tr(app.locale, kt_i18n::MsgId.LblOpen),
                    kt_i18n::tr(app.locale, kt_i18n::MsgId.LblHigh),
                    kt_i18n::tr(app.locale, kt_i18n::MsgId.LblLow),
                    kt_i18n::tr(app.locale, kt_i18n::MsgId.LblClose),
                    kt_i18n::tr(app.locale, kt_i18n::MsgId.LblChange),
                    kt_i18n::tr(app.locale, kt_i18n::MsgId.Volume),
                ];
                for k in 0..6 {
                    vbuf.clear();
                    if k == 0 { kt_format::format_price(vbuf, b.open, cell.symbol.decimals, true); }
                    else if k == 1 { kt_format::format_price(vbuf, b.high, cell.symbol.decimals, true); }
                    else if k == 2 { kt_format::format_price(vbuf, b.low, cell.symbol.decimals, true); }
                    else if k == 3 { kt_format::format_price(vbuf, b.close, cell.symbol.decimals, true); }
                    else if k == 4 { kt_format::format_pct(vbuf, pct, true); }
                    else { kt_format::format_compact_vol(vbuf, b.volume); }

                    kt_gpu::canvas_text_vcenter(c, px + 14.0, ry, 24.0, rows_lbl[k], 12.0, kt_gpu::FontWeight.Regular, false, tok.fg_muted);
                    kt_gpu::canvas_text_vcenter(c, px + pw - 14.0, ry, 24.0, vbuf[..], 12.0, kt_gpu::FontWeight.Medium, false, if k == 4 { up_c } else { tok.fg_bright }, kt_gpu::TextAlign.Right, 0.0);
                    kt_gpu::canvas_fill_rect(c, px + 12.0, ry + 24.0, pw - 24.0, 1.0, tok.border_faint);
                    ry += 26.0;
                }

                // Active indicator readouts grouped by parent indicator with commas & hairline dividers
                ry += 10.0;
                kt_gpu::canvas_text_vcenter(c, px + 14.0, ry, 20.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.IndicatorsHdr), 10.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_muted);
                ry += 22.0;
                for si in 0..app.cell_inds.len {
                    if app.cell_inds[si].cell_idx != app.active_cell { continue; }
                    let inst = app.cell_inds[si].inst;
                    if !inst.visible { continue; }
                    kt_gpu::canvas_text_vcenter(c, px + 14.0, ry, 20.0, inst.title[..], 11.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_bright);
                    ry += 21.0;
                    for sidx in inst.series_start..(inst.series_start + inst.series_len) {
                        let ser = ind_arena.series[sidx];
                        if bidx < ser.point_len {
                            let pt = ind_arena.points[ser.point_start + bidx];
                            if pt.valid {
                                vbuf.clear();
                                kt_format::format_price(vbuf, pt.value, 2, abs(pt.value) >= 1000.0);
                                kt_gpu::canvas_text_vcenter(c, px + 22.0, ry, 22.0, ser.name[..], 11.5, kt_gpu::FontWeight.Regular, false, tok.fg_muted);
                                kt_gpu::canvas_text_vcenter(c, px + pw - 14.0, ry, 22.0, vbuf[..], 11.5, kt_gpu::FontWeight.Medium, false, ser.color, kt_gpu::TextAlign.Right, 0.0);
                                kt_gpu::canvas_fill_rect(c, px + 14.0, ry + 22.0, pw - 28.0, 1.0, tok.border_faint);
                                ry += 23.0;
                            }
                        }
                    }
                    ry += 4.0;
                }
            }
        },
        Watchlist => {
            var vbuf: u8[>..] = [];
            for i in 0..app.watchlist.len {
                let s = app.watchlist[i];
                let is_sel = (s.ticker[..] == cell.symbol.ticker[..]);
                let rhov = ws_push_hit(app, px + 6.0, ry, pw - 12.0, 40.0, HitAction.PickSymbolRow, i, 0, 1);
                if is_sel || rhov {
                    kt_gpu::canvas_rounded_rect(c, px + 6.0, ry, pw - 12.0, 40.0, 5.0, if is_sel { tok.hover_strong } else { tok.hover });
                }
                draw_symbol_avatar(c, px + 24.0, ry + 20.0, 10.0, s.ticker[..]);
                kt_gpu::canvas_text_vcenter(c, px + 42.0, ry + 4.0, 16.0, s.ticker[..], 12.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_bright);
                kt_gpu::canvas_text_vcenter(c, px + 42.0, ry + 21.0, 14.0, s.exchange[..], 10.0, kt_gpu::FontWeight.Regular, false, tok.fg_muted);
                vbuf.clear();
                kt_format::format_price(vbuf, s.last_price, s.decimals, true);
                kt_gpu::canvas_text_vcenter(c, px + pw - 14.0, ry + 4.0, 16.0, vbuf[..], 12.0, kt_gpu::FontWeight.Medium, false, tok.fg_bright, kt_gpu::TextAlign.Right, 0.0);
                vbuf.clear();
                kt_format::format_pct(vbuf, s.change_pct, true);
                kt_gpu::canvas_text_vcenter(c, px + pw - 14.0, ry + 21.0, 14.0, vbuf[..], 10.5, kt_gpu::FontWeight.Medium, false, if s.change_pct >= 0.0 { tok.up } else { tok.down }, kt_gpu::TextAlign.Right, 0.0);
                ry += 44.0;
            }
        },
        Alerts => {
            let ahov = ws_push_hit(app, px + 12.0, ry, pw - 24.0, 30.0, HitAction.AddQuickAlert, 0, 0, 1);
            kt_gpu::canvas_rounded_rect(c, px + 12.0, ry, pw - 24.0, 30.0, 5.0, if ahov { tok.accent_bright } else { tok.accent });
            kt_gpu::canvas_text_vcenter(c, px + 12.0, ry, 30.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.CreateAlertBtn), 12.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_on_fill, kt_gpu::TextAlign.Center, pw - 24.0);
            ry += 40.0;
            var pbuf: u8[>..] = [];
            for ai in 0..app.alerts.len {
                let al = app.alerts[ai];
                kt_gpu::canvas_rounded_rect(c, px + 10.0, ry, pw - 20.0, 48.0, 6.0, tok.surface_elev, tok.border_soft, 1.0);
                kt_gpu::canvas_text_vcenter(c, px + 20.0, ry + 6.0, 16.0, al.symbol[..], 12.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_bright);
                pbuf.clear();
                pbuf.append(if al.above { ">= " } else { "<= " });
                kt_format::format_price(pbuf, al.price, 2, true);
                kt_gpu::canvas_text_vcenter(c, px + pw - 36.0, ry + 6.0, 16.0, pbuf[..], 11.5, kt_gpu::FontWeight.Medium, false, if al.above { tok.up } else { tok.down }, kt_gpu::TextAlign.Right, 0.0);
                let dah = ws_push_hit(app, px + pw - 32.0, ry + 4.0, 20.0, 20.0, HitAction.DeleteAlert, ai, 0, 1);
                if dah { kt_gpu::canvas_rounded_rect(c, px + pw - 32.0, ry + 4.0, 20.0, 20.0, 3.0, tok.hover); }
                draw_icon(c, IconId.CloseX, px + pw - 22.0, ry + 14.0, 9.0, if dah { tok.danger } else { tok.fg_muted });
                kt_gpu::canvas_text_vcenter(c, px + 20.0, ry + 25.0, 16.0, al.note[..], 10.5, kt_gpu::FontWeight.Regular, false, tok.fg_muted);
                ry += 56.0;
            }
        },
        None => {},
    }

    kt_gpu::canvas_pop_clip(c);
}

// ── 5. IN-CHART STATUSLINE + INDICATOR LEGEND ROWS (Exact Vela Screenshot!) ──

fn paint_cell_statusline_and_legends(c: kt_gpu::KtCanvas&, app: WorkspaceApp&, ind_arena: const kt_model::IndicatorArena&, cell_idx: i32) {
    let tok = app.tokens;
    let cell = app.cells[cell_idx];
    let b = cell.panes.panes[0].bounds;
    if b.w < 120.0 || b.h < 60.0 { return; }

    let dslice = app.disp_bars[cell.disp_start..(cell.disp_start + cell.disp_len)];
    let bidx = if cell.ch_active && cell.ch_bar_idx >= 0 && cell.ch_bar_idx < dslice.len {
        cell.ch_bar_idx
    } else {
        max(0, dslice.len - 1)
    };

    kt_gpu::canvas_push_clip(c, b.x, b.y, b.data_w - 4.0, b.h);

    var x = b.x + 10.0;
    let y = b.y + 8.0;

    // 18×18 Circular Brand Avatar
    draw_symbol_avatar(c, x + 9.0, y + 9.0, 8.5, cell.symbol.ticker[..]);
    x += 24.0;

    // Bold bright Ticker · Exchange · TF (exact Vela middle-dot rhythm)
    kt_gpu::canvas_text_vcenter(c, x, y, 18.0, cell.symbol.ticker[..], 13.0, kt_gpu::FontWeight.Bold, false, tok.fg_bright);
    x += (cell.symbol.ticker.len) * 7.6 + 6.0;
    kt_gpu::canvas_circle(c, x, y + 9.0, 1.4, tok.fg_muted, 8);
    x += 6.0;
    kt_gpu::canvas_text_vcenter(c, x, y, 18.0, cell.symbol.exchange[..], 11.5, kt_gpu::FontWeight.Medium, false, tok.fg_muted);
    x += (cell.symbol.exchange.len) * 6.5 + 6.0;
    kt_gpu::canvas_circle(c, x, y + 9.0, 1.4, tok.fg_muted, 8);
    x += 6.0;
    kt_gpu::canvas_text_vcenter(c, x, y, 18.0, cell.timeframe[..], 11.5, kt_gpu::FontWeight.Medium, false, tok.fg_muted);
    x += (cell.timeframe.len) * 6.4 + 8.0;

    // Green Market Live Sun Icon (exact match to Vela screenshot!)
    draw_icon(c, IconId.MarketLive, x + 6.0, y + 9.0, 12.0, tok.up);
    x += 18.0;

    // OHLC + Change & % (tight, even spacing matching Vela)
    var ohlc_y = y;
    var ohlc_x = x;
    if ohlc_x + 280.0 > b.x + b.data_w {
        ohlc_x = b.x + 10.0;
        ohlc_y = y + 20.0;
    }

    if dslice.len > 0 {
        let bar = dslice[bidx];
        let chg = bar.close - bar.open;
        let pct = if bar.open > 1e-9 { (chg / bar.open) * 100.0 } else { 0.0 };
        let vcol = if chg >= 0.0 { tok.up } else { tok.down };
        var nbuf: u8[>..] = [];

        let tags: (const u8[:])[4] = ["O", "H", "L", "C"];
        let vals: f64[4] = [bar.open, bar.high, bar.low, bar.close];
        for k in 0..4 {
            kt_gpu::canvas_text_vcenter(c, ohlc_x, ohlc_y, 18.0, tags[k], 11.0, kt_gpu::FontWeight.Regular, false, tok.fg_muted);
            ohlc_x += 10.5;
            nbuf.clear();
            kt_format::format_price(nbuf, vals[k], cell.symbol.decimals, true);
            kt_gpu::canvas_text_vcenter(c, ohlc_x, ohlc_y, 18.0, nbuf[..], 11.0, kt_gpu::FontWeight.Medium, false, vcol);
            ohlc_x += (nbuf.len) * 6.0 + 6.0;
        }
        nbuf.clear();
        kt_format::format_fixed(nbuf, chg, cell.symbol.decimals, true, true);
        nbuf.append(" (");
        kt_format::format_pct(nbuf, pct, true);
        nbuf.push(')');
        kt_gpu::canvas_text_vcenter(c, ohlc_x, ohlc_y, 18.0, nbuf[..], 11.0, kt_gpu::FontWeight.Medium, false, vcol);
    }

    // ── Overlay Indicator Legend Rows ──
    var ly = ohlc_y + 21.0;
    if !cell.legend_collapsed {
        var vbuf: u8[>..] = [];
        for si in 0..app.cell_inds.len {
            if app.cell_inds[si].cell_idx != cell_idx { continue; }
            let inst = app.cell_inds[si].inst;
            if inst.pane_id != 0 { continue; }
            var lx = b.x + 10.0;
            kt_gpu::canvas_text_vcenter(c, lx, ly, 16.0, inst.short_title[..], 11.5, kt_gpu::FontWeight.Medium, false, if inst.visible { tok.fg } else { tok.fg_faint });
            lx += (inst.short_title.len) * 6.4 + 6.0;
            if inst.visible && dslice.len > 0 {
                for sidx in inst.series_start..(inst.series_start + inst.series_len) {
                    let ser = ind_arena.series[sidx];
                    if bidx < ser.point_len {
                        let pt = ind_arena.points[ser.point_start + bidx];
                        if pt.valid {
                            vbuf.clear();
                            kt_format::format_price(vbuf, pt.value, 2, abs(pt.value) >= 1000.0);
                            var pc = if pt.has_color { pt.color } else { ser.color };
                            if !tok.dark && pc.r > 0.85 && pc.g > 0.55 && pc.b < 0.25 {
                                pc = kt_theme::rgba(pc.r * 0.72, pc.g * 0.58, pc.b * 0.35, 1.0);
                            }
                            kt_gpu::canvas_text_vcenter(c, lx, ly, 16.0, vbuf[..], 11.0, kt_gpu::FontWeight.Medium, false, pc);
                            lx += (vbuf.len) * 6.0 + 6.0;
                        }
                    }
                }
            }
            let eh = ws_push_hit(app, lx + 2.0, ly, 16.0, 16.0, HitAction.LegendToggleVis, cell_idx, si, 1);
            let gh = ws_push_hit(app, lx + 19.0, ly, 16.0, 16.0, HitAction.LegendEditInd, cell_idx, si, 1);
            let rh = ws_push_hit(app, lx + 36.0, ly, 16.0, 16.0, HitAction.LegendRemoveInd, cell_idx, si, 1);
            let row_hov = eh || gh || rh;
            if row_hov || !inst.visible { draw_icon(c, if inst.visible { IconId.Eye } else { IconId.EyeOff }, lx + 10.0, ly + 8.0, 11.0, if eh { tok.fg_bright } else { tok.fg_muted }); }
            if row_hov { draw_icon(c, IconId.Gear, lx + 27.0, ly + 8.0, 10.5, if gh { tok.accent_bright } else { tok.fg_muted }); }
            if row_hov { draw_icon(c, IconId.CloseX, lx + 44.0, ly + 8.0, 9.0, if rh { tok.danger } else { tok.fg_muted }); }
            ly += 18.0;
        }
        if cell.show_volume && dslice.len > 0 {
            vbuf.clear();
            kt_format::format_compact_vol(vbuf, dslice[bidx].volume);
            let vol_lbl = kt_i18n::tr(app.locale, kt_i18n::MsgId.Volume);
            kt_gpu::canvas_text_vcenter(c, b.x + 10.0, ly, 16.0, vol_lbl, 11.5, kt_gpu::FontWeight.Regular, false, tok.fg);
            let vol_vx = b.x + 16.0 + kt_i18n::visual_text_width(vol_lbl, 11.5);
            kt_gpu::canvas_text_vcenter(c, vol_vx, ly, 16.0, vbuf[..], 11.0, kt_gpu::FontWeight.Medium, false, if dslice[bidx].close >= dslice[bidx].open { tok.up } else { tok.down });
            ly += 18.0;
        }
        if cell.show_vpvr {
            kt_gpu::canvas_text_vcenter(c, b.x + 10.0, ly, 16.0, "VRVP", 11.5, kt_gpu::FontWeight.Regular, false, tok.fg);
            ly += 18.0;
        }
    }

    // Small rounded Legend Collapse Chevron [^] centered cleanly
    let ch_hov = ws_push_hit(app, b.x + 10.0, ly + 2.0, 22.0, 16.0, HitAction.LegendCollapse, cell_idx, 0, 1);
    kt_gpu::canvas_rounded_rect(c, b.x + 10.0, ly + 2.0, 22.0, 16.0, 4.0, if ch_hov { tok.hover } else { tok.surface }, tok.border_strong, 1.0);
    draw_icon(c, if cell.legend_collapsed { IconId.ChevronDown } else { IconId.ChevronUp }, b.x + 21.0, ly + 10.0, 8.5, tok.fg);

    kt_gpu::canvas_pop_clip(c);

    // ── Sub-Pane Legend Rows ──
    for pi in 1..cell.panes.pane_count {
        let pb = cell.panes.panes[pi].bounds;
        let pid = cell.panes.panes[pi].pane_id;
        if pb.h < 20.0 { continue; }
        var sly = pb.y + 6.0;
        var vbuf: u8[>..] = [];
        for si in 0..app.cell_inds.len {
            if app.cell_inds[si].cell_idx != cell_idx || app.cell_inds[si].inst.pane_id != pid { continue; }
            let inst = app.cell_inds[si].inst;
            var slx = pb.x + 10.0;
            kt_gpu::canvas_text_vcenter(c, slx, sly, 16.0, inst.short_title[..], 11.5, kt_gpu::FontWeight.Medium, false, tok.fg);
            slx += (inst.short_title.len) * 6.8 + 8.0;
            if dslice.len > 0 {
                for sidx in inst.series_start..(inst.series_start + inst.series_len) {
                    let ser = ind_arena.series[sidx];
                    if bidx < ser.point_len {
                        let pt = ind_arena.points[ser.point_start + bidx];
                        if pt.valid {
                            vbuf.clear();
                            kt_format::format_price(vbuf, pt.value, 2, abs(pt.value) >= 1000.0);
                            kt_gpu::canvas_text_vcenter(c, slx, sly, 16.0, vbuf[..], 11.5, kt_gpu::FontWeight.Medium, false, ser.color);
                            slx += (vbuf.len) * 6.6 + 6.0;
                        }
                    }
                }
            }
            sly += 17.0;
        }
    }
}

// ── 6. FLOATING WORKSPACE REPLAY BAR & DRAWING STYLE BAR ─────────────────────

fn paint_floating_bars(c: kt_gpu::KtCanvas&, app: WorkspaceApp&, drawings: const kt_draw::DrawingStore&, win_w: f32, win_h: f32) {
    let tok = app.tokens;

    // Replay Floating Control Bar (floats cleanly inside main pane above sub-pane/time-axis with balanced spacing)
    if app.replay.active {
        let rw: f32 = 304.0;
        let rh: f32 = 36.0;
        let main_b = app.cells[app.active_cell].panes.panes[0].bounds;
        let rx = main_b.x + (main_b.data_w - rw) * 0.5;
        let ry = main_b.y + main_b.h - rh - 10.0;
        kt_gpu::canvas_shadow(c, kt_gpu::ShadowCmd { x: rx, y: ry, w: rw, h: rh, radius: 8.0, oy: 4.0, blur: 16.0, color: tok.shadow_color, .. });
        kt_gpu::canvas_rounded_rect(c, rx, ry, rw, rh, 8.0, tok.surface_overlay, tok.border_strong, 1.0);

        var x = rx + 12.0;
        kt_gpu::canvas_text_vcenter(c, x, ry, rh, kt_i18n::tr(app.locale, kt_i18n::MsgId.Replay), 10.5, kt_gpu::FontWeight.Bold, false, tok.accent_bright);
        x += 52.0;

        let sb_h = ws_push_hit(app, x, ry + 4.0, 28.0, 28.0, HitAction.ReplayStepBack, 0, 0, 2);
        if sb_h { kt_gpu::canvas_rounded_rect(c, x, ry + 4.0, 28.0, 28.0, 4.0, tok.hover); }
        draw_icon(c, IconId.StepBack, x + 14.0, ry + 18.0, 13.0, tok.fg_bright);
        x += 30.0;

        let pl_h = ws_push_hit(app, x, ry + 4.0, 32.0, 28.0, HitAction.ReplayPlayPause, 0, 0, 2);
        kt_gpu::canvas_rounded_rect(c, x, ry + 4.0, 32.0, 28.0, 5.0, if pl_h { tok.accent_bright } else { tok.accent });
        draw_icon(c, if app.replay.playing { IconId.Pause } else { IconId.Play }, x + 16.0, ry + 18.0, 12.0, tok.fg_on_fill);
        x += 34.0;

        let sf_h = ws_push_hit(app, x, ry + 4.0, 28.0, 28.0, HitAction.ReplayStepFwd, 0, 0, 2);
        if sf_h { kt_gpu::canvas_rounded_rect(c, x, ry + 4.0, 28.0, 28.0, 4.0, tok.hover); }
        draw_icon(c, IconId.StepFwd, x + 14.0, ry + 18.0, 13.0, tok.fg_bright);
        x += 32.0;

        var spbuf: u8[>..] = [];
        kt_format::format_fixed(spbuf, app.replay.speed_bars_sec, 1, false, false);
        spbuf.push('x');
        let sp_h = ws_push_hit(app, x, ry + 5.0, 40.0, 26.0, HitAction.ReplaySpeedCycle, 0, 0, 2);
        kt_gpu::canvas_rounded_rect(c, x, ry + 5.0, 40.0, 26.0, 4.0, if sp_h { tok.hover_strong } else { tok.hover });
        kt_gpu::canvas_text_vcenter(c, x, ry + 5.0, 26.0, spbuf[..], 11.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_bright, kt_gpu::TextAlign.Center, 40.0);
        x += 48.0;

        var prbuf: u8[>..] = [];
        format(prbuf, app.replay.cut_bar_idx + 1);
        prbuf.push('/');
        format(prbuf, app.replay.total_bars);
        kt_gpu::canvas_text_vcenter(c, x, ry, rh, prbuf[..], 11.0, kt_gpu::FontWeight.Medium, false, tok.fg);

        let ex_h = ws_push_hit(app, rx + rw - 32.0, ry + 4.0, 26.0, 28.0, HitAction.ReplayExit, 0, 0, 2);
        if ex_h { kt_gpu::canvas_rounded_rect(c, rx + rw - 32.0, ry + 4.0, 26.0, 28.0, 4.0, tok.hover); }
        draw_icon(c, IconId.CloseX, rx + rw - 19.0, ry + 18.0, 11.0, tok.fg_muted);
    }

    // Selected Drawing Floating Style Toolbar (Colors | Width 1/2/3 | Style | Clone | Lock | Delete)
    if drawings.selected_id > 0 {
        var cur_lw: f32 = 1.5;
        var cur_ls = kt_model::LineStyle.Solid;
        var cur_locked = false;
        for di in 0..drawings.items.len {
            if drawings.items[di].id == drawings.selected_id {
                cur_lw = drawings.items[di].line_width;
                cur_ls = drawings.items[di].line_style;
                cur_locked = drawings.items[di].locked;
                break;
            }
        }
        let dw: f32 = 386.0;
        let dh: f32 = 34.0;
        let main_b = app.cells[app.active_cell].panes.panes[0].bounds;
        let dx = max(main_b.x + 12.0, main_b.x + main_b.data_w - dw - 14.0);
        let dy = kt_theme::TOPBAR_H + 8.0;
        kt_gpu::canvas_shadow(c, kt_gpu::ShadowCmd { x: dx, y: dy, w: dw, h: dh, radius: 6.0, oy: 4.0, blur: 16.0, color: tok.shadow_color, .. });
        kt_gpu::canvas_rounded_rect(c, dx, dy, dw, dh, 6.0, tok.surface_overlay, tok.border_strong, 1.0);

        var sx = dx + 10.0;
        for k in 0..6 {
            let swc = kt_theme::categorical_at(k);
            let sh = ws_push_hit(app, sx, dy + 7.0, 20.0, 20.0, HitAction.DrawingColorSel, k, 0, 2);
            if sh { kt_gpu::canvas_rounded_rect(c, sx - 1.0, dy + 6.0, 22.0, 22.0, 4.0, tok.hover); }
            kt_gpu::canvas_circle(c, sx + 10.0, dy + 17.0, 6.2, swc, 16);
            sx += 23.0;
        }
        kt_gpu::canvas_fill_rect(c, sx + 3.0, dy + 7.0, 1.0, 20.0, tok.border_strong);
        sx += 9.0;

        // Line widths: 1px / 2px / 3px
        let widths: (const u8[:])[3] = ["1", "2", "3"];
        for wi in 0..3 {
            let act_w = abs(cur_lw - (wi + 1)) < 0.6;
            let wh = ws_push_hit(app, sx, dy + 5.0, 22.0, 24.0, HitAction.DrawingWidthSel, wi + 1, 0, 2);
            if act_w { kt_gpu::canvas_rounded_rect(c, sx, dy + 5.0, 22.0, 24.0, 4.0, kt_theme::with_alpha(tok.accent, 0.24)); }
            else if wh { kt_gpu::canvas_rounded_rect(c, sx, dy + 5.0, 22.0, 24.0, 4.0, tok.hover); }
            kt_gpu::canvas_text_vcenter(c, sx, dy + 5.0, 24.0, widths[wi], 10.5, kt_gpu::FontWeight.SemiBold, false, if act_w { tok.accent_bright } else { tok.fg }, kt_gpu::TextAlign.Center, 22.0);
            sx += 23.0;
        }

        // Line style toggle drawn with crisp vector geometry (Solid / Dashed / Dotted)
        let lsh = ws_push_hit(app, sx + 2.0, dy + 5.0, 28.0, 24.0, HitAction.DrawingStyleCycle, 0, 0, 2);
        if lsh { kt_gpu::canvas_rounded_rect(c, sx + 2.0, dy + 5.0, 28.0, 24.0, 4.0, tok.hover); }
        let lcol = if lsh { tok.fg_bright } else { tok.fg };
        let lsy = dy + 16.0;
        match cur_ls {
            Solid => {
                kt_gpu::canvas_fill_rect(c, sx + 7.0, lsy, 18.0, 2.0, lcol);
            },
            Dashed => {
                kt_gpu::canvas_fill_rect(c, sx + 7.0, lsy, 5.0, 2.0, lcol);
                kt_gpu::canvas_fill_rect(c, sx + 14.0, lsy, 5.0, 2.0, lcol);
                kt_gpu::canvas_fill_rect(c, sx + 21.0, lsy, 4.0, 2.0, lcol);
            },
            Dotted => {
                kt_gpu::canvas_fill_rect(c, sx + 7.0, lsy, 2.0, 2.0, lcol);
                kt_gpu::canvas_fill_rect(c, sx + 12.0, lsy, 2.0, 2.0, lcol);
                kt_gpu::canvas_fill_rect(c, sx + 17.0, lsy, 2.0, 2.0, lcol);
                kt_gpu::canvas_fill_rect(c, sx + 22.0, lsy, 2.0, 2.0, lcol);
            },
        }
        sx += 33.0;

        kt_gpu::canvas_fill_rect(c, sx + 2.0, dy + 7.0, 1.0, 20.0, tok.border_strong);
        sx += 8.0;

        // Inline Text Label Editor button (`T`)
        let eth = ws_push_hit(app, sx, dy + 4.0, 26.0, 26.0, HitAction.DrawingEditText, 0, 0, 2);
        if eth { kt_gpu::canvas_rounded_rect(c, sx, dy + 4.0, 26.0, 26.0, 4.0, tok.hover); }
        draw_icon(c, IconId.TextTool, sx + 13.0, dy + 17.0, 13.0, if eth { tok.accent_bright } else { tok.fg });
        sx += 28.0;

        // Clone / Duplicate drawing (crisp dual-square vector icon)
        let clh = ws_push_hit(app, sx, dy + 4.0, 26.0, 26.0, HitAction.DrawingCloneSel, 0, 0, 2);
        if clh { kt_gpu::canvas_rounded_rect(c, sx, dy + 4.0, 26.0, 26.0, 4.0, tok.hover); }
        let clc = if clh { tok.fg_bright } else { tok.fg };
        kt_gpu::canvas_stroke_rect(c, sx + 6.5, dy + 13.5, 8.5, 8.5, 1.3, clc);
        kt_gpu::canvas_fill_rect(c, sx + 10.5, dy + 10.5, 8.5, 1.3, clc);
        kt_gpu::canvas_fill_rect(c, sx + 17.7, dy + 10.5, 1.3, 8.5, clc);
        kt_gpu::canvas_fill_rect(c, sx + 10.5, dy + 10.5, 1.3, 3.0, clc);
        kt_gpu::canvas_fill_rect(c, sx + 15.0, dy + 17.7, 4.0, 1.3, clc);
        sx += 28.0;

        // Lock / Unlock
        let lh = ws_push_hit(app, sx, dy + 4.0, 26.0, 26.0, HitAction.DrawingLockSel, 0, 0, 2);
        if cur_locked { kt_gpu::canvas_rounded_rect(c, sx, dy + 4.0, 26.0, 26.0, 4.0, kt_theme::with_alpha(tok.accent, 0.24)); }
        else if lh { kt_gpu::canvas_rounded_rect(c, sx, dy + 4.0, 26.0, 26.0, 4.0, tok.hover); }
        draw_icon(c, IconId.Lock, sx + 13.0, dy + 17.0, 14.0, if cur_locked { tok.accent_bright } else { tok.fg });
        sx += 28.0;

        // Delete
        let th = ws_push_hit(app, sx, dy + 4.0, 26.0, 26.0, HitAction.DrawingDeleteSel, 0, 0, 2);
        if th { kt_gpu::canvas_rounded_rect(c, sx, dy + 4.0, 26.0, 26.0, 4.0, tok.hover); }
        draw_icon(c, IconId.Trash, sx + 13.0, dy + 17.0, 14.0, if th { tok.danger } else { tok.fg });
    }
}

// ── 6. COLLAPSIBLE BOTTOM ANALYTICS DOCK (P2: Strategy Tester + Risk & Portfolio VaR) ──
fn paint_bottom_dock(c: kt_gpu::KtCanvas&, app: WorkspaceApp&, win_w: f32, win_h: f32) {
    let dh = ws_bottom_dock_h(app, win_h);
    if dh <= 1.0 { return; }
    let tok = app.tokens;
    let left_w: f32 = if app.toolbar_collapsed { 14.0 } else { kt_theme::DRAWING_TOOLBAR_W };
    let right_dock: f32 = match app.side_panel { None => 0.0, _ => app.side_panel_w };
    let dx = left_w;
    let dw = max(160.0, win_w - left_w - kt_theme::SIDEBAR_W - right_dock);
    let dy = win_h - kt_theme::BOTTOMBAR_H - dh;

    kt_gpu::canvas_fill_rect(c, dx, dy, dw, dh, tok.bg);
    kt_gpu::canvas_fill_rect(c, dx, dy, dw, 1.0, tok.border_strong);

    let tab_h: f32 = 28.0;
    kt_gpu::canvas_fill_rect(c, dx, dy + 1.0, dw, tab_h - 1.0, tok.surface_sunken);
    kt_gpu::canvas_fill_rect(c, dx, dy + tab_h, dw, 1.0, tok.border_soft);

    let is_st = match app.bottom_panel { StrategyTester => true, _ => false };
    let is_rk = match app.bottom_panel { RiskPortfolio => true, _ => false };
    let is_po = match app.bottom_panel { PaperOrders => true, _ => false };
    let is_sc = match app.bottom_panel { Screener => true, _ => false };
    let is_jn = match app.bottom_panel { Journal => true, _ => false };
    let is_op = match app.bottom_panel { Options => true, _ => false };
    let is_fa = match app.bottom_panel { MacroFa => true, _ => false };

    var tx = dx + 8.0;
    let t1_h = ws_push_hit(app, tx, dy + 3.0, 74.0, 22.0, HitAction.ToggleBottomPanel, 1, 0, 1);
    if is_st { kt_gpu::canvas_rounded_rect(c, tx, dy + 3.0, 74.0, 22.0, 4.0, kt_theme::with_alpha(tok.accent, 0.22)); }
    else if t1_h { kt_gpu::canvas_rounded_rect(c, tx, dy + 3.0, 74.0, 22.0, 4.0, tok.hover); }
    kt_gpu::canvas_text_vcenter(c, tx, dy + 3.0, 22.0, "Strategy", 10.5, kt_gpu::FontWeight.SemiBold, false, if is_st { tok.accent_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, 74.0);
    tx += 77.0;

    let t2_h = ws_push_hit(app, tx, dy + 3.0, 62.0, 22.0, HitAction.ToggleBottomPanel, 2, 0, 1);
    if is_rk { kt_gpu::canvas_rounded_rect(c, tx, dy + 3.0, 62.0, 22.0, 4.0, kt_theme::with_alpha(tok.accent, 0.22)); }
    else if t2_h { kt_gpu::canvas_rounded_rect(c, tx, dy + 3.0, 62.0, 22.0, 4.0, tok.hover); }
    kt_gpu::canvas_text_vcenter(c, tx, dy + 3.0, 22.0, "Risk", 10.5, kt_gpu::FontWeight.SemiBold, false, if is_rk { tok.accent_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, 62.0);
    tx += 65.0;

    let t3_h = ws_push_hit(app, tx, dy + 3.0, 68.0, 22.0, HitAction.ToggleBottomPanel, 3, 0, 1);
    if is_po { kt_gpu::canvas_rounded_rect(c, tx, dy + 3.0, 68.0, 22.0, 4.0, kt_theme::with_alpha(tok.accent, 0.22)); }
    else if t3_h { kt_gpu::canvas_rounded_rect(c, tx, dy + 3.0, 68.0, 22.0, 4.0, tok.hover); }
    kt_gpu::canvas_text_vcenter(c, tx, dy + 3.0, 22.0, "Paper", 10.5, kt_gpu::FontWeight.SemiBold, false, if is_po { tok.accent_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, 68.0);
    tx += 71.0;

    let t4_h = ws_push_hit(app, tx, dy + 3.0, 70.0, 22.0, HitAction.ToggleBottomPanel, 4, 0, 1);
    if is_sc { kt_gpu::canvas_rounded_rect(c, tx, dy + 3.0, 70.0, 22.0, 4.0, kt_theme::with_alpha(tok.accent, 0.22)); }
    else if t4_h { kt_gpu::canvas_rounded_rect(c, tx, dy + 3.0, 70.0, 22.0, 4.0, tok.hover); }
    kt_gpu::canvas_text_vcenter(c, tx, dy + 3.0, 22.0, "Screener", 10.5, kt_gpu::FontWeight.SemiBold, false, if is_sc { tok.accent_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, 70.0);
    tx += 73.0;

    let t5_h = ws_push_hit(app, tx, dy + 3.0, 64.0, 22.0, HitAction.ToggleBottomPanel, 5, 0, 1);
    if is_jn { kt_gpu::canvas_rounded_rect(c, tx, dy + 3.0, 64.0, 22.0, 4.0, kt_theme::with_alpha(tok.accent, 0.22)); }
    else if t5_h { kt_gpu::canvas_rounded_rect(c, tx, dy + 3.0, 64.0, 22.0, 4.0, tok.hover); }
    kt_gpu::canvas_text_vcenter(c, tx, dy + 3.0, 22.0, "Journal", 10.5, kt_gpu::FontWeight.SemiBold, false, if is_jn { tok.accent_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, 64.0);
    tx += 67.0;

    let t6_h = ws_push_hit(app, tx, dy + 3.0, 68.0, 22.0, HitAction.ToggleBottomPanel, 6, 0, 1);
    if is_op { kt_gpu::canvas_rounded_rect(c, tx, dy + 3.0, 68.0, 22.0, 4.0, kt_theme::with_alpha(tok.accent, 0.22)); }
    else if t6_h { kt_gpu::canvas_rounded_rect(c, tx, dy + 3.0, 68.0, 22.0, 4.0, tok.hover); }
    kt_gpu::canvas_text_vcenter(c, tx, dy + 3.0, 22.0, "Options", 10.5, kt_gpu::FontWeight.SemiBold, false, if is_op { tok.accent_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, 68.0);
    tx += 71.0;

    let t7_h = ws_push_hit(app, tx, dy + 3.0, 76.0, 22.0, HitAction.ToggleBottomPanel, 7, 0, 1);
    if is_fa { kt_gpu::canvas_rounded_rect(c, tx, dy + 3.0, 76.0, 22.0, 4.0, kt_theme::with_alpha(tok.accent, 0.22)); }
    else if t7_h { kt_gpu::canvas_rounded_rect(c, tx, dy + 3.0, 76.0, 22.0, 4.0, tok.hover); }
    kt_gpu::canvas_text_vcenter(c, tx, dy + 3.0, 22.0, "Macro/FA", 10.5, kt_gpu::FontWeight.SemiBold, false, if is_fa { tok.accent_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, 76.0);

    if is_st {
        let run_h = ws_push_hit(app, dx + dw - 104.0, dy + 4.0, 68.0, 20.0, HitAction.RunInstitutionalBacktest, 0, 0, 1);
        kt_gpu::canvas_rounded_rect(c, dx + dw - 104.0, dy + 4.0, 68.0, 20.0, 4.0, if run_h { tok.accent_bright } else { tok.accent });
        kt_gpu::canvas_text_vcenter(c, dx + dw - 104.0, dy + 4.0, 20.0, "Re-Run", 10.5, kt_gpu::FontWeight.SemiBold, false, tok.fg_on_fill, kt_gpu::TextAlign.Center, 68.0);
    } else if is_sc {
        let ref_h = ws_push_hit(app, dx + dw - 104.0, dy + 4.0, 68.0, 20.0, HitAction.ScreenerRefresh, 0, 0, 1);
        kt_gpu::canvas_rounded_rect(c, dx + dw - 104.0, dy + 4.0, 68.0, 20.0, 4.0, if ref_h { tok.accent_bright } else { tok.accent });
        kt_gpu::canvas_text_vcenter(c, dx + dw - 104.0, dy + 4.0, 20.0, "Scan", 10.5, kt_gpu::FontWeight.SemiBold, false, tok.fg_on_fill, kt_gpu::TextAlign.Center, 68.0);
    } else if is_op || is_fa {
        let rp4_h = ws_push_hit(app, dx + dw - 104.0, dy + 4.0, 68.0, 20.0, HitAction.RefreshP4Tab, 0, 0, 1);
        kt_gpu::canvas_rounded_rect(c, dx + dw - 104.0, dy + 4.0, 68.0, 20.0, 4.0, if rp4_h { tok.accent_bright } else { tok.accent });
        kt_gpu::canvas_text_vcenter(c, dx + dw - 104.0, dy + 4.0, 20.0, "Refresh", 10.5, kt_gpu::FontWeight.SemiBold, false, tok.fg_on_fill, kt_gpu::TextAlign.Center, 68.0);
    }

    let cls_h = ws_push_hit(app, dx + dw - 28.0, dy + 4.0, 22.0, 20.0, HitAction.ToggleBottomPanel, 0, 0, 1);
    if cls_h { kt_gpu::canvas_rounded_rect(c, dx + dw - 28.0, dy + 4.0, 22.0, 20.0, 4.0, tok.hover); }
    kt_gpu::canvas_text_vcenter(c, dx + dw - 28.0, dy + 4.0, 20.0, "x", 11.0, kt_gpu::FontWeight.SemiBold, true, if cls_h { tok.fg_bright } else { tok.fg_muted }, kt_gpu::TextAlign.Center, 22.0);

    let body_y = dy + tab_h + 6.0;
    let body_h = max(48.0, dh - tab_h - 12.0);
    if is_st {
        let eq_w = max(180.0, (dw - 18.0) * 0.66);
        let hm_x = dx + 6.0 + eq_w + 6.0;
        let hm_w = max(120.0, dw - eq_w - 18.0);
        var an = kt_backtest::BacktestAnalytics {
            total_trades: app.bt_total_trades,
            win_rate_pct: app.bt_win_rate_pct,
            net_pnl_pct: app.bt_net_pnl_pct,
            max_drawdown_pct: app.bt_max_dd_pct,
            profit_factor: app.bt_pf,
            final_equity: app.bt_final_equity,
            sharpe_ratio: app.bt_sharpe,
            sortino_ratio: app.bt_sortino,
            sqn: app.bt_sqn,
            total_fees: app.bt_total_fees,
            ..
        };
        for v in app.bt_equity_curve { an.equity_curve.push(v); }
        for v in app.bt_drawdown_curve { an.drawdown_curve.push(v); }
        var grid = kt_backtest::ParamGrid2D {
            rows: app.pgrid_rows,
            cols: app.pgrid_cols,
            best_r: app.pgrid_best_r,
            best_c: app.pgrid_best_c,
            plateau_score: app.pgrid_plateau,
            ..
        };
        for v in app.pgrid_p1 { grid.p1_vals.push(v); }
        for v in app.pgrid_p2 { grid.p2_vals.push(v); }
        for v in app.pgrid_sharpe { grid.sharpe_grid.push(v); }

        let wfo_ok = app.wfo_fold_count > 0;
        let mc_ok = app.mc_report.runs > 0;
        kt_render::paint_equity_drawdown_panel(
            c, tok, dx + 6.0, body_y, eq_w, body_h, an,
            wfo_ok, app.wfo_oos_pnl, app.wfo_eff,
            mc_ok, app.mc_report.ruin_prob_pct, app.mc_report.dd_p95_pct,
        );
        kt_render::paint_param_heatmap_2d(c, tok, hm_x, body_y, hm_w, body_h, grid);
    } else if is_rk {
        let card_w = max(200.0, (dw - 18.0) * 0.46);
        let mat_x = dx + 6.0 + card_w + 6.0;
        let mat_w = max(140.0, dw - card_w - 18.0);

        kt_gpu::canvas_fill_rect(c, dx + 6.0, body_y, card_w, body_h, tok.surface);
        kt_gpu::canvas_stroke_rect(c, dx + 6.0, body_y, card_w, body_h, 1.0, tok.border_soft);
        kt_gpu::canvas_fill_rect(c, dx + 7.0, body_y + 1.0, card_w - 2.0, 24.0, tok.surface_sunken);
        kt_gpu::canvas_text_vcenter(c, dx + 14.0, body_y + 1.0, 24.0, if app.risk_linked_oms { "VERIFIED POSITION SIZER  |  OMS EXPOSURE LINKED  |  STRESS TEST" } else { "VERIFIED POSITION SIZER (k verify proved)  |  CB: ARMED" }, 10.0, kt_gpu::FontWeight.SemiBold, true, tok.up, kt_gpu::TextAlign.Left, card_w - 16.0);

        let rp = app.risk_plan;
        var l1: u8[>..] = [];
        l1.append("Equity: $10,000  |  Risk Cap: 1.00% ($");
        kt_format::format_fixed(l1, rp.risk_amount, 2, false, false);
        l1.append(")  |  R:R ");
        kt_format::format_fixed(l1, rp.rr_ratio, 2, false, false);
        l1.push('x');

        var l2: u8[>..] = [];
        l2.append("Qty: ");
        kt_format::format_fixed(l2, rp.qty, 4, false, false);
        l2.append("  |  Notional: $");
        kt_format::format_fixed(l2, rp.notional, 2, false, false);
        l2.append("  |  Margin (2x): $");
        kt_format::format_fixed(l2, rp.margin_required, 2, false, false);

        var l3: u8[>..] = [];
        l3.append("Isolated Liq Price: ");
        kt_format::format_fixed(l3, rp.liq_price, 2, false, false);
        l3.append("  |  Eff Lev: ");
        kt_format::format_fixed(l3, rp.effective_lev, 2, false, false);
        l3.append("x  |  Allowed: ");
        l3.append(if rp.allowed { "YES" } else { "NO" });

        kt_gpu::canvas_text_vcenter(c, dx + 14.0, body_y + 30.0, 20.0, l1[..], 10.5, kt_gpu::FontWeight.Medium, true, tok.fg_bright, kt_gpu::TextAlign.Left, card_w - 20.0);
        kt_gpu::canvas_text_vcenter(c, dx + 14.0, body_y + 52.0, 20.0, l2[..], 10.5, kt_gpu::FontWeight.Regular, true, tok.fg, kt_gpu::TextAlign.Left, card_w - 20.0);
        kt_gpu::canvas_text_vcenter(c, dx + 14.0, body_y + 74.0, 20.0, l3[..], 10.5, kt_gpu::FontWeight.Regular, true, if rp.allowed { tok.up } else { tok.danger }, kt_gpu::TextAlign.Left, card_w - 20.0);
        if body_h >= 148.0 {
            kt_render::paint_stress_test_strip(c, tok, dx + 12.0, body_y + 98.0, card_w - 12.0, min(54.0, body_h - 104.0), app.stress_results);
        }

        var sym0: u8[..16] = "";
        let tk = app.cells[clamp(app.active_cell as i64, 0, 15)].symbol.ticker[..];
        let take_l = min(tk.len, 10);
        sym0.append(tk[0..take_l]);
        var lbls: u8[..16][3] = [sym0, "ETHUSDT", "NVDA"];
        var pr = kt_risk::PortfolioRiskReport {
            asset_count: app.pr_asset_count,
            var_95_pct: app.pr_var95,
            cvar_95_pct: app.pr_cvar95,
            var_99_pct: app.pr_var99,
            ann_vol_pct: app.pr_ann_vol,
            ..
        };
        for v in app.pr_corr { pr.corr_matrix.push(v); }
        kt_render::paint_correlation_matrix(c, tok, mat_x, body_y, mat_w, body_h, pr, lbls[..]);
    } else if is_po {
        let left_pw = max(240.0, (dw - 18.0) * 0.44);
        let right_px = dx + 6.0 + left_pw + 6.0;
        let right_pw = max(160.0, dw - left_pw - 18.0);

        kt_gpu::canvas_fill_rect(c, dx + 6.0, body_y, left_pw, body_h, tok.surface);
        kt_gpu::canvas_stroke_rect(c, dx + 6.0, body_y, left_pw, body_h, 1.0, tok.border_soft);
        kt_gpu::canvas_fill_rect(c, dx + 7.0, body_y + 1.0, left_pw - 2.0, 24.0, tok.surface_sunken);
        kt_gpu::canvas_text_vcenter(c, dx + 14.0, body_y + 1.0, 24.0, if app.paper_halted { "PAPER OMS  |  CIRCUIT BREAKER HALTED" } else { "PAPER / REPLAY OMS  |  1% FIXED RISK BRACKET" }, 10.0, kt_gpu::FontWeight.SemiBold, true, if app.paper_halted { tok.danger } else { tok.fg_bright }, kt_gpu::TextAlign.Left, left_pw - 16.0);

        let by_btn = body_y + 32.0;
        let buy_h = ws_push_hit(app, dx + 14.0, by_btn, 108.0, 26.0, HitAction.PaperSubmitBracket, 1, 0, 1);
        kt_gpu::canvas_rounded_rect(c, dx + 14.0, by_btn, 108.0, 26.0, 4.0, if buy_h { tok.up } else { kt_theme::with_alpha(tok.up, 0.85) });
        kt_gpu::canvas_text_vcenter(c, dx + 14.0, by_btn, 26.0, "Buy Bracket", 11.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_on_fill, kt_gpu::TextAlign.Center, 108.0);

        let sell_h = ws_push_hit(app, dx + 128.0, by_btn, 108.0, 26.0, HitAction.PaperSubmitBracket, -1, 0, 1);
        kt_gpu::canvas_rounded_rect(c, dx + 128.0, by_btn, 108.0, 26.0, 4.0, if sell_h { tok.down } else { kt_theme::with_alpha(tok.down, 0.85) });
        kt_gpu::canvas_text_vcenter(c, dx + 128.0, by_btn, 26.0, "Sell Bracket", 11.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_on_fill, kt_gpu::TextAlign.Center, 108.0);

        let cls_ph = ws_push_hit(app, dx + 242.0, by_btn, 76.0, 26.0, HitAction.PaperClosePos, 0, 0, 1);
        kt_gpu::canvas_rounded_rect(c, dx + 242.0, by_btn, 76.0, 26.0, 4.0, if cls_ph { tok.hover_strong } else { tok.hover }, tok.border_strong, 1.0);
        kt_gpu::canvas_text_vcenter(c, dx + 242.0, by_btn, 26.0, "Close Pos", 10.5, kt_gpu::FontWeight.SemiBold, false, tok.fg_bright, kt_gpu::TextAlign.Center, 76.0);

        let rst_h = ws_push_hit(app, dx + 324.0, by_btn, 64.0, 26.0, HitAction.PaperResetAccount, 0, 0, 1);
        kt_gpu::canvas_rounded_rect(c, dx + 324.0, by_btn, 64.0, 26.0, 4.0, if rst_h { tok.hover_strong } else { tok.surface_sunken }, tok.border_soft, 1.0);
        kt_gpu::canvas_text_vcenter(c, dx + 324.0, by_btn, 26.0, "Reset", 10.5, kt_gpu::FontWeight.Medium, false, tok.fg_muted, kt_gpu::TextAlign.Center, 64.0);

        // List working orders with inline cancel buttons
        var oy = body_y + 66.0;
        var shown_o: i64 = 0;
        for oi in 0..app.paper_orders.len {
            let o = app.paper_orders[oi];
            let is_w = match o.status { Working => true, _ => false };
            if !is_w || oy + 20.0 > body_y + body_h - 4.0 { continue; }
            shown_o += 1;
            let opx = match o.kind { Stop => o.stop_price, StopLimit => o.stop_price, _ => o.limit_price };
            var obuf: u8[>..] = [];
            obuf.push('#'); format(obuf, o.id);
            obuf.push(' '); obuf.append(o.symbol[..]);
            obuf.push(' '); obuf.append(if o.tag.len > 0 { o.tag[..] } else { "ORD" });
            obuf.append(" @ "); kt_format::format_fixed(obuf, opx, 2, false, false);
            obuf.append("  qty "); kt_format::format_fixed(obuf, o.qty, 4, false, false);
            kt_gpu::canvas_text_vcenter(c, dx + 14.0, oy, 20.0, obuf[..], 10.0, kt_gpu::FontWeight.Medium, true, tok.fg, kt_gpu::TextAlign.Left, left_pw - 52.0);
            let ch = ws_push_hit(app, dx + left_pw - 30.0, oy + 1.0, 22.0, 18.0, HitAction.PaperCancelOrder, o.id, 0, 1);
            kt_gpu::canvas_rounded_rect(c, dx + left_pw - 30.0, oy + 1.0, 22.0, 18.0, 3.0, if ch { tok.danger } else { tok.surface_sunken }, tok.border_soft, 1.0);
            kt_gpu::canvas_text_vcenter(c, dx + left_pw - 30.0, oy + 1.0, 18.0, "x", 9.5, kt_gpu::FontWeight.SemiBold, true, if ch { tok.fg_on_fill } else { tok.fg_muted }, kt_gpu::TextAlign.Center, 22.0);
            oy += 21.0;
        }
        if shown_o == 0 {
            kt_gpu::canvas_text_vcenter(c, dx + 14.0, body_y + 72.0, 22.0, "No working orders. Click Buy/Sell Bracket or click DOM ladder to place Limit.", 10.5, kt_gpu::FontWeight.Regular, false, tok.fg_muted, kt_gpu::TextAlign.Left, left_pw - 24.0);
        }

        let eq_u = ws_paper_equity_usd(app);
        kt_render::paint_journal_panel(
            c, tok, right_px, body_y, right_pw, body_h,
            app.paper_journal[..], eq_u, app.paper_cash_cents / 100.0, app.paper_margin_cents / 100.0,
        );
    } else if is_sc {
        let active_tk = app.cells[clamp(app.active_cell as i64, 0, 15)].symbol.ticker[..];
        var sel_idx: i64 = -1;
        for i in 0..app.scan_rows.len {
            if app.scan_rows[i].symbol[..] == active_tk { sel_idx = i; break; }
        }
        kt_render::paint_screener_table(c, tok, dx + 6.0, body_y, dw - 12.0, body_h, app.scan_rows[..], sel_idx);
        let row_h: f32 = 22.0;
        let max_rows = max(1, floor((body_h - 26.0) / row_h) as i64);
        let show_n = min(app.scan_rows.len, max_rows);
        for i in 0..show_n {
            let ry = body_y + 24.0 + i * row_h;
            let _ = ws_push_hit(app, dx + 8.0, ry, dw - 16.0, row_h - 1.0, HitAction.ScreenerPickRow, i, 0, 1);
        }
    } else if is_jn {
        let eq_u = ws_paper_equity_usd(app);
        kt_render::paint_journal_panel(
            c, tok, dx + 6.0, body_y, dw - 12.0, body_h,
            app.paper_journal[..], eq_u, app.paper_cash_cents / 100.0, app.paper_margin_cents / 100.0,
        );
        // Clickable trade rows -> Jump directly to entry/exit bar on chart
        let row_h: f32 = 21.0;
        let max_rows = max(1, floor((body_h - 30.0) / row_h) as i64);
        let show_n = min(app.paper_journal.len, max_rows);
        for k in 0..show_n {
            let jidx = app.paper_journal.len - 1 - k;
            let ry = body_y + 27.0 + k * row_h;
            let _ = ws_push_hit(app, dx + 8.0, ry, dw - 16.0, row_h - 1.0, HitAction.JumpToTradeBar, 0, jidx, 1);
        }
    } else if is_op {
        var surf = kt_options::OptionSurfaceSummary {
            spot: app.opt_spot, dvol: app.opt_dvol, atm_iv: app.opt_atm_iv,
            skew_25d: app.opt_skew_25d, put_call_oi_rat: app.opt_pc_oi,
            max_pain: app.opt_max_pain, zero_gamma_flip: app.opt_zero_flip,
            total_net_gex: app.opt_net_gex, contract_count: app.opt_rows.len, ..
        };
        surf.underlying.clear(); surf.underlying.append(app.opt_underlying[..]);
        for r in app.opt_rows { surf.rows.push(r); }
        kt_render::paint_options_gex_and_smile(c, tok, dx + 6.0, body_y, dw - 12.0, body_h, surf, app.opt_source[..]);
    } else if is_fa {
        let left_w_fa = max(220.0, (dw - 18.0) * 0.54);
        let right_x_fa = dx + 6.0 + left_w_fa + 6.0;
        let right_w_fa = max(160.0, dw - left_w_fa - 18.0);
        let fa = app.fa_snap;
        var qrevs: f64[>..] = []; var qfcfs: f64[>..] = [];
        for i in 0..fa.quarter_count { qrevs.push(fa.quarters[i].revenue_m); qfcfs.push(fa.quarters[i].fcf_m); }
        let yc = app.yc_snap;
        var ycl: u8[..12][6] = [""; 6]; var ycr: f64[>..] = [];
        for i in 0..yc.count { ycl[i] = yc.points[i].label; ycr.push(yc.points[i].rate_pct); }
        let tk = app.cells[clamp(app.active_cell as i64, 0, 15)].symbol.ticker[..];
        kt_render::paint_fundamentals_or_macro_panel(
            c, tok, dx + 6.0, body_y, left_w_fa, body_h, tk,
            fa.valid, fa.source_label[..],
            fa.ttm_revenue_b, fa.ttm_fcf_b, fa.rev_yoy_pct, fa.net_margin_pct,
            fa.pe_ratio, fa.ps_ratio, fa.fcf_yield_pct, fa.net_cash_b,
            fa.quarter_count, qrevs[..], qfcfs[..],
            yc.count, ycl[..], ycr[..], yc.spread_long_short_bps, yc.regime[..], app.stat_arb,
        );
        kt_render::paint_seasonality_grid(c, tok, right_x_fa, body_y, right_w_fa, body_h, app.season_rep);
    }
}
