// KTrade Website — 100% Pure-K Static HTTP Server
// Serves ./website over TCP (default http://127.0.0.1:4173) with MIME typing and path traversal protection.

import std;
import os;
import net;
import time;

fn ends_with(s: const u8[:], suf: const u8[:]) -> bool {
    if suf.len > s.len { return false; }
    let off = s.len - suf.len;
    for i in 0..suf.len {
        if s[off + i] != suf[i] { return false; }
    }
    true
}

fn has_dotdot(p: const u8[:]) -> bool {
    if p.len < 2 { return false; }
    for i in 0..(p.len - 1) {
        if p[i] == '.' && p[i + 1] == '.' { return true; }
    }
    false
}

fn mime_for(path: const u8[:]) -> const u8[:] {
    if ends_with(path, ".html") { return "text/html; charset=utf-8"; }
    if ends_with(path, ".css")  { return "text/css; charset=utf-8"; }
    if ends_with(path, ".js")   { return "application/javascript; charset=utf-8"; }
    if ends_with(path, ".svg")  { return "image/svg+xml"; }
    if ends_with(path, ".png")  { return "image/png"; }
    if ends_with(path, ".jpg")  { return "image/jpeg"; }
    if ends_with(path, ".ttf")  { return "font/ttf"; }
    if ends_with(path, ".ico")  { return "image/x-icon"; }
    if ends_with(path, ".json") { return "application/json; charset=utf-8"; }
    "application/octet-stream"
}

fn send_all(fd: i64, data: const u8[:]) {
    var off: i64 = 0;
    while off < data.len {
        let n = net::write(fd, data[off..data.len]);
        if n <= 0 { break; }
        off += n;
    }
}

fn send_response(fd: i64, status: const u8[:], mime: const u8[:], body: const u8[:]) {
    var hdr: u8[>..] = [];
    hdr.append("HTTP/1.1 ");
    hdr.append(status);
    hdr.append("\r\nContent-Type: ");
    hdr.append(mime);
    hdr.append("\r\nContent-Length: ");
    format(hdr, body.len);
    hdr.append("\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n");
    send_all(fd, hdr[..]);
    if body.len > 0 { send_all(fd, body); }
}

fn parse_req_path(req: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var i: i64 = 0;
    while i < req.len && req[i] != ' ' { i += 1; }
    if i >= req.len { return false; }
    i += 1;
    let start = i;
    while i < req.len && req[i] != ' ' && req[i] != '?' && req[i] != '\r' && req[i] != '\n' {
        i += 1;
    }
    if i <= start { return false; }
    out.append(req[start..i]);
    true
}

fn main() {
    let argv = args();
    var port: i32 = 4173;
    var root_dir: u8[..256] = [];
    root_dir.append("website");

    var i: i64 = 1;
    while i < argv.len {
        if argv[i] == "--port" && i + 1 < argv.len {
            var p: i64 = 0;
            for ch in argv[i + 1] {
                if ch >= '0' && ch <= '9' { p = p * 10 + (ch - '0'); }
            }
            if p > 0 && p < 65536 { port = p as i32; }
            i += 2;
        } else if argv[i] == "--dir" && i + 1 < argv.len {
            root_dir.clear();
            root_dir.append(argv[i + 1]);
            i += 2;
        } else {
            i += 1;
        }
    }

    let listener = net::listen_tcp("127.0.0.1", port);
    if listener < 0 {
        write_stdout(str("ktrade-site: failed to bind 127.0.0.1:", port, "\n"));
        exit(1);
    }
    defer net::close(listener);
    write_stdout(str("KTrade website serving http://127.0.0.1:", port, "/ (root: ", root_dir[..], ")\n"));

    var req_buf: u8[>..] = [];
    var req_path: u8[>..] = [];
    var fs_path: u8[>..] = [];
    var body: u8[>..] = [];

    // Non-blocking connection pool so browser speculative/idle preconnect sockets never stall active requests
    var conns: i64[>..] = [];
    var conn_ts: i64[>..] = [];

    loop {
        // Wait up to 40ms when idle, or 4ms when polling active sockets; drain burst accepts immediately
        let wait_ms: i32 = if conns.len == 0 { 40 } else { 4 };
        let c0 = net::accept(listener, wait_ms);
        let now_ms = time::monotonic_ns() / 1000000;
        if c0 >= 0 {
            let _ = net::set_timeout(c0, 500, 5000);
            let _ = net::set_nodelay(c0, true);
            conns.push(c0);
            conn_ts.push(now_ms);
            for _ in 0..15 {
                if conns.len >= 64 { break; }
                let cx = net::accept(listener, 0);
                if cx < 0 { break; }
                let _ = net::set_timeout(cx, 500, 5000);
                let _ = net::set_nodelay(cx, true);
                conns.push(cx);
                conn_ts.push(now_ms);
            }
        }

        var idx: i64 = 0;
        while idx < conns.len {
            let fd = conns[idx];
            let ready = net::poll_read(fd, 0);
            let expired = (now_ms - conn_ts[idx]) > 2500;
            if ready > 0 {
                req_buf.clear();
                let nr = net::read(fd, req_buf, 8192);
                if nr > 0 && parse_req_path(req_buf[..], req_path) {
                    if has_dotdot(req_path[..]) {
                        send_response(fd, "403 Forbidden", "text/plain; charset=utf-8", "Forbidden");
                    } else {
                        fs_path.clear();
                        fs_path.append(root_dir[..]);
                        if req_path.len == 0 || req_path[..] == "/" {
                            fs_path.append("/index.html");
                        } else if ends_with(req_path[..], "/") {
                            fs_path.append(req_path[..]);
                            fs_path.append("index.html");
                        } else {
                            fs_path.append(req_path[..]);
                        }

                        if file_exists(fs_path[..]) {
                            body.clear();
                            if read_file(fs_path[..], body) {
                                send_response(fd, "200 OK", mime_for(fs_path[..]), body[..]);
                            } else {
                                send_response(fd, "500 Internal Server Error", "text/plain; charset=utf-8", "Read error");
                            }
                        } else {
                            // Directory fallback (e.g. /en -> /en/index.html)
                            fs_path.append("/index.html");
                            if file_exists(fs_path[..]) {
                                body.clear();
                                let _ = read_file(fs_path[..], body);
                                send_response(fd, "200 OK", "text/html; charset=utf-8", body[..]);
                            } else {
                                send_response(fd, "404 Not Found", "text/plain; charset=utf-8", "Not Found");
                            }
                        }
                    }
                }
                net::close(fd);
                let last = conns.len - 1;
                conns[idx] = conns[last];
                conn_ts[idx] = conn_ts[last];
                conns.pop();
                conn_ts.pop();
            } else if ready < 0 || expired {
                net::close(fd);
                let last = conns.len - 1;
                conns[idx] = conns[last];
                conn_ts[idx] = conn_ts[last];
                conns.pop();
                conn_ts.pop();
            } else {
                idx += 1;
            }
        }
    }
}
