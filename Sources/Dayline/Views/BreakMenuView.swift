import DaylineCore
import SwiftUI

// What a break offers: one suggestion, with two short facts on why. How it
// was scored, and what lost to it, is one click away under Why This. The
// overlay, the popover and Today all draw it from these pieces, so the three
// never disagree.

/// One score as a bar split into its four parts. The bar is 100 wide, so an
/// empty tail is the score that was not earned. The parts sit 1 pt apart, and
/// the tooltip gives each one's points.
struct ScoreBar: View {
    var card: Scored
    var height: CGFloat = 8

    /// Due, fits now, fresh, you take it: `ScoreBarLayout`'s order.
    static let colors: [Color] = [.accentPrimary, .semanticCalm, .semanticCool, .semanticWarm]

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                ForEach(ScoreBarLayout.segments(card.parts, width: Double(proxy.size.width)), id: \.part) { segment in
                    Self.colors[segment.part]
                        .frame(width: CGFloat(segment.width))
                        .offset(x: CGFloat(segment.x))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
        }
        .frame(height: height)
        .background(Color.chartMeetingBand)
        .clipShape(Capsule())
        .help(card.breakdown)
        .accessibilityElement()
        .accessibilityLabel("Score \(card.total) of 100")
        .accessibilityValue(card.partsLine)
    }
}

/// What the four colours of a score bar stand for.
struct ScoreLegend: View {
    var body: some View {
        HStack(spacing: Space.sm) {
            ForEach(ScoreBarLayout.names.indices, id: \.self) { index in
                item(ScoreBarLayout.names[index], ScoreBar.colors[index])
            }
        }
        .font(.dlCaption)
        .foregroundStyle(DL.muted)
        .accessibilityHidden(true)
    }

    private func item(_ text: String, _ color: Color) -> some View {
        HStack(spacing: Space.xxs) {
            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(color).frame(width: 9, height: 9)
            Text(text)
        }
    }
}

/// "or Push-ups · 3 × 10 reps": other ways of doing the same activity.
struct SuggestionAlternatives: View {
    var card: Scored
    var start: (Scored) -> Void

    var body: some View {
        ForEach(card.alternatives) { option in
            Button("or \(option.activity.name) · \(option.activity.dose)") { start(option) }
                .buttonStyle(LinkButtonStyle())
                .accessibilityLabel("Start \(option.activity.name) instead")
        }
    }
}

@MainActor
final class SuggestionUI: ObservableObject {
    @Published var explained = false
}

/// "Why This?" and what it opens: the score, its four parts, and the other
/// ways of doing the same thing.
struct SuggestionWhy: View {
    var card: Scored
    var start: (Scored) -> Void
    // Not private: a private one with a default would hide the initializer
    // from the other files.
    @StateObject var ui = SuggestionUI()

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Button(ui.explained ? "Hide Why" : "Why This?") { ui.explained.toggle() }
                .buttonStyle(LinkButtonStyle())
                .accessibilityValue(ui.explained ? "Shown" : "Hidden")
            if ui.explained {
                HStack(spacing: Space.xs) {
                    ScoreBar(card: card)
                    Text("\(card.total) / 100")
                        .font(.dlCaption.monospacedDigit())
                        .foregroundStyle(DL.muted)
                        .fixedSize()
                }
                ScoreLegend()
                SuggestionAlternatives(card: card, start: start)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One activity of the in-call list, as a row.
struct MenuCardView: View {
    var card: Scored
    var isBest: Bool
    var start: () -> Void
    /// Starts another way of doing the same activity.
    var startOption: (Scored) -> Void = { _ in }

    var body: some View {
        HStack(alignment: .center, spacing: Space.xs) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Text(card.activity.name)
                        .font(.dlBody.weight(.semibold))
                        .foregroundStyle(DL.ink)
                    Text(card.activity.dose)
                        .font(.dlCaption.weight(.semibold))
                        .foregroundStyle(DL.accentText)
                }
                Text(card.why)
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
                    .fixedSize(horizontal: false, vertical: true)
                SuggestionAlternatives(card: card, start: startOption)
            }
            Spacer(minLength: Space.xs)
            startButton
                .fixedSize()
                .accessibilityLabel("Start \(card.activity.name)")
        }
        .padding(Space.xs)
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(Color.bgCard))
        .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
            .strokeBorder(isBest ? Color.accentAction : Color.borderHairline, lineWidth: 1))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var startButton: some View {
        if isBest {
            Button("Start", action: start).buttonStyle(PrimaryButtonStyle())
        } else {
            Button("Start", action: start).buttonStyle(SecondaryButtonStyle())
        }
    }
}

/// What could be done in the call that is running. It never prompts: the
/// cards are there for when I look.
struct CallMenuCards: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let menu = model.callMenu {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(menu.moment.situation == .cameraOn ? "In this call · camera on" : "In this call · camera off")
                    .font(.dlCaption.weight(.semibold))
                    .foregroundStyle(DL.muted)
                if menu.cards.isEmpty {
                    Text(menu.moment.situation == .cameraOn
                         ? "Nothing you set up for any call fits what is left of this one."
                         : "Nothing you set up for calls fits what is left of this one.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(Array(menu.callCards.enumerated()), id: \.element.id) { index, card in
                    MenuCardView(card: card, isBest: index == 0,
                                 start: { model.startFromCallMenu(card) },
                                 startOption: { model.startFromCallMenu($0) })
                }
            }
        }
    }
}

/// − amount + on the question card: what I actually did, before it is logged.
struct LogAmountControl: View {
    @EnvironmentObject private var model: AppModel
    var pending: PendingConfirmation

    var body: some View {
        if let amount = pending.amountText, let credit = pending.creditText {
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(spacing: Space.xs) {
                    Button { model.adjustPendingAmount(by: -1) } label: {
                        Image(systemName: "minus").frame(width: 14, height: 14)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityLabel("Did less")
                    Text(amount)
                        .font(.dlHeadline.monospacedDigit())
                        .foregroundStyle(DL.ink)
                        .frame(minWidth: 76)
                        .accessibilityLabel("Amount to log, \(amount)")
                    Button { model.adjustPendingAmount(by: 1) } label: {
                        Image(systemName: "plus").frame(width: 14, height: 14)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityLabel("Did more")
                }
                Text(credit)
                    .font(.dlCaption)
                    .foregroundStyle(DL.calmText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

@MainActor
final class MenuRestListUI: ObservableObject {
    @Published var expanded = false
}

/// Everything that is not suggested: what fits with the part holding it back,
/// then what a filter removed. It starts folded to one row, so it never
/// pushes the rest of Today down the page.
struct MenuRestList: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var ui = MenuRestListUI()

    var body: some View {
        let rest = model.otherSuggestions
        if model.decision.menu != nil, !rest.isEmpty {
            DlCard {
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack {
                        disclosure(count: rest.count)
                        Spacer(minLength: Space.xs)
                        if ui.expanded { ScoreLegend() }
                    }
                    if ui.expanded { list(rest) }
                }
            }
        }
    }

    /// "› Not Suggested Right Now (6) · Show Why". Opening it is
    /// instant, like every other swap.
    private func disclosure(count: Int) -> some View {
        Button {
            ui.expanded.toggle()
        } label: {
            HoverRegion { hovering in
                HStack(spacing: Space.xs) {
                    Image(systemName: ui.expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(hovering ? DL.accentText : DL.faint)
                        .frame(width: 12)
                    SectionHeader(text: "Not Suggested Right Now (\(count))")
                    Text("·").font(.dlBody).foregroundStyle(DL.faint)
                    Text(ui.expanded ? "Hide Why" : "Show Why")
                        .font(.dlBody.weight(.semibold))
                        .foregroundStyle(hovering ? DL.accentText : DL.ink)
                }
            }
        }
        .buttonStyle(PressableIconStyle())
        .accessibilityLabel("Not suggested right now, \(count)")
        .accessibilityValue(ui.expanded ? "Shown" : "Hidden")
        .accessibilityHint(ui.expanded ? "Hides the list" : "Shows each one and what holds it back")
    }

    private func list(_ rest: [Scored]) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(rest) { item in
                HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                    Text(item.activity.activityName)
                        .font(.dlBody.weight(.semibold))
                        .foregroundStyle(item.fits ? DL.ink : DL.muted)
                        .frame(width: 170, alignment: .leading)
                        .lineLimit(1)
                    Text(item.restLine)
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: Space.xs)
                    if item.fits {
                        ScoreBar(card: item, height: 6).frame(width: 90)
                        Text("\(item.total) / 100")
                            .font(.dlCaption.monospacedDigit())
                            .foregroundStyle(DL.muted)
                            .frame(width: 56, alignment: .trailing)
                    } else {
                        Text("Not now")
                            .font(.dlCaption)
                            .foregroundStyle(DL.muted)
                            .frame(width: 56, alignment: .trailing)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
