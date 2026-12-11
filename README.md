# Anchor

A habit tracker that ties each habit to a personal value and adds a coach for accountability.
See [docs/proposal.md](docs/proposal.md) and [docs/spec.md](docs/spec.md).

## Early demo: what works

| Area | Status |
|---|---|
| Values onboarding (pick 3–5, or add your own) | ✅ |
| Weekly habit grid with one-tap check-off, streaks, past-week navigation | ✅ |
| Progress by value ("Health 9/12") and overall ring | ✅ |
| Habit editor: daily / weekdays / pick days, or "N times a week, any days", tagged to a value | ✅ |
| Habit history: month calendar (tap a past day to fix it), current and best streak, last 30 days | ✅ |
| Habit reminders: local notifications only on days the habit is still due | ✅ |
| Archive a habit without losing its history, restore it, reorder your habits | ✅ |
| Values with an icon, colour and a one-line "why it matters", shown on the Values tab and in reminders | ✅ |
| Tasks with due dates, kept in step with Calendar both ways: edit, tick or delete in either app | ✅ |
| Coach: invite code, permissions, simulated accept, revoke, "what your coach sees" | ✅ local only |
| Lapse demo: simulate quiet days, preview the coach's alert email | ✅ local only, nothing is sent |
| Offline-first SwiftData store with `needsSync` flags, ready for sync | ✅ |
| Supabase schema + Row-Level Security, with pgTAP cross-user tests | ✅ local (`supabase/`) |
| Offline-first sync of values, habits and check-ins | ✅ against the local stack |
| Real coach invites: `invite-coach` / `accept-invite`, coach-only mode | ✅ against the local stack |
| Coach's view of a client: lapse status, this week by value and habit, last 4 weeks | ✅ against the local stack |
| "Last seen" heartbeat, so a coach sees when a client stops opening the app | ✅ against the local stack |
| Email accounts: sign up, sign in, reset password by emailed code | ✅ against the local stack |
| Hosted project, lapse email | ⏳ next |

## Run it

1. Install **Xcode** from the Mac App Store (it includes the iOS Simulator).
2. Open Xcode once to accept its license, and install the iOS platform if it asks.
3. Run the demo (builds, boots a simulator, launches with sample data; no `sudo` needed):
   ```bash
   ./scripts/run-demo.sh            # sample data
   ./scripts/run-demo.sh --fresh    # start at onboarding
   ```
   Or `open Anchor.xcodeproj` and press ⌘R.

The demo is fully offline: no account, no backend, no network calls.

To always launch with sample data, edit the scheme (Product › Scheme › Edit Scheme › Run › Arguments) and enable `-demo`.

## Test

```bash
./scripts/test-core.sh          # date/recurrence/progress/lapse logic, no Xcode needed
xcodebuild -project Anchor.xcodeproj -scheme Anchor \
  -destination 'platform=iOS Simulator,name=iPhone 17' test   # + UI smoke test

# Backend (needs Docker, `brew install supabase/tap/supabase deno`)
supabase start                  # local stack: Postgres, auth, API
supabase functions serve        # Edge Functions, in another terminal
supabase test db                # RLS + schema tests (pgTAP)
./scripts/test-functions.sh     # invite-coach / accept-invite integration tests
./scripts/test-calendar.sh      # tasks ↔ simulator Calendar both ways (checks the calendar DB)
./scripts/test-reminders.sh     # habit reminder: permission prompt, then the notification arrives (~2 min)
./scripts/test-e2e.sh           # UI: sign up, sync, invite, accept, restore from server
./scripts/test-e2e.sh --offline # UI: a check-off made during a server outage syncs afterwards
```

## Run against the local backend

```bash
supabase start && supabase functions serve   # leave running
./scripts/use-local-backend.sh               # writes Config/Secrets.xcconfig (untracked)
```

Rebuild and run. The Coach tab now has email sign-in (create an account, sign in, or reset a forgotten password with an emailed code; local emails land in Mailpit at http://127.0.0.1:54324) instead of the demo banner. Sign in on two simulators, or sign out and back in as someone else, to be the client and the coach. On a fresh install, "I'm here to coach someone" skips habit setup. `./scripts/use-local-backend.sh --off` goes back to fully offline. `-demo` launches always stay offline.

After adding or removing files, run `xcodegen generate` (`brew install xcodegen`). `project.yml` is the source of truth.
