import AppKit
import DaylineCore
import SwiftUI

/// The desktop window: a sidebar over everything Dayline knows, so the menu bar
/// is a shortcut rather than the only way in.
struct MainWindowView: View {
    @EnvironmentObject private var model: AppModel
    /// The clock publishes separately so this screen redraws every second
    /// only when it shows live time, not on the model's 10-second tick.
    @ObservedObject private var clock = AppModel.shared.clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            if model.sidebarVisible {
                sidebar
                    .frame(width: 210)
            }
            Group {
                switch model.mainSection {
                case .overview: OverviewView()
                case .plan: PlanView()
                case .activities: ActivitiesView()
                case .journal: JournalView()
                case .summaries: SummariesView()
                case .meetings: MeetingsView()
                }
            }
            // Switching section is done tens of times a day, so the page
            // swaps at once: no fade to wait through.
            .id(model.mainSection)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DL.window)
        }
        .sheet(item: $model.activityDraft) { draft in
            ActivityStartSheet(draft: draft)
                .environmentObject(model)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text("Dayline")
                .font(.dlCaption.weight(.semibold))
                .foregroundStyle(DL.muted)
                .padding(.horizontal, Space.sm)
                .padding(.top, Space.md)
                .padding(.bottom, Space.xs)
            ForEach(MainSection.allCases) { section in
                row(title: section.rawValue, symbol: section.symbol,
                    active: model.mainSection == section) {
                    model.mainSection = section
                }
            }
            Spacer()
            row(title: "Settings", symbol: "gearshape", active: false) {
                model.openSettings(tab: model.settingsTab)
            }
            .padding(.bottom, Space.sm)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(DL.sidebar)
        .overlay(alignment: .trailing) {
            Rectangle().fill(DL.line).frame(width: 1)
        }
    }

    private func row(title: String, symbol: String, active: Bool,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.xs) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(active ? DL.accentText : DL.muted)
                    .frame(width: 16)
                Text(title)
                    .font(.dlBody.weight(active ? .semibold : .regular))
                    .foregroundStyle(DL.ink)
                Spacer()
            }
            .padding(.horizontal, Space.sm)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .fill(active ? DL.accentSoft : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .strokeBorder(active ? DL.accentBorder : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Space.sm)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: active)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

// MARK: - Overview

/// Where today stands: the next break, the five goals, streaks and the week.
struct OverviewView: View {
    @EnvironmentObject private var model: AppModel

    private var todayKey: String { model.todayKey() }
    private var metrics: DayMetrics { model.todayMetrics }
    private var targets: DayTargets { model.today?.targets ?? model.settings.targets }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.md) {
                PageHeader(title: headline, subtitle: overviewSubtitle)
                feasibilityLine
                // The day on the left, as every other calendar shows it; what
                // to do about it on the right.
                HStack(alignment: .top, spacing: Space.md) {
                    calendarCard
                        .frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: Space.md) {
                        StatusCardView()
                        actions
                        goalsCard
                        streaksCard
                    }
                    .frame(width: 360)
                }
                activityTargetsCard
                HStack(alignment: .top, spacing: Space.md) {
                    activitiesCard
                    weekCard
                }
            }
            .padding(.horizontal, Space.xl)
            .padding(.vertical, Space.lg)
            .frame(maxWidth: 1040, alignment: .leading)
        }
        .background(DL.window)
    }

    /// The date, then where the day stands: "Tuesday, 8 December. On pace for
    /// 5 of 6 breaks."
    private var overviewSubtitle: String {
        let date = "\(Fmt.weekdayLong.string(from: model.now)), \(Fmt.dayMonth.string(from: model.now))."
        guard model.decision.phase == .active || model.decision.phase == .inBreak,
              let pace = DayPaceLine.text(model.breakPace) else { return date }
        return "\(date) \(pace)"
    }

    private var headline: String {
        switch model.decision.phase {
        case .dayOff: return "Day Off"
        case .notStarted, .beforeHours: return "Not Started Yet"
        case .ended, .afterHours: return "Day Closed"
        case .inBreak, .active:
            guard let start = model.today?.start else { return model.nextBreakLabel }
            return DayPaceLine.elapsed(minutes: Int(model.now.timeIntervalSince(start) / 60))
        }
    }

    private var calendarCard: some View {
        DlCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack {
                    SectionHeader(text: "Today")
                    Spacer()
                    Button("Open Plan") { model.openPlan() }
                        .buttonStyle(LinkButtonStyle())
                }
                if let layout = model.dayCalendarLayout {
                    DayCalendarView(layout: layout)
                } else {
                    EmptyStateView(symbol: "calendar.badge.clock", title: "No Work Hours Today",
                                   message: "The schedule is off for this weekday, so there is nothing to plan.")
                }
            }
        }
    }

    /// What the status card does not cover: starting any activity, closing
    /// the day, and the two things you can do at any moment.
    private var actions: some View {
        let running = model.today?.start != nil && model.today?.end == nil
        let canStart = running && model.session == nil && model.pendingConfirmation == nil
        return VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                StartActivityMenu()
                    .accessibilityIdentifier("overview.startActivity")
                    .disabled(!canStart)
                    .opacity(canStart ? 1 : 0.4)
                Button("End Day…") { model.endDay() }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(!running)
            }
            HStack(spacing: Space.xs) {
                Button("Check In…") { model.openCheckIn() }
                    .buttonStyle(SecondaryButtonStyle())
                Button("New Journal Entry…") { model.openJournal() }
                    .buttonStyle(SecondaryButtonStyle())
            }
            if let pending = model.pendingWrapUpDay {
                Button("Wrap Up \(Fmt.weekdayLong.string(from: DayKey.date(from: pending) ?? model.now))") {
                    model.openReflection(dayKey: pending)
                }
                .buttonStyle(LinkButtonStyle())
            }
        }
    }

    /// Shown only when the calendar and the targets do not fit together, so
    /// a normal day has nothing extra to read.
    @ViewBuilder
    private var feasibilityLine: some View {
        if let report = model.feasibility, let first = report.concerns.first {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Chip(text: report.headline, style: report.level == .short ? .crit : .warn,
                     symbol: "exclamationmark.triangle")
                Text(first.text)
                    .font(.dlBody)
                    .foregroundStyle(DL.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Open Plan") { model.openPlan() }
                    .buttonStyle(LinkButtonStyle())
                    .fixedSize()
            }
        }
    }

    private var goalsCard: some View {
        let metrics = self.metrics
        return DlCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack {
                    SectionHeader(text: "Goals Today")
                    Spacer()
                    Text("\(metrics.goalsHit) of \(metrics.goalsTotal) met")
                        .font(.dlCaption).foregroundStyle(DL.muted)
                }
                GoalBarsView(bars: GoalBar.today(metrics: metrics, targets: targets,
                                                 includeReflection: true))
            }
        }
    }

    /// What the user asked for of each activity, and where it stands. Behind
    /// means the engine will suggest it first.
    private var activityTargetsCard: some View {
        let progress = model.activityProgress
        return DlCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack {
                    SectionHeader(text: "Activity Targets")
                    Spacer()
                    Button(progress.isEmpty ? "Set Targets" : "Edit") {
                        model.openSettings(tab: .breaks)
                    }
                    .buttonStyle(LinkButtonStyle())
                }
                if progress.isEmpty {
                    Text("No targets yet. Say how often you want each activity and Dayline suggests whatever is behind first.")
                        .font(.dlCaption).foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(progress) { item in
                    HStack(spacing: Space.xs) {
                        Image(systemName: item.isMet ? "checkmark.circle.fill"
                              : ActivityTargets.symbol(for: item.id))
                            .font(.system(size: 12))
                            .foregroundStyle(item.isMet ? DL.calm : DL.muted)
                            .frame(width: 16)
                        Text(item.title)
                            .font(.dlBody)
                            .frame(width: 150, alignment: .leading)
                        Meter(progress: item.fraction, tint: item.isMet ? DL.calm : DL.accent)
                        if item.isBehind {
                            Chip(text: "Behind", style: .warn)
                        }
                        Text(item.summary)
                            .font(.dlCaption.monospacedDigit())
                            .foregroundStyle(DL.muted)
                            .frame(width: 150, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(item.title), \(item.summary)")
                    .accessibilityValue(item.isMet ? "Met" : (item.isBehind ? "Behind" : "On pace"))
                }
            }
        }
    }

    private var activitiesCard: some View {
        let items = model.activities(on: todayKey)
        return DlCard {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack {
                    SectionHeader(text: "Today's Activities")
                    Spacer()
                    Button("Edit") {
                        model.activitiesDayKey = todayKey
                        model.mainSection = .activities
                    }
                    .buttonStyle(LinkButtonStyle())
                }
                if items.isEmpty {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("Nothing logged yet.")
                            .font(.dlCaption).foregroundStyle(DL.muted)
                        Text("Start a movement block and today fills in.")
                            .font(.dlCaption).foregroundStyle(DL.faint)
                    }
                } else {
                    ForEach(items.suffix(6)) { item in
                        HStack(spacing: Space.xs) {
                            Text(Fmt.time.string(from: item.startedAt ?? item.plannedAt))
                                .font(.dlCaption.monospacedDigit())
                                .foregroundStyle(DL.muted)
                            Image(systemName: item.outcome == .done ? "checkmark.circle.fill" : "xmark.circle")
                                .font(.system(size: 10.5))
                                .foregroundStyle(item.outcome == .done ? DL.calm : DL.muted)
                            Text(item.displayTitle).font(.dlBody)
                            Spacer()
                            Text(item.outcome == .done ? "\(item.minutes) min" : "skipped")
                                .font(.dlCaption).foregroundStyle(DL.muted)
                        }
                        .contentShape(Rectangle())
                        .contextMenu {
                            Button("Edit…") {
                                model.activitiesDayKey = todayKey
                                model.mainSection = .activities
                            }
                            Divider()
                            Button("Delete", role: .destructive) { model.confirmDeleteActivity(id: item.id) }
                                .disabled(item.id == model.session?.eventID)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var streaksCard: some View {
        let streaks = model.streaks
        return DlCard {
            VStack(alignment: .leading, spacing: Space.xs) {
                SectionHeader(text: "Streaks")
                ForEach(streaks) { streak in
                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                        Text(Fmt.count(streak.current, "day"))
                            .font(.dlBody.weight(.semibold).monospacedDigit())
                            .foregroundStyle(streak.current > 0 ? DL.ink : DL.muted)
                        Text(streak.goal.shortTitle.lowercased())
                            .font(.dlBody)
                            .foregroundStyle(DL.muted)
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var weekCard: some View {
        let week = model.currentWeek
        return DlCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack {
                    SectionHeader(text: "Standing and Walking This Week")
                    Spacer()
                    Button("Week") { model.openSummaries(tab: .week) }
                        .buttonStyle(LinkButtonStyle())
                    Button("Year") { model.openSummaries(tab: .year) }
                        .buttonStyle(LinkButtonStyle())
                }
                WeekBars(days: week.days, target: targets.standingMinutes)
                    .frame(height: 130)
            }
        }
    }
}
