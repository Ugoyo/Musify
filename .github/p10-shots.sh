#!/usr/bin/env bash
# Fork-only screenshot scenario for the SponsorBlock PR. Not for upstream.
set -u
OUT=shots; mkdir -p "$OUT"
PKG=com.gokadzev.musify.debug
n=0
shot() { n=$((n+1)); adb exec-out screencap -p > "$OUT/$(printf %02d $n)-$1.png"; echo "shot $n $1"; }
dump() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb shell cat /sdcard/ui.xml > ui.xml; }
save() { dump; cp ui.xml "$OUT/ui-$1.xml"; }
# Taps the first node whose text or content-desc contains $1 (the $2-th match).
tap() {
  dump
  local b
  b=$(python3 - "$1" "${2:-1}" <<'PY'
import re, sys, xml.etree.ElementTree as ET
needle = sys.argv[1].lower(); want = int(sys.argv[2]); seen = 0
for node in ET.parse('ui.xml').iter('node'):
    label = (node.get('text','') + ' ' + node.get('content-desc','')).lower()
    if needle in label:
        seen += 1
        if seen < want: continue
        x1,y1,x2,y2 = map(int, re.findall(r'\d+', node.get('bounds')))
        print((x1+x2)//2, (y1+y2)//2); break
PY
)
  [ -z "$b" ] && { echo "not found: $1"; return 1; }
  adb shell input tap $b; sleep 2
}
has() { dump; grep -qi "$1" ui.xml; }
scroll_to() { for i in $(seq 1 12); do has "$1" && return 0; adb shell input swipe 540 1700 540 900 400; sleep 1; done; return 1; }

adb install -r app-github-debug.apk
adb shell settings put system screen_off_timeout 1800000
sleep 20
for i in 1 2 3; do has "isn't responding" && tap "Wait"; done
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1
for i in $(seq 1 20); do
  sleep 5
  has "isn't responding" && tap "Wait"
  has "Settings\|Home" && break
done
sleep 5
tap "No" || true; sleep 2

# 1. Settings: turn SponsorBlock on, the categories entry appears.
tap "Settings" || true; sleep 2
scroll_to "SponsorBlock" || true
adb shell input swipe 540 1500 540 1100 400; sleep 1
shot settings-off
save settings-off
# The switch is the last clickable node of the SponsorBlock row: tap the row's right edge.
dump
b=$(python3 - <<'PY'
import re, xml.etree.ElementTree as ET
for node in ET.parse('ui.xml').iter('node'):
    if 'SponsorBlock' in (node.get('text','') + node.get('content-desc','')):
        x1,y1,x2,y2 = map(int, re.findall(r'\d+', node.get('bounds')))
        print(980, (y1+y2)//2); break
PY
)
[ -n "$b" ] && adb shell input tap $b; sleep 2
shot settings-on
save settings-on
tap "SponsorBlock categories" || true; sleep 2
shot categories
save categories
adb shell input swipe 540 1500 540 800 400; sleep 1
shot categories-scrolled
tap "OK" || adb shell input keyevent 4; sleep 2

# 2. Song menu: exclude a song, then include it again.
adb shell input keyevent 4; sleep 2
tap "Search" || true; sleep 2
adb shell input tap 540 411; sleep 2
adb shell input text "gangnam%sstyle"; adb shell input keyevent 66; sleep 10
shot search
save search
tap "Show menu" || true; sleep 2
shot menu-exclude
save menu-exclude
tap "use SponsorBlock on this song" || true; sleep 1
shot toast-excluded
sleep 3
tap "Show menu" || true; sleep 2
shot menu-include
save menu-include
tap "Use SponsorBlock on this song" || true; sleep 1
shot toast-included
