import Foundation
import os

// MARK: - Logging

/// One subsystem with a small set of categories. Logs never include journal
/// text, calendar titles or tokens.
enum DaylineLog {
    private static let subsystem = "com.dayline.app"
    static let app = Logger(subsystem: subsystem, category: "app")
    static let session = Logger(subsystem: subsystem, category: "session")
    static let calendar = Logger(subsystem: subsystem, category: "calendar")
    static let garmin = Logger(subsystem: subsystem, category: "garmin")
    static let store = Logger(subsystem: subsystem, category: "store")
    static let ai = Logger(subsystem: subsystem, category: "ai")
}

// MARK: - Single instance

/// Prevents two copies from writing state.json at the same time. An advisory
/// lock is released automatically when the process exits.
enum SingleInstance {
    /// Only touched from the main thread during launch and quit.
    nonisolated(unsafe) private static var fd: Int32 = -1

    static func acquire(directory: URL) -> Bool {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent("dayline.lock").path
        let handle = open(path, O_CREAT | O_RDWR, 0o644)
        // Failing open here would allow two writers to the same state file.
        guard handle >= 0 else { return false }
        if flock(handle, LOCK_EX | LOCK_NB) != 0 {
            close(handle)
            return false
        }
        fd = handle
        return true
    }

    static func release() {
        guard fd >= 0 else { return }
        flock(fd, LOCK_UN)
        close(fd)
        fd = -1
    }
}
