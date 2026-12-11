#!/usr/bin/env bash
# Reminder permission + delivery on the simulator (~2 min). Uninstalls first so iOS asks for permission again.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
xcodegen generate --quiet
DEVICE=$(xcrun simctl list devices available | grep -m1 -oE 'iPhone [0-9]+( Pro)?')
UDID=$(xcrun simctl list devices available | grep -m1 "$DEVICE (" | grep -oE '[0-9A-F-]{36}')
xcrun simctl uninstall "$UDID" dev.willhansen.Anchor 2>/dev/null || true
TEST_RUNNER_ANCHOR_REMINDERS=1 exec xcodebuild -project Anchor.xcodeproj -scheme Anchor \
  -destination "platform=iOS Simulator,name=$DEVICE" -derivedDataPath build \
  -only-testing:AnchorUITests/ReminderTests test "$@"
