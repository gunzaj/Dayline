# Polish, UX, Performance, and Hardening

Dec 17, 2026 · Gunther · Status: ready to build

A second-pass spec covering bugs, performance bottlenecks, visual polish, and
user experience improvements across Dayline. Every item is self-contained and
numbered so a coding agent can implement and verify them one by one.

- **Follows from:** `docs/DESIGN.md` and `docs/DESIGN-IMPROVEMENTS.md`.
- **No data migration.** No changes to `state.json` schema.
- **No rebrand.** Preserves the warm-paper light/dark palette, 4-step type
  scale, 6-step spacing scale, and restrained motion rules in `docs/DESIGN.md`.

## Constraints

Every item in this spec must obey the project constraints from `docs/DECISIONS.md`
and `docs/DESIGN.md`:

- **No Xcode, no SwiftUI macros.** `@State`, `@Observable`, and `#Preview` do
  not compile. Use `ObservableObject` / `@Published` with a small `*UI` class
  per view when local view state is needed.
- **Strict builds.** `make test` must pass after every item. Builds use
  `-warnings-as-errors` and `-strict-concurrency=complete`.
- **Pure logic in `DaylineCore`.** Any new testable logic belongs in
  `DaylineCore` with assertions added to `Sources/DaylineChecks/main.swift`.
- **macOS 14 minimum.** No macOS 15+ APIs without `#available` guards.
- **Light and dark.** Every new color or opacity must work in both modes.
- **Accessibility.** Respect `@Environment(\.accessibilityReduceMotion)`,
  `@Environment(\.colorSchemeContrast)`, and VoiceOver labels/announcements.
- **No fades on frequent actions.** Section/tab/status-card swaps stay instant.
- **Update `docs/DESIGN.md`** whenever a token, motion rule, or screen layout
  changes.

## Delivery plan

Work through the passes in order (or item by item within a pass):

| Pass | Theme | Items |
|---|---|---|
| 1 | Bug fixes | #1–#4 |
| 2 | Performance | #5–#10 |
| 3 | Design & visual polish | #11–#17 |
| 4 | User experience | #18–#21 |

---

## Pass 1: Bug fixes

### #1 Fix `CalendarDragUI` `Esc` key monitor leak

- **File:** `Sources/Dayline/Views/DayCalendarView.swift` (`CalendarDragUI`, lines 356–403; `DayCalendarView`, line 419)
- **Problem:**
  - `begin(itemID:slotID:ranges:)` installs a local `NSEvent` `.keyDown` monitor without removing any prior monitor.
  - `cancel()` does not remove `keyMonitor`.
  - `CalendarDragUI` has no `deinit`, and `DayCalendarView` has no `.onDisappear`. Switching sidebar sections or losing focus mid-drag can leave the monitor installed and permanently swallow `Esc` presses app-wide.
- **Change:**
  - Extract a `removeKeyMonitor()` helper in `CalendarDragUI`.
  - Call `removeKeyMonitor()` at the start of `begin(...)`, inside `cancel()`, inside `end()`, and in `deinit` (storing the monitor token in a `nonisolated(unsafe)` or removing via a clean helper compatible with `-strict-concurrency=complete`).
  - Add `.onDisappear { drag.end() }` to `DayCalendarView`.
- **Done when:** Starting a drag, pressing `Esc` or switching sidebar sections mid-drag never leaves a lingering key monitor, and `Esc` continues to work everywhere in the app.

### #2 Guard `NaN` division and pause-aware rest timer in `SessionView`

- **File:** `Sources/Dayline/Views/SessionView.swift` (`intervalContent`, lines 470–501; `gripsContent`, lines 503–564; `SessionUI`, lines 7–23; `.onChange(of: clock.now)`, lines 88–99)
- **Problem:**
  1. In `intervalContent`, if `work + rest <= 0`, `ui.elapsed.truncatingRemainder(dividingBy: cycle)` and `Int(ui.elapsed / cycle)` trap with `Int(NaN)`.
  2. In `gripsContent`, `Double(ui.reps) / Double(target)` lacks a `max(1, target)` guard (unlike `repContent`).
  3. `ui.restUntil = Date().addingTimeInterval(TimeInterval(rest))` uses wall-clock time, so the rest timer keeps counting down while the session is paused.
- **Change:**
  1. In `intervalContent`, clamp `work = max(1, Double(pattern.work))`, `rest = max(0, Double(pattern.rest))`, and `cycle = max(1, work + rest)`. Guard `rest > 0` before dividing `(inCycle - work) / rest`.
  2. In `gripsContent`, clamp `target = max(1, session.exercise.targetReps ?? 10)`.
  3. Track rest against `ui.elapsed` (e.g., `restEndsAtElapsed: TimeInterval?`) instead of wall-clock `Date`, so pausing the session freezes the rest countdown alongside the session timer.
- **Done when:** Zero/negative interval or rep configs cannot crash, and pausing a `setsReps` session freezes the rest countdown until resumed. Add a pure helper check in `DaylineChecks` if extracted to `DaylineCore`.

### #3 Fix `MoodGridView` hover & cursor race between adjacent tiles

- **File:** `Sources/Dayline/DesignSystem.swift` (`MoodGridView.tile`, lines 620–626)
- **Problem:** Moving directly from tile A to tile B can deliver `onHover(true)` for B before `onHover(false)` for A. Unconditionally running `ui.hover = inside ? point : nil` and `(inside ? NSCursor.pointingHand : NSCursor.arrow).set()` clears tile B's hover highlight and resets the cursor to an arrow while hovering tile B.
- **Change:**
  - In `.onHover { inside in ... }`:
    - If `inside`, set `ui.hover = point`.
    - Else if `ui.hover == point`, set `ui.hover = nil`.
  - Update the cursor from `ui.hover != nil ? NSCursor.pointingHand : NSCursor.arrow`.
  - Reset `ui.hover = nil` and `NSCursor.arrow.set()` in `.onDisappear` of `MoodGridView`.
- **Done when:** Sweeping the pointer rapidly across all 16 mood tiles keeps the hover ring and pointing-hand cursor stable on the hovered tile, and leaving the view restores the arrow cursor.

### #4 Fix `BreakOverlayView` `Return` key mismatch on page 2+

- **File:** `Sources/Dayline/Views/BreakOverlayView.swift` (lines 48–51, 124–159)
- **Problem:** When the user clicks "Show Three More" (`model.menuPage > 0`), `menuSummary` still says `"Return starts the best fit."` and pressing `Return` calls `model.startBreakNow()`, which starts the page-0 best fit rather than a card visible on the current page.
- **Change:**
  - On `menuPage == 0`, `Return` starts `model.menuCards.first` (the best fit) and `menuSummary` keeps `"Return starts the best fit."`
  - On `menuPage > 0`, `Return` starts `model.menuCards.first` (the first card shown on the current page) via `model.startFromMenu(first)`, and `menuSummary` updates to `"Return starts the first option."` (or falls back to `model.startBreakNow()` when `showsMenu` is false).
- **Done when:** Pressing `Return` on any page of the break menu starts the first visible card on that page, and the summary copy matches what `Return` actually starts.

---

## Pass 2: Performance

### #5 Split the 1-second session clock from non-timer screens

- **Files:** `Sources/Dayline/AppModelTypes.swift` (`AppClock`), `Sources/Dayline/AppModel.swift` (`evaluate`, `updateSession`), `Sources/Dayline/Views/SessionView.swift`, `Sources/Dayline/Views/StatusCardView.swift`, `Sources/Dayline/Views/PopoverView.swift`, `Sources/Dayline/Views/PlanView.swift`, `Sources/Dayline/Views/JournalView.swift`, `Sources/Dayline/Views/SummariesView.swift`
- **Problem:** `updateSession()` calls `clock.tick()` every second while a break runs. Because `PopoverView`, `PlanView`, `JournalView`, `SummariesView`, and `StatusCardView` all observe `AppModel.shared.clock`, every one of those views recomputes its full `body` every second during a session (including `JournalView`'s sidebar loop and `SummariesView`'s charts).
- **Change:**
  - Keep `clock` (or add a dedicated `sessionClock: AppClock`) so that:
    - `sessionClock` ticks every 1 second *only* while a session is running and is observed *only* by `SessionView` (and a small live-countdown subview inside `StatusCardView`'s `sessionCard`).
    - `clock` (the general wall clock) ticks only on `evaluate()` (10-second cadence) or when the minute/day changes, so `JournalView`, `SummariesView`, `PlanView`, and idle `PopoverView` do not redraw at 1 Hz during a break.
- **Done when:** During an active session, `SessionView` still updates smoothly at 1 Hz, while `JournalView`, `SummariesView`, and `PlanView` do not re-evaluate their bodies every second.

### #6 Cache `dayCalendarItems` and `dayCalendarLayout` on `AppModel`

- **Files:** `Sources/Dayline/Views/DayCalendarView.swift` (lines 14–41), `Sources/Dayline/AppModel.swift`
- **Problem:** `dayCalendarItems` and `dayCalendarLayout` are uncached computed properties on `AppModel`. Every redraw of `OverviewView` or `PopoverView` rebuilds all `DayCalendarItem`s and recomputes `DayCalendarLayout.make(...)` from scratch.
- **Change:**
  - Cache `dayCalendarItems` and `dayCalendarLayout` on `AppModel` keyed by a lightweight signature (day key, `planGeneration`, break count/IDs, `decision`, `session` state, current minute bucket `Int(now.timeIntervalSinceReferenceDate / 60)`).
  - Invalidate the cache inside `invalidateMetricsCache()` and whenever `session`, `decision`, or `state.breaks` changes.
- **Done when:** Repeated reads of `model.dayCalendarItems` and `model.dayCalendarLayout` within the same minute/state return the cached values without recomputing `DayCalendarLayout.make`.

### #7 Stop the idle 1-second `TimelineView` in `HeadsUpPillView`

- **File:** `Sources/Dayline/HeadsUpPill.swift` (`HeadsUpPillView`, lines 285–297)
- **Problem:** `TimelineView(.periodic(from: .now, by: 1))` wraps `if let headsUp = ui.headsUp`, and the `NSPanel` is reused (`isReleasedWhenClosed = false`). Once the pill has been shown once, the 1-second `TimelineView` continues firing indefinitely while the panel is hidden.
- **Change:**
  - Gate the `TimelineView` with `if let headsUp = ui.headsUp { TimelineView(.periodic(from: .now, by: 1)) { ... } }` so no periodic timer exists when `ui.headsUp == nil`.
- **Done when:** When the heads-up pill is hidden (`ui.headsUp == nil`), `HeadsUpPillView` performs zero periodic ticks.

### #8 Cache the menu bar base icon instead of reading PNGs from disk every tick

- **File:** `Sources/Dayline/DaylineApp.swift` (`statusImage`, lines 182–206)
- **Problem:** `statusImage(_ tint:)` reads `MenuBarIcon.png` and `MenuBarIcon@2x.png` synchronously via `Data(contentsOf:)` on the main thread every time `updateStatusItem()` runs (every 10 seconds, or every 1 second during a session).
- **Change:**
  - Load the base 1x/2x `NSImage` once into a cached `private lazy var baseStatusGlyph: NSImage?` property on `AppDelegate`.
  - Also cache the tinted variants keyed by `(StatusTint, menuBarIsDark)` or redraw from the cached in-memory `baseStatusGlyph`.
- **Done when:** Disk I/O for `MenuBarIcon*.png` happens at most once per app launch.

### #9 Move `MediaMonitor.sample()` off `@MainActor`

- **Files:** `Sources/Dayline/Infrastructure.swift` (`MediaMonitor`, lines 87–250+), `Sources/Dayline/AppModel.swift` (`refreshMedia`, lines 792–799)
- **Problem:** CoreAudio and CoreMediaIO HAL queries run synchronously on the main thread every 10 seconds. When Bluetooth audio devices switch profiles or a camera initializes, HAL IPC can stall for 50–300 ms and hitch UI input.
- **Change:**
  - Capture `frontmost` bundle ID and `ignoreBundleIDs` on `@MainActor` (or pass them into `sample`), run the CoreAudio/CoreMediaIO queries on a dedicated serial `DispatchQueue(label: "com.dayline.media", qos: .utility)` (or a Swift `actor`), and hop back to `@MainActor` to diff/publish `media` and call `trackTalkSession()`.
  - Guard against overlapping samples with an in-flight flag (`mediaBusy`) so a slow HAL call never queues up duplicate polls.
- **Done when:** `refreshMedia()` performs no synchronous CoreAudio/CMIO calls on the main thread, compiles cleanly under `-strict-concurrency=complete`, and call/camera/mic detection behaves identically.

### #10 Move `Store.backupNow()` onto `writeQueue`

- **File:** `Sources/DaylineCore/Store.swift` (`backupIfNeeded`, `backupNow`, lines 185–214)
- **Problem:** `saveSoon` carefully encodes and writes on `writeQueue` with a per-write `JSONEncoder`, but `backupNow` still encodes and writes synchronously on the caller's thread (the main thread) using the shared `compactEncoder`.
- **Change:**
  - Add an async `backupSoon(_ state: AppState)` (or dispatch `backupNow`'s encoding + atomic write onto `writeQueue` using `Store.compactData(state)`), keeping a synchronous variant only if required by tests/CLI.
  - Ensure `Store.flush()` waits for queued backups just like queued saves.
- **Done when:** Periodic daily backups never encode or write JSON on the main thread, and `Store` tests in `DaylineChecks` remain green.

---

## Pass 3: Design & visual polish

### #11 Fix dark-mode card elevation and add subtle surface depth

- **File:** `Sources/Dayline/Theme.swift` (`DaylineCard`, lines 330–345)
- **Problem:** `DaylineCard` uses `.shadow(color: Color.textPrimary.opacity(0.04), radius: 1, x: 0, y: 1)`. In dark mode `textPrimary` is `#F2EFE8`, which casts a faint light glow under cards instead of a shadow.
- **Change:**
  - Replace the shadow color with a dedicated adaptive token in `Theme.swift` (e.g., `cardShadow`: light `0x14213D` at `0.05` opacity, dark `0x000000` at `0.30` opacity, `radius: 2, y: 1`).
  - Add a subtle top-edge inner hairline or adaptive border polish so cards feel crisp and layered in dark mode without losing the warm-paper aesthetic.
  - Document the token in `docs/DESIGN.md`.
- **Done when:** Cards in dark mode cast a true dark shadow with clean edge separation, and light mode remains calm and paper-like.

### #12 Add pointer hover states across buttons and interactive rows

- **Files:** `Sources/Dayline/Theme.swift` (button styles), `Sources/Dayline/DesignSystem.swift` (`LinkButtonStyle`), `Sources/Dayline/Views/BreakMenuView.swift` (`MenuCardView`), `Sources/Dayline/Views/PopoverView.swift` (`nextUpRow`), `Sources/Dayline/Views/DayCalendarView.swift` (`block`)
- **Problem:** `Theme.swift` already defines `accentActionHover` and `accentPrimaryHover`, and buttons have press dips, but controls give no hover feedback when moving the pointer over them.
- **Change:**
  - Add a lightweight `HoverButtonWrapper` (using a small `ObservableObject` hover flag, since `@State` cannot be used without SwiftUI macros) or hover-aware modifier for:
    - `PrimaryButtonStyle` (`accentAction` → `accentActionHover` on hover)
    - `SecondaryButtonStyle` (subtle `bgCard` → `bgCanvas` tint + `borderStrong` on hover)
    - `DestructiveButtonStyle` / `GhostDestructiveButtonStyle` (subtle `semanticAlertTint` wash on hover)
    - `LinkButtonStyle` (subtle underline or `accentText` shift on hover)
  - Add subtle hover highlights to `MenuCardView`, `nextUpRow`, and movable `DayCalendarView` blocks.
  - For movable dashed break blocks in `DayCalendarView`, show a subtle drag affordance (e.g., faint 6-dot or `line.3.horizontal` handle) and `NSCursor.openHand` on hover (resetting safely using the same non-racy pattern as #3).
- **Done when:** Buttons, break menu cards, popover Next Up rows, and movable calendar blocks respond crisply to hover in both light and dark mode with no stuck cursors.

### #13 Tighten `OverviewView` hierarchy and responsive activity targets

- **Files:** `Sources/Dayline/Views/MainWindowView.swift` (`OverviewView`, `activityTargetsCard`, lines 113–328), `Sources/Dayline/Views/BreakMenuView.swift` (`MenuRestList`, lines 272–316), `Sources/Dayline/Views/StatusCardView.swift` (lines 45–75)
- **Change:**
  1. **Collapsible `MenuRestList`:** Default `MenuRestList` to collapsed as a single clean disclosure row inside `DlCard` (*"Not in the Top Three Right Now (N) · Show why"*). Clicking expands the full list and `ScoreLegend`.
  2. **Stronger `StatusCardView` visual anchor:** Add a subtle 3 pt vertical accent bar on the leading edge of `StatusCardView`'s card frame matching `tone.text` (or `accentPrimary` for `.neutral`) so the "what to do now" card stands out immediately on Overview and Popover.
  3. **Responsive `activityTargetsCard`:** Replace the fixed `width: 170` and `width: 130` frames in `OverviewView.activityTargetsCard` with a SwiftUI `Grid` (matching `GoalBarsView` in `DayCalendarView.swift:656`) so activity titles and summaries size naturally without premature truncation or wasted whitespace.
- **Done when:** Overview shows Today, Status, Goals, Streaks, and Activities cleanly without `MenuRestList` dominating the middle of the page, and `activityTargetsCard` lays out cleanly at both 960 pt minimum width and 1240 pt default width.

### #14 Elevate `DayCurveChart` with soft area fill, axis labels, and hover scrubber

- **File:** `Sources/Dayline/Views/Charts.swift` (`DayCurveChart`, lines 5–144)
- **Change:**
  1. Add a subtle vertical gradient fill (`color.opacity(0.10)` → `color.opacity(0.0)`) under both the Stress and Body Battery paths.
  2. Add quiet `0`, `50`, `100` axis labels (`dlCaption`, `DL.faint`) at the left edge of the gridlines, offsetting the plot left edge slightly so lines don't collide with labels.
  3. Add an interactive hover scrubber (backed by a small `DayCurveChartUI: ObservableObject` holding `hoverX: CGFloat?`):
     - Hovering draws a 1 pt vertical hairline at the nearest sample's `x`, small highlighted dots on the Stress and Body Battery curves, and a compact floating pill showing `time · Stress X · Body Battery Y` (clamped inside the chart bounds so it never clips).
     - Leaving the chart clears `hoverX`.
- **Done when:** `DayCurveChart` looks rich and legible in both light and dark mode, hovering smoothly scrubs exact readings, and accessibility summary stays intact.

### #15 Polish `WeekBars` and `ScoreBar` with today marker and segment tooltips

- **Files:** `Sources/Dayline/Views/Charts.swift` (`WeekBars`, lines 146–192), `Sources/Dayline/Views/BreakMenuView.swift` (`ScoreBar`, lines 11–34)
- **Change:**
  1. In `WeekBars`: highlight today's column (compare `DayKey.make(day.date) == DayKey.make(Date())` or pass `todayKey: String?`) with `DL.ink` semibold weekday label and a 4 pt accent dot underneath. Add `.help(...)` on each column showing exact minutes and target status.
  2. In `ScoreBar`: add a `1 pt` gap between non-zero segments (clamping widths so they stay within `proxy.size.width`), and add a `.help(...)` tooltip breaking down `"Score \(total)/100 — Due \(due), Fits now \(fit), Fresh \(fresh), You take it \(take)"`.
- **Done when:** Today is immediately recognizable in `WeekBars`, and hovering any `ScoreBar` explains its four colored segments without needing to find the legend.

### #16 Add a peripheral breathing halo to `BreathingSquare`

- **File:** `Sources/Dayline/Views/BreathingSquare.swift` (`square(_:)`, lines 104–130)
- **Change:**
  - Inside the breathing square, render a soft rounded square (`accent.opacity(0.08)` fill) behind the center text that smoothly scales with the breath phase:
    - Phase 0 (Inhale): expands from `0.55` → `0.86`
    - Phase 1 (Hold): holds at `0.86`
    - Phase 2 (Exhale): contracts from `0.86` → `0.55`
    - Phase 3 (Hold): holds at `0.55`
  - When `reduceMotion` is true, keep the inner square at a static `0.72` scale with no expansion/contraction.
- **Done when:** Users can follow the breath peripherally via the expanding/contracting halo, and Reduce Motion disables the scaling.

### #17 Polish `CoachView` readability and empty-state starter prompts

- **File:** `Sources/Dayline/Views/CoachView.swift` (`CoachView`, `MessageRow`, lines 1–260)
- **Change:**
  1. Render assistant message text using `AttributedString(markdown: message.text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))` (falling back to plain `Text(message.text)` on parse failure) so bold emphasis and inline code render cleanly.
  2. Add a small subtle Dayline/sparkles badge beside assistant messages for clear visual separation from user bubbles.
  3. When `coach.isConfigured && messages.isEmpty && !coach.busy`, show 3 compact starter chips below the empty state (e.g., *"Lighter afternoon"*, *"Protect deep work"*, *"Low energy today"*) that fill `coach.draft` and send on tap (disabled in demo mode).
- **Done when:** Coach replies render inline markdown cleanly, assistant vs. user turns are visually distinct, and empty conversations offer one-tap starters.

---

## Pass 4: User experience

### #18 Keyboard-first shortcuts on `BreakOverlayView` (`1`/`2`/`3`) and `SessionView` (`Space` / `−`)

- **Files:** `Sources/Dayline/Views/BreakOverlayView.swift`, `Sources/Dayline/Views/BreakMenuView.swift`, `Sources/Dayline/Views/SessionView.swift`
- **Change:**
  1. On `BreakOverlayView` (when `showsMenu` is true):
     - Handle `.onKeyPress` for `"1"`, `"2"`, `"3"` to start `model.menuCards[0]`, `[1]`, `[2]` respectively and dismiss the overlay.
     - Show a compact `Keycap` (`1`, `2`, `3`) on each overlay tile's Start button (non-compact `MenuCardView` only).
  2. On `SessionView`:
     - In `repContent` and `gripsContent`, add a small `−` button beside `+ One Rep` / `+ Rep` (disabled at `0`) so accidental double-taps can be corrected without hitting Reset.
     - Add `.onKeyPress(.space)` on `SessionView` when `session.exercise.guidance == .repCounter || session.exercise.guidance == .setsReps` (and not resting) to increment `ui.reps` by 1.
- **Done when:** Users can pick any of the 3 overlay breaks with keys `1`/`2`/`3`, and can count or decrement reps in `SessionView` using `Space` or `−`.

### #19 Show live rest countdown and progress in `SessionView.gripsContent`

- **File:** `Sources/Dayline/Views/SessionView.swift` (`gripsContent`, lines 503–564)
- **Change:**
  - While resting (using the pause-aware rest state from #2), display the live remaining seconds (`"Rest · \(secondsLeft) s"` with `.monospacedDigit()`) and drive the `Meter` with rest progress in `DL.calm` instead of static `"Rest"` text.
  - Play a quiet `SoundPlayer.tick(enabled: model.settings.sounds)` when rest finishes.
- **Done when:** During a `setsReps` rest interval, the user sees a live second-by-second countdown and progress bar, and gets an optional subtle cue when ready for the next set.

### #20 Add one-click hover actions to `PopoverView` `Next Up` rows

- **File:** `Sources/Dayline/Views/PopoverView.swift` (`nextUpRow`, lines 185–208)
- **Change:**
  - Track hovered item ID in a small `PopoverUI: ObservableObject` (`@Published var hoveredNextUpID: String?`).
  - When hovering a `nextUpRow`:
    - For `.breakPlanned` or `.breakDue`: show a subtle inline play icon button (`Start Now`) + a `…` `Menu` button opening `PlanMenus.items(model: model, for: item)`.
    - For `.meeting` or `.lunch`: show a subtle `…` `Menu` button opening `PlanMenus.items(model: model, for: item)`.
  - Keep the right-click `.contextMenu` intact as well.
- **Done when:** Trackpad and mouse users can start, move, or skip an upcoming break from the popover in one click without discovering right-click.

### #21 Fix stale onboarding copy about Dock vs. menu bar

- **File:** `Sources/Dayline/Views/OnboardingView.swift` (`welcome`, lines 76–78)
- **Problem:** `NoticeCard` currently says *"Dayline lives in the menu bar. The first time you quit, look for the dot in the menu bar rather than the Dock."* Dayline uses `app.setActivationPolicy(.regular)` (it has a Dock icon), and quitting actually exits the app—it's closing the window that keeps it running in the menu bar.
- **Change:**
  - Update the `NoticeCard` title/message to accurately describe behavior: e.g., title `"Always in the menu bar"`, message `"Closing the window keeps Dayline running in the menu bar so break prompts still arrive. Quit from the Dayline menu when you want to stop it completely."`
- **Done when:** Onboarding accurately matches `DaylineApp.swift`'s activation policy and window-closing behavior.

---

## Verification checklist (for every PR / pass)

- `make test` passes with zero warnings (`-warnings-as-errors`, `-strict-concurrency=complete`).
- Manual check in **Light** and **Dark** mode.
- Manual check with **Reduce Motion** and **Increase Contrast** enabled.
- VoiceOver spot-check on Popover, Overview, Break Overlay, and Session Window.
- `docs/DESIGN.md` updated if any token or interaction rule changed.
