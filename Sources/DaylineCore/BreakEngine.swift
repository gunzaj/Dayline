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
    /// An activity the user set a target for is behind its pace. Carries the
    /// sentence for the card, such as "Mat mobility is behind, 0 of 1 today".
    case activityTarget(String)
    /// The user picked this exercise for the slot in today's plan.
    case pinned
    case none

    /// True for the reasons a measurement or the lunch window set. A
    /// suggestion asked for earlier, before the break was due, gives way to
    /// these; one asked for on the due card is an explicit choice and stays.
    public var outranksEarlierAdvice: Bool {
        switch self {
        case .stressHigh, .lowEnergy, .lowSleep, .lunchWindow: return true
        case .seated, .afterLongBlock, .standingBehind, .activityTarget, .pinned, .none:
            return false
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
    /// True when the exercise is the user's own pick for this slot.
    public var isPinned: Bool = false
    /// Set when the break count moved the timing of the next break.
    public var paceNote: String?
    /// How long the break is suggested to run: a pin's length, what you
    /// usually do, or more when standing minutes are missing.
    public var minutes: Int?
    /// While no break is due: when the next one is expected to be called. The
    /// deadline, or where the seated timer will put it, or one interval after
    /// lunch when lunch comes first. Today's plan shows its next break here.
    public var expectedAt: Date?
    /// Lunch will be offered at this time, before the next break comes due.
    public var lunchFirstAt: Date?

}

// MARK: - Break pace

/// How today's break count compares with the share of the day that has passed.
public struct BreakPace: Equatable, Sendable {
    public enum Standing: Sendable { case behind, onPace, ahead }

    public var done: Int
    public var target: Int
    /// The share of today's work hours that has passed, 0 to 1.
    public var share: Double

    public init(done: Int, target: Int, share: Double) {
        self.done = max(0, done)
        self.target = max(0, target)
        self.share = max(0, min(1, share))
    }

    public var expected: Double { Double(target) * share }

    /// A whole break behind or ahead moves the interval. Less than that is
    /// noise: two breaks by midday against a target of six is on pace.
    public var standing: Standing {
        guard target > 0 else { return .onPace }
        if done >= target { return .ahead }
        let gap = expected - Double(done)
        if gap >= 1 { return .behind }
        if gap <= -1 { return .ahead }
        return .onPace
    }

    /// The sentence for the card when pacing moved the next break.
    public var note: String? {
        switch standing {
        case .behind: return "Behind on breaks, \(done) of \(target), so the next one comes sooner"
        case .ahead:
            return done >= target ? "Break target met, so the next one can wait"
                : "Ahead on breaks, \(done) of \(target), so the next one can wait"
        case .onPace: return nil
        }
    }
}

// MARK: - Exercise record

/// What the recent activity list says about each exercise: how often it was
/// done today, when it was last done, and what was turned down today. The
/// engine uses it to give every exercise a turn and to stop repeating one
/// the user has already answered.
public struct ExerciseHistory: Equatable, Sendable {
    /// Sessions finished today, by exercise id.
    public var doneToday: [String: Int]
    /// The most recent finished session of each exercise in the window.
    public var lastDone: [String: Date]
    /// Skipped today as "Not feeling it" or "Already moved". Older skips
    /// stored the kind instead of the exercise id, so both are kept.
    public var turnedDown: Set<String>
    /// The part of `turnedDown` skipped as "Already moved".
    public var alreadyMoved: Set<String>
    /// Sessions finished today that count toward the break target.
    public var breaksToday: Int

    public init(doneToday: [String: Int] = [:], lastDone: [String: Date] = [:],
                turnedDown: Set<String> = [], alreadyMoved: Set<String> = [],
                breaksToday: Int = 0) {
        self.doneToday = doneToday
        self.lastDone = lastDone
        self.turnedDown = turnedDown
        self.alreadyMoved = alreadyMoved
        self.breaksToday = breaksToday
    }

    public static let none = ExerciseHistory()

    /// How far back "last done" looks.
    public static let windowDays = 14

    /// `events` may hold any days; only today's skips and counts are read as
    /// today's. A session added by hand counts: it was still done.
    public init(events: [BreakEvent], todayKey: String) {
        self.init()
        for event in events {
            switch event.outcome {
            case .done:
                guard event.minutes > 0 else { continue }
                let when = event.endedAt ?? event.startedAt ?? event.plannedAt
                if lastDone[event.exerciseID].map({ when > $0 }) ?? true {
                    lastDone[event.exerciseID] = when
                }
                if event.dayKey == todayKey {
                    doneToday[event.exerciseID, default: 0] += 1
                    if event.kind.countsAsBreak { breaksToday += 1 }
                }
            case .skipped:
                guard event.dayKey == todayKey else { continue }
                switch event.skipReason {
                case .alreadyMoved:
                    turnedDown.insert(event.exerciseID)
                    alreadyMoved.insert(event.exerciseID)
                case .notFeelingIt:
                    turnedDown.insert(event.exerciseID)
                case .busy, .ateAtDesk, .unconfirmed, .none:
                    continue
                }
            case .planned, .snoozed:
                continue
            }
        }
    }

    private func names(_ exercise: ExerciseDef, in set: Set<String>) -> Bool {
        set.contains(exercise.id)
            || (exercise.kind != .custom && set.contains(exercise.kind.rawValue))
    }

    public func turnedDownToday(_ exercise: ExerciseDef) -> Bool { names(exercise, in: turnedDown) }
    public func saidAlreadyMoved(_ exercise: ExerciseDef) -> Bool { names(exercise, in: alreadyMoved) }
}

// MARK: - Engine

public enum BreakEngine {

    /// `habits` and `at` are optional context: in an hour the user usually
    /// skips as busy, the interval stretches to its upper end. A measurement
    /// that asks for more movement still wins. `pace` moves the interval to
    /// the short end when the break count is behind and to the long end when
    /// it is ahead, and never outside the range the user set.
    public static func interval(_ settings: AppSettings, health: HealthSnapshot,
                                habits: BreakHabits = .none, at date: Date? = nil,
                                calendar: Calendar = .current, pace: BreakPace? = nil) -> Int {
        let lo = max(20, min(settings.moveIntervalMin, settings.moveIntervalMax))
        let hi = max(lo, settings.moveIntervalMax)
        if let stress = health.stress, stress >= settings.garmin.stressHigh + 15 { return lo }
        if let battery = health.bodyBattery, battery < settings.garmin.batteryLow { return lo }
        if let sleep = health.sleepScore, settings.garmin.useSleepAndHRV, sleep < 65 { return lo }
        if settings.adaptToHabits, let date, habits.isBusyHour(at: date, calendar: calendar) {
            return hi
        }
        let standing = settings.paceBreaks ? (pace?.standing ?? .onPace) : .onPace
        if standing == .behind { return lo }
        if let sleep = health.sleepScore, settings.garmin.useSleepAndHRV, sleep >= 85,
           let battery = health.bodyBattery, battery >= 60 {
            return hi
        }
        if standing == .ahead { return hi }
        return (lo + hi) / 2
    }

    public static func decide(now: Date,
                              day: WorkDay?,
                              settings: AppSettings,
                              plan: DayPlan?,
                              breakPlan: BreakPlan? = nil,
                              habits: BreakHabits = .none,
                              history: ExerciseHistory = .none,
                              targets: [ActivityProgress] = [],
                              pins: [BreakPin] = [],
                              skips: [BreakSkip] = [],
                              moves: [BreakMove] = [],
                              additions: [BreakAddition] = [],
                              durations: ExerciseDurations = .none,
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
        let dayTargets = day?.targets ?? settings.targets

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
                          dayTargets: dayTargets)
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

        let pace = BreakPace(done: history.breaksToday, target: day.targets.breaks,
                             share: ActivityTargets.dayPace(now: now, settings: settings,
                                                            calendar: calendar))
        let seatedInterval = interval(settings, health: health, habits: habits, at: now,
                                      calendar: calendar, pace: pace)
        // Say so only when pacing is what moved the break.
        if seatedInterval != interval(settings, health: health, habits: habits, at: now,
                                      calendar: calendar) {
            decision.paceNote = pace.note
        }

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

        // A planned break the user moved: one that would come due in its old
        // slot comes due at the new time. A snooze still wins: it is the
        // later word on the break that is due.
        if !lunchDue, let due = dueAt {
            dueAt = BreakMove.redirected(due, moves: moves)
        }

        if let snoozedUntil = day.snoozedUntil, snoozedUntil > now, !lunchDue {
            dueAt = snoozedUntil
            reason = .seated(day.seatedMinutes)
        }

        // A planned break the user dropped ahead of time: nothing comes due
        // inside its slot. The break moves to the slot's end, where the next
        // planned break was expected anyway. Lunch has its own skip.
        if !lunchDue, let due = dueAt {
            dueAt = BreakSkip.deferred(due, skips: skips)
        }

        // A break the user added comes due at its time when that is sooner
        // than the next break would. A snooze is still the later word.
        let snoozing = day.snoozedUntil.map { $0 > now } ?? false
        if !lunchDue, !snoozing, let added = BreakAddition.next(additions, now: now) {
            let expected = dueAt ?? now.adding(minutes: max(0, seatedInterval - day.seatedMinutes))
            if added.start < expected {
                dueAt = added.start
                reason = .seated(day.seatedMinutes)
            }
        }

        // Preview the planned exercise so the card can name it and "Start
        // early" starts it. At due time the health rules get another look.
        // The plan steps past anything held back, so a walk planned in the
        // morning does not block the gap once the moved goal is met.
        // The calls still ahead that are suggested standing or walking. When
        // they close the moved-minutes goal, a break need not be a walk.
        let outlook = MovedOutlook(done: day.standingMinutes, target: day.targets.standingMinutes,
                                   callsAhead: MovedOutlook.callsAhead(in: plan, now: now),
                                   pace: ActivityTargets.dayPace(now: now, settings: settings,
                                                                 calendar: calendar))
        let held = heldBack(day: day, settings: settings, health: health, history: history,
                            targets: targets, outlook: outlook)
        func preview(for date: Date) {
            if let pin = BreakPin.current(pins, at: date),
               let exercise = ExerciseLibrary.available(settings: settings)
                .first(where: { $0.id == pin.exerciseID && $0.kind != .lunch }) {
                decision.exercise = exercise
                decision.kind = exercise.kind
                decision.isPinned = true
                decision.minutes = pin.minutes
                    ?? durations.minutes(for: exercise, room: gapMinutes)
                return
            }
            guard let item = BreakPlanBuilder.item(for: date, plan: planInUse,
                                                   gaps: plan?.freeGaps ?? [],
                                                   settings: settings, now: now,
                                                   excluding: held),
                  let exercise = ExerciseLibrary.available(settings: settings)
                    .first(where: { $0.id == item.exerciseID }) else { return }
            decision.exercise = exercise
            decision.kind = exercise.kind
            decision.isPlanned = true
            decision.planWhy = item.why
            decision.planItemID = item.id
            decision.minutes = durations.minutes(for: exercise, room: gapMinutes)
        }

        // Lunch is offered the moment its gap opens and outranks the seated
        // deadline, so a break expected after that point is not what comes
        // next. The card says lunch, and the break follows it by an interval.
        func lunchComesFirst(before expected: Date) -> Bool {
            guard !lunchDue, !lunchDone, !day.lunchSkipped,
                  let opens = plan?.lunchGap?.start, opens > now, opens <= expected else { return false }
            let minutes = max(1, Int(ceil(opens.timeIntervalSince(now) / 60.0)))
            decision.lunchFirstAt = opens
            decision.expectedAt = opens.adding(minutes: settings.lunchTargetMinutes + seatedInterval)
            decision.menuLabel = "\(minutes)m"
            decision.why = "Lunch comes first, at \(Fmt.time.string(from: opens)). The next break follows it."
            return true
        }

        guard let due = dueAt else {
            var minutesLeft = max(0, seatedInterval - day.seatedMinutes)
            if !lunchDue {
                let expected = now.adding(minutes: minutesLeft)
                let moved = BreakSkip.deferred(BreakMove.redirected(expected, moves: moves), skips: skips)
                if moved != expected { minutesLeft = TimeRange.minutesBetween(now, moved) }
            }
            decision.why = "Sitting \(day.seatedMinutes) min. Next break in \(minutesLeft) min."
                + (decision.paceNote.map { " \($0)." } ?? "")
            decision.menuLabel = "\(minutesLeft)m"
            decision.reason = .seated(day.seatedMinutes)
            decision.expectedAt = now.adding(minutes: minutesLeft)
            _ = lunchComesFirst(before: now.adding(minutes: minutesLeft))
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
                + (decision.paceNote.map { " \($0)." } ?? "")
            decision.expectedAt = due
            _ = lunchComesFirst(before: due)
            preview(for: due)
            return decision
        }

        // Choose what the break is.
        let planPreference = BreakPlanBuilder.item(for: now, plan: planInUse,
                                                   gaps: plan?.freeGaps ?? [],
                                                   settings: settings, now: now,
                                                   excluding: held)
        let choice = chooseExercise(now: now, day: day, settings: settings, health: health,
                                    gapMinutes: gapMinutes, lunchDue: lunchDue,
                                    planPreference: planPreference, habits: habits,
                                    history: history, targets: targets,
                                    pinned: BreakPin.current(pins, at: now),
                                    outlook: outlook, durations: durations)
        decision.exercise = choice.exercise
        decision.minutes = choice.minutes
        decision.kind = choice.exercise?.kind
        decision.isPlanned = choice.planItem != nil
        decision.planWhy = choice.planItem?.why
        decision.planItemID = choice.planItem?.id
        decision.isPinned = choice.reason == .pinned
        switch choice.reason {
        case .stressHigh, .lowEnergy, .lowSleep, .standingBehind, .lunchWindow, .activityTarget,
             .pinned:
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
        /// The suggested length, inside the exercise's range and the gap.
        public var minutes: Int? = nil
    }

    /// Exercises that are in the catalog but should not be offered right now:
    /// turned down today, a standing or walking block once the moved-minutes
    /// goal is met or after "already moved" on one, and hard sets on a
    /// low-energy day. Held back, not removed: when nothing else fits, one of
    /// these is still offered. A block the user set a target for stays on
    /// offer after the moved goal is met, until that target is met too.
    public static func heldBack(day: WorkDay, settings: AppSettings, health: HealthSnapshot,
                                history: ExerciseHistory,
                                targets: [ActivityProgress] = [],
                                outlook: MovedOutlook? = nil) -> Set<String> {
        let candidates = ExerciseLibrary.available(settings: settings)
        let movedBlocks = candidates.filter { isMovedBlock($0, settings: settings) }
        let goalMet = day.standingMinutes >= day.targets.standingMinutes
        let saidMoved = movedBlocks.contains { history.saidAlreadyMoved($0) }
        let lowEnergy = lowEnergyReason(settings: settings, health: health) != nil
        var held: Set<String> = []
        for exercise in candidates where exercise.kind != .lunch {
            if history.turnedDownToday(exercise) { held.insert(exercise.id) }
            if lowEnergy && exercise.intensity >= 3 { held.insert(exercise.id) }
        }
        if saidMoved {
            held.formUnion(movedBlocks.map(\.id))
        } else if goalMet || outlook?.coveredByCalls == true {
            // The calls still ahead will close the goal: a walk in the gap
            // right after a walking call is one walk too many.
            let wanted = Set(targets.filter { !$0.isMet }.map(\.id))
            held.formUnion(movedBlocks.filter { !wanted.contains(ActivityTargets.key(for: $0)) }
                .map(\.id))
        }
        return held
    }

    /// Standing, walking and long custom sessions that count in full as moved
    /// time. They exist to reach the moved-minutes goal, so they stop being
    /// suggested once it is reached.
    static func isMovedBlock(_ exercise: ExerciseDef, settings: AppSettings) -> Bool {
        switch exercise.kind {
        case .standingBlock, .walkingPad, .outdoorWalk:
            return true
        case .custom:
            return settings.customEquipment.contains {
                $0.exerciseID == exercise.id && $0.countsAsStanding && $0.minutes >= 10
            }
        default:
            return false
        }
    }

    /// Names the measurement that asks for a gentle break, so a missing Body
    /// Battery reading is not reported as "Body Battery 0".
    static func lowEnergyReason(settings: AppSettings, health: HealthSnapshot) -> BreakReason? {
        if let battery = health.bodyBattery, battery < settings.garmin.batteryLow {
            return .lowEnergy(battery)
        }
        if settings.garmin.useSleepAndHRV, let sleep = health.sleepScore, sleep < 65 {
            return .lowSleep(sleep)
        }
        return nil
    }

    /// The order that decides between exercises the record cannot tell apart.
    /// A low-energy day starts with easy movement; a normal day with the
    /// short, stronger sets. Walking is offered as a break only on a
    /// low-energy day; otherwise it comes from a call rule or the plan.
    static func baseOrder(lowEnergy: Bool) -> [BreakKind] {
        lowEnergy
            ? [.walkingPad, .outdoorWalk, .matMobility, .standUpStretch, .boxBreathing, .eyeRest,
               .water, .custom, .balanceBoard, .gripSets, .squats]
            : [.squats, .gripSets, .balanceBoard, .custom, .standUpStretch, .boxBreathing,
               .matMobility, .water, .eyeRest, .outdoorWalk]
    }

    public static func chooseExercise(now: Date, day: WorkDay, settings: AppSettings,
                                      health: HealthSnapshot, gapMinutes: Int,
                                      lunchDue: Bool,
                                      planPreference: BreakPlanItem? = nil,
                                      habits: BreakHabits = .none,
                                      history: ExerciseHistory = .none,
                                      targets: [ActivityProgress] = [],
                                      pinned: BreakPin? = nil,
                                      outlook: MovedOutlook? = nil,
                                      durations: ExerciseDurations = .none) -> Choice {
        var choice = pick(now: now, day: day, settings: settings, health: health,
                          gapMinutes: gapMinutes, lunchDue: lunchDue,
                          planPreference: planPreference, habits: habits, history: history,
                          targets: targets, pinned: pinned, outlook: outlook)
        if let exercise = choice.exercise {
            let room = max(0, gapMinutes)
            if choice.reason == .pinned, let minutes = pinned?.minutes {
                choice.minutes = min(minutes, max(exercise.minutesLow, room))
            } else if exercise.kind == .lunch {
                choice.minutes = exercise.minutes(for: room)
            } else {
                // A walk or standing block chosen because minutes are missing
                // asks for what is missing, inside its range.
                let wanted = choice.reason == .standingBehind
                    ? outlook.map { min($0.shortfall, MovedOutlook.longestCatchUp) } : nil
                choice.minutes = durations.minutes(for: exercise, room: room, wanted: wanted)
            }
        }
        return choice
    }

    static func pick(now: Date, day: WorkDay, settings: AppSettings,
                     health: HealthSnapshot, gapMinutes: Int,
                     lunchDue: Bool,
                     planPreference: BreakPlanItem?,
                     habits: BreakHabits,
                     history: ExerciseHistory,
                     targets: [ActivityProgress],
                     pinned: BreakPin?,
                     outlook: MovedOutlook?) -> Choice {
        // Habits only reorder the choices that are a matter of taste. Lunch,
        // stress and the standing target are decided by what was measured.
        let habits = settings.adaptToHabits ? habits : .none
        let candidates = ExerciseLibrary.available(settings: settings)
        let gap = max(0, gapMinutes)

        if lunchDue, gap >= settings.lunchTargetMinutes {
            if let lunch = candidates.first(where: { $0.kind == .lunch }) {
                return Choice(exercise: lunch, reason: .lunchWindow, microBreak: false)
            }
        }

        if let stress = health.stress, stress >= settings.garmin.stressHigh, gap >= 2 {
            let breathing = candidates.filter { $0.kind == .boxBreathing && $0.minutesLow <= gap }
            if let ex = breathing.min(by: { $0.minutesLow < $1.minutesLow }) {
                return Choice(exercise: ex, reason: .stressHigh(stress), microBreak: false)
            }
        }

        if gap < 2 {
            // Nothing fits in under two minutes.
            return Choice(exercise: nil, reason: .none, microBreak: false)
        }

        // The user's own pick for this slot. Lunch and high stress were
        // decided above; everything else gives way, including what is held
        // back, because this choice was made by hand for this break.
        if let pinned,
           let ex = candidates.first(where: { $0.id == pinned.exerciseID && $0.kind != .lunch }),
           ex.minutesLow <= gap {
            return Choice(exercise: ex, reason: .pinned, microBreak: false)
        }

        let lowReason = lowEnergyReason(settings: settings, health: health)
        let seated = BreakReason.seated(day.seatedMinutes)
        let held = heldBack(day: day, settings: settings, health: health, history: history,
                            targets: targets, outlook: outlook)

        // The plan's pick stands unless it is held back: a hard set on a
        // low-energy day, something turned down today, or a walk after the
        // moved goal is met. Lunch is never a plan pick: the lunch rule owns it.
        if let planPreference,
           let ex = candidates.first(where: { $0.id == planPreference.exerciseID && $0.kind != .lunch }),
           !held.contains(ex.id) {
            return Choice(exercise: ex, reason: lowReason ?? seated,
                          microBreak: gap < 5, planItem: planPreference)
        }

        // Behind on standing and walking, with more to find than the calls
        // ahead will give: a gap that holds a block gets one. The one you do
        // more often goes first.
        // An activity target that is behind and fits goes first: you asked
        // for it. So does variety: never two blocks in a row.
        let owedFits = targets.contains { progress in
            progress.isBehind && candidates.contains {
                ActivityTargets.key(for: $0) == progress.id && !ActivityTargets.hasOwnGoal($0.kind)
                    && $0.kind != .lunch && $0.minutesLow <= gap && !held.contains($0.id)
            }
        }
        let lastWasBlock = day.lastBreakKind.map {
            $0 == .walkingPad || $0 == .standingBlock || $0 == .outdoorWalk
        } ?? false
        let behind = outlook?.isBehind
            ?? (day.standingMinutes < day.targets.standingMinutes / 2 && day.seatedMinutes > 90)
        if lowReason == nil, behind, !owedFits, !lastWasBlock, gap >= 15 {
            let blocks = candidates.filter {
                isMovedBlock($0, settings: settings) && $0.kind != .outdoorWalk
                    && $0.minutesLow <= gap && !held.contains($0.id)
                    && !habits.isAvoided($0.kind)
            }
            if let ex = blocks.max(by: {
                (habits.favor($0.id), $0.kind == .walkingPad ? 1 : 0, $1.id)
                    < (habits.favor($1.id), $1.kind == .walkingPad ? 1 : 0, $0.id)
            }) {
                return Choice(exercise: ex, reason: .standingBehind, microBreak: false)
            }
        }

        // Everything that fits takes turns. The record decides first: what was
        // done least today, then what was done longest ago, so an exercise
        // that has never been done comes up instead of the same two repeating.
        let order = baseOrder(lowEnergy: lowReason != nil)
        // A target that is behind its pace comes before the rotation and
        // before learned habits: the user asked for it. The further behind,
        // the earlier. Lunch and breathing have goals of their own.
        var owedByKey: [String: ActivityProgress] = [:]
        for progress in targets where progress.isBehind { owedByKey[progress.id] = progress }
        func owed(_ ex: ExerciseDef) -> ActivityProgress? {
            ActivityTargets.hasOwnGoal(ex.kind) ? nil : owedByKey[ActivityTargets.key(for: ex)]
        }
        func rank(_ ex: ExerciseDef) -> [Int] {
            let repeated = ex.id == day.lastExerciseID ? 2
                : (ex.kind == day.lastBreakKind && ex.kind != .custom ? 1 : 0)
            let pull = owed(ex).map { -1 - Int(($0.shortfall * 1000).rounded()) } ?? 0
            return [held.contains(ex.id) ? 1 : 0,
                    pull,
                    habits.isAvoided(ex.kind) ? 1 : 0,
                    repeated,
                    // What you do often wins a tie, never a second turn
                    // before everything else has had one today.
                    (history.doneToday[ex.id] ?? 0) * 3 - habits.favor(ex.id),
                    history.lastDone[ex.id].map { Int($0.timeIntervalSince1970) } ?? 0,
                    order.firstIndex(of: ex.kind) ?? order.count,
                    ex.minutesLow]
        }
        // A targeted block joins the pool even though blocks are otherwise
        // left to call rules: a walking-pad target has to be reachable.
        let pool = candidates.filter {
            (order.contains($0.kind) || owed($0) != nil) && $0.kind != .lunch && $0.minutesLow <= gap
        }
        let ranked = pool.map { (rank($0), $0) }.sorted {
            $0.0 == $1.0 ? $0.1.id < $1.1.id : $0.0.lexicographicallyPrecedes($1.0)
        }
        if let ex = ranked.first?.1 {
            let wanted: BreakReason? = held.contains(ex.id) ? nil : owed(ex).map {
                .activityTarget("\($0.title) is behind, \($0.summary)")
            }
            return Choice(exercise: ex, reason: lowReason ?? wanted ?? seated, microBreak: gap < 5)
        }
        if let ex = candidates.filter({ $0.kind != .lunch }).min(by: { $0.minutesLow < $1.minutesLow }) {
            return Choice(exercise: ex, reason: seated, microBreak: gap < 5)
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
        case .activityTarget(let sentence):
            parts.append(sentence)
        case .pinned:
            parts.append("Your pick for this break")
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
