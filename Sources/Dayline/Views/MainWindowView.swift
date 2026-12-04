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
            sidebar
                .frame(width: 210)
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
            // A section change used to cut to a full new page. A short fade
            // keeps the sidebar still while the content settles.
            .id(model.mainSection)
            .transition(reduceMotion ? .identity : .opacity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DL.window)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: model.mainSection)
        .sheet(item: $model.activityDraft) { draft in
            ActivityStartSheet(draft: draft)
                .environmentObject(model)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Dayline")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(DL.muted)
                .padding(.horizontal, 10)
                .padding(.top, 20)
                .padding(.bottom, 8)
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
            .padding(.bottom, 14)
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
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(active ? DL.accentText : DL.muted)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12.5, weight: active ? .semibold : .regular))
                    .foregroundStyle(DL.ink)
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(active ? DL.accentSoft : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(active ? DL.accentBorder : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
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
        let metrics = self.metrics
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(eyebrow: "\(Fmt.weekdayLong.string(from: model.now)), \(Fmt.dayMonth.string(from: model.now))",
                           title: headline,
                           subtitle: model.decision.why.isEmpty ? nil : model.decision.why)
                statusCard
                feasibilityLine
                HStack(alignment: .top, spacing: 12) {
                    StatCard(value: Fmt.compactDuration(metrics.movedMinutes),
                             label: "standing / walking · target \(Fmt.compactDuration(targets.standingMinutes))",
                             tint: metrics.standingGoalHit ? DL.calm : Color.textPrimary)
                    StatCard(value: "\(metrics.breaksTaken)",
                             label: "breaks · \(metrics.breaksSkipped) skipped")
                    StatCard(value: "\(metrics.lunchMinutes) min", label: "lunch away")
                    StatCard(value: Fmt.compactDuration(metrics.longestSeatedMinutes),
                             label: "longest seated stretch")
                    StatCard(value: String(format: "%.1f h", metrics.meetingHours), label: "meetings")
                }
                HStack(alignment: .top, spacing: 16) {
                    goalsCard(metrics)
                    activitiesCard
                }
                activityTargetsCard
                streaksCard
                weekCard
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
            .frame(maxWidth: 1040, alignment: .leading)
        }
        .background(DL.window)
    }

    private var headline: String {
        switch model.decision.phase {
        case .dayOff: return "Day off"
        case .notStarted, .beforeHours: return "Not started yet"
        case .ended, .afterHours: return "Day closed"
        case .inBreak: return model.decision.kind?.sessionLabel ?? "In a break"
        case .active: return model.nextBreakLabel
        }
    }

    private var statusCard: some View {
        DlCard {
            HStack(spacing: 10) {
                switch model.decision.phase {
                case .notStarted, .beforeHours:
                    Button("Start day") { model.startDay() }
                        .buttonStyle(PrimaryButtonStyle())
                case .active:
                    Button(model.decision.isDue ? "Start break" : "Start a break now") { model.startBreakNow() }
                        .buttonStyle(PrimaryButtonStyle())
                    StartActivityMenu()
                        .accessibilityIdentifier("overview.startActivity")
                    Button("End day") { model.endDay() }
                        .buttonStyle(SecondaryButtonStyle())
                case .inBreak:
                    Button("Open session") { model.requestWindow?(.session) }
                        .buttonStyle(PrimaryButtonStyle())
                case .ended, .afterHours:
                    if !metrics.hasReflection {
                        Button("Reflect now") { model.openReflection(dayKey: todayKey) }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                case .dayOff:
                    Button("Back on today") { model.toggleOffToday() }
                        .buttonStyle(SecondaryButtonStyle())
                }
                Button("Check in") { model.openCheckIn() }
                    .buttonStyle(SecondaryButtonStyle())
                Button("New journal entry") { model.openJournal() }
                    .buttonStyle(SecondaryButtonStyle())
                Spacer()
                if let pending = model.pendingWrapUpDay {
                    Button("Wrap up \(Fmt.weekdayLong.string(from: DayKey.date(from: pending) ?? model.now))") {
                        model.openReflection(dayKey: pending)
                    }
                    .buttonStyle(LinkButtonStyle())
                }
            }
        }
    }

    /// Shown only when the calendar and the targets do not fit together, so
    /// a normal day has nothing extra to read.
    @ViewBuilder
    private var feasibilityLine: some View {
        if let report = model.feasibility, let first = report.concerns.first {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Chip(text: report.headline, style: report.level == .short ? .crit : .warn,
                     symbol: "exclamationmark.triangle")
                Text(first.text)
                    .font(.system(size: 12))
                    .foregroundStyle(DL.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Open plan") { model.openPlan() }
                    .buttonStyle(LinkButtonStyle())
                    .fixedSize()
            }
        }
    }

    private func goalsCard(_ metrics: DayMetrics) -> some View {
        DlCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Eyebrow(text: "Today's goals")
                    Spacer()
                    Text("\(metrics.goalsHit) of \(metrics.goalsTotal) hit")
                        .font(.system(size: 11)).foregroundStyle(DL.muted)
                }
                ForEach(metrics.goals) { goal in
                    HStack(spacing: 10) {
                        Image(systemName: goal.hit ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 12))
                            .foregroundStyle(goal.hit ? DL.calm : DL.muted)
                        Text(goal.goal.title)
                            .font(.system(size: 12.5))
                            .frame(width: 150, alignment: .leading)
                        Meter(progress: goal.progress, tint: goal.hit ? DL.calm : DL.accent)
                        Text(goal.goal.targetLabel(targets))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(DL.muted)
                            .frame(width: 64, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(goal.hit ? "Hit" : "\(Int(goal.progress * 100)) percent")
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// What the user asked for of each activity, and where it stands. Behind
    /// means the engine will suggest it first.
    private var activityTargetsCard: some View {
        let progress = model.activityProgress
        return DlCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Eyebrow(text: "Activity targets")
                    Spacer()
                    Button(progress.isEmpty ? "Set targets" : "Edit") {
                        model.openSettings(tab: .breaks)
                    }
                    .buttonStyle(LinkButtonStyle())
                }
                if progress.isEmpty {
                    Text("No targets yet. Say how often you want each activity and Dayline suggests whatever is behind first.")
                        .font(.system(size: 11.5)).foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(progress) { item in
                    HStack(spacing: 10) {
                        Image(systemName: item.isMet ? "checkmark.circle.fill"
                              : ActivityTargets.symbol(for: item.id))
                            .font(.system(size: 12))
                            .foregroundStyle(item.isMet ? DL.calm : DL.muted)
                            .frame(width: 16)
                        Text(item.title)
                            .font(.system(size: 12.5))
                            .frame(width: 150, alignment: .leading)
                        Meter(progress: item.fraction, tint: item.isMet ? DL.calm : DL.accent)
                        if item.isBehind {
                            Chip(text: "Behind", style: .warn)
                        }
                        Text(item.summary)
                            .font(.system(size: 11, design: .monospaced))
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
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Eyebrow(text: "Today's activities")
                    Spacer()
                    Button("Edit") {
                        model.activitiesDayKey = todayKey
                        model.mainSection = .activities
                    }
                    .buttonStyle(LinkButtonStyle())
                }
                if items.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nothing logged yet.")
                            .font(.system(size: 11.5)).foregroundStyle(DL.muted)
                        Text("Start a movement block and today fills in.")
                            .font(.system(size: 10.5)).foregroundStyle(DL.faint)
                    }
                } else {
                    ForEach(items.suffix(6)) { item in
                        HStack(spacing: 8) {
                            Text(Fmt.time.string(from: item.startedAt ?? item.plannedAt))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(DL.muted)
                            Image(systemName: item.outcome == .done ? "checkmark.circle.fill" : "xmark.circle")
                                .font(.system(size: 10.5))
                                .foregroundStyle(item.outcome == .done ? DL.calm : DL.muted)
                            Text(item.displayTitle).font(.system(size: 12))
                            Spacer()
                            Text(item.outcome == .done ? "\(item.minutes) min" : "skipped")
                                .font(.system(size: 10.5)).foregroundStyle(DL.muted)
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
            VStack(alignment: .leading, spacing: 10) {
                Eyebrow(text: "Streaks")
                HStack(spacing: 12) {
                    ForEach(streaks) { streak in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text("\(streak.current)")
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
                                Text(streak.current == 1 ? "day" : "days")
                                    .font(.system(size: 11)).foregroundStyle(DL.muted)
                            }
                            Text(streak.goal.shortTitle)
                                .font(.system(size: 11.5)).foregroundStyle(DL.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private var weekCard: some View {
        let week = model.currentWeek
        return DlCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Eyebrow(text: "Standing and walking this week")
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
