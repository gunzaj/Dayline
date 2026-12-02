import Foundation

// Lunch is protected inside Dayline, but colleagues book against the calendar.
// With the hold switched on, Dayline keeps one busy "Lunch" event a day in a
// calendar the user picks. This is the only thing Dayline ever writes to a
// calendar, it is off by default, and it only ever touches events it created
// itself, recognised by the marker URL.
//
// The decision of what to create, move or remove is pure and lives here; the
// app only carries it out.

public enum LunchHold {
    /// Stored as the event's URL. An event without it is never Dayline's.
    public static let marker = "dayline://lunch-hold"
    public static let title = "Lunch"
    /// The marker is repeated in the notes because some calendar servers
    /// drop an event's URL, and a hold Dayline cannot recognise would be
    /// duplicated every sync and read back as a meeting over lunch.
    public static let note = "Held by Dayline so nobody books over lunch. Switch it off in Dayline → Settings → Calendar.\n\n" + marker

    public static func isHold(url: String?, notes: String?) -> Bool {
        url == marker || (notes?.contains(marker) ?? false)
    }
    /// Holds are kept from today this many days ahead.
    public static let horizonDays = 14

    /// A hold already in the calendar.
    public struct Existing: Equatable, Sendable {
        public var id: String
        public var range: TimeRange

        public init(id: String, range: TimeRange) {
            self.id = id
            self.range = range
        }
    }

    public enum Change: Equatable, Sendable {
        case create(TimeRange)
        case move(id: String, to: TimeRange)
        case remove(id: String)
    }

    /// Where lunch goes on one day: the target length, as close to the middle
    /// of the lunch window as the day's meetings allow. nil when the day is
    /// not worked or no gap in the window is long enough.
    public static func slot(events: [CalendarEvent], date: Date, settings: AppSettings,
                            calendar: Calendar = .current) -> TimeRange? {
        guard let plan = Planner.plan(events: events, date: date, settings: settings, calendar: calendar),
              let window = plan.lunchWindow, let gap = plan.lunchGap else { return nil }
        let length = TimeInterval(settings.lunchTargetMinutes * 60)
        guard gap.end.timeIntervalSince(gap.start) >= length else { return nil }
        let middle = window.start.addingTimeInterval(window.end.timeIntervalSince(window.start) / 2)
        var start = middle.addingTimeInterval(-length / 2)
        start = max(gap.start, min(start, gap.end.addingTimeInterval(-length)))
        // Calendars read better on the quarter hour, when the gap allows it.
        let quarter: TimeInterval = 15 * 60
        let snapped = Date(timeIntervalSinceReferenceDate:
            (start.timeIntervalSinceReferenceDate / quarter).rounded() * quarter)
        if snapped >= gap.start, snapped.addingTimeInterval(length) <= gap.end { start = snapped }
        return TimeRange(start: start, end: start.addingTimeInterval(length))
    }

    /// A hold the user dragged somewhere sensible stays where they put it.
    static func isStillGood(_ hold: TimeRange, events: [CalendarEvent], date: Date,
                            settings: AppSettings, calendar: Calendar) -> Bool {
        let window = settings.lunchWindowStart.window(to: settings.lunchWindowEnd,
                                                      on: date, calendar: calendar)
        guard hold.start >= window.start, hold.end <= window.end,
              hold.minutes >= settings.lunchTargetMinutes else { return false }
        return !events.contains { $0.blocksTime && $0.range.overlaps(hold) }
    }

    /// What has to change so that every worked day ahead has exactly one hold
    /// that fits. Calling it again after applying the result returns nothing,
    /// which is what stops a write from triggering another write.
    public static func changes(eventsByDay: [String: [CalendarEvent]], existing: [Existing],
                               settings: AppSettings, offDays: Set<String>, now: Date,
                               enabled: Bool = true,
                               knownThrough: Date? = nil,
                               calendar: Calendar = .current) -> [Change] {
        let today = DayKey.startOfDay(now, calendar: calendar)
        // Never plan a day whose meetings have not been read: a hold placed
        // blind could land on top of one.
        let horizon = min(DayKey.adding(days: horizonDays, to: today, calendar: calendar),
                          knownThrough ?? .distantFuture)
        // Yesterday's lunch is history. Never rewrite it.
        let upcoming = existing.filter { $0.range.start >= today && $0.range.start < horizon }
            .sorted { $0.range.start < $1.range.start }
        guard enabled else {
            return upcoming.filter { $0.range.end > now }.map { .remove(id: $0.id) }
        }
        let byDay = Dictionary(grouping: upcoming) { DayKey.make($0.range.start, calendar: calendar) }

        var result: [Change] = []
        for offset in 0..<horizonDays {
            let date = DayKey.adding(days: offset, to: today, calendar: calendar)
            guard date < horizon else { break }
            let key = DayKey.make(date, calendar: calendar)
            var holds = byDay[key] ?? []
            // One hold a day. Extras come from a crash between create and save.
            for extra in holds.dropFirst() { result.append(.remove(id: extra.id)) }
            holds = Array(holds.prefix(1))
            let current = holds.first

            // A hold that has started, or a lunch window that is over, is
            // today's history already.
            if let current, current.range.start <= now { continue }
            let window = settings.lunchWindowStart.window(to: settings.lunchWindowEnd,
                                                          on: date, calendar: calendar)
            if offset == 0, now >= window.end { continue }

            let events = eventsByDay[key] ?? []
            let worked = !offDays.contains(key) && !settings.isConfiguredOffDay(date, calendar: calendar)
            guard worked else {
                if let current { result.append(.remove(id: current.id)) }
                continue
            }
            if let current, isStillGood(current.range, events: events, date: date,
                                        settings: settings, calendar: calendar) {
                continue
            }
            var wanted = slot(events: events, date: date, settings: settings, calendar: calendar)
            // Never book a lunch that has already begun.
            if let slot = wanted, slot.start <= now { wanted = nil }
            switch (current, wanted) {
            case (let current?, let wanted?):
                result.append(.move(id: current.id, to: wanted))
            case (let current?, nil):
                result.append(.remove(id: current.id))
            case (nil, let wanted?):
                result.append(.create(wanted))
            case (nil, nil):
                break
            }
        }
        return result
    }
}
