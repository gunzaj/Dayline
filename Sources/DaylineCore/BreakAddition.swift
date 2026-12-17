import Foundation

// A break the user added to today's plan at a time they chose. Like a move,
// it is applied after the planner has run: the planner's slots keep their
// times, and the added slot sits between them. With no additions the plan is
// the planner's, unchanged.

/// A break the user put into today's plan. Its exercise, when one was
/// picked, rides on an ordinary pin at the same start.
public struct BreakAddition: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var dayKey: String
    public var start: Date
    /// Set by `marked(_:events:)`, never saved: a break has already come due
    /// for this slot, so the addition has done its job.
    public var isSpent: Bool = false

    private enum CodingKeys: String, CodingKey { case id, dayKey, start }

    public init(dayKey: String, start: Date) {
        self.id = "add-\(Int(start.timeIntervalSince1970))"
        self.dayKey = dayKey
        self.start = start
    }

    /// The plan row's id. Distinct from the planner's "break-…" ids, so a
    /// row tells whether the user added it.
    public var slotID: String { "added-\(Int(start.timeIntervalSince1970))" }

    public static func isAdded(_ slot: PlanItem) -> Bool { slot.id.hasPrefix("added-") }

    /// An added break nobody answered stops calling after this long. The
    /// seated timer takes over again.
    public static let expiresAfterMinutes = 60
    /// Add Break offers times on the quarter hour, at most this many.
    public static let menuStepMinutes = 15
    public static let menuLimit = 12
    /// An added break keeps this far from the planner's breaks, so two do not
    /// stack up in the same few minutes.
    public static let spacingMinutes = 10

    // MARK: The engine rule

    /// Marks the additions whose break has already come due: anything on
    /// today's record, taken, skipped or snoozed, from the window a pin uses
    /// before the slot. A break a little early still belongs to the slot.
    public static func marked(_ additions: [BreakAddition], events: [BreakEvent]) -> [BreakAddition] {
        additions.map { addition in
            var marked = addition
            let opens = addition.start.adding(minutes: -BreakSkip.leadMinutes)
            marked.isSpent = events.contains { event in
                guard event.dayKey == addition.dayKey, event.outcome != .planned else { return false }
                return (event.startedAt ?? event.plannedAt) >= opens
            }
            return marked
        }
    }

    /// The added break that calls next: the earliest one not yet answered and
    /// not long past.
    public static func next(_ additions: [BreakAddition], now: Date) -> BreakAddition? {
        additions
            .filter { !$0.isSpent && now < $0.start.adding(minutes: expiresAfterMinutes) }
            .min { $0.start < $1.start }
    }

    /// When a break comes due once the added breaks are counted: the next
    /// added break, when it comes before `expected`.
    public static func pulled(_ expected: Date, additions: [BreakAddition], now: Date) -> Date {
        guard let next = next(additions, now: now), next.start < expected else { return expected }
        return next.start
    }

    // MARK: Applying additions to the plan

    public struct Applied: Sendable {
        public var plan: DayPlan
        /// The additions in the plan, by their slot's id.
        public var added: [String: BreakAddition]
        /// Additions still ahead whose time a meeting or lunch now takes, or
        /// that land on a planned break. They are dropped.
        public var released: [BreakAddition]
    }

    /// Puts each added break into the plan. The planner's slots keep their
    /// times; each slot then holds until the next one starts. An addition at
    /// or before `now` is history and stays whatever lands on it later.
    public static func apply(_ additions: [BreakAddition], to plan: DayPlan, now: Date = .distantPast,
                             calendar: Calendar = .current) -> Applied {
        let key = DayKey.make(plan.workStart, calendar: calendar)
        let free = BreakMove.freeRanges(in: plan)
        var timeline = plan.timeline
        var added: [String: BreakAddition] = [:]
        var released: [BreakAddition] = []

        for addition in additions.sorted(by: { $0.start < $1.start }) where addition.dayKey == key {
            let gap = free.first { BreakMove.fits(addition.start, in: $0) }
            let taken = timeline.contains { $0.kind == .breakOpportunity && $0.start == addition.start }
            if taken || (gap == nil && addition.start > now) {
                released.append(addition)
                continue
            }
            let gapEnd = plan.freeGaps.first { $0.contains(addition.start) }?.end
                ?? gap?.end ?? addition.start.adding(minutes: BreakMove.lengthMinutes)
            let room = TimeRange.minutesBetween(addition.start, gapEnd)
            timeline.append(PlanItem(id: addition.slotID, kind: .breakOpportunity, start: addition.start,
                                     end: addition.start.adding(minutes: min(BreakMove.lengthMinutes, max(1, room))),
                                     title: "Your break", detail: "Added by you",
                                     chip: "Added", chipStyle: "accent", gapEnd: gapEnd))
            added[addition.slotID] = addition
        }
        if !added.isEmpty {
            timeline.sort { $0.start < $1.start }
            BreakMove.settleUntil(&timeline)
        }
        var result = plan
        result.timeline = timeline
        return Applied(plan: result, added: added, released: released)
    }

    // MARK: Where a break may be added

    /// The times a break may be added at: quarter hours in today's free time,
    /// at least five minutes from now, and not within ten minutes of a break
    /// already in the plan. Soonest first.
    public static func menuTimes(in plan: DayPlan, now: Date, limit: Int = menuLimit,
                                 calendar: Calendar = .current) -> [Date] {
        let earliest = now.adding(minutes: BreakMove.earliestFromNowMinutes)
        let ranges = BreakMove.freeRanges(in: plan).compactMap { range -> TimeRange? in
            let start = max(range.start, earliest)
            let end = range.end.adding(minutes: -BreakMove.lengthMinutes)
            return end >= start ? TimeRange(start: start, end: end) : nil
        }
        let slots = BreakForecast.slots(in: plan).map(\.start)
        let spacing = TimeInterval(spacingMinutes * 60)
        let times = BreakMove.marks(in: ranges, step: menuStepMinutes, calendar: calendar)
            .filter { time in !slots.contains { abs($0.timeIntervalSince(time)) < spacing } }
        return Array(times.prefix(max(0, limit)))
    }
}
