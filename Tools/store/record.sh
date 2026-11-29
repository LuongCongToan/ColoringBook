#!/bin/bash
# Usage: record.sh <UDID> <device iphone|ipad> <lang...> — three App Preview videos per language.
SP=${SP:?set SP to a work folder (dd2/dd3 builds, showcase/, fonts-dl/)}
U=$1; N=$2; shift 2; D=$SP/showcase
if [ "$N" = ipad ]; then W=1200; H=1600; else W=886; H=1920; fi
APP=$(find $SP/dd3/Build/Products -name ColoringBook.app -maxdepth 2 | head -1)
xcrun simctl boot $U 2>/dev/null; xcrun simctl bootstatus $U >/dev/null 2>&1
xcrun simctl install $U "$APP"
xcrun simctl status_bar $U override --time "9:41" --dataNetwork wifi --wifiBars 3 --cellularBars 4 --batteryState discharging --batteryLevel 100 >/dev/null 2>&1
for L in "$@"; do
  O=$SP/video/out/$L/$N; R=$SP/video/rec/$L/$N; mkdir -p $O $R; LOC=$(echo $L | tr '-' '_')
  launch() { xcrun simctl terminate $U pt.team.coloringbook >/dev/null 2>&1
    xcrun simctl launch $U pt.team.coloringbook -showcaseDir $D -fakePro -fakeAllowance -AppleLanguages "($L)" -AppleLocale $LOC "$@" >/dev/null; }
  rec() { NAME=$1; SECS=$2; TRIM=$3; shift 3
    launch "$@"; sleep 0.8
    xcrun simctl io $U recordVideo --codec=h264 --force $R/$NAME.mov >/dev/null 2>&1 &
    P=$!; sleep $SECS; kill -INT $P; wait $P 2>/dev/null; sleep 1
    $SP/video/convert2 $R/$NAME.mov $O/$NAME.mp4 $TRIM $(echo "$SECS - $TRIM - 0.5" | bc) $W $H >/dev/null; }
  launch -seedShowcase; sleep 45
  rec 3-flip 25 3.0 -openBook 0 -demoFlip
  rec 1-create 26 2.0 -sketchTest -cartoon -demoCreate -demoColor
  rec 2-book 30 2.0 -openBookBuilder -demoBook -demoFlip
  echo "$N $L done $(date +%H:%M)"
done
xcrun simctl terminate $U pt.team.coloringbook >/dev/null 2>&1
