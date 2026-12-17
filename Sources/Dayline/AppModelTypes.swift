import AppKit
import DaylineCore
import Foundation
import SwiftUI

enum WindowRoute: String, Identifiable {
    case main, journal, reflection, summaries, settings, plan, checkIn, session, insight, meetings

    var id: String { rawValue }
}

/// The sections of the desktop window's sidebar.
enum MainSection: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case plan = "Today's Plan"
    case coach = "Coach"
    case activities = "Activities"
    case journal = "Journal"
    case summaries = "Summaries"
    case meetings = "Meetings"

    var id: String { rawValue }

    /// The sidebar says "Plan": its group is already called Today.
    var sidebarTitle: String {
        self == .plan ? "Plan" : rawValue
    }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .plan: return "calendar.day.timeline.left"
        case .coach: return "bubble.left.and.text.bubble.right"
        case .activities: return "figure.walk"
        case .journal: return "book.closed"
        case .summaries: return "chart.bar"
        case .meetings: return "person.2"
        }
    }
}

/// The sidebar's groups, in order: what is happening, what was logged, and
/// what it adds up to.
enum MainSectionGroup: String, CaseIterable, Identifiable {
    case today = "Today"
    case log = "Log"
    case review = "Review"

    var id: String { rawValue }

    var sections: [MainSection] {
        switch self {
        case .today: return [.overview, .plan, .coach]
        case .log: return [.activities, .journal]
        case .review: return [.summaries, .meetings]
        }
    }
}

enum SummaryTab: String, CaseIterable, Identifiable {
    case day = "Day"
    case week = "Week"
    case year = "Year"
    case patterns = "Patterns"
    var id: String { rawValue }
}

/// The floating "Has your workday started?" card. `activeSince` is when the
/// activity that triggered it began, and becomes the day's start on "Yes".
struct DayStartQuestion: Equatable {
    var activeSince: Date
}

/// The floating "Today's plan is ready" card.
/// A line for the popover when a moved break had to go back, because a
/// meeting or lunch now covers its new time.
struct BreakMoveNotice: Equatable {
    var dayKey: String
    var text: String
}

struct PlanReadyNotice: Equatable {
    var dayKey: String
    var breakCount: Int
    var note: String?
    var firstExercise: String?
    var firstAt: Date?
}

/// An on-demand suggestion, or the ladder's alternative, replacing the card's
/// exercise for the current gap. The engine keeps owning timing and escalation;
/// this only swaps which exercise the card shows and starts.
struct BreakAdvice: Equatable {
    var exercise: ExerciseDef
    /// The model's sentence. nil for the ladder's no-network alternative.
    var why: String?
    var gapStart: Date
    var gapEnd: Date
    /// Asked for on the due card, so it already answers what the engine
    /// offered. Advice from before the break was due is only a preview.
    var requestedWhileDue = false

    var isFromModel: Bool { why != nil }
}

struct AdviceCacheKey: Hashable {
    var dayKey: String
    var gapStart: Date
    var gapEnd: Date
    var lastExerciseID: String
}

/// The Settings panes, in sidebar order.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general = "General"
    case schedule = "Schedule"
    case breaks = "Breaks"
    case activities = "Activities"
    case equipment = "Equipment"
    case calendar = "Calendar"
    case garmin = "Garmin"
    case device = "Desk Display"
    case journal = "Journal"
    case ai = "AI"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .schedule: return "calendar.day.timeline.left"
        case .breaks: return "figure.walk"
        case .activities: return "list.bullet.rectangle"
        case .equipment: return "dumbbell"
        case .calendar: return "calendar"
        case .garmin: return "waveform.path.ecg"
        case .device: return "dot.radiowaves.left.and.right"
        case .journal: return "book.closed"
        case .ai: return "sparkles"
        case .general: return "gearshape"
        }
    }
}

struct BreakSession: Identifiable {
    var id: String
    var eventID: String
    var exercise: ExerciseDef
    var kind: BreakKind
    var startedAt: Date
    var endsAt: Date
    var plannedAt: Date
    var meetingTitle: String?
    var isLunch: Bool
    var pausedAt: Date?
    var pausedSeconds: TimeInterval = 0

    var effectiveEnd: Date { endsAt.addingTimeInterval(pausedSeconds) }
    var isPaused: Bool { pausedAt != nil }

    /// All paused time, including a pause still running at `now`.
    func totalPausedSeconds(at now: Date) -> TimeInterval {
        pausedSeconds + (pausedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }

    /// The wall-clock end, including a pause that is still running.
    func endTime(at now: Date) -> Date {
        endsAt.addingTimeInterval(totalPausedSeconds(at: now))
    }

    func secondsRemaining(at now: Date) -> Int {
        let extra = pausedAt.map { now.timeIntervalSince($0) } ?? 0
        return max(0, Int(effectiveEnd.addingTimeInterval(extra).timeIntervalSince(now).rounded()))
    }

    var secondsRemaining: Int { secondsRemaining(at: Date()) }
    /// The planned length of the block. Pauses move the wall-clock end but do
    /// not make the activity longer; extending the timer does.
    var minutes: Int { max(1, Int((endsAt.timeIntervalSince(startedAt) / 60).rounded())) }

    var snapshot: SessionSnapshot {
        SessionSnapshot(running: true, startedAt: startedAt, endsAt: endsAt,
                        pausedSeconds: pausedSeconds, pausedAt: pausedAt)
    }

    func progress(at now: Date) -> Double {
        // The denominator is the planned length, not the wall-clock end. The
        // wall-clock end grows while paused, which made the ring rewind toward
        // zero during a pause and jump forward on resume.
        let total = endsAt.timeIntervalSince(startedAt)
        guard total > 0 else { return 0 }
        let elapsed = now.timeIntervalSince(startedAt) - totalPausedSeconds(at: now)
        return min(1, max(0, elapsed / total))
    }

    var progress: Double { progress(at: Date()) }

    var live: LiveSession {
        LiveSession(eventID: eventID, exerciseID: exercise.id, kind: kind,
                    startedAt: startedAt, endsAt: endsAt, plannedAt: plannedAt,
                    meetingTitle: meetingTitle, isLunch: isLunch,
                    pausedAt: pausedAt, pausedSeconds: pausedSeconds)
    }
}

struct GarminMFARequest: Identifiable {
    var id = UUID()
    var clientState: String
}

/// The small "custom minutes" sheet behind an activity the picker offers.
struct ActivityStartDraft: Identifiable {
    var id = UUID()
    var exerciseID: String
    var minutes: Int
}

struct PendingConfirmation: Identifiable {
    var id: String { eventID }
    var eventID: String
    var kind: BreakKind
    /// The activity's own name (custom equipment), or the kind's.
    var title: String
    var startedAt: Date
    var endedAt: Date
    var minutes: Int
    var prompt: String
    /// The activity this session was of, when it has one. Lunch has none.
    var activity: Activity?
    /// What will be logged: reps in all, or minutes. It starts at the planned
    /// session, or at the rep counter's count, and can be changed first.
    var amount: Int?

    /// "30 reps", "8 min".
    var amountText: String? {
        guard let activity, let amount else { return nil }
        return activity.amountText(amount)
    }

    /// "Counts as 0.7 of a session toward 3 times a day".
    var creditText: String? {
        guard let activity, let amount else { return nil }
        let credit = activity.credit(for: amount)
        let toward = activity.isOn ? " toward \(activity.timesText)" : ""
        return "Counts as \(Fmt.sessions(credit)) of a session\(toward)"
    }

    /// One tap of − or + on the log card.
    var amountStep: Int { activity?.measure == .reps ? 5 : 1 }
}

enum UndoKind {
    case skipped(BreakEvent)
    case discarded(BreakEvent)
    case deleted(BreakEvent)

    var label: String {
        switch self {
        case .skipped: return "Break skipped"
        case .discarded: return "Session not counted"
        case .deleted: return "Session deleted"
        }
    }
}

struct UndoState {
    var kind: UndoKind
    var event: BreakEvent

    var label: String { kind.label }
}

/// The wall clock, published separately from `AppModel`. A 10-second tick
/// used to reassign `AppModel.now`, redrawing every screen that observes the
/// model even when nothing about the day had changed. Only views that show a
/// time, a countdown or the day progress observe this.
@MainActor
final class AppClock: ObservableObject {
    @Published private(set) var now = Date()

    func tick(_ date: Date = Date()) {
        if date != now { now = date }
    }
}
