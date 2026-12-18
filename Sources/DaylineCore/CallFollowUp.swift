import Foundation

// Picking the walking pad or the standing desk for a call is a plan, not a
// session: only a logged session counts. When a call picked that way ends
// and nothing was logged for it, Dayline asks whether it happened, instead
// of crediting the plan or losing the minutes.

public enum CallFollowUp {
    /// Calls shorter than this are not worth asking about.
    public static let minimumMinutes = 5

    /// One ended call to ask about, and where it was meant to be taken.
    public struct Ask: Hashable, Sendable {
        public var event: CalendarEvent
        public var choice: StandingChoice

        public init(event: CalendarEvent, choice: StandingChoice) {
            self.event = event
            self.choice = choice
        }

        /// "walk" or "stand", for the question.
        public var verb: String { choice == .pad ? "walk" : "stand" }
    }

    /// The calls in `events` that were picked by hand for walking or
    /// standing (for this occurrence, or "Always" for the title), have ended
    /// by `now`, and have nothing logged for them. A session started for the
    /// call, one that covered it, an earlier answer and "Not this one" all
    /// count as logged. Oldest first.
    public static func unlogged(events: [CalendarEvent],
                                choices: [String: StandingChoice],
                                remembered: [String: StandingChoice],
                                breaks: [BreakEvent],
                                dismissed: Set<String>,
                                now: Date) -> [Ask] {
        let handled = Set(breaks.compactMap(\.sourceEventID))
        let sessions = breaks.filter { $0.startedAt != nil && $0.outcome != .skipped }
        return events.compactMap { event -> Ask? in
            guard event.blocksTime, event.end <= now, event.minutes >= minimumMinutes,
                  !handled.contains(event.id), !dismissed.contains(event.id) else { return nil }
            // The occurrence's own choice wins, "Sitting" included, as in the plan.
            let pick = choices[event.id] ?? remembered[MeetingHabits.titleKey(event.title)]
            guard let pick, pick != .sitting else { return nil }
            guard !sessions.contains(where: { MeetingHabits.covers($0, event) }) else { return nil }
            return Ask(event: event, choice: pick)
        }
        .sorted { $0.event.end < $1.event.end }
    }
}
