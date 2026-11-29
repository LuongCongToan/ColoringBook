#!/bin/sh
# Usage: store-raw.sh <UDID> <device> <lang...> — raw App Store screens from showcase data.
SP=${SP:?set SP to a work folder (dd2/dd3 builds, showcase/, fonts-dl/)}
U=$1; N=$2; shift 2; D=$SP/showcase
APP=$(find $SP/dd2/Build/Products -name ColoringBook.app -maxdepth 2 | head -1)
xcrun simctl boot $U 2>/dev/null; xcrun simctl bootstatus $U >/dev/null 2>&1
xcrun simctl install $U "$APP"
xcrun simctl status_bar $U override --time "9:41" --dataNetwork wifi --wifiBars 3 --cellularBars 4 --batteryState discharging --batteryLevel 100 >/dev/null 2>&1
for L in "$@"; do
  O=$SP/store/raw/$N/$L; mkdir -p $O; LOC=$(echo $L | tr '-' '_')
  run() { W=$1; shift; xcrun simctl terminate $U pt.team.coloringbook >/dev/null 2>&1
    xcrun simctl launch $U pt.team.coloringbook -showcaseDir $D -fakePro -fakeAllowance -AppleLanguages "($L)" -AppleLocale $LOC "$@" >/dev/null; sleep $W; }
  shot() { S=$1; shift; run "$@"; xcrun simctl io $U screenshot $O/$S.png >/dev/null 2>&1; }
  run 45 -seedShowcase
  shot 1-result 16 -sketchTest -cartoon
  shot 2-style 10 -sketchTest -cartoon -noDraw
  shot 3-coloring 14 -openPage 1 -brushTool
  shot 4-cover 12 -openBook 0
  shot 5-page 14 -openBook 0 -startPage 2 -curlShot 0.4
  shot 6-pdf 25 -openBook 0 -savePDF
  shot 7-home 10
  echo "$N $L done $(date +%H:%M)"
done
xcrun simctl terminate $U pt.team.coloringbook >/dev/null 2>&1
