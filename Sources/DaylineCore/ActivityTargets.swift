import Foundation

// MARK: - Targets

public enum TargetUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case sessions, minutes

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sessions: return "sessions"
        case .minutes: return "min"
        }
    }
}

public enum TargetPeriod: String, Codable, CaseIterable, Identifiable, Sendable {
    case day, week

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .day: return "a day"
        case .week: return "a week"
        }
    }

    /// "0 of 1 today", "1 of 3 this week".
    public var nowLabel: String {
        switch self {
        case .day: return "today"
        case .week: return "this week"
        }
    }
}

/// How much of one activity the user wants. The activity is a built-in kind
/// ("matMobility") or the exercise id of something they added themselves, so
/// two mat sequences share one target and a renamed activity keeps its own.
public struct ActivityTarget: Codable, Identifiable, Hashable, Sendable {
    public var activity: String
    public var amount: Int
    public var unit: TargetUnit
    public var period: TargetPeriod

    public var id: String { activity }

    public init(activity: String, amount: Int = 1, unit: TargetUnit = .sessions,
                period: TargetPeriod = .day) {
        self.activity = activity
        self.amount = amount
        self.unit = unit
        self.period = period
    }

    private enum CodingKeys: String, CodingKey { case activity, amount, unit, period }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        activity = try c.decode(String.self, forKey: .activity)
        amount = (try? c.decode(Int.self, forKey: .amount)) ?? 1
        unit = (try? c.decode(TargetUnit.self, forKey: .unit)) ?? .sessions
        period = (try? c.decode(TargetPeriod.self, forKey: .period)) ?? .day
    }

    /// The largest amount a number field may hold.
    public static func ceiling(_ unit: TargetUnit, _ period: TargetPeriod) -> Int {
        switch (unit, period) {
        case (.sessions, .day): return 20
        case (.sessions, .week): return 100
        case (.minutes, .day): return 600
        case (.minutes, .week): return 3000
        }
    }

    public func clamped() -> ActivityTarget {
        var t = self
        t.amount = max(1, min(Self.ceiling(unit, period), amount))
        return t
    }

    /// "1 session a day", "30 min a day", "3 sessions a week".
    public var label: String {
        let what = unit == .sessions ? Fmt.count(amount, "session") : "\(amount) min"
        return "\(what) \(period.title)"
    }
}

/// One row in the list of things a target can be set for.
public struct ActivityOption: Identifiable, Hashable, Sendable {
    public var key: String
    public var title: String
    public var symbol: String
    /// Blocks of time are counted in minutes by default, short breaks in sessions.
    public var isBlock: Bool
    /// A sensible first amount in minutes for a block.
    public var blockMinutes: Int
    /// False when the equipment is off or removed: the target is kept and
    /// shown, but nothing can be done toward it right now.
    public var isAvailable: Bool

    public var id: String { key }

    public var suggestedTarget: ActivityTarget {
        isBlock
            ? ActivityTarget(activity: key, amount: max(5, blockMinutes), unit: .minutes, period: .day)
            : ActivityTarget(activity: key, amount: 1, unit: .sessions, period: .day)
    }
}

/// Where one target stands right now.
public struct ActivityProgress: Identifiable, Hashable, Sendable {
    public var target: ActivityTarget
    public var title: String
    /// In the target's unit, inside its period.
    public var done: Int
    /// The share of the period that has passed, 0 to 1.
    public var pace: Double

    public var id: String { target.activity }

    public init(target: ActivityTarget, title: String, done: Int, pace: Double) {
        self.target = target
        self.title = title
        self.done = max(0, done)
        self.pace = max(0, min(1, pace))
    }

    public var fraction: Double {
        target.amount > 0 ? min(1, Double(done) / Double(target.amount)) : 1
    }

    public var isMet: Bool { done >= target.amount }
    public var remaining: Int { max(0, target.amount - done) }

    /// How far progress sits below pace, as a share of the target. Zero when
    /// the target is met or on pace.
    public var shortfall: Double { isMet ? 0 : max(0, pace - fraction) }

    /// Behind means the engine should pull this activity forward. A target
    /// that is on pace leaves the ordinary rotation alone.
    public var isBehind: Bool { shortfall > 0 }

    /// "0 of 1 today", "15 of 30 min today", "1 of 3 this week".
    public var summary: String {
        let unit = target.unit == .minutes ? " min" : ""
        return "\(done) of \(target.amount)\(unit) \(target.period.nowLabel)"
    }
}

public enum ActivityTargets {

    // MARK: Keys and names

    public static func key(for exercise: ExerciseDef) -> String {
        exercise.kind == .custom ? exercise.id : exercise.kind.rawValue
    }

    /// A record whose kind this build does not know decodes as `.custom` and
    /// keeps its own exercise id, so it never counts toward someone else's target.
    public static func key(for event: BreakEvent) -> String {
        event.kind == .custom ? event.exerciseID : event.kind.rawValue
    }

    /// Kinds that already have a goal of their own.
    public static func hasOwnGoal(_ kind: BreakKind) -> Bool {
        kind == .lunch || kind == .boxBreathing
    }

    public static func title(for key: String, settings: AppSettings) -> String {
        if let kind = BreakKind(rawValue: key), kind != .custom { return kind.title }
        if let custom = settings.customEquipment.first(where: { $0.exerciseID == key }) {
            return custom.name
        }
        return "Activity"
    }

    public static func symbol(for key: String) -> String {
        (BreakKind(rawValue: key) ?? .custom).symbol
    }

    /// Everything a target can be set for: what is available now, followed by
    /// anything that still carries a target but cannot be done at the moment.
    public static func options(settings: AppSettings) -> [ActivityOption] {
        var seen = Set<String>()
        var options: [ActivityOption] = []
        func add(_ exercise: ExerciseDef, available: Bool) {
            guard !hasOwnGoal(exercise.kind) else { return }
            let key = key(for: exercise)
            guard seen.insert(key).inserted else { return }
            options.append(ActivityOption(key: key, title: title(for: key, settings: settings),
                                          symbol: exercise.kind.symbol,
                                          isBlock: exercise.isBlock && exercise.minutesLow >= 10,
                                          blockMinutes: exercise.minutesLow,
                                          isAvailable: available))
        }
        for exercise in ExerciseLibrary.available(settings: settings) { add(exercise, available: true) }
        let targeted = Set(settings.activityTargets.map(\.activity))
        for exercise in ExerciseLibrary.everything(settings: settings)
        where targeted.contains(key(for: exercise)) {
            add(settings.resolved(exercise), available: false)
        }
        return options
    }

    // MARK: Pace

    /// The share of today's work hours that has passed. A day with no
    /// configured hours, started by hand, counts as fully under way: there is
    /// no end to pace against.
    public static func dayPace(now: Date, settings: AppSettings,
                               calendar: Calendar = .current) -> Double {
        guard let range = settings.workRange(for: now, calendar: calendar) else { return 1 }
        let length = range.end.timeIntervalSince(range.start)
        guard length > 0 else { return 1 }
        return max(0, min(1, now.timeIntervalSince(range.start) / length))
    }

    /// The share of this week's workdays that has passed, counting today by
    /// its own pace. Days off do not count on either side.
    public static func weekPace(now: Date, settings: AppSettings, offDays: Set<String> = [],
                                calendar: Calendar = .current) -> Double {
        let monday = DayKey.monday(of: now, calendar: calendar)
        let todayKey = DayKey.make(now, calendar: calendar)
        var total = 0.0
        var elapsed = 0.0
        for offset in 0..<7 {
            let date = DayKey.adding(days: offset, to: monday, calendar: calendar)
            let key = DayKey.make(date, calendar: calendar)
            guard settings.schedule(for: date, calendar: calendar) != nil,
                  !settings.offDays.contains(key), !offDays.contains(key) else { continue }
            total += 1
            if key < todayKey {
                elapsed += 1
            } else if key == todayKey {
                elapsed += dayPace(now: now, settings: settings, calendar: calendar)
            }
        }
        return total > 0 ? max(0, min(1, elapsed / total)) : 1
    }

    /// The seven day keys of the calendar week holding `date`.
    public static func weekKeys(containing date: Date, calendar: Calendar = .current) -> [String] {
        let monday = DayKey.monday(of: date, calendar: calendar)
        return (0..<7).map {
            DayKey.make(DayKey.adding(days: $0, to: monday, calendar: calendar), calendar: calendar)
        }
    }

    // MARK: Progress

    /// Confirmed sessions only, the same rule as every other credit.
    public static func amountDone(_ target: ActivityTarget, events: [BreakEvent],
                                  dayKeys: Set<String>) -> Int {
        var total = 0
        for event in events where event.outcome == .done && event.minutes > 0
            && dayKeys.contains(event.dayKey) && key(for: event) == target.activity {
            total += target.unit == .minutes ? event.minutes : 1
        }
        return total
    }

    /// `events` may hold any days; only the target's own period is counted.
    public static func progress(targets: [ActivityTarget], events: [BreakEvent], now: Date,
                                settings: AppSettings, offDays: Set<String> = [],
                                calendar: Calendar = .current) -> [ActivityProgress] {
        guard !targets.isEmpty else { return [] }
        let todayKey = DayKey.make(now, calendar: calendar)
        let week = Set(weekKeys(containing: now, calendar: calendar))
        let dayPace = dayPace(now: now, settings: settings, calendar: calendar)
        let weekPace = weekPace(now: now, settings: settings, offDays: offDays, calendar: calendar)
        return targets.map { target in
            let keys: Set<String> = target.period == .day ? [todayKey] : week
            return ActivityProgress(target: target,
                                    title: title(for: target.activity, settings: settings),
                                    done: amountDone(target, events: events, dayKeys: keys),
                                    pace: target.period == .day ? dayPace : weekPace)
        }
    }
}

extension AppState {
    /// Today's targets with this week's record behind them. The day's own
    /// copy of the targets wins, so an edit made tomorrow cannot rewrite today.
    public func activityProgress(now: Date, calendar: Calendar = .current) -> [ActivityProgress] {
        let todayKey = DayKey.make(now, calendar: calendar)
        let targets = day(todayKey)?.targets.activities ?? settings.activityTargets
        guard !targets.isEmpty else { return [] }
        let week = Set(ActivityTargets.weekKeys(containing: now, calendar: calendar))
        return ActivityTargets.progress(targets: targets,
                                        events: breaks.filter { week.contains($0.dayKey) },
                                        now: now, settings: settings, offDays: Set(offDays),
                                        calendar: calendar)
    }
}

// MARK: - Weekly mix

/// One activity across a week: what was done, and what was wanted.
public struct ActivityMixRow: Identifiable, Hashable, Sendable {
    public var key: String
    public var title: String
    public var symbol: String
    public var sessions: Int
    public var minutes: Int
    /// Finished sessions per day, in the order of the week's columns.
    public var perDay: [Int]
    public var target: ActivityTarget?
    /// A weekly target: the amount done. A daily target: the days it was met.
    public var reached: Int
    /// A weekly target: the amount wanted. A daily target: the days that count.
    public var outOf: Int

    public var id: String { key }

    public var isMet: Bool { target != nil && outOf > 0 && reached >= outOf }

    public var progress: Double { outOf > 0 ? min(1, Double(reached) / Double(outOf)) : 0 }

    /// "2 of 3 sessions", "45 of 60 min", "met on 3 of 4 days". Empty without a target.
    public var targetSummary: String {
        guard let target else { return "" }
        switch target.period {
        case .week:
            return target.unit == .minutes ? "\(reached) of \(outOf) min"
                : "\(reached) of \(Fmt.count(outOf, "session"))"
        case .day:
            return "met on \(reached) of \(Fmt.count(outOf, "day"))"
        }
    }
}

public struct ActivityMix: Sendable {
    /// The day keys of the columns, Monday first.
    public var dayKeys: [String]
    public var rows: [ActivityMixRow]

    public var targeted: [ActivityMixRow] { rows.filter { $0.target != nil } }
}

extension ActivityTargets {
    /// The targets a week was lived with: the copy on its last recorded day.
    /// The week in progress falls back to the settings before a day has one;
    /// a past week from before targets existed has none.
    public static func targets(forWeek dayKeys: [String], state: AppState,
                               todayKey: String) -> [ActivityTarget] {
        // The newest day wins, so a target added on Wednesday shows for the week.
        if let day = dayKeys.reversed().compactMap({ state.day($0) }).first {
            return day.targets.activities
        }
        return dayKeys.contains(todayKey) ? state.settings.activityTargets : []
    }

    /// `days` are the week's columns as the week summary shows them. A daily
    /// target is judged on days that were worked; today is left out while it
    /// is still running and unmet, as an open day does not break a streak.
    public static func mix(days: [DayMetrics], state: AppState, now: Date,
                           calendar: Calendar = .current) -> ActivityMix {
        let dayKeys = days.map(\.dayKey)
        let todayKey = DayKey.make(now, calendar: calendar)
        let keySet = Set(dayKeys)
        let events = state.breaks.filter {
            keySet.contains($0.dayKey) && $0.outcome == .done && $0.minutes > 0 && $0.kind != .lunch
        }
        let targets = targets(forWeek: dayKeys, state: state, todayKey: todayKey)
        let todayOpen = state.day(todayKey).map { $0.end == nil } ?? true

        var order: [String] = targets.filter { BreakKind(rawValue: $0.activity) != .lunch }.map(\.activity)
        var grouped: [String: [BreakEvent]] = [:]
        for event in events {
            let key = key(for: event)
            grouped[key, default: []].append(event)
            if !order.contains(key) { order.append(key) }
        }

        let rows = order.map { key -> ActivityMixRow in
            let mine = grouped[key] ?? []
            let target = targets.first { $0.activity == key }
            var reached = 0
            var outOf = 0
            if let target {
                switch target.period {
                case .week:
                    reached = amountDone(target, events: mine, dayKeys: keySet)
                    outOf = target.amount
                case .day:
                    for day in days where day.hasData && !day.isOff && day.dayKey <= todayKey {
                        let met = amountDone(target, events: mine, dayKeys: [day.dayKey]) >= target.amount
                        if day.dayKey == todayKey && todayOpen && !met { continue }
                        outOf += 1
                        if met { reached += 1 }
                    }
                }
            }
            // A removed activity keeps the name it was logged with.
            let known = title(for: key, settings: state.settings)
            let title = known == "Activity" ? (mine.first?.displayTitle ?? known) : known
            return ActivityMixRow(key: key, title: title, symbol: symbol(for: key),
                                  sessions: mine.count,
                                  minutes: mine.reduce(0) { $0 + $1.minutes },
                                  perDay: dayKeys.map { day in mine.filter { $0.dayKey == day }.count },
                                  target: target, reached: reached, outOf: outOf)
        }
        // Targets first, in the order they were set; then whatever took the most time.
        let targeted = rows.filter { $0.target != nil }
        let rest = rows.filter { $0.target == nil }
            .sorted { $0.minutes == $1.minutes ? $0.title < $1.title : $0.minutes > $1.minutes }
        return ActivityMix(dayKeys: dayKeys, rows: targeted + rest)
    }
}
