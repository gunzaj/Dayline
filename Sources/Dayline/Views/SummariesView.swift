import AppKit
import DaylineCore
import SwiftUI

enum InsightRange: String, CaseIterable, Identifiable {
    case week = "This week"
    case last7 = "Last 7 days"
    case last30 = "Last 30 days"
    var id: String { rawValue }
}

@MainActor
final class SummariesUI: ObservableObject {
    /// Survives closing the window, so the selected day and tab do not reset.
    static let shared = SummariesUI()

    @Published var dayKey: String = DayKey.make(Date())
    @Published var weekOffset: Int = 0
    @Published var heatMetric: HeatmapMetric = .goals
    @Published var selectedCellKey: String?
    @Published var hoverCellKey: String?
    @Published var question = ""
    @Published var insightRange: InsightRange = .last7
    // Manual session correction on the day view.
    @Published var showAddBreak = false
    @Published var addKind: BreakKind = .standingBlock
    @Published var addMinutes = 10
    @Published var addStart = Date()
    @Published var editingBreakID: String?
    /// Minutes for the session being edited, separate from the add editor so
    /// changing one does not retarget the other.
    @Published var editMinutes = 10
    /// Set on the first open so a later reopen keeps the chosen day.
    var hasLoadedSelection = false
}

struct SummariesView: View {
    @EnvironmentObject private var model: AppModel
    /// The general clock. It ticks on the ten-second pass, not every second
    /// of a running session.
    @ObservedObject private var clock = AppModel.shared.clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var ui = SummariesUI.shared

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(DL.line)
            ScrollView {
                Group {
                    switch model.summaryTab {
                    case .day: dayView
                    case .week: weekView
                    case .year: yearView
                    case .patterns: PatternsView()
                    }
                }
                .id(model.summaryTab)
                .padding(.horizontal, Space.xl)
                .padding(.vertical, Space.lg)
            }
        }
        .background(DL.window)
        .onAppear {
            // Choose today on the first open; later opens restore the chosen day.
            guard !ui.hasLoadedSelection else { return }
            ui.hasLoadedSelection = true
            ui.dayKey = DayKey.make(model.now)
        }
    }

    private var header: some View {
        HStack(spacing: Space.md) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("The shape of the work")
                    .font(.dlTitle)
                    .tracking(-0.4)
            }
            Spacer()
            Picker("Period", selection: $model.summaryTab) {
                ForEach(SummaryTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Button("Journal") { model.openJournal() }
                .buttonStyle(LinkButtonStyle())
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.md)
        .background(DL.titlebar)
    }

    // MARK: - Day

    private var dayView: some View {
        let metrics = model.metrics(for: ui.dayKey)
        let date = DayKey.date(from: ui.dayKey) ?? model.now
        let day = model.state.day(ui.dayKey)
        let targets = day?.targets ?? model.settings.targets
        let breaks = model.state.breaks(on: ui.dayKey).filter { $0.outcome != .planned }
        let checkIns = model.state.checkIns(on: ui.dayKey)
        let entries = model.state.journal(on: ui.dayKey)
        return VStack(alignment: .leading, spacing: Space.md) {
            HStack(alignment: .center) {
                Button { shiftDay(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(PressableIconStyle()).foregroundStyle(DL.muted)
                    .accessibilityLabel("Previous day")
                    .help("Previous day")
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(Fmt.weekdayLong.string(from: date)), \(Fmt.dayMonthYear.string(from: date))")
                        .font(.dlTitle)
                    Text(daySubtitle(metrics))
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                    // A day lived in another zone keeps its date, but its
                    // clock times are drawn in the zone the Mac is in now.
                    if let zone = day?.timeZoneID, zone != TimeZone.current.identifier {
                        Text("Recorded in \(zone.replacingOccurrences(of: "_", with: " ")). Times below are shown in your current time zone.")
                            .font(.dlCaption)
                            .foregroundStyle(DL.warn)
                    }
                }
                Button { shiftDay(1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(PressableIconStyle())
                    .accessibilityLabel("Next day")
                    .help("Next day")
                    .foregroundStyle(ui.dayKey >= DayKey.make(model.now) ? DL.faint : DL.muted)
                    .disabled(ui.dayKey >= DayKey.make(model.now))
                Spacer()
                if ui.dayKey != DayKey.make(model.now) {
                    Button("Today") { ui.dayKey = DayKey.make(model.now) }
                        .buttonStyle(LinkButtonStyle())
                }
                Button("Reflect") { model.openReflection(dayKey: ui.dayKey) }
                    .buttonStyle(SecondaryButtonStyle())
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.xs), count: 4), spacing: Space.xs) {
                StatCard(value: Fmt.compactDuration(metrics.movedMinutes),
                         label: "standing / walking · \(targets.standingMinutes) min target",
                         tint: metrics.standingGoalHit ? DL.calm : Color.textPrimary)
                StatCard(value: "\(metrics.breaksTaken)", label: "breaks · \(metrics.breaksSkipped) skipped · \(metrics.snoozes) snoozed")
                StatCard(value: "\(metrics.lunchMinutes) min", label: "lunch away · \(metrics.lunchMinutes >= targets.lunchMinutes ? "protected" : "missed")")
                StatCard(value: Fmt.compactDuration(metrics.longestSeatedMinutes), label: "longest seated stretch")
                StatCard(value: String(format: "%.1f h", metrics.meetingHours), label: "meetings")
                StatCard(value: Fmt.compactDuration(metrics.longestBackToBackMinutes), label: "longest back-to-back run")
                StatCard(value: metrics.stressAverage.map(String.init) ?? "—", label: "average stress", tint: stressTint(metrics.stressAverage))
                StatCard(value: metrics.bodyBatteryEnd.map { "\(metrics.bodyBatteryStart.map(String.init) ?? "—")→\($0)" } ?? "—",
                         label: "Body Battery", tint: DL.calm)
            }

            HStack(alignment: .top, spacing: Space.xs) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack {
                        SectionHeader(text: "Stress and Body Battery")
                        Spacer()
                        if let mood = metrics.moodWord { Chip(text: mood, style: .accent) }
                    }
                    let samples = model.healthSamples(on: ui.dayKey)
                    if samples.isEmpty && !model.settings.showDemoData {
                        GarminState(purpose: "see stress and Body Battery beside your breaks", compact: true)
                    } else {
                        DayCurveChart(samples: samples,
                                      breaks: breaks,
                                      start: day?.start ?? date.adding(minutes: 9 * 60),
                                      end: day?.end ?? date.adding(minutes: 17 * 60 + 30))
                    }
                }
                .padding(Space.sm)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))

                VStack(alignment: .leading, spacing: Space.xs) {
                    SectionHeader(text: "Daily Goals")
                    GoalRows(metrics: metrics, targets: targets)
                    Divider().overlay(DL.line)
                    HStack(spacing: Space.xxs) {
                        Text("\(metrics.goalsHit) of \(GoalKind.allCases.count)").font(.dlBody.weight(.semibold))
                        Text("goals hit").font(.dlCaption).foregroundStyle(DL.muted)
                    }
                }
                .padding(Space.sm)
                .frame(width: 250, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
            }

            HStack(alignment: .top, spacing: Space.xs) {
                breaksCard(breaks)
                checkInsCard(checkIns)
            }

            if !entries.isEmpty {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    SectionHeader(text: "Journal")
                    ForEach(entries) { entry in
                        HStack(alignment: .top, spacing: Space.xs) {
                            Text(Fmt.time.string(from: entry.at))
                                .font(.dlCaption.monospacedDigit())
                                .foregroundStyle(DL.muted)
                                .fixedSize()
                                .frame(minWidth: 38, alignment: .leading)
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text(entry.promptAnswers.isEmpty ? entry.text : (entry.promptAnswers.first?.answer ?? entry.text))
                                    .font(.dlBody)
                                    .lineLimit(3)
                                if entry.kind == .reflection {
                                    Text("End-of-day reflection").font(.dlCaption).foregroundStyle(DL.muted)
                                }
                            }
                            Spacer()
                        }
                        .padding(Space.xs)
                        .background(RoundedRectangle(cornerRadius: Radius.inner(outer: Radius.card, padding: Space.md)).fill(DL.panel))
                    }
                }
            }
        }
    }

    private func daySubtitle(_ metrics: DayMetrics) -> String {
        if metrics.isOff { return "Day off. Streaks paused." }
        if !metrics.hasData {
            if metrics.meetingHours > 0 {
                return String(format: "%.1f h of meetings. No activity recorded.", metrics.meetingHours)
            }
            return "No data for this day yet. Log a break or a check-in and it will appear here."
        }
        if let q = metrics.quadrant {
            return metrics.moodWords.isEmpty ? q.name : "\(q.name) · \(metrics.moodWords.joined(separator: ", "))"
        }
        return Fmt.count(metrics.checkInCount, "check-in")
    }

    private func breaksCard(_ breaks: [BreakEvent]) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack {
                SectionHeader(text: "Breaks and Reasons")
                Spacer()
                Text("\(breaks.filter { $0.outcome == .done }.count) done")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
                Button(ui.showAddBreak ? "Cancel" : "+ Add") {
                    ui.showAddBreak.toggle()
                    if ui.showAddBreak {
                        let base = DayKey.date(from: ui.dayKey) ?? model.now
                        let start = model.state.day(ui.dayKey)?.start ?? base.adding(minutes: 9 * 60)
                        ui.addStart = start
                        ui.addMinutes = 10
                    }
                }
                .buttonStyle(LinkButtonStyle())
            }
            if ui.showAddBreak {
                addBreakEditor
            }
            if breaks.isEmpty {
                Text("No breaks recorded.").font(.dlCaption).foregroundStyle(DL.muted)
            } else {
                ForEach(breaks.sorted { ($0.startedAt ?? $0.plannedAt) < ($1.startedAt ?? $1.plannedAt) }) { brk in
                    HStack(spacing: Space.xs) {
                        Text(Fmt.time.string(from: brk.startedAt ?? brk.plannedAt))
                            .font(.dlCaption.monospacedDigit())
                            .foregroundStyle(DL.muted)
                        Image(systemName: brk.outcome == .done ? "checkmark.circle.fill" : (brk.outcome == .skipped ? "xmark.circle" : "zzz.circle"))
                            .font(.system(size: 10))
                            .foregroundStyle(brk.outcome == .done ? DL.calm : DL.muted)
                        Text(brk.displayTitle)
                            .font(.dlCaption)
                        if brk.minutes > 0 {
                            Text("\(brk.minutes)m").font(.dlCaption).foregroundStyle(DL.muted)
                        }
                        Spacer()
                        if let reason = brk.skipReason {
                            Chip(text: reason.label, style: .warn)
                        } else if brk.outcome == .snoozed {
                            Chip(text: "Snoozed", style: .plain)
                        } else if brk.verifiedBy == .auto {
                            Chip(text: "Auto", style: .plain)
                        }
                        Button {
                            ui.editingBreakID = ui.editingBreakID == brk.id ? nil : brk.id
                            ui.editMinutes = max(1, brk.minutes)
                        } label: {
                            Image(systemName: "pencil").font(.system(size: 9.5))
                        }
                        .buttonStyle(PressableIconStyle())
                        .foregroundStyle(DL.muted)
                        .help("Edit or delete this session")
                        .accessibilityLabel("Edit or delete this session")
                        .accessibilityLabel("Edit session")
                    }
                    if ui.editingBreakID == brk.id {
                        HStack(spacing: Space.xs) {
                            Stepper("Minutes: \(brk.minutes)", value: Binding(
                                get: { ui.editMinutes },
                                set: { next in
                                    ui.editMinutes = next
                                    model.updateBreak(id: brk.id, minutes: next)
                                }), in: 1...240)
                                .fixedSize()
                            Button("Delete", role: .destructive) {
                                model.deleteBreak(id: brk.id)
                                ui.editingBreakID = nil
                            }
                            .buttonStyle(LinkButtonStyle())
                            .foregroundStyle(DL.critText)
                            Spacer()
                        }
                        .padding(.leading, Space.xl)
                    }
                }
            }
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private var addBreakEditor: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                Picker("", selection: $ui.addKind) {
                    ForEach(BreakKind.allCases.filter { $0 != .custom }) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .labelsHidden()
                .fixedSize()
                Stepper("\(ui.addMinutes) min", value: $ui.addMinutes, in: 1...240)
                    .fixedSize()
            }
            HStack(spacing: Space.xs) {
                DatePicker("", selection: $ui.addStart, displayedComponents: [.hourAndMinute])
                    .labelsHidden()
                    .datePickerStyle(.compact)
                Button("Add Session") {
                    // The picker edits only the time; the date comes from the
                    // day being viewed, even if the editor was opened earlier.
                    let dayDate = DayKey.date(from: ui.dayKey) ?? model.now
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: ui.addStart)
                    let start = Calendar.current.date(bySettingHour: parts.hour ?? 9,
                                                      minute: parts.minute ?? 0,
                                                      second: 0, of: dayDate) ?? ui.addStart
                    model.addManualBreak(dayKey: ui.dayKey, kind: ui.addKind,
                                         startedAt: start, minutes: ui.addMinutes)
                    ui.showAddBreak = false
                }
                .buttonStyle(PrimaryButtonStyle())
                Spacer()
            }
            Text("Use this to correct a forgotten session. It is marked manual and counted once.")
                .font(.dlCaption)
                .foregroundStyle(DL.muted)
        }
        .padding(Space.xs)
        .background(RoundedRectangle(cornerRadius: Radius.control).fill(DL.field))
    }

    private func checkInsCard(_ checkIns: [CheckIn]) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            SectionHeader(text: "Mood and Energy")
            if checkIns.isEmpty {
                Text("No check-ins.").font(.dlCaption).foregroundStyle(DL.muted)
            }
            ForEach(checkIns) { checkIn in
                HStack(spacing: Space.xs) {
                    QuadrantDot(quadrant: checkIn.quadrant)
                    Text(checkIn.label).font(.dlBody.weight(.semibold))
                    if !checkIn.drivers.isEmpty {
                        Text(checkIn.drivers.map(\.label).joined(separator: ", "))
                            .font(.dlCaption)
                            .foregroundStyle(DL.muted)
                            .lineLimit(1)
                    }
                    Text("E\(checkIn.energy) · P\(checkIn.mood)")
                        .font(.dlCaption.monospacedDigit())
                        .foregroundStyle(DL.muted)
                    Spacer()
                    Text(Fmt.time.string(from: checkIn.at))
                        .font(.dlCaption.monospacedDigit())
                        .foregroundStyle(DL.muted)
                }
            }
        }
        .padding(Space.sm)
        .frame(width: 270, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func stressTint(_ stress: Int?) -> Color {
        guard let stress else { return DL.ink }
        if stress >= model.settings.garmin.stressHigh { return DL.critText }
        if stress >= model.settings.garmin.stressHigh - 15 { return DL.warn }
        return DL.calm
    }

    private func shiftDay(_ offset: Int) {
        let today = DayKey.make(model.now)
        let candidate = (DayKey.date(from: ui.dayKey) ?? model.now).adding(days: offset)
        // There is nothing to see after today.
        ui.dayKey = offset > 0 ? min(DayKey.make(candidate), today) : DayKey.make(candidate)
    }

    // MARK: - Week

    private var weekView: some View {
        let monday = DayKey.monday(of: model.now).adding(days: ui.weekOffset * 7)
        let week = Summarizer.week(containing: monday, state: model.state)
        let targets = model.settings.targets
        let worked = week.workedDays
        let totalMoved = worked.reduce(0) { $0 + $1.movedMinutes }
        let totalBreaks = worked.reduce(0) { $0 + $1.breaksTaken }
        let totalMeetings = worked.reduce(0) { $0 + $1.meetingMinutes }
        let goalsHit = worked.reduce(0) { $0 + $1.goalsHit }
        let goalsPossible = worked.count * 5
        let insight = week.insights.max { $0.createdAt < $1.createdAt }
        return VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Button { ui.weekOffset -= 1 } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(PressableIconStyle()).foregroundStyle(DL.muted)
                    .accessibilityLabel("Previous week")
                    .help("Previous week")
                VStack(alignment: .leading, spacing: 1) {
                    Text("Week of \(Fmt.dayMonth.string(from: monday))")
                        .font(.dlTitle)
                    Text("\(Fmt.count(worked.count, "day")) with data · \(goalsHit) of \(goalsPossible) goals hit")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                }
                Button { ui.weekOffset += 1 } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(PressableIconStyle())
                    .accessibilityLabel("Next week")
                    .help("Next week")
                    .foregroundStyle(ui.weekOffset >= 0 ? DL.faint : DL.muted)
                    .disabled(ui.weekOffset >= 0)
                Spacer()
                if ui.weekOffset != 0 {
                    Button("This Week") { ui.weekOffset = 0 }
                        .buttonStyle(LinkButtonStyle())
                }
                Button("Export Journal") { model.exportJournal() }
                    .buttonStyle(SecondaryButtonStyle())
            }

            HStack(spacing: Space.xs) {
                StatCard(value: Fmt.compactDuration(totalMoved), label: "standing / walking all week")
                StatCard(value: "\(totalBreaks)", label: "breaks taken")
                StatCard(value: String(format: "%.1f h", Double(totalMeetings) / 60), label: "meetings")
                StatCard(value: "\(goalsHit)/\(goalsPossible)", label: "goals hit")
            }

            weekTable(week, targets: targets)

            activityMixCard(ActivityTargets.mix(days: week.days, state: model.state, now: model.now),
                            days: week.days)

            HStack(alignment: .top, spacing: Space.xs) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack {
                        SectionHeader(text: "Standing and Walking")
                        Spacer()
                        Text("target \(targets.standingMinutes) min").font(.dlCaption).foregroundStyle(DL.muted)
                    }
                    WeekBars(days: week.days, target: targets.standingMinutes)
                }
                .padding(Space.sm)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))

                VStack(alignment: .leading, spacing: Space.xs) {
                    SectionHeader(text: "Mood and Energy")
                    ForEach(week.days) { day in
                        HStack(spacing: Space.xs) {
                            Text(Fmt.weekdayShort.string(from: day.date))
                                .font(.dlCaption.weight(.semibold))
                                .fixedSize()
                                .frame(minWidth: 28, alignment: .leading)
                            if let q = day.quadrant {
                                QuadrantDot(quadrant: q)
                                Text(day.moodWord ?? q.shortName)
                                    .font(.dlCaption)
                                Spacer()
                                Text("E\(day.energy ?? 0) · P\(day.mood ?? 0)")
                                    .font(.dlCaption.monospacedDigit())
                                    .foregroundStyle(DL.muted)
                            } else {
                                Text(day.isOff ? "Day off" : "No check-in")
                                    .font(.dlCaption)
                                    .foregroundStyle(DL.muted)
                                Spacer()
                            }
                        }
                    }
                }
                .padding(Space.sm)
                .frame(width: 280)
                .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
            }

            streaksRow(week.streaks)
            insightSection(problemPeriod: InsightPeriod.week(containing: monday), existing: insight)
        }
    }

    /// What was done of each activity this week, against what was wanted.
    private func activityMixCard(_ mix: ActivityMix, days: [DayMetrics]) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                SectionHeader(text: "Activity Mix")
                Spacer()
                if mix.targeted.isEmpty {
                    Button("Set Up Activities") { model.openSettings(tab: .activities) }
                        .buttonStyle(LinkButtonStyle())
                } else {
                    Text("\(mix.targeted.filter(\.isMet).count) of \(Fmt.count(mix.targeted.count, "target")) met")
                        .font(.dlCaption).foregroundStyle(DL.muted)
                }
            }
            if mix.rows.isEmpty {
                Text("No activities this week yet. Each one you switched on or finished gets a row here, with how far along it is.")
                    .font(.dlCaption).foregroundStyle(DL.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: Space.xs) {
                    Text("").frame(width: 170, alignment: .leading)
                    ForEach(days) { day in
                        Text(Fmt.weekdayShort.string(from: day.date))
                            .font(.dlCaption.weight(.semibold))
                            .foregroundStyle(DL.muted)
                            .frame(width: 30)
                    }
                    Spacer()
                }
                .accessibilityHidden(true)
                ForEach(mix.rows) { row in
                    HStack(spacing: Space.xs) {
                        HStack(spacing: Space.xs) {
                            Image(systemName: row.isMet ? "checkmark.circle.fill" : row.symbol)
                                .font(.system(size: 11.5))
                                .symbolReplaceTransition(value: row.isMet)
                                .foregroundStyle(row.isMet ? DL.calm : DL.muted)
                                .frame(width: 16)
                            Text(row.title).font(.dlBody).lineLimit(1)
                        }
                        .frame(width: 170, alignment: .leading)
                        .help(row.title)
                        ForEach(Array(row.perDay.enumerated()), id: \.offset) { index, count in
                            // A daily count: green when met. A missed day
                            // stays missed and adds no debt.
                            let met = row.metPerDay.indices.contains(index) ? row.metPerDay[index] : nil
                            Text(count == 0 && met != false ? "·" : "\(count)")
                                .font(.dlCaption.weight(count == 0 ? .regular : .semibold).monospacedDigit())
                                .foregroundStyle(met == true ? DL.calm
                                                 : (met == false ? DL.critText : (count == 0 ? DL.faint : DL.ink)))
                                .frame(width: 30)
                                .help(met == true ? "Met" : (met == false ? "Missed" : ""))
                        }
                        Text("\(row.sessions)× · \(Fmt.compactDuration(row.minutes))")
                            .font(.dlCaption.monospacedDigit())
                            .foregroundStyle(DL.muted)
                            .lineLimit(1)
                            .frame(width: 96, alignment: .leading)
                            .help("\(Fmt.count(row.sessions, "session")), \(Fmt.compactDuration(row.minutes))")
                        if let target = row.target {
                            Meter(progress: row.progress, tint: row.isMet ? DL.calm : DL.accent)
                                .frame(maxWidth: 90)
                            Text(row.targetSummary)
                                .font(.dlCaption)
                                .foregroundStyle(row.isMet ? DL.calm : DL.muted)
                                .help("Target: \(target.label)")
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(row.title)
                    .accessibilityValue("\(Fmt.count(row.sessions, "session")), \(row.minutes) minutes"
                                        + (row.target == nil ? "" : ", \(row.targetSummary)"))
                }
            }
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func weekTable(_ week: WeekSummary, targets: DayTargets) -> some View {
        VStack(spacing: 0) {
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    Text("")
                        .lineLimit(1)
                        .frame(minWidth: 108, alignment: .leading)
                    ForEach(week.days) { day in
                        VStack(spacing: 1) {
                            Text(Fmt.weekdayShort.string(from: day.date))
                                .font(.dlCaption.weight(.semibold))
                            Text(Fmt.dayMonth.string(from: day.date))
                                .font(.dlCaption)
                                .foregroundStyle(DL.muted)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.bottom, Space.xxs)

                tableRow("Meetings", week.days, width: 108) { day in
                    day.meetingHours > 0 ? String(format: "%.1f h", day.meetingHours) : "—"
                }
                tableRow("Breaks", week.days, width: 108) { day in "\(day.breaksTaken)" }
                tableRow("Standing", week.days, width: 108) { day in Fmt.compactDuration(day.movedMinutes) }
                tableRow("Lunch", week.days, width: 108) { day in day.lunchMinutes > 0 ? "\(day.lunchMinutes)m" : "—" }
                tableRow("Longest seated", week.days, width: 108) { day in Fmt.compactDuration(day.longestSeatedMinutes) }
                tableRow("Stress", week.days, width: 108) { day in day.stressAverage.map(String.init) ?? "—" }
                GridRow {
                    Text("Goals")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                        .lineLimit(1)
                        .frame(minWidth: 108, alignment: .leading)
                        .padding(.vertical, Space.xxs)
                    ForEach(week.days) { day in
                        GoalDots(metrics: day)
                            .frame(maxWidth: .infinity)
                    }
                }
                GridRow {
                    Text("Mood")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                        .lineLimit(1)
                        .frame(minWidth: 108, alignment: .leading)
                        .padding(.vertical, Space.xxs)
                    ForEach(week.days) { day in
                        HStack(spacing: Space.xxs) {
                            if let q = day.quadrant {
                                QuadrantDot(quadrant: q)
                                Text(day.moodWord ?? q.shortName)
                                    .font(.dlCaption)
                            } else {
                                Text("—").font(.dlCaption).foregroundStyle(DL.muted)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(Space.sm)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func tableRow(_ label: String, _ days: [DayMetrics], width: CGFloat,
                          value: @escaping (DayMetrics) -> String) -> some View {
        GridRow {
            Text(label)
                .font(.dlCaption)
                .foregroundStyle(DL.muted)
                .lineLimit(1)
                .frame(minWidth: width, alignment: .leading)
                .padding(.vertical, Space.xxs)
            ForEach(days) { day in
                Text(value(day))
                    .font(.dlCaption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(day.hasData ? DL.ink : DL.muted.opacity(0.6))
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func streaksRow(_ streaks: [Streak]) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionHeader(text: "Streaks")
            HStack(spacing: Space.xs) {
                ForEach(streaks) { streak in
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        HStack(spacing: Space.xxs) {
                            Image(systemName: streak.goal.symbol)
                                .font(.system(size: 10))
                                .foregroundStyle(streak.current > 0 ? DL.calm : DL.muted)
                            Text("\(streak.current)")
                                .font(.dlTitle)
                                .monospacedDigit()
                                .foregroundStyle(streak.current > 0 ? DL.ink : DL.muted)
                            Text(streak.current == 1 ? "day" : "days")
                                .font(.dlCaption)
                                .foregroundStyle(DL.muted)
                        }
                        Text(streak.goal.shortTitle)
                            .font(.dlCaption)
                            .foregroundStyle(DL.muted)
                        HStack(spacing: Space.xxs) {
                            ForEach(Array(streak.recent.enumerated()), id: \.offset) { _, hit in
                                Circle()
                                    .fill(hit ? DL.calm : DL.line)
                                    .frame(width: 5, height: 5)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Space.xs)
                    .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
                    .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
                }
            }
        }
    }

    // MARK: - Year

    private var yearView: some View {
        let heatmap = Summarizer.heatmap(state: model.state, endingAt: model.now)
        // A remembered key can fall outside the rolling 12-month window; fall
        // back to the latest day with data and use that same key for the
        // highlight and the detail card.
        let selectedKey = heatmap.allCells.contains { $0.dayKey == ui.selectedCellKey }
            ? ui.selectedCellKey
            : heatmap.allCells.last {
                $0.hasData || (ui.heatMetric == .meetings && $0.meetingMinutes > 0)
            }?.dayKey
        let selected = heatmap.allCells.first { $0.dayKey == selectedKey }
        return VStack(alignment: .leading, spacing: Space.md) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Last 12 months")
                        .font(.dlTitle)
                    Text("\(Fmt.count(heatmap.dataCells.count, "day")) with data · \(Fmt.dayMonthYear.string(from: heatmap.start)) to \(Fmt.dayMonthYear.string(from: heatmap.end))")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                }
                Spacer()
                Picker("Metric", selection: $ui.heatMetric) {
                    ForEach(HeatmapMetric.allCases, id: \.self) { metric in
                        Text(metric.shortTitle).tag(metric)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }

            HStack(alignment: .top, spacing: Space.sm) {
                if heatmap.dataCells.isEmpty {
                    heatmapPlaceholder
                } else {
                    // 53 weeks never shrink below their cell size. Scroll the
                    // grid instead of letting it push the detail card off the
                    // window.
                    ScrollView(.horizontal, showsIndicators: false) {
                        heatmapGrid(heatmap, targets: heatmap.targets, selectedKey: selectedKey)
                    }
                    if let cell = selected {
                        cellDetail(cell, metric: ui.heatMetric, targets: heatmap.targets)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }

            HStack(spacing: Space.xs) {
                ForEach(Array(heatmap.stats(for: ui.heatMetric).enumerated()), id: \.offset) { _, stat in
                    StatCard(value: stat.value, label: stat.label)
                }
            }

            NoticeCard(title: "Pattern",
                       message: heatmap.pattern(for: ui.heatMetric),
                       tone: ui.heatMetric.isWarning ? .warm : .accent)

            HStack(spacing: Space.xs) {
                Text(ui.heatMetric.lowLabel(targets: model.settings.targets)).font(.dlCaption).foregroundStyle(DL.muted)
                ForEach(0...4, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(cellColor(level: level, metric: ui.heatMetric, quadrant: nil))
                        .frame(width: 12, height: 12)
                }
                Text(ui.heatMetric.highLabel(targets: model.settings.targets)).font(.dlCaption).foregroundStyle(DL.muted)
                Spacer()
                RoundedRectangle(cornerRadius: 2)
                    .strokeBorder(DL.muted.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    .frame(width: 12, height: 12)
                Text("day off").font(.dlCaption).foregroundStyle(DL.muted)
            }

            let period = InsightPeriod.lastDays(365, endingAt: model.now)
            insightSection(problemPeriod: period, existing: model.latestInsight(period: period))
        }
    }

    /// A ghost grid before the first year of data exists. It shows the shape
    /// of what will fill in, with one sentence about how.
    private var heatmapPlaceholder: some View {
        ZStack {
            HStack(alignment: .top, spacing: Space.xxs) {
                ForEach(0..<53, id: \.self) { _ in
                    VStack(spacing: Space.xxs) {
                        ForEach(0..<7, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 2.5)
                                .fill(DL.line.opacity(0.22))
                                .frame(width: 10, height: 10)
                        }
                    }
                }
            }
            .padding(Space.sm)
            VStack(spacing: Space.xxs) {
                Text("This fills in as you go.")
                    .font(.dlBody.weight(.semibold))
                    .foregroundStyle(DL.ink)
                Text("Log a break or finish a session and the year starts to colour in.")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.xs)
            .background(RoundedRectangle(cornerRadius: Radius.inner(outer: Radius.card, padding: Space.md), style: .continuous).fill(DL.panel))
        }
        .padding(Space.sm)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("No year data yet. It fills in as you log breaks and sessions.")
    }

    private func heatmapGrid(_ heatmap: Heatmap, targets: DayTargets, selectedKey: String?) -> some View {
        HStack(alignment: .top, spacing: Space.xs) {
            VStack(alignment: .trailing, spacing: Space.xxs) {
                ForEach(["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"], id: \.self) { day in
                    Text(day)
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                        .frame(height: 12)
                }
            }
            .padding(.top, Space.sm)

            VStack(alignment: .leading, spacing: Space.xxs) {
                ZStack(alignment: .bottomLeading) {
                    Color.clear.frame(height: 12)
                    ForEach(heatmap.months) { month in
                        Text(month.label)
                            .font(.dlCaption)
                            .foregroundStyle(DL.muted)
                            .fixedSize()
                            .offset(x: CGFloat(month.index) * 12)
                    }
                }
                .frame(height: 12, alignment: .bottomLeading)

                HStack(alignment: .top, spacing: Space.xxs) {
                    ForEach(heatmap.weeks) { week in
                        VStack(spacing: Space.xxs) {
                            ForEach(0..<7, id: \.self) { index in
                                cellView(week.cells[index], metric: ui.heatMetric, targets: targets,
                                         selectedKey: selectedKey)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Space.sm)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func cellView(_ cell: HeatmapCell?, metric: HeatmapMetric, targets: DayTargets,
                          selectedKey: String?) -> some View {
        let selected = cell?.dayKey == selectedKey
        let isToday = cell?.dayKey == model.now.dayKey
        let hovered = cell != nil && cell?.dayKey == ui.hoverCellKey
        return Button {
            if let cell { ui.selectedCellKey = cell.dayKey }
        } label: {
            RoundedRectangle(cornerRadius: 2.5)
                .fill(cell.map { cellFill($0, metric: metric, targets: targets) } ?? Color.clear)
                .overlay(
                    RoundedRectangle(cornerRadius: 2.5)
                        .strokeBorder(strokeColor(cell, selected: selected, hovered: hovered),
                                      style: StrokeStyle(lineWidth: selected ? 1.6 : 0.8,
                                                         dash: cell?.isOff == true ? [2, 1.5] : []))
                )
                // Today gets a faint outer ring even when another day is
                // selected, so "where am I in the year" never disappears.
                .overlay {
                    if isToday, !selected {
                        RoundedRectangle(cornerRadius: 3.5)
                            .strokeBorder(DL.ink.opacity(0.45), lineWidth: 1)
                            .frame(width: 13, height: 13)
                    }
                }
                .frame(width: 10, height: 10)
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { ui.hoverCellKey = cell?.dayKey }
            else if ui.hoverCellKey == cell?.dayKey { ui.hoverCellKey = nil }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: metric)
        .help(cell.map { "\(Fmt.dayMonth.string(from: $0.date)) · \(metric.formatted($0))" } ?? "No data")
        .accessibilityLabel(cell.map { "\(Fmt.weekdayLong.string(from: $0.date)), \(Fmt.dayMonth.string(from: $0.date))" }
                            ?? "No data")
        .accessibilityValue((cell.map { metric.formatted($0) } ?? "") + (isToday ? " Today" : ""))
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func cellFill(_ cell: HeatmapCell, metric: HeatmapMetric, targets: DayTargets) -> Color {
        // A day known only from the calendar still has meeting load to show.
        let hasRelevantData = cell.hasData
            || (metric == .meetings && cell.meetingMinutes > 0)
        guard hasRelevantData, !cell.isOff else { return DL.line.opacity(0.25) }
        if metric == .mood {
            guard cell.quadrant != nil else { return DL.line.opacity(0.25) }
            return MoodGrid.color(energy: cell.energy ?? 2, mood: cell.mood ?? 2)
        }
        guard let level = metric.level(cell, targets: targets) else {
            return DL.line.opacity(0.25)
        }
        return cellColor(level: level, metric: metric, quadrant: cell.quadrant)
    }

    private func cellColor(level: Int, metric: HeatmapMetric, quadrant: MoodQuadrant?) -> Color {
        if metric == .mood {
            return quadrant.map { DL.quadrant($0).opacity(0.35 + Double(level) * 0.15) } ?? DL.line.opacity(0.25)
        }
        let base = metric.isWarning ? DL.crit : DL.calm
        if level <= 0 { return DL.line.opacity(0.5) }
        return base.opacity(0.12 + Double(level) * 0.2)
    }

    private func strokeColor(_ cell: HeatmapCell?, selected: Bool, hovered: Bool) -> Color {
        if selected { return DL.ink }
        if cell == nil { return .clear }
        return DL.ink.opacity(hovered ? 0.55 : 0.18)
    }

    private func cellDetail(_ cell: HeatmapCell, metric: HeatmapMetric, targets: DayTargets) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                Text("\(Fmt.weekdayShort.string(from: cell.date)) \(Fmt.dayMonth.string(from: cell.date))")
                    .font(.dlBody.weight(.semibold))
                Spacer()
                if let q = cell.quadrant { QuadrantDot(quadrant: q) }
            }
            Text(metric.formatted(cell))
                .font(.dlCaption.weight(.semibold))
                .foregroundStyle(metric.isWarning ? DL.critText : DL.accentText)
            Divider().overlay(DL.line)
            detailRow("Mood", cell.quadrant.map { $0.title(word: cell.moodWord) } ?? "No check-in")
            detailRow("Goals", "\(cell.goals) of \(GoalKind.allCases.count)")
            detailRow("Standing", "\(cell.standingMinutes) min")
            detailRow("Breaks", "\(cell.breaks)")
            detailRow("Meetings", String(format: "%.1f h", Double(cell.meetingMinutes) / 60))
            detailRow("Stress", cell.stress.map(String.init) ?? "—")
            detailRow("Energy", cell.energy.map { "\($0) of 4" } ?? "—")
            Spacer(minLength: 0)
            Button("Open Day") { ui.dayKey = cell.dayKey; model.summaryTab = .day }
                .buttonStyle(LinkButtonStyle())
        }
        .padding(Space.sm)
        .frame(width: 210, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.dlCaption).foregroundStyle(DL.muted)
            Spacer()
            Text(value).font(.dlCaption.weight(.semibold)).lineLimit(1)
        }
    }

    // MARK: - Insights

    private func insightSection(problemPeriod: InsightPeriod, existing: Insight?) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                SectionHeader(text: "AI Insights")
                Spacer()
                Text("\(model.settings.ai.provider.shortTitle) · \(model.settings.ai.effectiveModel)")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
            if let insight = existing {
                insightCard(insight)
            } else if AIKeyState.applies(to: model) {
                AIKeyState(compact: true)
                    .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
                    .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
            } else {
                HStack(alignment: .top, spacing: Space.xs) {
                    Image(systemName: "sparkles").font(.system(size: 16)).foregroundStyle(DL.accentText)
                        .symbolPulse(while: model.aiBusy)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("No insight for this period yet")
                            .font(.dlBody.weight(.semibold))
                        Text("Find patterns across breaks, calendar load, Garmin data and journal text. Only daily aggregates and the text you allow leave the Mac.")
                            .font(.dlCaption)
                            .foregroundStyle(DL.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        Button(model.aiBusy ? "Thinking…" : "Generate Insight") {
                            model.runInsights(period: problemPeriod)
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(model.aiBusy)
                    }
                    Spacer()
                }
                .padding(Space.sm)
                .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
            }
            if let error = model.aiError {
                // A request that failed is most often the key: say what came
                // back and put the fix next to it.
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Text(error)
                        .font(.dlCaption)
                        .foregroundStyle(DL.critText)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Add Key…") { model.openSettings(tab: .ai) }
                        .buttonStyle(LinkButtonStyle())
                        .fixedSize()
                    Spacer(minLength: 0)
                }
            }
            insightComposer
        }
    }

    private var insightComposer: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack {
                SectionHeader(text: "Ask Your Own Question")
                Spacer()
                Picker("Range", selection: $ui.insightRange) {
                    ForEach(InsightRange.allCases, id: \.self) { range in
                        Text(range.rawValue).tag(range)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            if ui.question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !model.aiBusy
                && !model.settings.showDemoData {
                HStack(spacing: Space.xs) {
                    ForEach(["Lighter afternoon", "Protect deep work", "Low energy today"], id: \.self) { starter in
                        Button(starter) {
                            ask(starter)
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(model.aiBusy)
                    }
                }
            }
            HStack(spacing: Space.xs) {
                TextField("What has been draining me lately?", text: $ui.question)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, Space.xs)
                    .padding(.vertical, Space.xxs)
                    .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
                    .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
                Button(model.aiBusy ? "Thinking…" : "Ask") {
                    let question = ui.question.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !question.isEmpty else { return }
                    ask(question)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.aiBusy || ui.question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(Space.sm)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func ask(_ question: String) {
        let period: InsightPeriod
        switch ui.insightRange {
        case .week: period = .week(containing: model.now)
        case .last7: period = .lastDays(7, endingAt: model.now)
        case .last30: period = .lastDays(30, endingAt: model.now)
        }
        model.runInsights(period: period, question: question)
        ui.question = ""
    }

    /// Bold and inline code in an insight. A line that is not markdown stays plain.
    private func insightText(_ string: String) -> Text {
        if let parsed = try? AttributedString(markdown: string,
                                              options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return Text(parsed)
        }
        return Text(string)
    }

    private func insightCard(_ insight: Insight) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                Chip(text: insight.periodLabel, style: .accent, symbol: "sparkles")
                Chip(text: insight.provider, style: .plain)
                Spacer()
                Text("\(Fmt.count(insight.observations.count, "observation")) · \(Fmt.count(insight.basedOnDays.count, "day"))")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
            if let question = insight.question {
                Text(question)
                    .font(.dlCaption.weight(.semibold))
                    .foregroundStyle(DL.calm)
            }
            ForEach(Array(insight.observations.enumerated()), id: \.offset) { index, observation in
                HStack(alignment: .top, spacing: Space.xs) {
                    Text("\(index + 1)")
                        .font(.dlCaption.weight(.semibold))
                        .foregroundStyle(DL.accentInk)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(DL.accent))
                    insightText(observation)
                        .font(.dlBody)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !insight.suggestions.isEmpty {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    SectionHeader(text: "Try")
                    ForEach(insight.suggestions, id: \.self) { suggestion in
                        HStack(alignment: .top, spacing: Space.xs) {
                            Image(systemName: "arrow.right").font(.system(size: 9.5)).foregroundStyle(DL.calm)
                            insightText(suggestion).font(.dlCaption).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .padding(Space.sm)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.accentBorder, lineWidth: 1))
    }
}
