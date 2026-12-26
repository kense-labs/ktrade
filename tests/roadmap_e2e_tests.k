// KTrade E2E Suite — Phases 1..4 (Atomic Persistence, WS/Scrollback, Indicator/Drawing Editors, Pine Strategy Backtest)

import ktrade from "..";
import std;
import os;
import math;
import net.ws;

fn test_atomic_persistence_roundtrip() {
    var app = kt_ui::WorkspaceApp { .. };
    var arena = kt_model::IndicatorArena { .. };
    var drawings = kt_draw::DrawingStore { .. };
    kt_ui::ws_init(app, arena, false);

    // Mutate theme, locale, layout, symbol, style, favorites, alerts & drawings
    app.theme_mode = kt_theme::ThemeMode.Light;
    app.tokens = kt_theme::tokens_for_mode(kt_theme::ThemeMode.Light);
    app.locale = kt_i18n::Locale.Ja;
    kt_ui::ws_set_layout(app, arena, 2, 2, 1440.0, 900.0);
    kt_ui::ws_load_cell_data(app, arena, 0, "ETHUSDT", "4h", 260);
    app.cells[0].price_style = kt_model::PriceStyle.HollowCandles;
    app.cells[0].show_vpvr = true;
    app.fav_drawings[5] = true;
    app.fav_drawings[67] = true;
    app.alerts[0].active = false;
    app.alerts[0].triggered = true;
    let alerts_before = app.alerts.len;
    kt_ui::ws_add_quick_alert(app);
    assert(app.alerts.len == alerts_before + 1);

    var d = kt_draw::Drawing { anchor_count: 2, color: kt_theme::col_bullish(), visible: true, .. };
    kt_model::copy_str32(d.kind_id, "callout");
    kt_model::copy_str64(d.text, "Key Resistance \"A\" \\ line\n交易");
    d.anchors[0] = kt_draw::DrawingAnchor { time_ms: 1700000000000, price: 3200.5 };
    d.anchors[1] = kt_draw::DrawingAnchor { time_ms: 1700086400000, price: 3450.25 };
    let _ = kt_draw::store_add(drawings, d);

    var directory: u8[>..] = [];
    assert(create_temp_dir("ktrade-workspace-", directory));
    defer { let _ = remove_dir_all(directory[..]); }
    let tmp_path = str(directory[..], "/workspace.json");
    app.persist_path.clear(); app.persist_path.append(tmp_path);
    app.persist_enabled = true;
    assert(kt_ui::ws_save_workspace(app, drawings));
    assert(!app.persist_dirty);

    // Reload into fresh workspace + drawing store
    var app2 = kt_ui::WorkspaceApp { .. };
    var arena2 = kt_model::IndicatorArena { .. };
    var drawings2 = kt_draw::DrawingStore { .. };
    kt_ui::ws_init(app2, arena2, false);
    app2.persist_path.clear(); app2.persist_path.append(tmp_path);
    app2.persist_enabled = true;
    assert(kt_ui::ws_load_workspace(app2, arena2, drawings2));

    assert(!app2.tokens.dark);
    let is_ja = match app2.locale { Ja => true, _ => false };
    assert(is_ja);
    assert(app2.grid_rows == 2 && app2.grid_cols == 2);
    assert(app2.cells[0].symbol.ticker[..] == "ETHUSDT");
    assert(app2.cells[0].timeframe[..] == "4h");
    let is_hc = match app2.cells[0].price_style { HollowCandles => true, _ => false };
    assert(is_hc);
    assert(app2.cells[0].show_vpvr);
    assert(app2.fav_drawings[5] && app2.fav_drawings[67] && !app2.fav_drawings[6]);
    assert(app2.alerts.len == alerts_before + 1);
    assert(app2.alerts[0].symbol[..] == "BTCUSDT" && app2.alerts[1].symbol[..] == "ETHUSDT");
    assert(!app2.alerts[0].active && app2.alerts[0].triggered);
    assert(app2.alerts[0].note[..] == app.alerts[0].note[..]);
    for i in 0..20 { kt_ui::ws_add_quick_alert(app2); }
    assert(app2.alerts.len == 16 && app2.next_alert_id == 18);
    assert(drawings2.items.len == 1);
    assert(drawings2.items[0].kind_id[..] == "callout");

    // Corrupted JSON safety check: must fail closed and leave state untouched
    let bad_path = str(directory[..], "/corrupt.json");
    assert(write_file(bad_path, "{\"version\":1,\"dark\":tru"));
    var bad_st = kt_store::PersistedState { .. };
    var bad_dr = kt_draw::DrawingStore { .. };
    assert(!kt_store::load_workspace_file(bad_path, bad_st, bad_dr));
    assert(drawings2.items[0].text[..] == d.text[..]);
    bad_st.grid_rows = 3;
    let _ = kt_draw::store_add(bad_dr, d);
    assert(write_file(bad_path, "{\"version\":1,\"dark\":tru}"));
    assert(!kt_store::load_workspace_file(bad_path, bad_st, bad_dr));
    assert(write_file(bad_path, "{\"version\":1,\"rows\":9999999999999999999999999999}"));
    assert(!kt_store::load_workspace_file(bad_path, bad_st, bad_dr));
    assert(bad_st.grid_rows == 3 && bad_dr.items.len == 1);
    assert(bad_dr.items[0].text[..] == d.text[..] && bad_dr.undo_stack.len == 1);
    // The second drawing fails validation after a valid first row and all settings.
    var good: u8[>..] = [];
    assert(read_file(tmp_path, good));
    let invalid = str(good[0..(good.len - 3)], ",{}]}}");
    assert(!kt_store::deserialize_workspace_json(invalid, bad_st, bad_dr));
    assert(bad_st.grid_rows == 3 && bad_dr.undo_stack.len == 1 && bad_dr.items.len == 1);
    app2.persist_path.clear();
    app2.persist_path.append(bad_path);
    assert(!kt_ui::ws_load_workspace(app2, arena2, drawings2));
    assert(!kt_ui::ws_save_workspace(app2, drawings2));
    var preserved: u8[>..] = [];
    assert(read_file(bad_path, preserved));
    assert(preserved[..] == "{\"version\":1,\"rows\":9999999999999999999999999999}");
    let _ = delete_file(tmp_path);
    let _ = delete_file(bad_path);
}

fn test_feed_input_boundaries() {
    let valid = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: WebSocket\r\nConnection: keep-alive, Upgrade\r\nSec-WebSocket-Accept: proof\r\n\r\n";
    assert(kt_data::ws_valid_upgrade(valid, "proof"));
    assert(!kt_data::ws_valid_upgrade(valid, "pro"));
    assert(!kt_data::ws_valid_upgrade("HTTP/1.1 401 Unauthorized\r\nX-Status: 101 \r\nX-Accept: proof\r\n\r\n", "proof"));
    assert(!kt_data::ws_valid_upgrade("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: bad\r\nSec-WebSocket-Accept: proof\r\n\r\n", "proof"));
    let _, large = kt_data::parse_i64_span("99999999999999999999999");
    let _, exp = kt_data::parse_f64_span("4e99999999999999999999999");
    let _, trailing = kt_data::parse_f64_span("123.45invalid");
    assert(!large && !exp && !trailing);
    var bars: kt_model::OHLCV[>..] = [];
    var err: u8[>..] = [];
    assert(kt_model::timeframe_ms("45m") == 2700000 && kt_model::timeframe_ms("6h") == 21600000);
    assert(kt_model::binance_interval("1s") == "1s" && kt_model::binance_interval("1s", true) == "");
    assert(kt_model::binance_interval("6h") == "6h" && kt_model::binance_interval("22m") == "");
    assert(!kt_data::fetch_binance_bars("BTCUSDT", "22m", 10, bars, err));
    assert(err[..] == "unsupported Binance timeframe");
    assert(!kt_data::fetch_coinbase_bars("BTC-USD", "4h", bars, err));
    assert(err[..] == "unsupported Coinbase timeframe");
    assert(!kt_data::fetch_hyperliquid_bars("BTC", "6h", 10, bars, err));
    assert(err[..] == "unsupported Hyperliquid timeframe");
    assert(!kt_data::fetch_binance_bars("BTCUSDT&limit=1", "1h", 10, bars, err));
    assert(!kt_data::fetch_coinbase_bars("../BTC", "1h", bars, err));
    assert(!kt_data::fetch_hyperliquid_bars("BTC\"-", "1h", 10, bars, err));
    assert(!kt_data::parse_binance_klines("[[1000,5,1,2,3,4]]", bars));
    assert(!kt_data::parse_coinbase_candles("[[9223372036854775807,1,3,2,2,5]]", bars));
    assert(!kt_data::parse_hyperliquid_candles("[{\"t\":1,\"c\":3}]", bars));
}

fn test_ws_frame_and_scrollback_and_replay_isolation() {
    // 1. RFC 6455 WS frame encode/decode + Binance kline payload parser
    let payload = "{\"e\":\"kline\",\"E\":1700000100000,\"s\":\"BTCUSDT\",\"k\":{\"t\":1700000000000,\"T\":1700003599999,\"o\":\"64000.50\",\"h\":\"64500.00\",\"l\":\"63900.25\",\"c\":\"64320.75\",\"v\":\"812.40\",\"x\":true}}";
    var wire: u8[>..] = [];
    let mask: u8[4] = [0x11, 0x22, 0x33, 0x44];
    ws::encode_frame(ws::OP_TEXT, payload, true, true, mask, wire);
    var fr = ws::Frame { .. };
    assert(ws::decode_frame(wire[..], 65536, fr) == 1);
    assert(fr.opcode == ws::OP_TEXT);

    var bar = kt_model::OHLCV { .. };
    var closed = false;
    assert(kt_data::parse_binance_ws_kline(fr.payload[..], bar, closed));
    assert(bar.time == 1700000000000);
    assert(abs(bar.close - 64320.75) < 0.01);
    assert(closed);
    let scoped = "{\"e\":\"kline\",\"s\":\"BTCUSDT\",\"k\":{\"s\":\"BTCUSDT\",\"i\":\"1h\",\"t\":1000,\"o\":\"10\",\"h\":\"11\",\"l\":\"9\",\"c\":\"11\",\"v\":\"1\",\"x\":false}}";
    assert(!kt_data::parse_binance_ws_kline(scoped, bar, closed, "ETHUSDT", "1h"));
    assert(!kt_data::parse_binance_ws_kline(scoped, bar, closed, "BTCUSDT", "1m"));
    assert(!kt_data::parse_binance_ws_kline(scoped[..scoped.len - 1], bar, closed));
    assert(closed && bar.time == 1700000000000);
    assert(kt_data::parse_binance_ws_kline(scoped, bar, closed, "BTCUSDT", "1h"));
    assert(!closed && bar.time == 1000 && bar.close == 11.0);
    assert(kt_data::parse_binance_ws_kline(scoped, bar, closed, "btcusdt", "1h"));
    assert(kt_data::parse_binance_ws_kline(scoped, bar, closed, "BTCUSDT.P", "1h"));

    // 2. Live kline upsert + Replay no-lookahead isolation
    var app = kt_ui::WorkspaceApp { .. };
    var arena = kt_model::IndicatorArena { .. };
    kt_ui::ws_init(app, arena, false);
    let orig_len = app.cells[0].bars_len;
    let last_bar = app.raw_bars[app.cells[0].bars_start + orig_len - 1];

    // Enter replay at bar 100
    kt_replay::replay_enter(app.replay, orig_len, 100);
    kt_ui::ws_recompute_cell_indicators(app, arena, 0);
    assert(app.cells[0].disp_len == 101);

    // Push a newer live WS bar while Replay is active -> raw_bars grows, visible replay stays strictly 101!
    let next_bar = kt_model::OHLCV {
        time: last_bar.time + app.cells[0].interval_ms,
        open: last_bar.close, high: last_bar.close * 1.02, low: last_bar.close * 0.99,
        close: last_bar.close * 1.01, volume: 999.0, ..
    };
    assert(kt_ui::ws_apply_live_kline(app, arena, 0, next_bar));
    assert(app.cells[0].bars_len == orig_len + 1);
    assert(app.cells[0].disp_len == 101); // Zero lookahead leakage!

    // Stale bar strictly older than last_t must be rejected by live kline path
    let stale_bar = kt_model::OHLCV { time: last_bar.time - 1000, open: 1.0, high: 1.0, low: 1.0, close: 1.0, volume: 1.0, .. };
    assert(!kt_ui::ws_apply_live_kline(app, arena, 0, stale_bar));

    // Exit replay & test historical left-edge scrollback prepend
    kt_replay::replay_exit(app.replay);
    let before_n = app.cells[0].bars_len;
    let added = kt_ui::ws_prepend_older_bars(app, arena, 0, 120);
    assert(added == 120);
    assert(app.cells[0].bars_len == before_n + 120);

    // Verify strict monotonic ascending timestamps across all prepended + existing bars
    let st = app.cells[0].bars_start;
    let en = st + app.cells[0].bars_len;
    for i in (st + 1)..en {
        assert(app.raw_bars[i].time > app.raw_bars[i - 1].time);
    }
    // An unavailable/unsupported live symbol must never silently display synthetic bars.
    app.live_mode = true;
    kt_ui::ws_load_cell_data(app, arena, 0, "BAD!SYM", "1h");
    assert(app.cells[0].source_label[..] == "UNAVAILABLE");
    assert(app.cells[0].bars_len == 0 && app.cells[0].disp_len == 0);
    assert(kt_ui::ws_prepend_older_bars(app, arena, 0, 120) == 0);

    // P1: Verify non-time activity bars (Renko/Range/Volume) & real L2 GPU heatmap
    app.live_mode = false;
    kt_ui::ws_load_cell_data(app, arena, 0, "BTCUSDT", "1h");
    app.cells[0].price_style = kt_model::price_style_from_ord(10); // Renko
    kt_ui::ws_recompute_cell_indicators(app, arena, 0);
    assert(app.cells[0].disp_len > 0);
    app.cells[0].price_style = kt_model::price_style_from_ord(11); // RangeBars
    kt_ui::ws_recompute_cell_indicators(app, arena, 0);
    assert(app.cells[0].disp_len > 0);
    app.cells[0].price_style = kt_model::price_style_from_ord(12); // VolumeBars
    kt_ui::ws_recompute_cell_indicators(app, arena, 0);
    assert(app.cells[0].disp_len > 0);
    app.cells[0].price_style = kt_model::PriceStyle.Candles;
    kt_ui::ws_recompute_cell_indicators(app, arena, 0);

    var drawings = kt_draw::DrawingStore { .. };
    var heatmap = kt_heatmap::HeatmapSurface { enabled: true, .. };
    var ob = kt_orderflow::OrderBookL2 { .. };
    let last_p = app.raw_bars[app.cells[0].bars_start + app.cells[0].bars_len - 1].close;
    var ob_b: kt_orderflow::OrderBookLevel[>..] = [kt_orderflow::OrderBookLevel { price: last_p * 0.999, qty: 12.0, orders: 3 }];
    var ob_a: kt_orderflow::OrderBookLevel[>..] = [kt_orderflow::OrderBookLevel { price: last_p * 1.001, qty: 9.0, orders: 2 }];
    assert(kt_orderflow::ob_apply_snapshot(ob, "BTCUSDT", 500, 1700000000000, ob_b[..], ob_a[..]));
    var ring = kt_heatmap::DepthHistoryRing { .. };
    kt_heatmap::depth_ring_record(ring, ob);
    kt_heatmap::rebuild_heatmap_from_l2(heatmap, ring, app.disp_bars[app.cells[0].disp_start..(app.cells[0].disp_start + app.cells[0].disp_len)], 0, app.cells[0].disp_len - 1, last_p * 0.95, last_p * 1.05);
    assert(heatmap.is_live_l2 && heatmap.pixels.len > 0);
    var canvas = kt_gpu::KtCanvas { .. };
    kt_ui::ws_render_frame(app, arena, drawings, heatmap, canvas, 1024.0, 720.0, 1.0);
    assert(canvas.ops.len > 0);
}

fn click_hit(
    app: kt_ui::WorkspaceApp&,
    arena: kt_model::IndicatorArena&,
    drawings: kt_draw::DrawingStore&,
    heatmap: kt_heatmap::HeatmapSurface&,
    canvas: kt_gpu::KtCanvas&,
    act: kt_ui::HitAction,
    match_a0: bool = false,
    a0: i64 = 0,
    match_a1: bool = false,
    a1: i64 = 0,
) -> bool {
    kt_ui::ws_render_frame(app, arena, drawings, heatmap, canvas, 1440.0, 900.0, 1.0);
    for hb in app.hits {
        if hb.action == act && (!match_a0 || hb.arg0 == a0) && (!match_a1 || hb.arg1 == a1) {
            kt_ui::ws_on_mouse_down(app, arena, drawings, heatmap, hb.x + hb.w * 0.5, hb.y + hb.h * 0.5, 1, 1, 1440.0, 900.0);
            kt_ui::ws_on_mouse_up(app);
            return true;
        }
    }
    false
}

fn test_indicator_settings_and_drawing_inline_text_and_custom_tf() {
    var app = kt_ui::WorkspaceApp { .. };
    var arena = kt_model::IndicatorArena { .. };
    var drawings = kt_draw::DrawingStore { .. };
    var heatmap = kt_heatmap::HeatmapSurface { .. };
    var canvas = kt_gpu::KtCanvas { .. };
    kt_ui::ws_init(app, arena, false);

    // 1. Click real rendered LegendEditInd gear hitbox -> adjust param0 + color0 via real modal hitboxes
    assert(app.cell_inds.len > 0);
    let old_p0 = app.cell_inds[0].inst.param0;
    assert(click_hit(app, arena, drawings, heatmap, canvas, kt_ui::HitAction.LegendEditInd, true, 0, true, 0));
    let is_ind_set = match app.overlay { IndicatorSettings => true, _ => false };
    assert(is_ind_set);
    assert(click_hit(app, arena, drawings, heatmap, canvas, kt_ui::HitAction.IndParamStep, true, 0, true, 1));
    assert(abs(app.cell_inds[0].inst.param0 - (old_p0 + 1.0)) < 0.001);
    assert(click_hit(app, arena, drawings, heatmap, canvas, kt_ui::HitAction.IndColorPick, true, 3));
    let exp_c = kt_theme::categorical_at(3);
    assert(abs(app.cell_inds[0].inst.color0.r - exp_c.r) < 0.01);
    assert(click_hit(app, arena, drawings, heatmap, canvas, kt_ui::HitAction.CloseOverlay));

    // 2. Select drawing -> click real floating toolbar DrawingEditText hitbox -> type + Backspace + Enter -> Undo
    var d = kt_draw::Drawing { anchor_count: 1, color: kt_theme::col_info(), visible: true, .. };
    kt_model::copy_str32(d.kind_id, "text");
    kt_model::copy_str64(d.text, "Old");
    d.anchors[0] = kt_draw::DrawingAnchor { time_ms: 1700000000000, price: 65000.0 };
    let did = kt_draw::store_add(drawings, d);
    kt_draw::store_select(drawings, did);

    assert(click_hit(app, arena, drawings, heatmap, canvas, kt_ui::HitAction.DrawingEditText));
    let is_dtxt = match app.overlay { DrawingTextEdit => true, _ => false };
    assert(is_dtxt);
    assert(app.draw_text_buf[..] == "Old");
    kt_ui::ws_on_key_down(app, drawings, "Backspace", false, false, 1440.0, 900.0);
    kt_ui::ws_on_text_input(app, 'K');
    kt_ui::ws_on_key_down(app, drawings, "Enter", false, false, 1440.0, 900.0);
    assert(drawings.items[0].text[..] == "OlK");
    assert(kt_draw::store_undo(drawings));
    assert(drawings.items[0].text[..] == "Old");

    // 3. Open TimeframeMenu -> click real custom timeframe pill ("3m")
    assert(click_hit(app, arena, drawings, heatmap, canvas, kt_ui::HitAction.OpenTimeframeMenu));
    assert(click_hit(app, arena, drawings, heatmap, canvas, kt_ui::HitAction.SelectCustomTf, true, 0));
    assert(app.cells[0].timeframe[..] == "3m");
}

fn test_pine_inputs_and_strategy_backtest() {
    var bars: kt_model::OHLCV[>..] = [];
    kt_data::generate_fixture_bars("BTCUSDT", "1h", 260, bars);

    let strat_src = "strategy(\"Dual EMA Cross\", overlay=true)\nfast_len = input.int(5, \"Fast EMA\")\nslow_len = input.int(15, \"Slow EMA\")\nfast = ta.ema(close, fast_len)\nslow = ta.ema(close, slow_len)\nplot(fast, title=\"Fast\", color=#22c55e, linewidth=2)\nplot(slow, title=\"Slow\", color=#f59e0b, linewidth=2)\nstrategy.entry(\"Long\", strategy.long, when=ta.crossover(fast, slow))\nstrategy.close(\"Long\", when=ta.crossunder(fast, slow))\n";

    var inst = kt_model::IndicatorInstance { uid: 99, overlay: true, visible: true, .. };
    var arena = kt_model::IndicatorArena { .. };
    var rep = kt_script::BacktestReport { .. };
    var ins: kt_script::PineInputSpec[8] = [kt_script::PineInputSpec { .. }; 8];
    var inc: i64 = 0;

    let diag = kt_script::run_pine_script_full(strat_src, bars[..], inst, arena, rep, ins, inc);
    assert(diag.ok);
    assert(inc == 2);
    assert(ins[0].name[..] == "fast_len" && abs(ins[0].value - 5.0) < 0.001);
    assert(ins[1].name[..] == "slow_len" && abs(ins[1].value - 15.0) < 0.001);
    assert(inst.series_len == 2);
    assert(rep.is_strategy);
    assert(rep.total_trades > 0);
    assert(rep.wins + rep.losses == rep.total_trades);
    assert(rep.win_rate_pct >= 0.0 && rep.win_rate_pct <= 100.0);
    assert(rep.max_drawdown_pct >= 0.0 && rep.max_drawdown_pct <= 100.0);
    assert(inst.trade_len >= rep.total_trades * 2);

    // Transactional rollback check on broken strategy line
    let bad_src = "strategy(\"Bad\")\nplot(ta.ema(close, 5))\nstrategy.entry(\"Long\", strategy.long, when=nonexistent_var)\n";
    let saved_s = arena.series.len;
    let saved_t = arena.trades.len;
    let bad_diag = kt_script::run_pine_script_full(bad_src, bars[..], inst, arena, rep, ins, inc);
    assert(!bad_diag.ok);
    assert(bad_diag.line_num == 3);
    assert(arena.series.len == saved_s);
    assert(arena.trades.len == saved_t);
}

fn check_packed_bars(app: const kt_ui::WorkspaceApp&) {
    var raw: i64 = 0;
    var disp: i64 = 0;
    for i in 0..16 {
        let cell = app.cells[i];
        raw += cell.bars_len;
        disp += cell.disp_len;
        if cell.bars_len > 0 { assert(cell.bars_start + cell.bars_len <= app.raw_bars.len); }
        if cell.disp_len > 0 { assert(cell.disp_start + cell.disp_len <= app.disp_bars.len); }
        for j in 0..i {
            let prev = app.cells[j];
            if cell.bars_len > 0 && prev.bars_len > 0 {
                assert(cell.bars_start + cell.bars_len <= prev.bars_start || prev.bars_start + prev.bars_len <= cell.bars_start);
            }
            if cell.disp_len > 0 && prev.disp_len > 0 {
                assert(cell.disp_start + cell.disp_len <= prev.disp_start || prev.disp_start + prev.disp_len <= cell.disp_start);
            }
        }
    }
    assert(raw == app.raw_bars.len && disp == app.disp_bars.len);
}

fn test_compact_replay_and_stream_storage() {
    var app = kt_ui::WorkspaceApp { .. };
    var arena = kt_model::IndicatorArena { .. };
    kt_ui::ws_init(app, arena, false);
    let anchor = app.raw_bars[app.cells[2].bars_start].close;
    let initial = app.raw_bars.len;
    let cut_time = app.raw_bars[app.cells[0].bars_start + 100].time;
    kt_replay::replay_enter(app.replay, app.cells[0].bars_len, 100);
    kt_ui::ws_recompute_cell_indicators(app, arena, 0);
    check_packed_bars(app);
    for i in 0..100 {
        let ci = (i % 2) as i32;
        let cell = app.cells[ci];
        var next = app.raw_bars[cell.bars_start + cell.bars_len - 1];
        next.time += cell.interval_ms;
        assert(kt_ui::ws_apply_live_kline(app, arena, ci, next));
        assert(kt_replay::replay_step_forward(app.replay));
        kt_ui::ws_recompute_cell_indicators(app, arena, 0);
        check_packed_bars(app);
        assert(kt_replay::replay_step_back(app.replay));
        kt_ui::ws_recompute_cell_indicators(app, arena, 0);
        assert(app.raw_bars.len == initial + i + 1);
        assert(app.disp_bars[app.cells[0].disp_start + app.cells[0].disp_len - 1].time == cut_time);
        assert(app.raw_bars[app.cells[2].bars_start].close == anchor);
        check_packed_bars(app);
    }
    assert(kt_ui::ws_prepend_older_bars(app, arena, 0, 50) == 50);
    assert(app.disp_bars[app.cells[0].disp_start + app.cells[0].disp_len - 1].time == cut_time);
    check_packed_bars(app);
    app.live_mode = true;
    kt_ui::ws_load_cell_data(app, arena, 1, "NVDA", "1h");
    check_packed_bars(app);
    app.live_mode = false;
    kt_ui::ws_load_cell_data(app, arena, 1, "ETHUSDT", "1h");
    check_packed_bars(app);
    assert(app.raw_bars[app.cells[2].bars_start].close == anchor);
}

fn main() {
    test_compact_replay_and_stream_storage();
    test_atomic_persistence_roundtrip();
    test_feed_input_boundaries();
    test_ws_frame_and_scrollback_and_replay_isolation();
    test_indicator_settings_and_drawing_inline_text_and_custom_tf();
    test_pine_inputs_and_strategy_backtest();
    write_stdout("roadmap_e2e_tests: ALL PASS\n");
}
