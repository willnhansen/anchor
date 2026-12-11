# Anchor — habit tracker tied to values, with coach accountability

iOS app (SwiftUI + SwiftData). Spec: `docs/spec.md`. Proposal: `docs/proposal.md`.

## Layout

```
App/                      iOS app target (Anchor)
  AnchorApp.swift         entry point, ModelContainer setup
  Models/                 SwiftData @Model types (Value, Habit, CheckIn, TaskItem, CoachLink)
  Services/               EventKit (CalendarService), sample data
  Features/<Feature>/     one folder per feature: Onboarding, Habits, Tasks, Values, Coach
  Shared/                 small reusable views
Packages/AnchorCore/      pure Swift package — NO SwiftUI/SwiftData imports
  Sources/AnchorCore/     DayKey, WeekCalendar, Recurrence, ProgressCalculator, LapseCheck
  Tests/AnchorCoreTests/  Swift Testing suites
supabase/                 migrations/ (schema, RLS), tests/database/ (pgTAP)
project.yml               XcodeGen spec — source of truth for Anchor.xcodeproj
```

## Conventions

- MVVM-lite: views own `@Query`/`@Environment(\.modelContext)`; anything with logic worth testing goes into `AnchorCore` as a pure function taking a `Calendar` parameter (never `Calendar.current` inside the package).
- Days are stored as `DayKey` strings (`yyyy-MM-dd`, user's local calendar), never as `Date` midnights. Date arithmetic goes through `DayKey.adding(days:calendar:)`, which is DST-safe.
- Check-ins are toggled, not deleted (`completed` flag + `updatedAt` + `needsSync`) so offline edits can sync later.
- Keep feature folders small; one primary view per file.

## Commands

```bash
# Pure logic tests (works with Command Line Tools only, no Xcode needed)
swift test --package-path Packages/AnchorCore

# Regenerate the Xcode project after adding/removing files
xcodegen generate

# Build + test the app (needs Xcode)
xcodebuild -project Anchor.xcodeproj -scheme Anchor -destination 'platform=iOS Simulator,name=iPhone 17' build test

swiftlint

# Backend: local Postgres + RLS tests (Docker)
supabase db start && supabase test db
```

## Do not

- Do not add a table without RLS and a cross-user test in `supabase/tests/database/`; never apply migrations by hand, add a new file in `supabase/migrations/`.
- Do not edit `supabase/config.jsonc` without asking Will.
- Do not put secrets or API keys in client code (Supabase anon key goes in an untracked xcconfig when the backend is added).
- Never write habits to EventKit. Only `TaskItem`s go to the calendar.
- Do not send tasks to the backend.
- Do not let any AI/agent path check off habits, create tasks, or change coach links.
- Do not import SwiftUI or SwiftData in `AnchorCore`.
