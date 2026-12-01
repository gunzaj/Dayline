import AppKit
import DaylineCore
import SwiftUI

struct PlanView: View {
    @EnvironmentObject private var model: AppModel
    /// The clock publishes separately so this screen redraws every second
    /// only when it shows live time, not on the model's 10-second tick.
    @ObservedObject private var clock = AppModel.shared.clock

    private var dayKey: String { DayKey.make(model.now) }
    private var plan: DayPlan? { model.todayPlan }
    private var day: WorkDay? { model.today }
    private var metrics: DayMetrics { model.todayMetrics }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let plan {
                    morningStats(plan)
                    intensityLine(plan)
                    timelineSection(plan)
                    plannedBreaksSection
                    protectionCards(plan)
                    standingSection(plan)
                } else {
                    EmptyStateView(symbol: "calendar.badge.clock", title: "No work hours today",
                                   message: "The schedule is off for this weekday. Turn it on in Settings → Schedule, or mark today back on from the menu bar.")
                }
                footer
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
        }
        .background(DL.window)
        .onAppear { model.evaluate(forceTick: true) }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Kicker(text: "Today's plan")
                Text("\(Fmt.weekdayLong.string(from: model.now)), \(Fmt.dayMonth.string(from: model.now))")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .tracking(-0.4)
                    .foregroundStyle(DL.ink)
                Text(subtitle)
                    .font(.system(size: 14))
                    .foregroundStyle(DL.muted)
            }
            Spacer()
            HStack(spacing: 8) {
                if day?.start == nil {
                    Button("Start day") { model.startDay() }
                        .buttonStyle(PrimaryButtonStyle())
                } else if day?.end == nil {
                    Button("End day") { model.endDay() }
                        .buttonStyle(SecondaryButtonStyle())
                }
                Button("Refresh") { model.refreshCalendar(force: true) }
                    .buttonStyle(LinkButtonStyle())
            }
        }
    }

    private var subtitle: String {
        guard let plan else { return "No plan for today." }
        let free = plan.freeGaps.reduce(0) { $0 + $1.minutes }
        return "\(String(format: "%.1f", plan.meetingHours)) h of calls · \(free / 60) h \(free % 60) min free · \(plan.freeGaps.count) gaps"
    }

    private func morningStats(_ plan: DayPlan) -> some View {
        let daily = model.state.dailyHealth(dayKey)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            StatCard(value: daily?.sleepMinutes.map { Fmt.compactDuration($0) } ?? "—",
                     label: "sleep" + (daily?.sleepScore.map { " · score \($0)" } ?? ""))
            StatCard(value: daily?.hrvStatus ?? "—", label: "overnight HRV")
            StatCard(value: model.health.bodyBatteryWake.map(String.init) ?? "—", label: "Body Battery at wake", tint: DL.calm)
            StatCard(value: String(format: "%.1f h", plan.meetingHours), label: "meetings today")
        }
    }

    private func intensityLine(_ plan: DayPlan) -> some View {
        let sleep = model.state.dailyHealth(dayKey)?.sleepScore
        let battery = model.health.bodyBatteryWake
        let stress = model.health.stress
        var label = "Normal intensity day"
        var detail = "Breaks follow the usual interval."
        var style: ChipStyle = .accent
        if let sleep, sleep < 65 {
            label = "Lighter day"
            detail = "Sleep was short, so the first movement break is lighter and breathing comes earlier."
            style = .warn
        } else if let battery, battery < 40 {
            label = "Low battery"
            detail = "Body Battery started low. Walking and mat work get priority over squats."
            style = .warn
        } else if let stress, stress >= model.settings.garmin.stressHigh {
            label = "Stress is up"
            detail = "Box breathing is offered before movement breaks."
            style = .calm
        }
        return HStack(spacing: 8) {
            Chip(text: label, style: style)
            Text(detail).font(.system(size: 11.5)).foregroundStyle(DL.muted)
            Spacer()
        }
    }

    private func timelineSection(_ plan: DayPlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Eyebrow(text: "The day")
                Spacer()
                HStack(spacing: 10) {
                    legend(DL.muted, "meeting")
                    legend(DL.accent, "break")
                    legend(DL.warnFill, "lunch")
                    legend(DL.faint, "wind-down")
                }
            }
            VStack(spacing: 0) {
                let focusID = focusItemID(plan)
                ForEach(Array(plan.timeline.enumerated()), id: \.element.id) { index, item in
                    let current = item.start <= model.now && item.end > model.now
                    let past = item.end <= model.now
                    let focused = item.id == focusID
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(Fmt.time.string(from: item.start))
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                            Text(Fmt.time.string(from: item.end))
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(DL.muted.opacity(0.7))
                        }
                        .frame(width: 42, alignment: .trailing)

                        VStack(spacing: 0) {
                            Circle()
                                .fill(past ? DL.lineStrong : color(item.kind))
                                .frame(width: current ? 10 : 7, height: current ? 10 : 7)
                                .overlay(Circle().stroke(DL.panel, lineWidth: 2))
                                .background {
                                    if current {
                                        PulseRing(color: color(item.kind))
                                    }
                                }
                            if index < plan.timeline.count - 1 {
                                Rectangle().fill(DL.line).frame(width: 1.5)
                                    .frame(minHeight: 22)
                            }
                        }
                        .padding(.top, 2)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(item.title)
                                    .font(.system(size: 12.5, weight: focused ? .semibold : .regular))
                                    .foregroundStyle(past ? DL.muted : (focused ? DL.ink : DL.ink.opacity(0.92)))
                                if current {
                                    Chip(text: "Now", style: .accent)
                                } else if focused {
                                    Chip(text: "Next", style: .plain)
                                } else if past && item.kind == .meeting {
                                    Chip(text: "Done", style: .plain)
                                }
                                Spacer()
                                if !item.chip.isEmpty {
                                    Chip(text: item.chip, style: chipStyle(item.chipStyle))
                                }
                            }
                            if !item.detail.isEmpty {
                                Text(item.detail)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(DL.muted)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(focused ? DL.accentSoft : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(focused ? DL.accentBorder : Color.clear, lineWidth: 1)
                        )
                        .padding(.bottom, 8)
                    }
                    .opacity(past ? 0.55 : 1)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
        }
    }

    /// The model's morning plan, separate from the timetable so a planned
    /// exercise is never confused with a calendar slot the planner added.
    @ViewBuilder
    private var plannedBreaksSection: some View {
        if model.settings.ai.breakPlanning {
            let stored = model.state.breakPlans[dayKey]
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Eyebrow(text: "Planned breaks")
                    Spacer()
                    if model.planBusy {
                        Text("Planning…")
                            .font(.system(size: 10.5))
                            .foregroundStyle(DL.muted)
                    } else if let stored, !stored.items.isEmpty {
                        // "Outdated" is about today's plan only. A plan from a
                        // day you are looking back at is still what the model
                        // produced for that day.
                        let isToday = dayKey == DayKey.make(model.now)
                        if !isToday || BreakPlanBuilder.isCurrent(stored, settings: model.settings,
                                                                  now: model.now) {
                            Chip(text: "AI", style: .accent, symbol: "sparkles")
                        } else {
                            Chip(text: "Outdated", style: .plain)
                        }
                    }
                }
                if let stored, !stored.items.isEmpty {
                    VStack(spacing: 6) {
                        ForEach(stored.items) { item in
                            plannedBreakRow(item, plan: stored)
                        }
                    }
                    if let note = stored.note, !note.isEmpty {
                        Text(note)
                            .font(.system(size: 11))
                            .foregroundStyle(DL.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text(dayKey == DayKey.make(model.now)
                         ? "No plan yet today. The rules pick each break until one arrives."
                         : "No plan for this day. The rules picked each break.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DL.muted)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(DL.line, lineWidth: 1))
        }
    }

    private func plannedBreakRow(_ item: BreakPlanItem, plan: BreakPlan) -> some View {
        let exercise = ExerciseLibrary.find(item.exerciseID, settings: model.settings)
        let used = plan.isUsed(item.id)
        let past = item.gapEnd <= model.now
        return HStack(alignment: .top, spacing: 8) {
            Text(Fmt.time.string(from: item.gapStart))
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(DL.muted)
                .frame(width: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(exercise?.name ?? item.exerciseID)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(used || past ? DL.muted : DL.ink)
                    if used {
                        Chip(text: "Done", style: .calm, symbol: "checkmark")
                    } else if past {
                        Chip(text: "Gap passed", style: .plain)
                    }
                    Spacer()
                }
                if !item.why.isEmpty {
                    Text(item.why)
                        .font(.system(size: 10.5))
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Gap \(Fmt.time.string(from: item.gapStart))–\(Fmt.time.string(from: item.gapEnd))"
                     + (exercise.map { " · from \($0.minutesLow) min" } ?? ""))
                    .font(.system(size: 10))
                    .foregroundStyle(DL.muted.opacity(0.8))
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(used ? Color.clear : DL.accentSoft.opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(used ? DL.line : DL.accentBorder, lineWidth: 1))
    }

    /// The row that holds the eye: whatever runs right now, or the next thing
    /// when the clock sits in a gap. Dimming the past only reads as a timeline
    /// when there is always something lit up ahead.
    private func focusItemID(_ plan: DayPlan) -> PlanItem.ID? {
        if let current = plan.timeline.first(where: { $0.start <= model.now && $0.end > model.now }) {
            return current.id
        }
        return plan.timeline.first(where: { $0.start > model.now })?.id
    }

    private func protectionCards(_ plan: DayPlan) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Eyebrow(text: "Lunch")
                if let lunch = plan.lunchGap {
                    Text("Protected · \(lunch.minutes >= 60 ? "\(lunch.minutes / 60) h" : "\(lunch.minutes) min") free")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Around \(Fmt.time.string(from: max(lunch.start, model.settings.lunchWindowStart.date(on: model.now)))). The engine will not book a break over it.")
                        .font(.system(size: 12))
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("No protected gap")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DL.warn)
                    Text("The calendar has no \(model.settings.lunchTargetMinutes)-minute gap between \(model.settings.lunchWindowStart.display) and \(model.settings.lunchWindowEnd.display). The engine still offers lunch when a gap opens.")
                        .font(.system(size: 12))
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 6) {
                    Chip(text: metrics.lunchMinutes >= model.settings.lunchTargetMinutes ? "Taken" : "Not yet",
                         style: metrics.lunchMinutes >= model.settings.lunchTargetMinutes ? .calm : .plain)
                    if metrics.lunchMinutes > 0 {
                        Text("\(metrics.lunchMinutes) min").font(.system(size: 10.5)).foregroundStyle(DL.muted)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))

            VStack(alignment: .leading, spacing: 6) {
                Eyebrow(text: "Long blocks")
                Text(longBlockText(plan))
                    .font(.system(size: 14, weight: .semibold))
                Text("A meeting of \(model.settings.longMeetingMinutes)+ min or \(model.settings.backToBackMinutes)+ min back-to-back asks for a break in the next gap.")
                    .font(.system(size: 11))
                    .foregroundStyle(DL.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if let run = plan.events.isEmpty ? nil : plan.longestBackToBackMinutes, run > 0 {
                    Chip(text: "Longest run \(Fmt.compactDuration(run))", style: run >= model.settings.backToBackMinutes ? .warn : .plain)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
        }
    }

    private func longBlockText(_ plan: DayPlan) -> String {
        if plan.longestBackToBackMinutes >= model.settings.backToBackMinutes {
            return "Back-to-back · \(Fmt.compactDuration(plan.longestBackToBackMinutes))"
        }
        if plan.longestMeetingMinutes >= model.settings.longMeetingMinutes {
            return "Long meeting · \(plan.longestMeetingMinutes) min"
        }
        return "No long block today"
    }

    private func standingSection(_ plan: DayPlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Eyebrow(text: "Standing calls")
                Spacer()
                Button("Edit rules") { model.openSettings(tab: .calendar) }
                    .buttonStyle(LinkButtonStyle())
            }
            if plan.standingSuggestions.isEmpty {
                Text("No calls match your standing rules today.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DL.muted)
            } else {
                VStack(spacing: 0) {
                    ForEach(plan.standingSuggestions) { suggestion in
                        let status = standingStatus(suggestion)
                        HStack(spacing: 8) {
                            Text(Fmt.time.string(from: suggestion.event.start))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(DL.muted)
                                .frame(width: 40, alignment: .leading)
                            Text(suggestion.event.title)
                                .font(.system(size: 12))
                                .lineLimit(1)
                            Spacer()
                            Text(suggestion.rule.summary)
                                .font(.system(size: 10))
                                .foregroundStyle(DL.muted)
                            if let status {
                                Chip(text: status.0, style: status.1)
                            } else if suggestion.isActive(at: model.now) {
                                Chip(text: "Now · \(suggestion.minutesRemaining(at: model.now)) min left", style: .warn)
                            }
                            Chip(text: suggestion.target.title, style: .accent)
                        }
                        .padding(.vertical, 5)
                        if suggestion.id != plan.standingSuggestions.last?.id {
                            Rectangle().fill(DL.line.opacity(0.6)).frame(height: 1)
                        }
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
            }
        }
    }

    /// A standing occurrence has one of four states in the plan: waiting,
    /// taken, dismissed, or simply past. The plan should say which.
    private func standingStatus(_ suggestion: StandingSuggestion) -> (String, ChipStyle)? {
        let todays = model.state.breaks(on: dayKey)
        if let event = todays.first(where: { $0.sourceEventID == suggestion.event.id }) {
            switch event.outcome {
            case .done: return ("Taken · \(event.minutes) min", .calm)
            case .skipped: return ("Skipped", .plain)
            default: return ("In progress", .warn)
            }
        }
        if model.state.isStandingEventDismissed(suggestion.event.id) {
            return ("Not this one", .plain)
        }
        if suggestion.event.end <= model.now {
            return ("Passed", .plain)
        }
        return nil
    }

    private var footer: some View {
        HStack {
            Button("Journal") { model.openJournal() }.buttonStyle(LinkButtonStyle())
            Button("Summaries") { model.openSummaries(tab: .day) }.buttonStyle(LinkButtonStyle())
            Button("Settings") { model.openSettings(tab: .schedule) }.buttonStyle(LinkButtonStyle())
            Spacer()
            if let toast = model.toast {
                Text(toast).font(.system(size: 10.5)).foregroundStyle(DL.muted)
            }
        }
        .padding(.top, 4)
    }

    private func legend(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).font(.system(size: 9.5)).foregroundStyle(DL.muted)
        }
    }

    private func color(_ kind: PlanItemKind) -> Color {
        switch kind {
        case .meeting: return DL.muted
        case .breakOpportunity: return DL.accent
        case .lunch: return DL.warnFill
        case .standingSuggestion: return DL.accent
        case .windDown: return DL.faint
        }
    }

    private func chipStyle(_ value: String) -> ChipStyle {
        switch value {
        case "warn": return .warn
        case "calm": return .calm
        case "accent": return .accent
        default: return .plain
        }
    }
}
