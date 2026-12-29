import Foundation

// When the break timer starts over, and when a due break may speak up.
// Pure, so the checks can walk through a day without the Mac app.

// MARK: - Away

/// Notices time away from the Mac from what the app samples on every tick.
/// It only informs the break timer: being away credits no minutes.
public struct AwayTracker: Sendable {
    /// Being gone this long is a break from sitting.
    public static let breakMinutes = 5
    /// An unlocked Mac nobody touches may only have a reader in front of it,
    /// so it takes longer than a locked one to call it away.
    public static let quietMinutes = 10
    /// Being gone this long inside the lunch window is lunch.
    public static let lunchMinutes = 25
    /// Input this recent means someone is back at the keyboard.
    static let backSeconds: TimeInterval = 60

    /// When the current absence began, nil while someone is at the Mac.
    public private(set) var since: Date?
    private var lastSample: Date?
    /// No absence can begin before this: a call or a session was running, or
    /// an earlier absence has already been answered.
    private var floor = Date.distantPast

    public init() {}

    public var isAway: Bool { since != nil }

    /// `onCall` is a call or an open camera or microphone. Listening without
    /// touching the keyboard is not being away, but locking the Mac is.
    /// Returns the absence once, on the first sample after coming back.
    public mutating func sample(now: Date, idleSeconds: TimeInterval, locked: Bool,
                                onCall: Bool, sessionRunning: Bool) -> TimeRange? {
        let previous = lastSample
        lastSample = now
        // A session has its own start and end.
        guard !sessionRunning else {
            since = nil
            floor = now
            return nil
        }
        let lastInput = min(now, now.addingTimeInterval(-max(0, idleSeconds)))
        let quietSince = max(lastInput, floor)
        if since == nil {
            if let previous, now.timeIntervalSince(previous) > Tuning.sleepGapSeconds {
                // The app was not running its clock: the Mac slept.
                since = max(previous, floor)
            } else if locked {
                since = quietSince
            } else if onCall {
                floor = now
            } else if now.timeIntervalSince(quietSince) >= TimeInterval(Self.quietMinutes * 60) {
                since = quietSince
            }
        }
        guard let start = since, !locked,
              now.timeIntervalSince(lastInput) < Self.backSeconds else { return nil }
        since = nil
        floor = now
        return TimeRange(start: start, end: max(start, lastInput))
    }

    /// The parts of an absence outside `calls`, oldest first. A meeting in a
    /// room locks the Mac too: walking there and back is getting up, but the
    /// meeting is neither lunch nor the break a long one asks for.
    static func free(_ absence: TimeRange, calls: [TimeRange]) -> [TimeRange] {
        var parts: [TimeRange] = []
        var cursor = absence.start
        for call in calls.sorted(by: { $0.start < $1.start })
        where call.end > absence.start && call.start < absence.end {
            if call.start > cursor { parts.append(TimeRange(start: cursor, end: call.start)) }
            cursor = max(cursor, call.end)
        }
        if cursor < absence.end { parts.append(TimeRange(start: cursor, end: absence.end)) }
        return parts
    }
}

extension WorkDay {
    /// What an absence meant for the break timer.
    public enum Return: Hashable, Sendable {
        case tooShort
        case rested(minutes: Int)
        case lunch(minutes: Int)
    }

    /// Back at the Mac. Long enough away starts a fresh interval; long enough
    /// inside the lunch window, outside any call, also stops lunch from being
    /// suggested. Neither credits any minutes.
    @discardableResult
    public mutating func returned(from absence: TimeRange, calls: [TimeRange], interval: Int,
                                  settings: AppSettings, now: Date,
                                  calendar: Calendar = .current) -> Return {
        guard let start, end == nil, absence.end > start else { return .tooShort }
        let clipped = TimeRange(start: max(absence.start, start), end: absence.end)
        guard clipped.minutes >= AwayTracker.breakMinutes else { return .tooShort }
        let free = AwayTracker.free(clipped, calls: calls)

        seatedMinutes = 0
        seatedSince = now
        clearSnooze()
        nextBreakDue = now.adding(minutes: interval)
        // A long block of calls is answered only by free time after it.
        if let rest = free.last(where: { $0.minutes >= AwayTracker.breakMinutes }) {
            longBlockHandledAt = [longBlockHandledAt, rest.end].compactMap { $0 }.max()
        }

        let lunchOpen = !lunchSkipped && lunchAwayAt == nil
            && lunchMinutes < settings.lunchTargetMinutes
        let window = settings.lunchWindowStart.window(to: settings.lunchWindowEnd,
                                                      on: clipped.start, calendar: calendar)
        let lunch = free.first {
            TimeRange.minutesBetween(max($0.start, window.start), min($0.end, window.end))
                >= AwayTracker.lunchMinutes
        }
        if lunchOpen, let lunch {
            lunchAwayAt = lunch.start
            return .lunch(minutes: lunch.minutes)
        }
        return .rested(minutes: clipped.minutes)
    }

    /// A break was finished. Getting up starts the sitting clock over. A
    /// break done in the chair answers the prompt and buys half an interval,
    /// but the time spent sitting stands, and it never brings a break forward.
    public mutating func finishedBreak(kind: BreakKind, inChair: Bool, endedAt: Date,
                                       interval: Int, now: Date) {
        lastBreakEnd = endedAt
        lastBreakKind = kind
        longBlockHandledAt = now
        clearSnooze()
        if inChair {
            let half = now.adding(minutes: max(1, interval / 2))
            nextBreakDue = max(nextBreakDue ?? half, half)
        } else {
            seatedMinutes = 0
            seatedSince = now
            nextBreakDue = now.adding(minutes: interval)
        }
    }
}

extension BreakKind {
    /// Done sitting down unless the activity says otherwise.
    public var isDoneInChair: Bool {
        switch self {
        case .boxBreathing, .gripSets, .eyeRest: return true
        default: return false
        }
    }
}

extension Activity {
    /// Breathing set to "Standing" is done on the feet, so it is not this.
    public var isDoneInChair: Bool { kind.isDoneInChair && resolvedPosture == .other }
}

// MARK: - Prompts

/// Which prompts a due break has already shown, and when a closed overlay may
/// come back. One notification and one overlay per break, except that an
/// overlay nobody answered returns instead of silencing the rest of the day.
public struct BreakPrompts: Sendable {
    public struct Show: Hashable, Sendable {
        public var notification = false
        public var overlay = false

        public init(notification: Bool = false, overlay: Bool = false) {
            self.notification = notification
            self.overlay = overlay
        }
    }

    /// A call or the camera took the overlay down. It waits at least this
    /// long, so a camera switching on and off cannot make it flicker.
    public static let interruptedMinutes = 10

    private var notifiedDue: Date?
    private var overlayDue: Date?
    private var overlayReturnsAt: Date?

    public init() {}

    /// The break was answered, or the day changed.
    public mutating func reset() { self = BreakPrompts() }

    /// What to show now. Nothing is shown to an empty chair.
    public mutating func next(for decision: BreakDecision, now: Date, away: Bool) -> Show {
        var show = Show()
        guard decision.isDue, !away, let due = decision.dueAt else { return show }
        if decision.step >= .notification, notifiedDue != due {
            notifiedDue = due
            show.notification = true
        }
        if decision.step == .overlay,
           overlayDue != due || (overlayReturnsAt.map { now >= $0 } ?? false) {
            overlayDue = due
            overlayReturnsAt = nil
            show.overlay = true
        }
        return show
    }

    /// Closed by hand without an answer: back after a whole interval.
    public mutating func overlayHidden(now: Date, interval: Int) {
        overlayReturnsAt = now.adding(minutes: interval)
    }

    /// Taken down by something else, such as a call starting.
    public mutating func overlayInterrupted(now: Date) {
        overlayReturnsAt = now.adding(minutes: Self.interruptedMinutes)
    }
}
