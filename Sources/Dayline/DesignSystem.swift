import AppKit
import DaylineCore
import SwiftUI

// MARK: - Palette

/// Design-system aliases. Every value comes from Theme.swift; views never
/// spell a hex. `warn` is the text-safe amber, `warnFill` the dot/fill amber.
enum DL {
    static let ink = Color.textPrimary
    static let muted = Color.textSecondary
    static let faint = Color.textMuted
    static let line = Color.borderHairline
    static let lineStrong = Color.borderStrong
    static let panel = Color.bgCard
    static let window = Color.bgCanvas
    static let sidebar = Color.bgSidebar
    static let titlebar = Color.bgTitlebar
    static let field = Color.bgInput

    static let accent = Color.accentPrimary
    static let accentText = Color.accentText
    static let accentAction = Color.accentAction
    static let accentHover = Color.accentPrimaryHover
    static let accentInk = Color.textOnAccent
    static let accentSoft = Color.accentPrimaryTint
    static let accentBorder = Color.accentPrimaryBorder

    static let calm = Color.semanticCalm
    static let calmText = Color.semanticCalmText
    static let calmSoft = Color.semanticCalmTint
    static let calmBorder = Color.semanticCalmBorder

    static let warn = Color.semanticWarmText
    static let warnSecondary = Color.semanticWarmTextSecondary
    static let warnFill = Color.semanticWarm
    static let warnSoft = Color.semanticWarmTint
    static let warnBorder = Color.semanticWarmBorder

    /// Alert as a fill, icon or chart line. Text uses `critText`.
    static let crit = Color.semanticAlert
    static let critText = Color.semanticAlertText
    static let critSoft = Color.semanticAlertTint
    static let critBorder = Color.semanticAlertBorder

    static let cool = Color.semanticCool
    static let coolSoft = Color.semanticCoolTint

    static func quadrant(_ q: MoodQuadrant) -> Color {
        switch q {
        case .tenseWired: return Color.semanticAlert
        case .energizedFocused: return Color.accentPrimary
        case .drainedFlat: return Color.semanticCool
        case .calmContent: return Color.semanticCalm
        }
    }

    static func quadrantSoft(_ q: MoodQuadrant) -> Color {
        switch q {
        case .tenseWired: return Color.semanticAlertTint
        case .energizedFocused: return Color.accentPrimaryTint
        case .drainedFlat: return Color.semanticCoolTint
        case .calmContent: return Color.semanticCalmTint
        }
    }
}

// MARK: - Building blocks

/// Card header: "AT YOUR DESK".
struct Eyebrow: View {
    var text: String
    var color: Color = .textSecondary

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(color)
    }
}

/// Page kicker: "EQUIPMENT". One per screen, in dark ink so it clears AA at
/// 11 pt; orange is reserved for actions and due breaks.
struct Kicker: View {
    var text: String

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(Color.textPrimary)
    }
}

enum ChipStyle {
    case accent, warn, calm, plain, crit

    var background: Color {
        switch self {
        case .accent: return Color.accentPrimaryTint
        case .warn: return Color.semanticWarmTint
        case .calm: return Color.semanticCalmTint
        case .plain: return Color.bgCard
        case .crit: return Color.semanticAlertTint
        }
    }

    var foreground: Color {
        switch self {
        case .accent: return Color.accentText
        case .warn: return Color.semanticWarmText
        case .calm: return Color.semanticCalmText
        case .plain: return Color.textSecondary
        case .crit: return Color.semanticAlertText
        }
    }

    var border: Color {
        switch self {
        case .accent: return Color.accentPrimaryBorder
        case .warn: return Color.semanticWarmBorder
        case .calm: return Color.semanticCalmBorder
        case .plain: return Color.borderHairline
        case .crit: return Color.semanticAlertBorder
        }
    }
}

struct Chip: View {
    var text: String
    var style: ChipStyle = .accent
    var symbol: String?
    /// Shown after the text, for a chip that opens a menu.
    var trailingSymbol: String?

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold))
            }
            Text(text)
            if let trailingSymbol {
                Image(systemName: trailingSymbol).font(.system(size: 8, weight: .bold))
            }
        }
        .font(.system(size: 11.5, weight: .semibold))
        .foregroundStyle(style.foreground)
        .padding(.horizontal, 10)
        .padding(.vertical, 3)
        .background(Capsule().fill(style.background))
        .overlay(Capsule().strokeBorder(style.border, lineWidth: 1))
        .fixedSize()
    }
}

struct DlCard<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .daylineCard()
    }
}

struct StatCard: View {
    var value: String
    var label: String
    var tint: Color = Color.textPrimary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .daylineCard()
    }
}

struct LinkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(configuration.isPressed ? Color.accentText : Color.textPrimary)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            .pressFeedback(configuration.isPressed)
    }
}

struct Ring: View {
    var progress: Double
    var value: String
    var label: String
    var tint: Color = Color.semanticCalm
    var size: CGFloat = 46
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .stroke(Color.borderHairline, lineWidth: 4)
                Circle()
                    .trim(from: 0, to: max(0.001, min(1, progress)))
                    .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    // The ring eases to a new value instead of snapping when
                    // a break lands. Reduce Motion keeps the instant update.
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.45), value: progress)
                Text(value)
                    .font(.system(size: 10.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.textPrimary)
            }
            .overlay(alignment: .bottomTrailing) {
                if progress >= 1 {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(tint)
                        .background(Circle().fill(Color.bgCard).padding(-1))
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.68),
                       value: progress >= 1)
            .frame(width: size, height: size)
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(Color.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) \(label)")
        .accessibilityValue("\(Int((min(1, max(0, progress)) * 100).rounded())) percent")
    }
}

struct Meter: View {
    var progress: Double
    var tint: Color = Color.accentPrimary
    var height: CGFloat = 6
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.borderHairline)
                Capsule().fill(tint)
                    .frame(width: max(0, min(1, progress)) * proxy.size.width)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: progress)
            }
        }
        .frame(height: height)
    }
}

/// A soft ring that expands once per cycle behind a live marker. It is the
/// only continuously animating decoration in the app, so Reduce Motion turns it
/// into a plain static dot.
struct PulseRing: View {
    var color: Color
    var size: CGFloat = 16
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            // No continuous decoration when the system asks for less motion.
            Color.clear.frame(width: size, height: size)
        } else {
            Circle()
                .stroke(color.opacity(0.5), lineWidth: 2)
                .frame(width: size, height: size)
                .phaseAnimator([false, true]) { content, expanded in
                    content
                        .scaleEffect(expanded ? 1.8 : 0.7)
                        .opacity(expanded ? 0 : 1)
                } animation: { _ in
                    .easeOut(duration: 1.6)
                }
                .allowsHitTesting(false)
        }
    }
}

struct ToggleRow: View {
    var title: String
    var subtitle: String?
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                if let subtitle {
                    Text(subtitle).font(.system(size: 12.5)).foregroundStyle(Color.textSecondary)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
                .tint(Color.semanticCalm)
                .accessibilityLabel(title)
        }
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.borderHairline).frame(height: 1) }
    }
}

struct SettingRow<Trailing: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    init(_ title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                if let subtitle {
                    Text(subtitle).font(.system(size: 12.5)).foregroundStyle(Color.textSecondary)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.borderHairline).frame(height: 1) }
    }
}

struct SegmentedPicker<T: Hashable>: View {
    var options: [(T, String)]
    @Binding var selection: T
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { option in
                Button {
                    selection = option.0
                } label: {
                    Text(option.1)
                        .font(.system(size: 12.5, weight: selection == option.0 ? .semibold : .regular))
                        .foregroundStyle(selection == option.0 ? Color.textOnAccent : Color.textPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity)
                        .background {
                            // One pill that slides between segments reads as a
                            // single control; a per-button fill cross-fades in
                            // two places at once.
                            if selection == option.0 {
                                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                                    .fill(Color.semanticCalmHover)
                                    .matchedGeometryEffect(id: "segment", in: pill)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: selection)
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(Color.bgCard))
        .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
            .strokeBorder(Color.borderHairline, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The tint of a coloured card. Supporting text on a tinted card takes the
/// card's hue: grey on amber or green reads as a second, dirtier colour.
enum CardTone {
    case neutral, accent, calm, warm, alert

    var fill: Color {
        switch self {
        case .neutral: return Color.bgCard
        case .accent: return Color.accentPrimaryTint
        case .calm: return Color.semanticCalmTint
        case .warm: return Color.semanticWarmTint
        case .alert: return Color.semanticAlertTint
        }
    }

    var border: Color {
        switch self {
        case .neutral: return Color.borderHairline
        case .accent: return Color.accentPrimaryBorder
        case .calm: return Color.semanticCalmBorder
        case .warm: return Color.semanticWarmBorder
        case .alert: return Color.semanticAlertBorder
        }
    }

    /// Icons and short labels in the card's own colour.
    var text: Color {
        switch self {
        case .neutral: return Color.textPrimary
        case .accent: return Color.accentText
        case .calm: return Color.semanticCalmText
        case .warm: return Color.semanticWarmText
        case .alert: return Color.semanticAlertText
        }
    }

    /// Supporting text on the card.
    var textSecondary: Color {
        switch self {
        case .neutral: return Color.textSecondary
        case .accent: return Color.accentText
        case .calm: return Color.semanticCalmText
        case .warm: return Color.semanticWarmTextSecondary
        case .alert: return Color.semanticAlertText
        }
    }
}

struct NoticeCard: View {
    var title: String
    var message: String
    var tone: CardTone = .warm
    var action: (String, () -> Void)?
    var secondary: (String, () -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tone.text)
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.textPrimary)
            }
            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(tone.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let action {
                HStack(spacing: 8) {
                    Button(action.0, action: action.1).buttonStyle(PrimaryButtonStyle())
                    if let secondary {
                        Button(secondary.0, action: secondary.1).buttonStyle(SecondaryButtonStyle())
                    }
                }
                .padding(.top, 3)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(tone.fill))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .strokeBorder(tone.border, lineWidth: 1))
    }
}

// MARK: - Mood grid

struct MoodSelection: Equatable {
    var energy: Int
    var mood: Int
    /// Optional. A square alone is a complete answer.
    var words: [String] = []
    var drivers: [MoodDriver] = []
    var quadrant: MoodQuadrant { .quadrant(energy: energy, mood: mood) }
    /// The quadrant, with the picked words in front when there are any.
    var title: String { quadrant.title(words: words) }
}

@MainActor
final class MoodGridUI: ObservableObject {
    @Published var hover: MoodPoint?
    @Published var keyboardFocus: MoodPoint?
    @Published var keyboardActive = false
    @Published var showMore = false
    @Published var addingWord = false
    @Published var draft = ""
}

struct MoodPoint: Equatable {
    var energy: Int
    var mood: Int
}

/// Lays chips out left to right and wraps them. An adaptive grid gives every
/// chip the same column width, which cuts "Disappointed" short.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    private func arrange(width: CGFloat, subviews: Subviews) -> (origins: [CGPoint], size: CGSize) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (origins, CGSize(width: widest, height: y + rowHeight))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let origins = arrange(width: bounds.width, subviews: subviews).origins
        for (subview, origin) in zip(subviews, origins) {
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                          proposal: .unspecified)
        }
    }
}

struct MoodGridView: View {
    @Binding var selection: MoodSelection?
    var disabled = false
    /// Earlier check-ins. They put the most-used words first and bring back
    /// words the person typed themselves.
    var history: [CheckIn] = []
    /// The check-in to judge this one against, drawn as a dashed outline.
    var previous: CheckIn?
    var previousCaption: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @StateObject private var ui = MoodGridUI()
    @FocusState private var draftFocused: Bool

    private let side = MoodGrid.tileSize * 4 + MoodGrid.tileGap * 2 + MoodGrid.quadrantGap

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            grid

            if let previous, let previousCaption {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(Color.textPrimary.opacity(0.6),
                                      style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                        .frame(width: 12, height: 12)
                    Text("\(previousCaption): \(previous.title)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }

            if let selection {
                wordPicker(selection)
                    .padding(.top, 2)
                    .transition(.opacity)
            }
        }
        .opacity(disabled ? 0.6 : 1)
        // Makes the word picker's `.opacity` transition actually run when a
        // new quadrant is chosen instead of popping in at full size.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: selection?.energy)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: selection?.mood)
        .allowsHitTesting(!disabled)
    }

    /// Only the squares take the arrow keys, Space and Return. The word field
    /// sits outside, so a space typed into it is a space.
    private var grid: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .trailing) {
                    Text("High").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.textPrimary)
                    Spacer()
                    Text("Low").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.textPrimary)
                }
                .frame(height: side)

                VStack(spacing: MoodGrid.quadrantGap) {
                    quadrantRow(energies: [4, 3])
                    quadrantRow(energies: [2, 1])
                }
            }

            HStack {
                Text("Unpleasant").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.textPrimary)
                Spacer()
                Text("Pleasant").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.textPrimary)
            }
            .frame(width: side)
            .padding(.leading, 36)
        }
        .focusable(!disabled)
        .onMoveCommand { direction in
            moveFocus(direction)
        }
        .onKeyPress(.space) {
            guard !ui.addingWord else { return .ignored }
            selectFocused()
            return .handled
        }
        .onKeyPress(.return) {
            guard !ui.addingWord else { return .ignored }
            selectFocused()
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mood and energy grid")
    }

    private func quadrantRow(energies: [Int]) -> some View {
        HStack(spacing: MoodGrid.quadrantGap) {
            quadrant(energies: energies, moods: [1, 2])
            quadrant(energies: energies, moods: [3, 4])
        }
    }

    private func quadrant(energies: [Int], moods: [Int]) -> some View {
        VStack(spacing: MoodGrid.tileGap) {
            ForEach(energies, id: \.self) { energy in
                HStack(spacing: MoodGrid.tileGap) {
                    ForEach(moods, id: \.self) { mood in
                        tile(energy: energy, mood: mood)
                    }
                }
            }
        }
    }

    private func tile(energy: Int, mood: Int) -> some View {
        let point = MoodPoint(energy: energy, mood: mood)
        let selected = selection?.energy == energy && selection?.mood == mood
        let hovered = ui.hover == point
        let focused = ui.keyboardActive && ui.keyboardFocus == point
        let wasLast = previous?.energy == energy && previous?.mood == mood
        let name = MoodQuadrant.quadrant(energy: energy, mood: mood).name
        return Button {
            select(point)
        } label: {
            RoundedRectangle(cornerRadius: MoodGrid.tileRadius, style: .continuous)
                .fill(MoodGrid.color(energy: energy, mood: mood))
                .frame(width: MoodGrid.tileSize, height: MoodGrid.tileSize)
                .overlay(
                    RoundedRectangle(cornerRadius: MoodGrid.tileRadius, style: .continuous)
                        .strokeBorder(Color.textPrimary.opacity(hovered ? 0.20 : 0.08), lineWidth: 1)
                )
                .overlay {
                    if selected || focused {
                        RoundedRectangle(cornerRadius: MoodGrid.tileRadius + 2, style: .continuous)
                            .strokeBorder(Color.bgCard, lineWidth: 2)
                            .padding(-2)
                    }
                }
                .overlay {
                    if selected || focused {
                        RoundedRectangle(cornerRadius: MoodGrid.tileRadius + 4, style: .continuous)
                            .strokeBorder(Color.textPrimary.opacity(selected ? 1 : 0.5), lineWidth: 2)
                            .padding(-4)
                    } else if wasLast {
                        // Where the last check-in sat. Dashed, so it cannot be
                        // mistaken for the current choice.
                        RoundedRectangle(cornerRadius: MoodGrid.tileRadius + 3, style: .continuous)
                            .strokeBorder(Color.textPrimary.opacity(0.6),
                                          style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                            .padding(-3)
                    }
                }
                .scaleEffect(selected ? 1.06 : (hovered ? 1.04 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name), energy \(energy) of 4, pleasantness \(mood) of 4")
        .accessibilityValue(selected ? "Selected" : (wasLast ? "Your last check-in" : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: selected)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
        .onHover { inside in
            ui.hover = inside ? point : nil
            // push/pop leaves an unbalanced stack when hover-out arrives
            // without a matching hover-in (moving between tiles, or the grid
            // appearing under the pointer), and the hand sticks afterwards.
            (inside ? NSCursor.pointingHand : NSCursor.arrow).set()
        }
        .help("Energy \(energy) of 4, pleasantness \(mood) of 4, \(name)\(wasLast ? ". Your last check-in." : "")")
    }

    private func select(_ point: MoodPoint) {
        guard !disabled else { return }
        // Words belong to a quadrant. Moving within it keeps them; crossing
        // to another one would leave "Drained" on an energized square.
        let sameQuadrant = selection?.quadrant == MoodQuadrant.quadrant(energy: point.energy, mood: point.mood)
        if !sameQuadrant { ui.showMore = false }
        selection = MoodSelection(energy: point.energy, mood: point.mood,
                                  words: sameQuadrant ? (selection?.words ?? []) : [],
                                  drivers: selection?.drivers ?? [])
        ui.keyboardFocus = point
    }

    private func selectFocused() {
        // Tabbing to the grid and pressing Space must do something. Seed the
        // focus the same way the first arrow key does when none is set.
        let point = ui.keyboardFocus ?? MoodPoint(energy: 4, mood: 1)
        ui.keyboardActive = true
        ui.keyboardFocus = point
        select(point)
    }

    private func moveFocus(_ direction: MoveCommandDirection) {
        let current = ui.keyboardFocus ?? MoodPoint(energy: 4, mood: 1)
        var energy = current.energy
        var mood = current.mood
        switch direction {
        case .up: energy = min(4, energy + 1)
        case .down: energy = max(1, energy - 1)
        case .left: mood = max(1, mood - 1)
        case .right: mood = min(4, mood + 1)
        default: return
        }
        ui.keyboardFocus = MoodPoint(energy: energy, mood: mood)
        ui.keyboardActive = true
    }

    // MARK: Words and drivers

    private func toggle(word: String, in selection: MoodSelection) {
        var next = selection
        if let index = next.words.firstIndex(of: word) {
            next.words.remove(at: index)
        } else if next.words.count < MoodVocabulary.maxWords {
            next.words.append(word)
        }
        self.selection = next
    }

    private func toggle(driver: MoodDriver, in selection: MoodSelection) {
        var next = selection
        if next.drivers.contains(driver) {
            next.drivers.removeAll { $0 == driver }
        } else {
            next.drivers = MoodDriver.normalized(next.drivers + [driver])
        }
        self.selection = next
    }

    private func commitDraft(in selection: MoodSelection) {
        defer {
            ui.draft = ""
            ui.addingWord = false
        }
        guard selection.words.count < MoodVocabulary.maxWords,
              let word = MoodVocabulary.clean(ui.draft, known: history.flatMap(\.words)),
              !selection.words.contains(word) else { return }
        var next = selection
        next.words.append(word)
        self.selection = next
    }

    private func sectionHeader(_ title: String, _ hint: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.textPrimary)
            Text(hint)
                .font(.system(size: 11.5))
                .foregroundStyle(Color.textSecondary)
        }
    }

    private func pill(_ text: String, symbol: String? = nil, selected: Bool = false,
                      dimmed: Bool = false, quiet: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold))
                }
                Text(text)
            }
            .font(.system(size: 12, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? Color.textOnAccent : (quiet ? Color.textSecondary : Color.textPrimary))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(selected ? Color.semanticCalm : Color.bgCard))
            .overlay(Capsule().strokeBorder(
                selected ? Color.clear : Color.borderHairline,
                style: StrokeStyle(lineWidth: 1, dash: quiet ? [3, 2] : [])))
            .contentShape(Capsule())
            .fixedSize()
        }
        .buttonStyle(.plain)
        .opacity(dimmed ? 0.45 : 1)
        .disabled(dimmed)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func wordPicker(_ selection: MoodSelection) -> some View {
        let q = selection.quadrant
        let words = MoodVocabulary.suggestions(energy: selection.energy, mood: selection.mood,
                                               history: history, selected: selection.words)
        let full = selection.words.count >= MoodVocabulary.maxWords
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Circle().fill(DL.quadrant(q)).frame(width: 8, height: 8)
                Text(q.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.textPrimary)
                Text("energy \(selection.energy) of 4 · pleasantness \(selection.mood) of 4")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.textSecondary)
            }

            VStack(alignment: .leading, spacing: 7) {
                sectionHeader("Which words fit?",
                              full ? "Three picked. Tap one to drop it." : "Optional, up to three.")
                FlowLayout(spacing: 6) {
                    ForEach(words.primary + (ui.showMore ? words.more : []), id: \.self) { word in
                        let picked = selection.words.contains(word)
                        pill(word, selected: picked, dimmed: full && !picked) {
                            toggle(word: word, in: selection)
                        }
                    }
                    if !words.more.isEmpty {
                        pill(ui.showMore ? "Fewer" : "More words",
                             symbol: ui.showMore ? "chevron.up" : "chevron.down", quiet: true) {
                            ui.showMore.toggle()
                        }
                    }
                    if ui.addingWord {
                        TextField("Your word", text: $ui.draft)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .frame(width: 120)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.bgCard))
                            .overlay(Capsule().strokeBorder(Color.semanticCalm, lineWidth: 1))
                            .focused($draftFocused)
                            .onSubmit { commitDraft(in: selection) }
                            .onExitCommand {
                                ui.draft = ""
                                ui.addingWord = false
                            }
                            .onChange(of: draftFocused) { _, focused in
                                // Clicking away keeps what was typed.
                                if !focused, ui.addingWord { commitDraft(in: selection) }
                            }
                            .accessibilityLabel("Your own word")
                    } else {
                        pill("Your word", symbol: "plus", dimmed: full, quiet: true) {
                            ui.addingWord = true
                            draftFocused = true
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 7) {
                sectionHeader("What is driving it?", "Optional.")
                FlowLayout(spacing: 6) {
                    ForEach(MoodDriver.allCases) { driver in
                        pill(driver.label, selected: selection.drivers.contains(driver)) {
                            toggle(driver: driver, in: selection)
                        }
                    }
                }
            }
        }
    }
}

struct QuadrantDot: View {
    var quadrant: MoodQuadrant

    var body: some View {
        Circle().fill(DL.quadrant(quadrant)).frame(width: 8, height: 8)
    }
}

// MARK: - Layout helpers

struct PageHeader: View {
    var eyebrow: String
    var title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Kicker(text: eyebrow)
            Text(title)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .tracking(-0.4)
                .foregroundStyle(Color.textPrimary)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct EmptyStateView: View {
    var symbol: String
    var title: String
    var message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 26)).foregroundStyle(Color.textSecondary.opacity(0.7))
            Text(title).font(.system(size: 14, weight: .semibold))
            Text(message).font(.system(size: 12)).foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
    }
}
