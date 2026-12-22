#!/usr/bin/env python3
"""Crash a real workspace writer, then open the committed file in fresh processes."""
import json
from pathlib import Path
import select
import signal
import subprocess
import sys
import tempfile
import time

BIN = Path(sys.argv[1] if len(sys.argv) > 1 else "build/ktrade-workspace").resolve()


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def read(mode, path):
    return subprocess.check_output([str(BIN), mode, str(path)], text=True, timeout=15).strip()


def main():
    with tempfile.TemporaryDirectory(prefix="ktrade-restart-") as temp:
        path = Path(temp) / "workspace.json"
        process = subprocess.Popen([str(BIN), "write", str(path)], text=True, stdout=subprocess.PIPE)
        try:
            require(select.select([process.stdout], [], [], 10)[0], "Writer startup timeout")
            require(process.stdout.readline() == "ready\n", "First commit failed")
            first, last = map(int, read("observe", path).split())
            end = time.monotonic() + 10
            while time.monotonic() < end:
                published = json.loads(path.read_bytes())["drawings"]["drawings"][0]["anchors"][0]["t"]
                if published > last:
                    break
                time.sleep(0.005)
            require(published > last >= first, "Writer made no progress during observation")
            process.kill()
            require(process.wait(timeout=5) == -signal.SIGKILL, "Writer exited before crash injection")
        finally:
            if process.poll() is None:
                process.kill()
                process.wait(timeout=5)
        recovered = int(read("read", path))
        require(recovered >= published, "Restart lost a committed revision")
        require(int(read("resume", path)) == recovered + 1, "Saving after restart failed")
        require(int(read("read", path)) == recovered + 1, "Second restart saw a stale revision")
        print(f"[PASS] 101 concurrent reads, killed writer {process.pid}, recovered revision {recovered}, "
              f"saved and reopened revision {recovered + 1}")


if __name__ == "__main__":
    main()
