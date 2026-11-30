import Foundation

public final class Store {
    public let directory: URL
    public let stateURL: URL
    public var backupURL: URL { directory.appendingPathComponent("state.backup.json") }
    public var hasBackup: Bool { FileManager.default.fileExists(atPath: backupURL.path) }
    /// Real data is parked here while sample data is loaded, so clearing the
    /// samples restores it instead of destroying it.
    public var demoBackupURL: URL { directory.appendingPathComponent("state.pre-demo.json") }
    private let lock = NSLock()
    private var storedSaveError: String?
    public var lastSaveError: String? {
        lock.lock(); defer { lock.unlock() }
        return storedSaveError
    }
    /// Set when the most recent load had to recover: corrupt file, missing
    /// backup, or restored backup. The app surfaces this once.
    public private(set) var lastLoadNote: String?

    /// Writes run one at a time, in order, off the main thread.
    private let writeQueue = DispatchQueue(label: "com.dayline.store.write", qos: .utility)

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private let compactEncoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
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

    private func setSaveError(_ message: String?) {
        lock.lock(); storedSaveError = message; lock.unlock()
    }

    /// A quiet save for the periodic tick. The state is encoded on the caller
    /// and written off the main thread so a large journal never stalls the UI.
    public func saveSoon(_ state: AppState, onFailure: (@Sendable () -> Void)? = nil) {
        guard let data = try? compactEncoder.encode(state) else {
            setSaveError("Could not encode the save file.")
            onFailure?()
            return
        }
        let url = stateURL
        writeQueue.async { [weak self] in
            do {
                try data.write(to: url, options: .atomic)
                self?.setSaveError(nil)
            } catch {
                self?.setSaveError("Could not save: \(error.localizedDescription)")
                onFailure?()
            }
        }
    }

    /// Block until every background write has landed. Used on quit and before
    /// a restore so an older write cannot overtake a newer one.
    public func flush() {
        writeQueue.sync {}
    }

    public func load() -> AppState {
        lastLoadNote = nil
        guard FileManager.default.fileExists(atPath: stateURL.path) else {
            return AppState()
        }
        do {
            let data = try Data(contentsOf: stateURL)
            return try decoder.decode(AppState.self, from: data)
        } catch {
            setSaveError("Could not read state.json: \(error.localizedDescription)")
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let corrupt = directory.appendingPathComponent("state.corrupt-\(stamp).json")
            try? FileManager.default.moveItem(at: stateURL, to: corrupt)
            if let recovered = loadBackup() {
                lastLoadNote = "state.json was unreadable. Restored the last backup (\(recovered.days.count) days). The damaged file was kept as \(corrupt.lastPathComponent)."
                _ = save(recovered)
                return recovered
            }
            lastLoadNote = "state.json was unreadable and no backup existed. Started fresh. The damaged file was kept as \(corrupt.lastPathComponent)."
            return AppState()
        }
    }

    @discardableResult
    public func save(_ state: AppState) -> Bool {
        let data: Data
        do {
            data = try encoder.encode(state)
        } catch {
            setSaveError("Could not save: \(error.localizedDescription)")
            return false
        }
        // Write through the same serial queue as `saveSoon`, so a queued
        // older snapshot can never land after this newer one.
        var written = false
        writeQueue.sync {
            do {
                try data.write(to: stateURL, options: .atomic)
                setSaveError(nil)
                written = true
            } catch {
                setSaveError("Could not save: \(error.localizedDescription)")
            }
        }
        return written
    }

    /// A daily rolling backup. The main file stays human-readable; the backup
    /// is compact so two copies fit in roughly the same space.
    @discardableResult
    public func backupIfNeeded(_ state: AppState, minimumInterval: TimeInterval = 24 * 3600,
                               now: Date = Date()) -> Bool {
        let fm = FileManager.default
        if let attrs = try? fm.attributesOfItem(atPath: backupURL.path),
           let modified = attrs[.modificationDate] as? Date,
           now.timeIntervalSince(modified) < minimumInterval {
            return false
        }
        return backupNow(state)
    }

    @discardableResult
    public func backupNow(_ state: AppState) -> Bool {
        do {
            let data = try compactEncoder.encode(state)
            try data.write(to: backupURL, options: .atomic)
            return true
        } catch {
            setSaveError("Could not write backup: \(error.localizedDescription)")
            return false
        }
    }

    public func loadBackup() -> AppState? {
        guard let data = try? Data(contentsOf: backupURL) else { return nil }
        return try? decoder.decode(AppState.self, from: data)
    }

    /// Park the real state before sample data replaces it.
    @discardableResult
    public func saveDemoBackup(_ state: AppState) -> Bool {
        do {
            let data = try compactEncoder.encode(state)
            try data.write(to: demoBackupURL, options: .atomic)
            return true
        } catch {
            setSaveError("Could not save the pre-demo backup: \(error.localizedDescription)")
            return false
        }
    }

    public func loadDemoBackup() -> AppState? {
        guard let data = try? Data(contentsOf: demoBackupURL) else { return nil }
        return try? decoder.decode(AppState.self, from: data)
    }

    public func removeDemoBackup() {
        try? FileManager.default.removeItem(at: demoBackupURL)
    }

    /// Copy the backup over state.json and return the restored state. The
    /// caller must not switch to it unless the write actually landed, so a
    /// failed write returns nil and leaves the current file alone.
    public func restoreBackup() -> AppState? {
        flush()
        guard let restored = loadBackup() else { return nil }
        guard save(restored) else { return nil }
        lastLoadNote = "Restored from the last backup."
        return restored
    }

    /// Diagnostics never include journal text, calendar titles or tokens.
    @discardableResult
    public func exportDiagnostics(_ state: AppState, to folder: URL) -> URL? {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bundle = Bundle.main
        let version = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = bundle.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        let days = state.days.count
        let breaks = state.breaks.count
        let checkIns = state.checkIns.count
        let journal = state.journal.count
        let snapshots = state.calendarSnapshots.count
        let samples = state.healthSamples.count
        let stateBytes = (try? Data(contentsOf: stateURL).count) ?? 0
        let backupExists = FileManager.default.fileExists(atPath: backupURL.path)
        let text = """
        Dayline diagnostics
        Generated: \(Fmt.dayMonthYear.string(from: Date())) \(Fmt.time.string(from: Date()))
        Version: \(version) (\(build))
        macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)

        State
        - days: \(days)
        - breaks: \(breaks)
        - check-ins: \(checkIns)
        - journal entries: \(journal)
        - calendar snapshot days: \(snapshots)
        - health samples: \(samples)
        - state.json bytes: \(stateBytes)
        - backup exists: \(backupExists)
        - last save error: \(lastSaveError ?? "none")

        Calendar authorized: \(state.settings.calendarAccessRequested)
        Garmin connected: \(state.settings.garmin.connected)
        Garmin last error: \(state.settings.garmin.lastError ?? "none")
        AI provider: \(state.settings.ai.provider.rawValue)
        """
        let url = folder.appendingPathComponent("dayline-diagnostics.txt")
        try? text.write(to: url, atomically: true, encoding: .utf8)
        return url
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
            out.append("- Moved (standing and walking): \(day.standingMinutes) min (target \(day.targets.standingMinutes))")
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
                    out.append("- \(when) · \(b.displayTitle) · \(b.minutes) min\(b.verifiedBy.map { " · verified by \($0.rawValue)" } ?? "")")
                case .skipped:
                    out.append("- \(when) · \(b.displayTitle) · skipped\(b.skipReason.map { " (\($0.rawValue))" } ?? "")")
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
