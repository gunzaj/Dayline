# Heads-up pill before a break (#31)

Dec 6, 2026 · Gunther · Status: built

A small pill at the top of the screen, two minutes before a break comes due,
so the break is expected rather than an interruption.

- **Follows from:** `docs/DESIGN-IMPROVEMENTS.md`, PR 6, #31.
- **Does not change** when a break comes due, or the escalation after it.

## Job to be done

When a break is about to come due, I want a quiet heads-up, so I can finish
what I am typing and stand up on my own instead of being stopped by an
overlay.

## Today

- Nothing happens until the break is due. Then the menu bar icon takes a
  colour, then a notification, then the full-screen overlay.
- The first thing I notice is usually the notification or the overlay. Both
  arrive mid-thought.

## What changes

- **Two minutes before a break is due**, a pill drops from the top centre of
  the screen: "Break in 2 min · Box Breathing".
- It shows for about six seconds, then shrinks to a small countdown that stays
  until the break is due.
- **Pointing at it** opens it again, with two buttons: Start Now and Snooze.
  Clicking the pill itself starts the break.
- When the break comes due, the pill goes away and the existing steps take
  over, unchanged.
- **A snoozed break gets the same pill** before it comes back: "Break back
  in 2 min · Box Breathing". A snooze shorter than the heads-up shows no pill.
- It never takes keyboard focus and never covers a window's controls.

## Where it sits

| Screen | Position |
|---|---|
| MacBook with a notch | Drops from under the notch, the same width as the notch at rest |
| Mac without a notch | Top centre, just under the menu bar |
| External display | Top centre of the screen that has the menu bar and the pointer; the notch position is used only when that screen is the built-in one |
| Full-screen app | Not shown. The countdown in the menu bar is the fallback |

## When it stays away

- A meeting, a detected call or playing media, by the same rules that hold
  back the overlay today.
- A Focus block, a day off, a day that has ended.
- A break I started myself before it was due.
- Screen sharing or mirroring.

## Settings

- Breaks pane, Escalation: **Heads-up before a break**: Off, 1 minute,
  2 minutes (default), 5 minutes.

## Accessibility

- Reduce Motion: fades in, no drop.
- VoiceOver: announced once, as "Break in 2 minutes, Box Breathing". The
  buttons are reachable from the Break menu regardless.
- Increase Contrast: solid background and a border, not a translucent one.

## Options considered

| Option | For | Against |
|---|---|---|
| **A. Pill at the top centre** (recommended) | In the line of sight without covering work; feels native on a notched Mac | A new surface to build and keep quiet |
| B. A system notification two minutes early | No new surface | A second banner per break; Focus modes hide it; no countdown |
| C. Only colour the menu bar icon earlier | Almost free | Already there in effect, and easy to miss |

**Recommendation: A, with the setting defaulting to on and easy to turn off.**

## Risks

| Risk | Mitigation |
|---|---|
| It feels like nagging: every break now has one more prompt | It replaces the surprise, not adds a demand: no action is needed. Off is one setting away. Review after a week of use |
| It covers something on small screens | It is as wide as the notch at rest and sits in the menu bar's band |
| The notch position is wrong with an external display or the lid closed | It follows the menu bar screen; the notch is only a shape, not a requirement |

## For engineering

- Reuse the floating panel that asks "Has your workday started?": it already
  never takes focus and survives Spaces.
- The time comes from the decision the engine already publishes (when the next
  break is due). No engine change.
- The notch is found from the screen's safe area. No private API.
- Checks: when the pill should and should not show, as a pure function of the
  decision, the meeting state and the setting.

## How we'll know it worked

- Fewer breaks reach the full-screen overlay.
- More breaks start within a minute of coming due.
- The setting stays on after a week.

## Decided

1. Clicking the pill starts the break at once. The popover is one click away
   in the menu bar. Decided Dec 6, 2026.
2. The pill also shows a snoozed break coming back. Decided Dec 6, 2026.

## Open questions

None.

## As built

- `BreakHeadsUp.make` decides when it shows, from the decision, the plan, the
  setting and whether a display is mirrored. `HeadsUpLayout` decides where.
  Both are checked without a window.
- Before a break is due the engine names only a pinned or AI-planned exercise,
  so the pill falls back to the plan's likely exercise for that slot. With
  neither, it says only "Break in 2 min".
- A break that will come due inside a meeting gets no pill, because it waits
  for the gap after it.
- "A snooze shorter than the heads-up" compares the snooze length setting
  with the heads-up: a snooze no longer than the heads-up shows no pill.
- Snooze on the pill, and in the Break menu while the pill shows, moves the
  break one snooze length past when it would have come due, and uses a
  snooze.
- Full screen: the panel is not allowed on full-screen Spaces, so macOS keeps
  it off them. No window list is read.
- Without a notch, the open pill hangs from the menu bar's band rather than
  floating under it, so it always covers its resting place and pointing at it
  cannot make it flicker between sizes.
