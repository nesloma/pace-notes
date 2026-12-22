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

# Simulators on build machines are slow to start an app, so the waits are long.
xcrun simctl ui "$phone" appearance light
shoot warm-up home 40
for screen in home route notes edit failed finish; do shoot $screen $screen 20; done
shoot drive drive 50
shoot drive-wide drive-wide 50
xcrun simctl ui "$phone" appearance dark
for screen in home route; do shoot $screen-night $screen 20; done
shoot drive-night drive 50
rm "$out/warm-up.png"
