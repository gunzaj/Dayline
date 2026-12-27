import AppKit
import DaylineCore
import SwiftUI

// The day as a calendar, the goal bars beside it, and the right-click menus
// that belong to the things on it. The Overview and the popover share all of
// it, so a break looks and behaves the same wherever it is shown.

// MARK: - Model glue

extension AppModel {
    /// Today as calendar items: what the plan holds, what was done, and the
    /// break that is due or running.
    /// Today as calendar items. Repeated reads in the same minute and state
    /// return the cached value instead of rebuilding the layout.
    var dayCalendarItems: [DayCalendarItem] {
        dayCalendarSnapshot().items
    }

    /// The calendar for today, over work hours and anything outside them.
    var dayCalendarLayout: DayCalendarLayout? {
        dayCalendarSnapshot().layout
    }

    private var dayCalendarSignature: String {
        let minute = Int(now.timeIntervalSinceReferenceDate / 60)
        let breakIDs = state.breaks(on: todayKey()).map(\.id).joined(separator: ",")
        let due = decision.dueAt.map { Int($0.timeIntervalSinceReferenceDate) } ?? -1
        let exercise = decision.exercise?.id ?? ""
        let advice = breakAdvice?.exercise.id ?? ""
        let sessionID = session?.id ?? ""
        let paused = session?.isPaused == true
        return [
            todayKey(), "\(calendarPlanGeneration)", breakIDs,
            "\(decision.phase)", "\(decision.isDue)", "\(due)", exercise, advice,
            sessionID, "\(paused)", "\(minute)",
            // Added breaks, the forecast's picks and the live slot change
            // what is drawn without the planner running again.
            "\(state.breakAdditions(on: todayKey()).hashValue)", "\(breakForecast.hashValue)",
            liveBreak.map { "\($0.slotID)@\(Int($0.at.timeIntervalSinceReferenceDate))" } ?? "",
            "\(activeBreakMoves.hashValue)", "\(activeBreakSkips.hashValue)",
            "\(health.bodyBattery ?? -1)", "\(health.stress ?? -1)",
        ].joined(separator: "|")
    }

    private func dayCalendarSnapshot() -> (items: [DayCalendarItem], layout: DayCalendarLayout?) {
        let signature = dayCalendarSignature
        if let cached = lookupDayCalendarCache(signature) { return cached }
        let built = makeDayCalendarSnapshot()
        storeDayCalendarCache(signature, built)
        return built
    }

    private func makeDayCalendarSnapshot() -> (items: [DayCalendarItem], layout: DayCalendarLayout?) {
        let decision = self.decision
        var due: (at: Date, title: String, minutes: Int)?
        if decision.isDue, session == nil, let exercise = decision.exercise {
            due = (at: decision.dueAt ?? now, title: exercise.name,
                   minutes: suggestedMinutes(for: exercise))
        }
        var items = DayCalendar.items(plan: todayPlan, events: state.breaks(on: todayKey()),
                                      forecast: breakForecast, skips: activeBreakSkips,
                                      moved: Set(appliedPlan?.moved.keys.map { $0 } ?? []),
                                      due: due,
                                      live: liveBreak.map { (slotID: $0.slotID, at: $0.at) },
                                      dayEnded: today?.end != nil || today?.isOff == true,
                                      now: now, time: { Fmt.time.string(from: $0) })
        if let session {
            items.append(DayCalendarItem(id: "session", kind: .breakDue, start: session.startedAt,
                                         end: session.endTime(at: now), title: session.exercise.name,
                                         detail: session.isPaused ? "Paused" : "In progress"))
        }
        let layout = todayPlan.map {
            DayCalendarLayout.make(items: items, workStart: $0.workStart, workEnd: $0.workEnd, now: now)
        }
        return (items, layout)
    }

    func planSlot(id: String?) -> PlanItem? {
        guard let id else { return nil }
        return todayPlan?.timeline.first { $0.id == id && $0.kind == .breakOpportunity }
    }

    /// "3 min, strength. 75 min seated." Length, type and why in one line,
    /// with the plan's own reason after it when there is one.
    var dueSummary: String {
        let decision = self.decision
        var parts: [String] = []
        if let exercise = decision.exercise {
            let minutes = suggestedMinutes(for: exercise)
            let kind = (decision.kind?.title ?? "Movement").lowercased()
            parts.append("\(minutes) min, \(kind).")
        }
        for text in [decision.why, decision.planWhy ?? ""] {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let closed = trimmed.last.map { ".!?…".contains($0) } ?? true
            parts.append(closed ? trimmed : trimmed + ".")
        }
        return parts.joined(separator: " ")
    }

    /// A meeting can be moved between desk, pad and sitting until it ends or
    /// a session for it has been started.
    func canEditStanding(eventID: String, end: Date) -> Bool {
        guard end > now else { return false }
        return !state.breaks(on: todayKey()).contains { $0.sourceEventID == eventID }
    }

    /// Shows the day in Calendar. Dayline never edits the calendar itself.
    func openInCalendar(at date: Date) {
        let seconds = Int(date.timeIntervalSinceReferenceDate)
        if let url = URL(string: "calshow:\(seconds)"), NSWorkspace.shared.open(url) { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
    }
}

// MARK: - Right-click menus

/// The items of each right-click menu. They are plain functions that take the
/// model, because a context menu is drawn outside the view tree and cannot be
/// relied on to see the environment.
@MainActor
enum PlanMenus {

    /// A planned break, or the one that is due: when, or not at all. What it
    /// is gets picked at the break, so the plan only shows the likely one.
    @ViewBuilder
    static func breakItems(model: AppModel, slot: PlanItem?, isDue: Bool) -> some View {
        let pick = slot.flatMap { model.slotPick($0) }
        // The due break is skipped as before, and the next prompt moves on
        // from now. A break still ahead is dropped where it stands, and the
        // reason is asked in the same gesture.
        if isDue {
            Button("Start Now") { model.startSuggestion() }
                .disabled(!model.decision.isDue || model.session != nil)
            Button("Later, in \(model.settings.snoozeMinutes) Min") { model.snoozeBreak() }
                .disabled(!model.decision.isDue || !model.canPostpone)
            Button("Skip This Break") { model.skipDueBreak() }
                .disabled(!model.decision.isDue)
        } else {
            Button(pick.map { "Start \($0.exercise.name) Now" } ?? "Start Now") {
                if let slot { model.startSlotNow(slot) }
            }
            .disabled(slot == nil || pick == nil || model.session != nil
                      || model.today?.start == nil || model.today?.end != nil)
            moveItems(model: model, slot: slot)
            if let slot, BreakAddition.isAdded(slot) {
                Button("Remove This Break") { model.removeAddedBreak(slot) }
                    .disabled(slot.start <= model.now)
            } else {
                Menu("Skip This Break") {
                    ForEach(SkipReason.offered) { reason in
                        Button(reason.label) {
                            if let slot { model.skipPlannedBreak(slot, reason: reason) }
                        }
                    }
                }
                .disabled(slot.map { !model.canSkipAhead($0) } ?? true)
            }
        }
        Divider()
        Button("Open in Plan") { model.openPlan() }
    }

    /// Add Break: a quarter hour in today's free time. What it is gets picked
    /// when it comes due.
    @ViewBuilder
    static func addBreakItems(model: AppModel) -> some View {
        let times = model.addBreakTimes
        ForEach(times, id: \.self) { time in
            Button(Fmt.time.string(from: time)) { model.addBreak(at: time) }
        }
        if times.isEmpty {
            Text("No free time left today")
        }
    }

    /// Move To a free time today, and Move Back. Also the keyboard and
    /// VoiceOver way to do what dragging does in the calendar.
    @ViewBuilder
    static func moveItems(model: AppModel, slot: PlanItem?) -> some View {
        let times = slot.map { model.moveTimes(for: $0) } ?? []
        Menu("Move To") {
            ForEach(times, id: \.self) { time in
                Button(Fmt.time.string(from: time)) {
                    if let slot { model.moveBreak(slot, to: time) }
                }
            }
        }
        .disabled(times.isEmpty)
        if let slot, model.breakMove(for: slot) != nil {
            Button("Move Back") { model.moveBreakBack(slot) }
                .disabled(!model.canMove(slot))
        }
    }

    /// A break that was skipped ahead: it can come back until its slot ends.
    @ViewBuilder
    static func skippedItems(model: AppModel, slot: PlanItem?) -> some View {
        let skip = slot.flatMap { model.breakSkip(for: $0) }
        Button("Restore Break") {
            if let slot { model.restorePlannedBreak(slot) }
        }
        .disabled(skip.map { $0.until <= model.now } ?? true)
        Divider()
        Button("Open in Plan") { model.openPlan() }
    }

    /// A meeting: where to take it, and a way to see it in Calendar.
    @ViewBuilder
    static func meetingItems(model: AppModel, eventID: String?, start: Date, end: Date) -> some View {
        Button("Open in Calendar") { model.openInCalendar(at: start) }
        if let eventID {
            Divider()
            standingChoices(model: model, eventID: eventID,
                            editable: model.canEditStanding(eventID: eventID, end: end))
            if let cameraOn = model.isCameraOn(eventID: eventID) {
                Divider()
                // 1:1s and small calls count as camera on. This is kept for
                // every meeting with this title.
                Toggle("Camera Off in This Meeting", isOn: Binding(
                    get: { model.isCameraOffChosen(eventID: eventID) },
                    set: { model.setCameraOff($0, eventID: eventID) }))
                Text(cameraOn ? "Counts as camera on: only \"any call\" activities"
                     : "Counts as camera off: \"camera off\" activities too")
            }
        }
    }

    /// Standing desk, walking pad or sitting for one meeting. Equipment that
    /// is switched off is not offered.
    @ViewBuilder
    static func standingChoices(model: AppModel, eventID: String, editable: Bool = true) -> some View {
        let override = model.state.standingOverrides[eventID]?.choice
        let ruled = model.standingRuleTarget(eventID: eventID)
        // What the row shows now. A rule that says "either" has no single
        // answer, so nothing is ticked until you pick.
        let current: StandingChoice? = override ?? {
            switch ruled {
            case .some(.desk): return .desk
            case .some(.pad): return .pad
            case .some(.either): return nil
            case .none: return .sitting
            }
        }()
        let options = StandingChoice.allCases.filter { choice in
            switch choice {
            case .desk: return model.settings.callOption(.standing) != nil || current == .desk
            case .pad: return model.settings.callOption(.walking) != nil || current == .pad
            case .sitting: return true
            }
        }
        ForEach(options) { choice in
            Toggle(choice.menuTitle, isOn: Binding(
                get: { current == choice },
                set: { _ in model.setStandingChoice(choice, eventID: eventID) }))
            .disabled(!editable)
        }
        if override != nil {
            Divider()
            Button("Let Dayline Choose (\(ruled?.title ?? "Sitting"))") {
                model.setStandingChoice(nil, eventID: eventID)
            }
            .disabled(!editable)
        }
        Divider()
        alwaysChoices(model: model, eventID: eventID)
    }

    /// The standing answer for every meeting with this title. Dayline learns
    /// it from what you do anyway; this makes it firm.
    @ViewBuilder
    static func alwaysChoices(model: AppModel, eventID: String) -> some View {
        let remembered = model.rememberedMeetingChoice(eventID: eventID)
        Menu("Always for This Meeting") {
            ForEach(StandingChoice.allCases) { choice in
                Toggle(choice.alwaysTitle, isOn: Binding(
                    get: { remembered == choice },
                    set: { _ in model.rememberMeetingChoice(choice, eventID: eventID) }))
            }
            if remembered != nil {
                Divider()
                Button("Learn From What I Do") { model.rememberMeetingChoice(nil, eventID: eventID) }
            }
        }
    }

    @ViewBuilder
    static func items(model: AppModel, for item: DayCalendarItem) -> some View {
        switch item.kind {
        case .breakPlanned:
            breakItems(model: model, slot: model.planSlot(id: item.slotID), isDue: false)
        case .breakSkipped:
            skippedItems(model: model, slot: model.planSlot(id: item.slotID))
        case .breakDue:
            if item.id == "session" {
                Button("Open Session") { model.requestWindow?(.session) }
            } else {
                breakItems(model: model, slot: model.planSlot(id: item.slotID), isDue: true)
            }
        case .meeting:
            meetingItems(model: model, eventID: item.eventID, start: item.start, end: item.end)
        case .lunch:
            Button("Start Lunch") { model.startLunchNow() }
                .disabled(model.session != nil || model.today?.start == nil || model.today?.end != nil)
            Divider()
            Button("Open in Plan") { model.openPlan() }
        case .breakDone:
            Button("Show in Activities") {
                model.activitiesDayKey = model.todayKey()
                model.mainSection = .activities
                model.requestWindow?(.main)
            }
        }
    }
}

extension StandingChoice {
    var alwaysTitle: String {
        switch self {
        case .desk: return "Always Stand"
        case .pad: return "Always Walk"
        case .sitting: return "Always Sit"
        }
    }

    /// The choice as a menu item, in Title Case.
    var menuTitle: String {
        switch self {
        case .desk: return "Take Standing"
        case .pad: return "Take on the Walking Pad"
        case .sitting: return "Take Seated"
        }
    }
}

// MARK: - How each kind of item looks

struct CalendarLook {
    var fill: Color
    var border: Color
    var text: Color
    var dashed = false
    var borderWidth: CGFloat = 1

    init(_ kind: DayCalendarItem.Kind) {
        switch kind {
        case .meeting:
            fill = DL.coolSoft; border = DL.cool.opacity(0.45); text = DL.ink
        case .lunch:
            fill = DL.warnSoft; border = DL.warnBorder; text = DL.warn
        case .breakDone:
            fill = DL.calmSoft; border = DL.calmBorder; text = DL.calmText
        case .breakDue:
            fill = DL.accentSoft; border = DL.accent; text = DL.accentText
            borderWidth = 1.5
        case .breakPlanned:
            fill = DL.panel; border = DL.accent; text = DL.accentText
            dashed = true
        case .breakSkipped:
            fill = DL.panel; border = DL.lineStrong; text = DL.muted
            dashed = true
        }
    }

    /// The square or dot that stands for the item in a list.
    @ViewBuilder
    func marker(_ kind: DayCalendarItem.Kind) -> some View {
        if kind == .breakPlanned || kind == .breakDue {
            Circle()
                .strokeBorder(border, lineWidth: 2)
                .background(Circle().fill(kind == .breakDue ? border : DL.panel))
                .frame(width: 10, height: 10)
        } else if kind == .breakSkipped {
            Circle().strokeBorder(border, lineWidth: 2).frame(width: 10, height: 10)
        } else if kind == .breakDone {
            Circle().fill(DL.calm).frame(width: 10, height: 10)
        } else {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(fill)
                .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .strokeBorder(border, lineWidth: 1))
                .frame(width: 10, height: 10)
        }
    }
}

// MARK: - The calendar

/// The planned break being dragged in the calendar, if any. While it moves,
/// the times it may land on are highlighted and it snaps to five minutes.
@MainActor
final class CalendarDragUI: ObservableObject {
    @Published private(set) var itemID: String?
    @Published private(set) var slotID: String?
    /// How far the pointer has travelled, in points.
    @Published var translation: CGFloat = 0
    /// Where it would land now; nil where a drop is not allowed.
    @Published var landing: Date?
    @Published private(set) var cancelled = false
    /// The block under the pointer, so a hover ring does not stick when the
    /// pointer moves straight from one block to the next.
    @Published private(set) var hoveredID: String?
    private(set) var ranges: [TimeRange] = []
    /// The monitor token is cleared from `deinit`, which is not on the main
    /// actor. The drag methods that install it are.
    nonisolated(unsafe) private var keyMonitor: Any?
    private var hoveredMovable = false

    var isActive: Bool { itemID != nil && !cancelled }

    /// The monitor token is an opaque `Any`. It is only ever handed back to
    /// `NSEvent` on the main thread, so it can cross to it from `deinit`.
    private struct MonitorToken: @unchecked Sendable { let value: Any }

    deinit {
        guard let monitor = keyMonitor else { return }
        keyMonitor = nil
        let token = MonitorToken(value: monitor)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                NSEvent.removeMonitor(token.value)
            }
        }
    }

    func begin(itemID: String, slotID: String, ranges: [TimeRange]) {
        removeKeyMonitor()
        self.itemID = itemID
        self.slotID = slotID
        self.ranges = ranges
        translation = 0
        landing = nil
        cancelled = false
        // Esc while dragging cancels: the break stays where it was.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            MainActor.assumeIsolated { self?.cancel() }
            return nil
        }
    }

    func cancel() {
        cancelled = true
        translation = 0
        landing = nil
        removeKeyMonitor()
        NSCursor.arrow.set()
    }

    func end() {
        removeKeyMonitor()
        itemID = nil
        slotID = nil
        ranges = []
        translation = 0
        landing = nil
        cancelled = false
        hoveredID = nil
        hoveredMovable = false
        NSCursor.arrow.set()
    }

    /// Hover for a movable block. A hover-out for a block the pointer has
    /// already left does not clear the block it has entered.
    func setHover(id: String, inside: Bool, movable: Bool) {
        if inside {
            hoveredID = id
            hoveredMovable = movable
        } else if hoveredID == id {
            hoveredID = nil
            hoveredMovable = false
        }
        guard !isActive else { return }
        let hand = hoveredID != nil && hoveredMovable
        (hand ? NSCursor.openHand : NSCursor.arrow).set()
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}

/// A vertical day calendar: hour lines, blocks for meetings, lunch and
/// breaks, and a line for now. Every position comes from `DayCalendarLayout`.
struct DayCalendarView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var drag = CalendarDragUI()
    var layout: DayCalendarLayout

    /// Room for the hour labels on the left.
    private let gutter: CGFloat = 52
    /// Room kept on the right of a crowded hour for its "+n more" chip.
    private let moreWidth: CGFloat = 68
    /// Half a caption line, so the first and last hour labels are not cut.
    private let inset: CGFloat = 8
    private var blockRadius: CGFloat { Radius.inner(outer: Radius.card, padding: Space.xs) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if let note = layout.note {
                Text(note)
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !layout.allDay.isEmpty {
                allDayStrip
            }
            GeometryReader { proxy in
                let width = max(0, proxy.size.width - gutter)
                ZStack(alignment: .topLeading) {
                    ForEach(layout.hours) { mark in
                        hourLine(mark, width: proxy.size.width)
                    }
                    if drag.isActive {
                        landingBands(width: width)
                    }
                    ForEach(layout.placed) { placed in
                        block(placed, width: width)
                            .zIndex(placed.id == drag.itemID ? 1 : 0)
                    }
                    ForEach(layout.overflow) { more in
                        moreChip(more, width: width)
                    }
                    if let nowY = layout.nowY {
                        nowLine(y: CGFloat(nowY), width: proxy.size.width)
                    }
                }
            }
            .frame(height: CGFloat(layout.height) + inset * 2)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Today's calendar")
        .onDisappear { drag.end() }
    }

    private var allDayStrip: some View {
        HStack(spacing: Space.xxs) {
            Text("All day")
                .font(.dlCaption)
                .foregroundStyle(DL.faint)
            ForEach(layout.allDay) { item in
                Text(item.title)
                    .font(.dlCaption)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, Space.xs)
                    .frame(height: 20)
                    .background(RoundedRectangle(cornerRadius: blockRadius, style: .continuous)
                        .fill(DL.coolSoft))
                    .help(item.title)
                    .contextMenu { PlanMenus.items(model: model, for: item) }
            }
            Spacer(minLength: 0)
        }
    }

    private func hourLine(_ mark: DayCalendarLayout.HourMark, width: CGFloat) -> some View {
        HStack(alignment: .center, spacing: Space.xs) {
            Text(Fmt.time.string(from: mark.date))
                .font(.dlCaption.monospacedDigit())
                .foregroundStyle(DL.faint)
                .frame(width: gutter - Space.xs, alignment: .trailing)
            Rectangle().fill(DL.line).frame(height: 1)
        }
        .frame(width: width, height: inset * 2)
        .offset(y: CGFloat(mark.y))
        .accessibilityHidden(true)
    }

    private func block(_ placed: DayCalendarLayout.Placed, width: CGFloat) -> some View {
        let available = max(0, width - (placed.sharesRowWithOverflow ? moreWidth : 0))
        let laneWidth = available / CGFloat(max(1, placed.laneCount))
        let look = CalendarLook(placed.item.kind)
        let shape = RoundedRectangle(cornerRadius: blockRadius, style: .continuous)
        let stroke = StrokeStyle(lineWidth: look.borderWidth, dash: look.dashed ? [4, 3] : [])
        let dragging = drag.isActive && drag.itemID == placed.id
        let refused = dragging && drag.landing == nil && abs(drag.translation) > 0
        let movable = isMovable(placed)
        let hovered = drag.hoveredID == placed.id && !dragging
        return blockLabel(placed, look: look)
            .padding(.horizontal, Space.xs)
            .frame(width: max(0, laneWidth - 2), height: max(0, CGFloat(placed.height) - 2),
                   alignment: placed.isCompact ? .leading : .topLeading)
            .background(shape.fill(look.fill))
            .overlay(shape.strokeBorder(refused ? DL.crit : look.border, style: stroke))
            .overlay(alignment: .leading) {
                if hovered && movable {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(look.text.opacity(0.7))
                        .padding(.leading, Space.xxs)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .trailing) {
                if dragging, let landing = drag.landing {
                    Text(Fmt.time.string(from: landing))
                        .font(.dlCaption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(DL.accentInk)
                        .padding(.horizontal, Space.xxs)
                        .background(Capsule().fill(DL.accentAction))
                        .padding(.trailing, Space.xxs)
                }
            }
            .clipShape(shape)
            .contentShape(Rectangle())
            .opacity(placed.isPast ? 0.55 : (refused ? 0.7 : 1))
            .overlay(RoundedRectangle(cornerRadius: blockRadius, style: .continuous)
                .fill(Color.textPrimary.opacity(hovered ? 0.06 : 0))
                .allowsHitTesting(false))
            .shadow(color: .black.opacity(dragging ? 0.18 : 0), radius: 6, y: 2)
            // A long title is cut on one line; the tooltip has all of it.
            .help(placed.item.tooltip)
            .contextMenu { PlanMenus.items(model: model, for: placed.item) }
            .onHover { inside in
                drag.setHover(id: placed.id, inside: inside, movable: movable)
            }
            .gesture(moveGesture(placed), including: movable ? .all : .subviews)
            .offset(x: gutter + laneWidth * CGFloat(placed.lane),
                    y: CGFloat(placed.y) + inset + 1 + (dragging ? dragOffset(placed) : 0))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(placed.item.title), \(placed.item.detail)")
    }

    // MARK: Dragging a planned break

    /// Only a planned (dashed) break moves, and only while it may.
    private func isMovable(_ placed: DayCalendarLayout.Placed) -> Bool {
        guard placed.item.kind == .breakPlanned, let slot = model.planSlot(id: placed.item.slotID) else { return false }
        return model.canMove(slot)
    }

    /// Where the dragged block is drawn: on the snapped time when there is
    /// one, under the pointer when a drop there is not allowed.
    private func dragOffset(_ placed: DayCalendarLayout.Placed) -> CGFloat {
        if let landing = drag.landing {
            return CGFloat(layout.y(for: landing) - layout.y(for: placed.item.start))
        }
        return drag.translation
    }

    /// Starts after 4 pt of travel, so a click or a right-click is never a
    /// drag. Dropping does what Move To does; anywhere else puts it back.
    private func moveGesture(_ placed: DayCalendarLayout.Placed) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .local)
            .onChanged { value in
                if drag.itemID != placed.id {
                    guard let slotID = placed.item.slotID, let slot = model.planSlot(id: slotID),
                          model.canMove(slot) else { return }
                    drag.begin(itemID: placed.id, slotID: slotID, ranges: model.moveRanges(for: slot))
                }
                guard !drag.cancelled else { return }
                drag.translation = value.translation.height
                let candidate = layout.date(atY: layout.y(for: placed.item.start) + Double(value.translation.height))
                drag.landing = BreakMove.snapped(candidate, ranges: drag.ranges)
                (drag.landing == nil ? NSCursor.operationNotAllowed : NSCursor.closedHand).set()
            }
            .onEnded { _ in
                defer { drag.end() }
                guard !drag.cancelled, let landing = drag.landing, landing != placed.item.start,
                      let slot = model.planSlot(id: drag.slotID) else { return }
                model.moveBreak(slot, to: landing)
            }
    }

    /// The times the dragged break may land on.
    private func landingBands(width: CGFloat) -> some View {
        ForEach(Array(layout.bands(for: drag.ranges, minimumHeight: 4).enumerated()), id: \.offset) { _, band in
            RoundedRectangle(cornerRadius: blockRadius, style: .continuous)
                .fill(DL.accentSoft)
                .overlay(RoundedRectangle(cornerRadius: blockRadius, style: .continuous)
                    .strokeBorder(DL.accentBorder, lineWidth: 1))
                .frame(width: max(0, width - 2), height: CGFloat(band.height))
                .offset(x: gutter, y: CGFloat(band.y) + inset + 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func blockLabel(_ placed: DayCalendarLayout.Placed, look: CalendarLook) -> some View {
        if placed.isCompact {
            HStack(spacing: Space.xs) {
                if placed.item.isMoved { movedGlyph }
                Text(placed.item.title)
                    .font(.dlCaption.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                Text(placed.item.detail)
                    .font(.dlCaption.monospacedDigit())
                    .lineLimit(1)
                    .layoutPriority(-1)
            }
            .foregroundStyle(look.text)
        } else {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: Space.xxs) {
                    if placed.item.isMoved { movedGlyph }
                    Text(placed.item.title)
                        .font(.dlCaption.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Text(placed.item.detail)
                    .font(.dlCaption.monospacedDigit())
                    .lineLimit(1)
            }
            .foregroundStyle(look.text)
            .padding(.top, Space.xxs)
        }
    }

    /// The small mark on a break the user moved.
    private var movedGlyph: some View {
        Image(systemName: "arrow.up.arrow.down")
            .font(.system(size: 8, weight: .bold))
            .accessibilityHidden(true)
    }

    private func moreChip(_ more: DayCalendarLayout.Overflow, width: CGFloat) -> some View {
        Text(more.label)
            .font(.dlCaption.weight(.semibold))
            .foregroundStyle(DL.muted)
            .lineLimit(1)
            .frame(width: moreWidth - 4, height: max(0, CGFloat(more.height) - 2))
            .background(RoundedRectangle(cornerRadius: blockRadius, style: .continuous).fill(DL.sidebar))
            .help(more.tooltip)
            .offset(x: gutter + width - moreWidth + 4, y: CGFloat(more.y) + inset + 1)
            .accessibilityLabel("\(more.items.count) more: \(more.items.map(\.title).joined(separator: ", "))")
    }

    private func nowLine(y: CGFloat, width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Circle().fill(DL.crit).frame(width: 7, height: 7)
            Rectangle().fill(DL.crit).frame(height: 1.5)
        }
        .frame(width: max(0, width - gutter + 4), height: 8)
        .offset(x: gutter - 4, y: y + inset - 4)
        .allowsHitTesting(false)
        .accessibilityLabel("Now, \(Fmt.time.string(from: model.now))")
    }
}

// MARK: - Goals as bars

/// Goals as labelled bars, with the number written beside each one.
struct GoalBarsView: View {
    var bars: [GoalBar]
    var barHeight: CGFloat = 6

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: Space.sm, verticalSpacing: Space.xs) {
            ForEach(bars) { bar in
                GridRow {
                    Text(bar.label)
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                    Meter(progress: bar.progress, tint: bar.isMet ? DL.calm : DL.accent,
                          height: barHeight)
                    Text(bar.value)
                        .font(.dlCaption.monospacedDigit())
                        .foregroundStyle(bar.isMet ? DL.calmText : DL.ink)
                        .gridColumnAlignment(.trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(bar.label)
                .accessibilityValue(bar.value + (bar.isMet ? ", met" : ""))
            }
        }
    }
}
