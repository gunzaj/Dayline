import AppKit
import DaylineCore
import SwiftUI

/// Seconds left in the running session. It is the only part of the status
/// card that follows the one-second clock.
struct SessionLiveCountdown: View {
    var session: BreakSession
    @ObservedObject private var clock = AppModel.shared.sessionClock

    var body: some View {
        let pausedNow = session.pausedAt.map { max(0, clock.now.timeIntervalSince($0)) } ?? 0
        let elapsed = max(0, clock.now.timeIntervalSince(session.startedAt) - session.pausedSeconds - pausedNow)
        let remaining = max(0, Int(session.endTime(at: clock.now).timeIntervalSince(clock.now).rounded(.up)))
        let total = max(1, remaining + Int(elapsed))
        HStack(spacing: Space.xs) {
            Text(String(format: "%d:%02d", remaining / 60, remaining % 60))
                .font(.dlBody.weight(.semibold).monospacedDigit())
                .foregroundStyle(DL.ink)
            Meter(progress: min(1, elapsed / Double(total)), tint: DL.calm, height: 4)
        }
        .accessibilityLabel(session.isPaused ? "Paused" : "Time left")
        .accessibilityValue("\(remaining / 60) minutes \(remaining % 60) seconds")
    }
}

/// The one status card. It answers "what should I do now?" with one label,
/// one title, one line of why and one primary action. The popover and the
/// Overview show the same card, so the two never disagree.
///
/// The variants, in the order they win: off today, an ending to confirm, a
/// running session, day not started, day closed, break due, focus, waiting
/// for a call, snoozed, and idle with the next break.
struct StatusCardView: View {
    @EnvironmentObject private var model: AppModel
    /// The general clock, on the ten-second pass. The running countdown is
    /// `SessionLiveCountdown`, which has the one-second clock to itself.
    @ObservedObject private var clock = AppModel.shared.clock

    var body: some View {
        let decision = model.decision
        if model.today?.isOff == true {
            offCard
        } else if let pending = model.pendingConfirmation {
            confirmationCard(pending)
        } else if model.session != nil {
            sessionCard
        } else if decision.phase == .notStarted || decision.phase == .beforeHours {
            notStartedCard
        } else if decision.phase == .ended || decision.phase == .afterHours {
            endedCard
        } else if decision.isDue {
            dueCard
        } else if model.isFocusActive {
            focusCard
        } else if decision.isPausedByMedia {
            waitingCard
        } else if let until = decision.snoozedUntil, until > model.now {
            snoozedCard(until: until)
        } else {
            idleCard
        }
    }

    // MARK: Frame

    /// Label, title, why, then whatever the variant adds.
    private func card<Content: View>(_ tone: CardTone, label: String, symbol: String,
                                     title: String, detail: String = "",
                                     radius: CGFloat = Radius.card,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xxs) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(label)
                    .font(.dlCaption.weight(.semibold))
            }
            .foregroundStyle(tone == .neutral ? DL.accentText : tone.text)
            Text(title)
                .font(.dlHeadline)
                .foregroundStyle(DL.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !detail.isEmpty {
                Text(detail)
                    .font(.dlBody)
                    .foregroundStyle(tone.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content()
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(tone.fill))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(tone == .neutral ? Color.accentPrimary : tone.text)
                .frame(width: 3)
                .padding(.vertical, Space.sm)
                .accessibilityHidden(true)
        }
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(tone.border, lineWidth: 1))
        .accessibilityElement(children: .contain)
    }

    // MARK: Variants

    private var dueCard: some View {
        let decision = model.decision
        let overdue = decision.step == .overlay
        let isLunch = decision.kind == .lunch || model.menuCards.isEmpty
        return card(overdue ? .alert : .warm, label: overdue ? "Overdue" : "Due Now",
                    symbol: "bell.fill",
                    title: isLunch ? (decision.exercise?.name ?? "Movement Break") : "Your Break · Pick One",
                    detail: isLunch ? model.dueSummary : "", radius: Radius.overlayCard) {
            if isLunch {
                // Lunch keeps its own rule. It is not a card.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.xs) {
                        startButton
                        snoozeButton
                        skipMenu
                    }
                    VStack(alignment: .leading, spacing: Space.xs) {
                        HStack(spacing: Space.xs) {
                            startButton
                            skipMenu
                        }
                        snoozeButton
                    }
                }
            } else {
                BreakMenuCards(compact: true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.xs) {
                        notNowButton
                        snoozeButton
                        moreButton
                    }
                    VStack(alignment: .leading, spacing: Space.xs) {
                        HStack(spacing: Space.xs) {
                            notNowButton
                            moreButton
                        }
                        snoozeButton
                    }
                }
            }
            adviceError
            if decision.snoozesLeft == 0 {
                Text(isLunch ? "No snoozes left. Start or skip." : "No snoozes left. Start one, or not now.")
                    .font(.dlCaption)
                    .foregroundStyle(overdue ? DL.critText : DL.warn)
            }
        }
    }

    private var notNowButton: some View {
        Button("Not Now") { model.notNow() }
            .buttonStyle(SecondaryButtonStyle())
            .fixedSize()
            .help("Asks again in 15 minutes")
    }

    @ViewBuilder
    private var moreButton: some View {
        if model.canShowMoreCards {
            Button("Show Three More") { model.showThreeMore() }
                .buttonStyle(LinkButtonStyle())
                .fixedSize()
        }
    }

    private var startButton: some View {
        Button("Start Break") { model.startBreakNow() }
            .buttonStyle(PrimaryButtonStyle())
            .fixedSize()
    }

    private var snoozeButton: some View {
        Button("Snooze \(model.settings.snoozeMinutes) Minutes") { model.snoozeBreak() }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(model.decision.snoozesLeft == 0)
            .fixedSize()
    }

    /// Skip, in the alert text colour, with its reasons in a menu.
    private var skipMenu: some View {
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
        .fixedSize()
        .accessibilityLabel("Skip this break, with a reason")
    }

    private var sessionCard: some View {
        let kind = model.session?.kind
        let minutesLeft = max(1, (model.sessionSecondsRemaining + 59) / 60)
        let paused = model.session?.isPaused == true
        var lines: [String] = []
        if let kind, !kind.isBreakSession { lines.append(kind.sessionNote) }
        lines.append(paused ? "Paused, \(minutesLeft) min left." : "\(minutesLeft) min left.")
        return card(.calm, label: kind?.sessionLabel ?? "In Session",
                    symbol: kind?.symbol ?? "figure.walk",
                    title: model.session?.exercise.name ?? "Break",
                    detail: lines.joined(separator: " ")) {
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
                Button(paused ? "Resume" : "Pause") {
                    if paused { model.resumeSession() } else { model.pauseSession() }
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            HStack(spacing: Space.sm) {
                Button("Open Session") { model.requestWindow?(.session) }
                    .buttonStyle(LinkButtonStyle())
                Button("Stop Without Credit") { model.abandonSession() }
                    .buttonStyle(GhostDestructiveButtonStyle())
            }
            if let session = model.session {
                SessionLiveCountdown(session: session)
            }
        }
    }

    private func snoozedCard(until: Date) -> some View {
        let decision = model.decision
        return card(.warm, label: "Snoozed Until \(Fmt.time.string(from: until))", symbol: "zzz",
                    title: decision.exercise?.name ?? "Movement Break", detail: decision.why) {
            HStack(spacing: Space.xs) {
                Button("Start Break") { model.startBreakNow() }
                    .buttonStyle(PrimaryButtonStyle())
                Text(decision.snoozesLeft == 0 ? "No snoozes left."
                     : "\(Fmt.count(decision.snoozesLeft, "snooze")) left.")
                    .font(.dlCaption)
                    .foregroundStyle(DL.warnSecondary)
            }
        }
    }

    private var idleCard: some View {
        let decision = model.decision
        let title = decision.lunchFirstAt.map { "Lunch at \(Fmt.time.string(from: $0))" }
            ?? decision.exercise.map { "\($0.name), \(model.suggestedMinutes(for: $0)) min" }
            ?? (decision.dueAt.map { "Break at \(Fmt.time.string(from: $0))" } ?? "No Break Planned")
        var detail = decision.why
        // The best card of the break ahead says why in its own two facts.
        if decision.lunchFirstAt == nil, let best = decision.menu?.best,
           best.id == decision.exercise?.id {
            detail = detail.isEmpty ? best.why : "\(detail) \(best.why)."
        } else if let reason = decision.planWhy, !reason.isEmpty {
            detail = detail.isEmpty ? reason : "\(detail) \(reason)"
        }
        if decision.isCappedAtNotification {
            detail += detail.isEmpty ? "Notification only." : " Notification only."
        }
        return card(.neutral, label: decision.menuLabel.isEmpty ? "Next" : decision.menuLabel,
                    symbol: "clock", title: title, detail: detail) {
            HStack(spacing: Space.xs) {
                Button("Start Early") { model.startBreakNow() }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(model.secondsUntilDue == nil)
                if showOnDemand {
                    Button(model.planBusy ? "Asking…" : "What Should I Do Now") {
                        model.askForBreakAdvice()
                    }
                    .buttonStyle(LinkButtonStyle())
                    .disabled(model.planBusy)
                }
            }
            adviceError
        }
    }

    private var notStartedCard: some View {
        let decision = model.decision
        return card(.accent, label: decision.menuLabel.isEmpty ? "Not Started" : decision.menuLabel,
                    symbol: "sunrise", title: "Ready When You Are", detail: decision.why) {
            HStack(spacing: Space.xs) {
                Button("Start Day") { model.startDay() }
                    .buttonStyle(PrimaryButtonStyle())
                Button("Take Today Off") { model.toggleOffToday() }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private var endedCard: some View {
        let metrics = model.todayMetrics
        return card(.calm, label: "Day Complete", symbol: "checkmark",
                    title: metrics.hasReflection ? "Reflection Written" : "Close the Day",
                    detail: metrics.hasReflection
                        ? "\(metrics.movedMinutes) min moving, \(Fmt.count(metrics.breaksTaken, "break")), lunch \(metrics.lunchMinutes) min."
                        : "A two-minute reflection is the last goal of the day.") {
            HStack(spacing: Space.xs) {
                Button("Reflect Now") { model.openReflection() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(metrics.hasReflection)
            }
        }
    }

    private var focusCard: some View {
        let until = model.decision.focusUntil.map { Fmt.time.string(from: $0) } ?? ""
        return card(.calm, label: "Focus Until \(until)", symbol: "moon.zzz",
                    title: "Notification Only",
                    detail: "No overlay while you focus. The time still counts as sitting.") {
            HStack(spacing: Space.xs) {
                Button("End Focus") { model.clearFocus() }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Start Break") { model.startBreakNow() }
                    .buttonStyle(LinkButtonStyle())
            }
        }
    }

    private var waitingCard: some View {
        let decision = model.decision
        let detail: String = decision.waitingForMeeting.map { meeting in
            let end = Fmt.time.string(from: meeting.end)
            return Meetings.isMeetingCandidate(meeting)
                ? "In a meeting until \(end). No overlay lands in a call."
                : "Busy until \(end). No overlay lands during a calendar block."
        } ?? model.media.ignorableMicrophoneApp.map {
            "\($0.name) has the microphone open. Escalation is paused until it stops."
        } ?? "Media in use. Escalation is paused until it stops."
        return card(.calm, label: model.media.summary ?? "Paused", symbol: "pause.fill",
                    title: "Waiting Quietly", detail: detail) {
            CallMenuCards()
            HStack(spacing: Space.xs) {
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
        }
    }

    private var offCard: some View {
        card(.calm, label: "Off Today", symbol: "moon.zzz", title: "No Prompts Until Tomorrow",
             detail: "Streaks are paused, not broken. The next workday starts as normal.") {
            Button("Back On Today") { model.toggleOffToday() }
                .buttonStyle(SecondaryButtonStyle())
        }
    }

    private func confirmationCard(_ pending: PendingConfirmation) -> some View {
        let range = "\(Fmt.time.string(from: pending.startedAt))–\(Fmt.time.string(from: pending.endedAt))"
        return card(.warm, label: pending.amount == nil ? "Confirm the End" : "Log What You Did",
                    symbol: "hand.raised", title: pending.prompt,
                    detail: "\(pending.title), \(range), \(pending.minutes) min. Nothing has been counted yet.") {
            LogAmountControl(pending: pending)
            HStack(spacing: Space.xs) {
                Button(pending.amount == nil ? "Count It" : "Log It") { model.confirmPending(done: true) }
                    .buttonStyle(PrimaryButtonStyle())
                Button("Don't Count") { model.confirmPending(done: false) }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Later") { model.deferConfirmation() }
                    .buttonStyle(LinkButtonStyle())
            }
        }
    }

    // MARK: Pieces

    private var showOnDemand: Bool {
        model.settings.ai.breakPlanning && model.settings.ai.onDemandBreakAdvice
            && model.today?.start != nil && model.today?.end == nil
    }

    @ViewBuilder
    private var adviceError: some View {
        if let error = model.breakAdviceError {
            Text(error)
                .font(.dlCaption)
                .foregroundStyle(DL.critText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
