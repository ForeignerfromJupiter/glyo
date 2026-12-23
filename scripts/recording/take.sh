#!/bin/bash
# Records Glyo's real action ring over a clean page, for the website and the videos.
# Needs a debug build (make build) and screen-recording permission. Only the stage, Glyo Dev and the named
# app are recorded, never other windows. Waits until nobody has touched the Mac for 15 s.
# The stage opens on the second display, around (2843, 537), where Dictionary opens on Ashik's Mac.
#
# take.sh NAME SECONDS APP_IDS APP_PATHS STEPS      (steps: see App/Support/DevDemo.swift)
# take.sh ring 12 io.github.foreignerfromjupiter.Glyo.dev,com.apple.Dictionary \
#   /Applications/Safari.app:/System/Applications/Calendar.app:/System/Applications/Dictionary.app \
#   "wait 4 open wait 0.8 to 6 1 0.55 wait 1.1 to 7 1 0.6 wait 0.9 pick wait 14"
set -u
H="$(cd "$(dirname "$0")" && pwd)"; R="$(cd "$H/../.." && pwd)"; O="$R/build/video/recording"
mkdir -p "$O/support"
for t in stage idle warp; do xcrun swiftc -swift-version 5 -O "$H/$t.swift" -o "$O/$t" || exit 1; done
for i in $(seq 1 20); do read I X Y < <("$O/idle"); [ "$I" -ge 15 ] && break; sleep 3; done
[ "$I" -lt 15 ] && { echo "Someone is using the Mac: not recording."; exit 2; }
rm -f "$O/$1.mov"
echo '{"consecutiveFailedLaunches":0,"launchPending":false}' > "$O/support/launch-state.json"
"$R/build/Glyo.app/Contents/MacOS/Glyo" -GlyoSupportFolder "$O/support" -GlyoAppearance light \
  -GlyoDemoApps "$4" -GlyoDemoRing "$5" >/dev/null 2>&1 & G=$!
"$O/stage" "$H/page.html" "$O/$1.mov" "$2" "$3"
kill $G 2>/dev/null; "$O/warp" "$X" "$Y"
echo "$O/$1.mov"
