"""Fork-only UI scenario for the Subsonic library (never part of the upstream PR).

Drives the debug APK on the CI emulator with adb + uiautomator and saves
screenshots to ./shots. Server: Navidrome on the runner, 10.0.2.2:4533.
Usage: python3 scenario.py <apk> <password>
"""
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

PKG = "com.gokadzev.musify.debug"
SHOTS = "shots"
APK, PASSWORD = sys.argv[1], sys.argv[2]
os.makedirs(SHOTS, exist_ok=True)
step = 0


def adb(*args, check=True):
    return subprocess.run(["adb", *args], check=check, capture_output=True, text=True).stdout


def shot(name):
    global step
    step += 1
    path = f"{SHOTS}/{step:02d}-{name}.png"
    with open(path, "wb") as f:
        f.write(subprocess.run(["adb", "exec-out", "screencap", "-p"], check=True, capture_output=True).stdout)
    print("screenshot", path, flush=True)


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


BLOCKERS = {"isn't responding": "Close app", "Check for Updates?": "No"}


def clear_blockers(ns):
    """Answers system ANR dialogs and the first-run update prompt."""
    labels = [label(n) for n in ns]
    for trigger, answer in BLOCKERS.items():
        if any(trigger.lower() in l.lower() for l in labels):
            for n in ns:
                if label(n).strip().lower() == answer.lower():
                    adb("shell", "input", "tap", *map(str, center(n)))
                    time.sleep(1.5)
                    return True
    return False


def find(text, timeout=20, scroll=False):
    if scroll:
        timeout = max(timeout, 60)
    end = time.time() + timeout
    while time.time() < end:
        ns = nodes()
        if clear_blockers(ns):
            continue
        for n in ns:
            if text.lower() in label(n).lower():
                return n
        if scroll:
            adb("shell", "input", "swipe", "540", "1600", "540", "1200", "600")
            time.sleep(1)
            continue
        time.sleep(1)
    dump_texts()
    raise SystemExit(f"not found: {text}")


def tap(text, **kw):
    x, y = center(find(text, **kw))
    adb("shell", "input", "tap", str(x), str(y))
    time.sleep(1.5)


def dump_texts():
    print("visible:", [label(n).strip() for n in nodes() if label(n).strip()][:60], flush=True)


def playback_state():
    out = adb("shell", "dumpsys", "media_session", check=False)
    m = re.findall(r"state=PlaybackState \{state=(\w+)", out)
    return m


time.sleep(30)  # let the freshly booted system settle (launcher ANRs otherwise)
adb("install", "-r", "-g", APK)
adb("shell", "monkey", "-p", PKG, "-c", "android.intent.category.LAUNCHER", "1")
time.sleep(12)
dump_texts()
for _ in range(5):
    if not clear_blockers(nodes()):
        break
dump_texts()

# 1. Connect from Settings.
tap("Settings")
tap("Music server", scroll=True)
shot("server-settings-empty")
fields = [n for n in nodes() if n.get("class") == "android.widget.EditText"]
assert len(fields) == 3, f"expected 3 fields, got {len(fields)}"
for field, value in zip(fields, ["http://10.0.2.2:4533", "admin", PASSWORD]):
    adb("shell", "input", "tap", *map(str, center(field)))
    time.sleep(0.5)
    adb("shell", "input", "text", value)
    time.sleep(0.5)
adb("shell", "input", "keyevent", "111")  # hide keyboard (ESC)
time.sleep(1)
shot("server-settings-filled")
tap("Connect")
find("Disconnect", timeout=30)
shot("server-settings-connected")

# 2. Browse from the Library tab.
adb("shell", "input", "keyevent", "4")
time.sleep(1)
tap("Library")
tap("Music server", scroll=True)
find("Night Packets", timeout=30)
time.sleep(3)  # cover art
shot("server-albums")
tap("Night Packets")
find("Handshake", timeout=30)
time.sleep(3)
shot("server-album")

# 3. Play.
tap("Handshake")
time.sleep(10)
shot("playing-mini-player")
states = playback_state()
print("media session states:", states, flush=True)
mini = max((n for n in nodes() if "handshake" in label(n).lower()), key=lambda n: center(n)[1])
adb("shell", "input", "tap", *map(str, center(mini)))  # mini player opens the full player
time.sleep(4)
shot("now-playing")
states = playback_state()
print("media session states:", states, flush=True)
if "PLAYING" not in states and "3" not in states:
    raise SystemExit("playback did not start")

# 4. Search (feat/subsonic-search only).
def search(query):
    box = next(n for n in nodes() if n.get("class") == "android.widget.EditText")
    adb("shell", "input", "tap", *map(str, center(box)))
    time.sleep(0.5)
    adb("shell", "input", "keyevent", "123")  # end of field
    for _ in range(20):
        adb("shell", "input", "keyevent", "67")  # backspace
    adb("shell", "input", "text", query)
    adb("shell", "input", "keyevent", "66")  # enter


if os.environ.get("P8_SEARCH") == "1":
    adb("shell", "input", "keyevent", "4")
    time.sleep(1.5)
    tap("Search")
    search("Night")
    find("Albums on your server", timeout=30)
    time.sleep(4)
    adb("shell", "input", "keyevent", "111")
    time.sleep(1)
    shot("search-album")
    search("Monitored")
    find("Songs on your server", timeout=30)
    time.sleep(4)
    adb("shell", "input", "keyevent", "111")
    time.sleep(1)
    shot("search-song")
    hit = max(
        (n for n in nodes() if "monitored" in label(n).lower() and n.get("class") != "android.widget.EditText"),
        key=lambda n: center(n)[1],
    )
    adb("shell", "input", "tap", *map(str, center(hit)))
    time.sleep(8)
    shot("search-song-playing")
    print("media session states:", playback_state(), flush=True)

print("SCENARIO OK", flush=True)
