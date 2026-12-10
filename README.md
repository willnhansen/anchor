# Anchor

A habit tracker that ties each habit to a personal value and adds a coach for accountability.
See [docs/proposal.md](docs/proposal.md) and [docs/spec.md](docs/spec.md).

## Early demo: what works

| Area | Status |
|---|---|
| Values onboarding (pick 3–5, or add your own) | ✅ |
| Weekly habit grid with one-tap check-off, streaks, past-week navigation | ✅ |
| Progress by value ("Health 9/12") and overall ring | ✅ |
| Habit editor: daily / weekdays / custom days, tagged to a value | ✅ |
| Tasks with due dates, written to Calendar via EventKit (write-only access) | ✅ |
| Coach: invite code, permissions, simulated accept, revoke, "what your coach sees" | ✅ local only |
| Lapse demo: simulate quiet days, preview the coach's alert email | ✅ local only, nothing is sent |
| Offline-first SwiftData store with `needsSync` flags, ready for sync | ✅ |
| Supabase schema + Row-Level Security, with pgTAP cross-user tests | ✅ local (`supabase/`) |
| Sign in with Apple, check-in sync, invite functions, lapse email | ⏳ next |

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
./scripts/typecheck-app.sh      # typecheck the app without Xcode (SwiftData shim)
xcodebuild -project Anchor.xcodeproj -scheme Anchor \
  -destination 'platform=iOS Simulator,name=iPhone 17' test   # + UI smoke test

# Backend (needs Docker + `brew install supabase/tap/supabase`)
supabase db start               # local Postgres with all migrations applied
supabase test db                # RLS + schema tests (pgTAP)
supabase db reset               # re-apply migrations from scratch
```

After adding or removing files, run `xcodegen generate` (`brew install xcodegen`). `project.yml` is the source of truth.
