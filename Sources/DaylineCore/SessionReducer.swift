import Foundation

/// A pure description of the session state machine. Views and `AppModel` read
/// the remaining time from here, so the rules that decide when a session runs
/// out and what it is worth can be tested without AppKit.
public struct SessionSnapshot: Equatable, Sendable {
    public var running: Bool
    public var startedAt: Date?
    public var endsAt: Date?
    public var pausedSeconds: TimeInterval
    public var pausedAt: Date?
    public var pendingEventID: String?

    public init(running: Bool = false, startedAt: Date? = nil, endsAt: Date? = nil,
                pausedSeconds: TimeInterval = 0, pausedAt: Date? = nil,
                pendingEventID: String? = nil) {
        self.running = running
        self.startedAt = startedAt
        self.endsAt = endsAt
        self.pausedSeconds = pausedSeconds
        self.pausedAt = pausedAt
        self.pendingEventID = pendingEventID
    }

    public static let idle = SessionSnapshot()

    public var isPaused: Bool { pausedAt != nil }

    /// Seconds left on the clock. Paused time does not move the clock.
    public func secondsRemaining(at now: Date) -> Int {
        guard let endsAt else { return 0 }
        let extra = pausedAt.map { now.timeIntervalSince($0) } ?? 0
        return max(0, Int(endsAt.addingTimeInterval(pausedSeconds + extra)
            .timeIntervalSince(now).rounded()))
    }

    public var effectiveEnd: Date? {
        endsAt?.addingTimeInterval(pausedSeconds)
    }
}

public enum SessionAction: Equatable, Sendable {
    case start(minutes: Int, hardEnd: Date? = nil)
    case pause
    case resume
    case extend(minutes: Int)
    case tick
    case finish
    case confirm
    case discard
}

public enum SessionOutcome: Equatable, Sendable {
    case started, paused, resumed, extended
    case stillRunning, timeUp
    case confirmed, discarded
    case ignored
}

public struct SessionTransition: Equatable, Sendable {
    public var snapshot: SessionSnapshot
    public var outcome: SessionOutcome
    /// Only set for `.confirmed`. The confirmed window never includes pauses.
    public var creditedMinutes: Int?

    public init(snapshot: SessionSnapshot, outcome: SessionOutcome,
                creditedMinutes: Int? = nil) {
        self.snapshot = snapshot
        self.outcome = outcome
        self.creditedMinutes = creditedMinutes
    }
}

public enum SessionReducer {

    public static func minuted(_ start: Date, _ end: Date, paused: TimeInterval = 0,
                               planned: Int? = nil) -> Int {
        SessionTiming.confirmedMinutes(startedAt: start, endedAt: end,
                                       plannedMinutes: planned, pausedSeconds: paused)
    }

    public static func reduce(_ snapshot: SessionSnapshot, _ action: SessionAction,
                              now: Date) -> SessionTransition {
        var next = snapshot
        switch action {
        case .start(let minutes, let hardEnd):
            guard !snapshot.running, minutes > 0 else {
                return SessionTransition(snapshot: snapshot, outcome: .ignored)
            }
            next = SessionSnapshot(running: true, startedAt: now,
                                   endsAt: SessionTiming.end(start: now,
                                                             requestedMinutes: minutes,
                                                             hardEnd: hardEnd),
                                   pausedSeconds: 0, pausedAt: nil,
                                   pendingEventID: snapshot.pendingEventID)
            return SessionTransition(snapshot: next, outcome: .started)

        case .pause:
            guard snapshot.running, snapshot.pausedAt == nil else {
                return SessionTransition(snapshot: snapshot, outcome: .ignored)
            }
            next.pausedAt = now
            return SessionTransition(snapshot: next, outcome: .paused)

        case .resume:
            guard snapshot.running, let pausedAt = snapshot.pausedAt else {
                return SessionTransition(snapshot: snapshot, outcome: .ignored)
            }
            next.pausedSeconds = snapshot.pausedSeconds + max(0, now.timeIntervalSince(pausedAt))
            next.pausedAt = nil
            return SessionTransition(snapshot: next, outcome: .resumed)

        case .extend(let minutes):
            guard snapshot.running, minutes > 0 else {
                return SessionTransition(snapshot: snapshot, outcome: .ignored)
            }
            if let endsAt = snapshot.endsAt {
                next.endsAt = endsAt.addingTimeInterval(TimeInterval(minutes * 60))
            }
            return SessionTransition(snapshot: next, outcome: .extended)

        case .tick:
            guard snapshot.running else {
                return SessionTransition(snapshot: snapshot, outcome: .ignored)
            }
            if snapshot.isPaused || snapshot.secondsRemaining(at: now) > 0 {
                return SessionTransition(snapshot: snapshot, outcome: .stillRunning)
            }
            next.running = false
            next.pausedAt = nil
            return SessionTransition(snapshot: next, outcome: .timeUp)

        case .finish:
            guard snapshot.running, let startedAt = snapshot.startedAt,
                  let endsAt = snapshot.endsAt else {
                return SessionTransition(snapshot: snapshot, outcome: .ignored)
            }
            // A session ended while still paused must not credit the pause.
            let paused = snapshot.pausedSeconds
                + (snapshot.pausedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0)
            let end = min(now, endsAt.addingTimeInterval(paused))
            next.running = false
            next.pausedAt = nil
            let credited = minuted(startedAt, end, paused: paused)
            return SessionTransition(snapshot: next, outcome: .confirmed,
                                     creditedMinutes: credited)

        case .confirm:
            next.pendingEventID = nil
            return SessionTransition(snapshot: next, outcome: .confirmed)

        case .discard:
            next.pendingEventID = nil
            return SessionTransition(snapshot: next, outcome: .discarded)
        }
    }
}
