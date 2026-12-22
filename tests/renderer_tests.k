// KTrade Phase 2 Unit Tests — CoordinateSystem, Zoom Anchor, PaneLayout & VPVR

import ktrade from "..";
import std;
import math;

fn test_coord_roundtrips_and_zoom_anchor() {
    var vp = kt_render::default_viewport();
    kt_render::fit_bars(vp, 500, 1200.0, 120, 8.0);
    let cursor_x: f32 = 740.0;
    let before = kt_render::x_to_logical(vp, 500, 0.0, 1200.0, cursor_x);
    kt_render::zoom_at_x(vp, 500, 0.0, 1200.0, cursor_x, 1.35, true);
    let after = kt_render::x_to_logical(vp, 500, 0.0, 1200.0, cursor_x);
    assert(abs(after - before) < 0.001);

    // Linear & Log price roundtrips
    var sc = kt_render::PriceScale { min_v: 60000.0, max_v: 90000.0, mode: kt_model::ScaleMode.Normal, .. };
    let y1 = kt_render::price_to_y(75000.0, sc, 40.0, 400.0);
    let p1 = kt_render::y_to_price(y1, sc, 40.0, 400.0);
    assert(abs(p1 - 75000.0) < 0.01);

    sc.mode = kt_model::ScaleMode.Log;
    let y2 = kt_render::price_to_y(72000.0, sc, 40.0, 400.0);
    let p2 = kt_render::y_to_price(y2, sc, 40.0, 400.0);
    assert(abs(p2 - 72000.0) < 0.05);
}

fn test_pane_layout_and_vpvr_conservation() {
    var pl = kt_render::pane_layout_init();
    let _ = kt_render::pane_layout_ensure_pane(pl, 1, "RSI(14)");
    let _ = kt_render::pane_layout_ensure_pane(pl, 2, "MACD");
    kt_render::pane_layout_compute(pl, 44.0, 38.0, 1352.0, 824.0);
    assert(pl.pane_count == 3);
    assert(pl.panes[0].bounds.h > pl.panes[1].bounds.h);
    let sep = kt_render::hit_test_pane_separator(pl, 200.0, pl.panes[1].bounds.y - 1.5);
    assert(sep == 1);

    // VPVR volume conservation invariant
    var bars: kt_model::OHLCV[>..] = [];
    kt_data::generate_fixture_bars("BTCUSDT", "1h", 200, bars);
    var prof = kt_ind::VpvrProfile { .. };
    kt_ind::build_vpvr_profile(bars[..], 50, 199, 24, 0.70, prof);
    assert(prof.valid);
    assert(prof.rows.len == 24);
    var sum_bars: f64 = 0.0;
    for i in 50..200 { sum_bars += bars[i].volume; }
    var sum_prof: f64 = 0.0;
    for r in prof.rows { sum_prof += r.up + r.down; }
    assert(abs(sum_prof - sum_bars) / sum_bars < 0.001);
}

fn test_fractional_coordinates() {
    var bars: kt_model::OHLCV[>..] = [];
    bars.push(kt_model::OHLCV { time: 10000, .. });
    bars.push(kt_model::OHLCV { time: 11001, .. });
    assert(kt_render::logical_to_time(bars[..], 1001, -0.25) == 9750);
    assert(kt_render::logical_to_time(bars[..], 1001, 0.5) == 10500);
    assert(kt_render::logical_to_time(bars[..], 1001, 1.25) == 11251);
    assert(kt_render::sampling_stride(0.05) == 20);
    assert(kt_render::sampling_stride(0.3) == 3);
    assert(kt_render::sampling_stride(0.75) == 1);
}

fn main() {
    test_fractional_coordinates();
    test_coord_roundtrips_and_zoom_anchor();
    test_pane_layout_and_vpvr_conservation();
    write_stdout("renderer_tests passed (3/3)\n");
}
