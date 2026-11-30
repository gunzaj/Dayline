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
    @Published var sets = 1
    @Published var restUntil: Date?
    /// Which activity the rep counters belong to. Reopening the window keeps
    /// them; a different activity starts from zero.
    var sessionID: String?
}

struct SessionView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var ui = SessionUI.shared

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            if let session = model.session {
                content(session)
            } else if let pending = model.pendingConfirmation {
                confirmation(pending)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 36)).foregroundStyle(DL.calm)
                    Text("Break finished").font(.system(size: 16, weight: .semibold))
                    Text("You can close this window.").font(.system(size: 12)).foregroundStyle(DL.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DL.window)
            }
        }
        .frame(minWidth: 520, minHeight: 600)
        .background(DL.window)
        .onAppear {
            ui.clock = Date()
            // A closed window misses the onChange below, so reset the rep
            // counters here when this is a different activity.
            if ui.sessionID != model.session?.id {
                ui.sessionID = model.session?.id
                ui.reps = 0
                ui.sets = 1
                ui.restUntil = nil
            }
            // Seed from the model instead of resetting, so reopening the
            // window does not flash a zeroed timer.
            if let session = model.session {
                let pausedNow = session.pausedAt.map { max(0, ui.clock.timeIntervalSince($0)) } ?? 0
                ui.elapsed = max(0, ui.clock.timeIntervalSince(session.startedAt)
                                    - session.pausedSeconds - pausedNow)
            }
        }
        .onChange(of: model.session?.id) { _, id in
            ui.elapsed = 0
            ui.clock = Date()
            ui.sessionID = id
            ui.reps = 0
            ui.sets = 1
            ui.restUntil = nil
        }
        .onReceive(ticker) { date in
            ui.clock = date
            guard let session = model.session else { return }
            // While paused the elapsed time is frozen as well, so the
            // animation stops with the clock instead of running ahead.
            let pausedNow = session.pausedAt.map { max(0, date.timeIntervalSince($0)) } ?? 0
            ui.elapsed = max(0, date.timeIntervalSince(session.startedAt)
                                - session.pausedSeconds - pausedNow)
            if let rest = ui.restUntil, date >= rest {
                ui.restUntil = nil
            }
        }
    }

    private func content(_ session: BreakSession) -> some View {
        let remaining = TimeInterval(session.secondsRemaining(at: ui.clock))
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Kicker(text: session.isLunch ? "Lunch away from desk" : "Guided break")
                    Text(session.exercise.name)
                        .font(.system(size: 26, weight: .bold))
                        .tracking(-0.4)
                        .foregroundStyle(DL.ink)
                    Text("\(session.minutes) min · \(session.exercise.displayTitle)\(session.meetingTitle.map { " · during \($0)" } ?? "")")
                        .font(.system(size: 12))
                        .foregroundStyle(DL.muted)
                    Text("Started \(Fmt.time.string(from: session.startedAt)) · ends \(Fmt.time.string(from: session.endTime(at: ui.clock)))")
                        .font(.system(size: 11, design: .monospaced))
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

            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(DL.line, lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: session.progress(at: ui.clock))
                        .stroke(session.isPaused ? DL.warnFill : DL.calm,
                                style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 1) {
                        Text(clockString(remaining))
                            .font(.system(size: 24, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(DL.ink)
                        Text(session.isPaused ? "paused" : "left").font(.system(size: 10.5)).foregroundStyle(DL.muted)
                    }
                }
                .frame(width: 104, height: 104)

                VStack(alignment: .leading, spacing: 5) {
                    Chip(text: session.exercise.displayTitle, style: session.kind == .boxBreathing ? .calm : .accent,
                         symbol: session.kind.symbol)
                    Text(guidanceLine(session))
                        .font(.system(size: 13))
                        .foregroundStyle(DL.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Only the time from your start to your confirmed end counts.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(DL.muted)
                }
                Spacer(minLength: 0)
            }

            guidance(session)

            if !displaySteps(session.exercise).isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow(text: "How")
                    ForEach(Array(displaySteps(session.exercise).enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 7) {
                            Text("\(index + 1)")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(DL.muted)
                                .frame(width: 14, height: 14)
                                .background(Circle().stroke(DL.line, lineWidth: 1))
                            Text(step)
                                .font(.system(size: 11.5))
                                .foregroundStyle(DL.muted)
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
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
                Button("Stop without credit") { model.abandonSession() }
                    .buttonStyle(GhostDestructiveButtonStyle())
                    .accessibilityIdentifier("session.abandon")
            }

            HStack {
                Text("Closing this window keeps the timer running.")
                    .font(.system(size: 10))
                    .foregroundStyle(DL.muted)
                Spacer()
                Button(endButtonLabel(session)) { model.endSession() }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("session.finish")
            }
        }
        .padding(24)
    }

    /// The "How" list reflects any tuned numbers instead of the library copy.
    private func displaySteps(_ exercise: ExerciseDef) -> [String] {
        switch exercise.guidance {
        case .breathingSquare:
            guard let breath = exercise.breath else { return exercise.steps }
            return ["Inhale \(breath.inhale)", "Hold \(breath.hold)",
                    "Exhale \(breath.exhale)", "Hold \(breath.holdAfterExhale)"]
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
        case .lunch: return "I'm back"
        default: return "Done"
        }
    }

    private func confirmation(_ pending: PendingConfirmation) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 42))
                .foregroundStyle(DL.calm)
            Text(pending.prompt)
                .font(.system(size: 22, weight: .bold))
                .tracking(-0.3)
                .multilineTextAlignment(.center)
                .foregroundStyle(DL.ink)
            Text("\(pending.title) · \(Fmt.time.string(from: pending.startedAt))–\(Fmt.time.string(from: pending.endedAt))")
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(DL.muted)
            Text("\(pending.minutes) min will count. Nothing has been counted yet.")
                .font(.system(size: 12))
                .foregroundStyle(DL.muted)
            HStack(spacing: 10) {
                Button("Count it") { model.confirmPending(done: true) }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("confirmation.count")
                Button("Don't count") { model.confirmPending(done: false) }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("confirmation.discard")
                Button("Decide later") {
                    model.deferConfirmation()
                    model.closeSessionWindow()
                }
                .buttonStyle(LinkButtonStyle())
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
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
                            accent: DL.calm)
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

    private func repContent(_ session: BreakSession) -> some View {
        let target = session.exercise.targetReps ?? 10
        return VStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(ui.reps)")
                    .font(.system(size: 58, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ui.reps >= target ? DL.calm : DL.ink)
                Text("of \(target) reps")
                    .font(.system(size: 14))
                    .foregroundStyle(DL.muted)
            }
            Meter(progress: Double(ui.reps) / Double(max(1, target)), tint: ui.reps >= target ? DL.calm : DL.accent, height: 8)
                .frame(width: 260)
            HStack(spacing: 10) {
                Button("＋ One rep") {
                    if ui.reps < target { ui.reps += 1 }
                    if ui.reps % 3 == 0 { SoundPlayer.tick(enabled: model.settings.sounds) }
                }
                .buttonStyle(PrimaryButtonStyle())
                Button("Reset") { ui.reps = 0 }
                    .buttonStyle(SecondaryButtonStyle())
            }
            Text(ui.reps >= target ? "All reps done. Nice." : "Slow down on the way down. Two seconds up.")
                .font(.system(size: 11.5))
                .foregroundStyle(DL.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func stepsContent(_ session: BreakSession) -> some View {
        let steps = session.exercise.steps
        let total = max(1, session.endsAt.timeIntervalSince(session.startedAt))
        let perStep = total / Double(max(1, steps.count))
        let index = min(steps.count - 1, Int(ui.elapsed / perStep))
        let stepElapsed = ui.elapsed - Double(index) * perStep
        let stepRemaining = max(0, perStep - stepElapsed)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Chip(text: "Step \(index + 1) of \(steps.count)", style: .accent)
                Spacer()
                Text("\(Int(ceil(stepRemaining)))s on this one")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(DL.muted)
            }
            Text(steps.indices.contains(index) ? steps[index] : "Move gently")
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(DL.ink)
                .fixedSize(horizontal: false, vertical: true)
            Meter(progress: stepElapsed / max(1, perStep), tint: DL.calm, height: 7)
            HStack(spacing: 5) {
                ForEach(0..<steps.count, id: \.self) { i in
                    Capsule()
                        .fill(i <= index ? DL.calm : DL.line)
                        .frame(height: 4)
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func countdownContent(_ session: BreakSession) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: session.kind == .lunch ? "fork.knife" : (session.kind == .walkingPad ? "figure.walk" : "figure.stand"))
                    .font(.system(size: 22))
                    .foregroundStyle(DL.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(countdownHeadline(session))
                        .font(.system(size: 14, weight: .semibold))
                    Text(countdownDetail(session))
                        .font(.system(size: 11.5))
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            ProgressView(value: min(1, ui.elapsed / max(1, session.endsAt.timeIntervalSince(session.startedAt))))
                .tint(DL.calm)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.accentSoft))
    }

    private func countdownHeadline(_ session: BreakSession) -> String {
        switch session.kind {
        case .standingBlock: return "Standing. Let the desk do the work."
        case .walkingPad: return "Easy pace. No sprinting."
        case .lunch: return "Away from the Mac."
        default: return "Keep going."
        }
    }

    private func countdownDetail(_ session: BreakSession) -> String {
        switch session.kind {
        case .standingBlock: return "Shift your weight every minute. Only the time until you confirm the end counts."
        case .walkingPad: return "2 km/h to start. Only the time until you confirm the end counts."
        case .lunch: return "Eat away from the screen. Come back when you are done; the welcome-back check-in follows."
        default: return "The timer keeps running if you close this window."
        }
    }

    private func intervalContent(_ session: BreakSession) -> some View {
        let pattern = session.exercise.interval ?? .balance
        let work = Double(pattern.work)
        let rest = Double(pattern.rest)
        let cycle = work + rest
        let inCycle = ui.elapsed.truncatingRemainder(dividingBy: cycle)
        let isWork = inCycle < work
        let round = min(pattern.rounds, Int(ui.elapsed / cycle) + 1)
        let remaining = isWork ? work - inCycle : cycle - inCycle
        return VStack(spacing: 10) {
            HStack {
                Chip(text: isWork ? "Rock" : "Rest", style: isWork ? .accent : .calm)
                Spacer()
                Text("Round \(round) of \(pattern.rounds)")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(DL.muted)
            }
            Text("\(Int(ceil(remaining)))")
                .font(.system(size: 46, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isWork ? DL.ink : DL.calm)
            Text(isWork ? "Small circles, knees soft." : "Step off if you need to.")
                .font(.system(size: 11.5))
                .foregroundStyle(DL.muted)
            Meter(progress: isWork ? inCycle / work : (inCycle - work) / rest,
                  tint: isWork ? DL.accent : DL.calm, height: 7)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func gripsContent(_ session: BreakSession) -> some View {
        let target = session.exercise.targetReps ?? 10
        let totalSets = max(1, session.exercise.sets ?? 3)
        let rest = max(0, session.exercise.restSeconds ?? 30)
        let resting = ui.restUntil != nil
        return VStack(spacing: 10) {
            HStack {
                ForEach(1...totalSets, id: \.self) { set in
                    HStack(spacing: 4) {
                        Circle()
                            .fill(set < ui.sets ? DL.calm : (set == ui.sets ? DL.accentSoft : DL.line))
                            .frame(width: 9, height: 9)
                        Text("Set \(set)")
                            .font(.system(size: 11, weight: set == ui.sets ? .semibold : .regular))
                            .foregroundStyle(set == ui.sets ? DL.ink : DL.muted)
                    }
                }
                Spacer()
                Text(resting ? "Rest" : "\(target) reps per hand")
                    .font(.system(size: 11))
                    .foregroundStyle(DL.muted)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(ui.reps)")
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("of \(target)")
                    .font(.system(size: 13))
                    .foregroundStyle(DL.muted)
            }
            Meter(progress: Double(ui.reps) / Double(target), tint: ui.reps >= target ? DL.calm : DL.accent, height: 7)
            HStack(spacing: 8) {
                Button("＋ Rep") {
                    guard !resting else { return }
                    ui.reps = min(target, ui.reps + 1)
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(resting)
                Button(resting ? "Skip rest" : (ui.reps >= target ? "Finish set" : "Rest \(rest) s")) {
                    if resting {
                        ui.restUntil = nil
                    } else if ui.reps >= target {
                        if ui.sets >= totalSets {
                            model.endSession()
                        } else {
                            ui.reps = 0
                            ui.sets += 1
                            ui.restUntil = Date().addingTimeInterval(TimeInterval(rest))
                        }
                    } else {
                        ui.restUntil = Date().addingTimeInterval(TimeInterval(rest))
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    // MARK: Copy

    private func guidanceLine(_ session: BreakSession) -> String {
        let exercise = session.exercise
        switch exercise.guidance {
        case .breathingSquare:
            let pattern = exercise.breath ?? .box
            return "Follow the square. \(pattern.inhale) in, \(pattern.hold) hold, "
                + "\(pattern.exhale) out, \(pattern.holdAfterExhale) hold."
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

// MARK: - Breathing square

struct BreathingSquare: View {
    var startedAt: Date
    var pausedSeconds: TimeInterval
    var pausedAt: Date?
    var pattern: BreathPattern = .box
    var accent: Color

    private let side: CGFloat = 180
    private let corner: CGFloat = 18

    var body: some View {
        // A display-linked clock keeps the line and the dot moving together
        // instead of stepping once a second. It stops while the session is
        // paused.
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: pausedAt != nil)) { context in
            let pausedNow = pausedAt.map { max(0, context.date.timeIntervalSince($0)) } ?? 0
            let elapsed = max(0, context.date.timeIntervalSince(startedAt)
                                - pausedSeconds - pausedNow)
            let moment = Moment(elapsed: elapsed, pattern: pattern)
            VStack(spacing: 10) {
                square(moment)
                    .frame(width: side, height: side)
                    .frame(height: 200)
                HStack(spacing: 5) {
                    ForEach(0..<4, id: \.self) { index in
                        Capsule()
                            .fill(index <= moment.phaseIndex ? accent : DL.line)
                            .frame(width: 42, height: 4)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    /// A rounded square that starts at the top centre and runs clockwise, so
    /// each breathing phase ends at the middle of a side.
    private var squarePath: Path {
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        let radius = corner
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addArc(center: CGPoint(x: rect.maxX - radius, y: rect.minY + radius),
                    radius: radius, startAngle: .degrees(-90), endAngle: .degrees(0),
                    clockwise: false)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addArc(center: CGPoint(x: rect.maxX - radius, y: rect.maxY - radius),
                    radius: radius, startAngle: .degrees(0), endAngle: .degrees(90),
                    clockwise: false)
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addArc(center: CGPoint(x: rect.minX + radius, y: rect.maxY - radius),
                    radius: radius, startAngle: .degrees(90), endAngle: .degrees(180),
                    clockwise: false)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addArc(center: CGPoint(x: rect.minX + radius, y: rect.minY + radius),
                    radius: radius, startAngle: .degrees(180), endAngle: .degrees(270),
                    clockwise: false)
        path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
        path.closeSubpath()
        return path
    }

    private func square(_ moment: Moment) -> some View {
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        let path = squarePath
        // The dot rides the very same path as the stroke, so the two cannot
        // drift apart regardless of where the shape's path starts.
        let progress = max(0.0001, moment.perimeterProgress)
        let dot = path.trimmedPath(from: 0, to: progress).currentPoint
            ?? CGPoint(x: rect.midX, y: rect.minY)
        return ZStack {
            path.stroke(DL.line, lineWidth: 1.5)
            path.trimmedPath(from: 0, to: progress)
                .stroke(accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
            Circle()
                .fill(accent)
                .frame(width: 12, height: 12)
                .position(x: dot.x, y: dot.y)
                .shadow(color: accent.opacity(0.4), radius: 8)
            VStack(spacing: 2) {
                Text(moment.phaseName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DL.ink)
                Text("\(moment.secondsLeft)")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(accent)
            }
        }
    }

    /// Everything the square needs at one instant of the breathing cycle.
    private struct Moment {
        var phaseIndex: Int
        var phaseName: String
        var secondsLeft: Int
        var perimeterProgress: Double

        init(elapsed: TimeInterval, pattern: BreathPattern) {
            let phases = pattern.phases
            let cycleLength = Double(max(1, pattern.cycle))
            let position = elapsed.truncatingRemainder(dividingBy: cycleLength)

            var index = phases.count - 1
            var phaseStart = 0.0
            for (candidate, phase) in phases.enumerated() {
                let phaseEnd = phaseStart + Double(max(1, phase.seconds))
                if position < phaseEnd {
                    index = candidate
                    break
                }
                phaseStart = phaseEnd
            }
            let duration = Double(max(1, phases[index].seconds))
            let within = max(0, min(duration, position - phaseStart))

            phaseIndex = index
            phaseName = phases[index].name
            secondsLeft = max(1, Int(ceil(duration - within)))
            perimeterProgress = max(0, min(1, position / cycleLength))
        }
    }
}
