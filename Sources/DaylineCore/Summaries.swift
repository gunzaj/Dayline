import Foundation

// MARK: - Goals

public enum GoalKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case standing, breaks, lunch, breathing, reflection

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .standing: return "Standing / walking"
        case .breaks: return "Breaks taken"
        case .lunch: return "Protected lunch"
        case .breathing: return "Breathing sessions"
        case .reflection: return "End-of-day reflection"
        }
    }

    public var shortTitle: String {
        switch self {
        case .standing: return "Standing"
        case .breaks: return "Breaks"
        case .lunch: return "Lunch"
        case .breathing: return "Breathing"
        case .reflection: return "Reflection"
        }
    }

    public var symbol: String {
        switch self {
        case .standing: return "figure.stand"
        case .breaks: return "figure.walk.motion"
        case .lunch: return "fork.knife"
        case .breathing: return "wind"
        case .reflection: return "text.book.closed"
        }
    }

    public func targetLabel(_ targets: DayTargets) -> String {
        switch self {
        case .standing: return Fmt.duration(targets.standingMinutes)
        case .breaks: return "\(targets.breaks)"
        case .lunch: return "\(targets.lunchMinutes)+ min"
        case .breathing: return "\(targets.breathing)"
        case .reflection: return "1"
        }
    }
}

public struct GoalResult: Identifiable, Hashable, Sendable {
    public var goal: GoalKind
    public var hit: Bool
    public var progress: Double

    public var id: String { goal.rawValue }

    public init(goal: GoalKind, hit: Bool, progress: Double) {
        self.goal = goal
        self.hit = hit
        self.progress = max(0, min(1, progress))
    }
}

// MARK: - Day metrics

public struct DayMetrics: Identifiable, Hashable, Sendable {
    public var dayKey: String
    public var date: Date
    public var isWorkday: Bool
    public var isOff: Bool
    public var hasData: Bool

    public var standingMinutes: Int
    public var walkingMinutes: Int
    public var breaksTaken: Int
    public var breaksSkipped: Int
    public var snoozes: Int
    public var breathingCount: Int
    public var lunchMinutes: Int
    public var longestSeatedMinutes: Int
    public var meetingMinutes: Int
    public var longestBackToBackMinutes: Int
    public var stressAverage: Int?
    public var stressMax: Int?
    public var bodyBatteryStart: Int?
    public var bodyBatteryEnd: Int?

    public var checkInCount: Int
    public var hasReflection: Bool
    public var energy: Int?
    public var mood: Int?
    public var quadrant: MoodQuadrant?
    /// The day's mood in a word or two: the check-in's own words, or the
    /// quadrant's short name when it was saved without one.
    public var moodWord: String?
    /// Only the words the person picked. Empty when they picked none.
    public var moodWords: [String] = []
    /// Every driver named in any of the day's check-ins.
    public var moodDrivers: [MoodDriver] = []

    public var goals: [GoalResult]

    public var id: String { dayKey }
    public var goalsHit: Int { goals.filter(\.hit).count }
    public var goalsTotal: Int { goals.count }

    /// Standing and walking are one bucket. `walkingMinutes` remains for
    /// backward-compatible decoding only and is never added again.
    public var movedMinutes: Int { standingMinutes }
    public var meetingHours: Double { Double(meetingMinutes) / 60.0 }

    public func goal(_ kind: GoalKind) -> GoalResult? { goals.first { $0.goal == kind } }

    /// The standing/walking target is the one number that shows up as a plain
    /// stat card on several screens, so keep the hit test in one place.
    public var standingGoalHit: Bool { goal(.standing)?.hit ?? false }
}

public struct Streak: Identifiable, Hashable, Sendable {
    public var goal: GoalKind
    public var current: Int
    public var recent: [Bool]   // oldest → newest, last five workdays

    public var id: String { goal.rawValue }
}

public struct WeekSummary: Sendable {
    public var monday: Date
    public var days: [DayMetrics]
    public var streaks: [Streak]
    public var insights: [Insight]

    /// Days that count toward the week's totals. A one-off weekend session
    /// counts; an explicitly marked day off does not.
    public var workedDays: [DayMetrics] { days.filter { $0.hasData && !$0.isOff } }

    public var moodTrend: [(String, MoodQuadrant?)] {
        days.map { (Fmt.weekdayShort.string(from: $0.date), $0.quadrant) }
    }
}

// MARK: - Summarizer

public enum Summarizer {

    /// One pass over the state, reused when a screen needs many days at once
    /// (the year heat map, streaks and the weekly table).
    public struct Index: Sendable {
        public var days: [String: WorkDay]
        public var breaks: [String: [BreakEvent]]
        public var checkIns: [String: [CheckIn]]
        public var journal: [String: [JournalEntry]]
        public var health: [String: [HealthSample]]
        public var daily: [String: DailyHealth]
        /// Explicitly marked days off. Without this, every streak day called
        /// `isOffDay`, which scanned the whole day list.
        public var offDays: Set<String>

        public init(state: AppState) {
            days = Dictionary(state.days.map { ($0.dayKey, $0) }, uniquingKeysWith: { _, last in last })
            breaks = Dictionary(grouping: state.breaks, by: \.dayKey)
            checkIns = Dictionary(grouping: state.checkIns, by: \.dayKey)
            journal = Dictionary(grouping: state.journal, by: \.dayKey)
            health = Dictionary(grouping: state.healthSamples) { DayKey.make($0.at) }
            daily = Dictionary(state.healthDaily.map { ($0.dayKey, $0) }, uniquingKeysWith: { _, last in last })
            offDays = Set(state.offDays)
        }

        public func recordedWorkday(_ dayKey: String) -> Bool? {
            guard let day = days[dayKey] else { return nil }
            if day.isOff { return false }
            if day.start != nil { return true }
            return nil
        }

        public func isOff(_ dayKey: String) -> Bool {
            offDays.contains(dayKey) || (days[dayKey]?.isOff ?? false)
        }
    }

    // MARK: Day

    public static func metrics(dayKey: String, state: AppState, index: Index? = nil) -> DayMetrics {
        let date = DayKey.date(from: dayKey) ?? Date()
        // With an index, every map is authoritative: a missing key means the
        // day has no record. Falling back to `state.breaks(on:)` here scanned
        // all 38k health samples and every break once per empty day, which is
        // what made the year heat map take 1.25 s.
        let day: WorkDay?
        let checkIns: [CheckIn]
        let entries: [JournalEntry]
        let breaks: [BreakEvent]
        let samples: [HealthSample]
        let daily: DailyHealth?
        if let index {
            day = index.days[dayKey]
            checkIns = (index.checkIns[dayKey] ?? []).sorted { $0.at < $1.at }
            entries = (index.journal[dayKey] ?? []).sorted { $0.at < $1.at }
            breaks = index.breaks[dayKey] ?? []
            samples = (index.health[dayKey] ?? []).sorted { $0.at < $1.at }
            daily = index.daily[dayKey]
        } else {
            day = state.day(dayKey)
            checkIns = state.checkIns(on: dayKey)
            entries = state.journal(on: dayKey)
            breaks = state.breaks(on: dayKey)
            samples = state.healthSamples
                .filter { DayKey.make($0.at) == dayKey }
                .sorted { $0.at < $1.at }
            daily = state.dailyHealth(dayKey)
        }
        // A zero-minute session is not a break. The old credit maths turned a
        // started-and-stopped session into one minute; it would also satisfy a
        // break goal without the person leaving the chair.
        let done = breaks.filter { $0.outcome == .done && $0.kind.countsAsBreak && $0.minutes > 0 }
        let skipped = breaks.filter { $0.outcome == .skipped }
        let snoozes = breaks.filter { $0.outcome == .snoozed }.count
        let targets = day?.targets ?? state.settings.targets
        let reflection = entries.last { $0.kind == .reflection }
        let linkedCheckIn = reflection?.checkInID.flatMap { id in checkIns.first { $0.id == id } }
        let lastCheckIn = linkedCheckIn ?? checkIns.last

        let stresses = samples.compactMap(\.stress)
        let batteries = samples.compactMap(\.bodyBattery)

        let breathing = done.filter { $0.kind == .boxBreathing }.count
        let lunch = max(day?.lunchMinutes ?? 0, done.filter { $0.kind == .lunch }.map(\.minutes).max() ?? 0)
        let isWorkday = (index?.recordedWorkday(dayKey) ?? state.recordedWorkday(dayKey))
            ?? (state.settings.schedule(for: date) != nil)
        let isOff = index?.isOff(dayKey) ?? state.isOffDay(dayKey)
        let hasData = (day?.hasRecordedContent ?? false)
            || !checkIns.isEmpty || !entries.isEmpty || !breaks.isEmpty

        // Meeting load belongs to the stored calendar, not only to days the app
        // happened to be running. Backfilled snapshots are the record; the
        // WorkDay fields are a cache that only today's refresh updates.
        // A stored key, even an empty list, is the answered record for that day.
        // Falling back to the cached WorkDay totals after a calendar was
        // deselected would keep showing meetings the user just excluded.
        let derivedMeetings: (minutes: Int, longest: Int)? = state.calendarSnapshots[dayKey].map { _ in state.events(on: dayKey) }.map { events in
            (minutes: Meetings.minutes(events, in: state.settings.workRange(for: date)),
             longest: events.isEmpty ? 0 : Meetings.longestBackToBack(events))
        }

        let stressAvg = stresses.isEmpty ? daily?.stressAverage : stresses.reduce(0, +) / max(1, stresses.count)
        let stressMax = stresses.max()
        let batteryStart = batteries.first ?? daily?.bodyBatteryWake
        let batteryEnd = batteries.last ?? daily?.bodyBatteryEnd

        let standing = day?.standingMinutes ?? 0
        let standingProgress = targets.standingMinutes > 0 ? Double(standing) / Double(targets.standingMinutes) : 0
        let breaksProgress = targets.breaks > 0 ? Double(done.count) / Double(targets.breaks) : 0
        let lunchProgress = targets.lunchMinutes > 0 ? Double(lunch) / Double(targets.lunchMinutes) : 0
        let breathingProgress = targets.breathing > 0 ? Double(breathing) / Double(targets.breathing) : 0
        let reflectionProgress: Double = reflection == nil ? 0 : 1

        let goals: [GoalResult] = [
            GoalResult(goal: .standing, hit: standing >= targets.standingMinutes, progress: standingProgress),
            GoalResult(goal: .breaks, hit: done.count >= targets.breaks, progress: breaksProgress),
            GoalResult(goal: .lunch, hit: lunch >= targets.lunchMinutes, progress: lunchProgress),
            GoalResult(goal: .breathing, hit: breathing >= targets.breathing, progress: breathingProgress),
            GoalResult(goal: .reflection, hit: reflection != nil, progress: reflectionProgress),
        ]

        return DayMetrics(
            dayKey: dayKey,
            date: date,
            isWorkday: isWorkday,
            isOff: isOff,
            hasData: hasData,
            standingMinutes: day?.standingMinutes ?? 0,
            walkingMinutes: day?.walkingMinutes ?? 0,
            breaksTaken: done.count,
            breaksSkipped: skipped.count,
            snoozes: snoozes,
            breathingCount: breathing,
            lunchMinutes: lunch,
            longestSeatedMinutes: day?.longestSeatedMinutes ?? 0,
            meetingMinutes: derivedMeetings?.minutes ?? day?.meetingMinutes ?? 0,
            longestBackToBackMinutes: derivedMeetings?.longest ?? day?.longestBackToBackMinutes ?? 0,
            stressAverage: stressAvg,
            stressMax: stressMax,
            bodyBatteryStart: batteryStart,
            bodyBatteryEnd: batteryEnd,
            checkInCount: checkIns.count,
            hasReflection: reflection != nil,
            energy: lastCheckIn?.energy,
            mood: lastCheckIn?.mood,
            quadrant: lastCheckIn?.quadrant,
            moodWord: lastCheckIn?.label,
            moodWords: lastCheckIn?.words ?? [],
            moodDrivers: MoodDriver.normalized(checkIns.flatMap(\.drivers)),
            goals: goals
        )
    }

    // MARK: Streaks

    public static func streak(_ goal: GoalKind, state: AppState, today: Date = Date(),
                              calendar: Calendar = .current, limitDays: Int = 365,
                              index: Index? = nil) -> Streak {
        let index = index ?? Index(state: state)
        var count = 0
        var recent: [Bool] = []
        var cursor = DayKey.startOfDay(today, calendar: calendar)
        let cutoff = DayKey.adding(days: -limitDays, to: cursor, calendar: calendar)
        let todayKey = DayKey.make(today, calendar: calendar)
        var isFirstWorkday = true

        while cursor >= cutoff {
            let key = DayKey.make(cursor, calendar: calendar)
            let workday = index.recordedWorkday(key)
                ?? (state.settings.schedule(for: cursor, calendar: calendar) != nil)
            let off = index.isOff(key)
            if workday && !off {
                let metrics = metrics(dayKey: key, state: state, index: index)
                let hit = metrics.goal(goal)?.hit ?? false
                let isToday = key == todayKey
                let dayRunning = index.days[key]?.end == nil && isToday

                if recent.count < 5 { recent.insert(hit, at: 0) }

                if hit {
                    count += 1
                } else if isFirstWorkday && (isToday && dayRunning) {
                    // Today is still open: an unfinished goal does not break the streak.
                } else {
                    break
                }
                isFirstWorkday = false
            }
            cursor = DayKey.adding(days: -1, to: cursor, calendar: calendar)
        }
        return Streak(goal: goal, current: count, recent: recent)
    }

    public static func streaks(state: AppState, today: Date = Date()) -> [Streak] {
        let index = Index(state: state)
        return GoalKind.allCases.map { streak($0, state: state, today: today, index: index) }
    }

    // MARK: Week

    public static func week(containing date: Date, state: AppState, calendar: Calendar = .current) -> WeekSummary {
        let monday = DayKey.monday(of: date, calendar: calendar)
        let index = Index(state: state)
        var days: [DayMetrics] = []
        // The week is the calendar week, but only days the person works (or
        // logged something on) get a column. A Monday–Friday schedule keeps
        // five; a Tuesday–Saturday schedule shows Saturday instead of hiding
        // its data, and a one-off weekend session still appears.
        for offset in 0..<7 {
            let d = DayKey.adding(days: offset, to: monday, calendar: calendar)
            let day = metrics(dayKey: DayKey.make(d, calendar: calendar), state: state, index: index)
            if day.isWorkday || day.hasData {
                days.append(day)
            }
        }
        let weekEnd = DayKey.adding(days: 7, to: monday, calendar: calendar)
        let insights = state.insights.filter { $0.periodStart >= monday && $0.periodStart < weekEnd }
        // A past week shows the streak as it stood then, not today's streak.
        // For the current week, stop at now so future days do not break it.
        let streakDate = min(weekEnd.addingTimeInterval(-1), Date())
        return WeekSummary(monday: monday, days: days,
                           streaks: streaks(state: state, today: streakDate),
                           insights: insights)
    }

    // MARK: Heat map

    public static func heatmap(state: AppState, endingAt: Date = Date(),
                               weeks: Int = 52, calendar: Calendar = .current) -> Heatmap {
        let today = DayKey.startOfDay(endingAt, calendar: calendar)
        let thisMonday = DayKey.monday(of: today, calendar: calendar)
        let firstMonday = DayKey.adding(days: -7 * (weeks - 1), to: thisMonday, calendar: calendar)

        var resultWeeks: [HeatmapWeek] = []
        var allCells: [HeatmapCell] = []
        let index = Index(state: state)

        for w in 0..<weeks {
            let monday = DayKey.adding(days: 7 * w, to: firstMonday, calendar: calendar)
            var cells: [HeatmapCell?] = []
            for d in 0..<7 {
                let date = DayKey.adding(days: d, to: monday, calendar: calendar)
                if date > today {
                    cells.append(nil)
                    continue
                }
                let key = DayKey.make(date, calendar: calendar)
                let metrics = metrics(dayKey: key, state: state, index: index)
                let cell = HeatmapCell(
                    dayKey: key, date: date,
                    // A weekend session or a weekend meeting is real work even
                    // on a Monday–Friday schedule. Only an empty non-workday
                    // looks like a day off.
                    isOff: metrics.isOff || (!metrics.isWorkday && !metrics.hasData
                                             && metrics.meetingMinutes == 0),
                    goals: metrics.goalsHit,
                    quadrant: metrics.quadrant,
                    energy: metrics.energy, mood: metrics.mood,
                    moodWord: metrics.moodWord,
                    standingMinutes: metrics.movedMinutes,
                    breaks: metrics.breaksTaken,
                    meetingMinutes: metrics.meetingMinutes,
                    stress: metrics.stressAverage,
                    hasData: metrics.hasData
                )
                cells.append(cell)
                allCells.append(cell)
            }
            resultWeeks.append(HeatmapWeek(monday: monday, cells: cells))
        }

        let months = resultWeeks.enumerated().compactMap { index, week -> HeatmapMonth? in
            let month = calendar.component(.month, from: week.monday)
            let previous = index > 0 ? calendar.component(.month, from: resultWeeks[index - 1].monday) : -1
            guard month != previous else { return nil }
            return HeatmapMonth(index: index, label: Fmt.monthShort.string(from: week.monday))
        }

        return Heatmap(weeks: resultWeeks, months: months, start: firstMonday, end: today,
                       targets: state.settings.targets, allCells: allCells)
    }
}

// MARK: - Heat map types

public enum HeatmapMetric: String, CaseIterable, Identifiable, Sendable {
    case goals, mood, standing, breaks, meetings, stress

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .goals: return "Goals"
        case .mood: return "Mood"
        case .standing: return "Standing"
        case .breaks: return "Breaks"
        case .meetings: return "Meetings"
        case .stress: return "Stress"
        }
    }

    /// Compact segmented-control label.
    public var shortTitle: String {
        switch self {
        case .goals: return "Goals"
        case .mood: return "Mood"
        case .standing: return "Stand"
        case .breaks: return "Breaks"
        case .meetings: return "Calls"
        case .stress: return "Stress"
        }
    }

    public func lowLabel(targets: DayTargets) -> String {
        switch self {
        case .goals: return "0 goals"
        case .mood: return "Paler = middle"
        case .standing:
            // The ramp scales with the user's own target, so a 45-minute goal
            // is not stuck in the two lightest colours.
            return "under \(Fmt.duration(max(1, targets.standingMinutes / 4)))"
        case .breaks: return "0 to 1"
        case .meetings: return "under 1 h"
        case .stress: return "under 25"
        }
    }

    public func highLabel(targets: DayTargets) -> String {
        switch self {
        case .goals: return "\(GoalKind.allCases.count) goals"
        case .mood: return "Stronger = corner"
        case .standing: return "\(Fmt.duration(targets.standingMinutes)) target"
        case .breaks: return "6+ breaks"
        case .meetings: return "5 h+"
        case .stress: return "50+"
        }
    }

    public var isWarning: Bool { self == .meetings || self == .stress }

    public func level(_ cell: HeatmapCell, targets: DayTargets) -> Int? {
        switch self {
        case .goals:
            guard cell.hasData else { return nil }
            switch cell.goals {
            case 0: return 0
            case 1: return 1
            case 2: return 1
            case 3: return 2
            case 4: return 3
            default: return 4
            }
        case .mood:
            // Mood uses the quadrant grid's own colour, not a level ramp.
            return nil
        case .standing:
            guard cell.hasData else { return nil }
            let target = max(1, targets.standingMinutes)
            let fraction = Double(cell.standingMinutes) / Double(target)
            if fraction < 0.25 { return 0 }
            if fraction < 0.5 { return 1 }
            if fraction < 0.75 { return 2 }
            if fraction < 1 { return 3 }
            return 4
        case .breaks:
            guard cell.hasData else { return nil }
            switch cell.breaks {
            case 0, 1: return 0
            case 2, 3: return 1
            case 4: return 2
            case 5: return 3
            default: return 4
            }
        case .meetings:
            guard cell.hasData || cell.meetingMinutes > 0 else { return nil }
            let h = Double(cell.meetingMinutes) / 60.0
            if h < 1 { return 0 }
            if h < 2 { return 1 }
            if h < 3.5 { return 2 }
            if h < 5 { return 3 }
            return 4
        case .stress:
            guard let stress = cell.stress else { return nil }
            if stress < 25 { return 0 }
            if stress < 32 { return 1 }
            if stress < 40 { return 2 }
            if stress < 50 { return 3 }
            return 4
        }
    }

    public func formatted(_ cell: HeatmapCell) -> String {
        switch self {
        case .goals: return "\(cell.goals) of \(GoalKind.allCases.count) goals"
        case .mood: return cell.quadrant.map { $0.title(word: cell.moodWord) } ?? "No check-in"
        case .standing: return "\(cell.standingMinutes) min standing or walking"
        case .breaks: return "\(Fmt.count(cell.breaks, "break")) taken"
        case .meetings: return String(format: "%.2g h of meetings", Double(cell.meetingMinutes) / 60.0)
        case .stress: return "Average stress \(cell.stress.map(String.init) ?? "—")"
        }
    }
}

public struct HeatmapCell: Identifiable, Hashable, Sendable {
    public var dayKey: String
    public var date: Date
    public var isOff: Bool
    public var goals: Int
    public var quadrant: MoodQuadrant?
    public var energy: Int?
    public var mood: Int?
    public var moodWord: String?
    public var standingMinutes: Int
    public var breaks: Int
    public var meetingMinutes: Int
    public var stress: Int?
    public var hasData: Bool

    public var id: String { dayKey }
}

public struct HeatmapWeek: Identifiable, Sendable {
    public var monday: Date
    public var cells: [HeatmapCell?]
    public var id: Date { monday }
}

public struct HeatmapMonth: Identifiable, Sendable {
    public var index: Int
    public var label: String
    public var id: Int { index }
}

public struct Heatmap: Sendable {
    public var weeks: [HeatmapWeek]
    public var months: [HeatmapMonth]
    public var start: Date
    public var end: Date
    public var targets: DayTargets
    public var allCells: [HeatmapCell]

    public var dataCells: [HeatmapCell] { allCells.filter { $0.hasData && !$0.isOff } }

    public func stats(for metric: HeatmapMetric) -> [(value: String, label: String)] {
        // A day reconstructed from the calendar has meeting data even though
        // the app was not open, so the meeting view must include it.
        let cells = metric == .meetings
            ? allCells.filter { ($0.hasData || $0.meetingMinutes > 0) && !$0.isOff }
            : dataCells
        guard !cells.isEmpty else { return [("—", "No days yet")] }
        let wdNames = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
        func weekdayAverage(_ values: [HeatmapCell], _ value: (HeatmapCell) -> Double) -> (String, Double) {
            var sums = Array(repeating: 0.0, count: 7)
            var counts = Array(repeating: 0, count: 7)
            for c in values {
                let idx = DayKey.mondayIndex(c.date)
                sums[idx] += value(c)
                counts[idx] += 1
            }
            var best = 0
            for i in 0..<7 where counts[i] > 0 {
                if counts[best] == 0 || sums[i] / Double(counts[i]) > sums[best] / Double(counts[best]) { best = i }
            }
            return (wdNames[best], counts[best] > 0 ? sums[best] / Double(counts[best]) : 0)
        }
        func average(_ value: (HeatmapCell) -> Double) -> Double {
            guard !cells.isEmpty else { return 0 }
            return cells.map(value).reduce(0, +) / Double(cells.count)
        }
        func round1(_ v: Double) -> String { String(format: "%.1f", v) }

        switch metric {
        case .goals:
            let avgGoals = average { Double($0.goals) }
            let perfect = cells.filter { $0.goals == 5 }.count
            let (wd, wdv) = weekdayAverage(cells) { Double($0.goals) }
            let low = cells.filter { $0.goals <= 1 }.count
            return [(round1(avgGoals), "goals hit on average, of \(GoalKind.allCases.count)"),
                    ("\(perfect)", "days with all 5 goals"),
                    (wd, "best day, \(round1(wdv)) goals on average"),
                    ("\(low)", "days with 0 or 1 goal")]
        case .mood:
            let withMood = cells.filter { $0.quadrant != nil }
            guard !withMood.isEmpty else { return [("—", "No mood data")] }
            return MoodQuadrant.allCases.map { q in
                let pct = Int((100.0 * Double(withMood.filter { $0.quadrant == q }.count) / Double(withMood.count)).rounded())
                return ("\(pct)%", q.name)
            }
        case .standing:
            let avg = average { Double($0.standingMinutes) }
            let target = cells.filter { $0.standingMinutes >= targets.standingMinutes }.count
            // Split the window into equal thirds so "first" and "last" never
            // overlap, however long the range is.
            let third = end.timeIntervalSince(start) / 3
            let early = cells.filter { $0.date < start.addingTimeInterval(third) }
            let late = cells.filter { $0.date >= end.addingTimeInterval(-third) }
            let earlyAvg = early.isEmpty ? 0 : early.map { Double($0.standingMinutes) }.reduce(0, +) / Double(early.count)
            let lateAvg = late.isEmpty ? 0 : late.map { Double($0.standingMinutes) }.reduce(0, +) / Double(late.count)
            return [("\(Int(avg.rounded())) min", "a day on average"),
                    ("\(target)", "days on the \(Fmt.duration(targets.standingMinutes)) target"),
                    ("\(Int(earlyAvg.rounded())) min", "first third"),
                    ("\(Int(lateAvg.rounded())) min", "last third")]
        case .breaks:
            let avg = average { Double($0.breaks) }
            let target = cells.filter { $0.breaks >= targets.breaks }.count
            var sums = Array(repeating: 0.0, count: 7), counts = Array(repeating: 0, count: 7)
            for c in cells {
                let idx = DayKey.mondayIndex(c.date)
                sums[idx] += Double(c.breaks); counts[idx] += 1
            }
            var fewest = 0
            for i in 0..<7 where counts[i] > 0 {
                if counts[fewest] == 0 || sums[i] / Double(counts[i]) < sums[fewest] / Double(counts[fewest]) { fewest = i }
            }
            let fewestAvg = counts[fewest] > 0 ? sums[fewest] / Double(counts[fewest]) : 0
            return [(round1(avg), "breaks a day on average"),
                    ("\(target)", "days on the \(targets.breaks)-break target"),
                    (wdNames[fewest], "fewest breaks, \(round1(fewestAvg)) on average"),
                    ("\(cells.filter { $0.breaks <= 2 }.count)", "days with 2 or fewer")]
        case .meetings:
            let avg = average { Double($0.meetingMinutes) / 60.0 }
            let (wd, wdv) = weekdayAverage(cells) { Double($0.meetingMinutes) / 60.0 }
            let heavy = cells.filter { $0.meetingMinutes >= 300 }.count
            let light = cells.filter { $0.meetingMinutes < 120 }.count
            return [(String(format: "%.1f h", avg), "of meetings a day"),
                    (wd, "heaviest day, \(String(format: "%.1f", wdv)) h on average"),
                    ("\(heavy)", "days with 5+ h"),
                    ("\(light)", "light days under 2 h")]
        case .stress:
            let withStress = cells.compactMap(\.stress)
            guard !withStress.isEmpty else { return [("—", "No Garmin data")] }
            let avg = withStress.reduce(0, +) / withStress.count
            let (wd, wdv) = weekdayAverage(cells.filter { $0.stress != nil }) { Double($0.stress ?? 0) }
            let heavyMeeting = cells.filter { $0.stress != nil && $0.meetingMinutes >= 300 }
            let lightMeeting = cells.filter { $0.stress != nil && $0.meetingMinutes < 300 }
            _ = heavyMeeting; _ = lightMeeting
            return [("\(avg)", "average workday stress"),
                    (wd, "highest, \(Int(wdv.rounded())) on average"),
                    ("\(cells.filter { ($0.stress ?? 0) >= 50 }.count)", "days averaging 50+"),
                    ("\(cells.filter { ($0.stress ?? 100) < 25 }.count)", "calm days under 25")]
        }
    }

    public func pattern(for metric: HeatmapMetric) -> String {
        let cells = dataCells
        guard !cells.isEmpty else { return "Not enough days yet. Keep the app running for a week and the pattern shows up here." }
        let wdNames = ["Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays", "Sundays"]
        func weekdayAverages(_ value: (HeatmapCell) -> Double) -> (values: [Double], counts: [Int]) {
            var sums = Array(repeating: 0.0, count: 7), counts = Array(repeating: 0, count: 7)
            for c in cells {
                let idx = DayKey.mondayIndex(c.date)
                sums[idx] += value(c); counts[idx] += 1
            }
            return ((0..<7).map { counts[$0] > 0 ? sums[$0] / Double(counts[$0]) : 0 }, counts)
        }
        /// Ignore weekdays with no data. Treating them as 0.0 made a pattern
        /// claim "Sundays have the fewest breaks" when no Sunday was recorded.
        func extreme(_ values: [Double], counts: [Int], max: Bool) -> Int? {
            var best: Int?
            for i in 0..<values.count where counts[i] > 0 {
                guard let current = best else { best = i; continue }
                if (max && values[i] > values[current]) || (!max && values[i] < values[current]) {
                    best = i
                }
            }
            return best
        }
        switch metric {
        case .goals:
            let heavy = cells.filter { $0.meetingMinutes >= 300 }
            let light = cells.filter { $0.meetingMinutes < 300 }
            guard !heavy.isEmpty, !light.isEmpty else { return "Log a few more days to compare meeting-heavy and light days." }
            let ha = Double(heavy.map(\.goals).reduce(0, +)) / Double(heavy.count)
            let la = Double(light.map(\.goals).reduce(0, +)) / Double(light.count)
            return String(format: "On days with 5+ h of meetings you hit %.1f of \(GoalKind.allCases.count) goals, against %.1f on lighter days.", ha, la)
        case .mood:
            let drained = cells.filter { $0.quadrant == .drainedFlat }
            guard !drained.isEmpty else { return "No Drained · flat days in this range." }
            var counts = Array(repeating: 0, count: 7)
            for c in drained { counts[DayKey.mondayIndex(c.date)] += 1 }
            guard let idx = extreme(counts.map(Double.init), counts: counts, max: true) else {
                return "No Drained · flat days in this range."
            }
            return "Drained · flat days cluster on \(wdNames[idx]): \(counts[idx]) of \(drained.count)."
        case .standing:
            let third = end.timeIntervalSince(start) / 3
            let early = cells.filter { $0.date < start.addingTimeInterval(third) }
            let late = cells.filter { $0.date >= end.addingTimeInterval(-third) }
            guard !early.isEmpty, !late.isEmpty else { return "Standing time averages \(Int((Double(cells.map(\.standingMinutes).reduce(0, +)) / Double(cells.count)).rounded())) min a day." }
            let ea = Double(early.map(\.standingMinutes).reduce(0, +)) / Double(early.count)
            let la = Double(late.map(\.standingMinutes).reduce(0, +)) / Double(late.count)
            return "Standing time went from \(Int(ea.rounded())) min a day in the first third to \(Int(la.rounded())) min in the last third."
        case .breaks:
            let (values, counts) = weekdayAverages { Double($0.breaks) }
            guard let idx = extreme(values, counts: counts, max: false) else {
                return "Log a few more days to see which weekday has the fewest breaks."
            }
            return String(format: "%@ have the fewest breaks: %.1f on average.", wdNames[idx].capitalized, values[idx])
        case .meetings:
            let (values, counts) = weekdayAverages { Double($0.meetingMinutes) / 60.0 }
            guard let idx = extreme(values, counts: counts, max: true) else {
                return "Log a few more days to see which weekday is heaviest for meetings."
            }
            return String(format: "%@ are your heaviest meeting day: %.1f h on average.", wdNames[idx].capitalized, values[idx])
        case .stress:
            let heavy = cells.filter { $0.stress != nil && $0.meetingMinutes >= 300 }.compactMap(\.stress)
            let light = cells.filter { $0.stress != nil && $0.meetingMinutes < 300 }.compactMap(\.stress)
            guard !heavy.isEmpty, !light.isEmpty else {
                let stressed = cells.filter { $0.stress != nil }
                guard !stressed.isEmpty else { return "Not enough stress data yet." }
                // Only weekdays with a reading may win; a nil-stress day is
                // not a zero-stress day.
                var sums = Array(repeating: 0.0, count: 7)
                var present = Array(repeating: 0, count: 7)
                for c in stressed {
                    let idx = DayKey.mondayIndex(c.date)
                    sums[idx] += Double(c.stress ?? 0); present[idx] += 1
                }
                // Compare averages, not totals: a weekday with more readings
                // would otherwise win just by having more samples.
                let averages = (0..<7).map { present[$0] > 0 ? sums[$0] / Double(present[$0]) : 0 }
                guard let idx = extreme(averages, counts: present, max: true) else {
                    return "Not enough stress data yet."
                }
                let average = averages[idx]
                return String(format: "Stress is highest on %@, averaging %.0f.", wdNames[idx], average)
            }
            let ha = heavy.reduce(0, +) / heavy.count
            let la = light.reduce(0, +) / light.count
            return "Stress averages \(ha) on days with 5+ h of meetings, against \(la) on lighter days."
        }
    }
}
