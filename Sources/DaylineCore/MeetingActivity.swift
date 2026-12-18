import Foundation

// Where each meeting is taken: at the standing desk, on the walking pad, or
// sitting. Every call is a chance to move, so with "Move during calls" on,
// each one gets a suggestion. What the user did in earlier meetings decides
// which one; the rules and the shape of the meeting fill in the rest.

/// How many people a meeting has besides you. A 1:1 is a walking call, a
/// room full of people is more often a standing one.
public enum MeetingShape: String, Codable, CaseIterable, Sendable {
    case oneOnOne, small, large

    public static func of(_ event: CalendarEvent) -> MeetingShape {
        let others = Meetings.otherParticipants(event)
        if others <= 1 { return .oneOnOne }
        return others <= 4 ? .small : .large
    }

    public var title: String {
        switch self {
        case .oneOnOne: return "1:1s"
        case .small: return "small calls"
        case .large: return "large meetings"
        }
    }
}

/// Why a meeting carries the suggestion it does, for the plan row.
public enum MeetingActivitySource: Hashable, Sendable {
    /// Picked by hand for this occurrence.
    case choice
    /// "Always" for meetings with this title.
    case remembered
    /// What you did in this meeting before, over this many occurrences.
    case learned(Int)
    /// A standing rule matched.
    case rule(StandingRule)
    /// What you usually do in meetings of this shape, over this many.
    case usual(MeetingShape, Int)
    /// Every call is a chance to move.
    case byDefault(MeetingShape)

    public var note: String {
        switch self {
        case .choice: return "Your choice for today"
        case .remembered: return "Always, for this meeting"
        case .learned(let count):
            return count == 1 ? "What you did last time" : "What you usually do here, \(count) times"
        case .rule(let rule): return "Rule · \(rule.summary)"
        case .usual(let shape, let count): return "What you do in \(shape.title), \(count) times"
        case .byDefault(let shape):
            return shape == .large ? "Every call is a chance to stand" : "Every call is a chance to walk"
        }
    }

    public var isHandPicked: Bool {
        switch self {
        case .choice, .remembered: return true
        default: return false
        }
    }
}

/// Where one meeting is suggested to be taken, and why.
public struct MeetingActivity: Hashable, Sendable {
    public var target: StandingTarget
    public var source: MeetingActivitySource

    public init(target: StandingTarget, source: MeetingActivitySource) {
        self.target = target
        self.source = source
    }

    public var rule: StandingRule? {
        if case .rule(let rule) = source { return rule }
        return nil
    }
}

// MARK: - Learning

/// What earlier meetings say about where each kind of meeting is taken.
/// Computed from the record the app already keeps: sessions started for a
/// call or run alongside one, choices made in the plan, and calls dismissed
/// with "Not this one".
public struct MeetingHabits: Equatable, Sendable {
    public struct Votes: Equatable, Sendable {
        public var desk = 0.0
        public var pad = 0.0
        public var sitting = 0.0
        /// Meetings that voted.
        public var count = 0
        public var last: StandingChoice?
        public var lastAt: Date?

        public init() {}

        mutating func add(_ choice: StandingChoice, weight: Double, at date: Date) {
            switch choice {
            case .desk: desk += weight
            case .pad: pad += weight
            case .sitting: sitting += weight
            }
            count += 1
            if lastAt.map({ date >= $0 }) ?? true {
                last = choice
                lastAt = date
            }
        }

        /// The choice with the most weight. A tie goes to the latest.
        public var winner: StandingChoice? {
            guard count > 0 else { return nil }
            let scores: [(StandingChoice, Double)] = [(.pad, pad), (.desk, desk), (.sitting, sitting)]
            let best = scores.map(\.1).max() ?? 0
            guard best > 0 else { return nil }
            let leaders = scores.filter { $0.1 == best }.map(\.0)
            if leaders.count > 1, let last, leaders.contains(last) { return last }
            return leaders.first
        }
    }

    public static let windowDays = 56
    /// A shape needs this many meetings before it says anything.
    public static let shapeMinimum = 3
    /// A session counts for a meeting when it covers this much of it.
    static let overlapMinutes = 15

    public var byTitle: [String: Votes]
    public var byShape: [MeetingShape: Votes]
    /// "Always" choices, by title key. They outrank everything but a choice
    /// for the occurrence.
    public var remembered: [String: StandingChoice]

    public init(byTitle: [String: Votes] = [:], byShape: [MeetingShape: Votes] = [:],
                remembered: [String: StandingChoice] = [:]) {
        self.byTitle = byTitle
        self.byShape = byShape
        self.remembered = remembered
    }

    public static let none = MeetingHabits()

    /// Letters and digits only, lowercased, so "Gunther ☎️ Denis" and
    /// "gunther / denis" are the same meeting and the emoji does not matter.
    public static func titleKey(_ title: String) -> String {
        let folded = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        // Letters and digits by their Unicode properties: the character sets
        // count marks such as the emoji variation selector as letters.
        let words = folded.unicodeScalars
            .split { !($0.properties.isAlphabetic || $0.properties.numericType != nil) }
            .map { String(String.UnicodeScalarView($0)) }
        return words.joined(separator: " ")
    }

    /// What this meeting's own history says. Nothing for a meeting never seen.
    public func learned(for event: CalendarEvent) -> (choice: StandingChoice, count: Int)? {
        guard let votes = byTitle[Self.titleKey(event.title)], let winner = votes.winner else { return nil }
        return (winner, votes.count)
    }

    /// What meetings of the same shape say, once there are enough of them.
    public func usual(for shape: MeetingShape) -> (choice: StandingChoice, count: Int)? {
        guard let votes = byShape[shape], votes.count >= Self.shapeMinimum,
              let winner = votes.winner else { return nil }
        return (winner, votes.count)
    }

    /// `snapshots` are the stored calendars by day key. A session started for
    /// a call, or one that ran alongside it, says where it was taken. A choice
    /// made in the plan says it more firmly. "Not this one" says sitting.
    public static func learn(breaks: [BreakEvent], snapshots: [String: [CalendarEvent]],
                             overrides: [String: StandingOverride] = [:],
                             dismissed: Set<String> = [],
                             remembered: [String: StandingChoice] = [:],
                             now: Date, windowDays: Int = MeetingHabits.windowDays,
                             calendar: Calendar = .current) -> MeetingHabits {
        var habits = MeetingHabits(remembered: remembered)
        let cutoff = DayKey.make(DayKey.adding(days: -windowDays, to: now, calendar: calendar),
                                 calendar: calendar)
        let today = DayKey.make(now, calendar: calendar)
        let moving = Dictionary(grouping: breaks.filter { event in
            guard event.dayKey >= cutoff, event.outcome == .done, event.minutes >= 5,
                  event.startedAt != nil else { return false }
            return event.kind == .walkingPad || event.kind == .standingBlock
        }, by: \.dayKey)

        for (key, events) in snapshots where key >= cutoff && key <= today {
            let sessions = moving[key] ?? []
            for event in events where Meetings.isMeetingCandidate(event) && event.end <= now {
                var vote: (StandingChoice, Double)?
                if let override = overrides[event.id] {
                    vote = (override.choice, 3)
                } else if let session = sessions.first(where: { $0.sourceEventID == event.id })
                            ?? sessions.first(where: { covers($0, event) }) {
                    vote = (session.kind == .walkingPad ? .pad : .desk, 2)
                } else if dismissed.contains(event.id) {
                    vote = (.sitting, 1)
                }
                guard let (choice, weight) = vote else { continue }
                habits.byTitle[titleKey(event.title), default: Votes()]
                    .add(choice, weight: weight, at: event.start)
                habits.byShape[MeetingShape.of(event), default: Votes()]
                    .add(choice, weight: weight, at: event.start)
            }
        }
        return habits
    }

    /// True when the session ran through enough of the meeting to say where
    /// it was taken.
    static func covers(_ session: BreakEvent, _ event: CalendarEvent) -> Bool {
        guard let start = session.startedAt else { return false }
        let end = session.endedAt ?? start.adding(minutes: session.minutes)
        guard end > start, let shared = TimeRange(start: start, end: end).intersection(event.range) else {
            return false
        }
        return shared.minutes >= min(overlapMinutes, max(5, event.minutes / 2))
    }
}

// MARK: - Choosing

/// Everything beyond the rules that decides where a meeting is taken.
public struct MeetingContext: Equatable, Sendable {
    public var habits: MeetingHabits
    /// Suggest standing or walking for every call no rule or habit says
    /// otherwise about.
    public var moveByDefault: Bool
    public var deskEnabled: Bool
    public var padEnabled: Bool
    /// Calls shorter than this are left alone by default.
    public var minimumMinutes: Int

    public init(habits: MeetingHabits = .none, moveByDefault: Bool = true,
                deskEnabled: Bool = true, padEnabled: Bool = true, minimumMinutes: Int = 10) {
        self.habits = habits
        self.moveByDefault = moveByDefault
        self.deskEnabled = deskEnabled
        self.padEnabled = padEnabled
        self.minimumMinutes = minimumMinutes
    }

    public init(settings: AppSettings, habits: MeetingHabits) {
        self.init(habits: habits, moveByDefault: settings.moveDuringCalls,
                  deskEnabled: settings.callOption(.standing) != nil,
                  padEnabled: settings.callOption(.walking) != nil)
    }

    /// The same target on equipment that is switched on, or nothing.
    func available(_ target: StandingTarget) -> StandingTarget? {
        switch target {
        case .pad: return padEnabled ? .pad : (deskEnabled ? .desk : nil)
        case .desk: return deskEnabled ? .desk : (padEnabled ? .pad : nil)
        case .either: return deskEnabled || padEnabled ? .either : nil
        }
    }

    func available(_ choice: StandingChoice) -> StandingTarget? {
        choice.target.flatMap(available)
    }
}

extension Planner {
    /// Where one meeting is suggested to be taken. Without a context only the
    /// rules and the occurrence's own choice count, as before. With one, in
    /// this order: the choice for this occurrence, an "Always" for the title,
    /// an exclude rule, what you did in this meeting before, an include rule,
    /// what you do in meetings of this shape, and the default for its shape.
    public static func meetingActivity(for event: CalendarEvent, rules: [StandingRule],
                                       choices: [String: StandingChoice] = [:],
                                       context: MeetingContext?) -> MeetingActivity? {
        guard event.blocksTime else { return nil }
        if let choice = choices[event.id] {
            guard let target = choice.target else { return nil }
            return MeetingActivity(target: target, source: .choice)
        }
        let ruled = standingSuggestion(for: event, rules: rules)
        guard let context else {
            return ruled.map { MeetingActivity(target: $0.target, source: .rule($0.rule)) }
        }
        let key = MeetingHabits.titleKey(event.title)
        if let always = context.habits.remembered[key] {
            return context.available(always).map { MeetingActivity(target: $0, source: .remembered) }
        }
        if rules.contains(where: { $0.isExclude && $0.matches(event) }) { return nil }
        if let learned = context.habits.learned(for: event) {
            return context.available(learned.choice)
                .map { MeetingActivity(target: $0, source: .learned(learned.count)) }
        }
        let shape = MeetingShape.of(event)
        let usual = context.habits.usual(for: shape)
        if let ruled {
            var target = ruled.target
            // "Either" is settled by what you usually do, when that is known.
            if target == .either, let usual, let picked = usual.choice.target { target = picked }
            return context.available(target).map { MeetingActivity(target: $0, source: .rule(ruled.rule)) }
        }
        guard context.moveByDefault, Meetings.isMeetingCandidate(event),
              event.minutes >= context.minimumMinutes else { return nil }
        if let usual {
            return context.available(usual.choice)
                .map { MeetingActivity(target: $0, source: .usual(shape, usual.count)) }
        }
        let fallback: StandingTarget = shape == .large ? .desk : .pad
        return context.available(fallback).map { MeetingActivity(target: $0, source: .byDefault(shape)) }
    }
}
