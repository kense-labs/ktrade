// KTrade UI — Vela Overlays, Popovers, Flyout Drawers, Modals, Context Menu & Toasts
// Covers TimeframeMenu, PriceStyleMenu, LayoutPicker (1×1..4×4 + sync), DrawingFlyout (79 tools),
// SymbolPicker, IndicatorPicker (78 indicators + Pine Script Editor), Chart Settings Dialog (6 tabs),
// Shortcuts Modal, Timezone/Session Drawers, Right-Click Context Menu, and Toast Notifications.

namespace kt_ui;

import std;
import math;
import src.core.theme.palette;
import src.core.theme.tokens;
import src.core.i18n.i18n;
import src.core.model.ohlcv;
import src.core.format.format;
import src.core.indicators.catalog;
import src.core.drawings.drawings;
import src.renderer.gpu_backend;
import .icons;
import .workspace_state;
import .chrome_bars;

fn paint_popover_box(c: kt_gpu::KtCanvas&, tok: const kt_theme::VelaTokens&, x: f32, y: f32, w: f32, h: f32, radius: f32 = 10.0) {
    kt_gpu::canvas_shadow(c, kt_gpu::ShadowCmd { x: x, y: y, w: w, h: h, radius: radius, oy: 10.0, blur: 28.0, color: tok.shadow_color, .. });
    kt_gpu::canvas_rounded_rect(c, x, y, w, h, radius, tok.surface_overlay, tok.border_strong, 1.0);
}

// Subtle framed rounded-square icon badge palette matching modern dark/light studio menus
fn menu_badge_colors(tok: const kt_theme::VelaTokens&, active: bool, hovered: bool) -> kt_theme::Rgba, kt_theme::Rgba, kt_theme::Rgba {
    if active {
        return kt_theme::with_alpha(tok.accent, if tok.dark { 0.20 } else { 0.14 }),
               kt_theme::with_alpha(tok.accent, 0.55),
               active_row_fg(tok);
    }
    if hovered {
        return if tok.dark { kt_theme::rgba(1.0, 1.0, 1.0, 0.08) } else { kt_theme::rgba(0.0, 0.0, 0.0, 0.06) },
               tok.border_strong,
               tok.fg_bright;
    }
    return if tok.dark { kt_theme::rgba(1.0, 1.0, 1.0, 0.035) } else { kt_theme::rgba(0.0, 0.0, 0.0, 0.03) },
           tok.border_soft,
           tok.fg;
}

fn append_upper(out: u8[>..]&, s: const u8[:]) {
    out.clear();
    for ch in s {
        if ch >= 'a' && ch <= 'z' { out.push(ch - 32); }
        else { out.push(ch); }
    }
}

struct FlyoutRow {
    is_header: bool = false,
    cat_idx:   i64 = 0,
}

// Dark-native / light-native active list row pill with crisp rounded accent border (no corner-clashing side bar)
fn paint_active_row_bg(c: kt_gpu::KtCanvas&, tok: const kt_theme::VelaTokens&, x: f32, y: f32, w: f32, h: f32, radius: f32 = 4.0) {
    let fill = kt_theme::with_alpha(tok.accent, if tok.dark { 0.18 } else { 0.12 });
    let brd  = kt_theme::with_alpha(tok.accent, if tok.dark { 0.52 } else { 0.45 });
    kt_gpu::canvas_rounded_rect(c, x, y, w, h, radius, fill, brd, 1.0);
}

fn active_row_fg(tok: const kt_theme::VelaTokens&) -> kt_theme::Rgba {
    if tok.dark { tok.accent_bright } else { tok.accent }
}

fn contains_icase(haystack: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > haystack.len { return false; }
    for i in 0..(haystack.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            var a = haystack[i + j];
            var b = needle[j];
            if a >= 'A' && a <= 'Z' { a = a + 32; }
            if b >= 'A' && b <= 'Z' { b = b + 32; }
            if a != b { ok = false; break; }
        }
        if ok { return true; }
    }
    false
}

fn paint_overlays_and_toasts(c: kt_gpu::KtCanvas&, app: WorkspaceApp&, drawings: const kt_draw::DrawingStore&, win_w: f32, win_h: f32) {
    let tok = app.tokens;

    match app.overlay {
        None => {},
        TimeframeMenu => {
            let x: f32 = 160.0;
            let y: f32 = kt_theme::TOPBAR_H + 5.0;
            let w: f32 = 204.0;
            let h: f32 = 406.0;
            paint_popover_box(c, tok, x, y, w, h, 10.0);
            var ry = y + 8.0;
            let cur_tf = app.cells[app.active_cell].timeframe[..];
            for i in 0..8 {
                if i == 0 {
                    kt_gpu::canvas_text_vcenter(c, x + 14.0, ry, 20.0, "MINUTES", 11.0, kt_gpu::FontWeight.SemiBold, false, kt_theme::with_alpha(tok.fg, 0.72));
                    ry += 22.0;
                } else if i == 4 {
                    kt_gpu::canvas_fill_rect(c, x + 12.0, ry + 1.0, w - 24.0, 1.0, tok.border_soft);
                    ry += 6.0;
                    kt_gpu::canvas_text_vcenter(c, x + 14.0, ry, 20.0, "HOURS", 11.0, kt_gpu::FontWeight.SemiBold, false, kt_theme::with_alpha(tok.fg, 0.72));
                    ry += 22.0;
                } else if i == 6 {
                    kt_gpu::canvas_fill_rect(c, x + 12.0, ry + 1.0, w - 24.0, 1.0, tok.border_soft);
                    ry += 6.0;
                    kt_gpu::canvas_text_vcenter(c, x + 14.0, ry, 20.0, "DAYS & WEEKS", 11.0, kt_gpu::FontWeight.SemiBold, false, kt_theme::with_alpha(tok.fg, 0.72));
                    ry += 22.0;
                }
                let lbl = tf_preset_at(i);
                let is_cur = (cur_tf == lbl);
                let hov = ws_push_hit(app, x + 6.0, ry, w - 12.0, 30.0, HitAction.SelectTimeframe, i, 0, 2);
                if is_cur { paint_active_row_bg(c, tok, x + 6.0, ry, w - 12.0, 30.0, 7.0); }
                else if hov { kt_gpu::canvas_rounded_rect(c, x + 6.0, ry, w - 12.0, 30.0, 7.0, tok.hover_strong); }
                let bf, bb, ic = menu_badge_colors(tok, is_cur, hov);
                draw_menu_icon_badge(c, x + 12.0, ry + 4.0, 22.0, IconId.Clock, 12.5, ic, bf, bb);
                kt_gpu::canvas_text_vcenter(c, x + 42.0, ry, 30.0, lbl, 12.5, kt_gpu::FontWeight.Medium, false, if is_cur { active_row_fg(tok) } else { tok.fg_bright });
                if is_cur { draw_icon(c, IconId.Check, x + w - 20.0, ry + 15.0, 12.0, active_row_fg(tok)); }
                ry += 32.0;
            }
            // Custom interval pill bar (3m, 45m, 2h, 6h, 12h)
            kt_gpu::canvas_fill_rect(c, x + 12.0, ry + 1.0, w - 24.0, 1.0, tok.border_soft);
            ry += 6.0;
            kt_gpu::canvas_text_vcenter(c, x + 14.0, ry, 18.0, "CUSTOM", 10.5, kt_gpu::FontWeight.SemiBold, false, kt_theme::with_alpha(tok.fg, 0.72));
            ry += 22.0;
            var cx = x + 10.0;
            for k in 0..5 {
                let ctf = custom_tf_at(k);
                let is_c = (cur_tf == ctf);
                let cw: f32 = 34.0;
                let ch = ws_push_hit(app, cx, ry, cw, 24.0, HitAction.SelectCustomTf, k, 0, 2);
                kt_gpu::canvas_rounded_rect(c, cx, ry, cw, 24.0, 5.0, if is_c { kt_theme::with_alpha(tok.accent, 0.22) } else if ch { tok.hover_strong } else { tok.surface_sunken }, if is_c { tok.accent } else { tok.border_soft }, 1.0);
                kt_gpu::canvas_text_vcenter(c, cx, ry, 24.0, ctf, 10.5, kt_gpu::FontWeight.Medium, false, if is_c { active_row_fg(tok) } else { tok.fg_bright }, kt_gpu::TextAlign.Center, cw);
                cx += cw + 3.5;
            }
        },
        PriceStyleMenu => {
            let x: f32 = 340.0;
            let y: f32 = kt_theme::TOPBAR_H + 5.0;
            let w: f32 = 236.0;
            let h: f32 = 376.0;
            paint_popover_box(c, tok, x, y, w, h, 10.0);
            let names: (const u8[:])[10] = [
                kt_i18n::tr(app.locale, kt_i18n::MsgId.StyleCandles),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.StyleHollowCandles),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.StyleBars),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.StyleLine),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.StyleLineMarkers),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.StyleStepLine),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.StyleArea),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.StyleBaseline),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.StyleColumns),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.StyleHeikinAshi),
            ];
            let cur_ord: i64 = match app.cells[app.active_cell].price_style {
                Candles => 0, HollowCandles => 1, Bars => 2, Line => 3, LineMarkers => 4,
                StepLine => 5, Area => 6, Baseline => 7, Columns => 8, HeikinAshi => 9,
            };
            var ry = y + 8.0;
            kt_gpu::canvas_text_vcenter(c, x + 14.0, ry, 18.0, "CHART STYLE", 11.0, kt_gpu::FontWeight.SemiBold, false, kt_theme::with_alpha(tok.fg, 0.72));
            ry += 22.0;
            for i in 0..10 {
                let is_cur = (cur_ord == i);
                let hov = ws_push_hit(app, x + 6.0, ry, w - 12.0, 32.0, HitAction.SelectPriceStyle, i, 0, 2);
                if is_cur { paint_active_row_bg(c, tok, x + 6.0, ry, w - 12.0, 32.0, 7.0); }
                else if hov { kt_gpu::canvas_rounded_rect(c, x + 6.0, ry, w - 12.0, 32.0, 7.0, tok.hover_strong); }
                let bf, bb, ic = menu_badge_colors(tok, is_cur, hov);
                draw_menu_icon_badge(c, x + 12.0, ry + 4.0, 24.0, price_style_icon(i), 13.5, ic, bf, bb);
                kt_gpu::canvas_text_vcenter(c, x + 44.0, ry, 32.0, names[i], 12.5, kt_gpu::FontWeight.Medium, false, if is_cur { active_row_fg(tok) } else { tok.fg_bright });
                if is_cur { draw_icon(c, IconId.Check, x + w - 20.0, ry + 16.0, 12.0, active_row_fg(tok)); }
                ry += 34.0;
            }
        },
        LayoutPicker => {
            let w: f32 = 228.0;
            let h: f32 = 278.0;
            let dock_w: f32 = match app.side_panel { None => 0.0, _ => app.side_panel_w };
            let x = max(20.0, win_w - kt_theme::SIDEBAR_W - dock_w - w - 12.0);
            let y = kt_theme::TOPBAR_H + 4.0;
            paint_popover_box(c, tok, x, y, w, h, 8.0);
            kt_gpu::canvas_text_vcenter(c, x + 14.0, y + 8.0, 20.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.ChartLayoutTitle), 10.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_muted);

            // Interactive 4×4 dynamic grid picker
            let gx0 = x + 18.0;
            let gy0 = y + 32.0;
            let cell_sz: f32 = 42.0;
            let gap: f32 = 6.0;
            var hov_r: i32 = app.grid_rows;
            var hov_c: i32 = app.grid_cols;
            for r in 0..4 {
                for cl in 0..4 {
                    let cx = gx0 + (cl) * (cell_sz + gap);
                    let cy = gy0 + (r) * (cell_sz + gap);
                    if app.mouse_x >= cx && app.mouse_x <= cx + cell_sz && app.mouse_y >= cy && app.mouse_y <= cy + cell_sz {
                        hov_r = (r + 1) as i32;
                        hov_c = (cl + 1) as i32;
                    }
                }
            }
            for r in 0..4 {
                for cl in 0..4 {
                    let cx = gx0 + (cl) * (cell_sz + gap);
                    let cy = gy0 + (r) * (cell_sz + gap);
                    let _ = ws_push_hit(app, cx, cy, cell_sz, cell_sz, HitAction.SelectLayoutGrid, r + 1, cl + 1, 2);
                    let lit = (r < (hov_r) && cl < (hov_c));
                    kt_gpu::canvas_rounded_rect(c, cx, cy, cell_sz, cell_sz, 4.0, if lit { kt_theme::with_alpha(tok.accent, 0.36) } else { tok.surface_sunken }, if lit { tok.accent } else { tok.border_strong }, if lit { 1.5 } else { 1.0 });
                }
            }

            var dim_lbl: u8[>..] = [];
            format(dim_lbl, hov_r);
            dim_lbl.append(" x ");
            format(dim_lbl, hov_c);
            dim_lbl.append(" grid");
            kt_gpu::canvas_text_vcenter(c, x, gy0 + 190.0, 20.0, dim_lbl[..], 11.5, kt_gpu::FontWeight.SemiBold, false, tok.fg_bright, kt_gpu::TextAlign.Center, w);

            // Sync toggle pills
            let sync_y = gy0 + 214.0;
            let sync_lbls: (const u8[:])[4] = [
                kt_i18n::tr(app.locale, kt_i18n::MsgId.SyncCrosshair),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.SyncSymbol),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.SyncInterval),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.SyncRange),
            ];
            let sync_vals: bool[4] = [app.sync_crosshair, app.sync_symbol, app.sync_timeframe, app.sync_range];
            var sx = x + 10.0;
            for k in 0..4 {
                let sw: f32 = 50.0;
                let sh = ws_push_hit(app, sx, sync_y, sw, 22.0, HitAction.ToggleSyncFlag, k, 0, 2);
                kt_gpu::canvas_rounded_rect(c, sx, sync_y, sw, 22.0, 4.0, if sync_vals[k] { kt_theme::with_alpha(tok.accent, 0.26) } else if sh { tok.hover } else { tok.surface_sunken }, if sync_vals[k] { tok.accent } else { tok.border_strong }, 1.0);
                kt_gpu::canvas_text_vcenter(c, sx, sync_y, 22.0, sync_lbls[k], 9.5, kt_gpu::FontWeight.Medium, false, if sync_vals[k] { active_row_fg(tok) } else { tok.fg_muted }, kt_gpu::TextAlign.Center, sw);
                sx += sw + 3.0;
            }
        },
        DrawingFlyout => {
            // Build grouped flyout rows: uppercase sub-group headers (e.g. TEXT, ARROWS, MARKS) + tool rows
            var rows: FlyoutRow[>..] = [];
            var last_sub: u8[..24] = "";
            for i in 0..app.draw_catalog.len {
                let go: i32 = match app.draw_catalog[i].group {
                    Lines => 0, FibGann => 1, Patterns => 2, Shapes => 3, Annotations => 4, MeasurePos => 5,
                };
                if go != app.flyout_group { continue; }
                let sg = app.draw_catalog[i].section[..];
                if rows.len == 0 || sg != last_sub[..] {
                    rows.push(FlyoutRow { is_header: true, cat_idx: i });
                    last_sub.clear();
                    last_sub.append(sg);
                }
                rows.push(FlyoutRow { is_header: false, cat_idx: i });
            }

            let x = kt_theme::DRAWING_TOOLBAR_W + 6.0;
            let w: f32 = 272.0;
            let base_show = min(rows.len, 12);
            let max_scroll = max(0, rows.len - base_show);
            app.flyout_scroll = clamp(app.flyout_scroll, 0, max_scroll);
            var show_n = min(rows.len - app.flyout_scroll, base_show);
            // Never leave an orphaned section header dangling at the bottom edge of the popover
            if show_n > 1 && rows[app.flyout_scroll + show_n - 1].is_header {
                show_n -= 1;
            }

            // Compute exact visible height based on header vs tool rows
            var content_h: f32 = 16.0;
            for k in 0..show_n {
                content_h += if rows[app.flyout_scroll + k].is_header { 26.0 } else { 38.0 };
            }
            let h = content_h;
            let y = clamp(app.flyout_y - 16.0, kt_theme::TOPBAR_H + 6.0, max(kt_theme::TOPBAR_H + 6.0, win_h - kt_theme::BOTTOMBAR_H - h - 8.0));
            paint_popover_box(c, tok, x, y, w, h, 10.0);

            var hdr_buf: u8[>..] = [];
            var ry = y + 8.0;
            let row_w = if max_scroll > 0 { w - 24.0 } else { w - 14.0 };
            let hdr_col = kt_theme::with_alpha(tok.fg, 0.72);
            for k in 0..show_n {
                let entry = rows[app.flyout_scroll + k];
                let sp = app.draw_catalog[entry.cat_idx];
                if entry.is_header {
                    if k > 0 {
                        kt_gpu::canvas_fill_rect(c, x + 12.0, ry + 1.0, row_w - 10.0, 1.0, tok.border_soft);
                    }
                    append_upper(hdr_buf, sp.section[..]);
                    kt_gpu::canvas_text_vcenter(c, x + 14.0, ry + 3.0, 21.0, hdr_buf[..], 11.2, kt_gpu::FontWeight.SemiBold, false, hdr_col);
                    ry += 26.0;
                } else {
                    let ci = entry.cat_idx;
                    let armed = (drawings.armed_tool[..] == sp.id[..]);
                    let starred = (ci >= 0 && ci < 96) && app.fav_drawings[ci];
                    let hov = ws_push_hit(app, x + 7.0, ry, row_w - 28.0, 36.0, HitAction.ArmDrawingTool, ci, 0, 2);
                    let star_hov = ws_push_hit(app, x + 7.0 + row_w - 28.0, ry + 4.0, 26.0, 28.0, HitAction.ToggleDrawingFav, ci, 0, 2);
                    let any_hov = hov || star_hov;
                    if armed {
                        paint_active_row_bg(c, tok, x + 7.0, ry, row_w, 36.0, 7.0);
                    } else if any_hov {
                        kt_gpu::canvas_rounded_rect(c, x + 7.0, ry, row_w, 36.0, 7.0, tok.hover_strong);
                    }
                    // Framed 26x26 rounded-square vector icon badge (matching reference screenshot!)
                    let bf, bb, ic = menu_badge_colors(tok, armed, any_hov);
                    draw_menu_icon_badge(c, x + 14.0, ry + 5.0, 26.0, drawing_tool_icon(sp.id[..]), 14.0, ic, bf, bb);
                    kt_gpu::canvas_text_vcenter(c, x + 49.0, ry, 36.0, sp.label[..], 13.0, kt_gpu::FontWeight.Medium, false, if armed { active_row_fg(tok) } else { tok.fg_bright });

                    // Right-side favorite star (gold filled when starred, crisp outline on hover) + optional shortcut pill
                    let star_cx = x + 7.0 + row_w - 15.0;
                    if starred {
                        draw_icon(c, IconId.Star, star_cx, ry + 18.0, 13.0, kt_theme::hex(0xF5B041));
                    } else if any_hov {
                        draw_icon(c, IconId.StarOutline, star_cx, ry + 18.0, 13.0, if star_hov { tok.fg_bright } else { tok.fg_muted });
                    }
                    if sp.shortcut.len > 0 {
                        let sc_x = if starred || any_hov { star_cx - 14.0 } else { x + 7.0 + row_w - 10.0 };
                        kt_gpu::canvas_text_vcenter(c, sc_x, ry, 36.0, sp.shortcut[..], 10.5, kt_gpu::FontWeight.Medium, true, tok.fg_muted, kt_gpu::TextAlign.Right, 0.0);
                    }
                    ry += 38.0;
                }
            }
            if max_scroll > 0 {
                let track_h = h - 20.0;
                let thumb_h = clamp(track_h * ((show_n as f32) / (rows.len)), 28.0, track_h);
                let frac = (app.flyout_scroll as f32) / (max_scroll);
                let thumb_y = y + 10.0 + frac * (track_h - thumb_h);
                kt_gpu::canvas_rounded_rect(c, x + w - 9.0, y + 10.0, 4.0, track_h, 2.0, kt_theme::with_alpha(tok.border_soft, 0.45));
                kt_gpu::canvas_rounded_rect(c, x + w - 9.0, thumb_y, 4.0, thumb_h, 2.0, tok.fg_faint);
            }
        },
        TimezoneMenu => {
            let w: f32 = 176.0;
            let h: f32 = 208.0;
            let x = win_w - 336.0;
            let y = win_h - kt_theme::BOTTOMBAR_H - h - 5.0;
            paint_popover_box(c, tok, x, y, w, h, 10.0);
            var ry = y + 8.0;
            for i in 0..6 {
                let act = (app.tz_idx == (i as i32));
                let hov = ws_push_hit(app, x + 6.0, ry, w - 12.0, 30.0, HitAction.SelectTimezone, i, 0, 2);
                if act { paint_active_row_bg(c, tok, x + 6.0, ry, w - 12.0, 30.0, 7.0); }
                else if hov { kt_gpu::canvas_rounded_rect(c, x + 6.0, ry, w - 12.0, 30.0, 7.0, tok.hover_strong); }
                let bf, bb, ic = menu_badge_colors(tok, act, hov);
                draw_menu_icon_badge(c, x + 12.0, ry + 4.0, 22.0, IconId.Clock, 12.5, ic, bf, bb);
                kt_gpu::canvas_text_vcenter(c, x + 42.0, ry, 30.0, tz_label_at(i), 12.0, kt_gpu::FontWeight.Medium, false, if act { active_row_fg(tok) } else { tok.fg_bright });
                if act { draw_icon(c, IconId.Check, x + w - 18.0, ry + 15.0, 11.5, active_row_fg(tok)); }
                ry += 32.0;
            }
        },
        SessionMenu => {
            let w: f32 = 204.0;
            let h: f32 = 114.0;
            let x = win_w - 252.0;
            let y = win_h - kt_theme::BOTTOMBAR_H - h - 5.0;
            paint_popover_box(c, tok, x, y, w, h, 10.0);
            let slbls: (const u8[:])[3] = [
                kt_i18n::tr(app.locale, kt_i18n::MsgId.SessionRegular),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.SessionExtended),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.SessionAll),
            ];
            let sicons: IconId[3] = [IconId.Sun, IconId.Moon, IconId.Globe];
            let cur_s: i64 = match app.session { Regular => 0, Extended => 1, All => 2 };
            var ry = y + 8.0;
            for i in 0..3 {
                let act = (cur_s == i);
                let hov = ws_push_hit(app, x + 6.0, ry, w - 12.0, 30.0, HitAction.SelectSession, i, 0, 2);
                if act { paint_active_row_bg(c, tok, x + 6.0, ry, w - 12.0, 30.0, 7.0); }
                else if hov { kt_gpu::canvas_rounded_rect(c, x + 6.0, ry, w - 12.0, 30.0, 7.0, tok.hover_strong); }
                let bf, bb, ic = menu_badge_colors(tok, act, hov);
                draw_menu_icon_badge(c, x + 12.0, ry + 4.0, 22.0, sicons[i], 12.5, ic, bf, bb);
                kt_gpu::canvas_text_vcenter(c, x + 42.0, ry, 30.0, slbls[i], 12.0, kt_gpu::FontWeight.Medium, false, if act { active_row_fg(tok) } else { tok.fg_bright });
                if act { draw_icon(c, IconId.Check, x + w - 18.0, ry + 15.0, 11.5, active_row_fg(tok)); }
                ry += 32.0;
            }
        },
        ContextMenu => {
            let w: f32 = 256.0;
            let h: f32 = 266.0;
            let x = clamp(app.ctx_menu_x, 12.0, max(12.0, win_w - w - 12.0));
            let y = clamp(app.ctx_menu_y, 44.0, max(44.0, win_h - h - 44.0));
            paint_popover_box(c, tok, x, y, w, h, 10.0);
            let items: (const u8[:])[7] = [
                kt_i18n::tr(app.locale, kt_i18n::MsgId.CtxResetView),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.CtxAddAlert),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.CtxToggleLog),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.CtxToggleVpvr),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.CtxToggleHeatmap),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.CtxRemoveDrawings),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.CtxChartSettings),
            ];
            let cicons: IconId[7] = [
                IconId.ResetView, IconId.Bell, IconId.LogScale, IconId.VpvrBars,
                IconId.Heatmap, IconId.Trash, IconId.Gear,
            ];
            var ry = y + 8.0;
            for i in 0..7 {
                if i == 5 {
                    kt_gpu::canvas_fill_rect(c, x + 12.0, ry + 3.0, w - 24.0, 1.0, tok.border_soft);
                    ry += 8.0;
                }
                let hov = ws_push_hit(app, x + 6.0, ry, w - 12.0, 32.0, HitAction.ContextAction, i, 0, 2);
                if hov { kt_gpu::canvas_rounded_rect(c, x + 6.0, ry, w - 12.0, 32.0, 7.0, tok.hover_strong); }
                let bf, bb, ic = menu_badge_colors(tok, false, hov);
                let final_ic = if i == 5 && hov { tok.danger } else { ic };
                draw_menu_icon_badge(c, x + 12.0, ry + 4.0, 24.0, cicons[i], 13.0, final_ic, bf, bb);
                kt_gpu::canvas_text_vcenter(c, x + 44.0, ry, 32.0, items[i], 12.5, kt_gpu::FontWeight.Medium, false, if i == 5 && hov { tok.danger } else { tok.fg_bright });
                ry += 34.0;
            }
        },
        SymbolPicker => {
            kt_gpu::canvas_fill_rect(c, 0.0, 0.0, win_w, win_h, tok.backdrop);
            let _ = ws_push_hit(app, 0.0, 0.0, win_w, win_h, HitAction.CloseOverlay, 0, 0, 1);
            let mw: f32 = 540.0;
            let mh: f32 = 490.0;
            let mx = (win_w - mw) * 0.5;
            let my = (win_h - mh) * 0.5;
            paint_popover_box(c, tok, mx, my, mw, mh, 10.0);

            kt_gpu::canvas_text_vcenter(c, mx + 18.0, my + 8.0, 32.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.SymbolSearchTitle), 15.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_bright);
            let ch = ws_push_hit(app, mx + mw - 40.0, my + 10.0, 28.0, 28.0, HitAction.CloseOverlay, 0, 0, 2);
            if ch { kt_gpu::canvas_rounded_rect(c, mx + mw - 40.0, my + 10.0, 28.0, 28.0, 4.0, tok.hover); }
            draw_icon(c, IconId.CloseX, mx + mw - 26.0, my + 24.0, 13.0, tok.fg_muted);

            // Search box with live typing caret
            kt_gpu::canvas_rounded_rect(c, mx + 16.0, my + 48.0, mw - 32.0, 34.0, 6.0, tok.surface_sunken, tok.accent, 1.0);
            draw_icon(c, IconId.Search, mx + 32.0, my + 65.0, 14.0, tok.fg_muted);
            let ph = if app.search_query.len > 0 { app.search_query[..] } else { kt_i18n::tr(app.locale, kt_i18n::MsgId.SymbolSearchHint) };
            kt_gpu::canvas_text_vcenter(c, mx + 48.0, my + 48.0, 34.0, ph, 12.5, kt_gpu::FontWeight.Regular, false, if app.search_query.len > 0 { tok.fg_bright } else { tok.fg_faint });
            if app.search_query.len > 0 {
                let caret_x = mx + 49.0 + app.search_query.len * 7.2;
                kt_gpu::canvas_fill_rect(c, caret_x, my + 56.0, 1.5, 18.0, tok.accent_bright);
            }

            kt_gpu::canvas_fill_rect(c, mx, my + 92.0, mw, 1.0, tok.border_soft);
            var ry = my + 98.0;
            var vbuf: u8[>..] = [];
            for i in 0..app.watchlist.len {
                let s = app.watchlist[i];
                if app.search_query.len > 0 && !contains_icase(s.ticker[..], app.search_query[..]) && !contains_icase(s.description[..], app.search_query[..]) {
                    continue;
                }
                let hov = ws_push_hit(app, mx + 10.0, ry, mw - 20.0, 36.0, HitAction.PickSymbolRow, i, 0, 2);
                if hov { kt_gpu::canvas_rounded_rect(c, mx + 10.0, ry, mw - 20.0, 36.0, 5.0, tok.hover_strong); }
                draw_symbol_avatar(c, mx + 28.0, ry + 18.0, 9.5, s.ticker[..]);
                kt_gpu::canvas_text_vcenter(c, mx + 46.0, ry, 36.0, s.ticker[..], 12.5, kt_gpu::FontWeight.SemiBold, false, tok.fg_bright);
                kt_gpu::canvas_text_vcenter(c, mx + 152.0, ry, 36.0, s.description[..], 12.0, kt_gpu::FontWeight.Regular, false, tok.fg_muted);
                vbuf.clear();
                kt_format::format_price(vbuf, s.last_price, s.decimals, true);
                kt_gpu::canvas_text_vcenter(c, mx + mw - 102.0, ry, 36.0, vbuf[..], 12.0, kt_gpu::FontWeight.Medium, false, tok.fg_bright, kt_gpu::TextAlign.Right, 0.0);
                kt_gpu::canvas_text_vcenter(c, mx + mw - 18.0, ry, 36.0, s.exchange[..], 10.5, kt_gpu::FontWeight.SemiBold, false, tok.fg_muted, kt_gpu::TextAlign.Right, 0.0);
                ry += 38.0;
                if ry > my + mh - 36.0 { break; }
            }
        },
        IndicatorPicker => {
            kt_gpu::canvas_fill_rect(c, 0.0, 0.0, win_w, win_h, tok.backdrop);
            let _ = ws_push_hit(app, 0.0, 0.0, win_w, win_h, HitAction.CloseOverlay, 0, 0, 1);
            let mw: f32 = 680.0;
            let mh: f32 = 520.0;
            let mx = (win_w - mw) * 0.5;
            let my = (win_h - mh) * 0.5;
            paint_popover_box(c, tok, mx, my, mw, mh, 10.0);

            kt_gpu::canvas_text_vcenter(c, mx + 18.0, my + 8.0, 32.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.IndicatorPickerTitle), 14.5, kt_gpu::FontWeight.SemiBold, false, tok.fg_bright);
            let ch = ws_push_hit(app, mx + mw - 40.0, my + 10.0, 28.0, 28.0, HitAction.CloseOverlay, 0, 0, 2);
            if ch { kt_gpu::canvas_rounded_rect(c, mx + mw - 40.0, my + 10.0, 28.0, 28.0, 4.0, tok.hover); }
            draw_icon(c, IconId.CloseX, mx + mw - 26.0, my + 24.0, 13.0, tok.fg_muted);
            kt_gpu::canvas_fill_rect(c, mx, my + 48.0, mw, 1.0, tok.border_soft);

            // Left Category Rail (170px with crisp vector icons)
            let rail_w: f32 = 170.0;
            kt_gpu::canvas_fill_rect(c, mx + rail_w, my + 48.0, 1.0, mh - 48.0, tok.border_soft);
            let cat_keys: (const u8[:])[10] = [
                "All", "Built-ins", "Averages", "Bands", "Oscillators",
                "Trend", "Volatility", "Volume", "Overlays", "Pine Script",
            ];
            let cat_lbls: (const u8[:])[10] = [
                kt_i18n::tr(app.locale, kt_i18n::MsgId.CatAll),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.CatBuiltins),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.CatAverages),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.CatBands),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.CatOscillators),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.CatTrend),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.CatVolatility),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.CatVolume),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.CatOverlays),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.CatPineScript),
            ];
            var cy = my + 58.0;
            for i in 0..10 {
                let act = (app.ind_cat_idx == (i as i32));
                let hov = ws_push_hit(app, mx + 8.0, cy, rail_w - 16.0, 32.0, HitAction.PickIndicatorCat, i, 0, 2);
                if act { paint_active_row_bg(c, tok, mx + 8.0, cy, rail_w - 16.0, 32.0, 6.0); }
                else if hov { kt_gpu::canvas_rounded_rect(c, mx + 8.0, cy, rail_w - 16.0, 32.0, 6.0, tok.hover); }
                let ic_col = if act { active_row_fg(tok) } else if hov { tok.fg_bright } else { tok.fg_muted };
                draw_icon(c, indicator_cat_icon(cat_keys[i]), mx + 22.0, cy + 16.0, 13.5, ic_col);
                kt_gpu::canvas_text_vcenter(c, mx + 36.0, cy, 32.0, cat_lbls[i], 12.0, kt_gpu::FontWeight.Medium, false, if act { active_row_fg(tok) } else { tok.fg_bright });
                cy += 35.0;
            }

            // Right List or Pine Script Editor
            let lx = mx + rail_w + 14.0;
            let lw = mw - rail_w - 28.0;
            if app.ind_cat_idx == 9 {
                kt_gpu::canvas_text_vcenter(c, lx, my + 58.0, 22.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.PineEditorTitle), 12.5, kt_gpu::FontWeight.SemiBold, false, tok.fg_bright);
                kt_gpu::canvas_rounded_rect(c, lx, my + 88.0, lw, 280.0, 6.0, tok.surface_sunken, tok.border_strong, 1.0);
                // Render lines of script_editor_buf
                var sline_y = my + 100.0;
                var pos: i64 = 0;
                while pos < app.script_editor_buf.len {
                    let st = pos;
                    while pos < app.script_editor_buf.len && app.script_editor_buf[pos] != '\n' { pos += 1; }
                    kt_gpu::canvas_text_vcenter(c, lx + 12.0, sline_y, 20.0, app.script_editor_buf[st..pos], 11.5, kt_gpu::FontWeight.Regular, true, tok.fg_bright);
                    if pos < app.script_editor_buf.len { pos += 1; }
                    sline_y += 22.0;
                }
                if app.script_err_msg.len > 0 {
                    kt_gpu::canvas_text_vcenter(c, lx, my + 378.0, 22.0, app.script_err_msg[..], 11.5, kt_gpu::FontWeight.Medium, false, tok.danger);
                } else if app.last_backtest.is_strategy {
                    // Strategy Backtest Metrics Summary Strip
                    let bt = app.last_backtest;
                    kt_gpu::canvas_rounded_rect(c, lx, my + 374.0, lw, 30.0, 6.0, tok.surface_sunken, tok.border_soft, 1.0);
                    var bbuf: u8[>..] = [];
                    bbuf.append("Trades: "); format(bbuf, bt.total_trades);
                    bbuf.append("  |  Win: "); kt_format::format_fixed(bbuf, bt.win_rate_pct, 1, false, false); bbuf.push('%');
                    bbuf.append("  |  PnL: "); kt_format::format_fixed(bbuf, bt.net_pnl_pct, 2, false, true); bbuf.push('%');
                    bbuf.append("  |  MaxDD: "); kt_format::format_fixed(bbuf, bt.max_drawdown_pct, 2, false, false); bbuf.push('%');
                    kt_gpu::canvas_text_vcenter(c, lx + 10.0, my + 374.0, 30.0, bbuf[..], 11.0, kt_gpu::FontWeight.SemiBold, true, if bt.net_pnl_pct >= 0.0 { tok.up } else { tok.down });
                }
                let run_h = ws_push_hit(app, lx, my + 412.0, 184.0, 34.0, HitAction.RunCustomScript, 0, 0, 2);
                kt_gpu::canvas_rounded_rect(c, lx, my + 412.0, 184.0, 34.0, 6.0, if run_h { tok.accent_bright } else { tok.accent });
                kt_gpu::canvas_text_vcenter(c, lx, my + 412.0, 34.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.PineRunAdd), 12.5, kt_gpu::FontWeight.SemiBold, false, tok.fg_on_fill, kt_gpu::TextAlign.Center, 184.0);
            } else {
                // Search Input Bar inside IndicatorPicker (uses cached app.ind_catalog + scrollable list!)
                let sb_y = my + 56.0;
                kt_gpu::canvas_rounded_rect(c, lx, sb_y, lw, 30.0, 5.0, tok.surface_sunken, tok.border_strong, 1.0);
                draw_icon(c, IconId.Search, lx + 15.0, sb_y + 15.0, 13.0, tok.fg_muted);
                let ind_ph = if app.search_query.len > 0 { app.search_query[..] } else { kt_i18n::tr(app.locale, kt_i18n::MsgId.IndSearchHint) };
                kt_gpu::canvas_text_vcenter(c, lx + 30.0, sb_y, 30.0, ind_ph, 11.5, kt_gpu::FontWeight.Regular, false, if app.search_query.len > 0 { tok.fg_bright } else { tok.fg_faint });
                if app.search_query.len > 0 {
                    let caret_x = lx + 31.0 + app.search_query.len * 6.5;
                    kt_gpu::canvas_fill_rect(c, caret_x, sb_y + 7.0, 1.5, 16.0, tok.accent_bright);
                }

                let sel_cat = cat_keys[app.ind_cat_idx];
                var ry = sb_y + 38.0;
                let list_top = ry;
                let list_bot = my + mh - 14.0;
                let max_vis: i64 = max(1, floor((list_bot - list_top) / 36.0) as i64);

                var matched: i64[>..] = [];
                for i in 0..app.ind_catalog.len {
                    let sp = app.ind_catalog[i];
                    if app.ind_cat_idx > 0 && sp.category[..] != sel_cat { continue; }
                    if app.search_query.len > 0 && !contains_icase(sp.name[..], app.search_query[..]) && !contains_icase(sp.id[..], app.search_query[..]) { continue; }
                    matched.push(i);
                }
                let max_sc = max(0, matched.len - max_vis);
                app.ind_scroll = clamp(app.ind_scroll, 0, max_sc);
                let show_n = min(max_vis, matched.len - app.ind_scroll);
                for k in 0..show_n {
                    let ci = matched[app.ind_scroll + k];
                    let sp = app.ind_catalog[ci];
                    let hov = ws_push_hit(app, lx, ry, lw - 12.0, 34.0, HitAction.PickIndicatorRow, ci, 0, 2);
                    if hov { kt_gpu::canvas_rounded_rect(c, lx, ry, lw - 12.0, 34.0, 7.0, tok.hover_strong); }
                    let bf, bb, _ = menu_badge_colors(tok, false, hov);
                    draw_menu_icon_badge(c, lx + 6.0, ry + 5.0, 24.0, indicator_row_icon(sp.id[..], sp.category[..]), 13.0, sp.color0, bf, bb);
                    kt_gpu::canvas_text_vcenter(c, lx + 38.0, ry, 34.0, sp.name[..], 12.5, kt_gpu::FontWeight.Medium, false, tok.fg_bright);
                    let badge = kt_i18n::tr(app.locale, if sp.overlay { kt_i18n::MsgId.BadgeOverlay } else { kt_i18n::MsgId.BadgePane });
                    let bw = max(46.0, kt_i18n::visual_text_width(badge, 10.0) + 14.0);
                    kt_gpu::canvas_rounded_rect(c, lx + lw - 18.0 - bw, ry + 8.0, bw, 18.0, 4.0, tok.surface_sunken, tok.border_soft, 1.0);
                    kt_gpu::canvas_text_vcenter(c, lx + lw - 18.0 - bw, ry + 8.0, 18.0, badge, 10.0, kt_gpu::FontWeight.Medium, false, tok.fg_muted, kt_gpu::TextAlign.Center, bw);
                    ry += 36.0;
                }
                // Scrollbar thumb tracking actual scroll offset
                if max_sc > 0 && show_n > 0 {
                    let track_h = list_bot - list_top;
                    let thumb_h = clamp(track_h * ((show_n as f32) / (matched.len)), 28.0, track_h);
                    let frac = (app.ind_scroll as f32) / (max_sc);
                    let thumb_y = list_top + frac * (track_h - thumb_h);
                    kt_gpu::canvas_rounded_rect(c, lx + lw - 4.0, list_top, 3.5, track_h, 2.0, kt_theme::with_alpha(tok.border_soft, 0.6));
                    kt_gpu::canvas_rounded_rect(c, lx + lw - 4.0, thumb_y, 3.5, thumb_h, 2.0, tok.fg_faint);
                }
            }
        },
        SettingsDialog => {
            kt_gpu::canvas_fill_rect(c, 0.0, 0.0, win_w, win_h, tok.backdrop);
            let _ = ws_push_hit(app, 0.0, 0.0, win_w, win_h, HitAction.CloseOverlay, 0, 0, 1);
            let mw: f32 = 590.0;
            let mh: f32 = 412.0;
            let mx = (win_w - mw) * 0.5;
            let my = (win_h - mh) * 0.5;
            paint_popover_box(c, tok, mx, my, mw, mh, 10.0);

            kt_gpu::canvas_text_vcenter(c, mx + 18.0, my + 8.0, 32.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.SettingsTitle), 14.5, kt_gpu::FontWeight.SemiBold, false, tok.fg_bright);
            let ch = ws_push_hit(app, mx + mw - 40.0, my + 10.0, 28.0, 28.0, HitAction.CloseOverlay, 0, 0, 2);
            if ch { kt_gpu::canvas_rounded_rect(c, mx + mw - 40.0, my + 10.0, 28.0, 28.0, 4.0, tok.hover); }
            draw_icon(c, IconId.CloseX, mx + mw - 26.0, my + 24.0, 13.0, tok.fg_muted);
            kt_gpu::canvas_fill_rect(c, mx, my + 48.0, mw, 1.0, tok.border_soft);

            let footer_h: f32 = 52.0;
            let body_h = mh - 48.0 - footer_h;
            let rail_w: f32 = 168.0;
            kt_gpu::canvas_fill_rect(c, mx + rail_w, my + 48.0, 1.0, body_h, tok.border_soft);
            let tabs: (const u8[:])[6] = [
                kt_i18n::tr(app.locale, kt_i18n::MsgId.TabSymbol),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.TabStatusLine),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.TabScales),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.TabCanvas),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.TabTrading),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.TabTheme),
            ];
            let tab_icons: IconId[6] = [
                IconId.Candles, IconId.DataWindow, IconId.MeasureRuler,
                IconId.LayoutGrid, IconId.PositionTool, IconId.Palette,
            ];
            let cur_tab: i64 = match app.settings_tab {
                Symbol => 0, StatusLine => 1, Scales => 2, Canvas => 3, Trading => 4, Theme => 5,
            };
            var ty = my + 58.0;
            for i in 0..6 {
                let act = (cur_tab == i);
                let hov = ws_push_hit(app, mx + 8.0, ty, rail_w - 16.0, 34.0, HitAction.SettingsSelectTab, i, 0, 2);
                if act { paint_active_row_bg(c, tok, mx + 8.0, ty, rail_w - 16.0, 34.0, 6.0); }
                else if hov { kt_gpu::canvas_rounded_rect(c, mx + 8.0, ty, rail_w - 16.0, 34.0, 6.0, tok.hover); }
                let ic_col = if act { active_row_fg(tok) } else if hov { tok.fg_bright } else { tok.fg_muted };
                draw_icon(c, tab_icons[i], mx + 22.0, ty + 17.0, 13.5, ic_col);
                kt_gpu::canvas_text_vcenter(c, mx + 36.0, ty, 34.0, tabs[i], 12.0, kt_gpu::FontWeight.Medium, false, if act { active_row_fg(tok) } else { tok.fg_bright });
                ty += 38.0;
            }

            let cell = app.cells[app.active_cell];
            let is_hollow = match cell.price_style { HollowCandles => true, _ => false };
            let is_ha = match cell.price_style { HeikinAshi => true, _ => false };
            let is_log = match cell.panes.panes[0].scale.mode { Log => true, _ => false };
            let is_pct = match cell.panes.panes[0].scale.mode { Percent => true, _ => false };

            let rx = mx + rail_w + 18.0;
            let rw = mw - rail_w - 36.0;
            var oy = my + 58.0;

            var lbls: (const u8[:])[6] = ["", "", "", "", "", ""];
            var vals: bool[6] = [false; 6];
            var ids: i64[6] = [0; 6];
            var opt_n: i64 = 0;

            if cur_tab == 0 {
                // Symbol tab: Candle color swatches + candle options
                kt_gpu::canvas_text_vcenter(c, rx + 8.0, oy, 26.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.CandleColorsHdr), 11.5, kt_gpu::FontWeight.SemiBold, false, tok.fg_muted);
                let bull_c = kt_theme::col_bullish();
                let bear_c = kt_theme::col_bearish();
                kt_gpu::canvas_rounded_rect(c, rx + rw - 156.0, oy + 4.0, 68.0, 20.0, 4.0, kt_theme::with_alpha(bull_c, 0.20), bull_c, 1.0);
                kt_gpu::canvas_text_vcenter(c, rx + rw - 156.0, oy + 4.0, 20.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.Bullish), 10.5, kt_gpu::FontWeight.Medium, false, bull_c, kt_gpu::TextAlign.Center, 68.0);
                kt_gpu::canvas_rounded_rect(c, rx + rw - 78.0, oy + 4.0, 68.0, 20.0, 4.0, kt_theme::with_alpha(bear_c, 0.20), bear_c, 1.0);
                kt_gpu::canvas_text_vcenter(c, rx + rw - 78.0, oy + 4.0, 20.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.Bearish), 10.5, kt_gpu::FontWeight.Medium, false, bear_c, kt_gpu::TextAlign.Center, 68.0);
                oy += 36.0;
                lbls[0] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptHollowUp);   vals[0] = is_hollow;             ids[0] = 10;
                lbls[1] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptHeikinAshi); vals[1] = is_ha;                 ids[1] = 11;
                lbls[2] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptCandleGlow); vals[2] = cell.show_glow;        ids[2] = 12;
                lbls[3] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptPriceLine);  vals[3] = cell.show_price_line;  ids[3] = 3;
                lbls[4] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptSessionBg);  vals[4] = cell.show_session_bg;  ids[4] = 7;
                lbls[5] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptVolumeBars); vals[5] = cell.show_volume;      ids[5] = 5;
                opt_n = 6;
            } else if cur_tab == 1 {
                lbls[0] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptLegendRows); vals[0] = !cell.legend_collapsed; ids[0] = 13;
                lbls[1] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptCountdown);  vals[1] = cell.show_countdown;    ids[1] = 4;
                lbls[2] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptWatermark);  vals[2] = cell.show_watermark;    ids[2] = 2;
                lbls[3] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptVolumeBars); vals[3] = cell.show_volume;       ids[3] = 5;
                opt_n = 4;
            } else if cur_tab == 2 {
                lbls[0] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptPriceLine);    vals[0] = cell.show_price_line;   ids[0] = 3;
                lbls[1] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptCountdown);    vals[1] = cell.show_countdown;    ids[1] = 4;
                lbls[2] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptLogScale);     vals[2] = is_log;                 ids[2] = 14;
                lbls[3] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptPercentScale); vals[3] = is_pct;                 ids[3] = 15;
                lbls[4] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptAutoScale);    vals[4] = !cell.panes.panes[0].scale.manual; ids[4] = 16;
                opt_n = 5;
            } else if cur_tab == 3 {
                lbls[0] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptGridV);      vals[0] = cell.show_grid_v;       ids[0] = 0;
                lbls[1] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptGridH);      vals[1] = cell.show_grid_h;       ids[1] = 1;
                lbls[2] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptWatermark);  vals[2] = cell.show_watermark;    ids[2] = 2;
                lbls[3] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptSessionBg);  vals[3] = cell.show_session_bg;   ids[3] = 7;
                lbls[4] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptDarkCanvas); vals[4] = tok.dark;               ids[4] = 17;
                opt_n = 5;
            } else if cur_tab == 4 {
                lbls[0] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptVolumeHisto); vals[0] = cell.show_volume;       ids[0] = 5;
                lbls[1] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptVpvrProfile); vals[1] = cell.show_vpvr;         ids[1] = 6;
                lbls[2] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptPriceLine);   vals[2] = cell.show_price_line;   ids[2] = 3;
                lbls[3] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptCountdown);   vals[3] = cell.show_countdown;    ids[3] = 4;
                opt_n = 4;
            } else {
                lbls[0] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptDarkTheme); vals[0] = tok.dark;               ids[0] = 17;
                lbls[1] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptGridV);     vals[1] = cell.show_grid_v;       ids[1] = 0;
                lbls[2] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptGridH);     vals[2] = cell.show_grid_h;       ids[2] = 1;
                lbls[3] = kt_i18n::tr(app.locale, kt_i18n::MsgId.OptWatermark); vals[3] = cell.show_watermark;    ids[3] = 2;
                opt_n = 4;
            }

            for i in 0..opt_n {
                let hov = ws_push_hit(app, rx, oy, rw, 34.0, HitAction.SettingsToggleOpt, ids[i], 0, 2);
                if hov { kt_gpu::canvas_rounded_rect(c, rx, oy, rw, 34.0, 5.0, tok.hover); }
                kt_gpu::canvas_text_vcenter(c, rx + 8.0, oy, 34.0, lbls[i], 12.5, kt_gpu::FontWeight.Regular, false, tok.fg_bright);
                let swx = rx + rw - 44.0;
                let swy = oy + 8.0;
                kt_gpu::canvas_rounded_rect(c, swx, swy, 34.0, 18.0, 9.0, if vals[i] { tok.accent } else { tok.border_strong });
                kt_gpu::canvas_circle(c, if vals[i] { swx + 25.0 } else { swx + 9.0 }, swy + 9.0, 6.5, tok.fg_on_fill, 16);
                oy += 38.0;
            }

            // Interactive 8-Language Grid inside Settings -> Theme tab
            if cur_tab == 5 {
                oy += 6.0;
                kt_gpu::canvas_text_vcenter(c, rx + 8.0, oy, 22.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.LanguageLabel), 11.5, kt_gpu::FontWeight.SemiBold, false, tok.fg_muted);
                oy += 26.0;
                let cur_li = kt_i18n::locale_to_index(app.locale);
                let cell_w = (rw - 18.0) / 4.0;
                for li in 0..kt_i18n::LOCALE_COUNT {
                    let col = li % 4;
                    let row = li / 4;
                    let lx_p = rx + col * (cell_w + 6.0);
                    let ly_p = oy + row * 32.0;
                    let is_cur = (li == cur_li);
                    let lhov = ws_push_hit(app, lx_p, ly_p, cell_w, 26.0, HitAction.SelectLocale, li, 0, 2);
                    kt_gpu::canvas_rounded_rect(c, lx_p, ly_p, cell_w, 26.0, 4.0, if is_cur { kt_theme::with_alpha(tok.accent, 0.24) } else if lhov { tok.hover_strong } else { tok.surface_sunken }, if is_cur { tok.accent } else { tok.border_strong }, 1.0);
                    let loc = kt_i18n::locale_from_index(li);
                    kt_gpu::canvas_text_vcenter(c, lx_p, ly_p, 26.0, kt_i18n::locale_native_name(loc), 11.0, kt_gpu::FontWeight.Medium, false, if is_cur { active_row_fg(tok) } else { tok.fg_bright }, kt_gpu::TextAlign.Center, cell_w);
                }
            }

            // Dialog Footer (Reset Defaults + Done)
            let fy = my + mh - footer_h;
            kt_gpu::canvas_fill_rect(c, mx, fy, mw, 1.0, tok.border_strong);
            let rst_h = ws_push_hit(app, mx + 16.0, fy + 10.0, 140.0, 32.0, HitAction.SettingsToggleOpt, 99, 0, 2);
            kt_gpu::canvas_rounded_rect(c, mx + 16.0, fy + 10.0, 140.0, 32.0, 5.0, if rst_h { tok.hover_strong } else { tok.surface }, tok.border_strong, 1.0);
            kt_gpu::canvas_text_vcenter(c, mx + 16.0, fy + 10.0, 32.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.ResetDefaults), 12.0, kt_gpu::FontWeight.Medium, false, tok.fg_bright, kt_gpu::TextAlign.Center, 140.0);

            let ok_h = ws_push_hit(app, mx + mw - 102.0, fy + 10.0, 86.0, 32.0, HitAction.CloseOverlay, 0, 0, 2);
            kt_gpu::canvas_rounded_rect(c, mx + mw - 102.0, fy + 10.0, 86.0, 32.0, 5.0, if ok_h { tok.accent_bright } else { tok.accent });
            kt_gpu::canvas_text_vcenter(c, mx + mw - 102.0, fy + 10.0, 32.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.DoneBtn), 12.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_on_fill, kt_gpu::TextAlign.Center, 86.0);
        },
        ShortcutsModal => {
            kt_gpu::canvas_fill_rect(c, 0.0, 0.0, win_w, win_h, tok.backdrop);
            let _ = ws_push_hit(app, 0.0, 0.0, win_w, win_h, HitAction.CloseOverlay, 0, 0, 1);
            let mw: f32 = 468.0;
            let mh: f32 = 392.0;
            let mx = (win_w - mw) * 0.5;
            let my = (win_h - mh) * 0.5;
            paint_popover_box(c, tok, mx, my, mw, mh, 10.0);
            draw_icon(c, IconId.Keyboard, mx + 26.0, my + 24.0, 15.0, tok.fg_bright);
            kt_gpu::canvas_text_vcenter(c, mx + 40.0, my + 8.0, 32.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.ShortcutsTitle), 14.5, kt_gpu::FontWeight.SemiBold, false, tok.fg_bright);
            let ch = ws_push_hit(app, mx + mw - 40.0, my + 10.0, 28.0, 28.0, HitAction.CloseOverlay, 0, 0, 2);
            if ch { kt_gpu::canvas_rounded_rect(c, mx + mw - 40.0, my + 10.0, 28.0, 28.0, 4.0, tok.hover); }
            draw_icon(c, IconId.CloseX, mx + mw - 26.0, my + 24.0, 13.0, tok.fg_muted);
            kt_gpu::canvas_fill_rect(c, mx, my + 48.0, mw, 1.0, tok.border_soft);
            let keys: (const u8[:])[9] = ["/", "Alt+T", "Alt+H", "Alt+F", "Ctrl/Cmd+Z", "Ctrl/Cmd+Y", "L", "R", "Esc"];
            let descs: (const u8[:])[9] = [
                kt_i18n::tr(app.locale, kt_i18n::MsgId.ScOpenSearch),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.ScTrendLine),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.ScHLine),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.ScFib),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.ScUndo),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.ScRedo),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.ScLogScale),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.ScReplay),
                kt_i18n::tr(app.locale, kt_i18n::MsgId.ScClose),
            ];
            let sicons: IconId[9] = [
                IconId.Search, IconId.TrendLine, IconId.HLine, IconId.FibRetrace,
                IconId.Undo, IconId.Redo, IconId.LogScale, IconId.Replay, IconId.CloseX,
            ];
            var ry = my + 58.0;
            for i in 0..9 {
                let bf, bb, ic = menu_badge_colors(tok, false, false);
                draw_menu_icon_badge(c, mx + 16.0, ry + 3.0, 24.0, sicons[i], 12.5, ic, bf, bb);
                kt_gpu::canvas_text_vcenter(c, mx + 48.0, ry, 30.0, descs[i], 12.0, kt_gpu::FontWeight.Regular, false, tok.fg_bright);
                kt_gpu::canvas_rounded_rect(c, mx + mw - 108.0, ry + 4.0, 90.0, 22.0, 5.0, tok.surface_sunken, tok.border_strong, 1.0);
                kt_gpu::canvas_text_vcenter(c, mx + mw - 108.0, ry + 4.0, 22.0, keys[i], 10.5, kt_gpu::FontWeight.Medium, true, tok.fg_bright, kt_gpu::TextAlign.Center, 90.0);
                ry += 35.0;
            }
        },
        LanguageMenu => {
            let w: f32 = 216.0;
            let h: f32 = 16.0 + kt_i18n::LOCALE_COUNT * 34.0;
            let x = max(12.0, win_w - w - 34.0);
            let y = kt_theme::TOPBAR_H + 5.0;
            paint_popover_box(c, tok, x, y, w, h, 10.0);
            let cur_li = kt_i18n::locale_to_index(app.locale);
            let monos: (const u8[:])[8] = ["EN", "简", "繁", "日", "한", "ES", "FR", "DE"];
            var ry = y + 8.0;
            for i in 0..kt_i18n::LOCALE_COUNT {
                let loc = kt_i18n::locale_from_index(i);
                let is_cur = (i == cur_li);
                let hov = ws_push_hit(app, x + 6.0, ry, w - 12.0, 32.0, HitAction.SelectLocale, i, 0, 2);
                if is_cur { paint_active_row_bg(c, tok, x + 6.0, ry, w - 12.0, 32.0, 7.0); }
                else if hov { kt_gpu::canvas_rounded_rect(c, x + 6.0, ry, w - 12.0, 32.0, 7.0, tok.hover_strong); }
                let bf, bb, ic = menu_badge_colors(tok, is_cur, hov);
                let is_cjk = (i >= 1 && i <= 4);
                let mono_sz: f32 = if is_cjk { 11.5 } else { 10.0 };
                let mono_col = if is_cur { ic } else if is_cjk { tok.fg_bright } else { ic };
                kt_gpu::canvas_rounded_rect(c, x + 12.0, ry + 4.0, 24.0, 24.0, 6.0, bf, bb, 1.0);
                kt_gpu::canvas_text_vcenter(c, x + 12.0, ry + 4.0, 24.0, monos[i], mono_sz, kt_gpu::FontWeight.SemiBold, false, mono_col, kt_gpu::TextAlign.Center, 24.0);
                kt_gpu::canvas_text_vcenter(c, x + 44.0, ry, 32.0, kt_i18n::locale_native_name(loc), 12.5, kt_gpu::FontWeight.Medium, false, if is_cur { active_row_fg(tok) } else { tok.fg_bright });
                if is_cur {
                    draw_icon(c, IconId.Check, x + w - 20.0, ry + 16.0, 12.0, active_row_fg(tok));
                } else {
                    kt_gpu::canvas_text_vcenter(c, x + w - 14.0, ry, 32.0, kt_i18n::locale_code(loc), 10.0, kt_gpu::FontWeight.Regular, false, tok.fg_muted, kt_gpu::TextAlign.Right, 0.0);
                }
                ry += 34.0;
            }
        },
        IndicatorSettings => {
            kt_gpu::canvas_fill_rect(c, 0.0, 0.0, win_w, win_h, tok.backdrop);
            let _ = ws_push_hit(app, 0.0, 0.0, win_w, win_h, HitAction.CloseOverlay, 0, 0, 1);
            let mw: f32 = 432.0;
            let mh: f32 = 342.0;
            let mx = (win_w - mw) * 0.5;
            let my = (win_h - mh) * 0.5;
            paint_popover_box(c, tok, mx, my, mw, mh, 10.0);

            let slot = app.edit_ind_slot;
            let valid = (slot >= 0 && slot < app.cell_inds.len);
            draw_icon(c, IconId.Gear, mx + 24.0, my + 24.0, 14.5, tok.fg_bright);
            let hdr_t = if valid { app.cell_inds[slot].inst.title[..] } else { "Indicator Settings" };
            kt_gpu::canvas_text_vcenter(c, mx + 38.0, my + 8.0, 32.0, hdr_t, 14.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_bright);
            let ch = ws_push_hit(app, mx + mw - 40.0, my + 10.0, 28.0, 28.0, HitAction.CloseOverlay, 0, 0, 2);
            if ch { kt_gpu::canvas_rounded_rect(c, mx + mw - 40.0, my + 10.0, 28.0, 28.0, 4.0, tok.hover); }
            draw_icon(c, IconId.CloseX, mx + mw - 26.0, my + 24.0, 13.0, tok.fg_muted);
            kt_gpu::canvas_fill_rect(c, mx, my + 48.0, mw, 1.0, tok.border_soft);

            if valid {
                let inst = app.cell_inds[slot].inst;
                var ry = my + 60.0;
                kt_gpu::canvas_text_vcenter(c, mx + 20.0, ry, 18.0, "INPUTS", 10.5, kt_gpu::FontWeight.SemiBold, false, kt_theme::with_alpha(tok.fg, 0.72));
                ry += 24.0;
                let plbls: (const u8[:])[3] = ["Length / Period 1", "Period 2 / Multiplier", "Signal / Offset"];
                let pvals: f64[3] = [inst.param0, inst.param1, inst.param2];
                var vbuf: u8[>..] = [];
                for pi in 0..3 {
                    kt_gpu::canvas_text_vcenter(c, mx + 20.0, ry, 32.0, plbls[pi], 12.5, kt_gpu::FontWeight.Medium, false, tok.fg_bright);
                    let bx = mx + mw - 142.0;
                    let mh_btn = ws_push_hit(app, bx, ry + 3.0, 28.0, 26.0, HitAction.IndParamStep, pi, -1, 2);
                    kt_gpu::canvas_rounded_rect(c, bx, ry + 3.0, 28.0, 26.0, 5.0, if mh_btn { tok.hover_strong } else { tok.surface_sunken }, tok.border_strong, 1.0);
                    kt_gpu::canvas_text_vcenter(c, bx, ry + 3.0, 26.0, "-", 14.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_bright, kt_gpu::TextAlign.Center, 28.0);

                    kt_gpu::canvas_rounded_rect(c, bx + 32.0, ry + 3.0, 58.0, 26.0, 5.0, tok.surface_sunken, tok.border_soft, 1.0);
                    vbuf.clear();
                    kt_format::format_fixed(vbuf, pvals[pi], if abs(pvals[pi] - floor(pvals[pi])) > 0.01 { 1 } else { 0 }, false, false);
                    kt_gpu::canvas_text_vcenter(c, bx + 32.0, ry + 3.0, 26.0, vbuf[..], 12.0, kt_gpu::FontWeight.Medium, true, tok.fg_bright, kt_gpu::TextAlign.Center, 58.0);

                    let ph_btn = ws_push_hit(app, bx + 94.0, ry + 3.0, 28.0, 26.0, HitAction.IndParamStep, pi, 1, 2);
                    kt_gpu::canvas_rounded_rect(c, bx + 94.0, ry + 3.0, 28.0, 26.0, 5.0, if ph_btn { tok.hover_strong } else { tok.surface_sunken }, tok.border_strong, 1.0);
                    kt_gpu::canvas_text_vcenter(c, bx + 94.0, ry + 3.0, 26.0, "+", 14.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_bright, kt_gpu::TextAlign.Center, 28.0);
                    ry += 38.0;
                }

                kt_gpu::canvas_fill_rect(c, mx + 20.0, ry + 4.0, mw - 40.0, 1.0, tok.border_soft);
                ry += 14.0;
                kt_gpu::canvas_text_vcenter(c, mx + 20.0, ry, 18.0, "STYLE COLOR", 10.5, kt_gpu::FontWeight.SemiBold, false, kt_theme::with_alpha(tok.fg, 0.72));
                ry += 24.0;
                var sx = mx + 20.0;
                for ci in 0..8 {
                    let swc = kt_theme::categorical_at(ci);
                    let sh = ws_push_hit(app, sx, ry, 30.0, 28.0, HitAction.IndColorPick, ci, 0, 2);
                    let is_c = abs(inst.color0.r - swc.r) < 0.05 && abs(inst.color0.g - swc.g) < 0.05 && abs(inst.color0.b - swc.b) < 0.05;
                    kt_gpu::canvas_rounded_rect(c, sx, ry, 30.0, 28.0, 6.0, if is_c { kt_theme::with_alpha(tok.accent, 0.22) } else if sh { tok.hover } else { tok.surface_sunken }, if is_c { tok.accent } else { tok.border_soft }, 1.0);
                    kt_gpu::canvas_circle(c, sx + 15.0, ry + 14.0, 7.0, swc, 16);
                    sx += 36.0;
                }
            }

            let fy = my + mh - 50.0;
            kt_gpu::canvas_fill_rect(c, mx, fy, mw, 1.0, tok.border_soft);
            let ok_h = ws_push_hit(app, mx + mw - 102.0, fy + 9.0, 86.0, 32.0, HitAction.CloseOverlay, 0, 0, 2);
            kt_gpu::canvas_rounded_rect(c, mx + mw - 102.0, fy + 9.0, 86.0, 32.0, 6.0, if ok_h { tok.accent_bright } else { tok.accent });
            kt_gpu::canvas_text_vcenter(c, mx + mw - 102.0, fy + 9.0, 32.0, kt_i18n::tr(app.locale, kt_i18n::MsgId.DoneBtn), 12.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_on_fill, kt_gpu::TextAlign.Center, 86.0);
        },
        DrawingTextEdit => {
            kt_gpu::canvas_fill_rect(c, 0.0, 0.0, win_w, win_h, tok.backdrop);
            let _ = ws_push_hit(app, 0.0, 0.0, win_w, win_h, HitAction.CloseOverlay, 0, 0, 1);
            let mw: f32 = 420.0;
            let mh: f32 = 172.0;
            let mx = (win_w - mw) * 0.5;
            let my = (win_h - mh) * 0.5;
            paint_popover_box(c, tok, mx, my, mw, mh, 10.0);

            draw_icon(c, IconId.TextTool, mx + 24.0, my + 24.0, 14.0, tok.fg_bright);
            kt_gpu::canvas_text_vcenter(c, mx + 38.0, my + 8.0, 32.0, "Edit Drawing Label", 14.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_bright);
            let ch = ws_push_hit(app, mx + mw - 40.0, my + 10.0, 28.0, 28.0, HitAction.CloseOverlay, 0, 0, 2);
            if ch { kt_gpu::canvas_rounded_rect(c, mx + mw - 40.0, my + 10.0, 28.0, 28.0, 4.0, tok.hover); }
            draw_icon(c, IconId.CloseX, mx + mw - 26.0, my + 24.0, 13.0, tok.fg_muted);
            kt_gpu::canvas_fill_rect(c, mx, my + 48.0, mw, 1.0, tok.border_soft);

            kt_gpu::canvas_rounded_rect(c, mx + 18.0, my + 62.0, mw - 36.0, 36.0, 6.0, tok.surface_sunken, tok.accent, 1.0);
            let txt = if app.draw_text_buf.len > 0 { app.draw_text_buf[..] } else { "Type annotation label..." };
            kt_gpu::canvas_text_vcenter(c, mx + 30.0, my + 62.0, 36.0, txt, 12.0, kt_gpu::FontWeight.Regular, true, if app.draw_text_buf.len > 0 { tok.fg_bright } else { tok.fg_faint });
            let caret_x = mx + 31.0 + app.draw_text_buf.len * 5.9;
            kt_gpu::canvas_fill_rect(c, min(caret_x, mx + mw - 26.0), my + 70.0, 1.5, 20.0, tok.accent_bright);

            let fy = my + mh - 50.0;
            kt_gpu::canvas_fill_rect(c, mx, fy, mw, 1.0, tok.border_soft);
            let cancel_h = ws_push_hit(app, mx + mw - 196.0, fy + 9.0, 84.0, 32.0, HitAction.CloseOverlay, 0, 0, 2);
            kt_gpu::canvas_rounded_rect(c, mx + mw - 196.0, fy + 9.0, 84.0, 32.0, 6.0, if cancel_h { tok.hover_strong } else { tok.surface }, tok.border_strong, 1.0);
            kt_gpu::canvas_text_vcenter(c, mx + mw - 196.0, fy + 9.0, 32.0, "Cancel", 12.0, kt_gpu::FontWeight.Medium, false, tok.fg_bright, kt_gpu::TextAlign.Center, 84.0);
            let save_h = ws_push_hit(app, mx + mw - 102.0, fy + 9.0, 86.0, 32.0, HitAction.DrawingTextCommit, 0, 0, 2);
            kt_gpu::canvas_rounded_rect(c, mx + mw - 102.0, fy + 9.0, 86.0, 32.0, 6.0, if save_h { tok.accent_bright } else { tok.accent });
            kt_gpu::canvas_text_vcenter(c, mx + mw - 102.0, fy + 9.0, 32.0, "Apply", 12.0, kt_gpu::FontWeight.SemiBold, false, tok.fg_on_fill, kt_gpu::TextAlign.Center, 86.0);
        },
    }

    // Hover tooltip pill for shell chrome buttons (mirrors Vela tooltip.ts; hidden when any modal/popover is open)
    let no_overlay = match app.overlay { None => true, _ => false };
    if no_overlay && app.drag_mode == 0 && app.hovered_hit >= 0 && app.hovered_hit < app.hits.len {
        let hb = app.hits[app.hovered_hit];
        let tip: const u8[:] = match hb.action {
            OpenSymbolPicker => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipSymbolSearch),
            OpenPriceStyleMenu => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipChartStyle),
            OpenIndicatorPicker => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipIndicators),
            ToggleCompare => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipCompare),
            ToggleReplay => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipReplay),
            UndoDrawing => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipUndo),
            RedoDrawing => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipRedo),
            ToggleHeatmap => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipHeatmap),
            OpenLayoutPicker => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipLayout),
            TakeScreenshot => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipScreenshot),
            OpenSettings => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipSettings),
            ToggleTheme => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipTheme),
            OpenLanguageMenu => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipLanguage),
            ToggleMagnet => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipMagnet),
            ToggleStayDraw => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipStayDraw),
            ToggleLockAll => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipLockAll),
            ToggleHideAll => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipHideAll),
            ClearDrawings => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipClearDrawings),
            OpenShortcuts => kt_i18n::tr(app.locale, kt_i18n::MsgId.TipShortcuts),
            ToggleSidePanel => if hb.arg0 == 1 { kt_i18n::tr(app.locale, kt_i18n::MsgId.PanelObjectTree) } else if hb.arg0 == 2 { kt_i18n::tr(app.locale, kt_i18n::MsgId.PanelDataWindow) } else if hb.arg0 == 3 { kt_i18n::tr(app.locale, kt_i18n::MsgId.PanelWatchlist) } else { kt_i18n::tr(app.locale, kt_i18n::MsgId.PanelAlerts) },
            _ => "",
        };
        if tip.len > 0 {
            let tw: f32 = kt_i18n::visual_text_width(tip, 11.0) + 18.0;
            let th: f32 = 24.0;
            var tx = clamp(hb.x + (hb.w - tw) * 0.5, 8.0, win_w - tw - 8.0);
            var ty = hb.y + hb.h + 6.0;
            if ty + th > win_h - 8.0 { ty = hb.y - th - 6.0; }
            if hb.x < kt_theme::DRAWING_TOOLBAR_W + 2.0 {
                tx = kt_theme::DRAWING_TOOLBAR_W + 6.0;
                ty = clamp(hb.y + (hb.h - th) * 0.5, kt_theme::TOPBAR_H + 4.0, win_h - kt_theme::BOTTOMBAR_H - th - 4.0);
            } else if hb.x >= win_w - kt_theme::SIDEBAR_W - 2.0 {
                tx = win_w - kt_theme::SIDEBAR_W - tw - 6.0;
                ty = clamp(hb.y + (hb.h - th) * 0.5, kt_theme::TOPBAR_H + 4.0, win_h - kt_theme::BOTTOMBAR_H - th - 4.0);
            }
            kt_gpu::canvas_rounded_rect(c, tx, ty, tw, th, 4.0, tok.surface_overlay, tok.border_strong, 1.0);
            kt_gpu::canvas_text_vcenter(c, tx, ty, th, tip, 11.0, kt_gpu::FontWeight.Medium, false, tok.fg_bright, kt_gpu::TextAlign.Center, tw);
        }
    }

    // Toast notification pill (top-right below topbar)
    if app.toast_ttl > 0.0 && app.toast_text.len > 0 {
        let tw = max(140.0, kt_i18n::visual_text_width(app.toast_text[..], 12.0) + 28.0);
        let tx = win_w - kt_theme::SIDEBAR_W - tw - 14.0;
        let ty = kt_theme::TOPBAR_H + 12.0;
        paint_popover_box(c, tok, tx, ty, tw, 32.0, 6.0);
        kt_gpu::canvas_text_vcenter(c, tx + 14.0, ty, 32.0, app.toast_text[..], 12.0, kt_gpu::FontWeight.Medium, false, tok.fg_bright);
    }
}
