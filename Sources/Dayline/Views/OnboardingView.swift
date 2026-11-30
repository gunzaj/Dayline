import DaylineCore
import SwiftUI

/// Three short steps on first launch: what Dayline does, what it reads, and the
/// few defaults worth checking before the first day starts. Everything here can
/// be changed later in Settings.
struct OnboardingView: View {
    /// Fixed so the preview keeps its phase across redraws.
    private let previewStart = Date(timeIntervalSince1970: 0)
    @EnvironmentObject private var model: AppModel

    private var step: Int { model.onboardingStep ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    switch step {
                    case 0: welcome
                    case 1: signals
                    default: defaults
                    }
                }
                .padding(28)
            }
            Divider().overlay(DL.line)
            footer
        }
        .frame(width: 620, height: 560)
        .background(DL.window)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Kicker(text: "Step \(step + 1) of 3")
            Text(title)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .tracking(-0.4)
                .foregroundStyle(DL.ink)
            Text(subtitle)
                .font(.system(size: 13.5))
                .foregroundStyle(DL.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var title: String {
        switch step {
        case 0: return "Welcome to Dayline"
        case 1: return "What Dayline can see"
        default: return "A few defaults"
        }
    }

    private var subtitle: String {
        switch step {
        case 0: return "A menu bar coach that gets you out of the chair. Nothing is counted until you confirm it."
        case 1: return "Three optional signals. All are read-only, and all stay on this Mac."
        default: return "You can change all of this later in Settings."
        }
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 12) {
            bullet("figure.stand", "Move, don't measure",
                   "Standing, walking and breaks land in one moving bucket. A session counts only after you start it and confirm the end.")
            bullet("checkmark.seal", "You are the source of truth",
                   "Calendar and activity only suggest. Nothing is credited automatically, and a skipped break is never a failure.")
            bullet("lock", "Local-first",
                   "No account. Your journal, calendar and health data stay on this Mac. AI summaries are optional and use your own key.")
            NoticeCard(title: "One window, one copy",
                       message: "Dayline lives in the menu bar. The first time you quit, look for the dot in the menu bar rather than the Dock.",
                       tint: DL.accent,
                       background: DL.accentSoft)
        }
    }

    private var signals: some View {
        VStack(alignment: .leading, spacing: 10) {
            signalRow(
                symbol: "calendar",
                title: "Calendar",
                detail: "Reads busy events to avoid interrupting calls and to suggest standing blocks. Titles never leave the Mac."
            ) {
                if model.calendarService.authorized {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Connected")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(DL.calmText)
                    .accessibilityElement(children: .combine)
                } else {
                    Button("Allow calendar") { model.requestCalendarAccess() }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
            signalRow(
                symbol: "bell",
                title: "Notifications",
                detail: "The menu bar is the main surface. Notifications are only used for breaks, standing calls and the end of the day."
            ) {
                NotificationPermissionControl(notifications: model.notifications) {
                    model.requestNotificationPermission()
                }
            }
            signalRow(
                symbol: "applewatch",
                title: "Garmin (optional)",
                detail: "Stress, body battery and sleep can tune break timing. Connect it later from Settings → Garmin."
            ) {
                EmptyView()
            }
            Text("You can turn any of these off at any time. Dayline works with none of them.")
                .font(.system(size: 12))
                .foregroundStyle(DL.faint)
        }
    }

    private var defaults: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Move every")
                        .font(.system(size: 13, weight: .semibold))
                    Text("A range keeps the prompts from feeling like a metronome.")
                        .font(.system(size: 12))
                        .foregroundStyle(DL.muted)
                }
                Spacer()
                Stepper("\(model.settings.moveIntervalMin)–\(model.settings.moveIntervalMax) min",
                        value: Binding(
                            get: { model.settings.moveIntervalMin },
                            set: { next in
                                model.updateSettings {
                                    $0.moveIntervalMin = min(next, $0.moveIntervalMax)
                                }
                            }), in: 20...90, step: 5)
                    .fixedSize()
            }
            .padding(12)
            .daylineCard()

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Moving target")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Standing and walking together, per day.")
                        .font(.system(size: 12))
                        .foregroundStyle(DL.muted)
                }
                Spacer()
                Stepper("\(model.settings.standingTargetMinutes) min",
                        value: Binding(
                            get: { model.settings.standingTargetMinutes },
                            set: { next in model.updateSettings { $0.standingTargetMinutes = next } }),
                        in: 30...300, step: 15)
                    .fixedSize()
            }
            .padding(12)
            .daylineCard()

            ToggleRow(title: "Keep standing and walking sessions in the menu bar",
                      subtitle: "A full window only opens for focused breaks like breathing or mobility.",
                      isOn: Binding(
                        get: { model.settings.compactSessions },
                        set: { next in model.updateSettings { $0.compactSessions = next } }))

            ToggleRow(title: "Start the day automatically",
                      subtitle: "Uses your work hours, and only when you are at the Mac.",
                      isOn: Binding(
                        get: { model.settings.autoStartDay },
                        set: { next in model.updateSettings { $0.autoStartDay = next } }))

            // A small, live preview so step three shows rather than describes
            // what a break feels like.
            HStack(alignment: .center, spacing: 14) {
                BreathingSquare(startedAt: previewStart, pausedSeconds: 0,
                                accent: DL.calm, size: 92)
                    .frame(width: 120)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Box breathing")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Four equal sides: in, hold, out, hold. A quiet tone marks each corner.")
                        .font(.system(size: 12))
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 6) {
                Image(systemName: "command")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DL.faint)
                Text("Start a break any time with \(model.settings.breakHotkey.display).")
                    .font(.system(size: 12))
                    .foregroundStyle(DL.muted)
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            if step > 0 {
                Button("Back") {
                    model.onboardingStep = step - 1
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("onboarding.back")
            }
            Spacer()
            Text("Changes save as you go and can be changed later in Settings.")
                .font(.system(size: 11.5))
                .foregroundStyle(DL.faint)
            Button(step >= 2 ? "Start using Dayline" : "Continue") {
                model.advanceOnboarding()
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("onboarding.continue")
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background(DL.panel)
    }

    // MARK: Pieces

    private func bullet(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DL.accentText)
                .frame(width: 22, height: 22)
                .background(Circle().fill(DL.accentSoft))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(DL.ink)
                Text(detail)
                    .font(.system(size: 12.5))
                    .foregroundStyle(DL.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func signalRow<Trailing: View>(symbol: String, title: String, detail: String,
                                           @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DL.accentText)
                .frame(width: 22, height: 22)
                .background(Circle().fill(DL.accentSoft))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(DL.ink)
                Text(detail)
                    .font(.system(size: 12.5))
                    .foregroundStyle(DL.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            trailing()
        }
        .padding(12)
        .daylineCard()
    }
}
