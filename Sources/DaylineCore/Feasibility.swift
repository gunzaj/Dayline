import Foundation

/// Whether the rest of today can still reach the targets, and what to do
/// about it when it cannot.
public struct FeasibilityReport: Equatable, Sendable {
    public enum Level: Int, Comparable, Sendable {
        case fits, tight, short

        public static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public enum Topic: String, Sendable {
        case breaks, moved, lunch, activity
    }

    public struct Line: Identifiable, Hashable, Sendable {
        public var id: String
        public var topic: Topic
        public var level: Level
        public var text: String
    }

    /// A meeting worth standing for, with the minutes it would add.
    public struct Call: Identifiable, Hashable, Sendable {
        public var id: String
        public var title: String
        public var start: Date
        public var minutes: Int
    }

    public var lines: [Line]
    /// Meetings to stand for so the moved goal is reachable, longest first.
    public var standFor: [Call]
    /// Where those calls would be taken: the desk, or the pad when there is no desk.
    public var standTarget: StandingChoice?

    public var level: Level { lines.map(\.level).max() ?? .fits }

    /// Lines that ask for something. A day that fits has none.
    public var concerns: [Line] { lines.filter { $0.level > .fits } }

    public var headline: String {
        switch level {
        case .fits: return "Today fits your targets"
        case .tight: return "Today is tight"
        case .short: return "Today cannot reach every target as planned"
        }
    }
}

public enum Feasibility {

    /// `events` are today's activities. `now` before work hours is read as
    /// the start of them, so the card is right before the day begins too.
    public static func report(plan: DayPlan, day: WorkDay?, settings: AppSettings,
                              events: [BreakEvent], targets: [ActivityProgress] = [],
                              standingChoices: [String: StandingChoice] = [:],
                              dismissedEventIDs: Set<String> = [],
                              now: Date) -> FeasibilityReport? {
        if let day, day.end != nil || day.isOff { return nil }
        let now = max(now, plan.workStart)
        guard now < plan.workEnd else { return nil }
        let dayTargets = day?.targets ?? settings.targets
        let done = events.filter { $0.outcome == .done && $0.minutes > 0 }
        let handled = Set(events.compactMap(\.sourceEventID))
        let ahead = plan.freeGaps.compactMap {
            $0.intersection(TimeRange(start: now, end: plan.workEnd))
        }
        var lines: [FeasibilityReport.Line] = []

        // Lunch still ahead takes its time out of the free gaps.
        let lunchTaken = (day?.lunchMinutes ?? 0) >= dayTargets.lunchMinutes
            || (day?.lunchSkipped ?? false)
        let lunchItem = plan.timeline.first { $0.kind == .lunch && $0.end > now }
        let lunchAhead: TimeRange? = lunchTaken ? nil
            : lunchItem.map { TimeRange(start: max($0.start, now), end: $0.end) }

        // MARK: Breaks

        let breaksDone = done.filter { $0.kind.countsAsBreak }.count
        let breaksNeeded = dayTargets.breaks - breaksDone
        if dayTargets.breaks > 0, breaksNeeded > 0 {
            let slots = BreakForecast.slots(in: plan).filter {
                ($0.until ?? $0.end) > now && BreakForecast.room(in: $0, now: now) >= 2
            }
            // The most breaks the day can hold: one every short interval.
            let most = Planner.breakSlots(window: TimeRange(start: now, end: plan.workEnd),
                                          gaps: ahead, lunch: lunchAhead, blocks: [],
                                          interval: min(settings.moveIntervalMin,
                                                        settings.moveIntervalMax)).count
            if breaksNeeded <= slots.count {
                lines.append(.init(id: "breaks", topic: .breaks, level: .fits,
                                   text: "\(Fmt.count(breaksNeeded, "break")) to go, room for \(slots.count)."))
            } else if breaksNeeded <= max(most, slots.count) {
                lines.append(.init(id: "breaks", topic: .breaks, level: .tight,
                                   text: "\(Fmt.count(breaksNeeded, "break")) to go and room for about \(slots.count). Take each one when it comes."))
            } else {
                let reachable = breaksDone + max(most, slots.count)
                lines.append(.init(id: "breaks", topic: .breaks, level: .short,
                                   text: "The calendar leaves room for \(reachable) of \(dayTargets.breaks) breaks today."))
            }
        }

        // MARK: Moved minutes

        var standFor: [FeasibilityReport.Call] = []
        let standTarget: StandingChoice? = settings.isEquipmentEnabled(.standingDesk) ? .desk
            : (settings.isEquipmentEnabled(.walkingPad) ? .pad : nil)
        let movedNeeded = dayTargets.standingMinutes - (day?.standingMinutes ?? 0)
        if dayTargets.standingMinutes > 0, movedNeeded > 0 {
            func remaining(_ event: CalendarEvent) -> Int {
                TimeRange.minutesBetween(max(event.start, now), event.end)
            }
            let planned = plan.standingSuggestions.filter {
                $0.event.end > now && !handled.contains($0.event.id)
                    && !dismissedEventIDs.contains($0.event.id)
            }
            let fromCalls = planned.reduce(0) { $0 + remaining($1.event) }
            // Standing blocks need half an hour of free time, and lunch is not one.
            let fromBlocks = ahead.reduce(0) { total, gap in
                var minutes = gap.minutes
                if let lunchAhead, let overlap = gap.intersection(lunchAhead) { minutes -= overlap.minutes }
                return total + (minutes / 30) * 30
            }
            let shortBy = movedNeeded - fromCalls - fromBlocks
            if shortBy <= 0 {
                let how = fromCalls >= movedNeeded
                    ? "The calls you stand for cover it."
                    : (fromCalls > 0
                       ? "\(fromCalls) min comes from the calls you stand for, and standing blocks fit your free time."
                       : "Standing blocks fit your free time.")
                lines.append(.init(id: "moved", topic: .moved, level: .fits,
                                   text: "\(movedNeeded) min of standing or walking to go. " + how))
            } else {
                let plannedIDs = Set(plan.standingSuggestions.map(\.event.id))
                let candidates = standTarget == nil ? [] : plan.events
                    .filter { event in
                        Meetings.isMeetingCandidate(event) && event.end > now
                            && !plannedIDs.contains(event.id) && !handled.contains(event.id)
                            && standingChoices[event.id] != .sitting && remaining(event) >= 10
                    }
                    .sorted { remaining($0) == remaining($1) ? $0.start < $1.start
                        : remaining($0) > remaining($1) }
                var covered = 0
                for event in candidates where covered < shortBy {
                    standFor.append(.init(id: event.id, title: event.title, start: event.start,
                                          minutes: remaining(event)))
                    covered += remaining(event)
                }
                let names = Fmt.list(standFor.map { "\($0.title) (\($0.minutes) min)" })
                if covered >= shortBy {
                    lines.append(.init(id: "moved", topic: .moved, level: .tight,
                                       text: "\(shortBy) min short of the standing goal as planned. Stand for \(names) to close it."))
                } else if standFor.isEmpty {
                    lines.append(.init(id: "moved", topic: .moved, level: .short,
                                       text: "\(shortBy) min short of the standing goal, and no call left to stand for."))
                } else {
                    lines.append(.init(id: "moved", topic: .moved, level: .short,
                                       text: "\(shortBy) min short of the standing goal. Standing for \(names) still leaves \(shortBy - covered) min."))
                }
            }
        }

        // MARK: Lunch

        if !lunchTaken, dayTargets.lunchMinutes > 0, let window = plan.lunchWindow, window.end > now {
            let open = TimeRange(start: max(window.start, now), end: window.end)
            let room = ahead.compactMap { $0.intersection(open)?.minutes }.max() ?? 0
            if room < dayTargets.lunchMinutes {
                lines.append(.init(id: "lunch", topic: .lunch, level: .short,
                                   text: "No free \(dayTargets.lunchMinutes) minutes for lunch before \(Fmt.time.string(from: window.end))."))
            }
        }

        // MARK: Activity targets for today

        let available = ExerciseLibrary.available(settings: settings)
        for progress in targets where progress.target.period == .day && !progress.isMet {
            let fitting = available.filter { ActivityTargets.key(for: $0) == progress.id }
            guard let shortest = fitting.map(\.minutesLow).min() else {
                lines.append(.init(id: "activity-" + progress.id, topic: .activity, level: .short,
                                   text: "\(progress.title) has a target but is switched off."))
                continue
            }
            let rooms = ahead.map(\.minutes).filter { $0 >= shortest }
            let fits: Bool
            switch progress.target.unit {
            case .sessions: fits = rooms.reduce(0) { $0 + $1 / shortest } >= progress.remaining
            case .minutes: fits = rooms.reduce(0, +) >= progress.remaining
            }
            if rooms.isEmpty {
                lines.append(.init(id: "activity-" + progress.id, topic: .activity, level: .short,
                                   text: "No free \(shortest) minutes left today for \(progress.title)."))
            } else if !fits {
                lines.append(.init(id: "activity-" + progress.id, topic: .activity, level: .tight,
                                   text: "\(progress.title) needs more room than today has left (\(progress.summary))."))
            }
        }

        return FeasibilityReport(lines: lines, standFor: standFor,
                                 standTarget: standFor.isEmpty ? nil : standTarget)
    }
}

extension Fmt {
    /// "A", "A and B", "A, B and C".
    public static func list(_ items: [String]) -> String {
        switch items.count {
        case 0: return ""
        case 1: return items[0]
        default: return items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
        }
    }
}
