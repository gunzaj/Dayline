# Workday Coach — Product Spec

Nov 27, 2026 · @Gunther

## Purpose and principles

Workday Coach is a native macOS menu-bar app that gets one remote worker out of the chair: it times movement, breathing, standing and lunch around the calendar and Garmin state, and closes each day with a short journal.

**User:** one person, fully remote, working from home on a Mac. Sits for hours, eats lunch at the desk. Owns a standing desk, walking pad, prana mat, balance board and hand grips. Wears a Garmin. Work calendar is Google Workspace, synced into macOS Calendar.

**Principles**

- **Never break a meeting.** Breaks land in gaps, not on top of calls.
- **Right break for the state.** Stressed → breathe. Drained → walk or stretch. Fresh → squats or grips.
- **Escalate, don't nag.** Start quiet, get louder only when ignored.
- **Guide, don't just remind.** Every break opens a guided session with a timer or animation.
- **Reflect, not just track.** The journal and weekly insights tie mood and energy back to how the day was spent.
- **Personal and local-first.** Single user, data on the Mac. Only AI insights leave the device, to a provider you choose.

## A typical day

The day runs as one loop: plan in the morning, nudge through the day, reflect at the end.

1. **Day starts.** The day starts when you say so. After five minutes of activity, from two hours before your work hours, Dayline asks "Has your workday started?" and a yes starts the day from when the activity began. Start day works at any time.
2. **Morning plan.** The app reads today's calendar and last night's sleep, HRV and Body Battery. It sets today's targets and drafts a break plan, a protected lunch window and the calls to take standing. A quick check-in asks for mood and energy.
3. **Through the day.** The break engine re-plans every few minutes. When a break is due and you are free, it escalates from menu bar hint to notification to full-screen overlay.
4. **Breaks.** Each break opens a guided session. You start it, and it counts when it ends. You can change or undo it.
5. **Calls.** Before a call that matches a standing rule, the app suggests the standing desk or walking pad. The suggestion stays available during the call, but it does not interrupt. Start late and only the remaining time is credited.
6. **Lunch.** The app protects a 30+ minute meeting-free window around midday and confirms you were away from the Mac.
7. **Free notes.** A global hotkey opens a journal entry at any time.
8. **Wind-down.** At 17:15, or when the last meeting ends if that is later, a gentle prompt opens the end-of-day reflection while you are still at the desk. Missed it? The next morning offers “Wrap up yesterday?” for the previous workday only. End day and Off today are always in the menu bar.
9. **Weekly.** Once a week the app builds a summary and, if enabled, AI insights across journal, calendar and Garmin data.

## Break engine

The engine decides when the next break happens and what kind it is. You set targets. The engine picks the moments.

**Targets (defaults, all editable)**

| Target | Default |
| --- | --- |
| Move at least every | 45–60 min of seated work |
| Standing / walking-pad time | 2 h per day |
| Breathing sessions | 2 per day, more when stressed |
| Lunch away from desk | 30 min, between 11:30 and 14:00 |
| Work hours | 09:00–17:30, Mon–Fri |

**Inputs**

| Input | Source | Used for |
| --- | --- | --- |
| Free/busy windows | macOS Calendar (EventKit) | Where a break can fit |
| Meeting length and run of back-to-back calls | macOS Calendar | Break right after long blocks |
| Seated time since last break | Mac activity minus standing and walking time; Garmin steps | When a break is due |
| Stress level | Garmin | Pick breathing vs movement |
| Body Battery | Garmin | Pick intensity |
| Sleep score and overnight HRV | Garmin | Set the day's intensity |
| Standing minutes so far | Your confirmed standing and walking sessions, plus short away-from-the-Mac time | Progress to daily target |

**How it decides**

1. **Is a break due?** Seated time passed the interval, or you just finished a long block of meetings. A running standing block, walking-pad session or confirmed standing call pauses the seated timer, so Mac activity alone never counts as sitting.
2. **Is there room?** You are free for at least the break's length. Inside a meeting, it waits for the next gap. If no gap is long enough, it offers a 2-minute micro-break.
3. **Which break?** Stress high → box breathing. Body Battery low or sleep poor → walk, stretch or mat. Otherwise → squats, grips, balance board. A standing block is offered when the daily standing target is behind.
4. **Variety.** The same exercise does not repeat twice in a row. Equipment you disabled is skipped.
5. **Re-plan.** Every 5 minutes and after each break, snooze or calendar change.

Thresholds such as “stress high” start from Garmin's own bands and are tuned in settings. A shortened version is used on days with poor sleep.

## Break catalog and guided sessions

Every break is fully guided: an on-screen session with an animation or timer, optional sounds, and a Done or Skip at the end.

| Break | Equipment | Length | Best when | Guidance |
| --- | --- | --- | --- | --- |
| Box breathing | None | 2–4 min | Stress high, before a hard call | Animated square, 4-4-4-4 count, soft tones |
| Squats | None | 2 min | Energy OK, long seated stretch | Rep counter, pace cue |
| Stand-up stretch | None | 2 min | Any time, micro-break | Step-by-step cards with timer |
| Standing block | Standing desk | 30 min | Standing target behind, focus work or a matching call | Countdown in the menu bar, sit-down cue at the end |
| Walking-pad session | Walking pad | 15–30 min | Low Body Battery, calls without screen share | Countdown, confirm at the end |
| Mat mobility | Prana mat | 5–10 min | Stiff after long sitting, poor sleep | Pose sequence with timer per pose |
| Balance board | Balance board | 5 min | Standing block, light energy boost | Interval timer |
| Grip sets | Hand grips | 2–3 min | Short gap, during reading | Sets x reps with rest timer |
| Lunch | None | 30+ min | Protected midday window | Away timer, welcome-back check-in |

**Equipment is configurable.** You add, remove or disable items in settings. Each item has its own exercises, lengths and guidance. The engine only suggests what you have enabled.

**Exercise library.** Exercises are data, not code: name, equipment, length, intensity, steps and guidance type. That makes it easy to add new ones later.

## Escalation and confirmation

A due break gets louder in three steps until you act. A session is never counted from the plan alone: you start it, and it counts when it ends.

**Escalation (defaults, editable)**

| Step | After | What you see |
| --- | --- | --- |
| 1. Hint | Break due | Menu-bar icon changes colour, break name shown on hover |
| 2. Notification | +5 min | macOS notification with Start, Later, Skip |
| 3. Overlay | +10 min | Full-screen overlay on all displays: one suggestion with Start, Later or Skip, Something Else |

- **Meetings pause escalation.** If a call starts, the break waits until the call ends.
- **Camera, microphone or screen sharing in use** also pauses it, so an overlay never lands in a call that is not on the calendar, including audio-only huddles and dictation. Apps that keep the microphone open all day go on an ignore list. After 90 min of open microphone with no calendar event, escalation stops at the notification instead of pausing.
- **Focus mode (1 h or 2 h).** One click in the menu bar caps escalation at the notification, with no overlay. It ends on its own, and the time still counts towards the longest seated stretch.
- **Snooze limit.** Up to 2 snoozes per break, then only Start or Skip.
- **Skip asks nothing.** The next break is a full interval away. Only a skipped lunch asks why.
- **Being away restarts the timer.** Back at the Mac, the app asks whether the time counts.

**What counts**

- **Start.** Nothing runs until you press Start, Start standing, or a notification action. A suggestion sits in the menu bar and the plan without counting.
- **End.** The session counts when the timer ends or you press Done, “I’m sitting down” or “I’m back”. For half an hour you can change the amount or undo it. Calls, time away and sessions that ended while the app was closed still ask first.

A standing call started late is capped at the end of the call. A 45-minute block started at 08:15 can credit 08:15–08:45 at most. The planned block is never credited in place of that window.

Idle time and Garmin steps can inform the break engine, but they cannot silently turn a suggestion into standing minutes. Closing the session window keeps the timer running.

## Calendar and standing-call rules

The app reads your Google Workspace calendar through macOS Calendar (EventKit), so there is no Google sign-in and nothing is written back.

- **Access:** read-only calendar permission on first launch. You pick which calendars count (e.g. work yes, family no).
- **Busy vs free:** events marked busy block breaks. All-day events, declined events and events marked free are ignored.
- **Long blocks:** a meeting of 60+ minutes, or 90+ minutes of back-to-back calls, triggers a break in the next gap.
- **Live changes:** the engine re-plans when the calendar changes.

**Standing-call rules**

Rules decide which calls get a standing or walking-pad suggestion 2 minutes before they start, and the suggestion stays available while the call runs. A call gets a suggestion when any include rule matches and no exclude rule matches. Exclude rules always win.

| Type | Rule | Example |
| --- | --- | --- |
| Include | Minimum length | 30 min or longer |
| Include | Title contains | “standup”, “1:1”, “sync” |
| Include | Attendee count | 6 or more people (you mostly listen) |
| Include | Recurring events | Only recurring meetings |
| Exclude | Title contains | “workshop”, “design review” |

Each include rule chooses standing desk, walking pad, or either. A matching call counts towards the standing target only after you start it or say you did; the calendar event alone never counts.

## Garmin integration

Garmin data comes from your own Garmin Connect account through the same unofficial web login that community libraries such as python-garminconnect use. It gives full data but can break when Garmin changes its login.

**Data pulled**

| Metric | Pull frequency | Used for |
| --- | --- | --- |
| Stress level (current + today's curve) | Every 15 min | Breathing vs movement |
| Body Battery (current + today) | Every 15 min | Break intensity |
| Steps (intraday) | Every 15 min | Inactivity context (never a substitute for confirmation) |
| Heart rate (intraday) | Every 15 min | Stress and recovery context |
| Sleep score and duration | Once in the morning | Day plan intensity |
| Overnight HRV status | Once in the morning | Day plan intensity |

**Freshness.** Garmin Connect only has what your watch last synced through the phone. Readings can lag by several minutes or more, so the engine treats them as recent context, not live sensors.

**Login and storage**

- You sign in once in settings. MFA codes are supported.
- Login tokens are stored in the macOS Keychain. The password is not kept after login.
- If the login breaks, the app keeps working on calendar and idle signals and shows a “Garmin offline” badge.

**Implementation.** A bundled Python helper built on python-garminconnect, with the version pinned. Garmin breaks unofficial login regularly, and updating a Python package is easier than maintaining a Swift port. Check that the library is still maintained before Phase 4.

## Journaling

The journal captures how the workday felt, in four ways, so mood and energy can be read next to what actually happened.

| Mode | When | What you enter | Time |
| --- | --- | --- | --- |
| Quick check-in | Morning plan, plus one optional check-in after lunch | One tap on the mood grid; optional words, drivers and one-liner | \~10 s |
| Free entry | Any time, global hotkey or menu bar | Free text, optional tags | As long as you want |
| End-of-day reflection | At wind-down (17:15, or after the last meeting), or the next morning if missed | Mood grid, optional words and drivers, then 2–3 guided prompts | 2–5 min |
| Guided prompts | Inside the reflection, or on demand | Answers to rotating questions | Part of the above |

**Mood grid.** Check-ins and the reflection use one 4×4 grid instead of two number scales, so there is no neutral default to fall back on.

- **Axes:** energy runs low to high (up), pleasantness runs unpleasant to pleasant (right). Stored as energy 1–4 and mood 1–4.
- **No middle, no default:** there is no centre cell and nothing is preselected, so every answer picks a side on both axes. Your last check-in is drawn as a dashed outline, as something to compare against, never as a preselection.
- **Quadrants:** Tense · wired, Energized · focused, Drained · flat, Calm · content. Cells get stronger towards the corners.
- **Words, optional:** the tap alone saves. After it you can pick up to three words. Each square offers four of its own (energy 4 with pleasantness 1: Overwhelmed, Stressed, Panicked, Furious), with the rest of the quadrant behind "More words" and a field for your own word. Words you use most come first, and a word you typed is offered again in that quadrant.
- **Drivers, optional:** Sleep, Workload, People, Health, Exercise, Food, Home, Weather. Any number. Patterns compares days that name a driver with days that name a different one.
- **Compared with Garmin:** insights set self-reported energy against Body Battery. Feeling Flat at Body Battery 71 points to mental fatigue from meetings, not low physical energy.

See it in [prototype v2](https://claude.ai/artifact/1s7cwbKGG2iwcc2LkzUgdJ#checkin).

**Guided prompts** rotate so the reflection does not go stale. Examples:

- What drained you today?
- What frustrated you, and was it in your control?
- What are you struggling with right now?
- What went well, even if small?
- What would make tomorrow 10% better?

**Context attached to each entry:** time, meetings around it, Garmin stress and Body Battery at that moment, breaks taken that day. You see this context next to the entry; it is what the AI insights work from.

**Privacy:** entries stay on the Mac. They leave only when AI insights run, and only to the provider you chose.

**Export:** one click exports the journal as one Markdown file per day (entries, check-ins and that day's stats) plus a full JSON dump, so entries are never locked inside the app's database.

## Summaries, goals and streaks

You get a summary at the end of every day and every week, daily goals with streaks, and a year heat map.

**Daily summary** (shown with the end-of-day reflection)

- Breaks taken, skipped (with reasons) and snoozed
- Standing and walking-pad minutes vs target
- Lunch: protected or missed, minutes away
- Longest seated stretch
- Meeting hours and longest back-to-back run
- Stress and Body Battery curve for the workday, with breaks marked on it
- Mood and energy from check-ins

**Weekly summary** (Friday after the day ends, or on demand)

- The same metrics per day, side by side
- Goals hit per day and current streaks
- Mood and energy trend for the week
- AI insights, if enabled (next section)

**Year heat map** (Year tab in Summaries)

A GitHub-style grid of the last 12 months: one square per workday, 52 week columns by Monday to Friday rows. Weekends are left out, and days off show as dashed empty squares.

| Metric | Each square shows | Darkest when |
| --- | --- | --- |
| Goals | Goals hit, 0–5 | All 5 goals hit |
| Mood | The day's mood quadrant colour (end-of-day reflection, else the last check-in); paler nearer the middle of the grid | A strong corner pick |
| Standing | Standing and walking minutes | 2 h target or more |
| Breaks | Breaks taken | 6 or more |
| Meetings | Meeting hours, in amber | 5 h or more |
| Stress | Average workday stress, in amber | 50 or more |

- Four summary numbers per metric, e.g. the average, days on target, and the best or worst weekday.
- One pattern line per metric, computed from your data, e.g. “Drained · flat days cluster on Wednesdays: 31 of 71”.
- Click a square for that day's mood word, goals, standing minutes, breaks, meeting hours and stress.
- Opens on the most recent months and scrolls sideways when the window is narrow.

See it in [prototype v4](https://claude.ai/artifact/1s7cwbKGG2iwcc2LkzUgdJ#year).

**Meeting load** (Meetings tab in Summaries)

Only meetings with at least one other participant count. Solo focus blocks never do. Weeks run Monday to Friday, and occupied hours are the union of meeting intervals, so a double-booking counts once. Load is occupied time over a fixed 40-hour week.

- Current week: scheduled meetings (accepted, tentative or unanswered), occupied hours, projected load and conflicts.
- This week vs last week: completed weekdays only, compared with the same weekdays last week.
- Next week: occupied hours, meeting count, conflicts and a warning when a configurable hour or load limit is crossed.
- Weekly history: a bar per week, backfilled from the calendar and frozen when each week ends.
- Exceptions: solo blocks, all-day, free, declined and cancelled events that were left out.
- Detected calls: camera or microphone activity in Slack, Google Meet, Zoom, Teams and similar apps. A call of at least two minutes replaces the scheduled block when it overlaps a meeting; the rest counts as an ad-hoc call.

**Goals and streaks**

| Goal | Default | Streak counts when |
| --- | --- | --- |
| Standing / walking time | 2 h | Target hit on a workday |
| Breaks taken | 6 | Target hit on a workday |
| Protected lunch | 1 | Lunch taken away from the desk |
| Breathing sessions | 2 | Target hit on a workday |
| End-of-day reflection | 1 | Reflection written |

Only workdays count. Days off, holidays and sick days are excluded and do not break a streak. Mark one with Off today in the menu bar, or ahead of time in Schedule settings.

## AI insights and providers

AI finds patterns across journal, calendar, breaks and Garmin data, for example “days with 4+ hours of calls end with lower mood and Body Battery under 30”. You choose the provider, including your own machine.

**When it runs**

- Weekly, with the weekly summary
- On demand: “What's been draining me lately?” from the insights screen
- Optional: a one-paragraph reflection after the end-of-day entry

**What it receives:** daily aggregates (meeting hours, breaks, standing time, stress and Body Battery summaries, sleep, mood, energy) plus the journal text for the period. No raw calendar titles unless you allow it in settings.

**What it returns:** 3–5 observations, each tied to the days it is based on, and 1–2 suggestions. Insights are saved next to the summary they belong to.

**Providers**

| Provider | Setup | Data leaves the Mac to |
| --- | --- | --- |
| Anthropic (Claude) | API key | Anthropic |
| OpenAI | API key | OpenAI |
| Custom (OpenAI-compatible) | Base URL, model name, optional API key | Your server, e.g. the beast machine on your network |

One provider is active at a time. You can test the connection in settings. API keys are stored in the Keychain. If the provider is unreachable, the summary is shown without insights and retried later.

## Screens and settings

The app lives in the menu bar and has a desktop window with the overview, today's plan, activities, journal and summaries. Settings, the check-in, the reflection and sessions open in their own windows.

**Screens**

| Screen | Opens from | Shows |
| --- | --- | --- |
| Menu-bar popover | Click the icon | Next break and countdown, today's progress rings (standing, breaks, lunch), Garmin stress and Body Battery, Start break now, New journal entry, Start/End day, Focus mode (1 h / 2 h), Off today |
| Break overlay | Escalation step 3 | Break name, why now (e.g. “58 min seated, stress rising”), Start, Later or Skip, Something Else |
| Guided session | Start on any prompt | Animation or timer for the exercise, Done, Skip |
| Check-in | Morning plan, some breaks | Mood grid, optional words and drivers, one-liner field |
| Journal | Hotkey, popover | Entry editor, past entries with their context |
| End-of-day reflection | Wind-down prompt, or “Wrap up yesterday?” the next morning | Daily summary, mood and energy, guided prompts |
| Summaries and insights | Popover | Day, week and year views, streaks, year heat map, AI insights |
| Settings | Popover | Tabs below |

**Settings tabs**

- **Schedule:** work hours per weekday, auto-detect on/off, wind-down time (default 17:15), days off.
- **Breaks:** targets, intervals, escalation timings, snooze limit, Focus mode lengths, microphone ignore list. Counting is fixed: only what you start, or say yes to, is counted.
- **Equipment:** add, remove, disable items and their exercises.
- **Calendar:** which calendars count, long-block thresholds, standing-call rules.
- **Garmin:** sign in, sign out, sync status, stress thresholds.
- **Journal:** check-ins (morning and end of day, optional after lunch), prompt set, global hotkey, export to Markdown or JSON.
- **AI:** provider, key or base URL, model, what data is shared, test connection.
- **General:** launch at login, sounds, appearance (follows macOS by default; Light or Dark overrides it).

## Architecture, data model and storage

Everything runs on the Mac. Only Garmin sync and AI insights talk to the network.

&#91;embedded content: architecture · inputs, on-device core, what you see\]

Signals flow left to right into the break engine; only the insights job sends data off the Mac, to the provider you pick.

**Stack**

- Swift + SwiftUI, a menu-bar item plus a regular desktop window, launch at login via `SMAppService`
- Calendar: EventKit, read-only
- Idle time: IOKit HID idle time, plus sleep/wake and screen-lock notifications
- Camera and microphone in use: CoreMediaIO and CoreAudio device-running checks
- Prompts: UserNotifications; overlay = one borderless window per display, shown over full-screen apps on every Space without switching Spaces (window collection behavior: join all Spaces, full-screen auxiliary)
- Storage: SwiftData on disk; secrets (Garmin tokens, API keys) in the Keychain
- Garmin: one isolated module wrapping the bundled Python helper (python-garminconnect, version pinned)
- AI: one client with two formats, Anthropic Messages API and OpenAI-compatible chat completions
- Built and run locally from Xcode; no App Store, no notarisation needed for personal use

**Data model**

| Entity | Key fields |
| --- | --- |
| WorkDay | date, start, end, start/end source (auto, manual), off day, targets |
| BreakEvent | type, planned at, source calendar event, escalation step reached, confirmed start, confirmed end, outcome (done, skipped, snoozed), skip reason, verified by (confirm, or legacy auto/honor) |
| Exercise | name, equipment, length, intensity, steps, guidance type |
| Equipment | name, enabled |
| StandingRule | kind (length, title, attendees, recurring), value, target (desk, pad, either), enabled |
| HealthSample | time, stress, Body Battery, steps, heart rate |
| DailyHealth | date, sleep score, sleep duration, HRV status |
| CheckIn | time, energy 1–4, mood 1–4, quadrant, words (0–3), drivers, note |
| JournalEntry | time, kind (free, reflection), text, prompt answers, mood check-in (reflections), context snapshot |
| Insight | period, provider, model, observations, suggestions |

## Build phases

Five phases, each ending in something you use every day. Garmin comes after the core loop works on calendar and idle signals alone.

1. **Core loop.** Menu-bar app, work hours with auto-detect and manual start/stop, Off today, idle detection, pause on camera, microphone and screen sharing, Focus mode, overlay on every display and Space, fixed-interval breaks, three-step escalation, explicit start and end confirmation, equipment list, 3–4 guided sessions (box breathing, squats, standing block, walking pad).
   - Done when: you use it for a full week and it gets you up at least every hour.
2. **Calendar.** EventKit access, breaks only in gaps, long-block breaks, protected lunch, standing-call rules, adaptive timing on calendar + idle.
   - Done when: no overlay ever lands in a meeting, and lunch is protected on most days.
3. **Journal and summaries.** Check-ins, free entry with hotkey, wind-down prompt and “Wrap up yesterday?”, end-of-day reflection with guided prompts, journal export to Markdown and JSON, daily and weekly summaries, goals and streaks, year heat map. Remaining guided sessions (mat, balance board, grips).
   - Done when: you write a reflection on most days and the weekly summary is worth reading.
4. **Garmin.** Bundled Python helper with login, 15-minute sync, stress and Body Battery driving break choice, sleep and HRV shaping the day plan. Garmin signals inform the plan; they never replace session confirmation.
   - Done when: break type visibly follows your stress and energy.
5. **AI insights.** Provider settings (Claude, OpenAI, custom OpenAI-compatible), weekly insights, on-demand questions.
   - Done when: the weekly insights point out at least one pattern you had not noticed.

## Risks and open questions

**Risks**

| Risk | Impact | Mitigation |
| --- | --- | --- |
| Garmin changes its login or blocks unofficial access | Garmin data stops | App keeps running on calendar + idle; Garmin isolated in one module; “Garmin offline” badge |
| Garmin data lags behind real time | Wrong break type at the moment | Treat it as context; weigh calendar and idle signals higher |
| Overlay appears in an unscheduled call | Embarrassing interruption | Pause escalation while camera, microphone or screen sharing is active |
| Prompt fatigue | You start ignoring it | Snooze limit, variety rule, Focus mode, skip reasons feeding the tuning |
| Journal text sent to a cloud AI | Private data leaves the Mac | Provider choice, custom endpoint on your own machine, data-sharing toggles |
| An app keeps the microphone open all day | Breaks never reach the overlay | Ignore list; after 90 min with no calendar event, stop at the notification |

**Open questions for you**

- [ ] Is Garmin as phase 4 the right order, or should it move earlier?
- [ ] Keep or drop these proposed defaults: 2-snooze limit, skip reasons, weekly summary on Friday.
- [ ] Where should the app's code live, e.g. \~/Developer/WorkdayCoach? The prototype is in a workday-coach folder inside the prototypes repo for now.
- [ ] Final name: shortlist Homestretch and Breather.

**Decided**

- Garmin login: bundled Python helper on python-garminconnect, version pinned.
- Check-ins: morning and end of day by default, one optional after lunch.
- Calendar: read-only in v1.
- Standing-call rules: include rules match any, exclude rules always win.
- Appearance: follows macOS unless overridden in settings.
