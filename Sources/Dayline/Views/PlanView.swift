import AppKit
import DaylineCore
import SwiftUI

struct PlanView: View {
    @EnvironmentObject private var model: AppModel
    /// The general clock. It ticks on the ten-second pass, not every second
    /// of a running session.
    @ObservedObject private var clock = AppModel.shared.clock

    private var dayKey: String { DayKey.make(model.now) }
    private var plan: DayPlan? { model.todayPlan }
    private var day: WorkDay? { model.today }
    private var metrics: DayMetrics { model.todayMetrics }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.md) {
                header
                CalendarAccessState(compact: true)
                if let plan {
                    feasibilityCard
                    morningStats(plan)
                    intensityLine(plan)
                    timelineSection(plan)
                    plannedBreaksSection
                    protectionCards(plan)
                    standingSection(plan)
                } else if model.today?.isOff == true {
                    // A day off and a weekend need nothing done: the state
                    // only says so, and where to change it.
                    EmptyStateView(symbol: "moon.zzz", title: "Off Today",
                                   message: "Nothing is planned and your streaks are paused. To undo, choose Day › Back On Today.")
                } else {
                    EmptyStateView(symbol: "calendar.badge.clock", title: "No Work Hours Today",
                                   message: "The schedule is off for this weekday, so there is nothing to plan. Workdays are set in Settings › Schedule.")
                }
                footer
            }
            .padding(.horizontal, Space.xl)
            .padding(.vertical, Space.lg)
        }
        .background(DL.window)
        .onAppear { model.evaluate(forceTick: true) }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("\(Fmt.weekdayLong.string(from: model.now)), \(Fmt.dayMonth.string(from: model.now))")
                    .font(.dlTitle)
                    .tracking(-0.4)
                    .foregroundStyle(DL.ink)
                Text(subtitle)
                    .font(.dlBody)
                    .foregroundStyle(DL.muted)
            }
            Spacer()
            HStack(spacing: Space.xs) {
                if day?.start == nil {
                    Button("Start Day") { model.startDay() }
                        .buttonStyle(PrimaryButtonStyle())
                } else if day?.end == nil {
                    Button("End Day…") { model.endDay() }
                        .buttonStyle(SecondaryButtonStyle())
                }
                Button("Refresh") { model.refreshCalendar(force: true) }
                    .buttonStyle(LinkButtonStyle())
            }
        }
    }

    /// Whether the rest of today can reach the targets. One quiet line when
    /// it can, the concerns and what to do about them when it cannot.
    @ViewBuilder
    private var feasibilityCard: some View {
        if let report = model.feasibility {
            let concerns = report.concerns
            if concerns.isEmpty {
                HStack(spacing: Space.xs) {
                    Chip(text: report.headline, style: .calm, symbol: "checkmark")
                    Text(report.lines.map(\.text).joined(separator: " "))
                        .font(.dlCaption).foregroundStyle(DL.muted)
                        .lineLimit(2)
                    Spacer()
                }
            } else {
                let calls = report.standFor.count
                NoticeCard(title: report.headline,
                           message: concerns.map(\.text).joined(separator: "\n"),
                           action: calls > 0 && report.standTarget != nil
                               ? ("Stand for \(calls == 1 ? "this call" : "these \(calls) calls")",
                                  { model.standForSuggestedCalls() })
                               : nil)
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
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.xs), count: 4), spacing: Space.xs) {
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
        return HStack(spacing: Space.xs) {
            Chip(text: label, style: style)
            Text(detail).font(.dlCaption).foregroundStyle(DL.muted)
            Spacer()
        }
    }

    private func timelineSection(_ plan: DayPlan) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                SectionHeader(text: "The Day")
                if model.canAddBreak {
                    Menu("Add Break") { PlanMenus.addBreakItems(model: model) }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help("Put a break into today's plan at a time you choose.")
                }
                if model.hasPlanChanges, day?.end == nil {
                    Button("Reset Changes") { model.resetPlanChanges() }
                        .buttonStyle(LinkButtonStyle())
                        .help("Undo today's picks, skips, moves and meeting choices. Your \"Always\" choices stay.")
                }
                Spacer()
                HStack(spacing: Space.xs) {
                    legend(DL.muted, "meeting")
                    legend(DL.accent, "break")
                    legend(DL.warnFill, "lunch")
                    legend(DL.faint, "wind-down")
                }
            }
            VStack(spacing: 0) {
                // The next break is shown where the engine will call it, the
                // same time the menu bar gives, not where its slot was drawn.
                let live = model.liveBreak
                let rows = timelineRows(plan, live: live)
                let focusID = focusItemID(rows, live: live)
                let forecast = model.breakForecast
                let todays = model.state.breaks(on: dayKey)
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    let item = row.item
                    let isSlot = item.kind == .breakOpportunity
                    let isLive = live?.slotID == item.id
                    // A break slot stays open until the next one takes over,
                    // so a break that is a few minutes late is not "past".
                    let slotEnd = isSlot ? (item.until ?? item.end) : item.end
                    // A break is "now" when the engine has it due, not when
                    // the clock reaches the slot.
                    let current = isSlot ? (isLive && live?.isDue == true)
                        : (item.start <= model.now && item.end > model.now)
                    let past = slotEnd <= model.now && !isLive
                    let focused = item.id == focusID
                    let pick = isSlot ? forecast[item.id] : nil
                    let skipped = isSlot ? model.breakSkip(for: item) : nil
                    let taken = isSlot && item.start <= model.now && skipped == nil
                        ? BreakForecast.record(for: item, events: todays) : nil
                    HStack(alignment: .top, spacing: Space.xs) {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(Fmt.time.string(from: row.start))
                                .font(.dlCaption.weight(.semibold).monospacedDigit())
                            Text(Fmt.time.string(from: row.end))
                                .font(.dlCaption.monospacedDigit())
                                .foregroundStyle(DL.muted.opacity(0.7))
                        }
                        .fixedSize()
                        .frame(minWidth: 42, alignment: .trailing)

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
                            if index < rows.count - 1 {
                                Rectangle().fill(DL.line).frame(width: 1.5)
                                    .frame(minHeight: 22)
                            }
                        }
                        .padding(.top, Space.xxs)

                        VStack(alignment: .leading, spacing: Space.xxs) {
                            HStack(spacing: Space.xs) {
                                Text(skipped != nil ? item.title
                                     : slotTitle(item, pick: pick, taken: taken))
                                    .font(.dlBody.weight(focused ? .semibold : .regular))
                                    .foregroundStyle(past ? DL.muted : (focused ? DL.ink : DL.ink.opacity(0.92)))
                                if current {
                                    Chip(text: "Now", style: .accent)
                                } else if focused {
                                    Chip(text: "Next", style: .plain)
                                } else if past && item.kind == .meeting {
                                    Chip(text: "Done", style: .plain)
                                }
                                if isSlot, skipped == nil, taken == nil, model.breakMove(for: item) != nil {
                                    Chip(text: "Moved", style: .plain)
                                }
                                Spacer()
                                if let eventID = item.eventID, item.kind == .meeting,
                                   canEditStanding(eventID: eventID, end: item.end) {
                                    standingMenu(eventID: eventID, title: item.title) {
                                        Chip(text: item.chip, style: chipStyle(item.chipStyle),
                                             trailingSymbol: "chevron.down")
                                    }
                                } else if skipped != nil {
                                    Chip(text: "Skipped", style: .plain)
                                } else if let taken {
                                    Chip(text: taken.outcome == .done ? "Taken" : "Skipped",
                                         style: taken.outcome == .done ? .calm : .plain)
                                } else if isSlot, !past, day?.end == nil {
                                    slotMenu(item, pick: pick, isDue: item.start <= model.now)
                                } else if !item.chip.isEmpty {
                                    Chip(text: isSlot && past ? "Passed" : item.chip,
                                         style: chipStyle(item.chipStyle))
                                }
                            }
                            let detail = skipped.map { "Skipped · \($0.reason.label)" }
                                ?? slotDetail(item, pick: pick, taken: taken)
                            if !detail.isEmpty {
                                Text(detail)
                                    .font(.dlCaption)
                                    .foregroundStyle(DL.muted)
                            }
                        }
                        .padding(.horizontal, Space.xs)
                        .padding(.vertical, Space.xxs)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                                .fill(focused ? DL.accentSoft : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                                .strokeBorder(focused ? DL.accentBorder : Color.clear, lineWidth: 1)
                        )
                        .padding(.bottom, Space.xs)
                    }
                    .opacity(past || skipped != nil ? 0.55 : 1)
                    .contentShape(Rectangle())
                    .contextMenu {
                        if isSlot, skipped != nil {
                            PlanMenus.skippedItems(model: model, slot: item)
                        } else if isSlot {
                            PlanMenus.breakItems(model: model, slot: past ? nil : item,
                                                 isDue: item.start <= model.now && !past)
                        } else if item.kind == .meeting {
                            PlanMenus.meetingItems(model: model, eventID: item.eventID,
                                                   start: item.start, end: item.end)
                        }
                    }
                }
            }
            .padding(Space.sm)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
        }
    }

    // MARK: Break slots

    /// A slot is named after what was done in it, or what is likely to be.
    private func slotTitle(_ item: PlanItem, pick: SlotForecast?, taken: BreakEvent?) -> String {
        if let taken {
            return taken.outcome == .done ? "\(taken.displayTitle) · \(taken.minutes) min"
                : taken.displayTitle
        }
        if let pick { return "Likely: \(pick.exercise.name) · \(pick.minutes) min" }
        return item.title
    }

    private func slotDetail(_ item: PlanItem, pick: SlotForecast?, taken: BreakEvent?) -> String {
        guard item.kind == .breakOpportunity else {
            // A call is a break moment too: the forecast says what fits it.
            guard item.kind == .meeting, let eventID = item.eventID, item.end > model.now,
                  day?.end == nil, let row = model.dayForecast.row(forEvent: eventID) else { return item.detail }
            let camera = row.moment.situation == .cameraOn ? "camera on" : "camera off"
            let call = row.pick.map { "Likely in this call: \($0.activity.name) · \($0.activity.dose) (\(camera))" }
                ?? "Nothing due fits this call (\(camera))"
            return item.detail.isEmpty ? call : "\(item.detail) · \(call)"
        }
        if let taken {
            return taken.outcome == .done ? "Done" : (taken.skipReason?.label ?? "Skipped")
        }
        guard let pick else { return item.detail }
        // The long-block line says why the slot is here; keep it in front.
        return item.chip == "After long block" ? "\(item.detail) · \(pick.note)" : pick.note
    }

    /// The chip as a menu: when this break is, or not at all. The same items
    /// as the right-click menu. What it is gets picked at the break.
    private func slotMenu(_ item: PlanItem, pick: SlotForecast?, isDue: Bool) -> some View {
        let time = Fmt.time.string(from: item.start)
        return Menu {
            PlanMenus.breakItems(model: model, slot: item, isDue: isDue)
        } label: {
            Chip(text: pick == nil ? item.chip : "Edit", style: .plain, trailingSymbol: "chevron.down")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Start it now, move it or skip it. What it is gets picked at the break.")
        .accessibilityLabel("Edit the \(time) break")
    }

    /// The model's morning plan, separate from the timetable so a planned
    /// exercise is never confused with a calendar slot the planner added.
    @ViewBuilder
    private var plannedBreaksSection: some View {
        if model.settings.ai.breakPlanning {
            let stored = model.state.breakPlans[dayKey]
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.xs) {
                    SectionHeader(text: "Planned Breaks")
                    Spacer()
                    if model.planBusy {
                        Text("Planning…")
                            .font(.dlCaption)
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
                    VStack(spacing: Space.xxs) {
                        ForEach(stored.items) { item in
                            plannedBreakRow(item, plan: stored)
                        }
                    }
                    if let note = stored.note, !note.isEmpty {
                        Text(note)
                            .font(.dlCaption)
                            .foregroundStyle(DL.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else if !model.planBusy, let attempt = model.state.lastBreakPlanAttempt,
                          attempt.dayKey == dayKey, case .failed(let message) = attempt.outcome {
                    // A failed request used to be visible only in Settings → AI.
                    Text("The plan request failed: \(message). The rules pick each break.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Try Again") { model.runBreakPlan() }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(day?.start == nil || day?.end != nil)
                } else {
                    Text(dayKey == DayKey.make(model.now)
                         ? "No plan yet today. The rules pick each break until one arrives."
                         : "No plan for this day. The rules picked each break.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                }
            }
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(DL.line, lineWidth: 1))
        }
    }

    private func plannedBreakRow(_ item: BreakPlanItem, plan: BreakPlan) -> some View {
        let exercise = ExerciseLibrary.find(item.exerciseID, settings: model.settings)
        let used = plan.isUsed(item.id)
        let past = item.gapEnd <= model.now
        return HStack(alignment: .top, spacing: Space.xs) {
            Text(Fmt.time.string(from: item.gapStart))
                .font(.dlCaption.weight(.semibold).monospacedDigit())
                .foregroundStyle(DL.muted)
                .fixedSize()
                .frame(minWidth: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(spacing: Space.xs) {
                    Text(exercise?.name ?? item.exerciseID)
                        .font(.dlBody.weight(.semibold))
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
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Gap \(Fmt.time.string(from: item.gapStart))–\(Fmt.time.string(from: item.gapEnd))"
                     + (exercise.map { " · from \($0.minutesLow) min" } ?? ""))
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted.opacity(0.8))
            }
        }
        .padding(Space.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
            .fill(used ? Color.clear : DL.accentSoft.opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
            .strokeBorder(used ? DL.line : DL.accentBorder, lineWidth: 1))
    }

    /// The row that holds the eye: whatever runs right now, or the next thing
    /// when the clock sits in a gap. Dimming the past only reads as a timeline
    /// when there is always something lit up ahead.
    private func focusItemID(_ rows: [TimelineRow], live: AppModel.LiveBreak?) -> PlanItem.ID? {
        if let live, live.isDue { return live.slotID }
        if let current = rows.first(where: {
            $0.item.kind != .breakOpportunity && $0.start <= model.now && $0.end > model.now
        }) {
            return current.id
        }
        return rows.first(where: { $0.start > model.now })?.id
    }

    /// A row of the timeline, with the time it is shown at.
    private struct TimelineRow: Identifiable {
        var item: PlanItem
        var start: Date
        var end: Date
        var id: PlanItem.ID { item.id }
    }

    /// The timeline in the order it is shown. Every row keeps the plan's
    /// time except the next break, which takes the engine's.
    private func timelineRows(_ plan: DayPlan, live: AppModel.LiveBreak?) -> [TimelineRow] {
        let rows = plan.timeline.map { item -> TimelineRow in
            guard let live, live.slotID == item.id, !live.isDue else {
                return TimelineRow(item: item, start: item.start, end: item.end)
            }
            return TimelineRow(item: item, start: live.at,
                               end: live.at.addingTimeInterval(item.end.timeIntervalSince(item.start)))
        }
        // Stable: rows at the same time keep the plan's order.
        return rows.enumerated().sorted {
            $0.element.start != $1.element.start ? $0.element.start < $1.element.start : $0.offset < $1.offset
        }.map(\.element)
    }

    private func protectionCards(_ plan: DayPlan) -> some View {
        HStack(alignment: .top, spacing: Space.xs) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                SectionHeader(text: "Lunch")
                if let lunch = plan.lunchGap {
                    Text("Protected · \(lunch.minutes >= 60 ? "\(lunch.minutes / 60) h" : "\(lunch.minutes) min") free")
                        .font(.dlHeadline)
                    Text("Around \(Fmt.time.string(from: max(lunch.start, model.settings.lunchWindowStart.date(on: model.now)))). The engine will not book a break over it.")
                        .font(.dlBody)
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("No protected gap")
                        .font(.dlHeadline)
                        .foregroundStyle(DL.warn)
                    Text("The calendar has no \(model.settings.lunchTargetMinutes)-minute gap between \(model.settings.lunchWindowStart.display) and \(model.settings.lunchWindowEnd.display). The engine still offers lunch when a gap opens.")
                        .font(.dlBody)
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: Space.xs) {
                    Chip(text: metrics.lunchMinutes >= model.settings.lunchTargetMinutes ? "Taken" : "Not yet",
                         style: metrics.lunchMinutes >= model.settings.lunchTargetMinutes ? .calm : .plain)
                    if metrics.lunchMinutes > 0 {
                        Text("\(metrics.lunchMinutes) min").font(.dlCaption).foregroundStyle(DL.muted)
                    }
                }
            }
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))

            VStack(alignment: .leading, spacing: Space.xxs) {
                SectionHeader(text: "Long Blocks")
                Text(longBlockText(plan))
                    .font(.dlHeadline)
                Text("A meeting of \(model.settings.longMeetingMinutes)+ min or \(model.settings.backToBackMinutes)+ min back-to-back asks for a break in the next gap.")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if let run = plan.events.isEmpty ? nil : plan.longestBackToBackMinutes, run > 0 {
                    Chip(text: "Longest run \(Fmt.compactDuration(run))", style: run >= model.settings.backToBackMinutes ? .warn : .plain)
                }
            }
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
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
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                SectionHeader(text: "Calls on Your Feet")
                Spacer()
                Button("Edit Rules") { model.openSettings(tab: .calendar) }
                    .buttonStyle(LinkButtonStyle())
            }
            if plan.standingSuggestions.isEmpty {
                Text(model.settings.moveDuringCalls
                     ? "No calls to stand or walk for today."
                     : "No calls match your standing rules today. Turn on \"Suggest moving in every call\" in Settings › Calendar to get one for each call.")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            } else {
                VStack(spacing: 0) {
                    ForEach(plan.standingSuggestions) { suggestion in
                        let status = standingStatus(suggestion)
                        HStack(spacing: Space.xs) {
                            Text(Fmt.time.string(from: suggestion.event.start))
                                .font(.dlCaption.monospacedDigit())
                                .foregroundStyle(DL.muted)
                                .fixedSize()
                                .frame(minWidth: 40, alignment: .leading)
                            Text(suggestion.event.title)
                                .font(.dlBody)
                                .lineLimit(1)
                            Spacer()
                            Text(suggestion.note)
                                .font(.dlCaption)
                                .foregroundStyle(DL.muted)
                                .lineLimit(1)
                            if let status {
                                Chip(text: status.0, style: status.1)
                            } else if suggestion.isActive(at: model.now) {
                                Chip(text: "Now · \(suggestion.minutesRemaining(at: model.now)) min left", style: .warn)
                            }
                            if canEditStanding(eventID: suggestion.event.id, end: suggestion.event.end) {
                                standingMenu(eventID: suggestion.event.id, title: suggestion.event.title) {
                                    Chip(text: suggestion.target.title, style: .accent,
                                         trailingSymbol: "chevron.down")
                                }
                            } else {
                                Chip(text: suggestion.target.title, style: .accent)
                            }
                        }
                        .padding(.vertical, Space.xxs)
                        if suggestion.id != plan.standingSuggestions.last?.id {
                            Rectangle().fill(DL.line.opacity(0.6)).frame(height: 1)
                        }
                    }
                }
                .padding(Space.sm)
                .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
            }
        }
    }

    /// A meeting can be moved between desk, pad and sitting until it ends or
    /// a session for it has been started.
    private func canEditStanding(eventID: String, end: Date) -> Bool {
        guard end > model.now else { return false }
        return !model.state.breaks(on: dayKey).contains { $0.sourceEventID == eventID }
    }

    /// The chip as a menu: where this one meeting is taken, today or always.
    private func standingMenu<Label: View>(eventID: String, title: String,
                                           @ViewBuilder label: () -> Label) -> some View {
        Menu {
            PlanMenus.standingChoices(model: model, eventID: eventID)
        } label: {
            label()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Walk, stand or sit for this meeting, today or every time.")
        .accessibilityLabel("Where to take \(title)")
    }

    /// A standing occurrence has one of four states in the plan: waiting,
    /// taken, dismissed, or simply past. The plan should say which.
    private func standingStatus(_ suggestion: StandingSuggestion) -> (String, ChipStyle)? {
        let todays = model.state.breaks(on: dayKey)
        if let event = todays.first(where: { $0.sourceEventID == suggestion.event.id }) {
            switch event.outcome {
            case .done: return ("Taken · \(event.minutes) min", .calm)
            case .skipped: return ("Skipped", .plain)
            default: return event.awaitsConfirmation ? ("Waiting to be counted", .warn) : ("In progress", .warn)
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
                Text(toast).font(.dlCaption).foregroundStyle(DL.muted)
            }
        }
        .padding(.top, Space.xxs)
    }

    private func legend(_ color: Color, _ label: String) -> some View {
        HStack(spacing: Space.xxs) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).font(.dlCaption).foregroundStyle(DL.muted)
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
