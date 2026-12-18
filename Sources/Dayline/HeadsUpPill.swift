import AppKit
import Combine
import DaylineCore
import SwiftUI

// The heads-up pill before a break (docs/SPEC-NOTCH-PILL.md). When it shows
// is `BreakHeadsUp.make`, in the model; this file only puts it on screen.
// It is built like the "Has your workday started?" card: a panel that never
// takes focus and is on every Space. It is left out of full-screen Spaces on
// purpose (no `.fullScreenAuxiliary`): there, the menu bar countdown is the
// fallback.

// MARK: - Displays

enum DisplayMirroring {
    /// True while any active display is mirrored, AirPlay included.
    static var isActive: Bool {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return false }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return false }
        return ids.prefix(Int(count)).contains { CGDisplayIsInMirrorSet($0) != 0 }
    }
}

extension HeadsUpLayout.Screen {
    /// The notch comes from the screen's safe area. No private API.
    init(_ screen: NSScreen) {
        self.init(frame: screen.frame, visibleFrame: screen.visibleFrame,
                  notch: HeadsUpLayout.notch(frame: screen.frame, safeTop: screen.safeAreaInsets.top,
                                             leftWidth: screen.auxiliaryTopLeftArea?.width,
                                             rightWidth: screen.auxiliaryTopRightArea?.width))
    }
}

// MARK: - State

@MainActor
final class HeadsUpPillUI: ObservableObject {
    @Published var headsUp: BreakHeadsUp?
    @Published var size: HeadsUpLayout.Size = .intro
    /// The notch's height when the pill hangs from one, else nil.
    @Published var notchHeight: CGFloat?
    /// False until the drop has played.
    @Published var dropped = false

    var startNow: () -> Void = {}
    var snooze: () -> Void = {}
}

/// Never key, never main: the pill must not take keyboard focus.
final class HeadsUpPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Clicks land without activating Dayline, and pointing at the pill is seen
/// while another app is active.
final class HeadsUpHostingView<Content: View>: NSHostingView<Content> {
    var onHover: (Bool) -> Void = { _ in }
    private var tracking: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onHover(true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHover(false)
    }
}

// MARK: - Controller

@MainActor
final class HeadsUpPillController {
    private let model: AppModel
    private let ui = HeadsUpPillUI()
    private var panel: HeadsUpPanel?
    private var host: HeadsUpHostingView<HeadsUpPillView>?
    private var observation: AnyCancellable?
    private var screenObserver: NSObjectProtocol?
    private var introTask: Task<Void, Never>?
    private var screen: HeadsUpLayout.Screen?
    /// The break the pill is up for, so a new due time drops it again.
    private var shownDue: Date?
    private var announcedDue: Date?
    private var hovering = false
    private var introDone = false

    init(model: AppModel) {
        self.model = model
        ui.startNow = { [weak self] in self?.startNow() }
        ui.snooze = { [weak self] in self?.snooze() }
    }

    func start() {
        observation = model.$headsUp
            .receive(on: DispatchQueue.main)
            .sink { [weak self] headsUp in
                MainActor.assumeIsolated { self?.update(headsUp) }
            }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.shownDue != nil else { return }
                self.placeOnScreen()
                self.resize(to: self.ui.size, animated: false)
            }
        }
    }

    /// The `debug` route for screenshots: shows a pill now.
    func showSample() {
        update(BreakHeadsUp(kind: .upcoming, dueAt: Date().addingTimeInterval(110), exerciseTitle: "Box Breathing"))
    }

    var contentView: NSView? { panel?.contentView }

    private func update(_ headsUp: BreakHeadsUp?) {
        guard let headsUp else {
            hide()
            return
        }
        ui.headsUp = headsUp
        guard shownDue != headsUp.dueAt else { return }
        shownDue = headsUp.dueAt
        show(headsUp)
    }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func show(_ headsUp: BreakHeadsUp) {
        introTask?.cancel()
        introDone = false
        hovering = false
        let panel = self.panel ?? makePanel()
        self.panel = panel
        placeOnScreen()
        ui.size = .intro
        ui.dropped = reduceMotion
        resize(to: .intro, animated: false)
        panel.hasShadow = screen?.notch == nil
        if reduceMotion {
            // Reduce Motion: it fades in, it does not drop.
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                panel.animator().alphaValue = 1
            }
        } else {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
            DispatchQueue.main.async { [ui] in
                withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) { ui.dropped = true }
            }
        }
        if announcedDue != headsUp.dueAt {
            announcedDue = headsUp.dueAt
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                                 userInfo: [.announcement: headsUp.announcement(now: Date()),
                                            .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
        introTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(BreakHeadsUp.introSeconds * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.introDone = true
            if !self.hovering { self.resize(to: .compact, animated: true) }
        }
    }

    /// The screen with the menu bar and the pointer. With one menu bar that
    /// is the main display; with a menu bar on every display, the pointer's.
    private func placeOnScreen() {
        let screens = NSScreen.screens
        var target = screens.first
        if NSScreen.screensHaveSeparateSpaces {
            let mouse = NSEvent.mouseLocation
            target = screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? target
        }
        guard let target else { return }
        let info = HeadsUpLayout.Screen(target)
        screen = info
        ui.notchHeight = info.notch?.height
    }

    private func resize(to size: HeadsUpLayout.Size, animated: Bool) {
        guard let panel, let screen else { return }
        let frame = HeadsUpLayout.frame(size, on: screen)
        let change = { self.ui.size = size }
        if animated, !reduceMotion {
            withAnimation(.easeOut(duration: 0.2)) { change() }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            change()
            panel.setFrame(frame, display: true)
        }
    }

    private func hover(_ inside: Bool) {
        hovering = inside
        guard shownDue != nil else { return }
        if inside {
            resize(to: .expanded, animated: true)
        } else {
            resize(to: introDone ? .compact : .intro, animated: true)
        }
    }

    private func startNow() {
        model.startBreakNow()
        hide()
    }

    private func snooze() {
        model.snoozeUpcomingBreak()
    }

    private func hide() {
        introTask?.cancel()
        introTask = nil
        shownDue = nil
        hovering = false
        ui.headsUp = nil
        guard let panel, panel.isVisible else { return }
        if reduceMotion {
            panel.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.shownDue == nil else { return }
                panel.orderOut(nil)
                panel.alphaValue = 1
            }
        })
    }

    private func makePanel() -> HeadsUpPanel {
        let panel = HeadsUpPanel(contentRect: NSRect(x: 0, y: 0, width: HeadsUpLayout.openWidth,
                                                     height: HeadsUpLayout.introHeight),
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // In the menu bar's band, above ordinary windows.
        panel.level = .statusBar
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        let host = HeadsUpHostingView(rootView: HeadsUpPillView(ui: ui))
        host.sizingOptions = []
        host.onHover = { [weak self] inside in self?.hover(inside) }
        panel.contentView = host
        self.host = host
        panel.setAccessibilityLabel("Dayline break heads-up")
        return panel
    }
}

// MARK: - The pill

struct HeadsUpPillView: View {
    @ObservedObject var ui: HeadsUpPillUI
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        GeometryReader { proxy in
            // No periodic timer while the pill is hidden. The panel stays
            // allocated, so a timer wrapped around an empty `if` would keep
            // firing after the first time the pill is shown.
            if let headsUp = ui.headsUp {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    pill(headsUp: headsUp, now: context.date, size: proxy.size)
                }
                .offset(y: ui.dropped ? 0 : -proxy.size.height)
            }
        }
        .clipped()
    }

    private var onNotch: Bool { ui.notchHeight != nil }
    private var highContrast: Bool { contrast == .increased }
    private var ink: Color { onNotch ? .white : DL.ink }
    private var secondaryInk: Color { onNotch ? .white.opacity(0.72) : DL.muted }

    private func pill(headsUp: BreakHeadsUp, now: Date, size: CGSize) -> some View {
        VStack(spacing: 0) {
            if let notch = ui.notchHeight { Color.clear.frame(height: notch) }
            content(headsUp, now: now)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: size.width, height: size.height)
        .background(background)
        .overlay(border)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(headsUp.announcement(now: now))
    }

    @ViewBuilder
    private func content(_ headsUp: BreakHeadsUp, now: Date) -> some View {
        switch ui.size {
        case .compact:
            Button(action: ui.startNow) {
                HStack(spacing: 4) {
                    Image(systemName: "figure.stand")
                        .font(.system(size: 10, weight: .semibold))
                        .symbolBounceOnAppear()
                        .accessibilityHidden(true)
                    Text(headsUp.countdown(now: now))
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                }
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(headsUp.title(now: now))
        case .intro:
            Button(action: ui.startNow) {
                title(headsUp, now: now)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Click to start the break now")
        case .expanded:
            VStack(spacing: Space.xs) {
                Button(action: ui.startNow) {
                    title(headsUp, now: now)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                HStack(spacing: Space.xs) {
                    Button(action: ui.startNow) {
                        Text("Start Now")
                            .font(.dlCaption.weight(.semibold))
                            .foregroundStyle(DL.accentInk)
                            .padding(.horizontal, Space.sm)
                            .frame(height: 22)
                            .background(Capsule().fill(DL.accentAction))
                    }
                    .buttonStyle(.plain)
                    Button(action: ui.snooze) {
                        Text("Snooze")
                            .font(.dlCaption.weight(.semibold))
                            .foregroundStyle(ink)
                            .padding(.horizontal, Space.sm)
                            .frame(height: 22)
                            .background(Capsule().strokeBorder(secondaryInk, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, Space.xs)
        }
    }

    private func title(_ headsUp: BreakHeadsUp, now: Date) -> some View {
        Text(headsUp.title(now: now))
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(ink)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, Space.sm)
    }

    private var radius: CGFloat {
        ui.size == .compact ? 11 : 14
    }

    /// Joined to the notch: square at the top, round at the bottom.
    private var shape: AnyShape {
        if onNotch {
            return AnyShape(UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius,
                                                   style: .continuous))
        }
        return AnyShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    @ViewBuilder
    private var background: some View {
        if onNotch {
            shape.fill(Color.black)
        } else if highContrast {
            // Increase Contrast: solid, not translucent.
            shape.fill(DL.panel)
        } else {
            shape.fill(.regularMaterial)
        }
    }

    @ViewBuilder
    private var border: some View {
        if highContrast {
            shape.stroke(onNotch ? Color.white.opacity(0.6) : DL.lineStrong, lineWidth: 1)
        } else if !onNotch {
            shape.stroke(DL.line, lineWidth: 0.5)
        }
    }
}
