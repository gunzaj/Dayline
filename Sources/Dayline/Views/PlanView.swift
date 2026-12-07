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
                Spacer()
                HStack(spacing: Space.xs) {
                    legend(DL.muted, "meeting")
                    legend(DL.accent, "break")
                    legend(DL.warnFill, "lunch")
                    legend(DL.faint, "wind-down")
                }
            }
            VStack(spacing: 0) {
                let focusID = focusItemID(plan)
                let forecast = model.breakForecast
                let todays = model.state.breaks(on: dayKey)
                ForEach(Array(plan.timeline.enumerated()), id: \.element.id) { index, item in
                    let isSlot = item.kind == .breakOpportunity
                    // A break slot stays open until the next one takes over,
                    // so a break that is a few minutes late is not "past".
                    let slotEnd = isSlot ? (item.until ?? item.end) : item.end
                    let current = item.start <= model.now && item.end > model.now
                    let past = slotEnd <= model.now
                    let focused = item.id == focusID
                    let pick = isSlot ? forecast[item.id] : nil
                    let skipped = isSlot ? model.breakSkip(for: item) : nil
                    let taken = isSlot && item.start <= model.now && skipped == nil
                        ? BreakForecast.record(for: item, events: todays) : nil
                    HStack(alignment: .top, spacing: Space.xs) {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(Fmt.time.string(from: item.start))
                                .font(.dlCaption.weight(.semibold).monospacedDigit())
                            Text(Fmt.time.string(from: item.end))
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
                            if index < plan.timeline.count - 1 {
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
                                    slotMenu(item, pick: pick)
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
        if let pick { return "\(pick.exercise.name) · \(pick.minutes) min" }
        return item.title
    }

    private func slotDetail(_ item: PlanItem, pick: SlotForecast?, taken: BreakEvent?) -> String {
        guard item.kind == .breakOpportunity else { return item.detail }
        if let taken {
            return taken.outcome == .done ? "Done" : (taken.skipReason?.label ?? "Skipped")
        }
        guard let pick else { return item.detail }
        // The long-block line says why the slot is here; keep it in front.
        return item.chip == "After long block" ? "\(item.detail) · \(pick.note)" : pick.note
    }

    /// The chip as a menu: which exercise this break should be. Only what
    /// fits the time the slot has is offered.
    private func slotMenu(_ item: PlanItem, pick: SlotForecast?) -> some View {
        let pinned = model.state.breakPins(on: dayKey).first { $0.start == item.start }
        let options = BreakForecast.options(for: item, settings: model.settings, now: model.now)
        let time = Fmt.time.string(from: item.start)
        return Menu {
            ForEach(options) { exercise in
                Toggle("\(exercise.name) · \(exercise.minutes(for: BreakForecast.room(in: item, now: model.now))) min",
                       isOn: Binding(
                        get: { pinned?.exerciseID == exercise.id },
                        set: { _ in model.setBreakPin(exerciseID: exercise.id, slot: item) }))
            }
            if pinned != nil {
                Divider()
                Button("Let Dayline Choose") { model.setBreakPin(exerciseID: nil, slot: item) }
            }
        } label: {
            Chip(text: pinned != nil ? "Your pick" : (pick == nil ? item.chip : "Change"),
                 style: pinned != nil ? .accent : .plain,
                 symbol: pinned != nil ? "pin.fill" : nil,
                 trailingSymbol: "chevron.down")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(options.isEmpty)
        .help("Pick the exercise for this break. Lunch and high stress still come first.")
        .accessibilityLabel("Exercise for the \(time) break")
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
    private func focusItemID(_ plan: DayPlan) -> PlanItem.ID? {
        if let current = plan.timeline.first(where: { $0.start <= model.now && $0.end > model.now }) {
            return current.id
        }
        return plan.timeline.first(where: { $0.start > model.now })?.id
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
                SectionHeader(text: "Standing Calls")
                Spacer()
                Button("Edit Rules") { model.openSettings(tab: .calendar) }
                    .buttonStyle(LinkButtonStyle())
            }
            if plan.standingSuggestions.isEmpty {
                Text("No calls match your standing rules today.")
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
                            Text(suggestion.isManual ? "Your choice" : (suggestion.rule?.summary ?? ""))
                                .font(.dlCaption)
                                .foregroundStyle(DL.muted)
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

    /// The chip as a menu: where this one meeting is taken. Equipment that is
    /// switched off is not offered.
    private func standingMenu<Label: View>(eventID: String, title: String,
                                           @ViewBuilder label: () -> Label) -> some View {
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
        return Menu {
            ForEach(options) { choice in
                Toggle(choice.title, isOn: Binding(
                    get: { current == choice },
                    set: { _ in model.setStandingChoice(choice, eventID: eventID) }))
            }
            if override != nil {
                Divider()
                Button("Use My Rules (\(ruled?.title ?? "Sitting"))") {
                    model.setStandingChoice(nil, eventID: eventID)
                }
            }
        } label: {
            label()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Change where you take this meeting. Your rules stay as they are.")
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
