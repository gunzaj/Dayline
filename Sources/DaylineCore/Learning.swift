import Foundation

// Everything here is computed on the Mac from records the app already keeps.
// No model call, no network. Each analysis is a pure function of its inputs so
// `DaylineChecks` can exercise it directly.

// MARK: - Habits

/// What the last few weeks of taken and skipped breaks say about which
/// exercises get done and which hours are usually too busy to break in.
public struct BreakHabits: Equatable, Sendable {
    public struct Tally: Equatable, Sendable {
        public var taken = 0
        /// Skipped with "Not feeling it": a verdict on the exercise.
        public var declined = 0
        /// Skipped with "Busy": a verdict on the moment, not the exercise.
        public var busy = 0

        public init(taken: Int = 0, declined: Int = 0, busy: Int = 0) {
            self.taken = taken
            self.declined = declined
            self.busy = busy
        }

        public var offered: Int { taken + declined + busy }
    }

    /// Fewer answers than this say nothing yet.
    public static let minimumSamples = 5
    public static let avoidedShare = 0.6
    public static let busyShare = 0.5
    public static let windowDays = 28

    public var kinds: [BreakKind: Tally]
    /// Keyed by local hour of day, 0...23.
    public var hours: [Int: Tally]
    /// Keyed by exercise id, so two stretches of the same kind are told apart.
    public var exercises: [String: Tally]

    public init(kinds: [BreakKind: Tally] = [:], hours: [Int: Tally] = [:],
                exercises: [String: Tally] = [:]) {
        self.kinds = kinds
        self.hours = hours
        self.exercises = exercises
    }

    public static let none = BreakHabits()

    public var isEmpty: Bool { kinds.isEmpty && hours.isEmpty && exercises.isEmpty }

    /// How much you like an exercise, 0 to 2, from how often you did it in the
    /// last four weeks. It breaks ties in the rotation; it never makes one
    /// exercise come up twice when another has not had its turn today.
    public func favor(_ exerciseID: String) -> Int {
        guard let tally = exercises[exerciseID] else { return 0 }
        let judged = tally.taken + tally.declined
        guard judged > 0, Double(tally.declined) / Double(judged) < 0.4 else { return 0 }
        if tally.taken >= 8 { return 2 }
        return tally.taken >= 3 ? 1 : 0
    }

    /// An exercise turned down most of the times it was judged on its merits.
    /// "Busy" skips are left out: they say the moment was wrong.
    public func isAvoided(_ kind: BreakKind) -> Bool {
        guard let tally = kinds[kind] else { return false }
        let judged = tally.taken + tally.declined
        guard judged >= Self.minimumSamples else { return false }
        return Double(tally.declined) / Double(judged) >= Self.avoidedShare
    }

    /// An hour in which at least half of the offered breaks were skipped as busy.
    public func isBusyHour(_ hour: Int) -> Bool {
        guard let tally = hours[hour], tally.offered >= Self.minimumSamples else { return false }
        return Double(tally.busy) / Double(tally.offered) >= Self.busyShare
    }

    public func isBusyHour(at date: Date, calendar: Calendar = .current) -> Bool {
        isBusyHour(calendar.component(.hour, from: date))
    }

    /// The same kinds with the avoided ones moved to the back. Stable, so the
    /// engine's own order still decides between everything else, and an
    /// avoided exercise is still offered when nothing else fits.
    public func ordered(_ kinds: [BreakKind]) -> [BreakKind] {
        kinds.filter { !isAvoided($0) } + kinds.filter { isAvoided($0) }
    }

    /// Minutes to wait after a skip. A "busy" skip in an hour that is usually
    /// busy waits for the next hour instead of asking again in twenty minutes.
    public func retryMinutes(after reason: SkipReason, now: Date,
                             calendar: Calendar = .current) -> Int {
        guard reason == .busy else { return 15 }
        guard isBusyHour(at: now, calendar: calendar) else { return 20 }
        let minute = calendar.component(.minute, from: now)
        return max(20, min(45, 60 - minute))
    }

    /// Plain sentences for Settings, so the adaptation is never invisible.
    public func notes() -> [String] {
        var lines: [String] = []
        for kind in BreakKind.allCases where isAvoided(kind) {
            guard let tally = kinds[kind] else { continue }
            let judged = tally.taken + tally.declined
            lines.append("\(kind.title): turned down \(tally.declined) of \(judged) times, so it is now suggested last.")
        }
        let busyHours = (0..<24).filter { isBusyHour($0) }
        for hour in busyHours {
            guard let tally = hours[hour] else { continue }
            lines.append(String(format: "%02d:00–%02d:00: skipped as busy %d of %d times, so breaks are spaced further apart then.",
                                hour, (hour + 1) % 24, tally.busy, tally.offered))
        }
        return lines
    }

    public static func learn(breaks: [BreakEvent], now: Date,
                             windowDays: Int = BreakHabits.windowDays,
                             calendar: Calendar = .current) -> BreakHabits {
        let cutoff = DayKey.make(DayKey.adding(days: -windowDays, to: now, calendar: calendar),
                                 calendar: calendar)
        var habits = BreakHabits()
        for event in breaks where event.dayKey >= cutoff {
            // Lunch has its own rule, a standing call is a calendar suggestion,
            // and a session typed in afterwards was never offered.
            guard event.kind != .lunch, event.sourceEventID == nil, !event.isManual else { continue }
            let moment = event.startedAt ?? event.plannedAt
            guard moment <= now else { continue }
            let hour = calendar.component(.hour, from: moment)
            switch event.outcome {
            case .done:
                guard event.minutes > 0 else { continue }
                habits.kinds[event.kind, default: Tally()].taken += 1
                habits.hours[hour, default: Tally()].taken += 1
                habits.exercises[event.exerciseID, default: Tally()].taken += 1
            case .skipped:
                switch event.skipReason {
                case .notFeelingIt:
                    // A break skipped ahead had no exercise on offer, so it
                    // says something about the hour and nothing about a kind.
                    if event.exerciseID != BreakSkip.exerciseID {
                        habits.kinds[event.kind, default: Tally()].declined += 1
                        habits.exercises[event.exerciseID, default: Tally()].declined += 1
                    }
                    habits.hours[hour, default: Tally()].declined += 1
                case .busy:
                    habits.hours[hour, default: Tally()].busy += 1
                case .alreadyMoved, .ateAtDesk, .unconfirmed, .none:
                    continue
                }
            case .planned, .snoozed:
                continue
            }
        }
        return habits
    }
}

// MARK: - Break effects

/// How stress and Body Battery moved around one kind of break.
public struct BreakEffect: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var sessions: Int
    public var stressBefore: Double
    public var stressAfter: Double
    /// Average change in Body Battery, when both sides had a reading.
    public var batteryDelta: Double?

    public var stressDelta: Double { stressAfter - stressBefore }
}

public struct BreakEffectReport: Equatable, Sendable {
    /// Largest stress drop first.
    public var effects: [BreakEffect]
    /// The same measurement around skipped breaks. Stress falls on its own
    /// after a peak, so this is what a break has to beat.
    public var skipped: BreakEffect?

    public static let empty = BreakEffectReport(effects: [], skipped: nil)

    public var isEmpty: Bool { effects.isEmpty }

    public var headline: String? {
        guard let best = effects.first else { return nil }
        let change = Int(best.stressDelta.rounded())
        var line: String
        if change < 0 {
            line = "\(best.title) lowers your stress by \(-change) points on average, over \(Fmt.count(best.sessions, "session"))."
        } else {
            line = "No break has lowered your stress on average yet. \(best.title) comes closest, at \(BreakEffects.signed(best.stressDelta))."
        }
        if let skipped {
            line += " Around a skipped break it moves by \(BreakEffects.signed(skipped.stressDelta))."
        }
        return line
    }
}

public enum BreakEffects {
    public static let minimumSessions = 3
    /// Readings are taken this long before the start and after the end.
    static let beforeWindow: TimeInterval = 25 * 60
    /// The watch often cannot read stress during movement; give it a moment.
    static let afterDelay: TimeInterval = 5 * 60
    static let afterWindow: TimeInterval = 35 * 60

    public static func signed(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return rounded > 0 ? "+\(rounded)" : "\(rounded)"
    }

    private struct Reading {
        var stressBefore: Double
        var stressAfter: Double
        var batteryDelta: Double?
    }

    private static func mean(_ values: [Int]) -> Double? {
        values.isEmpty ? nil : Double(values.reduce(0, +)) / Double(values.count)
    }

    /// Samples must be sorted by time.
    private static func reading(start: Date, end: Date, samples: [HealthSample]) -> Reading? {
        let before = samples.filter { $0.at >= start.addingTimeInterval(-beforeWindow) && $0.at <= start }
        let after = samples.filter {
            $0.at >= end.addingTimeInterval(afterDelay) && $0.at <= end.addingTimeInterval(afterWindow)
        }
        // Garmin reports a negative value when stress could not be measured.
        guard let stressBefore = mean(before.compactMap(\.stress).filter { $0 > 0 }),
              let stressAfter = mean(after.compactMap(\.stress).filter { $0 > 0 }) else { return nil }
        var batteryDelta: Double?
        if let b = mean(before.compactMap(\.bodyBattery)), let a = mean(after.compactMap(\.bodyBattery)) {
            batteryDelta = a - b
        }
        return Reading(stressBefore: stressBefore, stressAfter: stressAfter, batteryDelta: batteryDelta)
    }

    private static func effect(id: String, title: String, readings: [Reading]) -> BreakEffect {
        let count = Double(max(1, readings.count))
        let batteries = readings.compactMap(\.batteryDelta)
        return BreakEffect(
            id: id, title: title, sessions: readings.count,
            stressBefore: readings.map(\.stressBefore).reduce(0, +) / count,
            stressAfter: readings.map(\.stressAfter).reduce(0, +) / count,
            batteryDelta: batteries.isEmpty ? nil : batteries.reduce(0, +) / Double(batteries.count))
    }

    public static func report(breaks: [BreakEvent], samples: [HealthSample], now: Date,
                              windowDays: Int = 90,
                              calendar: Calendar = .current) -> BreakEffectReport {
        guard !samples.isEmpty else { return .empty }
        let cutoff = DayKey.adding(days: -windowDays, to: now, calendar: calendar)
        let recent = samples.filter { $0.at >= cutoff.addingTimeInterval(-beforeWindow) }
            .sorted { $0.at < $1.at }
        guard !recent.isEmpty else { return .empty }
        // One bucket per local day, plus its neighbours for a break near midnight.
        let byDay = Dictionary(grouping: recent) { DayKey.make($0.at, calendar: calendar) }
        func nearby(_ date: Date) -> [HealthSample] {
            let keys = Set([date.addingTimeInterval(-beforeWindow), date,
                            date.addingTimeInterval(afterWindow)].map { DayKey.make($0, calendar: calendar) })
            return keys.sorted().flatMap { byDay[$0] ?? [] }
        }

        var done: [String: (title: String, readings: [Reading])] = [:]
        var skipped: [Reading] = []
        for event in breaks {
            switch event.outcome {
            case .done:
                guard event.minutes > 0, let start = event.startedAt, let end = event.endedAt,
                      start >= cutoff, end <= now,
                      let reading = reading(start: start, end: end, samples: nearby(start)) else { continue }
                let key = event.kind == .custom ? "custom-" + event.displayTitle : event.kind.rawValue
                done[key, default: (event.displayTitle, [])].readings.append(reading)
            case .skipped:
                guard event.skipReason == .busy || event.skipReason == .notFeelingIt else { continue }
                let moment = event.endedAt ?? event.plannedAt
                guard moment >= cutoff, moment <= now,
                      let reading = reading(start: moment, end: moment, samples: nearby(moment)) else { continue }
                skipped.append(reading)
            case .planned, .snoozed:
                continue
            }
        }

        let effects = done
            .filter { $0.value.readings.count >= minimumSessions }
            .map { effect(id: $0.key, title: $0.value.title, readings: $0.value.readings) }
            .sorted { ($0.stressDelta, $0.id) < ($1.stressDelta, $1.id) }
        let skippedEffect = skipped.count >= minimumSessions
            ? effect(id: "skipped", title: "Skipped break", readings: skipped) : nil
        return BreakEffectReport(effects: effects, skipped: skippedEffect)
    }

    public static func report(state: AppState, now: Date = Date()) -> BreakEffectReport {
        report(breaks: state.breaks, samples: state.healthSamples, now: now)
    }
}

// MARK: - Correlations

/// One "days like this go with days like that" sentence.
public struct Finding: Identifiable, Equatable, Sendable {
    public var id: String
    public var text: String
    /// The gap between the two groups as a share of the scale, for ranking.
    public var strength: Double
    public var daysA: Int
    public var daysB: Int
}

public enum Correlations {
    /// Each side of a comparison needs this many days before it is reported.
    public static let minimumDays = 5

    private struct Comparison {
        var id: String
        /// True puts the day in the first group, false in the second, nil leaves it out.
        var split: (DayMetrics, DailyHealth?) -> Bool?
        var value: (DayMetrics, DailyHealth?) -> Double?
        /// The full range of the value, so gaps on different scales compare.
        var scale: Double
        /// The smallest gap worth a sentence.
        var threshold: Double
        var sentence: (_ a: Double, _ b: Double) -> String
    }

    private static func one(_ value: Double) -> String { String(format: "%.1f", value) }

    /// A driver is compared only among days that name any driver. A day with
    /// a check-in and no driver says nothing about sleep either way, and every
    /// day from before drivers existed would otherwise land on the "no" side.
    private static func driverComparisons() -> [Comparison] {
        MoodDriver.allCases.flatMap { driver -> [Comparison] in
            let split: (DayMetrics, DailyHealth?) -> Bool? = { m, _ in
                m.moodDrivers.isEmpty ? nil : m.moodDrivers.contains(driver)
            }
            let name = driver.label.lowercased()
            return [
                Comparison(
                    id: "driver-\(driver.rawValue)-mood", split: split,
                    value: { m, _ in m.mood.map(Double.init) },
                    scale: 3, threshold: 0.4,
                    sentence: { a, b in
                        "On days you name \(name) as a driver your mood averages \(one(a)) of 4, against \(one(b)) on days you name something else."
                    }),
                Comparison(
                    id: "driver-\(driver.rawValue)-energy", split: split,
                    value: { m, _ in m.energy.map(Double.init) },
                    scale: 3, threshold: 0.4,
                    sentence: { a, b in
                        "On days you name \(name) as a driver your energy averages \(one(a)) of 4, against \(one(b)) on days you name something else."
                    }),
            ]
        }
    }

    private static func comparisons(settings: AppSettings) -> [Comparison] {
        let lunchTarget = settings.lunchTargetMinutes
        return driverComparisons() + [
            Comparison(
                id: "meetings-mood",
                split: { m, _ in m.meetingMinutes >= 240 },
                value: { m, _ in m.mood.map(Double.init) },
                scale: 3, threshold: 0.4,
                sentence: { a, b in
                    "On days with 4+ h of meetings your mood averages \(one(a)) of 4, against \(one(b)) on lighter days."
                }),
            Comparison(
                id: "meetings-energy",
                split: { m, _ in m.meetingMinutes >= 240 },
                value: { m, _ in m.energy.map(Double.init) },
                scale: 3, threshold: 0.4,
                sentence: { a, b in
                    "On days with 4+ h of meetings your energy averages \(one(a)) of 4, against \(one(b)) on lighter days."
                }),
            Comparison(
                id: "sleep-skips",
                split: { _, h in h?.sleepScore.map { $0 < 70 } },
                value: { m, _ in Double(m.breaksSkipped) },
                scale: 6, threshold: 0.7,
                sentence: { a, b in
                    "After a night with a sleep score under 70 you skip \(one(a)) breaks a day, against \(one(b)) after a better night."
                }),
            Comparison(
                id: "sleep-mood",
                split: { _, h in h?.sleepScore.map { $0 < 70 } },
                value: { m, _ in m.mood.map(Double.init) },
                scale: 3, threshold: 0.4,
                sentence: { a, b in
                    "After a night with a sleep score under 70 your mood averages \(one(a)) of 4, against \(one(b)) after a better night."
                }),
            Comparison(
                id: "lunch-energy",
                split: { m, _ in m.lunchMinutes >= lunchTarget },
                value: { m, _ in m.energy.map(Double.init) },
                scale: 3, threshold: 0.4,
                sentence: { a, b in
                    "On days with lunch away from the desk your energy ends at \(one(a)) of 4, against \(one(b)) when you eat at the desk."
                }),
            Comparison(
                id: "breaks-stress",
                split: { m, _ in m.breaksTaken >= 4 },
                value: { m, _ in m.stressAverage.map(Double.init) },
                scale: 100, threshold: 5,
                sentence: { a, b in
                    "On days with 4+ breaks your stress averages \(Int(a.rounded())), against \(Int(b.rounded())) on days with fewer."
                }),
            Comparison(
                id: "breaks-mood",
                split: { m, _ in m.breaksTaken >= 4 },
                value: { m, _ in m.mood.map(Double.init) },
                scale: 3, threshold: 0.4,
                sentence: { a, b in
                    "On days with 4+ breaks your mood averages \(one(a)) of 4, against \(one(b)) on days with fewer."
                }),
            Comparison(
                id: "standing-energy",
                split: { m, _ in m.standingGoalHit },
                value: { m, _ in m.energy.map(Double.init) },
                scale: 3, threshold: 0.4,
                sentence: { a, b in
                    "On days you reach the standing target your energy averages \(one(a)) of 4, against \(one(b)) when you miss it."
                }),
            Comparison(
                id: "seated-mood",
                split: { m, _ in m.longestSeatedMinutes >= 120 },
                value: { m, _ in m.mood.map(Double.init) },
                scale: 3, threshold: 0.4,
                sentence: { a, b in
                    "On days with a seated stretch of 2+ h your mood averages \(one(a)) of 4, against \(one(b)) on days without one."
                }),
        ]
    }

    /// Strongest first. Empty until enough days sit on both sides of a split.
    public static func findings(days: [(metrics: DayMetrics, health: DailyHealth?)],
                                settings: AppSettings, limit: Int = 5) -> [Finding] {
        var results: [Finding] = []
        for comparison in comparisons(settings: settings) {
            var a: [Double] = []
            var b: [Double] = []
            for day in days {
                guard let side = comparison.split(day.metrics, day.health),
                      let value = comparison.value(day.metrics, day.health) else { continue }
                if side { a.append(value) } else { b.append(value) }
            }
            guard a.count >= minimumDays, b.count >= minimumDays else { continue }
            let meanA = a.reduce(0, +) / Double(a.count)
            let meanB = b.reduce(0, +) / Double(b.count)
            let gap = abs(meanA - meanB)
            guard gap >= comparison.threshold else { continue }
            results.append(Finding(id: comparison.id, text: comparison.sentence(meanA, meanB),
                                   strength: gap / comparison.scale,
                                   daysA: a.count, daysB: b.count))
        }
        return Array(results.sorted { ($0.strength, $1.id) > ($1.strength, $0.id) }.prefix(limit))
    }

    public static func findings(state: AppState, now: Date = Date(), windowDays: Int = 90,
                                calendar: Calendar = .current) -> [Finding] {
        let index = Summarizer.Index(state: state)
        var days: [(metrics: DayMetrics, health: DailyHealth?)] = []
        let today = DayKey.startOfDay(now, calendar: calendar)
        // Today is still running: its totals would sit in the wrong group.
        for offset in 1...max(1, windowDays) {
            let date = DayKey.adding(days: -offset, to: today, calendar: calendar)
            let key = DayKey.make(date, calendar: calendar)
            guard index.days[key] != nil else { continue }
            let metrics = Summarizer.metrics(dayKey: key, state: state, index: index)
            guard metrics.hasData, !metrics.isOff else { continue }
            days.append((metrics, index.daily[key]))
        }
        return findings(days: days, settings: state.settings)
    }
}
