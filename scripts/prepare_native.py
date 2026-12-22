#!/usr/bin/env python3
"""Populate locked K and k-gfx FetchContent caches before offline compilation."""
import os
from pathlib import Path
import re
import shlex
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def run(*args, **kwargs):
    return subprocess.run(args, cwd=ROOT, check=True, text=True, **kwargs)


def main():
    home = Path(os.environ.get("K_HOME", "~/.klang")).expanduser().resolve()
    rows = [line.split("\t") for line in (ROOT / "k.lock").read_text().splitlines()
            if line.startswith("git\tgfx\t")]
    if (len(rows) != 1 or rows[0][2] != "https://github.com/kense-labs/k-gfx"
            or not re.fullmatch("[0-9a-f]{40}", rows[0][4])):
        raise RuntimeError("Expected one locked kense-labs/k-gfx revision")
    gfx = home / "pkg/github.com/kense-labs/k-gfx" / rows[0][4][:12]
    if not (gfx / "CMakeLists.txt").is_file():
        raise RuntimeError(f"Locked k-gfx package missing at {gfx}")
    dry = (ROOT / "build/native-plan.log").read_text()
    # Use the compiler's per-toolchain native cache key. Only the declared
    # FetchContent downloads are prepared here. No printed command is executed.
    dirs = [arg.split("=", 1)[1] for line in dry.splitlines()
            if "-DFETCHCONTENT_FULLY_DISCONNECTED=ON" in line
            for arg in shlex.split(line) if arg.startswith("-DFETCHCONTENT_BASE_DIR=")]
    if len(dirs) != 1:
        raise RuntimeError(f"Expected one disconnected native dependency path\n{dry}")
    deps = Path(dirs[0]).resolve()
    if deps.parent.parent != home / "build/native" or deps.name != "dependencies":
        raise RuntimeError(f"Unexpected native cache directory {deps}")
    with tempfile.TemporaryDirectory(prefix="ktrade-gfx-") as tmp:
        run("cmake", "-S", gfx, "-B", tmp, "-G", "Ninja", "-DCMAKE_BUILD_TYPE=Release",
            f"-DFETCHCONTENT_BASE_DIR={deps}")
    print(f"[PASS] Native dependencies prepared in {deps}")


if __name__ == "__main__":
    main()
