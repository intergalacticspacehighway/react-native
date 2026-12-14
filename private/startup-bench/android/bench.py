#!/usr/bin/env python3
"""Interleaved cold-start bench on one Android device.

Each round launches every app once, in a rotated order. Each launch is a cold
process start (force-stop before), file caches warm, shader caches kept.
Per launch it records:
  ttid  - system TotalTime from `am start -W` (first frame drawn)
  ttfd  - system "Fully drawn" (app calls reportFullyDrawn in the pre-draw of the
          first frame with the full content)
  draw  - in-app: uptime of the first draw with the content, minus process start
  empty - in-app: number of draws before the content draw (0 = first frame is full)

usage: bench.py SERIAL OUT.jsonl ROUNDS pkg1 pkg2 ...
"""
import json, re, subprocess, sys, time

serial, out, rounds, pkgs = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4:]


def adb(*a, check=True):
    return subprocess.run(["adb", "-s", serial, *a], capture_output=True, text=True, check=check).stdout


def sh(cmd):
    return adb("shell", cmd)


def activity(pkg):
    lines = sh(f"cmd package resolve-activity --brief -c android.intent.category.LAUNCHER {pkg}").strip().splitlines()
    return lines[-1].strip()


def thermal():
    m = re.search(r"Thermal Status: (\d+)", sh("dumpsys thermalservice"))
    return int(m.group(1)) if m else -1


def parse_ms(s):
    m = re.match(r"\+(?:(\d+)s)?(\d+)ms", s)
    return int(m.group(1) or 0) * 1000 + int(m.group(2))


acts = {p: activity(p) for p in pkgs}
print(acts, flush=True)


def launch(pkg, rnd, linger=0.5):
    sh(f"am force-stop {pkg}")
    time.sleep(1.5)
    adb("logcat", "-c")
    t = sh(f"am start-activity -W -n {acts[pkg]}")
    m = re.search(r"TotalTime: (\d+)", t)
    ttid = int(m.group(1)) if m else None
    ttfd = draw = empty = None
    deadline = time.time() + 6
    while time.time() < deadline and (ttfd is None or draw is None):
        time.sleep(0.4)
        log = adb("logcat", "-d", "-s", "ActivityTaskManager:I", "SBENCH:I", "ActivityManager:I")
        for line in log.splitlines():
            if "Fully drawn" in line and pkg + "/" in line:
                ttfd = parse_ms(line.rsplit(": ", 1)[1].strip())
            m = re.search(r"content_draw_ms=(\d+) empty_draws=(\d+)", line)
            if m:
                draw, empty = int(m.group(1)), int(m.group(2))
    time.sleep(linger)
    sh(f"am force-stop {pkg}")
    return dict(pkg=pkg, round=rnd, ttid=ttid, ttfd=ttfd, draw=draw, empty=empty, thermal=thermal(), t=time.time())


sh("input keyevent KEYCODE_WAKEUP; setprop log.tag.SBENCH I; setprop log.tag.ActivityTaskManager I; logcat -G 1M")
with open(out, "a") as f:
    # Warm-up: two launches each, not recorded.
    # The first one lives 8 s so that HWUI saves its persistent shader cache (it saves a few
    # seconds after new shaders appear); short-lived launches alone never save it.
    for i in range(2):
        for p in pkgs:
            launch(p, -1, linger=8 if i == 0 else 0.5)
    for r in range(rounds):
        k = r % len(pkgs)
        order = pkgs[k:] + pkgs[:k]
        for p in order:
            rec = launch(p, r)
            f.write(json.dumps(rec) + "\n")
            f.flush()
            print(r, p.split(".", 3)[-1], rec["ttid"], rec["ttfd"], rec["draw"], rec["empty"], rec["thermal"], flush=True)
