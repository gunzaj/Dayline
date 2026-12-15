import Foundation

/// What a break slot in today's plan is likely to be.
public struct SlotForecast: Hashable, Sendable {
    public enum Source: Hashable, Sendable {
        /// The user's own pick for the slot.
        case pinned
        /// From today's AI plan, with its sentence.
        case plan(String)
        /// An activity that is behind its target, with the sentence for it.
        case target(String)
        /// A standing or walking block, because those minutes are behind.
        case behind
        /// A gentle pick for a low-energy day.
        case gentle
        /// The ordinary rotation.
        case rotation
    }

    public var slotID: String
    public var exercise: ExerciseDef
    public var minutes: Int
    public var source: Source

    /// One line under the slot's title.
    public var note: String {
        switch source {
        case .pinned: return "Your pick"
        case .plan(let why): return why.isEmpty ? "From today's AI plan" : why
        case .target(let sentence): return sentence
        case .behind: return "Standing and walking are behind, and the calls ahead will not close it"
        case .gentle: return "Likely pick · gentle, because energy is low"
        case .rotation: return "Likely pick · changes with stress, energy and what you skip"
        }
    }
}

/// Runs the engine's choice forward through the rest of today's break slots.
/// It is a forecast: the real pick is made when the break comes due, with the
/// stress and Body Battery of that moment.
public enum BreakForecast {

    public static func slots(in plan: DayPlan) -> [PlanItem] {
        plan.timeline.filter { $0.kind == .breakOpportunity }.sorted { $0.start < $1.start }
    }

    /// Minutes a break starting in this slot has, from `now` if the slot is
    /// already running.
    public static func room(in slot: PlanItem, now: Date) -> Int {
        TimeRange.minutesBetween(max(slot.start, now), slot.gapEnd ?? slot.end)
    }

    /// `events` should cover the last two weeks: the rotation and the weekly
    /// targets both read them. Each simulated pick is added to the record
    /// before the next slot is chosen, so the plan shows a mix.
    public static func picks(plan: DayPlan, day: WorkDay?, settings: AppSettings,
                             events: [BreakEvent], health: HealthSnapshot,
                             habits: BreakHabits = .none, breakPlan: BreakPlan? = nil,
                             pins: [BreakPin] = [], skips: [BreakSkip] = [],
                             offDays: Set<String> = [],
                             durations: ExerciseDurations = .none,
                             now: Date, calendar: Calendar = .current) -> [String: SlotForecast] {
        let key = DayKey.make(plan.workStart, calendar: calendar)
        if let day, day.end != nil || day.isOff { return [:] }
        var simDay = day ?? WorkDay(dayKey: key, date: plan.workStart, targets: settings.targets)
        var simEvents = events
        var simPlan = settings.ai.applyBreakPlan
            ? breakPlan.flatMap { BreakPlanBuilder.isCurrent($0, settings: settings, now: now) ? $0 : nil }
            : nil
        var freePins = pins.filter { $0.dayKey == key }
        let week = Set(ActivityTargets.weekKeys(containing: plan.workStart, calendar: calendar))
        var picks: [String: SlotForecast] = [:]

        for slot in slots(in: plan) where (slot.until ?? slot.end) > now {
            // A break the user dropped has no pick, and leaves the rotation
            // for the slots after it as it was.
            if skips.contains(where: { $0.dayKey == key && $0.start == slot.start }) { continue }
            let at = max(slot.start, now)
            let room = room(in: slot, now: now)
            guard room >= 2 else { continue }
            // Stress is a reading of this moment. Body Battery and last
            // night's sleep say something about the whole day.
            var slotHealth = health
            if at.timeIntervalSince(now) > 15 * 60 { slotHealth.stress = nil }
            let history = ExerciseHistory(events: simEvents, todayKey: key)
            let targets = ActivityTargets.progress(targets: simDay.targets.activities,
                                                   events: simEvents.filter { week.contains($0.dayKey) },
                                                   now: at, settings: settings, offDays: offDays,
                                                   calendar: calendar)
            // The calls on your feet between now and this slot are counted
            // as taken, so the slot after a walking call does not ask for
            // the walk again.
            var slotDay = simDay
            slotDay.standingMinutes += plan.standingSuggestions
                .filter { $0.event.end > now && $0.event.start < at }
                .reduce(0) { $0 + TimeRange.minutesBetween(max($1.event.start, now), min($1.event.end, at)) }
            let outlook = MovedOutlook(done: slotDay.standingMinutes,
                                       target: slotDay.targets.standingMinutes,
                                       callsAhead: MovedOutlook.callsAhead(in: plan, now: at),
                                       pace: ActivityTargets.dayPace(now: at, settings: settings,
                                                                     calendar: calendar))
            let held = BreakEngine.heldBack(day: slotDay, settings: settings, health: slotHealth,
                                            history: history, targets: targets, outlook: outlook)
            let preference = BreakPlanBuilder.item(for: at, plan: simPlan, gaps: plan.freeGaps,
                                                   settings: settings, now: now, excluding: held)
            let pin = freePins.first { $0.start == slot.start } ?? BreakPin.current(freePins, at: at)
            let choice = BreakEngine.chooseExercise(now: at, day: slotDay, settings: settings,
                                                    health: slotHealth, gapMinutes: room,
                                                    lunchDue: false, planPreference: preference,
                                                    habits: habits, history: history,
                                                    targets: targets, pinned: pin,
                                                    outlook: outlook, durations: durations)
            guard let exercise = choice.exercise else { continue }
            let minutes = choice.minutes ?? durations.minutes(for: exercise, room: room)
            let source: SlotForecast.Source
            switch choice.reason {
            case .pinned: source = .pinned
            case .activityTarget(let sentence): source = .target(sentence)
            case .standingBehind: source = choice.planItem.map { .plan($0.why) } ?? .behind
            case .lowEnergy, .lowSleep: source = choice.planItem.map { .plan($0.why) } ?? .gentle
            default: source = choice.planItem.map { .plan($0.why) } ?? .rotation
            }
            picks[slot.id] = SlotForecast(slotID: slot.id, exercise: exercise, minutes: minutes,
                                          source: source)

            // Carry the pick forward as if it had been done.
            let custom = settings.customEquipment.first { $0.exerciseID == exercise.id }
            simEvents.append(BreakEvent(id: "forecast-" + slot.id, dayKey: key, exerciseID: exercise.id,
                                        kind: exercise.kind, plannedAt: at, startedAt: at,
                                        endedAt: at.adding(minutes: minutes), outcome: .done,
                                        minutes: minutes,
                                        title: exercise.kind == .custom ? exercise.name : nil,
                                        countsAsStanding: custom?.countsAsStanding))
            BreakAccount.rebuild(day: &simDay, breaks: simEvents.filter { $0.dayKey == key })
            simDay.lastExerciseID = exercise.id
            simDay.lastBreakKind = exercise.kind
            simDay.seatedMinutes = 0
            if choice.reason == .pinned, let pin { freePins.removeAll { $0.id == pin.id } }
            if let used = choice.planItem?.id { simPlan?.usedItemIDs.append(used) }
        }
        return picks
    }

    /// The slot the engine's next break belongs to, so the plan can show that
    /// break at the engine's time instead of where the slot was first drawn.
    /// Slots are laid out once, from the start of the day; real breaks drift
    /// from them with every late break and every change of interval.
    ///
    /// It is the earliest slot still open (not skipped, nothing recorded, not
    /// run out by `at`) whose window holds `at`: the window a pin uses, from
    /// a little before the slot until the next one. A break that comes sooner
    /// than that takes the next open slot, unless the slot is `fixed` to its
    /// time by a pin, a move or being added by hand.
    public static func liveSlot(in plan: DayPlan, at: Date, events: [BreakEvent],
                                skips: [BreakSkip] = [], fixed: Set<String> = [],
                                now: Date) -> PlanItem? {
        let open = slots(in: plan).filter { slot in
            let until = slot.until ?? slot.gapEnd ?? slot.end
            guard until > max(now, at) else { return false }
            if skips.contains(where: { $0.start == slot.start }) { return false }
            return slot.start > now || record(for: slot, events: events) == nil
        }
        guard let first = open.first else { return nil }
        if at >= first.start.adding(minutes: -BreakPin.leadMinutes) { return first }
        return fixed.contains(first.id) ? nil : first
    }

    /// What can be pinned to a slot: everything available that fits the time
    /// the slot still has. Lunch has its own card.
    public static func options(for slot: PlanItem, settings: AppSettings, now: Date) -> [ExerciseDef] {
        let room = room(in: slot, now: now)
        return ExerciseLibrary.available(settings: settings)
            .filter { $0.kind != .lunch && $0.minutesLow <= room }
    }

    /// The break that was taken or skipped in a slot, for a slot that has
    /// passed. Standing calls and lunch are not breaks from a slot.
    public static func record(for slot: PlanItem, events: [BreakEvent]) -> BreakEvent? {
        let from = slot.start.adding(minutes: -BreakPin.leadMinutes)
        let until = slot.until ?? slot.end
        return events
            .filter { event in
                guard event.kind != .lunch, event.sourceEventID == nil,
                      event.outcome == .done || event.outcome == .skipped else { return false }
                let at = event.startedAt ?? event.plannedAt
                return at >= from && at < until
            }
            .min { lhs, rhs in
                // A finished break says more about the slot than a skip.
                if (lhs.outcome == .done) != (rhs.outcome == .done) { return lhs.outcome == .done }
                return (lhs.startedAt ?? lhs.plannedAt) < (rhs.startedAt ?? rhs.plannedAt)
            }
    }
}
