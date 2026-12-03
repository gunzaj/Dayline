import Foundation

// MARK: - Media state

public struct MediaState: Codable, Equatable, Sendable {
    public var cameraInUse: Bool
    public var microphoneInUse: Bool
    public var screenSharing: Bool
    public var openMicrophoneMinutes: Int
    /// True when the only microphone user is on the ignore list.
    public var microphoneIgnored: Bool
    /// A known conferencing app or browser is using media right now.
    public var callDetected: Bool
    public var callAppName: String?
    public var callBundleID: String?
    /// The app holding the microphone when it is the reason for the pause, so
    /// the popover can name it and offer to stop pausing for it.
    public var microphoneBundleID: String?
    public var microphoneAppName: String?

    public init(cameraInUse: Bool = false, microphoneInUse: Bool = false,
                screenSharing: Bool = false, openMicrophoneMinutes: Int = 0,
                microphoneIgnored: Bool = false, callDetected: Bool = false,
                callAppName: String? = nil, callBundleID: String? = nil,
                microphoneBundleID: String? = nil, microphoneAppName: String? = nil) {
        self.microphoneBundleID = microphoneBundleID
        self.microphoneAppName = microphoneAppName
        self.cameraInUse = cameraInUse
        self.microphoneInUse = microphoneInUse
        self.screenSharing = screenSharing
        self.openMicrophoneMinutes = openMicrophoneMinutes
        self.microphoneIgnored = microphoneIgnored
        self.callDetected = callDetected
        self.callAppName = callAppName
        self.callBundleID = callBundleID
    }

    public static let clear = MediaState()

    public var isBlocking: Bool {
        if cameraInUse || screenSharing { return true }
        return microphoneInUse && !microphoneIgnored
    }

    /// The microphone alone is pausing, held by an app that is not a call.
    /// Only then is it safe to offer "don't pause for this app".
    public var ignorableMicrophoneApp: (bundleID: String, name: String)? {
        guard microphoneInUse, !microphoneIgnored, !cameraInUse, !screenSharing, !callDetected,
              let microphoneBundleID, !MeetingDetection.isCallApp(microphoneBundleID) else { return nil }
        return (microphoneBundleID, microphoneAppName ?? microphoneBundleID)
    }

    public var summary: String? {
        if screenSharing { return "Screen sharing" }
        if cameraInUse { return "Camera on" }
        if microphoneInUse && !microphoneIgnored { return "Microphone on" }
        return nil
    }
}

// MARK: - Escalation

public enum EscalationStep: Int, Codable, Comparable, Sendable {
    case none = 0
    case hint = 1
    case notification = 2
    case overlay = 3

    public static func < (lhs: EscalationStep, rhs: EscalationStep) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var title: String {
        switch self {
        case .none: return "None"
        case .hint: return "Hint"
        case .notification: return "Notification"
        case .overlay: return "Overlay"
        }
    }
}

// MARK: - Decision

public enum EnginePhase: String, Equatable, Sendable {
    case dayOff, beforeHours, afterHours, notStarted, ended, active, inBreak
}

public enum BreakReason: Equatable, Sendable {
    case seated(Int)
    case afterLongBlock(Int)
    case lunchWindow
    case standingBehind
    case stressHigh(Int)
    case lowEnergy(Int)
    case lowSleep(Int)
    case none

    /// True for the reasons a measurement or the lunch window set. A
    /// suggestion asked for earlier, before the break was due, gives way to
    /// these; one asked for on the due card is an explicit choice and stays.
    public var outranksEarlierAdvice: Bool {
        switch self {
        case .stressHigh, .lowEnergy, .lowSleep, .lunchWindow: return true
        case .seated, .afterLongBlock, .standingBehind, .none: return false
        }
    }
}

public struct BreakDecision: Equatable, Sendable {
    public var phase: EnginePhase
    public var isDue: Bool
    public var dueAt: Date?
    public var step: EscalationStep
    public var exercise: ExerciseDef?
    public var kind: BreakKind?
    public var reason: BreakReason
    public var snoozesUsed: Int
    public var snoozesLeft: Int
    public var snoozedUntil: Date?
    public var focusUntil: Date?
    public var isPausedByMedia: Bool
    public var media: MediaState
    public var isCappedAtNotification: Bool
    public var waitingForMeeting: CalendarEvent?
    public var gapMinutes: Int?
    public var gapEnd: Date?
    public var microBreak: Bool
    public var suggestedStandingCall: StandingSuggestion?
    public var menuLabel: String
    public var why: String
    public var seatedMinutes: Int
    public var dayTargets: DayTargets
    /// True when the exercise came from today's break plan.
    public var isPlanned: Bool = false
    /// The model's sentence for the planned exercise.
    public var planWhy: String?
    /// The plan item the exercise came from, recorded on a started break.
    public var planItemID: String?

}

// MARK: - Engine

public enum BreakEngine {

    /// `habits` and `at` are optional context: in an hour the user usually
    /// skips as busy, the interval stretches to its upper end. A measurement
    /// that asks for more movement still wins.
    public static func interval(_ settings: AppSettings, health: HealthSnapshot,
                                habits: BreakHabits = .none, at date: Date? = nil,
                                calendar: Calendar = .current) -> Int {
        let lo = max(20, min(settings.moveIntervalMin, settings.moveIntervalMax))
        let hi = max(lo, settings.moveIntervalMax)
        if let stress = health.stress, stress >= settings.garmin.stressHigh + 15 { return lo }
        if let battery = health.bodyBattery, battery < settings.garmin.batteryLow { return lo }
        if let sleep = health.sleepScore, settings.garmin.useSleepAndHRV, sleep < 65 { return lo }
        if settings.adaptToHabits, let date, habits.isBusyHour(at: date, calendar: calendar) {
            return hi
        }
        if let sleep = health.sleepScore, settings.garmin.useSleepAndHRV, sleep >= 85,
           let battery = health.bodyBattery, battery >= 60 {
            return hi
        }
        return (lo + hi) / 2
    }

    public static func decide(now: Date,
                              day: WorkDay?,
                              settings: AppSettings,
                              plan: DayPlan?,
                              breakPlan: BreakPlan? = nil,
                              habits: BreakHabits = .none,
                              health: HealthSnapshot,
                              media: MediaState,
                              activeBreak: Bool,
                              activeKind: BreakKind? = nil,
                              calendar: Calendar = .current) -> BreakDecision {
        // Shadow mode: the plan is stored and shown, but the engine keeps
        // choosing its own exercise until the rollout flag is on. A plan from
        // another day, or one whose settings no longer hold, is ignored.
        let planInUse = settings.ai.applyBreakPlan
            ? breakPlan.flatMap {
                BreakPlanBuilder.isCurrent($0, settings: settings, now: now) ? $0 : nil
            }
            : nil
        let workRange = plan.map { TimeRange(start: $0.workStart, end: $0.workEnd) }
            ?? settings.workRange(for: now, calendar: calendar)
        let configuredOff = settings.isConfiguredOffDay(now, calendar: calendar)
        let targets = day?.targets ?? settings.targets

        func base(_ phase: EnginePhase) -> BreakDecision {
            BreakDecision(phase: phase, isDue: false, dueAt: nil, step: .none,
                          exercise: nil, kind: nil, reason: .none,
                          snoozesUsed: day?.snoozeCount ?? 0,
                          snoozesLeft: max(0, settings.snoozeLimit - (day?.snoozeCount ?? 0)),
                          snoozedUntil: day?.snoozedUntil, focusUntil: day?.focusUntil,
                          isPausedByMedia: false, media: media, isCappedAtNotification: false,
                          waitingForMeeting: nil, gapMinutes: nil, gapEnd: nil,
                          microBreak: false, suggestedStandingCall: nil,
                          menuLabel: "", why: "", seatedMinutes: day?.seatedMinutes ?? 0,
                          dayTargets: targets)
        }

        // A configured day off suppresses auto-start and prompts, but an
        // explicit "Start day" on a weekend still means the person is working.
        if day?.isOff == true || (configuredOff && day?.start == nil) {
            var d = base(.dayOff)
            d.menuLabel = "Off"
            d.why = "Off today. No prompts, streaks paused."
            return d
        }
        guard let day, let start = day.start else {
            var d = base(.notStarted)
            if let workRange, now >= workRange.start {
                d.phase = .notStarted
                d.menuLabel = "Start day"
                d.why = "Inside work hours. Start the day to plan breaks."
            } else if let workRange {
                d.phase = .beforeHours
                d.menuLabel = "From " + Fmt.time.string(from: workRange.start)
                d.why = "Work hours start at \(Fmt.time.string(from: workRange.start))."
            } else {
                d.menuLabel = "Off"
                d.why = "No work hours configured for today."
            }
            return d
        }
        _ = start

        if day.end != nil {
            var d = base(.ended)
            d.menuLabel = "Done"
            d.why = "Day ended."
            return d
        }
        if activeBreak {
            var d = base(.inBreak)
            d.kind = activeKind
            d.menuLabel = activeKind?.sessionLabel ?? "In break"
            d.why = activeKind?.sessionNote ?? "Guided session in progress."
            d.step = .none
            return d
        }
        if let workRange {
            if now >= workRange.end && (day.extendedUntil.map { $0 <= now } ?? true) && day.startSource != .manual {
                var d = base(.afterHours)
                d.menuLabel = "Done"
                d.why = "Work hours ended at \(Fmt.time.string(from: workRange.end))."
                return d
            }
            if now < workRange.start && day.startSource != .manual {
                var d = base(.beforeHours)
                d.menuLabel = "From " + Fmt.time.string(from: workRange.start)
                d.why = "Work hours start at \(Fmt.time.string(from: workRange.start))."
                return d
            }
        }

        var decision = base(.active)
        decision.reason = .none

        // A standing suggestion stays available while the call is running, so
        // a late start can still be confirmed. Nothing is counted before that.
        if let plan {
            if let active = plan.standingSuggestions.first(where: { $0.isActive(at: now) }) {
                decision.suggestedStandingCall = active
            } else if let next = plan.nextMeeting(after: now),
                      next.start.timeIntervalSince(now) <= 2 * 60 + 30,
                      let suggestion = plan.standingSuggestions.first(where: { $0.event.id == next.id }) {
                decision.suggestedStandingCall = suggestion
            }
        }

        let currentMeeting = plan?.currentMeeting(at: now)
        let nextMeeting = plan?.nextMeeting(after: now)
        decision.waitingForMeeting = currentMeeting
        if let currentMeeting {
            // A focus block is busy, not a call. Both suppress the prompt, but
            // the menu bar and popover should say which one it is.
            let isCall = Meetings.isMeetingCandidate(currentMeeting)
            decision.menuLabel = isCall ? "In call" : "Busy"
            decision.why = isCall
                ? "In a meeting until \(Fmt.time.string(from: currentMeeting.end)). Waiting for the gap."
                : "Calendar block until \(Fmt.time.string(from: currentMeeting.end)). Waiting for the gap."
            decision.isPausedByMedia = true
            decision.media = media
            // No escalation during a call. A due break waits.
            decision.dueAt = nil
            decision.step = .none
            return decision
        }

        // Gap now (or upcoming). `DayPlan.gap(at:)` returns the whole gap, so
        // the time available is from now to its end, never its full length.
        // A manually started day has no plan and no next meeting; without a
        // fallback the engine reports zero free minutes and never prompts.
        let gap = plan?.gap(at: now)
        var gapEndDate = gap?.end ?? nextMeeting?.start
        if let extended = day.extendedUntil, extended > now {
            gapEndDate = max(gapEndDate ?? now, extended)
        }
        if gapEndDate == nil {
            gapEndDate = workRange?.end ?? now.adding(minutes: max(30, settings.moveIntervalMax))
        }
        let gapMinutes = gapEndDate.map { TimeRange.minutesBetween(now, $0) } ?? 0
        decision.gapMinutes = gapMinutes
        decision.gapEnd = gapEndDate

        // Lunch: within the protected window, not taken yet. The engine and
        // the goal use the same threshold; a lower target must not make lunch
        // impossible to finish.
        let lunchDone = day.lunchMinutes >= settings.lunchTargetMinutes
        // A late lunch (22:00–01:00) belongs to the previous day's window for
        // its post-midnight tail; resolving only today's would miss it.
        let todayLunch = settings.lunchWindowStart.window(to: settings.lunchWindowEnd,
                                                         on: now, calendar: calendar)
        let yesterdayLunch = settings.lunchWindowStart.window(to: settings.lunchWindowEnd,
                                                             on: now.adding(days: -1),
                                                             calendar: calendar)
        let inLunchWindow = todayLunch.contains(now) || yesterdayLunch.contains(now)
        // A manually started day has no plan; the time actually free is the
        // best available answer.
        let lunchGap = plan?.lunchGap.map { $0.minutes } ?? gapMinutes
        let lunchDue = inLunchWindow && !lunchDone && !day.lunchSkipped
            && lunchGap >= settings.lunchTargetMinutes && gapMinutes >= settings.lunchTargetMinutes

        // Long block that just ended and has not been answered by a break.
        var longBlockDue: TimeRange?
        if let plan {
            if let block = Planner.longBlockEndingBefore(now, events: plan.events, settings: settings),
               block.end <= now,
               day.lastBreakEnd.map({ block.end > $0 }) ?? true,
               day.longBlockHandledAt.map({ block.end > $0 }) ?? true {
                longBlockDue = block
            }
        }

        let seatedInterval = interval(settings, health: health, habits: habits, at: now,
                                      calendar: calendar)

        var dueAt: Date?
        var reason: BreakReason = .none
        func isEarlier(_ candidate: Date) -> Bool {
            dueAt.map { candidate < $0 } ?? true
        }
        if lunchDue {
            dueAt = now
            reason = .lunchWindow
        }
        if let longBlockDue {
            let candidate = longBlockDue.end.adding(minutes: 2)
            if isEarlier(candidate) {
                dueAt = candidate
                reason = .afterLongBlock(longBlockDue.minutes)
            }
        }
        // A stale seated deadline must not rewind the deadline that a fresh
        // lunch/long-block reason just set. When it does win, the reason has
        // to follow it, or the escalation text names the wrong cause.
        if let next = day.nextBreakDue, !lunchDue, isEarlier(next) {
            dueAt = next
            reason = .seated(day.seatedMinutes)
        } else if day.nextBreakDue == nil,
                  day.seatedMinutes >= seatedInterval || now >= start.adding(minutes: seatedInterval) {
            let candidate = start.adding(minutes: seatedInterval)
            if isEarlier(candidate) {
                dueAt = candidate
                reason = .seated(day.seatedMinutes)
            }
        }

        if let snoozedUntil = day.snoozedUntil, snoozedUntil > now, !lunchDue {
            dueAt = snoozedUntil
            reason = .seated(day.seatedMinutes)
        }

        // Preview the planned exercise so the card can name it and "Start
        // early" starts it. At due time the health rules get another look.
        func preview(for date: Date) {
            guard let item = BreakPlanBuilder.item(for: date, plan: planInUse,
                                                   gaps: plan?.freeGaps ?? [],
                                                   settings: settings, now: now),
                  let exercise = ExerciseLibrary.available(settings: settings)
                    .first(where: { $0.id == item.exerciseID }) else { return }
            decision.exercise = exercise
            decision.kind = exercise.kind
            decision.isPlanned = true
            decision.planWhy = item.why
            decision.planItemID = item.id
        }

        guard let due = dueAt else {
            let minutesLeft = max(0, seatedInterval - day.seatedMinutes)
            decision.why = "Sitting \(day.seatedMinutes) min. Next break in \(minutesLeft) min."
            decision.menuLabel = "\(minutesLeft)m"
            decision.reason = .seated(day.seatedMinutes)
            // No deadline yet, but the seated timer says when one will come.
            preview(for: now.adding(minutes: minutesLeft))
            return decision
        }

        decision.dueAt = due
        let elapsed = max(0, TimeRange.minutesBetween(due, now))
        var step: EscalationStep
        if now < due {
            step = .none
        } else if elapsed >= settings.escalationOverlayAfter {
            step = .overlay
        } else if elapsed >= settings.escalationNotificationAfter {
            step = .notification
        } else {
            step = .hint
        }

        var capped = false
        if let focus = day.focusUntil, focus > now {
            if step > .notification { step = .notification; capped = true }
        }
        // An open mic with no calendar event stops blocking after the cap, but
        // escalation still stops at the notification rather than the overlay.
        var micBlocks = media.microphoneInUse && !media.microphoneIgnored
        if micBlocks && media.openMicrophoneMinutes >= settings.openMicCapMinutes {
            micBlocks = false
            capped = true
            if step > .notification { step = .notification }
        }
        if (media.cameraInUse || media.screenSharing || micBlocks) && settings.pauseOnMedia {
            decision.isPausedByMedia = true
            step = .hint
        }
        decision.step = step
        decision.isCappedAtNotification = capped
        decision.isDue = now >= due && !decision.isPausedByMedia
        decision.reason = reason

        if now < due {
            let seconds = Int(due.timeIntervalSince(now))
            decision.menuLabel = "\(max(1, Int(ceil(Double(seconds) / 60.0))))m"
            decision.why = "Next break \(Fmt.time.string(from: due))."
            preview(for: due)
            return decision
        }

        // Choose what the break is.
        let planPreference = BreakPlanBuilder.item(for: now, plan: planInUse,
                                                   gaps: plan?.freeGaps ?? [],
                                                   settings: settings, now: now)
        let choice = chooseExercise(now: now, day: day, settings: settings, health: health,
                                    gapMinutes: gapMinutes, lunchDue: lunchDue,
                                    planPreference: planPreference, habits: habits)
        decision.exercise = choice.exercise
        decision.kind = choice.exercise?.kind
        decision.isPlanned = choice.planItem != nil
        decision.planWhy = choice.planItem?.why
        decision.planItemID = choice.planItem?.id
        switch choice.reason {
        case .stressHigh, .lowEnergy, .lowSleep, .standingBehind, .lunchWindow:
            decision.reason = choice.reason
        default:
            decision.reason = reason
        }
        decision.microBreak = choice.microBreak

        guard choice.exercise != nil else {
            decision.isDue = false
            decision.step = .none
            decision.menuLabel = "Waiting"
            decision.why = nextMeeting.map { "No room before \(Fmt.time.string(from: $0.start))." }
                ?? "No free gap for a break yet."
            return decision
        }

        decision.menuLabel = decision.isPausedByMedia ? "Waiting" : "Break now"
        decision.why = whyText(decision: decision, day: day, health: health, settings: settings)
        return decision
    }

    // MARK: Choosing a break

    public struct Choice: Sendable {
        public var exercise: ExerciseDef?
        public var reason: BreakReason
        public var microBreak: Bool
        /// Set only when the exercise came from the break plan.
        public var planItem: BreakPlanItem? = nil
    }

    public static func chooseExercise(now: Date, day: WorkDay, settings: AppSettings,
                                      health: HealthSnapshot, gapMinutes: Int,
                                      lunchDue: Bool,
                                      planPreference: BreakPlanItem? = nil,
                                      habits: BreakHabits = .none) -> Choice {
        // Habits only reorder the choices that are a matter of taste. Lunch,
        // stress and the standing target are decided by what was measured.
        let habits = settings.adaptToHabits ? habits : .none
        let candidates = ExerciseLibrary.available(settings: settings)
        let gap = max(0, gapMinutes)
        let lastKind = day.lastBreakKind

        func pick(_ kinds: [BreakKind], minGap: Int) -> ExerciseDef? {
            guard gap >= minGap else { return nil }
            for kind in kinds {
                let pool = candidates.filter { $0.kind == kind && $0.minutesLow <= max(gap, 2) }
                guard !pool.isEmpty else { continue }
                if kind == lastKind,
                   candidates.contains(where: { $0.kind != lastKind && kinds.contains($0.kind) && $0.minutesLow <= max(gap, 2) }) {
                    continue
                }
                // Among several of one kind, avoid the one just done.
                let fresh = pool.filter { $0.id != day.lastExerciseID }
                return (fresh.isEmpty ? pool : fresh).min { $0.minutesLow < $1.minutesLow }
            }
            return nil
        }

        if lunchDue, gap >= settings.lunchTargetMinutes {
            if let lunch = candidates.first(where: { $0.kind == .lunch }) {
                return Choice(exercise: lunch, reason: .lunchWindow, microBreak: false)
            }
        }

        let standingTarget = day.targets.standingMinutes
        let moved = day.standingMinutes
        let behind = moved < standingTarget / 2 && day.seatedMinutes > 90

        if let stress = health.stress, stress >= settings.garmin.stressHigh, gap >= 2 {
            if let ex = pick([.boxBreathing], minGap: 2) {
                return Choice(exercise: ex, reason: .stressHigh(stress), microBreak: false)
            }
        }

        let lowBattery = (health.bodyBattery ?? 100) < settings.garmin.batteryLow
        let poorSleep = settings.garmin.useSleepAndHRV && (health.sleepScore ?? 100) < 65

        if gap < 2 {
            // Nothing fits in under two minutes.
            return Choice(exercise: nil, reason: .none, microBreak: false)
        }

        if lowBattery || poorSleep {
            // Name the measurement that actually triggered this, so a missing
            // Body Battery reading is not reported as "Body Battery 0".
            let lowReason: BreakReason = lowBattery
                ? .lowEnergy(health.bodyBattery ?? 0)
                : .lowSleep(health.sleepScore ?? 0)
            if gap >= 15, let ex = pick([.walkingPad], minGap: 15) {
                return Choice(exercise: ex, reason: lowReason, microBreak: false)
            }
            if gap >= 5, let ex = pick([.matMobility], minGap: 5) {
                return Choice(exercise: ex, reason: lowReason, microBreak: false)
            }
            if let ex = pick(habits.ordered([.standUpStretch, .boxBreathing]), minGap: 2) {
                return Choice(exercise: ex, reason: lowReason, microBreak: false)
            }
        }

        // Lunch is never a plan pick: the lunch rule above owns it.
        if let planPreference,
           let ex = candidates.first(where: { $0.id == planPreference.exerciseID && $0.kind != .lunch }) {
            return Choice(exercise: ex, reason: .seated(day.seatedMinutes),
                          microBreak: gap < 5, planItem: planPreference)
        }

        if behind, gap >= 30, settings.isEquipmentEnabled(.standingDesk),
           let ex = pick([.standingBlock], minGap: 30) {
            return Choice(exercise: ex, reason: .standingBehind, microBreak: false)
        }
        let normal = habits.ordered([.squats, .gripSets, .balanceBoard, .custom, .standUpStretch, .boxBreathing])
        if let ex = pick(normal, minGap: 2) {
            return Choice(exercise: ex, reason: .seated(day.seatedMinutes), microBreak: gap < 5)
        }
        if let ex = candidates.filter({ $0.kind != .lunch }).min(by: { $0.minutesLow < $1.minutesLow }) {
            return Choice(exercise: ex, reason: .seated(day.seatedMinutes), microBreak: gap < 5)
        }
        return Choice(exercise: nil, reason: .none, microBreak: false)
    }

    static func whyText(decision: BreakDecision, day: WorkDay, health: HealthSnapshot,
                        settings: AppSettings) -> String {
        var parts: [String] = []
        switch decision.reason {
        case .afterLongBlock(let minutes):
            parts.append(minutes > 0 ? "\(minutes) min of calls just ended" : "Long block of calls just ended")
        case .lunchWindow:
            parts.append("Midday window is free")
        case .standingBehind:
            parts.append("Standing target is behind")
        case .stressHigh(let value):
            parts.append("Stress \(value)")
        case .lowEnergy(let value):
            parts.append("Body Battery \(value)")
        case .lowSleep(let value):
            parts.append("Sleep score \(value)")
        case .seated(let minutes):
            parts.append("\(max(minutes, 0)) min seated")
        case .none:
            break
        }
        if let stress = health.stress, stress >= settings.garmin.stressHigh, case .stressHigh = decision.reason {} else if let stress = health.stress {
            if stress >= settings.garmin.stressHigh { parts.append("Stress \(stress)") }
        }
        if let gapEnd = decision.gapEnd {
            parts.append("Free until \(Fmt.time.string(from: gapEnd))")
        }
        if decision.microBreak {
            parts.append("Tight gap, so a 2-minute micro-break")
        }
        if decision.isPausedByMedia, let label = decision.media.summary {
            parts.append("\(label) active, waiting")
        }
        return parts.joined(separator: " · ")
    }
}
