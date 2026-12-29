#!/bin/bash
# Usage: scripts/screenshots.sh <LiftLog.app> <output folder>
# Opens every main screen with sample data and fails if the app does not stay running.
set -euo pipefail
app=$1 out=$2 id=dev.liftlog.ios
mkdir -p "$out"
device=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
found = [d for r, ds in json.load(sys.stdin)["devices"].items() if "iOS" in r for d in ds if d["name"].startswith("iPhone")]
found.sort(key=lambda d: "Pro" in d["name"] and "Max" not in d["name"])
print(found[-1]["udid"])')
xcrun simctl boot "$device" || true
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"

shoot() { # name, appearance, app arguments
  local name=$1 look=$2; shift 2
  xcrun simctl ui "$device" appearance "$look"
  local pid
  pid=$(xcrun simctl launch --terminate-running-process "$device" "$id" -demo "$@" | awk '{print $2}')
  sleep 5
  xcrun simctl io "$device" screenshot "$out/$name.png"
  kill -0 "$pid" 2>/dev/null || { echo "::error::Lift Log quit while showing $name"; exit 1; }
}
shoot today dark -tab today
shoot workout dark -workout
shoot summary dark -summary
shoot history dark -tab history
shoot progress dark -tab progress
shoot exercises dark -tab exercises
shoot body dark -tab body
shoot today-light light -tab today

# The Watch app, on its own simulator.
xcrun simctl shutdown "$device"
id=$id.watchkitapp
device=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
found = [d for r, ds in json.load(sys.stdin)["devices"].items() if "watchOS" in r for d in ds]
print(found[-1]["udid"] if found else "")')
[ -n "$device" ] || { echo "::error::No Watch simulator found"; exit 1; }
xcrun simctl boot "$device" || true
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app/Watch/LiftLogWatch.app"
xcrun simctl launch "$device" "$id" -demo -edit
sleep 8
xcrun simctl io "$device" screenshot "$out/watch-edit.png"
xcrun simctl terminate "$device" "$id"
pid=$(xcrun simctl launch "$device" "$id" -demo | awk '{print $2}')
sleep 8
xcrun simctl io "$device" screenshot "$out/watch.png"
kill -0 "$pid" 2>/dev/null || { echo "::error::The Watch app quit"; exit 1; }
