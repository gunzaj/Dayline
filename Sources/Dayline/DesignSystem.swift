import SwiftUI
import AppKit
import DaylineCore

// MARK: - Palette

extension NSColor {
    static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? dark : light
        }
    }

    static let dlAccent = NSColor.dynamic(light: NSColor(srgbRed: 0.173, green: 0.416, blue: 0.337, alpha: 1),
                                          dark: NSColor(srgbRed: 0.435, green: 0.749, blue: 0.624, alpha: 1))
    static let dlAccentInk = NSColor.dynamic(light: .white, dark: NSColor(srgbRed: 0.051, green: 0.102, blue: 0.078, alpha: 1))
    static let dlAccentSoft = NSColor.dynamic(light: NSColor(srgbRed: 0.862, green: 0.925, blue: 0.898, alpha: 1),
                                              dark: NSColor(srgbRed: 0.114, green: 0.227, blue: 0.184, alpha: 1))
    static let dlInk = NSColor.dynamic(light: NSColor(srgbRed: 0.090, green: 0.125, blue: 0.106, alpha: 1),
                                       dark: NSColor(srgbRed: 0.898, green: 0.925, blue: 0.910, alpha: 1))
    static let dlMuted = NSColor.dynamic(light: NSColor(srgbRed: 0.353, green: 0.412, blue: 0.384, alpha: 1),
                                         dark: NSColor(srgbRed: 0.596, green: 0.659, blue: 0.627, alpha: 1))
    static let dlLine = NSColor.dynamic(light: NSColor(srgbRed: 0.831, green: 0.867, blue: 0.847, alpha: 1),
                                        dark: NSColor(srgbRed: 0.169, green: 0.208, blue: 0.192, alpha: 1))
    static let dlPanel = NSColor.dynamic(light: .white, dark: NSColor(srgbRed: 0.102, green: 0.125, blue: 0.114, alpha: 1))
    static let dlWarn = NSColor.dynamic(light: NSColor(srgbRed: 0.663, green: 0.404, blue: 0.102, alpha: 1),
                                        dark: NSColor(srgbRed: 0.890, green: 0.663, blue: 0.306, alpha: 1))
    static let dlWarnSoft = NSColor.dynamic(light: NSColor(srgbRed: 0.976, green: 0.918, blue: 0.831, alpha: 1),
                                            dark: NSColor(srgbRed: 0.227, green: 0.176, blue: 0.082, alpha: 1))
    static let dlCalm = NSColor.dynamic(light: NSColor(srgbRed: 0.184, green: 0.388, blue: 0.627, alpha: 1),
                                        dark: NSColor(srgbRed: 0.525, green: 0.694, blue: 0.902, alpha: 1))
    static let dlCalmSoft = NSColor.dynamic(light: NSColor(srgbRed: 0.867, green: 0.910, blue: 0.961, alpha: 1),
                                            dark: NSColor(srgbRed: 0.110, green: 0.169, blue: 0.239, alpha: 1))
    static let dlCrit = NSColor.dynamic(light: NSColor(srgbRed: 0.690, green: 0.255, blue: 0.227, alpha: 1),
                                        dark: NSColor(srgbRed: 0.886, green: 0.471, blue: 0.427, alpha: 1))
    static let dlWindow = NSColor.dynamic(light: NSColor(srgbRed: 0.976, green: 0.984, blue: 0.980, alpha: 1),
                                          dark: NSColor(srgbRed: 0.086, green: 0.102, blue: 0.094, alpha: 1))
    static let dlField = NSColor.dynamic(light: NSColor(srgbRed: 0.973, green: 0.980, blue: 0.976, alpha: 1),
                                        dark: NSColor(srgbRed: 0.118, green: 0.141, blue: 0.129, alpha: 1))
}

enum DL {
    static let accent = Color(nsColor: .dlAccent)
    static let accentInk = Color(nsColor: .dlAccentInk)
    static let accentSoft = Color(nsColor: .dlAccentSoft)
    static let ink = Color(nsColor: .dlInk)
    static let muted = Color(nsColor: .dlMuted)
    static let line = Color(nsColor: .dlLine)
    static let panel = Color(nsColor: .dlPanel)
    static let warn = Color(nsColor: .dlWarn)
    static let warnSoft = Color(nsColor: .dlWarnSoft)
    static let calm = Color(nsColor: .dlCalm)
    static let calmSoft = Color(nsColor: .dlCalmSoft)
    static let crit = Color(nsColor: .dlCrit)
    static let window = Color(nsColor: .dlWindow)
    static let field = Color(nsColor: .dlField)

    static func quadrant(_ q: MoodQuadrant) -> Color {
        switch q {
        case .tenseWired: return warn
        case .energizedFocused: return accent
        case .drainedFlat: return crit
        case .calmContent: return calm
        }
    }

    static func quadrantSoft(_ q: MoodQuadrant) -> Color {
        switch q {
        case .tenseWired: return warnSoft
        case .energizedFocused: return accentSoft
        case .drainedFlat: return crit.opacity(0.14)
        case .calmContent: return calmSoft
        }
    }
}

// MARK: - Building blocks

struct Eyebrow: View {
    var text: String
    var color: Color = DL.muted

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(color)
    }
}

enum ChipStyle {
    case accent, warn, calm, plain, crit

    var background: Color {
        switch self {
        case .accent: return DL.accentSoft
        case .warn: return DL.warnSoft
        case .calm: return DL.calmSoft
        case .plain: return .clear
        case .crit: return DL.crit.opacity(0.14)
        }
    }

    var foreground: Color {
        switch self {
        case .accent: return DL.accent
        case .warn: return DL.warn
        case .calm: return DL.calm
        case .plain: return DL.muted
        case .crit: return DL.crit
        }
    }
}

struct Chip: View {
    var text: String
    var style: ChipStyle = .accent
    var symbol: String?

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold))
            }
            Text(text)
        }
        .font(.system(size: 11.5, weight: .semibold))
        .foregroundStyle(style.foreground)
        .padding(.horizontal, 8)
        .padding(.vertical, 2.5)
        .background(
            Capsule().fill(style.background)
        )
        .overlay(
            Capsule().strokeBorder(style == .plain ? DL.line : .clear, lineWidth: 1)
        )
        .fixedSize()
    }
}

struct DlCard<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DL.panel))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }
}

struct StatCard: View {
    var value: String
    var label: String
    var tint: Color = DL.ink
    var mono: Bool = true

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
                .foregroundStyle(DL.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(DL.accentInk)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DL.accent.opacity(configuration.isPressed ? 0.82 : 1)))
            .contentShape(Rectangle())
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(DL.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(DL.panel)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
                .opacity(configuration.isPressed ? 0.7 : 1))
            .contentShape(Rectangle())
    }
}

struct LinkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(DL.accent)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

struct Ring: View {
    var progress: Double
    var value: String
    var label: String
    var tint: Color = DL.accent
    var size: CGFloat = 46

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .stroke(DL.line, lineWidth: 4)
                Circle()
                    .trim(from: 0, to: max(0.001, min(1, progress)))
                    .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(value)
                    .font(.system(size: 10.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(DL.ink)
            }
            .frame(width: size, height: size)
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(DL.muted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

struct Meter: View {
    var progress: Double
    var tint: Color = DL.accent
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(DL.line)
                Capsule().fill(tint)
                    .frame(width: max(0, min(1, progress)) * proxy.size.width)
            }
        }
        .frame(height: height)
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
                    Text(subtitle).font(.system(size: 11.5)).foregroundStyle(DL.muted)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
                .tint(DL.accent)
        }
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
                    Text(subtitle).font(.system(size: 11.5)).foregroundStyle(DL.muted)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(DL.line.opacity(0.7)).frame(height: 1) }
    }
}

struct SegmentedPicker<T: Hashable>: View {
    var options: [(T, String)]
    @Binding var selection: T

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { option in
                Button {
                    selection = option.0
                } label: {
                    Text(option.1)
                        .font(.system(size: 12.5, weight: selection == option.0 ? .semibold : .regular))
                        .foregroundStyle(selection == option.0 ? DL.accentInk : DL.ink)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity)
                        .background(selection == option.0 ? DL.accent : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DL.panel))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct NoticeCard: View {
    var title: String
    var message: String
    var tint: Color = DL.warn
    var background: Color = DL.warnSoft
    var action: (String, () -> Void)?
    var secondary: (String, () -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(tint)
            Text(message).font(.system(size: 11.5)).foregroundStyle(DL.muted).fixedSize(horizontal: false, vertical: true)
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
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(background.opacity(0.65)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(tint.opacity(0.25), lineWidth: 1))
    }
}

// MARK: - Mood grid

struct MoodSelection: Equatable {
    var energy: Int
    var mood: Int
    var word: String
    var quadrant: MoodQuadrant { .quadrant(energy: energy, mood: mood) }
}

struct MoodGridView: View {
    @Binding var selection: MoodSelection?

    private let cornerNames: [MoodQuadrant: (String, String)] = [
        .tenseWired: ("Tense", "Wired"),
        .energizedFocused: ("Energized", "Focused"),
        .drainedFlat: ("Drained", "Flat"),
        .calmContent: ("Calm", "Content"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Low energy ↑ high energy").font(.system(size: 10.5)).foregroundStyle(DL.muted)
                Spacer()
            }
            HStack(alignment: .top, spacing: 8) {
                VStack {
                    Text("High").font(.system(size: 9.5)).foregroundStyle(DL.muted)
                    Spacer()
                    Text("Low").font(.system(size: 9.5)).foregroundStyle(DL.muted)
                }
                .frame(height: 174)

                VStack(spacing: 4) {
                    // 4x4 grid with a visual gap between the middle rows/columns.
                    VStack(spacing: 4) {
                        HStack(spacing: 4) { cells(row: 3) }
                        HStack(spacing: 4) { cells(row: 2) }
                        Rectangle().fill(.clear).frame(height: 6)
                        HStack(spacing: 4) { cells(row: 1) }
                        HStack(spacing: 4) { cells(row: 0) }
                    }
                    HStack(spacing: 4) {
                        Text("Unpleasant").font(.system(size: 9.5)).foregroundStyle(DL.muted)
                        Spacer()
                        Text("Pleasant").font(.system(size: 9.5)).foregroundStyle(DL.muted)
                    }
                }
            }

            if let selection {
                let q = selection.quadrant
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Circle().fill(DL.quadrant(q)).frame(width: 8, height: 8)
                        Text("\(q.name) · energy \(selection.energy) of 4, pleasantness \(selection.mood) of 4")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(DL.muted)
                    }
                    Text("Which word fits best?").font(.system(size: 11.5, weight: .semibold))
                    let columns = [GridItem(.adaptive(minimum: 72), spacing: 6)]
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                        ForEach(q.words, id: \.self) { word in
                            Button {
                                self.selection = MoodSelection(energy: selection.energy, mood: selection.mood, word: word)
                            } label: {
                                Text(word)
                                    .font(.system(size: 12, weight: selection.word == word ? .semibold : .regular))
                                    .foregroundStyle(selection.word == word ? DL.accentInk : DL.ink)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(selection.word == word ? DL.quadrant(q) : DL.panel))
                                    .overlay(Capsule().strokeBorder(selection.word == word ? .clear : DL.line, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    @ViewBuilder
    private func cells(row: Int) -> some View {
        let energy = row + 1
        ForEach(0..<4, id: \.self) { column in
            let mood = column + 1
            let q = MoodQuadrant.quadrant(energy: energy, mood: mood)
            let cornerDistance = MoodQuadrant.intensity(energy: energy, mood: mood)
            let opacity = 0.14 + (cornerDistance - 1) * 0.22
            let selected = selection?.energy == energy && selection?.mood == mood
            Button {
                selection = MoodSelection(energy: energy, mood: mood, word: selection?.word ?? "")
            } label: {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(DL.quadrant(q).opacity(selected ? 1 : opacity))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(selected ? DL.ink.opacity(0.65) : DL.quadrant(q).opacity(0.35),
                                          lineWidth: selected ? 2 : 1)
                    )
                    .frame(width: 64, height: 36)
                    .overlay {
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
            }
            .buttonStyle(.plain)
            .help("Energy \(energy) of 4, pleasantness \(mood) of 4, \(q.name)")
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

struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 600
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if rowWidth + size.width > maxWidth, rowWidth > 0 {
                totalHeight += rowHeight + spacing
                rowWidth = 0
                rowHeight = 0
            }
            rowWidth += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: totalHeight + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct PageHeader: View {
    var eyebrow: String
    var title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Eyebrow(text: eyebrow)
            Text(title)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(DL.ink)
            if let subtitle {
                Text(subtitle).font(.system(size: 12.5)).foregroundStyle(DL.muted)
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
            Image(systemName: symbol).font(.system(size: 26)).foregroundStyle(DL.muted.opacity(0.7))
            Text(title).font(.system(size: 14, weight: .semibold))
            Text(message).font(.system(size: 12)).foregroundStyle(DL.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
    }
}
