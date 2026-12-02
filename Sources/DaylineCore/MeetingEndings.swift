import Foundation

// A meeting that finishes early is still on the calendar until its planned
// end. When the user says it is over, the event is cut at that moment so the
// gap that opened is free time: breaks stop waiting and the minutes are not
// counted as meeting time.

public enum MeetingEndings {
    /// Cuts each event at its recorded ending. An ending only applies inside
    /// the event it was recorded for, so a recurring ID from another day and
    /// an event that was rescheduled later are left alone.
    public static func apply(_ events: [CalendarEvent], endings: [String: Date]) -> [CalendarEvent] {
        guard !endings.isEmpty else { return events }
        return events.map { event in
            guard let ended = endings[event.id], ended > event.start, ended < event.end else {
                return event
            }
            var cut = event
            cut.end = ended
            return cut
        }
    }
}
