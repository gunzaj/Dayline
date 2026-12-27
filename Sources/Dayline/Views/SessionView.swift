import SwiftUI
import AppKit
import Combine
import DaylineCore

@MainActor
final class SessionUI: ObservableObject {
    @Published var elapsed: TimeInterval = 0
    @Published var clock = Date()
}

struct SessionView: View {
    @EnvironmentObject private var model: AppModel
    /// The session clock. It ticks once a second only while a session runs.
    @ObservedObject private var clock = AppModel.shared.sessionClock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var ui = SessionUI()


    var body: some View {
        Group {
            if let session = model.session {
                // Some exercises stack a 230 pt guidance card, the step list
                // and two button rows. Scrolling keeps the finish buttons
                // reachable even at the window's minimum height.
                ScrollView { content(session) }
            } else if let pending = model.pendingConfirmation {
                confirmation(pending)
            } else if let counted = model.countedSession {
                CountedView(counted: counted)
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
            // Seed from the model instead of resetting, so reopening the
            // window does not flash a zeroed timer.
            if let session = model.session {
                let pausedNow = session.pausedAt.map { max(0, ui.clock.timeIntervalSince($0)) } ?? 0
                ui.elapsed = max(0, ui.clock.timeIntervalSince(session.startedAt)
                                    - session.pausedSeconds - pausedNow)
            }
        }
        .onChange(of: model.session?.id) { _, _ in
            ui.elapsed = 0
            ui.clock = Date()
        }
        .onChange(of: clock.now) { _, date in
            ui.clock = date
            guard let session = model.session else { return }
            // While paused the elapsed time is frozen as well, so the
            // animation stops with the clock instead of running ahead.
            let pausedNow = session.pausedAt.map { max(0, date.timeIntervalSince($0)) } ?? 0
            ui.elapsed = max(0, date.timeIntervalSince(session.startedAt)
                                - session.pausedSeconds - pausedNow)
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
                    Text("It counts when it ends. You can change or undo it then.")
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
                if session.script == nil {
                    Button("+5 min") { model.extendSession(minutes: 5) }
                        .buttonStyle(SecondaryButtonStyle())
                        .accessibilityIdentifier("session.extend")
                } else {
                    Button("Skip Ahead") { model.skipStep() }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(session.isPaused)
                        .help("Goes to the next step, set or rest")
                        .accessibilityIdentifier("session.skipStep")
                }
                if isGuided(session) {
                    Button { model.toggleVoice() } label: {
                        Image(systemName: model.settings.voiceCues ? "speaker.wave.2" : "speaker.slash")
                            .frame(width: 16, height: 14)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .help(model.settings.voiceCues ? "Mute the voice" : "Turn the voice on")
                    .accessibilityLabel(model.settings.voiceCues ? "Mute the voice" : "Turn the voice on")
                    Button("Full Screen") { model.showStage() }
                        .buttonStyle(SecondaryButtonStyle())
                }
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
            return ["\(reps) reps\(exercise.kind == .gripSets ? " per hand" : "")", "Rest \(rest) s", "\(sets) sets"]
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
                            soundsEnabled: model.breathTones)
                .frame(height: 230)
        case .repCounter, .stepCards, .poseSequence, .setsReps:
            if let script = session.script {
                SessionGuide(session: session, script: script)
                    .padding(Space.md)
                    .daylineCard()
            }
        case .countdown, .lunchTimer:
            countdownContent(session)
        case .intervalTimer:
            IntervalGuide(session: session, elapsed: ui.elapsed)
                .padding(Space.md)
                .daylineCard()
        }
    }

    /// What the voice and the full screen have something to say about.
    private func isGuided(_ session: BreakSession) -> Bool {
        session.script != nil || session.exercise.guidance == .breathingSquare
            || session.exercise.guidance == .intervalTimer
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
        case .standingBlock: return "Shift your weight every minute. The time until you end it counts."
        case .walkingPad: return "2 km/h to start. The time until you end it counts."
        case .lunch: return "Eat away from the screen. Come back when you are done; the welcome-back check-in follows."
        case .outdoorWalk: return "Outside, phone in your pocket. The time until you end it counts."
        default: return "The timer keeps running if you close this window."
        }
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
            return "\(exercise.targetReps ?? 10) reps at a steady pace. Two seconds down, one up."
        case .stepCards: return "One step at a time. It moves on by itself."
        case .countdown: return "A countdown you can leave running. Come back when it ends."
        case .poseSequence: return "A pose at a time, with a timer for each."
        case .intervalTimer:
            let pattern = exercise.interval ?? .balance
            return "\(pattern.work) seconds on, \(pattern.rest) off. \(pattern.rounds) rounds."
        case .setsReps:
            let sets = exercise.sets ?? 3
            let rest = exercise.restSeconds ?? 30
            return "\(exercise.targetReps ?? 10) reps\(exercise.kind == .gripSets ? " per hand" : ""), \(rest) seconds rest, \(sets) sets."
        case .lunchTimer: return "Thirty minutes away. The Mac stays here."
        }
    }

    private func clockString(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
