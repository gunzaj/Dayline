import AppKit
import DaylineCore
import SwiftUI

/// The desktop window: the system sidebar over everything Dayline knows, so
/// the menu bar is a shortcut rather than the only way in.
///
/// `NavigationSplitView` brings the sidebar material, the collapse animation,
/// the toolbar toggle and keyboard navigation with it. The window is still
/// built by hand in `AppDelegate`; its hosting view passes the title and the
/// toolbar declared here on to that window.
struct MainWindowView: View {
    @EnvironmentObject private var model: AppModel

    /// View > Hide Sidebar and the toolbar button drive the same flag.
    private var columns: Binding<NavigationSplitViewVisibility> {
        Binding(get: { model.sidebarVisible ? .all : .detailOnly },
                set: { model.sidebarVisible = $0 != .detailOnly })
    }

    private var selection: Binding<MainSection?> {
        Binding(get: { model.mainSection },
                set: { if let section = $0 { model.mainSection = section } })
    }

    var body: some View {
        NavigationSplitView(columnVisibility: columns) {
            List(selection: selection) {
                ForEach(MainSectionGroup.allCases) { group in
                    Section(group.rawValue) {
                        ForEach(group.sections) { section in
                            Label(section.sidebarTitle, systemImage: section.symbol)
                                .tag(section)
                        }
                    }
                }
                // Settings is also on ⌘, and behind the popover gear, but
                // the sidebar is where people look for it first.
                Section {
                    Button {
                        model.openSettings()
                    } label: {
                        // A plain button draws its icon in the text colour;
                        // this one takes the sidebar tint like the rows above.
                        Label {
                            Text("Settings")
                        } icon: {
                            Image(systemName: "gearshape").foregroundStyle(.tint)
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Open Settings (⌘,)")
                }
            }
            .listStyle(.sidebar)
            // The app-wide tint is calm green, which means running and done.
            // Sidebar icons carry the brand instead: Bitcoin orange.
            .tint(DL.accentAction)
            .navigationSplitViewColumnWidth(min: 170, ideal: 200, max: 260)
        } detail: {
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
        .navigationTitle(model.mainSection.rawValue)
        .navigationSubtitle(model.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    model.openCheckIn()
                } label: {
                    Label("Check In…", systemImage: "heart.text.square")
                }
                .help("Note how you are doing")
                Button {
                    model.startBreakNow()
                } label: {
                    Label("Start Break", systemImage: "figure.walk")
                }
                .disabled(!canStartBreak)
                .help(canStartBreak ? "Start the next break now" : "Start the day to take a break")
            }
        }
        .sheet(item: $model.activityDraft) { draft in
            ActivityStartSheet(draft: draft)
                .environmentObject(model)
        }
    }

    /// The same rule as Break > Start Break.
    private var canStartBreak: Bool {
        model.session == nil && model.pendingConfirmation == nil
            && model.today?.start != nil && model.today?.end == nil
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
                if isFirstRun {
                    DlCard {
                        EmptyStateView(symbol: "hand.wave", title: "Welcome to Dayline",
                                       message: "Start the day when you sit down. Dayline plans breaks around your meetings, tells you when one is due and keeps the count here.",
                                       actionTitle: "Start Day",
                                       action: { model.startDay() },
                                       compact: true)
                    }
                }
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

    /// Nothing has ever been started or logged: say what to do first.
    private var isFirstRun: Bool {
        !model.settings.showDemoData
            && model.state.breaks.isEmpty
            && !model.state.days.contains { $0.start != nil }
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
                if model.today?.isOff == true {
                    EmptyStateView(symbol: "moon.zzz", title: "Off Today",
                                   message: "Nothing is planned and your streaks are paused. To undo, choose Day › Back On Today.")
                } else if let layout = model.dayCalendarLayout {
                    // The breaks still show without the calendar; the state
                    // above them says why the meetings do not.
                    CalendarAccessState(compact: true)
                    DayCalendarView(layout: layout)
                } else {
                    EmptyStateView(symbol: "calendar.badge.clock", title: "No Work Hours Today",
                                   message: "The schedule is off for this weekday, so there is nothing to plan. Workdays are set in Settings › Schedule.")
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
                Grid(alignment: .leading, horizontalSpacing: Space.sm, verticalSpacing: Space.xs) {
                    ForEach(progress) { item in
                        GridRow {
                            HStack(spacing: Space.xs) {
                                Image(systemName: item.isMet ? "checkmark.circle.fill"
                                      : ActivityTargets.symbol(for: item.id))
                                    .font(.system(size: 12))
                                    .symbolReplaceTransition(value: item.isMet)
                                    .foregroundStyle(item.isMet ? DL.calm : DL.muted)
                                    .frame(width: 16)
                                Text(item.title)
                                    .font(.dlBody)
                                    .lineLimit(1)
                                    .help(item.title)
                            }
                            Meter(progress: item.fraction, tint: item.isMet ? DL.calm : DL.accent)
                            Group {
                                if item.isBehind {
                                    Chip(text: "Behind", style: .warn)
                                }
                            }
                            .frame(minWidth: 0)
                            Text(item.summary)
                                .font(.dlCaption.monospacedDigit())
                                .foregroundStyle(DL.muted)
                                .lineLimit(1)
                                .gridColumnAlignment(.trailing)
                                .help(item.summary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(item.title), \(item.summary)")
                        .accessibilityValue(item.isMet ? "Met" : (item.isBehind ? "Behind" : "On pace"))
                    }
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
