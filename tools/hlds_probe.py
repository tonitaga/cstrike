"""Probe HLDS on a given map for N seconds, then report fresh log delta.

Usage: python -X utf8 tools/hlds_probe.py [map] [seconds]
"""
import subprocess
import sys
import time
from pathlib import Path

root = Path(__file__).resolve().parents[1]
map_name = sys.argv[1] if len(sys.argv) > 1 else "de_dust2"
wait_seconds = int(sys.argv[2]) if len(sys.argv) > 2 else 20

logs = (root / "cstrike/addons/amxmodx/logs").glob("L*.log")
log = max(logs, key=lambda p: p.stat().st_mtime)
with log.open(encoding="utf-8", errors="ignore") as f:
    lines_before = sum(1 for _ in f)

proc = subprocess.Popen(
    [str(root / "hlds.exe"), "-console", "-game", "cstrike", "-noipx",
     "+port", "27017", "+map", map_name],
    cwd=str(root),
    creationflags=subprocess.CREATE_NEW_CONSOLE,
)

time.sleep(wait_seconds)
alive = proc.poll() is None
print("alive after %ds:" % wait_seconds, alive)
if alive:
    proc.kill()
    proc.wait()
else:
    print("exited with code:", proc.returncode)

dumps = sorted(root.glob("*.mdmp"), key=lambda p: p.stat().st_mtime, reverse=True)
if dumps and (time.time() - dumps[0].stat().st_mtime) < 60:
    print("NEW crash dump:", dumps[0].name)
else:
    print("no new crash dumps")

with log.open(encoding="utf-8", errors="ignore") as f:
    fresh = f.read().splitlines()[lines_before:]
print("--- fresh AMXX log lines (%s): %d ---" % (log.name, len(fresh)))
for line in fresh:
    print(line)
