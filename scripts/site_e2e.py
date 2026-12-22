#!/usr/bin/env python3
"""Exercise the compiled K website server, Chrome and the browser chart UI."""
from http.client import HTTPConnection
import os
from pathlib import Path
import re
import select
import socket
import subprocess
import sys

from playwright.sync_api import expect, sync_playwright

BIN = Path(sys.argv[1] if len(sys.argv) > 1 else "build/ktrade-site").resolve()
HOST = "127.0.0.1"
OUT = Path("build/site-e2e")


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def request(port, method, path, status):
    conn = HTTPConnection(HOST, port, timeout=10)
    try:
        conn.request(method, path)
        response = conn.getresponse()
        require(response.status == status, f"{method} {path}: expected {status}, got {response.status}")
        return response.getheader("Content-Type"), int(response.getheader("Content-Length")), response.read()
    finally:
        conn.close()


def check_http(port):
    with socket.create_connection((HOST, port), timeout=10) as split:
        split.sendall(b"GET /style")
        # A second connection must complete while the first header is partial.
        mime, length, doc = request(port, "GET", "/?lang=en", 200)
        require(mime.startswith("text/html") and doc == Path("website/index.html").read_bytes(),
                "Home page mismatch")
        split.sendall(b"s.css HTTP/1.1\r\nHost: localhost\r\n\r\n")
        with split.makefile("rb") as reader:
            raw = reader.read()
        require(raw.startswith(b"HTTP/1.1 200 OK") and raw.endswith(Path("website/styles.css").read_bytes()),
                "Split request lost its header prefix")
    _, head_length, empty = request(port, "HEAD", "/", 200)
    require(head_length == length == len(doc) and not empty, "HEAD has an incorrect entity length")
    require(request(port, "GET", "/en", 200)[2] == Path("website/en/index.html").read_bytes(), "English redirect")
    request(port, "GET", "/missing-page", 404)
    request(port, "POST", "/", 405)
    with socket.create_connection((HOST, port), timeout=10) as idle:
        with socket.create_connection((HOST, port), timeout=10) as oversized:
            oversized.sendall(b"GET / HTTP/1.1\r\nX-Testing: ".ljust(8192, b"a"))
            require(oversized.recv(512).startswith(b"HTTP/1.1 431 "), "Expected HTTP 431 at the header limit")
        require(idle.recv(1) == b"", "Idle connection did not expire")
    print(f"[PASS] HTTP 8 checks on {HOST}:{port}")


def check_browser(port):
    origin = f"http://{HOST}:{port}"
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(channel=os.environ.get("KTRADE_BROWSER", "chrome"), headless=True)
        try:
            for width, height in [(390, 844), (768, 1024), (1440, 900)]:
                page = browser.new_page(viewport={"width": width, "height": height}, reduced_motion="reduce")
                page.set_default_timeout(10000)
                errors = []
                page.on("pageerror", lambda error: errors.append(str(error)))
                page.on("response", lambda response: errors.append(f"{response.status} {response.url}")
                        if response.status >= 400 else None)
                page.goto(origin + "/?lang=zh&theme=light", wait_until="load")
                html = page.locator("html")
                expect(html).to_have_attribute("lang", "zh-CN")
                expect(page.locator("[data-cat-grid] .cat-item")).to_have_count(78)
                for theme in ["light", "dark"]:
                    if theme == "dark":
                        page.locator("[data-theme-toggle]").click()
                    expect(html).to_have_attribute("data-theme", theme)
                    layout = page.evaluate("() => [document.documentElement.scrollWidth, innerWidth]")
                    require(layout[0] <= layout[1], f"Horizontal overflow {layout} under {theme}")
                    page.screenshot(path=OUT / f"{width}-{theme}.png")
                page.locator("[data-lang-trigger]").click()
                page.locator('[data-site-lang="en"]').click()
                expect(html).to_have_attribute("lang", "en")
                expect(page.locator("[data-lang-label]")).to_have_text("EN")
                page.locator('[data-cat-mode="drawings"]').click()
                expect(page.locator("[data-cat-grid] .cat-item")).to_have_count(79)
                page.locator("[data-cat-search]").fill("Fib")
                count = page.locator("[data-cat-grid] .cat-item").count()
                require(0 < count < 79, f"Drawing filter returned {count}")
                page.locator("[data-cat-search-clear]").click()
                expect(page.locator("[data-cat-grid] .cat-item")).to_have_count(79)
                page.locator('[data-pine-tab="rsi_pane"]').click()
                expect(page.locator("[data-pine-code]")).to_contain_text("ta.rsi")
                canvas = page.locator("[data-kt-canvas]")
                canvas.scroll_into_view_if_needed()
                expect(canvas).to_be_visible()
                page.wait_for_function("""() => {
                    const c = document.querySelector('[data-kt-canvas]');
                    if (c.width === 0 || c.height === 0) return false;
                    const pixels = c.getContext('2d').getImageData(0, 0, c.width, c.height).data;
                    return new Set(new Uint32Array(pixels.buffer)).size > 20;
                }""")
                dropdown = page.locator('[data-kt-dd="symbol"]')
                dropdown.locator("[data-kt-dd-trigger]").click()
                dropdown.locator('[data-kt-opt="ETHUSDT"]').click()
                expect(dropdown.locator("[data-kt-dd-val]")).to_have_text("ETHUSDT")
                chart = page.locator("[data-kt-terminal]")
                initial = chart.get_attribute("data-chart-theme")
                page.locator('[data-kt-toggle="theme"]').click()
                expect(chart).to_have_attribute("data-chart-theme", "light" if initial == "dark" else "dark")
                page.locator('[data-kt-toggle="layout"]').click()
                expect(page.locator("[data-kt-layout-lbl]")).to_have_text("2×2")
                canvas.screenshot(path=OUT / f"{width}-chart.png")
                page.goto(origin + "/en/")
                page.wait_for_url(origin + "/?lang=en")
                expect(html).to_have_attribute("lang", "en")
                expect(html).to_have_attribute("data-theme", "dark")
                require(not errors, f"Browser errors: {errors}")
                print(f"[PASS] Chrome {width}x{height}: light/dark, zh/en, catalog, script and interactive chart")
                page.close()
        finally:
            browser.close()


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for arg in ["65536", "4200oops", "", "9" * 100]:
        res = subprocess.run([str(BIN), "--port", arg], capture_output=True, timeout=5)
        require(res.returncode == 2, f"Invalid port accepted: {arg}")
    process = subprocess.Popen([str(BIN), "--port", "0", "--dir", "website"],
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    try:
        require(select.select([process.stdout], [], [], 10)[0], "Website server startup timeout")
        startup = process.stdout.readline()
        match = re.search(r"http://127\.0\.0\.1:(\d+)/", startup)
        require(match and int(match[1]) > 0, f"No bound ephemeral port in {startup!r}")
        port = int(match[1])
        check_http(port)
        check_browser(port)
        require(process.poll() is None, "Server exited during E2E")
    finally:
        if process.poll() is None:
            process.terminate()
        try:
            status = process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()
            raise
        output = process.stdout.read()
        if output:
            print(output, file=sys.stderr)
    with socket.socket() as sock:
        sock.settimeout(1)
        require(sock.connect_ex((HOST, port)) != 0, "Website port still accepting connections")
    print(f"[PASS] 4 CLI rejections, pid {process.pid} reaped ({status}), port {port} released")


if __name__ == "__main__":
    main()
