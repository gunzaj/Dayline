# Design improvements

Dec 6, 2026 · @Gunther · Status: approved, ready to build

Make Dayline look and behave like a native Mac app, and show the day the way
every other calendar does.

- **Prototype:** [Dayline design improvements canvas](https://claude.ai/artifact/9T6fwS4T7CYeD8ThYcoUhK),
  page "All improvements". Where this spec and the prototype disagree, this
  spec wins.
- **Source review:** seven design-skill repos (pbakaus/impeccable,
  anthropics/skills frontend-design, emilkowalski/skills,
  Dammyjay93/interface-design, dickwu/apple-design-skill,
  fayazara/macos-app-skills, HunterHillegas/mac-assed-mac-app-skill).
  Item numbers (#1–#32) match that review.

## Summary

- 30 approved changes in five PRs, plus two optional ideas (#31, #32) to decide
  after PR 5.
- PR 1 is the quick wins plus the new menus. It is low risk, needs no further
  design decisions and fixes two accessibility failures.
- No change to break timing, planning, escalation, storage or AI.

## Problem

**Job:** "While I'm deep in work, help me notice and take a break without
breaking my flow, and let me see at a glance how my day is going."

Where Dayline falls short today:

- **Actions are hard to reach.** Most actions live only in the popover. The
  main menu has three menus (Dayline, Edit, Window). Four shortcuts take over
  standard Mac ones: ⌘P (Print), ⌘E (Use Selection for Find), ⌘J (Jump to
  Selection) and ⌘Y. There are no right-click menus in the app.
- **Visual noise.** 29 font sizes, 22 padding values, 89 ALL-CAPS labels
  (`Kicker` and `Eyebrow`). Secondary (#5C677D) and muted (#66707F) text are
  nearly the same colour, so there are really two text levels, not four.
- **Two contrast failures.** Skip text is 3.98:1 and red chips are 3.64:1, both
  below the 4.5:1 minimum.
- **The overview doesn't match the user's mental model.** It shows five stat
  tiles. Every other tool the user uses shows the day as a vertical calendar.
- **Motion in the wrong places.** Sections and Settings tabs crossfade, an
  action taken tens of times a day. Buttons give no feedback when pressed.

## Goals

- Every popover action is also reachable from the menu bar, with no shortcut
  clashing with a standard Mac shortcut.
- One visual system: 4 type sizes, a 6-step spacing scale, 4 text levels that
  look different, and every text colour at 4.5:1 or better.
- The Overview shows today as a vertical day calendar.
- Motion only where it helps: press feedback, and one entrance for the break
  overlay.
- A `docs/DESIGN.md` that keeps future work consistent.

## Non-goals

- No change to `BreakEngine`, `Planner`, `BreakPlanBuilder`, escalation,
  snooze, meeting protection or AI.
- No change to the data model or `state.json`. No migration.
- No new palette or rebrand. Hues stay; only text shades change.
- No new features beyond menus, right-click menus and the Help menu.
- No notch UI (#31) or drag-to-reschedule (#32) in PRs 1–5.

## Constraints

From `docs/DECISIONS.md`:

- **No Xcode, no SwiftUI macros.** `@State`, `@Observable` and `#Preview` do
  not compile. Use `ObservableObject` / `@Published`, one small UI object per
  screen, as today.
- **`make test` must stay green.** Builds use `-warnings-as-errors` and
  `-strict-concurrency=complete`.
- **Checks live in `DaylineChecks`,** which imports `DaylineCore` only. Put any
  pure logic this spec adds (the shortcut table, calendar layout) in
  `DaylineCore` so it can be checked.
- **macOS 14 minimum.**
- **Light and dark.** Every new colour token needs both values.

## Delivery plan

| PR | Theme | Items | Size | Risk |
|---|---|---|---|---|
| 1 | Quick wins and menus | #1–#11, #24, #29 | M | Low |
| 2 | Visual system | #13, #14, #15, #18, #23, #25 | L, mostly mechanical | Medium: touches about 40 files |
| 3 | Screens | #12, #16, #17, #22 | L | Medium |
| 4 | Mac structure | #19, #20, #21, #30 | L | Medium-high: window and toolbar plumbing |
| 5 | Hardening | #26, #27, #28 | M | Low |
| 6 (optional) | New ideas | #31, #32 | M each | Decide after PR 5 |

Each PR:

- ships on its own;
- updates `CHANGELOG.md` and `docs/DESIGN.md`;
- includes before and after screenshots in light and dark mode.

---

## PR 1: Quick wins and menus

### #1 Accessible alert text

- Add token `semanticAlertText`: light `#A8463A` (5.5:1 on canvas), dark
  `#E07A6A` (6.0:1).
- Use it for all alert-coloured text: Skip buttons, `DestructiveButtonStyle`,
  `GhostDestructiveButtonStyle`, `.crit` chips.
- `semanticAlert` stays for fills, icons and charts only.
- **Done when** no alert-coloured text is below 4.5:1 on canvas, card or its
  own tint.

### #4 Four text levels

| Token | Use | Light | Dark | Contrast on canvas (light / dark) |
|---|---|---|---|---|
| `textPrimary` | Body, titles | #14213D (unchanged) | #F2EFE8 (unchanged) | |
| `textSecondary` | Supporting text, section headers | **#47536A** | **#BDB7AB** | 7.4 / 8.8 |
| `textMuted` (tertiary) | Meta, captions, times | **#5F687B** | #9A9488 (unchanged) | 5.3 / 5.8 |
| `textDisabled` (new) | Disabled controls only | #9AA0AC | #6B665D | Exempt |

- Fold `textCallout` into `textSecondary` and delete it.
- **Done when** all four levels are visibly distinct side by side, and every
  level except disabled is at least 4.5:1 on canvas, card and sidebar.

### #7 Tinted secondary text on coloured cards

- Secondary text on a tinted card takes the card's hue, not grey.
- Add `semanticWarmTextSecondary`: light `#6E4F1A` (7.0:1 on the warm tint),
  dark `#E3C58E` (8.5:1).

| Card | Secondary text uses |
|---|---|
| Calm | `semanticCalmText` |
| Alert | `semanticAlertText` |
| Accent | `accentText` |

- **Done when** the popover's "due" card matches the prototype: brown
  supporting text on amber.

### #5 Press feedback

- Every `ButtonStyle` in `Theme.swift` and `DesignSystem.swift` scales to 0.97
  while pressed.
  - Timing: `.timingCurve(0.23, 1, 0.32, 1, duration: 0.12)`.
  - Applies to: Primary, Secondary, Destructive, GhostDestructive, Link.
- Add `PressableIconStyle` for icon-only buttons that use `.buttonStyle(.plain)`
  today.
- With Reduce Motion on: no scale. The colour change stays.

### #6 Remove fades on frequent actions

Remove the `.transition` and `.animation` on these:

| Location | What fades today |
|---|---|
| `MainWindowView.swift:31` and `:35` | `mainSection` |
| `SettingsView.swift:61` and `:79` | `settingsTab` |
| `SummariesView.swift:59` and `:64` | `summaryTab` |
| `PopoverView.swift:59–60` | Status card swap |

- Keep the toast slide-in at `PopoverView.swift:56`.

### #8 Overlay close button

- Set its hit area to 28 × 28 pt (`.frame(width: 28, height: 28)` plus
  `.contentShape(Rectangle())`).
- Remove the duplicate `accessibilityLabel` at
  `BreakOverlayView.swift:104–105`.

### #9 Times in SF Pro with fixed-width digits

- Replace monospaced fonts with SF Pro plus `.monospacedDigit()`.
  - Today: 58 lines use `design: .monospaced` / `.monospaced()` across 17 files.
- Keep monospace only for code or identifiers (for example diagnostics).

### #2, #3, #10, #11 Menus and shortcuts

The main menu bar becomes:

**Dayline**
- About Dayline
- Settings… ⌘,
- Hide Dayline ⌘H
- Hide Others ⌥⌘H
- Show All
- Quit Dayline ⌘Q
- Remove "Journal… ⌘J" from this menu: it moves to Break.

**Edit**
- Unchanged.

**Day** (new)
- Start Day (disabled once the day has started)
- End Day…
- Take Today Off / Back On Today
- Focus ›: the same options as the popover's Focus menu, current one checked

**Break** (new). When no session is running:
- Start Break: shows the user's break hotkey (default ⌥⌘B)
- Snooze 10 Minutes
- Skip › with one item per `SkipReason` label
- Start Activity ›: reuse the status-item builder (`DaylineApp.swift:338`)
- Pick Something Else
- Check In… ⇧⌘K
- New Journal Entry…: shows the user's journal hotkey (default ⌥⌘J)

**Break**, while a session runs:
- The first group becomes End *Exercise* Now, Pause / Resume, Stop Without
  Credit, and Meeting Ended (when relevant).
- This mirrors the status-item menu.

**View** (new)
- Show / Hide Sidebar ⌃⌘S
- Overview ⌘1
- Today's Plan ⌘2
- Activities ⌘3
- Journal ⌘4
- Summaries ⌘5
- Meetings ⌘6
- The current section is checked.
- A section shortcut opens the main window if it is closed.

**Window**
- Minimize ⌘M
- Zoom
- Close ⌘W
- Dayline ⌘0
- Bring All to Front
- Remove Today's plan ⌘P, Summaries ⌘Y and Meetings ⌘E.
- Set it as `NSApp.windowsMenu`.

**Help**
- Covered by #30 in PR 4.

Rules for every menu:

- Items that don't apply right now are **disabled, not hidden** (Mac
  convention: people learn where things live).
- **Hotkey shown in a menu:** the menu shows the global hotkey as a reminder.
  The menu item calls the same action. It must not register a second key
  binding, so one key press never fires twice. If the user changes the hotkey,
  the menu shows the new one.
- **Shortcut table:** put the in-app shortcut table in `DaylineCore`. Add a
  check that no two entries share a key, and that none uses ⌘P, ⌘E, ⌘J, ⌘Y,
  ⌘F, ⌘G or ⌘N for anything other than its standard meaning.

**#3 Title Case.** Buttons, menu items and section headers use Title Case.
Explanatory text, tooltips and alerts stay in sentence case. Strings to change
include:

| Today | New |
|---|---|
| Start a break | Start Break |
| Start activity | Start Activity |
| Start day / End day | Start Day / End Day… |
| Quick break | Quick Break |
| Off today / Back on today | Take Today Off / Back On Today |
| Stop, no credit | Stop Without Credit |
| Meeting ended | Meeting Ended |
| Custom minutes… | Custom Minutes… |
| Snooze 10 min | Snooze 10 Minutes |
| Start 3 min | Start Break |
| Today's plan | Today's Plan |

- An ellipsis (…) means the item asks for more input before it acts.
- Pop-up labels in forms end with a colon ("Default intensity:").

### #24 Menu bar icon colours become tokens

- Move `StatusTint`'s hard-coded hex values (`DaylineApp.swift:160–168`) into
  `Theme.swift` as `NSColor` tokens.
- No visual change in this PR. #18 changes the behaviour in PR 2.

### #29 `docs/DESIGN.md`

One page covering:

- tokens with light and dark values and contrast
- type scale and spacing scale
- corner radii
- motion rules: what animates, timing, Reduce Motion behaviour
- copy rules: Title Case, ellipsis, colon
- switch vs checkbox rule
- banned patterns: ALL-CAPS kickers, side-stripe quote bars, monospaced times,
  rings standing in for content, fades on frequent actions
- the conflicts table from the review

Later PRs keep it current.

---

## PR 2: Visual system

### #13 Type scale: four sizes

| Role | Size and weight | Replaces today's sizes |
|---|---|---|
| Caption | 11, regular or semibold | 8, 9, 9.5, 10, 10.5, 11, 11.5 |
| Body | 13, regular; semibold for emphasis | 12, 12.5, 13, 13.5 |
| Headline | 15, semibold | 14, 15, 16 |
| Title | 22, bold, rounded | 18, 20, 21, 22, 24, 26 |

- **Display** (timer and countdown numerals only) is the one allowed exception,
  for the 30–92 pt sizes in `SessionView` and the overlay. List those uses in
  DESIGN.md.
- SF Symbol image sizes are exempt.
- Add a `Font` extension (`.dlCaption`, `.dlBody`, `.dlHeadline`, `.dlTitle`)
  and replace literal sizes.
- **Done when** a search for `size:` in `Sources/Dayline` finds only the
  extension, display uses and symbol sizes.

### #14 Spacing scale: 4, 8, 12, 16, 24, 32

- Add a `Space` enum.
- Snap every padding and stack spacing to the scale. Today's 2, 3, 5, 6, 7, 9,
  10, 11, 14, 18, 20, 22, 28, 36, 40 and 44 each go to the nearest step.
- Where two steps are equally close (10, 14, 20, 28), choose by eye against the
  prototype.
- Fixed control heights (28, 32) and frame sizes are not spacing and stay.

### #15 No ALL-CAPS labels

- **`PageHeader`:** drop the `Kicker`. The date moves into the subtitle
  ("Tuesday, 8 December. On pace for 5 of 6 breaks.").
- **`Eyebrow` becomes `SectionHeader`:** 13 pt semibold, `textSecondary`, no
  uppercase, no tracking.
  - Update its call-site strings to Title Case ("At Your Desk", "Planned
    Breaks", "Next Up").
- Delete `Kicker` once nothing uses it.

### #18 Menu bar icon monochrome at rest

- `isTemplate = true` in every state except **break due**, which keeps the
  accent colour and the "Due" title.
  - Escalated or overdue uses the alert colour.
- Running and paused sessions show their countdown in monochrome.
- **Done when** the icon matches the other menu bar icons in light, dark and
  tinted menu bars, and only a due break stands out.

### #23 Corner radii that nest

- Keep `Radius.card` 12, `Radius.overlayCard` 16 and `Radius.control` 8.
- Add `Radius.inner(outer:padding:)`, which returns
  `max(4, outer - padding)`.
- Use it for anything inside a card that has its own background.
- The popover's due card uses 16.

### #25 Journal quote

- Replace the 2 pt left bar (`JournalView.swift:305`) with a `bgSidebar` fill.
- Give it 12 pt leading padding and radius 8.

---

## PR 3: Screens

### #16 Popover

Size stays 392 × 640. From top to bottom:

1. **Header.**
   - Title (22, rounded): time into the day, for example "3 h 12 min in".
   - Subtitle: date and pace, for example "Tuesday, 8 December. On pace for 5
     of 6 breaks."
   - A 28 pt "Open the Dayline window" button.
2. **One status card.** The variants are due, running, snoozed, idle and day
   not started.
   - The due card: "Due Now", the exercise title (15 semibold), and a reason
     line in tinted secondary text.
   - Its buttons: Start Break, Snooze 10 Minutes, and Skip ▾ (alert text, with
     a reasons menu).
3. **Quick row.** Start Activity ▾, Check In…, New Entry…
4. **Next Up.** The next three items from today's plan, laid out as calendar
   rows:
   - time, then a marker (meeting, lunch, planned break), title and length;
   - an "Open Plan" link.
5. **Goals.** Four bars with value labels: Moved, Breaks, Breathing, Lunch.
   They replace the four rings (`PopoverView.swift:569–578`).
6. **Inbox row.** Wind-down, lunch confirmation and unconfirmed breaks collapse
   into one row, for example "2 breaks to confirm", with a Review… button.
7. **Footer.** Focus: Off ▾, Take Today Off, and a Settings gear.

Navigation:

- Journal and Summaries are reachable once each in the popover (they are 3 and
  2 today).
- The menu bar covers the rest.

### #17 Overview: day calendar

- **Left column:** a vertical calendar.
  - Range: the user's work hours, extended to include any event outside them.
  - Shows meetings, lunch, breaks done (filled), due (accent) and planned
    (dashed), and a now line.
  - Past items fade, as in the Plan view.
- **Right column:**
  - the due or next break card;
  - Goals Today as bars;
  - streaks.
- Remove the five `StatCard`s on the Overview (`MainWindowView.swift:121+`).
- Put the layout maths (positions, overlap lanes, clamping) in `DaylineCore`
  as `DayCalendarLayout`. #26 adds its checks.

### #12 Right-click menus

All of these reuse existing actions; none adds a new one.

| Where | Items | Existing action |
|---|---|---|
| Planned break (Overview calendar, Plan) | Change Exercise ›, Pin This Break, Skip This Break, Open in Plan | `setBreakPin`, `skipBreak(reason:plannedAt:kind:)`, `slotMenu` in `PlanView.swift:274` |
| Activity row | Edit…, Delete | `updateActivity`, `deleteActivity` |
| Journal entry | Copy, Delete | `deleteJournalEntry` |
| Meeting | Open in Calendar, Take Standing / Seated | existing `standingMenu` |

- Deleting asks for confirmation, as it does today wherever a delete exists.

### #22 Break overlay

**Entrance**
- The backdrop fades in over 200 ms.
- The card rises from 0.96 scale with opacity over 320 ms, on
  `timingCurve(0.23, 1, 0.32, 1)`.
- The card's content arrives with the card, with no stagger.
- With Reduce Motion on: the fade stays, the scale goes.

**Copy**
- Title (22 bold): the exercise name.
- Second line: length, type and why. For example "3 min, strength. 75 min
  seated."
- No ALL-CAPS label.
- Buttons: Start Break with a Return keycap, Snooze 10 Minutes, and Skip ▾.
- An Esc hint appears near the close button.
- The escalation note shrinks to a footnote.

---

## PR 4: Mac structure

### #19 Standard Mac sidebar in the main window

- Replace the custom `HStack` sidebar with `NavigationSplitView`.
  - Sidebar: a `List(selection:)` with groups **Today** (Overview, Plan),
    **Log** (Activities, Journal) and **Review** (Summaries, Meetings).
- **Collapsible:** from a toolbar button and from View › Hide Sidebar ⌃⌘S.
- Settings leaves the sidebar footer. It lives in the app menu (⌘,) and the
  popover gear.
- **Toolbar** shows:
  - the section title, with the date as subtitle;
  - Check In… and Start Break buttons.
- **Fallback if `NavigationSplitView` misbehaves inside the hand-built
  `NSWindow`:** keep the `HStack`, but use the system sidebar material and the
  grouping. Record the choice in `DECISIONS.md`.

### #20 Settings window

- Sidebar of the eight tabs in this order: General, Schedule, Breaks,
  Equipment, Calendar, Garmin, Journal, AI.
- Content uses `Form { Section }` with `.formStyle(.grouped)`.
- The toolbar shows the pane title.
- Replace the custom `SegmentedPicker` (8 uses) with the system
  `Picker(...).pickerStyle(.segmented)`.
- Reopening Settings shows the last pane used.

### #21 Switches vs checkboxes

- A **switch** turns a whole section on or off.
- **Checkboxes** pick items in a list.
- Audit every `Toggle`.
- Equipment tab:
  - "Use built-in equipment" is a switch.
  - Each owned item is a checkbox, with its length pop-up button.
  - Turning the switch off disables the list; it does not hide it.
- Buttons: Add Equipment… and Remove. Remove is disabled with nothing selected.

### #30 Help menu and tooltips

- Add a Help menu with "Dayline Help" and set it as `NSApp.helpMenu`, so macOS
  adds its menu search.
- Every icon-only control has a `.help()` tooltip and an `accessibilityLabel`.
  There are 28 tooltips today; audit for gaps.

---

## PR 5: Hardening

### #26 Calendar stress tests

Add `DaylineChecks` cases for `DayCalendarLayout`:

| Case | Expected result |
|---|---|
| Overlapping meetings | Up to 3 lanes side by side, then a "+n more" chip |
| All-day events | A strip above the grid, not a full-height block |
| No meetings | Empty state: "No meetings today. Breaks follow your work hours." |
| Very long titles | One line, truncated, with the full title in the tooltip |
| Events outside work hours | Range extends to include them |
| 5-minute event | Drawn at a minimum height that stays legible |
| DST change day and a travel time zone | Times stay correct; the now line stays correct |

### #27 Empty, loading and error states

Each of the following gets a state with one clear action:

| Situation | Action |
|---|---|
| Garmin not set up or offline | Set Up Garmin… or Retry |
| Calendar access denied | Open Privacy Settings… |
| AI key missing or failing | Add Key… |
| Off today, or a weekend | No action needed; the state says so |
| First launch with no history | A short welcome |

Use the existing `EmptyStateView`.

### #28 Room for longer labels

- No fixed width on any button or label that holds text. Exception: table
  columns, which truncate and show a tooltip.
- **Done when** every screen still lays out with each label made 40% longer
  (debug build or manual string swap).

---

## PR 6 (optional): decide after PR 5

- **#31 Notch pill.** A "Break in 2 min" pill that drops from the MacBook
  notch, as a softer step before the overlay.
  - Needs a fallback for Macs without a notch and external displays.
  - Needs its own short spec.
- **#32 Drag to reschedule.** Drag a planned break to a different free slot in
  the Overview calendar.
  - Uses `setBreakPin`, plus a new "move slot" rule in `BreakPlanBuilder`.
  - That breaks this spec's no-planner-change rule, so it needs its own spec.

## Testing

**Every PR**
- `make test` is green.
- Manual pass in light and dark mode with each of these on: Reduce Motion,
  Increase Contrast, VoiceOver (popover and overlay).
- Before and after screenshots.

**PR 1 additionally**
- Check every new menu item in three states: day not started, break due, and
  session running.

**PR 3 additionally**
- Run the Overview on demo data with `make run` (`DAYLINE_DEMO=1`) to see a
  full day.

## How we'll know it worked

- 0 text colours below 4.5:1, apart from disabled.
- 4 type sizes, plus display numerals.
- 0 shortcut clashes with standard macOS shortcuts.
- 100% of popover actions are reachable from the menu bar.
- In everyday use, it's possible to tell how the day is going from the Overview
  in one glance, without reading numbers.

## Risks

| Risk | Mitigation |
|---|---|
| PR 2 touches about 40 files, so visual regressions are likely | Mechanical changes only, no layout changes; compare screenshots of every screen |
| `NavigationSplitView` and toolbar inside a hand-built `NSWindow` (#19, #20) | Spike first; the fallback is in #19 |
| A global hotkey and a menu shortcut on the same key fire twice | Menus show the hotkey but don't bind it (PR 1 rules) |
| A monochrome icon hides a running session | The countdown title stays visible; check with daily use for a week |
| Rings removed from the popover | Bars carry the same values; revisit only if they feel worse in use |

## Open questions

1. **Help target.** Should "Dayline Help" open the README on GitHub, or a short
   in-app help page? Recommendation: the README for now.
2. **Focus menu.** Should the Day › Focus submenu list the same durations as
   the popover, or add "Until End of Day"? Recommendation: the same as the
   popover.
