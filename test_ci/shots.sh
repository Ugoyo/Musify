#!/usr/bin/env bash
# Fork-only CI helper (never part of the upstream PR): installs the debug APK with
# demo data, opens the yearly Wrapped and screenshots every story card.
set -x
PKG=com.gokadzev.musify.debug
OUT=shots
mkdir -p $OUT

shot() { adb exec-out screencap -p > "$OUT/$1.png"; }
dump() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb exec-out cat /sdcard/ui.xml > "$OUT/$1.xml"; }

# Prints the centre of the first node whose text or content-desc contains $1,
# scrolling down until it shows up.
find_text() {
  for i in 1 2 3 4 5 6 7 8; do
    dump "find-$i"
    bounds=$(python3 - "$1" "$OUT/find-$i.xml" <<'EOF'
import re, sys, xml.etree.ElementTree as ET
needle, path = sys.argv[1], sys.argv[2]
nodes = list(ET.parse(path).iter('node'))
labels = [((n.get('text') or '') + ' ' + (n.get('content-desc') or '')).strip() for n in nodes]
# Prefer an exact label, then any label containing the text.
hits = [n for n, l in zip(nodes, labels) if l == needle] or [n for n, l in zip(nodes, labels) if needle in l]
if hits:
    x1, y1, x2, y2 = map(int, re.findall(r'\d+', hits[0].get('bounds')))
    print((x1 + x2) // 2, (y1 + y2) // 2)
EOF
)
    if [ -n "$bounds" ]; then echo "$bounds"; return 0; fi
    adb shell input swipe 540 1700 540 700 400
    sleep 2
  done
  return 1
}

tap_text() { local at; at=$(find_text "$1") && adb shell input tap $at; }

adb install -r app-github-debug.apk
adb shell run-as $PKG mkdir -p app_flutter/Musify
for f in listeninglog.hive user.hive; do
  adb push "seed/$f" "/data/local/tmp/$f"
  adb shell run-as $PKG cp "/data/local/tmp/$f" "app_flutter/Musify/$f"
done
adb shell run-as $PKG ls -la app_flutter/Musify

adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1
sleep 40
shot 00-launch
dump 00-launch
# First-run "Check for Updates?" dialog.
tap_text "No"
sleep 2

year=$(date +%Y)
at=$(find_text "Your $year Wrapped") || { shot 99-no-button; exit 0; }
sleep 1
shot 01-home-entry
adb shell input tap $at
sleep 6
for card in 1 2 3 4 5 6; do
  shot "1$card-card"
  adb shell input tap 950 1200
  sleep 3
done

# Time Machine entry point.
adb shell am force-stop $PKG
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1
sleep 20
tap_text "No"
sleep 2
tap_text "Listening stats" && sleep 4 && shot 02-time-machine
tap_text "Your $year Wrapped" && sleep 1 && shot 03-time-machine-entry
exit 0
