# Anchor

**An iOS habit tracker that ties every habit to something you care about, with a coach who can see your week.**

Most habit apps run on streaks and daily nags, which wear off within weeks. Anchor bets that habits last when each one serves a personal value, like Health or Learning, and when someone you trust can see whether you're showing up.

<p align="center">
  <img src="docs/screenshots/readme-strip.png" alt="Choosing values, the weekly check-in grid, progress by value, and the coach's view" width="100%">
</p>

## What it does

- **Start from your values.** Pick a few values, or write your own with an icon, colour and a line on why it matters. Every habit belongs to one.
- **Check off your week on one screen.** A row per habit, a circle per day, one tap to check in. Browse back through past weeks.
- **See progress by value.** Rings and bars show how each value is going this week, counting only the days so far, so a missed Monday isn't a failed week.
- **Flexible goals.** Habits can be daily, on chosen weekdays, or "3 times a week, any days". Backfill from a start date, view a month of history, and track current and best streaks.
- **Reminders** go out only on days a habit is still due.
- **Invite a coach.** A coach, therapist or friend gets a read-only view of your week and is flagged when you go quiet. You choose which habits they can see, and you can revoke access any time.
- **Works offline.** Everything is stored on the phone and syncs when you're signed in.

## How it's built

- **App:** SwiftUI and SwiftData, offline-first. Pure logic (dates, recurrence, progress, streaks, sync merging) lives in the `AnchorCore` Swift package.
- **Backend:** Supabase (Postgres with row-level security, Auth, Edge Functions). Privacy is enforced in the database, with a cross-user test for every table.
- **Tests:** unit tests for `AnchorCore`, pgTAP database tests, Edge Function tests, and end-to-end UI tests, including one that edits through a backend outage.
- Built for Stanford CS146S using Claude Code across the whole lifecycle. See [docs/proposal.md](docs/proposal.md) and [docs/spec.md](docs/spec.md).

**Not built yet:** Sign in with Apple and TestFlight (both need a paid Apple developer account), a hosted backend (sync and coaching run against a local Supabase stack), and lapse emails or push notifications.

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
