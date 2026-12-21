// KTrade Live Market Data Provider E2E Test
// Verifies real HTTPS connectivity to Binance / Coinbase / Hyperliquid in pure K.

import ktrade from "..";
import std;

fn main() {
    var bars: kt_model::OHLCV[>..] = [];
    var err: u8[>..] = [];
    var ok_any = false;

    if kt_data::fetch_binance_bars("BTCUSDT", "1h", 30, bars, err) {
        assert(bars.len >= 20);
        assert(bars[bars.len - 1].close > 1000.0);
        write_stdout(str("[LIVE E2E] Binance BTCUSDT ok: ", bars.len, " bars, last close=", bars[bars.len - 1].close, "\n"));
        ok_any = true;
    } else {
        write_stdout(str("[LIVE E2E] Binance skipped/unavailable: ", err[..], "\n"));
    }

    bars.clear();
    err.clear();
    if kt_data::fetch_coinbase_bars("BTC-USD", "1h", bars, err) {
        assert(bars.len >= 20);
        assert(bars[bars.len - 1].close > 1000.0);
        write_stdout(str("[LIVE E2E] Coinbase BTC-USD ok: ", bars.len, " bars, last close=", bars[bars.len - 1].close, "\n"));
        ok_any = true;
    } else {
        write_stdout(str("[LIVE E2E] Coinbase skipped/unavailable: ", err[..], "\n"));
    }

    bars.clear();
    err.clear();
    if kt_data::fetch_hyperliquid_bars("BTC-PERP", "1h", 30, bars, err) {
        assert(bars.len >= 10);
        assert(bars[bars.len - 1].close > 1000.0);
        write_stdout(str("[LIVE E2E] Hyperliquid BTC ok: ", bars.len, " bars, last close=", bars[bars.len - 1].close, "\n"));
        ok_any = true;
    } else {
        write_stdout(str("[LIVE E2E] Hyperliquid skipped/unavailable: ", err[..], "\n"));
    }

    assert(ok_any);
    write_stdout("live_provider_e2e passed\n");
}
