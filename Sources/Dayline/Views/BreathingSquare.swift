import AppKit
import DaylineCore
import SwiftUI

// MARK: - Breathing square

/// The paced square, kept apart from the session window so a change to the
/// breathing cue does not recompile the whole view.
struct BreathingSquare: View {
    var startedAt: Date
    var pausedSeconds: TimeInterval
    var pausedAt: Date?
    var pattern: BreathPattern = .box
    var accent: Color
    var soundsEnabled: Bool = false
    /// A smaller square is used as the onboarding preview.
    var size: CGFloat = 180
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var side: CGFloat { size }
    private var corner: CGFloat { size * 0.1 }

    var body: some View {
        // A display-linked clock keeps the line and the dot moving together
        // instead of stepping once a second. It stops while the session is
        // paused. Reduce Motion drops to one frame a second so the breathing
        // cue still advances without a constantly animating view.
        TimelineView(.animation(minimumInterval: reduceMotion ? 1 : 1.0 / 30.0,
                                paused: pausedAt != nil)) { context in
            let pausedNow = pausedAt.map { max(0, context.date.timeIntervalSince($0)) } ?? 0
            let elapsed = max(0, context.date.timeIntervalSince(startedAt)
                                - pausedSeconds - pausedNow)
            let moment = BreathMoment(elapsed: elapsed, pattern: pattern)
            VStack(spacing: Space.sm) {
                square(moment)
                    .frame(width: side, height: side)
                    .frame(height: size + 20)
                HStack(spacing: Space.xxs) {
                    ForEach(0..<4, id: \.self) { index in
                        Capsule()
                            .fill(index <= moment.phaseIndex ? accent : DL.line)
                            .frame(width: 42, height: 4)
                    }
                }
                .onChange(of: moment.phaseIndex) { _, _ in
                    SoundPlayer.breathCue(enabled: soundsEnabled)
                    // The cue is visual and audible; VoiceOver gets the phase
                    // as a short announcement so the practice stays usable
                    // with the screen off the square.
                    if NSWorkspace.shared.isVoiceOverEnabled {
                        NSAccessibility.post(
                            element: NSApp as Any,
                            notification: .announcementRequested,
                            userInfo: [.announcement: moment.phaseName])
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Box breathing")
            .accessibilityValue("\(moment.phaseName), \(moment.secondsLeft) seconds left")
        }
        .frame(maxWidth: .infinity)
        .padding(Space.sm)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    /// A rounded square that starts at the top-left corner and runs clockwise,
    /// so each phase is exactly one side: the top for breathing in, the right
    /// for the hold, the bottom for breathing out and the left for the second
    /// hold. The four quarters of the path are equal, so the phase changes on
    /// the corners instead of halfway along a side.
    private var squarePath: Path {
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        let radius = corner
        // Start halfway around the top-left corner, so every quarter of the
        // path is half a corner, one full side and half the next corner.
        let start = radius * (1 - 0.70710678)
        var path = Path()
        path.move(to: CGPoint(x: start, y: start))
        path.addArc(center: CGPoint(x: radius, y: radius),
                    radius: radius, startAngle: .degrees(225), endAngle: .degrees(270),
                    clockwise: false)
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addArc(center: CGPoint(x: rect.maxX - radius, y: radius),
                    radius: radius, startAngle: .degrees(270), endAngle: .degrees(360),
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
                    radius: radius, startAngle: .degrees(180), endAngle: .degrees(225),
                    clockwise: false)
        path.closeSubpath()
        return path
    }

    private func square(_ moment: BreathMoment) -> some View {
        let path = squarePath
        // The dot rides the very same path as the stroke, so the two cannot
        // drift apart regardless of where the shape's path starts.
        let progress = max(0.0001, moment.progress)
        let dot = path.trimmedPath(from: 0, to: progress).currentPoint
            ?? CGPoint(x: corner * (1 - 0.70710678), y: corner * (1 - 0.70710678))
        let within = moment.progress * 4 - Double(moment.phaseIndex)
        let halo = BreathHalo.scale(phaseIndex: moment.phaseIndex, within: within,
                                    reduceMotion: reduceMotion)
        return ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(accent.opacity(0.08))
                .frame(width: side * halo, height: side * halo)
                .position(x: side / 2, y: side / 2)
            path.stroke(DL.line, lineWidth: 1.5)
            path.trimmedPath(from: 0, to: progress)
                .stroke(accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
            Circle()
                .fill(accent)
                .frame(width: 12, height: 12)
                .position(x: dot.x, y: dot.y)
                .shadow(color: accent.opacity(0.4), radius: 8)
            VStack(spacing: Space.xxs) {
                Text(moment.phaseName)
                    .font(size > 200 ? .dlDisplay(28) : .dlHeadline)
                    .foregroundStyle(DL.ink)
                Text("\(moment.secondsLeft)")
                    .font(.dlDisplay(max(30, size / 6)))
                    .monospacedDigit()
                    .foregroundStyle(accent)
            }
        }
    }
}
