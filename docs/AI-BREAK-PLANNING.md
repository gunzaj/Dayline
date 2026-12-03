# AI break planning

Dec 1, 2026 · @Gunther · Status: draft, revision 3

How to let the model choose breaks without putting a network call in the break path.

## Problem

Today AI is an after-the-fact analyst. `AIClient.insights` runs once a week or on
request, reads daily aggregates, and returns prose stored in `state.insights`.
Break choice is a fixed priority ladder in `BreakEngine.chooseExercise`: lunch
window, stress, low battery or sleep, standing deficit, then a rotating pick
from the normal kinds. It never sees the week, the journal or the mood trend,
and it cannot trade off "you slept badly and had four hours of calls yesterday"
against "your standing target is behind".

The ladder is right about safety and timing. It is thin on judgment.

## Goals

- A suggestion that reads the current state and the last seven days: stress,
  Body Battery, sleep, mood, energy, breaks taken and skipped, seated time,
  calendar load.
- One automatic model call per workday, not one per break.
- The break still fires on time when the provider is down, slow, rate limited
  or returns garbage.
- Every suggestion names a real exercise from the user's available catalog and
  fits the gap it is offered in.
- Opt-in, with the same data-sharing rules as insights.

## Non-goals

- No chat. The on-demand action is a single request with a fixed output shape.
- No autonomous scheduling of start times. `BreakEngine` and `Planner` keep
  every timing, escalation and gap decision.
- The model does not choose break length. `ExerciseDef.minutes(for:)` stays the
  one calculation for the session timer and goal credit.
- No model-authored medical, injury or safety advice.
- No change to escalation, media pause, focus cap, snooze or meeting protection.
- Not a replacement for `reflectionParagraph`, which is still unimplemented.

## Principles

- **AI is never on the critical path.** `BreakEngine.decide` is synchronous and
  runs every tick. It must never await a network call.
- **The rules are the fallback, not the competition.** A missing, stale or
  invalid suggestion degrades to exactly today's behavior.
- **Validated, not trusted.** Model output is a set of ids and reasons. Unknown
  ids, disabled equipment, exercises that do not fit the gap and unknown gaps
  are dropped before anything is stored.
- **Bounded.** At most two automatic calls a day, a daily cap on manual calls,
  a token ceiling per call, and the same 1 MB response cap as insights.
- **Separate from insights.** Break planning has its own busy flag, error
  field and attempt record. A failed or slow plan never blocks, delays or
  shows up in the insight flow, and the reverse.

## Shape

Two features, one shared prompt and parser.

### 1. Morning break plan (automatic)

One call per workday. It returns an ordered list of exercises for each of
today's free gaps.

**Trigger.** After the day starts, wait for the first calendar refresh and, if
Garmin is connected, the first Garmin sync. Do not wait longer than 10 minutes
after day start. Without Garmin, or when the sync fails, send the request with
the health data that exists. A plan that lands after the first break was due is
fine: it applies from the next break.

**Storage.** Keyed by `dayKey` on `AppState`, so a relaunch does not pay twice:

```swift
public struct BreakPlan: Codable, Equatable, Sendable {
    public var dayKey: String
    public var createdAt: Date
    public var provider: String
    public var model: String
    /// Hash of the settings that change the catalog or the gaps: enabled
    /// equipment, disabled and customized exercises, work hours, lunch window.
    /// Not health data and not the calendar. See Staleness.
    public var settingsFingerprint: String
    public var items: [BreakPlanItem]
    public var usedItemIDs: [String]  // items a started break has consumed
    public var note: String?          // one sentence about the day, optional
    public var rejectedCount: Int     // items dropped by validation
    public var shadowPicks: Int       // shadow week: rule-picked breaks the plan also had an item for
    public var shadowMatches: Int     // ...and how many were the same exercise
}

public struct BreakPlanItem: Codable, Equatable, Sendable {
    public var id: String             // assigned by the app, not the model
    public var gapStart: Date         // the free gap this item belongs to,
    public var gapEnd: Date           // as it was when the plan was made
    public var order: Int             // 0 = first break in this gap
    public var exerciseID: String
    public var why: String            // <= 140 chars, shown verbatim
    public var confidence: Double     // 0...1, informational
}
```

A long free gap holds several breaks, so a gap gets up to three items in order.
When a break starts from a planned item, its id goes into `usedItemIDs` and the
next break in that gap takes the next unused item. When a gap runs out of items,
the ladder picks.

`AppState.breakPlans: [String: BreakPlan]`, one entry per day, pruned in
`pruneDerivedHistory`. Keep 30 days, not the 3 years insights keep.

**Attempts.** Persist one record per day, so the retry rule survives a relaunch:

```swift
public struct BreakPlanAttempt: Codable, Equatable, Sendable {
    public var dayKey: String
    public var attemptedAt: Date
    public var count: Int             // automatic attempts today
    public var outcome: Outcome       // .stored, .empty, .failed(String)
}
```

`AppState.lastBreakPlanAttempt: BreakPlanAttempt?`. Settings reads its status
line from it.

### 2. On-demand advice (manual)

A button in the popover's next-break card, "What should I do now", and a
secondary action on the due card, "Pick something else". One request, which
answers with a single item for the gap containing now. The user can start it
immediately.

"Pick something else" first shows the ladder's next pick with the current
exercise excluded, with no network call. The AI answer replaces it when it
arrives. Escalation keeps running on the original due time while the request
is in flight. The turned-down exercise is left out of the catalog sent to the
model and named in the request, so the answer cannot be the same pick.

An answer asked for before the break is due is a preview: if a stress, Body
Battery, sleep or lunch rule sets the break when it comes due, the rule wins
and the answer is dropped. "Pick something else" is asked on the due card, so
it stays.

Answers are cached on `(dayKey, gap start, gap end, last exercise id)` so
tapping twice does not bill twice. The cache clears when a break starts or the
gap changes, and never serves an exercise the user just turned down.

## Input

Break planning needs a different job and a smaller answer than insights, so it
does not reuse `AIPrompt.system()`. Add `AIPrompt.breakSystem()` and
`AIPrompt.breakDataset(state:now:plan:health:)`.

The dataset is today plus the trailing six days:

| Field | Source | Notes |
| --- | --- | --- |
| Date key, weekday, workday or off | `AppState.days` | Same format as insights |
| Meeting hours, longest back-to-back run | `Planner` / `Meetings` | Counts and durations only |
| Standing minutes, breaks taken, breaks skipped | `WorkDay` | |
| Lunch minutes | `WorkDay` | |
| Stress average, Body Battery start and end | `Summarizer.metrics` | |
| Sleep score, HRV status | `DailyHealth` | |
| Energy, mood, mood words, drivers | `CheckIn` | `energy` and `mood` (1 to 4), up to three `words` from the built-in list, and `drivers` from the fixed list. A word the person typed is free text and is never sent. Neither is `note`. |
| Journal text | `JournalEntry` | Only when `ai.shareJournalText` |
| Calendar titles | `CalendarEvent` | Only when `ai.shareCalendarTitles` |

Plus the live block:

- now, work start and end
- today's free gaps from `DayPlan.freeGaps`, each with start, end and minutes
- for on-demand: the gap containing now, its remaining minutes and its end
- current stress and Body Battery
- seated minutes since the last break
- last break kind and exercise id
- standing deficit against today's target
- what was done today per exercise, and the ids held back right now
- the available catalog: id, name, kind, `minutesLow`, `minutesHigh`, required
  equipment, intensity, last done

The catalog is the important part. The model must choose from it, not invent.

Prompt rules, in the same voice as the insight prompt:

- Only suggest an exercise whose `minutesLow` fits the gap.
- Up to three exercises per gap, in the order they should happen.
- Stress or a rough night outranks the seated timer. Say which measurement
  drove the choice.
- Do not repeat yesterday's kind twice in a row when an alternative fits.
- No moralising, no diagnosis, no medical advice.
- Strict JSON only.

Response shape:

```json
{
  "note": "Short day off-call after a bad night; keep it light.",
  "gaps": [
    { "start": "10:30",
      "items": [
        { "exerciseId": "breathing-box",
          "why": "Stress 62 and five hours of sleep. Start gentle.",
          "confidence": 0.7 },
        { "exerciseId": "stand-stretch",
          "why": "Second break in a long free morning.",
          "confidence": 0.5 }
      ] }
  ]
}
```

`start` identifies the gap. Times are `HH:mm` in the Mac's time zone. The app
resolves them against today's work window, not midnight of `dayKey`: when the
work window crosses midnight, a time earlier than work start belongs to the
next calendar day. This also avoids timezone parsing differences between
providers.

On-demand uses the same item shape without the `gaps` wrapper:
`{ "exerciseId": ..., "why": ..., "confidence": ... }`.

## Validation

`BreakPlanBuilder.validate(raw:plan:state:now:)` runs on every response before
storage. Per item, drop and count:

1. `exerciseId` exists in `ExerciseLibrary.everything(settings:)` and is in
   `ExerciseLibrary.available(settings:)`. Disabled exercises and missing
   equipment are out.
2. The gap `start` matches the start of a gap in today's `DayPlan.freeGaps`,
   within one minute. Unknown gaps drop all their items.
3. `exercise.minutesLow <= gap minutes`. The model does not send minutes; the
   engine's `minutes(for:)` sets the length at use time.
4. The gap has not ended.
5. `why` is trimmed, collapsed to one line and cut at 140 characters.
6. Lunch: if lunch is untaken and the gap overlaps the protected window, drop
   any item that is not the `.lunch` kind. Anywhere else, or once lunch is
   taken, drop any item that is the `.lunch` kind. The engine's lunch rule wins.
7. At most three items per gap and twelve in total, kept in the model's order.
   The same exercise twice in one gap is kept once.

Entries the parser cannot read (no exercise id, no gap start) count as dropped
too.

The app assigns item ids and `order` after validation.

If zero items survive, store nothing and record the attempt as `.empty`. The
app behaves as if AI were off. Gaps with no valid item fall back to the ladder
at use time.

## Engine integration

The engine changes where the exercise comes from, not whether or when a break
happens.

### Matching an item

A pure function in core picks the item, so `decide` holds no plan logic and the
matching is testable on its own:

```swift
BreakPlanBuilder.item(for date: Date, plan: BreakPlan?, gaps: [TimeRange],
                      settings: AppSettings, now: Date) -> BreakPlanItem?
```

It returns the first unused item, by `order`, whose original gap overlaps the
current free gap containing `date`, as long as the exercise is still available
and its `minutesLow` fits the minutes left in the current gap. Anything else
returns nil. A `.lunch` item is never returned: it is stored for the Plan view,
and the engine's lunch rule decides when lunch happens.

### Precedence

`chooseExercise` gains an optional `planPreference: BreakPlanItem?` and one new
step in the ladder:

```
if lunch is due                         -> lunch (unchanged)
if stress >= stressHigh                 -> box breathing (unchanged)
if gap < 2                              -> nil (unchanged)
if planPreference is set, not held back -> that exercise
if standing is behind, not low energy   -> standing block
else                                    -> rotation over what fits the gap
```

Revision 4: low Body Battery and poor sleep no longer replace the plan with
the walking pad. They hold back intensity-3 exercises, so a gentle planned pick
stands and a hard one is passed over. `BreakEngine.heldBack` also holds back
what was turned down today and standing or walking once the moved goal is met;
`BreakPlanBuilder.item(…, excluding:)` steps past those items. See "Learning
from the record" in `DECISIONS.md`.

Rationale: lunch, stress, Body Battery and sleep are measurements, and the
ladder already handles them conservatively. The plan replaces the judgment
calls: whether a standing block beats a short break, and which ordinary
exercise to do. That covers most breaks.

### Before the break is due

Today `decide` returns before `chooseExercise` while `now < due`, so
`decision.exercise` is nil and the next-break card shows only a time. With a
plan, the not-yet-due branch calls `BreakPlanBuilder.item(for: due, ...)`. When
it matches, `decide` sets `exercise`, `kind`, `isPlanned` and `planWhy` on the
decision. Without a match, the branch behaves as today. Before the day's first
deadline exists, the same lookup runs for the time the seated timer will reach
its interval.

At due time `chooseExercise` runs as usual. A health rule can still replace the
previewed exercise. That is intended: the preview is a plan, the due card is
the decision.

### Decision and start

- `BreakDecision` gains `isPlanned: Bool`, `planWhy: String?` and
  `planItemID: String?`.
- `startBreakNow` keeps reading `decision.exercise`. Because the not-yet-due
  branch now fills it, "Start early" starts the planned exercise instead of
  `available.first`.
- When a break starts with a `planItemID`, `AppModel` appends it to the plan's
  `usedItemIDs` and stores it on the `BreakEvent`.
- When a due planned break is skipped, the skipped `BreakEvent` carries the
  `planItemID` and the item counts as used, so the next break in the gap gets
  the next item. Undoing the skip frees the item again. A snooze keeps it.
- `breakLength` and the confirmation window are unchanged.

### Staleness

A plan is used only while all of these hold:

- `plan.dayKey == todayKey()`
- `plan.settingsFingerprint == currentSettingsFingerprint()`

Health is not in the fingerprint. Garmin syncs every 15 minutes, and the
engine's stress, battery and sleep rules already respond to new readings.

Calendar changes are checked per item, not per plan, through
`BreakPlanBuilder.item`. A meeting that lands at 10:15 over a 10:30 slot
shrinks or removes that gap. Items that no longer fit drop to the ladder, and
the rest of the day's plan stays in use. The plan does not re-request after a
calendar change; "What should I do now" covers that case.

A plan whose settings fingerprint no longer matches is requested again once,
inside the same two-calls-a-day budget. After that the rules pick for the rest
of the day.

### Timing

`BreakEngine.decide` stays pure and synchronous. It receives the plan through a
new `breakPlan: BreakPlan?` input next to `plan: DayPlan?`, and
`AppModel.recomputeDecision` passes `state.breakPlans[todayKey()]`. Nothing in
the decision path awaits.

## Settings

Add to `AISettings`, with decode fallbacks in its field-by-field decoder:

```swift
public var breakPlanning: Bool = false          // off by default
public var onDemandBreakAdvice: Bool = true     // gated by breakPlanning
public var applyBreakPlan: Bool = false         // shadow until switched on in Settings → AI
public var planningModel: String = ""           // empty = same as model
```

Settings → AI gets a card above "What leaves this Mac":

| Control | Default | Copy |
| --- | --- | --- |
| Morning break plan | Off | One request a day. The plan suggests exercises for today's free gaps; the timer and escalation stay local. |
| Ask on demand | On (when planning is on) | A button in the popover for a fresh suggestion when the plan is stale or does not fit. |

A status line under the toggle, same pattern as `aiTestResult`, read from
`lastBreakPlanAttempt`: "Last plan: today, 6 of 7 gaps, 2 suggestions
dropped." or "Using rules. No key set." or "Using rules. Provider unreachable
at 09:12."

### Separate state

- `AppModel.planBusy` for break planning. `aiBusy` stays for insights, so
  `checkWeeklyInsight` never skips because a plan is in flight.
- `AppModel.breakAdviceError` for on-demand failures, shown only in the popover
  card. `aiError` stays reserved for insights and keeps appearing only where it
  does today.
- Morning plan failures never toast and never block a break. They are recorded
  in `lastBreakPlanAttempt` and shown only in Settings.

## Cost, latency and limits

| Path | Calls | Output cap | Timeout | Retry | Failure behavior |
| --- | --- | --- | --- | --- | --- |
| Morning plan | Up to 2 per workday | 2400 tokens; a cut-off answer from a custom endpoint is asked for once more with reasoning headroom | 90 s | Existing `sendWithRetry` | Fallback to rules; the Plan screen shows the reason and "Try again" |
| On-demand | 1 per gap, cached; 10 per day | 600 tokens | 20 s | None | Rule pick stays; `breakAdviceError` in the card |

- `AIClient.buildRequest` takes `maxTokens` and `timeout` parameters. Today it
  hardcodes 1400 tokens and 90 s.
- No call on an off day, a day that never starts, or with
  `settings.showDemoData` on.
- No call when `ai.breakPlanning` is off.
- A failed morning plan retries once, at least three hours after the first
  attempt. An `.empty` result is not retried that day: the same inputs would
  most likely produce the same answer.
- On-demand is rate limited to one request per five minutes and ten per day.
  The count lives in `AppState.breakAdviceUsage`, so a relaunch keeps it.
- The second automatic call is either the retry of a failed plan or the
  re-request of a plan the settings overtook, never both.

## Privacy

The break plan sends the same class of data as an insight: aggregates plus the
opt-in journal text and calendar titles. It adds live values (current stress,
Body Battery, seated minutes), today's free gap times and the exercise catalog.

The catalog includes custom exercises, and their names are text the user wrote.
They are sent whenever planning is on.

It never sends raw Garmin samples, attendees, event descriptions, check-in
notes, or journal entries while `shareJournalText` is off.

The settings notice card is updated to say the daily plan is sent when the
toggle is on, and to list custom exercise names, the built-in mood words and
the mood drivers.

## UI

- **Popover, next-break card.** Before the break is due, a matching plan item
  shows its name, length and `planWhy` in muted text under `why`. A small "AI"
  chip marks planned suggestions. Secondary button "What should I do now" when
  on-demand is on.
- **Due card.** Same, plus "Pick something else". The model's sentence shows
  so the reason before a break is not only "58 min seated".
- **Overlay.** One extra line under the existing reason. No new buttons.
- **Plan view.** Planned items get a subtle accent border and the `why` line.
  Used items show as done.
- **Summaries.** Unchanged. Weekly insights and break planning are separate
  calls and separate records.

## Code map

| File | Change |
| --- | --- |
| `Sources/DaylineCore/Models.swift` | `BreakPlan`, `BreakPlanItem`, `BreakPlanAttempt`, `BreakAdviceUsage`, `AppState.breakPlans`, `AppState.lastBreakPlanAttempt`, `AppState.breakAdviceUsage`, `BreakEvent.planItemID`, coding keys, lossy decode |
| `Sources/DaylineCore/AIClient.swift` | `AIPrompt.breakSystem/breakDataset`, `planBreaks(state:now:plan:health:)`, `adviseBreak(...)`, `maxTokens` and `timeout` on `buildRequest`, shared balanced-JSON parse |
| `Sources/DaylineCore/BreakEngine.swift` | `breakPlan` input on `decide`, plan lookup in the not-yet-due branch, `planPreference` step in `chooseExercise`, `isPlanned`/`planWhy`/`planItemID` on `BreakDecision` |
| `Sources/DaylineCore/Planner.swift` or a new `BreakPlanBuilder.swift` | `validate`, `item(for:plan:gaps:settings:now:)`, `HH:mm` resolution against the work window, settings fingerprint |
| `Sources/DaylineCore/Settings.swift` | four new `AISettings` fields with defaults and decode fallbacks |
| `Sources/Dayline/AppModel.swift` | morning trigger next to `checkWeeklyInsight`, `runBreakPlan`, `askForBreakAdvice`, `planBusy`, `breakAdviceError`, attempt record, cache, mark items used on break start, prune |
| `Sources/Dayline/Views/SettingsView.swift` | planning card and status line |
| `Sources/Dayline/Views/PopoverView.swift` | planned chip, `planWhy`, "What should I do now", "Pick something else" |
| `Sources/Dayline/Views/BreakOverlayView.swift` | one reason line |
| `Sources/Dayline/Views/PlanView.swift` | planned badge, used state |
| `Sources/DaylineChecks/main.swift` | checks below |

## Tests

Extend the existing check executable; no network. Inject a fake `HTTPTransport`
the way `testConnection` is already tested.

Parsing and validation:

1. Valid JSON with three gaps produces a plan with their items, correct gap
   matching and correct `Date` resolution from `HH:mm`.
2. `HH:mm` resolution for a work window that crosses midnight puts 00:30 on the
   next calendar day.
3. Unknown `exerciseId`, disabled exercise and missing equipment each drop one
   item and increment `rejectedCount`.
4. An item whose `minutesLow` exceeds its gap is dropped.
5. An item for a gap start that matches no free gap is dropped.
6. A lunch-window item that is not `.lunch` is dropped.
7. Truncated or prose-wrapped JSON produces zero items, an `.empty` attempt and
   no crash.

Engine:

8. `chooseExercise` with a `planPreference` returns it; with nil it returns the
   ladder's pick.
9. A stress spike above `stressHigh` overrides a planned walking pad. Low Body
   Battery keeps a planned standing block and overrides planned squats.
10. `decide` before the break is due returns the planned exercise, `isPlanned`
    and `planWhy`. Without a plan, `exercise` stays nil as today.
11. After the first item in a gap is marked used, the next break in that gap
    gets the second item, and after the last item the ladder picks.
12. A calendar event added over one gap drops that gap's items. Items in other
    gaps still match.
13. A new Garmin reading does not change `settingsFingerprint` and the plan
    stays in use. Disabling a piece of equipment changes it and the plan stops
    being used.

App and state:

14. Decoding an old `state.json` without `breakPlans` or `lastBreakPlanAttempt`
    yields empty values and does not drop other fields.
15. With planning off, or `showDemoData` on, no request is built.
16. Without Garmin connected, the morning trigger fires 10 minutes after day
    start.
17. A failed morning plan leaves `aiBusy` and `aiError` untouched, and a
    weekly insight due the same tick still runs.
18. A relaunch after a failed attempt does not retry before three hours have
    passed. A relaunch after an `.empty` attempt does not retry that day.
19. `breakDataset` contains no check-in `note`, no attendees, no event
    descriptions, and no journal text while `shareJournalText` is off.

## Rollout

Two phases, both behind `breakPlanning`.

1. **Shadow, one week.** `applyBreakPlan` is false. The plan is requested,
   validated, stored and shown in Plan view and in the Settings status line.
   The engine ignores it. Measure rejected items per plan, the share of items
   dropped as stale, and how often the plan and the ladder picked the same
   exercise. `rejectedCount`, `BreakPlanBuilder.staleItemCount` and the plan's
   `shadowPicks` / `shadowMatches` hold these, and the Settings status line
   shows them. When the ladder picks the plan's exercise, that item is marked
   used so the next comparison in the gap is against the next item.
2. **Applied, one week.** `applyBreakPlan` is true. Compare breaks with a
   `planItemID` against breaks without one in the existing activity list:
   skip rate, snooze count and confirmation rate.

Make planning the default only if applied breaks are skipped no more often than
rule-picked ones. When it ships, `applyBreakPlan` defaults to true and the flag
is removed.

Since the build after 1.2.3 the switch between the two phases is a toggle,
"Let the plan choose the exercise" in Settings → AI. `ShadowAgreement` adds up
`shadowPicks` and `shadowMatches` across the stored plans and shows the result
beside it, so the decision to switch is made with the numbers in view.

## Open questions

- A separate `planningModel` is useful for cost: a small model for a short
  ranking task, Sonnet for the weekly insight. Worth measuring during the
  shadow week before exposing the field in Settings.
- Does the mood word leak more than the numeric score? Built-in words and
  drivers are fixed options, so they seem equivalent, and they are listed in
  the privacy notice. A word the person types is free text; it is filtered out
  by `MoodVocabulary.shareable` before the request is built.

## Decided in revision 3

- Lunch belongs to the engine's lunch rule. The plan never supplies it.
- A plan made stale by a settings change is requested again once, within the
  two automatic calls a day.
- On-demand limits are persisted.
- "Pick something else" excludes only the turned-down exercise, in the request
  itself. The model may agree with the ladder's alternative.
- A skipped planned break uses up its item and records `planItemID`, which the
  phase 2 skip-rate comparison needs.
- Advice taken before a break is due does not outrank a measurement rule.

## Decided in revision 2

- The model does not choose break length; `minutes(for:)` stays the only
  calculation.
- Planned breaks count the same in summaries. `BreakEvent.verifiedBy` stays
  `confirm`. `planItemID` is recorded only to compare the two in rollout.
