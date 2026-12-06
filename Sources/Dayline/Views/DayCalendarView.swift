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
    var dayCalendarItems: [DayCalendarItem] {
        let decision = self.decision
        var due: (at: Date, title: String, minutes: Int)?
        if decision.isDue, session == nil, let exercise = decision.exercise {
            due = (at: decision.dueAt ?? now, title: exercise.name,
                   minutes: exercise.minutes(for: decision.gapMinutes ?? 60))
        }
        var items = DayCalendar.items(plan: todayPlan, events: state.breaks(on: todayKey()),
                                      forecast: breakForecast, skips: activeBreakSkips,
                                      due: due,
                                      dayEnded: today?.end != nil || today?.isOff == true,
                                      now: now, time: { Fmt.time.string(from: $0) })
        if let session {
            items.append(DayCalendarItem(id: "session", kind: .breakDue, start: session.startedAt,
                                         end: session.endTime(at: now), title: session.exercise.name,
                                         detail: session.isPaused ? "Paused" : "In progress"))
        }
        return items
    }

    /// The calendar for today, over work hours and anything outside them.
    var dayCalendarLayout: DayCalendarLayout? {
        guard let plan = todayPlan else { return nil }
        return DayCalendarLayout.make(items: dayCalendarItems, workStart: plan.workStart,
                                      workEnd: plan.workEnd, now: now)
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
            let minutes = exercise.minutes(for: decision.gapMinutes ?? 60)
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

    /// A planned break, or the one that is due.
    @ViewBuilder
    static func breakItems(model: AppModel, slot: PlanItem?, isDue: Bool) -> some View {
        let pinned = slot.flatMap { slot in
            model.state.breakPins(on: model.todayKey()).first { $0.start == slot.start }
        }
        let pick = slot.flatMap { model.breakForecast[$0.id] }
        let options = slot.map {
            BreakForecast.options(for: $0, settings: model.settings, now: model.now)
        } ?? []
        Menu("Change Exercise") {
            if let slot {
                ForEach(options) { exercise in
                    Toggle("\(exercise.name) · \(exercise.minutes(for: BreakForecast.room(in: slot, now: model.now))) min",
                           isOn: Binding(
                            get: { pinned?.exerciseID == exercise.id },
                            set: { _ in model.setBreakPin(exerciseID: exercise.id, slot: slot) }))
                }
                if pinned != nil {
                    Divider()
                    Button("Let Dayline Choose") { model.setBreakPin(exerciseID: nil, slot: slot) }
                }
            }
        }
        .disabled(slot == nil || options.isEmpty)
        if let slot, pinned != nil {
            Button("Unpin This Break") { model.setBreakPin(exerciseID: nil, slot: slot) }
        } else {
            Button("Pin This Break") {
                if let slot, let pick { model.setBreakPin(exerciseID: pick.exercise.id, slot: slot) }
            }
            .disabled(slot == nil || pick == nil)
        }
        // The due break is skipped as before, and the next prompt moves on
        // from now. A break still ahead is dropped where it stands, and the
        // reason is asked in the same gesture.
        if isDue {
            Button("Skip This Break") { model.skipBreak(reason: .busy) }
                .disabled(!model.decision.isDue)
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
        Divider()
        Button("Open in Plan") { model.openPlan() }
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
            case .desk: return model.settings.isEquipmentEnabled(.standingDesk) || current == .desk
            case .pad: return model.settings.isEquipmentEnabled(.walkingPad) || current == .pad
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
            Button("Use My Rules (\(ruled?.title ?? "Sitting"))") {
                model.setStandingChoice(nil, eventID: eventID)
            }
            .disabled(!editable)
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

/// A vertical day calendar: hour lines, blocks for meetings, lunch and
/// breaks, and a line for now. Every position comes from `DayCalendarLayout`.
struct DayCalendarView: View {
    @EnvironmentObject private var model: AppModel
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
                    ForEach(layout.placed) { placed in
                        block(placed, width: width)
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
        return blockLabel(placed, look: look)
            .padding(.horizontal, Space.xs)
            .frame(width: max(0, laneWidth - 2), height: max(0, CGFloat(placed.height) - 2),
                   alignment: placed.isCompact ? .leading : .topLeading)
            .background(shape.fill(look.fill))
            .overlay(shape.strokeBorder(look.border, style: stroke))
            .clipShape(shape)
            .contentShape(Rectangle())
            .opacity(placed.isPast ? 0.55 : 1)
            // A long title is cut on one line; the tooltip has all of it.
            .help(placed.item.tooltip)
            .contextMenu { PlanMenus.items(model: model, for: placed.item) }
            .offset(x: gutter + laneWidth * CGFloat(placed.lane), y: CGFloat(placed.y) + inset + 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(placed.item.title), \(placed.item.detail)")
    }

    @ViewBuilder
    private func blockLabel(_ placed: DayCalendarLayout.Placed, look: CalendarLook) -> some View {
        if placed.isCompact {
            HStack(spacing: Space.xs) {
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
                Text(placed.item.title)
                    .font(.dlCaption.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(placed.item.detail)
                    .font(.dlCaption.monospacedDigit())
                    .lineLimit(1)
            }
            .foregroundStyle(look.text)
            .padding(.top, Space.xxs)
        }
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
