#!/usr/bin/env bash
# Fork-only CI helper (never part of the upstream PR): installs the debug APK
# with demo Musify plays, imports demo Spotify / Takeout / Deezer exports
# through the system file picker and screenshots the import page and the
# Wrapped with its source picker.
set -x
PKG=com.gokadzev.musify.debug
OUT=shots
mkdir -p $OUT

shot() { adb exec-out screencap -p > "$OUT/$1.png"; }
dump() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb exec-out cat /sdcard/ui.xml > "$OUT/$1.xml"; }

# Prints the centre of the first node whose text or content-desc is (or
# contains) $1, scrolling down up to $2 times until it shows up.
find_text() {
  for i in $(seq 1 "${2:-6}"); do
    dump "find-$i"
    bounds=$(python3 - "$1" "$OUT/find-$i.xml" <<'EOF'
import re, sys, xml.etree.ElementTree as ET
needle, path = sys.argv[1], sys.argv[2]
nodes = list(ET.parse(path).iter('node'))
labels = [((n.get('text') or '') + ' ' + (n.get('content-desc') or '')).strip() for n in nodes]
hits = [n for n, l in zip(nodes, labels) if l == needle] or [n for n, l in zip(nodes, labels) if needle in l]
if hits:
    x1, y1, x2, y2 = map(int, re.findall(r'\d+', hits[0].get('bounds')))
    print((x1 + x2) // 2, (y1 + y2) // 2)
EOF
)
    if [ -n "$bounds" ]; then echo "$bounds"; return 0; fi
    [ "${2:-6}" -gt 1 ] && adb shell input swipe 540 1700 540 900 400
    sleep 2
  done
  return 1
}
tap_text() { local at; at=$(find_text "$1" "${2:-6}") && adb shell input tap $at; }

push_data() {
  adb shell run-as $PKG mkdir -p app_flutter/Musify
  for f in user.hive; do
    adb push "$1/$f" "/data/local/tmp/$f"
    adb shell run-as $PKG cp "/data/local/tmp/$f" "app_flutter/Musify/$f"
  done
}

launch() {
  adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1
  sleep "$1"
  # First-run "Check for Updates?" dialog.
  tap_text "No" 1
  sleep 2
}

open_import_page() {
  tap_text "Listening stats" || return 1
  sleep 4
  tap_text "Import listening history" 1 || return 1
  sleep 3
}

# The emulator launcher may stop responding: keep its dialog off the screen.
adb shell settings put global hide_error_dialogs 1
adb install -r app-github-debug.apk
push_data seed/app
adb push seed/musify-demo-exports.zip /sdcard/Download/musify-demo-exports.zip
adb shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d file:///sdcard/Download/musify-demo-exports.zip

launch 40
shot 00-home
open_import_page || { shot 99-no-import-page; exit 0; }
shot 01-import-page
tap_text "Spotify" 3 && sleep 2 && shot 02-guide-spotify
tap_text "Spotify" 3
tap_text "YouTube Music" 3 && sleep 2 && shot 03-guide-youtube-music
tap_text "YouTube Music" 3
adb shell input swipe 540 900 540 1700 300
sleep 1

imported=0
if tap_text "Choose files" 2; then
  sleep 5
  shot 04-picker
  if ! find_text "musify-demo-exports.zip" 1 >/dev/null; then
    tap_text "Show roots" 1 && sleep 2
    tap_text "Downloads" 1 && sleep 3
  fi
  if tap_text "musify-demo-exports.zip" 3; then
    sleep 12
    # With multiple selection a tap may only select the file.
    if ! find_text "plays imported" 1 >/dev/null; then
      tap_text "Select" 1 || tap_text "SELECT" 1
      sleep 12
    fi
    shot 05-import-result
    find_text "plays imported" 1 >/dev/null && imported=1
  fi
fi

if [ $imported = 0 ]; then
  echo "File picker could not be driven: using pre-imported demo data"
  adb shell am force-stop $PKG
  push_data seed/imported
  launch 25
  open_import_page
  shot 05-import-fallback
  adb shell input keyevent KEYCODE_BACK
  sleep 2
  tap_text "Wrapped" 3
else
  tap_text "Open Wrapped" 1
fi
sleep 8
year=$(date +%Y)
for card in 1 2 3 4 5 6 7; do
  shot "1$card-card-all-sources"
  adb shell input tap 950 1200
  sleep 3
done

# Reopen the Wrapped to try the pickers.
adb shell am force-stop $PKG
launch 25
open_import_page && adb shell input keyevent KEYCODE_BACK
sleep 2
tap_text "Wrapped" 3
sleep 8
tap_text "All sources" 1 && sleep 2 && shot 20-source-menu
tap_text "Spotify" 1 && sleep 4 && shot 21-spotify-only
adb shell input tap 950 1200 && sleep 3 && shot 22-spotify-minutes
adb shell input tap 950 1200 && sleep 3
adb shell input tap 950 1200 && sleep 3 && shot 22b-spotify-top-songs
tap_text "Spotify" 1 && sleep 2
tap_text "YouTube Music" 1 && sleep 4 && shot 23-youtube-music-only
adb shell input tap 950 1200 && sleep 3 && shot 24-youtube-music-minutes

# Imported sources listed on the import page.
adb shell am force-stop $PKG
launch 25
open_import_page && shot 30-imported-sources
exit 0
