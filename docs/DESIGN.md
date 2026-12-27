# Design

The rules Dayline's screens follow. The source of each rule is
`docs/DESIGN-IMPROVEMENTS.md`; the values live in `Sources/Dayline/Theme.swift`
and `Sources/Dayline/DesignSystem.swift`. Change the code and this page
together.

## Colour

Every token has a light and a dark value and resolves against the window it
draws in. A view never checks which mode it is in.

### Surfaces

| Token | Light | Dark | Use |
|---|---|---|---|
| `bgCanvas` | `#FAF9F6` | `#1A1917` | Window and popover background |
| `bgCard` | `#FFFFFF` | `#24221F` | Cards |
| `bgSidebar` | `#F4F2EC` | `#151412` | Sidebar, quote blocks |
| `bgInput` | `#FAF9F6` | `#1C1B18` | Text fields |
| `borderHairline` | `#E8E5DE` | `#35322D` | Card and row borders |
| `borderStrong` | `#D8D3C8` | `#4A463F` | Button outlines |
| `cardShadow` | `#14213D` at 5% | `#000000` at 30% | Drop under a card, radius 2, y 1. Dark is a shadow, not a glow |
| `cardEdgeHighlight` | `#14213D` at 6% | `#FFFFFF` at 8% | One-point line along the top edge of a card |

### Text

Four levels that look different side by side. Contrast is light / dark.

| Token | Light | Dark | On canvas | On card | On sidebar | Use |
|---|---|---|---|---|---|---|
| `textPrimary` | `#14213D` | `#F2EFE8` | 15.2 / 15.3 | 16.0 / 13.8 | 14.3 / 16.0 | Body and titles |
| `textSecondary` | `#47536A` | `#BDB7AB` | 7.4 / 8.8 | 7.7 / 8.0 | 6.9 / 9.2 | Supporting text, section headers |
| `textMuted` | `#5F687B` | `#9A9488` | 5.3 / 5.8 | 5.6 / 5.3 | 5.0 / 6.1 | Meta, captions, times |
| `textDisabled` | `#9AA0AC` | `#6B665D` | 2.5 / 3.1 | 2.6 / 2.8 | 2.3 / 3.2 | Disabled controls only |

Every level except disabled clears 4.5:1 on all three surfaces. Disabled text
is exempt, and nothing a person needs to read uses it.

### Colour that is read

A fill colour is not a text colour. Each hue has a text token that clears
4.5:1 on the canvas, on a card and on its own tint.

| Token | Light | Dark | On canvas | On card | On its tint | Use |
|---|---|---|---|---|---|---|
| `accentText` | `#A85000` | `#FFA95C` | 5.2 / 9.3 | 5.5 / 8.4 | 5.0 / 7.4 | Orange text, links |
| `semanticCalmText` | `#1F6B53` | `#7FD6B8` | 6.1 / 10.2 | 6.4 / 9.2 | 5.8 / 8.2 | Running, done, positive |
| `semanticWarmText` | `#8F5A0B` | `#F0C272` | 5.5 / 10.6 | 5.8 / 9.6 | 5.4 / 8.5 | Snoozed, caution |
| `semanticWarmTextSecondary` | `#6E4F1A` | `#E3C58E` | n/a | n/a | 7.0 / 8.5 | Supporting text on a warm card only |
| `semanticAlertText` | `#A8463A` | `#E07A6A` | 5.5 / 6.0 | 5.8 / 5.4 | 5.1 / 5.1 | Skip, Delete, errors |

`semanticAlert` (`#C85A4A` light) is 4.0:1 on the canvas and 3.6:1 on its
tint. It stays for fills, icons and charts and is never used for text.

White on `accentAction` (`#F7931A`, Bitcoin orange), the primary button, is
about 2.4:1. That is below AA, by choice: the button keeps the Bitcoin look.

### Text on a tinted card

Supporting text on a coloured card takes the card's hue, not grey:

| Card | Title | Supporting text |
|---|---|---|
| Warm | `semanticWarmText` | `semanticWarmTextSecondary` |
| Calm | `semanticCalmText` | `semanticCalmText` |
| Alert | `semanticAlertText` | `semanticAlertText` |
| Accent | `accentText` | `accentText` |

`CardTone` in `DesignSystem.swift` carries the fill, border and both text
colours for each.

### Menu bar icon

The menu bar follows the wallpaper as well as the system appearance, so the
icon's tints have their own pair of values (`StatusTint` in `Theme.swift`).
The icon is a template image, drawn by the system in the menu bar's own
colour, in every state except two: a break that is due (accent, with the word
"Due") and a break that is overdue (alert). A running or paused countdown is
monochrome.

## Type

Four sizes. SF Pro throughout.

| Style | Size | Weight | Use |
|---|---|---|---|
| `dlCaption` | 11 | regular | Meta, captions, times, chips |
| `dlBody` | 13 | regular | Body, buttons, form labels, section headers (semibold) |
| `dlHeadline` | 15 | semibold | Card titles |
| `dlTitle` | 22 | bold, rounded | Page and overlay titles |

- Nothing is smaller than 11 pt.
- One exception, Display (`Font.dlDisplay`), for timer and countdown numerals
  only. Its uses: the session countdown (58 pt), the two compact session
  timers (46 and 44 pt) and the count inside the breathing square (30 pt).
- SF Symbol sizes are not text sizes and are set per icon.
- Numbers that change in place (times, countdowns, counts in a column) use
  `.monospacedDigit()`. Monospace is for code and identifiers only: model IDs,
  URLs, keys.

## Spacing

`Space` holds the whole scale. Padding and stack spacing come from it.

| Token | Value |
|---|---|
| `Space.xxs` | 4 |
| `Space.xs` | 8 |
| `Space.sm` | 12 |
| `Space.md` | 16 |
| `Space.lg` | 24 |
| `Space.xl` | 32 |

A 1 pt gap between hairlines, and between the parts of a score bar, is allowed. Control heights (28 and 32) and fixed frame sizes are sizes, not
spacing, and stay as numbers.

## Corner radii

| Token | Value | Use |
|---|---|---|
| `Radius.control` | 8 | Buttons, fields, chips with corners |
| `Radius.card` | 12 | Cards |
| `Radius.overlayCard` | 16 | The break overlay card and the popover's due card |

A shape inside a card uses `Radius.inner(outer:padding:)`, the outer radius
minus the padding between them and never less than 4, so the two curves stay
parallel.

## Motion

Motion is feedback, not decoration.

| What | How |
|---|---|
| Any button, while pressed | Scale to 0.97 over 120 ms |
| Any button, while hovered | Primary shifts to `accentActionHover`. Secondary fills with `bgCanvas`. Destructive and its ghost take a `semanticAlertTint` wash. A link shifts to `accentText` |
| Breathing square | A soft square behind the count opens on the inhale (0.55 to 0.86), holds, and closes on the exhale. Reduce Motion holds it at 0.72 |
| Break overlay arriving | Backdrop fades in over 200 ms; the card rises from 0.96 scale and fades in over 320 ms. One entrance, no stagger |
| Heads-up pill arriving | Drops from the top edge on a spring; shrinks to its countdown over 200 ms after six seconds |
| Dragging a planned break | The block follows the pointer and snaps to five minutes; the landing times are tinted |
| Toast | Slides in |
| Switching section, Settings pane or Summaries tab | Instant |
| Popover status card changing | Instant |
| Opening or folding Not Suggested Right Now, or Why This | Instant |
| A finish moment (break or session done, check-in saved) | The tick bounces once, 150 ms after it appears |
| Break overlay arriving, heads-up pill shrinking to its countdown | The activity figure bounces once |
| An AI insight being generated, or the coach answering | The sparkles symbol pulses until the answer arrives |
| An activity target being met | Its symbol morphs into the tick |

- One curve everywhere: `Motion.curve`, a strong ease-out
  (`0.23, 1, 0.32, 1`).
- Nothing a person does tens of times a day fades.
- With Reduce Motion on, nothing scales or moves, including the breathing halo. The overlay keeps its fade,
  and the heads-up pill fades in instead of dropping. Symbols do not bounce,
  the target morph becomes a cross-fade, and the AI pulse stays (it only
  changes opacity).
- Symbol effects use the helpers in `Theme.swift` (`symbolBounceOnAppear`,
  `symbolPulse(while:)`, `symbolReplaceTransition(value:)`), and only on
  moments that happen a few times a day. Nothing that stays on screen loops.

## Words

| Rule | Example |
|---|---|
| Buttons, menu items and section headers are in Title Case | Start Break, Skip This Break, Take Today Off |
| Short words stay lowercase inside a title | Back On Today is the exception: "On" is part of the verb |
| An ellipsis means the command asks for more before it acts | Check In…, New Entry…, Add Equipment… |
| No ellipsis when it acts at once or only opens a window | Start Break, Open Plan |
| A label in front of a pop-up or field ends with a colon | Default intensity: |
| Sentences stay in sentence case | "No snoozes left. Start or skip." |
| No ALL-CAPS labels anywhere | |

## Menus

- Every action in the popover is also in the menu bar: Dayline, Edit, Day,
  Break, View, Window, Help.
- An item that cannot be used now is disabled, never hidden.
- Shortcuts come from one table, `ShortcutTable` in `DaylineCore`. The checks
  fail if two commands share a key or if a command takes ⌘P, ⌘E, ⌘J, ⌘Y, ⌘F,
  ⌘G or ⌘N for anything but its standard meaning.
- Sections are ⌘1 to ⌘7, in sidebar order. Hide Sidebar is ⌃⌘S.
- A global hotkey is shown beside its menu item but not bound there, so one
  press never fires twice.
- Help › Dayline Help (⌘?) opens the README. The menu is registered as the
  app's Help menu, so macOS adds its search field to it.
- Right-click offers the actions that belong to the thing clicked: a planned
  break, an activity, a journal entry, a meeting. Every right-click action is
  also reachable another way.

## Screens

**Popover** (392 × 640), top to bottom:

1. Header: time into the day as the title, the date and pace under it, and a
   28 pt button that opens the window.
2. One status card (`StatusCardView`): one label, one title, one line of why,
   one primary action. The due card has a 16 pt radius. Under it, when a
   moved break had to go back, one muted line saying so.
3. Quick row: Start Activity, Check In…, New Entry…
4. Next Up: the next three things on the plan as calendar rows, and Open Plan.
5. Goals: four bars with their values (Moved, Breaks, Breathing, Lunch).
6. Inbox row: everything waiting on a decision, in one row with Review…
7. Footer: Focus, Take Today Off, Settings.

Journal, Summaries and the plan are each reachable once from the popover.

**Main window**: a `NavigationSplitView`.

- Sidebar groups, in order: **Today** (Overview, Plan), **Log** (Activities,
  Journal), **Review** (Summaries, Meetings), then a Settings row that opens
  the Settings window.
- Sidebar icons are Bitcoin orange (`accentAction`), Settings included. The
  rest of the app keeps the calm green tint for switches and checkboxes,
  where green reads as "on". The selected row keeps the system highlight.
- The sidebar collapses from its toolbar button and from View › Hide Sidebar.
- The toolbar shows the section as the title and the date as the subtitle,
  with Check In… and Start Break on the right.

**Settings window**: the same split view, with a sidebar that does not
collapse.

- Panes, in order: General, Schedule, Breaks, Equipment, Calendar, Garmin,
  Journal, AI. The toolbar shows the pane's name. Settings reopens on the last
  pane used.
- A pane is a grouped `Form` of `Section`s. Its first cell says what the pane
  is for. A section's explanation goes in its footer, not in a tinted card.
- Rows come from `SettingsForm.swift`: `FormSwitch`, `FormCheckbox`,
  `FormRow` (label left, control right) and `FormNote`. Do not build a row
  from `HStack` and a hairline.
- Fields are the system rounded field. Labels are never given a width; a
  column of labels that must line up goes in a `Grid`.

**Overview**: the day calendar on the left; the same status card, Goals Today
and streaks on the right. Under them, what is not suggested right now
starts folded to one row: "Not Suggested Right Now (6) · Show Why".
Opened, it lists each one with what holds it back, and the score legend.

**A due break** shows one suggestion: name, amount, two facts, then Start, one
button to put it off, and Something Else. That second button reads "Later, in
10 Min" while there are snoozes and "Skip This Break" when there are none.
Scores stay behind "Why This?".

**Session stage**: a guided session across the main screen, on `bgCanvas`,
read from two metres away. It is the one place where text, not only
numerals, uses `dlDisplay`: 56 pt for the step and 160 pt for the count.
Everything else on it is `dlTitle`. Every control has a key, shown in its
tooltip, and none is needed: the session runs, counts and closes by itself.

**Counted card**: a finished session sits above the status card for half an
hour, with − and + for the amount and Undo.

**Score bar**: the four parts of a score (Due, Fits now, Fresh, You take it)
on a 100-point bar, 1 pt apart, so the bar ends at the score. A part worth
nothing takes no room. The tooltip gives each part's points, and they add up
to the score.

**Coach**: my turns are accent bubbles on the right; the coach's are cards on
the left with a sparkles badge, and draw bold and inline code. The coach is
asked to bold at most one thing per reply: the time or number that matters
most. An empty conversation offers Start and three starters that send at a
tap. With sample data on, the starters are disabled.

**Ask Your Own Question** (Summaries): while the field is empty, three starter
questions about the chosen range ask at a tap. They are about patterns, not
about planning today, which is the coach's job.

**Day calendar** (`DayCalendarLayout` in `DaylineCore`, drawn by
`DayCalendarView`):

| Thing | Looks like |
|---|---|
| Meeting | Cool tint, solid border |
| Lunch | Warm tint |
| Break taken | Calm tint, filled |
| Break due | Accent tint, 1.5 pt accent border |
| Break planned | Card colour, dashed accent border |
| Break moved | As planned, with a small ↕ mark and "Moved" in its detail |
| Break skipped | Card colour, dashed grey border, muted text |
| Now | A red line with a dot |
| Anything that has ended | 55% opacity |

- The range is the work hours, stretched by whole hours to take in anything
  outside them. All-day events sit in a strip above the grid.
- Overlapping items share the width in up to three lanes; the rest fold into
  a "+n more" chip whose tooltip names them.
- No item is shorter than 20 pt, so a five-minute event can be read and
  clicked. A long title is cut on one line and shown in full in the tooltip.
- Positions follow elapsed time, so a day with a clock change is 23 or 25
  hours tall and nothing overlaps.
- A planned break can be dragged up or down after 4 pt of travel. While it is
  dragged, the times it may land on are drawn as accent-tinted bands, the
  block shows the time it would land on, and anywhere else gets a red border
  and the not-allowed cursor. Move To on its right-click menu does the same
  from the keyboard and VoiceOver.

**Heads-up pill** (`HeadsUpLayout` in `DaylineCore`, drawn by
`HeadsUpPillView`):

| Screen | Looks like |
|---|---|
| Built-in display with a notch | Black, joined to the notch: square top, round bottom. At rest as wide as the notch, with the countdown under it |
| Any other display | Regular material, rounded, in the middle of the menu bar at rest; opens down from there |
| Increase Contrast | Solid card colour (black on the notch) and a border |

- The panel never becomes key and is on every Space except full-screen ones.
- Open, it always covers where it rested, so pointing at it never shrinks it
  out from under the pointer.

## Switch or checkbox

- A **switch** turns a whole section or feature on or off. Its effect is
  immediate, and the controls it governs go disabled, not hidden.
- A **checkbox** picks an item in a list or one option among several.
- A segmented choice is the system segmented control.

| Switch | Checkbox |
|---|---|
| Launch at login, Breathing sound, Sounds | Each workday |
| Adapt to habits, Catch up on breaks | Each exercise |
| Pause while media plays | Each calendar |
| Hold lunch in my calendar | Each standing-call rule |
| Morning break plan | Ask on demand, Let the plan choose (under that switch) |
| Weekly insight, Reflection paragraph | Journal text, Calendar titles (what is shared) |
| Use built-in equipment | Each piece of equipment; Morning, After lunch, End of day check-ins |

Equipment is the model: the switch governs the list, each item is a checkbox
with its length beside it, and switching off dims the list with its ticks
still showing. Each row has its own remove button (trash, and Remove on
right-click); a removed built-in piece can be added back. Under the list, Add
Equipment… adds equipment of your own. Once a built-in piece has been removed,
it becomes a menu that offers that piece first. Every row, built-in or your
own, has its name as a text field and a Details… button that opens the rest
below the list. A built-in name left blank shows the built-in title. Built-in
details list each exercise the piece brings, with its length, rhythm, reps or
rounds, intensity and steps, and Reset. A new row of your own takes the
cursor in its name.

## Empty, loading and error states

Every screen that can be empty says why and offers the next step, with
`EmptyStateView`: one line of what is missing and one button that fixes it.
A state that needs nothing done has no button.

| Situation | Says | Action |
|---|---|---|
| Garmin not connected | Garmin Is Not Set Up | Set Up Garmin… |
| Garmin connected, nothing synced | No Garmin Readings, with the error if there is one | Retry |
| Calendar access refused | Dayline Cannot See Your Calendar | Open Privacy Settings… |
| Calendar access never asked | Connect Your Calendar | Allow Calendar Access… |
| No AI key, or a request failed | Add an API Key, or the error | Add Key… |
| Day off | Off Today | None |
| Weekday with no work hours | No Work Hours Today | None |
| Nothing ever started or logged | Welcome to Dayline | Start Day |

- `CalendarAccessState`, `GarminState` and `AIKeyState` in `StateViews.swift`
  are the three that appear on more than one screen. Use them; do not write
  the sentence again.
- None of them shows over the sample data.
- Inside a card that has other content, pass `compact: true`.

## Layout

- No fixed width on a text button or label. A layout has to survive labels
  40% longer. A label that lines up with others takes `minWidth`, or sits in a
  `Grid` column.
- Clock times are text too: "9:30 AM" is wider than "09:30".
- Table columns are the exception: they truncate on one line and show the full
  text in a tooltip.
- A segmented control takes its own width (`.fixedSize()`), never a number.
- Every icon-only control has a tooltip and an accessibility label.

## Banned

| Pattern | Use instead |
|---|---|
| ALL-CAPS kickers and eyebrows | A Title Case section header, or fold the text into the subtitle |
| A coloured stripe down the side of a quote or card | A filled block (`bgSidebar`, radius 8). The status card is the exception: a 3 pt bar in the card's text colour (accent on a neutral card) marks the one "what to do now" card |
| Monospaced times and counters | SF Pro with `.monospacedDigit()` |
| Rings standing in for content | Labelled bars with the number beside them |
| Fades on frequent actions | An instant swap |
| Grey supporting text on a coloured card | The card's own text colour |
| A hidden menu item | A disabled one |
| Hard-coded hex in a view | A token in `Theme.swift` |

## Where the sources disagree

The review behind this work drew on seven design guides, and they do not
always agree. These are the calls Dayline made.

| Question | One side | Other side | Dayline |
|---|---|---|---|
| How to show the day | A signature strip unique to the product | Familiarity: build on what people know | A traditional day calendar. The day reads like every other calendar |
| How much personality | Spend boldness in one place | Look like the system | Native structure (menus, sidebar, Settings, controls); the warm palette and the due card carry the brand |
| Animation | One orchestrated entrance per container | Remove animation from anything frequent | Both: the break overlay gets one entrance; sections, tabs and the popover get none |
| Smallest text | 10 pt is allowed on macOS | Fewer sizes, nothing tiny | 11 pt minimum, four sizes |
| Section labels | Uppercase eyebrows add hierarchy | macOS uses Title Case headers | Title Case, 13 pt semibold, secondary colour |
| Coloured menu bar icon | Colour shows state at a glance | Menu bar icons are template images | Template always, colour only when a break is due or overdue |
| Custom controls | A custom segmented picker matches the palette | Use the system control | System controls in Settings |
| Progress rings | Compact and recognisable | Rings hide the number they stand for | Bars with the value written beside them |

Where `docs/DESIGN-IMPROVEMENTS.md` and the prototype canvas disagree, the
spec wins.
