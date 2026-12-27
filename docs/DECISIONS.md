# Decisions

Why Dayline is built the way it is, including the constraints that shaped it.

## Name

The spec's open question offered Homestretch or Breather. The repo and the
brief are Dayline, so the app, bundle ID (`com.gunther.dayline`) and menu-bar
label are all Dayline.

## No Xcode: SwiftPM plus a hand-assembled bundle

This Mac has only the Command Line Tools, and the SDK ships without the SwiftUI
macro plugin. Consequences:

- `@State`, `@StateObject`'s macro expansion, `@Observable` and SwiftData's
  `@Model` all fail to compile (`external macro implementation ... not found`).
  The app uses `ObservableObject`/`@Published` and one small `ObservableObject`
  per screen instead of `@State`.
- There is no XCTest, so `Sources/DaylineChecks` is a plain executable with 1,055
  assertions. `make test` runs it. A GitHub Actions workflow runs the same
  target on macOS.
- There is no `.xcodeproj`. `scripts/build.sh` compiles with SwiftPM, copies the
  binary into `Dayline.app/Contents/MacOS`, adds `Info.plist`, icons and the
  Garmin helper, then ad-hoc signs with `codesign --force --sign -`. The
  hardened runtime is deliberately not enabled: for an ad-hoc signature it has
  no Team ID to validate against, and TCC suppresses the calendar prompt,
  returning "not granted" without ever showing a dialog.

SwiftData was the first storage choice and was abandoned for the same macro
reason, not for a design objection. `Store` is a hand-rolled Codable JSON store:
atomic temp-file writes, a `.bak` copy, and quarantine of a corrupt file so the
app starts instead of crashing.

The periodic save encodes and writes on a serial utility queue, so a large
journal never stalls the menu bar. Quit flushes the queue before the process
exits, and a restore flushes first so an older write cannot overtake a newer
one. `state.json` and backups are both compact JSON, written through the same
serial queue so two saves cannot land out of order. `AppState.version` is 3 and migrations are applied on
decode, so an older file opens without losing sessions, dismissals or device
sync state.

## One movement bucket

Standing minutes and walking-pad minutes are two descriptions of the same
thing: time away from the chair. Keeping them apart made a walking session
count once as standing and again as walking, and made the standing goal
impossible to reason about. `DayMetrics.movedMinutes` now returns
`standingMinutes` only. `BreakAccount.rebuild` is the single place a confirmed
session lands, and every kind writes to the same bucket. `walkingMinutes`
remains in the model so older files still decode, but nothing adds to it.

## AppKit shell, SwiftUI screens

`MenuBarExtra` cannot show a coloured countdown title or open arbitrary
windows the way the prototype needs. Dayline uses `NSApplication` with
`.regular` activation policy (Dock icon plus a main window), an `NSStatusItem`
with a template icon and a text title, and an `NSPopover` hosting
`PopoverView` for quick actions. The main window is one `NSWindow` +
`NSHostingView` with a sidebar: overview, today's plan, activities, journal and
summaries. Settings, the check-in, the reflection and the session are separate
windows tracked by route, so a second click focuses the existing one.

The break overlay is one borderless window per `NSScreen`, at `.screenSaver`
level with `canJoinAllSpaces` and `fullScreenAuxiliary`, so it lands over full
screens and on every Space. The overlay itself stays click-through-free because
its only job is Start, Later or Skip, or Something Else.

## Time model

`TimeOfDay` is minutes since midnight, independent of date. `DayKey` is a local
`YYYY-MM-DD` string. All planning happens in local time; there is no timezone
database and no travel handling. Day boundaries come from the per-weekday
schedule, with a wind-down prompt before the end of work hours.

Defaults: 09:00–17:30 Mon–Fri, wind-down 17:15, lunch window 11:30–14:00, five
goals (standing 120 min, six breaks, two breathing sessions, 30-minute lunch,
one reflection).

## Break engine

The engine is pure and deterministic given events, settings, health and the
current time; `DaylineChecks` exercises it without a UI. Decisions are ordered:

1. Day off or outside work hours: no prompts.
2. In a meeting or escalated overlay already showing: hold.
3. Media playing (`pauseOnMedia`): downgrade to a hint, never an overlay.
4. Microphone open: allow notifications but cap escalation after
   `openMicCapMinutes`, and skip overlays entirely for known conferencing apps.
5. Focus mode: notification only.
6. Otherwise: notification after `escalationNotificationAfter` minutes late,
   overlay after `escalationOverlayAfter`.
7. Snoozes are capped; after the cap the only choices are start or skip. They
   are one button, "Later" and then "Skip This Break", never two side by side.
   A skip gives no reason (`SkipReason.passed`), so it teaches nothing about
   the hour or the activity. The next break is a full interval away.
8. While I am away nothing escalates. See "Coming back".

Lunch is protected: no break is booked over the lunch gap, and the lunch break
gets its own timer. A long meeting or a long back-to-back run schedules a break
in the next free gap. Standing-call rules match on title, length, attendee count
or recurrence, as include or exclude.

## Screen-share detection is a heuristic

Without the Screen Recording permission there is no reliable way to know that a
screen is being shared. Dayline treats an open camera or microphone plus a
known conferencing app in the foreground as "in a call", and pauses escalation.
That covers Meet, Zoom, Teams and Webex in practice; a browser tab sharing in a
non-conferencing app can be missed. This is documented in Settings rather than
papered over with a permission request the app does not otherwise need.

## Confirmation

What I start counts when it ends, by the timer or by Done, "I'm sitting down"
or "I'm back". Changed in 1.3: a second question after every session was the
most frequent prompt in the app, and the answer was nearly always yes. The
counted card stays for half an hour with the amount and Undo, and Undo puts
the seated timer back.

Three things still ask, because I did not start them or Dayline did not see
them end: a call taken standing or walking, time away from the Mac, and a
session that ran out while Dayline was not running. "Decide later" keeps such a
question in an inbox that survives relaunch and midnight.

Reps are what the script reached, less any set I skipped ahead of. A session
ended before anything was done counts as nothing.

`SessionReducer` is a pure state machine (`start`, `pause`, `resume`, `extend`,
`tick`, `finish`, `confirm`, `discard`) with no UI or clock dependency.
`SessionSnapshot` answers "how much time is left" and "what would be credited"
for any instant, and `DaylineChecks` tests it directly. Paused time is
subtracted before crediting, so pausing cannot inflate a session. The session
window can pause, add five minutes, stop without credit, or be closed to hide
it while the timer keeps running.

Suggested blocks are not sessions. A standing call keeps its suggestion while
the call is running, but starting it late caps the timer at the end of the
block. A 45-minute block started at 08:15 can only credit 08:15–08:45. Planned
minutes are never used in place of the time that ran.

This replaces the old auto/honor verification setting. Idle time and steps can
still inform the break engine, but they cannot silently turn a suggestion into
standing minutes.

## Coming back

Being away from the Mac ends the sitting, whatever it was for, so it always
restarts the seated timer. Whether it counts is a question, because away is
not always moving.

- Away means locked or asleep for 5 minutes, or 10 minutes without input. The
  second is longer because reading looks the same. A call is never away.
- Counted time is half moving, capped at 30 minutes. In the lunch window, 15
  minutes or more asks about lunch instead and counts in full.
- Nothing is asked when a meeting covers most of the time or when a session I
  started does. "I Was Here" puts the timer back, with the time as sitting.
- The question leaves after 10 minutes. No answer means not counted.
- This replaces the silent credit of up to 5 minutes per absence.

`AwayTracker` and `AwayPolicy` are pure and checked in `DaylineChecks`.

## Guided sessions

`SessionScript` turns an activity into a timeline: get ready, then each step,
set and rest. The screen and the voice read the same one, so they cannot
disagree, and nothing needs a tap.

- The timing is read from the step's own words: "20 s each side" is two
  twenty-second steps. Steps are then stretched or repeated to fill the
  session. Reps take 3 seconds each and grips 2, and a reps session ends with
  its last rep, not on the minute.
- The position is worked out from the time left, so pausing, skipping ahead
  and a relaunch need no state of their own.
- Voice and full screen are both on by default and both stay off in a call or
  a meeting. The stage also stays off while a display is mirrored.
- The voice is the system one, on this Mac. Nothing is sent anywhere.

## Meeting load

Meetings are a separate analysis from the day plan's busy blocks. A meeting
counts only when it is timed, busy, not declined or cancelled, and has at least
one other participant. Solo focus blocks never count. The headline counts
accepted, tentative and unanswered meetings, and the same events drive hours.
An invitation stops counting once it is declined. All-day, free, declined and
cancelled events are listed as exceptions.

Weeks are Monday to Friday. Occupied hours are the union of meeting intervals,
so a double-booking counts once and each overlapping block is one conflict. Load
is occupied minutes over a fixed 40-hour week, which keeps weeks comparable even
when work hours or holidays change. The this-week comparison uses only completed
weekdays, like-for-like with the same weekdays last week, because a running
today would make this week look lighter than it is.

The next-week warning is configurable and fires when either an absolute hour
limit (15 h by default) or a load percentage (35% by default) is crossed. It
shows as a card in the Meetings tab, a menu-bar badge, and one notification when
the soonest week first crosses the threshold.

Camera and microphone activity in known call apps and browsers is recorded as a
`TalkSession`. A session needs at least two minutes and bridges short gaps, so
switching windows does not split a call. When a session overlaps a calendar
meeting it replaces that meeting's scheduled block; a call longer than its block
keeps the extra time as ad-hoc. A session with no calendar match is an ad-hoc
call. Nothing is counted twice.

Completed weeks are frozen into `meetingWeeks` when they end, and older weeks
are backfilled from EventKit once, so later calendar edits and cancellations
cannot rewrite history. The history chart shows the recent weeks; the snapshot
map keeps the full history.

## Garmin

The official Garmin API needs a partner programme. The practical route is
`python-garminconnect`, so the app bundles a small helper and talks JSON over
stdin/stdout. The helper and venv are deliberately outside the signed bundle:
the app is ad-hoc signed, and a venv inside `Contents/Resources` would break the
seal on every package update. The helper path is resolved at runtime; if Python
or the venv is missing, Garmin is simply offline and the rest of the app works.

Sync is read-only and capped at 400 days of history. The helper runs with a
120-second login timeout and a 60 + 30·(days + 1) second sync timeout,
and both output pipes drained concurrently, so a hung login cannot freeze the
app. Errors and warnings are shown in Settings, not as modal
alerts, because a failed Garmin sync must never block a break. The last device
sync and any helper warnings are kept in state and shown in the health check.

## AI

AI is opt-in and provider-agnostic: Anthropic Messages API, OpenAI Chat
Completions, or any OpenAI-compatible base URL. The prompt is built in
`AIPrompt` from daily aggregates; calendar titles and journal text are separate
opt-ins, both off by default. Journal text is the point of an insight, so the
AI screen offers it as a separate opt-in. The test connection call sends a tiny prompt so a bad key
fails fast without spending a weekly insight.

## Heatmap

The year view is 52 weeks × 5 workdays (Mon–Fri), as in the prototype. Weekends
and explicit days off are drawn as dashed empty cells, not as zeroes, so a day
off cannot look like a failed goal. Metrics are goals, standing, breaks, stress,
mood and energy; the default is goals.

## One copy, one writer

Two menu-bar copies writing the same `state.json` would silently overwrite each
other. `SingleInstance` takes an advisory `flock` on
`~/Library/Application Support/Dayline/dayline.lock` at launch. The second copy
shows a short alert and exits instead of racing the first.

## Onboarding and accessibility

First launch shows a three-step onboarding: what the app does and what leaves
the Mac, calendar and notification permission, then defaults. It can be
reopened from Settings. Appearance is System, Light or Dark, as the spec asked.
It is set on each window and the popover, never on `NSApp`: an app-wide
appearance reaches the status item too and draws it for the wrong menu bar. The
menu bar icon is coloured rather than a template, with a brighter tint on a
dark menu bar and a deeper one on a light menu bar.

Dark mode was cheap because no view spells a colour. Every token in
`Theme.swift` is one dynamic `NSColor` with a light and a dark value, resolved
against the appearance of whatever draws it. The heatmap ramp is opacity over
those tokens, so it needed nothing. The mood grid keeps its corners and dims
the four pale tiles around the centre, which would otherwise be the brightest
thing on a dark screen.

Controls carry accessibility labels and the menu-bar item is named for
VoiceOver. Every heatmap cell is a labelled button with its date and value, the
stress and Body Battery chart reads out its range and break count as one
element, each ring is one element with a percentage value, and the breathing
square announces each phase when VoiceOver is running. The status item still
shows a text countdown, but every action is reachable from the menu for
keyboard and assistive use.

## Learning from the record

Three analyses in `Learning.swift`, all pure and all local.

`BreakHabits` reads four weeks of taken and skipped breaks. "Not feeling it" is
a verdict on the exercise; "Busy" is a verdict on the moment, so it counts
against the hour and not the exercise. An exercise declined in 60% of at least
five judged offers moves to the back of the ladder. It is never removed, and it
is still offered when nothing else fits. An hour skipped as busy half the time
stretches the interval to its upper end, and a busy skip there waits for the
next hour. Lunch, high stress, low Body Battery and poor sleep are measurements
and still decide first. Settings shows each adaptation as a sentence, because
an engine that changes its mind silently is one you stop trusting.

The choice between ordinary exercises is a rotation, not a ladder. A fixed
order with "not the same kind twice" alternated between its first two entries
and never reached the rest, so custom equipment was never suggested.
`ExerciseHistory` reads the last 14 days of activities, and the pick is the
exercise that fits the gap and was done least today, then longest ago; the old
order only breaks ties. Sessions added by hand count as done.

Some exercises are held back for the moment (`BreakEngine.heldBack`): one
skipped today as "Not feeling it" or "Already moved"; standing, walking and
long custom sessions that count as moved time once the moved goal is met, or
after "Already moved" on one of them; and intensity-3 sets on a low-energy
day. Low energy used to mean "walking pad whenever 15 minutes are free", which
on a short night suggested the pad all day to someone who had walked for an
hour and a half. Held back is not removed: when nothing else fits, it is still
offered. The break plan steps past a held-back item without using it up, and
the model request lists the same ids under "Do not suggest today".

`BreakEffects` compares stress in the 25 minutes before a session with the
window 5 to 35 minutes after it. Stress falls on its own after a peak, and
breathing is offered when stress is high, so a raw drop would flatter every
break. The same measurement around skipped breaks is shown as the baseline to
beat.

`Correlations` splits the last 90 days in two, such as 4+ hours of meetings or
fewer, and compares mood, energy, skips or stress. A split needs five days on
each side and a real gap before it becomes a sentence. The copy says "goes
with", never "causes".

## Activity targets and pace

The five daily goals say how much to move. They never said what to do, so every
exercise took an equal turn. A target is an amount per activity, in sessions or
minutes, per day or per week. It is keyed by kind for built-in exercises, so
two mat sequences share one target, and by exercise id for the user's own.

The engine does not chase an unmet target all day. It compares progress with
pace, the share of the workday or work week that has passed, and pulls an
activity forward only while it is behind. One session of three by Tuesday
afternoon is on pace and changes nothing. That spreads a weekly target across
the week without a schedule. The pull sits after "held back" and before learned
habits in the ranking: a target is the user saying they want it, which outranks
"you usually turn this down", but not "I turned this down today" and not a hard
set on a low-energy day.

Targets are a separate list, not a sixth goal. Streaks, the heatmap and "goals
hit" all assume five fixed goals, and a missed grip session should not break a
streak. Breathing and lunch keep the targets they had. The targets are copied
onto each day with the other targets, so the week summary judges a past week by
what was wanted then.

Break count gets the same pace. A whole break behind moves the interval to the
short end of the user's range, a whole break ahead to the long end, and never
outside it. The range is the user's answer to "how often may I be interrupted",
and catching up is not a reason to overrule it.

## The plan is a forecast

Today's plan used to show one "Movement break" per free gap, so a three-hour gap
showed one break and the engine delivered three. `Planner.breakSlots` now walks
the day the way the engine does: one interval after the start, then one after
each break, waiting out meetings and treating lunch as a break.

`BreakForecast` names each slot by running `chooseExercise` forward, adding each
pick to the record before choosing the next. Without that, every slot would
name the same exercise. Stress is dropped for slots more than fifteen minutes
away, because it is a reading of this moment; Body Battery and sleep are kept.
The copy says "likely" because the real pick is made when the break comes due.

A pin is stored by the slot's start and holds until the next slot. Real breaks
drift with the interval, so a break up to twenty minutes early still takes the
pin. It wins over the AI plan, the rotation and what is held back, because it is
a choice made by hand for this break. Lunch and high stress are measurements of
now and still come first; the pin then waits for the next break in its slot.

`Feasibility` reads the same slots. For standing minutes it counts what is
done, the calls already marked for standing, and standing blocks that fit free
gaps of half an hour. Only when that falls short does it name more calls,
longest first. On a light day it says nothing, which is the point: a card that
always has advice gets ignored.

## Mood words and drivers

The square is the measurement; everything after it is optional. A required word
made the ten-second check-in fail on the days it matters most, when none of six
words fits. A check-in without a word is shown as its quadrant.

Words belong to a tile, not a quadrant: energy 4 with pleasantness 1 is not
energy 3 with pleasantness 2. The tile's four words come first and the rest of
the quadrant sits behind "More words", so the list a person scans stays short.
Up to three words, because mixed states are common and more than three stops
being a label. `CheckIn.word` is still written as the first of `words`, so an
older build reads a newer file.

A typed word is stored in the spelling of the built-in or earlier word it
matches, which keeps "focused" and "Focused" one word in the summaries. It is
free text like the note, so `MoodVocabulary.shareable` keeps it out of every AI
request. Typed words are not kept in settings: the check-in history is the
list, and a word comes back in the quadrant it was used in.

Drivers are a fixed list of eight so that days can be compared. `Correlations`
compares a driver only among days that name any driver. A day with no driver
says nothing about sleep either way, and every day from before drivers existed
would otherwise count against it.

The last check-in is drawn as a dashed outline. The grid still has no default:
the outline is not a selection and Save stays off until a square is tapped.
This replaces the earlier rule that the previous answer is not shown; judging
against this morning is steadier than judging from nothing.

## Meeting trim

A warning without a next step is noise. When next week crosses the limit,
`Meetings.trimPlan` ranks the meetings by how cheap they are to give up:
unanswered, tentative, double-booked, large, recurring, long. It stops once the
gap is covered. Saved time is the change in the union of intervals, so
declining one side of a full overlap counts as nothing and is not suggested.
Dayline does not decline anything. The list is for the person to act on.

## The lunch hold writes to the calendar

Protecting lunch inside Dayline does not stop a colleague booking over it. The
hold is the one exception to read-only: opt-in, one calendar the user picks,
one busy "Lunch" event per worked day for two weeks.

- Dayline only touches events carrying its marker. The marker is in the URL
  and repeated in the notes, because some servers drop the URL and an
  unrecognised hold would be duplicated every sync.
- Holds are filtered out when the calendar is read. Read back as a meeting, a
  hold would fill the gap it exists to protect.
- `LunchHold.changes` is pure and idempotent. Applying its result and calling
  it again returns nothing, which is what stops our own write from triggering
  another through the store-change notification.
- A hold the user dragged to another free slot stays there. A hold that has
  started is never moved. Days whose meetings have not been read get no hold.
- Switching off removes the holds ahead and leaves past ones as a record.

## Automation

`dayline://` links, parsed by `DaylineCommand` and carried out by the same
functions the buttons call. The parser is strict: an unknown verb, break or
screen is rejected, never guessed. No link deletes or exports anything, and
journal text from a link is capped at 4,000 characters, because any page can
ask macOS to open a URL. App Intents were the first choice and are not possible
here: their metadata comes from Xcode's build step.

## Travel

Work hours, lunch and the wind-down follow the Mac's time zone. That is the
right default for a person who travels and keeps local hours. Two things must
not follow it:

- The day a record belongs to. Check-ins and journal entries now store their
  `dayKey` when written. Deriving it from the timestamp moved an evening
  reflection to the next day after a flight east.
- A workday the new zone's date would orphan. Flying west far enough for the
  date to step back leaves today's work filed under tomorrow. `Travel.reconcile`
  carries it to the local date, joining it with a record already there.

Clock times of a day lived elsewhere are drawn in the current zone, and the day
view says so. Health samples are still bucketed by the current zone.

## Starting the day

The day used to start on its own at the first tick inside work hours. Nobody
saw it happen, so nobody had a reason to look at the plan it produced. Now the
start is always a decision: the Start day button, or a yes to "Has your
workday started?".

- The question needs five minutes of unbroken activity (pauses under two
  minutes count), from two hours before work hours until they end. Evenings,
  weekends and off days stay quiet.
- A yes backdates the start to when that activity began, never past the ask
  window, and credits the stretch as seated time. The first break is never due
  sooner than five minutes after the answer.
- "Not yet" snoozes for 30 minutes. An unanswered question stays on screen.
  "Day off" uses the existing off-day marker.
- It is Dayline's own floating panel, not a notification: it needs no
  permission, Focus cannot hide it, and it never takes keyboard focus.
- There is no "start automatically" setting any more. `DayEdgeSource.auto`
  stays for days already recorded.

## The main window's sidebar

The main window uses `NavigationSplitView`, not a hand-drawn column. The system
gives the sidebar its material, the collapse animation, the toolbar toggle,
arrow-key navigation and VoiceOver's "sidebar" rotor for free, and it will keep
following macOS as the look changes.

- The window is still built by hand in `AppDelegate`, because the app has no
  SwiftUI `App` scene. Its `NSHostingView` sets
  `sceneBridgingOptions = [.title, .toolbars]`, so the title, subtitle and
  toolbar declared in SwiftUI land on that window. This needs macOS 14, which
  is the minimum anyway.
- View > Hide Sidebar and the toolbar button drive one flag,
  `AppModel.sidebarVisible`.
- Settings is the last row of the sidebar, under the three groups, as well
  as in the app menu (⌘,) and behind the popover gear. It was taken out to
  match other Mac apps, and people went looking for it there first. The row
  is a button, not a selection: it opens the Settings window.
- The design spec allowed a fallback (keep the `HStack`, borrow the system
  sidebar material and the grouping) if the split view misbehaved in a
  hand-built window. It was not taken. Take it only for a fault that cannot be
  fixed on the split view itself.

## Coach chat

The Coach section (⌘3) is a conversation about today with the provider set up
in Settings → AI. It exists so the person can say what matters today and have
the rest of the app take it into account, instead of only reading what the
numbers say.

- **It sees what the break planner sees.** Every turn rebuilds the context
  from the state: `AIPrompt.breakDataset` (today, the last seven days, the
  catalog, journal text and meeting titles only when shared), then each break
  slot with what can still be done to it, the times a break can be added, the
  latest check-in and the latest insight. The context is rebuilt rather than
  carried in the history, so it is never stale.
- **One JSON envelope for every provider.** The reply is
  `{"reply", "ask", "priorities", "actions"}`, parsed like the insight and
  the break plan. Native tool use would tie the feature to Anthropic and
  OpenAI; a local model behind a custom endpoint can still answer in JSON,
  and a prose answer is shown as the reply.
- **It asks back.** `ask` is a question with up to four short answers drawn as
  buttons. On the first open of a day the app sends an opening request for
  the person, so the coach speaks first and asks what matters.
- **What matters is kept.** `priorities` is the whole updated list, at most
  five items. It is shown above the conversation and goes into the break
  planner's dataset as "What matters to me today", so the morning plan and
  on-demand advice read it. The person typed it to the same provider, so it is
  not held back by the journal toggle.
- **Changes need a tap.** An action is one of add, move, skip or restore a
  break, a focus block, or starting an activity. The app writes the card's
  words, checks it against `ChatPlanSnapshot` (built from the same rules as
  the Plan view's menus) when it arrives, checks it again when tapped, and
  then calls the same `AppModel` function a click would. The model never
  changes the plan by itself.
- **A working chat, not a diary.** One conversation per day, two weeks kept,
  pruned with the other derived history. Sample data blocks it, as it blocks
  the other AI features.

## What is intentionally not here

- No cloud sync, accounts or telemetry.
- No event creation or editing, except the opt-in lunch hold.
- No home-zone work hours while travelling. Hours are always local.
- No notification permission prompt until the first break would be due.
- No attempt to count steps from the Mac; Garmin steps are used when present,
  otherwise movement minutes stand in.

## Desk display

An optional companion screen (Waveshare ESP32-S3-Touch-AMOLED-1.75C), built
the way the rest of the app is: the logic is pure and checked, the shell is
thin.

- **Bluetooth LE, Mac as central.** USB would tie the display to a port on the
  Mac, and Wi-Fi would need a password on the device and a server in the app.
  Bluetooth needs neither and keeps everything in the room.
- **The display is a mirror, not a second brain.** It holds no plan and makes
  no decision. The Mac sends one small status whenever it changes; the display
  only counts down between updates. Every button sends a command that goes
  through the same function as the matching button on the Mac, so guards and
  messages cannot drift apart.
- **The Mac's clock rides in every status.** The board's own clock is unset
  out of the box, and the display has no internet to set it from.
- **Newest status wins.** A slow link never builds a queue: a status waiting
  to be written is replaced by the next one.
- **No pairing or encryption yet.** Bonding adds a failure mode on every
  re-flash, and the payload is small. The trade is written down in Settings
  and `docs/DEVICE.md`, titles have a switch, and the Mac only ever talks to
  the one display it first found.
- **ASCII on the wire.** The firmware's font has no accents, so the Mac folds
  them before sending rather than shipping a larger font.
- **A simulator instead of a test rig.** `firmware/sim` compiles the same
  screen code for the desk and renders every screen to an image. It is how a
  layout gets looked at in review and in CI.
- **Arduino core with pinned libraries.** Waveshare's own example for this
  board uses it, so display and touch setup follow a configuration known to
  work. The platform and each library are pinned in `platformio.ini`.
