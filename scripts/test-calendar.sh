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
# The test runner plays the Calendar app (edits events directly), so it needs access up front.
xcrun simctl privacy "$UDID" grant calendar dev.willhansen.AnchorUITests.xctrunner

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
# Expect, in order: created (with a reminder) -> ticked (no reminder) -> open again -> renamed in
# the app -> renamed in Calendar -> ticked in Calendar -> deleted in Calendar (none).
python3 -I - "$LOG" "$TITLE" <<'PY'
import sys
states = [l.strip() for l in open(sys.argv[1]) if l.strip()]
t = sys.argv[2]
def title(s): return s.rsplit("|", 2)[0]
def alarms(s): return int(s.rsplit("|", 1)[1])
want = [
    ("created", lambda s: title(s) == t and alarms(s) >= 1),
    ("ticked in app", lambda s: title(s) == "\u2713 " + t and alarms(s) == 0),
    ("unticked in app", lambda s: title(s) == t and alarms(s) >= 1),
    ("renamed in app", lambda s: title(s) == t + " renamed"),
    ("renamed in Calendar", lambda s: title(s) == t + " from calendar"),
    ("ticked in Calendar", lambda s: title(s) == "\u2713 " + t + " from calendar"),
    ("deleted", lambda s: s == "(none)"),
]
i = 0
for s in states:
    if i < len(want) and s != "(none)" and want[i][1](s) or (i == len(want) - 1 and s == "(none)"):
        print("  ok:", want[i][0]); i += 1
ok = i == len(want) and states[-1] == "(none)"
print("PASS: task and event stayed in step" if ok else "FAIL: stuck before " + want[min(i, len(want) - 1)][0])
sys.exit(0 if ok else 1)
PY
