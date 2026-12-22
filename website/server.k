// KTrade Website — 100% Pure-K Static HTTP Server
// Serves ./website over TCP (default http://127.0.0.1:4173) with MIME typing and path traversal protection.

import std;
import os;
import net;
import http.server;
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

const MAX_CONNECTIONS: i64 = 64;
const MAX_HEADER_BYTES: i64 = 8192;
const HEADER_TIMEOUT_MS: i64 = 2500;

struct Connection {
    fd: i64 = 0,
    started_ms: i64 = 0,
    header: u8[..8192] = "",
}

fn send_response(fd: i64, status: const u8[:], mime: const u8[:], body: const u8[:], head: bool = false) {
    var hdr: u8[>..] = [];
    hdr.append("HTTP/1.1 ");
    hdr.append(status);
    hdr.append("\r\nContent-Type: ");
    hdr.append(mime);
    hdr.append("\r\nContent-Length: ");
    format(hdr, body.len);
    if status == "405 Method Not Allowed" { hdr.append("\r\nAllow: GET, HEAD"); }
    hdr.append("\r\nCache-Control: no-cache\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n");
    if !net::write_all(fd, hdr[..]) { return; }
    if !head && body.len > 0 { let _ = net::write_all(fd, body); }
}

fn serve_request(fd: i64, root_dir: const u8[:], req: const http_server::Request&) {
    let head = req.method[..] == "HEAD";
    let plain = "text/plain; charset=utf-8";
    if !head && req.method[..] != "GET" {
        send_response(fd, "405 Method Not Allowed", plain, "Method Not Allowed");
        return;
    }
    if req.path.len == 0 || req.path[0] != '/' || has_dotdot(req.path[..]) {
        send_response(fd, "403 Forbidden", plain, "Forbidden", head);
        return;
    }
    for c in req.path {
        if c <= 32 || c == 127 || c == '\\' {
            send_response(fd, "400 Bad Request", plain, "Bad Request", head);
            return;
        }
    }
    var path: u8[>..] = [];
    path.append(root_dir);
    path.append(req.path[..]);
    if ends_with(path[..], "/") { path.append("index.html"); }
    else if is_dir(path[..]) { path.append("/index.html"); }
    var resolved: u8[>..] = [];
    if !realpath(path[..], resolved) || stat_kind(resolved[..], false) != 1 {
        send_response(fd, "404 Not Found", plain, "Not Found", head);
        return;
    }
    if resolved.len <= root_dir.len || resolved[0..root_dir.len] != root_dir ||
       (root_dir[..] != "/" && resolved[root_dir.len] != '/') {
        send_response(fd, "403 Forbidden", plain, "Forbidden", head);
        return;
    }
    var body: u8[>..] = [];
    if !read_file(resolved[..], body) {
        send_response(fd, "500 Internal Server Error", plain, "Read error", head);
        return;
    }
    send_response(fd, "200 OK", mime_for(resolved[..]), body[..], head);
}

fn parse_port(arg: const u8[:]) -> i32 {
    if arg.len == 0 || arg.len > 5 { return -1; }
    var p: i64 = 0;
    for ch in arg {
        if ch < '0' || ch > '9' { return -1; }
        p = p * 10 + (ch - '0');
    }
    if p > 65535 { return -1; }
    p as i32
}

fn main() {
    let argv = args();
    var port: i32 = 4173;
    var directory: u8[>..] = [];
    directory.append("website");
    var i: i64 = 1;
    while i < argv.len {
        if argv[i] == "--port" && i + 1 < argv.len {
            port = parse_port(argv[i + 1]);
            if port < 0 { write_stdout("ktrade-site: invalid port\n"); exit(2); }
        } else if argv[i] == "--dir" && i + 1 < argv.len {
            directory.clear();
            directory.append(argv[i + 1]);
        } else {
            write_stdout("ktrade-site: expected --port PORT or --dir DIRECTORY\n");
            exit(2);
        }
        i += 2;
    }
    var root_dir: u8[>..] = [];
    if !realpath(directory[..], root_dir) || !is_dir(root_dir[..]) {
        write_stdout("ktrade-site: cannot open website directory\n");
        exit(2);
    }

    let listener = net::listen_tcp("127.0.0.1", port);
    if listener < 0 {
        write_stdout(str("ktrade-site: failed to bind 127.0.0.1:", port, "\n"));
        exit(1);
    }
    defer net::close(listener);
    let bound_port = net::local_port(listener);
    write_stdout(str("KTrade website serving http://127.0.0.1:", bound_port, "/ (root: ", root_dir[..], ")\n"));

    // Each connection keeps its own partial header. An idle browser preconnect
    // cannot block the next client or extend the absolute header deadline.
    var conns: Connection[>..] = [];
    var chunk: u8[>..] = [];
    var req = http_server::Request { .. };
    loop {
        let wait_ms: i32 = if conns.len == 0 { 40 } else { 4 };
        if conns.len == MAX_CONNECTIONS { let _ = net::poll_read(conns[0].fd, 4); }
        for slot in 0..16 {
            if conns.len >= MAX_CONNECTIONS { break; }
            let fd = net::accept(listener, if slot == 0 { wait_ms } else { 0 });
            if fd <= 0 { break; }
            if !net::set_timeout(fd, 500, 5000) { net::close(fd); continue; }
            let _ = net::set_nodelay(fd, true);
            conns.push(Connection { fd: fd, started_ms: time::monotonic_ns() / 1000000, .. });
        }

        var idx: i64 = 0;
        while idx < conns.len {
            let fd = conns[idx].fd;
            let expired = time::monotonic_ns() / 1000000 - conns[idx].started_ms >= HEADER_TIMEOUT_MS;
            if !expired {
                chunk.clear();
                let nr = net::read_some(fd, chunk, MAX_HEADER_BYTES - conns[idx].header.len);
                if nr == -2 { idx += 1; continue; }
                if nr > 0 {
                    conns[idx].header.append(chunk[..]);
                    let rc = http_server::parse_request(conns[idx].header[..], req, MAX_HEADER_BYTES, 0);
                    if rc == 0 && conns[idx].header.len < MAX_HEADER_BYTES { idx += 1; continue; }
                    if rc == 1 {
                        serve_request(fd, root_dir[..], req);
                    } else if rc == 0 {
                        send_response(fd, "431 Request Header Fields Too Large", "text/plain", "Header too large");
                    } else {
                        send_response(fd, "400 Bad Request", "text/plain", "Bad Request");
                    }
                }
            }
            net::close(fd);
            conns[idx] = conns[conns.len - 1];
            conns.pop();
        }
    }
}
