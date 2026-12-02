import Foundation

// When next week crosses the load limit, a number is not much help. This names
// the meetings that would bring it back under, cheapest to give up first, and
// the open blocks worth protecting. Read-only: nothing is declined or booked.

public enum TrimAction: String, Sendable {
    case decline, shorten, answer

    public var label: String {
        switch self {
        case .decline: return "Decline"
        case .shorten: return "Ask for half"
        case .answer: return "Answer"
        }
    }
}

public struct TrimCandidate: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var action: TrimAction
    /// Occupied minutes the week loses if the suggestion is followed.
    public var savedMinutes: Int
    public var reasons: [String]

    public var minutes: Int { TimeRange.minutesBetween(start, end) }
}

public struct TrimPlan: Equatable, Sendable {
    /// Occupied minutes above the stricter of the two limits.
    public var overMinutes: Int
    public var candidates: [TrimCandidate]
    /// Open stretches of at least 90 minutes inside work hours.
    public var focusBlocks: [TimeRange]

    public var savedMinutes: Int { candidates.reduce(0) { $0 + $1.savedMinutes } }
    public var coversTheGap: Bool { savedMinutes >= overMinutes }

    public var summary: String {
        let over = Fmt.duration(overMinutes)
        guard !candidates.isEmpty else {
            return "Next week is \(over) over your limit, and every meeting on it is one you accepted, short and small. Nothing stands out as easy to drop."
        }
        let saved = Fmt.duration(savedMinutes)
        return coversTheGap
            ? "Next week is \(over) over your limit. These \(Fmt.count(candidates.count, "change")) give back \(saved), which brings it under."
            : "Next week is \(over) over your limit. These \(Fmt.count(candidates.count, "change")) give back \(saved); the rest needs a harder call."
    }

    /// Plain text for pasting into a note or a message to yourself.
    public func text() -> String {
        var lines = [summary, ""]
        for candidate in candidates {
            let when = "\(Fmt.weekdayShort.string(from: candidate.start)) \(Fmt.time.string(from: candidate.start))"
            lines.append("- \(candidate.action.label): \(candidate.title) (\(when), \(candidate.minutes) min). \(candidate.reasons.joined(separator: ", ")).")
        }
        if !focusBlocks.isEmpty {
            lines.append("")
            lines.append("Open blocks worth protecting:")
            for block in focusBlocks {
                lines.append("- \(Fmt.weekdayShort.string(from: block.start)) \(Fmt.time.string(from: block.start))–\(Fmt.time.string(from: block.end))")
            }
        }
        return lines.joined(separator: "\n")
    }
}

extension Meetings {
    static let trimLimit = 6
    static let focusBlockMinimum = 90
    static let focusBlockMaximum = 120

    /// The occupied minutes a week may hold before the warning fires.
    public static func limitMinutes(settings: AppSettings) -> Int {
        let byHours = max(1, settings.meetingWarningHours) * 60
        let byLoad = fixedWeekMinutes * max(1, settings.meetingWarningLoadPercent) / 100
        return min(byHours, byLoad)
    }

    private static func occupied(_ events: [CalendarEvent]) -> Int {
        merge(events.map(\.range)).reduce(0) { $0 + $1.minutes }
    }

    /// nil when the week is inside the limit.
    public static func trimPlan(weekStart: Date, events: [CalendarEvent], settings: AppSettings,
                                calendar: Calendar = .current) -> TrimPlan? {
        let end = weekEnd(for: weekStart, calendar: calendar)
        let week = events.filter { $0.start >= weekStart && $0.start < end }
        var remaining = week.filter(countsInHours)
        let over = occupied(remaining) - limitMinutes(settings: settings)
        guard over > 0 else { return nil }

        struct Scored {
            var event: CalendarEvent
            var score: Int
            var reasons: [String]
            var action: TrimAction
        }
        let all = remaining
        let scored: [Scored] = all.compactMap { event in
            var score = 0
            var reasons: [String] = []
            var action = TrimAction.decline
            switch response(event) {
            case .needsAction:
                score += 3
                reasons.append("you have not answered")
                action = .answer
            case .tentative:
                score += 2
                reasons.append("you are only tentative")
            default:
                break
            }
            if all.contains(where: { $0.id != event.id && $0.range.overlaps(event.range) }) {
                score += 3
                reasons.append("it overlaps another meeting")
            }
            let others = otherParticipants(event)
            if others >= 7 {
                score += 2
                reasons.append("\(others + 1) people, so it can run without you")
            }
            if event.isRecurring {
                score += 1
                reasons.append("it repeats, so missing one costs little")
            }
            if event.minutes >= 60 {
                score += 1
                reasons.append("it runs \(event.minutes) min")
                // A long meeting with nothing else against it is one to
                // shorten, not to walk away from.
                if reasons.count == 1 { action = .shorten }
            }
            guard score > 0 else { return nil }
            return Scored(event: event, score: score, reasons: reasons, action: action)
        }
        .sorted {
            ($0.score, $0.event.minutes, $1.event.start) > ($1.score, $1.event.minutes, $0.event.start)
        }

        var candidates: [TrimCandidate] = []
        var covered = 0
        for item in scored where covered < over && candidates.count < trimLimit {
            let without = remaining.filter { $0.id != item.event.id }
            let marginal = occupied(remaining) - occupied(without)
            let saved = item.action == .shorten ? min(marginal, item.event.minutes / 2) : marginal
            // Dropping one side of a full overlap frees no time by itself.
            guard saved > 0 else { continue }
            if item.action != .shorten { remaining = without }
            covered += saved
            candidates.append(TrimCandidate(id: item.event.id, title: item.event.title,
                                            start: item.event.start, end: item.event.end,
                                            action: item.action, savedMinutes: saved,
                                            reasons: item.reasons))
        }

        return TrimPlan(overMinutes: over, candidates: candidates,
                        focusBlocks: focusBlocks(weekStart: weekStart, events: week,
                                                 settings: settings, calendar: calendar))
    }

    /// The longest open stretch of each workday, when it is worth protecting.
    public static func focusBlocks(weekStart: Date, events: [CalendarEvent], settings: AppSettings,
                                   calendar: Calendar = .current, limit: Int = 3) -> [TimeRange] {
        var blocks: [TimeRange] = []
        for offset in 0..<7 {
            let date = DayKey.adding(days: offset, to: weekStart, calendar: calendar)
            guard !settings.isConfiguredOffDay(date, calendar: calendar),
                  let work = settings.workRange(for: date, calendar: calendar) else { continue }
            let busy = merge(events.filter(\.blocksTime).compactMap { $0.range.intersection(work) })
            guard let longest = subtract(work, minus: busy).max(by: { $0.minutes < $1.minutes }),
                  longest.minutes >= focusBlockMinimum else { continue }
            let length = min(longest.minutes, focusBlockMaximum)
            blocks.append(TimeRange(start: longest.start, end: longest.start.adding(minutes: length)))
        }
        // Earliest first; with more than `limit`, keep the longest ones.
        let kept = blocks.sorted { ($0.minutes, $1.start) > ($1.minutes, $0.start) }.prefix(limit)
        return kept.sorted { $0.start < $1.start }
    }
}
