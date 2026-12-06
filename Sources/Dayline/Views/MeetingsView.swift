import DaylineCore
import SwiftUI

@MainActor
final class MeetingsUI: ObservableObject {
    /// Survives switching sidebar sections, so the history range stays put.
    static let shared = MeetingsUI()

    @Published var meetingHistoryWeeks = 16
}

/// Meeting load for the current week: comparison, next week, history and the
/// exceptions that were left out.
struct MeetingsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var ui = MeetingsUI.shared

    var body: some View {
        let analysis = model.meetingAnalysis ?? Meetings.analyze(state: model.state, now: model.now)
        let current = analysis.current
        let settings = model.settings
        let limitMinutes = max(1, settings.meetingWarningHours) * 60
        return ScrollView {
            VStack(alignment: .leading, spacing: Space.md) {
                header(analysis)
                if CalendarAccessState.applies(to: model) {
                    DlCard { CalendarAccessState() }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.xs), count: 4),
                          spacing: Space.xs) {
                    StatCard(value: "\(current.meetingCount)",
                             label: "scheduled meetings · \(current.acceptedMeetings) accepted · \(current.tentativeMeetings) tentative · \(current.noResponseMeetings) unanswered",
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

                HStack(alignment: .top, spacing: Space.xs) {
                    meetingComparisonCard(analysis)
                    meetingNextCard(analysis)
                }

                if analysis.warning != nil,
                   let trim = Meetings.trimPlan(weekStart: analysis.next.weekStart,
                                                events: model.state.calendarSnapshots.values.flatMap { $0 },
                                                settings: settings) {
                    meetingTrimCard(trim)
                }

                meetingDaysCard(current)

                meetingHistoryCard(analysis.history, limitMinutes: limitMinutes)

                HStack(alignment: .top, spacing: Space.xs) {
                    meetingExceptionsCard(current)
                    detectedCallsCard(current)
                }
            }
            .padding(.horizontal, Space.xl)
            .padding(.vertical, Space.lg)
            .frame(maxWidth: 1040, alignment: .leading)
        }
        .background(DL.window)
    }

    private func header(_ analysis: MeetingAnalysis) -> some View {
        let week = analysis.current
        let settings = model.settings
        let over = week.occupiedMinutes > max(1, settings.meetingWarningHours) * 60
            || week.loadPercent > Double(max(1, settings.meetingWarningLoadPercent))
        return HStack(alignment: .bottom, spacing: Space.sm) {
            PageHeader(title: "Week of \(Fmt.dayMonthYear.string(from: week.weekStart))",
                       subtitle: "Configured workdays · meetings with other participants only · detected calls replace the scheduled block")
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
                ? String(format: "Last week totalled %.1f h over %d days. Today never skews the comparison.",
                         analysis.last.occupiedHours, max(1, analysis.last.days.count))
                : "Last week had no meetings either. Today never skews the comparison."
        } else {
            let days = "\(comparison.completedWeekdays) completed workday"
                + (comparison.completedWeekdays == 1 ? "" : "s")
            let current = String(format: "%.1f h", Double(comparison.currentMinutes) / 60)
            let previous = comparison.hasPrevious
                ? String(format: "%.1f h", Double(comparison.previousMinutes) / 60)
                : "no meetings"
            detail = "\(days): \(current) this week vs \(previous) on the same days last week."
        }
        return VStack(alignment: .leading, spacing: Space.xs) {
            SectionHeader(text: "This Week vs Last Week")
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text(comparison.completedWeekdays > 0
                     ? String(format: "%.1f h", Double(comparison.currentMinutes) / 60) : "—")
                    .font(.dlTitle)
                    .monospacedDigit()
                if comparison.hasComparison {
                    Chip(text: comparison.isFlat ? "Flat" : String(format: "%@%.0f%%",
                                                                   comparison.isIncrease ? "+" : "−",
                                                                   abs(comparison.percentChange ?? 0)),
                         style: chipStyle, symbol: symbol)
                }
            }
            Text(comparison.summary)
                .font(.dlCaption)
                .foregroundStyle(DL.muted)
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .font(.dlCaption)
                .foregroundStyle(DL.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func meetingNextCard(_ analysis: MeetingAnalysis) -> some View {
        let next = analysis.next
        let warning = analysis.warning
        let settings = model.settings
        return VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                SectionHeader(text: "Next Week")
                Spacer()
                if !next.hasData {
                    Chip(text: "No events yet", style: .plain)
                } else if warning != nil {
                    Chip(text: "Over the limit", style: .warn, symbol: "exclamationmark.triangle.fill")
                } else {
                    Chip(text: "Clear", style: .calm)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text(String(format: "%.1f h", next.occupiedHours))
                    .font(.dlTitle)
                    .monospacedDigit()
                    .foregroundStyle(warning == nil ? DL.ink : DL.warn)
                Text("\(next.acceptedMeetings) accepted · \(next.tentativeMeetings) tentative · \(next.noResponseMeetings) unanswered")
                    .font(.dlCaption)
                    .foregroundStyle(warning == nil ? DL.muted : DL.warnSecondary)
            }
            Text("\(Int(next.loadPercent.rounded()))% of a 40-hour week · \(next.conflictCount) conflict\(next.conflictCount == 1 ? "" : "s")")
                .font(.dlCaption)
                .foregroundStyle(warning == nil ? DL.muted : DL.warnSecondary)
            Divider().overlay(DL.line)
            if !next.hasData {
                Text("No meetings on next week's calendar yet.")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            } else if let warning {
                Text(warning.message)
                    .font(.dlCaption)
                    .foregroundStyle(DL.warn)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Warns above \(max(1, settings.meetingWarningHours)) h or \(max(1, settings.meetingWarningLoadPercent))% of the week.")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .fill(warning == nil ? DL.panel : DL.warnSoft))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .strokeBorder(warning == nil ? DL.line : DL.warn.opacity(0.55), lineWidth: 1))
    }

    /// What to do about an overloaded week: the meetings that are cheapest to
    /// give up, and the open blocks left to protect. Dayline changes nothing
    /// in the calendar here; the list is for you to act on.
    private func meetingTrimCard(_ trim: TrimPlan) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                SectionHeader(text: "Where to Get the Time Back")
                Spacer()
                Button("Copy List") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(trim.text(), forType: .string)
                    model.toast = "Copied the list for next week."
                }
                .buttonStyle(LinkButtonStyle())
            }
            Text(trim.summary)
                .font(.dlBody.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            ForEach(trim.candidates) { candidate in
                HStack(alignment: .top, spacing: Space.xs) {
                    Chip(text: candidate.action.label,
                         style: candidate.action == .shorten ? .plain : .warn)
                        .frame(minWidth: 96, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(candidate.title.isEmpty ? "Untitled meeting" : candidate.title)
                            .font(.dlBody.weight(.semibold))
                            .lineLimit(1)
                        Text("\(Fmt.weekdayShort.string(from: candidate.start)) \(Fmt.time.string(from: candidate.start))–\(Fmt.time.string(from: candidate.end)) · \(candidate.reasons.joined(separator: ", "))")
                            .font(.dlCaption)
                            .foregroundStyle(DL.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Text("−\(Fmt.compactDuration(candidate.savedMinutes))")
                        .font(.dlBody.monospacedDigit())
                        .foregroundStyle(DL.calmText)
                }
                .padding(.vertical, Space.xxs)
                .overlay(alignment: .top) { Rectangle().fill(DL.line).frame(height: 1) }
                .accessibilityElement(children: .combine)
            }
            if !trim.focusBlocks.isEmpty {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    SectionHeader(text: "Open Blocks Worth Protecting")
                    HStack(spacing: Space.xs) {
                        ForEach(trim.focusBlocks, id: \.start) { block in
                            Chip(text: "\(Fmt.weekdayShort.string(from: block.start)) \(Fmt.time.string(from: block.start))–\(Fmt.time.string(from: block.end))",
                                 style: .calm, symbol: "lock")
                        }
                    }
                }
                .padding(.top, Space.xxs)
            }
            Text("Dayline does not decline or book anything. Answer these in your calendar.")
                .font(.dlCaption)
                .foregroundStyle(DL.muted)
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func meetingDaysCard(_ week: MeetingWeekStats) -> some View {
        let today = DayKey.make(model.now)
        return VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                SectionHeader(text: "This Week by Day")
                Spacer()
                Text("occupied hours")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
            HStack(spacing: Space.xs) {
                ForEach(week.days) { day in
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        HStack {
                            Text(Fmt.weekdayShort.string(from: day.date))
                                .font(.dlCaption.weight(.semibold))
                            Spacer()
                            Text(Fmt.dayMonth.string(from: day.date))
                                .font(.dlCaption)
                                .foregroundStyle(DL.muted)
                        }
                        Text(day.occupiedMinutes > 0
                             ? String(format: "%.1f h", Double(day.occupiedMinutes) / 60) : "—")
                            .font(.dlHeadline)
                            .monospacedDigit()
                            .foregroundStyle(day.conflictCount > 0 ? DL.warn : DL.ink)
                        Text("\(day.acceptedMeetings) accepted")
                            .font(.dlCaption)
                            .foregroundStyle(DL.muted)
                        if day.tentativeMeetings > 0 {
                            Text("+\(day.tentativeMeetings) tentative")
                                .font(.dlCaption)
                                .foregroundStyle(DL.muted)
                        }
                        if day.noResponseMeetings > 0 {
                            Text("+\(day.noResponseMeetings) unanswered")
                                .font(.dlCaption)
                                .foregroundStyle(DL.muted)
                        }
                        if day.adHocMinutes > 0 {
                            Text("\(Fmt.compactDuration(day.adHocMinutes)) ad-hoc")
                                .font(.dlCaption)
                                .foregroundStyle(DL.muted)
                        }
                        if day.conflictCount > 0 {
                            // A chip is wider than a day column at the minimum
                            // window width, so this stays plain scalable text.
                            Text("\(day.conflictCount) conflict\(day.conflictCount == 1 ? "" : "s")")
                                .font(.dlCaption.weight(.semibold))
                                .foregroundStyle(DL.warn)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    .padding(Space.xs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Radius.inner(outer: Radius.card, padding: Space.md), style: .continuous)
                        .fill(day.dayKey == today ? DL.accentSoft : DL.field))
                }
            }
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func meetingHistoryCard(_ allWeeks: [MeetingWeekStats], limitMinutes: Int) -> some View {
        let weeks = Array(allWeeks.suffix(ui.meetingHistoryWeeks))
        let withData = weeks.filter(\.hasData)
        let average = withData.isEmpty ? 0
            : withData.reduce(0) { $0 + $1.occupiedMinutes } / withData.count
        let heaviest = withData.map(\.occupiedMinutes).max() ?? 0
        let overLimit = withData.filter { $0.occupiedMinutes > limitMinutes }.count
        return VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                SectionHeader(text: "Weekly History")
                Spacer()
                Text("\(weeks.count) completed weeks · dashed line at \(limitMinutes / 60) h")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
                Picker("Weeks shown", selection: $ui.meetingHistoryWeeks) {
                    Text("12").tag(12)
                    Text("26").tag(26)
                    Text("52").tag(52)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            if weeks.isEmpty {
                Text("No completed weeks yet.")
                    .font(.dlCaption)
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
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func historyStat(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(value)
                .font(.dlHeadline)
                .monospacedDigit()
            Text(label)
                .font(.dlCaption)
                .foregroundStyle(DL.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func meetingExceptionsCard(_ week: MeetingWeekStats) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack {
                SectionHeader(text: "Exceptions")
                Spacer()
                Text("\(week.exceptions.count) left out")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
            if week.exceptions.isEmpty {
                Text("No solo blocks, declined or cancelled events this week.")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            } else {
                ForEach(week.exceptions.prefix(10)) { exception in
                    HStack(spacing: Space.xs) {
                        Image(systemName: exception.reason.symbol)
                            .font(.system(size: 10))
                            .foregroundStyle(DL.muted)
                            .frame(width: 14)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(exception.title)
                                .font(.dlCaption)
                                .lineLimit(1)
                            Text("\(Fmt.weekdayShort.string(from: exception.start)) \(Fmt.time.string(from: exception.start)) · \(exception.minutes) min")
                                .font(.dlCaption)
                                .foregroundStyle(DL.muted)
                        }
                        Spacer()
                        Chip(text: exception.reason.title, style: .plain)
                    }
                }
            }
            Text("Solo blocks never count. All-day, free, declined and cancelled events are left out too.")
                .font(.dlCaption)
                .foregroundStyle(DL.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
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
        return VStack(alignment: .leading, spacing: Space.xxs) {
            HStack {
                SectionHeader(text: "Detected Calls")
                Spacer()
                Text(String(format: "%.1f h camera/mic · %.1f h ad-hoc",
                            week.actualTalkHours, week.adHocHours))
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
            if !enabled {
                Text("Call detection is off. Turn it on in Settings → Calendar.")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            } else if calls.isEmpty {
                Text("No calls detected this week.")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            } else {
                ForEach(calls.suffix(8)) { call in
                    HStack(spacing: Space.xs) {
                        Image(systemName: call.usedCamera ? "video.fill" : "mic.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(DL.accentText)
                            .frame(width: 14)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(call.appName)
                                .font(.dlCaption)
                                .lineLimit(1)
                            Text("\(Fmt.weekdayShort.string(from: call.start)) \(Fmt.time.string(from: call.start)) · \(Fmt.time.string(from: call.end))")
                                .font(.dlCaption)
                                .foregroundStyle(DL.muted)
                        }
                        Spacer()
                        Text(Fmt.compactDuration(call.minutes))
                            .font(.dlCaption.monospacedDigit())
                            .foregroundStyle(DL.ink)
                    }
                }
            }
            Text("A detected call replaces the scheduled block when it overlaps a calendar meeting. Everything else counts as an ad-hoc call.")
                .font(.dlCaption)
                .foregroundStyle(DL.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }
}
