# Move a planned break (#32)

Dec 6, 2026 · Gunther · Status: built

Move a planned break to a different free time today, from a menu or by
dragging it in the Overview calendar.

- **Follows from:** `docs/DESIGN-IMPROVEMENTS.md`, PR 6, #32.
- **Changes planning.** That spec froze the planner; this one opens it,
  narrowly.
- **Builds on** `docs/SPEC-SKIP-PLANNED-BREAK.md`, which is merged. Both are
  "my decision about one slot" and work the same way underneath.
- **Both parts ship together:** the Move To menu and dragging, in one pull
  request.

## Job to be done

When the plan puts a break where I know it will not fit, I want to put it
where it will, so I keep the break instead of skipping it.

## Today

- A planned break can have its exercise changed or pinned. Its time cannot be
  changed.
- The only answers to a badly timed break are to skip it when it comes due, or
  snooze it a few minutes at a time.

## What changes

**Part 1: Move To** (menu)

- Right-click a planned break › **Move To** › a list of today's free times
  that fit, as clock times ("11:40", "14:15"). Also in Today's Plan.
- The list offers quarter-hour times, earlier and later, nearest first, at
  most eight. Dragging reaches the times in between.
- The break moves there and shows a small "Moved" mark. Its exercise and any
  pin come with it.
- **Move Back** on the same menu undoes it.
- This is also the keyboard and VoiceOver way to move a break.

**Part 2: Drag**

- Drag a planned (dashed) break up or down in the Overview calendar.
- While dragging, the times it may land on are highlighted and it snaps to
  5 minutes. Everywhere else shows that a drop is not allowed.
- Dropping does what Move To does. Dropping outside a valid time puts it back.
- Esc while dragging cancels.
- Dragging works in the Overview calendar only. Today's Plan is a list, so it
  has the menu.

## Where a break may go

| Rule | Why |
|---|---|
| Inside today's work hours, in a free gap | Never over a meeting or the lunch block |
| At least 5 minutes from now | A break in the past or "now" is the due break, which has its own actions |
| No closer to another planned break than the shortest interval in Settings | Two breaks back to back is one break |
| Only planned breaks move | Not the due break, not a finished one, not lunch, not meetings |
| A skipped break does not move | Restore it first. A moved break can be skipped like any other |

## What happens to everything else

- The other planned breaks keep their times. The number of breaks today does
  not change.
- If a meeting later lands on the moved break, the move is dropped, the planner
  places the break again, and a line in the popover says so.
- Moves last for the day only. Tomorrow is planned as if nothing was moved,
  and nothing is learned from a move.
- No prompt comes due at the break's old time. The prompt comes at the new
  time.
- Ending the day clears the moves.

## Options considered

| Option | For | Against |
|---|---|---|
| **A. Move To and drag, sharing one set of rules** (chosen) | The accessible path and the expected gesture both exist; drag reuses the menu's rules | Drag is the larger and riskier half |
| B. Drag only | The gesture people expect in a calendar | No keyboard or VoiceOver path; all the risk in one step |
| C. Replan around the moved break (other breaks shift to keep even spacing) | The day stays evenly spaced | Moving one thing moves others: surprising, and hard to undo |

**Chosen: A, and not C.** One move should change one thing.

## Risks

| Risk | Mitigation |
|---|---|
| Planner change causes regressions in break timing | The move is applied after the planner has run, as an override on one slot; with no moves the plan is identical to today's. Checks prove that |
| Drag fights with scrolling and right-click in the calendar | Drag starts only on a planned break and only after a short hold or 4 pt of travel |
| Moving breaks later and later becomes a way to never take one | The seated-stretch rule still applies; a moved break still escalates when due |
| Dragging cannot be tried on screen where it is built | The rules for where a break may land are checked without a window. The feel of the drag (hold, snap, highlight) needs a pass in the running app before merge |

## For engineering

- A new saved list beside `breakPins` and `breakSkips`: day, the slot's
  planned start, the new start. Additive; older data files load unchanged.
- The planner itself is not changed. Moves are applied to its slots
  afterwards; a moved slot keeps its identity, so its pin follows it.
- `BreakEngine`: a break that would come due in the moved slot's old window
  comes due at the new time instead, the same kind of rule as a skip.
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
2. A move affects today only. Later days are planned as before and the AI
   plan is not told. Decided Dec 6, 2026.
3. The menu and dragging are built together, not one after the other.
   Decided Dec 6, 2026.

## Open questions

None.

## As built

- `BreakMove` holds the rules, all checked without a window: `apply` puts
  moved slots at their new times after the planner has run, `landingRanges`
  is where a break may go, `menuTimes` is Move To's list, `snapped` is where a
  drag lands, and `redirected` is the engine rule.
- A break stays between its neighbours. The spacing rule nearly implies it;
  hopping past a neighbour would have the engine skip that neighbour's time.
- A break that would come due in the old slot (from 20 minutes before it, the
  window pins and skips use) comes due at the new time. Once a break has come
  due at the new time (taken, skipped or snoozed), the old slot behaves like a
  skipped one: nothing comes due inside it. A snooze still wins.
- Move To lists the eight nearest quarter hours in order of distance, as the
  spec says, not by clock time.
- A move whose new time has passed is kept whatever lands on it later. A move
  whose slot the planner no longer starts at the same time lapses quietly, as
  a skip does. Only a clash with a meeting or lunch puts a line in the popover.
- Moves change no record, so nothing is learned from them and the AI plan is
  not told.
