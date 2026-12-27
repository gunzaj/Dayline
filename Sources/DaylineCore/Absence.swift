import Foundation

/// One stretch away from the Mac, from the last input to the first one after.
public struct Absence: Equatable, Sendable {
    public var start: Date
    public var end: Date

    public init(start: Date, end: Date) {
        self.start = min(start, end)
        self.end = max(start, end)
    }

    public var minutes: Int { TimeRange(start: start, end: end).minutes }
}

/// Notices when I leave the Mac and when I am back. Sampled on every tick
/// from the HID idle time and the lock state, so it can be checked without a
/// clock or a Mac.
public struct AwayTracker: Equatable, Sendable {
    /// A locked or sleeping Mac is a clear sign, so a short one is enough.
    public static let lockedMinimum: TimeInterval = 5 * 60
    /// No input alone can be reading, so it has to last longer.
    public static let idleMinimum: TimeInterval = 10 * 60
    /// Input this recent means I am back.
    static let backWithin: TimeInterval = 60

    /// When I left, while I am away.
    public private(set) var since: Date?
    private var wasLocked = false
    private var lastSample: Date?
    private var lastCall: Date?

    public init() {}

    public var isAway: Bool { since != nil }

    /// Returns the absence on the sample that sees me back, and nil otherwise.
    /// Sitting in a call without touching the keyboard is not being away.
    public mutating func sample(now: Date, idleSeconds: TimeInterval, lockedOrAsleep: Bool,
                                inCall: Bool = false) -> Absence? {
        defer { lastSample = now }
        let lastInput = now.addingTimeInterval(-max(0, idleSeconds))
        if inCall { lastCall = now }
        // The app did not run for a while: the Mac slept.
        if let lastSample, now.timeIntervalSince(lastSample) > Tuning.sleepGapSeconds {
            since = since ?? lastSample
            wasLocked = true
        }
        if lockedOrAsleep {
            since = since ?? max(lastInput, lastCall ?? .distantPast)
            wasLocked = true
            return nil
        }
        if idleSeconds >= Tuning.idleResetSeconds {
            if since == nil, !inCall { since = max(lastInput, lastCall ?? .distantPast) }
            return nil
        }
        guard let left = since, idleSeconds < Self.backWithin else { return nil }
        let minimum = wasLocked ? Self.lockedMinimum : Self.idleMinimum
        since = nil
        wasLocked = false
        guard now.timeIntervalSince(left) >= minimum else { return nil }
        return Absence(start: left, end: now)
    }
}

/// What coming back means. Being away always restarts the seated timer; only
/// an answer credits it, because away is not always moving.
public enum AwayPolicy {
    public enum Credit: String, Equatable, Sendable { case movement, lunch }

    public enum Outcome: Equatable, Sendable {
        /// Nothing to do: no day running, or a session already covers it.
        case ignore
        /// The timer restarts and nothing is asked.
        case restart
        /// The timer restarts, and I am asked whether it counts.
        case ask(Credit, minutes: Int)
    }

    /// The exercise id stored for time away that was counted.
    public static let exerciseID = "away"
    public static let title = "Time away"
    /// Longer than this away is an errand, not a longer break.
    public static let mostMovementMinutes = 30
    static let lunchMinimumMinutes = 15
    /// The question goes away by itself after this long.
    public static let questionSeconds: TimeInterval = 10 * 60

    public static func outcome(_ absence: Absence, day: WorkDay?, breaks: [BreakEvent],
                               meetings: [TimeRange], settings: AppSettings,
                               calendar: Calendar = .current) -> Outcome {
        guard let day, let started = day.start, day.end == nil, !day.isOff,
              started <= absence.start,
              DayKey.make(absence.start, calendar: calendar) == day.dayKey,
              DayKey.make(absence.end, calendar: calendar) == day.dayKey else { return .ignore }

        // A session I started already says what that time was. Only a long
        // stretch after it ended is news.
        let sessionEnds = breaks.compactMap { event -> Date? in
            guard event.outcome == .done || event.outcome == .planned,
                  let start = event.startedAt, let end = event.endedAt,
                  start < absence.end, end > absence.start else { return nil }
            return end
        }
        if let last = sessionEnds.max() {
            return absence.end.timeIntervalSince(last) >= AwayTracker.lockedMinimum ? .restart : .ignore
        }

        // Away in a meeting is most likely sitting in another room.
        let inMeetings = coveredSeconds(meetings, of: absence)
        if inMeetings > absence.end.timeIntervalSince(absence.start) / 2 { return .restart }

        let from = settings.lunchWindowStart.date(on: absence.start, calendar: calendar)
        let to = settings.lunchWindowEnd.date(on: absence.start, calendar: calendar)
        let middle = absence.start.addingTimeInterval(absence.end.timeIntervalSince(absence.start) / 2)
        if absence.minutes >= lunchMinimumMinutes, middle >= from, middle < to,
           day.lunchMinutes < settings.lunchTargetMinutes, !day.lunchSkipped {
            return .ask(.lunch, minutes: absence.minutes)
        }
        return .ask(.movement, minutes: max(1, min(mostMovementMinutes, absence.minutes)))
    }

    /// Double-booked meetings must not count twice.
    static func coveredSeconds(_ ranges: [TimeRange], of absence: Absence) -> TimeInterval {
        var covered: TimeInterval = 0
        var reached = absence.start
        for range in ranges.sorted(by: { $0.start < $1.start }) {
            let start = max(reached, range.start)
            let end = min(absence.end, range.end)
            if end > start {
                covered += end.timeIntervalSince(start)
                reached = end
            }
        }
        return covered
    }

    /// The record of time away that I counted. It is marked as added by hand:
    /// it was never offered, so it says nothing about which breaks I take.
    public static func event(_ absence: Absence, credit: Credit, minutes: Int,
                             dayKey: String) -> BreakEvent {
        let isLunch = credit == .lunch
        return BreakEvent(id: IDGen.make("away"), dayKey: dayKey,
                          exerciseID: isLunch ? "lunch-away" : exerciseID,
                          kind: isLunch ? .lunch : .custom,
                          plannedAt: absence.start, startedAt: absence.start, endedAt: absence.end,
                          outcome: .done, verifiedBy: .confirm, minutes: minutes,
                          isManual: true, title: isLunch ? nil : title,
                          countsAsStanding: isLunch ? nil : false)
    }
}

/// The part of a day that says how long I have been sitting and when the next
/// break comes. Kept aside so an answer or an Undo can put it back.
public struct SeatedClock: Equatable, Sendable {
    public var seatedMinutes: Int
    public var seatedSince: Date?
    public var nextBreakDue: Date?
    public var snoozeCount: Int
    public var snoozedUntil: Date?
    public var longBlockHandledAt: Date?
    public var lastBreakEnd: Date?
    public var lastBreakKind: BreakKind?
    public var lastExerciseID: String?
}

extension WorkDay {
    public var seatedClock: SeatedClock {
        get {
            SeatedClock(seatedMinutes: seatedMinutes, seatedSince: seatedSince,
                        nextBreakDue: nextBreakDue, snoozeCount: snoozeCount,
                        snoozedUntil: snoozedUntil, longBlockHandledAt: longBlockHandledAt,
                        lastBreakEnd: lastBreakEnd, lastBreakKind: lastBreakKind,
                        lastExerciseID: lastExerciseID)
        }
        set {
            seatedMinutes = newValue.seatedMinutes
            seatedSince = newValue.seatedSince
            nextBreakDue = newValue.nextBreakDue
            snoozeCount = newValue.snoozeCount
            snoozedUntil = newValue.snoozedUntil
            longBlockHandledAt = newValue.longBlockHandledAt
            lastBreakEnd = newValue.lastBreakEnd
            lastBreakKind = newValue.lastBreakKind
            lastExerciseID = newValue.lastExerciseID
        }
    }

    /// A fresh stretch: I just got back to the chair.
    public mutating func restartSeatedClock(at now: Date, nextBreakIn minutes: Int) {
        seatedMinutes = 0
        seatedSince = now
        longBlockHandledAt = now
        clearSnooze()
        nextBreakDue = now.adding(minutes: minutes)
    }
}
