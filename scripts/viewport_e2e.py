#!/usr/bin/env python3
"""Launch the native GPU application and check fresh PNGs from both themes."""
import hashlib
from pathlib import Path
import re
import subprocess
import sys

from PIL import Image

from pixel_diff import check_dark_palette, check_light_palette, rgb_dist

BIN = Path(sys.argv[1] if len(sys.argv) > 1 else "build/ktrade").resolve()
OUT = Path("build/viewports")


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def run(args, code=0):
    res = subprocess.run([str(BIN), *args], capture_output=True, text=True, timeout=60)
    require(res.returncode == code, f"{args}: expected exit {code}, got {res.returncode} {res.stdout} {res.stderr}")
    return res.stdout


def capture(width, height, light, scene, symbol=None):
    name = f"{width}x{height}-{'light' if light else 'dark'}-{symbol or scene}"
    png = OUT / (name + ".png")
    png.unlink(missing_ok=True)
    args = ["--viewport", str(width), str(height), "--screenshot", scene, str(png)]
    if light:
        args.append("--light")
    if symbol:
        args += ["--live", symbol]
    log = run(args)
    require("ktrade smoke ok" in log, f"{name}: frame did not complete")
    if symbol:
        require(re.search(rf"live {re.escape(symbol)} (BINANCE|YAHOO|HYPERLIQUID|COINBASE|FRED|ECB FX) LIVE [1-9]\d+ bars", log), f"Bad live source: {log}")
        print(log.strip())
    with Image.open(png) as im:
        require(im.format == "PNG" and im.size == (width, height), f"{name}: unexpected image geometry")
        if scene == "settings":
            bg = (255, 255, 255) if light else (21, 22, 25)
            mid = im.getpixel((width // 2, height // 2))[:3]
            top = im.getpixel((width // 2, 2))[:3]
            # Light dialogs use the same white surface as the undimmed chart.
            surface = (255, 255, 255) if light else (34, 37, 46)
            backdrop = tuple(round(channel * 0.55) for channel in bg)
            require(rgb_dist(mid, surface) <= 3.0 and rgb_dist(top, backdrop) <= 3.0,
                    f"{name}: expected the overlay and 45% dimming, got {mid} and {top}")
            require(rgb_dist(mid, top) > 4.0 and rgb_dist(top, bg) > 4.0, f"{name}: missing dialog or backdrop")
            require((sum(mid) > 384) == light, f"{name}: dialog theme mismatch")
            print(f"  [{name}] dialog center={mid} backdrop={top}")
        else:
            check = check_light_palette if light else check_dark_palette
            require(check(im, name), f"{name}: palette or border regression")
        return hashlib.sha256(im.tobytes()).digest()


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    count = 0
    for width, height in [(1024, 720), (1440, 900), (1920, 1080)]:
        for light in [False, True]:
            scenes = [capture(width, height, light, scene)
                      for scene in ["default_dark", "workspace_2x2", "settings"]]
            require(len(set(scenes)) == 3, f"Preset ignored at {width}x{height}, light={light}")
            count += 3
    capture(1440, 900, False, "default_dark", "BTCUSDT")
    capture(1440, 900, False, "default_dark", "NVDA")
    failed = OUT / "should-not-exist.png"
    failed.unlink(missing_ok=True)
    invalid = [
        ["--viewport", "1023", "720"], ["--viewport", "1440", "721px"],
        ["--viewport", "3840", "2161"], ["--viewport", "9999999999999", "900"],
        ["--live", ""], ["--config", "x" * 257], ["--screenshot", "unknown", str(failed)],
        ["--unknown"], ["--live", "BTCUSDT", "--dump-matrix", str(OUT)],
    ]
    for args in invalid:
        run(["--smoke", *args], 2)
    run(["--live", "NONEXISTENT999USDT", "--screenshot", "default_dark", str(failed)], 1)
    require(not failed.exists(), "Failed capture published a PNG")
    print(f"[PASS] {count} themed native captures, 2 live captures (BTCUSDT+NVDA), {len(invalid) + 1} rejected commands")


if __name__ == "__main__":
    main()
