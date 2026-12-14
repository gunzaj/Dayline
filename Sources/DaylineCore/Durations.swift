import Foundation

/// How long each exercise usually runs when you do it as a break. A range of
/// 3 to 30 minutes says what is possible, not what to suggest: the suggestion
/// is what you usually do, or the library's own default until you have done
/// it a few times. It never fills a gap just because the gap is long.
public struct ExerciseDurations: Equatable, Sendable {
    /// Median minutes of recent finished sessions, by exercise id.
    public var typical: [String: Int]

    public static let windowDays = 28
    /// Fewer sessions than this say nothing yet.
    public static let minimumSamples = 2
    /// Only the most recent sessions count, so a change of habit shows quickly.
    public static let recentSessions = 8

    public init(typical: [String: Int] = [:]) {
        self.typical = typical
    }

    public static let none = ExerciseDurations()

    /// Breaks only: a session run through a call says how long the call was,
    /// not how long you like the exercise. That covers one started for the
    /// call and one that simply ran alongside a busy block in `snapshots`.
    public static func learn(breaks: [BreakEvent], snapshots: [String: [CalendarEvent]] = [:],
                             now: Date,
                             windowDays: Int = ExerciseDurations.windowDays,
                             calendar: Calendar = .current) -> ExerciseDurations {
        let cutoff = DayKey.make(DayKey.adding(days: -windowDays, to: now, calendar: calendar),
                                 calendar: calendar)
        func duringCall(_ event: BreakEvent) -> Bool {
            guard let start = event.startedAt else { return false }
            let session = TimeRange(start: start, end: start.adding(minutes: max(1, event.minutes)))
            return (snapshots[event.dayKey] ?? []).contains { busy in
                busy.blocksTime && (session.intersection(busy.range)?.minutes ?? 0) * 2 >= event.minutes
            }
        }
        let sessions = breaks.filter {
            $0.dayKey >= cutoff && $0.outcome == .done && $0.minutes > 0
                && $0.kind != .lunch && $0.sourceEventID == nil && !duringCall($0)
        }
        var typical: [String: Int] = [:]
        for (id, done) in Dictionary(grouping: sessions, by: \.exerciseID) {
            let recent = done.sorted { ($0.startedAt ?? $0.plannedAt) > ($1.startedAt ?? $1.plannedAt) }
                .prefix(recentSessions).map(\.minutes).sorted()
            guard recent.count >= minimumSamples else { continue }
            typical[id] = recent[recent.count / 2]
        }
        return ExerciseDurations(typical: typical)
    }

    /// The length to suggest for one break of this exercise. `wanted` asks
    /// for more, such as the standing minutes still missing, inside the
    /// exercise's range and the room the gap has.
    public func minutes(for exercise: ExerciseDef, room: Int, wanted: Int? = nil) -> Int {
        exercise.suggestedMinutes(room: room, typical: typical[exercise.id], wanted: wanted)
    }
}

extension ExerciseDef {
    /// The library's own length for this exercise, before any widening of
    /// its range in Settings. Your own activities have one length.
    public var defaultMinutes: Int {
        let library = ExerciseLibrary.all.first { $0.id == id }?.minutesLow ?? minutesLow
        return min(max(minutesLow, minutesHigh), max(minutesLow, library))
    }

    public func suggestedMinutes(room: Int, typical: Int? = nil, wanted: Int? = nil) -> Int {
        let low = max(1, minutesLow)
        let high = max(low, minutesHigh)
        var base = typical ?? defaultMinutes
        if let wanted { base = max(base, wanted) }
        let clamped = min(high, max(low, base))
        // A gap shorter than the lowest length still gets the lowest length:
        // the engine only offers what fits, and a pin is the user's word.
        return min(clamped, max(low, room))
    }

    /// Lengths worth offering in a menu: the low end, the usual one, round
    /// numbers in between and the high end, inside the room there is.
    public func lengthOptions(room: Int, typical: Int? = nil) -> [Int] {
        let low = max(1, minutesLow)
        let high = min(max(low, minutesHigh), max(low, room))
        var values: Set<Int> = [low, high, suggestedMinutes(room: room, typical: typical)]
        for step in [2, 3, 5, 10, 15, 20, 30, 45, 60, 90] where step > low && step < high {
            values.insert(step)
        }
        return values.filter { $0 >= low && $0 <= high }.sorted()
    }
}

/// How the moved-minutes goal stands against the rest of the day: what is
/// done, what the calls still ahead will add, and what the clock says
/// should be done by now.
public struct MovedOutlook: Equatable, Sendable {
    public var done: Int
    public var target: Int
    /// Minutes of calls still ahead that are suggested standing or walking.
    public var callsAhead: Int
    /// The share of the workday that has passed, 0 to 1.
    public var pace: Double

    public init(done: Int, target: Int, callsAhead: Int, pace: Double) {
        self.done = max(0, done)
        self.target = max(0, target)
        self.callsAhead = max(0, callsAhead)
        self.pace = max(0, min(1, pace))
    }

    /// Minutes the calls ahead will not cover.
    public var shortfall: Int { max(0, target - done - callsAhead) }

    /// The calls ahead close the goal, so a break need not be a walk.
    public var coveredByCalls: Bool { target > 0 && done < target && shortfall == 0 }

    /// A catch-up block asks for at most this long, however much is missing.
    public static let longestCatchUp = 30
    /// How far behind the clock counts as behind.
    public static let behindMinutes = 30

    /// Behind the clock by half an hour or more, with minutes still to find
    /// outside calls.
    public var isBehind: Bool {
        guard target > 0, shortfall >= 10 else { return false }
        return Double(done) < Double(target) * pace - Double(Self.behindMinutes)
    }

    /// Minutes of calls ahead in today's plan, from `now`. A call already
    /// running counts for what is left of it.
    public static func callsAhead(in plan: DayPlan?, now: Date,
                                  excluding handled: Set<String> = []) -> Int {
        guard let plan else { return 0 }
        return plan.standingSuggestions
            .filter { $0.event.end > now && !handled.contains($0.event.id) }
            .reduce(0) { $0 + TimeRange.minutesBetween(max($1.event.start, now), $1.event.end) }
    }
}
