import Foundation

// `dayline://` links, so Shortcuts ("Open URLs"), Raycast, Alfred, Stream Deck
// or a shell `open` can drive the app. Parsing is pure and strict: anything
// not listed here is ignored, and no link can delete or export data.

public enum DaylineCommand: Equatable, Sendable {
    /// Start the break the engine has ready, or a named one.
    case startBreak(kind: BreakKind?, minutes: Int?)
    case snooze
    case skip(SkipReason)
    case startLunch
    case focus(minutes: Int)
    case endFocus
    case startDay
    case endDay
    /// Open the journal, or save `text` as a free entry without opening it.
    case journal(text: String?)
    case checkIn
    case reflect
    case open(Destination)

    public enum Destination: String, CaseIterable, Sendable {
        case overview, plan, coach, activities, journal, summaries, patterns, meetings, settings, calendarSettings
    }

    public static let scheme = "dayline"
    /// A link is typed by a person or built by a shortcut; a journal entry
    /// arriving through one is capped so a stray link cannot bloat the store.
    public static let journalTextLimit = 4_000

    public init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme else { return nil }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        // `dayline://focus/off` has host "focus" and path "/off";
        // `dayline:focus/off` has no host. Read both the same way.
        var parts: [String] = []
        if let host = components?.host, !host.isEmpty { parts.append(host) }
        parts += (components?.path ?? "").split(separator: "/").map(String.init)
        parts = parts.map { $0.lowercased() }
        guard let verb = parts.first else { return nil }
        let argument = parts.count > 1 ? parts[1] : nil
        var query: [String: String] = [:]
        for item in components?.queryItems ?? [] {
            query[item.name.lowercased()] = item.value ?? ""
        }
        func minutes(_ fallback: Int? = nil, max limit: Int) -> Int? {
            guard let raw = query["minutes"] ?? query["min"], let value = Int(raw), value > 0 else {
                return fallback
            }
            return min(value, limit)
        }

        switch verb {
        case "break":
            let name = argument ?? query["kind"]
            var kind: BreakKind?
            if let name {
                // An unknown name is a typo, not "any break".
                guard let match = Self.kind(named: name) else { return nil }
                kind = match
            }
            self = .startBreak(kind: kind, minutes: minutes(max: 240))
        case "snooze":
            self = .snooze
        case "skip":
            let name = (argument ?? query["reason"] ?? "busy").lowercased()
            guard let reason = SkipReason.offered.first(where: { $0.rawValue.lowercased() == name }) else {
                return nil
            }
            self = .skip(reason)
        case "lunch":
            self = .startLunch
        case "focus":
            if argument == "off" || argument == "end" {
                self = .endFocus
            } else {
                self = .focus(minutes: minutes(60, max: 480) ?? 60)
            }
        case "start-day", "startday":
            self = .startDay
        case "end-day", "endday":
            self = .endDay
        case "journal":
            let text = query["text"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self = .journal(text: text.isEmpty ? nil : String(text.prefix(Self.journalTextLimit)))
        case "checkin", "check-in":
            self = .checkIn
        case "reflect", "reflection":
            self = .reflect
        case "open":
            guard let argument, let destination = Self.destination(named: argument) else { return nil }
            self = .open(destination)
        case "lunch-hold":
            // The link stored on a lunch hold event leads to its setting.
            self = .open(.calendarSettings)
        default:
            return nil
        }
    }

    static func kind(named name: String) -> BreakKind? {
        let wanted = name.lowercased().replacingOccurrences(of: "-", with: "")
        let aliases: [String: BreakKind] = [
            "breathe": .boxBreathing, "breathing": .boxBreathing, "stretch": .standUpStretch,
            "stand": .standingBlock, "standing": .standingBlock, "walk": .walkingPad,
            "walking": .walkingPad, "mat": .matMobility, "balance": .balanceBoard,
            "grips": .gripSets, "squat": .squats, "outside": .outdoorWalk,
            "eyes": .eyeRest, "refill": .water,
        ]
        if let alias = aliases[wanted] { return alias }
        // Lunch has its own link, and a custom activity has no single kind.
        return BreakKind.allCases.first {
            $0.rawValue.lowercased() == wanted && $0 != .lunch && $0 != .custom
        }
    }

    static func destination(named name: String) -> Destination? {
        let wanted = name.lowercased().replacingOccurrences(of: "-", with: "")
        return Destination.allCases.first { $0.rawValue.lowercased() == wanted }
    }

    /// The links worth showing in Settings, with what each does.
    public static let examples: [(url: String, does: String)] = [
        ("dayline://break", "Start the break that is ready"),
        ("dayline://break/breathe?minutes=3", "Start a named break: breathe, squats, stretch, stand, walk, mat, balance, grips"),
        ("dayline://snooze", "Snooze the break that is due"),
        ("dayline://skip/busy", "Skip it: busy, notFeelingIt or alreadyMoved"),
        ("dayline://lunch", "Start lunch away from the desk"),
        ("dayline://focus?minutes=60", "Focus: notifications only, no overlay"),
        ("dayline://focus/off", "End focus"),
        ("dayline://journal?text=Shipped%20it", "Save a journal entry without opening the window"),
        ("dayline://journal", "Open the journal"),
        ("dayline://checkin", "Open the mood check-in"),
        ("dayline://reflect", "Open the end-of-day reflection"),
        ("dayline://start-day", "Start the workday"),
        ("dayline://end-day", "End the workday"),
        ("dayline://open/summaries", "Open a screen: overview, plan, coach, activities, journal, summaries, patterns, meetings, settings"),
    ]
}
