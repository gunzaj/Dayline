# Dayline

A macOS workday coach. It times movement breaks around your calendar, walks you
through them, and keeps a private journal of how the work felt. It lives in the
menu bar for quick actions and has a desktop window with the overview, your
activities, the journal and all summaries.

No account. Calendar and Garmin are read-only. Everything except an optional AI
insight stays on the Mac.

## What it does

- **Break engine.** Works out the free gaps between meetings, then schedules
  standing, walking, breathing, squat, mobility and grip breaks inside them.
  Escalates from a quiet banner to a full-screen overlay on every display and
  Space. Pauses while the mic, camera or a conferencing app is in use.
- **Guided breaks.** Box breathing with a moving square, rep counters, step
  cards, pose sequences, balance intervals, grip sets with rest, 30-minute
  lunch away from the desk. Every session starts and ends with your explicit
  confirmation; a suggestion never counts on its own. Standing and walking
  share one moved-minutes bucket, so a session is never counted twice.
- **Your equipment.** Switch the built-in equipment on or off, remove what you
  do not own, and add your own with a name and a session length.
- **Editable activities.** Change the time, exercise, length or outcome of
  anything logged, delete it, or add what was missed. Totals and goals follow.
- **Journal.** Free entries plus a 4×4 mood grid (energy × pleasantness), with
  no default square. Guided reflection prompts at the end of the day.
- **Summaries.** Day, week and year. Standing, breaks, lunch, longest seated
  stretch, meetings, stress, Body Battery, goals and streaks. A 52×5
  heatmap of workdays with switchable metrics.
- **Meetings.** Its own sidebar tab: accepted, tentative and unanswered meetings,
  occupied hours, week-over-week load, next week, weekly history, conflicts,
  exceptions and detected calls. Only meetings with other participants count;
  an invitation drops out once declined, and ad-hoc calls are tracked separately.
- **Garmin, optional.** Stress, Body Battery, sleep and HRV tune the intensity
  of the day. Read-only, through a bundled Python helper.
- **AI insights, optional.** Bring your own Anthropic, OpenAI or
  OpenAI-compatible key. Only the aggregates you allow leave the Mac. Keys live
  in the Keychain.

## Build

Requires macOS 14+ and the Swift toolchain. This project builds with the
Command Line Tools alone; no Xcode project, no external Swift packages.

```sh
make test     # swift build + 352 behavioural checks + release build
make build    # dist/Dayline.app, ad-hoc signed
make install  # copy to /Applications and launch
make dmg      # dist/Dayline-<version>-<arch>.dmg, drag to Applications
```

To try it without waiting for real data:

```sh
make run      # launches dist/Dayline.app with a year of sample data
```

Sample data is written only when the store is empty. `DAYLINE_DEMO=1` is the
switch.

## Release

Version 1.2.3 (`CFBundleVersion` 11). `make test` must pass before packaging; the
DMG is built from the same release binary:

```sh
make test
make dmg      # dist/Dayline-1.2.3-arm64.dmg
```

The app is ad-hoc signed, not notarised. On another Mac, right-click the app
and choose Open the first time, or approve it in System Settings → Privacy &
Security. Release notes live in `CHANGELOG.md`.

## Garmin (optional)

```sh
./scripts/setup-garmin.sh
```

This finds Python 3.12+ (Homebrew `python@3.13` works), creates a venv in
`~/Library/Application Support/Dayline/Garmin/venv`, and installs
`garminconnect==0.3.20`. Then connect from **Settings → Garmin**. The password
goes straight to Garmin through the helper. Only the session token is kept, in
the macOS Keychain. MFA is supported.

## Privacy

- State: `~/Library/Application Support/Dayline/state.json`, atomic writes off
  the main thread, a daily backup, and quarantine plus recovery for corrupt
  files. Settings → General has a health check and a diagnostics export.
- Secrets: Keychain only. Never in the JSON.
- Calendar: EventKit, read-only, selected calendars only.
- Journal export: one Markdown file per day plus a JSON dump, to a folder you
  pick.
- AI: off until you add a key. Calendar titles and journal text are separate
  toggles and default to off for titles.

## Layout

```
Sources/DaylineCore     scheduling, break engine, storage, summaries, AI, Garmin
Sources/Dayline         AppKit shell, SwiftUI screens, system services
Sources/DaylineChecks   behavioural checks (no XCTest needed)
scripts                 build, install, test, Garmin helper
docs/DECISIONS.md       why the app is shaped this way
```

## Design

The interface follows the v4 prototype: warm paper background, Sun Orange accent
(`#F27D16`), sage green for progress, amber for a due break, blue for calm/focus, red for an overlay
that has escalated. Rounded type for headings, system sans for body, monospaced
digits for times and metrics.
