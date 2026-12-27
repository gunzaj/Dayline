import AppKit
import DaylineCore
import SwiftUI

// The guided part of a session: one step or set at a time, paced by itself.
// The session window shows it small; the stage shows it across the screen, so
// it can be read from the mat.

/// The step, set or rest that is running now.
struct SessionGuide: View {
    var session: BreakSession
    var script: SessionScript
    /// The stage is read from two metres away.
    var large = false

    var body: some View {
        // Four looks a second, so a rep lands with the voice rather than up
        // to a second after it.
        TimelineView(.periodic(from: session.startedAt, by: 0.25)) { context in
            if let moment = script.moment(at: session.guideSeconds(at: context.date)) {
                content(moment)
            }
        }
    }

    private func content(_ moment: SessionScript.Moment) -> some View {
        let segment = moment.segment
        return VStack(spacing: large ? Space.lg : Space.sm) {
            Text(segment.caption)
                .font(large ? .dlTitle : .dlBody.weight(.semibold))
                .foregroundStyle(DL.muted)
            Text(segment.title)
                .font(large ? .dlDisplay(56) : .dlTitle)
                .foregroundStyle(DL.ink)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.5)
            count(moment)
            Meter(progress: moment.progress, tint: segment.kind == .rest ? DL.calm : DL.accent,
                  height: large ? 12 : 7)
                .frame(maxWidth: large ? 640 : 320)
            Text(moment.next.map { "Next: \($0.title)" } ?? "Last one")
                .font(large ? .dlTitle : .dlBody)
                .foregroundStyle(DL.muted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(segment.title), \(segment.caption)")
        .accessibilityValue(segment.kind == .reps ? "\(moment.reps) of \(segment.reps) reps"
                            : "\(moment.secondsLeft) seconds left")
    }

    @ViewBuilder
    private func count(_ moment: SessionScript.Moment) -> some View {
        let size: CGFloat = large ? 160 : 58
        if moment.segment.kind == .reps {
            HStack(alignment: .firstTextBaseline, spacing: large ? Space.md : Space.xs) {
                Text("\(moment.reps)")
                    .font(.dlDisplay(size))
                    .monospacedDigit()
                    .foregroundStyle(DL.ink)
                Text("of \(moment.segment.reps)")
                    .font(large ? .dlTitle : .dlBody)
                    .foregroundStyle(DL.muted)
            }
        } else {
            Text("\(moment.secondsLeft)")
                .font(.dlDisplay(size))
                .monospacedDigit()
                .foregroundStyle(moment.segment.kind == .rest ? DL.calm : DL.ink)
        }
    }
}

/// Work and rest rounds, for the balance board.
struct IntervalGuide: View {
    var session: BreakSession
    var elapsed: TimeInterval
    var large = false

    var body: some View {
        let pattern = session.exercise.interval ?? .balance
        let phase = IntervalPhase(elapsed: elapsed, work: pattern.work, rest: pattern.rest,
                                  rounds: pattern.rounds)
        VStack(spacing: large ? Space.lg : Space.sm) {
            Text("Round \(phase.round) of \(pattern.rounds)")
                .font(large ? .dlTitle : .dlBody.weight(.semibold))
                .foregroundStyle(DL.muted)
            Text(phase.isWork ? "Rock" : "Rest")
                .font(large ? .dlDisplay(56) : .dlTitle)
                .foregroundStyle(DL.ink)
            Text("\(Int(ceil(phase.remaining)))")
                .font(.dlDisplay(large ? 160 : 46))
                .monospacedDigit()
                .foregroundStyle(phase.isWork ? DL.ink : DL.calm)
            Meter(progress: phase.progress, tint: phase.isWork ? DL.accent : DL.calm,
                  height: large ? 12 : 7)
                .frame(maxWidth: large ? 640 : 320)
            Text(phase.isWork ? "Small circles, knees soft." : "Step off if you need to.")
                .font(large ? .dlTitle : .dlBody)
                .foregroundStyle(DL.muted)
        }
        .frame(maxWidth: .infinity)
    }
}

/// − amount + for a session that was counted.
struct CountedAmountControl: View {
    @EnvironmentObject private var model: AppModel
    var counted: CountedSession

    var body: some View {
        if counted.amount != nil {
            HStack(spacing: Space.xs) {
                Button { model.adjustCounted(by: -1) } label: {
                    Image(systemName: "minus").frame(width: 14, height: 14)
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityLabel("Did less")
                Text(counted.amountText)
                    .font(.dlHeadline.monospacedDigit())
                    .foregroundStyle(DL.ink)
                    .frame(minWidth: 76)
                    .accessibilityLabel("Counted, \(counted.amountText)")
                Button { model.adjustCounted(by: 1) } label: {
                    Image(systemName: "plus").frame(width: 14, height: 14)
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityLabel("Did more")
            }
        }
    }
}

/// The session that was just counted, above the status card: change the
/// amount, or undo it. It leaves by itself after half an hour.
struct CountedRow: View {
    @EnvironmentObject private var model: AppModel
    var counted: CountedSession

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(DL.calm)
                    .accessibilityHidden(true)
                Text("\(counted.title) · \(counted.amountText) counted")
                    .font(.dlBody.weight(.semibold))
                    .foregroundStyle(DL.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Space.xs)
                Button { model.dismissCounted() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(PressableIconStyle())
                .foregroundStyle(DL.muted)
                .help("Hide this. The session stays counted.")
                .accessibilityLabel("Hide")
            }
            HStack(spacing: Space.xs) {
                CountedAmountControl(counted: counted)
                Button("Undo") { model.uncountSession() }
                    .buttonStyle(LinkButtonStyle())
                    .help("Takes it out of the day again")
            }
            if let credit = counted.creditText {
                Text(credit).font(.dlCaption).foregroundStyle(DL.calmText)
            }
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .daylineCard()
        .accessibilityElement(children: .contain)
    }
}

/// What the session window and the stage show once a session is counted.
struct CountedView: View {
    @EnvironmentObject private var model: AppModel
    var counted: CountedSession
    var large = false

    var body: some View {
        VStack(spacing: large ? Space.lg : Space.md) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: large ? 96 : 42))
                .foregroundStyle(DL.calm)
                .symbolBounceOnAppear()
            Text(counted.title)
                .font(large ? .dlDisplay(56) : .dlTitle)
                .foregroundStyle(DL.ink)
                .multilineTextAlignment(.center)
            Text("\(counted.amountText) counted")
                .font(large ? .dlTitle : .dlBody)
                .foregroundStyle(DL.muted)
            CountedAmountControl(counted: counted)
            if let credit = counted.creditText {
                Text(credit).font(.dlBody).foregroundStyle(DL.calmText)
            }
            HStack(spacing: Space.xs) {
                Button("Close") { model.closeSessionWindow() }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                Button("Undo") { model.uncountSession() }
                    .buttonStyle(SecondaryButtonStyle())
                    .help("Takes it out of the day again")
            }
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A guided session across the whole screen. Everything on it also has a key,
/// and none of them is needed: it runs, counts and closes by itself.
struct SessionStageView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var clock = AppModel.shared.sessionClock

    var body: some View {
        Group {
            if let session = model.session {
                running(session)
            } else if let counted = model.countedSession {
                CountedView(counted: counted, large: true)
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DL.window)
        .accessibilityAddTraits(.isModal)
    }

    private func running(_ session: BreakSession) -> some View {
        VStack(spacing: Space.lg) {
            HStack {
                Text(session.exercise.name)
                    .font(.dlTitle)
                    .foregroundStyle(DL.muted)
                Spacer()
                Text(clockText(session.secondsRemaining(at: clock.now)))
                    .font(.dlTitle.monospacedDigit())
                    .foregroundStyle(DL.muted)
                    .accessibilityLabel("Time left")
            }
            Spacer(minLength: 0)
            guide(session)
            if session.isPaused {
                Text("Paused").font(.dlTitle).foregroundStyle(DL.warn)
            }
            Spacer(minLength: 0)
            controls(session)
        }
        .padding(Space.xl)
    }

    @ViewBuilder
    private func guide(_ session: BreakSession) -> some View {
        if let script = session.script {
            SessionGuide(session: session, script: script, large: true)
        } else if session.exercise.guidance == .intervalTimer {
            IntervalGuide(session: session, elapsed: session.activeSeconds(at: clock.now), large: true)
        } else {
            BreathingSquare(startedAt: session.startedAt, pausedSeconds: session.pausedSeconds,
                            pausedAt: session.pausedAt, pattern: session.exercise.breath ?? .box,
                            accent: DL.calm, soundsEnabled: model.breathTones, size: 360)
                .frame(maxWidth: 560)
        }
    }

    private func controls(_ session: BreakSession) -> some View {
        HStack(spacing: Space.sm) {
            Button(session.isPaused ? "Resume" : "Pause") {
                if session.isPaused { model.resumeSession() } else { model.pauseSession() }
            }
            .buttonStyle(SecondaryButtonStyle())
            .keyboardShortcut(.space, modifiers: [])
            .help("Space")
            if session.script != nil {
                Button("Skip Ahead") { model.skipStep() }
                    .buttonStyle(SecondaryButtonStyle())
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .disabled(session.isPaused)
                    .help("Right arrow")
            }
            Button(model.settings.voiceCues ? "Mute Voice" : "Turn Voice On") { model.toggleVoice() }
                .buttonStyle(SecondaryButtonStyle())
                .keyboardShortcut("m", modifiers: [])
                .help("M")
            Button("Done") { model.endSession() }
                .buttonStyle(PrimaryButtonStyle())
                .help("Ends here and counts what you did so far")
            Button("Leave Full Screen") { model.leaveStage() }
                .buttonStyle(LinkButtonStyle())
                .keyboardShortcut(.cancelAction)
                .help("Esc. The session goes on in a window.")
        }
    }

    private func clockText(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
