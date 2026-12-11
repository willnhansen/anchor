#!/usr/bin/env bash
# Builds Anchor and launches it on an iPhone simulator. Fully offline, no backend.
#   ./scripts/run-demo.sh            launch with sample data (-demo)
#   ./scripts/run-demo.sh --fresh    launch empty, starting at onboarding
#   ./scripts/run-demo.sh --shot X   also save a screenshot to X.png after launch
# Uses DEVELOPER_DIR, so it works without `sudo xcode-select`.
set -euo pipefail
cd "$(dirname "$0")/.."

ARGS=(-demo)
SHOT=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --fresh) ARGS=() ;;
    --shot) SHOT="$2"; shift ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
  shift
done

XCODE="$(ls -d /Applications/Xcode.app /Applications/Xcode-beta.app /Applications/Xcode*.app 2>/dev/null | head -1 || true)"
if [[ -z "$XCODE" ]]; then
  echo "Xcode isn't installed in /Applications yet." >&2; exit 1
fi
export DEVELOPER_DIR="$XCODE/Contents/Developer"

if ! xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
  echo "Open Xcode once to accept its license and finish setup, then rerun." >&2; exit 1
fi
if ! xcrun simctl list runtimes | grep -q "iOS"; then
  echo "No iOS Simulator runtime. In Xcode: Settings › Components › iOS, or run: xcodebuild -downloadPlatform iOS" >&2
  exit 1
fi

# Newest available iPhone.
UDID="$(xcrun simctl list devices available -j | python3 -I -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
phones = [(rt, d) for rt, ds in devices.items() if "iOS" in rt for d in ds if d["name"].startswith("iPhone")]
phones.sort(key=lambda p: (p[0], "Pro" not in p[1]["name"], p[1]["name"]))
print(phones[-1][1]["udid"] if phones else "")
')"
[[ -n "$UDID" ]] || { echo "No iPhone simulator found." >&2; exit 1; }

command -v xcodegen >/dev/null && xcodegen generate --quiet

echo "Building…"
xcodebuild -project Anchor.xcodeproj -scheme Anchor -configuration Debug \
  -destination "id=$UDID" -derivedDataPath build -quiet build
APP="build/Build/Products/Debug-iphonesimulator/Anchor.app"

xcrun simctl boot "$UDID" 2>/dev/null || true
# Show the Simulator window if this Xcode has one; screenshots work headless either way.
SIM_APP="$DEVELOPER_DIR/Applications/Simulator.app"
if [[ -d "$SIM_APP" ]]; then open "$SIM_APP" --args -CurrentDeviceUDID "$UDID"
else open -a Simulator --args -CurrentDeviceUDID "$UDID" 2>/dev/null || echo "(Simulator window not found; running headless)"
fi
xcrun simctl bootstatus "$UDID" -b >/dev/null
# Consistent screenshots: 9:41, full battery.
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 2>/dev/null || true
xcrun simctl terminate "$UDID" dev.willhansen.Anchor 2>/dev/null || true
xcrun simctl install "$UDID" "$APP"
xcrun simctl launch "$UDID" dev.willhansen.Anchor ${ARGS[@]+"${ARGS[@]}"}

if [[ -n "$SHOT" ]]; then
  sleep 3
  xcrun simctl io "$UDID" screenshot "$SHOT.png"
  echo "Saved $SHOT.png"
fi
echo "Running on simulator $UDID"
