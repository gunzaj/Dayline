import Foundation

// The desk display: a small round touch screen that mirrors the status card
// and sends a handful of commands back over Bluetooth LE. Everything here is
// pure, so `DaylineChecks` covers the wire format without a radio. The
// firmware in `firmware/` reads and writes exactly this.

/// What the display shows. One compact JSON line, sent on every change and
/// on a slow heartbeat.
public struct DeviceStatus: Equatable, Sendable {
    /// The screen to show. The order of `pick` is the status card's.
    public enum Mode: String, CaseIterable, Sendable {
        case off, confirm, session, notStarted, ended, due, focus, waiting, snoozed, idle

        /// Mirrors `StatusCardView`: the first that applies wins.
        public static func pick(isOff: Bool, hasPendingConfirmation: Bool, hasSession: Bool,
                                dayNotStarted: Bool, dayEnded: Bool, isDue: Bool,
                                focusActive: Bool, pausedByMedia: Bool, snoozed: Bool) -> Mode {
            if isOff { return .off }
            if hasPendingConfirmation { return .confirm }
            if hasSession { return .session }
            if dayNotStarted { return .notStarted }
            if dayEnded { return .ended }
            if isDue { return .due }
            if focusActive { return .focus }
            if pausedByMedia { return .waiting }
            if snoozed { return .snoozed }
            return .idle
        }
    }

    public struct NextBreak: Equatable, Sendable {
        public var at: Date
        public var name: String
        public var isBreathing: Bool

        public init(at: Date, name: String, isBreathing: Bool) {
            self.at = at
            self.name = name
            self.isBreathing = isBreathing
        }
    }

    /// The meeting running now, or the next one today.
    public struct Meeting: Equatable, Sendable {
        public var start: Date
        public var end: Date
        public var title: String

        public init(start: Date, end: Date, title: String) {
            self.start = start
            self.end = end
            self.title = title
        }
    }

    public struct Session: Equatable, Sendable {
        public var name: String
        /// The planned length in seconds, extensions included.
        public var totalSeconds: Int
        /// The wall-clock end while running; nil while paused.
        public var endsAt: Date?
        /// The time left, frozen, while paused; nil while running.
        public var pausedRemaining: Int?
        /// Inhale, hold, exhale, hold in seconds, for a breathing session.
        public var breath: [Int]?

        public init(name: String, totalSeconds: Int, endsAt: Date?, pausedRemaining: Int?,
                    breath: [Int]? = nil) {
            self.name = name
            self.totalSeconds = max(1, totalSeconds)
            self.endsAt = endsAt
            self.pausedRemaining = pausedRemaining
            self.breath = breath
        }

        public var isPaused: Bool { pausedRemaining != nil }

        public func remaining(at now: Date) -> Int {
            if let pausedRemaining { return max(0, pausedRemaining) }
            guard let endsAt else { return 0 }
            return max(0, Int(endsAt.timeIntervalSince(now).rounded()))
        }
    }

    public var mode: Mode
    /// The card's title and its one line of why, already display-safe.
    public var title: String
    public var detail: String
    public var overdue: Bool
    public var snoozesLeft: Int
    public var breaksDone: Int
    public var breaksGoal: Int
    public var nextBreak: NextBreak?
    public var meeting: Meeting?
    public var session: Session?
    public var focusUntil: Date?

    public init(mode: Mode, title: String, detail: String = "", overdue: Bool = false,
                snoozesLeft: Int = 0, breaksDone: Int = 0, breaksGoal: Int = 0,
                nextBreak: NextBreak? = nil, meeting: Meeting? = nil, session: Session? = nil,
                focusUntil: Date? = nil) {
        self.mode = mode
        self.title = title
        self.detail = detail
        self.overdue = overdue
        self.snoozesLeft = snoozesLeft
        self.breaksDone = breaksDone
        self.breaksGoal = breaksGoal
        self.nextBreak = nextBreak
        self.meeting = meeting
        self.session = session
        self.focusUntil = focusUntil
    }

    public static let protocolVersion = 1
    public static let titleLimit = 40
    public static let detailLimit = 64

    /// The display's font is plain ASCII. Accents fold to their base letter
    /// ("Týdenní" reads "Tydenni"), anything else unprintable is dropped, and
    /// the result is cut to `limit` so a long title cannot overflow a packet.
    public static func displayText(_ text: String, limit: Int) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        var out = ""
        var lastWasSpace = true
        for scalar in folded.unicodeScalars {
            var ch: Character
            switch scalar.value {
            case 0x2018, 0x2019: ch = "'"
            case 0x201C, 0x201D: ch = "\""
            case 0x2013, 0x2014: ch = "-"
            case 0x2026: ch = "."
            case 0x00B7, 0x2022: ch = "-"
            case 0x09, 0x0A, 0x0D, 0xA0: ch = " "
            case 0x20...0x7E: ch = Character(scalar)
            default: continue
            }
            if ch == " " {
                if lastWasSpace { continue }
                lastWasSpace = true
            } else {
                lastWasSpace = false
            }
            out.append(ch)
        }
        while out.hasSuffix(" ") { out.removeLast() }
        guard out.count > limit, limit > 1 else { return out }
        var cut = String(out.prefix(limit - 2))
        while cut.hasSuffix(" ") { cut.removeLast() }
        return cut + ".."
    }

    /// The line for the display, newline included. Times are whole Unix
    /// seconds; `tz` lets the display show local time without a time zone
    /// database. Keys are short because a packet carries about 180 bytes.
    public func encoded(now: Date, utcOffsetSeconds: Int) -> Data {
        func seconds(_ date: Date) -> Int { Int(date.timeIntervalSince1970.rounded()) }
        var root: [String: Any] = [
            "v": Self.protocolVersion,
            "t": seconds(now),
            "tz": utcOffsetSeconds,
            "m": mode.rawValue,
            "ti": Self.displayText(title, limit: Self.titleLimit),
            "de": Self.displayText(detail, limit: Self.detailLimit),
            "od": overdue ? 1 : 0,
            "sn": max(0, snoozesLeft),
            "bd": max(0, breaksDone),
            "bg": max(0, breaksGoal),
        ]
        if let nextBreak {
            root["bk"] = [
                "at": seconds(nextBreak.at),
                "n": Self.displayText(nextBreak.name, limit: Self.titleLimit),
                "br": nextBreak.isBreathing ? 1 : 0,
            ] as [String: Any]
        }
        if let meeting {
            root["mt"] = [
                "s": seconds(meeting.start),
                "e": seconds(meeting.end),
                "n": Self.displayText(meeting.title, limit: Self.titleLimit),
            ] as [String: Any]
        }
        if let session {
            let remaining = session.remaining(at: now)
            var body: [String: Any] = [
                "n": Self.displayText(session.name, limit: Self.titleLimit),
                "len": session.totalSeconds,
                "rem": remaining,
                "el": max(0, session.totalSeconds - remaining),
                "p": session.isPaused ? 1 : 0,
            ]
            if let breath = session.breath, breath.count == 4 {
                body["br"] = breath.map { max(1, $0) }
            }
            root["se"] = body
        }
        if let focusUntil { root["fo"] = seconds(focusUntil) }
        var data = (try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])) ?? Data("{}".utf8)
        data.append(0x0A)
        return data
    }
}

/// What a tap on the display asks for. Strict, like `DaylineCommand`: an
/// unknown line is ignored, and nothing here can delete or export data.
public enum DeviceCommand: Equatable, Sendable {
    /// The display just connected, or wants a fresh status.
    case hello
    case startBreak
    case snooze
    case skip
    case pause
    case resume
    /// End the running session and count the time so far.
    case done
    case extend
    /// Answer the "did you do it?" question after the timer ran out.
    case confirm
    case discard
    /// Start box breathing now, whatever is planned.
    case breathe
    case focus(minutes: Int)
    case endFocus
    case startDay

    public static let focusLimit = 480

    public init?(line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.count <= 128,
              let object = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8)),
              let body = object as? [String: Any],
              let name = body["c"] as? String else { return nil }
        switch name {
        case "hello": self = .hello
        case "start": self = .startBreak
        case "snooze": self = .snooze
        case "skip": self = .skip
        case "pause": self = .pause
        case "resume": self = .resume
        case "done": self = .done
        case "extend": self = .extend
        case "confirm": self = .confirm
        case "discard": self = .discard
        case "breathe": self = .breathe
        case "focus":
            let minutes = (body["min"] as? Int) ?? 60
            guard minutes > 0 else { return nil }
            self = .focus(minutes: min(minutes, Self.focusLimit))
        case "focusOff": self = .endFocus
        case "startDay": self = .startDay
        default: return nil
        }
    }
}

/// Bluetooth identifiers and framing shared with the firmware.
public enum DeviceLink {
    /// The display advertises this service; the Mac looks for nothing else.
    public static let serviceUUID = "D4711E00-5A1E-4D0E-9E2B-DA71E0000001"
    /// Mac to display: status lines.
    public static let statusUUID = "D4711E00-5A1E-4D0E-9E2B-DA71E0000002"
    /// Display to Mac: command lines, as notifications.
    public static let commandUUID = "D4711E00-5A1E-4D0E-9E2B-DA71E0000003"
    /// A fresh status at least this often, so the display's clock and
    /// countdowns never drift far and it can tell a quiet Mac from a gone one.
    public static let heartbeatSeconds: TimeInterval = 20
    /// The longest line either side accepts.
    public static let lineLimit = 1_024

    /// Cuts a line into writes no longer than the link allows.
    public static func chunks(_ data: Data, size: Int) -> [Data] {
        let step = max(1, size)
        var out: [Data] = []
        var index = data.startIndex
        while index < data.endIndex {
            let end = data.index(index, offsetBy: step, limitedBy: data.endIndex) ?? data.endIndex
            out.append(data.subdata(in: index..<end))
            index = end
        }
        return out
    }
}

/// Reassembles newline-ended lines from whatever sizes the radio delivers.
public struct DeviceLineBuffer: Sendable {
    private var pending = Data()
    /// Set after an over-long line: bytes are dropped until the next newline.
    private var discarding = false

    public init() {}

    public mutating func reset() {
        pending.removeAll(keepingCapacity: true)
        discarding = false
    }

    /// Adds bytes and returns every line they completed, without the newline.
    public mutating func append(_ data: Data) -> [String] {
        var lines: [String] = []
        for byte in data {
            if byte == 0x0A {
                if !discarding, !pending.isEmpty, let line = String(data: pending, encoding: .utf8) {
                    lines.append(line)
                }
                pending.removeAll(keepingCapacity: true)
                discarding = false
            } else if !discarding {
                pending.append(byte)
                if pending.count > DeviceLink.lineLimit {
                    pending.removeAll(keepingCapacity: true)
                    discarding = true
                }
            }
        }
        return lines
    }
}
