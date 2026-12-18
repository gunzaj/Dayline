import DaylineCore
import SwiftUI

// The menu a break offers: the three things worth doing right now, each with
// its score split into the four parts and two short facts on why. The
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

/// One card of the menu.
struct MenuCardView: View {
    var card: Scored
    /// "Best fit", "Also good", "Option 4".
    var rank: String
    var isBest: Bool
    /// A row for the popover and the status card; a tile for the overlay.
    var compact: Bool
    var start: () -> Void
    /// Starts another way of doing the same activity.
    var startOption: (Scored) -> Void = { _ in }
    /// The key that starts this card on the overlay: "1", "2" or "3".
    var key: String? = nil

    /// "or Push-ups · 3 × 10 reps": the other options that fit this moment.
    @ViewBuilder
    private var alternatives: some View {
        ForEach(card.alternatives) { option in
            Button("or \(option.activity.name) · \(option.activity.dose)") { startOption(option) }
                .buttonStyle(LinkButtonStyle())
                .font(.dlCaption)
                .accessibilityLabel("Start \(option.activity.name) instead")
        }
    }

    /// The activity, when this card is one of several ways of doing it.
    private var eyebrow: String {
        card.activity.activityName == card.activity.name ? rank : "\(rank) · \(card.activity.activityName)"
    }

    var body: some View {
        Group {
            if compact { row } else { tile }
        }
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(eyebrow)
                .font(.dlCaption.weight(.semibold))
                .foregroundStyle(isBest ? DL.accentText : DL.muted)
            Spacer(minLength: Space.xs)
            Text("\(card.total) / 100")
                .font(.dlCaption.monospacedDigit())
                .foregroundStyle(DL.muted)
        }
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(card.activity.name)
                .font(.dlHeadline)
                .foregroundStyle(DL.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(card.amountLine)
                .font(.dlBody.weight(.semibold))
                .foregroundStyle(DL.accentText)
        }
    }

    private var why: some View {
        Text(card.why)
            .font(.dlCaption)
            .foregroundStyle(DL.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var startLabel: some View {
        if let key, !compact {
            HStack(spacing: Space.xs) {
                Text("Start")
                Keycap(text: key, label: "Key \(key)")
            }
        } else {
            Text("Start")
        }
    }

    @ViewBuilder
    private var startButton: some View {
        if isBest {
            Button(action: start) { startLabel }.buttonStyle(PrimaryButtonStyle())
        } else {
            Button(action: start) { startLabel }.buttonStyle(SecondaryButtonStyle())
        }
    }

    private var tile: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            header
            titles
            ScoreBar(card: card)
            why
            alternatives
            Spacer(minLength: Space.xs)
            startButton
                .accessibilityLabel("Start \(card.activity.name)")
                .accessibilityHint(key.map { "Or press \($0)" } ?? "")
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Color.bgCard))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .strokeBorder(isBest ? Color.accentAction : Color.borderHairline, lineWidth: 1))
    }

    private var row: some View {
        HStack(alignment: .center, spacing: Space.xs) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                header
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Text(card.activity.name)
                        .font(.dlBody.weight(.semibold))
                        .foregroundStyle(DL.ink)
                    Text(card.activity.dose)
                        .font(.dlCaption.weight(.semibold))
                        .foregroundStyle(DL.accentText)
                }
                ScoreBar(card: card, height: 6)
                why
                alternatives
            }
            startButton
                .fixedSize()
                .accessibilityLabel("Start \(card.activity.name)")
        }
        .padding(Space.xs)
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(Color.bgCard))
        .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
            .strokeBorder(isBest ? Color.accentAction : Color.borderHairline, lineWidth: 1))
    }
}

/// The three cards showing now.
struct BreakMenuCards: View {
    @EnvironmentObject private var model: AppModel
    var compact: Bool
    /// The overlay closes after any start, even one the model refused.
    var afterStart: () -> Void = {}

    private func rank(_ index: Int) -> String {
        if model.menuPage == 0 { return index == 0 ? "Best fit" : "Also good" }
        return "Option \(model.menuPage * BreakMenu.pageSize + index + 1)"
    }

    var body: some View {
        let cards = model.menuCards
        let layout = compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Space.sm))
        layout {
            ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                MenuCardView(card: card, rank: rank(index),
                             isBest: model.menuPage == 0 && index == 0, compact: compact,
                             start: { model.startFromMenu(card); afterStart() },
                             startOption: { model.startFromMenu($0); afterStart() },
                             key: compact ? nil : "\(index + 1)")
            }
        }
        // The tiles are as tall as the tallest one needs, not as the screen allows.
        .fixedSize(horizontal: false, vertical: true)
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
                ForEach(Array(menu.page(0).enumerated()), id: \.element.id) { index, card in
                    MenuCardView(card: card, rank: index == 0 ? "Best fit" : "Also good",
                                 isBest: index == 0, compact: true,
                                 start: { model.startFromCallMenu(card) },
                                 startOption: { model.startFromCallMenu($0) })
                }
            }
        }
    }
}

/// − amount + on the log card: what I actually did, before it is logged.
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

/// Everything below the top three: what fits with the part holding it back,
/// then what a filter removed. It starts folded to one row, so it never
/// pushes the rest of Today down the page.
struct MenuRestList: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var ui = MenuRestListUI()

    var body: some View {
        let rest = model.menuRest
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

    /// "› Not in the Top Three Right Now (6) · Show Why". Opening it is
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
                    SectionHeader(text: "Not in the Top Three Right Now (\(count))")
                    Text("·").font(.dlBody).foregroundStyle(DL.faint)
                    Text(ui.expanded ? "Hide Why" : "Show Why")
                        .font(.dlBody.weight(.semibold))
                        .foregroundStyle(hovering ? DL.accentText : DL.ink)
                }
            }
        }
        .buttonStyle(PressableIconStyle())
        .accessibilityLabel("Not in the top three right now, \(count)")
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
