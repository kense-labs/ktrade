// KTrade Live Market Data Provider E2E Test
// Verifies real HTTPS connectivity to Binance / Coinbase / Hyperliquid in pure K.

import ktrade from "..";
import std;

fn check_history(bars: const kt_model::OHLCV[:]) {
    for i in 0..bars.len {
        assert(kt_data::valid_candle(bars[i]));
        if i > 0 { assert(bars[i].time > bars[i - 1].time); }
    }
}

fn main() {
    var bars: kt_model::OHLCV[>..] = [];
    var err: u8[>..] = [];
    var ok_any = false;
    var verified: i64 = 0;

    if kt_data::fetch_binance_bars("BTCUSDT", "1h", 30, bars, err) {
        assert(bars.len >= 20);
        assert(bars[bars.len - 1].close > 1000.0);
        write_stdout(str("[LIVE E2E] Binance BTCUSDT ok: ", bars.len, " bars, last close=", bars[bars.len - 1].close, "\n"));
        check_history(bars[..]);
        verified += 1;
        ok_any = true;
    } else {
        write_stdout(str("[LIVE E2E] Binance unavailable: ", err[..], "\n"));
    }

    if ok_any {
        var older: kt_model::OHLCV[>..] = [];
        let first = bars[0].time;
        assert(kt_data::fetch_binance_bars_before("BTCUSDT", "1h", first, 20, older, err));
        assert(older.len == 20 && older[older.len - 1].time < first);
        check_history(older[..]);
        write_stdout("[LIVE E2E] Binance scrollback ok: 20 strictly older bars\n");
    }
    bars.clear();
    err.clear();
    if kt_data::fetch_coinbase_bars("BTC-USD", "1h", bars, err) {
        assert(bars.len >= 20);
        assert(bars[bars.len - 1].close > 1000.0);
        write_stdout(str("[LIVE E2E] Coinbase BTC-USD ok: ", bars.len, " bars, last close=", bars[bars.len - 1].close, "\n"));
        check_history(bars[..]);
        verified += 1;
        ok_any = true;
    } else {
        write_stdout(str("[LIVE E2E] Coinbase unavailable: ", err[..], "\n"));
    }

    bars.clear();
    err.clear();
    if kt_data::fetch_hyperliquid_bars("BTC-PERP", "1h", 30, bars, err) {
        assert(bars.len >= 10);
        assert(bars[bars.len - 1].close > 1000.0);
        write_stdout(str("[LIVE E2E] Hyperliquid BTC ok: ", bars.len, " bars, last close=", bars[bars.len - 1].close, "\n"));
        check_history(bars[..]);
        verified += 1;
        ok_any = true;
    } else {
        write_stdout(str("[LIVE E2E] Hyperliquid unavailable: ", err[..], "\n"));
    }

    assert(ok_any);
    assert(verified == 3);
    write_stdout("live_provider_e2e passed\n");
}
