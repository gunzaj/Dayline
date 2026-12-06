# Move a planned break (#32)

Dec 6, 2026 · Gunther · Status: draft for review

Move a planned break to a different free time today, from a menu or by
dragging it in the Overview calendar.

- **Follows from:** `docs/DESIGN-IMPROVEMENTS.md`, PR 6, #32.
- **Changes planning.** That spec froze the planner; this one opens it,
  narrowly.
- **Build after** `docs/SPEC-SKIP-PLANNED-BREAK.md`. Both are "my decision
  about one slot", and should share one saved list and one engine rule.

## Job to be done

When the plan puts a break where I know it will not fit, I want to put it
where it will, so I keep the break instead of skipping it.

## Today

- A planned break can have its exercise changed or pinned. Its time cannot be
  changed.
- The only answers to a badly timed break are to skip it when it comes due, or
  snooze it a few minutes at a time.

## What changes

**Phase 1: Move To** (menu, no dragging)

- Right-click a planned break › **Move To** › a list of today's free times
  that fit, as clock times ("11:40", "14:15").
- The break moves there and shows a small "Moved" mark. Its exercise and any
  pin come with it.
- **Move Back** on the same menu undoes it.
- This is also the keyboard and VoiceOver way to move a break, so it ships
  first and stays.

**Phase 2: Drag**

- Drag a planned (dashed) break up or down in the Overview calendar.
- While dragging, the times it may land on are highlighted and it snaps to
  5 minutes. Everywhere else shows that a drop is not allowed.
- Dropping does what Move To does. Dropping outside a valid time puts it back.

## Where a break may go

| Rule | Why |
|---|---|
| Inside today's work hours, in a free gap | Never over a meeting or the lunch block |
| At least 5 minutes from now | A break in the past or "now" is the due break, which has its own actions |
| No closer to another planned break than the shortest interval in Settings | Two breaks back to back is one break |
| Only planned breaks move | Not the due break, not a finished one, not lunch, not meetings |

## What happens to everything else

- The other planned breaks keep their times. The number of breaks today does
  not change.
- If a meeting later lands on the moved break, the move is dropped, the planner
  places the break again, and a line in the popover says so.
- Moves last for the day only.

## Options considered

| Option | For | Against |
|---|---|---|
| **A. Move To first, drag second** (recommended) | Value arrives with the small piece; the accessible path exists from day one; drag reuses its rules | Two releases |
| B. Drag only | The gesture people expect in a calendar | No keyboard or VoiceOver path; all the risk in one step |
| C. Replan around the moved break (other breaks shift to keep even spacing) | The day stays evenly spaced | Moving one thing moves others: surprising, and hard to undo |

**Recommendation: A, and not C.** One move should change one thing.

## Risks

| Risk | Mitigation |
|---|---|
| Planner change causes regressions in break timing | The move is applied after the planner has run, as an override on one slot; with no moves the plan is identical to today's. Checks prove that |
| Drag fights with scrolling and right-click in the calendar | Drag starts only on a planned break and only after a short hold or 4 pt of travel |
| Moving breaks later and later becomes a way to never take one | The seated-stretch rule still applies; a moved break still escalates when due |

## For engineering

- One saved list of per-slot decisions for today: pinned exercise (exists),
  skipped (skip spec), moved to a time (this spec).
- Planner: after slots are computed, apply moves; a moved slot keeps its
  identity so pins and the AI plan item follow it.
- `BreakEngine`: the next prompt honours a moved slot's new time.
- `DayCalendarLayout` already places anything by time; it needs only the list
  of valid drop ranges, as a pure function that can be checked.
- Checks: valid ranges for a day with meetings, lunch and neighbours; a move
  changes one slot only; a clashing meeting releases the move; no moves means
  no change.

## How we'll know it worked

- Breaks that were moved are taken more often than breaks that were snoozed.
- Fewer "Busy" skips at the times where breaks get moved away from.

## Decided

1. Moving one break leaves the others where they are (option A, not C).
   Decided Dec 6, 2026.

## Open questions

1. Should the AI morning plan be told about a move, so it stops suggesting the
   original time on later days? Recommendation: not in this spec.
2. Is Phase 2 worth building once Phase 1 exists? Decide after a week with
   Move To.
