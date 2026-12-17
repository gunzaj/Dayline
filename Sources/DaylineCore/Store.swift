import Foundation

/// Reads happen on the main thread; writes and the save-error flag are guarded
/// by the serial queue and `lock`, so the store may cross isolation.
public final class Store: @unchecked Sendable {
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
        // Every failed load parks a copy of the damaged file. Keep them for a
        // while, then stop collecting them forever.
        let cutoff = Date().addingTimeInterval(-30 * 24 * 3600)
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: self.directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for url in entries where url.lastPathComponent.hasPrefix("state.corrupt-") {
            let changed = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate
            if let changed, changed < cutoff {
                try? FileManager.default.removeItem(at: url)
            }
        }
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

    /// One encoder per write. Encoding a year of health samples takes long
    /// enough to notice on the main thread, and a shared JSONEncoder may not be
    /// used from two queues at once.
    private static func compactData(_ state: AppState) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(state)
    }

    /// A quiet save for the periodic tick and user actions. Encoding and the
    /// write both happen on the serial write queue, so neither the menu bar nor
    /// a typing journal waits for the disk.
    public func saveSoon(_ state: AppState, onFailure: (@MainActor @Sendable () -> Void)? = nil) {
        let url = stateURL
        writeQueue.async { [weak self] in
            do {
                let data = try Store.compactData(state)
                try data.write(to: url, options: .atomic)
                self?.setSaveError(nil)
            } catch {
                self?.setSaveError("Could not save: \(error.localizedDescription)")
                if let onFailure {
                    Task { @MainActor in onFailure() }
                }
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
            // A missing main file is not proof that there is nothing to load.
            // Without this the next save would also overwrite the only backup
            // with an empty state.
            if let recovered = loadBackup() {
                lastLoadNote = "state.json was missing. Restored the last backup (\(recovered.days.count) days)."
                _ = save(recovered)
                return recovered
            }
            return AppState()
        }
        do {
            let data = try Data(contentsOf: stateURL)
            let decoded = try decoder.decode(AppState.self, from: data)
            if decoded.loadDropCount > 0 {
                let stamp = ISO8601DateFormatter().string(from: Date())
                    .replacingOccurrences(of: ":", with: "-")
                let parked = directory.appendingPathComponent("state.skipped-\(stamp).json")
                try? FileManager.default.copyItem(at: stateURL, to: parked)
                lastLoadNote = "Some records in state.json could not be read (\(decoded.loadDropCount)). "
                    + "They were kept in \(parked.lastPathComponent) before the next save."
            }
            return decoded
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
            // One format for every write. Periodic saves already used compact
            // JSON; alternating styles made diffs and backups twice the size.
            data = try Self.compactData(state)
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
        let modified: Date?
        if let attrs = try? fm.attributesOfItem(atPath: backupURL.path) {
            modified = attrs[.modificationDate] as? Date
        } else {
            modified = nil
        }
        // A copied or restored directory has no trustworthy mtime for us; the
        // date recorded inside the state is the fallback.
        if let last = modified ?? state.lastBackupAt,
           now.timeIntervalSince(last) < minimumInterval {
            return false
        }
        backupSoon(state)
        return true
    }

    /// Encode and write the daily backup on the same queue as saves, so a
    /// large state never stalls the main thread. `flush()` waits for it.
    public func backupSoon(_ state: AppState) {
        let url = backupURL
        writeQueue.async { [weak self] in
            _ = self?.writeBackup(state, to: url)
        }
    }

    /// Synchronous backup for the manual action and the checks. The encode
    /// and the write still run on `writeQueue`, not on the caller.
    @discardableResult
    public func backupNow(_ state: AppState) -> Bool {
        var ok = false
        writeQueue.sync {
            ok = writeBackup(state, to: backupURL)
        }
        return ok
    }

    private func writeBackup(_ state: AppState, to url: URL) -> Bool {
        do {
            let data = try Self.compactData(state)
            try data.write(to: url, options: .atomic)
            setSaveError(nil)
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
        // A restore is destructive too: keep the file it replaces, the same
        // way `load()` keeps an unreadable one.
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let parked = directory.appendingPathComponent("state.pre-restore-\(stamp).json")
        let hadCurrent = FileManager.default.fileExists(atPath: stateURL.path)
        if hadCurrent {
            do {
                try FileManager.default.moveItem(at: stateURL, to: parked)
            } catch {
                // Without the parked copy the restore would destroy the only
                // copy that is not a day old.
                setSaveError("Could not keep the current file before restoring: \(error.localizedDescription)")
                return nil
            }
        }
        guard save(restored) else {
            if hadCurrent, !FileManager.default.fileExists(atPath: stateURL.path) {
                try? FileManager.default.moveItem(at: parked, to: stateURL)
            }
            return nil
        }
        lastLoadNote = hadCurrent
            ? "Restored from the last backup. The previous file was kept as \(parked.lastPathComponent)."
            : "Restored from the last backup."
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
        - breaks: \(Fmt.count(breaks, "break"))
        - check-ins: \(checkIns)
        - journal entries: \(journal)
        - calendar snapshot days: \(snapshots)
        - health samples: \(samples)
        - state.json bytes: \(stateBytes)
        - backup exists: \(backupExists)
        - last save error: \(lastSaveError ?? "none")

        - Calendar access requested: \(state.settings.calendarAccessRequested)
        Garmin connected: \(state.settings.garmin.connected)
        Garmin last error: \(state.settings.garmin.lastError ?? "none")
        AI provider: \(state.settings.ai.provider.rawValue)
        """
        let url = folder.appendingPathComponent("dayline-diagnostics.txt")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            setSaveError("Could not write diagnostics: \(error.localizedDescription)")
            return nil
        }
    }

    /// Writes one Markdown file per day plus a full JSON dump into `folder`.
    /// Returns nil when any artifact failed, so the caller does not report a
    /// successful export with a missing JSON file.
    @discardableResult
    public func exportJournal(_ state: AppState, to folder: URL) -> Int? {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            setSaveError("Could not create the export folder: \(error.localizedDescription)")
            return nil
        }
        var written = 0
        let days = Set(state.journal.map(\.dayKey))
            .union(state.checkIns.map(\.dayKey))
            .sorted()
        for dayKey in days {
            let text = JournalExport.markdown(dayKey: dayKey, state: state)
            let url = folder.appendingPathComponent("\(dayKey).md")
            if (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil {
                written += 1
            } else {
                setSaveError("Could not write \(dayKey).md.")
                return nil
            }
        }
        do {
            // The export folder is meant for journal/health data, not a copy of
            // every setting and calendar snapshot. Project only the records.
            let bundle = JournalExportBundle(
                exportedAt: Date(), days: state.days, breaks: state.breaks,
                checkIns: state.checkIns, journal: state.journal, insights: state.insights,
                healthDaily: state.healthDaily, healthSamples: state.healthSamples)
            let dump = try encoder.encode(bundle)
            try dump.write(to: folder.appendingPathComponent("dayline-journal.json"), options: .atomic)
        } catch {
            setSaveError("Could not write the JSON export: \(error.localizedDescription)")
            return nil
        }
        return written
    }
}

/// The JSON side of a journal export. Deliberately excludes settings, API
/// preferences, Garmin account details and calendar snapshots.
private struct JournalExportBundle: Codable {
    var exportedAt: Date
    var days: [WorkDay]
    var breaks: [BreakEvent]
    var checkIns: [CheckIn]
    var journal: [JournalEntry]
    var insights: [Insight]
    var healthDaily: [DailyHealth]
    var healthSamples: [HealthSample]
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
                let drivers = c.drivers.isEmpty ? "" : ", driven by \(c.drivers.map(\.label).joined(separator: ", "))"
                out.append("- **\(Fmt.time.string(from: c.at)) · \(c.label)** (energy \(c.energy)/4, mood \(c.mood)/4, \(c.quadrant.name)\(drivers))\(c.note.isEmpty ? "" : " — \(c.note)")")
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
                    out.append("- \(when) · \(b.displayTitle) · skipped\(b.skipReason.map { " (\($0.label))" } ?? "")")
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
            if let paragraph = entry.aiParagraph, !paragraph.isEmpty {
                // Marked, so the model's words are never mistaken for yours.
                out.append("> AI reflection: \(paragraph)")
                out.append("")
            }
            var context: [String] = []
            if let stress = entry.context.stress { context.append("Stress \(stress)") }
            if let battery = entry.context.bodyBattery { context.append("Body Battery \(battery)") }
            if entry.context.breaksToday > 0 { context.append(Fmt.count(entry.context.breaksToday, "break")) }
            if let title = entry.context.lastMeetingTitle, let minutes = entry.context.lastMeetingMinutes {
                context.append("After \(title) (\(minutes) min)")
            }
            if let title = entry.context.nextMeetingTitle, let minutes = entry.context.nextMeetingMinutes {
                context.append("Before \(title) (\(minutes) min)")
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
