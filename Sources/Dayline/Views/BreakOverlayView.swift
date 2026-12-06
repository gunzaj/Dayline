import DaylineCore
import SwiftUI

/// The full-screen prompt. It lives apart from the popover so a change to the
/// overlay does not recompile the whole popover, and so the window code that
/// presents it has one obvious view to host.
struct BreakOverlayView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
            // A light wash keeps the card legible without hiding the desktop;
            // the old 94% layer made the blur pointless.
            Color.bgCanvas.opacity(0.28).ignoresSafeArea()
            VStack(spacing: 16) {
                ZStack {
                    Circle().fill(DL.accentSoft).frame(width: 62, height: 62)
                    Image(systemName: model.decision.kind?.symbol ?? "figure.walk")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(DL.accentText)
                }
                Kicker(text: "Dayline · break due")
                Text(model.decision.exercise?.name ?? "Time to move")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .tracking(-0.4)
                    .foregroundStyle(DL.ink)
                Text("\(breakLength) · \(model.decision.kind?.title ?? "Movement")")
                    .font(.system(size: 13))
                    .foregroundStyle(DL.muted)
                Text(model.decision.why)
                    .font(.system(size: 14))
                    .foregroundStyle(DL.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 400)
                if let reason = model.decision.planWhy, !reason.isEmpty {
                    Text(reason)
                        .font(.system(size: 13))
                        .foregroundStyle(DL.accentText)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 400)
                }
                HStack(spacing: 10) {
                    Button("Start \(breakLength)") { model.startBreakNow() }
                        .buttonStyle(PrimaryButtonStyle())
                    Button("Snooze \(model.settings.snoozeMinutes) min") { model.snoozeBreak() }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(model.decision.snoozesLeft == 0)
                    Menu {
                        ForEach(model.decision.kind == .lunch
                                ? SkipReason.offered + [.ateAtDesk]
                                : SkipReason.offered) { reason in
                            Button(reason.label) { model.skipBreak(reason: reason) }
                        }
                    } label: {
                        Text("Skip")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(DL.critText)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
                .padding(.top, 4)
                if model.decision.snoozesLeft == 0 {
                    Text("No snoozes left. Start or skip.")
                        .font(.system(size: 11))
                        .foregroundStyle(DL.warn)
                }
                Text("Escalation stops while camera, microphone or screen sharing is on.")
                    .font(.system(size: 12))
                    .foregroundStyle(DL.muted)
                    .padding(.top, 2)
            }
            .padding(32)
            .frame(maxWidth: 480)
            .background(
                RoundedRectangle(cornerRadius: Radius.overlayCard, style: .continuous)
                    .fill(DL.panel)
                    .shadow(color: Color.textPrimary.opacity(0.10), radius: 24, x: 0, y: 12)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.overlayCard, style: .continuous)
                    .strokeBorder(DL.line, lineWidth: 1)
            )
            .overlay(alignment: .topTrailing) {
                Button {
                    model.dismissBreakPrompt()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableIconStyle())
                .foregroundStyle(DL.muted)
                .padding(8)
                .help("Hide until the next escalation (it will not snooze)")
                .accessibilityLabel("Hide until the next escalation")
            }
        }
        .onExitCommand { model.dismissBreakPrompt() }
        .onKeyPress(.return) {
            model.startBreakNow()
            return .handled
        }
        .accessibilityAddTraits(.isModal)
    }

    private var breakLength: String {
        guard let exercise = model.decision.exercise else { return "2 min" }
        return "\(exercise.minutes(for: model.decision.gapMinutes ?? 60)) min"
    }
}
