// KTrade Phase 1 Unit Tests — Theme Tokens, Formatting, Heikin-Ashi, BarStore & Fixtures

import ktrade from "..";
import std;
import math;

fn test_vela_theme_exact_colors_and_contrast() {
    let dark = kt_theme::tokens_for_mode(kt_theme::ThemeMode.Dark);
    let light = kt_theme::tokens_for_mode(kt_theme::ThemeMode.Light);

    assert(dark.dark);
    assert(!light.dark);
    // Exact #151619 background
    assert(abs(dark.bg.r * 255.0 - 21.0) < 0.5);
    assert(abs(dark.bg.g * 255.0 - 22.0) < 0.5);
    assert(abs(dark.bg.b * 255.0 - 25.0) < 0.5);
    // Exact #089981 bullish and #f23645 bearish
    assert(abs(dark.up.g * 255.0 - 153.0) < 0.5);
    assert(abs(dark.down.r * 255.0 - 242.0) < 0.5);
    // WCAG readability
    assert(kt_theme::contrast_ratio(dark.bg, dark.fg_bright) > 10.0);
    assert(kt_theme::contrast_ratio(light.bg, light.fg_bright) > 10.0);
}

fn test_format_prices_ticks_and_calendar() {
    var s: u8[>..] = [];
    kt_format::format_price(s, 81133.97, 2, true);
    assert(s[..] == "81,133.97");

    s.clear();
    kt_format::format_pct(s, 4.91, true);
    assert(s[..] == "+4.91%");

    s.clear();
    kt_format::format_compact_vol(s, 2420.0);
    assert(s[..] == "2.42K");

    s.clear();
    kt_format::format_countdown(s, 6 * 3600 + 43 * 60 + 54);
    assert(s[..] == "6:43:54");

    // 2026-09-04 16:00:00 UTC -> 1788537600000
    let d = kt_format::epoch_ms_to_date(1788537600000, 0);
    assert(d.year == 2026 && d.month == 9 && d.day == 4 && d.hour == 16 && d.minute == 0);

    var ticks: f64[>..] = [];
    kt_format::generate_price_ticks(ticks, 60000.0, 90000.0, 6, false);
    assert(ticks.len >= 4 && ticks.len <= 10);
}

fn test_bar_store_sort_dedupe_and_heikin_ashi() {
    var store = kt_data::BarStore { .. };
    var raw: kt_model::OHLCV[>..] = [];
    raw.push(kt_model::OHLCV { time: 2000, open: 100.0, high: 110.0, low: 95.0, close: 105.0, volume: 10.0, .. });
    raw.push(kt_model::OHLCV { time: 1000, open: 90.0,  high: 102.0, low: 88.0, close: 100.0, volume: 12.0, .. });
    raw.push(kt_model::OHLCV { time: 2000, open: 100.0, high: 112.0, low: 96.0, close: 108.0, volume: 20.0, .. });
    kt_data::bar_store_set(store, raw[..]);
    assert(store.bars.len == 2);
    assert(store.bars[0].time == 1000);
    assert(store.bars[1].time == 2000);
    assert(abs(store.bars[1].close - 108.0) < 0.001);

    var ha: kt_model::OHLCV[>..] = [];
    kt_styles::heikin_ashi_full(store.bars[..], ha);
    assert(ha.len == 2);
    assert(ha[1].high >= ha[1].open && ha[1].high >= ha[1].close);
    assert(ha[1].low <= ha[1].open && ha[1].low <= ha[1].close);
}

fn test_fixture_provider_deterministic_and_valid() {
    var a: kt_model::OHLCV[>..] = [];
    var b: kt_model::OHLCV[>..] = [];
    kt_data::generate_fixture_bars("BTCUSDT", "1h", 300, a);
    kt_data::generate_fixture_bars("BTCUSDT", "1h", 300, b);
    assert(a.len == 300 && b.len == 300);
    for i in 0..300 {
        assert(a[i].time == b[i].time);
        assert(abs(a[i].close - b[i].close) < 1e-9);
        assert(a[i].high >= a[i].open && a[i].high >= a[i].close);
        assert(a[i].low <= a[i].open && a[i].low <= a[i].close);
        assert(a[i].volume > 0.0);
    }
}

fn test_i18n_utf8_locales_and_cjk_ranges() {
    // Verify all 8 locales have non-empty strings across all 123 MsgIds
    for li in 0..kt_i18n::LOCALE_COUNT {
        let loc = kt_i18n::locale_from_index(li);
        assert(kt_i18n::locale_to_index(loc) == li);
        assert(kt_i18n::locale_code(loc).len > 0);
        assert(kt_i18n::locale_short_label(loc).len > 0);
        assert(kt_i18n::locale_native_name(loc).len > 0);
        for mi in 0..kt_i18n::MSG_COUNT {
            let s = kt_i18n::tr(loc, kt_i18n::msg_at_index(mi));
            assert(s.len > 0);
        }
    }

    // Verify locale_from_code aliases
    assert(kt_i18n::locale_to_index(kt_i18n::locale_from_code("zh")) == 1);
    assert(kt_i18n::locale_to_index(kt_i18n::locale_from_code("zh-TW")) == 2);
    assert(kt_i18n::locale_to_index(kt_i18n::locale_from_code("ja")) == 3);
    assert(kt_i18n::locale_to_index(kt_i18n::locale_from_code("ko")) == 4);
    assert(kt_i18n::locale_to_index(kt_i18n::locale_from_code("es")) == 5);
    assert(kt_i18n::locale_to_index(kt_i18n::locale_from_code("fr")) == 6);
    assert(kt_i18n::locale_to_index(kt_i18n::locale_from_code("de")) == 7);

    // Verify UTF-8 decoder on ASCII, 2-byte Latin-1, and 3-byte CJK
    let cp1, n1 = kt_i18n::decode_utf8("A", 0);
    assert(cp1 == 0x41 && n1 == 1);
    let cp2, n2 = kt_i18n::decode_utf8("ñ", 0);
    assert(cp2 == 0x00F1 && n2 == 2);
    let cp3, n3 = kt_i18n::decode_utf8("指标", 0);
    assert(cp3 == 0x6307 && n3 == 3);

    // Verify CJK range collection is even-length, sorted, and includes fallback '?' (0x3F)
    var ranges: u32[>..] = [];
    kt_i18n::collect_cjk_ranges(ranges);
    assert(ranges.len >= 4 && (ranges.len % 2) == 0);
    assert(ranges[0] == 0x3F && ranges[1] == 0x3F);
    var ri: i64 = 2;
    while ri < ranges.len {
        assert(ranges[ri] <= ranges[ri + 1]);
        assert(ranges[ri] > 0x00FF);
        if ri >= 4 { assert(ranges[ri] > ranges[ri - 1]); }
        ri += 2;
    }
}

fn main() {
    test_vela_theme_exact_colors_and_contrast();
    test_format_prices_ticks_and_calendar();
    test_bar_store_sort_dedupe_and_heikin_ashi();
    test_fixture_provider_deterministic_and_valid();
    test_i18n_utf8_locales_and_cjk_ranges();
    write_stdout("core_tests passed (5/5)\n");
}
