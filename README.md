# Dayline

A macOS workday coach. It times movement breaks around your calendar, walks you
through them, and keeps a private journal of how the work felt. It lives in the
menu bar for quick actions and has a desktop window with the overview, your
activities, the journal and all summaries.

No account. Garmin is read-only. The calendar is read-only unless you switch on
the lunch hold. Everything except optional AI requests stays on the Mac.

## What it does

- **Break engine.** Works out the free gaps between meetings, then schedules
  standing, walking, breathing, squat, mobility and grip breaks inside them.
  Escalates from a quiet banner to a full-screen overlay on every display and
  Space. Pauses while the mic, camera or a conferencing app is in use.
- **Guided breaks.** Box breathing with a moving square, rep counters, step
  cards, pose sequences, balance intervals, grip sets with rest, a walk
  outside, eye rest, a water refill and a 30-minute lunch away from the desk. Steps, reps
  and rests are paced, spoken and shown full screen. A session you start
  counts when it ends, with Undo; a suggestion never counts on its own. Standing and walking
  share one moved-minutes bucket, so a session is never counted twice.
- **Learns from you.** Exercises you keep turning down are suggested last, and
  breaks are spaced further apart in hours you usually skip as busy. Four weeks
  of history, computed locally, with a switch and a plain list of what changed.
- **Activity targets.** Say how much of each activity you want, in sessions or
  minutes, per day or per week. Whatever is behind is suggested first. The week
  summary shows the mix you did against the mix you wanted.
- **A plan you can edit.** Today's plan shows where each break will land and
  which exercise is likely. Pin a different one to a slot, or pick where to
  take a meeting. A card says whether the day can reach your targets and which
  calls to stand for when it cannot.
- **Catch-up pacing.** Behind on breaks, they come sooner. Ahead, they spread
  out. Always inside the range you set.
- **Your equipment.** Switch the built-in equipment on or off, remove what you
  do not own, and add your own with a name, a session length, steps and an
  intensity.
- **Editable activities.** Change the time, exercise, length or outcome of
  anything logged, delete it, or add what was missed. Totals and goals follow.
- **Journal.** Free entries plus a 4×4 mood grid (energy × pleasantness), with
  no default square. One tap saves; up to three words (each square has its
  own, or type yours) and what is driving the mood are optional. Guided
  reflection prompts at the end of the day.
- **Summaries.** Day, week and year. Standing, breaks, lunch, longest seated
  stretch, meetings, stress, Body Battery, goals and streaks. A 52×5
  heatmap of workdays with switchable metrics.
- **Patterns.** Stress before and after each kind of break, set against what
  happens when you skip one. Plus day-level patterns: meetings against mood,
  sleep against skipped breaks, lunch against energy. No AI involved.
- **Meetings.** Its own sidebar tab: accepted, tentative and unanswered meetings,
  occupied hours, week-over-week load, next week, weekly history, conflicts,
  exceptions and detected calls. Only meetings with other participants count;
  an invitation drops out once declined, and ad-hoc calls are tracked separately.
  When next week is over your limit, it lists which meetings to decline, answer
  or halve, and the open blocks left to protect.
- **Lunch hold, optional.** Keeps one busy "Lunch" event a day in a calendar
  you pick, so colleagues stop booking over it. Off by default. It is the only
  thing Dayline writes to a calendar.
- **Garmin, optional.** Stress, Body Battery, sleep and HRV tune the intensity
  of the day. Read-only, through a bundled Python helper.
- **AI, optional.** Bring your own Anthropic, OpenAI or OpenAI-compatible key
  for weekly insights, your own questions, a morning break plan and a short
  paragraph after each reflection. Only the aggregates you allow leave the Mac.
  Keys live in the Keychain.
- **Automation.** `dayline://` links start a break, set focus, save a journal
  entry or open a screen, from Shortcuts, Raycast, a Stream Deck or `open`.
- **Desk display, optional.** A small round touch screen (Waveshare
  ESP32-S3-Touch-AMOLED-1.75C) shows the next break and meeting, runs the box
  breathing square, and starts, snoozes or ends a break. Bluetooth, off by
  default. See `docs/DEVICE.md`.
- **Light and dark.** Follows macOS, or pick one.
- **Travel.** Work hours follow the Mac's time zone. Logged days keep the date
  you lived them.

## Build

Requires macOS 14+ and the Swift toolchain. This project builds with the
Command Line Tools alone; no Xcode project, no external Swift packages.

```sh
make test     # swift build + 1,055 behavioural checks + release build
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

Version 1.2.4 (`CFBundleVersion` 19). `make test` must pass before packaging; the
DMG is built from the same release binary:

```sh
make test
make dmg      # dist/Dayline-1.2.4-arm64.dmg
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

## Desk display (optional)

```sh
make device   # build the firmware and flash the display over USB
```

Then switch it on in **Settings → Desk Display**. Setup, what it shows and
what is sent to it are in `docs/DEVICE.md`.

## Privacy

- State: `~/Library/Application Support/Dayline/state.json`, atomic writes off
  the main thread, a daily backup, and quarantine plus recovery for corrupt
  files. Settings → General has a health check and a diagnostics export.
- Secrets: Keychain only. Never in the JSON.
- Calendar: EventKit, selected calendars only. Read-only until you switch on
  the lunch hold, which creates and moves its own "Lunch" events and touches
  nothing else.
- Journal export: one Markdown file per day plus a JSON dump, to a folder you
  pick.
- AI: off until you add a key. Calendar titles and journal text are separate
  toggles and default to off for titles.
- Desk display: off until you switch it on. It gets the time, the next break,
  the current or next meeting and the running session over unencrypted
  short-range Bluetooth; meeting titles have their own switch.
- Patterns, break effects and the adaptive engine run on the Mac. Nothing is
  sent.

## Automation

```sh
open "dayline://break/breathe?minutes=3"
open "dayline://focus?minutes=60"
open "dayline://journal?text=Shipped%20it"
```

Settings → General lists every link. In the Shortcuts app, use the Open URLs
action. Native Shortcuts actions need App Intents metadata, which only an Xcode
build produces, so this build has none.

## Layout

```
Sources/DaylineCore     scheduling, break engine, storage, summaries, AI, Garmin
Sources/Dayline         AppKit shell, SwiftUI screens, system services
Sources/DaylineChecks   behavioural checks (no XCTest needed)
scripts                 build, install, test, Garmin helper
docs/DECISIONS.md       why the app is shaped this way
```

## Design

Light mode follows the v4 prototype. Dark mode keeps the same hues on warm
near-black. Light: warm paper background, Sun Orange accent
(`#F27D16`), sage green for progress, amber for a due break, blue for calm/focus, red for an overlay
that has escalated. Rounded type for headings, system sans for body, monospaced
digits for times and metrics.
