import Foundation

public enum Planner {

    // MARK: Busy ranges

    public static func busyRanges(_ events: [CalendarEvent], clippedTo window: TimeRange? = nil) -> [TimeRange] {
        var ranges = events.filter(\.blocksTime).map(\.range).sorted { $0.start < $1.start }
        if let window {
            ranges = ranges.compactMap { $0.intersection(window) }
        }
        var merged: [TimeRange] = []
        for r in ranges {
            if let last = merged.last, r.start <= last.end.adding(minutes: 1) {
                merged[merged.count - 1] = TimeRange(start: last.start, end: max(last.end, r.end))
            } else {
                merged.append(r)
            }
        }
        return merged
    }

    public static func freeGaps(in window: TimeRange, busy: [TimeRange]) -> [TimeRange] {
        var gaps: [TimeRange] = []
        var cursor = window.start
        for r in busy.sorted(by: { $0.start < $1.start }) {
            if r.start > cursor {
                gaps.append(TimeRange(start: cursor, end: min(r.start, window.end)))
            }
            cursor = max(cursor, r.end)
            if cursor >= window.end { break }
        }
        if cursor < window.end {
            gaps.append(TimeRange(start: cursor, end: window.end))
        }
        return gaps.filter { $0.minutes >= 1 }
    }

    // MARK: Stats

    /// Kept for callers that predate `Meetings`. "Meeting" here means a busy
    /// block with another participant, not any focus block.
    public static func meetingMinutes(_ events: [CalendarEvent], in window: TimeRange) -> Int {
        Meetings.minutes(events, in: window)
    }

    public static func longestMeeting(_ events: [CalendarEvent]) -> Int {
        Meetings.longestMeeting(events)
    }

    /// Longest run of back-to-back calls. A gap of 5 minutes or less counts as back-to-back.
    public static func longestBackToBack(_ events: [CalendarEvent], toleranceMinutes: Int = 5) -> Int {
        let sorted = events.filter(\.blocksTime).sorted { $0.start < $1.start }
        guard !sorted.isEmpty else { return 0 }
        var best = 0
        var runStart = sorted[0].start
        var runEnd = sorted[0].end
        for e in sorted.dropFirst() {
            if e.start <= runEnd.adding(minutes: toleranceMinutes) {
                runEnd = max(runEnd, e.end)
            } else {
                best = max(best, TimeRange.minutesBetween(runStart, runEnd))
                runStart = e.start
                runEnd = e.end
            }
        }
        best = max(best, TimeRange.minutesBetween(runStart, runEnd))
        return best
    }

    // MARK: Standing rules

    public static func standingSuggestion(for event: CalendarEvent,
                                          rules: [StandingRule]) -> (target: StandingTarget, rule: StandingRule)? {
        guard event.blocksTime else { return nil }
        let excludes = rules.filter { $0.isExclude && $0.matches(event) }
        if !excludes.isEmpty { return nil }
        guard let include = rules.first(where: { !$0.isExclude && $0.matches(event) }) else { return nil }
        return (include.target, include)
    }

    // MARK: Day plan

    public static func plan(events: [CalendarEvent],
                            date: Date,
                            settings: AppSettings,
                            calendar: Calendar = .current) -> DayPlan? {
        guard let hours = settings.schedule(for: date, calendar: calendar) else { return nil }
        let window = hours.start.window(to: hours.end, on: date, calendar: calendar)
        let workStart = window.start
        let workEnd = window.end

        let relevant = events.filter { $0.blocksTime && $0.end > window.start && $0.start < window.end }
        let busy = busyRanges(relevant, clippedTo: window)
        let gaps = freeGaps(in: window, busy: busy)

        let lunch = settings.lunchWindowStart.window(to: settings.lunchWindowEnd,
                                                    on: date, calendar: calendar)
        // Intersect before constructing the range. Constructing an inverted
        // range would silently swap the ends and create a "lunch gap" outside
        // the working day.
        let clippedLunchStart = max(lunch.start, workStart)
        let clippedLunchEnd = min(lunch.end, workEnd)
        let lunchWindow: TimeRange? = clippedLunchEnd > clippedLunchStart
            ? TimeRange(start: clippedLunchStart, end: clippedLunchEnd)
            : nil
        let lunchGaps = lunchWindow.map { window in
            gaps.compactMap { $0.intersection(window) }
                .filter { $0.minutes >= settings.lunchTargetMinutes }
        } ?? []
        let lunchGap = lunchGaps.max { $0.minutes < $1.minutes }

        let suggestions: [StandingSuggestion] = relevant.compactMap { event in
            guard let match = standingSuggestion(for: event, rules: settings.standingRules),
                  event.start >= workStart else { return nil }
            return StandingSuggestion(id: "suggest-" + event.id, event: event,
                                      target: match.target, rule: match.rule,
                                      leadMinutes: settings.standingLeadMinutes)
        }

        var timeline: [PlanItem] = []

        // Meetings
        for e in relevant.sorted(by: { $0.start < $1.start }) {
            let match = standingSuggestion(for: e, rules: settings.standingRules)
            let chip: String
            let style: String
            if let match {
                chip = match.target.title
                style = "accent"
            } else {
                chip = "Busy"
                style = "plain"
            }
            let detail = e.attendeeCount.map { "\($0) people" } ?? ""
            timeline.append(PlanItem(id: "meet-" + e.id, kind: .meeting, start: e.start, end: e.end,
                                     title: e.title, detail: detail, chip: chip, chipStyle: style))
        }

        // Lunch is placed first: when it shares a gap with the generic break
        // card, the two used to render on top of each other.
        let lunchItem: TimeRange? = lunchGap.map { gap in
            let start = max(gap.start, lunchWindow?.start ?? gap.start)
            let end = start.adding(minutes: min(max(settings.lunchTargetMinutes, 30), gap.minutes))
            return TimeRange(start: start, end: end)
        }

        // Break opportunities: one per qualifying gap, plus one after long blocks.
        let blocks = longBlocks(in: relevant, block: settings.longMeetingMinutes,
                                run: settings.backToBackMinutes)
        for gap in gaps where gap.minutes >= 5 {
            let length = gap.minutes >= 30 ? 30 : 5
            let start = gap.start
            let end = start.adding(minutes: min(length, gap.minutes))
            // The lunch card is the better suggestion for that slot.
            if let lunchItem, start < lunchItem.end, lunchItem.start < end { continue }
            var item = PlanItem(id: "break-\(Int(start.timeIntervalSince1970))",
                                kind: .breakOpportunity, start: start, end: end,
                                title: length >= 30 ? "Standing block or walk" : "Movement break",
                                detail: "Suggested · confirm to count", chip: "Break", chipStyle: "plain")
            // The block that ended immediately before this gap, not the last
            // long block anywhere in the day.
            if let block = blocks.filter({ $0.end <= gap.start }).max(by: { $0.end < $1.end }),
               gap.start.timeIntervalSince(block.end) < 60 {
                item.title = "Break after a long block"
                item.detail = "\(block.minutes) min of calls"
                item.chip = "After long block"
            }
            timeline.append(item)
        }

        if let lunchItem {
            timeline.append(PlanItem(id: "lunch-\(Int(lunchItem.start.timeIntervalSince1970))",
                                     kind: .lunch, start: lunchItem.start, end: lunchItem.end,
                                     title: "Lunch away from desk", detail: "Protected window",
                                     chip: "Protected", chipStyle: "warn"))
        }

        // Wind-down. A configured time outside today's hours (a late shift, a
        // short day) would otherwise land after quitting time; fall back to the
        // last quarter hour of the day instead.
        // A focus block is not a call, and the card must not spill past the
        // configured end of the workday.
        let lastMeetingEnd = Meetings.meetingEvents(relevant).map(\.end).max()
        var windDown = settings.windDown.date(on: date, calendar: calendar)
        if windDown < workStart || windDown >= workEnd {
            windDown = workEnd.adding(minutes: -15)
        }
        if let lastMeetingEnd, lastMeetingEnd > windDown, lastMeetingEnd < workEnd {
            windDown = lastMeetingEnd
        }
        windDown = min(windDown, workEnd.adding(minutes: -1))
        let windDownEnd = min(windDown.adding(minutes: 15), workEnd)
        if windDownEnd > windDown {
            timeline.append(PlanItem(id: "wind-\(Int(windDown.timeIntervalSince1970))",
                                     kind: .windDown, start: windDown, end: windDownEnd,
                                     title: "Wind-down and reflection", detail: "",
                                     chip: "Reflect", chipStyle: "plain"))
        }

        timeline.sort { $0.start < $1.start }

        return DayPlan(events: relevant.sorted { $0.start < $1.start },
                       workStart: workStart,
                       workEnd: workEnd,
                       meetingMinutes: Meetings.minutes(relevant, in: window),
                       longestMeetingMinutes: Meetings.longestMeeting(relevant),
                       longestBackToBackMinutes: Meetings.longestBackToBack(relevant),
                       freeGaps: gaps,
                       lunchWindow: lunchWindow,
                       lunchGap: lunchGap,
                       standingSuggestions: suggestions,
                       timeline: timeline)
    }

    /// Long runs of actual meetings, not focus blocks or a school run. The
    /// prompt and the plan card both say "of calls", so both must use the
    /// meeting definition rather than every busy block.
    public static func longBlocks(in events: [CalendarEvent], block: Int, run: Int) -> [TimeRange] {
        let meetings = Meetings.meetingEvents(events)
        var candidates = meetings.filter { $0.minutes >= block }.map(\.range)
        candidates += backToBackRuns(meetings).filter { $0.minutes >= run }
        return candidates
    }

    /// The most recent long block (60+ meeting or 90+ back-to-back run) that ended before now.
    public static func longBlockEndingBefore(_ date: Date, events: [CalendarEvent],
                                             settings: AppSettings) -> TimeRange? {
        longBlocks(in: events, block: settings.longMeetingMinutes,
                   run: settings.backToBackMinutes)
            .filter { $0.end <= date }.max { $0.end < $1.end }
    }

    public static func backToBackRuns(_ events: [CalendarEvent],
                                      toleranceMinutes: Int = Tuning.backToBackGapMinutes) -> [TimeRange] {
        let sorted = events.filter(\.blocksTime).sorted { $0.start < $1.start }
        guard !sorted.isEmpty else { return [] }
        var runs: [TimeRange] = []
        var start = sorted[0].start
        var end = sorted[0].end
        for e in sorted.dropFirst() {
            if e.start <= end.adding(minutes: toleranceMinutes) {
                end = max(end, e.end)
            } else {
                runs.append(TimeRange(start: start, end: end))
                start = e.start
                end = e.end
            }
        }
        runs.append(TimeRange(start: start, end: end))
        return runs
    }
}
