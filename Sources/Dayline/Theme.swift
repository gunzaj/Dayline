import AppKit
import SwiftUI

// MARK: - Hex helper

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
                  green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                  blue: CGFloat(hex & 0xFF) / 255.0,
                  alpha: alpha)
    }

    /// One colour with a light and a dark value. AppKit resolves it against
    /// the appearance of whatever is drawing, so a window pinned to Light and
    /// a popover following the system each get the right one.
    static func dayline(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark])
                .map { $0 == .darkAqua || $0 == .vibrantDark } ?? false
            return NSColor(hex: isDark ? dark : light)
        }
    }
}

extension Color {
    /// Creates a fixed color from a 6-digit hex value, e.g. Color(hex: 0xF27D16).
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }

    /// A token that follows the window's appearance.
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: .dayline(light: light, dark: dark))
    }
}

// MARK: - Dayline color tokens

// Light is warm paper; dark is the same paper in a dim room: warm near-black
// surfaces, the same hues lifted far enough to read on them. Every view takes
// its colours from here, so nothing else has to know which mode it is in.
extension Color {
    // Surfaces
    static let bgCanvas            = Color(light: 0xFAF9F6, dark: 0x1A1917)
    static let bgSidebar           = Color(light: 0xF4F2EC, dark: 0x151412)
    static let bgTitlebar          = Color(light: 0xF7F5F0, dark: 0x1E1D1A)
    static let bgCard              = Color(light: 0xFFFFFF, dark: 0x24221F)
    static let bgInput             = Color(light: 0xFAF9F6, dark: 0x1C1B18)
    static let borderHairline      = Color(light: 0xE8E5DE, dark: 0x35322D)
    static let borderStrong        = Color(light: 0xD8D3C8, dark: 0x4A463F)
    /// Shadow under a card. Light is a faint ink drop; dark is a real shadow,
    /// never a glow from the light text colour.
    static let cardShadow          = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark])
            .map { $0 == .darkAqua || $0 == .vibrantDark } ?? false
        return dark ? NSColor(hex: 0x000000, alpha: 0.30) : NSColor(hex: 0x14213D, alpha: 0.05)
    })
    /// A one-point line along the top of a card, so the edge reads in both modes.
    static let cardEdgeHighlight   = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark])
            .map { $0 == .darkAqua || $0 == .vibrantDark } ?? false
        return dark ? NSColor(hex: 0xFFFFFF, alpha: 0.08) : NSColor(hex: 0x14213D, alpha: 0.06)
    })

    // Text: four levels that look different side by side. Primary for body
    // and titles, secondary for supporting text and section headers, muted
    // (tertiary) for meta, captions and times, disabled for disabled controls
    // only. Every level except disabled clears 4.5:1 on canvas, card and
    // sidebar; the figures are in docs/DESIGN.md.
    static let textPrimary         = Color(light: 0x14213D, dark: 0xF2EFE8)
    static let textSecondary       = Color(light: 0x47536A, dark: 0xBDB7AB)
    static let textMuted           = Color(light: 0x5F687B, dark: 0x9A9488)
    static let textDisabled        = Color(light: 0x9AA0AC, dark: 0x6B665D)
    static let textOnAccent        = Color(hex: 0xFFFFFF)

    // Primary action: Bitcoin Orange (#F7931A) with white labels, by choice
    // over AA contrast. `accentPrimary` stays Sun Orange for fills, progress
    // and due markers, and `accentText` is the orange that reads as text.
    static let accentPrimary       = Color(light: 0xF27D16, dark: 0xF58A2A)
    static let accentPrimaryHover  = Color(light: 0xD96B0B, dark: 0xFF9A3D)
    static let accentAction        = Color(hex: 0xF7931A)
    static let accentActionHover   = Color(hex: 0xE0820C)
    static let accentText          = Color(light: 0xA85000, dark: 0xFFA95C)
    static let accentPrimaryTint   = Color(light: 0xFFF3E6, dark: 0x3A2814)
    static let accentPrimaryBorder = Color(light: 0xFAD7B3, dark: 0x6B4520)

    // Positive / active / calm: Sage Emerald
    static let semanticCalm        = Color(light: 0x2E8B6E, dark: 0x3DAA88)
    static let semanticCalmHover   = Color(light: 0x247158, dark: 0x4FBF9B)
    static let semanticCalmTint    = Color(light: 0xEAF6F1, dark: 0x16302A)
    static let semanticCalmText    = Color(light: 0x1F6B53, dark: 0x7FD6B8)
    static let semanticCalmBorder  = Color(light: 0xC5E5D9, dark: 0x285A4C)

    // Caution / snooze / info: Warm Amber
    static let semanticWarm        = Color(light: 0xE09F3E, dark: 0xE8AE55)
    static let semanticWarmText    = Color(light: 0x8F5A0B, dark: 0xF0C272)
    /// Supporting text on a warm-tinted card: brown on amber, not grey.
    static let semanticWarmTextSecondary = Color(light: 0x6E4F1A, dark: 0xE3C58E)
    static let semanticWarmTint    = Color(light: 0xFDF6E7, dark: 0x352A14)
    static let semanticWarmBorder  = Color(light: 0xECDAB4, dark: 0x6A5424)

    // Destructive / skip / high stress: Muted Terracotta. `semanticAlert` is
    // for fills, icons and charts; anything that is read uses
    // `semanticAlertText`, which clears 4.5:1 on canvas, card and its own tint.
    static let semanticAlert       = Color(light: 0xC85A4A, dark: 0xE07A6A)
    static let semanticAlertText   = Color(light: 0xA8463A, dark: 0xE07A6A)
    static let semanticAlertHover  = Color(light: 0xB04A3B, dark: 0xEE8E7F)
    static let semanticAlertTint   = Color(light: 0xFBECE9, dark: 0x3A1F1B)
    static let semanticAlertBorder = Color(light: 0xEFC6BF, dark: 0x6E352D)

    // Neutral / drained: Slate Blue
    static let semanticCool        = Color(light: 0x5B7FA6, dark: 0x7FA3CC)
    static let semanticCoolTint    = Color(light: 0xEEF3F8, dark: 0x1D2A38)

    // Charts
    static let chartMeetingBand    = Color(light: 0xEFECE5, dark: 0x2C2A26)
    static let chartStress         = Color.semanticAlert
    static let chartBodyBattery    = Color.semanticCalm
    static let chartBreakMarker    = Color.accentPrimary
}

// MARK: - AppKit bridge

extension NSColor {
    static let daylineCanvas   = NSColor.dayline(light: 0xFAF9F6, dark: 0x1A1917)
    static let daylineSidebar  = NSColor.dayline(light: 0xF4F2EC, dark: 0x151412)
    static let daylineCard     = NSColor.dayline(light: 0xFFFFFF, dark: 0x24221F)
    static let daylineHairline = NSColor.dayline(light: 0xE8E5DE, dark: 0x35322D)
    static let daylineAccent   = NSColor.dayline(light: 0xF27D16, dark: 0xF58A2A)
    static let daylineCalm     = NSColor.dayline(light: 0x2E8B6E, dark: 0x3DAA88)
    static let daylineWarm     = NSColor.dayline(light: 0xE09F3E, dark: 0xE8AE55)
    static let daylineAlert    = NSColor.dayline(light: 0xC85A4A, dark: 0xE07A6A)
    static let daylineInk      = NSColor.dayline(light: 0x14213D, dark: 0xF2EFE8)
}

// MARK: - Menu bar icon

/// The two colours the menu bar icon can take: a due break and an overdue
/// one. In every other state the icon is a template image. The menu bar is
/// not a window: its brightness follows the wallpaper as well as the system
/// appearance, so each tint has a brighter value for a dark menu bar and a
/// deeper one for a light menu bar, and the caller says which it is drawing on.
enum StatusTint {
    case accent, alert

    func color(onDark: Bool) -> NSColor {
        switch self {
        case .accent: return onDark ? .statusAccentOnDark : .statusAccentOnLight
        case .alert:  return onDark ? .statusAlertOnDark : .statusAlertOnLight
        }
    }
}

extension NSColor {
    static let statusAccentOnDark  = NSColor(hex: 0xFF9A3D)
    static let statusAccentOnLight = NSColor(hex: 0xD96B0B)
    static let statusAlertOnDark   = NSColor(hex: 0xFF8A78)
    static let statusAlertOnLight  = NSColor(hex: 0xC2412F)
}

// MARK: - Mood & Energy grid

enum MoodGrid {
    /// Rows top to bottom = energy 4 (high) to 1 (low).
    /// Columns left to right = mood 1 (unpleasant) to 4 (pleasant).
    /// The corners keep their colour in both modes. The four tiles around the
    /// centre are pale on paper; in dark mode a pale tile would be the
    /// brightest thing on screen, so they become the same hue, dimmed.
    static let colors: [[Color]] = [
        [Color(hex: 0xC85A4A), Color(hex: 0xDC8275), Color(hex: 0xF6A254), Color(hex: 0xF27D16)], // energy 4
        [Color(hex: 0xDC8275), Color(light: 0xF2C9C3, dark: 0x7A4038),
         Color(light: 0xFCE0C2, dark: 0x82592A), Color(hex: 0xF6A254)],                            // energy 3
        [Color(hex: 0x83A2C2), Color(light: 0xD2DFEC, dark: 0x384F69),
         Color(light: 0xC7E5DA, dark: 0x2F5A4D), Color(hex: 0x5EA890)],                            // energy 2
        [Color(hex: 0x5B7FA6), Color(hex: 0x83A2C2), Color(hex: 0x5EA890), Color(hex: 0x2E8B6E)], // energy 1
    ]

    /// energy and mood are both 1...4.
    static func color(energy: Int, mood: Int) -> Color {
        // Persisted check-ins can carry out-of-range values from an older or
        // hand-edited file; clamp instead of indexing out of bounds.
        let e = min(4, max(1, energy))
        let m = min(4, max(1, mood))
        return colors[4 - e][m - 1]
    }

    static let tileSize: CGFloat = 44
    static let tileGap: CGFloat = 6
    static let quadrantGap: CGFloat = 18
    static let tileRadius: CGFloat = 8
}

// MARK: - Type

// Four sizes, and no others. Emphasis is `.weight(.semibold)` on caption or
// body. SF Symbol sizes are set per icon and are not part of the scale.
extension Font {
    /// 11 pt. Meta, captions, times, chips.
    static let dlCaption = Font.system(size: 11)
    /// 13 pt. Body, buttons, form labels; semibold for section headers.
    static let dlBody = Font.system(size: 13)
    /// 15 pt semibold. Card titles.
    static let dlHeadline = Font.system(size: 15, weight: .semibold)
    /// 22 pt bold rounded. Page and overlay titles.
    static let dlTitle = Font.system(size: 22, weight: .bold, design: .rounded)

    /// The one exception to the scale: timer and countdown numerals in the
    /// session window and the breathing exercise.
    static func dlDisplay(_ size: CGFloat) -> Font {
        .system(size: size, weight: .semibold, design: .rounded)
    }
}

// MARK: - Layout constants

/// The spacing scale. Every padding and stack spacing comes from here.
/// Control heights (28, 32) and frame sizes are sizes, not spacing.
enum Space {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32
}

enum Radius {
    static let card: CGFloat = 12
    /// The break overlay card and the popover's due card.
    static let overlayCard: CGFloat = 16
    static let control: CGFloat = 8

    /// The radius for a shape inset inside a rounded one, so the two curves
    /// stay parallel: the outer radius less the padding, never under 4.
    static func inner(outer: CGFloat, padding: CGFloat) -> CGFloat {
        max(4, outer - padding)
    }
}

// MARK: - Motion

/// The few animations Dayline allows. Motion is feedback, not decoration:
/// buttons dip when pressed and the break overlay arrives once. Sections, tabs
/// and status cards swap without a fade. See docs/DESIGN.md.
enum Motion {
    /// The app's one easing curve: fast out, soft landing.
    static func curve(_ duration: Double) -> Animation {
        .timingCurve(0.23, 1, 0.32, 1, duration: duration)
    }

    static let press = curve(0.12)
    static let pressScale: CGFloat = 0.97
    /// How long a symbol waits after its view appears before it bounces, so
    /// the bounce lands after the view is on screen rather than during it.
    static let symbolBounceDelay: Duration = .milliseconds(150)
}

// MARK: - Symbol effects

/// One bounce of an SF Symbol when its view appears. For moments that happen
/// a few times a day (a finished break, a saved check-in), never for anything
/// that is on screen all the time. Reduce Motion: no bounce.
struct SymbolBounceOnAppear: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var ui = SymbolBounceUI()

    func body(content: Content) -> some View {
        content
            .symbolEffect(.bounce, options: .nonRepeating, value: ui.bounces)
            .task {
                guard !reduceMotion else { return }
                try? await Task.sleep(for: Motion.symbolBounceDelay)
                guard !Task.isCancelled else { return }
                ui.bounces += 1
            }
    }
}

/// `@State` does not compile here (no SwiftUI macro plugin), so the bounce
/// counter lives in a small object like every other piece of view state.
@MainActor
final class SymbolBounceUI: ObservableObject {
    @Published var bounces = 0
}

/// A symbol that pulses while work is running, such as an AI request. The
/// pulse is an opacity change, so it stays with Reduce Motion on.
struct SymbolPulseWhileBusy: ViewModifier {
    var busy: Bool

    func body(content: Content) -> some View {
        content.symbolEffect(.pulse, options: .repeating, isActive: busy)
    }
}

/// A symbol that swaps for another in place (a target turning into a tick)
/// morphs instead of cutting. Reduce Motion: a plain cross-fade.
struct SymbolReplaceTransition<Value: Equatable>: ViewModifier {
    var value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            .animation(Motion.curve(0.32), value: value)
    }
}

extension View {
    func symbolBounceOnAppear() -> some View { modifier(SymbolBounceOnAppear()) }
    func symbolPulse(while busy: Bool) -> some View { modifier(SymbolPulseWhileBusy(busy: busy)) }
    /// `value` is what decides the symbol; the morph runs when it changes.
    func symbolReplaceTransition(value: some Equatable) -> some View {
        modifier(SymbolReplaceTransition(value: value))
    }
}

/// Press feedback shared by every button style: a 3% dip while the pointer
/// is down. Reduce Motion drops the scale and keeps the colour change.
struct PressFeedback: ViewModifier {
    var isPressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed && !reduceMotion ? Motion.pressScale : 1)
            .animation(reduceMotion ? nil : Motion.press, value: isPressed)
    }
}

extension View {
    func pressFeedback(_ isPressed: Bool) -> some View {
        modifier(PressFeedback(isPressed: isPressed))
    }
}

// MARK: - Reusable styles

struct DaylineCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Color.bgCard)
            .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(Color.borderHairline, lineWidth: 1)
            )
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.cardEdgeHighlight)
                    .frame(height: 1)
                    .padding(.horizontal, Radius.card)
                    .allowsHitTesting(false)
            }
            .shadow(color: Color.cardShadow, radius: 2, x: 0, y: 1)
    }
}

extension View {
    func daylineCard() -> some View { modifier(DaylineCard()) }
}

/// Pointer hover for a control. `@State` does not compile in this build, so
/// the flag lives on a tiny object, one per control.
@MainActor
final class HoverFlag: ObservableObject {
    @Published var inside = false
}

struct HoverRegion<Content: View>: View {
    @StateObject private var hover = HoverFlag()
    @ViewBuilder var content: (Bool) -> Content

    var body: some View {
        content(hover.inside)
            .onHover { hover.inside = $0 }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        HoverRegion { hovering in
            configuration.label
                .font(.dlBody.weight(.semibold))
                .foregroundStyle(Color.textOnAccent)
                .padding(.horizontal, Space.md)
                .frame(height: 32)
                .background((configuration.isPressed || hovering) ? Color.accentActionHover : Color.accentAction)
                .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                .opacity(isEnabled ? 1 : 0.4)
                .contentShape(Rectangle())
                .pressFeedback(configuration.isPressed)
        }
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        HoverRegion { hovering in
            configuration.label
                .font(.dlBody.weight(.semibold))
                .foregroundStyle(Color.textPrimary)
                .padding(.horizontal, Space.md)
                .frame(height: 32)
                .background((configuration.isPressed || hovering) ? Color.bgCanvas : Color.bgCard)
                .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                        .strokeBorder(Color.borderStrong, lineWidth: 1)
                )
                .opacity(isEnabled ? 1 : 0.4)
                .contentShape(Rectangle())
                .pressFeedback(configuration.isPressed)
        }
    }
}

/// A destructive action that still reads as a button: outlined, in the alert
/// colour, the same size as the secondary button beside it.
struct DestructiveButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        HoverRegion { hovering in
            configuration.label
                .font(.dlBody.weight(.semibold))
                .foregroundStyle(Color.semanticAlertText)
                .padding(.horizontal, Space.md)
                .frame(height: 32)
                .background((configuration.isPressed || hovering) ? Color.semanticAlertTint : Color.bgCard)
                .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                        .strokeBorder(Color.semanticAlertBorder, lineWidth: 1)
                )
                .opacity(isEnabled ? 1 : 0.4)
                .contentShape(Rectangle())
                .pressFeedback(configuration.isPressed)
        }
    }
}

struct GhostDestructiveButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        HoverRegion { hovering in
            configuration.label
                .font(.dlBody.weight(.semibold))
                .foregroundStyle(Color.semanticAlertText)
                .padding(.horizontal, Space.sm)
                .frame(height: 32)
                .background((configuration.isPressed || hovering) ? Color.semanticAlertTint : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                .opacity(isEnabled ? 1 : 0.4)
                .contentShape(Rectangle())
                .pressFeedback(configuration.isPressed)
        }
    }
}

/// For icon-only buttons. It keeps the icon's own colour, dims it while
/// pressed and adds the shared press dip, which `.plain` does not give.
struct PressableIconStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
            .contentShape(Rectangle())
            .pressFeedback(configuration.isPressed)
    }
}

struct CategoryPill: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.dlCaption.weight(.semibold))
            .foregroundStyle(Color.semanticCalmText)
            .padding(.vertical, Space.xxs)
            .padding(.horizontal, Space.sm)
            .background(Capsule().fill(Color.semanticCalmTint))
            .overlay(Capsule().strokeBorder(Color.semanticCalmBorder, lineWidth: 1))
    }
}

// MARK: - App-wide setup

extension View {
    /// Apply once at the root of every window, popover and overlay.
    func daylineTheme() -> some View {
        // No colour scheme is forced here. The window's own appearance decides,
        // and every token above resolves against it.
        self
            .tint(Color.semanticCalm)
            .foregroundStyle(Color.textPrimary)
            .background(Color.bgCanvas)
    }
}
