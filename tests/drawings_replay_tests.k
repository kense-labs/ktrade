// KTrade Phase 5 & 6 Core Tests — 79 Drawings, Undo/Redo, Magnet, JSON, Replay & Heatmap

import ktrade from "..";
import std;
import math;

fn test_79_drawing_catalog_and_history() {
    var cat: kt_draw::DrawingToolSpec[>..] = [];
    kt_draw::drawing_catalog(cat);
    assert(cat.len == 79);

    var store = kt_draw::DrawingStore { .. };
    var d1 = kt_draw::Drawing { anchor_count: 2, color: kt_theme::col_accent(), .. };
    kt_model::copy_str32(d1.kind_id, "fibretracement");
    d1.anchors[0] = kt_draw::DrawingAnchor { time_ms: 1000000, price: 675.0 };
    d1.anchors[1] = kt_draw::DrawingAnchor { time_ms: 2000000, price: 728.0 };
    let id1 = kt_draw::store_add(store, d1);
    assert(id1 == 1 && store.items.len == 1);

    var d2 = kt_draw::Drawing { anchor_count: 2, color: kt_theme::col_bullish(), .. };
    kt_model::copy_str32(d2.kind_id, "orderblock");
    d2.anchors[0] = kt_draw::DrawingAnchor { time_ms: 1200000, price: 690.0 };
    d2.anchors[1] = kt_draw::DrawingAnchor { time_ms: 2200000, price: 702.0 };
    let _ = kt_draw::store_add(store, d2);
    assert(store.items.len == 2);

    // Undo / Redo invariant
    assert(kt_draw::store_undo(store));
    assert(store.items.len == 1);
    assert(kt_draw::store_redo(store));
    assert(store.items.len == 2);

    // JSON export & round-trip deserialization check
    var jbuf: u8[>..] = [];
    kt_draw::serialize_drawings_json(store, jbuf);
    assert(jbuf.len > 60);
    var restored = kt_draw::DrawingStore { .. };
    let n_restored = kt_draw::deserialize_drawings_json(jbuf[..], restored);
    assert(n_restored == 2 && restored.items.len == 2);
    assert(restored.items[0].kind_id[..] == "fibretracement");
    assert(restored.items[0].anchors[0].time_ms == 1000000);
    assert(abs(restored.items[0].anchors[1].price - 728.0) < 0.01);
    assert(restored.items[1].kind_id[..] == "orderblock");

    // Weak magnet snap test
    let bar = kt_model::OHLCV { time: 1000, open: 100.0, high: 110.0, low: 95.0, close: 105.0, volume: 500.0, .. };
    let snapped_p, snapped = kt_draw::snap_price_to_bar(bar, 109.2, 205.0, 250.0, 200.0, 280.0, 225.0, kt_draw::SnapMode.Weak);
    assert(snapped && abs(snapped_p - 110.0) < 0.001);
}

fn test_replay_and_heatmap() {
    var bars: kt_model::OHLCV[>..] = [];
    kt_data::generate_fixture_bars("BTCUSDT", "1h", 200, bars);

    var rep = kt_replay::ReplayState { .. };
    kt_replay::replay_enter(rep, bars.len, 100);
    let sl0 = kt_replay::replay_visible_slice(rep, bars[..]);
    assert(sl0.len == 101); // zero future bar leakage
    assert(kt_replay::replay_step_forward(rep));
    assert(kt_replay::replay_visible_slice(rep, bars[..]).len == 102);
    assert(kt_replay::replay_step_back(rep));
    assert(kt_replay::replay_visible_slice(rep, bars[..]).len == 101);

    var hm = kt_heatmap::HeatmapSurface { enabled: true, width: 64, height: 48, .. };
    kt_heatmap::rebuild_heatmap_texture(hm, bars[..], 50, 199, 60000.0, 85000.0);
    assert(hm.pixels.len == 64 * 48 * 4);
    var non_zero: i64 = 0;
    for i in 0..(64 * 48) {
        if hm.pixels[i * 4 + 3] > 0 { non_zero += 1; }
    }
    assert(non_zero > 200);
}

fn test_channel_byte() {
    assert(kt_heatmap::channel_byte(-0.1) == 0);
    assert(kt_heatmap::channel_byte(0.0) == 0);
    assert(kt_heatmap::channel_byte(0.5) == 127);
    assert(kt_heatmap::channel_byte(1.0) == 255);
    assert(kt_heatmap::channel_byte(1.1) == 255);
}

fn test_tick_count_rounding() {
    assert(kt_format::tick_count_for_height(-30.0) == 2);
    assert(kt_format::tick_count_for_height(124.9) == 2);
    assert(kt_format::tick_count_for_height(125.0) == 3);
    assert(kt_format::tick_count_for_height(603.3) == 12);
    assert(kt_format::tick_count_for_height(1600.0) == 16);
}

fn test_large_history_roundtrip() {
    var store = kt_draw::DrawingStore { .. };
    for i in 0..80 {
        var item = kt_draw::Drawing { anchor_count: 1, .. };
        item.anchors[0] = kt_draw::DrawingAnchor { time_ms: i * 1000, price: 10.0 + i };
        assert(kt_draw::store_add(store, item) == i + 1);
        assert(store.undo_stack.len == min(i + 1, kt_draw::MAX_HISTORY_STEPS));
    }
    for i in 0..32 {
        assert(kt_draw::store_undo(store));
        assert(store.items.len == 79 - i);
        assert(store.items[78 - i].id == 79 - i);
        assert(store.undo_stack.len + store.redo_stack.len == 32);
    }
    assert(!kt_draw::store_undo(store));
    for i in 0..32 {
        assert(kt_draw::store_redo(store));
        assert(store.items.len == 49 + i);
        assert(store.items[48 + i].anchors[0].time_ms == (48 + i) * 1000);
        assert(store.undo_stack.len + store.redo_stack.len == 32);
    }
    assert(!kt_draw::store_redo(store));
    assert(kt_draw::store_undo(store));
    kt_draw::store_select(store, 5);
    assert(kt_draw::store_remove(store, 5));
    assert(store.items.len == 78 && store.redo_stack.len == 0);
    assert(!kt_draw::store_redo(store));
    assert(kt_draw::store_undo(store));
    assert(store.items.len == 79 && store.items[4].id == 5);
    assert(store.selected_id == 5 && store.items[4].selected);
}

fn test_drawing_limits_and_empty_load() {
    var store = kt_draw::DrawingStore { .. };
    var item = kt_draw::Drawing { anchor_count: 1, .. };
    item.kind_id.append("callout");
    var empty: u8[>..] = [];
    kt_draw::serialize_drawings_json(store, empty);
    for i in 0..kt_draw::MAX_DRAWINGS {
        assert(kt_draw::store_add(store, item) == i + 1);
    }
    let rev = store.revision;
    assert(kt_draw::store_add(store, item) == 0 && store.revision == rev);
    var buf: u8[>..] = [];
    kt_draw::serialize_drawings_json(store, buf);
    assert(kt_draw::deserialize_drawings_json(buf[..], store) == kt_draw::MAX_DRAWINGS);
    assert(store.undo_stack.len == 0 && store.undo_items.len == 0);
    assert(kt_draw::deserialize_drawings_json(empty[..], store) == 0);
    assert(store.items.len == 0 && store.next_id == 1 && !kt_draw::store_undo(store));
    item.id = 9223372036854775807;
    assert(kt_draw::store_add(store, item) == 0 && store.items.len == 0);
    item.id = 1;
    assert(kt_draw::store_add(store, item) == 1);
    assert(kt_draw::store_add(store, item) == 0 && store.items.len == 1);
}

fn main() {
    test_drawing_limits_and_empty_load();
    test_large_history_roundtrip();
    test_tick_count_rounding();
    test_channel_byte();
    test_79_drawing_catalog_and_history();
    test_replay_and_heatmap();
    write_stdout("drawings_replay_tests passed (6/6)\n");
}
