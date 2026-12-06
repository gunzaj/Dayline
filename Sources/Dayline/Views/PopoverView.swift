import AppKit
import DaylineCore
import SwiftUI

struct PopoverView: View {
    @EnvironmentObject private var model: AppModel
    /// The clock publishes separately so this screen redraws every second
    /// only when it shows live time, not on the model's 10-second tick.
    @ObservedObject private var clock = AppModel.shared.clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.sm) {
                    header
                    if model.today?.isOff == true {
                        offCard
                    } else if let pending = model.pendingConfirmation {
                        confirmationCard(pending)
                    } else if model.session != nil {
                        inSessionCard
                    } else {
                        statusCard
                    }
                    quickActions
                    if model.windDownPrompt {
                        windDownCard
                    }
                    if model.lunchReminder {
                        lunchCard
                    }
                    if model.pendingConfirmation == nil, !model.unresolvedConfirmations.isEmpty {
                        confirmationInbox
                    }
                    if let wrap = model.pendingWrapUpDay {
                        wrapUpCard(wrap)
                    }
                    rings
                    if showWeekCard {
                        weekCard
                    }
                    garminRow
                    if let suggestion = model.standingSuggestionForDisplay {
                        standingCallCard(suggestion)
                    }
                    upNext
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
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(greeting)
                    .font(.dlTitle)
                    .tracking(-0.3)
                    .foregroundStyle(DL.ink)
                Text("\(dateLine). \(subtitle)")
                    .font(.dlBody)
                    .foregroundStyle(DL.muted)
            }
            Spacer()
            Button("Today's Plan") { model.openPlan() }
                .buttonStyle(LinkButtonStyle())
        }
    }

    private var dateLine: String {
        let weekday = Fmt.weekdayLong.string(from: model.now)
        let day = Fmt.dayMonth.string(from: model.now)
        return "\(weekday), \(day)"
    }

    private var greeting: String {
        if let start = model.today?.start, model.today?.end == nil {
            let minutes = Int(model.now.timeIntervalSince(start) / 60)
            return "Workday · \(Fmt.compactDuration(minutes)) in"
        }
        let hour = Calendar.current.component(.hour, from: model.now)
        if hour < 12 { return "Good morning" }
        if hour < 17 { return "Good afternoon" }
        return "Good evening"
    }

    private var subtitle: String {
        if model.today?.isOff == true { return "Off today. Streaks paused, not broken." }
        if model.today?.end != nil { return "Day closed. \(Fmt.count(model.todayMetrics.breaksTaken, "break")), \(Fmt.compactDuration(model.todayMetrics.movedMinutes)) moving." }
        if model.today?.start == nil { return "Start the day when you sit down." }
        if let meeting = model.decision.waitingForMeeting {
            return "In \(meeting.title) until \(Fmt.time.string(from: meeting.end))."
        }
        if !model.settings.garmin.connected { return "Calendar and Mac activity only. Garmin offline." }
        return "Calendar, Mac activity and Garmin, together."
    }

    // MARK: Status cards

    @ViewBuilder
    private var statusCard: some View {
        let decision = model.decision
        if decision.phase == .notStarted || decision.phase == .beforeHours {
            VStack(alignment: .leading, spacing: Space.xs) {
                Chip(text: decision.menuLabel, style: .accent, symbol: "sunrise")
                Text("Ready when you are")
                    .font(.dlHeadline)
                Text(decision.why)
                    .font(.dlBody)
                    .foregroundStyle(DL.accentText)
                HStack {
                    Button("Start Day") { model.startDay() }
                        .buttonStyle(PrimaryButtonStyle())
                    Button("Take Today Off") { model.toggleOffToday() }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground(DL.accentSoft, DL.accent))
        } else if decision.phase == .ended || decision.phase == .afterHours {
            VStack(alignment: .leading, spacing: Space.xs) {
                Chip(text: "Day complete", style: .calm, symbol: "checkmark")
                Text(model.todayMetrics.hasReflection ? "Reflection written" : "Close the day")
                    .font(.dlHeadline)
                Text(model.todayMetrics.hasReflection
                     ? "\(model.todayMetrics.movedMinutes) min moving · \(Fmt.count(model.todayMetrics.breaksTaken, "break")) · lunch \(model.todayMetrics.lunchMinutes) min"
                     : "A two-minute reflection is the last goal of the day.")
                    .font(.dlBody)
                    .foregroundStyle(DL.calmText)
                HStack {
                    if !model.todayMetrics.hasReflection {
                        Button("Reflect Now") { model.openReflection() }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                    Button("Summaries") { model.openSummaries(tab: .day) }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground(DL.calmSoft, DL.calm))
        } else if decision.isDue {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.xs) {
                    Chip(text: decision.step == .overlay ? "Overlay shown" : "Due now",
                         style: decision.step == .overlay ? .crit : .warn, symbol: "bell.fill")
                    if decision.isPlanned {
                        Chip(text: "AI", style: .accent, symbol: "sparkles")
                    }
                    if decision.isPinned {
                        Chip(text: "Your pick", style: .accent, symbol: "pin.fill")
                    }
                    if decision.microBreak {
                        Chip(text: "Micro-break", style: .plain)
                    }
                }
                Text("\(decision.exercise?.name ?? "Movement break") · \(breakLength)")
                    .font(.dlHeadline)
                    .fixedSize(horizontal: false, vertical: true)
                Text(decision.why)
                    .font(.dlBody)
                    .foregroundStyle(decision.step == .overlay ? DL.critText : DL.warnSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let reason = decision.planWhy, !reason.isEmpty {
                    Text(reason)
                        .font(.dlCaption)
                        .foregroundStyle(DL.accentText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: Space.xs) {
                    Button("Start Break") { model.startBreakNow() }
                        .buttonStyle(PrimaryButtonStyle())
                    Button("Snooze \(model.settings.snoozeMinutes) Minutes") { model.snoozeBreak() }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(decision.snoozesLeft == 0)
                    Menu {
                        ForEach(model.decision.kind == .lunch
                                ? SkipReason.offered + [.ateAtDesk]
                                : SkipReason.offered) { reason in
                            Button(reason.label) { model.skipBreak(reason: reason) }
                        }
                    } label: {
                        Text("Skip")
                            .font(.dlBody.weight(.semibold))
                            .foregroundStyle(DL.critText)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
                if showOnDemand {
                    HStack(spacing: Space.xs) {
                        Button(model.planBusy ? "Asking…" : "Pick Something Else") {
                            model.pickSomethingElse()
                        }
                        .buttonStyle(LinkButtonStyle())
                        .disabled(model.planBusy)
                        Spacer()
                    }
                }
                if let error = model.breakAdviceError {
                    Text(error)
                        .font(.dlCaption)
                        .foregroundStyle(DL.critText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if decision.snoozesLeft == 0 {
                    Text("No snoozes left. Start or skip.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.warn)
                }
            }
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground(decision.step == .overlay ? DL.crit.opacity(0.12) : DL.warnSoft,
                                       decision.step == .overlay ? DL.crit : DL.warn))
        } else if model.isFocusActive {
            VStack(alignment: .leading, spacing: Space.xs) {
                Chip(text: "Focus until \(decision.focusUntil.map { Fmt.time.string(from: $0) } ?? "")",
                     style: .calm, symbol: "moon.zzz")
                Text("Notification only")
                    .font(.dlHeadline)
                Text("No overlay while you focus. The time still counts as sitting.")
                    .font(.dlBody)
                    .foregroundStyle(DL.calmText)
                HStack {
                    Button("End Focus") { model.clearFocus() }
                        .buttonStyle(SecondaryButtonStyle())
                    Button("Start Break") { model.startBreakNow() }
                        .buttonStyle(LinkButtonStyle())
                }
            }
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground(DL.calmSoft, DL.calm))
        } else if decision.isPausedByMedia {
            VStack(alignment: .leading, spacing: Space.xs) {
                Chip(text: model.media.summary ?? "Paused", style: .calm, symbol: "pause.fill")
                Text("Waiting quietly")
                    .font(.dlHeadline)
                Text(decision.waitingForMeeting.map { meeting in
                    let end = Fmt.time.string(from: meeting.end)
                    return Meetings.isMeetingCandidate(meeting)
                        ? "In a meeting until \(end). No overlay lands in a call."
                        : "Busy until \(end). No overlay lands during a calendar block."
                } ?? model.media.ignorableMicrophoneApp.map {
                    "\($0.name) has the microphone open. Escalation is paused until it stops."
                } ?? "Media in use. Escalation is paused until it stops.")
                    .font(.dlBody)
                    .foregroundStyle(DL.calmText)
                if decision.waitingForMeeting == nil, let app = model.media.ignorableMicrophoneApp {
                    Button("Don't Pause for \(app.name)") { model.ignoreMicrophoneApp(app.bundleID) }
                        .buttonStyle(SecondaryButtonStyle())
                        .help("For dictation and other apps that keep the microphone open. Undo it in Settings.")
                }
                if model.endableMeeting != nil {
                    Button("Meeting Ended") { model.endMeetingNow() }
                        .buttonStyle(SecondaryButtonStyle())
                        .help("The meeting finished early. Stop waiting for its calendar end.")
                }
            }
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground(DL.calmSoft, DL.calm))
        } else {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.xs) {
                    Chip(text: decision.menuLabel.isEmpty ? "Next" : decision.menuLabel,
                         style: .accent, symbol: "clock")
                    if decision.isPlanned {
                        Chip(text: "AI", style: .accent, symbol: "sparkles")
                    }
                    if decision.isCappedAtNotification {
                        Chip(text: "Capped at notification", style: .plain)
                    }
                }
                Text(decision.exercise.map { "\($0.name) · \($0.minutes(for: decision.gapMinutes ?? 60)) min" }
                     ?? nextBreakTitle)
                    .font(.dlHeadline)
                    .fixedSize(horizontal: false, vertical: true)
                Text(decision.why)
                    .font(.dlBody)
                    .foregroundStyle(DL.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if let reason = decision.planWhy, !reason.isEmpty {
                    Text(reason)
                        .font(.dlCaption)
                        .foregroundStyle(DL.accentText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: Space.xs) {
                    if model.secondsUntilDue != nil {
                        Button("Start Early") { model.startBreakNow() }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                    if showOnDemand, model.today?.start != nil, model.today?.end == nil {
                        Button(model.planBusy ? "Asking…" : "What Should I Do Now") {
                            model.askForBreakAdvice()
                        }
                        .buttonStyle(LinkButtonStyle())
                        .disabled(model.planBusy)
                    }
                }
                HStack(spacing: Space.xs) {
                    Button("Focus 1 h") { model.setFocus(minutes: 60) }
                        .buttonStyle(LinkButtonStyle())
                    Spacer()
                }
                if let error = model.breakAdviceError {
                    Text(error)
                        .font(.dlCaption)
                        .foregroundStyle(DL.critText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground(DL.panel, DL.line))
        }
    }

    private var showOnDemand: Bool {
        model.settings.ai.breakPlanning && model.settings.ai.onDemandBreakAdvice
    }

    private var nextBreakTitle: String {
        if let due = model.decision.dueAt {
            return "Break at \(Fmt.time.string(from: due))"
        }
        return "No break planned"
    }

    private var breakLength: String {
        guard let exercise = model.decision.exercise else { return "" }
        return "\(exercise.minutes(for: model.decision.gapMinutes ?? 60)) min"
    }

    private var inSessionCard: some View {
        let kind = model.session?.kind
        return VStack(alignment: .leading, spacing: Space.xs) {
            Chip(text: kind?.sessionLabel ?? "In session",
                 style: .calm, symbol: kind?.symbol ?? "figure.walk")
            Text(model.session?.exercise.name ?? "Break")
                .font(.dlHeadline)
            if let kind, !kind.isBreakSession {
                Text(kind.sessionNote)
                    .font(.dlBody)
                    .foregroundStyle(DL.calmText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(model.session?.isPaused == true
                 ? "Paused · \(max(1, (model.sessionSecondsRemaining + 59) / 60)) min left"
                 : "\(max(1, (model.sessionSecondsRemaining + 59) / 60)) min left")
                .font(.dlBody)
                .foregroundStyle(DL.calmText)
            // Every running activity can be paused or ended right here, not
            // only from the session window.
            HStack(spacing: Space.xs) {
                if model.sessionBelongsToCurrentMeeting {
                    Button("Meeting Ended") { model.endMeetingNow() }
                        .buttonStyle(PrimaryButtonStyle())
                        .help("Ends the meeting and this session now. The time so far is counted.")
                    Button("End Now") { model.endSession() }
                        .buttonStyle(SecondaryButtonStyle())
                        .help("Ends only this session. The time so far is counted.")
                } else {
                    Button("End Now") { model.endSession() }
                        .buttonStyle(PrimaryButtonStyle())
                        .help("Ends this session. The time so far is counted.")
                }
                if model.session?.isPaused == true {
                    Button("Resume") { model.resumeSession() }
                        .buttonStyle(SecondaryButtonStyle())
                } else {
                    Button("Pause") { model.pauseSession() }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
            HStack(spacing: Space.xs) {
                Button("Open Session") { model.requestWindow?(.session) }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Stop Without Credit") { model.abandonSession() }
                    .buttonStyle(DestructiveButtonStyle())
            }
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground(DL.calmSoft, DL.calm))
    }

    private var offCard: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Chip(text: "Off today", style: .calm, symbol: "moon.zzz")
            Text("No prompts until tomorrow")
                .font(.dlHeadline)
            Text("Streaks are paused, not broken. The next workday starts as normal.")
                .font(.dlBody)
                .foregroundStyle(DL.calmText)
            Button("Undo") { model.toggleOffToday() }
                .buttonStyle(SecondaryButtonStyle())
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground(DL.calmSoft, DL.calm))
    }

    private func confirmationCard(_ pending: PendingConfirmation) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Chip(text: "Confirm the end", style: .warn, symbol: "hand.raised")
            Text(pending.prompt)
                .font(.dlHeadline)
            Text("\(pending.title) · \(Fmt.time.string(from: pending.startedAt))–\(Fmt.time.string(from: pending.endedAt)) · \(pending.minutes) min. Nothing has been counted yet.")
                .font(.dlBody)
                .foregroundStyle(DL.warnSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.xs) {
                Button("Count It") { model.confirmPending(done: true) }
                    .buttonStyle(PrimaryButtonStyle())
                Button("Don't Count") { model.confirmPending(done: false) }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Later") { model.deferConfirmation() }
                    .buttonStyle(LinkButtonStyle())
            }
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground(DL.warnSoft, DL.warn))
    }

    /// Endings that were put off are never lost. Each one can be resolved from
    /// here, and the queue spans days so a midnight roll does not drop one.
    private var confirmationInbox: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack {
                SectionHeader(text: "Waiting to Be Counted")
                Spacer()
                Text("\(model.unresolvedConfirmations.count)")
                    .font(.dlCaption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(DL.warn)
            }
            ForEach(model.unresolvedConfirmations.suffix(3)) { event in
                HStack(spacing: Space.xs) {
                    Image(systemName: event.kind.symbol)
                        .font(.system(size: 11))
                        .foregroundStyle(DL.warn)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(event.kind.shortTitle) · \(event.minutes) min")
                            .font(.dlCaption.weight(.semibold))
                        Text(event.endedAt.map { Fmt.dayMonth.string(from: $0) + " " + Fmt.time.string(from: $0) } ?? "")
                            .font(.dlCaption)
                            .foregroundStyle(DL.muted)
                    }
                    Spacer()
                    Button("Count") { model.confirmUnresolved(eventID: event.id, done: true) }
                        .buttonStyle(LinkButtonStyle())
                    Button("Skip") { model.confirmUnresolved(eventID: event.id, done: false) }
                        .buttonStyle(LinkButtonStyle())
                }
                .padding(.vertical, Space.xxs)
            }
        }
        .padding(Space.sm)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .strokeBorder(DL.line, lineWidth: 1))
    }

    private var windDownCard: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Chip(text: "End of the day", style: .calm, symbol: "sunset")
            Text("Close the day?")
                .font(.dlHeadline)
            Text("\(model.todayMetrics.movedMinutes) min moving, \(Fmt.count(model.todayMetrics.breaksTaken, "break")). Finish now, or keep working for a while.")
                .font(.dlBody)
                .foregroundStyle(DL.calmText)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.xs) {
                Button("End Day…") { model.endDayFromPrompt() }
                    .buttonStyle(PrimaryButtonStyle())
                Button("Keep Working \(model.settings.extendWorkMinutes) min") {
                    model.extendDaysWork()
                }
                .buttonStyle(SecondaryButtonStyle())
                Button("Reflect") { model.openReflection() }
                    .buttonStyle(LinkButtonStyle())
            }
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground(DL.calmSoft, DL.calm))
    }

    private var lunchCard: some View {
        HStack(alignment: .top, spacing: Space.xs) {
            Image(systemName: "fork.knife")
                .font(.system(size: 15))
                .foregroundStyle(DL.accentText)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Lunch window opens at \(model.settings.lunchWindowStart.display)")
                    .font(.dlBody.weight(.semibold))
                Text("Away from the desk counts. Lunch at the keyboard does not.")
                    .font(.dlCaption)
                    .foregroundStyle(DL.accentText)
            }
            Spacer()
            Button("Start Lunch") { model.startLunchNow() }
                .buttonStyle(LinkButtonStyle())
            Button("Later") {
                model.lunchReminder = false
            }
            .buttonStyle(LinkButtonStyle())
        }
        .padding(Space.sm)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.accentSoft))
    }

    private func wrapUpCard(_ dayKey: String) -> some View {
        HStack(alignment: .top, spacing: Space.xs) {
            Image(systemName: "arrow.uturn.backward.circle")
                .font(.system(size: 18))
                .foregroundStyle(DL.calm)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Wrap up yesterday?")
                    .font(.dlBody.weight(.semibold))
                Text("\(Fmt.weekdayLong.string(from: DayKey.date(from: dayKey) ?? model.now)) has no reflection yet.")
                    .font(.dlCaption)
                    .foregroundStyle(DL.calmText)
                Button("Open \(Fmt.dayMonth.string(from: DayKey.date(from: dayKey) ?? model.now))") {
                    model.openReflection(dayKey: dayKey)
                }
                .buttonStyle(LinkButtonStyle())
            }
            Spacer()
            Button {
                model.pendingWrapUpDay = nil
            } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(PressableIconStyle())
            .foregroundStyle(DL.muted)
            .accessibilityLabel("Dismiss wrap-up card")
        }
        .padding(Space.sm)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.calmSoft))
    }

    // MARK: Rings

    private var rings: some View {
        let metrics = model.todayMetrics
        let targets = model.today?.targets ?? model.settings.targets
        return HStack(spacing: Space.xs) {
            Ring(progress: Double(metrics.movedMinutes) / Double(max(1, targets.standingMinutes)),
                 value: "\(metrics.movedMinutes)", label: "of \(targets.standingMinutes) min",
                 tint: metrics.movedMinutes >= targets.standingMinutes ? DL.calm : DL.accent)
            Ring(progress: Double(metrics.breaksTaken) / Double(max(1, targets.breaks)),
                 value: "\(metrics.breaksTaken)", label: "of \(targets.breaks)",
                 tint: metrics.breaksTaken >= targets.breaks ? DL.calm : DL.accent)
            Ring(progress: Double(metrics.breathingCount) / Double(max(1, targets.breathing)),
                 value: "\(metrics.breathingCount)", label: "of \(targets.breathing) breathing",
                 tint: metrics.breathingCount >= targets.breathing ? DL.calm : DL.accent)
            Ring(progress: Double(metrics.lunchMinutes) / Double(max(1, targets.lunchMinutes)),
                 value: metrics.lunchMinutes > 0 ? "\(metrics.lunchMinutes)m" : "—",
                 label: "lunch",
                 tint: metrics.lunchMinutes >= targets.lunchMinutes ? DL.calm : DL.accent)
        }
    }

    // MARK: Week in review

    private var showWeekCard: Bool {
        let weekday = Calendar.current.component(.weekday, from: model.now)
        guard weekday == 6 else { return false }   // Friday
        return !Summarizer.week(containing: model.now, state: model.state).workedDays.isEmpty
    }

    private var weekCard: some View {
        let targets = model.settings.targets
        let week = Summarizer.week(containing: model.now, state: model.state)
        let previous = Summarizer.week(containing: model.now.adding(days: -7), state: model.state)
        let worked = week.workedDays
        let total = worked.reduce(0) { $0 + $1.movedMinutes }
        let previousTotal = previous.workedDays.reduce(0) { $0 + $1.movedMinutes }
        let best = worked.max { $0.movedMinutes < $1.movedMinutes }
        // Every picked word counts; a day saved without one counts as its quadrant.
        let moods = worked.flatMap { $0.moodWords.isEmpty ? [$0.moodWord].compactMap { $0 } : $0.moodWords }
        let mood = Dictionary(moods.map { ($0, 1) }, uniquingKeysWith: +)
            .max { $0.value < $1.value }?.key
        let standingStreak = week.streaks.first { $0.goal == .standing }
        let delta: String = {
            guard previousTotal > 0 else { return "First week with data" }
            let percent = Int(((Double(total - previousTotal) / Double(previousTotal)) * 100).rounded())
            return "\(percent >= 0 ? "+" : "")\(percent)% vs last week"
        }()
        return VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                SectionHeader(text: "Your Week")
                Spacer()
                Text(delta)
                    .font(.dlCaption.weight(.semibold))
                    .foregroundStyle(total >= previousTotal ? DL.calmText : DL.muted)
            }
            HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                Text(Fmt.compactDuration(total))
                    .font(.dlTitle)
                    .monospacedDigit()
                    .foregroundStyle(DL.ink)
                Text("standing / walking")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
            if let best, best.movedMinutes > 0 {
                Text("\(Fmt.weekdayLong.string(from: best.date)) was your best day.")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
            WeekBars(days: week.days, target: targets.standingMinutes, height: 92)
            HStack(spacing: Space.xs) {
                if let standingStreak {
                    HStack(spacing: Space.xxs) {
                        ForEach(Array(standingStreak.recent.enumerated()), id: \.offset) { _, hit in
                            Circle()
                                .fill(hit ? DL.calm : DL.line)
                                .frame(width: 6, height: 6)
                        }
                    }
                    Text(standingStreak.current == 0
                         ? "A fresh start this week."
                         : Fmt.count(standingStreak.current, "day") + " in a row")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                }
                Spacer()
                if let mood {
                    Text("Mostly \(mood.lowercased())")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                }
            }
        }
        .padding(Space.sm)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
    }

    private var garminRow: some View {
        HStack(spacing: Space.xs) {
            garminCell(label: "Stress", value: model.health.stress.map(String.init) ?? "—",
                       detail: stressBand, tint: stressTint)
            garminCell(label: "Body Battery", value: model.health.bodyBattery.map(String.init) ?? "—",
                       detail: batteryDetail, tint: DL.calm)
            garminCell(label: "Steps", value: model.health.steps?.formatted() ?? "—",
                       detail: model.health.steps == nil ? "No Garmin steps" : model.relativeSyncText(),
                       tint: DL.ink)
        }
    }

    private func garminCell(label: String, value: String, detail: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(label).font(.dlCaption).foregroundStyle(DL.muted)
            Text(value)
                .font(.dlTitle)
                .monospacedDigit()
                .foregroundStyle(tint)
            Text(detail).font(.dlCaption).foregroundStyle(DL.muted).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.sm)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private var stressBand: String {
        guard let stress = model.health.stress else { return "No reading" }
        if stress >= model.settings.garmin.stressHigh { return "High" }
        if stress >= model.settings.garmin.stressHigh - 15 { return "Medium" }
        return "Low"
    }

    private var stressTint: Color {
        guard let stress = model.health.stress else { return DL.ink }
        if stress >= model.settings.garmin.stressHigh { return DL.critText }
        if stress >= model.settings.garmin.stressHigh - 15 { return DL.warn }
        return DL.calm
    }

    private var batteryDetail: String {
        guard let now = model.health.bodyBattery else { return "No reading" }
        guard let wake = model.health.bodyBatteryWake else { return "Now" }
        let delta = now - wake
        return delta == 0 ? "Flat since wake" : "\(delta > 0 ? "Up" : "Down") \(abs(delta)) since wake"
    }

    // MARK: Up next

    private var upNext: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            SectionHeader(text: "Up Next")
            if let plan = model.todayPlan {
                let items = plan.timeline.filter { $0.start >= model.now.adding(minutes: -5) }.prefix(4)
                if items.isEmpty {
                    Text("Nothing left on the calendar. A good moment for a walk.")
                        .font(.dlCaption).foregroundStyle(DL.muted)
                } else {
                    let forecast = model.breakForecast
                    VStack(spacing: 0) {
                        ForEach(Array(items)) { item in
                            HStack(spacing: Space.xs) {
                                Text(Fmt.time.string(from: item.start))
                                    .font(.dlCaption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(DL.muted)
                                    .frame(minWidth: 38, alignment: .leading)
                                    .fixedSize()
                                Text(forecast[item.id].map { "\($0.exercise.name) · \($0.minutes) min" }
                                     ?? item.title)
                                    .font(.dlCaption)
                                    .foregroundStyle(DL.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                if forecast[item.id]?.source == .pinned {
                                    Chip(text: "Your pick", style: .accent, symbol: "pin.fill")
                                } else if !item.chip.isEmpty {
                                    Chip(text: item.chip, style: chipStyle(item.chipStyle))
                                }
                            }
                            .padding(.vertical, Space.xxs)
                            if item.id != items.last?.id {
                                Rectangle().fill(DL.line.opacity(0.6)).frame(height: 1)
                            }
                        }
                    }
                }
            } else {
                Text("Start the day to build the plan.")
                    .font(.dlCaption).foregroundStyle(DL.muted)
            }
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

    private func standingCallCard(_ suggestion: StandingSuggestion) -> some View {
        let active = suggestion.isActive(at: model.now)
        let remaining = suggestion.minutesRemaining(at: model.now)
        let ranLate = suggestion.event.end <= model.now
        let target = suggestion.target.title.lowercased()
        return HStack(spacing: Space.xs) {
            Image(systemName: suggestion.target == .pad ? "figure.walk" : "figure.stand")
                .font(.system(size: 15))
                .foregroundStyle(DL.accentText)
            VStack(alignment: .leading, spacing: 1) {
                Text(suggestion.event.title)
                    .font(.dlBody.weight(.semibold))
                    .lineLimit(1)
                Text(active
                     ? "Now · \(remaining) min left · \(target)"
                     : ranLate
                     ? "Ran late · a short standing break still counts"
                     : "In \(max(0, TimeRange.minutesBetween(model.now, suggestion.event.start))) min · \(target)")
                    .font(.dlCaption)
                    .foregroundStyle(DL.accentText)
            }
            Spacer()
            Menu {
                Button("Take It at the Desk") { model.takeStandingCall(as: .desk) }
                Button("Take It on the Walking Pad") { model.takeStandingCall(as: .pad) }
                Divider()
                Button("Not This One") { model.dismissStandingCall() }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(DL.muted)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Choose where to take it, or hide this occurrence")
            .accessibilityLabel("Standing call options")
            Button(active ? (suggestion.target == .pad ? "I'm Walking" : "I'm Standing") : "Start Standing") {
                model.takeStandingCall()
            }
            .buttonStyle(LinkButtonStyle())
        }
        .padding(Space.sm)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.accentSoft))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.accentBorder, lineWidth: 1))
    }

    // MARK: Actions

    /// Start an activity first, while the day is running and nothing else is
    /// in progress, then the two things you can do at any moment. Starting
    /// and ending the day and summaries live on the state card and footer.
    private var quickActions: some View {
        HStack(spacing: Space.xs) {
            if model.today?.start != nil, model.today?.end == nil,
               model.session == nil, model.pendingConfirmation == nil {
                StartActivityMenu()
            }
            Button("New Entry…") { model.openJournal() }
                .buttonStyle(SecondaryButtonStyle())
            Button("Check In…") { model.openCheckIn() }
                .buttonStyle(SecondaryButtonStyle())
            Spacer()
        }
    }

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
                    Image(systemName: "xmark").font(.system(size: 8, weight: .semibold))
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

    private var footer: some View {
        VStack(spacing: Space.xs) {
            // Focus and the day off switch are settings, not state, so they
            // sit in the footer with the navigation instead of competing with
            // the current-break card for the top of the popover.
            HStack(spacing: Space.xs) {
                Menu {
                    ForEach(model.focusOptions) { option in
                        Button(option.title) {
                            if option.minutes == 0 { model.clearFocus() }
                            else { model.setFocus(minutes: option.minutes) }
                        }
                    }
                } label: {
                    HStack(spacing: Space.xxs) {
                        Image(systemName: "moon")
                            .font(.system(size: 10.5))
                        Text(focusLabel)
                            .font(.dlCaption)
                    }
                    .foregroundStyle(DL.muted)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Focus mode hides break prompts for a set time")
                .accessibilityLabel("Focus mode, \(focusLabel)")

                Button(model.today?.isOff == true ? "Back On Today" : "Take Today Off") {
                    model.toggleOffToday()
                }
                .buttonStyle(LinkButtonStyle())
                .fixedSize()
                Spacer(minLength: 0)
            }

            HStack(spacing: Space.sm) {
                Button("Journal") { model.openJournal() }.buttonStyle(LinkButtonStyle())
                Button("Summaries") { model.openSummaries(tab: .week) }.buttonStyle(LinkButtonStyle())
                Button("Settings") { model.openSettings() }.buttonStyle(LinkButtonStyle())
                Spacer()
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Image(systemName: "power").font(.system(size: 11))
                }
                .buttonStyle(PressableIconStyle())
                .foregroundStyle(DL.muted)
                .help("Quit Dayline")
                .accessibilityLabel("Quit Dayline")
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.xs)
        .background(DL.titlebar)
    }

    private var focusLabel: String {
        let selection = model.focusSelection
        guard selection != 0 else { return "Focus off" }
        return model.focusOptions.first { $0.minutes == selection }?.title ?? "Focus"
    }

    private func cardBackground(_ fill: Color, _ border: Color) -> some View {
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .fill(fill)
            .overlay(
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(border.opacity(0.35), lineWidth: 1)
            )
    }
}
