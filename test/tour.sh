#!/bin/bash
# on the cloud's Mac: builds the app for a simulator, opens it and takes what the tour asks for
#   test/tour.sh <1|stream|note|move> [film|trace]     pictures, the log and the film go into shots/
#   trace: what the screen's thread is busy with, a thousand times a second (shots/busy-*.txt)
set -o pipefail
kind=$1
if [ "$kind" = new ] && git log -1 --pretty=%B | grep -Fq '[studio]'; then kind=studio; fi
if [ "$kind" = new ] && git log -1 --pretty=%B | grep -Fq '[holiday]'; then kind=holiday; fi
xcodebuild -project MEF.xcodeproj -scheme MEF -configuration Release -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath sim ONLY_ACTIVE_ARCH=YES ARCHS=arm64 build > sim.log 2>&1 || { grep error: sim.log; exit 1; }
id=$(xcrun simctl list devices available | grep -E "iPhone 17 Pro \(" | head -1 | grep -oE "[0-9A-F-]{36}")
xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" > /dev/null
xcrun simctl install "$id" sim/Build/Products/Release-iphonesimulator/MEF.app
mkdir -p shots flags
if [ "$kind" = site ]; then xcrun simctl status_bar "$id" override --time 9:41 --batteryState discharging --batteryLevel 100 --wifiBars 3 --cellularBars 4; fi
# the first launch fetches newer search code, the second one runs it
if [ "$kind" != studio ] && [ "$kind" != holiday ]; then xcrun simctl launch "$id" win.mefmajor.mef.ios && sleep $([ "$kind" = 1 ] && echo 26 || echo 8) && xcrun simctl terminate "$id" win.mefmajor.mef.ios; fi
if [ "$2" = film ]; then xcrun simctl io "$id" recordVideo --codec=hevc --force film.mp4 & film=$!; sleep 2; fi
# like on the phone: no compiler inside JavaScriptCore
(SIMCTL_CHILD_MEF_FLAGS="$PWD/flags" SIMCTL_CHILD_MEF_STREAM="$PWD/test/stream.m4a" SIMCTL_CHILD_MEF_TOUR=$kind SIMCTL_CHILD_MEF_WAIT=$([ "$2" = trace ] && echo 1 || echo 0) SIMCTL_CHILD_JSC_useJIT=0 xcrun simctl launch --console-pty "$id" win.mefmajor.mef.ios 2>&1 || true) | while IFS= read -r line; do
  echo "$line" | tee -a shots/tour.txt
  case "$line" in
    *"SHOT "*) if [ "$kind" = new ] || [ "$kind" = studio ]; then n=$(echo "${line#*SHOT }" | tr -d '\r'); xcrun simctl io "$id" screenshot --type=jpeg "shots/$n.jpg" > /dev/null 2>&1; sips -Z 1100 "shots/$n.jpg" > /dev/null; touch "flags/SHOT-$n"; continue; fi
      if [ "$kind" = site ]; then n=$(echo "${line#*SHOT }" | tr -d '\r'); xcrun simctl io "$id" screenshot --type=png "shots/$n.png" > /dev/null 2>&1; touch "flags/SHOT-$n"; continue; fi
      n=$(echo "${line#*SHOT }" | tr -d '\r'); xcrun simctl io "$id" screenshot --type=jpeg "shots/$n.jpg" > /dev/null 2>&1; sips -Z 1100 "shots/$n.jpg" > /dev/null ;;
    *"FILM "*) n=$(echo "${line#*FILM }" | tr -d '\r'); rm -f rec.log; xcrun simctl io "$id" recordVideo --codec=h264 --force "shots/$n.mp4" < /dev/null > rec.log 2>&1 & rec=$!
      for i in $(seq 1 60); do grep -q "Recording started" rec.log 2>/dev/null && break; sleep 0.1; done; touch "flags/FILM-$n" ;;
    *"CUT "*) n=$(echo "${line#*CUT }" | tr -d '\r'); kill -INT $rec; wait $rec; touch "flags/CUT-$n" ;;
    *BACKGROUND*) xcrun simctl launch "$id" com.apple.Preferences > /dev/null ;;
    *FOREGROUND*) xcrun simctl launch "$id" win.mefmajor.mef.ios > /dev/null ;;
    # what the app is busy with during this move, a thousand times a second
    *"NEXT "*) n=$(echo "${line#*NEXT }" | tr -d '\r'); sudo sample "$(pgrep -nx MEF)" 3 1 -mayDie -file "shots/busy-$n.txt" >> shots/trace.txt 2>&1 < /dev/null & ;;
    *"TOUR DONE"*) xcrun simctl terminate "$id" win.mefmajor.mef.ios ;;
  esac
done
if [ -n "$film" ]; then
  kill -INT $film; wait $film || true
  # git takes no file over 100 MB: cut into pieces (cat move.mp4.* > move.mp4)
  split -b 90m film.mp4 shots/move.mp4.
  ls -la film.mp4 shots/ >> shots/film.txt
fi
[ "$2" = trace ] && { sleep 8; ls -la shots >> shots/trace.txt; sudo chmod -R a+r shots; }
cp ~/Library/Logs/DiagnosticReports/MEF* shots/ 2>/dev/null || true
