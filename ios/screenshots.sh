#!/bin/bash
# Opens each screen in a simulator and saves a picture: screenshots.sh PaceNotes.app folder
set -euo pipefail
app=$1
out=$2
id=com.fyga.pacenotes
mkdir -p "$out"

phone=$(xcrun simctl list devices available | grep -E "iPhone [0-9]+ Pro \(" | tail -1 | grep -oE "[0-9A-F-]{36}")
xcrun simctl bootstatus "$phone" -b
xcrun simctl install "$phone" "$app"

shoot() { # name, screen, seconds to wait
  xcrun simctl terminate "$phone" $id 2>/dev/null || true
  xcrun simctl launch "$phone" $id -show "$2"
  sleep "$3"
  xcrun simctl io "$phone" screenshot "$out/$1.png"
}

xcrun simctl ui "$phone" appearance light
for screen in home route notes failed finish; do shoot $screen $screen 6; done
shoot drive-start drive 3
shoot drive drive 25
xcrun simctl ui "$phone" appearance dark
for screen in home route; do shoot $screen-night $screen 5; done
shoot drive-night drive 25
