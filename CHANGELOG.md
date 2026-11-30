# Changelog

## 1.2.2 — 2026-11-30

### Interface

- The standing/walking card on the overview, day summary and reflection turns
  sage green once the day's target is reached, matching the goal list.
- The plan timeline highlights whatever is running now and falls forward to the
  next item between blocks, so the current focus never disappears. What has
  already passed is dimmed.

### Quality

- 273 behavioural checks pass on the release build.

## 1.2.1 — 2026-11-30

### Sessions and credit

- Any activity can be started on demand, not just the one the engine picked:
  standing block, walking pad, lunch or a short break, at a preset or custom
  length. It credits the confirmed window and reschedules the next break like
  any other session.
- A standing block, walking pad, lunch or custom activity is labelled as that
  instead of "in a break", so a session that is still work reads as work in the
  window, the menu bar and the overview.

### Interface

- Box breathing turns the corner with each phase: in across the top, hold down
  the right, out along the bottom and hold up the left, even with a custom
  rhythm.
- The time field opens a searchable quarter-hour list with an exact-minute
  option, instead of a clock face.

### Quality

- 273 behavioural checks, including breathing geometry and active-session
  wording.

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

- State schema 4 with migrations. Saves are compact and written off the main
  thread; quit flushes the queue before exit.
- Daily backups, corrupt-file quarantine and recovery, plus a diagnostics
  export and a Settings health check.
- Garmin sync has a timeout, drains both pipes and reports warnings without
  blocking a break. Tokens live only in the macOS Keychain: the helper receives
  them on stdin and never writes them to disk.
- Loading the sample year parks your real state first, and clearing the samples
  restores it instead of deleting a year of records.
- A break that was running at quit is restored on the next launch. Drafts,
  filters and a pending Garmin code survive closing and reopening a window.
- A single-instance lock stops two copies from overwriting the same state.
- Existing 1.1 data skips the new onboarding, keeps its targets for the day in
  progress, and the pre-demo backup is only removed after the restored file is
  safely on disk.
- Custom working days reach the weekly summary and the heat map. The old
  weekend-off setting folds into the per-day schedule once, so turning a
  weekend day on in Settings now sticks, and a weekend you explicitly start
  counts as work instead of a day off. A one-off weekend session counts toward
  the week, while an explicit day off stays out of its totals.
- The Meetings section follows the same custom workweek: a Tuesday–Saturday
  schedule keeps Saturday's calls, a one-off weekend call is counted, and a
  week only freezes once its last workday has ended. Weekly AI insights cover
  the whole week and wait for the last configured workday instead of assuming
  Friday.
- A lunch reminder no longer offers the next break's Start, Snooze and Skip
  actions.
- Backups, journal export and backup restore refuse to run while the sample
  year is loaded, so samples cannot overwrite real records. A calendar
  selection change applies immediately, even when a refresh is already running,
  and rebuilds the frozen meeting weeks from the new selection.
- Finishing onboarding closes its window and opens the main window instead of
  showing step one again.
- Quitting retries a failed background save, and an old session notification
  cannot confirm a different ending that happens to be waiting. An old standing
  banner likewise cannot start or dismiss a different call. Deleting an
  "ate at desk" lunch skip brings the lunch prompt back.
- An active Zoom meeting is a call, not a screen share, so it no longer
  suppresses breaks for its whole length. Adding a session in Summaries uses
  the date of the day being viewed.
- A manually generated insight for the week in progress no longer suppresses
  the automatic end-of-week summary.
- Activities saved by an older build keep their minutes even when newer fields
  are missing. A reflection for an earlier day uses that day's figures, and
  clearing the sample year resumes a session that was running before it.

### Meetings

- A Meetings section in the sidebar: current week, week-over-week comparison,
  next week with a configurable load limit, weekly history, conflicts,
  exceptions and detected calls.
- Occupied hours are the union of meeting intervals; solo blocks, declined,
  free, cancelled and all-day events are excluded.
- Camera and microphone activity in meeting apps is detected, replacing the
  scheduled block when a call overlaps it and counting the rest as ad-hoc.

### Interface

- Desktop window with a sidebar: overview, today's plan, activities, journal,
  summaries and meetings. The menu bar stays for quick actions.
- Activities can be edited after the fact: time, exercise, length and outcome,
  plus add and delete. Totals and goals follow.
- Equipment is user-editable: switch built-ins off, remove what you do not own,
  add it back, or create your own with a name, length and movement flag.
- Notification permission shows its real state: Connected when allowed, and an
  Open Settings link with an explanation when macOS has already recorded a no,
  instead of a button that silently does nothing.
- First-launch onboarding covering privacy, calendar and notification
  permission, and defaults.
- Quick-break submenu, wind-down and lunch cards, a confirmation inbox, and a
  wind-down flow with End day / Keep working / Reflect.
- Plan timeline shows now, done, passed, taken and skipped states.
- Accessibility labels and identifiers across the status item, session,
  confirmation, standing card and onboarding controls.
- Light mode only, with the real version and build in About.

### Quality

- 240 behavioural checks, including session timing, no-double-count cases,
  custom equipment, custom workweeks, recomputed activity totals, backup
  restore, lenient time parsing and AI privacy.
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
