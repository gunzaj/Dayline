import AppKit
import Combine
import Darwin
import DaylineCore
import QuartzCore
import SwiftUI

@main
struct DaylineApp {
    static func main() {
        // A helper that exits before reading its stdin turns the write into
        // EPIPE. Without this, that write kills the whole app with SIGPIPE.
        signal(SIGPIPE, SIG_IGN)
        let app = NSApplication.shared
        // A regular app with a Dock icon and a main window; the menu bar item
        // stays as the quick way in.
        app.setActivationPolicy(.regular)
        guard SingleInstance.acquire(directory: Store().directory) else {
            // The other copy already owns the state file. Bring it forward
            // instead of making the user find it in the Dock.
            let bundleID = Bundle.main.bundleIdentifier
            let existing = bundleID.flatMap {
                NSRunningApplication.runningApplications(withBundleIdentifier: $0)
                    .first { $0.processIdentifier != getpid() }
            }
            if let existing {
                existing.activate(options: [.activateAllWindows])
            } else {
                let alert = NSAlert()
                alert.messageText = "Dayline is already running"
                alert.informativeText = "Only one copy can write your day at a time. Use the menu bar icon in the running copy, or quit it first."
                alert.addButton(withTitle: "OK")
                app.activate(ignoringOtherApps: true)
                alert.runModal()
            }
            return
        }
        let delegate = AppDelegate()
        app.delegate = delegate
        // Light, dark or system is set per window and popover, never on the
        // app: an app-wide appearance also reaches the status item and paints
        // it for the wrong menu bar.
        app.run()
        SingleInstance.release()
    }
}

/// A borderless window that can still take keyboard focus and be reached by
/// VoiceOver. The plain borderless style refuses key status, so Esc, Return and
/// the accessibility cursor never got to the break card.
///
/// It is pinned to its screen's frame. The hosting view once grew the window to
/// the card's minimum height (2577 pt for the three-card menu), which carried
/// the card and its close button off every display and left no way out.
final class OverlayWindow: NSWindow {
    var pinnedFrame: NSRect?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(pinnedFrame ?? frameRect, display: flag)
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        pinnedFrame ?? frameRect
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    let model = AppModel.shared
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var windows: [String: NSWindow] = [:]
    private var overlayWindows: [NSWindow] = []
    /// Esc as a global hotkey while the overlay is up. macOS may refuse to
    /// make Dayline the active app, and then Esc went to the app behind the
    /// overlay, which could not be seen or clicked.
    private let overlayEscape = HotKeyManager(identifier: 3)
    private var eventMonitor: Any?
    private var statusAppearanceObservation: NSKeyValueObservation?
    /// Loaded once. Tinted copies are kept by tint and menu-bar brightness.
    private var baseStatusGlyph: NSImage?
    private var tintedStatusGlyphs: [String: NSImage] = [:]
    private let stageEscape = HotKeyManager(identifier: 4)
    private var stageWindow: OverlayWindow?
    private var stageAwake: NSObjectProtocol?
    private var noticePanel: NSPanel?
    private var noticeObservation: AnyCancellable?
    /// The heads-up pill before a break.
    private lazy var headsUpPill = HeadsUpPillController(model: model)
    /// The main menu bar and the status item's right-click menu.
    private lazy var menus = MenuController(model: model,
                                            show: { [weak self] route in self?.show(route) },
                                            showAbout: { [weak self] in self?.showAbout() })

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildStatusItem()
        buildPopover()
        wireModel()
        model.start()
        // After `start()`: the Break menu shows the global hotkeys, and only
        // the ones that registered.
        menus.install()
        // DAYLINE_SHOW is the screenshot/debug route. It skips onboarding so the
        // requested screen is the one captured.
        if model.onboardingStep != nil,
           ProcessInfo.processInfo.environment["DAYLINE_SHOW"] == nil {
            showOnboarding()
        } else if ProcessInfo.processInfo.environment["DAYLINE_SHOW"] == nil {
            show(.main)
        }
        if ProcessInfo.processInfo.environment["DAYLINE_DEMO"] == "1" {
            model.evaluate(forceTick: true)
        }
        if let show = ProcessInfo.processInfo.environment["DAYLINE_SHOW"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.handleShow(show)
            }
        }
    }

    /// `dayline://` links from Shortcuts, Raycast, a Stream Deck or `open`.
    /// Nothing runs before onboarding is finished, and an unknown link is
    /// ignored rather than guessed at.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard model.onboardingStep == nil else { return }
        for url in urls {
            guard let command = DaylineCommand(url: url) else {
                model.toast = "Dayline did not recognise that link."
                continue
            }
            model.perform(command)
        }
    }

    /// Clicking the Dock icon with no window open brings the main window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { show(.main) }
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        // Coming back from System Settings is the usual way permission changes.
        model.notifications.refreshStatus()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.flushAndSave()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// No window restores itself; claiming otherwise makes AppKit write a
    /// restoration file that nothing reads back.
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { false }

    // MARK: - Menu bar

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }
        button.image = statusImage()
        button.imagePosition = .imageLeading
        button.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        button.target = self
        button.action = #selector(statusItemClicked(_:))
        button.setAccessibilityLabel("Dayline")
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        // The icon colours are picked for the menu bar they sit on, which
        // changes with the system appearance and with the wallpaper.
        statusAppearanceObservation = button.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.updateStatusItem() }
        }
        updateStatusItem()
    }

    private var menuBarIsDark: Bool {
        let appearance = statusItem.button?.effectiveAppearance ?? NSApp.effectiveAppearance
        let match = appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark])
        return match == .darkAqua || match == .vibrantDark
    }

    /// The Dayline glyph at both 1x and 2x. With no tint it is a template
    /// image, which the menu bar draws in its own colour like every other
    /// icon there; a tint is only for a due or overdue break.
    private func statusImage(_ tint: StatusTint? = nil) -> NSImage? {
        let size = NSSize(width: 18, height: 18)
        let glyph: NSImage
        if let baseStatusGlyph {
            glyph = baseStatusGlyph
        } else {
            let loaded = NSImage(size: size)
            for name in ["MenuBarIcon.png", "MenuBarIcon@2x.png"] {
                guard let url = Bundle.main.resourceURL?.appendingPathComponent(name),
                      let data = try? Data(contentsOf: url),
                      let rep = NSBitmapImageRep(data: data) else { continue }
                rep.size = size
                loaded.addRepresentation(rep)
            }
            guard !loaded.representations.isEmpty else { return symbolIcon("figure.walk", tint) }
            baseStatusGlyph = loaded
            glyph = loaded
        }
        guard let tint else {
            let template = glyph.copy() as? NSImage ?? glyph
            template.isTemplate = true
            return template
        }
        let dark = menuBarIsDark
        let key = "\(tint)-\(dark)"
        if let cached = tintedStatusGlyphs[key] { return cached }
        let color = tint.color(onDark: dark)
        let image = NSImage(size: size, flipped: false) { rect in
            glyph.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        image.isTemplate = false
        tintedStatusGlyphs[key] = image
        return image
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp {
            showStatusMenu()
            return
        }
        togglePopover()
    }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            closePopover()
        } else {
            model.isPopoverOpen = true
            model.evaluate(forceTick: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                Task { @MainActor in self?.closePopover() }
            }
        }
    }

    private func closePopover() {
        popover.performClose(nil)
        model.isPopoverOpen = false
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
        statusItem.button?.state = .off
    }

    private func buildPopover() {
        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.appearance = preferredAppearance
        let host = NSHostingController(rootView: PopoverView().environmentObject(model).daylineTheme())
        host.view.frame = NSRect(x: 0, y: 0, width: 392, height: 640)
        popover.contentSize = NSSize(width: 392, height: 640)
        popover.contentViewController = host
    }

    private func showStatusMenu() {
        statusItem.menu = menus.statusMenu()
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        let decision = model.decision
        var title = ""
        if let session = model.session {
            let minutes = max(0, Int(ceil(Double(model.sessionSecondsRemaining) / 60)))
            title = session.isPaused ? "Paused" : "\(session.kind.shortTitle) \(minutes)m"
        } else if model.pendingConfirmation != nil {
            title = "Confirm"
        } else if decision.phase == .dayOff {
            title = ""
        } else if decision.isDue {
            title = "Due"
        } else if decision.isPausedByMedia, let meeting = decision.waitingForMeeting {
            title = Meetings.isMeetingCandidate(meeting) ? "In call" : "Busy"
        } else if let seconds = model.secondsUntilDue, seconds <= 60 * 60 {
            let minutes = max(1, Int(ceil(Double(seconds) / 60)))
            title = "\(minutes)m"
        } else if model.isFocusActive {
            title = "Focus"
        }
        if let warning = model.meetingWarning, title.isEmpty {
            title = "\(Int(ceil(warning.occupiedHours)))h"
        }
        let shown = title.isEmpty ? "" : " " + title
        if let tint = dueTint(decision), !shown.isEmpty {
            // Only a due break is drawn in colour, word included.
            button.attributedTitle = NSAttributedString(string: shown, attributes: [
                .foregroundColor: tint.color(onDark: menuBarIsDark),
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium),
            ])
        } else {
            // A plain title is drawn by the menu bar in its own colour.
            button.title = shown
        }
        button.contentTintColor = nil
        let baseTooltip = model.session.map {
            "\($0.exercise.displayTitle) · \(max(0, Int(ceil(Double(model.sessionSecondsRemaining) / 60)))) min left. Click to pause or end it."
        } ?? model.pendingConfirmation.map {
            "\($0.title) · \($0.minutes) min. Confirm to count it."
        } ?? (decision.isDue
              ? "\(decision.exercise?.displayTitle ?? "Break") — \(decision.why)"
              : decision.why)
        if let warning = model.meetingWarning {
            button.toolTip = baseTooltip + " Next week: \(String(format: "%.1f", warning.occupiedHours)) h of meetings."
        } else {
            button.toolTip = baseTooltip
        }

        button.image = menuBarIcon(decision: decision, warning: model.meetingWarning)
        button.imagePosition = .imageLeading
    }

    /// The colour for a break that is due, and nil for everything else. A
    /// break that has reached the overlay step is overdue and turns red.
    private func dueTint(_ decision: BreakDecision) -> StatusTint? {
        guard model.session == nil, model.pendingConfirmation == nil,
              decision.phase != .dayOff, decision.isDue else { return nil }
        return decision.step == .overlay ? .alert : .accent
    }

    /// The icon says what is happening by its shape: a timer for a session, a
    /// bell for a due break, an arc for how much of today's standing target
    /// is done. It is monochrome, like the icons around it, except when a
    /// break is due.
    private func menuBarIcon(decision: BreakDecision, warning: MeetingWarning?) -> NSImage? {
        if let session = model.session {
            let name = session.kind == .boxBreathing
                ? "lungs.fill"
                : (session.isPaused ? "pause.circle.fill" : "timer")
            return symbolIcon(name, nil) ?? statusImage()
        }
        if model.pendingConfirmation != nil { return symbolIcon("checkmark.circle.fill", nil) }
        if let tint = dueTint(decision) { return symbolIcon("bell.fill", tint) }
        if warning != nil { return symbolIcon("exclamationmark.triangle.fill", nil) }
        if decision.phase == .dayOff { return statusImage() }
        let targets = model.today?.targets ?? model.settings.targets
        let moved = model.todayMetrics.movedMinutes
        guard targets.standingMinutes > 0, moved > 0 else { return statusImage() }
        return progressIcon(Double(moved) / Double(targets.standingMinutes))
    }

    private func symbolIcon(_ name: String, _ tint: StatusTint?) -> NSImage? {
        var config = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        if let tint {
            config = config.applying(.init(paletteColors: [tint.color(onDark: menuBarIsDark)]))
        }
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return nil }
        image.isTemplate = tint == nil
        return image
    }

    /// A 16 pt arc, as a template image: the track is faint, the completed
    /// part solid, and the menu bar supplies the colour.
    private func progressIcon(_ fraction: Double) -> NSImage {
        let side: CGFloat = 16
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            let center = NSPoint(x: side / 2, y: side / 2)
            let radius: CGFloat = 5.6
            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
            track.lineWidth = 1.6
            NSColor.black.withAlphaComponent(0.32).setStroke()
            track.stroke()
            let done = min(1, max(0, fraction))
            if done > 0.01 {
                let arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: radius,
                              startAngle: 90, endAngle: 90 - 360 * done, clockwise: true)
                arc.lineWidth = 2.4
                arc.lineCapStyle = .round
                NSColor.black.setStroke()
                arc.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private func showAbout() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        let alert = NSAlert()
        alert.messageText = "Dayline \(version) (\(build))"
        alert.informativeText = "A workday coach that gets you out of the chair.\n\nLocal-first. Calendar and idle signals stay on this Mac. Nothing is sent anywhere without your choice."
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Save Diagnostics…")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn {
            model.exportDiagnostics()
        }
    }

    // MARK: - Model wiring

    private func wireModel() {
        model.requestWindow = { [weak self] route in
            self?.show(route)
        }
        model.closePopover = { [weak self] in
            self?.closePopover()
        }
        model.closeOnboarding = { [weak self] in
            self?.windows["onboarding"]?.close()
        }
        model.onDecisionChanged = { [weak self] in
            self?.updateStatusItem()
        }
        headsUpPill.start()
        model.onAppearanceChanged = { [weak self] in
            self?.applyAppearance()
        }
        model.onMeetingLoadChanged = { [weak self] in
            self?.updateStatusItem()
        }
        // The published value arrives before the model holds it, so the
        // panel is laid out on the next turn of the run loop.
        noticeObservation = model.$dayStartQuestion.map { $0 != nil }
            .combineLatest(model.$planReadyNotice.map { $0 != nil }, model.$awayQuestion.map { $0 != nil })
            .map { $0 || $1 || $2 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] visible in
                MainActor.assumeIsolated { self?.updateNoticePanel(visible: visible) }
            }
        model.onStageChanged = { [weak self] shown in
            if shown { self?.showStage() } else { self?.hideStage() }
        }
        NotificationCenter.default.addObserver(forName: .daylineShowOverlay, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.showOverlay() }
        }
        NotificationCenter.default.addObserver(forName: .daylineHideOverlay, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.hideOverlay() }
        }
        // A display added, removed or rearranged must not leave the overlay
        // stretched over the old frame or missing a new screen.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.stageWindow != nil {
                    self.hideStage()
                    self.showStage()
                }
                guard !self.overlayWindows.isEmpty else { return }
                self.hideOverlay()
                self.showOverlay()
            }
        }
    }

    private func handleShow(_ value: String) {
        defer { scheduleCapture(value) }
        if value == "settings-activity" {
            // One activity with its details open, for the screenshot route.
            SettingsUI.shared.selectedActivityID = nil
            model.settingsTab = .activities
            show(.settings)
            return
        }
        if value.hasPrefix("settings-") {
            let name = String(value.dropFirst("settings-".count))
            if let tab = SettingsTab.allCases.first(where: { $0.rawValue.lowercased() == name }) {
                model.settingsTab = tab
            }
            show(.settings)
            return
        }
        switch value {
        case "settings": show(.settings)
        case "journal": show(.journal)
        case "summaries": show(.summaries)
        case "year": model.summaryTab = .year; show(.summaries)
        case "week": model.summaryTab = .week; show(.summaries)
        case "patterns": model.summaryTab = .patterns; show(.summaries)
        case "meetings": show(.meetings)
        case "plan": show(.plan)
        case "main": show(.main)
        case "activities": model.mainSection = .activities; show(.main)
        case "coach": model.mainSection = .coach; show(.main)
        case "reflection": model.openReflection()
        case "checkin": model.checkInSource = .manual; show(.checkIn)
        case "popover": togglePopover()
        case "overlay": showOverlay()
        case "headsup": headsUpPill.showSample()
        case "session": model.startBreakNow()
        case "daystart":
            model.dayStartQuestion = DayStartQuestion(activeSince: model.now.addingTimeInterval(-13 * 60))
        case "away":
            let back = model.now
            model.awayQuestion = AwayQuestion(
                absence: Absence(start: back.addingTimeInterval(-12 * 60), end: back), credit: .movement,
                minutes: 12, clock: WorkDay(dayKey: DayKey.make(back), date: back).seatedClock)
        case "stage":
            model.startBreakNow()
            model.showStage()
        case "planready":
            model.planReadyNotice = PlanReadyNotice(
                dayKey: DayKey.make(model.now), breakCount: 6,
                note: "A short night and four hours of calls: keep the breaks gentle.",
                firstExercise: "Box breathing", firstAt: model.now.addingTimeInterval(25 * 60))
        default: togglePopover()
        }
    }

    // MARK: - Debug capture

    private func scheduleCapture(_ value: String) {
        guard let path = ProcessInfo.processInfo.environment["DAYLINE_CAPTURE"] else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self else { return }
            let view: NSView?
            if value == "popover" {
                view = self.popover.contentViewController?.view
            } else if value == "overlay" {
                view = self.overlayWindows.first?.contentView
            } else if value == "daystart" || value == "planready" || value == "away" {
                view = self.noticePanel?.contentView
            } else if value == "stage" {
                view = self.stageWindow?.contentView
            } else if value == "headsup" {
                view = self.headsUpPill.contentView
            } else if let window = self.windows[value] {
                view = window.contentView
            } else {
                view = NSApp.keyWindow?.contentView
                    ?? self.windows.values.first(where: { $0.isVisible })?.contentView
                    ?? NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil })?.contentView
            }
            guard let view else { return }
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            if let data = rep.representation(using: .png, properties: [:]) {
                try? data.write(to: URL(fileURLWithPath: path))
            }
        }
    }

    // MARK: - Appearance

    /// nil follows macOS. The appearance goes on each window and the popover,
    /// never on `NSApp`: an app-wide appearance reaches the status item too
    /// and draws it for the wrong menu bar.
    private var preferredAppearance: NSAppearance? {
        switch model.settings.appearance {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    private func applyAppearance() {
        let appearance = preferredAppearance
        popover.appearance = appearance
        for window in windows.values { window.appearance = appearance }
        for window in overlayWindows { window.appearance = appearance }
        noticePanel?.appearance = appearance
        stageWindow?.appearance = appearance
    }

    // MARK: - Windows

    private func show(_ requested: WindowRoute) {
        if requested == .session { openSessionWindow(); return }
        closePopover()
        // Journal, plan, summaries and meetings live in the main window's sidebar.
        var route = requested
        switch requested {
        case .journal: model.mainSection = .journal; route = .main
        case .plan: model.mainSection = .plan; route = .main
        case .summaries, .insight: model.mainSection = .summaries; route = .main
        case .meetings: model.mainSection = .meetings; route = .main
        default: break
        }
        let key = route.rawValue
        if let existing = windows[key] {
            present(existing)
            return
        }
        let window: NSWindow
        switch route {
        case .main:
            window = makeWindow(title: "Dayline", size: NSSize(width: 1240, height: 820), route: route)
            window.minSize = NSSize(width: 960, height: 600)
            window.setFrameAutosaveName("dayline.main")
            // The sidebar runs to the top of the window, under the toolbar.
            window.styleMask.insert(.fullSizeContentView)
            window.toolbarStyle = .unified
            let host = NSHostingView(rootView: MainWindowView().environmentObject(model).daylineTheme())
            // The split view's title, subtitle and toolbar belong to this
            // hand-built window.
            host.sceneBridgingOptions = [.title, .toolbars]
            window.contentView = host
        case .reflection:
            window = makeWindow(title: "End of day", size: NSSize(width: 820, height: 760), route: route)
            // The reflection content has a fixed two-column chart/card row.
            window.minSize = NSSize(width: 780, height: 660)
            window.contentView = NSHostingView(rootView: ReflectionView().environmentObject(model).daylineTheme())
        case .settings:
            window = makeWindow(title: "Dayline Settings", size: NSSize(width: 900, height: 700), route: route)
            // The widest settings controls need more than the generic minimum.
            window.minSize = NSSize(width: 820, height: 640)
            window.styleMask.insert(.fullSizeContentView)
            window.toolbarStyle = .unified
            let host = NSHostingView(rootView: SettingsView().environmentObject(model).daylineTheme())
            // The pane's name in the toolbar comes from the SwiftUI side.
            host.sceneBridgingOptions = [.title, .toolbars]
            window.contentView = host
        case .checkIn:
            window = makeWindow(title: "How are you doing?", size: NSSize(width: 540, height: 800), route: route)
            window.minSize = NSSize(width: 520, height: 620)
            window.contentView = NSHostingView(rootView: CheckInView().environmentObject(model).daylineTheme())
        case .journal, .plan, .summaries, .insight, .meetings, .session:
            return
        }
        windows[key] = window
        window.delegate = self
        // The main window comes back where it was left; others open centred.
        if route != .main || !window.setFrameUsingName("dayline.main") {
            window.center()
        }
        present(window)
    }

    /// Bring a window forward without letting the main window take the front
    /// back. Activating after `makeKeyAndOrderFront` let AppKit activate the
    /// app and then raise its main window, so Settings flashed and fell behind
    /// on the first click after switching away from Dayline. Activate first,
    /// raise the window, and raise it again once activation has landed.
    private func present(_ window: NSWindow) {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { [weak window] in
            guard let window, window.isVisible else { return }
            window.makeKeyAndOrderFront(nil)
        }
    }

    private func makeWindow(title: String, size: NSSize, route: WindowRoute) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = title
        window.identifier = NSUserInterfaceItemIdentifier("dayline." + route.rawValue)
        window.minSize = NSSize(width: 480, height: 420)
        window.isReleasedWhenClosed = false
        window.appearance = preferredAppearance
        window.backgroundColor = NSColor.daylineCanvas
        window.titlebarAppearsTransparent = false
        return window
    }

    private func openSessionWindow() {
        guard model.session != nil || model.pendingConfirmation != nil || model.countedSession != nil else { return }
        let title = model.session?.exercise.name ?? model.pendingConfirmation?.title
            ?? model.countedSession?.title ?? "Session"
        if let existing = windows["session"] {
            existing.title = title
            present(existing)
            return
        }
        let window = makeWindow(title: title, size: NSSize(width: 560, height: 720), route: .session)
        // Keep it resizable: a long exercise stacks the guidance card, the
        // steps and the two button rows, and a fixed 660 pt window cut off the
        // bottom row on smaller displays.
        window.minSize = NSSize(width: 520, height: 520)
        window.identifier = NSUserInterfaceItemIdentifier("dayline.session")
        window.contentView = NSHostingView(rootView: SessionView().environmentObject(model).daylineTheme())
        window.delegate = self
        windows["session"] = window
        window.center()
        present(window)
    }

    private func showOnboarding() {
        let key = "onboarding"
        if let existing = windows[key] {
            present(existing)
            return
        }
        let window = makeWindow(title: "Welcome to Dayline", size: NSSize(width: 620, height: 560),
                                route: .journal)
        // The onboarding layout is a fixed 620×560 composition; resizing it
        // only clips the content or leaves dead space.
        window.styleMask.remove(.resizable)
        window.minSize = NSSize(width: 620, height: 560)
        window.identifier = NSUserInterfaceItemIdentifier("dayline.onboarding")
        window.contentView = NSHostingView(rootView: OnboardingView().environmentObject(model).daylineTheme())
        window.delegate = self
        windows[key] = window
        window.center()
        present(window)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        for (key, value) in windows where value === window {
            windows.removeValue(forKey: key)
        }
        // Closing the session window hides it. The timer keeps running and the
        // menu bar still shows the countdown; reopening resumes the same view.
        // Closing onboarding is not the same as finishing it: only the final
        // button should mark the account as set up.
    }

    func popoverDidClose(_ notification: Notification) {
        model.isPopoverOpen = false
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
    }

    // MARK: - Overlay

    private func showOverlay() {
        guard overlayWindows.isEmpty else { return }
        for (index, screen) in NSScreen.screens.enumerated() {
            let window = OverlayWindow(contentRect: screen.frame, styleMask: [.borderless],
                                       backing: .buffered, defer: false)
            window.isOpaque = false
            window.isReleasedWhenClosed = false
            window.appearance = preferredAppearance
            window.backgroundColor = .clear
            // Above the menu bar, the Dock and full-screen apps, but below
            // pop-up menus: at screen-saver level the Skip menu opened behind
            // the overlay, out of sight.
            window.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.ignoresMouseEvents = false
            let host = NSHostingView(rootView: BreakOverlayView().environmentObject(model).daylineTheme())
            // The card sizes itself to the screen, never the screen to the card.
            host.sizingOptions = []
            window.contentView = host
            window.pinnedFrame = screen.frame
            window.setFrame(screen.frame, display: true)
            window.alphaValue = 0
            if index == 0 {
                // A borderless window is not key by default, so Esc, Return and
                // VoiceOver never reached the card.
                window.makeKeyAndOrderFront(nil)
            } else {
                window.orderFrontRegardless()
            }
            overlayWindows.append(window)
        }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            for window in overlayWindows { window.alphaValue = 1 }
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                for window in overlayWindows { window.animator().alphaValue = 1 }
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        var escape = HotkeySetting()
        escape.keyCode = 53
        escape.command = false
        escape.option = false
        overlayEscape.onPress = { [weak self] in
            MainActor.assumeIsolated {
                self?.model.dismissBreakPrompt()
                // Straight to the windows too: Esc must work whatever the model thinks.
                self?.hideOverlay()
            }
        }
        if !overlayEscape.register(escape) {
            DaylineLog.app.error("Esc could not be registered for the break overlay")
        }
    }

    // MARK: - Session stage

    /// A guided session across the main screen. The other displays stay as
    /// they are: I asked for this one, it is not there to stop me working.
    private func showStage() {
        guard stageWindow == nil, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let window = OverlayWindow(contentRect: screen.frame, styleMask: [.borderless],
                                   backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = preferredAppearance
        window.backgroundColor = .daylineCanvas
        window.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let host = NSHostingView(rootView: SessionStageView().environmentObject(model).daylineTheme())
        host.sizingOptions = []
        window.contentView = host
        window.pinnedFrame = screen.frame
        window.setFrame(screen.frame, display: true)
        window.setAccessibilityLabel("Dayline session")
        window.makeKeyAndOrderFront(nil)
        stageWindow = window
        NSApp.activate(ignoringOtherApps: true)
        // Nobody touches the Mac during ten minutes on the mat, and the
        // screen must not go dark halfway through.
        stageAwake = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Guided session on screen")
        var escape = HotkeySetting()
        escape.keyCode = 53
        escape.command = false
        escape.option = false
        stageEscape.onPress = { [weak self] in
            MainActor.assumeIsolated {
                self?.model.leaveStage()
                self?.hideStage()
            }
        }
        if !stageEscape.register(escape) {
            DaylineLog.app.error("Esc could not be registered for the session stage")
        }
    }

    private func hideStage() {
        stageEscape.unregister()
        if let stageAwake {
            ProcessInfo.processInfo.endActivity(stageAwake)
            self.stageAwake = nil
        }
        stageWindow?.orderOut(nil)
        stageWindow?.close()
        stageWindow = nil
    }

    // MARK: - Floating notice card

    /// Top-right of the main screen, above other windows and on every Space.
    /// It never takes focus: the question must not interrupt typing.
    private func updateNoticePanel(visible: Bool) {
        guard visible else {
            noticePanel?.orderOut(nil)
            return
        }
        let panel = noticePanel ?? makeNoticePanel()
        noticePanel = panel
        panel.appearance = preferredAppearance
        guard let host = panel.contentView else { return }
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        let screen = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        let origin = NSPoint(x: screen.maxX - size.width - 16, y: screen.maxY - size.height - 16)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
    }

    private func makeNoticePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: NoticeCardView.width, height: 140),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = NoticeHostingView(rootView: NoticeCardView().environmentObject(model))
        panel.setAccessibilityLabel("Dayline notice")
        return panel
    }

    private func hideOverlay() {
        overlayEscape.unregister()
        for window in overlayWindows {
            window.orderOut(nil)
            window.close()
        }
        overlayWindows.removeAll()
    }
}
