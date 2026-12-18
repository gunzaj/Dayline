import Foundation

// The in-app keyboard shortcuts, in one table. The main menu is built from
// it, and `DaylineChecks` proves no two commands share a key and none takes
// over a shortcut every Mac app is expected to leave alone.
//
// Global hotkeys (start a break, new journal entry) are not in the table:
// Carbon owns those keys, and a menu item only shows them as a reminder. If a
// menu item also bound the key, one press would fire twice.

/// Modifier keys, independent of AppKit so the table can be checked.
public struct ShortcutModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let command = ShortcutModifiers(rawValue: 1 << 0)
    public static let shift = ShortcutModifiers(rawValue: 1 << 1)
    public static let option = ShortcutModifiers(rawValue: 1 << 2)
    public static let control = ShortcutModifiers(rawValue: 1 << 3)
}

public struct KeyShortcut: Hashable, Sendable {
    /// The key as AppKit's `keyEquivalent` wants it: one lowercase character.
    public var key: String
    public var modifiers: ShortcutModifiers

    public init(_ key: String, _ modifiers: ShortcutModifiers = .command) {
        self.key = key.lowercased()
        self.modifiers = modifiers
    }

    /// "⌃⌥⇧⌘K", in the order macOS draws modifiers.
    public var display: String {
        var out = ""
        if modifiers.contains(.control) { out += "⌃" }
        if modifiers.contains(.option) { out += "⌥" }
        if modifiers.contains(.shift) { out += "⇧" }
        if modifiers.contains(.command) { out += "⌘" }
        return out + key.uppercased()
    }
}

/// Every main-menu command that has a key of its own.
public enum MenuCommand: String, CaseIterable, Sendable {
    // Dayline
    case settings, hide, hideOthers, quit
    // Edit
    case undo, redo, cut, copy, paste, selectAll
    // Break
    case checkIn
    // View
    case toggleSidebar
    case showOverview, showPlan, showCoach, showActivities, showJournal, showSummaries, showMeetings
    // Window
    case minimize, closeWindow, showMainWindow
    // Help
    case help

    /// The standard macOS meaning this command carries, if it is one of the
    /// shortcuts in `ShortcutTable.reserved`. None of Dayline's commands is
    /// today; a future Print or Find command would name its meaning here.
    public var standardMeaning: String? { nil }
}

public enum ShortcutTable {
    /// Command and key, in menu order.
    public static let entries: [(command: MenuCommand, shortcut: KeyShortcut)] = [
        (.settings, KeyShortcut(",")),
        (.hide, KeyShortcut("h")),
        (.hideOthers, KeyShortcut("h", [.command, .option])),
        (.quit, KeyShortcut("q")),

        (.undo, KeyShortcut("z")),
        (.redo, KeyShortcut("z", [.command, .shift])),
        (.cut, KeyShortcut("x")),
        (.copy, KeyShortcut("c")),
        (.paste, KeyShortcut("v")),
        (.selectAll, KeyShortcut("a")),

        (.checkIn, KeyShortcut("k", [.command, .shift])),

        (.toggleSidebar, KeyShortcut("s", [.command, .control])),
        (.showOverview, KeyShortcut("1")),
        (.showPlan, KeyShortcut("2")),
        (.showCoach, KeyShortcut("3")),
        (.showActivities, KeyShortcut("4")),
        (.showJournal, KeyShortcut("5")),
        (.showSummaries, KeyShortcut("6")),
        (.showMeetings, KeyShortcut("7")),

        (.minimize, KeyShortcut("m")),
        (.closeWindow, KeyShortcut("w")),
        (.showMainWindow, KeyShortcut("0")),

        (.help, KeyShortcut("?")),
    ]

    public static func shortcut(for command: MenuCommand) -> KeyShortcut? {
        entries.first { $0.command == command }?.shortcut
    }

    /// Shortcuts with a meaning across macOS. Dayline used four of them for
    /// its own windows, which broke Print and the Find commands in every text
    /// field. A command may only use one for that meaning.
    public static let reserved: [(shortcut: KeyShortcut, meaning: String)] = [
        (KeyShortcut("p"), "Print"),
        (KeyShortcut("e"), "Use Selection for Find"),
        (KeyShortcut("j"), "Jump to Selection"),
        (KeyShortcut("y"), "Quick Look / Show History"),
        (KeyShortcut("f"), "Find"),
        (KeyShortcut("g"), "Find Next"),
        (KeyShortcut("n"), "New"),
    ]

    /// Pairs of commands that share a key. Empty when the table is sound.
    public static func duplicates(in table: [(command: MenuCommand, shortcut: KeyShortcut)] = entries)
        -> [String] {
        var seen: [KeyShortcut: MenuCommand] = [:]
        var problems: [String] = []
        for entry in table {
            if let other = seen[entry.shortcut] {
                problems.append("\(entry.shortcut.display) is used by \(other.rawValue) and \(entry.command.rawValue)")
            } else {
                seen[entry.shortcut] = entry.command
            }
        }
        return problems
    }

    /// Commands that take a reserved shortcut for something other than its
    /// standard meaning. Empty when the table is sound.
    public static func reservedClashes(in table: [(command: MenuCommand, shortcut: KeyShortcut)] = entries)
        -> [String] {
        table.compactMap { entry in
            guard let rule = reserved.first(where: { $0.shortcut == entry.shortcut }),
                  entry.command.standardMeaning != rule.meaning else { return nil }
            return "\(entry.shortcut.display) belongs to \(rule.meaning), not \(entry.command.rawValue)"
        }
    }

    /// The in-app command a global hotkey would collide with, if any. The key
    /// is compared by its display string, which is how a hotkey is stored.
    public static func command(collidingWith hotkey: HotkeySetting) -> MenuCommand? {
        entries.first { $0.shortcut.display == hotkey.display }?.command
    }
}

// MARK: - Focus lengths

/// The choices in the Focus menus. The popover footer and Day › Focus read
/// the same list, so they cannot drift apart.
public enum FocusOptions {
    public struct Option: Equatable, Sendable, Identifiable {
        /// 0 is "Off".
        public var minutes: Int
        public var title: String
        public var id: Int { minutes }
    }

    public static func options(lengths: [Int]) -> [Option] {
        let configured = lengths.filter { $0 > 0 }.sorted()
        let used = configured.isEmpty ? [60, 120] : configured
        return [Option(minutes: 0, title: "Off")] + used.map { minutes in
            Option(minutes: minutes,
                   title: minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes) min")
        }
    }

    /// Which option is current. `storedMinutes` is the length the block was
    /// started with; a block from before that was stored falls back to the
    /// option nearest the time left, so the menu never shows "Off" mid-focus.
    public static func selection(active: Bool, storedMinutes: Int?, remainingMinutes: Int?,
                                 options: [Option]) -> Int {
        guard active else { return 0 }
        if let storedMinutes, options.contains(where: { $0.minutes == storedMinutes }) {
            return storedMinutes
        }
        guard let remainingMinutes else { return 0 }
        return options.dropFirst()
            .min { abs($0.minutes - remainingMinutes) < abs($1.minutes - remainingMinutes) }?
            .minutes ?? 0
    }
}
