"""Fork-only emulator scenario for fix/restore-legacy-storage (never in the PR).

Puts a 10.6.x-style library (boxes and downloads directly in app_flutter/)
on the emulator, opens it with the current release code (before), then with
the fix (after), and screenshots the library each time.
Usage: python3 scenario.py <before.apk> <after.apk> <fixture dir>
"""
import glob
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

PKG = "com.gokadzev.musify.debug"
SHOTS = "shots"
BEFORE, AFTER, FIXTURE = sys.argv[1:4]
os.makedirs(SHOTS, exist_ok=True)


def adb(*args, check=True, stdin=None):
    return subprocess.run(["adb", *args], check=check, capture_output=True,
                          text=stdin is None, stdin=stdin).stdout


def shot(name):
    with open(f"{SHOTS}/{name}.png", "wb") as f:
        f.write(subprocess.run(["adb", "exec-out", "screencap", "-p"], check=True, capture_output=True).stdout)
    print("screenshot", name, flush=True)


def nodes():
    adb("shell", "uiautomator", "dump", "/sdcard/ui.xml", check=False)
    raw = adb("exec-out", "cat", "/sdcard/ui.xml", check=False)
    try:
        return list(ET.fromstring(raw[raw.find("<"):]).iter("node"))
    except ET.ParseError:
        return []


def label(n):
    return (n.get("content-desc") or "") + "\n" + (n.get("text") or "")


def center(n):
    x1, y1, x2, y2 = map(int, re.findall(r"\d+", n.get("bounds")))
    return (x1 + x2) // 2, (y1 + y2) // 2


BLOCKERS = {"isn't responding": "Wait", "Check for Updates?": "No"}


def clear_blockers(ns):
    labels = [label(n) for n in ns]
    for trigger, answer in BLOCKERS.items():
        if any(trigger.lower() in l.lower() for l in labels):
            for n in ns:
                if label(n).strip().lower() == answer.lower():
                    adb("shell", "input", "tap", *map(str, center(n)))
                    time.sleep(1.5)
                    return True
    return False


def visible():
    return [label(n).strip() for n in nodes() if label(n).strip()]


def find(text, timeout=20):
    end = time.time() + timeout
    while time.time() < end:
        ns = nodes()
        if clear_blockers(ns):
            continue
        for n in ns:
            if text.lower() in label(n).lower():
                return n
        time.sleep(1)
    print("visible:", visible()[:60], flush=True)
    raise SystemExit(f"not found: {text}")


def tap(text, **kw):
    x, y = center(find(text, **kw))
    adb("shell", "input", "tap", str(x), str(y))
    time.sleep(2)


def as_app(cmd, stdin=None):
    return adb("exec-in" if stdin else "shell", "run-as", PKG, "sh", "-c", f"'{cmd}'", stdin=stdin)


def launch():
    adb("shell", "am", "force-stop", PKG)
    adb("shell", "monkey", "-p", PKG, "-c", "android.intent.category.LAUNCHER", "1")
    time.sleep(12)
    for _ in range(5):
        if not clear_blockers(nodes()):
            break


def library(prefix):
    tap("Library")
    time.sleep(2)
    print(prefix, "library:", visible()[:40], flush=True)
    shot(f"{prefix}-library")
    try:
        tap("Liked songs")
        time.sleep(2)
        print(prefix, "liked:", visible()[:40], flush=True)
        shot(f"{prefix}-liked-songs")
        adb("shell", "input", "keyevent", "4")
        time.sleep(1.5)
        tap("Offline songs")
        time.sleep(2)
        print(prefix, "offline:", visible()[:40], flush=True)
        shot(f"{prefix}-offline-songs")
        adb("shell", "input", "keyevent", "4")
    except SystemExit as e:
        print(prefix, "navigation stopped:", e, flush=True)


def files(prefix):
    print(prefix, "app_flutter:", as_app("ls -la app_flutter app_flutter/tracks app_flutter/Musify app_flutter/Musify/tracks"), flush=True)


# 1. A 10.6.x install: boxes and downloads directly in app_flutter/.
adb("install", "-r", "-g", BEFORE)
as_app("mkdir -p app_flutter/tracks")
for path in glob.glob(f"{FIXTURE}/*.hive"):
    with open(path, "rb") as f:
        as_app(f"cat > app_flutter/{os.path.basename(path)}", stdin=f)
for i in (1, 2, 3):
    with open(f"{FIXTURE}/tone.m4a", "rb") as f:
        as_app(f"cat > app_flutter/tracks/p9TestSong{i}.m4a", stdin=f)
files("legacy")

# 2. Update straight to the current release code: empty library.
launch()
library("before")
files("before")

# 3. Update to the fix: the library and downloads are back.
adb("install", "-r", "-g", AFTER)
launch()
library("after")
files("after")
