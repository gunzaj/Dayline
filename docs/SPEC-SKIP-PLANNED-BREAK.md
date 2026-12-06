# Skip a break that is still ahead

Dec 6, 2026 · Gunther · Status: built

Let me take one planned break out of today, before it comes due, without
moving anything else.

- **Follows from:** `docs/DESIGN-IMPROVEMENTS.md` #12. Right-clicking a planned
  break shows Skip This Break greyed out, because today a skip always
  reschedules from now.
- **Changes break timing.** That spec froze the engine; this one opens it, on
  purpose and narrowly.

## Job to be done

When I can see that a planned break will land at a bad moment, I want to drop
that one break now, so the plan matches my day and Dayline does not interrupt
me then.

## Today

- Skip works only on the break that is due.
- A skip sets the next prompt 15 to 20 minutes from now. Applied to a break two
  hours away, it would pull a prompt forward instead of removing one.
- The only way to silence a later break is a Focus block, which has to be
  started at the time and silences everything.

## What changes

- **Right-click a planned break › Skip This Break**, with the same reasons as
  today (Busy, In a Meeting, Not Now and so on). Also in Today's Plan.
- The break stays visible in the calendar and the plan as **Skipped**, greyed,
  with its reason. It is not removed: I should see what I decided.
- **Restore Break** on the same right-click menu undoes it, until the slot has
  passed.
- No prompt, notification or overlay comes due inside that slot.
- Nothing else moves. The breaks before and after keep their times.
- It counts as a skipped break in the day's numbers, with its reason. It does
  not hold an exercise back for the rest of the day, because none was offered.

## Rules

| Case | Result |
|---|---|
| The slot is the one that is due now | Unchanged: the existing skip |
| Lunch | Not offered here. Lunch keeps its own skip |
| Skipping would leave me seated longer than "Longest seated stretch" | Allowed. The next break comes due when the skipped slot ends, not later |
| Several breaks skipped in a row | Allowed, one decision each. No "skip the rest of the day": that is Take Today Off or Focus |
| A meeting moves and the plan is rebuilt | The skip follows the slot if it still exists at that start time, otherwise it lapses |
| The day ends or is marked off | Skips for the day are cleared |

## Options considered

| Option | For | Against |
|---|---|---|
| **A. Mark the slot as skipped** (recommended) | Does exactly what the menu says; visible; undoable; nothing else moves | One new saved list; a small engine rule |
| B. Start a Focus block covering the slot | No new concept | Silences everything in that window, has to be started at that moment (Focus cannot be scheduled), hides the decision |
| C. Remove the slot from the plan | Simplest to draw | The break vanishes; no undo; skip rates under-count |

**Recommendation: A.**

## For engineering

- New saved list, built like `breakPins`: day, slot start, slot end, reason.
  Additive; older data files load unchanged.
- `BreakEngine`: a break that would come due inside a skipped slot comes due at
  the slot's end instead.
- `BreakForecast` leaves skipped slots out, so the mix of later picks is right.
- `DayCalendar`: a new kind, "break skipped", drawn greyed.
- `BreakPlanBuilder` is not touched.
- Checks: a skipped slot produces no prompt; the neighbours keep their times;
  restore brings it back; a rebuilt plan keeps or drops the skip as above.

## How we'll know it worked

- Skip This Break is enabled on every planned break.
- After skipping, the next prompt arrives when the next planned break was
  already expected, to the minute.
- Overlays dismissed with "Busy" go down, because the decision was made
  earlier.

## Decided

1. A break skipped ahead counts toward the skip rate the engine learns from
   ("you usually skip at 3 pm"). It is the same signal, given earlier.
   Decided Dec 6, 2026.

2. The reason is asked, as a submenu of Skip This Break, so it stays one
   gesture. Built that way Dec 6, 2026.

## As built

- A break "belongs" to a slot from 20 minutes before its start until the next
  slot takes over, the same window a pinned exercise uses. A break that would
  come due in that window moves to the slot's end.
- A skip whose slot disappears from the plan before it starts is removed
  together with its record. One whose slot has passed stays as history.
- Ending the day clears the skips; their records stay in the day's numbers.
