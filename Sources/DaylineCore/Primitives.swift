import Foundation

// MARK: - Time primitives

/// Minutes since midnight, independent of any date.
public struct TimeOfDay: Codable, Hashable, Comparable, Sendable {
    public var minutes: Int

    public init(_ minutes: Int) {
        self.minutes = max(0, min(24 * 60 - 1, minutes))
    }

    public init(hour: Int, minute: Int = 0) {
        self.init(hour * 60 + minute)
    }

    private enum CodingKeys: String, CodingKey { case minutes }

    /// A hand-edited or future file can carry out-of-range minutes. The
    /// memberwise initialiser clamps, so decoding must go through it too;
    /// otherwise `hour` returns 83 and `date(on:)` silently yields midnight.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(try c.decode(Int.self, forKey: .minutes))
    }

    /// Parses "09:00" or "09:00:00".
    public init?(_ string: String) {
        let parts = string.split(separator: ":")
        guard parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1]),
              (0...23).contains(h), (0...59).contains(m) else { return nil }
        self.init(hour: h, minute: m)
    }

    /// Parses a time the way it is typed into a compact field: "09:30",
    /// "0930" or "930". Without a colon, up to four digits are read as a
    /// time; one or two digits are read as the hour.
    public init?(typed string: String) {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        if trimmed.contains(":") {
            guard let parsed = TimeOfDay(trimmed) else { return nil }
            self = parsed
            return
        }
        let digits = trimmed.filter { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty, digits.count == trimmed.count,
              digits.count <= 4 else { return nil }
        let hour: Int
        let minute: Int
        switch digits.count {
        case 1, 2:
            hour = Int(digits) ?? 0
            minute = 0
        case 3:
            hour = Int(digits.prefix(1)) ?? 0
            minute = Int(digits.suffix(2)) ?? 0
        default:
            hour = Int(digits.prefix(2)) ?? 0
            minute = Int(digits.suffix(2)) ?? 0
        }
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        self.init(hour: hour, minute: minute)
    }

    public var hour: Int { minutes / 60 }
    public var minute: Int { minutes % 60 }
    public var display: String { String(format: "%02d:%02d", hour, minute) }

    public func date(on day: Date, calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    /// A daily window that may cross midnight, resolved on one calendar day.
    /// An end at or before the start is treated as the next day.
    public func window(to end: TimeOfDay, on day: Date,
                       calendar: Calendar = .current) -> TimeRange {
        let start = date(on: day, calendar: calendar)
        var finish = end.date(on: day, calendar: calendar)
        if finish <= start {
            finish = DayKey.adding(days: 1, to: finish, calendar: calendar)
        }
        return TimeRange(start: start, end: finish)
    }

    public static func < (lhs: TimeOfDay, rhs: TimeOfDay) -> Bool { lhs.minutes < rhs.minutes }

    public static func now(_ date: Date = Date(), calendar: Calendar = .current) -> TimeOfDay {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return TimeOfDay(hour: c.hour ?? 0, minute: c.minute ?? 0)
    }
}

// MARK: - Session timing

/// A session counts only the time between an explicit start and an explicit
/// end. Suggested blocks are never credited on their own.
public enum SessionTiming {
    /// The end of a session: the requested length, never past a hard boundary
    /// such as the end of the standing call it belongs to.
    public static func end(start: Date, requestedMinutes: Int, hardEnd: Date?) -> Date {
        let requested = start.adding(minutes: max(1, requestedMinutes))
        guard let hardEnd else { return requested }
        return min(requested, hardEnd)
    }

    /// Whole minutes to credit once both ends are confirmed. A manual end after
    /// the planned end credits the planned length, not the delay. Paused time is
    /// never part of the confirmed window.
    public static func confirmedMinutes(startedAt: Date, endedAt: Date,
                                        plannedMinutes: Int? = nil,
                                        pausedSeconds: TimeInterval = 0) -> Int {
        let seconds = max(0, endedAt.timeIntervalSince(startedAt) - max(0, pausedSeconds))
        // Only whole elapsed minutes count. Rounding credited 90 seconds as
        // two minutes, and the old `max(1, ...)` credited a full minute to a
        // session that was started and ended in the same second.
        let elapsed = max(0, Int(seconds / 60))
        let capped = plannedMinutes.map { min(elapsed, max(0, $0)) } ?? elapsed
        return max(0, capped)
    }
}

public struct TimeRange: Codable, Hashable, Sendable {
    public var start: Date
    public var end: Date

    public init(start: Date, end: Date) {
        self.start = min(start, end)
        self.end = max(start, end)
    }

    public var minutes: Int { max(0, Int(end.timeIntervalSince(start) / 60)) }
    public var isValid: Bool { end > start }

    public func contains(_ date: Date) -> Bool { date >= start && date < end }
    public func overlaps(_ other: TimeRange) -> Bool { start < other.end && other.start < end }

    public func intersection(_ other: TimeRange) -> TimeRange? {
        let s = max(start, other.start), e = min(end, other.end)
        return e > s ? TimeRange(start: s, end: e) : nil
    }

    public static func minutesBetween(_ a: Date, _ b: Date) -> Int {
        max(0, Int(b.timeIntervalSince(a) / 60))
    }
}

// MARK: - Day keys

public enum DayKey {
    /// Day keys are Gregorian regardless of the user's system calendar. A
    /// Japanese or Buddhist system calendar would otherwise rewrite every key
    /// and orphan the stored history. The calendar's time zone still decides
    /// which local day a date belongs to.
    private static func gregorian(_ calendar: Calendar) -> Calendar {
        guard calendar.identifier != .gregorian else { return calendar }
        var copy = Calendar(identifier: .gregorian)
        copy.timeZone = calendar.timeZone
        copy.locale = calendar.locale
        return copy
    }

    public static func make(_ date: Date, calendar: Calendar = .current) -> String {
        let c = gregorian(calendar).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    public static func date(from key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), (1...31).contains(day) else { return nil }
        var c = DateComponents()
        c.year = year; c.month = month; c.day = day
        let cal = gregorian(calendar)
        // Calendar normalizes impossible dates (Feb 31). A key that does not
        // round-trip was corrupt, not a different day.
        guard let date = cal.date(from: c), make(date, calendar: cal) == key else { return nil }
        return date
    }

    public static func startOfDay(_ date: Date, calendar: Calendar = .current) -> Date {
        calendar.startOfDay(for: date)
    }

    public static func adding(days: Int, to date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }

    public static func weekday(_ date: Date, calendar: Calendar = .current) -> Int {
        // 1 = Sunday ... 7 = Saturday
        calendar.component(.weekday, from: date)
    }

    public static func isWeekend(_ date: Date, calendar: Calendar = .current) -> Bool {
        let w = weekday(date, calendar: calendar)
        return w == 1 || w == 7
    }

    /// Monday-based index 0...6 for a weekday (0 = Monday, 6 = Sunday).
    public static func mondayIndex(_ date: Date, calendar: Calendar = .current) -> Int {
        (weekday(date, calendar: calendar) + 5) % 7
    }

    public static func monday(of date: Date, calendar: Calendar = .current) -> Date {
        let idx = mondayIndex(date, calendar: calendar)
        return adding(days: -idx, to: startOfDay(date, calendar: calendar), calendar: calendar)
    }
}

// MARK: - Small formatting helpers

public enum Fmt {
    /// Follows the user's locale. A 24-hour Mac gets 09:30, a 12-hour Mac gets
    /// 9:30 AM, without a second setting to keep in sync.
    public static let time: DateFormatter = {
        let f = DateFormatter()
        f.locale = .current
        f.dateStyle = .none
        f.timeStyle = .short
        return f
    }()

    /// Always 24-hour. Used where columns need a stable width.
    public static let time24: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    public static let weekdayShort: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE"
        return f
    }()

    public static let weekdayLong: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEEE"
        return f
    }()

    public static let dayMonth: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "d MMM"
        return f
    }()

    public static let dayMonthYear: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "d MMM yyyy"
        return f
    }()

    public static let monthShort: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM"
        return f
    }()

    /// "1 break", "2 breaks". A String Catalog would localise this properly;
    /// until then, at least the count cannot say "1 breaks".
    public static func count(_ n: Int, _ singular: String, _ plural: String? = nil) -> String {
        "\(n) \(n == 1 ? singular : (plural ?? singular + "s"))"
    }

    public static func duration(_ minutes: Int) -> String {
        let m = max(0, minutes)
        if m < 60 { return "\(m) min" }
        let h = m / 60, rem = m % 60
        return rem == 0 ? "\(h) h" : "\(h) h \(rem) min"
    }

    public static func compactDuration(_ minutes: Int) -> String {
        let m = max(0, minutes)
        if m < 60 { return "\(m)m" }
        let h = m / 60, rem = m % 60
        return rem == 0 ? "\(h)h" : "\(h)h \(rem)m"
    }
}

extension Date {
    public func adding(minutes: Int) -> Date { addingTimeInterval(TimeInterval(minutes * 60)) }
    public func adding(minutes: Double) -> Date { addingTimeInterval(minutes * 60) }
    public func adding(days: Int, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: days, to: self) ?? self
    }
    public var startOfDay: Date { Calendar.current.startOfDay(for: self) }
    public var dayKey: String { DayKey.make(self) }
}

// MARK: - Timing and retention

/// The durations that used to be scattered as literals. They are deliberately
/// not user settings: changing one changes behaviour, not preference.
public enum Tuning {
    /// The app clock. A session uses its own one-second ticker.
    public static let tickSeconds: TimeInterval = 10
    /// A gap longer than this is sleep or a lock, not seated time.
    public static let sleepGapSeconds: TimeInterval = 120
    /// Time since the last HID input before the user counts as idle.
    public static let idleResetSeconds: TimeInterval = 5 * 60
    /// How long a calendar read is reused before another fetch.
    public static let calendarStaleSeconds: TimeInterval = 120
    /// Garmin retains a little over a year of history in the app.
    public static let healthHistoryDays = 400
    /// Weekly insights look back far enough for a year-over-year comparison.
    public static let insightHistoryDays = 450
    /// The helper refuses to ask Garmin for more than this many days.
    public static let garminMaxDays = 400
    /// Journal text sent to an AI provider, in characters.
    public static let journalBudget = 6_000
    public static let journalEntryBudget = 700
    /// A gap of this size or less still counts as back-to-back meetings.
    public static let backToBackGapMinutes = 5
}

// MARK: - Identifiers

public enum IDGen {
    /// 128 random bits, not 32. Eight hex characters collide about once in
    /// six runs at the 38k health samples a year of Garmin data provides.
    public static func make(_ prefix: String) -> String {
        prefix + "-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }
}
