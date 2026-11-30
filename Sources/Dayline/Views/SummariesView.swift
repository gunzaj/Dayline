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
    @Published var dayKey: String = DayKey.make(Date())
    @Published var weekOffset: Int = 0
    @Published var heatMetric: HeatmapMetric = .goals
    @Published var meetingHistoryWeeks = 16
    @Published var selectedCellKey: String?
    @Published var question = ""
    @Published var insightRange: InsightRange = .last7
    // Manual session correction on the day view.
    @Published var showAddBreak = false
    @Published var addKind: BreakKind = .standingBlock
    @Published var addMinutes = 10
    @Published var addStart = Date()
    @Published var editingBreakID: String?
}

struct SummariesView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var ui = SummariesUI()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(DL.line)
            ScrollView {
                Group {
                    switch model.summaryTab {
                    case .day: dayView
                    case .week: weekView
                    case .meetings: meetingsView
                    case .year: yearView
                    }
                }
                .padding(.horizontal, 32)
                .padding(.vertical, 28)
            }
        }
        .background(DL.window)
        .onAppear {
            ui.dayKey = DayKey.make(model.now)
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Kicker(text: "Summaries and insights")
                Text("The shape of the work")
                    .font(.system(size: 26, weight: .bold))
                    .tracking(-0.4)
            }
            Spacer()
            SegmentedPicker(options: SummaryTab.allCases.map { ($0, $0.rawValue) },
                            selection: $model.summaryTab)
                .frame(width: 320)
            Button("Journal") { model.openJournal() }
                .buttonStyle(LinkButtonStyle())
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(DL.titlebar)
    }

    // MARK: - Day

    private var dayView: some View {
        let metrics = Summarizer.metrics(dayKey: ui.dayKey, state: model.state)
        let date = DayKey.date(from: ui.dayKey) ?? model.now
        let day = model.state.day(ui.dayKey)
        let targets = day?.targets ?? model.settings.targets
        let breaks = model.state.breaks(on: ui.dayKey).filter { $0.outcome != .planned }
        let checkIns = model.state.checkIns(on: ui.dayKey)
        let entries = model.state.journal(on: ui.dayKey)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                Button { shiftDay(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.plain).foregroundStyle(DL.muted)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(Fmt.weekdayLong.string(from: date)), \(Fmt.dayMonthYear.string(from: date))")
                        .font(.system(size: 20, weight: .semibold))
                    Text(daySubtitle(metrics))
                        .font(.system(size: 11.5))
                        .foregroundStyle(DL.muted)
                }
                Button { shiftDay(1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.plain).foregroundStyle(DL.muted)
                Spacer()
                if ui.dayKey != DayKey.make(model.now) {
                    Button("Today") { ui.dayKey = DayKey.make(model.now) }
                        .buttonStyle(LinkButtonStyle())
                }
                Button("Reflect") { model.openReflection(dayKey: ui.dayKey) }
                    .buttonStyle(SecondaryButtonStyle())
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                StatCard(value: Fmt.compactDuration(metrics.movedMinutes), label: "standing / walking · \(targets.standingMinutes) min target")
                StatCard(value: "\(metrics.breaksTaken)", label: "breaks · \(metrics.breaksSkipped) skipped · \(metrics.snoozes) snoozed")
                StatCard(value: "\(metrics.lunchMinutes) min", label: "lunch away · \(metrics.lunchMinutes >= targets.lunchMinutes ? "protected" : "missed")")
                StatCard(value: Fmt.compactDuration(metrics.longestSeatedMinutes), label: "longest seated stretch")
                StatCard(value: String(format: "%.1f h", metrics.meetingHours), label: "meetings")
                StatCard(value: Fmt.compactDuration(metrics.longestBackToBackMinutes), label: "longest back-to-back run")
                StatCard(value: metrics.stressAverage.map(String.init) ?? "—", label: "average stress", tint: stressTint(metrics.stressAverage))
                StatCard(value: metrics.bodyBatteryEnd.map { "\(metrics.bodyBatteryStart.map(String.init) ?? "—")→\($0)" } ?? "—",
                         label: "Body Battery", tint: DL.calm)
            }

            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Eyebrow(text: "Stress and Body Battery")
                        Spacer()
                        if let mood = metrics.moodWord { Chip(text: mood, style: .accent) }
                    }
                    DayCurveChart(samples: model.state.healthSamples.filter { DayKey.make($0.at) == ui.dayKey },
                                  breaks: breaks,
                                  start: day?.start ?? date.adding(minutes: 9 * 60),
                                  end: day?.end ?? date.adding(minutes: 17 * 60 + 30))
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))

                VStack(alignment: .leading, spacing: 8) {
                    Eyebrow(text: "Daily goals")
                    GoalRows(metrics: metrics, targets: targets)
                    Divider().overlay(DL.line)
                    HStack(spacing: 5) {
                        Text("\(metrics.goalsHit) of 5").font(.system(size: 12, weight: .semibold))
                        Text("goals hit").font(.system(size: 11)).foregroundStyle(DL.muted)
                    }
                }
                .padding(12)
                .frame(width: 250, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
            }

            HStack(alignment: .top, spacing: 10) {
                breaksCard(breaks)
                checkInsCard(checkIns)
            }

            if !entries.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow(text: "Journal")
                    ForEach(entries) { entry in
                        HStack(alignment: .top, spacing: 8) {
                            Text(Fmt.time.string(from: entry.at))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(DL.muted)
                                .frame(width: 38, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.promptAnswers.isEmpty ? entry.text : (entry.promptAnswers.first?.answer ?? entry.text))
                                    .font(.system(size: 12))
                                    .lineLimit(3)
                                if entry.kind == .reflection {
                                    Text("End-of-day reflection").font(.system(size: 9.5)).foregroundStyle(DL.muted)
                                }
                            }
                            Spacer()
                        }
                        .padding(9)
                        .background(RoundedRectangle(cornerRadius: 8).fill(DL.panel))
                    }
                }
            }
        }
    }

    private func daySubtitle(_ metrics: DayMetrics) -> String {
        if metrics.isOff { return "Day off. Streaks paused." }
        if !metrics.hasData { return "No data for this day yet." }
        if let q = metrics.quadrant, let word = metrics.moodWord {
            return "\(q.name) · \(word)"
        }
        return "\(metrics.checkInCount) check-in\(metrics.checkInCount == 1 ? "" : "s")"
    }

    private func breaksCard(_ breaks: [BreakEvent]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Eyebrow(text: "Breaks and reasons")
                Spacer()
                Text("\(breaks.filter { $0.outcome == .done }.count) done")
                    .font(.system(size: 10.5))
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
                Text("No breaks recorded.").font(.system(size: 11)).foregroundStyle(DL.muted)
            } else {
                ForEach(breaks.sorted { ($0.startedAt ?? $0.plannedAt) < ($1.startedAt ?? $1.plannedAt) }) { brk in
                    HStack(spacing: 7) {
                        Text(Fmt.time.string(from: brk.startedAt ?? brk.plannedAt))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(DL.muted)
                        Image(systemName: brk.outcome == .done ? "checkmark.circle.fill" : (brk.outcome == .skipped ? "xmark.circle" : "zzz.circle"))
                            .font(.system(size: 10))
                            .foregroundStyle(brk.outcome == .done ? DL.calm : DL.muted)
                        Text(brk.displayTitle)
                            .font(.system(size: 11.5))
                        if brk.minutes > 0 {
                            Text("\(brk.minutes)m").font(.system(size: 10)).foregroundStyle(DL.muted)
                        }
                        Spacer()
                        if let reason = brk.skipReason {
                            Chip(text: reason.rawValue, style: .warn)
                        } else if brk.outcome == .snoozed {
                            Chip(text: "Snoozed", style: .plain)
                        } else if brk.verifiedBy == .auto {
                            Chip(text: "Auto", style: .plain)
                        }
                        Button {
                            ui.editingBreakID = ui.editingBreakID == brk.id ? nil : brk.id
                            ui.addMinutes = brk.minutes
                        } label: {
                            Image(systemName: "pencil").font(.system(size: 9))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(DL.muted)
                        .help("Edit or delete this session")
                        .accessibilityLabel("Edit session")
                    }
                    if ui.editingBreakID == brk.id {
                        HStack(spacing: 8) {
                            Stepper("Minutes: \(brk.minutes)", value: Binding(
                                get: { ui.addMinutes },
                                set: { next in
                                    ui.addMinutes = next
                                    model.updateBreak(id: brk.id, minutes: next)
                                }), in: 1...240)
                                .fixedSize()
                            Button("Delete", role: .destructive) {
                                model.deleteBreak(id: brk.id)
                                ui.editingBreakID = nil
                            }
                            .buttonStyle(LinkButtonStyle())
                            .foregroundStyle(DL.crit)
                            Spacer()
                        }
                        .padding(.leading, 44)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private var addBreakEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker("", selection: $ui.addKind) {
                    ForEach(BreakKind.allCases.filter { $0 != .custom }) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .labelsHidden()
                .frame(width: 150)
                Stepper("\(ui.addMinutes) min", value: $ui.addMinutes, in: 1...240)
                    .fixedSize()
            }
            HStack(spacing: 8) {
                DatePicker("", selection: $ui.addStart, displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
                    .datePickerStyle(.compact)
                Button("Add session") {
                    model.addManualBreak(dayKey: ui.dayKey, kind: ui.addKind,
                                         startedAt: ui.addStart, minutes: ui.addMinutes)
                    ui.showAddBreak = false
                }
                .buttonStyle(PrimaryButtonStyle())
                Spacer()
            }
            Text("Use this to correct a forgotten session. It is marked manual and counted once.")
                .font(.system(size: 10))
                .foregroundStyle(DL.muted)
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 8).fill(DL.field))
    }

    private func checkInsCard(_ checkIns: [CheckIn]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow(text: "Mood and energy")
            if checkIns.isEmpty {
                Text("No check-ins.").font(.system(size: 11)).foregroundStyle(DL.muted)
            }
            ForEach(checkIns) { checkIn in
                HStack(spacing: 7) {
                    QuadrantDot(quadrant: checkIn.quadrant)
                    Text(checkIn.word).font(.system(size: 12, weight: .medium))
                    Text("E\(checkIn.energy) · P\(checkIn.mood)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(DL.muted)
                    Spacer()
                    Text(Fmt.time.string(from: checkIn.at))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(DL.muted)
                }
            }
        }
        .padding(12)
        .frame(width: 270, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func stressTint(_ stress: Int?) -> Color {
        guard let stress else { return DL.ink }
        if stress >= model.settings.garmin.stressHigh { return DL.crit }
        if stress >= model.settings.garmin.stressHigh - 15 { return DL.warn }
        return DL.calm
    }

    private func shiftDay(_ offset: Int) {
        let date = (DayKey.date(from: ui.dayKey) ?? model.now).adding(days: offset)
        ui.dayKey = DayKey.make(date)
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
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Button { ui.weekOffset -= 1 } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.plain).foregroundStyle(DL.muted)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Week of \(Fmt.dayMonth.string(from: monday))")
                        .font(.system(size: 20, weight: .semibold))
                    Text("\(worked.count) workday\(worked.count == 1 ? "" : "s") with data · \(goalsHit) of \(goalsPossible) goals hit")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DL.muted)
                }
                Button { ui.weekOffset += 1 } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.plain).foregroundStyle(DL.muted)
                Spacer()
                if ui.weekOffset != 0 {
                    Button("This week") { ui.weekOffset = 0 }
                        .buttonStyle(LinkButtonStyle())
                }
                Button("Export journal") { model.exportJournal() }
                    .buttonStyle(SecondaryButtonStyle())
            }

            HStack(spacing: 8) {
                StatCard(value: Fmt.compactDuration(totalMoved), label: "standing / walking all week")
                StatCard(value: "\(totalBreaks)", label: "breaks taken")
                StatCard(value: String(format: "%.1f h", Double(totalMeetings) / 60), label: "meetings")
                StatCard(value: "\(goalsHit)/\(goalsPossible)", label: "goals hit")
            }

            weekTable(week, targets: targets)

            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Eyebrow(text: "Standing and walking")
                        Spacer()
                        Text("target \(targets.standingMinutes) min").font(.system(size: 10)).foregroundStyle(DL.muted)
                    }
                    WeekBars(days: week.days, target: targets.standingMinutes)
                }
                .padding(12)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))

                VStack(alignment: .leading, spacing: 7) {
                    Eyebrow(text: "Mood and energy")
                    ForEach(week.days) { day in
                        HStack(spacing: 6) {
                            Text(Fmt.weekdayShort.string(from: day.date))
                                .font(.system(size: 10.5, weight: .medium))
                                .frame(width: 28, alignment: .leading)
                            if let q = day.quadrant {
                                QuadrantDot(quadrant: q)
                                Text(day.moodWord ?? q.shortName)
                                    .font(.system(size: 11))
                                Spacer()
                                Text("E\(day.energy ?? 0) · P\(day.mood ?? 0)")
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(DL.muted)
                            } else {
                                Text(day.isOff ? "Day off" : "No check-in")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(DL.muted)
                                Spacer()
                            }
                        }
                    }
                }
                .padding(12)
                .frame(width: 280)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
            }

            streaksRow(week.streaks)
            insightSection(problemPeriod: InsightPeriod.week(containing: monday), existing: insight)
        }
    }

    private func weekTable(_ week: WeekSummary, targets: DayTargets) -> some View {
        VStack(spacing: 0) {
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    Text("")
                        .frame(width: 108, alignment: .leading)
                    ForEach(week.days) { day in
                        VStack(spacing: 1) {
                            Text(Fmt.weekdayShort.string(from: day.date))
                                .font(.system(size: 11, weight: .semibold))
                            Text(Fmt.dayMonth.string(from: day.date))
                                .font(.system(size: 9.5))
                                .foregroundStyle(DL.muted)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.bottom, 6)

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
                        .font(.system(size: 10.5))
                        .foregroundStyle(DL.muted)
                        .frame(width: 108, alignment: .leading)
                        .padding(.vertical, 5)
                    ForEach(week.days) { day in
                        GoalDots(metrics: day)
                            .frame(maxWidth: .infinity)
                    }
                }
                GridRow {
                    Text("Mood")
                        .font(.system(size: 10.5))
                        .foregroundStyle(DL.muted)
                        .frame(width: 108, alignment: .leading)
                        .padding(.vertical, 5)
                    ForEach(week.days) { day in
                        HStack(spacing: 4) {
                            if let q = day.quadrant {
                                QuadrantDot(quadrant: q)
                                Text(day.moodWord ?? "")
                                    .font(.system(size: 10.5))
                            } else {
                                Text("—").font(.system(size: 10.5)).foregroundStyle(DL.muted)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func tableRow(_ label: String, _ days: [DayMetrics], width: CGFloat,
                          value: @escaping (DayMetrics) -> String) -> some View {
        GridRow {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(DL.muted)
                .frame(width: width, alignment: .leading)
                .padding(.vertical, 3)
            ForEach(days) { day in
                Text(value(day))
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(day.hasData ? DL.ink : DL.muted.opacity(0.6))
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func streaksRow(_ streaks: [Streak]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Eyebrow(text: "Streaks")
            HStack(spacing: 8) {
                ForEach(streaks) { streak in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 5) {
                            Image(systemName: streak.goal.symbol)
                                .font(.system(size: 10))
                                .foregroundStyle(streak.current > 0 ? DL.calm : DL.muted)
                            Text("\(streak.current)")
                                .font(.system(size: 20, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(streak.current > 0 ? DL.ink : DL.muted)
                            Text(streak.current == 1 ? "day" : "days")
                                .font(.system(size: 10))
                                .foregroundStyle(DL.muted)
                        }
                        Text(streak.goal.shortTitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(DL.muted)
                        HStack(spacing: 3) {
                            ForEach(Array(streak.recent.enumerated()), id: \.offset) { _, hit in
                                Circle()
                                    .fill(hit ? DL.calm : DL.line)
                                    .frame(width: 5, height: 5)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
                }
            }
        }
    }

    // MARK: - Meetings

    private var meetingsView: some View {
        let analysis = model.meetingAnalysis ?? Meetings.analyze(state: model.state, now: model.now)
        let current = analysis.current
        let settings = model.settings
        let limitMinutes = max(1, settings.meetingWarningHours) * 60
        return VStack(alignment: .leading, spacing: 16) {
            meetingsHeader(analysis)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4),
                      spacing: 8) {
                StatCard(value: "\(current.acceptedMeetings)",
                         label: "accepted meetings · \(current.tentativeMeetings) tentative",
                         tint: DL.accent)
                StatCard(value: String(format: "%.1f h", current.occupiedHours),
                         label: "occupied hours · overlaps counted once")
                StatCard(value: "\(Int(current.loadPercent.rounded()))%",
                         label: "projected load · 40 h week",
                         tint: meetingLoadTint(current.loadPercent, settings: settings))
                StatCard(value: "\(current.conflictCount)",
                         label: "conflicts · \(Fmt.compactDuration(current.conflictMinutes)) double-booked",
                         tint: current.conflictCount > 0 ? DL.warn : DL.ink)
            }

            HStack(alignment: .top, spacing: 10) {
                meetingComparisonCard(analysis)
                meetingNextCard(analysis)
            }

            meetingDaysCard(current)

            meetingHistoryCard(analysis.history, limitMinutes: limitMinutes)

            HStack(alignment: .top, spacing: 10) {
                meetingExceptionsCard(current)
                detectedCallsCard(current)
            }
        }
    }

    private func meetingsHeader(_ analysis: MeetingAnalysis) -> some View {
        let week = analysis.current
        let settings = model.settings
        let over = week.occupiedMinutes > max(1, settings.meetingWarningHours) * 60
            || week.loadPercent > Double(max(1, settings.meetingWarningLoadPercent))
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Week of \(Fmt.dayMonthYear.string(from: week.weekStart))")
                    .font(.system(size: 20, weight: .semibold))
                Text("Monday to Friday · meetings with other participants only · detected calls replace the scheduled block")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DL.muted)
            }
            Spacer()
            if week.hasData {
                Chip(text: over ? "Heavy week" : "Within limits", style: over ? .warn : .calm)
            } else {
                Chip(text: "No meetings", style: .plain)
            }
        }
    }

    private func meetingLoadTint(_ percent: Double, settings: AppSettings) -> Color {
        let limit = Double(max(1, settings.meetingWarningLoadPercent))
        if percent >= limit { return DL.warn }
        if percent >= limit * 0.75 { return DL.accent }
        return DL.calm
    }

    private func meetingComparisonCard(_ analysis: MeetingAnalysis) -> some View {
        let comparison = analysis.comparison
        let chipStyle: ChipStyle = comparison.isIncrease ? .warn
            : (comparison.isFlat ? .plain : .calm)
        let symbol = comparison.isFlat ? "equal"
            : (comparison.isIncrease ? "arrow.up.right" : "arrow.down.right")
        let detail: String
        if comparison.completedWeekdays == 0 {
            detail = analysis.last.hasData
                ? String(format: "Last week totalled %.1f h over five days. Today never skews the comparison.",
                         analysis.last.occupiedHours)
                : "Last week had no meetings either. Today never skews the comparison."
        } else {
            let days = "\(comparison.completedWeekdays) completed weekday"
                + (comparison.completedWeekdays == 1 ? "" : "s")
            let current = String(format: "%.1f h", Double(comparison.currentMinutes) / 60)
            let previous = comparison.hasPrevious
                ? String(format: "%.1f h", Double(comparison.previousMinutes) / 60)
                : "no meetings"
            detail = "\(days): \(current) this week vs \(previous) on the same days last week."
        }
        return VStack(alignment: .leading, spacing: 7) {
            Eyebrow(text: "This week vs last week")
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(comparison.completedWeekdays > 0
                     ? String(format: "%.1f h", Double(comparison.currentMinutes) / 60) : "—")
                    .font(.system(size: 24, weight: .semibold))
                    .monospacedDigit()
                if comparison.hasComparison {
                    Chip(text: comparison.isFlat ? "Flat" : String(format: "%@%.0f%%",
                                                                   comparison.isIncrease ? "+" : "−",
                                                                   abs(comparison.percentChange ?? 0)),
                         style: chipStyle, symbol: symbol)
                }
            }
            Text(comparison.summary)
                .font(.system(size: 11.5))
                .foregroundStyle(DL.muted)
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .font(.system(size: 10))
                .foregroundStyle(DL.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func meetingNextCard(_ analysis: MeetingAnalysis) -> some View {
        let next = analysis.next
        let warning = analysis.warning
        let settings = model.settings
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Eyebrow(text: "Next week")
                Spacer()
                if !next.hasData {
                    Chip(text: "No events yet", style: .plain)
                } else if warning != nil {
                    Chip(text: "Over the limit", style: .warn, symbol: "exclamationmark.triangle.fill")
                } else {
                    Chip(text: "Clear", style: .calm)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(String(format: "%.1f h", next.occupiedHours))
                    .font(.system(size: 24, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(warning == nil ? DL.ink : DL.warn)
                Text("\(next.acceptedMeetings) accepted · \(next.tentativeMeetings) tentative")
                    .font(.system(size: 11))
                    .foregroundStyle(DL.muted)
            }
            Text("\(Int(next.loadPercent.rounded()))% of a 40-hour week · \(next.conflictCount) conflict\(next.conflictCount == 1 ? "" : "s")")
                .font(.system(size: 11.5))
                .foregroundStyle(DL.muted)
            Divider().overlay(DL.line)
            if !next.hasData {
                Text("No meetings on next week's calendar yet.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(DL.muted)
            } else if let warning {
                Text(warning.message)
                    .font(.system(size: 11))
                    .foregroundStyle(DL.warn)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Warns above \(max(1, settings.meetingWarningHours)) h or \(max(1, settings.meetingWarningLoadPercent))% of the week.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(DL.muted)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(warning == nil ? DL.panel : DL.warnSoft))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(warning == nil ? DL.line : DL.warn.opacity(0.55), lineWidth: 1))
    }

    private func meetingDaysCard(_ week: MeetingWeekStats) -> some View {
        let today = DayKey.make(model.now)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Eyebrow(text: "This week by day")
                Spacer()
                Text("occupied hours")
                    .font(.system(size: 10))
                    .foregroundStyle(DL.muted)
            }
            HStack(spacing: 8) {
                ForEach(week.days) { day in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(Fmt.weekdayShort.string(from: day.date))
                                .font(.system(size: 11, weight: .semibold))
                            Spacer()
                            Text(Fmt.dayMonth.string(from: day.date))
                                .font(.system(size: 9))
                                .foregroundStyle(DL.muted)
                        }
                        Text(day.occupiedMinutes > 0
                             ? String(format: "%.1f h", Double(day.occupiedMinutes) / 60) : "—")
                            .font(.system(size: 18, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(day.conflictCount > 0 ? DL.warn : DL.ink)
                        Text("\(day.acceptedMeetings) accepted")
                            .font(.system(size: 10))
                            .foregroundStyle(DL.muted)
                        if day.tentativeMeetings > 0 {
                            Text("+\(day.tentativeMeetings) tentative")
                                .font(.system(size: 9.5))
                                .foregroundStyle(DL.muted)
                        }
                        if day.adHocMinutes > 0 {
                            Text("\(Fmt.compactDuration(day.adHocMinutes)) ad-hoc")
                                .font(.system(size: 9.5))
                                .foregroundStyle(DL.muted)
                        }
                        if day.conflictCount > 0 {
                            Chip(text: "\(day.conflictCount) conflict\(day.conflictCount == 1 ? "" : "s")",
                                 style: .warn)
                        }
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(day.dayKey == today ? DL.accentSoft : DL.field))
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func meetingHistoryCard(_ allWeeks: [MeetingWeekStats], limitMinutes: Int) -> some View {
        let weeks = Array(allWeeks.suffix(ui.meetingHistoryWeeks))
        let withData = weeks.filter(\.hasData)
        let average = withData.isEmpty ? 0
            : withData.reduce(0) { $0 + $1.occupiedMinutes } / withData.count
        let heaviest = withData.map(\.occupiedMinutes).max() ?? 0
        let overLimit = withData.filter { $0.occupiedMinutes > limitMinutes }.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Eyebrow(text: "Weekly history")
                Spacer()
                Text("\(weeks.count) completed weeks · dashed line at \(limitMinutes / 60) h")
                    .font(.system(size: 10))
                    .foregroundStyle(DL.muted)
                SegmentedPicker(options: [(12, "12"), (26, "26"), (52, "52")],
                                selection: $ui.meetingHistoryWeeks)
                    .frame(width: 132)
            }
            if weeks.isEmpty {
                Text("No completed weeks yet.")
                    .font(.system(size: 11))
                    .foregroundStyle(DL.muted)
            } else {
                MeetingWeekBars(weeks: weeks, limitMinutes: limitMinutes)
            }
            HStack(spacing: 0) {
                historyStat(value: Fmt.compactDuration(average), label: "average week")
                historyStat(value: Fmt.compactDuration(heaviest), label: "heaviest week")
                historyStat(value: "\(overLimit)", label: "weeks over the limit")
                historyStat(value: "\(withData.count)", label: "weeks with data")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func historyStat(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(DL.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func meetingExceptionsCard(_ week: MeetingWeekStats) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Eyebrow(text: "Exceptions")
                Spacer()
                Text("\(week.exceptions.count) left out")
                    .font(.system(size: 10))
                    .foregroundStyle(DL.muted)
            }
            if week.exceptions.isEmpty {
                Text("No solo blocks, declined or cancelled events this week.")
                    .font(.system(size: 11))
                    .foregroundStyle(DL.muted)
            } else {
                ForEach(week.exceptions.prefix(10)) { exception in
                    HStack(spacing: 7) {
                        Image(systemName: exception.reason.symbol)
                            .font(.system(size: 10))
                            .foregroundStyle(DL.muted)
                            .frame(width: 14)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(exception.title)
                                .font(.system(size: 11.5))
                                .lineLimit(1)
                            Text("\(Fmt.weekdayShort.string(from: exception.start)) \(Fmt.time.string(from: exception.start)) · \(exception.minutes) min")
                                .font(.system(size: 9.5))
                                .foregroundStyle(DL.muted)
                        }
                        Spacer()
                        Chip(text: exception.reason.title, style: .plain)
                    }
                }
            }
            Text("Solo blocks never count. All-day, free, declined, cancelled and unanswered events are left out too.")
                .font(.system(size: 10))
                .foregroundStyle(DL.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func detectedCallsCard(_ week: MeetingWeekStats) -> some View {
        let end = Meetings.weekEnd(for: week.weekStart)
        var calls = model.state.talkSessions
            .filter { $0.end > week.weekStart && $0.start < end }
        if let active = model.state.activeTalkSession, active.start < end {
            calls.append(active)
        }
        calls.sort { $0.start < $1.start }
        let enabled = model.settings.meetingCountDetectedCalls
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Eyebrow(text: "Detected calls")
                Spacer()
                Text(String(format: "%.1f h camera/mic · %.1f h ad-hoc",
                            week.actualTalkHours, week.adHocHours))
                    .font(.system(size: 10))
                    .foregroundStyle(DL.muted)
            }
            if !enabled {
                Text("Call detection is off. Turn it on in Settings → Calendar.")
                    .font(.system(size: 11))
                    .foregroundStyle(DL.muted)
            } else if calls.isEmpty {
                Text("No calls detected this week.")
                    .font(.system(size: 11))
                    .foregroundStyle(DL.muted)
            } else {
                ForEach(calls.suffix(8)) { call in
                    HStack(spacing: 7) {
                        Image(systemName: call.usedCamera ? "video.fill" : "mic.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(DL.accent)
                            .frame(width: 14)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(call.appName)
                                .font(.system(size: 11.5))
                                .lineLimit(1)
                            Text("\(Fmt.weekdayShort.string(from: call.start)) \(Fmt.time.string(from: call.start)) · \(Fmt.time.string(from: call.end))")
                                .font(.system(size: 9.5))
                                .foregroundStyle(DL.muted)
                        }
                        Spacer()
                        Text(Fmt.compactDuration(call.minutes))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(DL.ink)
                    }
                }
            }
            Text("A detected call replaces the scheduled block when it overlaps a calendar meeting. Everything else counts as an ad-hoc call.")
                .font(.system(size: 10))
                .foregroundStyle(DL.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    // MARK: - Year

    private var yearView: some View {
        let heatmap = Summarizer.heatmap(state: model.state, endingAt: model.now)
        let selected = heatmap.allCells.first { $0.dayKey == ui.selectedCellKey }
            ?? heatmap.allCells.last { $0.hasData }
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Last 12 months")
                        .font(.system(size: 20, weight: .semibold))
                    Text("\(heatmap.dataCells.count) workdays · \(Fmt.dayMonthYear.string(from: heatmap.start)) to \(Fmt.dayMonthYear.string(from: heatmap.end))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DL.muted)
                }
                Spacer()
                SegmentedPicker(options: HeatmapMetric.allCases.map { ($0, $0.shortTitle) },
                                selection: $ui.heatMetric)
                    .frame(width: 390)
            }

            HStack(alignment: .top, spacing: 12) {
                heatmapGrid(heatmap, targets: heatmap.targets)
                if let cell = selected {
                    cellDetail(cell, metric: ui.heatMetric, targets: heatmap.targets)
                }
            }

            HStack(spacing: 8) {
                ForEach(Array(heatmap.stats(for: ui.heatMetric).enumerated()), id: \.offset) { _, stat in
                    StatCard(value: stat.value, label: stat.label)
                }
            }

            NoticeCard(title: "Pattern",
                       message: heatmap.pattern(for: ui.heatMetric),
                       tint: ui.heatMetric.isWarning ? DL.warn : DL.accent,
                       background: ui.heatMetric.isWarning ? DL.warnSoft : DL.accentSoft)

            HStack(spacing: 6) {
                Text(ui.heatMetric.lowLabel).font(.system(size: 9.5)).foregroundStyle(DL.muted)
                ForEach(0...4, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(cellColor(level: level, metric: ui.heatMetric, quadrant: nil))
                        .frame(width: 12, height: 12)
                }
                Text(ui.heatMetric.highLabel).font(.system(size: 9.5)).foregroundStyle(DL.muted)
                Spacer()
                RoundedRectangle(cornerRadius: 2)
                    .strokeBorder(DL.muted.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    .frame(width: 12, height: 12)
                Text("day off").font(.system(size: 9.5)).foregroundStyle(DL.muted)
            }

            let period = InsightPeriod.lastDays(365, endingAt: model.now)
            insightSection(problemPeriod: period, existing: model.latestInsight(period: period))
        }
    }

    private func heatmapGrid(_ heatmap: Heatmap, targets: DayTargets) -> some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .trailing, spacing: 2) {
                ForEach(["Mon", "Tue", "Wed", "Thu", "Fri"], id: \.self) { day in
                    Text(day)
                        .font(.system(size: 8.5))
                        .foregroundStyle(DL.muted)
                        .frame(height: 12)
                }
            }
            .padding(.top, 14)

            VStack(alignment: .leading, spacing: 2) {
                ZStack(alignment: .bottomLeading) {
                    Color.clear.frame(height: 12)
                    ForEach(heatmap.months) { month in
                        Text(month.label)
                            .font(.system(size: 8.5))
                            .foregroundStyle(DL.muted)
                            .fixedSize()
                            .offset(x: CGFloat(month.index) * 13)
                    }
                }
                .frame(height: 12, alignment: .bottomLeading)

                HStack(alignment: .top, spacing: 2) {
                    ForEach(heatmap.weeks) { week in
                        VStack(spacing: 2) {
                            ForEach(0..<5, id: \.self) { index in
                                cellView(week.cells[index], metric: ui.heatMetric, targets: targets)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func cellView(_ cell: HeatmapCell?, metric: HeatmapMetric, targets: DayTargets) -> some View {
        let selected = cell?.dayKey == ui.selectedCellKey
        return Button {
            if let cell { ui.selectedCellKey = cell.dayKey }
        } label: {
            RoundedRectangle(cornerRadius: 2.5)
                .fill(cell.map { cellFill($0, metric: metric, targets: targets) } ?? Color.clear)
                .overlay(
                    RoundedRectangle(cornerRadius: 2.5)
                        .strokeBorder(strokeColor(cell, selected: selected),
                                      style: StrokeStyle(lineWidth: selected ? 1.6 : 0.8,
                                                         dash: cell?.isOff == true ? [2, 1.5] : []))
                )
                .frame(width: 11, height: 11)
        }
        .buttonStyle(.plain)
        .help(cell.map { "\(Fmt.dayMonth.string(from: $0.date)) · \(metric.formatted($0))" } ?? "No data")
    }

    private func cellFill(_ cell: HeatmapCell, metric: HeatmapMetric, targets: DayTargets) -> Color {
        guard cell.hasData, !cell.isOff else { return DL.line.opacity(0.25) }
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
        let base = metric.isWarning ? DL.crit : DL.accent
        if level <= 0 { return DL.line.opacity(0.5) }
        return base.opacity(0.12 + Double(level) * 0.2)
    }

    private func strokeColor(_ cell: HeatmapCell?, selected: Bool) -> Color {
        if selected { return DL.ink }
        if cell == nil { return .clear }
        return DL.line.opacity(0.5)
    }

    private func cellDetail(_ cell: HeatmapCell, metric: HeatmapMetric, targets: DayTargets) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("\(Fmt.weekdayShort.string(from: cell.date)) \(Fmt.dayMonth.string(from: cell.date))")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if let q = cell.quadrant { QuadrantDot(quadrant: q) }
            }
            Text(metric.formatted(cell))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(metric.isWarning ? DL.crit : DL.accent)
            Divider().overlay(DL.line)
            detailRow("Mood", cell.moodWord.map { "\($0) · \(cell.quadrant?.name ?? "")" } ?? "No check-in")
            detailRow("Goals", "\(cell.goals) of 5")
            detailRow("Standing", "\(cell.standingMinutes) min")
            detailRow("Breaks", "\(cell.breaks)")
            detailRow("Meetings", String(format: "%.1f h", Double(cell.meetingMinutes) / 60))
            detailRow("Stress", cell.stress.map(String.init) ?? "—")
            detailRow("Energy", cell.energy.map { "\($0) of 4" } ?? "—")
            Spacer(minLength: 0)
            Button("Open day") { ui.dayKey = cell.dayKey; model.summaryTab = .day }
                .buttonStyle(LinkButtonStyle())
        }
        .padding(12)
        .frame(width: 210, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.system(size: 10.5)).foregroundStyle(DL.muted)
            Spacer()
            Text(value).font(.system(size: 10.5, weight: .medium)).lineLimit(1)
        }
    }

    // MARK: - Insights

    private func insightSection(problemPeriod: InsightPeriod, existing: Insight?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Eyebrow(text: "AI insights")
                Spacer()
                Text("\(model.settings.ai.provider.shortTitle) · \(model.settings.ai.effectiveModel)")
                    .font(.system(size: 10))
                    .foregroundStyle(DL.muted)
            }
            if let insight = existing {
                insightCard(insight)
            } else {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "sparkles").font(.system(size: 16)).foregroundStyle(DL.accent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("No insight for this period yet")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("Find patterns across breaks, calendar load, Garmin data and journal text. Only daily aggregates and the text you allow leave the Mac.")
                            .font(.system(size: 11))
                            .foregroundStyle(DL.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        Button(model.aiBusy ? "Thinking…" : "Generate insight") {
                            model.runInsights(period: problemPeriod)
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(model.aiBusy)
                    }
                    Spacer()
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
            }
            if let error = model.aiError {
                Text(error).font(.system(size: 11)).foregroundStyle(DL.crit)
            }
            insightComposer
        }
    }

    private var insightComposer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Eyebrow(text: "Ask your own question")
                Spacer()
                SegmentedPicker(options: InsightRange.allCases.map { ($0, $0.rawValue) },
                                selection: $ui.insightRange)
                    .frame(width: 340)
            }
            HStack(spacing: 8) {
                TextField("What has been draining me lately?", text: $ui.question)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DL.field))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
                Button(model.aiBusy ? "Thinking…" : "Ask") {
                    let period: InsightPeriod
                    switch ui.insightRange {
                    case .week: period = .week(containing: model.now)
                    case .last7: period = .lastDays(7, endingAt: model.now)
                    case .last30: period = .lastDays(30, endingAt: model.now)
                    }
                    model.runInsights(period: period, question: ui.question)
                    ui.question = ""
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.aiBusy)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func insightCard(_ insight: Insight) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Chip(text: insight.periodLabel, style: .accent, symbol: "sparkles")
                Chip(text: insight.provider, style: .plain)
                Spacer()
                Text("\(insight.observations.count) observations · \(insight.basedOnDays.count) days")
                    .font(.system(size: 10))
                    .foregroundStyle(DL.muted)
            }
            if let question = insight.question {
                Text(question)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(DL.calm)
            }
            ForEach(Array(insight.observations.enumerated()), id: \.offset) { index, observation in
                HStack(alignment: .top, spacing: 7) {
                    Text("\(index + 1)")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(DL.accentInk)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(DL.accent))
                    Text(observation)
                        .font(.system(size: 12))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !insight.suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Eyebrow(text: "Try")
                    ForEach(insight.suggestions, id: \.self) { suggestion in
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "arrow.right").font(.system(size: 9)).foregroundStyle(DL.calm)
                            Text(suggestion).font(.system(size: 11.5)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.accentBorder, lineWidth: 1))
    }
}
