import AppKit
import AVFoundation
import Carbon.HIToolbox
import CoreAudio
import CoreMediaIO
@preconcurrency import ObjectiveC
@preconcurrency import EventKit
import DaylineCore
import IOKit
import ServiceManagement
import SwiftUI
@preconcurrency import UserNotifications

// MARK: - Idle time

/// Created and read on the main actor. Notification callbacks are delivered on
/// `queue: .main`, so the unchecked conformance is limited to that queue.
final class IdleMonitor: @unchecked Sendable {
    private var lastActivityAt: Date?
    private var locked = false
    private var asleep = false

    init() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.locked = true
        }
        center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            // The display waking does not mean the session is unlocked: the
            // lock screen can stay up for a while. Ask the session dictionary
            // rather than clearing the lock flag and crediting seated time.
            guard let self else { return }
            if !Self.sessionScreenIsLocked {
                self.locked = false
            }
            self.lastActivityAt = Date()
        }
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.asleep = true
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.asleep = false
            self?.lastActivityAt = Date()
        }
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in self?.locked = true }
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { [weak self] _ in
            self?.locked = false
            self?.lastActivityAt = Date()
        }
    }

    var isLockedOrAsleep: Bool { locked || asleep }

    /// Whether the login session itself is still locked. The public
    /// `screensDidWake` notification fires while the lock screen is up.
    private static var sessionScreenIsLocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (session["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }

    /// Seconds since the last HID input (keyboard, mouse, trackpad).
    func idleSeconds() -> TimeInterval {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"), &iterator) == KERN_SUCCESS else {
            return 0
        }
        defer { IOObjectRelease(iterator) }
        let service = IOIteratorNext(iterator)
        guard service != 0 else { return 0 }
        defer { IOObjectRelease(service) }

        guard let property = IORegistryEntryCreateCFProperty(service, "HIDIdleTime" as CFString,
                                                             kCFAllocatorDefault, 0)?.takeRetainedValue(),
              let number = property as? NSNumber else { return 0 }
        return number.doubleValue / 1_000_000_000
    }
}

// MARK: - Media activity (camera, microphone, screen sharing)

/// Workspace facts are captured on the main actor. CoreAudio and camera
/// queries run on `queue`, one sample at a time.
final class MediaMonitor: @unchecked Sendable {
    private var micStartedAt: Date?
    /// CoreAudio and camera queries. One at a time, off the main thread.
    private let queue = DispatchQueue(label: "com.dayline.media", qos: .utility)

    /// Captured workspace facts come from the main thread. The HAL queries run
    /// on `queue`.
    func sampleOffMain(now: Date, hasCalendarEvent: Bool, frontmost: String?,
                       runningBundleIDs: Set<String>) async -> MediaState {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                let state = sample(now: now, hasCalendarEvent: hasCalendarEvent,
                                   frontmost: frontmost, runningBundleIDs: runningBundleIDs)
                continuation.resume(returning: state)
            }
        }
    }

    func sample(now: Date, hasCalendarEvent: Bool, frontmost: String?,
                runningBundleIDs: Set<String>) -> MediaState {
        let mic = microphoneInUse()
        let ignored = mic.ignoredOnly
        let camera = cameraInUse()
        let sharing = screenSharingLikely(runningBundleIDs: runningBundleIDs)

        if mic.running && !ignored {
            if micStartedAt == nil { micStartedAt = now }
        } else {
            micStartedAt = nil
        }
        let openMinutes = micStartedAt.map { Int(now.timeIntervalSince($0) / 60) } ?? 0

        let microphoneApps = mic.users.compactMap { $0 }
        let candidates = microphoneApps + (frontmost.map { [$0] } ?? [])
        let callBundleID = candidates.first { MeetingDetection.isCallApp($0) }
        let callDetected = MeetingDetection.shouldCount(
            camera: camera,
            microphone: mic.running,
            microphoneIgnored: ignored,
            bundleID: callBundleID,
            appIsFrontmost: callBundleID != nil && callBundleID == frontmost
        )

        // Named only when exactly one app is behind the pause; with several,
        // ignoring one would not lift it.
        let holders = ignored ? [] : microphoneApps.filter {
            !MeetingDetection.isIgnoredMicrophoneUser($0, userList: SettingsRef.ignoreBundleIDs)
        }
        let holder = holders.count == 1 && mic.users.count == microphoneApps.count
            ? holders.first : nil

        return MediaState(cameraInUse: camera,
                          microphoneInUse: mic.running,
                          screenSharing: sharing,
                          openMicrophoneMinutes: hasCalendarEvent ? max(0, openMinutes) : openMinutes,
                          microphoneIgnored: ignored,
                          callDetected: callDetected,
                          callAppName: callDetected ? MeetingDetection.appName(for: callBundleID) : nil,
                          callBundleID: callDetected ? callBundleID : nil,
                          microphoneBundleID: holder,
                          microphoneAppName: holder.flatMap { id in
                              MeetingDetection.names[id]
                                  ?? NSRunningApplication.runningApplications(withBundleIdentifier: id)
                                      .first?.localizedName
                          })
    }

    // MARK: Microphone

    private func microphoneInUse() -> (running: Bool, ignoredOnly: Bool, users: [String?]) {
        // Any input device, not only the default one. A USB headset or an
        // aggregate device can take the microphone while the built-in default
        // stays idle, and calls on the non-default microphone went undetected.
        let devices = inputDevices()
        let activeDevices = devices.filter { deviceIsRunning($0) }
        guard !activeDevices.isEmpty else { return (false, false, []) }

        let ignoreList = SettingsRef.ignoreBundleIDs
        let users = audioInputUsers()
        if users.isEmpty {
            // Without per-process detail, a running input device is a real signal.
            return (true, false, [])
        }
        let ignoredUsers = users.filter {
            MeetingDetection.isIgnoredMicrophoneUser($0, userList: ignoreList)
        }
        let realUsers = users.filter {
            !MeetingDetection.isIgnoredMicrophoneUser($0, userList: ignoreList)
        }
        if realUsers.isEmpty && !ignoredUsers.isEmpty { return (true, true, users) }
        return (true, false, users)
    }

    /// Every audio device that has at least one input stream.
    private func inputDevices() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address,
                                             0, nil, &size) == noErr, size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var devices = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                         0, nil, &size, &devices) == noErr else { return [] }

        return devices.filter { device in
            var streamsAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioObjectPropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain)
            var streamsSize: UInt32 = 0
            let status = AudioObjectGetPropertyDataSize(device, &streamsAddress, 0, nil, &streamsSize)
            return status == noErr && streamsSize > 0
        }
    }

    private func deviceIsRunning(_ device: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &running)
        return status == noErr && running != 0
    }

    /// Bundle identifiers of processes currently capturing input.
    private func audioInputUsers() -> [String?] {
        if #available(macOS 14.4, *) {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyProcessObjectList,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            var size: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address,
                                                 0, nil, &size) == noErr, size > 0 else { return [] }
            let count = Int(size) / MemoryLayout<AudioObjectID>.size
            var objects = [AudioObjectID](repeating: 0, count: count)
            guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                             0, nil, &size, &objects) == noErr else { return [] }

            var result: [String?] = []
            for object in objects {
                var runningAddress = AudioObjectPropertyAddress(
                    mSelector: kAudioProcessPropertyIsRunningInput,
                    mScope: kAudioObjectPropertyScopeGlobal,
                    mElement: kAudioObjectPropertyElementMain)
                var running: UInt32 = 0
                var runningSize = UInt32(MemoryLayout<UInt32>.size)
                guard AudioObjectGetPropertyData(object, &runningAddress, 0, nil,
                                                 &runningSize, &running) == noErr, running != 0 else { continue }

                var pidAddress = AudioObjectPropertyAddress(
                    mSelector: kAudioProcessPropertyPID,
                    mScope: kAudioObjectPropertyScopeGlobal,
                    mElement: kAudioObjectPropertyElementMain)
                var pid: pid_t = 0
                var pidSize = UInt32(MemoryLayout<pid_t>.size)
                guard AudioObjectGetPropertyData(object, &pidAddress, 0, nil, &pidSize, &pid) == noErr else { continue }

                var bundleID: String?
                if let app = NSRunningApplication(processIdentifier: pid) {
                    bundleID = app.bundleIdentifier
                }
                result.append(bundleID)
            }
            return result
        }
        return []
    }

    // MARK: Camera

    private func cameraInUse() -> Bool {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &address,
                                            UInt32(MemoryLayout<CMIOObjectPropertyAddress>.size),
                                            nil, &size) == noErr, size > 0 else { return false }
        let count = Int(size) / MemoryLayout<CMIOObjectID>.size
        var devices = [CMIOObjectID](repeating: 0, count: count)
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &address,
                                        UInt32(MemoryLayout<CMIOObjectPropertyAddress>.size),
                                        nil, size, &size, &devices) == noErr else { return false }

        for device in devices {
            var runningAddress = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
            var running: UInt32 = 0
            var runningSize = UInt32(MemoryLayout<UInt32>.size)
            if CMIOObjectGetPropertyData(device, &runningAddress,
                                         UInt32(MemoryLayout<CMIOObjectPropertyAddress>.size),
                                         nil, runningSize, &runningSize, &running) == noErr, running != 0 {
                return true
            }
        }
        return false
    }

    // MARK: Screen sharing

    /// Screen sharing without the Screen Recording permission can only be
    /// inferred. Remote-control and dedicated sharing apps are reliable; browser
    /// tab sharing is covered by the microphone/camera checks while unmuted.
    private func screenSharingLikely(runningBundleIDs: Set<String>) -> Bool {
        // Zoom's main app is a call app, not a sharing signal: listing it here
        // would make every active Zoom meeting look like a screen share and
        // suppress breaks for its whole length. The separate sharing helper is
        // the only reliable signal.
        let sharingBundleIDs: Set<String> = [
            "com.apple.ScreenSharing", "com.apple.RemoteDesktop",
            "com.teamviewer.TeamViewer", "com.anydesk.AnyDesk",
            "com.parsecgaming.parsec", "com.realvnc.vncviewer",
            "com.jumpdesktop.JumpDesktop", "com.microsoft.rdc.macos",
            "com.zoom.xos.share",
        ]
        // A sharing helper can be running in the background with the
        // shared window in front. Requiring it to be frontmost missed the
        // share the moment the user clicked into another app.
        return !sharingBundleIDs.isDisjoint(with: runningBundleIDs)
    }
}

/// The media monitor reads the ignore list without reaching back into the model.
enum SettingsRef {
    private static let lock = NSLock()
    /// Guarded by `lock`; every read and write goes through the computed
    /// property below.
    nonisolated(unsafe) private static var stored: [String] = []

    /// Read from the media monitor's background queue while Settings writes it
    /// on the main thread, so the array is copied behind a lock.
    static var ignoreBundleIDs: [String] {
        get {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }
        set {
            lock.lock()
            stored = newValue
            lock.unlock()
        }
    }
}

// MARK: - Calendar

struct CalendarInfo: Identifiable, Hashable {
    var id: String
    var title: String
    var source: String
    var color: NSColor
    /// False for subscribed and birthday calendars, which cannot hold a lunch.
    var writable = true
}

@MainActor
final class CalendarService: ObservableObject {
    @Published private(set) var authorized = false
    @Published private(set) var calendars: [CalendarInfo] = []
    @Published private(set) var lastError: String?
    @Published private(set) var accessDenied = false

    private let store = EKEventStore()
    /// Removed in `deinit`, which is nonisolated, so the token is kept
    /// separately from the main-actor state it guards.
    nonisolated(unsafe) private var observer: NSObjectProtocol?
    private var lastCalendarLoad: Date?
    var onChange: (() -> Void)?

    init() {
        refreshStatus()
        observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                // A calendar was added, renamed or removed. This is the one
                // signal that the cached list is stale.
                self?.loadCalendars()
                self?.onChange?()
            }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func refreshStatus() {
        let status = EKEventStore.authorizationStatus(for: .event)
        authorized = status == .fullAccess
        accessDenied = status == .denied || status == .restricted
        guard authorized else { return }
        // The refresh timer calls this every few minutes. Enumerating every
        // calendar each time is wasted work; the store-change observer and the
        // permission grant reload it, and this fallback covers a missed signal.
        if lastCalendarLoad.map({ Date().timeIntervalSince($0) < 600 }) != true {
            loadCalendars()
        }
    }

    func requestAccess() async {
        do {
            let granted = try await store.requestFullAccessToEvents()
            // Read the status back instead of trusting the boolean alone. A
            // suppressed prompt returns false without changing the status,
            // and saying "not requested" forever is how a broken prompt looks
            // like a broken button.
            let status = EKEventStore.authorizationStatus(for: .event)
            await MainActor.run {
                self.authorized = status == .fullAccess
                self.accessDenied = status == .denied || status == .restricted
                self.lastError = (granted || status != .notDetermined)
                    ? nil
                    : "macOS did not show the calendar prompt. Allow Dayline under System Settings → Privacy & Security → Calendars."
                if self.authorized { self.loadCalendars() }
            }
        } catch {
            await MainActor.run {
                self.lastError = error.localizedDescription
                self.accessDenied = true
            }
        }
    }

    private func loadCalendars() {
        calendars = store.calendars(for: .event).map { cal in
            CalendarInfo(id: cal.calendarIdentifier, title: cal.title,
                         source: cal.source.title, color: cal.color,
                         writable: cal.allowsContentModifications)
        }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        lastCalendarLoad = Date()
    }

    // MARK: Lunch holds

    /// The one place Dayline writes to a calendar. Every event touched here
    /// carries the hold marker; anything else is never modified or deleted.
    private func holdEvents(from start: Date, to end: Date) -> [EKEvent] {
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate).filter {
            LunchHold.isHold(url: $0.url?.absoluteString, notes: $0.notes)
        }
    }

    func lunchHolds(from start: Date, to end: Date) -> [LunchHold.Existing] {
        guard authorized else { return [] }
        return holdEvents(from: start, to: end).compactMap { event in
            guard let id = event.eventIdentifier, let from = event.startDate, let to = event.endDate else {
                return nil
            }
            return LunchHold.Existing(id: id, range: TimeRange(start: from, end: to))
        }
    }

    /// Returns a message when something could not be written.
    func apply(_ changes: [LunchHold.Change], calendarID: String) -> String? {
        guard authorized, !changes.isEmpty else { return nil }
        var failure: String?
        for change in changes {
            do {
                switch change {
                case .create(let range):
                    guard let calendar = store.calendar(withIdentifier: calendarID),
                          calendar.allowsContentModifications else {
                        failure = "The calendar chosen for lunch holds is gone or read-only."
                        continue
                    }
                    let event = EKEvent(eventStore: store)
                    event.calendar = calendar
                    event.title = LunchHold.title
                    event.startDate = range.start
                    event.endDate = range.end
                    event.availability = .busy
                    event.url = URL(string: LunchHold.marker)
                    event.notes = LunchHold.note
                    try store.save(event, span: .thisEvent, commit: false)
                case .move(let id, let range):
                    guard let event = store.event(withIdentifier: id),
                          LunchHold.isHold(url: event.url?.absoluteString, notes: event.notes) else { continue }
                    event.startDate = range.start
                    event.endDate = range.end
                    try store.save(event, span: .thisEvent, commit: false)
                case .remove(let id):
                    guard let event = store.event(withIdentifier: id),
                          LunchHold.isHold(url: event.url?.absoluteString, notes: event.notes) else { continue }
                    try store.remove(event, span: .thisEvent, commit: false)
                }
            } catch {
                failure = error.localizedDescription
            }
        }
        do {
            try store.commit()
        } catch {
            store.reset()
            failure = error.localizedDescription
        }
        return failure
    }

    /// One store for every background fetch. Building a new `EKEventStore`
    /// each time re-opened the calendar database, and the first fetch after
    /// launch could take a second. Access is serialised because the store is
    /// not safe for two concurrent readers.
    nonisolated(unsafe) private static let fetchStore = EKEventStore()
    nonisolated private static let fetchLock = NSLock()

    /// EventKit's synchronous fetch on the shared store, away from the main
    /// thread. A year of history and a fortnight of events can take long enough
    /// to drop frames if it runs on the tick.
    ///
    /// Returns `nil` when the read itself failed (access revoked, store not
    /// ready, no calendars). An empty array is a real answer: the user may have
    /// deselected every calendar, and only then is it safe to clear snapshots.
    nonisolated static func fetchOffMain(from start: Date, to end: Date,
                                         selectedIDs: [String]) async -> [CalendarEvent]? {
        await Task.detached(priority: .utility) {
            guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return nil }
            return fetchLock.withLock {
                guard !fetchStore.calendars(for: .event).isEmpty else { return nil }
                return collect(from: start, to: end, selectedIDs: selectedIDs, store: fetchStore)
            }
        }.value
    }

    nonisolated private static func collect(from start: Date, to end: Date,
                                            selectedIDs: [String],
                                            store: EKEventStore) -> [CalendarEvent] {
        let all = store.calendars(for: .event)
        let chosen = selectedIDs.isEmpty ? all : all.filter { selectedIDs.contains($0.calendarIdentifier) }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: chosen)
        let events = store.events(matching: predicate)
        return events.compactMap { event -> CalendarEvent? in
            guard let startDate = event.startDate, let endDate = event.endDate else { return nil }
            // Dayline's own lunch hold is not a meeting. Read back as one, it
            // would fill the very gap it was created to protect.
            if LunchHold.isHold(url: event.url?.absoluteString, notes: event.notes) { return nil }
            let myAttendee = event.attendees?.first { $0.isCurrentUser }
            let declined = myAttendee?.participantStatus == .declined
            let otherAttendees = event.attendees?.filter { !$0.isCurrentUser }.count
            let response: MeetingResponse?
            switch myAttendee?.participantStatus {
            case .accepted: response = .accepted
            case .tentative: response = .tentative
            case .declined: response = .declined
            case .pending: response = .needsAction
            case .unknown, .delegated, .completed, .inProcess, .none: response = .unknown
            @unknown default: response = .unknown
            }
            let busy = event.availability != .free
            // Recurring events share an identifier. The occurrence start keeps
            // each instance distinct, so dismissing one does not hide the series.
            let baseID = event.eventIdentifier ?? UUID().uuidString
            let occurrence = Int(startDate.timeIntervalSince1970)
            return CalendarEvent(
                id: "\(baseID)#\(occurrence)",
                title: event.title ?? "Untitled",
                start: startDate,
                end: endDate,
                isAllDay: event.isAllDay
                    || CalendarEvent.coversWholeDays(start: startDate, end: endDate),
                isBusy: busy,
                isDeclined: declined,
                attendeeCount: event.attendees?.count,
                otherAttendeeCount: otherAttendees,
                myResponse: response,
                isCancelled: event.status == .canceled,
                isRecurring: (event.recurrenceRules?.count ?? 0) > 0,
                calendarID: event.calendar.calendarIdentifier,
                calendarTitle: event.calendar.title
            )
        }
    }
}

// MARK: - Notifications

@MainActor
final class NotificationService: NSObject, UNUserNotificationCenterDelegate, ObservableObject {
    static let breakCategory = "DAYLINE_BREAK"
    static let lunchCategory = "DAYLINE_LUNCH"
    static let windDownCategory = "DAYLINE_WINDDOWN"
    static let standingCategory = "DAYLINE_STANDING"
    static let sessionCategory = "DAYLINE_SESSION_END"
    static let countedCategory = "DAYLINE_SESSION_COUNTED"

    /// Break actions carry the due time they were posted for, so a banner
    /// from an earlier break cannot start, snooze or skip the current one.
    var onStartBreak: ((Date?) -> Void)?
    var onSnooze: ((Date?) -> Void)?
    var onSkip: ((Date?) -> Void)?
    var onOpenReflection: (() -> Void)?
    var onTakeStandingCall: ((String?) -> Void)?
    var onConfirmSession: ((String?) -> Void)?
    var onDiscardSession: ((String?) -> Void)?
    var onUndoSession: ((String) -> Void)?
    var onDismissStanding: ((String?) -> Void)?
    var onWindDownEndDay: (() -> Void)?
    var onWindDownLater: (() -> Void)?
    @Published private(set) var authorized = false
    /// True when macOS remembers a "Don't Allow" for this build. Asking again
    /// cannot show a prompt, so the UI points at System Settings instead.
    @Published private(set) var denied = false
    /// The last thing that went wrong, shown next to the button.
    @Published private(set) var lastError: String?
    private var didRequestAuthorization = false
    private var snoozeMinutes = 10
    private var sessionIdentifiers: Set<String> = []

    /// UserNotifications throws when the process has no app bundle. Running
    /// the bare SwiftPM binary is a developer path, never the shipped app.
    private var canNotify: Bool { Bundle.main.bundleIdentifier != nil }

    func configure(snoozeMinutes: Int = 10) {
        guard canNotify else { return }
        self.snoozeMinutes = max(1, snoozeMinutes)
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let start = UNNotificationAction(identifier: "START", title: "Start Break", options: [.foreground])
        let snooze = UNNotificationAction(identifier: "SNOOZE",
                                          title: "Later, in \(self.snoozeMinutes) Min", options: [])
        let skip = UNNotificationAction(identifier: "SKIP", title: "Skip This Break", options: [])
        let breakCategory = UNNotificationCategory(identifier: Self.breakCategory,
                                                   actions: [start, snooze, skip],
                                                   intentIdentifiers: [], options: [])
        let reflect = UNNotificationAction(identifier: "REFLECT", title: "Reflect Now", options: [.foreground])
        let endDay = UNNotificationAction(identifier: "ENDDAY", title: "End Day", options: [.foreground])
        let keepWorking = UNNotificationAction(identifier: "KEEPWORKING",
                                               title: "Keep Working", options: [])
        let windDown = UNNotificationCategory(identifier: Self.windDownCategory,
                                              actions: [endDay, keepWorking, reflect],
                                              intentIdentifiers: [], options: [])
        // Standing calls stay in the menu bar. Taking one must not steal focus
        // from the call that is still running.
        let stand = UNNotificationAction(identifier: "STAND", title: "Take It Standing", options: [])
        let dismiss = UNNotificationAction(identifier: "DISMISS", title: "Not This Time", options: [])
        let standing = UNNotificationCategory(identifier: Self.standingCategory,
                                              actions: [stand, dismiss], intentIdentifiers: [], options: [])
        let count = UNNotificationAction(identifier: "COUNT", title: "Count It", options: [.foreground])
        let discard = UNNotificationAction(identifier: "DISCARD", title: "Don't Count", options: [])
        let session = UNNotificationCategory(identifier: Self.sessionCategory,
                                             actions: [count, discard], intentIdentifiers: [], options: [])
        let undo = UNNotificationAction(identifier: "UNCOUNT", title: "Don't Count", options: [])
        let counted = UNNotificationCategory(identifier: Self.countedCategory,
                                             actions: [undo], intentIdentifiers: [], options: [])
        // A lunch reminder is not a due break; its actions must not start or
        // snooze whichever break happens to be next.
        let lunch = UNNotificationCategory(identifier: Self.lunchCategory,
                                           actions: [], intentIdentifiers: [], options: [])
        center.setNotificationCategories([breakCategory, lunch, windDown, standing, session, counted])
        refreshStatus()
    }

    /// Read the current permission without asking. Called at launch and when
    /// the app becomes active again after a trip to System Settings.
    func refreshStatus() {
        guard canNotify else { return }
        Task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            await MainActor.run { self.apply(settings.authorizationStatus) }
        }
    }

    private func apply(_ status: UNAuthorizationStatus) {
        switch status {
        case .authorized, .provisional:
            authorized = true
            denied = false
        case .denied:
            authorized = false
            denied = true
        case .notDetermined:
            authorized = false
            denied = false
        @unknown default:
            authorized = false
            denied = false
        }
    }

    /// Ask for permission explicitly from onboarding or Settings. Returns
    /// visibly: a system prompt, "Connected", or an explanation plus the
    /// Notification pane when macOS will not prompt again.
    func requestPermission() {
        guard canNotify else {
            lastError = "Notifications need the installed Dayline app, not the bare build."
            return
        }
        didRequestAuthorization = true
        Task {
            let center = UNUserNotificationCenter.current()
            let current = await center.notificationSettings()
            switch current.authorizationStatus {
            case .authorized, .provisional:
                await MainActor.run {
                    self.apply(current.authorizationStatus)
                    self.lastError = nil
                }
                return
            case .denied:
                await MainActor.run {
                    self.apply(.denied)
                    self.lastError = "Notifications are off for Dayline. Turn them on in System Settings → Notifications."
                    self.openNotificationSettings()
                }
                return
            default:
                break
            }
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
                let after = await center.notificationSettings()
                await MainActor.run {
                    self.apply(after.authorizationStatus)
                    switch after.authorizationStatus {
                    case .authorized, .provisional:
                        self.lastError = nil
                    case .denied:
                        self.lastError = "macOS did not allow notifications. Turn them on in System Settings."
                    default:
                        self.lastError = "macOS did not show the permission prompt. Open Notification Settings and allow Dayline."
                    }
                }
            } catch {
                await MainActor.run {
                    self.lastError = "macOS refused the request: \(error.localizedDescription)"
                    self.openNotificationSettings()
                }
            }
        }
    }

    private func openNotificationSettings() {
        let id = Bundle.main.bundleIdentifier ?? "com.gunther.dayline"
        let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)")
            ?? URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
        if let url { NSWorkspace.shared.open(url) }
    }

    /// Let the UI link straight to the pane when macOS will not prompt again.
    func openSettings() { openNotificationSettings() }

    /// Ask the first time a notification is actually needed, not at launch.
    private func requestAuthorizationIfNeeded() {
        guard !didRequestAuthorization else { return }
        didRequestAuthorization = true
        Task {
            let center = UNUserNotificationCenter.current()
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
                let after = await center.notificationSettings()
                await MainActor.run { self.apply(after.authorizationStatus) }
            } catch {
                await MainActor.run { self.lastError = error.localizedDescription }
            }
        }
    }

    /// One place that builds and posts a banner. The six callers differ only in
    /// copy, category and identifier; repeating the guard and content setup in
    /// each made it easy to forget one.
    @discardableResult
    private func post(identifier: String, title: String, body: String,
                      sound: UNNotificationSound? = .default,
                      category: String? = nil, thread: String? = nil,
                      userInfo: [AnyHashable: Any] = [:]) -> String? {
        guard canNotify else { return nil }
        requestAuthorizationIfNeeded()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = sound
        if let category { content.categoryIdentifier = category }
        if let thread { content.threadIdentifier = thread }
        content.userInfo = userInfo
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
        return identifier
    }

    func postBreak(title: String, body: String, dueAt: Date) {
        post(identifier: "break-\(Int(dueAt.timeIntervalSince1970))",
             title: title, body: body, category: Self.breakCategory,
             thread: "dayline-break",
             userInfo: ["dueAt": dueAt.timeIntervalSince1970])
    }

    func postWindDown(body: String) {
        post(identifier: "winddown-\(DayKey.make(Date()))",
             title: "Time to wind down", body: body,
             category: Self.windDownCategory)
    }

    func postLunchReminder(body: String) {
        post(identifier: "lunch-\(DayKey.make(Date()))",
             title: "Lunch window opens soon", body: body, sound: nil,
             category: Self.lunchCategory)
    }

    func postStandingCall(title: String, body: String, eventID: String? = nil) {
        post(identifier: "standing-\(eventID ?? title)",
             title: title, body: body, sound: nil,
             category: Self.standingCategory, thread: "dayline-standing")
    }

    func postMeetingLoadWarning(body: String) {
        post(identifier: "meeting-load-\(DayKey.make(Date()))",
             title: "Next week is meeting-heavy", body: body,
             thread: "dayline-meetings")
    }

    func postSessionConfirmation(title: String, body: String, eventID: String? = nil) {
        let identifier = "session-\(eventID ?? "\(Int(Date().timeIntervalSince1970))")"
        let posted = post(identifier: identifier, title: title, body: body, sound: nil,
                          category: Self.sessionCategory, thread: "dayline-session")
        if let posted { sessionIdentifiers.insert(posted) }
    }

    /// Already counted. The one button takes it back.
    func postSessionCounted(title: String, body: String, eventID: String) {
        post(identifier: "counted-\(eventID)", title: title, body: body, sound: nil,
             category: Self.countedCategory, thread: "dayline-session")
    }

    func clearSessionNotifications() {
        sessionIdentifiers.removeAll()
        clearNotifications(prefix: "session-")
    }

    /// Withdraw a whole notification family, including banners posted by a
    /// previous launch. Acting on the popover must not leave a stale banner
    /// whose buttons still start or skip a break later.
    func clearNotifications(prefix: String) {
        guard canNotify else { return }
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { notifications in
            let stale = notifications.map(\.request.identifier).filter { $0.hasPrefix(prefix) }
            center.removeDeliveredNotifications(withIdentifiers: stale)
        }
        center.getPendingNotificationRequests { requests in
            let stale = requests.map(\.identifier).filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: stale)
        }
    }

    /// Remove only the standing notification for one occurrence, so a call that
    /// was dismissed does not linger in Notification Center.
    func clearStandingNotification(eventID: String) {
        guard canNotify else { return }
        UNUserNotificationCenter.current()
            .removeDeliveredNotifications(withIdentifiers: ["standing-\(eventID)"])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        let identifier = response.notification.request.identifier
        let dueAt = (response.notification.request.content.userInfo["dueAt"] as? Double)
            .map(Date.init(timeIntervalSince1970:))
        let countedID = identifier.hasPrefix("counted-")
            ? String(identifier.dropFirst("counted-".count))
            : nil
        let sessionID = identifier.hasPrefix("session-")
            ? String(identifier.dropFirst("session-".count))
            : nil
        // A standing banner names its own call. Acting on an old one must not
        // take or dismiss a different call that became current since.
        let standingID = identifier.hasPrefix("standing-")
            ? String(identifier.dropFirst("standing-".count))
            : nil
        Task { @MainActor in
            switch action {
            case "START": self.onStartBreak?(dueAt)
            case "SNOOZE": self.onSnooze?(dueAt)
            case "SKIP": self.onSkip?(dueAt)
            case "REFLECT": self.onOpenReflection?()
            case "ENDDAY": self.onWindDownEndDay?()
            case "KEEPWORKING": self.onWindDownLater?()
            case "STAND": self.onTakeStandingCall?(standingID)
            case "DISMISS": self.onDismissStanding?(standingID)
            case "COUNT": self.onConfirmSession?(sessionID)
            case "DISCARD": self.onDiscardSession?(sessionID)
            case "UNCOUNT": if let countedID { self.onUndoSession?(countedID) }
            default:
                if action == UNNotificationDefaultActionIdentifier {
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }
        // The delegate method must acknowledge synchronously. The action itself
        // is applied on the main actor above.
        completionHandler()
    }
}

// MARK: - Global hotkey

/// Registered and invoked on the main thread: Carbon delivers the hotkey to the
/// application event target, and `onPress` hops to the main queue.
final class HotKeyManager: @unchecked Sendable {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let identifier: UInt32
    var onPress: (() -> Void)?
    private var lastPress = Date.distantPast

    init(identifier: UInt32) {
        self.identifier = identifier
    }

    func register(_ setting: HotkeySetting) -> Bool {
        unregister()
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData -> OSStatus in
            guard let userData, let event else { return OSStatus(eventNotHandledErr) }
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            var pressed = EventHotKeyID()
            let status = GetEventParameter(event,
                                           EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID),
                                           nil,
                                           MemoryLayout<EventHotKeyID>.size,
                                           nil,
                                           &pressed)
            // Every manager installs its own application-level handler. Saying
            // "handled" for another manager's ID stops Carbon from passing the
            // event on, so the second hotkey would never fire.
            guard status == noErr, pressed.id == manager.identifier else {
                return OSStatus(eventNotHandledErr)
            }
            if Date().timeIntervalSince(manager.lastPress) > 0.4 {
                manager.lastPress = Date()
                DispatchQueue.main.async { manager.onPress?() }
            }
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handlerRef)

        var modifiers: UInt32 = 0
        if setting.command { modifiers |= UInt32(cmdKey) }
        if setting.option { modifiers |= UInt32(optionKey) }
        if setting.control { modifiers |= UInt32(controlKey) }
        if setting.shift { modifiers |= UInt32(shiftKey) }
        let hotKeyID = EventHotKeyID(signature: OSType(0x444C4E45), id: identifier) // 'DLNE'
        let status = RegisterEventHotKey(UInt32(setting.keyCode), modifiers, hotKeyID,
                                         GetApplicationEventTarget(), 0, &hotKeyRef)
        // A failed registration leaves no hotkey and no handler behind.
        if status != noErr { unregister() }
        return status == noErr
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
        if let handlerRef { RemoveEventHandler(handlerRef) }
        handlerRef = nil
    }

    deinit { unregister() }

    /// True while Carbon holds the key. A menu only shows a hotkey that works.
    var isRegistered: Bool { hotKeyRef != nil }

    private static let keyNames: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
        8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
        16: "Y", 17: "T", 32: "U", 34: "I", 31: "O", 35: "P",
        37: "L", 38: "J", 40: "K", 45: "N", 46: "M",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5",
        25: "9", 26: "7", 28: "8", 29: "0",
        27: "-", 24: "=", 33: "[", 30: "]", 41: ";", 39: "'",
        43: ",", 47: ".", 44: "/", 42: "\\", 50: "`",
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "Esc",
        123: "←", 124: "→", 125: "↓", 126: "↑",
    ]

    static func describe(_ setting: HotkeySetting) -> String {
        var out = ""
        if setting.control { out += "⌃" }
        if setting.option { out += "⌥" }
        if setting.shift { out += "⇧" }
        if setting.command { out += "⌘" }
        out += keyNames[setting.keyCode] ?? "Key \(setting.keyCode)"
        return out
    }

    /// The hotkey as a menu key equivalent, so a menu item can draw it in the
    /// shortcut column. nil for keys a menu cannot draw from one character.
    static func menuKey(for setting: HotkeySetting) -> (key: String, modifiers: NSEvent.ModifierFlags)? {
        guard let name = keyNames[setting.keyCode], name.count == 1,
              let scalar = name.unicodeScalars.first, scalar.isASCII else { return nil }
        var flags: NSEvent.ModifierFlags = []
        if setting.control { flags.insert(.control) }
        if setting.option { flags.insert(.option) }
        if setting.shift { flags.insert(.shift) }
        if setting.command { flags.insert(.command) }
        return (name.lowercased(), flags)
    }
}

// MARK: - Launch at login

enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// The user asked for launch at login but macOS is waiting for approval.
    static var isPendingApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    static func set(_ enabled: Bool) -> String? {
        do {
            if enabled {
                try SMAppService.mainApp.register()
                // register() can succeed while macOS waits for the user in
                // Login Items. Keep the request, but do not claim it is live.
                if SMAppService.mainApp.status == .requiresApproval { return nil }
                guard SMAppService.mainApp.status == .enabled else {
                    return "Approve Dayline in System Settings → General → Login Items."
                }
            } else {
                try SMAppService.mainApp.unregister()
                guard SMAppService.mainApp.status == .notRegistered else {
                    return "Could not turn off launch at login. Check Login Items."
                }
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

// MARK: - Sounds

enum SoundPlayer {
    static func play(_ name: String, enabled: Bool) {
        guard enabled else { return }
        NSSound(named: name)?.play()
    }

    static func breakStart(enabled: Bool) { play("Glass", enabled: enabled) }
    static func breakEnd(enabled: Bool) { play("Pop", enabled: enabled) }
    // A soft chime, not the dive alarm. The alarm was startling enough that
    // it read as an error rather than a nudge.
    static func breakAlarm(enabled: Bool) { play("Ping", enabled: enabled) }
    static func tick(enabled: Bool) { play("Tink", enabled: enabled) }

    /// A quiet cue on each corner of a breathing square.
    static func breathCue(enabled: Bool) {
        guard enabled, let sound = NSSound(named: "Tink") else { return }
        sound.volume = 0.22
        sound.play()
    }
}

// MARK: - Session coach

/// The voice of a guided session, and the clock it speaks by. What to say and
/// when comes from `SessionCue`; this only says it.
@MainActor
final class SessionCoach {
    private let voice = AVSpeechSynthesizer()
    private var timer: Timer?

    /// Five looks a second: on the one-second session clock, reps three
    /// seconds apart could land two or four apart.
    func start(_ tick: @escaping @MainActor @Sendable () -> Void) {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.2, repeats: true) { _ in
            MainActor.assumeIsolated { tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func quiet() {
        voice.stopSpeaking(at: .immediate)
    }

    /// The newest line wins. A count that lags behind is worse than none.
    func say(_ text: String) {
        if voice.isSpeaking { voice.stopSpeaking(at: .immediate) }
        let line = AVSpeechUtterance(string: text)
        line.voice = AVSpeechSynthesisVoice(language: "en-US")
        voice.speak(line)
    }
}
