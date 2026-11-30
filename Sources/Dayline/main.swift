import AppKit
import DaylineCore
import SwiftUI

@main
struct DaylineApp {
    static func main() {
        let app = NSApplication.shared
        // A regular app with a Dock icon and a main window; the menu bar item
        // stays as the quick way in.
        app.setActivationPolicy(.regular)
        guard SingleInstance.acquire(directory: Store().directory) else {
            let alert = NSAlert()
            alert.messageText = "Dayline is already running"
            alert.informativeText = "Only one copy can write your day at a time. Use the menu bar icon in the running copy, or quit it first."
            alert.addButton(withTitle: "OK")
            app.activate(ignoringOtherApps: true)
            alert.runModal()
            return
        }
        let delegate = AppDelegate()
        app.delegate = delegate
        // Dayline is light mode only.
        app.appearance = NSAppearance(named: .aqua)
        app.run()
        SingleInstance.release()
    }
}

/// One entry from the app menu's "Start activity" submenus.
private final class ActivityMenuChoice: NSObject {
    let exerciseID: String
    let minutes: Int

    init(exerciseID: String, minutes: Int) {
        self.exerciseID = exerciseID
        self.minutes = minutes
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    let model = AppModel.shared
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var windows: [String: NSWindow] = [:]
    private var overlayWindows: [NSWindow] = []
    private var eventMonitor: Any?
    private var statusDot: NSView?

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildStatusItem()
        buildPopover()
        buildMenu()
        wireModel()
        model.start()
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

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    // MARK: - Menu bar

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }
        button.image = statusImage()
        button.imagePosition = .imageLeading
        button.font = .systemFont(ofSize: 11.5, weight: .medium)
        button.target = self
        button.action = #selector(statusItemClicked(_:))
        button.setAccessibilityLabel("Dayline")
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        let dot = NSView(frame: .zero)
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 2.5
        dot.isHidden = true
        button.addSubview(dot)
        statusDot = dot
        updateStatusItem()
    }

    private func statusImage() -> NSImage? {
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("MenuBarIcon.png"),
            Bundle.main.resourceURL?.appendingPathComponent("MenuBarIcon@2x.png"),
        ].compactMap { $0 }
        for url in candidates {
            if let image = NSImage(contentsOf: url) {
                image.isTemplate = true
                image.size = NSSize(width: 18, height: 18)
                return image
            }
        }
        let fallback = NSImage(systemSymbolName: "figure.walk", accessibilityDescription: "Dayline")
        fallback?.isTemplate = true
        return fallback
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
        popover.appearance = NSAppearance(named: .aqua)
        let host = NSHostingController(rootView: PopoverView().environmentObject(model).daylineTheme())
        host.view.frame = NSRect(x: 0, y: 0, width: 392, height: 640)
        popover.contentSize = NSSize(width: 392, height: 640)
        popover.contentViewController = host
    }

    private func showStatusMenu() {
        let menu = NSMenu()
        let open = NSMenuItem(title: "Open Dayline", action: #selector(menuOpen), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        menu.addItem(.separator())
        if model.today?.end == nil, model.today?.start != nil {
            let brk = NSMenuItem(title: "Start a break", action: #selector(menuBreak), keyEquivalent: "")
            brk.target = self
            menu.addItem(brk)
            let activity = NSMenuItem(title: "Start activity", action: nil, keyEquivalent: "")
            activity.submenu = startActivityMenu()
            menu.addItem(activity)
        }
        if model.today?.start == nil {
            let start = NSMenuItem(title: "Start day", action: #selector(menuStartDay), keyEquivalent: "")
            start.target = self
            menu.addItem(start)
        } else if model.today?.end == nil {
            let end = NSMenuItem(title: "End day", action: #selector(menuEndDay), keyEquivalent: "")
            end.target = self
            menu.addItem(end)
        }
        let quick = NSMenuItem(title: "Quick break", action: nil, keyEquivalent: "")
        let quickMenu = NSMenu(title: "Quick break")
        for (title, kind) in [("Box breathing", BreakKind.boxBreathing),
                              ("Walk on the pad", .walkingPad),
                              ("Stand up and stretch", .standUpStretch),
                              ("Squats", .squats),
                              ("Lunch away", .lunch)] {
            let item = NSMenuItem(title: title, action: #selector(menuQuickBreak(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = kind.rawValue
            quickMenu.addItem(item)
        }
        quick.submenu = quickMenu
        menu.addItem(quick)
        let off = NSMenuItem(title: model.today?.isOff == true ? "Back on today" : "Off today",
                             action: #selector(menuOff), keyEquivalent: "")
        off.target = self
        menu.addItem(off)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Dayline", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuOpen() { show(.main) }
    @objc private func menuBreak() { model.startBreakNow() }
    @objc private func menuStartDay() { model.startDay() }
    @objc private func menuEndDay() { model.endDay() }
    @objc private func menuOff() { model.toggleOffToday() }
    @objc private func menuQuickBreak(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let kind = BreakKind(rawValue: raw) else { return }
        model.startBreak(kind: kind)
    }

    /// Every activity, with the picker's lengths under each one. Blocks come
    /// first so a meeting-length standing block is two clicks away.
    private func startActivityMenu() -> NSMenu {
        let menu = NSMenu(title: "Start activity")
        var didSeparateBreaks = false
        for exercise in model.activityChoices {
            let isBlock = exercise.isBlock
            if !isBlock, !didSeparateBreaks {
                menu.addItem(.separator())
                didSeparateBreaks = true
            }
            let parent = NSMenuItem(title: exercise.name, action: nil, keyEquivalent: "")
            let lengths = NSMenu(title: exercise.name)
            for minutes in exercise.durationPresets {
                let item = NSMenuItem(title: "\(minutes) min",
                                      action: #selector(menuStartActivity(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = ActivityMenuChoice(exerciseID: exercise.id, minutes: minutes)
                lengths.addItem(item)
            }
            lengths.addItem(.separator())
            let custom = NSMenuItem(title: "Custom minutes…",
                                    action: #selector(menuCustomActivity(_:)), keyEquivalent: "")
            custom.target = self
            custom.representedObject = exercise.id
            lengths.addItem(custom)
            parent.submenu = lengths
            menu.addItem(parent)
        }
        return menu
    }

    @objc private func menuStartActivity(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? ActivityMenuChoice else { return }
        model.startActivity(id: choice.exerciseID, minutes: choice.minutes)
    }

    @objc private func menuCustomActivity(_ sender: NSMenuItem) {
        guard let exerciseID = sender.representedObject as? String else { return }
        model.openActivityPicker(exerciseID: exerciseID)
    }

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        let decision = model.decision
        var title = ""
        var dotColor: NSColor?
        if let session = model.session {
            let minutes = max(0, Int(ceil(Double(model.sessionSecondsRemaining) / 60)))
            title = session.isPaused ? "Paused" : "\(session.kind.shortTitle) \(minutes)m"
            dotColor = session.isPaused ? NSColor.daylineWarm : NSColor.daylineCalm
        } else if model.pendingConfirmation != nil {
            title = "Confirm"
            dotColor = NSColor.daylineWarm
        } else if decision.phase == .dayOff {
            title = ""
        } else if decision.isDue {
            title = decision.step == .overlay ? "Break" : (decision.kind?.shortTitle ?? "Break")
            dotColor = NSColor.daylineAccent
        } else if decision.isPausedByMedia && decision.waitingForMeeting != nil {
            title = "In call"
        } else if let seconds = decision.secondsUntilDue, seconds <= 60 * 60 {
            let minutes = max(1, Int(ceil(Double(seconds) / 60)))
            title = "\(minutes)m"
        } else if decision.isFocusActive {
            title = "Focus"
        }
        if dotColor == nil, let warning = model.meetingWarning {
            dotColor = NSColor.daylineAlert
            if title.isEmpty { title = "\(Int(ceil(warning.occupiedHours)))h" }
        }
        if dotColor == nil, decision.phase != .dayOff, model.session == nil,
           !model.settings.garmin.connected, !model.state.settings.showDemoData {
            dotColor = NSColor.daylineWarm
        }
        button.title = title.isEmpty ? "" : " " + title
        button.contentTintColor = .labelColor
        let baseTooltip = model.session.map {
            "\($0.exercise.displayTitle) · \(max(0, Int(ceil(Double(model.sessionSecondsRemaining) / 60)))) min left. Click for the session window."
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

        if let dot = statusDot {
            if let color = dotColor {
                dot.isHidden = false
                dot.layer?.backgroundColor = color.cgColor
                dot.frame = NSRect(x: 12,
                                   y: max(0, button.bounds.maxY - 8),
                                   width: 5, height: 5)
                dot.autoresizingMask = [.maxXMargin, .minYMargin]
            } else {
                dot.isHidden = true
            }
        }
    }

    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Dayline", action: #selector(showAbout), keyEquivalent: "")
            .target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Settings…", action: #selector(menuSettings), keyEquivalent: ",")
            .target = self
        appMenu.addItem(withTitle: "Journal…", action: #selector(menuJournal), keyEquivalent: "j")
            .target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Dayline", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit

        let windowItem = NSMenuItem()
        main.addItem(windowItem)
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(.separator())
        window.addItem(withTitle: "Dayline", action: #selector(menuOpen), keyEquivalent: "0").target = self
        window.addItem(withTitle: "Today's plan", action: #selector(menuPlan), keyEquivalent: "p").target = self
        window.addItem(withTitle: "Summaries", action: #selector(menuSummaries), keyEquivalent: "y").target = self
        window.addItem(withTitle: "Meetings", action: #selector(menuMeetings), keyEquivalent: "e").target = self
        windowItem.submenu = window
        NSApp.mainMenu = main
    }

    @objc private func showAbout() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        let alert = NSAlert()
        alert.messageText = "Dayline \(version) (\(build))"
        alert.informativeText = "A workday coach that gets you out of the chair.\n\nLocal-first. Calendar and idle signals stay on this Mac. Nothing is sent anywhere without your choice."
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Save diagnostics…")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn {
            model.exportDiagnostics()
        }
    }

    @objc private func menuSettings() { show(.settings) }
    @objc private func menuJournal() { show(.journal) }
    @objc private func menuPlan() { show(.plan) }
    @objc private func menuSummaries() { show(.summaries) }
    @objc private func menuMeetings() { show(.meetings) }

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
        model.onMeetingLoadChanged = { [weak self] in
            self?.updateStatusItem()
        }
        NotificationCenter.default.addObserver(forName: .daylineShowOverlay, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.showOverlay() }
        }
        NotificationCenter.default.addObserver(forName: .daylineHideOverlay, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.hideOverlay() }
        }
    }

    private func handleShow(_ value: String) {
        defer { scheduleCapture(value) }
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
        case "meetings": show(.meetings)
        case "plan": show(.plan)
        case "main": show(.main)
        case "activities": model.mainSection = .activities; show(.main)
        case "reflection": model.openReflection()
        case "checkin": model.checkInSource = .manual; show(.checkIn)
        case "popover": togglePopover()
        case "overlay": showOverlay()
        case "session": model.startBreakNow()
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
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window: NSWindow
        switch route {
        case .main:
            window = makeWindow(title: "Dayline", size: NSSize(width: 1240, height: 820), route: route)
            window.minSize = NSSize(width: 960, height: 600)
            window.setFrameAutosaveName("dayline.main")
            window.contentView = NSHostingView(rootView: MainWindowView().environmentObject(model).daylineTheme())
        case .reflection:
            window = makeWindow(title: "End of day", size: NSSize(width: 820, height: 760), route: route)
            window.contentView = NSHostingView(rootView: ReflectionView().environmentObject(model).daylineTheme())
        case .settings:
            window = makeWindow(title: "Dayline Settings", size: NSSize(width: 900, height: 700), route: route)
            window.contentView = NSHostingView(rootView: SettingsView().environmentObject(model).daylineTheme())
        case .checkIn:
            window = makeWindow(title: "How are you doing?", size: NSSize(width: 520, height: 680), route: route)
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
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makeWindow(title: String, size: NSSize, route: WindowRoute) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = title
        window.identifier = NSUserInterfaceItemIdentifier("dayline." + route.rawValue)
        window.minSize = NSSize(width: 480, height: 420)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = NSColor.daylineCanvas
        window.titlebarAppearsTransparent = false
        return window
    }

    private func openSessionWindow() {
        guard model.session != nil || model.pendingConfirmation != nil else { return }
        let title = model.session?.exercise.name ?? "Confirm the end"
        if let existing = windows["session"] {
            existing.title = title
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = makeWindow(title: title, size: NSSize(width: 560, height: 660), route: .session)
        window.styleMask = [.titled, .closable]
        window.identifier = NSUserInterfaceItemIdentifier("dayline.session")
        window.contentView = NSHostingView(rootView: SessionView().environmentObject(model).daylineTheme())
        window.delegate = self
        windows["session"] = window
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showOnboarding() {
        let key = "onboarding"
        if let existing = windows[key] {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = makeWindow(title: "Welcome to Dayline", size: NSSize(width: 620, height: 560),
                                route: .journal)
        window.identifier = NSUserInterfaceItemIdentifier("dayline.onboarding")
        window.contentView = NSHostingView(rootView: OnboardingView().environmentObject(model).daylineTheme())
        window.delegate = self
        windows[key] = window
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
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
        for screen in NSScreen.screens {
            let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless],
                                  backing: .buffered, defer: false)
            window.isOpaque = false
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .aqua)
            window.backgroundColor = .clear
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.ignoresMouseEvents = false
            window.contentView = NSHostingView(rootView: BreakOverlayView().environmentObject(model).daylineTheme())
            window.setFrame(screen.frame, display: true)
            window.orderFrontRegardless()
            overlayWindows.append(window)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    private func hideOverlay() {
        for window in overlayWindows {
            window.orderOut(nil)
            window.close()
        }
        overlayWindows.removeAll()
    }
}
