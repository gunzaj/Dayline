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

    /// What the rules alone say about an event.
    public static func standingSuggestion(for event: CalendarEvent,
                                          rules: [StandingRule]) -> (target: StandingTarget, rule: StandingRule)? {
        guard event.blocksTime else { return nil }
        let excludes = rules.filter { $0.isExclude && $0.matches(event) }
        if !excludes.isEmpty { return nil }
        guard let include = rules.first(where: { !$0.isExclude && $0.matches(event) }) else { return nil }
        return (include.target, include)
    }

    /// The rules with the user's own choice for this occurrence on top. A
    /// choice of sitting removes the suggestion; a desk or pad choice adds one
    /// even where no rule matched.
    public static func standingSuggestion(for event: CalendarEvent, rules: [StandingRule],
                                          choices: [String: StandingChoice])
        -> (target: StandingTarget, rule: StandingRule?, isManual: Bool)? {
        guard event.blocksTime else { return nil }
        let ruled = standingSuggestion(for: event, rules: rules)
        guard let choice = choices[event.id] else {
            return ruled.map { ($0.target, $0.rule, false) }
        }
        guard let target = choice.target else { return nil }
        return (target, ruled?.rule, true)
    }

    // MARK: Day plan

    public static func plan(events: [CalendarEvent],
                            date: Date,
                            settings: AppSettings,
                            standingChoices: [String: StandingChoice] = [:],
                            meetings: MeetingContext? = nil,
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

        func activity(_ event: CalendarEvent) -> MeetingActivity? {
            meetingActivity(for: event, rules: settings.standingRules, choices: standingChoices,
                            context: meetings)
        }
        let suggestions: [StandingSuggestion] = relevant.compactMap { event in
            guard let match = activity(event), event.start >= workStart else { return nil }
            return StandingSuggestion(id: "suggest-" + event.id, event: event,
                                      target: match.target, rule: match.rule,
                                      isManual: match.source == .choice,
                                      leadMinutes: settings.standingLeadMinutes,
                                      source: meetings == nil ? nil : match.source)
        }

        var timeline: [PlanItem] = []

        // Meetings
        for e in relevant.sorted(by: { $0.start < $1.start }) {
            let match = activity(e)
            let chip: String
            let style: String
            if let match {
                chip = match.target.title
                style = "accent"
            } else if standingChoices[e.id] == .sitting
                        || (meetings != nil && Meetings.isMeetingCandidate(e)) {
                // A call taken sitting can still be moved to the desk or pad.
                chip = StandingChoice.sitting.title
                style = "plain"
            } else {
                chip = "Busy"
                style = "plain"
            }
            var detail = e.attendeeCount.map { "\($0) people" } ?? ""
            if meetings != nil, let match, e.start >= workStart {
                detail += (detail.isEmpty ? "" : " · ") + match.source.note
            }
            timeline.append(PlanItem(id: "meet-" + e.id, kind: .meeting, start: e.start, end: e.end,
                                     title: e.title, detail: detail, chip: chip, chipStyle: style,
                                     eventID: e.id))
        }

        // Lunch is placed first: when it shares a gap with the generic break
        // card, the two used to render on top of each other.
        let lunchItem: TimeRange? = lunchGap.map { gap in
            let start = max(gap.start, lunchWindow?.start ?? gap.start)
            let end = start.adding(minutes: min(max(settings.lunchTargetMinutes, 30), gap.minutes))
            return TimeRange(start: start, end: end)
        }

        // Break slots: one where each break is expected to come due, so the
        // plan shows the day the engine will actually run.
        let blocks = longBlocks(in: relevant, block: settings.longMeetingMinutes,
                                run: settings.backToBackMinutes)
        let slots = breakSlots(window: window, gaps: gaps, lunch: lunchItem, blocks: blocks,
                               interval: BreakEngine.interval(settings, health: HealthSnapshot()))
        for (index, slot) in slots.enumerated() {
            let start = slot.start
            let room = TimeRange.minutesBetween(start, slot.gap.end)
            let next = index + 1 < slots.count ? slots[index + 1].start : slot.gap.end
            var item = PlanItem(id: "break-\(Int(start.timeIntervalSince1970))",
                                kind: .breakOpportunity, start: start,
                                end: start.adding(minutes: min(5, room)),
                                title: room < 5 ? "Micro-break" : "Movement break",
                                detail: "Suggested · confirm to count", chip: "Break", chipStyle: "plain",
                                gapEnd: slot.gap.end, until: min(next, slot.gap.end))
            // The block that ended immediately before this slot, not the last
            // long block anywhere in the day.
            if let block = blocks.filter({ $0.end <= start }).max(by: { $0.end < $1.end }),
               start.timeIntervalSince(block.end) < 60 {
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

    /// Where breaks are expected to land. The first comes one interval after
    /// the day starts and each next one an interval after the last. A break
    /// that falls due during a meeting waits for the gap after it, the end of
    /// a long block asks for one straight away, and lunch counts as a break.
    public static func breakSlots(window: TimeRange, gaps: [TimeRange], lunch: TimeRange?,
                                  blocks: [TimeRange], interval: Int) -> [(start: Date, gap: TimeRange)] {
        let step = max(20, interval)
        let sortedGaps = gaps.sorted { $0.start < $1.start }
        var slots: [(start: Date, gap: TimeRange)] = []
        var cursor = window.start
        var lunchAhead = lunch
        // A day cannot hold more breaks than this; the bound only guards
        // against a loop that fails to advance.
        for _ in 0..<96 {
            var due = cursor.adding(minutes: step)
            if let blockEnd = blocks.map(\.end).filter({ $0 > cursor && $0 < due }).min() {
                due = blockEnd
            }
            guard due < window.end,
                  let gap = sortedGaps.first(where: {
                      $0.end > due && TimeRange.minutesBetween(max(due, $0.start), $0.end) >= 2
                  }) else { break }
            let start = max(due, gap.start)
            if let meal = lunchAhead, start.adding(minutes: 5) > meal.start {
                lunchAhead = nil
                cursor = max(cursor, meal.end)
                continue
            }
            slots.append((start, gap))
            cursor = start.adding(minutes: 5)
        }
        return slots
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
