import Foundation

// Dayline plans in local time, so work hours, the lunch window and the
// wind-down follow the Mac wherever it goes. Two things must not follow it:
// the day a record was lived on, and a workday that the new zone's calendar
// date would otherwise orphan. This file handles the second; `dayKey` on
// check-ins and journal entries handles the first.

public enum Travel {
    public enum Outcome: Equatable, Sendable {
        case unchanged
        /// No zone was recorded before. Nothing to reconcile.
        case firstSeen
        /// `movedDay` is set when the running workday was carried to the new
        /// zone's date.
        case changed(from: String, to: String, movedDay: String?)
    }

    /// Call whenever the system time zone might have changed. Records the
    /// zone and, when it changed, repairs the one case that breaks a day: a
    /// workday filed under a date that the new zone has not reached yet.
    ///
    /// Moving east needs no repair. The old date is simply in the past, like
    /// any day left running at midnight. Moving west far enough for the date
    /// to step back leaves today's work filed under "tomorrow"; left alone,
    /// tomorrow would open as a day already hours old.
    @discardableResult
    public static func reconcile(state: inout AppState, zoneID: String, now: Date,
                                 calendar: Calendar = .current) -> Outcome {
        guard let previous = state.lastTimeZoneID else {
            state.lastTimeZoneID = zoneID
            return .firstSeen
        }
        guard previous != zoneID else { return .unchanged }
        state.lastTimeZoneID = zoneID

        let todayKey = DayKey.make(now, calendar: calendar)
        var moved: String?
        // Only a day that was actually started can be ahead of the clock.
        let ahead = state.days.filter { $0.dayKey > todayKey && $0.start != nil }
            .sorted { $0.dayKey < $1.dayKey }
        for future in ahead {
            guard let start = future.start, start <= now else { continue }
            fold(dayKey: future.dayKey, into: todayKey, state: &state)
            moved = future.dayKey
        }
        return .changed(from: previous, to: zoneID, movedDay: moved)
    }

    /// Moves one day's records to another key. When the target already has a
    /// record, the two are joined and the totals rebuilt from the activities.
    static func fold(dayKey source: String, into target: String, state: inout AppState) {
        guard source != target, let from = state.days.first(where: { $0.dayKey == source }) else { return }
        for index in state.breaks.indices where state.breaks[index].dayKey == source {
            state.breaks[index].dayKey = target
        }
        for index in state.checkIns.indices where state.checkIns[index].dayKey == source {
            state.checkIns[index].dayKey = target
        }
        for index in state.journal.indices where state.journal[index].dayKey == source {
            state.journal[index].dayKey = target
        }
        if let plan = state.breakPlans.removeValue(forKey: source), state.breakPlans[target] == nil {
            var rekeyed = plan
            rekeyed.dayKey = target
            state.breakPlans[target] = rekeyed
        }
        // Calendar snapshots are keyed by local date and are refetched after
        // a zone change, so the stale key is dropped rather than moved.
        state.calendarSnapshots.removeValue(forKey: source)
        state.days.removeAll { $0.dayKey == source }

        var merged: WorkDay
        if var existing = state.days.first(where: { $0.dayKey == target }) {
            // The earlier start and the still-open end win: it is one day.
            existing.start = [existing.start, from.start].compactMap { $0 }.min()
            existing.startSource = existing.startSource ?? from.startSource
            if from.end == nil {
                existing.end = nil
                existing.endSource = nil
            }
            existing.seatedMinutes = from.end == nil ? from.seatedMinutes : existing.seatedMinutes
            existing.seatedSince = from.end == nil ? from.seatedSince : existing.seatedSince
            existing.longestSeatedMinutes = max(existing.longestSeatedMinutes, from.longestSeatedMinutes)
            existing.idleStandingMinutes = (existing.idleStandingMinutes ?? 0) + (from.idleStandingMinutes ?? 0)
            existing.lunchAwayAt = existing.lunchAwayAt ?? from.lunchAwayAt
            existing.nextBreakDue = from.nextBreakDue ?? existing.nextBreakDue
            existing.lastBreakKind = from.lastBreakKind ?? existing.lastBreakKind
            existing.lastBreakEnd = [existing.lastBreakEnd, from.lastBreakEnd].compactMap { $0 }.max()
            existing.lastExerciseID = from.lastExerciseID ?? existing.lastExerciseID
            existing.isOff = false
            merged = existing
            state.days.removeAll { $0.dayKey == target }
        } else {
            merged = from
            merged.dayKey = target
            merged.id = "day-" + target
        }
        BreakAccount.rebuild(day: &merged, breaks: state.breaks.filter { $0.dayKey == target })
        state.days.append(merged)
        state.days.sort { $0.dayKey < $1.dayKey }
    }

    /// One sentence for the toast.
    public static func message(_ outcome: Outcome, settings: AppSettings, now: Date,
                               calendar: Calendar = .current) -> String? {
        guard case .changed(_, let zone, let moved) = outcome else { return nil }
        let place = zone.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? zone
        var text = "Time zone changed to \(place)."
        if let range = settings.workRange(for: now, calendar: calendar) {
            text += " Work hours now run \(Fmt.time.string(from: range.start)) to \(Fmt.time.string(from: range.end)) local time."
        } else {
            text += " Today is not a workday here."
        }
        if moved != nil { text += " Today's work so far came with you." }
        return text
    }
}

extension Fmt {
    /// Formatters are created once. After the system zone changes they must
    /// be told, or every time on screen stays in the zone the app launched in.
    public static func useTimeZone(_ zone: TimeZone) {
        for formatter in [time, time24, weekdayShort, weekdayLong, dayMonth, dayMonthYear, monthShort] {
            formatter.timeZone = zone
        }
    }
}
