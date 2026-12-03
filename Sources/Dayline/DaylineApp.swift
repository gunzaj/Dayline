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
final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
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
    private var statusAppearanceObservation: NSKeyValueObservation?
    private var noticePanel: NSPanel?
    private var noticeObservation: AnyCancellable?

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
        button.font = .systemFont(ofSize: 11.5, weight: .medium)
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

    /// The colours the menu bar icon can take. Each has a brighter variant
    /// for a dark menu bar and a deeper one for a light menu bar.
    private enum StatusTint {
        case accent, calm, warm, alert

        func color(onDark: Bool) -> NSColor {
            switch self {
            case .accent: return onDark ? NSColor(Color(hex: 0xFF9A3D)) : NSColor(Color(hex: 0xD96B0B))
            case .calm:   return onDark ? NSColor(Color(hex: 0x5FD0A8)) : NSColor(Color(hex: 0x1F7A5E))
            case .warm:   return onDark ? NSColor(Color(hex: 0xF5BC5C)) : NSColor(Color(hex: 0xA86A0C))
            case .alert:  return onDark ? NSColor(Color(hex: 0xFF8A78)) : NSColor(Color(hex: 0xC2412F))
            }
        }
    }

    private var menuBarIsDark: Bool {
        let appearance = statusItem.button?.effectiveAppearance ?? NSApp.effectiveAppearance
        let match = appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark])
        return match == .darkAqua || match == .vibrantDark
    }

    /// The Dayline glyph in the given colour, at both 1x and 2x.
    private func statusImage(_ tint: StatusTint = .accent) -> NSImage? {
        let size = NSSize(width: 18, height: 18)
        let glyph = NSImage(size: size)
        for name in ["MenuBarIcon.png", "MenuBarIcon@2x.png"] {
            guard let url = Bundle.main.resourceURL?.appendingPathComponent(name),
                  let data = try? Data(contentsOf: url),
                  let rep = NSBitmapImageRep(data: data) else { continue }
            rep.size = size
            glyph.addRepresentation(rep)
        }
        guard !glyph.representations.isEmpty else { return symbolIcon("figure.walk", tint) }
        let color = tint.color(onDark: menuBarIsDark)
        let image = NSImage(size: size, flipped: false) { rect in
            glyph.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        image.isTemplate = false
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
        let menu = NSMenu()
        let open = NSMenuItem(title: "Open Dayline", action: #selector(menuOpen), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        menu.addItem(.separator())
        // Whatever is running can be paused or ended from here.
        if let session = model.session {
            if model.sessionBelongsToCurrentMeeting {
                addItem(to: menu, "Meeting ended, end \(session.exercise.displayTitle)", #selector(menuMeetingEnded))
            }
            addItem(to: menu, "End \(session.exercise.displayTitle) now", #selector(menuEndSession))
            addItem(to: menu, session.isPaused ? "Resume" : "Pause",
                    session.isPaused ? #selector(menuResumeSession) : #selector(menuPauseSession))
            addItem(to: menu, "Stop, no credit", #selector(menuAbandonSession))
            menu.addItem(.separator())
        } else if model.endableMeeting != nil {
            addItem(to: menu, "Meeting ended", #selector(menuMeetingEnded))
            menu.addItem(.separator())
        }
        if model.session == nil, model.today?.end == nil, model.today?.start != nil {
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
                              ("Eye rest", .eyeRest),
                              ("Walk outside", .outdoorWalk),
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

    private func addItem(to menu: NSMenu, _ title: String, _ action: Selector) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
    }

    @objc private func menuEndSession() { model.endSession() }
    @objc private func menuPauseSession() { model.pauseSession() }
    @objc private func menuResumeSession() { model.resumeSession() }
    @objc private func menuAbandonSession() { model.abandonSession() }
    @objc private func menuMeetingEnded() { model.endMeetingNow() }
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
        if let session = model.session {
            let minutes = max(0, Int(ceil(Double(model.sessionSecondsRemaining) / 60)))
            title = session.isPaused ? "Paused" : "\(session.kind.shortTitle) \(minutes)m"
        } else if model.pendingConfirmation != nil {
            title = "Confirm"
        } else if decision.phase == .dayOff {
            title = ""
        } else if decision.isDue {
            title = decision.step == .overlay ? "Break" : (decision.kind?.shortTitle ?? "Break")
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
        button.title = title.isEmpty ? "" : " " + title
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

    /// The dot said "something is wrong" from the moment the app launched.
    /// The icon says what is actually happening, in colour: a session (green),
    /// a due break (orange), a warning (red), or how much of today's standing
    /// target is done.
    private func menuBarIcon(decision: BreakDecision, warning: MeetingWarning?) -> NSImage? {
        if let session = model.session {
            let name = session.kind == .boxBreathing
                ? "lungs.fill"
                : (session.isPaused ? "pause.circle.fill" : "timer")
            let tint: StatusTint = session.isPaused ? .warm : .calm
            return symbolIcon(name, tint) ?? statusImage(tint)
        }
        if model.pendingConfirmation != nil { return symbolIcon("checkmark.circle.fill", .calm) }
        if decision.isDue { return symbolIcon("bell.fill", .accent) }
        if warning != nil { return symbolIcon("exclamationmark.triangle.fill", .alert) }
        if decision.phase == .dayOff { return statusImage() }
        let targets = model.today?.targets ?? model.settings.targets
        let moved = model.todayMetrics.movedMinutes
        guard targets.standingMinutes > 0, moved > 0 else { return statusImage() }
        return progressIcon(Double(moved) / Double(targets.standingMinutes))
    }

    private func symbolIcon(_ name: String, _ tint: StatusTint) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
            .applying(.init(paletteColors: [tint.color(onDark: menuBarIsDark)]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return nil }
        image.isTemplate = false
        return image
    }

    /// A 16 pt arc. The track is a faint tone of the menu bar's own text
    /// colour; the completed part is solid accent.
    private func progressIcon(_ fraction: Double) -> NSImage {
        let side: CGFloat = 16
        let onDark = menuBarIsDark
        let trackColor = (onDark ? NSColor.white : NSColor.black).withAlphaComponent(0.32)
        let arcColor = StatusTint.accent.color(onDark: onDark)
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            let center = NSPoint(x: side / 2, y: side / 2)
            let radius: CGFloat = 5.6
            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
            track.lineWidth = 1.6
            trackColor.setStroke()
            track.stroke()
            let done = min(1, max(0, fraction))
            if done > 0.01 {
                let arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: radius,
                              startAngle: 90, endAngle: 90 - 360 * done, clockwise: true)
                arc.lineWidth = 2.4
                arc.lineCapStyle = .round
                arcColor.setStroke()
                arc.stroke()
            }
            return true
        }
        image.isTemplate = false
        return image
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
        model.onAppearanceChanged = { [weak self] in
            self?.applyAppearance()
        }
        model.onMeetingLoadChanged = { [weak self] in
            self?.updateStatusItem()
        }
        // The published value arrives before the model holds it, so the
        // panel is laid out on the next turn of the run loop.
        noticeObservation = model.$dayStartQuestion.map { $0 != nil }
            .combineLatest(model.$planReadyNotice.map { $0 != nil })
            .map { $0 || $1 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] visible in
                MainActor.assumeIsolated { self?.updateNoticePanel(visible: visible) }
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
                guard let self, !self.overlayWindows.isEmpty else { return }
                self.hideOverlay()
                self.showOverlay()
            }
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
        case "patterns": model.summaryTab = .patterns; show(.summaries)
        case "meetings": show(.meetings)
        case "plan": show(.plan)
        case "main": show(.main)
        case "activities": model.mainSection = .activities; show(.main)
        case "reflection": model.openReflection()
        case "checkin": model.checkInSource = .manual; show(.checkIn)
        case "popover": togglePopover()
        case "overlay": showOverlay()
        case "session": model.startBreakNow()
        case "daystart":
            model.dayStartQuestion = DayStartQuestion(activeSince: model.now.addingTimeInterval(-13 * 60))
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
            } else if value == "daystart" || value == "planready" {
                view = self.noticePanel?.contentView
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
            window.contentView = NSHostingView(rootView: MainWindowView().environmentObject(model).daylineTheme())
        case .reflection:
            window = makeWindow(title: "End of day", size: NSSize(width: 820, height: 760), route: route)
            // The reflection content has a fixed two-column chart/card row.
            window.minSize = NSSize(width: 780, height: 660)
            window.contentView = NSHostingView(rootView: ReflectionView().environmentObject(model).daylineTheme())
        case .settings:
            window = makeWindow(title: "Dayline Settings", size: NSSize(width: 900, height: 700), route: route)
            // The widest settings controls need more than the generic minimum.
            window.minSize = NSSize(width: 820, height: 640)
            window.contentView = NSHostingView(rootView: SettingsView().environmentObject(model).daylineTheme())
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
        guard model.session != nil || model.pendingConfirmation != nil else { return }
        let title = model.session?.exercise.name ?? "Confirm the end"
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
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.ignoresMouseEvents = false
            window.contentView = NSHostingView(rootView: BreakOverlayView().environmentObject(model).daylineTheme())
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
        for window in overlayWindows {
            window.orderOut(nil)
            window.close()
        }
        overlayWindows.removeAll()
    }
}
