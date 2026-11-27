import Foundation

public final class Store {
    public let directory: URL
    public let stateURL: URL
    public private(set) var lastSaveError: String?

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
            self.directory = base.appendingPathComponent("Dayline", isDirectory: true)
        }
        self.stateURL = self.directory.appendingPathComponent("state.json")
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    public var exportsDirectory: URL {
        directory.appendingPathComponent("Exports", isDirectory: true)
    }

    public var garminDirectory: URL {
        directory.appendingPathComponent("Garmin", isDirectory: true)
    }

    public func load() -> AppState {
        guard FileManager.default.fileExists(atPath: stateURL.path) else {
            return AppState()
        }
        do {
            let data = try Data(contentsOf: stateURL)
            var state = try decoder.decode(AppState.self, from: data)
            state.settings.showDemoData = state.settings.showDemoData
            return state
        } catch {
            lastSaveError = "Could not read state.json: \(error.localizedDescription)"
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let corrupt = directory.appendingPathComponent("state.corrupt-\(stamp).json")
            try? FileManager.default.moveItem(at: stateURL, to: corrupt)
            return AppState()
        }
    }

    @discardableResult
    public func save(_ state: AppState) -> Bool {
        do {
            let data = try encoder.encode(state)
            try data.write(to: stateURL, options: .atomic)
            lastSaveError = nil
            return true
        } catch {
            lastSaveError = "Could not save: \(error.localizedDescription)"
            return false
        }
    }

    public func backupIfNeeded(_ state: AppState, minimumInterval: TimeInterval = 24 * 3600) {
        let fm = FileManager.default
        let backupURL = directory.appendingPathComponent("state.backup.json")
        if let attrs = try? fm.attributesOfItem(atPath: backupURL.path),
           let modified = attrs[.modificationDate] as? Date,
           Date().timeIntervalSince(modified) < minimumInterval {
            return
        }
        if let data = try? encoder.encode(state) {
            try? data.write(to: backupURL, options: .atomic)
        }
    }

    public func loadBackup() -> AppState? {
        let backupURL = directory.appendingPathComponent("state.backup.json")
        guard let data = try? Data(contentsOf: backupURL) else { return nil }
        return try? decoder.decode(AppState.self, from: data)
    }

    /// Writes one Markdown file per day plus a full JSON dump into `folder`.
    @discardableResult
    public func exportJournal(_ state: AppState, to folder: URL) -> Int {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var written = 0
        let days = Set(state.journal.map { DayKey.make($0.at) })
            .union(state.checkIns.map { DayKey.make($0.at) })
            .sorted()
        for dayKey in days {
            let text = JournalExport.markdown(dayKey: dayKey, state: state)
            let url = folder.appendingPathComponent("\(dayKey).md")
            if (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil {
                written += 1
            }
        }
        if let dump = try? encoder.encode(state) {
            try? dump.write(to: folder.appendingPathComponent("dayline-journal.json"), options: .atomic)
        }
        return written
    }
}

public enum JournalExport {
    public static func markdown(dayKey: String, state: AppState) -> String {
        let day = state.day(dayKey)
        let checkIns = state.checkIns(on: dayKey)
        let entries = state.journal(on: dayKey)
        let breaks = state.breaks(on: dayKey).filter { $0.outcome != .planned }
        let metrics = Summarizer.metrics(dayKey: dayKey, state: state)
        var out: [String] = []
        let date = DayKey.date(from: dayKey) ?? Date()
        out.append("# \(Fmt.weekdayLong.string(from: date)) \(Fmt.dayMonthYear.string(from: date))")
        out.append("")

        if let day {
            out.append("## Day")
            out.append("- Started: \(day.start.map { Fmt.time.string(from: $0) } ?? "—")")
            out.append("- Ended: \(day.end.map { Fmt.time.string(from: $0) } ?? "—")")
            out.append("- Standing / walking: \(day.standingMinutes) / \(day.walkingMinutes) min (target \(day.targets.standingMinutes))")
            out.append("- Breaks: \(metrics.breaksTaken) taken, \(metrics.breaksSkipped) skipped")
            out.append("- Lunch away: \(day.lunchMinutes) min")
            out.append("- Longest seated stretch: \(day.longestSeatedMinutes) min")
            out.append("- Meetings: \(Fmt.duration(day.meetingMinutes)), longest run \(Fmt.duration(day.longestBackToBackMinutes))")
            if let stress = metrics.stressAverage { out.append("- Average stress: \(stress)") }
            if let battery = metrics.bodyBatteryEnd { out.append("- Body Battery at end: \(battery)") }
            out.append("")
        }

        if !checkIns.isEmpty {
            out.append("## Check-ins")
            for c in checkIns {
                out.append("- **\(Fmt.time.string(from: c.at)) · \(c.word)** (energy \(c.energy)/4, mood \(c.mood)/4, \(c.quadrant.name))\(c.note.isEmpty ? "" : " — \(c.note)")")
            }
            out.append("")
        }

        if !breaks.isEmpty {
            out.append("## Breaks")
            for b in breaks {
                let when = b.startedAt.map { Fmt.time.string(from: $0) } ?? Fmt.time.string(from: b.plannedAt)
                switch b.outcome {
                case .done:
                    out.append("- \(when) · \(b.kind.title) · \(b.minutes) min\(b.verifiedBy.map { " · verified by \($0.rawValue)" } ?? "")")
                case .skipped:
                    out.append("- \(when) · \(b.kind.title) · skipped\(b.skipReason.map { " (\($0.rawValue))" } ?? "")")
                default:
                    break
                }
            }
            out.append("")
        }

        for entry in entries {
            let title = entry.kind == .reflection ? "Reflection" : "Note"
            out.append("## \(title) · \(Fmt.time.string(from: entry.at))")
            if !entry.text.isEmpty {
                out.append(entry.text)
                out.append("")
            }
            for answer in entry.promptAnswers where !answer.answer.isEmpty {
                out.append("**\(answer.prompt)**")
                out.append(answer.answer)
                out.append("")
            }
            var context: [String] = []
            if let stress = entry.context.stress { context.append("Stress \(stress)") }
            if let battery = entry.context.bodyBattery { context.append("Body Battery \(battery)") }
            if entry.context.breaksToday > 0 { context.append("\(entry.context.breaksToday) breaks") }
            if let title = entry.context.lastMeetingTitle, let minutes = entry.context.lastMeetingMinutes {
                context.append("After \(title) (\(minutes) min)")
            }
            if let title = entry.context.nextMeetingTitle, let minutes = entry.context.nextMeetingMinutes {
                context.append("Before \(title) (\(minutes) min))")
            }
            if !context.isEmpty {
                out.append("_Context: \(context.joined(separator: " · "))_")
                out.append("")
            }
        }

        out.append("---")
        out.append("Exported from Dayline on \(Fmt.dayMonthYear.string(from: Date())).")
        return out.joined(separator: "\n")
    }
}
