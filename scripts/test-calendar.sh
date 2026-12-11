#!/usr/bin/env bash
# Tasks ↔ Calendar on a real simulator calendar store. Resets the app's calendar permission so the
# full-access prompt is exercised, runs TaskCalendarTests, and watches the simulator's calendar
# database while it runs: the event must appear (with a reminder), be ticked, then be removed.
#   ./scripts/test-calendar.sh [simulator-udid]
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

UDID="${1:-$(xcrun simctl list devices booted -j | python3 -I -c '
import json, sys
ds = [d for rt in json.load(sys.stdin)["devices"].values() for d in rt if d["name"].startswith("iPhone")]
print(ds[0]["udid"] if ds else "")')}"
[[ -n "$UDID" ]] || { echo "Boot an iPhone simulator first." >&2; exit 1; }
[[ $# -gt 0 ]] && shift

DB="$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Library/Calendar/Calendar.sqlitedb"
TITLE="Anchor cal $(date +%s)"
LOG="$(mktemp)"
xcrun simctl privacy "$UDID" reset calendar dev.willhansen.Anchor 2>/dev/null || true

# Watch: one line per distinct state of events whose title contains $TITLE.
(
  last=""
  while true; do
    now="$(sqlite3 "$DB" "select i.summary, c.title, (select count(*) from Alarm a where a.calendaritem_owner_id = i.ROWID)
                          from CalendarItem i join Calendar c on c.ROWID = i.calendar_id
                          where i.summary like '%$TITLE%';" 2>/dev/null || true)"
    [[ -z "$now" ]] && now="(none)"
    if [[ "$now" != "$last" ]]; then echo "$now" >> "$LOG"; last="$now"; fi
    sleep 0.5
  done
) &
WATCH=$!
trap 'kill $WATCH 2>/dev/null || true' EXIT

TEST_RUNNER_ANCHOR_CALENDAR=1 TEST_RUNNER_ANCHOR_CALENDAR_TITLE="$TITLE" \
  xcodebuild -project Anchor.xcodeproj -scheme Anchor -destination "id=$UDID" -derivedDataPath build \
  -only-testing:AnchorUITests/TaskCalendarTests test "$@" | grep -E "Test Case|error:|ANCHOR_CALENDAR_STATE" || true
sleep 1
kill $WATCH 2>/dev/null || true
wait $WATCH 2>/dev/null || true

echo "Calendar database states (title | calendar | reminders):"
cat "$LOG"
# Expect: none → open event with a reminder → ticked with 0 reminders → none.
python3 -I - "$LOG" "$TITLE" <<'EOF'
import sys
states = [l.strip() for l in open(sys.argv[1]) if l.strip()]
title = sys.argv[2]
opened = [s for s in states if s.startswith(title + "|") and int(s.rsplit("|", 1)[1]) >= 1]
ticked = [s for s in states if s.startswith("✓ " + title + "|") and s.endswith("|0")]
ok = opened and ticked and states[-1] == "(none)" and states.index(opened[0]) < states.index(ticked[0])
print("PASS: event created, ticked, removed" if ok else "FAIL: unexpected calendar states")
sys.exit(0 if ok else 1)
EOF
