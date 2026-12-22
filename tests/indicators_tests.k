// KTrade Phase 4 Unit Tests — Complete 78-Indicator Catalog & Pure-K Pine Scripting Engine

import ktrade from "..";
import std;
import math;

fn test_all_78_catalog_indicators() {
    var cat: kt_ind::IndicatorSpec[>..] = [];
    kt_ind::indicator_catalog(cat);
    assert(cat.len >= 75);

    var bars: kt_model::OHLCV[>..] = [];
    kt_data::generate_fixture_bars("BTCUSDT", "1h", 260, bars);

    var arena = kt_model::IndicatorArena { .. };
    var evaluated: i64 = 0;
    for sp in cat {
        if sp.id[..] == "volume" || sp.id[..] == "vpvr" { continue; }
        var inst = kt_model::IndicatorInstance {
            uid: evaluated + 1,
            overlay: sp.overlay,
            pane_id: if sp.overlay { 0 } else { 1 },
            visible: true,
            param0: sp.p0,
            param1: sp.p1,
            param2: sp.p2,
            color0: sp.color0,
            color1: sp.color1,
            color2: sp.color2,
            ..
        };
        inst.spec_id.clear(); inst.spec_id.append(sp.id[..]);
        inst.title.clear(); inst.title.append(sp.name[..]);
        inst.short_title.clear(); inst.short_title.append(sp.short_name[..]);

        kt_ind::evaluate_indicator_instance(inst, bars[..], arena);
        assert(inst.series_len >= 1);
        // Verify at least the tail bar produced valid finite output
        let s0 = arena.series[inst.series_start];
        assert(s0.point_len == bars.len);
        if sp.id[..] != "fractals" {
            let tail = arena.points[s0.point_start + bars.len - 1];
            assert(tail.valid);
            if sp.id[..] == "rsi" {
                assert(tail.value >= 0.0 && tail.value <= 100.0);
            }
        }
        evaluated += 1;
    }
    assert(evaluated >= 74);
    write_stdout(str("catalog verified: ", cat.len, " specs (", evaluated, " computed series)\n"));
}

fn test_bollinger_and_ichimoku_invariants() {
    var bars: kt_model::OHLCV[>..] = [];
    kt_data::generate_fixture_bars("ETHUSDT", "1h", 200, bars);
    var arena = kt_model::IndicatorArena { .. };

    let sp_bb, ok_bb = kt_ind::find_indicator_spec("bb");
    assert(ok_bb);
    var bb = kt_model::IndicatorInstance {
        uid: 1, overlay: true, param0: sp_bb.p0, param1: sp_bb.p1,
        color0: sp_bb.color0, color1: sp_bb.color1, color2: sp_bb.color2, ..
    };
    bb.spec_id.append("bb");
    kt_ind::evaluate_indicator_instance(bb, bars[..], arena);
    assert(bb.series_len == 3 && bb.fill_len == 1);
    let mid = arena.points[arena.series[bb.series_start + 0].point_start + 199].value;
    let hi  = arena.points[arena.series[bb.series_start + 1].point_start + 199].value;
    let lo  = arena.points[arena.series[bb.series_start + 2].point_start + 199].value;
    assert(hi > mid && mid > lo);

    let sp_ich, ok_ich = kt_ind::find_indicator_spec("ichimoku");
    assert(ok_ich);
    var ich = kt_model::IndicatorInstance {
        uid: 2, overlay: true, param0: sp_ich.p0, param1: sp_ich.p1, param2: sp_ich.p2,
        color0: sp_ich.color0, color1: sp_ich.color1, color2: sp_ich.color2, ..
    };
    ich.spec_id.append("ichimoku");
    kt_ind::evaluate_indicator_instance(ich, bars[..], arena);
    assert(ich.series_len == 4 && ich.fill_len == 1);
}

fn test_pine_scripting_engine() {
    var bars: kt_model::OHLCV[>..] = [];
    kt_data::generate_fixture_bars("BTCUSDT", "1h", 150, bars);
    var arena = kt_model::IndicatorArena { .. };
    var inst = kt_model::IndicatorInstance { uid: 99, overlay: true, .. };

    let script = """
//@version=6
indicator("Custom EMA Ribbon", overlay=true)
plot(ta.ema(close, 20), title="EMA 20", color=color.orange, linewidth=2)
plot((ta.ema(close, 10) + ta.sma(close, 30)) / 2, title="Mid", color=#38c0fd, linewidth=1.5)
""";
    let diag = kt_script::run_pine_script(script, bars[..], inst, arena);
    assert(diag.ok);
    assert(inst.series_len == 2);
    assert(inst.title[..] == "Custom EMA Ribbon");
    assert(arena.points[arena.series[inst.series_start].point_start + 149].valid);

    // Structured syntax error must fail cleanly & roll back arena outputs
    let before_ser = arena.series.len;
    let bad = "plot(ta.unknown_fn(close, 10))";
    let err_diag = kt_script::run_pine_script(bad, bars[..], inst, arena);
    assert(!err_diag.ok);
    assert(err_diag.line_num == 1);
    assert(arena.series.len == before_ser);
    let before_pts = arena.points.len;
    let exprs = ["ta.sma(close, 1.25)", "ta.atr(1.5)", "ta.wma(close, 999999999999999999999)", "ta.ema(close, 0)", "ta.ema(close, -5)"];
    for i in 0..exprs.len {
        let expr = exprs[i];
        let broken = str("plot(close)\nplot(", expr, ")");
        let rejected = kt_script::run_pine_script(broken, bars[..], inst, arena);
        assert(!rejected.ok && rejected.line_num == 2);
        assert(arena.series.len == before_ser && arena.points.len == before_pts);
    }
}

fn main() {
    test_all_78_catalog_indicators();
    test_bollinger_and_ichimoku_invariants();
    test_pine_scripting_engine();
    write_stdout("indicators_tests passed (3/3)\n");
}
