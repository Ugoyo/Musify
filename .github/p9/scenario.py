"""Fork-only emulator scenario for feat/auto-backup (never in the PR).

Seeds a library, turns automatic backup on with the system folder picker,
backs up, wipes the library, then restores it from the backup folder.
Usage: python3 scenario.py <apk> <fixture dir>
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
APK, FIXTURE = sys.argv[1:3]
os.makedirs(SHOTS, exist_ok=True)


def adb(*args, check=True, stdin=None):
    r = subprocess.run(["adb", *args], capture_output=True, text=stdin is None, stdin=stdin)
    if check and r.returncode != 0:
        raise SystemExit(f"adb {args} failed: {r.stdout} {r.stderr}")
    return r.stdout


def push_as_app(local, remote):
    """Copies a file into the app's private folder through /data/local/tmp."""
    tmp = "/data/local/tmp/" + os.path.basename(remote)
    adb("push", local, tmp)
    adb("shell", "chmod", "644", tmp)
    adb("shell", "run-as", PKG, "cp", tmp, remote)
    adb("shell", "rm", tmp)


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


BLOCKERS = {"isn't responding": "Close app", "Check for Updates?": "No", "Allow Musify DEBUG to access files": "Allow"}


def clear_blockers(ns):
    labels = [label(n) for n in ns]
    for trigger, answer in BLOCKERS.items():
        if any(trigger.lower() in l.lower() for l in labels):
            for n in ns:
                if label(n).strip().lower() == answer.lower() and "?" not in label(n):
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
    fail_report(text)
    raise SystemExit(f"not found: {text}")


def find_exact(text, timeout=20):
    end = time.time() + timeout
    while time.time() < end:
        for n in nodes():
            if label(n).strip() == text:
                return n
        time.sleep(1)
    print("visible:", visible()[:60], flush=True)
    fail_report(text)
    raise SystemExit(f"not found: {text}")


def fail_report(text):
    shot("zz-fail-" + re.sub(r"\W+", "-", text))
    log = adb("logcat", "-d", "-t", "400", check=False)
    print("logcat:", chr(10).join(l for l in log.splitlines() if "flutter" in l or "AndroidRuntime" in l or "ANR" in l or "musify" in l.lower())[-6000:], flush=True)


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


def scroll_to(text, tries=6):
    for _ in range(tries):
        ns = nodes()
        if clear_blockers(ns):
            ns = nodes()
        for n in ns:
            if text.lower() in label(n).lower():
                return n
        adb("shell", "input", "swipe", "540", "1800", "540", "900", "400")
        time.sleep(1)
    return find(text)


def liked(name, expect):
    """Opens Liked songs, screenshots it and checks the fixture song is (not) there."""
    tap("Tab 3 of 4")
    tap("Liked songs")
    time.sleep(2)
    present = any("Night Packets" in label(n) for n in nodes())
    shot(name)
    print(name, "Night Packets visible:", present, flush=True)
    adb("shell", "input", "keyevent", "4")
    time.sleep(1.5)
    if present != expect:
        raise SystemExit(f"{name}: expected Night Packets visible={expect}")


def tap_node(n):
    adb("shell", "input", "tap", *map(str, center(n)))
    time.sleep(2)


def open_backup_page():
    tap("Settings")
    tap_node(scroll_to("Automatic backup"))


adb("shell", "settings", "put", "global", "hide_error_dialogs", "1", check=False)

# 1. A library on the device, written before the first start.
adb("install", "-r", "-g", APK)
as_app("mkdir -p app_flutter/Musify")
for path in glob.glob(f"{FIXTURE}/*.hive"):
    push_as_app(path, f"app_flutter/Musify/{os.path.basename(path)}")
adb("shell", "mkdir", "-p", "/sdcard/Documents/MusifyBackups")
launch()
liked("01-liked-songs", True)

# 2. Settings > Automatic backup, turned on with the system folder picker.
open_backup_page()
shot("02-backup-page-off")
tap("Back up automatically")
time.sleep(3)
print("picker:", visible()[:40], flush=True)
shot("03-system-folder-picker")
# DocumentsUI: open Documents > MusifyBackups, then use it.
for step in ["Documents", "MusifyBackups"]:
    try:
        tap(step, timeout=10)
    except SystemExit:
        # The drawer may hide the roots: open it and try again.
        adb("shell", "input", "tap", "70", "150")
        time.sleep(1.5)
        tap(step, timeout=10)
shot("04-picker-folder")
tap("Use this folder")
tap_node(find_exact("ALLOW"))
time.sleep(4)
print("after pick:", visible()[:40], flush=True)
shot("05-backup-on")
tap("Back up now")
time.sleep(6)
shot("06-backed-up")
print("files:", adb("shell", "ls", "-la", "/sdcard/Documents/MusifyBackups"), flush=True)

# 3. Encryption: set a password and back up again.
tap("Protect with a password")
for i in range(2):
    # Re-read the fields: the keyboard moves the dialog.
    fields = [n for n in nodes() if n.get("class") == "android.widget.EditText"]
    print("password fields:", len(fields), flush=True)
    tap_node(fields[i])
    adb("shell", "input", "text", "p9secret")
time.sleep(1)
shot("07-password")
tap_node(find_exact("Confirm"))
time.sleep(10)
print("after password:", visible()[:30], flush=True)
tap("Back up now")
time.sleep(8)
adb("shell", "input", "keyevent", "4")
time.sleep(1)
adb("shell", "input", "keyevent", "4")
time.sleep(1)
open_backup_page()
adb("shell", "input", "swipe", "540", "1800", "540", "600", "400")
time.sleep(2)
shot("08-backups-listed")
print("files:", adb("shell", "ls", "-la", "/sdcard/Documents/MusifyBackups"), flush=True)

# 4. Lose the library, then restore the encrypted backup.
adb("shell", "am", "force-stop", PKG)
as_app("rm -f app_flutter/Musify/user.hive app_flutter/Musify/user.lock")
launch()
liked("09-liked-songs-lost", False)
open_backup_page()
adb("shell", "input", "swipe", "540", "1800", "540", "600", "400")
time.sleep(2)
backups = [n for n in nodes() if "musify-backup-" in label(n)]
print("backups:", [label(n) for n in backups], flush=True)
tap_node(backups[0])
time.sleep(2)
shot("10-password-prompt")
fields = [n for n in nodes() if n.get("class") == "android.widget.EditText"]
tap_node(fields[0])
adb("shell", "input", "text", "p9secret")
time.sleep(1)
tap("Confirm")
time.sleep(10)
shot("11-what-to-restore")
tap_node(find_exact("Restore"))
time.sleep(5)
shot("12-restored")
adb("shell", "input", "keyevent", "4")
time.sleep(1)
adb("shell", "input", "keyevent", "4")
time.sleep(1)
liked("13-liked-songs-back", True)
print("SCENARIO OK", flush=True)
