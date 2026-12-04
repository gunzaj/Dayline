import Foundation

/// Turns a provider answer into a stored, validated break plan, and picks the
/// next planned item for the engine. Everything here is pure: the engine and
/// the checks both use it, and nothing awaits.
public enum BreakPlanBuilder {
    public static let maxItemsPerGap = 3
    public static let maxItemsPerPlan = 12
    public static let maxReasonCharacters = 140
    public static let maxNoteCharacters = 200
    /// How far a model-supplied gap start may sit from the real gap start.
    public static let gapMatchTolerance: TimeInterval = 60

    // MARK: Settings fingerprint

    /// A stable hash of the settings that change the catalog or the gaps.
    /// Health, the calendar and the clock are deliberately absent: Garmin
    /// updates every 15 minutes, and re-requesting the plan each time would
    /// defeat the one-call-a-day budget.
    public static func settingsFingerprint(_ settings: AppSettings) -> String {
        var parts: [String] = ["v1"]

        // Equipment rows, including removed ones (absent), so removing a kind
        // changes the fingerprint just like disabling it.
        let equipment = settings.equipment
            .map { "\($0.id.rawValue):\($0.enabled ? 1 : 0)" }
            .sorted()
            .joined(separator: ",")
        parts.append("equipment=\(equipment)")

        let custom = settings.customEquipment
            .map { "\($0.id):\($0.enabled ? 1 : 0):\($0.minutes):\($0.countsAsStanding ? 1 : 0):\($0.name):\($0.intensity):\($0.steps.count)" }
            .sorted()
            .joined(separator: ",")
        parts.append("custom=\(custom)")

        parts.append("disabled=" + settings.disabledExerciseIDs.sorted().joined(separator: ","))

        let customizations = settings.exerciseCustomizations.keys.sorted().map { id -> String in
            guard let c = settings.exerciseCustomizations[id] else { return id }
            let values: [Int?] = [c.minutesLow, c.minutesHigh, c.targetReps,
                                  c.inhaleSeconds, c.holdSeconds, c.exhaleSeconds,
                                  c.holdAfterExhaleSeconds, c.intervalWorkSeconds,
                                  c.intervalRestSeconds, c.intervalRounds,
                                  c.sets, c.restSeconds]
            return id + ":" + values.map { $0.map(String.init) ?? "-" }.joined(separator: ",")
        }
        parts.append("customized=\(customizations.joined(separator: ";"))")

        let hours = settings.dayHours
            .sorted { $0.weekday < $1.weekday }
            .map { "\($0.weekday):\($0.enabled ? 1 : 0):\($0.start.minutes)-\($0.end.minutes)" }
            .joined(separator: ",")
        parts.append("hours=\(hours)")

        parts.append("lunch=\(settings.lunchWindowStart.minutes)-\(settings.lunchWindowEnd.minutes)")
        return fnv1a(parts.joined(separator: "|"))
    }

    private static func fnv1a(_ value: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(format: "%016llx", hash)
    }

    /// A stored plan is used only for the day it was made and while the
    /// settings that shaped it still hold. Health and calendar changes are
    /// handled per item at use time.
    public static func isCurrent(_ plan: BreakPlan, settings: AppSettings, now: Date) -> Bool {
        plan.dayKey == DayKey.make(now)
            && plan.settingsFingerprint == settingsFingerprint(settings)
    }

    // MARK: Time resolution

    /// Resolves an `HH:mm` answer against the work window, not midnight of the
    /// day key. When the window crosses midnight, a time earlier than the work
    /// start belongs to the next calendar day.
    public static func resolve(time raw: String, workStart: Date, workEnd: Date,
                               calendar: Calendar = .current) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let time = TimeOfDay(trimmed) else { return nil }
        var candidate = time.date(on: workStart, calendar: calendar)
        if candidate < workStart {
            candidate = DayKey.adding(days: 1, to: candidate, calendar: calendar)
        }
        guard candidate >= workStart, candidate < workEnd else { return nil }
        return candidate
    }

    // MARK: Validation

    /// Parses and validates one provider answer. Unknown exercises, disabled
    /// equipment, gaps that do not exist, exercises that no longer fit and
    /// lunch-window conflicts are dropped and counted. Anything unreadable
    /// produces a plan with no items.
    public static func validate(raw: String, plan: DayPlan?, state: AppState,
                                now: Date) -> BreakPlan {
        let settings = state.settings
        let dayKey = DayKey.make(now)
        var result = BreakPlan(dayKey: dayKey, createdAt: now,
                               provider: settings.ai.provider.shortTitle,
                               model: settings.ai.effectivePlanningModel,
                               settingsFingerprint: settingsFingerprint(settings))
        guard let plan, let draft = parseDraft(raw) else { return result }

        let available = ExerciseLibrary.available(settings: settings)
        let day = state.day(dayKey)
        let lunchUntaken = (day?.lunchMinutes ?? 0) < settings.lunchTargetMinutes
            && !(day?.lunchSkipped ?? false)

        var kept: [BreakPlanItem] = []
        var order: [Date: Int] = [:]
        var perGap: [Date: Int] = [:]
        var seen: [Date: Set<String>] = [:]
        // Items the parser could not read never reach the loop below, but
        // they were still dropped.
        var rejected = draft.unreadable

        for gapDraft in draft.gaps {
            rejected += gapDraft.unreadable
            guard let start = resolve(time: gapDraft.start,
                                      workStart: plan.workStart, workEnd: plan.workEnd),
                  let gap = plan.freeGaps.first(where: {
                      abs($0.start.timeIntervalSince(start)) <= gapMatchTolerance
                  }) else {
                // An unknown gap drops all of its items.
                rejected += gapDraft.items.count
                continue
            }
            guard gap.end > now else {
                rejected += gapDraft.items.count
                continue
            }
            for rawItem in gapDraft.items {
                if kept.count >= maxItemsPerPlan || (perGap[gap.start] ?? 0) >= maxItemsPerGap {
                    rejected += 1
                    continue
                }
                guard let item = validate(item: rawItem, gap: gap, plan: plan,
                                          available: available, lunchUntaken: lunchUntaken,
                                          startDate: gap.start,
                                          order: order[gap.start] ?? 0) else {
                    rejected += 1
                    continue
                }
                // The same exercise twice in one gap is one suggestion.
                guard seen[gap.start, default: []].insert(item.exerciseID).inserted else {
                    rejected += 1
                    continue
                }
                kept.append(item)
                order[gap.start] = (order[gap.start] ?? 0) + 1
                perGap[gap.start] = (perGap[gap.start] ?? 0) + 1
            }
        }

        result.items = kept
        result.note = draft.note
        result.rejectedCount = rejected
        return result
    }

    /// Validates a single on-demand answer against the gap that contains now.
    /// `excluding` keeps "Pick something else" from returning the exercise the
    /// ladder just offered.
    public static func validateAdvice(raw: String, plan: DayPlan?, state: AppState,
                                      now: Date,
                                      excluding: [String] = []) -> BreakPlanItem? {
        guard let plan, let gap = plan.gap(at: now), gap.end > now,
              let rawItem = parseAdvice(raw) else { return nil }
        guard !excluding.contains(rawItem.exerciseID) else { return nil }
        let settings = state.settings
        let day = state.day(DayKey.make(now))
        let lunchUntaken = (day?.lunchMinutes ?? 0) < settings.lunchTargetMinutes
            && !(day?.lunchSkipped ?? false)
        return validate(item: rawItem, gap: gap, plan: plan,
                        available: ExerciseLibrary.available(settings: settings),
                        lunchUntaken: lunchUntaken, startDate: gap.start, order: 0)
    }

    private static func validate(item rawItem: RawItem, gap: TimeRange, plan: DayPlan,
                                 available: [ExerciseDef], lunchUntaken: Bool,
                                 startDate: Date, order: Int) -> BreakPlanItem? {
        guard let exercise = available.first(where: { $0.id == rawItem.exerciseID }) else {
            return nil
        }
        // The model does not choose the length; `minutes(for:)` does at use
        // time. The lowest length is what has to fit.
        guard exercise.minutesLow <= gap.minutes else { return nil }
        // Lunch belongs to the engine's lunch rule. Inside the protected
        // window, before lunch, only lunch is kept; anywhere else, or once
        // lunch is taken, a planned lunch is dropped.
        let lunchSlot = lunchUntaken && (plan.lunchWindow.map { gap.overlaps($0) } ?? false)
        guard (exercise.kind == .lunch) == lunchSlot else { return nil }
        return BreakPlanItem(id: IDGen.make("planitem"),
                             gapStart: gap.start, gapEnd: gap.end,
                             order: order, exerciseID: exercise.id,
                             why: cleanReason(rawItem.why),
                             confidence: rawItem.confidence)
    }

    /// One line, trimmed, cut at 140 characters.
    public static func cleanReason(_ raw: String) -> String {
        let collapsed = raw
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(collapsed.prefix(maxReasonCharacters))
    }

    static func cleanNote(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let cleaned = cleanReason(String(raw.prefix(maxNoteCharacters)))
        return cleaned.isEmpty ? nil : cleaned
    }

    // MARK: Draft parsing

    struct RawItem: Sendable {
        var exerciseID: String
        var why: String
        var confidence: Double
    }

    struct Draft: Sendable {
        struct Gap: Sendable {
            var start: String
            var items: [RawItem]
            /// Entries in this gap that had no readable exercise id.
            var unreadable = 0
        }
        var note: String?
        var gaps: [Gap]
        /// Items in gaps that had no readable start.
        var unreadable = 0
    }

    /// Every balanced object that carries a `gaps` array. Prose around the
    /// answer and a truncated tail are ignored rather than fatal.
    static func parseDraft(_ text: String) -> Draft? {
        for json in AIClient.balancedObjects(in: text) {
            guard let data = json.data(using: .utf8),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let gapList = root["gaps"] as? [[String: Any]] else { continue }
            var gaps: [Draft.Gap] = []
            var unreadable = 0
            for gapObject in gapList {
                let entries = gapObject["items"] as? [Any] ?? []
                guard let start = gapObject["start"] as? String else {
                    unreadable += entries.count
                    continue
                }
                let items = entries.compactMap { ($0 as? [String: Any]).flatMap(rawItem) }
                gaps.append(Draft.Gap(start: start, items: items,
                                      unreadable: entries.count - items.count))
            }
            return Draft(note: cleanNote(root["note"] as? String), gaps: gaps,
                         unreadable: unreadable)
        }
        return nil
    }

    /// On-demand uses the item shape without the `gaps` wrapper. A provider
    /// that wraps it anyway is accepted.
    static func parseAdvice(_ text: String) -> RawItem? {
        for json in AIClient.balancedObjects(in: text) {
            guard let data = json.data(using: .utf8),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }
            if let item = rawItem(root) { return item }
            if let items = root["items"] as? [[String: Any]],
               let item = items.compactMap(rawItem).first {
                return item
            }
            if let gaps = root["gaps"] as? [[String: Any]],
               let items = gaps.first?["items"] as? [[String: Any]],
               let item = items.compactMap(rawItem).first {
                return item
            }
        }
        return nil
    }

    private static func rawItem(_ object: [String: Any]) -> RawItem? {
        guard let exerciseID = object["exerciseId"] as? String,
              !exerciseID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let why = object["why"] as? String ?? ""
        let confidence: Double
        if let value = object["confidence"] as? Double {
            confidence = value
        } else if let value = object["confidence"] as? Int {
            confidence = Double(value)
        } else {
            confidence = 0
        }
        return RawItem(exerciseID: exerciseID, why: why, confidence: confidence)
    }

    // MARK: Matching

    /// The first unused item, by order, whose original gap overlaps the current
    /// free gap containing `date`, as long as the exercise is still available
    /// and its lowest length fits the minutes left in that gap. A planned lunch
    /// is never returned: the engine's lunch rule decides when lunch happens,
    /// so the item is only there for the Plan view. `excluding` names
    /// exercises the engine is holding back right now; their items are stepped
    /// over, not used up.
    public static func item(for date: Date, plan: BreakPlan?, gaps: [TimeRange],
                            settings: AppSettings, now: Date,
                            excluding: Set<String> = []) -> BreakPlanItem? {
        guard let plan, !plan.items.isEmpty else { return nil }
        guard let current = gaps.first(where: { $0.contains(date) }), current.end > now else {
            return nil
        }
        let available = ExerciseLibrary.available(settings: settings)
        let from = max(date, now)
        let minutesLeft = TimeRange.minutesBetween(from, current.end)
        return plan.unusedItems(in: current)
            .sorted { $0.order < $1.order }
            .first { candidate in
                guard !excluding.contains(candidate.exerciseID),
                      let exercise = available.first(where: { $0.id == candidate.exerciseID }) else {
                    return false
                }
                return exercise.kind != .lunch && exercise.minutesLow <= minutesLeft
            }
    }

    /// Unused items the calendar or the catalog has overtaken: the exercise is
    /// gone, or no free gap that overlaps the item's original gap can still
    /// hold it. A gap that simply passed without a break is not stale.
    public static func staleItemCount(plan: BreakPlan, gaps: [TimeRange],
                                      settings: AppSettings) -> Int {
        let available = ExerciseLibrary.available(settings: settings)
        return plan.items.filter { item in
            guard !plan.isUsed(item.id) else { return false }
            guard let exercise = available.first(where: { $0.id == item.exerciseID }) else {
                return true
            }
            return !gaps.contains { gap in
                (gap.intersection(item.gap)?.minutes ?? 0) >= exercise.minutesLow
            }
        }.count
    }
}

/// When the automatic morning request may run, and the retry rule that has to
/// survive a relaunch. Pure, so the app and the checks agree on the policy.
public enum BreakPlanScheduler {
    /// Do not wait for a Garmin sync longer than this after the day starts.
    public static let readinessGrace: TimeInterval = 10 * 60
    /// A failed attempt is retried once, no earlier than this.
    public static let retryDelay: TimeInterval = 3 * 3600
    /// Automatic attempts per workday.
    public static let attemptLimit = 2

    /// Garmin counts as ready when it is not connected, or when a sync landed
    /// after the day started.
    public static func garminReady(state: AppState, dayStart: Date) -> Bool {
        guard state.settings.garmin.connected else { return true }
        guard let synced = state.lastGarminSync else { return false }
        return synced >= dayStart
    }

    /// The first calendar refresh and, if connected, the first Garmin sync. The
    /// grace period means a failed or missing sync never blocks the plan.
    public static func isReady(dayStart: Date, now: Date,
                               calendarReady: Bool, garminReady: Bool) -> Bool {
        if now >= dayStart.addingTimeInterval(readinessGrace) { return true }
        return calendarReady && garminReady
    }

    public static func shouldAttempt(state: AppState, now: Date,
                                     calendarReady: Bool, garminReady: Bool) -> Bool {
        let settings = state.settings
        guard settings.ai.breakPlanning, !settings.showDemoData else { return false }
        let key = DayKey.make(now)
        guard let day = state.day(key), let start = day.start,
              day.end == nil, !day.isOff else { return false }
        guard now >= start else { return false }
        // Already planned: never pay twice for the same day.
        let stored = state.breakPlans[key].flatMap { $0.items.isEmpty ? nil : $0 }
        if let stored, BreakPlanBuilder.isCurrent(stored, settings: settings, now: now) {
            return false
        }
        if let attempt = state.lastBreakPlanAttempt, attempt.dayKey == key {
            switch attempt.outcome {
            case .empty:
                // An empty answer is not retried: the same inputs would most
                // likely produce the same answer.
                return false
            case .stored:
                // A plan the settings have overtaken is asked for again, once,
                // inside the same two-calls-a-day budget.
                guard stored != nil, attempt.count < attemptLimit else { return false }
            case .failed:
                guard attempt.count < attemptLimit else { return false }
                guard now >= attempt.attemptedAt.addingTimeInterval(retryDelay) else {
                    return false
                }
            }
        }
        return isReady(dayStart: start, now: now,
                       calendarReady: calendarReady, garminReady: garminReady)
    }

    /// Persists the outcome of one automatic attempt. The count belongs to the
    /// day, so a relaunch continues the same budget.
    public static func record(outcome: BreakPlanAttempt.Outcome, at attemptedAt: Date,
                              in state: inout AppState) {
        let key = DayKey.make(attemptedAt)
        var count = 1
        if let previous = state.lastBreakPlanAttempt, previous.dayKey == key {
            count = previous.count + 1
        }
        state.lastBreakPlanAttempt = BreakPlanAttempt(dayKey: key, attemptedAt: attemptedAt,
                                                      count: count, outcome: outcome)
    }
}
