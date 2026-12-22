// KTrade Data — Pure-K RFC 6455 + TLS 1.3 Real-Time WebSocket Kline Stream
// Uses K stdlib `net`, `tls`, and `net.ws` (zero external C/Rust/Node deps).
// Supports non-blocking polling, Ping/Pong keep-alive, and Binance Spot/Futures kline frames.

namespace kt_data;

import std;
import math;
import net;
import os;
import base64;
import tls;
import net.ws;
import src.core.model.ohlcv;
import .live_providers;

root struct WsKlineStream {
    sock:        i64 = -1,
    tls_conn:    tls::Conn = tls::Conn { .. },
    connected:   bool = false,
    recv_buf:    u8[>..] = [],
    symbol:      u8[..32] = "",
    timeframe:   u8[..16] = "1h",
    want_write:  bool = false,
    rx_frames:   i64 = 0,
    last_bar_ms: i64 = 0,
}

fn ws_stream_close(st: WsKlineStream&) {
    if st.connected && tls::conn_valid(st.tls_conn) {
        var cframe: u8[>..] = [];
        var mask: u8[4] = [0; 4];
        if random_bytes(mask[..]) {
            ws::encode_close(1000, "bye", true, mask, cframe);
            let _ = tls::write_some(st.tls_conn, cframe[..]);
        }
        tls::conn_close(st.tls_conn, false);
    }
    if st.sock >= 0 {
        net::close(st.sock);
    }
    st.sock = -1;
    st.tls_conn = tls::Conn { .. };
    st.connected = false;
    st.want_write = false;
    st.last_bar_ms = 0;
    st.rx_frames = 0;
    st.symbol.clear();
    st.timeframe.clear();
    st.recv_buf.clear();
}

fn append_lower_ascii(out: u8[>..]&, s: const u8[:]) {
    for ch in s {
        if ch >= 'A' && ch <= 'Z' { out.push(ch + 32); }
        else { out.push(ch); }
    }
}

fn ws_field_eq(value: const u8[:], lowercase: const u8[:]) -> bool {
    if value.len != lowercase.len { return false; }
    for i in 0..value.len {
        let b = value[i];
        let folded = if b >= 'A' && b <= 'Z' { b + 32 } else { b };
        if folded != lowercase[i] { return false; }
    }
    true
}

fn ws_valid_upgrade(header: const u8[:], expected_accept: const u8[:]) -> bool {
    let status, rows, ok = split_once(header, "\r\n");
    if !ok || !starts_with(status, "HTTP/1.1 101 ") { return false; }
    var protocol = false;
    var upgrade = false;
    var accepted = false;
    for row in split(rows, "\r\n") {
        if row.len == 0 { break; }
        let key, value, has_value = split_once(row, ':');
        if !has_value { return false; }
        if ws_field_eq(key, "upgrade") {
            if protocol || !ws_field_eq(trim(value), "websocket") { return false; }
            protocol = true;
        } else if ws_field_eq(key, "connection") {
            for word in split(value, ',') {
                if ws_field_eq(trim(word), "upgrade") { upgrade = true; }
            }
        } else if ws_field_eq(key, "sec-websocket-accept") {
            if accepted || trim(value) != expected_accept { return false; }
            accepted = true;
        } else if ws_field_eq(key, "sec-websocket-extensions") || ws_field_eq(key, "sec-websocket-protocol") {
            // No extensions or subprotocols were offered.
            return false;
        }
    }
    protocol && upgrade && accepted
}

fn find_header_end(buf: const u8[:]) -> i64 {
    if buf.len < 4 { return -1; }
    for i in 0..(buf.len - 3) {
        if buf[i] == '\r' && buf[i + 1] == '\n' && buf[i + 2] == '\r' && buf[i + 3] == '\n' {
            return i + 4;
        }
    }
    -1
}

// Nonblocking TLS may need to read or write additional records before
// returning application bytes. Bound retries by a single operation deadline.
fn ws_wait_tls(tc: tls::Conn, code: i64, deadline: i64) -> bool {
    if code != -2 && code != -3 { return false; }
    let remaining = deadline - clock_ns();
    if remaining <= 0 { return false; }
    let events: i32 = if code == -3 { 2 } else { 1 };
    let timeout = ((remaining + 999999) / 1000000) as i32;
    net::poll_multi(tc.sock, events, 0, 0, timeout) > 0
}

fn tls_write_all_ws(tc: tls::Conn, data: const u8[:]) -> bool {
    let deadline = clock_ns() + 4000000000;
    var off: i64 = 0;
    while off < data.len {
        let n = tls::write_some(tc, data[off..data.len]);
        if n <= 0 {
            if ws_wait_tls(tc, n, deadline) { continue; }
            return false;
        }
        off += n;
    }
    true
}

// Connect a real RFC 6455 WebSocket stream over TLS 1.3 to Binance Spot/Futures kline endpoint
fn ws_stream_connect(st: WsKlineStream&, symbol: const u8[:], tf: const u8[:]) -> bool {
    ws_stream_close(st);
    let is_futures = ends_with(symbol, ".P");
    let raw_sym: const u8[:] = if is_futures { symbol[0..(symbol.len - 2)] } else { symbol };
    if raw_sym.len == 0 || symbol.len > 32 || tf.len == 0 || tf.len > 16 { return false; }
    for ch in raw_sym {
        if !ascii::is_alnum(ch) && ch != '_' { return false; }
    }
    var nonce: u8[16] = [0; 16];
    if !random_bytes(nonce[..]) { return false; }
    let host: const u8[:] = if is_futures { "fstream.binance.com" } else { "data-stream.binance.vision" };
    let port: i32 = 443;
    let interval = kt_model::binance_interval(tf);

    let sock = net::connect_tcp(host, port, 4000);
    if sock < 0 { return false; }
    let _ = net::set_timeout(sock, 4000, 4000);
    let _ = net::set_nodelay(sock, true);

    let tc = tls::client_open(sock, host, "", "", "", true);
    if !tls::conn_valid(tc) {
        net::close(sock);
        return false;
    }
    if tls::handshake(tc, 4000) != 1 {
        tls::conn_close(tc, true);
        net::close(sock);
        return false;
    }

    // Build RFC 6455 opening HTTP/1.1 Upgrade request
    var ws_key: u8[>..] = [];
    base64::encode(ws_key, nonce[..]);
    var req: u8[>..] = [];
    req.append("GET /ws/");
    append_lower_ascii(req, raw_sym);
    req.append("@kline_");
    req.append(interval);
    req.append(" HTTP/1.1\r\nHost: ");
    req.append(host);
    req.append("\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: ");
    req.append(ws_key);
    req.append("\r\nSec-WebSocket-Version: 13\r\nUser-Agent: KTrade/0.1\r\n\r\n");

    if !tls_write_all_ws(tc, req[..]) {
        tls::conn_close(tc, true);
        net::close(sock);
        return false;
    }

    var hdr_buf: u8[>..] = [];
    var hdr_end: i64 = -1;
    let deadline = clock_ns() + 4000000000;
    while hdr_buf.len < 8192 && clock_ns() < deadline {
        let rn = tls::read_some(tc, hdr_buf, min(4096, 8192 - hdr_buf.len));
        if rn <= 0 {
            if ws_wait_tls(tc, rn, deadline) { continue; }
            break;
        }
        hdr_end = find_header_end(hdr_buf[..]);
        if hdr_end >= 0 { break; }
    }

    var expected_accept: u8[>..] = [];
    ws::accept_key(ws_key, expected_accept);
    if hdr_end < 0 || !ws_valid_upgrade(hdr_buf[0..hdr_end], expected_accept[..]) {
        tls::conn_close(tc, true);
        net::close(sock);
        return false;
    }

    st.sock = sock;
    st.tls_conn = tc;
    st.connected = true;
    st.symbol.clear(); st.symbol.append(symbol[0..min(symbol.len, 32)]);
    st.timeframe.clear(); st.timeframe.append(tf[0..min(tf.len, 16)]);
    st.recv_buf.clear();
    if hdr_end < hdr_buf.len {
        st.recv_buf.append(hdr_buf[hdr_end..hdr_buf.len]);
    }
    true
}

// Parse Binance kline WebSocket JSON payload:
// {"e":"kline","k":{"t":1700000000000,"o":"62000.5","h":"62500.0","l":"61900.0","c":"62300.0","v":"123.45","x":false}}
fn parse_binance_ws_kline(payload: const u8[:], bar_out: kt_model::OHLCV&, is_closed_out: bool&) -> bool {
    is_closed_out = false;
    // Locate nested `"k":{` object
    var kpos: i64 = -1;
    if payload.len >= 5 {
        for i in 0..(payload.len - 4) {
            if payload[i] == '"' && payload[i + 1] == 'k' && payload[i + 2] == '"' && payload[i + 3] == ':' && payload[i + 4] == '{' {
                kpos = i + 4;
                break;
            }
        }
    }
    if kpos < 0 { return false; }
    let sub = payload[kpos..payload.len];
    var v: u8[>..] = [];
    if !extract_json_field(sub, "t", v) { return false; }
    let t_ms, tok = parse_i64_span(v[..]);
    if !tok || t_ms <= 0 { return false; }

    if !extract_json_field(sub, "o", v) { return false; }
    let o, ook = parse_f64_span(v[..]);
    if !extract_json_field(sub, "h", v) { return false; }
    let h, hok = parse_f64_span(v[..]);
    if !extract_json_field(sub, "l", v) { return false; }
    let l, lok = parse_f64_span(v[..]);
    if !extract_json_field(sub, "c", v) { return false; }
    let c, cok = parse_f64_span(v[..]);
    if !extract_json_field(sub, "v", v) { return false; }
    let vol, vok = parse_f64_span(v[..]);
    if !ook || !hok || !lok || !cok || !vok { return false; }

    if extract_json_field(sub, "x", v) {
        if v.len >= 4 && v[0..4] == "true" { is_closed_out = true; }
    }
    let b = kt_model::OHLCV { time: t_ms, open: o, high: h, low: l, close: c, volume: vol };
    if !valid_candle(b) { return false; }
    bar_out = b;
    true
}

// Non-blocking poll for the next WebSocket kline tick.
// Returns: 1 = decoded kline in `bar_out`; 0 = no frame ready; -1 = disconnected/protocol error.
fn ws_stream_poll(st: WsKlineStream&, bar_out: kt_model::OHLCV&, is_closed_out: bool&) -> i32 {
    if !st.connected || st.sock < 0 || !tls::conn_valid(st.tls_conn) { return -1; }

    // Non-blocking read of any buffered/ready bytes
    let events: i32 = if st.want_write { 2 } else { 1 };
    if tls::pending(st.tls_conn) > 0 || net::poll_multi(st.sock, events, 0, 0, 0) > 0 {
        let rn = tls::read_some(st.tls_conn, st.recv_buf, 16384);
        st.want_write = rn == -3;
        if rn <= 0 && rn != -2 && rn != -3 {
            ws_stream_close(st);
            return -1;
        }
    }

    var frame = ws::Frame { .. };
    while st.recv_buf.len >= 2 {
        let rc = ws::decode_frame(st.recv_buf[..], 262144, frame);
        if rc == 0 { return 0; }
        if rc < 0 || frame.masked || !frame.fin {
            ws_stream_close(st);
            return -1;
        }
        // Shift remaining bytes in recv_buf
        let rem = st.recv_buf.len - frame.consumed;
        if rem > 0 {
            for i in 0..rem { st.recv_buf[i] = st.recv_buf[frame.consumed + i]; }
        }
        st.recv_buf.resize(rem);
        st.rx_frames += 1;

        if frame.opcode == ws::OP_PING {
            var pong: u8[>..] = [];
            var mask: u8[4] = [0; 4];
            if !random_bytes(mask[..]) { ws_stream_close(st); return -1; }
            ws::encode_frame(ws::OP_PONG, frame.payload[..], true, true, mask, pong);
            if !tls_write_all_ws(st.tls_conn, pong[..]) { ws_stream_close(st); return -1; }
            continue;
        }
        if frame.opcode == ws::OP_CLOSE {
            ws_stream_close(st);
            return -1;
        }
        if frame.opcode == ws::OP_TEXT {
            if parse_binance_ws_kline(frame.payload[..], bar_out, is_closed_out) {
                if bar_out.time >= st.last_bar_ms {
                    st.last_bar_ms = bar_out.time;
                    return 1;
                }
            }
        }
    }
    0
}
