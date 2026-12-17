# Breaks that follow what I want to do

Dec 4, 2026 · Status: built, 1,029 checks pass, UI not yet reviewed on screen

Parts 1, 2 and 4 (targets, pins, catch-up picking) are replaced by `docs/SPEC-ACTIVITIES.md`.

## Problem

Dayline gets me out of the chair. It does NOT know which activities I want.

- Goals exist for standing minutes, break count, breathing, lunch and reflection. Everything else takes equal turns. I can't say "mat mobility once a day" or "grips three times a week".
- Today's plan shows one generic "Movement break" per gap. I can't see what is coming or change it.
- On a day full of calls I find out at 16:00 that the standing goal was never reachable.
- The break interval ignores progress. Two of six breaks at 14:00 gets the same pacing as five of six.
- My own activities are a name and a length. No steps, no intensity. Nothing in the catalog takes me away from the screen.
- No view answers "did I do the mix I wanted this week?"

## Solution overview

Six changes, in build order. Each one works without the later ones.

1. **Activity targets.** A goal per activity, per day or per week, in sessions or minutes. The engine picks whatever is furthest behind.
2. **Named, editable break slots.** Today's plan shows where breaks will land and which exercise is likely. I can pin a different one.
3. **Feasibility check.** Before the day runs, compare the calendar with the targets and say what to do about a gap.
4. **Catch-up pacing.** Behind on breaks, they come sooner. Ahead, they spread out.
5. **Richer own activities and off-screen breaks.** Steps and intensity for my own activities. Outdoor walk, eye rest and water refill in the catalog.
6. **Weekly mix.** What I did per activity against what I wanted.

## 1. Activity targets

**What I can set.** Settings → Breaks → Activity targets. One row per activity I can do. Amount, sessions or minutes, per day or per week.

- An activity is a built-in kind (mat mobility, grips, walking pad) or one of my own.
- Breathing and lunch keep the targets they already have.
- A target counts confirmed sessions only, same rule as every other credit.
- A standing call taken at the desk counts toward a standing-block target.

**How the engine uses it.**

- Pace is the share of the workday, or work week, that has passed. An activity is behind when its progress is below pace.
- Among exercises that fit the gap, the one furthest behind pace goes first.
- A met target, or one ahead of pace, changes nothing. The normal rotation runs.
- An explicit target outranks "you usually turn this down". I asked for it.
- A walking-pad or standing target keeps that block on offer after the moved-minutes goal is met, and offers it as a break when the gap is long enough.
- Still first, unchanged: lunch, high stress, a pinned slot, the AI plan.
- Still held back: anything I turned down today, and hard sets on a low-energy day.

**What I see.** The overview lists each target with progress. The break card says why, for example "Mat mobility is behind, 0 of 1 today".

**Stored.** `DayTargets.activities`, so a past day keeps the targets it was lived with.

## 2. Named, editable break slots

**Slots match the engine.** One slot per expected break. The first comes one interval after the day starts, the next one interval after the previous. A break that falls due during a meeting moves to the end of that meeting. Lunch counts as a break.

**Each slot names a likely exercise.** Same choice the engine would make, run forward through the day. Each simulated pick counts as done for the next slot, so the plan shows a mix and never five rounds of squats.

- It is a forecast. Stress, Body Battery and what I skip can change it.
- A past slot shows what I did in it.

**I can pin one.** The slot's chip is a menu of the exercises that fit. A pin wins over the rules and the AI plan when a break comes due in that slot.

- Lunch and high stress still win over a pin. The pin waits for the next break in its slot.
- Starting or skipping the break uses the pin up.
- "Let Dayline choose" removes it.
- A pin is for today only.

## 3. Feasibility check

A card at the top of Today's plan and one line on the overview. It reads the rest of today, so it is right at 08:55 and at 14:00.

- **Breaks.** Slots left plus breaks taken, against the target.
- **Moved minutes.** What I have, plus the calls I already plan to stand for, plus standing blocks that fit the free gaps. If that falls short, it names the meetings to stand for, longest first, until the gap closes. One click sets them to the standing desk.
- **Lunch.** No free lunch gap in the window.
- **Activity targets.** A daily target with no gap long enough left today.

When everything fits, the card says so in one line.

## 4. Catch-up pacing

- Behind by one break or more against pace, the interval drops to the short end of my range.
- Target met, or ahead by one or more, the interval goes to the long end.
- It NEVER leaves the range I set in "Move every".
- Lunch, stress, low Body Battery and short sleep decide first. So does a usually-busy hour.
- The break card says when pacing changed the timing.
- Settings → Breaks → Learning has the switch. On by default.

## 5. Richer own activities and off-screen breaks

**Own activities.** Each gets optional steps, one per line, and an intensity of light, moderate or strong.

- With steps, the session shows them as cards, like the stretches.
- Strong activities are held back on a low-energy day, like squats.
- They can carry a target like any other activity.

**New in the catalog.**

- **Walk outside.** 10 to 20 minutes, counts in full as moved time.
- **Eye rest.** 2 minutes standing, looking far away.
- **Water refill.** 2 to 3 minutes, a walk to the kitchen.

All three join the rotation and can be switched off like any exercise.

## 6. Weekly mix

Summaries → Week gets an "Activity mix" card. One row per activity that has a target or was done that week.

- Sessions and minutes for the week, and a count per day.
- A weekly target shows progress against it. A daily target shows on how many worked days it was met.
- Past weeks use the targets of that week.

## NOT in scope

- Streaks, heatmap levels or the five daily goals for activity targets. They stay a separate list.
- An interval shorter than my own range, however far behind I am.
- Writing to the calendar. Feasibility only changes where I take a call inside Dayline.
- A separate 20-20-20 eye timer. Eye rest is one more exercise in the rotation.
- Pins for future days.
- The AI plan choosing targets. It is told what is behind, nothing more.

## Open questions

- Should the breathing target pull picks the way activity targets do? Today it is only counted. Making it pull would put box breathing first every morning by default.
- Is "behind pace" too eager for a once-a-day target? It makes that activity the first break of the day when the gap fits.
- Should a walk outside stop being suggested once the moved-minutes goal is met? It does now, like the walking pad, unless it has a target.

## Decided while building

- A pin is kept for the whole day, across "End day" and a relaunch.
- A pin also beats something I turned down earlier today. It is the later word.
- Feasibility suggests standing for calls only when standing blocks in free half hours cannot cover the goal. A light day gets no advice.
- Switching a target between sessions and minutes resets the amount, so "1 session" does not become "1 min".

## How I know it works

- A week after setting targets, the weekly mix shows them met on most worked days without me starting activities by hand.
- I stop opening the activity picker to get the exercise I wanted.
- On a heavy meeting day, the standing goal is met because the morning card told me which calls to stand for.
