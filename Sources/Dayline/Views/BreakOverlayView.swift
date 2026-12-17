import DaylineCore
import SwiftUI

/// The full-screen prompt. It lives apart from the popover so a change to the
/// overlay does not recompile the whole popover, and so the window code that
/// presents it has one obvious view to host.
/// Whether the overlay has arrived. One flag drives the whole entrance, so
/// the backdrop and the card cannot fall out of step.
final class BreakOverlayUI: ObservableObject {
    @Published var shown = false
    @Published var menuPage = 0
    /// Which menu card the pointer is over. A hover-out from the card just
    /// left must not clear the card just entered.
    @Published var hoveredCardID: String?
}

struct BreakOverlayView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var ui = BreakOverlayUI()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // One entrance: the backdrop fades in, and the card rises with
            // everything on it. Nothing inside the card moves on its own.
            Group {
                Rectangle()
                    .fill(.ultraThinMaterial)
                // A light wash keeps the card legible without hiding the
                // desktop; the old 94% layer made the blur pointless.
                Color.bgCanvas.opacity(0.28)
            }
            .ignoresSafeArea()
            .opacity(ui.shown ? 1 : 0)
            .animation(.easeOut(duration: 0.2), value: ui.shown)

            card
                .scaleEffect(ui.shown || reduceMotion ? 1 : 0.96)
                .opacity(ui.shown ? 1 : 0)
                .animation(reduceMotion ? .easeOut(duration: 0.2) : Motion.curve(0.32), value: ui.shown)
        }
        .onAppear { ui.shown = true }
        .onExitCommand { model.dismissBreakPrompt() }
        .onDisappear {
            ui.hoveredCardID = nil
            NSCursor.arrow.set()
        }
        .onChange(of: model.decision.exercise?.id) { _, _ in
            ui.menuPage = 0
        }
        .onKeyPress(.return) {
            if showsMenu, let first = menuCards.first {
                model.startFromMenu(first)
            } else {
                model.startBreakNow()
            }
            return .handled
        }
        .onKeyPress(characters: .decimalDigits) { press in
            guard showsMenu, let digit = press.characters.first,
                  let number = Int(String(digit)), (1...3).contains(number),
                  menuCards.indices.contains(number - 1) else { return .ignored }
            model.startFromMenu(menuCards[number - 1])
            return .handled
        }
        .accessibilityAddTraits(.isModal)
    }

    private var menuOptions: [ExerciseDef] { model.overlayMenuExercises() }
    private var showsMenu: Bool {
        model.decision.kind != .lunch && !menuOptions.isEmpty
    }
    private var menuCards: [ExerciseDef] {
        let start = max(0, ui.menuPage) * 3
        guard start < menuOptions.count else { return Array(menuOptions.prefix(3)) }
        return Array(menuOptions.dropFirst(start).prefix(3))
    }
    private var menuPageCount: Int { max(1, (menuOptions.count + 2) / 3) }
    private var menuSummary: String {
        ui.menuPage == 0 ? "Return starts the best fit." : "Return starts the first option."
    }

    private var card: some View {
        VStack(spacing: Space.md) {
            ZStack {
                Circle().fill(DL.accentSoft).frame(width: 62, height: 62)
                Image(systemName: model.decision.kind?.symbol ?? "figure.walk")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(DL.accentText)
                    .symbolBounceOnAppear()
            }
            VStack(spacing: Space.xxs) {
                Text(model.decision.exercise?.name ?? "Time to Move")
                    .font(.dlTitle)
                    .foregroundStyle(DL.ink)
                    .multilineTextAlignment(.center)
                Text(summary)
                    .font(.dlBody)
                    .foregroundStyle(DL.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 400)
            }
            if showsMenu {
                VStack(spacing: Space.xs) {
                    ForEach(Array(menuCards.enumerated()), id: \.element.id) { index, exercise in
                        overlayCard(exercise, key: "\(index + 1)")
                    }
                    HStack(spacing: Space.sm) {
                        if ui.menuPage + 1 < menuPageCount {
                            Button("Show Three More") { ui.menuPage += 1 }
                                .buttonStyle(LinkButtonStyle())
                        }
                        if ui.menuPage > 0 {
                            Button("Best Fit") { ui.menuPage = 0 }
                                .buttonStyle(LinkButtonStyle())
                        }
                    }
                    Text(menuSummary)
                        .font(.dlCaption)
                        .foregroundStyle(DL.faint)
                }
            }
            HStack(spacing: Space.xs) {
                if !showsMenu {
                    Button { model.startBreakNow() } label: {
                        HStack(spacing: Space.xs) {
                            Text("Start Break")
                            Keycap(symbol: "return", label: "Return")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }
                Button("Snooze \(model.settings.snoozeMinutes) Minutes") { model.snoozeBreak() }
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
                        .font(.dlBody.weight(.semibold))
                        .foregroundStyle(DL.critText)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .padding(.top, Space.xxs)
            VStack(spacing: Space.xxs) {
                if model.decision.snoozesLeft == 0 {
                    Text("No snoozes left. Start or skip.")
                        .foregroundStyle(DL.warn)
                }
                Text("Escalation stops while camera, microphone or screen sharing is on.")
                    .foregroundStyle(DL.faint)
            }
            .font(.dlCaption)
            .multilineTextAlignment(.center)
        }
        .padding(Space.xl)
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
            HStack(spacing: Space.xxs) {
                Text("esc")
                    .font(.dlCaption)
                    .foregroundStyle(DL.faint)
                    .accessibilityHidden(true)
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
                .help("Hide until the next escalation (it will not snooze)")
                .accessibilityLabel("Hide until the next escalation")
            }
            .padding(Space.xs)
        }
    }

    /// "3 min, strength. 75 min seated." Length, type and why on one line;
    /// the plan's own reason follows when there is one.
    private var summary: String {
        let kind = (model.decision.kind?.title ?? "Movement").lowercased()
        var parts = ["\(breakLength), \(kind)."]
        let why = model.decision.why.trimmingCharacters(in: .whitespacesAndNewlines)
        if !why.isEmpty { parts.append(Self.sentence(why)) }
        if let reason = model.decision.planWhy?.trimmingCharacters(in: .whitespacesAndNewlines),
           !reason.isEmpty {
            parts.append(Self.sentence(reason))
        }
        return parts.joined(separator: " ")
    }

    private static func sentence(_ text: String) -> String {
        guard let last = text.last, !".!?…".contains(last) else { return text }
        return text + "."
    }

    private func overlayCard(_ exercise: ExerciseDef, key: String) -> some View {
        let minutes = exercise.minutes(for: model.decision.gapMinutes ?? 60)
        let hovered = ui.hoveredCardID == exercise.id
        return Button {
            model.startFromMenu(exercise)
        } label: {
            HStack(spacing: Space.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(exercise.name)
                        .font(.dlBody.weight(.semibold))
                        .foregroundStyle(DL.ink)
                    Text("\(minutes) min · \(exercise.displayTitle)")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                }
                Spacer(minLength: Space.xs)
                HStack(spacing: Space.xs) {
                    Text("Start")
                        .font(.dlCaption.weight(.semibold))
                    Keycap(text: key, label: "\(key)")
                }
                .foregroundStyle(DL.accentInk)
                .padding(.horizontal, Space.sm)
                .frame(height: 28)
                .background(Capsule().fill(hovered ? Color.accentActionHover : Color.accentAction))
            }
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .fill(hovered ? DL.sidebar : DL.panel))
            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .strokeBorder(hovered ? DL.lineStrong : DL.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside {
                ui.hoveredCardID = exercise.id
            } else if ui.hoveredCardID == exercise.id {
                ui.hoveredCardID = nil
            }
            (ui.hoveredCardID != nil ? NSCursor.pointingHand : NSCursor.arrow).set()
        }
        .accessibilityLabel("Start \(exercise.name)")
        .accessibilityHint("Or press \(key)")
    }

    private var breakLength: String {
        guard let exercise = model.decision.exercise else { return "2 min" }
        return "\(exercise.minutes(for: model.decision.gapMinutes ?? 60)) min"
    }
}

/// A key drawn as a small cap, for the one or two shortcuts worth showing on
/// a button.
struct Keycap: View {
    var symbol: String?
    var text: String?
    var label: String

    init(symbol: String, label: String) {
        self.symbol = symbol
        self.text = nil
        self.label = label
    }

    init(text: String, label: String) {
        self.symbol = nil
        self.text = text
        self.label = label
    }

    var body: some View {
        Group {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 9, weight: .bold))
            } else {
                Text(text ?? "")
                    .font(.system(size: 10, weight: .bold).monospacedDigit())
            }
        }
        .frame(width: 18, height: 16)
        .background(RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(Color.textOnAccent.opacity(0.22)))
        .accessibilityLabel(label)
    }
}
