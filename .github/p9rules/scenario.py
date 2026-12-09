"""Fork-only check for fix/backup-rules-path (never in the PR).

Installs a build, lets it create its boxes, runs Android's backup with the
local transport and lists the Hive files the backup holds. Done for upstream
master (before) and for the fix (after), each on a clean install.
Usage: python3 scenario.py <before.apk> <after.apk>
"""
import subprocess
import sys
import time

PKG = "com.gokadzev.musify.debug"
BACKUP = f"/data/cache/backup/1/_full/{PKG}"


def adb(*args, check=True):
    r = subprocess.run(["adb", *args], capture_output=True, text=True)
    if check and r.returncode != 0:
        raise SystemExit(f"adb {args} failed: {r.stdout} {r.stderr}")
    return r.stdout


def run(label, apk):
    adb("uninstall", PKG, check=False)  # only the debug test app
    adb("install", "-r", "-g", apk)
    print(f"[{label}] launch:", adb("shell", "monkey", "-p", PKG, "-c", "android.intent.category.LAUNCHER", "1", check=False).strip(), flush=True)
    # Wait for the app to open its boxes, then leave it in the background
    # (a force-stopped package is skipped by the backup).
    for _ in range(12):
        time.sleep(5)
        if "usernobackup" in adb("shell", "run-as", PKG, "ls", "app_flutter/Musify", check=False):
            break
    adb("shell", "input", "keyevent", "3")
    time.sleep(3)
    print(f"[{label}] Hive files in the app:", flush=True)
    print(adb("shell", "run-as", PKG, "ls", "app_flutter", "app_flutter/Musify", check=False), flush=True)
    # A debug build unpacks its Dart kernel into app_flutter/flutter_assets,
    # which alone exceeds the backup quota; release builds have no such folder.
    adb("shell", "run-as", PKG, "rm", "-rf", "app_flutter/flutter_assets")
    adb("shell", "rm", "-rf", BACKUP, check=False)
    for _ in range(3):
        out = adb("shell", "bmgr", "backupnow", PKG, check=False).strip()
        if "with result" in out:
            break
        time.sleep(15)
    print(f"[{label}] bmgr:", out, flush=True)
    found = adb("shell", "find /data/cache/backup /cache/backup -type f 2>/dev/null", check=False)
    print(f"[{label}] transport files:", found, flush=True)
    archive = next((l.strip() for l in found.splitlines() if l.strip().endswith(PKG)), BACKUP)
    # The archive is a tar stream; read the member names straight from it.
    listing = adb("shell", f"strings {archive} | grep -oE 'app_flutter/[A-Za-z/_]*[.](hive|lock)' | sort -u", check=False)
    print(f"[{label}] Hive files in the backup ({archive}):", flush=True)
    print(listing, flush=True)
    return listing


adb("root", check=False)
time.sleep(5)
adb("wait-for-device")
adb("shell", "settings", "put", "global", "hide_error_dialogs", "1", check=False)
adb("shell", "bmgr", "enable", "true", check=False)
adb("shell", "bmgr", "transport", "com.android.localtransport/.LocalTransport", check=False)
time.sleep(5)
print("transports:", adb("shell", "bmgr", "list", "transports", check=False), flush=True)
print("enabled:", adb("shell", "bmgr", "enabled", check=False), flush=True)

before = run("before", sys.argv[1])
after = run("after", sys.argv[2])
if "usernobackup.hive" not in before:
    raise SystemExit("expected usernobackup.hive in the backup before the fix")
if "usernobackup" in after or "user.hive" not in after:
    raise SystemExit("the fixed backup should hold user.hive but not usernobackup.hive")
print("OK: usernobackup.hive is in the backup before the fix and not after it")
