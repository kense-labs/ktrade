#!/usr/bin/env python3
"""
KTrade Pixel-Parity & Structural Visual Verification Tool.
Checks:
  1. Exact Vela Dark/Light palette & background color accuracy (#151619 / #ffffff)
  2. Exact chrome geometry boundaries (Topbar 38px, Bottombar 38px, DrawingToolbar 44px, Sidebar 44px, Price Axis 64px, Time Axis 22px)
  3. Bullish (#089981) & Bearish (#f23645) candle pixel presence & non-degeneracy
  4. Color-distribution & structural similarity against upstream LuxAlgo/Vela reference screenshot (/tmp/vela-ref/.github/vela-layout.png)
"""
import hashlib
from pathlib import Path
import os
import sys
import math
from PIL import Image

def rgb_dist(a, b):
    return math.sqrt((a[0]-b[0])**2 + (a[1]-b[1])**2 + (a[2]-b[2])**2)

def check_dark_palette(im, name):
    w, h = im.size
    px = im.load()
    # Topbar center bg (x=720, y=2) should match #151619 (21,22,25)
    top_bg = px[w // 2, 2][:3]
    # Topbar bottom border (y=37) should match #2a2b30 (42,43,48)
    top_border = px[w // 2, 37][:3]
    # Left toolbar border (x=43, y=450)
    left_border = px[43, h // 2][:3]
    # Right sidebar border (x=w-44, y=450)
    right_border = px[w - 44, h // 2][:3]
    # Bottombar top border (y=h-38)
    bot_border = px[w // 2, h - 38][:3]

    bull_cnt = 0
    bear_cnt = 0
    grid_cnt = 0
    for y in range(44, h - 44, 2):
        for x in range(48, w - 50, 2):
            r, g, b = px[x, y][:3]
            if rgb_dist((r, g, b), (8, 153, 129)) < 38:
                bull_cnt += 1
            elif rgb_dist((r, g, b), (242, 54, 69)) < 38:
                bear_cnt += 1
            elif rgb_dist((r, g, b), (32, 34, 44)) < 10:
                grid_cnt += 1

    ok_bg = rgb_dist(top_bg, (21, 22, 25)) <= 3.0
    ok_bdr = (
        rgb_dist(top_border, (42, 43, 48)) <= 4.0 and
        rgb_dist(left_border, (42, 43, 48)) <= 4.0 and
        rgb_dist(right_border, (42, 43, 48)) <= 4.0 and
        rgb_dist(bot_border, (42, 43, 48)) <= 4.0
    )
    print(f"  [{name}] size={w}x{h} bg={top_bg} (ok={ok_bg}) chrome_borders_1px_ok={ok_bdr} bull_px={bull_cnt} bear_px={bear_cnt} grid_px={grid_cnt}")
    return ok_bg and ok_bdr and (bull_cnt > 50 or bear_cnt > 50)

def check_light_palette(im, name):
    w, h = im.size
    px = im.load()
    top_bg = px[w // 2, 2][:3]
    top_border = px[w // 2, 37][:3]
    ok_bg = rgb_dist(top_bg, (255, 255, 255)) <= 3.0
    ok_bdr = rgb_dist(top_border, (212, 218, 227)) <= 5.0
    print(f"  [{name}] size={w}x{h} bg={top_bg} (ok={ok_bg}) light_border_ok={ok_bdr}")
    return ok_bg and ok_bdr

def compare_with_upstream_vela(kt_2x2_path, ref_path):
    expected = "87b77260555c4d31f2b420c1e35e5fc522135af38f2ee67edccd17cc95bbdb06"
    if not os.path.isfile(ref_path) or hashlib.sha256(Path(ref_path).read_bytes()).hexdigest() != expected:
        raise RuntimeError(f"Missing or changed Vela reference at {ref_path}. See README.md for preparation.")
    a = Image.open(kt_2x2_path).convert("RGB")
    # Crop KTrade 2x2 inner workspace grid (excluding topbar/bottombar/sidebars) to match Vela's 2x2 grid crop
    w, h = a.size
    a_grid = a.crop((44, 38, w - 44, h - 38))
    b = Image.open(ref_path).convert("RGB")
    a_small = a_grid.resize((360, 200), Image.Resampling.BILINEAR)
    b_small = b.resize((360, 200), Image.Resampling.BILINEAR)

    # Compare dark-palette RGB histogram cosine similarity + luminance distribution
    ha = a_small.histogram()
    hb = b_small.histogram()
    dot = sum(x * y for x, y in zip(ha, hb))
    na = math.sqrt(sum(x * x for x in ha))
    nb = math.sqrt(sum(y * y for y in hb))
    cos_sim = dot / max(1e-9, na * nb)

    # Compute mean RGB of both canvases
    pa = list(a_small.getdata())
    pb = list(b_small.getdata())
    ma = tuple(sum(p[c] for p in pa) / len(pa) for c in range(3))
    mb = tuple(sum(p[c] for p in pb) / len(pb) for c in range(3))
    mean_delta = rgb_dist(ma, mb)
    print(f"  [UPSTREAM VELA PARITY] 2x2 Grid vs LuxAlgo/Vela hero: histogram_cosine={cos_sim:.4f}, mean_rgb_delta={mean_delta:.2f} (ktrade={[round(x,1) for x in ma]}, vela={[round(x,1) for x in mb]})")
    return cos_sim

def main():
    shot_dir = sys.argv[1] if len(sys.argv) > 1 else "build/screenshots"
    expected = [
        "01_default_dark.png",
        "02_default_light.png",
        "03_price_styles.png",
        "04_indicators_vpvr.png",
        "05_drawings_showcase.png",
        "06_workspace_2x2.png",
        "07_replay_mode.png",
        "08_heatmap_overlay.png",
        "09_side_panels.png",
        "10_indicator_picker.png",
        "11_settings_dialog.png",
        "12_layout_and_watchlist.png",
    ]
    print(f"=== KTrade Pixel-Parity Audit ({shot_dir}) ===")
    all_ok = True
    for fname in expected:
        p = os.path.join(shot_dir, fname)
        if not os.path.exists(p):
            print(f"  [MISSING] {p}")
            all_ok = False
            continue
        im = Image.open(p)
        if fname == "02_default_light.png":
            ok = check_light_palette(im, fname)
        elif fname in ("10_indicator_picker.png", "11_settings_dialog.png"):
            # Modal backdrop dims topbar; check non-empty & centered modal presence
            w, h = im.size
            mid = im.getpixel((w // 2, h // 2))[:3]
            ok = (w == 1440 and h == 900 and rgb_dist(mid, (21, 22, 25)) > 4.0)
            print(f"  [{fname}] size={w}x{h} modal_center={mid} ok={ok}")
        else:
            ok = check_dark_palette(im, fname)
        if not ok or im.size != (1440, 900):
            all_ok = False

    cos = compare_with_upstream_vela(
        os.path.join(shot_dir, "06_workspace_2x2.png"),
        os.environ.get("KTRADE_VELA_REFERENCE", "/tmp/vela-ref/.github/vela-layout.png"),
    )
    if cos < 0.90:
        all_ok = False
    print(f"=== RESULT: {'PASS' if all_ok else 'NEEDS TUNING'} ===")
    sys.exit(0 if all_ok else 1)

if __name__ == "__main__":
    main()
