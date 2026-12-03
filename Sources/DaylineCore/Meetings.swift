import Foundation

// MARK: - Attendance

/// Your own response to an invitation. EventKit exposes this per attendee;
/// older snapshots have no value, which is treated as accepted.
public enum MeetingResponse: String, Codable, Hashable, Sendable {
    case accepted, tentative, needsAction, declined, unknown

    public var title: String {
        switch self {
        case .accepted: return "Accepted"
        case .tentative: return "Tentative"
        case .needsAction: return "No response"
        case .declined: return "Declined"
        case .unknown: return "No response record"
        }
    }
}

/// A call the app saw through the camera or microphone. Sessions are stored
/// raw; the weekly analysis decides whether they replace a calendar meeting or
/// count as an ad-hoc call.
public struct TalkSession: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var start: Date
    public var end: Date
    public var appName: String
    public var bundleID: String?
    public var usedCamera: Bool
    public var usedMicrophone: Bool

    public init(id: String = IDGen.make("talk"), start: Date, end: Date,
                appName: String, bundleID: String? = nil,
                usedCamera: Bool = false, usedMicrophone: Bool = false) {
        self.id = id
        self.start = min(start, end)
        self.end = max(start, end)
        self.appName = appName
        self.bundleID = bundleID
        self.usedCamera = usedCamera
        self.usedMicrophone = usedMicrophone
    }

    public var range: TimeRange { TimeRange(start: start, end: end) }
    public var minutes: Int { range.minutes }
    public var seconds: TimeInterval { end.timeIntervalSince(start) }
    public var signal: String {
        if usedCamera && usedMicrophone { return "Camera and microphone" }
        if usedCamera { return "Camera" }
        if usedMicrophone { return "Microphone" }
        return "Call"
    }
}

// MARK: - Exceptions

public enum MeetingExceptionReason: String, Codable, CaseIterable, Hashable, Sendable {
    case noOtherParticipants, declined, cancelled, allDay, free, noResponse

    // `noResponse` is no longer produced: an unanswered invitation counts as a
    // scheduled meeting until it is declined. The case stays so weeks frozen
    // before that change still decode.

    public var title: String {
        switch self {
        case .noOtherParticipants: return "No other participants"
        case .declined: return "Declined"
        case .cancelled: return "Cancelled"
        case .allDay: return "All-day"
        case .free: return "Marked free"
        case .noResponse: return "No response"
        }
    }

    public var symbol: String {
        switch self {
        case .noOtherParticipants: return "person.crop.circle.badge.xmark"
        case .declined: return "xmark.circle"
        case .cancelled: return "slash.circle"
        case .allDay: return "calendar"
        case .free: return "circle.dashed"
        case .noResponse: return "questionmark.circle"
        }
    }
}

public struct MeetingException: Codable, Identifiable, Hashable, Sendable {
    public var eventID: String
    public var title: String
    public var start: Date
    public var end: Date
    public var reason: MeetingExceptionReason
    public var minutes: Int

    public var id: String { eventID + "-" + reason.rawValue }

    public init(eventID: String, title: String, start: Date, end: Date,
                reason: MeetingExceptionReason, minutes: Int) {
        self.eventID = eventID
        self.title = title
        self.start = start
        self.end = end
        self.reason = reason
        self.minutes = minutes
    }
}

// MARK: - Week stats

public struct MeetingDayStats: Codable, Identifiable, Hashable, Sendable {
    public var dayKey: String
    public var date: Date
    public var acceptedMeetings: Int
    public var tentativeMeetings: Int
    public var noResponseMeetings: Int
    public var occupiedMinutes: Int
    public var adHocMinutes: Int
    public var conflictCount: Int

    public var id: String { dayKey }

    public init(dayKey: String, date: Date, acceptedMeetings: Int = 0,
                tentativeMeetings: Int = 0, noResponseMeetings: Int = 0,
                occupiedMinutes: Int = 0,
                adHocMinutes: Int = 0, conflictCount: Int = 0) {
        self.dayKey = dayKey
        self.date = date
        self.acceptedMeetings = acceptedMeetings
        self.tentativeMeetings = tentativeMeetings
        self.noResponseMeetings = noResponseMeetings
        self.occupiedMinutes = occupiedMinutes
        self.adHocMinutes = adHocMinutes
        self.conflictCount = conflictCount
    }

    private enum CodingKeys: String, CodingKey {
        case dayKey, date, acceptedMeetings, tentativeMeetings, noResponseMeetings
        case occupiedMinutes, adHocMinutes, conflictCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dayKey = try c.decode(String.self, forKey: .dayKey)
        date = try c.decode(Date.self, forKey: .date)
        acceptedMeetings = try c.decodeIfPresent(Int.self, forKey: .acceptedMeetings) ?? 0
        tentativeMeetings = try c.decodeIfPresent(Int.self, forKey: .tentativeMeetings) ?? 0
        // Weeks frozen before unanswered events counted have no such key.
        noResponseMeetings = try c.decodeIfPresent(Int.self, forKey: .noResponseMeetings) ?? 0
        occupiedMinutes = try c.decodeIfPresent(Int.self, forKey: .occupiedMinutes) ?? 0
        adHocMinutes = try c.decodeIfPresent(Int.self, forKey: .adHocMinutes) ?? 0
        conflictCount = try c.decodeIfPresent(Int.self, forKey: .conflictCount) ?? 0
    }
}

public struct MeetingWeekStats: Codable, Identifiable, Hashable, Sendable {
    public var weekKey: String
    public var weekStart: Date
    public var acceptedMeetings: Int
    public var tentativeMeetings: Int
    public var noResponseMeetings: Int
    public var occupiedMinutes: Int
    public var volumeMinutes: Int
    public var scheduledMinutes: Int
    public var actualTalkMinutes: Int
    public var adHocMinutes: Int
    public var conflictCount: Int
    public var conflictMinutes: Int
    public var loadPercent: Double
    public var days: [MeetingDayStats]
    public var exceptions: [MeetingException]
    public var frozen: Bool
    public var frozenAt: Date?
    public var hasData: Bool

    public var id: String { weekKey }

    public var occupiedHours: Double { Double(occupiedMinutes) / 60.0 }
    public var scheduledHours: Double { Double(scheduledMinutes) / 60.0 }
    public var adHocHours: Double { Double(adHocMinutes) / 60.0 }
    public var actualTalkHours: Double { Double(actualTalkMinutes) / 60.0 }

    /// Meetings the week is planned around: accepted, tentative and still
    /// awaiting a response. Declined invitations are not scheduled.
    public var meetingCount: Int { acceptedMeetings + tentativeMeetings + noResponseMeetings }

    public init(weekKey: String, weekStart: Date, acceptedMeetings: Int = 0,
                tentativeMeetings: Int = 0, noResponseMeetings: Int = 0,
                occupiedMinutes: Int = 0, volumeMinutes: Int = 0,
                scheduledMinutes: Int = 0, actualTalkMinutes: Int = 0,
                adHocMinutes: Int = 0, conflictCount: Int = 0, conflictMinutes: Int = 0,
                loadPercent: Double = 0, days: [MeetingDayStats] = [],
                exceptions: [MeetingException] = [], frozen: Bool = false,
                frozenAt: Date? = nil, hasData: Bool = false) {
        self.weekKey = weekKey
        self.weekStart = weekStart
        self.acceptedMeetings = acceptedMeetings
        self.tentativeMeetings = tentativeMeetings
        self.noResponseMeetings = noResponseMeetings
        self.occupiedMinutes = occupiedMinutes
        self.volumeMinutes = volumeMinutes
        self.scheduledMinutes = scheduledMinutes
        self.actualTalkMinutes = actualTalkMinutes
        self.adHocMinutes = adHocMinutes
        self.conflictCount = conflictCount
        self.conflictMinutes = conflictMinutes
        self.loadPercent = loadPercent
        self.days = days
        self.exceptions = exceptions
        self.frozen = frozen
        self.frozenAt = frozenAt
        self.hasData = hasData
    }
}

public struct MeetingComparison: Hashable, Sendable {
    public var currentMinutes: Int
    public var previousMinutes: Int
    public var completedWeekdays: Int
    public var hasPrevious: Bool

    /// True only when there is something to compare: at least one finished
    /// workday this week and at least one meeting on the matching day last week.
    public var hasComparison: Bool { completedWeekdays > 0 && hasPrevious }

    public var deltaMinutes: Int { currentMinutes - previousMinutes }
    public var percentChange: Double? {
        guard previousMinutes > 0 else { return nil }
        return Double(deltaMinutes) / Double(previousMinutes) * 100
    }
    public var isIncrease: Bool { deltaMinutes > 0 }
    public var isFlat: Bool { deltaMinutes == 0 }

    public var summary: String {
        guard completedWeekdays > 0 else { return "No completed workdays yet this week." }
        guard hasPrevious else { return "No comparable meetings on those days last week." }
        if isFlat { return "Same as the same days last week." }
        let sign = deltaMinutes > 0 ? "+" : "−"
        let minutes = abs(deltaMinutes)
        let amount = Fmt.compactDuration(minutes)
        if let percent = percentChange {
            return "\(sign)\(amount) vs the same days last week (\(sign)\(String(format: "%.0f", abs(percent)))%)"
        }
        return "\(sign)\(amount) vs the same days last week"
    }

    public init(currentMinutes: Int, previousMinutes: Int, completedWeekdays: Int,
                hasPrevious: Bool) {
        self.currentMinutes = currentMinutes
        self.previousMinutes = previousMinutes
        self.completedWeekdays = completedWeekdays
        self.hasPrevious = hasPrevious
    }
}

public struct MeetingWarning: Hashable, Sendable {
    public var weekStart: Date
    public var weekKey: String
    public var occupiedMinutes: Int
    public var loadPercent: Double
    public var hoursLimit: Int
    public var percentLimit: Int

    public var occupiedHours: Double { Double(occupiedMinutes) / 60.0 }
    public var isCritical: Bool {
        occupiedMinutes >= hoursLimit * 60 * 5 / 4 || loadPercent >= Double(percentLimit) * 1.25
    }

    public var message: String {
        let hours = String(format: "%.1f", occupiedHours)
        let load = Int(loadPercent.rounded())
        return "Next week has \(hours) h of meetings (\(load)% of a 40-hour week). The warning starts at \(hoursLimit) h or \(percentLimit)%."
    }

    public init(weekStart: Date, weekKey: String, occupiedMinutes: Int,
                loadPercent: Double, hoursLimit: Int, percentLimit: Int) {
        self.weekStart = weekStart
        self.weekKey = weekKey
        self.occupiedMinutes = occupiedMinutes
        self.loadPercent = loadPercent
        self.hoursLimit = hoursLimit
        self.percentLimit = percentLimit
    }
}

public struct MeetingAnalysis: Sendable {
    public var current: MeetingWeekStats
    /// This week including the days that have not happened yet.
    public var currentFull: MeetingWeekStats
    public var last: MeetingWeekStats
    public var next: MeetingWeekStats
    public var comparison: MeetingComparison
    public var history: [MeetingWeekStats]
    public var warning: MeetingWarning?
    public var fixedWeekMinutes: Int
    public var generatedAt: Date

    public var currentRemainingMinutes: Int {
        max(0, currentFull.occupiedMinutes - current.occupiedMinutes)
    }

    public init(current: MeetingWeekStats, currentFull: MeetingWeekStats,
                last: MeetingWeekStats, next: MeetingWeekStats,
                comparison: MeetingComparison, history: [MeetingWeekStats],
                warning: MeetingWarning?, fixedWeekMinutes: Int, generatedAt: Date) {
        self.current = current
        self.currentFull = currentFull
        self.last = last
        self.next = next
        self.comparison = comparison
        self.history = history
        self.warning = warning
        self.fixedWeekMinutes = fixedWeekMinutes
        self.generatedAt = generatedAt
    }
}

// MARK: - Analysis

public enum Meetings {
    /// The product uses a fixed 40-hour denominator so weeks stay comparable
    /// even when work hours, holidays or travel change.
    public static let fixedWeekMinutes = 40 * 60

    public static func weekKey(for weekStart: Date, calendar: Calendar = .current) -> String {
        // ISO-8601 week numbering, independent of the Mac's region settings.
        // Region-based numbering changes the first weekday and the week number,
        // which would orphan every frozen week and re-fire the load warning.
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = calendar.timeZone
        let c = iso.dateComponents([.yearForWeekOfYear, .weekOfYear], from: weekStart)
        let year = c.yearForWeekOfYear ?? iso.component(.year, from: weekStart)
        let week = c.weekOfYear ?? 1
        return String(format: "%04d-W%02d", year, week)
    }

    public static func weekEnd(for weekStart: Date, calendar: Calendar = .current) -> Date {
        DayKey.adding(days: 7, to: weekStart, calendar: calendar)
    }

    /// True once every configured workday in the week has ended. A Monday–Friday
    /// week is complete from Saturday morning; a Tuesday–Saturday week stays
    /// open through Saturday, and a week with no workdays is always complete.
    public static func isWeekComplete(now: Date, settings: AppSettings,
                                      calendar: Calendar = .current) -> Bool {
        let monday = DayKey.monday(of: now, calendar: calendar)
        return (0..<7).allSatisfy { offset in
            let date = DayKey.adding(days: offset, to: monday, calendar: calendar)
            if settings.schedule(for: date, calendar: calendar) == nil { return true }
            return DayKey.adding(days: 1, to: date, calendar: calendar) <= now
        }
    }

    // MARK: Eligibility

    public static func otherParticipants(_ event: CalendarEvent) -> Int {
        if let count = event.otherAttendeeCount { return max(0, count) }
        return max(0, (event.attendeeCount ?? 0) - 1)
    }

    public static func response(_ event: CalendarEvent) -> MeetingResponse {
        event.myResponse ?? .unknown
    }

    /// An event that is structurally a meeting: busy, timed, not declined or
    /// cancelled, and with at least one other person on it.
    /// Busy blocks that are actually meetings, not focus time or a school run.
    /// The Meetings tab and the day metrics must use the same set.
    public static func meetingEvents(_ events: [CalendarEvent]) -> [CalendarEvent] {
        events.filter { countsInHours($0) }
    }

    /// Merged meeting minutes inside a window. `nil` counts the whole day.
    /// Overlap is merged exactly: the one-minute tolerance `Planner.busyRanges`
    /// uses to join neighbouring blocks would otherwise inflate meeting totals
    /// and disagree with the weekly analysis.
    public static func minutes(_ events: [CalendarEvent], in window: TimeRange? = nil) -> Int {
        // `window == nil` means "no configured work hours", not "no time at
        // all". Optional.map would have dropped every meeting in that case.
        let ranges = meetingEvents(events).compactMap { event -> TimeRange? in
            guard let window else { return event.range }
            return event.range.intersection(window)
        }
        return merge(ranges).reduce(0) { $0 + $1.minutes }
    }

    public static func longestMeeting(_ events: [CalendarEvent]) -> Int {
        meetingEvents(events).map(\.minutes).max() ?? 0
    }

    public static func longestBackToBack(_ events: [CalendarEvent]) -> Int {
        Planner.longestBackToBack(meetingEvents(events))
    }

    public static func isMeetingCandidate(_ event: CalendarEvent) -> Bool {
        guard !event.isAllDay, event.isBusy, !event.isDeclined,
              !(event.isCancelled ?? false) else { return false }
        guard response(event) != .declined else { return false }
        return otherParticipants(event) > 0
    }

    public static func countsAsAccepted(_ event: CalendarEvent) -> Bool {
        guard isMeetingCandidate(event) else { return false }
        switch response(event) {
        case .accepted, .unknown: return true
        default: return false
        }
    }

    public static func countsInHours(_ event: CalendarEvent) -> Bool {
        guard isMeetingCandidate(event) else { return false }
        switch response(event) {
        // An invitation that is still unanswered occupies the calendar just
        // like an accepted one. Only declining removes it.
        case .accepted, .tentative, .needsAction, .unknown: return true
        default: return false
        }
    }

    public static func exclusionReason(_ event: CalendarEvent) -> MeetingExceptionReason? {
        if event.isAllDay { return .allDay }
        if event.isCancelled ?? false { return .cancelled }
        if event.isDeclined || response(event) == .declined { return .declined }
        if !event.isBusy { return .free }
        if otherParticipants(event) == 0 { return .noOtherParticipants }
        return nil
    }

    // MARK: Week

    public static func weekStats(weekStart: Date,
                                 events: [CalendarEvent],
                                 talkSessions: [TalkSession] = [],
                                 settings: AppSettings,
                                 through: Date? = nil,
                                 calendar: Calendar = .current,
                                 frozen: Bool = false,
                                 frozenAt: Date? = nil) -> MeetingWeekStats {
        let weekEnd = weekEnd(for: weekStart, calendar: calendar)
        let cutoff = min(through ?? weekEnd, weekEnd)
        let key = weekKey(for: weekStart, calendar: calendar)

        guard cutoff > weekStart else {
            return MeetingWeekStats(weekKey: key, weekStart: weekStart,
                                    frozen: frozen, frozenAt: frozenAt)
        }

        let window = TimeRange(start: weekStart, end: cutoff)
        // An event belongs to the week it starts in. Overlap-based membership
        // would count an overnight call in both weeks and inflate both.
        let relevant = events.filter { $0.start >= weekStart && $0.start < cutoff }
        let sessions: [TimeRange] = settings.meetingCountDetectedCalls
            ? talkSessions
                .filter { $0.end > weekStart && $0.start < cutoff }
                .compactMap { $0.range.intersection(window) }
            : []

        let hoursEvents = relevant.filter(countsInHours)
        let acceptedEvents = relevant.filter(countsAsAccepted)
        let tentativeEvents = relevant.filter {
            isMeetingCandidate($0) && response($0) == .tentative
        }
        let noResponseEvents = relevant.filter {
            isMeetingCandidate($0) && response($0) == .needsAction
        }

        var calendarIntervals: [TimeRange] = []
        var scheduledMinutes = 0
        var volumeMinutes = 0

        for event in hoursEvents {
            guard let eventWindow = event.range.intersection(window) else { continue }
            scheduledMinutes += eventWindow.minutes

            // A detected call does not replace the whole scheduled block. The
            // old code swapped in only the call overlap, so a call running two
            // minutes into the next meeting turned a 60-minute block into two
            // minutes (62 instead of 120 for the pair). The block occupies its
            // slot; only the part of a call outside every block is ad-hoc.
            calendarIntervals.append(eventWindow)
            volumeMinutes += eventWindow.minutes
        }

        // A call can outlast the calendar block it matched. Only the part that
        // falls outside every meeting counts as ad-hoc, so the rest is not lost
        // and nothing is counted twice.
        let meetingWindows = merge(hoursEvents.map(\.range))
        let adHoc = sessions.flatMap { subtract($0, minus: meetingWindows) }
        let adHocMerged = merge(adHoc)
        let adHocMinutes = adHocMerged.reduce(0) { $0 + $1.minutes }
        volumeMinutes += adHocMinutes

        let allIntervals = calendarIntervals + adHocMerged
        let mergedIntervals = merge(allIntervals)
        let occupiedMinutes = mergedIntervals.reduce(0) { $0 + $1.minutes }
        let conflicts = overlapStats(allIntervals)
        let actualTalkMinutes = merge(sessions).reduce(0) { $0 + $1.minutes }

        // Show every configured workday plus any day that has a meeting, so a
        // Tuesday–Saturday schedule keeps Saturday and a one-off weekend call
        // is not silently dropped from the totals.
        var allDays: [MeetingDayStats] = []
        for offset in 0..<7 {
            let date = DayKey.adding(days: offset, to: weekStart, calendar: calendar)
            let dayRange = TimeRange(start: date,
                                     end: DayKey.adding(days: 1, to: date, calendar: calendar))
            let clipped = allIntervals.compactMap { $0.intersection(dayRange) }
            let dayKey = DayKey.make(date, calendar: calendar)
            allDays.append(MeetingDayStats(
                dayKey: dayKey,
                date: date,
                acceptedMeetings: acceptedEvents.filter { DayKey.make($0.start, calendar: calendar) == dayKey }.count,
                tentativeMeetings: tentativeEvents.filter { DayKey.make($0.start, calendar: calendar) == dayKey }.count,
                noResponseMeetings: noResponseEvents.filter { DayKey.make($0.start, calendar: calendar) == dayKey }.count,
                occupiedMinutes: merge(clipped).reduce(0) { $0 + $1.minutes },
                adHocMinutes: merge(adHocMerged.compactMap { $0.intersection(dayRange) })
                    .reduce(0) { $0 + $1.minutes },
                conflictCount: overlapStats(clipped).count
            ))
        }
        let days = allDays.filter { day in
            settings.schedule(for: day.date, calendar: calendar) != nil
                || day.acceptedMeetings > 0 || day.tentativeMeetings > 0
                || day.noResponseMeetings > 0
                || day.occupiedMinutes > 0 || day.adHocMinutes > 0
        }

        let exceptions = relevant.compactMap { event -> MeetingException? in
            guard let reason = exclusionReason(event) else { return nil }
            return MeetingException(eventID: event.id, title: event.title,
                                    start: event.start, end: event.end,
                                    reason: reason, minutes: event.minutes)
        }
        .sorted { $0.start < $1.start }

        let load = Double(occupiedMinutes) / Double(fixedWeekMinutes) * 100

        return MeetingWeekStats(
            weekKey: key,
            weekStart: weekStart,
            acceptedMeetings: acceptedEvents.count,
            tentativeMeetings: tentativeEvents.count,
            noResponseMeetings: noResponseEvents.count,
            occupiedMinutes: occupiedMinutes,
            volumeMinutes: volumeMinutes,
            scheduledMinutes: scheduledMinutes,
            actualTalkMinutes: actualTalkMinutes,
            adHocMinutes: adHocMinutes,
            conflictCount: conflicts.count,
            conflictMinutes: conflicts.minutes,
            loadPercent: load,
            days: days,
            exceptions: exceptions,
            frozen: frozen,
            frozenAt: frozenAt,
            // A week holding only declined, all-day or solo events has no
            // meeting record; freezing it would turn "no data" into a zero bar.
            hasData: !hoursEvents.isEmpty || !sessions.isEmpty
        )
    }

    // MARK: Whole analysis

    public static func analyze(state: AppState, now: Date,
                               calendar: Calendar = .current) -> MeetingAnalysis {
        let settings = state.settings
        let thisMonday = DayKey.monday(of: now, calendar: calendar)
        let lastMonday = DayKey.adding(days: -7, to: thisMonday, calendar: calendar)
        let nextMonday = DayKey.adding(days: 7, to: thisMonday, calendar: calendar)

        let events = state.calendarSnapshots.values.flatMap { $0 }
        let talk = state.talkSessions + (state.activeTalkSession.map { [$0] } ?? [])

        let currentFull = weekStats(weekStart: thisMonday, events: events, talkSessions: talk,
                                    settings: settings, calendar: calendar)
        let current = state.meetingWeeks[weekKey(for: thisMonday, calendar: calendar)] ?? currentFull
        let last = frozenWeek(lastMonday, state: state, events: events, talk: talk,
                              settings: settings, calendar: calendar)
        let next = weekStats(weekStart: nextMonday, events: events, talkSessions: talk,
                             settings: settings, calendar: calendar)

        // Compare only days that have ended. Today is still running, so it
        // would make this week look lighter than the same day last week.
        let todayStart = calendar.startOfDay(for: now)
        let lastWeekCutoff = DayKey.adding(days: -7, to: todayStart, calendar: calendar)
        let currentCompleted = completedMinutes(current, before: todayStart)
        let comparableLastDays = last.days.filter { $0.date < lastWeekCutoff }
        let lastCompleted = comparableLastDays.reduce(0) { $0 + $1.occupiedMinutes }
        // A weekend call is a meeting, but it is not one of the workdays this
        // week's like-for-like comparison is counting.
        let completedWeekdays = current.days.filter {
            $0.date < todayStart && settings.schedule(for: $0.date, calendar: calendar) != nil
        }.count
        let comparison = MeetingComparison(
            currentMinutes: currentCompleted,
            previousMinutes: lastCompleted,
            completedWeekdays: completedWeekdays,
            hasPrevious: comparableLastDays.contains { $0.occupiedMinutes > 0 }
        )

        // History is completed weeks only. The running week has its own cards,
        // and mixing a forecast into a bar chart of finished weeks reads wrong.
        // The week moves into history once its last configured workday is over.
        let historyEnd = isWeekComplete(now: now, settings: settings, calendar: calendar)
            ? thisMonday
            : lastMonday
        var history: [MeetingWeekStats] = []
        if let earliest = earliestWeekStart(state: state, calendar: calendar) {
            var cursor = earliest
            while cursor <= historyEnd {
                if let frozen = state.meetingWeeks[weekKey(for: cursor, calendar: calendar)] {
                    if frozen.hasData { history.append(frozen) }
                } else {
                    let stats = weekStats(weekStart: cursor, events: events, talkSessions: talk,
                                          settings: settings, calendar: calendar)
                    // A week the calendar has no record for is not a zero bar.
                    if stats.hasData { history.append(stats) }
                }
                cursor = DayKey.adding(days: 7, to: cursor, calendar: calendar)
            }
        }

        let warning = warning(for: next, settings: settings)
        return MeetingAnalysis(current: current, currentFull: currentFull, last: last, next: next,
                               comparison: comparison, history: history, warning: warning,
                               fixedWeekMinutes: fixedWeekMinutes, generatedAt: now)
    }

    /// Occupied minutes on days that ended before `dayStart`.
    public static func completedMinutes(_ week: MeetingWeekStats, before dayStart: Date) -> Int {
        week.days.filter { $0.date < dayStart }.reduce(0) { $0 + $1.occupiedMinutes }
    }

    /// Freeze finished weeks once so later edits and cancellations do not
    /// rewrite history. Returns true when the state changed.
    @discardableResult
    public static func freezeCompletedWeeks(in state: inout AppState, now: Date,
                                            calendar: Calendar = .current) -> Bool {
        let thisMonday = DayKey.monday(of: now, calendar: calendar)
        let lastComplete = isWeekComplete(now: now, settings: state.settings, calendar: calendar)
            ? thisMonday
            : DayKey.adding(days: -7, to: thisMonday, calendar: calendar)
        guard let earliest = earliestWeekStart(state: state, calendar: calendar),
              earliest <= lastComplete else { return false }

        let events = state.calendarSnapshots.values.flatMap { $0 }
        let talk = state.talkSessions + (state.activeTalkSession.map { [$0] } ?? [])
        var changed = false
        var cursor = earliest
        while cursor <= lastComplete {
            let key = weekKey(for: cursor, calendar: calendar)
            if state.meetingWeeks[key] == nil {
                let stats = weekStats(weekStart: cursor, events: events, talkSessions: talk,
                                      settings: state.settings, calendar: calendar,
                                      frozen: true, frozenAt: now)
                if stats.hasData {
                    state.meetingWeeks[key] = stats
                    changed = true
                }
            }
            cursor = DayKey.adding(days: 7, to: cursor, calendar: calendar)
        }
        return changed
    }

    public static func warning(for week: MeetingWeekStats,
                               settings: AppSettings) -> MeetingWarning? {
        guard week.hasData else { return nil }
        let hoursLimit = max(1, settings.meetingWarningHours)
        let percentLimit = max(1, settings.meetingWarningLoadPercent)
        let overHours = week.occupiedMinutes > hoursLimit * 60
        let overLoad = week.loadPercent > Double(percentLimit)
        guard overHours || overLoad else { return nil }
        return MeetingWarning(weekStart: week.weekStart, weekKey: week.weekKey,
                              occupiedMinutes: week.occupiedMinutes,
                              loadPercent: week.loadPercent,
                              hoursLimit: hoursLimit,
                              percentLimit: percentLimit)
    }

    public static func frozenWeek(_ monday: Date, state: AppState,
                                  events: [CalendarEvent], talk: [TalkSession],
                                  settings: AppSettings,
                                  calendar: Calendar) -> MeetingWeekStats {
        if let frozen = state.meetingWeeks[weekKey(for: monday, calendar: calendar)] {
            return frozen
        }
        return weekStats(weekStart: monday, events: events, talkSessions: talk,
                         settings: settings, calendar: calendar)
    }

    public static func earliestWeekStart(state: AppState, calendar: Calendar = .current) -> Date? {
        let snapshotDates = state.calendarSnapshots.keys.compactMap { DayKey.date(from: $0, calendar: calendar) }
        let frozenDates = state.meetingWeeks.values.map(\.weekStart)
        guard let earliest = (snapshotDates + frozenDates).min() else { return nil }
        return DayKey.monday(of: earliest, calendar: calendar)
    }

    // MARK: Interval helpers

    public static func merge(_ ranges: [TimeRange]) -> [TimeRange] {
        let sorted = ranges.filter(\.isValid).sorted { $0.start < $1.start }
        var out: [TimeRange] = []
        for range in sorted {
            if let last = out.last, range.start <= last.end {
                out[out.count - 1] = TimeRange(start: last.start, end: max(last.end, range.end))
            } else {
                out.append(range)
            }
        }
        return out
    }

    /// Removes the covered intervals from one range. Used to keep the tail of a
    /// long call as ad-hoc time instead of dropping it.
    public static func subtract(_ range: TimeRange, minus covers: [TimeRange]) -> [TimeRange] {
        var pieces = [range]
        for cover in merge(covers) {
            pieces = pieces.flatMap { piece -> [TimeRange] in
                guard piece.overlaps(cover) else { return [piece] }
                var out: [TimeRange] = []
                if piece.start < cover.start {
                    out.append(TimeRange(start: piece.start, end: min(piece.end, cover.start)))
                }
                if piece.end > cover.end {
                    out.append(TimeRange(start: max(piece.start, cover.end), end: piece.end))
                }
                return out.filter(\.isValid)
            }
        }
        return pieces
    }

    /// Counts distinct blocks where two or more meetings overlap, plus the
    /// union of double-booked minutes.
    public static func overlapStats(_ ranges: [TimeRange]) -> (count: Int, minutes: Int) {
        struct Edge {
            var date: Date
            var delta: Int
        }
        var edges: [Edge] = []
        for range in ranges where range.isValid {
            edges.append(Edge(date: range.start, delta: 1))
            edges.append(Edge(date: range.end, delta: -1))
        }
        edges.sort {
            if $0.date != $1.date { return $0.date < $1.date }
            return $0.delta < $1.delta
        }

        var active = 0
        var blockStart: Date?
        var count = 0
        var minutes = 0
        for edge in edges {
            let before = active
            active += edge.delta
            if before < 2 && active >= 2 {
                blockStart = edge.date
                count += 1
            }
            if before >= 2 && active < 2, let start = blockStart {
                minutes += TimeRange.minutesBetween(start, edge.date)
                blockStart = nil
            }
        }
        return (count, minutes)
    }
}

// MARK: - Call detection

/// Which apps can turn a camera/mic signal into a counted call. Browsers are
/// included because Google Meet runs in a tab; a browser call needs the camera
/// or the browser in front so dictation and voice notes do not count.
public enum MeetingDetection {
    public static let nativeCallBundleIDs: Set<String> = [
        "com.tinyspeck.slackmacgap",   // Slack
        "us.zoom.xos",                 // Zoom
        "com.microsoft.teams2",        // Teams
        "com.microsoft.teams",         // Teams (older)
        "com.apple.FaceTime",          // FaceTime
        "com.webex.meetingmanager",    // Webex
        "com.cisco.webexmeetingsapp",  // Webex
        "com.hnc.Discord",             // Discord
        "com.bluejeans.app",           // BlueJeans
        "com.goto.meeting",            // GoTo
        "com.whereby.app",             // Whereby
        "com.around.app",              // Around
    ]

    public static let browserBundleIDs: Set<String> = [
        "com.google.Chrome",
        "com.apple.Safari",
        "company.thebrowser.Browser",  // Arc
        "org.mozilla.firefox",
        "com.microsoft.edgemac",
        "com.brave.Browser",
        "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera",
        "org.chromium.Chromium",
    ]

    public static let names: [String: String] = [
        "com.tinyspeck.slackmacgap": "Slack",
        "us.zoom.xos": "Zoom",
        "com.microsoft.teams2": "Teams",
        "com.microsoft.teams": "Teams",
        "com.apple.FaceTime": "FaceTime",
        "com.webex.meetingmanager": "Webex",
        "com.cisco.webexmeetingsapp": "Webex",
        "com.hnc.Discord": "Discord",
        "com.bluejeans.app": "BlueJeans",
        "com.goto.meeting": "GoTo",
        "com.whereby.app": "Whereby",
        "com.around.app": "Around",
        "com.google.Chrome": "Google Chrome",
        "com.apple.Safari": "Safari",
        "company.thebrowser.Browser": "Arc",
        "org.mozilla.firefox": "Firefox",
        "com.microsoft.edgemac": "Edge",
        "com.brave.Browser": "Brave",
        "com.vivaldi.Vivaldi": "Vivaldi",
        "com.operasoftware.Opera": "Opera",
        "org.chromium.Chromium": "Chromium",
    ]

    public static func isBrowser(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return browserBundleIDs.contains(bundleID)
    }

    public static func isCallApp(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return nativeCallBundleIDs.contains(bundleID) || browserBundleIDs.contains(bundleID)
    }

    public static func appName(for bundleID: String?) -> String? {
        guard let bundleID else { return nil }
        return names[bundleID] ?? bundleID
    }

    /// Dictation tools keep the microphone open all day so they can start
    /// instantly. That is not a call, so they never pause escalation, whatever
    /// the user's own ignore list holds.
    public static let dictationBundleIDs: Set<String> = [
        "com.apple.VoiceInput",
        "com.apple.SpeechRecognitionCore.speechrecognitiond",
        "anomaly.hex",
        "com.electron.wispr-flow",
        "com.superduper.superwhisper",
        "com.goodsnooze.MacWhisper",
        "com.prakashjoshipax.VoiceInk",
    ]

    /// True when a process holding the microphone should not count as a call.
    public static func isIgnoredMicrophoneUser(_ bundleID: String?, userList: [String]) -> Bool {
        guard let bundleID else { return false }
        return dictationBundleIDs.contains(bundleID) || userList.contains(bundleID)
    }

    public static func shouldCount(camera: Bool, microphone: Bool, microphoneIgnored: Bool,
                                   bundleID: String?, appIsFrontmost: Bool) -> Bool {
        guard isCallApp(bundleID) else { return false }
        let microphoneActive = microphone && !microphoneIgnored
        guard camera || microphoneActive else { return false }
        if isBrowser(bundleID) {
            return camera || appIsFrontmost
        }
        return true
    }
}
