// Run against the exchange's real TLS WebSocket endpoint.
import ktrade from "..";
import std;
import os;

fn main() {
    var stream = kt_data::WsKlineStream { .. };
    assert(kt_data::ws_stream_connect(stream, "BTCUSDT", "1h"));
    defer kt_data::ws_stream_close(stream);
    var candle = kt_model::OHLCV { .. };
    var closed = false;
    let limit = clock_ns() + 15000000000;
    var received = false;
    while clock_ns() < limit {
        let result = kt_data::ws_stream_poll(stream, candle, closed);
        assert(result >= 0);
        if result == 1 { received = true; break; }
        sleep_ms(20);
    }
    assert(received && stream.rx_frames > 0);
    assert(candle.time > 0 && candle.time % 3600000 == 0);
    assert(candle.open > 0.0 && candle.close > 0.0 && candle.low > 0.0 && candle.volume >= 0.0);
    assert(candle.high >= max(candle.open, candle.close));
    assert(candle.low <= min(candle.open, candle.close));
    // Switching the active chart must close the old subscription before
    // it can apply a candle to another market.
    var app = kt_ui::WorkspaceApp { .. };
    var arena = kt_model::IndicatorArena { .. };
    kt_ui::ws_init(app, arena, false);
    app.live_mode = true;
    kt_ui::ws_load_cell_data(app, arena, 1, "BTC-USD", "1h", 30);
    assert(app.cells[1].source_label[..] == "COINBASE LIVE");
    app.active_cell = 1;
    let before = app.cells[1].bars_len;
    assert(!kt_ui::ws_pump_live_stream(app, arena, stream));
    assert(!kt_ui::ws_apply_live_kline(app, arena, 1, candle));
    assert(kt_ui::ws_prepend_older_bars(app, arena, 1, 30) == 0);
    assert(app.cells[1].bars_len == before);
    assert(!stream.connected && stream.sock == -1 && stream.recv_buf.len == 0);
    write_stdout(str("live_stream_e2e passed, Binance BTCUSDT kline at ", candle.time, "\n"));
}
