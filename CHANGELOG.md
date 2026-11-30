# Changelog

## 1.2 — 2026-11-30

### Sessions and credit

- A session counts only between an explicit start and an explicit end.
  Suggestions, plans and calendar events never credit themselves.
- Standing and walking now share one moved-minutes bucket, so a session is
  never counted twice.
- New session controls: pause, resume, add five minutes, stop without credit,
  and close the window while the timer keeps running.
- Time-up confirmations survive relaunch and midnight. "Decide later" keeps a
  session in the confirmation inbox instead of losing it.
- Late starts are capped at the end of the block. Paused time is never
  credited, and manual sessions can be added, edited, deleted or undone.

### Reliability

- State schema 3 with migrations. Saves are compact and written off the main
  thread; quit flushes the queue before exit.
- Daily backups, corrupt-file quarantine and recovery, plus a diagnostics
  export and a Settings health check.
- Garmin sync has a timeout, drains both pipes and reports warnings without
  blocking a break.
- A single-instance lock stops two copies from overwriting the same state.

### Meetings

- A Meetings tab in Summaries: current week, week-over-week comparison, next
  week with a configurable load limit, and weekly history.
- Occupied hours are the union of meeting intervals; solo blocks, declined,
  free, cancelled and all-day events are excluded.
- Camera and microphone activity in meeting apps is detected, replacing the
  scheduled block when a call overlaps it and counting the rest as ad-hoc.

### Interface

- First-launch onboarding covering privacy, calendar and notification
  permission, and defaults.
- Quick-break submenu, wind-down and lunch cards, a confirmation inbox, and a
  wind-down flow with End day / Keep working / Reflect.
- Plan timeline shows now, done, passed, taken and skipped states.
- Accessibility labels and identifiers across the status item, session,
  confirmation, standing card and onboarding controls.
- Light mode only, with the real version and build in About.

### Quality

- 165 behavioural checks, including session timing and no-double-count cases.
- GitHub Actions workflow runs `make test` on macOS.
- Release DMG packaging restored, with README and decision log kept in sync.

## 1.1.1 — 2026-11-27

- Show the real version in Settings.
- Drop the menu-bar-only wording.

## 1.1 — 2026-11-27

- Desktop window with overview, activities, journal and summaries.
- Editable activities and custom equipment.
- DMG packaging.

## 1.0 — 2026-11-27

- First release: menu-bar workday coach, break engine, guided breaks, journal,
  summaries, optional Garmin and AI insights.
