import SwiftUI
import AppKit
import Combine
import DaylineCore

@MainActor
final class SessionUI: ObservableObject {
    /// Kept outside the window so closing and reopening the session window
    /// does not wipe reps, sets or the rest timer.
    static let shared = SessionUI()

    @Published var elapsed: TimeInterval = 0
    @Published var clock = Date()
    @Published var reps = 0
    /// Reps counted in the sets already finished, which can be more than
    /// the target when I keep going.
    @Published var doneReps = 0
    @Published var sets = 1
    /// Rest ends when session elapsed reaches this, so pausing freezes it.
    @Published var restEndsAtElapsed: TimeInterval?
    /// Which activity the rep counters belong to. Reopening the window keeps
    /// them; a different activity starts from zero.
    var sessionID: String?
}

struct SessionView: View {
    @EnvironmentObject private var model: AppModel
    /// The session clock. It ticks once a second only while a session runs.
    @ObservedObject private var clock = AppModel.shared.sessionClock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var ui = SessionUI.shared


    var body: some View {
        Group {
            if let session = model.session {
                // Some exercises stack a 230 pt guidance card, the step list
                // and two button rows. Scrolling keeps the finish buttons
                // reachable even at the window's minimum height.
                ScrollView { content(session) }
            } else if let pending = model.pendingConfirmation {
                confirmation(pending)
            } else {
                VStack(spacing: Space.sm) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 36)).foregroundStyle(DL.calm)
                        .symbolBounceOnAppear()
                    Text("Session finished").font(.dlHeadline)
                    Text("You can close this window.").font(.dlBody).foregroundStyle(DL.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DL.window)
            }
        }
        // Keep this below the window's own minimum height. A larger intrinsic
        // minimum here would clip the bottom controls instead of scrolling.
        .frame(minWidth: 520, minHeight: 480)
        .background(DL.window)
        .onAppear {
            ui.clock = Date()
            // A closed window misses the onChange below, so reset the rep
            // counters here when this is a different activity.
            if ui.sessionID != model.session?.id {
                ui.sessionID = model.session?.id
                ui.reps = 0
                ui.doneReps = 0
                ui.sets = 1
                ui.restEndsAtElapsed = nil
            }
            // Seed from the model instead of resetting, so reopening the
            // window does not flash a zeroed timer.
            if let session = model.session {
                let pausedNow = session.pausedAt.map { max(0, ui.clock.timeIntervalSince($0)) } ?? 0
                ui.elapsed = max(0, ui.clock.timeIntervalSince(session.startedAt)
                                    - session.pausedSeconds - pausedNow)
            }
        }
        .onChange(of: ui.reps) { _, _ in syncCount() }
        .onChange(of: ui.sets) { _, _ in syncCount() }
        .onChange(of: model.session?.id) { _, id in
            ui.elapsed = 0
            ui.clock = Date()
            ui.sessionID = id
            ui.reps = 0
            ui.doneReps = 0
            ui.sets = 1
            ui.restEndsAtElapsed = nil
        }
        .onChange(of: clock.now) { _, date in
            ui.clock = date
            guard let session = model.session else { return }
            // While paused the elapsed time is frozen as well, so the
            // animation stops with the clock instead of running ahead.
            let pausedNow = session.pausedAt.map { max(0, date.timeIntervalSince($0)) } ?? 0
            ui.elapsed = max(0, date.timeIntervalSince(session.startedAt)
                                - session.pausedSeconds - pausedNow)
            if RestCountdown.finished(elapsed: ui.elapsed, endsAtElapsed: ui.restEndsAtElapsed) {
                ui.restEndsAtElapsed = nil
                if session.exercise.guidance == .setsReps {
                    SoundPlayer.tick(enabled: model.settings.sounds)
                }
            }
        }
        .onKeyPress(.space) {
            guard let session = model.session else { return .ignored }
            switch session.exercise.guidance {
            // Counting goes past the target, as the buttons do.
            case .repCounter:
                ui.reps += 1
                if ui.reps % 3 == 0 { SoundPlayer.tick(enabled: model.settings.sounds) }
                return .handled
            case .setsReps:
                guard ui.restEndsAtElapsed == nil else { return .ignored }
                ui.reps += 1
                return .handled
            default:
                return .ignored
            }
        }
    }

    private func content(_ session: BreakSession) -> some View {
        let remaining = TimeInterval(session.secondsRemaining(at: ui.clock))
        return VStack(alignment: .leading, spacing: Space.md) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(session.exercise.name)
                        .font(.dlTitle)
                        .tracking(-0.4)
                        .foregroundStyle(DL.ink)
                    Text("\(session.minutes) min · \(session.exercise.displayTitle)\(session.meetingTitle.map { " · during \($0)" } ?? "")")
                        .font(.dlBody)
                        .foregroundStyle(DL.muted)
                    Text("Started \(Fmt.time.string(from: session.startedAt)) · ends \(Fmt.time.string(from: session.endTime(at: ui.clock)))")
                        .font(.dlCaption.monospacedDigit())
                        .foregroundStyle(DL.muted)
                }
                Spacer()
                Button {
                    model.abandonSession()
                } label: {
                    Text("Stop")
                }
                .buttonStyle(SecondaryButtonStyle())
                .help("Stop now without counting anything")
            }

            HStack(spacing: Space.md) {
                ZStack {
                    Circle().stroke(DL.line, lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: session.progress(at: ui.clock))
                        .stroke(session.isPaused ? DL.warnFill : DL.calm,
                                style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        // The ticker fires once a second; ease across the step
                        // so the ring sweeps instead of ticking.
                        .animation(reduceMotion ? nil : .linear(duration: 1),
                                   value: session.progress(at: ui.clock))
                    VStack(spacing: 1) {
                        Text(clockString(remaining))
                            .font(.dlTitle)
                            .monospacedDigit()
                            .foregroundStyle(DL.ink)
                            .contentTransition(reduceMotion ? .identity : .numericText())
                        Text(session.isPaused ? "paused" : "left").font(.dlCaption).foregroundStyle(DL.muted)
                    }
                }
                .frame(width: 104, height: 104)

                VStack(alignment: .leading, spacing: Space.xxs) {
                    Chip(text: session.exercise.displayTitle, style: session.kind == .boxBreathing ? .calm : .accent,
                         symbol: session.kind.symbol)
                    Text(guidanceLine(session))
                        .font(.dlBody)
                        .foregroundStyle(DL.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Only the time from your start to your confirmed end counts.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                }
                Spacer(minLength: 0)
            }

            guidance(session)

            if !displaySteps(session.exercise).isEmpty {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    SectionHeader(text: "How")
                    ForEach(Array(displaySteps(session.exercise).enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: Space.xs) {
                            Text("\(index + 1)")
                                .font(.dlCaption.weight(.semibold))
                                .foregroundStyle(DL.muted)
                                .frame(width: 14, height: 14)
                                .background(Circle().stroke(DL.line, lineWidth: 1))
                            Text(step)
                                .font(.dlCaption)
                                .foregroundStyle(DL.muted)
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: Space.xs) {
                if session.isPaused {
                    Button("Resume") { model.resumeSession() }
                        .buttonStyle(SecondaryButtonStyle())
                        .accessibilityIdentifier("session.resume")
                } else {
                    Button("Pause") { model.pauseSession() }
                        .buttonStyle(SecondaryButtonStyle())
                        .accessibilityIdentifier("session.pause")
                }
                Button("+5 min") { model.extendSession(minutes: 5) }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("session.extend")
                Spacer()
                Button("Stop Without Credit") { model.abandonSession() }
                    .buttonStyle(GhostDestructiveButtonStyle())
                    .accessibilityIdentifier("session.abandon")
            }

            HStack {
                Text("Closing this window keeps the timer running.")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
                Spacer()
                if model.sessionBelongsToCurrentMeeting {
                    Button("Meeting Ended") { model.endMeetingNow() }
                        .buttonStyle(SecondaryButtonStyle())
                        .accessibilityIdentifier("session.meetingEnded")
                }
                Button(endButtonLabel(session)) { model.endSession() }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("session.finish")
            }
        }
        .padding(Space.lg)
    }

    /// The "How" list reflects any tuned numbers instead of the library copy.
    private func displaySteps(_ exercise: ExerciseDef) -> [String] {
        switch exercise.guidance {
        case .breathingSquare:
            guard let breath = exercise.breath else { return exercise.steps }
            return ["Inhale \(breath.inhale) · top side",
                    "Hold \(breath.hold) · right side",
                    "Exhale \(breath.exhale) · bottom side",
                    "Hold \(breath.holdAfterExhale) · left side"]
        case .intervalTimer:
            guard let interval = exercise.interval else { return exercise.steps }
            return ["\(interval.work) s rock, \(interval.rest) s rest",
                    "\(interval.rounds) rounds", "Keep knees soft"]
        case .setsReps:
            let reps = exercise.targetReps ?? 10
            let sets = exercise.sets ?? 3
            let rest = exercise.restSeconds ?? 30
            return ["\(reps) reps per hand", "Rest \(rest) s", "\(sets) sets"]
        default:
            return exercise.steps
        }
    }

    private func endButtonLabel(_ session: BreakSession) -> String {
        switch session.kind {
        case .standingBlock: return "I'm sitting down"
        case .walkingPad: return "Done walking"
        case .lunch, .outdoorWalk: return "I'm back"
        default: return "Done"
        }
    }

    private func confirmation(_ pending: PendingConfirmation) -> some View {
        VStack(spacing: Space.md) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 42))
                .foregroundStyle(DL.calm)
                .symbolBounceOnAppear()
            Text(pending.prompt)
                .font(.dlTitle)
                .tracking(-0.3)
                .multilineTextAlignment(.center)
                .foregroundStyle(DL.ink)
            Text("\(pending.title) · \(Fmt.time.string(from: pending.startedAt))–\(Fmt.time.string(from: pending.endedAt))")
                .font(.dlBody.monospacedDigit())
                .foregroundStyle(DL.muted)
            if pending.kind == .standingBlock || pending.kind == .walkingPad {
                let metrics = model.todayMetrics
                let target = max(1, model.settings.targets.standingMinutes)
                let total = metrics.movedMinutes + pending.minutes
                VStack(spacing: Space.xxs) {
                    Ring(progress: Double(total) / Double(target),
                         value: "\(total)",
                         label: "of \(target) min",
                         size: 56)
                    Text("+\(pending.minutes) min → \(total) of \(target) min")
                        .font(.dlBody.weight(.semibold))
                        .foregroundStyle(DL.ink)
                }
            }
            if pending.amount != nil {
                // What I actually did, before it is logged.
                LogAmountControl(pending: pending)
                Text("Planned: \(pending.activity?.dose ?? ""). Change it if you did more or less. Nothing has been counted yet.")
                    .font(.dlBody)
                    .foregroundStyle(DL.muted)
                    .multilineTextAlignment(.center)
            } else {
                Text("\(pending.minutes) min will count. Nothing has been counted yet.")
                    .font(.dlBody)
                    .foregroundStyle(DL.muted)
            }
            HStack(spacing: Space.xs) {
                Button(pending.amount == nil ? "Count It" : "Log It") { model.confirmPending(done: true) }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("confirmation.count")
                Button("Don't Count") { model.confirmPending(done: false) }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("confirmation.discard")
                Button("Decide Later") {
                    model.deferConfirmation()
                    model.closeSessionWindow()
                }
                .buttonStyle(LinkButtonStyle())
            }
            .padding(.top, Space.xxs)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(Space.xl)
        .background(DL.window)
    }

    // MARK: Guidance

    @ViewBuilder
    private func guidance(_ session: BreakSession) -> some View {
        switch session.exercise.guidance {
        case .breathingSquare:
            BreathingSquare(startedAt: session.startedAt,
                            pausedSeconds: session.pausedSeconds,
                            pausedAt: session.pausedAt,
                            pattern: session.exercise.breath ?? .box,
                            accent: DL.calm,
                            soundsEnabled: model.settings.sounds)
                .frame(height: 230)
        case .repCounter:
            repContent(session)
        case .stepCards, .poseSequence:
            stepsContent(session)
        case .countdown, .lunchTimer:
            countdownContent(session)
        case .intervalTimer:
            intervalContent(session)
        case .setsReps:
            gripsContent(session)
        }
    }

    /// Tells the model what the counter stands at, so the log starts there.
    private func syncCount() {
        guard let session = model.session else { return }
        switch session.exercise.guidance {
        case .repCounter:
            model.countedReps = ui.reps
        case .setsReps:
            model.countedReps = ui.doneReps + ui.reps
        default:
            break
        }
    }

    private func repContent(_ session: BreakSession) -> some View {
        let target = session.exercise.targetReps ?? 10
        return VStack(spacing: Space.sm) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text("\(ui.reps)")
                    .font(.dlDisplay(58))
                    .monospacedDigit()
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .foregroundStyle(ui.reps >= target ? DL.calm : DL.ink)
                Text("of \(target) reps")
                    .font(.dlBody)
                    .foregroundStyle(DL.muted)
            }
            Meter(progress: Double(ui.reps) / Double(max(1, target)), tint: ui.reps >= target ? DL.calm : DL.accent, height: 8)
                .frame(width: 260)
            HStack(spacing: Space.xs) {
                // Counting goes past the target, so extra reps reach the log.
                Button("−") { ui.reps = max(0, ui.reps - 1) }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(ui.reps == 0)
                    .help("Remove one rep")
                    .accessibilityLabel("Remove one rep")
                Button("＋ One Rep") {
                    ui.reps += 1
                    if ui.reps % 3 == 0 { SoundPlayer.tick(enabled: model.settings.sounds) }
                }
                .buttonStyle(PrimaryButtonStyle())
                Button("Reset") { ui.reps = 0 }
                    .buttonStyle(SecondaryButtonStyle())
            }
            Text(ui.reps > target ? "\(ui.reps - target) more than planned. Nice."
                 : ui.reps == target ? "All reps done. Keep tapping if you do more."
                 : "Slow down on the way down. Two seconds up.")
                .font(.dlCaption)
                .foregroundStyle(DL.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(Space.md)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func stepsContent(_ session: BreakSession) -> some View {
        let steps = session.exercise.steps
        let total = max(1, session.endsAt.timeIntervalSince(session.startedAt))
        // An exercise without steps must still read "Step 1 of 1"; the old
        // subtraction produced "Step 0 of 0" and an index of -1.
        let count = max(1, steps.count)
        let perStep = total / Double(count)
        let index = min(count - 1, max(0, Int(ui.elapsed / perStep)))
        let stepElapsed = ui.elapsed - Double(index) * perStep
        let stepRemaining = max(0, perStep - stepElapsed)
        return VStack(alignment: .leading, spacing: Space.sm) {
            HStack {
                Chip(text: "Step \(index + 1) of \(count)", style: .accent)
                Spacer()
                Text("\(Int(ceil(stepRemaining)))s on this one")
                    .font(.dlCaption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(DL.muted)
            }
            Text(steps.indices.contains(index) ? steps[index] : "Move gently")
                .font(.dlTitle)
                .foregroundStyle(DL.ink)
                .fixedSize(horizontal: false, vertical: true)
            Meter(progress: stepElapsed / max(1, perStep), tint: DL.calm, height: 7)
            HStack(spacing: Space.xxs) {
                ForEach(0..<steps.count, id: \.self) { i in
                    Capsule()
                        .fill(i <= index ? DL.calm : DL.line)
                        .frame(height: 4)
                }
            }
        }
        .padding(Space.md)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func countdownContent(_ session: BreakSession) -> some View {
        VStack(spacing: Space.sm) {
            HStack(spacing: Space.xs) {
                Image(systemName: session.kind == .custom ? "figure.stand" : session.kind.symbol)
                    .font(.system(size: 22))
                    .foregroundStyle(DL.accentText)
                VStack(alignment: .leading, spacing: 1) {
                    Text(countdownHeadline(session))
                        .font(.dlHeadline)
                    Text(countdownDetail(session))
                        .font(.dlCaption)
                        .foregroundStyle(DL.accentText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            ProgressView(value: min(1, ui.elapsed / max(1, session.endsAt.timeIntervalSince(session.startedAt))))
                .tint(DL.calm)
        }
        .padding(Space.md)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.accentSoft))
    }

    private func countdownHeadline(_ session: BreakSession) -> String {
        switch session.kind {
        case .standingBlock: return "Standing. Let the desk do the work."
        case .walkingPad: return "Easy pace. Keep it comfortable."
        case .lunch, .outdoorWalk: return "Away from the Mac."
        default: return "Keep going."
        }
    }

    private func countdownDetail(_ session: BreakSession) -> String {
        switch session.kind {
        case .standingBlock: return "Shift your weight every minute. Only the time until you confirm the end counts."
        case .walkingPad: return "2 km/h to start. Only the time until you confirm the end counts."
        case .lunch: return "Eat away from the screen. Come back when you are done; the welcome-back check-in follows."
        case .outdoorWalk: return "Outside, phone in your pocket. Only the time until you confirm the end counts."
        default: return "The timer keeps running if you close this window."
        }
    }

    private func intervalContent(_ session: BreakSession) -> some View {
        let pattern = session.exercise.interval ?? .balance
        let phase = IntervalPhase(elapsed: ui.elapsed, work: pattern.work,
                                  rest: pattern.rest, rounds: pattern.rounds)
        let isWork = phase.isWork
        let round = phase.round
        let remaining = phase.remaining
        return VStack(spacing: Space.sm) {
            HStack {
                Chip(text: isWork ? "Rock" : "Rest", style: isWork ? .accent : .calm)
                Spacer()
                Text("Round \(round) of \(pattern.rounds)")
                    .font(.dlCaption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(DL.muted)
            }
            Text("\(Int(ceil(remaining)))")
                .font(.dlDisplay(46))
                .monospacedDigit()
                .foregroundStyle(isWork ? DL.ink : DL.calm)
            Text(isWork ? "Small circles, knees soft." : "Step off if you need to.")
                .font(.dlCaption)
                .foregroundStyle(DL.muted)
            Meter(progress: phase.progress,
                  tint: isWork ? DL.accent : DL.calm, height: 7)
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func gripsContent(_ session: BreakSession) -> some View {
        let target = max(1, session.exercise.targetReps ?? 10)
        let totalSets = max(1, session.exercise.sets ?? 3)
        let rest = max(0, session.exercise.restSeconds ?? 30)
        let resting = ui.restEndsAtElapsed != nil
        let restLeft = Int(ceil(RestCountdown.remaining(elapsed: ui.elapsed,
                                                        endsAtElapsed: ui.restEndsAtElapsed)))
        let restProgress = resting
            ? 1 - RestCountdown.remaining(elapsed: ui.elapsed, endsAtElapsed: ui.restEndsAtElapsed) / max(1, TimeInterval(rest))
            : Double(ui.reps) / Double(target)
        return VStack(spacing: Space.sm) {
            HStack {
                ForEach(1...totalSets, id: \.self) { set in
                    HStack(spacing: Space.xxs) {
                        Circle()
                            .fill(set < ui.sets ? DL.calm : (set == ui.sets ? DL.accentSoft : DL.line))
                            .frame(width: 9, height: 9)
                        Text("Set \(set)")
                            .font(.dlCaption.weight(set == ui.sets ? .semibold : .regular))
                            .foregroundStyle(set == ui.sets ? DL.ink : DL.muted)
                    }
                }
                Spacer()
                Text(resting ? "Rest · \(restLeft) s" : "\(target) reps per hand")
                    .font(.dlCaption.monospacedDigit())
                    .foregroundStyle(resting ? DL.calmText : DL.muted)
            }
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text("\(ui.reps)")
                    .font(.dlDisplay(44))
                    .monospacedDigit()
                Text("of \(target)")
                    .font(.dlBody)
                    .foregroundStyle(DL.muted)
            }
            Meter(progress: resting ? restProgress : Double(ui.reps) / Double(target),
                  tint: resting || ui.reps >= target ? DL.calm : DL.accent, height: 7)
            HStack(spacing: Space.xs) {
                Button("−") { ui.reps = max(0, ui.reps - 1) }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(resting || ui.reps == 0)
                    .help("Remove one rep")
                    .accessibilityLabel("Remove one rep")
                Button("＋ Rep") {
                    guard !resting else { return }
                    ui.reps += 1
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(resting)
                Button(resting ? "Skip Rest" : (ui.reps >= target ? "Finish Set" : "Rest \(rest) s")) {
                    if resting {
                        ui.restEndsAtElapsed = nil
                    } else if ui.reps >= target {
                        if ui.sets >= totalSets {
                            model.endSession()
                        } else {
                            ui.doneReps += ui.reps
                            ui.reps = 0
                            ui.sets += 1
                            ui.restEndsAtElapsed = ui.elapsed + TimeInterval(rest)
                        }
                    } else {
                        ui.restEndsAtElapsed = ui.elapsed + TimeInterval(rest)
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    // MARK: Copy

    private func guidanceLine(_ session: BreakSession) -> String {
        let exercise = session.exercise
        switch exercise.guidance {
        case .breathingSquare:
            let pattern = exercise.breath ?? .box
            return "Follow the square clockwise, starting at the top left. "
                + "\(pattern.inhale) in on the top, \(pattern.hold) hold on the right, "
                + "\(pattern.exhale) out on the bottom, \(pattern.holdAfterExhale) hold on the left."
        case .repCounter:
            return "Tap after each rep. \(exercise.targetReps ?? 10) slow reps is the whole set."
        case .stepCards: return "One card at a time. The timer moves you on."
        case .countdown: return "A countdown you can leave running. Come back when it ends."
        case .poseSequence: return "A pose at a time, with a timer for each."
        case .intervalTimer:
            let pattern = exercise.interval ?? .balance
            return "\(pattern.work) seconds on, \(pattern.rest) off. \(pattern.rounds) rounds."
        case .setsReps:
            let sets = exercise.sets ?? 3
            let rest = exercise.restSeconds ?? 30
            return "\(exercise.targetReps ?? 10) reps per hand, \(rest) seconds rest, \(sets) sets."
        case .lunchTimer: return "Thirty minutes away. The Mac stays here."
        }
    }

    private func clockString(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
