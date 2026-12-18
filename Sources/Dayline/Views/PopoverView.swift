import AppKit
import DaylineCore
import SwiftUI

/// The menu bar popover. Top to bottom: how far into the day you are, the one
/// thing to do now, three quick actions, the next three things on the plan,
/// today's goals, anything waiting on a decision, and the footer.
///
/// Everything else lives in the window and the menu bar. Journal, Summaries
/// and the plan are each reachable once from here.
@MainActor
final class PopoverUI: ObservableObject {
    @Published var hoveredNextUpID: String?
}

struct PopoverView: View {
    @EnvironmentObject private var model: AppModel
    /// The general clock, on the ten-second cadence. The session countdown
    /// has its own clock and does not redraw this popover every second.
    @ObservedObject private var clock = AppModel.shared.clock
    @StateObject private var ui = PopoverUI()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.sm) {
                    header
                    StatusCardView()
                    moveNotice
                    quickRow
                    nextUp
                    goals
                    inboxRow
                }
                .padding(Space.md)
            }
            if model.toast != nil { toastBar }
            Divider().overlay(DL.line)
            footer
        }
        .frame(width: 392, height: 640)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: model.toast)
        // Only the toast animates. The status card swaps at once: it changes
        // many times a day and a fade there is a wait, not feedback.
        .background(DL.window)
        .onAppear { model.evaluate(forceTick: true) }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: Space.xs) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title)
                    .font(.dlTitle)
                    .foregroundStyle(DL.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(subtitle)
                    .font(.dlBody)
                    .foregroundStyle(DL.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button {
                model.requestWindow?(.main)
            } label: {
                Image(systemName: "macwindow")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableIconStyle())
            .foregroundStyle(DL.muted)
            .help("Open the Dayline window")
            .accessibilityLabel("Open the Dayline window")
        }
    }

    /// "3 h 12 min in" while the day runs; what the day is otherwise.
    private var title: String {
        if model.today?.isOff == true { return "Day Off" }
        if model.today?.end != nil { return "Day Closed" }
        if let start = model.today?.start {
            return DayPaceLine.elapsed(minutes: Int(model.now.timeIntervalSince(start) / 60))
        }
        return "Not Started"
    }

    /// The date, then the pace: "Tuesday, 8 December. On pace for 5 of 6 breaks."
    private var subtitle: String {
        let date = "\(Fmt.weekdayLong.string(from: model.now)), \(Fmt.dayMonth.string(from: model.now))."
        let rest: String?
        if model.today?.isOff == true {
            rest = "Streaks paused, not broken."
        } else if model.today?.end != nil {
            rest = "\(Fmt.count(model.todayMetrics.breaksTaken, "break")), \(Fmt.compactDuration(model.todayMetrics.movedMinutes)) moving."
        } else if model.today?.start == nil {
            rest = "Start the day when you sit down."
        } else {
            rest = DayPaceLine.text(model.breakPace)
        }
        return [date, rest].compactMap { $0 }.joined(separator: " ")
    }

    // MARK: A moved break that went back

    /// One line when a meeting or lunch took the time a break was moved to.
    @ViewBuilder
    private var moveNotice: some View {
        if let notice = model.breakMoveNotice, notice.dayKey == model.todayKey() {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
                    .accessibilityHidden(true)
                Text(notice.text)
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Dismiss") { model.dismissBreakMoveNotice() }
                    .buttonStyle(LinkButtonStyle())
                    .font(.dlCaption)
            }
        }
    }

    // MARK: Quick row

    /// Start an activity, check in, write an entry. Nothing here depends on
    /// the state of the day except Start Activity, which is disabled, not
    /// hidden, when nothing can be started.
    private var quickRow: some View {
        let canStart = model.today?.start != nil && model.today?.end == nil
            && model.session == nil && model.pendingConfirmation == nil
        return HStack(spacing: Space.xs) {
            StartActivityMenu()
                .disabled(!canStart)
                .opacity(canStart ? 1 : 0.4)
            Button("Check In…") { model.openCheckIn() }
                .buttonStyle(SecondaryButtonStyle())
            Button("New Entry…") { model.openJournal() }
                .buttonStyle(SecondaryButtonStyle())
            Spacer(minLength: 0)
        }
    }

    // MARK: Next Up

    /// The next three things on today's plan, as calendar rows.
    private var nextUp: some View {
        let rows = DayCalendar.nextUp(model.dayCalendarItems, now: model.now, limit: 3)
        return VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                SectionHeader(text: "Next Up")
                Spacer()
                Button("Open Plan") { model.openPlan() }
                    .buttonStyle(LinkButtonStyle())
            }
            if rows.isEmpty {
                Text(nextUpEmptyText)
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 0) {
                    ForEach(rows) { item in
                        nextUpRow(item)
                        if item.id != rows.last?.id {
                            Rectangle().fill(DL.line).frame(height: 1)
                        }
                    }
                }
                .padding(.horizontal, Space.sm)
                .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(DL.line, lineWidth: 1))
            }
        }
    }

    private var nextUpEmptyText: String {
        if model.today?.isOff == true { return "Off today. Nothing is planned." }
        if model.todayPlan == nil { return "No work hours today, so there is no plan." }
        if model.today?.end != nil { return "The day is closed." }
        return "Nothing left on the plan today."
    }

    private func nextUpRow(_ item: DayCalendarItem) -> some View {
        let look = CalendarLook(item.kind)
        let hovered = ui.hoveredNextUpID == item.id
        return HStack(spacing: Space.xs) {
            Text(Fmt.time.string(from: item.start))
                .font(.dlCaption.monospacedDigit())
                .foregroundStyle(DL.muted)
            look.marker(item.kind)
            Text(item.title)
                .font(.dlBody)
                .foregroundStyle(DL.ink)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: Space.xs)
            if hovered {
                nextUpActions(item)
            }
            Text(item.kind == .meeting ? "Meeting" : "\(item.minutes) min")
                .font(.dlCaption.monospacedDigit())
                .foregroundStyle(DL.muted)
                .fixedSize()
        }
        .padding(.horizontal, Space.xxs)
        .frame(height: 32)
        .background(hovered ? DL.sidebar : Color.clear)
        .contentShape(Rectangle())
        .help(item.title)
        .onHover { inside in
            if inside {
                ui.hoveredNextUpID = item.id
            } else if ui.hoveredNextUpID == item.id {
                ui.hoveredNextUpID = nil
            }
        }
        .contextMenu { PlanMenus.items(model: model, for: item) }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func nextUpActions(_ item: DayCalendarItem) -> some View {
        if item.kind == .breakPlanned || item.kind == .breakDue {
            Button {
                if item.kind == .breakDue {
                    model.startBreakNow()
                } else if let slot = model.planSlot(id: item.slotID) {
                    model.startSlotNow(slot)
                }
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 9, weight: .bold))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableIconStyle())
            .foregroundStyle(DL.accentText)
            .help("Start Now")
            .accessibilityLabel("Start Now")
            .disabled(item.kind == .breakDue && item.id == "session")
        }
        if item.kind == .breakPlanned || item.kind == .breakDue || item.kind == .meeting || item.kind == .lunch {
            Menu {
                PlanMenus.items(model: model, for: item)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .frame(width: 22, height: 22)
            .help("More actions")
            .accessibilityLabel("More actions")
        }
    }

    // MARK: Goals

    private var goals: some View {
        let bars = GoalBar.today(metrics: model.todayMetrics,
                                 targets: model.today?.targets ?? model.settings.targets)
        return VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                SectionHeader(text: "Goals")
                Spacer()
                Button("Summaries") { model.openSummaries(tab: .day) }
                    .buttonStyle(LinkButtonStyle())
            }
            GoalBarsView(bars: bars, barHeight: 4)
        }
    }

    // MARK: Inbox row

    /// Everything waiting on a decision, in one row. The Review… menu holds
    /// each item's own actions.
    @ViewBuilder
    private var inboxRow: some View {
        let confirmations = model.pendingConfirmation == nil ? model.unresolvedConfirmations : []
        // Once the call is running, walking and standing are two cards of
        // the in-call menu on the status card, so the suggestion steps back.
        let suggestion = model.callMenu?.cards.isEmpty == false ? nil : model.standingSuggestionForDisplay
        let others = inboxTitles(suggestion: suggestion)
        if let title = InboxLine.title(confirmations: confirmations.count, others: others) {
            HStack(spacing: Space.xs) {
                Image(systemName: "tray")
                    .font(.system(size: 12))
                    .foregroundStyle(DL.warn)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.dlBody.weight(.semibold))
                        .foregroundStyle(DL.ink)
                        .lineLimit(1)
                    let detail = inboxDetail(confirmations: confirmations, others: others, title: title)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.dlCaption)
                            .foregroundStyle(DL.warnSecondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                Spacer(minLength: Space.xs)
                Menu("Review…") {
                    inboxMenu(confirmations: confirmations, suggestion: suggestion)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("Review what is waiting")
            }
            .padding(Space.sm)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.warnSoft))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(DL.warnBorder, lineWidth: 1))
        }
    }

    private func inboxTitles(suggestion: StandingSuggestion?) -> [String] {
        var titles: [String] = []
        if model.windDownPrompt { titles.append("Close the day?") }
        if model.lunchReminder {
            titles.append("Lunch window opens at \(model.settings.lunchWindowStart.display)")
        }
        if model.pendingWrapUpDay != nil { titles.append("Wrap up yesterday?") }
        if let suggestion { titles.append("Stand for \(suggestion.event.title)?") }
        return titles
    }

    private func inboxDetail(confirmations: [BreakEvent], others: [String], title: String) -> String {
        var parts = confirmations.suffix(3).map { event in
            "\(event.kind.shortTitle) \(event.endedAt.map { Fmt.time.string(from: $0) } ?? "")"
                .trimmingCharacters(in: .whitespaces)
        }
        parts.append(contentsOf: others.filter { $0 != title })
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func inboxMenu(confirmations: [BreakEvent], suggestion: StandingSuggestion?) -> some View {
        if !confirmations.isEmpty {
            Section("Waiting to Be Counted") {
                ForEach(confirmations.suffix(5)) { event in
                    Menu("\(event.kind.shortTitle), \(event.minutes) min\(event.endedAt.map { ", " + Fmt.time.string(from: $0) } ?? "")") {
                        Button("Count It") { model.confirmUnresolved(eventID: event.id, done: true) }
                        Button("Don't Count") { model.confirmUnresolved(eventID: event.id, done: false) }
                    }
                }
            }
        }
        if model.windDownPrompt {
            Section("End of the Day") {
                Button("End Day…") { model.endDayFromPrompt() }
                Button("Keep Working \(model.settings.extendWorkMinutes) Minutes") { model.extendDaysWork() }
                Button("Reflect Now") { model.openReflection() }
            }
        }
        if model.lunchReminder {
            Section("Lunch") {
                Button("Start Lunch") { model.startLunchNow() }
                Button("Later") { model.lunchReminder = false }
            }
        }
        if let dayKey = model.pendingWrapUpDay {
            Section("Yesterday") {
                Button("Wrap Up \(Fmt.weekdayLong.string(from: DayKey.date(from: dayKey) ?? model.now))") {
                    model.openReflection(dayKey: dayKey)
                }
                Button("Not Now") { model.pendingWrapUpDay = nil }
            }
        }
        if let suggestion {
            Section(suggestion.event.title) {
                Button("Take It at the Desk") { model.takeStandingCall(as: .desk) }
                Button("Take It on the Walking Pad") { model.takeStandingCall(as: .pad) }
                Button("Not This One") { model.dismissStandingCall() }
            }
        }
    }

    // MARK: Toast

    /// A transient message with its own row. In the footer it competed with
    /// the navigation links for width and lost, so longer messages were cut
    /// to a few characters whenever an undo was offered.
    private var toastBar: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            Image(systemName: model.undo != nil ? "arrow.uturn.backward.circle" : "info.circle")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DL.accentText)
            Text(model.toast ?? "")
                .font(.dlCaption)
                .foregroundStyle(DL.ink)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if model.undo != nil {
                Button("Undo") { model.undoLast() }
                    .buttonStyle(LinkButtonStyle())
            } else {
                Button {
                    model.dismissToast()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(width: 28, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableIconStyle())
                .foregroundStyle(DL.faint)
                .help("Dismiss")
                .accessibilityLabel("Dismiss message")
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DL.accentSoft)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: Footer

    /// Focus and the day-off switch are settings, not state, so they sit in
    /// the footer instead of competing with the status card.
    private var footer: some View {
        HStack(spacing: Space.sm) {
            Menu {
                ForEach(model.focusOptions) { option in
                    Toggle(option.title, isOn: Binding(
                        get: { model.focusSelection == option.minutes },
                        set: { _ in
                            if option.minutes == 0 { model.clearFocus() }
                            else { model.setFocus(minutes: option.minutes) }
                        }))
                }
            } label: {
                Text("Focus: \(focusValue)")
                    .font(.dlBody)
                    .foregroundStyle(DL.ink)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Focus hides break prompts for a set time")
            .accessibilityLabel("Focus, \(focusValue)")

            Button(model.today?.isOff == true ? "Back On Today" : "Take Today Off") {
                model.toggleOffToday()
            }
            .buttonStyle(LinkButtonStyle())
            .fixedSize()

            Spacer(minLength: 0)

            Button {
                model.openSettings(tab: model.settingsTab)
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableIconStyle())
            .foregroundStyle(DL.muted)
            .help("Settings")
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.xs)
        .background(DL.titlebar)
    }

    private var focusValue: String {
        let selection = model.focusSelection
        guard selection != 0 else { return "Off" }
        return model.focusOptions.first { $0.minutes == selection }?.title ?? "On"
    }
}
