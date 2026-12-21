// KTrade Core — Atomic Local Workspace Persistence (`~/.config/ktrade/workspace.json`)
// Persists theme, locale, layout, active symbol/timeframe/style, visual toggles,
// favorite drawing stars, price alerts, and all serialized drawings via atomic rename.

namespace kt_store;

import std;
import os;
import math;
import src.core.model.ohlcv;
import src.core.drawings.drawings;

struct PersistedState {
    schema_version:   i32 = 1,
    dark_theme:       bool = true,
    locale_code:      u8[..16] = "en",
    grid_rows:        i32 = 1,
    grid_cols:        i32 = 1,
    active_symbol:    u8[..32] = "BTCUSDT",
    active_timeframe: u8[..16] = "1D",
    price_style_ord:  i32 = 0,
    tz_idx:           i32 = 0,
    session_ord:      i32 = 2,
    show_volume:      bool = true,
    show_vpvr:        bool = false,
    show_grid_v:      bool = true,
    show_grid_h:      bool = true,
    show_watermark:   bool = true,
    fav_drawings:     bool[96] = [false; 96],
    alert_prices:     f64[16] = [0.0; 16],
    alert_above:      bool[16] = [true; 16],
    alert_count:      i32 = 0,
}

fn default_config_path(out: u8[>..]&) -> bool {
    out.clear();
    var home: u8[>..] = [];
    if !env("HOME", home) || home.len == 0 { return false; }
    out.append(home[..]);
    out.append("/.config/ktrade/workspace.json");
    true
}

fn parent_dir_of(path: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var last_slash: i64 = -1;
    for i in 0..path.len {
        if path[i] == '/' { last_slash = i; }
    }
    if last_slash <= 0 { return false; }
    out.append(path[0..last_slash]);
    true
}

fn append_json_escaped(out: u8[>..]&, s: const u8[:]) {
    for ch in s {
        if ch == '"' || ch == '\\' || ch < 32 { out.push('_'); }
        else { out.push(ch); }
    }
}

fn append_bool(out: u8[>..]&, v: bool) {
    if v { out.append("true"); } else { out.append("false"); }
}

fn serialize_workspace_json(st: const PersistedState&, drawings: const kt_draw::DrawingStore&, out: u8[>..]&) {
    out.clear();
    out.append("{\"version\":1,\"dark\":");
    append_bool(out, st.dark_theme);
    out.append(",\"locale\":\"");
    append_json_escaped(out, st.locale_code[..]);
    out.append("\",\"rows\":");
    format(out, clamp(st.grid_rows, 1, 4));
    out.append(",\"cols\":");
    format(out, clamp(st.grid_cols, 1, 4));
    out.append(",\"symbol\":\"");
    append_json_escaped(out, st.active_symbol[..]);
    out.append("\",\"tf\":\"");
    append_json_escaped(out, st.active_timeframe[..]);
    out.append("\",\"style\":");
    format(out, clamp(st.price_style_ord, 0, 9));
    out.append(",\"tz\":");
    format(out, clamp(st.tz_idx, 0, 5));
    out.append(",\"session\":");
    format(out, clamp(st.session_ord, 0, 2));
    out.append(",\"vol\":");
    append_bool(out, st.show_volume);
    out.append(",\"vpvr\":");
    append_bool(out, st.show_vpvr);
    out.append(",\"gv\":");
    append_bool(out, st.show_grid_v);
    out.append(",\"gh\":");
    append_bool(out, st.show_grid_h);
    out.append(",\"wm\":");
    append_bool(out, st.show_watermark);

    // Favorite drawing indices
    out.append(",\"favs\":[");
    var first_f = true;
    for i in 0..96 {
        if st.fav_drawings[i] {
            if !first_f { out.push(','); }
            first_f = false;
            format(out, i);
        }
    }

    // Price alerts
    out.append("],\"alerts\":[");
    let ac = clamp(st.alert_count, 0, 16);
    for i in 0..ac {
        if i > 0 { out.push(','); }
        out.append("{\"p\":");
        format(out, st.alert_prices[i]);
        out.append(",\"a\":");
        append_bool(out, st.alert_above[i]);
        out.push('}');
    }

    // Embedded drawings JSON array from core drawing codec
    out.append("],\"drawings\":");
    var dbuf: u8[>..] = [];
    kt_draw::serialize_drawings_json(drawings, dbuf);
    out.append(dbuf[..]);
    out.push('}');
}

fn find_key_span(json: const u8[:], from: i64, limit: i64, key: const u8[:]) -> i64 {
    if key.len == 0 || from + key.len > limit { return -1; }
    var i = from;
    while i + key.len <= limit {
        var ok = true;
        for j in 0..key.len {
            if json[i + j] != key[j] { ok = false; break; }
        }
        if ok { return i + key.len; }
        i += 1;
    }
    -1
}

fn parse_bool_at(s: const u8[:], pos: i64) -> bool, bool {
    var p = pos;
    while p < s.len && (s[p] == ' ' || s[p] == ':' || s[p] == '\t') { p += 1; }
    if p + 4 <= s.len && s[p..p + 4] == "true" { return true, true; }
    if p + 5 <= s.len && s[p..p + 5] == "false" { return false, true; }
    return false, false;
}

fn parse_str_at(s: const u8[:], pos: i64, out: u8[>..]&, max_len: i64) -> bool {
    var p = pos;
    while p < s.len && (s[p] == ' ' || s[p] == ':' || s[p] == '\t') { p += 1; }
    if p >= s.len || s[p] != '"' { return false; }
    p += 1;
    let st = p;
    while p < s.len && s[p] != '"' { p += 1; }
    if p >= s.len { return false; }
    out.clear();
    out.append(s[st..min(p, st + max_len)]);
    true
}

fn parse_int_at(s: const u8[:], pos: i64) -> i64, bool {
    var p = pos;
    while p < s.len && (s[p] == ' ' || s[p] == ':' || s[p] == '\t') { p += 1; }
    var neg = false;
    if p < s.len && s[p] == '-' { neg = true; p += 1; }
    var v: i64 = 0;
    var any = false;
    while p < s.len && s[p] >= '0' && s[p] <= '9' {
        v = v * 10 + (s[p] - '0');
        any = true;
        p += 1;
    }
    if !any { return 0, false; }
    return if neg { -v } else { v }, true;
}

fn deserialize_workspace_json(json: const u8[:], st: PersistedState&, drawings: kt_draw::DrawingStore&) -> bool {
    if json.len < 16 || json[0] != '{' || json[json.len - 1] != '}' { return false; }
    let vp = find_key_span(json, 0, json.len, "\"version\"");
    if vp < 0 { return false; }
    let ver, vok = parse_int_at(json, vp);
    if !vok || ver != 1 { return false; }

    var next = PersistedState { .. };
    next.schema_version = 1;

    // Locate drawings boundary so top-level key searches never collide with drawing keys
    let dp = find_key_span(json, 0, json.len, "\"drawings\":");
    let head_lim = if dp > 0 { dp } else { json.len };

    let k_dark = find_key_span(json, 0, head_lim, "\"dark\"");
    if k_dark >= 0 { let v, ok = parse_bool_at(json, k_dark); if ok { next.dark_theme = v; } }

    var tmp: u8[>..] = [];
    let k_loc = find_key_span(json, 0, head_lim, "\"locale\"");
    if k_loc >= 0 && parse_str_at(json, k_loc, tmp, 16) && tmp.len > 0 {
        next.locale_code.clear(); next.locale_code.append(tmp[..]);
    }
    let k_rows = find_key_span(json, 0, head_lim, "\"rows\"");
    if k_rows >= 0 { let v, ok = parse_int_at(json, k_rows); if ok { next.grid_rows = clamp(v as i32, 1, 4); } }
    let k_cols = find_key_span(json, 0, head_lim, "\"cols\"");
    if k_cols >= 0 { let v, ok = parse_int_at(json, k_cols); if ok { next.grid_cols = clamp(v as i32, 1, 4); } }

    let k_sym = find_key_span(json, 0, head_lim, "\"symbol\"");
    if k_sym >= 0 && parse_str_at(json, k_sym, tmp, 32) && tmp.len > 0 {
        next.active_symbol.clear(); next.active_symbol.append(tmp[..]);
    }
    let k_tf = find_key_span(json, 0, head_lim, "\"tf\"");
    if k_tf >= 0 && parse_str_at(json, k_tf, tmp, 16) && tmp.len > 0 {
        next.active_timeframe.clear(); next.active_timeframe.append(tmp[..]);
    }
    let k_st = find_key_span(json, 0, head_lim, "\"style\"");
    if k_st >= 0 { let v, ok = parse_int_at(json, k_st); if ok { next.price_style_ord = clamp(v as i32, 0, 9); } }
    let k_tz = find_key_span(json, 0, head_lim, "\"tz\"");
    if k_tz >= 0 { let v, ok = parse_int_at(json, k_tz); if ok { next.tz_idx = clamp(v as i32, 0, 5); } }
    let k_se = find_key_span(json, 0, head_lim, "\"session\"");
    if k_se >= 0 { let v, ok = parse_int_at(json, k_se); if ok { next.session_ord = clamp(v as i32, 0, 2); } }

    let k_vol = find_key_span(json, 0, head_lim, "\"vol\"");
    if k_vol >= 0 { let v, ok = parse_bool_at(json, k_vol); if ok { next.show_volume = v; } }
    let k_vpvr = find_key_span(json, 0, head_lim, "\"vpvr\"");
    if k_vpvr >= 0 { let v, ok = parse_bool_at(json, k_vpvr); if ok { next.show_vpvr = v; } }
    let k_gv = find_key_span(json, 0, head_lim, "\"gv\"");
    if k_gv >= 0 { let v, ok = parse_bool_at(json, k_gv); if ok { next.show_grid_v = v; } }
    let k_gh = find_key_span(json, 0, head_lim, "\"gh\"");
    if k_gh >= 0 { let v, ok = parse_bool_at(json, k_gh); if ok { next.show_grid_h = v; } }
    let k_wm = find_key_span(json, 0, head_lim, "\"wm\"");
    if k_wm >= 0 { let v, ok = parse_bool_at(json, k_wm); if ok { next.show_watermark = v; } }

    // Parse favs array
    let k_fav = find_key_span(json, 0, head_lim, "\"favs\":[");
    if k_fav >= 0 {
        var p = k_fav;
        while p < head_lim && json[p] != ']' {
            while p < head_lim && (json[p] == ' ' || json[p] == ',') { p += 1; }
            if p >= head_lim || json[p] == ']' { break; }
            var idx: i64 = 0;
            var any = false;
            while p < head_lim && json[p] >= '0' && json[p] <= '9' {
                idx = idx * 10 + (json[p] - '0');
                any = true;
                p += 1;
            }
            if any && idx >= 0 && idx < 96 { next.fav_drawings[idx] = true; }
            if !any { p += 1; }
        }
    }

    // Parse alerts array
    let k_al = find_key_span(json, 0, head_lim, "\"alerts\":[");
    if k_al >= 0 {
        var p = k_al;
        while p < head_lim && json[p] != ']' && next.alert_count < 16 {
            while p < head_lim && json[p] != '{' && json[p] != ']' { p += 1; }
            if p >= head_lim || json[p] == ']' { break; }
            let obj_s = p;
            var obj_e = p + 1;
            while obj_e < head_lim && json[obj_e] != '}' { obj_e += 1; }
            if obj_e >= head_lim { break; }
            let kp = find_key_span(json, obj_s, obj_e, "\"p\":");
            let ka = find_key_span(json, obj_s, obj_e, "\"a\":");
            if kp >= 0 {
                var pp = kp;
                let price = kt_draw::parse_f64_at(json, pp);
                var above = true;
                if ka >= 0 { let av, aok = parse_bool_at(json, ka); if aok { above = av; } }
                if price > 0.0 {
                    let ai = next.alert_count;
                    next.alert_prices[ai] = price;
                    next.alert_above[ai] = above;
                    next.alert_count += 1;
                }
            }
            p = obj_e + 1;
        }
    }

    // Parse embedded drawings array
    if dp >= 0 && dp < json.len - 1 {
        let _ = kt_draw::deserialize_drawings_json(json[dp..(json.len - 1)], drawings);
    }

    st = next;
    true
}

fn save_workspace_atomic(path: const u8[:], st: const PersistedState&, drawings: const kt_draw::DrawingStore&) -> bool {
    if path.len == 0 { return false; }
    var dir: u8[>..] = [];
    if parent_dir_of(path, dir) {
        let _ = make_dir_all(dir[..]);
    }
    var buf: u8[>..] = [];
    serialize_workspace_json(st, drawings, buf);
    write_file_atomic(path, buf[..])
}

fn load_workspace_file(path: const u8[:], st: PersistedState&, drawings: kt_draw::DrawingStore&) -> bool {
    if path.len == 0 || !file_exists(path) { return false; }
    var raw: u8[>..] = [];
    if !read_file(path, raw) { return false; }
    deserialize_workspace_json(raw[..], st, drawings)
}
