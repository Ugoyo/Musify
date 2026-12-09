"""Fork-only UI scenario: play a song from a local file (never upstream).

Usage: python3 scenario.py <apk> <track.mp3>
Saves screenshots and uiautomator dumps to ./shots.
"""
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

PKG = "com.gokadzev.musify.debug"
SHOTS = "shots"
APK, TRACK = sys.argv[1], sys.argv[2]
NAME = os.path.basename(TRACK)
os.makedirs(SHOTS, exist_ok=True)
step = 0


def adb(*args, check=False):
    return subprocess.run(["adb", *args], check=check, capture_output=True, text=True).stdout


def shot(name):
    global step
    step += 1
    path = f"{SHOTS}/{step:02d}-{name}"
    with open(path + ".png", "wb") as f:
        f.write(subprocess.run(["adb", "exec-out", "screencap", "-p"], capture_output=True).stdout)
    adb("shell", "uiautomator", "dump", "/sdcard/ui.xml")
    with open(path + ".xml", "w") as f:
        f.write(adb("exec-out", "cat", "/sdcard/ui.xml"))
    print("screenshot", path, flush=True)


def nodes():
    adb("shell", "uiautomator", "dump", "/sdcard/ui.xml")
    raw = adb("exec-out", "cat", "/sdcard/ui.xml")
    try:
        return list(ET.fromstring(raw[raw.find("<"):]).iter("node"))
    except ET.ParseError:
        return []


def label(n):
    return (n.get("content-desc") or "") + "\n" + (n.get("text") or "")


def bounds(n):
    return list(map(int, re.findall(r"\d+", n.get("bounds"))))


def center(n):
    x1, y1, x2, y2 = bounds(n)
    return (x1 + x2) // 2, (y1 + y2) // 2


BLOCKERS = {"isn't responding": "Close app", "Check for Updates?": "No"}


def clear_blockers(ns):
    labels = [label(n).lower() for n in ns]
    for trigger, answer in BLOCKERS.items():
        if any(trigger.lower() in l for l in labels):
            for n in ns:
                if label(n).strip().lower() == answer.lower():
                    adb("shell", "input", "tap", *map(str, center(n)))
                    time.sleep(1.5)
                    return True
    return False


def find(text, timeout=20, scroll=False, last=False):
    end = time.time() + (max(timeout, 60) if scroll else timeout)
    while time.time() < end:
        ns = nodes()
        if clear_blockers(ns):
            continue
        hits = [n for n in ns if (label(n).strip().lower() == text[1:].lower()
                if text.startswith("=") else text.lower() in label(n).lower())]
        if hits:
            return hits[-1] if last else hits[0]
        if scroll:
            adb("shell", "input", "swipe", "540", "1600", "540", "1100", "600")
        time.sleep(1)
    print("visible:", [label(n).strip() for n in nodes() if label(n).strip()][:60], flush=True)
    raise LookupError(f"not found: {text}")


def tap(text, x=None, **kw):
    n = find(text, **kw)
    cx, cy = center(n)
    adb("shell", "input", "tap", str(x or cx), str(cy))
    time.sleep(2)


def media_state():
    return re.findall(r"state=PlaybackState \{state=(\w+)", adb("shell", "dumpsys", "media_session"))


failures = []


def settle():
    for _ in range(6):
        if not clear_blockers(nodes()):
            return
        time.sleep(2)


def run(name, fn):
    settle()
    try:
        fn()
    except Exception as e:  # keep going: later screenshots are still useful
        failures.append(f"{name}: {e}")
        print("FAILED", name, e, flush=True)
        shot(f"failed-{name}")


while adb("shell", "getprop", "sys.boot_completed").strip() != "1":
    time.sleep(2)
time.sleep(30)
adb("shell", "settings", "put", "global", "hide_error_dialogs", "1")
# CI emulator only: its launcher keeps raising ANR dialogs over the app.
adb("shell", "pm", "disable-user", "--user", "0", "com.google.android.apps.nexuslauncher")
adb("push", TRACK, f"/sdcard/Music/{NAME}")
adb("shell", "am", "broadcast", "-a", "android.intent.action.MEDIA_SCANNER_SCAN_FILE",
    "-d", f"file:///sdcard/Music/{NAME}")
adb("shell", "content", "call", "--uri", "content://media/none", "--method", "scan_volume", "--arg", "external_primary")
adb("install", "-r", "-g", APK)
adb("shell", "settings", "put", "system", "screen_off_timeout", "1800000")
adb("shell", "monkey", "-p", PKG, "-c", "android.intent.category.LAUNCHER", "1")
time.sleep(15)
for _ in range(5):
    if not clear_blockers(nodes()):
        break


def enable_local_files():
    tap("Tab 4 of 4")
    find("Show local files", scroll=True)
    tap("Show local files", x=980)
    shot("settings-local-files-on")


def import_track():
    adb("shell", "input", "keyevent", "4")
    time.sleep(2)
    tap("Tab 3 of 4")
    tap("Local files", scroll=True)
    tap("Add files")
    time.sleep(3)
    settle()
    shot("picker")
    try:
        target = find("Clair de Lune", timeout=8)
    except LookupError:
        tap("Show roots")
        shot("picker-roots")
        for root in ("sdk_gphone", "Android SDK", "Internal storage", "Audio"):
            try:
                tap(root, timeout=4)
                break
            except LookupError:
                pass
        try:
            tap("Music", timeout=6, last=True)
        except LookupError:
            pass
        target = find("Clair de Lune")
    # A plain tap opens the audio preview: long-press selects, then "Select".
    x, y = center(target)
    adb("shell", "input", "swipe", str(x), str(y), str(x), str(y), "1200")
    time.sleep(2)
    shot("picker-selected")
    tap("=Select", timeout=10)
    time.sleep(3)
    find("Debussy", timeout=20)
    time.sleep(2)
    shot("local-files-list")


def link_from_search():
    adb("shell", "input", "keyevent", "4")
    time.sleep(2)
    tap("Tab 2 of 4")
    field = [n for n in nodes() if n.get("class") == "android.widget.EditText"]
    adb("shell", "input", "tap", *map(str, center(field[0])))
    time.sleep(1)
    adb("shell", "input", "text", "clair%sde%slune%sdebussy")
    adb("shell", "input", "keyevent", "66")
    time.sleep(12)
    adb("shell", "input", "keyevent", "111")
    shot("search")
    tap("Show menu")
    shot("menu-play-from-local-file")
    tap("Play from a local file")
    time.sleep(2)
    shot("choose-local-file")
    tap("Debussy")
    time.sleep(0.5)
    shot("linked-toast")


def play_linked():
    time.sleep(3)
    ns = [n for n in nodes() if "clair de lune" in label(n).lower() and n.get("clickable") == "true"]
    target = ns[0] if ns else find("Clair de Lune")
    adb("shell", "input", "tap", *map(str, center(target)))
    time.sleep(10)
    print("media session states:", media_state(), flush=True)
    shot("playing-mini-player")
    nodes_now = nodes()
    mini = [n for n in nodes_now if "debussy" in label(n).lower() or "clair" in label(n).lower()]
    if mini:
        adb("shell", "input", "tap", *map(str, center(mini[-1])))
        time.sleep(3)
    shot("now-playing")
    print("media session states:", media_state(), flush=True)
    print(adb("logcat", "-d", "-s", "flutter"), flush=True)
    adb("shell", "input", "keyevent", "4")
    time.sleep(2)


def unlink_menu():
    tap("Show menu")
    shot("menu-stop-playing-from-local-file")
    tap("Stop playing from local file")
    time.sleep(0.5)
    shot("unlinked-toast")


run("enable", enable_local_files)
run("import", import_track)
run("link", link_from_search)
run("play", play_linked)
run("unlink", unlink_menu)
print("failures:", failures, flush=True)
