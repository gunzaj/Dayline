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
                VStack(alignment: .leading, spacing: Space.md) {
                    header
                    switch step {
                    case 0: welcome
                    case 1: signals
                    default: defaults
                    }
                }
                .padding(Space.lg)
            }
            Divider().overlay(DL.line)
            footer
        }
        .frame(width: 620, height: 560)
        .background(DL.window)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text("Step \(step + 1) of 3")
                .font(.dlCaption)
                .foregroundStyle(DL.muted)
            Text(title)
                .font(.dlTitle)
                .tracking(-0.4)
                .foregroundStyle(DL.ink)
            Text(subtitle)
                .font(.dlBody)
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
        case 0: return "A menu bar coach that gets you out of the chair. Only what you start is counted."
        case 1: return "Three optional signals. All are read-only, and all stay on this Mac."
        default: return "You can change all of this later in Settings."
        }
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            bullet("figure.stand", "Move, don't measure",
                   "Standing, walking and breaks land in one moving bucket. A session you start counts when it ends, and you can undo it.")
            bullet("checkmark.seal", "You are the source of truth",
                   "Calendar and activity only suggest. Nothing you did not start is counted without asking, and a skipped break is never a failure.")
            bullet("lock", "Local-first",
                   "No account. Your journal, calendar and health data stay on this Mac. AI summaries are optional and use your own key.")
            NoticeCard(title: "Always in the menu bar",
                       message: "Closing the window keeps Dayline running in the menu bar so break prompts still arrive. Quit from the Dayline menu when you want to stop it completely.",
                       tone: .accent)
        }
    }

    private var signals: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            signalRow(
                symbol: "calendar",
                title: "Calendar",
                detail: "Reads busy events to avoid interrupting calls and to suggest standing blocks. Titles never leave the Mac."
            ) {
                if model.calendarService.authorized {
                    HStack(spacing: Space.xxs) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Connected")
                            .font(.dlBody.weight(.semibold))
                    }
                    .foregroundStyle(DL.calmText)
                    .accessibilityElement(children: .combine)
                } else {
                    Button("Allow Calendar") { model.requestCalendarAccess() }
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
                .font(.dlBody)
                .foregroundStyle(DL.faint)
        }
    }

    private var defaults: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Move every")
                        .font(.dlBody.weight(.semibold))
                    Text("A range keeps the prompts from feeling like a metronome.")
                        .font(.dlBody)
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
            .padding(Space.sm)
            .daylineCard()

            HStack(spacing: Space.sm) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Moving target")
                        .font(.dlBody.weight(.semibold))
                    Text("Standing and walking together, per day.")
                        .font(.dlBody)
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
            .padding(Space.sm)
            .daylineCard()

            ToggleRow(title: "Keep standing and walking sessions in the menu bar",
                      subtitle: "A full window only opens for focused breaks like breathing or mobility.",
                      isOn: Binding(
                        get: { model.settings.compactSessions },
                        set: { next in model.updateSettings { $0.compactSessions = next } }))

            Text("Your day starts when you say so. Dayline asks once it sees you working, or press Start day.")
                .font(.dlBody)
                .foregroundStyle(DL.muted)
                .fixedSize(horizontal: false, vertical: true)

            // A small, live preview so step three shows rather than describes
            // what a break feels like.
            HStack(alignment: .center, spacing: Space.sm) {
                BreathingSquare(startedAt: previewStart, pausedSeconds: 0,
                                accent: DL.calm, size: 92)
                    .frame(width: 120)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Box breathing")
                        .font(.dlBody.weight(.semibold))
                    Text("Four equal sides: in, hold, out, hold. A quiet tone marks each corner.")
                        .font(.dlBody)
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: Space.xs) {
                Image(systemName: "command")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DL.faint)
                Text("Start a break any time with \(model.settings.breakHotkey.display).")
                    .font(.dlBody)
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
                .font(.dlCaption)
                .foregroundStyle(DL.faint)
            Button(step >= 2 ? "Start Using Dayline" : "Continue") {
                model.advanceOnboarding()
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("onboarding.continue")
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.sm)
        .background(DL.panel)
    }

    // MARK: Pieces

    private func bullet(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: Space.sm) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DL.accentText)
                .frame(width: 22, height: 22)
                .background(Circle().fill(DL.accentSoft))
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title)
                    .font(.dlBody.weight(.semibold))
                    .foregroundStyle(DL.ink)
                Text(detail)
                    .font(.dlBody)
                    .foregroundStyle(DL.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func signalRow<Trailing: View>(symbol: String, title: String, detail: String,
                                           @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(alignment: .top, spacing: Space.sm) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DL.accentText)
                .frame(width: 22, height: 22)
                .background(Circle().fill(DL.accentSoft))
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title)
                    .font(.dlBody.weight(.semibold))
                    .foregroundStyle(DL.ink)
                Text(detail)
                    .font(.dlBody)
                    .foregroundStyle(DL.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            trailing()
        }
        .padding(Space.sm)
        .daylineCard()
    }
}
