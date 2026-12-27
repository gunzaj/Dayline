import Foundation

// One scorer for the menu and the forecast. Everything that fits the moment
// gets one score out of 100, in four parts, and says why in two short facts.
// Pure: the engine, the forecast and the checks all call the same function.

// MARK: - Moment

/// The moment a break is picked for: when, where I am, and the time I have.
public struct BreakMoment: Hashable, Sendable {
    public enum Situation: String, Hashable, Sendable {
        /// A free gap.
        case free
        /// A 1:1 or a small call: only "any call" activities.
        case cameraOn
        /// A large meeting, or one I marked: "camera off" and "any call".
        case cameraOff

        public var isCall: Bool { self != .free }
    }

    public var at: Date
    public var situation: Situation
    /// Until the next meeting, at most `longestFree`, or what is left of the call.
    public var minutes: Int
    public var isMorning: Bool
    /// The call this moment is in.
    public var eventID: String?
    public var callTitle: String?

    /// However long the gap, a break is offered at most this much of it.
    public static let longestFree = 20

    public init(at: Date, situation: Situation = .free, minutes: Int, isMorning: Bool,
                eventID: String? = nil, callTitle: String? = nil) {
        self.at = at
        self.situation = situation
        self.minutes = max(0, minutes)
        self.isMorning = isMorning
        self.eventID = eventID
        self.callTitle = callTitle
    }

    public static func isMorning(_ date: Date, calendar: Calendar = .current) -> Bool {
        calendar.component(.hour, from: date) < 12
    }

    /// A free moment with `room` minutes until the next meeting.
    public static func free(at date: Date, room: Int, calendar: Calendar = .current) -> BreakMoment {
        BreakMoment(at: date, situation: .free, minutes: min(longestFree, max(0, room)),
                    isMorning: isMorning(date, calendar: calendar))
    }

    /// A moment inside a call, from `date` to its end.
    public static func call(_ event: CalendarEvent, at date: Date, cameraOff: Set<String> = [],
                            calendar: Calendar = .current) -> BreakMoment {
        let from = max(date, event.start)
        return BreakMoment(at: from,
                           situation: CameraRule.isCameraOn(event, cameraOff: cameraOff) ? .cameraOn : .cameraOff,
                           minutes: TimeRange.minutesBetween(from, event.end),
                           isMorning: isMorning(from, calendar: calendar),
                           eventID: event.id, callTitle: event.title)
    }

    /// "Free, 20 min", "Roadmap planning, camera off".
    public var label: String {
        switch situation {
        case .free: return "Free, \(minutes) min"
        case .cameraOn: return "\(callTitle ?? "Call"), camera on"
        case .cameraOff: return "\(callTitle ?? "Call"), camera off"
        }
    }
}

/// 1:1s and small calls count as camera on, large meetings as camera off.
/// "Camera off in This Meeting" overrides that for a title.
public enum CameraRule {
    public static func isCameraOn(_ event: CalendarEvent, cameraOff: Set<String> = []) -> Bool {
        if cameraOff.contains(MeetingHabits.titleKey(event.title)) { return false }
        return MeetingShape.of(event) != .large
    }
}

// MARK: - Offers and "You take it"

/// What one break moment showed and what was started from it. Saved, and
/// pruned after four weeks.
public struct BreakOffer: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var at: Date
    public var dayKey: String
    /// Activity ids in the order they were shown.
    public var shown: [String]
    /// The one that was started, or `nil` when the break was skipped.
    public var started: String?

    public init(id: String = IDGen.make("offer"), at: Date, dayKey: String, shown: [String],
                started: String?) {
        self.id = id
        self.at = at
        self.dayKey = dayKey
        self.shown = shown
        self.started = started
    }

    public static let windowDays = 28

    public static func pruned(_ offers: [BreakOffer], now: Date,
                              calendar: Calendar = .current) -> [BreakOffer] {
        let cutoff = DayKey.adding(days: -windowDays, to: now, calendar: calendar)
        return offers.filter { $0.at >= cutoff }
    }
}

/// How often I start each activity when it is shown, morning and afternoon
/// separately, over the last four weeks.
public struct TakeRates: Equatable, Sendable {
    public struct Tally: Equatable, Sendable {
        public var shows = 0
        public var starts = 0
        public init(shows: Int = 0, starts: Int = 0) {
            self.shows = shows
            self.starts = starts
        }
    }

    /// Until an activity has been shown this often it counts as 50%.
    public static let minimumShows = 5
    public static let unknown = 0.5

    public var morning: [String: Tally]
    public var afternoon: [String: Tally]

    public init(morning: [String: Tally] = [:], afternoon: [String: Tally] = [:]) {
        self.morning = morning
        self.afternoon = afternoon
    }

    public static let none = TakeRates()

    public func tally(_ activityID: String, morning isMorning: Bool) -> Tally {
        (isMorning ? morning : afternoon)[activityID] ?? Tally()
    }

    public func rate(_ activityID: String, morning isMorning: Bool) -> Double {
        let tally = tally(activityID, morning: isMorning)
        guard tally.shows >= Self.minimumShows else { return Self.unknown }
        return min(1, Double(tally.starts) / Double(tally.shows))
    }

    /// A start counts as a show for every suggestion I passed on the way to
    /// it. A skipped break counts as a show without a start for the first
    /// one only. "Later" records nothing: it is about the moment.
    public static func learn(offers: [BreakOffer], now: Date,
                             calendar: Calendar = .current) -> TakeRates {
        var rates = TakeRates()
        func add(_ id: String, morning: Bool, started: Bool) {
            var tally = rates.tally(id, morning: morning)
            tally.shows += 1
            if started { tally.starts += 1 }
            if morning { rates.morning[id] = tally } else { rates.afternoon[id] = tally }
        }
        for offer in BreakOffer.pruned(offers, now: now, calendar: calendar) where offer.at <= now {
            let morning = BreakMoment.isMorning(offer.at, calendar: calendar)
            if let started = offer.started {
                for id in Set(offer.shown).union([started]) {
                    add(id, morning: morning, started: id == started)
                }
            } else if let first = offer.shown.first {
                add(first, morning: morning, started: false)
            }
        }
        return rates
    }
}

// MARK: - Score

/// What the measurements say about this moment.
public struct ScoreHealth: Equatable, Sendable {
    public var stressHigh: Bool
    /// Low Body Battery or short sleep.
    public var lowEnergy: Bool

    public init(stressHigh: Bool = false, lowEnergy: Bool = false) {
        self.stressHigh = stressHigh
        self.lowEnergy = lowEnergy
    }

    public static let normal = ScoreHealth()

    public init(_ health: HealthSnapshot, settings: AppSettings) {
        stressHigh = health.stress.map { $0 >= settings.garmin.stressHigh } ?? false
        lowEnergy = BreakEngine.lowEnergyReason(settings: settings, health: health) != nil
    }
}

/// One activity scored for one moment.
public struct Scored: Identifiable, Hashable, Sendable {
    public var activity: Activity
    public var pace: ActivityPace
    /// Set when a filter removed it: the sentence for the "why not" list.
    public var filter: String?
    /// 0 to 40. How far behind its count it is. 0 when met.
    public var due: Double
    /// 0 to 25. How well it suits the moment.
    public var fit: Double
    /// 0 to 15. How long since its last session today.
    public var fresh: Double
    /// 0 to 20. How often I start it when it is shown.
    public var take: Double
    /// The two strongest parts, as two short facts.
    public var why: String
    /// The weakest part, for the list under the top three.
    public var heldBackBy: String
    /// The forecast said its daily count would be missed, so habit does not
    /// hold it back today.
    public var isBoosted: Bool
    /// The other ways of doing the same activity that fit this moment too.
    public var alternatives: [Scored] = []

    public var id: String { activity.id }
    public var total: Int { Int((due + fit + fresh + take).rounded()) }
    public var fits: Bool { filter == nil }
    /// How long the session takes.
    public var minutes: Int { activity.sessionMinutes }

    /// "3 × 10 reps · about 3 min", "10 min".
    public var amountLine: String {
        activity.measure == .reps ? "\(activity.dose) · about \(minutes) min" : activity.dose
    }

    /// One line for the list under the top three.
    public var restLine: String {
        if let filter { return filter }
        return "Fits. Held back by: " + heldBackBy.prefix(1).lowercased() + heldBackBy.dropFirst()
    }

    /// Due, fits now, fresh and you take it, in the order the bar draws them.
    public var parts: [Double] { [due, fit, fresh, take] }

    /// "Due 30, Fits now 12, Fresh 5, You take it 10". The whole numbers add
    /// up to `total`.
    public var partsLine: String {
        zip(ScoreBarLayout.names, ScoreBarLayout.rounded(parts))
            .map { "\($0) \($1)" }
            .joined(separator: ", ")
    }

    /// The score bar's tooltip: "Score 57 / 100: Due 30, Fits now 12, …".
    public var breakdown: String { "Score \(total) / 100: \(partsLine)" }
}

/// How a score bar draws the four parts of a score. The bar stands for 100
/// points, so its empty tail is the score that was not earned.
public enum ScoreBarLayout {
    /// The legend's words for the four parts, in the bar's order.
    public static let names = ["Due", "Fits now", "Fresh", "You take it"]

    public struct Segment: Equatable, Sendable {
        /// Which part: 0 due, 1 fits now, 2 fresh, 3 you take it.
        public var part: Int
        public var x: Double
        public var width: Double
    }

    /// Where each part sits on a bar `width` wide. A part keeps its place on
    /// the 100-point scale, so the bar still ends at the score. One that
    /// earned nothing takes no room, and one that follows another gives up
    /// `gap` at its start, so two colours never touch. Nothing runs past the
    /// end of the bar, whatever the parts add up to.
    public static func segments(_ parts: [Double], width: Double, gap: Double = 1) -> [Segment] {
        guard width > 0 else { return [] }
        let unit = width / 100
        var segments: [Segment] = []
        var start = 0.0
        for (index, part) in parts.enumerated() {
            let end = min(width, start + max(0, part) * unit)
            let x = segments.isEmpty ? start : min(end, start + gap)
            if end - x > 0 {
                segments.append(Segment(part: index, x: x, width: end - x))
            }
            start = end
        }
        return segments
    }

    /// The parts as whole numbers that add up to the rounded total. Each is
    /// rounded down, and the points left go to the largest remainders, so
    /// 10.5 and 10.5 show as 11 and 10 under a score of 21, not 11 and 11.
    public static func rounded(_ parts: [Double]) -> [Int] {
        let clamped = parts.map { max(0, $0) }
        var whole = clamped.map { Int($0.rounded(.down)) }
        let target = Int(clamped.reduce(0, +).rounded())
        let left = min(whole.count, max(0, target - whole.reduce(0, +)))
        // The larger remainder first; on a tie, the part drawn first.
        let byRemainder = clamped.indices.sorted {
            let a = clamped[$0] - Double(whole[$0]), b = clamped[$1] - Double(whole[$1])
            return a != b ? a > b : $0 < $1
        }
        for index in byRemainder.prefix(left) { whole[index] += 1 }
        return whole
    }
}

public enum Scorer {
    public static let dueRange = 40.0
    public static let fitRange = 25.0
    public static let freshRange = 15.0
    public static let takeRange = 20.0

    /// `history` is where the activity stands against its count at this
    /// moment and when it was last done today. `learned` is the share of
    /// shows I start it, 0 to 1. `boost` sets "You take it" to full: the
    /// forecast said the daily count would be missed otherwise.
    public static func score(_ activity: Activity, moment: BreakMoment, pace: ActivityPace,
                             lastDoneToday: Date?, health: ScoreHealth = .normal,
                             learned: Double = TakeRates.unknown, boost: Bool = false) -> Scored {
        let length = activity.sessionMinutes
        let inCall = moment.situation.isCall

        // What gets filtered out first.
        var filter: String?
        if length > moment.minutes {
            filter = "Takes \(length) min, you have \(moment.minutes)"
        } else if inCall, activity.place != .desk {
            filter = "Needs you \(activity.place.sentence)"
        } else if moment.situation == .cameraOn, activity.calls != .anyCall {
            filter = "Not with the camera on"
        } else if moment.situation == .cameraOff, activity.calls == .no {
            filter = "Not during a call"
        }

        // Due.
        var due = 0.0
        var dueText: String
        if pace.isMet {
            dueText = "Target met, \(pace.summary)"
        } else {
            due = dueRange * clamp((pace.behind + 1) / 2, 0, 1)
            dueText = (pace.isDue ? "Due: " : "On pace: ") + pace.summary
        }
        if health.stressHigh, activity.kind == .boxBreathing {
            due = dueRange
            dueText = "Stress is high"
        }

        // Fits now.
        var fit = inCall ? 20.0 : 12.0
        var fitText = inCall ? "Works in this call" : "Fits your \(moment.minutes) min"
        if activity.bestTime != .any {
            if (activity.bestTime == .morning) == moment.isMorning {
                fit += 5
                if !inCall { fitText = "Your preferred time of day" }
            } else {
                fit -= 6
            }
        }
        // It uses the time, instead of two minutes in a quarter of an hour.
        if Double(length) >= Double(min(moment.minutes, 15)) * 0.3 { fit += 3 }
        if health.stressHigh, activity.effort == .hard {
            fit -= 8
            fitText = "Hard while stress is high"
        }
        if health.lowEnergy {
            if activity.effort == .hard {
                fit -= 12
                fitText = "Hard on a low-energy day"
            } else if activity.effort == .light {
                fit += 4
                fitText = "Easy on a low-energy day"
            }
        }
        fit = clamp(fit, 0, fitRange)

        // Fresh.
        let fresh: Double
        let freshText: String
        if let lastDoneToday {
            let minutesSince = max(0, moment.at.timeIntervalSince(lastDoneToday) / 60)
            fresh = min(freshRange, minutesSince / 12)
            freshText = "Last done at \(Fmt.time.string(from: lastDoneToday))"
        } else {
            fresh = freshRange
            freshText = "Not done yet today"
        }

        // You take it.
        let share = clamp(learned, 0, 1)
        var take = share * takeRange
        var takeText = "You take it \(Int((share * 100).rounded()))% of the time "
            + (moment.isMorning ? "before noon" : "after noon")
        let boosted = boost && !pace.isMet
        if boosted {
            take = takeRange
            dueText = "Would be missed today otherwise"
            takeText = "Your habit does not hold it back today"
        }

        // The card says why in two short facts, from the two strongest
        // parts. "Not done yet today" is true of most things in the morning,
        // so for a daily count it is never one of the two.
        let silentFresh = lastDoneToday == nil && activity.period == .day
        let parts: [(Double, String)] = [
            (boosted ? 2 : due / dueRange, dueText),
            (fit / fitRange, fitText),
            (silentFresh ? -1 : fresh / freshRange, freshText),
            (take / takeRange, takeText),
        ]
        let ranked = parts.enumerated().sorted {
            $0.element.0 == $1.element.0 ? $0.offset < $1.offset : $0.element.0 > $1.element.0
        }.map(\.element)
        let why = ranked.prefix(2).map(\.1).joined(separator: " · ")
        let lowest = ranked.last { $0.0 >= 0 }?.1 ?? ranked[ranked.count - 1].1

        return Scored(activity: activity, pace: pace, filter: filter, due: due, fit: fit,
                      fresh: fresh, take: take, why: why, heldBackBy: lowest, isBoosted: boosted)
    }

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        max(low, min(high, value))
    }
}

// MARK: - Menu

/// Everything scored for one moment: what fits, best first, and what a
/// filter removed.
public struct BreakMenu: Equatable, Sendable {
    /// How many the in-call list shows. It never prompts, so it can offer a
    /// few; a due break suggests one.
    public static let callCount = 3

    public var moment: BreakMoment
    /// Everything that fits, best first.
    public var cards: [Scored]
    /// What a filter removed, with the reason.
    public var out: [Scored]

    public var best: Scored? { cards.first }
    public var isEmpty: Bool { cards.isEmpty }
    /// The suggestion after `index` presses of "Something Else". It wraps, so
    /// the best fit comes round again.
    public func suggestion(_ index: Int) -> Scored? {
        cards.isEmpty ? nil : cards[max(0, index) % cards.count]
    }

    /// Everything but the best fit: what fits with the part holding it back,
    /// then what a filter removed.
    public var rest: [Scored] { Array(cards.dropFirst()) + out }

    /// The ids shown after `index` presses of "Something Else", in order.
    public func shown(through index: Int) -> [String] {
        cards.prefix(max(0, index) + 1).map(\.id)
    }

    /// The cards of the in-call list.
    public var callCards: [Scored] { Array(cards.prefix(Self.callCount)) }

    /// A card or one of its alternatives, by the option's id.
    public func option(_ id: String) -> Scored? {
        for card in cards {
            if card.id == id { return card }
            if let alternative = card.alternatives.first(where: { $0.id == id }) { return alternative }
        }
        return nil
    }

    public static let nothingFits = "Nothing you set up fits this moment."
}

/// Everything the scorer reads besides the moment. The engine and the
/// forecast are handed the same one, so the menu and the forecast agree.
public struct ScoreInputs: Equatable, Sendable {
    /// This week's record. Other days are ignored.
    public var events: [BreakEvent]
    public var offDays: Set<String>
    public var rates: TakeRates
    /// Activities, by group, the forecast said would miss their daily count.
    public var boost: Set<String>
    /// Title keys of meetings marked "Camera off in This Meeting".
    public var cameraOff: Set<String>
    /// What I did in each meeting before, for walking and standing in calls.
    public var meetings: MeetingHabits

    public init(events: [BreakEvent] = [], offDays: Set<String> = [], rates: TakeRates = .none,
                boost: Set<String> = [], cameraOff: Set<String> = [],
                meetings: MeetingHabits = .none) {
        self.events = events
        self.offDays = offDays
        self.rates = rates
        self.boost = boost
        self.cameraOff = cameraOff
        self.meetings = meetings
    }

    public static let none = ScoreInputs()
}

extension Scorer {

    /// The share of shows I start this activity. In a call, what I did in
    /// this meeting before says more about walking and standing than the
    /// average does.
    static func learned(_ activity: Activity, moment: BreakMoment, inputs: ScoreInputs,
                        event: CalendarEvent?, settings: AppSettings) -> Double {
        guard settings.adaptToHabits else { return TakeRates.unknown }
        let base = inputs.rates.rate(activity.id, morning: moment.isMorning)
        guard let event, activity.resolvedPosture != .other,
              let before = inputs.meetings.learned(for: event) else { return base }
        switch (before.choice, activity.resolvedPosture) {
        case (.pad, .walking), (.desk, .standing): return max(base, 0.9)
        default: return min(base, 0.25)
        }
    }

    /// The menu for one moment. `extraCredit` and `extraLast` are what a
    /// forecast has already picked for earlier moments, counted as done.
    public static func menu(moment: BreakMoment, settings: AppSettings, inputs: ScoreInputs,
                            health: ScoreHealth, event: CalendarEvent? = nil,
                            extraCredit: [String: Double] = [:], extraLast: [String: Date] = [:],
                            calendar: Calendar = .current) -> BreakMenu {
        let todayKey = DayKey.make(moment.at, calendar: calendar)
        // Fresh, done and the boost belong to the activity: any of its
        // options counts. `extraCredit` and `extraLast` are keyed by activity.
        func group(_ exerciseID: String) -> String {
            ActivityTargets.group(of: exerciseID, settings: settings)
        }
        var lastToday: [String: Date] = [:]
        for done in inputs.events where done.dayKey == todayKey && done.sessionCredit > 0 {
            let when = done.endedAt ?? done.startedAt ?? done.plannedAt
            let key = group(done.exerciseID)
            if lastToday[key].map({ when > $0 }) ?? true { lastToday[key] = when }
        }
        for (key, when) in extraLast where lastToday[key].map({ when > $0 }) ?? true {
            lastToday[key] = when
        }
        let paces = ActivityTargets.paces(activities: settings.activities, events: inputs.events,
                                          now: moment.at, settings: settings,
                                          offDays: inputs.offDays, calendar: calendar)
        var fitting: [Scored] = []
        var removed: [Scored] = []
        for var pace in paces {
            let activity = pace.activity
            pace.done += extraCredit[activity.group] ?? 0
            var scored = score(activity, moment: moment, pace: pace,
                               lastDoneToday: lastToday[activity.group], health: health,
                               learned: learned(activity, moment: moment, inputs: inputs,
                                                event: event, settings: settings),
                               boost: inputs.boost.contains(activity.group))
            if !settings.isAvailable(activity) {
                scored.filter = "\(settings.equipmentName(for: activity) ?? "Its equipment") is off"
            } else if !activity.isOn {
                scored.filter = "Switched off"
            }
            if scored.fits { fitting.append(scored) } else { removed.append(scored) }
        }
        func better(_ lhs: Scored, _ rhs: Scored) -> Bool {
            if lhs.total != rhs.total { return lhs.total > rhs.total }
            if lhs.pace.behind != rhs.pace.behind { return lhs.pace.behind > rhs.pace.behind }
            return lhs.activity.name < rhs.activity.name
        }
        // One card per activity: the option that fits this moment best, with
        // the other ways of doing it one tap away.
        var cards: [Scored] = []
        for (_, options) in Dictionary(grouping: fitting, by: \.activity.group) {
            let ranked = options.sorted(by: better)
            var best = ranked[0]
            best.alternatives = Array(ranked.dropFirst())
            cards.append(best)
        }
        // An activity is out only when none of its options fits.
        let covered = Set(cards.map(\.activity.group))
        var out: [Scored] = []
        for scored in removed where !covered.contains(scored.activity.group)
            && !out.contains(where: { $0.activity.group == scored.activity.group }) {
            out.append(scored)
        }
        // Best first. A tie goes to what is further behind, then to the name,
        // so the same inputs always give the same menu.
        cards.sort(by: better)
        return BreakMenu(moment: moment, cards: cards, out: out)
    }
}
