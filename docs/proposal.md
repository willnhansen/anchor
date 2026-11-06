# Project Proposal

## Problem Statement

Staying on top of the things that matter, especially keeping routines once they're set, is difficult. Many people do best with structure, and task and habit trackers are everywhere. But these apps provide only external structure, and the user can delete the app the moment motivation dips. Without internal structure (a clear sense of why the goals matter), the app is easy to abandon. This project addresses both: a tracker that connects habits to the user's values, and adds social accountability so quitting isn't a private, frictionless decision.

## Target Users

- Younger people, such as college students and new grads, who want to build daily routines (exercise, study, sleep) but have little external structure and many competing commitments.
- People working with a coach, therapist, or counselor who want a structured way to share progress.

## Use Case and Value

Used daily, in seconds at a time: check off habits, glance at the week, review weekly progress.

- Habits stay out of the calendar, so it only shows real time-bound commitments.
- Progress is visible at a glance.
- A coach sees lapses early, so accountability is social rather than resting on willpower alone.

## Planned Features

### MVP

- **Weekly habit checklist**: recurring daily habits displayed as a week of checkboxes, kept separate from one-off tasks.
- **Tasks and deadlines**: a basic task list with due dates, written to the user's calendar via iOS EventKit. Habits are deliberately excluded from the calendar.
- **Values onboarding**: the user defines 3-5 personal values and tags each habit to one. The weekly view summarizes progress by value ("health: 5/7 days").
- **Coach**: the user invites a coach who can review progress and receive lapse notifications, including if the user stops using the app. Permissions are user-controlled and revocable.

### Stretch

- Coach-controlled privileges via Screen Time (FamilyControls) APIs (needs Apple entitlement).
- Home-screen widget (WidgetKit) showing the weekly checkboxes.
- ICS export for Google/Outlook calendar users.
- Coach nudges, weekly check-in summaries, streak/trend analytics.

## Technical Approach

iOS-first: Swift, SwiftUI, SwiftData. Supabase as a lightweight backend for coach sharing (free tier, no paid Apple account needed). Until the Apple Developer Program is active, lapse alerts go through an in-app coach dashboard and backend email; push notifications later.

## AI Tool Usage Plan

- Claude Code for scaffolding SwiftUI views and the data model, and for learning iOS patterns.
- AI-generated Swift Testing unit tests for recurrence and edge cases (week boundaries, time zones, DST, missed days), reviewed by hand.
- AI review of each PR for bugs, security, and permission handling, then human review.
- Figma mockups and SwiftUI previews of the weekly view and onboarding.
- GitHub Actions on macOS runners; Fastlane for TestFlight once the developer account is active.
