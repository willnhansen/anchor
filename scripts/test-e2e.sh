#!/usr/bin/env bash
# End-to-end UI tests against the local Supabase stack.
#   ./scripts/test-e2e.sh             invite, accept, restore-from-server, goal + why across devices
#   ./scripts/test-e2e.sh --offline   check-ins made during a server outage sync afterwards
# Needs: `supabase start`, `supabase functions serve` (another terminal), Xcode.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
OFFLINE=0
if [[ "${1:-}" == "--offline" ]]; then OFFLINE=1; shift; fi

./scripts/use-local-backend.sh
xcodegen generate --quiet
DEVICE=$(xcrun simctl list devices available | grep -m1 -oE 'iPhone [0-9]+( Pro)?')
DEST="platform=iOS Simulator,name=$DEVICE"

if [[ $OFFLINE == 0 ]]; then
  TEST_RUNNER_ANCHOR_E2E=1 exec xcodebuild -project Anchor.xcodeproj -scheme Anchor -destination "$DEST" \
    -derivedDataPath build -only-testing:AnchorUITests/BackendE2ETests/testInviteAcceptAndRestore \
    -only-testing:AnchorUITests/BackendE2ETests/testGoalAndWhySyncAcrossDevices \
    -only-testing:AnchorUITests/AccountE2ETests test "$@"
fi

DB=supabase_db_anchor
GATEWAY=supabase_kong_anchor
psql_() { docker exec -i "$DB" psql -U postgres -d postgres -At -c "$1"; }
since=$(psql_ "select now()")

# Outage: once the test's account exists and has synced, stop the API gateway for 25 s.
(
  for _ in $(seq 1 240); do
    n=$(psql_ "select count(*) from public.habits h join auth.users u on u.id = h.user_id
               where u.email like 'offline-%' and u.created_at > '$since'")
    [[ "$n" -gt 0 ]] && break
    sleep 0.5
  done
  sleep 12
  echo ">> stopping $GATEWAY (server unreachable)"; docker stop "$GATEWAY" >/dev/null
  sleep 25
  echo ">> starting $GATEWAY"; docker start "$GATEWAY" >/dev/null
) &
outage=$!
trap 'docker start "$GATEWAY" >/dev/null 2>&1 || true; kill $outage 2>/dev/null || true' EXIT

TEST_RUNNER_ANCHOR_E2E=1 TEST_RUNNER_ANCHOR_E2E_OFFLINE=1 xcodebuild -project Anchor.xcodeproj -scheme Anchor \
  -destination "$DEST" -derivedDataPath build \
  -only-testing:AnchorUITests/BackendE2ETests/testCheckInMadeOfflineSyncsLater test "$@"

# The check-off made during the outage is on the server, newer than the outage start.
made=$(psql_ "select count(*) from public.checkins c join auth.users u on u.id = c.user_id
              where u.email like 'offline-%' and u.created_at > '$since' and c.updated_at > u.created_at + interval '5 seconds'")
echo ">> check-ins made after sign-up that reached the server: $made"
[[ "$made" -ge 1 ]]
