// KTrade Core — Pure-K Pine-Subset Scripting Engine
// Implements LuxAlgo/Vela's ScriptingEngine port (ADR-0003) with a clean built-in
// Pine-subset evaluator supporting:
//   indicator("Title", overlay=true|false)
//   plot(ta.ema(close, 20), title="EMA", color=#ff9800, linewidth=2)
//   plot(ta.sma/rma/wma/hma/rsi/atr/highest/lowest/vwap/linreg(...))
//   hline(70, color=#787b86)
// Returns structured line-number diagnostics on error without polluting chart legends.

namespace kt_script;

import std;
import math;
import src.core.theme.palette;
import src.core.model.ohlcv;
import src.core.indicators.math_ops;
import src.core.indicators.catalog;

struct ScriptDiag {
    ok:       bool = true,
    line_num: i64 = 0,
    message:  u8[..128] = "",
}

fn trim_span(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b: i64 = s.len;
    while a < b && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r') { a += 1; }
    while b > a && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\r') { b -= 1; }
    s[a..b]
}

fn find_char_outside_parens(s: const u8[:], ch: u8, start: i64 = 0) -> i64 {
    var depth: i64 = 0;
    var in_str = false;
    for i in start..s.len {
        let c = s[i];
        if c == '"' { in_str = !in_str; }
        else if !in_str {
            if c == '(' { depth += 1; }
            else if c == ')' { depth -= 1; }
            else if c == ch && depth == 0 { return i; }
        }
    }
    -1
}

fn parse_simple_f64(s: const u8[:]) -> f64, bool {
    let t = trim_span(s);
    if t.len == 0 { return 0.0, false; }
    var i: i64 = 0;
    var neg = false;
    if t[0] == '-' { neg = true; i = 1; }
    else if t[0] == '+' { i = 1; }
    var val: f64 = 0.0;
    var has_d = false;
    while i < t.len && t[i] >= '0' && t[i] <= '9' {
        val = val * 10.0 + ((t[i] - '0'));
        has_d = true;
        i += 1;
    }
    if i < t.len && t[i] == '.' {
        i += 1;
        var frac: f64 = 0.1;
        while i < t.len && t[i] >= '0' && t[i] <= '9' {
            val += ((t[i] - '0')) * frac;
            frac *= 0.1;
            has_d = true;
            i += 1;
        }
    }
    if !has_d || i != t.len { return 0.0, false; }
    return if neg { -val } else { val }, true;
}

fn hex_nibble(c: u8) -> i64 {
    if c >= '0' && c <= '9' { return (c - '0') as i64; }
    if c >= 'a' && c <= 'f' { return 10 + ((c - 'a') as i64); }
    if c >= 'A' && c <= 'F' { return 10 + ((c - 'A') as i64); }
    -1
}

fn parse_pine_color(s: const u8[:], fallback: kt_theme::Rgba) -> kt_theme::Rgba {
    let t = trim_span(s);
    if t == "color.orange" { return kt_theme::hex(0xFF9800); }
    if t == "color.blue"   { return kt_theme::hex(0x2962FF); }
    if t == "color.green"  || t == "color.teal" { return kt_theme::col_bullish(); }
    if t == "color.red"    { return kt_theme::col_bearish(); }
    if t == "color.purple" { return kt_theme::hex(0x9C27B0); }
    if t == "color.yellow" { return kt_theme::hex(0xE0B400); }
    if t == "color.aqua"   || t == "color.cyan" { return kt_theme::hex(0x00BCD4); }
    if t == "color.white"  { return kt_theme::hex(0xFFFFFF); }
    if t == "color.gray"   { return kt_theme::col_neutral(); }
    if t.len == 7 && t[0] == '#' {
        var v: u32 = 0;
        for i in 1..7 {
            let nb = hex_nibble(t[i]);
            if nb < 0 { return fallback; }
            v = (v << 4) | (nb as u32);
        }
        return kt_theme::hex(v);
    }
    fallback
}

fn strip_quotes(s: const u8[:]) -> const u8[:] {
    let t = trim_span(s);
    if t.len >= 2 && t[0] == '"' && t[t.len - 1] == '"' {
        return t[1..(t.len - 1)];
    }
    t
}

fn eval_source_series(expr: const u8[:], bars: const kt_model::OHLCV[:], out: f64[>..]&) -> bool {
    let t = trim_span(expr);
    out.clear();
    if t == "close"  { kt_ind::extract_close(bars, out); return true; }
    if t == "high"   { kt_ind::extract_high(bars, out); return true; }
    if t == "low"    { kt_ind::extract_low(bars, out); return true; }
    if t == "hl2"    { kt_ind::extract_hl2(bars, out); return true; }
    if t == "hlc3"   { kt_ind::extract_hlc3(bars, out); return true; }
    if t == "ohlc4"  { kt_ind::extract_ohlc4(bars, out); return true; }
    if t == "volume" { kt_ind::extract_volume(bars, out); return true; }
    if t == "open" {
        for b in bars { out.push(b.open); }
        return true;
    }
    let num, ok = parse_simple_f64(t);
    if ok {
        for _ in 0..bars.len { out.push(num); }
        return true;
    }
    false
}

// Stack-safe recursive Pine expression evaluator using a caller-owned flat value pool.
// Pushes exactly `bars.len` values onto `pool` on success (returns start offset, ok).
recursive fn eval_pine_expr(expr: const u8[:], bars: const kt_model::OHLCV[:], pool: f64[>..]&, depth_rem: i64) -> i64, bool {
    let t = trim_span(expr);
    if t.len == 0 || depth_rem <= 0 { return 0, false; }
    let n = bars.len;

    // Binary + / - at top level (rightmost split for left-associativity)
    var depth: i64 = 0;
    var split_op: i64 = -1;
    var op_ch: u8 = 0;
    for ri in 0..t.len {
        let i = t.len - 1 - ri;
        let c = t[i];
        if c == ')' { depth += 1; }
        else if c == '(' { depth -= 1; }
        else if depth == 0 && i > 0 && (c == '+' || c == '-') {
            split_op = i; op_ch = c; break;
        }
    }
    if split_op < 0 {
        depth = 0;
        for ri in 0..t.len {
            let i = t.len - 1 - ri;
            let c = t[i];
            if c == ')' { depth += 1; }
            else if c == '(' { depth -= 1; }
            else if depth == 0 && i > 0 && (c == '*' || c == '/') {
                split_op = i; op_ch = c; break;
            }
        }
    }
    if split_op > 0 {
        let l_off, l_ok = eval_pine_expr(t[0..split_op], bars, pool, depth_rem - 1);
        if !l_ok { return 0, false; }
        let r_off, r_ok = eval_pine_expr(t[(split_op + 1)..t.len], bars, pool, depth_rem - 1);
        if !r_ok { return 0, false; }
        for i in 0..n {
            let lv = pool[l_off + i];
            let rv = pool[r_off + i];
            if !kt_ind::is_valid_val(lv) || !kt_ind::is_valid_val(rv) {
                pool[l_off + i] = kt_ind::TA_NAN;
            } else if op_ch == '+' { pool[l_off + i] = lv + rv; }
            else if op_ch == '-' { pool[l_off + i] = lv - rv; }
            else if op_ch == '*' { pool[l_off + i] = lv * rv; }
            else if abs(rv) > 1e-12 { pool[l_off + i] = lv / rv; }
            else { pool[l_off + i] = kt_ind::TA_NAN; }
        }
        pool.resize(r_off);
        return l_off, true;
    }

    // Parenthesized expression
    if t[0] == '(' && t[t.len - 1] == ')' {
        return eval_pine_expr(t[1..(t.len - 1)], bars, pool, depth_rem - 1);
    }

    // ta.<fn>(...) calls
    if starts_with(t, "ta.") && t[t.len - 1] == ')' {
        var lp: i64 = -1;
        for i in 3..t.len { if t[i] == '(' { lp = i; break; } }
        if lp < 0 { return 0, false; }
        let fname = t[3..lp];
        let args_s = trim_span(t[(lp + 1)..(t.len - 1)]);
        if fname == "vwap" {
            let off = pool.len;
            pool.resize(off + n, 0.0);
            eval_ta_vwap_into(bars, pool, off);
            return off, true;
        }
        if fname == "atr" {
            let p_f, pok = parse_simple_f64(args_s);
            if !pok { return 0, false; }
            let off = pool.len;
            pool.resize(off + n, 0.0);
            eval_ta_atr_into(bars, max(1, p_f as i64), pool, off);
            return off, true;
        }
        let comma = find_char_outside_parens(args_s, ',', 0);
        if comma < 0 { return 0, false; }
        let p_f, pok = parse_simple_f64(args_s[(comma + 1)..args_s.len]);
        if !pok { return 0, false; }
        let per = max(1, p_f as i64);
        let s_off, s_ok = eval_pine_expr(args_s[0..comma], bars, pool, depth_rem - 1);
        if !s_ok { return 0, false; }
        let ok = apply_ta_unary_in_place(fname, per, pool, s_off, n);
        return s_off, ok;
    }

    let off = pool.len;
    pool.resize(off + n, 0.0);
    let ok = eval_source_into(t, bars, pool, off);
    return off, ok;
}

fn eval_source_into(t: const u8[:], bars: const kt_model::OHLCV[:], pool: f64[>..]&, off: i64) -> bool {
    let n = bars.len;
    if t == "close"  { for i in 0..n { pool[off + i] = bars[i].close; } return true; }
    if t == "open"   { for i in 0..n { pool[off + i] = bars[i].open; } return true; }
    if t == "high"   { for i in 0..n { pool[off + i] = bars[i].high; } return true; }
    if t == "low"    { for i in 0..n { pool[off + i] = bars[i].low; } return true; }
    if t == "hl2"    { for i in 0..n { pool[off + i] = (bars[i].high + bars[i].low) * 0.5; } return true; }
    if t == "hlc3"   { for i in 0..n { pool[off + i] = (bars[i].high + bars[i].low + bars[i].close) / 3.0; } return true; }
    if t == "ohlc4"  { for i in 0..n { pool[off + i] = (bars[i].open + bars[i].high + bars[i].low + bars[i].close) * 0.25; } return true; }
    if t == "volume" { for i in 0..n { pool[off + i] = bars[i].volume; } return true; }
    let num, ok = parse_simple_f64(t);
    if ok {
        for i in 0..n { pool[off + i] = num; }
        return true;
    }
    false
}

fn eval_ta_vwap_into(bars: const kt_model::OHLCV[:], pool: f64[>..]&, off: i64) {
    var tmp: f64[>..] = [];
    kt_ind::ta_vwap(bars, tmp);
    for i in 0..tmp.len { pool[off + i] = tmp[i]; }
}

fn eval_ta_atr_into(bars: const kt_model::OHLCV[:], per: i64, pool: f64[>..]&, off: i64) {
    var tmp: f64[>..] = [];
    kt_ind::ta_atr(bars, per, tmp);
    for i in 0..tmp.len { pool[off + i] = tmp[i]; }
}

fn apply_ta_unary_in_place(fname: const u8[:], per: i64, pool: f64[>..]&, off: i64, n: i64) -> bool {
    var tmp: f64[>..] = [];
    let src = pool[off..(off + n)];
    if fname == "sma"          { kt_ind::ta_sma(src, per, tmp); }
    else if fname == "ema"     { kt_ind::ta_ema(src, per, tmp); }
    else if fname == "rma"     { kt_ind::ta_rma(src, per, tmp); }
    else if fname == "wma"     { kt_ind::ta_wma(src, per, tmp); }
    else if fname == "hma"     { kt_ind::ta_hma(src, per, tmp); }
    else if fname == "dema"    { kt_ind::ta_dema(src, per, tmp); }
    else if fname == "tema"    { kt_ind::ta_tema(src, per, tmp); }
    else if fname == "kama"    { kt_ind::ta_kama(src, per, tmp); }
    else if fname == "rsi"     { kt_ind::ta_rsi(src, per, tmp); }
    else if fname == "stdev"   { kt_ind::ta_stdev(src, per, tmp); }
    else if fname == "highest" { kt_ind::ta_highest(src, per, tmp); }
    else if fname == "lowest"  { kt_ind::ta_lowest(src, per, tmp); }
    else if fname == "linreg"  { kt_ind::ta_linreg(src, per, tmp); }
    else { return false; }
    for i in 0..n { pool[off + i] = tmp[i]; }
    true
}

// Run a Pine-subset script and populate IndicatorInstance outputs into `arena`.
// On syntax/semantic error, rolls back arena outputs and returns structured ScriptDiag!
fn run_pine_script(
    source: const u8[:],
    bars: const kt_model::OHLCV[:],
    inst: kt_model::IndicatorInstance&,
    arena: kt_model::IndicatorArena&,
) -> ScriptDiag {
    let saved_ser = arena.series.len;
    let saved_pts = arena.points.len;
    let saved_lvl = arena.levels.len;
    inst.series_start = saved_ser;
    inst.fill_start   = arena.fills.len;
    inst.level_start  = saved_lvl;
    inst.tint_start   = arena.tints.len;
    inst.trade_start  = arena.trades.len;
    inst.is_script = true;

    var line_num: i64 = 0;
    var pos: i64 = 0;
    var plot_count: i64 = 0;

    while pos < source.len {
        let start = pos;
        while pos < source.len && source[pos] != '\n' { pos += 1; }
        let line = trim_span(source[start..pos]);
        if pos < source.len { pos += 1; }
        line_num += 1;
        if line.len == 0 || starts_with(line, "//") { continue; }

        if starts_with(line, "indicator(") && line[line.len - 1] == ')' {
            let inner = line[10..(line.len - 1)];
            let c0 = find_char_outside_parens(inner, ',', 0);
            let title_raw = if c0 >= 0 { strip_quotes(inner[0..c0]) } else { strip_quotes(inner) };
            kt_model::copy_str64(inst.title, title_raw);
            kt_model::copy_str32(inst.short_title, title_raw);
            if c0 >= 0 {
                let rest = trim_span(inner[(c0 + 1)..inner.len]);
                if rest == "overlay=false" || rest == "overlay = false" {
                    inst.overlay = false;
                } else if rest == "overlay=true" || rest == "overlay = true" {
                    inst.overlay = true;
                }
            }
        } else if starts_with(line, "plot(") && line[line.len - 1] == ')' {
            let inner = line[5..(line.len - 1)];
            var pcol = kt_theme::categorical_at(plot_count);
            var plw: f32 = 1.8;
            var pname: u8[..48] = "";
            kt_model::copy_str48(pname, "Plot");

            // Split top-level comma arguments
            var seg_start: i64 = 0;
            var seg_idx: i64 = 0;
            var expr_slice: const u8[:] = inner[0..0];
            while seg_start <= inner.len {
                let cm = find_char_outside_parens(inner, ',', seg_start);
                let seg_end = if cm >= 0 { cm } else { inner.len };
                let seg = trim_span(inner[seg_start..seg_end]);
                if seg_idx == 0 {
                    expr_slice = seg;
                } else {
                    let eq = find_char_outside_parens(seg, '=', 0);
                    if eq > 0 {
                        let k = trim_span(seg[0..eq]);
                        let v = trim_span(seg[(eq + 1)..seg.len]);
                        if k == "color" { pcol = parse_pine_color(v, pcol); }
                        else if k == "title" { kt_model::copy_str48(pname, strip_quotes(v)); }
                        else if k == "linewidth" {
                            let fv, fok = parse_simple_f64(v);
                            if fok { plw = clamp(fv as f32, 1.0, 6.0); }
                        }
                    }
                }
                seg_idx += 1;
                if cm < 0 { break; }
                seg_start = cm + 1;
            }
            var pool: f64[>..] = [];
            let off, eok = eval_pine_expr(expr_slice, bars, pool, 16);
            if !eok {
                arena.series.resize(saved_ser);
                arena.points.resize(saved_pts);
                arena.levels.resize(saved_lvl);
                var d = ScriptDiag { ok: false, line_num: line_num, .. };
                d.message.append("invalid plot expression");
                return d;
            }
            kt_ind::arena_push_series(arena, pname[..], kt_model::PlotKind.Line, pcol, pcol, plw, pool[off..(off + bars.len)]);
            plot_count += 1;
        } else if starts_with(line, "hline(") && line[line.len - 1] == ')' {
            let inner = line[6..(line.len - 1)];
            let cm = find_char_outside_parens(inner, ',', 0);
            let val_s = if cm >= 0 { inner[0..cm] } else { inner };
            let lv_v, ok = parse_simple_f64(val_s);
            if !ok {
                arena.series.resize(saved_ser);
                arena.points.resize(saved_pts);
                arena.levels.resize(saved_lvl);
                var d = ScriptDiag { ok: false, line_num: line_num, .. };
                d.message.append("invalid hline numeric value");
                return d;
            }
            var lcol = kt_theme::with_alpha(kt_theme::col_neutral(), 0.6);
            if cm >= 0 {
                let rest = trim_span(inner[(cm + 1)..inner.len]);
                let eq = find_char_outside_parens(rest, '=', 0);
                if eq > 0 { lcol = parse_pine_color(rest[(eq + 1)..rest.len], lcol); }
            }
            kt_ind::arena_push_level(arena, lv_v, lcol, kt_model::LineStyle.Dashed, "");
        } else {
            arena.series.resize(saved_ser);
            arena.points.resize(saved_pts);
            arena.levels.resize(saved_lvl);
            var d = ScriptDiag { ok: false, line_num: line_num, .. };
            d.message.append("unsupported statement");
            return d;
        }
    }

    inst.series_len = arena.series.len - inst.series_start;
    inst.fill_len   = 0;
    inst.level_len  = arena.levels.len - inst.level_start;
    inst.tint_len   = 0;
    inst.trade_len  = 0;
    ScriptDiag { ok: true, line_num: 0, .. }
}
