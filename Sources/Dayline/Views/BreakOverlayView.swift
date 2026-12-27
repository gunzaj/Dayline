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
        // Return starts what is showing, as a click on Start would.
        .onKeyPress(.return) {
            answer { model.startSuggestion() }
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

    private var card: some View {
        VStack(spacing: Space.md) {
            if let suggestion = model.suggestion {
                suggestionContent(suggestion)
            } else {
                singleContent
            }
            VStack(spacing: Space.xxs) {
                if !model.canPostpone {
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

    /// One thing to do. Start it, put it off, or see the next best.
    @ViewBuilder
    private func suggestionContent(_ card: Scored) -> some View {
        symbol(card.activity.kind.symbol)
        VStack(spacing: Space.xxs) {
            Text(card.activity.name)
                .font(.dlTitle)
                .foregroundStyle(DL.ink)
                .multilineTextAlignment(.center)
            Text(card.amountLine)
                .font(.dlHeadline)
                .foregroundStyle(DL.accentText)
            Text(reasons(card))
                .font(.dlBody)
                .foregroundStyle(DL.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 400)
        }
        HStack(spacing: Space.xs) {
            Button { answer { model.startSuggestion() } } label: {
                HStack(spacing: Space.xs) {
                    Text("Start")
                    Keycap(symbol: "return", label: "Return")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            Button(model.postponeLabel) { answer { model.postponeBreak() } }
                .buttonStyle(SecondaryButtonStyle())
            if model.hasOtherSuggestions {
                Button("Something Else") { model.showSomethingElse() }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
        .padding(.top, Space.xxs)
        SuggestionWhy(card: card) { option in answer { model.startFromMenu(option) } }
            // A new suggestion starts folded.
            .id(card.id)
    }

    /// The card's two facts, then the timing.
    private func reasons(_ card: Scored) -> String {
        var parts = [Self.sentence(card.why)]
        if model.decision.seatedMinutes > 0 { parts.append("\(model.decision.seatedMinutes) min seated.") }
        if let end = model.decision.gapEnd { parts.append("Free until \(Fmt.time.string(from: end)).") }
        return parts.joined(separator: " ")
    }

    private func symbol(_ name: String) -> some View {
        ZStack {
            Circle().fill(DL.accentSoft).frame(width: 62, height: 62)
            Image(systemName: name)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(DL.accentText)
                .symbolBounceOnAppear()
        }
    }

    @ViewBuilder
    private var singleContent: some View {
        symbol(model.decision.kind?.symbol ?? "figure.walk")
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
            if model.canPostpone {
                Button(model.postponeLabel) { answer { model.postponeBreak() } }
                    .buttonStyle(SecondaryButtonStyle())
            }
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
