#!/bin/bash
# Takes screenshots of the main screens in the ${SIM:-booted} Simulator.
#   scripts/screenshots.sh [light|dark] [output folder]
set -euo pipefail
mode=${1:-light}
out=${2:-build/screenshots}
mkdir -p "$out"
xcrun simctl ui ${SIM:-booted} appearance "$mode"
xcrun simctl status_bar ${SIM:-booted} override --time 9:41 --batteryLevel 100 --batteryState charged --cellularBars 4 --wifiBars 3
shot() {
  local name=$1 link=$2 wait=${3:-5}
  if [ -n "$link" ]; then
    xcrun simctl launch --terminate-running-process ${SIM:-booted} org.yearsago.app -YALink "$link" >/dev/null
  else
    xcrun simctl launch --terminate-running-process ${SIM:-booted} org.yearsago.app -YALink "" >/dev/null
  fi
  sleep "$wait"
  xcrun simctl io ${SIM:-booted} screenshot "$out/$name-$mode.png" >/dev/null 2>&1
  echo "$out/$name-$mode.png"
}
shot 1-today ""
shot 2-last-year "yearsago://year/1/3"
shot 3-mosaic "yearsago://year/7"
shot 4-video "yearsago://year/1/7" 7
shot 5-camera "yearsago://thennow/1/3"
shot 6-then-now "yearsago://thennow/1/3/4" 6
shot 7-settings "yearsago://settings"
shot 8-slideshow "yearsago://slideshow/5" 4
