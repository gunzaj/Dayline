import AppKit
import DaylineCore

/// One entry from a "Start Activity" submenu.
private final class ActivityMenuChoice: NSObject {
    let exerciseID: String
    let minutes: Int

    init(exerciseID: String, minutes: Int) {
        self.exerciseID = exerciseID
        self.minutes = minutes
    }
}

/// Rebuilds a menu each time it opens. Because it answers
/// `menuHasKeyEquivalent`, AppKit never matches a key against the menu's
/// items: they can draw a key in the shortcut column without binding it.
///
/// The Break menu needs that. Start Break and New Journal Entry show the
/// global hotkeys, which Carbon already owns; a second binding in the menu
/// would fire the action twice for one key press.
@MainActor
private final class DisplayOnlyKeysDelegate: NSObject, NSMenuDelegate {
    private let rebuild: () -> Void

    init(rebuild: @escaping () -> Void) {
        self.rebuild = rebuild
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuild()
    }

    func menuHasKeyEquivalent(_ menu: NSMenu, for event: NSEvent,
                              target: AutoreleasingUnsafeMutablePointer<AnyObject?>,
                              action: UnsafeMutablePointer<Selector?>) -> Bool {
        false
    }
}

/// The main menu bar and the status item's right-click menu.
///
/// Every action in the popover is also here, so the keyboard and VoiceOver
/// reach all of it. Items that do not apply right now are disabled, never
/// hidden: people learn where things live. In-app shortcuts come from
/// `ShortcutTable` in DaylineCore, where a check proves none clashes.
@MainActor
final class MenuController: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let show: (WindowRoute) -> Void
    private let showAbout: () -> Void

    private let dayMenu = NSMenu(title: "Day")
    private let breakMenu = NSMenu(title: "Break")
    private let viewMenu = NSMenu(title: "View")
    private var breakDelegate: DisplayOnlyKeysDelegate?

    /// The sidebar sections in menu order, with the command that carries
    /// each one's shortcut.
    private static let sections: [(section: MainSection, command: MenuCommand)] = [
        (.overview, .showOverview), (.plan, .showPlan), (.coach, .showCoach), (.activities, .showActivities),
        (.journal, .showJournal), (.summaries, .showSummaries), (.meetings, .showMeetings),
    ]

    init(model: AppModel, show: @escaping (WindowRoute) -> Void, showAbout: @escaping () -> Void) {
        self.model = model
        self.show = show
        self.showAbout = showAbout
    }

    // MARK: - Main menu

    func install() {
        let main = NSMenu()
        main.addItem(wrap(appMenu()))
        main.addItem(wrap(editMenu()))

        for menu in [dayMenu, viewMenu] {
            menu.autoenablesItems = false
            menu.delegate = self
        }
        breakMenu.autoenablesItems = false
        let delegate = DisplayOnlyKeysDelegate { [weak self] in self?.rebuildBreakMenu() }
        breakDelegate = delegate
        breakMenu.delegate = delegate

        rebuildDayMenu()
        rebuildBreakMenu()
        rebuildViewMenu()
        main.addItem(wrap(dayMenu))
        main.addItem(wrap(breakMenu))
        main.addItem(wrap(viewMenu))

        let window = windowMenu()
        main.addItem(wrap(window))
        let help = helpMenu()
        main.addItem(wrap(help))
        NSApp.mainMenu = main
        NSApp.windowsMenu = window
        // Naming the Help menu is what makes macOS add its search field,
        // which finds every menu command by name.
        NSApp.helpMenu = help
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === dayMenu { rebuildDayMenu() }
        if menu === viewMenu { rebuildViewMenu() }
    }

    private func wrap(_ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private func helpMenu() -> NSMenu {
        let menu = NSMenu(title: "Help")
        menu.addItem(item("Dayline Help", #selector(menuHelp), command: .help))
        return menu
    }

    private func appMenu() -> NSMenu {
        let menu = NSMenu(title: "Dayline")
        menu.addItem(item("About Dayline", #selector(menuAbout)))
        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(menuSettings), command: .settings))
        // The Break menu draws Check In's shortcut but cannot bind it (see
        // `DisplayOnlyKeysDelegate`), so the key itself lives on this hidden
        // twin.
        let checkIn = item("Check In…", #selector(menuCheckIn), command: .checkIn)
        checkIn.isHidden = true
        checkIn.allowsKeyEquivalentWhenHidden = true
        menu.addItem(checkIn)
        menu.addItem(.separator())
        menu.addItem(system("Hide Dayline", #selector(NSApplication.hide(_:)), command: .hide))
        menu.addItem(system("Hide Others", #selector(NSApplication.hideOtherApplications(_:)),
                            command: .hideOthers))
        menu.addItem(system("Show All", #selector(NSApplication.unhideAllApplications(_:))))
        menu.addItem(.separator())
        menu.addItem(system("Quit Dayline", #selector(NSApplication.terminate(_:)), command: .quit))
        return menu
    }

    private func editMenu() -> NSMenu {
        let menu = NSMenu(title: "Edit")
        menu.addItem(system("Undo", Selector(("undo:")), command: .undo))
        menu.addItem(system("Redo", Selector(("redo:")), command: .redo))
        menu.addItem(.separator())
        menu.addItem(system("Cut", #selector(NSText.cut(_:)), command: .cut))
        menu.addItem(system("Copy", #selector(NSText.copy(_:)), command: .copy))
        menu.addItem(system("Paste", #selector(NSText.paste(_:)), command: .paste))
        menu.addItem(system("Select All", #selector(NSText.selectAll(_:)), command: .selectAll))
        return menu
    }

    private func windowMenu() -> NSMenu {
        let menu = NSMenu(title: "Window")
        menu.addItem(system("Minimize", #selector(NSWindow.performMiniaturize(_:)), command: .minimize))
        menu.addItem(system("Zoom", #selector(NSWindow.performZoom(_:))))
        menu.addItem(system("Close", #selector(NSWindow.performClose(_:)), command: .closeWindow))
        menu.addItem(.separator())
        menu.addItem(item("Dayline", #selector(menuOpen), command: .showMainWindow))
        menu.addItem(.separator())
        menu.addItem(system("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))))
        return menu
    }

    // MARK: - Day

    private var dayIsRunning: Bool { model.today?.start != nil && model.today?.end == nil }

    private func rebuildDayMenu() {
        dayMenu.removeAllItems()
        let day = model.today
        dayMenu.addItem(item("Start Day", #selector(menuStartDay),
                             enabled: day?.start == nil || day?.end != nil))
        dayMenu.addItem(item("End Day…", #selector(menuEndDay), enabled: dayIsRunning))
        dayMenu.addItem(item(day?.isOff == true ? "Back On Today" : "Take Today Off",
                             #selector(menuOff), enabled: model.session == nil))
        dayMenu.addItem(.separator())
        let focus = NSMenuItem(title: "Focus", action: nil, keyEquivalent: "")
        focus.submenu = focusMenu()
        focus.isEnabled = dayIsRunning
        dayMenu.addItem(focus)
        dayMenu.addItem(.separator())
        dayMenu.addItem(item("Reflect on Today…", #selector(menuReflect), enabled: day?.start != nil))
    }

    /// The same lengths as the popover's Focus menu, with the current one
    /// checked.
    private func focusMenu() -> NSMenu {
        let menu = NSMenu(title: "Focus")
        menu.autoenablesItems = false
        let current = model.focusSelection
        for option in model.focusOptions {
            let entry = item(option.title, #selector(menuFocus(_:)), enabled: dayIsRunning)
            entry.tag = option.minutes
            entry.state = option.minutes == current ? .on : .off
            menu.addItem(entry)
        }
        return menu
    }

    // MARK: - Break

    private func rebuildBreakMenu() {
        breakMenu.removeAllItems()
        let decision = model.decision
        let idle = model.session == nil && model.pendingConfirmation == nil

        if let session = model.session {
            // Mirrors the status item: whatever is running can be paused or
            // ended from here.
            breakMenu.addItem(item("End \(session.exercise.displayTitle) Now", #selector(menuEndSession)))
            breakMenu.addItem(item(session.isPaused ? "Resume" : "Pause",
                                   session.isPaused ? #selector(menuResumeSession) : #selector(menuPauseSession)))
            breakMenu.addItem(item("Stop Without Credit", #selector(menuAbandonSession)))
            breakMenu.addItem(item("Meeting Ended", #selector(menuMeetingEnded),
                                   enabled: model.sessionBelongsToCurrentMeeting))
            breakMenu.addItem(item("Open Session", #selector(menuOpenSession)))
        } else if let pending = model.pendingConfirmation {
            breakMenu.addItem(item("Count \(pending.title)", #selector(menuCountPending)))
            breakMenu.addItem(item("Don't Count", #selector(menuDiscardPending)))
            breakMenu.addItem(item("Decide Later", #selector(menuDeferPending)))
        } else {
            // A due break lists its three cards. The first is the best fit,
            // and what the shortcut starts.
            let cards = decision.isDue ? model.menuCards : []
            if cards.isEmpty {
                let start = item("Start Break", #selector(menuBreak), enabled: dayIsRunning)
                showHotkey(model.settings.breakHotkey, live: model.breakHotKeys.isRegistered, on: start)
                breakMenu.addItem(start)
            }
            for (index, card) in cards.enumerated() {
                let entry = item("Start \(card.activity.name) · \(card.activity.dose)",
                                 #selector(menuStartCard(_:)), enabled: dayIsRunning)
                entry.representedObject = card.id
                if index == 0, model.menuPage == 0 {
                    showHotkey(model.settings.breakHotkey, live: model.breakHotKeys.isRegistered, on: entry)
                }
                breakMenu.addItem(entry)
            }
            if !cards.isEmpty {
                breakMenu.addItem(item("Show Three More", #selector(menuPickSomethingElse),
                                       enabled: model.canShowMoreCards))
                breakMenu.addItem(item("Not Now", #selector(menuNotNow)))
            }
            // Before the break is due, the heads-up's Snooze lives here too.
            breakMenu.addItem(item("Snooze \(model.settings.snoozeMinutes) Minutes", #selector(menuSnooze),
                                   enabled: (decision.isDue || model.headsUp != nil) && decision.snoozesLeft > 0))
            // Lunch keeps its own skip, with "Ate at desk".
            if cards.isEmpty {
                let skip = NSMenuItem(title: "Skip", action: nil, keyEquivalent: "")
                skip.submenu = skipMenu()
                skip.isEnabled = decision.isDue
                breakMenu.addItem(skip)
            }
            breakMenu.addItem(item("Meeting Ended", #selector(menuMeetingEnded),
                                   enabled: model.endableMeeting != nil))
        }

        breakMenu.addItem(.separator())
        let activity = NSMenuItem(title: "Start Activity", action: nil, keyEquivalent: "")
        activity.submenu = startActivityMenu()
        activity.isEnabled = idle && dayIsRunning
        breakMenu.addItem(activity)

        breakMenu.addItem(.separator())
        // Drawn here, bound on the hidden twin in the app menu.
        breakMenu.addItem(item("Check In…", #selector(menuCheckIn), command: .checkIn))
        let journal = item("New Journal Entry…", #selector(menuJournal))
        showHotkey(model.settings.hotkey, live: model.hotKeys.isRegistered, on: journal)
        breakMenu.addItem(journal)
    }

    /// Draws a global hotkey in the item's shortcut column. The Break menu's
    /// delegate keeps the menu from binding it, so the key still fires once.
    /// A hotkey another app holds is not shown: it would not work.
    private func showHotkey(_ setting: HotkeySetting, live: Bool, on item: NSMenuItem) {
        guard live, let key = HotKeyManager.menuKey(for: setting) else { return }
        item.keyEquivalent = key.key
        item.keyEquivalentModifierMask = key.modifiers
    }

    /// One item per skip reason. Lunch adds "Ate at desk", as the popover does.
    private func skipMenu() -> NSMenu {
        let menu = NSMenu(title: "Skip")
        menu.autoenablesItems = false
        let reasons = model.decision.kind == .lunch ? SkipReason.offered + [.ateAtDesk] : SkipReason.offered
        for reason in reasons {
            let entry = item(reason.label, #selector(menuSkip(_:)), enabled: model.decision.isDue)
            entry.representedObject = reason.rawValue
            menu.addItem(entry)
        }
        return menu
    }

    /// Every activity, with the picker's lengths under each one. Blocks come
    /// first so a meeting-length standing block is two clicks away. The
    /// status item and the Break menu share it.
    private func startActivityMenu() -> NSMenu {
        let menu = NSMenu(title: "Start Activity")
        var didSeparateBreaks = false
        for exercise in model.activityChoices {
            if !exercise.isBlock, !didSeparateBreaks {
                menu.addItem(.separator())
                didSeparateBreaks = true
            }
            let parent = NSMenuItem(title: exercise.name, action: nil, keyEquivalent: "")
            let lengths = NSMenu(title: exercise.name)
            for minutes in exercise.durationPresets {
                let entry = item("\(minutes) min", #selector(menuStartActivity(_:)))
                entry.representedObject = ActivityMenuChoice(exerciseID: exercise.id, minutes: minutes)
                lengths.addItem(entry)
            }
            lengths.addItem(.separator())
            let custom = item("Custom Minutes…", #selector(menuCustomActivity(_:)))
            custom.representedObject = exercise.id
            lengths.addItem(custom)
            parent.submenu = lengths
            menu.addItem(parent)
        }
        return menu
    }

    // MARK: - View

    private func rebuildViewMenu() {
        viewMenu.removeAllItems()
        viewMenu.addItem(item(model.sidebarVisible ? "Hide Sidebar" : "Show Sidebar",
                              #selector(menuToggleSidebar), command: .toggleSidebar))
        viewMenu.addItem(.separator())
        for entry in Self.sections {
            let row = item(entry.section.rawValue, #selector(menuSection(_:)), command: entry.command)
            row.representedObject = entry.section.rawValue
            row.state = model.mainSection == entry.section ? .on : .off
            viewMenu.addItem(row)
        }
    }

    // MARK: - Status item

    /// The right-click menu of the menu bar icon: the same actions, grouped
    /// for the mouse.
    func statusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(item("Open Dayline", #selector(menuOpen)))
        menu.addItem(.separator())
        if let session = model.session {
            if model.sessionBelongsToCurrentMeeting {
                menu.addItem(item("Meeting Ended, End \(session.exercise.displayTitle)",
                                  #selector(menuMeetingEnded)))
            }
            menu.addItem(item("End \(session.exercise.displayTitle) Now", #selector(menuEndSession)))
            menu.addItem(item(session.isPaused ? "Resume" : "Pause",
                              session.isPaused ? #selector(menuResumeSession) : #selector(menuPauseSession)))
            menu.addItem(item("Stop Without Credit", #selector(menuAbandonSession)))
            menu.addItem(.separator())
        } else if model.endableMeeting != nil {
            menu.addItem(item("Meeting Ended", #selector(menuMeetingEnded)))
            menu.addItem(.separator())
        }
        if model.session == nil, dayIsRunning {
            menu.addItem(item("Start Break", #selector(menuBreak)))
            let activity = NSMenuItem(title: "Start Activity", action: nil, keyEquivalent: "")
            activity.submenu = startActivityMenu()
            menu.addItem(activity)
        }
        if model.today?.start == nil {
            menu.addItem(item("Start Day", #selector(menuStartDay)))
        } else if model.today?.end == nil {
            menu.addItem(item("End Day…", #selector(menuEndDay)))
        }
        let quick = NSMenuItem(title: "Quick Break", action: nil, keyEquivalent: "")
        let quickMenu = NSMenu(title: "Quick Break")
        for (title, kind) in [("Box Breathing", BreakKind.boxBreathing),
                              ("Walk on the Pad", .walkingPad),
                              ("Stand Up and Stretch", .standUpStretch),
                              ("Squats", .squats),
                              ("Eye Rest", .eyeRest),
                              ("Walk Outside", .outdoorWalk),
                              ("Lunch Away", .lunch)] {
            let entry = item(title, #selector(menuQuickBreak(_:)))
            entry.representedObject = kind.rawValue
            quickMenu.addItem(entry)
        }
        quick.submenu = quickMenu
        menu.addItem(quick)
        menu.addItem(item(model.today?.isOff == true ? "Back On Today" : "Take Today Off", #selector(menuOff)))
        menu.addItem(.separator())
        menu.addItem(system("Quit Dayline", #selector(NSApplication.terminate(_:))))
        return menu
    }

    // MARK: - Item builders

    /// An item this controller handles.
    private func item(_ title: String, _ action: Selector, command: MenuCommand? = nil,
                      enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = enabled
        apply(command, to: item)
        return item
    }

    /// An item the responder chain handles (Hide, Copy, Minimize).
    private func system(_ title: String, _ action: Selector, command: MenuCommand? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        apply(command, to: item)
        return item
    }

    private func apply(_ command: MenuCommand?, to item: NSMenuItem) {
        guard let command, let shortcut = ShortcutTable.shortcut(for: command) else { return }
        item.keyEquivalent = shortcut.key
        var flags: NSEvent.ModifierFlags = []
        if shortcut.modifiers.contains(.command) { flags.insert(.command) }
        if shortcut.modifiers.contains(.shift) { flags.insert(.shift) }
        if shortcut.modifiers.contains(.option) { flags.insert(.option) }
        if shortcut.modifiers.contains(.control) { flags.insert(.control) }
        item.keyEquivalentModifierMask = flags
    }

    // MARK: - Actions

    @objc private func menuAbout() { showAbout() }
    /// The README is the manual for now.
    @objc private func menuHelp() {
        guard let url = URL(string: MenuController.helpURL) else { return }
        NSWorkspace.shared.open(url)
    }
    static let helpURL = "https://github.com/gunzaj/Dayline#readme"
    @objc private func menuSettings() { model.openSettings(tab: model.settingsTab) }
    @objc private func menuOpen() { show(.main) }

    @objc private func menuStartDay() { model.startDay() }
    @objc private func menuEndDay() { model.endDay() }
    @objc private func menuOff() { model.toggleOffToday() }
    @objc private func menuReflect() { model.openReflection() }
    @objc private func menuFocus(_ sender: NSMenuItem) {
        if sender.tag == 0 {
            model.clearFocus()
        } else {
            model.setFocus(minutes: sender.tag)
        }
    }

    @objc private func menuBreak() { model.startBreakNow() }
    @objc private func menuSnooze() { model.snoozeUpcomingBreak() }
    @objc private func menuSkip(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let reason = SkipReason(rawValue: raw) else { return }
        model.skipBreak(reason: reason)
    }
    @objc private func menuPickSomethingElse() { model.showThreeMore() }
    @objc private func menuNotNow() { model.notNow() }
    @objc private func menuStartCard(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let card = model.decision.menu?.option(id) else { return }
        model.startFromMenu(card)
    }
    @objc private func menuCheckIn() { model.openCheckIn() }
    @objc private func menuJournal() { model.openJournal() }

    @objc private func menuEndSession() { model.endSession() }
    @objc private func menuPauseSession() { model.pauseSession() }
    @objc private func menuResumeSession() { model.resumeSession() }
    @objc private func menuAbandonSession() { model.abandonSession() }
    @objc private func menuMeetingEnded() { model.endMeetingNow() }
    @objc private func menuOpenSession() { show(.session) }
    @objc private func menuCountPending() { model.confirmPending(done: true) }
    @objc private func menuDiscardPending() { model.confirmPending(done: false) }
    @objc private func menuDeferPending() { model.deferConfirmation() }

    @objc private func menuQuickBreak(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let kind = BreakKind(rawValue: raw) else { return }
        model.startBreak(kind: kind)
    }

    @objc private func menuStartActivity(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? ActivityMenuChoice else { return }
        model.startActivity(id: choice.exerciseID, minutes: choice.minutes)
    }

    @objc private func menuCustomActivity(_ sender: NSMenuItem) {
        guard let exerciseID = sender.representedObject as? String else { return }
        model.openActivityPicker(exerciseID: exerciseID)
    }

    @objc private func menuToggleSidebar() {
        model.sidebarVisible.toggle()
        show(.main)
    }

    /// A section shortcut opens the main window if it is closed.
    @objc private func menuSection(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let section = MainSection(rawValue: raw) else { return }
        model.mainSection = section
        show(.main)
    }
}
