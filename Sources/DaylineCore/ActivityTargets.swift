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

/// Where one activity stands against its count: what is credited in the
/// period, and what the clock says should be done by now.
public struct ActivityPace: Identifiable, Hashable, Sendable {
    public var activity: Activity
    /// Sessions credited in the period: today for a daily count, this work
    /// week for a weekly one. A short session counts partly.
    public var done: Double
    /// The share of the work day, or work week, that has passed, 0 to 1.
    public var share: Double

    public var id: String { activity.id }
    /// The activity's name, shared by its options.
    public var title: String { activity.activityName }

    public init(activity: Activity, done: Double, share: Double) {
        self.activity = activity
        self.done = max(0, done)
        self.share = max(0, min(1, share))
    }

    public var count: Int { activity.count }
    public var expected: Double { Double(count) * share }
    /// Expected minus done, in sessions. Negative when ahead.
    public var behind: Double { expected - done }
    public var isMet: Bool { done >= Double(count) - 0.01 }
    /// Due once behind reaches half a session. Before that it is on pace.
    public var isDue: Bool { !isMet && behind >= 0.5 }
    public var fraction: Double { count > 0 ? min(1, done / Double(count)) : 1 }

    /// "1 of 3 today", "0.7 of 3 today", "2 of 4 this week".
    public var summary: String {
        "\(Fmt.sessions(done)) of \(count) \(activity.period.nowLabel)"
    }
}

extension Fmt {
    /// A session count with at most one decimal: "2", "0.7".
    public static func sessions(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
    }
}

public enum ActivityTargets {

    // MARK: Keys and names

    /// A day's targets from before activities were keyed by kind for the
    /// built-ins. The kind's first exercise carries that target now.
    public static func currentKey(_ key: String) -> String {
        guard let kind = BreakKind(rawValue: key), kind != .custom else { return key }
        return ExerciseLibrary.forKind(kind).first?.id ?? key
    }

    public static func title(for key: String, settings: AppSettings) -> String {
        if let option = settings.options(of: key).first { return option.activityName }
        if let activity = settings.activity(key) { return activity.name }
        if let exercise = ExerciseLibrary.find(key) { return exercise.name }
        return "Activity"
    }

    public static func symbol(for key: String, settings: AppSettings) -> String {
        (settings.options(of: key).first?.kind ?? settings.activity(key)?.kind
            ?? ExerciseLibrary.find(key)?.kind ?? .custom).symbol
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

    /// Credited sessions of one activity on the given days. Confirmed
    /// sessions only, the same rule as every other credit.
    public static func credited(_ activityID: String, events: [BreakEvent],
                                dayKeys: Set<String>) -> Double {
        credited([activityID], events: events, dayKeys: dayKeys)
    }

    /// The same for an activity with several options: any of them counts.
    public static func credited(_ ids: Set<String>, events: [BreakEvent],
                                dayKeys: Set<String>) -> Double {
        events.reduce(0) { total, event in
            dayKeys.contains(event.dayKey) && ids.contains(event.exerciseID)
                ? total + event.sessionCredit : total
        }
    }

    /// The ids whose sessions count toward an activity: its options, and
    /// the key itself for a target from before options.
    public static func memberIDs(_ group: String, settings: AppSettings) -> Set<String> {
        Set(settings.options(of: group).map(\.id)).union([group])
    }

    /// The activity a session belongs to now. One whose activity was removed
    /// keeps its own id.
    public static func group(of exerciseID: String, settings: AppSettings) -> String {
        settings.activity(exerciseID)?.group ?? exerciseID
    }

    /// What a stored target was reached by: credited sessions, or minutes
    /// for a target from before activities.
    public static func amountDone(_ target: ActivityTarget, events: [BreakEvent],
                                  dayKeys: Set<String>, members: Set<String>? = nil) -> Double {
        let ids = members ?? [target.activity]
        switch target.unit {
        case .sessions:
            return credited(ids, events: events, dayKeys: dayKeys)
        case .minutes:
            return Double(events.filter {
                $0.outcome == .done && $0.minutes > 0 && dayKeys.contains($0.dayKey)
                    && ids.contains($0.exerciseID)
            }.reduce(0) { $0 + $1.minutes })
        }
    }

    /// `events` may hold any days; only each activity's own period is
    /// counted. A daily count starts fresh every morning: a missed day adds
    /// nothing to the next. A weekly shortfall carries until the week ends.
    public static func paces(activities: [Activity], events: [BreakEvent], now: Date,
                             settings: AppSettings, offDays: Set<String> = [],
                             calendar: Calendar = .current) -> [ActivityPace] {
        guard !activities.isEmpty else { return [] }
        let todayKey = DayKey.make(now, calendar: calendar)
        let week = Set(weekKeys(containing: now, calendar: calendar))
        let dayShare = dayPace(now: now, settings: settings, calendar: calendar)
        let weekShare = weekPace(now: now, settings: settings, offDays: offDays, calendar: calendar)
        return activities.map { activity in
            let keys: Set<String> = activity.period == .day ? [todayKey] : week
            // Any option of the activity counts toward it.
            let members = Set(settings.options(of: activity.group).map(\.id)).union([activity.id])
            return ActivityPace(activity: activity,
                                done: credited(members, events: events, dayKeys: keys),
                                share: activity.period == .day ? dayShare : weekShare)
        }
    }
}

extension AppState {
    /// Every activity that is on and available, once, against today and
    /// this week. An activity with several options is one row.
    public func activityPaces(now: Date, calendar: Calendar = .current) -> [ActivityPace] {
        let week = Set(ActivityTargets.weekKeys(containing: now, calendar: calendar))
        var seen = Set<String>()
        let leaders = settings.suggestableActivities.filter { seen.insert($0.group).inserted }
        return ActivityTargets.paces(activities: leaders,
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
    /// Credited sessions per day, in the order of the week's columns.
    public var creditPerDay: [Double]
    /// A daily target, per column: met, missed, or `nil` for a day that does
    /// not count (off, not worked, still open).
    public var metPerDay: [Bool?]
    /// A weekly target: the amount done. A daily target: the days it was met.
    public var reached: Double
    /// A weekly target: the amount wanted. A daily target: the days that count.
    public var outOf: Int

    public var id: String { key }

    public var isMet: Bool { target != nil && outOf > 0 && reached >= Double(outOf) - 0.01 }

    public var progress: Double { outOf > 0 ? min(1, reached / Double(outOf)) : 0 }

    /// "2 of 3 sessions", "45 of 60 min", "met on 3 of 4 days". Empty without a target.
    public var targetSummary: String {
        guard let target else { return "" }
        switch target.period {
        case .week:
            return target.unit == .minutes ? "\(Int(reached)) of \(outOf) min"
                : "\(Fmt.sessions(reached)) of \(Fmt.count(outOf, "session"))"
        case .day:
            return "met on \(Int(reached)) of \(Fmt.count(outOf, "day"))"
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
        return dayKeys.contains(todayKey) ? state.settings.targets.activities : []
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
        let stored = targets(forWeek: dayKeys, state: state, todayKey: todayKey)
        let todayOpen = state.day(todayKey).map { $0.end == nil } ?? true

        var grouped: [String: [BreakEvent]] = [:]
        // A day from before options kept its target under the exercise's id.
        let targets = stored.map { target -> ActivityTarget in
            var current = target
            current.activity = group(of: target.activity, settings: state.settings)
            return current
        }
        var order: [String] = []
        for target in targets where !order.contains(target.activity) { order.append(target.activity) }
        for event in events {
            let key = group(of: event.exerciseID, settings: state.settings)
            grouped[key, default: []].append(event)
            if !order.contains(key) { order.append(key) }
        }

        let rows = order.map { key -> ActivityMixRow in
            let mine = grouped[key] ?? []
            let target = targets.first { $0.activity == key }
            var reached = 0.0
            var outOf = 0
            var metPerDay: [Bool?] = dayKeys.map { _ in nil }
            if let target {
                switch target.period {
                case .week:
                    reached = amountDone(target, events: mine, dayKeys: keySet, members: Set(mine.map(\.exerciseID)))
                    outOf = target.amount
                case .day:
                    for (index, day) in days.enumerated()
                    where day.hasData && !day.isOff && day.dayKey <= todayKey {
                        let met = amountDone(target, events: mine, dayKeys: [day.dayKey],
                                             members: Set(mine.map(\.exerciseID)))
                            >= Double(target.amount) - 0.01
                        if day.dayKey == todayKey && todayOpen && !met { continue }
                        // A missed day stays missed. It adds no debt to the next.
                        metPerDay[index] = met
                        outOf += 1
                        if met { reached += 1 }
                    }
                }
            }
            // A removed activity keeps the name it was logged with.
            let known = title(for: key, settings: state.settings)
            let title = known == "Activity" ? (mine.first?.displayTitle ?? known) : known
            return ActivityMixRow(key: key, title: title,
                                  symbol: symbol(for: key, settings: state.settings),
                                  sessions: mine.count,
                                  minutes: mine.reduce(0) { $0 + $1.minutes },
                                  perDay: dayKeys.map { day in mine.filter { $0.dayKey == day }.count },
                                  target: target,
                                  creditPerDay: dayKeys.map { day in
                                      mine.filter { $0.dayKey == day }.reduce(0) { $0 + $1.sessionCredit }
                                  },
                                  metPerDay: metPerDay, reached: reached, outOf: outOf)
        }
        // Targets first, in the order they were set; then whatever took the most time.
        let targeted = rows.filter { $0.target != nil }
        let rest = rows.filter { $0.target == nil }
            .sorted { $0.minutes == $1.minutes ? $0.title < $1.title : $0.minutes > $1.minutes }
        return ActivityMix(dayKeys: dayKeys, rows: targeted + rest)
    }
}
