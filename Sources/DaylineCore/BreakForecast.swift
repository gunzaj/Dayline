import Foundation

/// What a break slot in today's plan is likely to be.
public struct SlotForecast: Hashable, Sendable {
    public var slotID: String
    public var exercise: ExerciseDef
    public var minutes: Int
    /// One line under the slot's title: the pick's two facts.
    public var note: String
}

/// One break moment of the rest of today: a break slot or a call.
public struct ForecastRow: Identifiable, Hashable, Sendable {
    /// The slot's id, or "call-" and the event's id.
    public var id: String
    public var at: Date
    public var moment: BreakMoment
    /// The likely pick. `nil` for a call in which nothing due fits.
    public var pick: Scored?
    /// The next two cards, by name.
    public var alternatives: [String]
    /// The moment that is now: scored with the live readings, like the menu.
    public var isNow: Bool
    public var slotID: String?
    public var eventID: String?

    /// "Likely: Grip sets · 3 × 10 reps", "Now: Box breathing · 3 min".
    public var title: String {
        guard let pick else { return moment.callTitle ?? "Call" }
        return (isNow ? "Now: " : "Likely: ") + "\(pick.activity.name) · \(pick.activity.dose)"
    }

    public var detail: String {
        if pick == nil { return "Nothing due fits this call" }
        return alternatives.isEmpty ? "Nothing else fits"
            : "Close behind: " + alternatives.joined(separator: ", ")
    }
}

/// A daily count the forecast says will be missed today, with the reason.
public struct ForecastShortfall: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var likely: Double
    public var count: Int
    /// "Eye rest: likely 2 of 3 today. It needs you away from the desk, and
    /// the free gaps go to other things first."
    public var text: String
}

/// The likely plan for the rest of today, and what will fall short.
/// Read-only: the pick happens at the break.
public struct DayForecast: Equatable, Sendable {
    public var rows: [ForecastRow]
    public var shortfalls: [ForecastShortfall]
    /// Daily counts that would be missed. Their "You take it" is set to
    /// full for today: my habit cannot veto a target.
    public var boost: Set<String>

    public static let empty = DayForecast(rows: [], shortfalls: [], boost: [])

    /// The likely pick per break slot, for the plan.
    public var slots: [String: SlotForecast] {
        var result: [String: SlotForecast] = [:]
        for row in rows {
            guard let slotID = row.slotID, let pick = row.pick else { continue }
            result[slotID] = SlotForecast(slotID: slotID, exercise: pick.activity.exercise,
                                          minutes: pick.minutes, note: pick.why)
        }
        return result
    }

    public func row(forEvent eventID: String) -> ForecastRow? {
        rows.first { $0.eventID == eventID }
    }
}

/// Runs the scorer over the rest of today's break moments: the engine's
/// break slots plus every call. It is a forecast: the real pick is made when
/// the break comes due, with the stress and Body Battery of that moment.
public enum BreakForecast {

    public static func slots(in plan: DayPlan) -> [PlanItem] {
        plan.timeline.filter { $0.kind == .breakOpportunity }.sorted { $0.start < $1.start }
    }

    /// Minutes a break starting in this slot has, from `now` if the slot is
    /// already running.
    public static func room(in slot: PlanItem, now: Date) -> Int {
        TimeRange.minutesBetween(max(slot.start, now), slot.gapEnd ?? slot.end)
    }

    /// A daily count is short when the forecast leaves it more than a
    /// quarter of a session under.
    static let shortBy = 0.25

    /// `inputs.events` should cover this week. `next` is when the engine
    /// expects the next break, so the slot it belongs to is scored for that
    /// time and the first row equals the menu's first card. Each likely pick
    /// counts as done for the moments after it, so the plan shows a mix. The
    /// forecast runs twice: what the first run says will be missed is pulled
    /// forward in the second.
    public static func forecast(plan: DayPlan, day: WorkDay?, settings: AppSettings,
                                inputs: ScoreInputs, health: HealthSnapshot,
                                skips: [BreakSkip] = [], next: Date? = nil,
                                now: Date, calendar: Calendar = .current) -> DayForecast {
        if let day, day.end != nil || day.isOff { return .empty }
        let key = DayKey.make(plan.workStart, calendar: calendar)
        let today = inputs.events.filter { $0.dayKey == key }
        let live = liveSlot(in: plan, at: next ?? now, events: today, skips: skips, now: now)

        struct Moment {
            var id: String
            var at: Date
            var slot: PlanItem?
            var event: CalendarEvent?
        }
        var moments: [Moment] = []
        // A slot that runs out before the engine's next break gets no break:
        // the break it stood for is the one that comes at `next`.
        let horizon = max(now, next ?? now)
        for slot in slots(in: plan) where (slot.until ?? slot.end) > horizon {
            // A break the user dropped has no pick, and leaves the mix for
            // the slots after it as it was.
            if skips.contains(where: { $0.dayKey == key && $0.start == slot.start }) { continue }
            var at = max(slot.start, now)
            if slot.id == live?.id, let next { at = max(now, next) }
            moments.append(Moment(id: slot.id, at: at, slot: slot))
        }
        for event in plan.events where Meetings.isMeetingCandidate(event) && event.end > now {
            moments.append(Moment(id: "call-" + event.id, at: max(event.start, now), event: event))
        }
        moments.sort { $0.at == $1.at ? $0.id < $1.id : $0.at < $1.at }

        // One row per activity, however many options it has.
        var seenDaily = Set<String>()
        let daily = settings.suggestableActivities
            .filter { $0.period == .day && seenDaily.insert($0.group).inserted }

        func run(boost: Set<String>) -> (rows: [ForecastRow], short: [ForecastShortfall]) {
            var scoring = inputs
            scoring.boost = boost
            var credit: [String: Double] = [:]
            var last: [String: Date] = [:]
            var rows: [ForecastRow] = []
            for moment in moments {
                let isNow = moment.at.timeIntervalSince(now) <= 60
                // Stress is a reading of this moment. Body Battery and last
                // night's sleep say something about the whole day.
                var reading = health
                if moment.at.timeIntervalSince(now) > 15 * 60 { reading.stress = nil }
                let state = ScoreHealth(reading, settings: settings)
                let menu: BreakMenu
                let pick: Scored?
                if let event = moment.event {
                    menu = Scorer.menu(moment: .call(event, at: moment.at, cameraOff: inputs.cameraOff,
                                                     calendar: calendar),
                                       settings: settings, inputs: scoring, health: state, event: event,
                                       extraCredit: credit, extraLast: last, calendar: calendar)
                    // A call shows something only if that thing is still
                    // wanted. Otherwise the row says nothing fits.
                    pick = menu.cards.first { $0.due > 0 }
                } else {
                    let slot = moment.slot
                    let end = plan.gap(at: moment.at)?.end ?? slot?.gapEnd ?? slot?.end ?? moment.at
                    let room = TimeRange.minutesBetween(moment.at, end)
                    guard room >= 2 else { continue }
                    menu = Scorer.menu(moment: .free(at: moment.at, room: room, calendar: calendar),
                                       settings: settings, inputs: scoring, health: state,
                                       extraCredit: credit, extraLast: last, calendar: calendar)
                    pick = menu.best
                    if pick == nil { continue }
                }
                rows.append(ForecastRow(id: moment.id, at: moment.at, moment: menu.moment, pick: pick,
                                        alternatives: menu.cards.filter { $0.id != pick?.id }
                                            .prefix(2).map(\.activity.name),
                                        isNow: isNow, slotID: moment.slot?.id,
                                        eventID: moment.event?.id))
                if let pick {
                    credit[pick.activity.group, default: 0] += 1
                    last[pick.activity.group] = moment.at
                }
            }
            let short = daily.compactMap { activity -> ForecastShortfall? in
                let likely = ActivityTargets.credited(
                    ActivityTargets.memberIDs(activity.group, settings: settings), events: today, dayKeys: [key])
                    + (credit[activity.group] ?? 0)
                guard likely < Double(activity.count) - shortBy else { return nil }
                let reason: String
                if settings.options(of: activity.group).allSatisfy({ $0.place != .desk }) {
                    reason = "It needs you \(activity.place.sentence), and the free gaps go to other things first."
                } else if boost.contains(activity.group) {
                    reason = "Even pulled forward, the gaps left go to things that are more due."
                } else {
                    reason = "The gaps left go to things that are more due."
                }
                return ForecastShortfall(id: activity.group, name: activity.activityName, likely: likely,
                                         count: activity.count,
                                         text: "\(activity.activityName): likely \(Fmt.sessions(likely)) of \(activity.count) today. \(reason)")
            }
            return (rows, short)
        }

        var boost = Set(run(boost: []).short.map(\.id))
        boost.formUnion(run(boost: boost).short.map(\.id))
        let settled = run(boost: boost)
        return DayForecast(rows: settled.rows, shortfalls: settled.short, boost: boost)
    }

    /// The slot the engine's next break belongs to, so the plan can show that
    /// break at the engine's time instead of where the slot was first drawn.
    /// Slots are laid out once, from the start of the day; real breaks drift
    /// from them with every late break and every change of interval.
    ///
    /// It is the earliest slot still open (not skipped, nothing recorded, not
    /// run out by `at`) whose window holds `at`: from a little before the
    /// slot until the next one. A break that comes sooner than that takes
    /// the next open slot, unless the slot is `fixed` to its time by a move
    /// or by being added by hand.
    public static func liveSlot(in plan: DayPlan, at: Date, events: [BreakEvent],
                                skips: [BreakSkip] = [], fixed: Set<String> = [],
                                now: Date) -> PlanItem? {
        let open = slots(in: plan).filter { slot in
            let until = slot.until ?? slot.gapEnd ?? slot.end
            guard until > max(now, at) else { return false }
            if skips.contains(where: { $0.start == slot.start }) { return false }
            return slot.start > now || record(for: slot, events: events) == nil
        }
        guard let first = open.first else { return nil }
        if at >= first.start.adding(minutes: -BreakSkip.leadMinutes) { return first }
        return fixed.contains(first.id) ? nil : first
    }

    /// The break that was taken or skipped in a slot, for a slot that has
    /// passed. Standing calls and lunch are not breaks from a slot.
    public static func record(for slot: PlanItem, events: [BreakEvent]) -> BreakEvent? {
        let from = slot.start.adding(minutes: -BreakSkip.leadMinutes)
        let until = slot.until ?? slot.end
        return events
            .filter { event in
                guard event.kind != .lunch, event.sourceEventID == nil,
                      event.outcome == .done || event.outcome == .skipped else { return false }
                let at = event.startedAt ?? event.plannedAt
                return at >= from && at < until
            }
            .min { lhs, rhs in
                // A finished break says more about the slot than a skip.
                if (lhs.outcome == .done) != (rhs.outcome == .done) { return lhs.outcome == .done }
                return (lhs.startedAt ?? lhs.plannedAt) < (rhs.startedAt ?? rhs.plannedAt)
            }
    }
}
