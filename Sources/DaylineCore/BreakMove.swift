import Foundation

// Moving one planned break to a different free time today
// (docs/SPEC-DRAG-TO-RESCHEDULE.md). The planner is not changed: a move is an
// override on one slot, applied after the planner has run. With no moves the
// plan is the planner's, unchanged.

/// A planned break the user moved to another time today. The slot keeps its
/// identity, so its pin and its likely exercise come with it.
public struct BreakMove: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var dayKey: String
    /// The slot's start where the planner put it. The move follows the slot
    /// while the planner still starts one there.
    public var from: Date
    /// Where the break goes instead.
    public var to: Date
    /// When the slot held until at its planned place. A break that would come
    /// due from a little before `from` until then comes due at `to` instead.
    public var fromUntil: Date
    /// Set by `marked(_:events:)`, never saved: a break has already come due
    /// at the new time, so the move has done its job.
    public var isSpent: Bool = false

    private enum CodingKeys: String, CodingKey { case id, dayKey, from, to, fromUntil }

    public init(dayKey: String, from: Date, to: Date, fromUntil: Date) {
        self.id = "move-\(Int(from.timeIntervalSince1970))"
        self.dayKey = dayKey
        self.from = from
        self.to = to
        self.fromUntil = max(fromUntil, from.adding(minutes: 1))
    }

    /// The room a moved break needs: the planner's five-minute block.
    public static let lengthMinutes = 5
    /// A break in the past or "now" is the due break, which has its own actions.
    public static let earliestFromNowMinutes = 5
    /// Dragging snaps to this.
    public static let snapMinutes = 5
    /// Move To offers times on the quarter hour, at most this many.
    public static let menuStepMinutes = 15
    public static let menuLimit = 8

    /// The old slot's window: the same window a pin or a skip uses.
    public func coversOldSlot(_ date: Date) -> Bool {
        date >= from.adding(minutes: -BreakSkip.leadMinutes) && date < fromUntil
    }

    // MARK: The engine rule

    /// When a break that would come due at `due` comes due instead. While the
    /// moved break is still ahead, one that falls in the old slot comes due at
    /// the new time. Once a break has come due at the new time, the old slot
    /// is left alone the way a skipped one is: nothing comes due inside it.
    public static func redirected(_ due: Date, moves: [BreakMove]) -> Date {
        for move in moves.sorted(by: { $0.from < $1.from }) where move.coversOldSlot(due) {
            return move.isSpent ? max(due, move.fromUntil) : move.to
        }
        return due
    }

    /// Marks the moves whose break has already come due: anything on today's
    /// record, taken, skipped or snoozed, from a little before the new time.
    public static func marked(_ moves: [BreakMove], events: [BreakEvent]) -> [BreakMove] {
        moves.map { move in
            var marked = move
            let opens = move.to.adding(minutes: -BreakSkip.leadMinutes)
            marked.isSpent = events.contains { event in
                guard event.dayKey == move.dayKey, event.outcome != .planned else { return false }
                return (event.startedAt ?? event.plannedAt) >= opens
            }
            return marked
        }
    }

    // MARK: Applying moves to the plan

    public struct Applied: Sendable {
        /// The plan with each moved slot at its new time.
        public var plan: DayPlan
        /// The moves in force, by the moved slot's id, with `fromUntil` taken
        /// from the planner's slot.
        public var moved: [String: BreakMove]
        /// Moves whose new time is now taken by a meeting or lunch. They are
        /// dropped and the break goes back to where the planner puts it.
        public var released: [BreakMove]
        /// Moves whose slot the planner no longer has. They lapse quietly, as a
        /// skip does.
        public var lapsed: [BreakMove]
    }

    /// Puts each moved slot at its new time. The other slots keep their times
    /// and the number of breaks does not change. Moves for another day lapse.
    /// A move whose new time is at or before `now` is history: it is kept
    /// whatever lands on it later.
    public static func apply(_ moves: [BreakMove], to plan: DayPlan, now: Date = .distantPast,
                             calendar: Calendar = .current) -> Applied {
        let key = DayKey.make(plan.workStart, calendar: calendar)
        let free = freeRanges(in: plan)
        var timeline = plan.timeline
        var moved: [String: BreakMove] = [:]
        var released: [BreakMove] = []
        var lapsed: [BreakMove] = []

        for move in moves {
            guard move.dayKey == key,
                  let index = timeline.firstIndex(where: { $0.kind == .breakOpportunity && $0.start == move.from })
            else {
                lapsed.append(move)
                continue
            }
            let gap = free.first(where: { fits(move.to, in: $0) })
            if gap == nil, move.to > now {
                released.append(move)
                continue
            }
            var current = move
            current.fromUntil = max(timeline[index].until ?? timeline[index].gapEnd ?? timeline[index].end,
                                    move.from.adding(minutes: 1))
            var slot = timeline[index]
            let gapEnd = plan.freeGaps.first { $0.contains(move.to) }?.end
                ?? gap?.end ?? move.to.adding(minutes: lengthMinutes)
            let room = TimeRange.minutesBetween(move.to, gapEnd)
            slot.start = move.to
            slot.end = move.to.adding(minutes: min(lengthMinutes, max(1, room)))
            slot.gapEnd = gapEnd
            timeline[index] = slot
            moved[slot.id] = current
        }

        if !moved.isEmpty {
            timeline.sort { $0.start < $1.start }
            settleUntil(&timeline)
        }
        var result = plan
        result.timeline = timeline
        return Applied(plan: result, moved: moved, released: released, lapsed: lapsed)
    }

    /// Each slot holds until the next one starts, or its free time ends, as
    /// the planner sets it. The timeline must be in order.
    static func settleUntil(_ timeline: inout [PlanItem]) {
        let slotIndexes = timeline.indices.filter { timeline[$0].kind == .breakOpportunity }
        for (position, index) in slotIndexes.enumerated() {
            let gapEnd = timeline[index].gapEnd ?? timeline[index].end
            let next = position + 1 < slotIndexes.count ? timeline[slotIndexes[position + 1]].start : gapEnd
            timeline[index].until = min(next, gapEnd)
        }
    }

    // MARK: Where a break may go

    /// Today's free time a break can start in: inside work hours, outside
    /// meetings and the lunch block.
    public static func freeRanges(in plan: DayPlan) -> [TimeRange] {
        let lunch = plan.timeline.filter { $0.kind == .lunch }.map { TimeRange(start: $0.start, end: $0.end) }
        var ranges = plan.freeGaps.sorted { $0.start < $1.start }
        for block in lunch {
            ranges = ranges.flatMap { range -> [TimeRange] in
                guard range.overlaps(block) else { return [range] }
                var parts: [TimeRange] = []
                if block.start > range.start { parts.append(TimeRange(start: range.start, end: block.start)) }
                if block.end < range.end { parts.append(TimeRange(start: block.end, end: range.end)) }
                return parts
            }
        }
        return ranges.filter(\.isValid)
    }

    /// A break starting at `start` fits in `range` with its five minutes.
    static func fits(_ start: Date, in range: TimeRange) -> Bool {
        start >= range.start && start.adding(minutes: lengthMinutes) <= range.end
    }

    /// The times one planned break may start at, as closed ranges: inside a
    /// free gap with room for the break, at least five minutes from now, and
    /// no closer to the breaks before and after it than the shortest interval.
    /// A break stays between its neighbours: one move changes one thing.
    ///
    /// - Parameters:
    ///   - slot: the break, where it is now (moved or not).
    ///   - plan: today's plan with any moves applied.
    public static func landingRanges(for slot: PlanItem, in plan: DayPlan, minInterval: Int,
                                     now: Date) -> [TimeRange] {
        let others = BreakForecast.slots(in: plan).filter { $0.id != slot.id }
        let spacing = TimeInterval(max(0, minInterval) * 60)
        var lower = now.adding(minutes: earliestFromNowMinutes)
        var upper = Date.distantFuture
        if let previous = others.last(where: { $0.start <= slot.start }) {
            lower = max(lower, previous.start.addingTimeInterval(spacing))
        }
        if let next = others.first(where: { $0.start > slot.start }) {
            upper = next.start.addingTimeInterval(-spacing)
        }
        guard upper >= lower else { return [] }
        return freeRanges(in: plan).compactMap { range in
            let start = max(range.start, lower)
            let end = min(range.end.adding(minutes: -lengthMinutes), upper)
            guard end >= start else { return nil }
            return TimeRange(start: start, end: end)
        }
    }

    /// True when `date` is inside one of the closed ranges.
    public static func isAllowed(_ date: Date, in ranges: [TimeRange]) -> Bool {
        ranges.contains { date >= $0.start && date <= $0.end }
    }

    /// The times on a `step`-minute mark of the wall clock inside the ranges.
    public static func marks(in ranges: [TimeRange], step: Int,
                             calendar: Calendar = .current) -> [Date] {
        let step = max(1, step)
        var marks: [Date] = []
        for range in ranges {
            var cursor = ceilToMark(range.start, step: step, calendar: calendar)
            while cursor <= range.end {
                marks.append(cursor)
                cursor = cursor.adding(minutes: step)
            }
        }
        return marks
    }

    /// Move To's list: quarter-hour times either side of the break, nearest
    /// first, at most eight. The break's own time is not one of them.
    public static func menuTimes(for slot: PlanItem, ranges: [TimeRange],
                                 calendar: Calendar = .current) -> [Date] {
        let times = marks(in: ranges, step: menuStepMinutes, calendar: calendar)
            .filter { abs($0.timeIntervalSince(slot.start)) >= 60 }
        let nearest = times.sorted {
            let a = abs($0.timeIntervalSince(slot.start)), b = abs($1.timeIntervalSince(slot.start))
            return a != b ? a < b : $0 < $1
        }
        return Array(nearest.prefix(menuLimit))
    }

    /// Where a drag lands: the nearest five-minute mark, if it is allowed.
    /// Anywhere else is not a valid drop.
    public static func snapped(_ date: Date, ranges: [TimeRange],
                               calendar: Calendar = .current) -> Date? {
        let down = floorToMark(date, step: snapMinutes, calendar: calendar)
        let up = down.adding(minutes: snapMinutes)
        let nearest = date.timeIntervalSince(down) < up.timeIntervalSince(date) ? down : up
        if isAllowed(nearest, in: ranges) { return nearest }
        let other = nearest == down ? up : down
        // At the edge of a range the other mark may still be inside it.
        if abs(other.timeIntervalSince(date)) <= TimeInterval(snapMinutes * 60), isAllowed(other, in: ranges) {
            return other
        }
        return nil
    }

    private static func floorToMark(_ date: Date, step: Int, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.minute, .second, .nanosecond], from: date)
        let minute = parts.minute ?? 0
        let over = Double(minute % step) * 60 + Double(parts.second ?? 0)
            + Double(parts.nanosecond ?? 0) / 1_000_000_000
        return date.addingTimeInterval(-over)
    }

    private static func ceilToMark(_ date: Date, step: Int, calendar: Calendar) -> Date {
        let floor = floorToMark(date, step: step, calendar: calendar)
        return floor == date ? date : floor.adding(minutes: step)
    }
}
