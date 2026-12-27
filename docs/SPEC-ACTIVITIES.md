# Activities I define once, and breaks that offer the right three

Dec 16, 2026 · Gunther · Status: built on branch `activities-rebuild`, 1,476 checks pass, not yet used for a real day

- **Prototype:** [Dayline activities: three models](https://claude.ai/artifact/RffvY6xo1dqjecYsbyDaey), board "Hybrid · the one to build". Options A, B and C are on the same canvas.
- **Replaces** parts 1, 2 and 4 of `docs/ACTIVITY-MIX.md` (targets, pins, catch-up picking). Feasibility and the weekly mix change shape.
- **Rebuild, NOT a patch.** The data model for activities and the way a break picks one are both new.

## Problem

I can't tell Dayline what I want, and I don't trust what it suggests.

- **How much is one number.** A target is sessions OR minutes, per day or week. "3 sets of 10 grips, three times a day" can't be said. Reps live in each exercise's settings, apart from the target.
- **One activity, four places.** Equipment, the exercise library, per-exercise tweaks and activity targets are separate lists. Box breathing has a target in a fifth place, the daily goals.
- **The pick is a fixed ladder.** Lunch, stress, pin, AI plan, standing, targets, then a hard-coded rotation that starts with squats. I get one exercise and one reason. No alternatives, except skipping and waiting.
- **Pace is too eager.** A once-a-day target counts as behind from 09:05, so it grabs the first break of the day.
- **I find out too late.** Nothing tells me in the morning that grips won't happen three times today.

## Job to be done

When a break comes, I want to see the few things worth doing right now, picked from what I said I want, so I can start one without thinking and still hit my targets by the end of the day or week.

## Solution overview

Four steps, one per part of the prototype.

1. **Define (from option A).** An activity is a session and a count: 3 × 10 reps, three times a day. Plus when it can happen.
2. **Pace (from option B).** A session becomes due as the day or week passes. Daily targets start fresh every morning. Weekly targets carry a shortfall to the end of the week.
3. **Pick (from option C).** Everything that fits the moment gets one score out of 100. I see the top three and pick one.
4. **Forecast (from option A).** The same scorer, run over the rest of today, shows the likely plan and what will fall short. Read-only.

## 1. Defining an activity

One list: Settings › Activities. It replaces the Activity Targets card, the per-exercise tweaks and the activity half of the Equipment tab.

| Field | Values | Notes |
|---|---|---|
| Name | text | Built-in activities keep their guidance (breathing square, rep counter, pose cards) |
| Measured in | reps, minutes | Reps: sets × reps per set. Minutes: one number |
| One session | 3 × 10 reps, 10 min | The amount the menu offers and the log starts from |
| How often | number + per day / per week, or off | "Off" keeps the activity, startable by hand, never suggested |
| Best time | any, morning, afternoon | A preference. It moves the score, it does NOT block |
| Where | desk, floor, away | Floor and away never show in a call |
| In calls | no, camera off, any call | See "Calls and the camera" |
| Effort | light, moderate, hard | Hard is held back on a low-energy day or high stress |
| Equipment | optional link | Equipment I switch off hides its activities and keeps their history |

- Equipment stays as its own short list: what I own. It no longer carries activity settings.
- Steps for my own activities stay as they are today.
- The row reads as one sentence: "3 × 10 reps, 3 times a day · at the desk · camera-off calls too".

## 2. Pace

- **Done** counts sessions credited in the period: today for a daily target, this work week for a weekly one. Off days don't count, same as `ActivityTargets.weekPace` today.
- **Expected** is the count times the share of the work day (or week) that has passed.
- **Behind** is expected minus done, in sessions.
- A session is "due" once behind reaches half a session. Before that, it is "on pace".
- A met target stops pulling. It can still show up when nothing else fits.
- A missed day adds NO debt to the next day. The week view shows it as missed.
- A weekly shortfall carries to the last workday of the week, then resets.
- Partial sessions count partly. 20 of 30 reps is 0.7 of a session. One session counts at most 1.5.

## 3. Picking

### What gets filtered out first

- The session takes longer than the time I have. Time is until the next meeting, at most 20 min, or what is left of the call I'm in.
- The call doesn't allow it (see below), or it needs the floor or time away and I'm in a call.
- Its equipment is off, or its target is off.

### The score

| Part | Range | How |
|---|---|---|
| Due | 0 to 40 | 40 × (behind + 1) / 2, capped. 0 when met. High stress sets breathing to 40 |
| Fits now | 0 to 25 | 12 in a free gap, 20 in a call that allows it. +5 at its best time, −6 at the other. +3 when it uses the time. Hard: −8 under high stress, −12 on low energy. Light: +4 on low energy |
| Fresh | 0 to 15 | Minutes since its last session ÷ 12. 15 if not done today |
| You take it | 0 to 20 | How often I start it when it's shown, morning and afternoon separately |

- The card says why in two short facts, taken from the two strongest parts: "Due: 1 of 3 today · Works in this call".
- Each card shows the score as one bar split into the four parts.
- Everything below the top three is listed with the part holding it back, or the filter that removed it.

### The menu

> Changed in 1.3: a break suggests one activity, with Something Else for the next best. "Not now" became Later, then Skip. The score is behind "Why This?".

- Top three cards. The first is marked "Best fit".
- **Start** runs the session. **Not now** asks again in 15 min. **Show three more** pages on.
- Lunch keeps its own rule and comes first. It is NOT a card.

### Learning

- Every break moment records what was shown and what I started.
- "You take it" is starts ÷ shows over the last four weeks, per activity, morning and afternoon. Until an activity has been shown five times it counts as 50%.
- "Not now" counts as a show without a start for the first card only.
- Busy-hour learning for break timing stays as it is.

## 4. Forecast

- Runs the scorer over the rest of today's break moments: the engine's break slots plus every call.
- Each likely pick counts as done for the moments after it, so the plan shows a mix.
- In a call it shows something only if that thing is due. Otherwise the call row says nothing fits.
- **Feeds back into the score.** If the forecast says a daily target will be missed today, its "You take it" part is set to full for today. My habit can't veto a target. The card says "Would be missed today otherwise". The forecast runs twice to settle this.
- What is still short after that is listed with the reason: "Eye rest: likely 2 of 3 today. It needs you away from the desk, and the free gaps go to other things first."
- Read-only. Plan menus keep Move To, Skip and Add Break. Activity and Keep This Pick go away, because the pick happens at the break.

## Logging what I did

- When a session ends, the amount starts at the planned session, or at the rep counter's count where there is one.
- I can change it before logging. The log stores the amount and the credit.
- Lower than planned counts partly. Higher counts up to 1.5 sessions.

## Calls and the camera

- 1:1s and small calls (up to 4 others, `MeetingShape.oneOnOne` and `.small`) count as **camera on**. Large meetings count as **camera off**.
- Camera on: only activities set to "any call". Camera off: "camera off" and "any call".
- "Camera off in This Meeting" on a meeting's menu overrides the default for that title, like "Always for This Meeting" does for walking and standing today.
- The walk and stand suggestions from "Move during calls" become two activities in the in-call menu. What I did in this meeting before counts toward "You take it".

## What goes, what stays

| Today | After |
|---|---|
| `ActivityTarget` (sessions or minutes) | Count per day or week on the activity |
| `exerciseCustomizations`, `disabledExerciseIDs` | Fields on the activity, or "off" |
| `CustomEquipment` activity fields | An activity linked to the equipment |
| Daily breathing goal | Box breathing's own count |
| `BreakEngine.pick` ladder below lunch | Filters + score |
| Pins (`BreakPin`) | Gone |
| `BreakHabits.favor` / `isAvoided` | "You take it" |
| `ExerciseDurations` learned length | Gone for suggestions. The session amount is what I set |
| Feasibility card, activity part | Forecast shortfalls |
| Lunch rule, break timing, catch-up interval, busy hours | Unchanged |
| Standing minutes goal, "stand for these calls" advice | Unchanged |
| Break count, lunch and reflection goals | Unchanged |

## Rules

| Case | Result |
|---|---|
| Nothing fits | "Nothing you set up fits this moment." Start-by-hand stays available |
| Every target met | The menu still shows the best three, all with Due at 0 |
| High stress | Breathing goes to Due 40 and usually tops the menu. Hard activities lose fit |
| Low Body Battery or short sleep | Hard activities lose fit, light ones gain. Nothing is removed |
| A session started by hand | Counts like any other. Logged as not shown, so it doesn't teach "You take it" |
| Target edited mid-day | Today's copy updates, like `DayTargets.activities` today. Past days keep theirs |
| Equipment switched off | Its activities disappear from the menu and forecast. Targets and history stay |
| Target switched from per day to per week | Count × 3 as a starting point, editable |

## Options considered

| Option | For | Against |
|---|---|---|
| A. Daily protocol | Exact doses, the whole day visible | Rigid on packed days, needs constant re-planning |
| B. Weekly volume | Forgiving, sizes adapt | No daily rhythm, totals feel abstract |
| C. Coach menu | Choice, context, learns | Vague targets, cold start |
| **Hybrid** (recommended) | A's definition, B's pace, C's menu, A's forecast | Most work of the four. One scorer has to be right for the menu and the forecast both |

## NOT in scope

- Break timing. When a break comes stays as it is.
- Progression ("+5 reps next week").
- Pins or plans for future days.
- Weekend or off-day activities.
- The AI plan choosing activities. See open questions.
- A new design for the overlay. The cards go into today's overlay, popover and heads-up layout.

## Priority order

1. **Activity model and migration.** New `Activity`, Settings › Activities, old settings migrated. Suggestions still come from today's engine reading the new model.
2. **Scorer and menu.** Filters, score, top three in the overlay and popover, "why not" list in Today. Pins removed.
3. **Logging the amount.** Amount and credit on every finished session. Partial credit in pace.
4. **Forecast.** Scorer run forward, shortfalls, feedback into the score. Replaces the forecast and the activity part of Feasibility.
5. **Learning from shows.** Offer records, "You take it" from real data instead of the 50% default.
6. **Calls.** Camera rule, per-meeting override, walk and stand as in-call activities.
7. **Desk display.** Top card only, Start and Not now.

## For engineering

- **`Activity`** in DaylineCore: id, name, kind (for guidance), measure, sets, reps, minutes, count, period, best time, place, calls, effort, equipment id, steps. Lossy decoding like every other stored type.
- **Migration**, one time, on load:
  - Each available exercise becomes an activity with its customized amounts.
  - A sessions target becomes the count. A minutes target becomes count = minutes ÷ session minutes, rounded up.
  - Disabled exercises become count off.
  - The daily breathing goal moves onto box breathing.
  - Old keys stay in the file for one release, so a downgrade still opens.
- **`BreakEvent`** gains `amount` and `credit`. Missing means a full session, so old records keep counting.
- **`BreakOffer`** (new, saved): moment, shown ids in order, started id or nil. Pruned after four weeks.
- **`Scorer`**, pure: `score(activity, moment, history, health, learned, boost) -> Parts`. Used by the engine, the forecast and the checks.
- **`BreakEngine.pick`**: lunch rule, then the scorer. The stress branch, pins, plan preference and rotation go.
- **`BreakForecast.picks`**: rebuilt on the scorer, two passes, returns picks and shortfalls.
- **`MeetingShape`** decides camera on or off. The override is saved per title, next to the walk or stand choice.
- **Checks** to add:
  - A once-a-day target is not due at 09:05 and is due by 13:00.
  - A missed Monday adds nothing to Tuesday.
  - A weekly shortfall carries until Friday.
  - Camera on shows only "any call" activities.
  - The forecast's first row equals the menu's first card.
  - A target the forecast says will be missed gets the boost.
  - 20 of 30 reps credits 0.67.
  - Migration keeps every old target.

## Open questions

1. **AI plan.** Keep it as an override for its slot, or make it a bonus in "Fits now"? An override can put something on top that the score says is wrong, and the card can't say why. Proposal: a bonus.
2. **20 min cap.** Is one cap right for everyone, or does it belong in Settings next to "Move every"?
3. **Camera threshold.** Is "up to 4 others" right, or should small calls count as camera off and only 1:1s as camera on?
4. **Shrinking sessions.** If I log 20 of 30 reps five times in a row, should Dayline offer to lower the session to 20? Useful, but is it nagging?
5. **Score weights.** The ranges above come from the prototype. What tells us they're wrong after a week? Proposal: log every offer with its parts and look at what I start from position 2 and 3.
6. **Standing minutes.** Should the walking pad and standing desk become plain activities with a minutes count, and the moved-minutes goal go away? Simpler, but calls feed that goal today and the "stand for these calls" advice depends on it.

## How we'll know it worked

- I start from the top three on most breaks instead of opening the activity picker.
- Most starts come from the first card. If position 3 wins often, the weights are wrong.
- The week view shows daily targets met on most workdays without starting anything by hand.
- On a packed day the forecast names the shortfall before lunch, and it happens as forecast.
