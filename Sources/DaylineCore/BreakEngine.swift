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
    case stressHigh(Int)
    case lowEnergy(Int)
    case lowSleep(Int)
    /// The best card of the menu. Carries its two facts, such as
    /// "Due: 1 of 3 today · Fits your 20 min".
    case activityTarget(String)
    case none

    /// True for the reasons a measurement or the lunch window set. A
    /// suggestion asked for earlier, before the break was due, gives way to
    /// these; one asked for on the due card is an explicit choice and stays.
    public var outranksEarlierAdvice: Bool {
        switch self {
        case .stressHigh, .lowEnergy, .lowSleep, .lunchWindow: return true
        case .seated, .afterLongBlock, .activityTarget, .none:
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
    /// Everything scored for this break, best first. The exercise above is
    /// its first card. `nil` for lunch, which keeps its own rule.
    public var menu: BreakMenu?
    /// While a call runs: what could be done in it. Never a prompt.
    public var callMenu: BreakMenu?
    /// Set when the break count moved the timing of the next break.
    public var paceNote: String?
    /// How long the break is suggested to run: the session I set.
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
                              habits: BreakHabits = .none,
                              history: ExerciseHistory = .none,
                              score: ScoreInputs = .none,
                              skips: [BreakSkip] = [],
                              moves: [BreakMove] = [],
                              additions: [BreakAddition] = [],
                              health: HealthSnapshot,
                              media: MediaState,
                              activeBreak: Bool,
                              activeKind: BreakKind? = nil,
                              calendar: Calendar = .current) -> BreakDecision {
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
            // What could be done in this call. The camera decides what shows.
            if isCall {
                let moment = BreakMoment.call(currentMeeting, at: now, cameraOff: score.cameraOff,
                                              calendar: calendar)
                decision.callMenu = Scorer.menu(moment: moment, settings: settings, inputs: score,
                                                health: ScoreHealth(health, settings: settings),
                                                event: currentMeeting, calendar: calendar)
            }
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
        let lunchDone = day.lunchMinutes >= settings.lunchTargetMinutes || day.lunchAwayAt != nil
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
            // Lunch is offered quietly as soon as it fits. It gets louder only
            // once the sitting timer has run out too, counted from when lunch
            // became possible: a deadline that passed during the morning's
            // calls must not open the window with a full-screen prompt. Not
            // Now and a snooze move that timer, so they hold lunch back too.
            // It stops at the notification, below.
            let window = todayLunch.contains(now) ? todayLunch : yesterdayLunch
            let opened = max(window.start, gap?.start ?? window.start)
            dueAt = day.nextBreakDue.map { min(now, max($0, opened)) } ?? now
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

        // The menu for a break at `date`: the same scorer the forecast runs.
        // Stress is a reading of this moment, so a preview further out than
        // a quarter of an hour is scored without it.
        func menu(at date: Date) -> BreakMenu {
            let end = gapEndDate ?? date
            var reading = health
            if date.timeIntervalSince(now) > 15 * 60 { reading.stress = nil }
            let moment = BreakMoment.free(at: date, room: TimeRange.minutesBetween(date, end),
                                          calendar: calendar)
            return Scorer.menu(moment: moment, settings: settings, inputs: score,
                               health: ScoreHealth(reading, settings: settings), calendar: calendar)
        }
        // Preview the best card so the heads-up can name it and "Start
        // early" starts it. At due time the measurements get another look.
        func preview(for date: Date) {
            let upcoming = menu(at: date)
            decision.menu = upcoming
            guard let best = upcoming.best else { return }
            decision.exercise = best.activity.exercise
            decision.kind = best.activity.kind
            decision.minutes = best.minutes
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
        // Lunch waits for me to be hungry, so it never takes over the screen.
        if lunchDue, step > .notification { step = .notification }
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

        // Choose what the break is: lunch by its own rule, then the menu.
        if lunchDue, gapMinutes >= settings.lunchTargetMinutes,
           let lunch = ExerciseLibrary.lunch.first {
            decision.exercise = lunch
            decision.kind = .lunch
            decision.minutes = lunch.minutes(for: max(0, gapMinutes))
            decision.reason = .lunchWindow
        } else {
            let offered = menu(at: now)
            decision.menu = offered
            guard let best = offered.best else {
                decision.isDue = false
                decision.step = .none
                decision.menuLabel = "Waiting"
                decision.why = BreakMenu.nothingFits
                return decision
            }
            decision.exercise = best.activity.exercise
            decision.kind = best.activity.kind
            decision.minutes = best.minutes
            decision.microBreak = gapMinutes < 5
            // A measurement that moved the pick is named first. Otherwise
            // the card says why in the best card's own two facts.
            if let stress = health.stress, stress >= settings.garmin.stressHigh,
               best.activity.kind == .boxBreathing {
                decision.reason = .stressHigh(stress)
            } else if let low = lowEnergyReason(settings: settings, health: health) {
                decision.reason = low
            } else if case .afterLongBlock = reason {
                decision.reason = reason
            } else {
                decision.reason = .activityTarget(best.why)
            }
        }

        decision.menuLabel = decision.isPausedByMedia ? "Waiting" : "Break now"
        decision.why = whyText(decision: decision, day: day, health: health, settings: settings)
        return decision
    }

    // MARK: Choosing a break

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

    static func whyText(decision: BreakDecision, day: WorkDay, health: HealthSnapshot,
                        settings: AppSettings) -> String {
        var parts: [String] = []
        switch decision.reason {
        case .afterLongBlock(let minutes):
            parts.append(minutes > 0 ? "\(minutes) min of calls just ended" : "Long block of calls just ended")
        case .lunchWindow:
            parts.append("Midday window is free")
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
        case .none:
            break
        }
        if let stress = health.stress, stress >= settings.garmin.stressHigh, case .stressHigh = decision.reason {} else if let stress = health.stress {
            if stress >= settings.garmin.stressHigh { parts.append("Stress \(stress)") }
        }
        // The best card's two facts follow a measurement that was named first.
        if let best = decision.menu?.best, decision.kind != .lunch {
            if case .activityTarget = decision.reason {} else { parts.append(best.why) }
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
