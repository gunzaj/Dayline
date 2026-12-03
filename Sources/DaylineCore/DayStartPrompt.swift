import Foundation

/// One unbroken stretch at the keyboard. Sampled on every tick from the HID
/// idle time; a pause shorter than `breakSeconds` (reading, a phone glance)
/// keeps the stretch alive, a longer one or a locked or sleeping Mac ends it.
public struct ActivityStreak: Equatable, Sendable {
    public static let breakSeconds: TimeInterval = 2 * 60

    public private(set) var startedAt: Date?

    public init() {}

    public mutating func sample(now: Date, idleSeconds: TimeInterval, away: Bool) {
        if away || idleSeconds >= Self.breakSeconds {
            startedAt = nil
        } else if startedAt == nil {
            startedAt = now
        }
    }

    public func seconds(at now: Date) -> TimeInterval {
        startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0
    }
}

/// "Has your workday started?" The day never starts on its own: Dayline asks
/// once it has seen sustained activity, and the answer starts the day. All
/// timing lives here so it can be checked without a clock or a window.
public enum DayStartPrompt {
    /// Activity this long counts as "at work", not a glance at the Mac.
    public static let sustainedSeconds: TimeInterval = 5 * 60
    /// Early starts are caught from this long before the scheduled start.
    public static let leadSeconds: TimeInterval = 2 * 3600
    /// "Not yet" hides the question for this long.
    public static let snoozeSeconds: TimeInterval = 30 * 60
    /// A confirmed start never makes the first break due sooner than this.
    public static let firstBreakFloorSeconds: TimeInterval = 5 * 60

    /// When the question may be asked today: two hours before work hours until
    /// they end. Nil on a day without work hours or one marked off.
    public static func askWindow(settings: AppSettings, now: Date,
                                 calendar: Calendar = .current) -> TimeRange? {
        guard !settings.isConfiguredOffDay(now, calendar: calendar),
              let range = settings.workRange(for: now, calendar: calendar) else { return nil }
        return TimeRange(start: range.start.addingTimeInterval(-leadSeconds), end: range.end)
    }

    /// Whether today can still be started by the question at all. A prompt
    /// already on screen stays up for as long as this holds.
    public static func isEligible(state: AppState, now: Date,
                                  calendar: Calendar = .current) -> Bool {
        let key = DayKey.make(now, calendar: calendar)
        if state.offDays.contains(key) { return false }
        if let day = state.day(key), day.start != nil || day.isOff { return false }
        guard let window = askWindow(settings: state.settings, now: now, calendar: calendar) else {
            return false
        }
        return now >= window.start && now < window.end
    }

    public static func shouldAsk(state: AppState, now: Date, streak: ActivityStreak,
                                 snoozedUntil: Date?, calendar: Calendar = .current) -> Bool {
        guard isEligible(state: state, now: now, calendar: calendar) else { return false }
        if let snoozedUntil, now < snoozedUntil { return false }
        return streak.seconds(at: now) >= sustainedSeconds
    }

    /// A confirmed day starts when the activity began, not when the button was
    /// pressed, but never before the ask window opened and never in the future.
    public static func startTime(activeSince: Date?, now: Date, settings: AppSettings,
                                 calendar: Calendar = .current) -> Date {
        guard let activeSince else { return now }
        let floor = askWindow(settings: settings, now: now, calendar: calendar)?.start ?? activeSince
        return min(now, max(activeSince, floor))
    }
}
