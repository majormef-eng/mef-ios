#!/bin/bash
# on the cloud's Mac: builds the app for a simulator, opens it and takes what the tour asks for
#   test/tour.sh <1|stream|note|move> [film|trace]     pictures, the log and the film go into shots/
#   trace: what the screen's thread is busy with, a thousand times a second (shots/trace.xml.gz)
set -o pipefail
kind=$1
xcodebuild -project MEF.xcodeproj -scheme MEF -configuration Release -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath sim ONLY_ACTIVE_ARCH=YES ARCHS=arm64 build > sim.log 2>&1 || { grep error: sim.log; exit 1; }
id=$(xcrun simctl list devices available | grep -E "iPhone 17 Pro \(" | head -1 | grep -oE "[0-9A-F-]{36}")
xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" > /dev/null
xcrun simctl install "$id" sim/Build/Products/Release-iphonesimulator/MEF.app
mkdir -p shots
# the first launch fetches newer search code, the second one runs it
xcrun simctl launch "$id" win.mefmajor.mef.ios && sleep $([ "$kind" = 1 ] && echo 26 || echo 8) && xcrun simctl terminate "$id" win.mefmajor.mef.ios
if [ "$2" = film ]; then xcrun simctl io "$id" recordVideo --codec=hevc --force film.mp4 & film=$!; sleep 2; fi
if [ "$2" = trace ]; then (
  for i in $(seq 1 100); do pid=$(pgrep -f "MEF.app/MEF" | head -1); [ -n "$pid" ] && break; sleep 0.2; done
  xcrun xctrace record --template 'Time Profiler' --attach "$pid" --time-limit 95s --output run.trace > shots/trace.txt 2>&1
) & trace=$!; fi
# like on the phone: no compiler inside JavaScriptCore
(SIMCTL_CHILD_MEF_STREAM="$PWD/test/stream.m4a" SIMCTL_CHILD_MEF_TOUR=$kind SIMCTL_CHILD_JSC_useJIT=0 xcrun simctl launch --console-pty "$id" win.mefmajor.mef.ios 2>&1 || true) | while IFS= read -r line; do
  echo "$line" | tee -a shots/tour.txt
  case "$line" in
    *"SHOT "*) n=$(echo "${line#*SHOT }" | tr -d '\r'); xcrun simctl io "$id" screenshot --type=jpeg "shots/$n.jpg" > /dev/null 2>&1; sips -Z 1100 "shots/$n.jpg" > /dev/null ;;
    *BACKGROUND*) xcrun simctl launch "$id" com.apple.Preferences > /dev/null ;;
    *FOREGROUND*) xcrun simctl launch "$id" win.mefmajor.mef.ios > /dev/null ;;
    *"TOUR DONE"*) xcrun simctl terminate "$id" win.mefmajor.mef.ios ;;
  esac
done
if [ -n "$film" ]; then
  kill -INT $film; wait $film || true
  # git takes no file over 100 MB: made smaller, or cut into pieces (cat move.mp4.* > move.mp4)
  avconvert -s film.mp4 -o shots/move.mp4 -p Preset1280x720 --replace > shots/film.txt 2>&1 || true
  [ "$(stat -f%z shots/move.mp4 2>/dev/null || echo 0)" -gt 1000000 ] || { rm -f shots/move.mp4; split -b 90m film.mp4 shots/move.mp4.; }
  ls -la film.mp4 shots/ >> shots/film.txt
fi
if [ -n "$trace" ]; then
  wait $trace || true
  xcrun xctrace export --input run.trace --toc > shots/toc.xml 2>> shots/trace.txt
  xcrun xctrace export --input run.trace --xpath '/trace-toc/run[@number="1"]/data/table[@schema="time-profile"]' 2>> shots/trace.txt | gzip > shots/trace.xml.gz
  ls -la shots >> shots/trace.txt
fi
cp ~/Library/Logs/DiagnosticReports/MEF* shots/ 2>/dev/null || true
