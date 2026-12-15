import Foundation

// The Overview's day calendar and the popover's "Next Up" list, as plain
// values. The views only draw what this file hands them: which things are on
// today, where each one sits, and what to call it. Keeping it here means the
// checks can prove the awkward days (overlaps, a clock change, a day lived in
// another time zone) without opening a window.

// MARK: - Items

/// One thing on today's calendar.
public struct DayCalendarItem: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        case meeting
        case lunch
        /// A break or activity that was taken. Drawn filled.
        case breakDone
        /// The break that is due now. Drawn in the accent colour.
        case breakDue
        /// A break the plan has room for later. Drawn dashed.
        case breakPlanned
        /// A planned break the user dropped ahead of time. Drawn greyed.
        case breakSkipped
    }

    public var id: String
    public var kind: Kind
    public var start: Date
    public var end: Date
    public var title: String
    /// The second line: a time range, "Done", "Due now" or "Planned, 2 min".
    public var detail: String
    public var isAllDay: Bool
    /// The calendar event behind a meeting, so its menu can act on it.
    public var eventID: String?
    /// The plan slot behind a planned or due break, so its menu can act on it.
    public var slotID: String?
    /// A planned break the user moved to this time.
    public var isMoved: Bool

    public init(id: String, kind: Kind, start: Date, end: Date, title: String,
                detail: String = "", isAllDay: Bool = false,
                eventID: String? = nil, slotID: String? = nil, isMoved: Bool = false) {
        self.id = id
        self.kind = kind
        self.start = start
        self.end = max(start, end)
        self.title = title
        self.detail = detail
        self.isAllDay = isAllDay
        self.eventID = eventID
        self.slotID = slotID
        self.isMoved = isMoved
    }

    public var minutes: Int { TimeRange.minutesBetween(start, end) }
    /// Everything the block may have had to cut: the whole title, then the
    /// detail. A block shows one line of each, however long they are.
    public var tooltip: String { detail.isEmpty ? title : "\(title)\n\(detail)" }
    public var isBreak: Bool {
        kind == .breakDone || kind == .breakDue || kind == .breakPlanned || kind == .breakSkipped
    }
}

public enum DayCalendar {

    /// Today as calendar items: meetings and lunch from the plan, the breaks
    /// already taken, the one that is due, and the ones still planned.
    ///
    /// - Parameters:
    ///   - events: today's break events (taken, skipped or still planned).
    ///   - forecast: the likely exercise for each open break slot.
    ///   - due: the break that is due now, if one is.
    ///   - skips: planned breaks dropped ahead of time. They stay on the day.
    ///   - moved: the slots the user moved, by id. They carry a "Moved" mark.
    ///   - live: the slot the engine's next break belongs to, and when the
    ///     engine will call it. That slot is drawn at the engine's time.
    public static func items(plan: DayPlan?, events: [BreakEvent],
                             forecast: [String: SlotForecast] = [:],
                             skips: [BreakSkip] = [],
                             moved: Set<String> = [],
                             due: (at: Date, title: String, minutes: Int)? = nil,
                             live: (slotID: String, at: Date)? = nil,
                             dayEnded: Bool = false, now: Date,
                             time: (Date) -> String) -> [DayCalendarItem] {
        var items: [DayCalendarItem] = []
        func range(_ start: Date, _ end: Date) -> String { "\(time(start))–\(time(end))" }

        let done = events.filter { $0.outcome == .done && $0.startedAt != nil }
        for event in done {
            guard let start = event.startedAt else { continue }
            let end = event.endedAt ?? start.adding(minutes: max(1, event.minutes))
            items.append(DayCalendarItem(id: "done-\(event.id)", kind: .breakDone,
                                         start: start, end: end, title: event.displayTitle,
                                         detail: "Done"))
        }
        let lunchTaken = done.contains { $0.kind == .lunch }

        guard let plan else { return items.sorted(by: order) }

        for event in plan.events where event.isAllDay {
            items.append(DayCalendarItem(id: "allday-\(event.id)", kind: .meeting,
                                         start: event.start, end: event.end, title: event.title,
                                         detail: "All day", isAllDay: true, eventID: event.id))
        }

        // The slot the due break belongs to is drawn once, as the due break.
        let dueSlot = due.flatMap { due in
            BreakForecast.slots(in: plan).first { $0.id == live?.slotID }
                ?? BreakForecast.slots(in: plan).last { $0.start <= due.at.addingTimeInterval(60) }
        }

        for item in plan.timeline {
            switch item.kind {
            case .meeting:
                items.append(DayCalendarItem(id: "meeting-\(item.id)", kind: .meeting,
                                             start: item.start, end: item.end, title: item.title,
                                             detail: range(item.start, item.end),
                                             eventID: item.eventID))
            case .lunch:
                guard !lunchTaken else { continue }
                items.append(DayCalendarItem(id: "lunch-\(item.id)", kind: .lunch,
                                             start: item.start, end: item.end, title: item.title,
                                             detail: range(item.start, item.end)))
            case .breakOpportunity:
                if let skip = skips.first(where: { $0.start == item.start }) {
                    items.append(DayCalendarItem(id: "skipped-\(item.id)", kind: .breakSkipped,
                                                 start: item.start, end: item.end,
                                                 title: item.title,
                                                 detail: "Skipped · \(skip.reason.label)",
                                                 slotID: item.id))
                    continue
                }
                guard !dayEnded, item.id != dueSlot?.id else { continue }
                // The next break sits where the engine will call it, even
                // when the slot was drawn earlier and its time has passed.
                let liveAt = due == nil && live?.slotID == item.id ? live?.at : nil
                if liveAt == nil {
                    guard item.start > now,
                          BreakForecast.record(for: item, events: events) == nil else { continue }
                }
                let start = liveAt ?? item.start
                let pick = forecast[item.id]
                let minutes = max(1, pick?.minutes ?? item.end.minutesSince(item.start))
                let isMoved = moved.contains(item.id)
                items.append(DayCalendarItem(id: "planned-\(item.id)", kind: .breakPlanned,
                                             start: start,
                                             end: start.adding(minutes: minutes),
                                             title: pick?.exercise.name ?? item.title,
                                             detail: "\(isMoved ? "Moved" : "Planned"), \(minutes) min",
                                             slotID: item.id, isMoved: isMoved))
            case .standingSuggestion, .windDown:
                continue
            }
        }

        if let due, !dayEnded {
            // A due break is drawn where it is now, not where it was first
            // planned: a break that is 40 minutes late sits on the now line.
            let start = max(due.at, now.adding(minutes: -1))
            items.append(DayCalendarItem(id: "due", kind: .breakDue, start: start,
                                         end: start.adding(minutes: max(1, due.minutes)),
                                         title: due.title, detail: "Due now",
                                         slotID: dueSlot?.id))
        }
        return items.sorted(by: order)
    }

    private static func order(_ a: DayCalendarItem, _ b: DayCalendarItem) -> Bool {
        if a.start != b.start { return a.start < b.start }
        if a.end != b.end { return a.end > b.end }
        return a.id < b.id
    }

    /// The next few things still ahead today, soonest first. Used by the
    /// popover's Next Up list.
    public static func nextUp(_ items: [DayCalendarItem], now: Date, limit: Int = 3) -> [DayCalendarItem] {
        Array(items.filter { !$0.isAllDay && $0.kind != .breakDone && $0.kind != .breakDue
                && $0.kind != .breakSkipped && $0.start > now }
            .sorted(by: order)
            .prefix(max(0, limit)))
    }
}

private extension Date {
    func minutesSince(_ other: Date) -> Int { TimeRange.minutesBetween(other, self) }
}

// MARK: - Layout

/// Where everything on the day calendar sits. Positions are in points from
/// the top of the hour grid.
public struct DayCalendarLayout: Sendable {

    public struct Placed: Identifiable, Hashable, Sendable {
        public var item: DayCalendarItem
        public var y: Double
        public var height: Double
        /// 0 is the leftmost lane.
        public var lane: Int
        /// How many lanes share the width where this item sits.
        public var laneCount: Int
        /// True when the group this item is in has a "+n more" chip, so the
        /// view keeps room for it on the right.
        public var sharesRowWithOverflow: Bool
        /// Ended before `now`. The view fades these.
        public var isPast: Bool
        /// Too short for two lines: title and detail go side by side.
        public var isCompact: Bool

        public var id: String { item.id }
    }

    /// Items that did not fit in the lanes, folded into one "+n more" chip.
    public struct Overflow: Identifiable, Hashable, Sendable {
        public var id: String
        public var y: Double
        public var height: Double
        public var items: [DayCalendarItem]

        public var label: String { "+\(items.count) more" }
        /// The hidden titles, for the chip's tooltip.
        public var tooltip: String { items.map(\.title).joined(separator: "\n") }
    }

    public struct HourMark: Identifiable, Hashable, Sendable {
        public var date: Date
        public var y: Double
        /// The hour on the wall clock, 0 to 23, in the calendar's time zone.
        public var hour: Int

        public var id: Date { date }
    }

    public var rangeStart: Date
    public var rangeEnd: Date
    /// The scale the positions were made with.
    public var pointsPerHour: Double = DayCalendarLayout.defaultPointsPerHour
    public var height: Double
    public var hours: [HourMark]
    public var placed: [Placed]
    public var overflow: [Overflow]
    /// All-day events sit in a strip above the grid.
    public var allDay: [DayCalendarItem]
    /// Where the now line goes, or nil when now is outside the range.
    public var nowY: Double?
    /// A line for the top of the calendar when the day has no meetings.
    public var note: String?

    public static let noMeetingsNote = "No meetings today. Breaks follow your work hours."

    public static let defaultPointsPerHour: Double = 48
    /// Enough for one line of caption text. An event of five minutes, or of
    /// one, is still a row a person can read and click.
    public static let defaultMinimumHeight: Double = 20
    public static let defaultMaxLanes = 3
    /// Below this height the title and the detail share one line.
    public static let compactBelow: Double = 34

    /// - Parameters:
    ///   - workStart, workEnd: today's work hours. The range starts as these
    ///     and grows, by whole hours, to take in anything outside them.
    ///   - calendar: supplies the time zone the hours are labelled in. On a
    ///     day lived elsewhere, pass a calendar in that zone.
    public static func make(items: [DayCalendarItem], workStart: Date, workEnd: Date, now: Date,
                            pointsPerHour: Double = defaultPointsPerHour,
                            minimumHeight: Double = defaultMinimumHeight,
                            maxLanes: Int = defaultMaxLanes,
                            calendar: Calendar = .current) -> DayCalendarLayout {
        let allDay = items.filter(\.isAllDay)
        let dayStart = calendar.startOfDay(for: workStart)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)
            ?? dayStart.addingTimeInterval(86_400)

        // Anything that spills past midnight is cut at the edge of the day.
        let timed: [DayCalendarItem] = items.filter { !$0.isAllDay }.compactMap { item in
            guard item.start < dayEnd, item.end >= dayStart else { return nil }
            var clipped = item
            clipped.start = max(item.start, dayStart)
            clipped.end = min(item.end, dayEnd)
            return clipped
        }

        var first = workStart
        var last = max(workEnd, workStart)
        for item in timed {
            first = min(first, item.start)
            last = max(last, item.end)
        }
        let rangeStart = max(dayStart, floorToHour(first, calendar: calendar))
        var rangeEnd = min(dayEnd, ceilToHour(last, calendar: calendar))
        if rangeEnd <= rangeStart {
            rangeEnd = min(dayEnd, rangeStart.addingTimeInterval(3600))
        }

        // Positions follow elapsed time, not the wall clock, so a day with a
        // clock change is 23 or 25 hours tall and nothing overlaps or gaps.
        let perHour = max(1, pointsPerHour)
        func y(_ date: Date) -> Double { date.timeIntervalSince(rangeStart) * perHour / 3600 }
        let height = y(rangeEnd)

        var hours: [HourMark] = []
        var cursor = rangeStart
        while cursor <= rangeEnd, hours.count < 30 {
            hours.append(HourMark(date: cursor, y: y(cursor),
                                  hour: calendar.component(.hour, from: cursor)))
            guard let next = calendar.date(byAdding: .hour, value: 1, to: cursor), next > cursor else { break }
            cursor = next
        }

        // Each item's drawn box. A short event is as tall as the minimum, and
        // lanes are worked out from the drawn boxes so two short events a few
        // minutes apart do not print on top of each other.
        struct Box { var item: DayCalendarItem; var top: Double; var bottom: Double }
        let floorHeight = max(1, minimumHeight)
        let boxes: [Box] = timed
            .sorted { ($0.start, $1.end, $0.id) < ($1.start, $0.end, $1.id) }
            .map { item in
                var top = y(item.start)
                let natural = y(item.end) - top
                let drawn = max(floorHeight, natural)
                // Keep the last short event inside the grid.
                if top + drawn > height { top = max(0, height - drawn) }
                return Box(item: item, top: top, bottom: top + drawn)
            }

        var placed: [Placed] = []
        var overflow: [Overflow] = []
        let lanesAllowed = max(1, maxLanes)

        var index = 0
        while index < boxes.count {
            // A group is a run of boxes that touch, directly or through one
            // another. Every item in a group shares the same lane count.
            var group = [boxes[index]]
            var bottom = boxes[index].bottom
            index += 1
            while index < boxes.count, boxes[index].top < bottom - 0.5 {
                group.append(boxes[index])
                bottom = max(bottom, boxes[index].bottom)
                index += 1
            }

            var laneBottoms: [Double] = []
            var assigned: [(box: Box, lane: Int)] = []
            var hidden: [Box] = []
            for box in group {
                if let lane = laneBottoms.firstIndex(where: { $0 <= box.top + 0.5 }) {
                    laneBottoms[lane] = box.bottom
                    assigned.append((box, lane))
                } else if laneBottoms.count < lanesAllowed {
                    laneBottoms.append(box.bottom)
                    assigned.append((box, laneBottoms.count - 1))
                } else {
                    hidden.append(box)
                }
            }
            let laneCount = max(1, laneBottoms.count)
            for entry in assigned {
                let boxHeight = entry.box.bottom - entry.box.top
                placed.append(Placed(item: entry.box.item, y: entry.box.top, height: boxHeight,
                                     lane: entry.lane, laneCount: laneCount,
                                     sharesRowWithOverflow: !hidden.isEmpty,
                                     isPast: entry.box.item.end <= now,
                                     isCompact: boxHeight < compactBelow))
            }
            if let firstHidden = hidden.first {
                overflow.append(Overflow(id: "more-\(firstHidden.item.id)", y: firstHidden.top,
                                         height: floorHeight, items: hidden.map(\.item)))
            }
        }

        let nowY: Double? = (now >= rangeStart && now <= rangeEnd) ? y(now) : nil
        let hasMeetings = items.contains { $0.kind == .meeting }
        return DayCalendarLayout(rangeStart: rangeStart, rangeEnd: rangeEnd, pointsPerHour: perHour,
                                 height: height,
                                 hours: hours, placed: placed, overflow: overflow,
                                 allDay: allDay, nowY: nowY,
                                 note: hasMeetings ? nil : noMeetingsNote)
    }

    /// Where a time sits on the grid, in points from its top.
    public func y(for date: Date) -> Double {
        date.timeIntervalSince(rangeStart) * pointsPerHour / 3600
    }

    /// The time at a point on the grid. A drag reads its time from this.
    public func date(atY y: Double) -> Date {
        rangeStart.addingTimeInterval(y * 3600 / max(1, pointsPerHour))
    }

    /// Times as bands on the grid, clipped to it: where a dragged break may
    /// land. A band is at least `minimumHeight` tall, so a single allowed
    /// minute still shows.
    public func bands(for ranges: [TimeRange], minimumHeight: Double = 2) -> [(y: Double, height: Double)] {
        ranges.compactMap { range in
            let top = max(0, y(for: range.start))
            let bottom = min(height, y(for: range.end))
            guard bottom >= top, top <= height else { return nil }
            return (top, max(minimumHeight, bottom - top))
        }
    }

    private static func floorToHour(_ date: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .hour, for: date)?.start ?? date
    }

    private static func ceilToHour(_ date: Date, calendar: Calendar) -> Date {
        guard let interval = calendar.dateInterval(of: .hour, for: date) else { return date }
        return interval.start == date ? date : interval.end
    }
}

// MARK: - Goals as bars

/// One of the four goal bars in the popover and on the Overview.
public struct GoalBar: Identifiable, Hashable, Sendable {
    public var id: String
    public var label: String
    /// "34/60 min", "2/6".
    public var value: String
    /// 0 to 1.
    public var progress: Double
    public var isMet: Bool

    public init(id: String, label: String, done: Int, target: Int, unit: String = "") {
        self.id = id
        self.label = label
        let suffix = unit.isEmpty ? "" : " \(unit)"
        self.value = "\(max(0, done))/\(max(0, target))\(suffix)"
        self.progress = target > 0 ? min(1, max(0, Double(done) / Double(target))) : (done > 0 ? 1 : 0)
        self.isMet = target > 0 && done >= target
    }

    /// Moved, Breaks, Breathing, Lunch, in that order. The Overview adds the
    /// end-of-day reflection, which the popover has no room for.
    public static func today(metrics: DayMetrics, targets: DayTargets,
                             includeReflection: Bool = false) -> [GoalBar] {
        let reflection = includeReflection && targets.reflection > 0
            ? [GoalBar(id: "reflection", label: "Reflection", done: metrics.hasReflection ? 1 : 0,
                       target: targets.reflection)]
            : []
        return [
            GoalBar(id: "moved", label: "Moved", done: metrics.movedMinutes,
                    target: targets.standingMinutes, unit: "min"),
            GoalBar(id: "breaks", label: "Breaks", done: metrics.breaksTaken, target: targets.breaks),
            GoalBar(id: "breathing", label: "Breathing", done: metrics.breathingCount,
                    target: targets.breathing),
            GoalBar(id: "lunch", label: "Lunch", done: metrics.lunchMinutes,
                    target: targets.lunchMinutes, unit: "min"),
        ] + reflection
    }
}

// MARK: - Pace line

public enum DayPaceLine {
    /// "On pace for 5 of 6 breaks." The number is where the day lands if the
    /// rest of it goes like the part already lived.
    public static func text(_ pace: BreakPace) -> String? {
        guard pace.target > 0 else { return nil }
        if pace.done >= pace.target { return "Break target met, \(pace.done) of \(pace.target)." }
        // Too early to project from: say what is true so far.
        guard pace.share >= 0.15 else { return "\(pace.done) of \(pace.target) breaks so far." }
        let projected = min(pace.target, max(pace.done, Int((Double(pace.done) / pace.share).rounded())))
        switch pace.standing {
        case .behind: return "Behind on breaks, on pace for \(projected) of \(pace.target)."
        case .onPace, .ahead: return "On pace for \(projected) of \(pace.target) breaks."
        }
    }

    /// "3 h 12 min in".
    public static func elapsed(minutes: Int) -> String {
        let total = max(0, minutes)
        let hours = total / 60, rest = total % 60
        if hours == 0 { return "\(rest) min in" }
        return rest == 0 ? "\(hours) h in" : "\(hours) h \(rest) min in"
    }
}

// MARK: - Inbox row

/// The popover's one inbox row. Everything waiting on a decision (endings to
/// confirm, the wind-down, lunch, yesterday's wrap-up, a call to stand for)
/// folds into a single line and a Review… button.
public enum InboxLine {
    /// - Parameters:
    ///   - confirmations: breaks whose ending was put off.
    ///   - others: the titles of everything else that is waiting.
    public static func title(confirmations: Int, others: [String]) -> String? {
        let total = max(0, confirmations) + others.count
        guard total > 0 else { return nil }
        if others.isEmpty {
            return confirmations == 1 ? "1 break to confirm" : "\(confirmations) breaks to confirm"
        }
        if total == 1, let only = others.first { return only }
        return "\(total) things to review"
    }
}
