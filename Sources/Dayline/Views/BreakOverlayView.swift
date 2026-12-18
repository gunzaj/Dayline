import DaylineCore
import SwiftUI

/// The full-screen prompt. It lives apart from the popover so a change to the
/// overlay does not recompile the whole popover, and so the window code that
/// presents it has one obvious view to host.
/// Whether the overlay has arrived. One flag drives the whole entrance, so
/// the backdrop and the card cannot fall out of step.
final class BreakOverlayUI: ObservableObject {
    @Published var shown = false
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

            // A card taller than the screen (a small display, large text)
            // scrolls, so its buttons and close control stay reachable.
            ViewThatFits(in: .vertical) {
                card
                ScrollView(.vertical) {
                    card.padding(.vertical, Space.xl)
                }
            }
            .padding(Space.lg)
            .scaleEffect(ui.shown || reduceMotion ? 1 : 0.96)
            .opacity(ui.shown ? 1 : 0)
            .animation(reduceMotion ? .easeOut(duration: 0.2) : Motion.curve(0.32), value: ui.shown)
        }
        .onAppear { ui.shown = true }
        .onExitCommand { model.dismissBreakPrompt() }
        // Return starts the first card on the page that is showing, the
        // same card a click on its Start would. 1, 2 and 3 start those cards.
        .onKeyPress(.return) {
            if showsMenu, let first = model.menuCards.first {
                answer { model.startFromMenu(first) }
            } else {
                answer { model.startBreakNow() }
            }
            return .handled
        }
        .onKeyPress(characters: .decimalDigits) { press in
            let cards = model.menuCards
            guard showsMenu, let number = Int(String(press.characters.prefix(1))),
                  (1...3).contains(number), cards.indices.contains(number - 1) else { return .ignored }
            answer { model.startFromMenu(cards[number - 1]) }
            return .handled
        }
        .accessibilityAddTraits(.isModal)
    }

    /// Every answer on the overlay closes it, whatever the model made of it.
    /// A start refused with a toast (the day not started, a session already
    /// running) or a snooze when nothing is due used to leave the overlay up,
    /// with the toast hidden behind it.
    private func answer(_ action: () -> Void) {
        action()
        model.dismissBreakPrompt()
    }

    /// Lunch keeps its own rule and its own card. Everything else is the menu.
    private var showsMenu: Bool {
        model.decision.kind != .lunch && !model.menuCards.isEmpty
    }

    private var card: some View {
        VStack(spacing: Space.md) {
            if showsMenu {
                menuContent
            } else {
                singleContent
            }
            VStack(spacing: Space.xxs) {
                if model.decision.snoozesLeft == 0 {
                    Text(showsMenu ? "No snoozes left. Start one, or not now." : "No snoozes left. Start or skip.")
                        .foregroundStyle(DL.warn)
                }
                Text("Escalation stops while camera, microphone or screen sharing is on.")
                    .foregroundStyle(DL.faint)
            }
            .font(.dlCaption)
            .multilineTextAlignment(.center)
        }
        .padding(Space.xl)
        .frame(maxWidth: showsMenu ? 820 : 480)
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

    /// The top three, each with its score, its two facts and a Start.
    @ViewBuilder
    private var menuContent: some View {
        VStack(spacing: Space.xxs) {
            Text(model.menuPage == 0 ? "Your Break · Pick One" : "Three More")
                .font(.dlTitle)
                .foregroundStyle(DL.ink)
            Text(menuSummary)
                .font(.dlBody)
                .foregroundStyle(DL.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        BreakMenuCards(compact: false, afterStart: { model.dismissBreakPrompt() })
        HStack(spacing: Space.sm) {
            Button("Not Now") { answer { model.notNow() } }
                .buttonStyle(SecondaryButtonStyle())
                .help("Asks again in 15 minutes")
            Button("Snooze \(model.settings.snoozeMinutes) Minutes") { answer { model.snoozeBreak() } }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(model.decision.snoozesLeft == 0)
            if model.canShowMoreCards {
                Button("Show Three More") { model.showThreeMore() }
                    .buttonStyle(LinkButtonStyle())
            }
            Spacer(minLength: Space.sm)
            ScoreLegend()
        }
    }

    /// "75 min seated. Free until 11:00." The timing, without the best
    /// card's own facts: each card carries its own.
    private var menuSummary: String {
        var parts: [String] = []
        if model.decision.seatedMinutes > 0 { parts.append("\(model.decision.seatedMinutes) min seated.") }
        if let end = model.decision.gapEnd { parts.append("Free until \(Fmt.time.string(from: end)).") }
        parts.append(model.menuPage == 0 ? "Return starts the best fit." : "Return starts the first option.")
        return parts.joined(separator: " ")
    }

    @ViewBuilder
    private var singleContent: some View {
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
        HStack(spacing: Space.xs) {
            Button { answer { model.startBreakNow() } } label: {
                HStack(spacing: Space.xs) {
                    Text("Start Break")
                    Keycap(symbol: "return", label: "Return")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            Button("Snooze \(model.settings.snoozeMinutes) Minutes") { answer { model.snoozeBreak() } }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(model.decision.snoozesLeft == 0)
            Menu {
                ForEach(model.decision.kind == .lunch
                        ? SkipReason.offered + [.ateAtDesk]
                        : SkipReason.offered) { reason in
                    Button(reason.label) { answer { model.skipBreak(reason: reason) } }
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

    private var breakLength: String {
        guard let exercise = model.decision.exercise else { return "2 min" }
        return "\(model.suggestedMinutes(for: exercise)) min"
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
