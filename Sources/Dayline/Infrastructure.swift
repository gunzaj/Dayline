import AppKit
import AVFoundation
import Carbon.HIToolbox
import CoreAudio
import CoreMediaIO
import EventKit
import DaylineCore
import IOKit
import ServiceManagement
import SwiftUI
@preconcurrency import UserNotifications

// MARK: - Idle time

final class IdleMonitor {
    private var lastActivityAt: Date?
    private var locked = false
    private var asleep = false

    init() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.locked = true
        }
        center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.locked = false
            self?.lastActivityAt = Date()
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

final class MediaMonitor {
    private var micStartedAt: Date?

    func sample(now: Date, hasCalendarEvent: Bool) -> MediaState {
        let mic = microphoneInUse()
        let ignored = mic.ignoredOnly
        let camera = cameraInUse()
        let sharing = screenSharingLikely()

        if mic.running && !ignored {
            if micStartedAt == nil { micStartedAt = now }
        } else {
            micStartedAt = nil
        }
        let openMinutes = micStartedAt.map { Int(now.timeIntervalSince($0) / 60) } ?? 0

        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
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

        return MediaState(cameraInUse: camera,
                          microphoneInUse: mic.running,
                          screenSharing: sharing,
                          openMicrophoneMinutes: hasCalendarEvent ? max(0, openMinutes) : openMinutes,
                          microphoneIgnored: ignored,
                          callDetected: callDetected,
                          callAppName: callDetected ? MeetingDetection.appName(for: callBundleID) : nil,
                          callBundleID: callDetected ? callBundleID : nil)
    }

    // MARK: Microphone

    private func microphoneInUse() -> (running: Bool, ignoredOnly: Bool, users: [String?]) {
        guard let device = defaultInputDevice() else { return (false, false, []) }
        guard deviceIsRunning(device) else { return (false, false, []) }

        let ignoreList = SettingsRef.ignoreBundleIDs
        let users = audioInputUsers()
        if users.isEmpty {
            // Without per-process detail, a running input device is a real signal.
            return (true, false, [])
        }
        let ignoredUsers = users.filter { bundleID in
            guard let bundleID else { return false }
            return ignoreList.contains(bundleID)
        }
        let realUsers = users.filter { bundleID in
            guard let bundleID else { return true }
            return !ignoreList.contains(bundleID)
        }
        if realUsers.isEmpty && !ignoredUsers.isEmpty { return (true, true, users) }
        return (true, false, users)
    }

    private func defaultInputDevice() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                                0, nil, &size, &device)
        return status == noErr ? device : nil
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
    private func screenSharingLikely() -> Bool {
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
        return NSWorkspace.shared.runningApplications.contains { app in
            guard let id = app.bundleIdentifier else { return false }
            return sharingBundleIDs.contains(id) && app.isActive
        }
    }
}

/// The media monitor reads the ignore list without reaching back into the model.
enum SettingsRef {
    private static let lock = NSLock()
    private static var stored: [String] = []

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
}

@MainActor
final class CalendarService: ObservableObject {
    @Published private(set) var authorized = false
    @Published private(set) var calendars: [CalendarInfo] = []
    @Published private(set) var lastError: String?
    @Published private(set) var accessDenied = false

    private let store = EKEventStore()
    private var observer: NSObjectProtocol?
    var onChange: (() -> Void)?

    init() {
        refreshStatus()
        observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.onChange?() }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func refreshStatus() {
        let status = EKEventStore.authorizationStatus(for: .event)
        authorized = status == .fullAccess
        accessDenied = status == .denied || status == .restricted
        if authorized { loadCalendars() }
    }

    func requestAccess() async {
        do {
            let granted = try await store.requestFullAccessToEvents()
            await MainActor.run {
                self.authorized = granted
                self.accessDenied = !granted
                if granted { self.loadCalendars() }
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
                         source: cal.source.title, color: cal.color)
        }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    func fetch(from start: Date, to end: Date, selectedIDs: [String]) -> [CalendarEvent] {
        guard authorized else { return [] }
        return Self.collect(from: start, to: end, selectedIDs: selectedIDs, store: store)
    }

    /// EventKit's synchronous fetch on a dedicated store, away from the main
    /// thread. A year of history and a fortnight of events can take long enough
    /// to drop frames if it runs on the tick.
    nonisolated static func fetchOffMain(from start: Date, to end: Date,
                                         selectedIDs: [String]) async -> [CalendarEvent] {
        await Task.detached(priority: .utility) {
            let store = EKEventStore()
            return collect(from: start, to: end, selectedIDs: selectedIDs, store: store)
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
                isAllDay: event.isAllDay,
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

    var onStartBreak: (() -> Void)?
    var onSnooze: (() -> Void)?
    var onSkip: (() -> Void)?
    var onOpenReflection: (() -> Void)?
    var onTakeStandingCall: ((String?) -> Void)?
    var onConfirmSession: ((String?) -> Void)?
    var onDiscardSession: ((String?) -> Void)?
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
        let start = UNNotificationAction(identifier: "START", title: "Start", options: [.foreground])
        let snooze = UNNotificationAction(identifier: "SNOOZE",
                                          title: "Snooze \(self.snoozeMinutes) min", options: [])
        let skip = UNNotificationAction(identifier: "SKIP", title: "Skip", options: [.foreground])
        let breakCategory = UNNotificationCategory(identifier: Self.breakCategory,
                                                   actions: [start, snooze, skip],
                                                   intentIdentifiers: [], options: [])
        let reflect = UNNotificationAction(identifier: "REFLECT", title: "Reflect now", options: [.foreground])
        let endDay = UNNotificationAction(identifier: "ENDDAY", title: "End day", options: [.foreground])
        let keepWorking = UNNotificationAction(identifier: "KEEPWORKING",
                                               title: "Keep working", options: [])
        let windDown = UNNotificationCategory(identifier: Self.windDownCategory,
                                              actions: [endDay, keepWorking, reflect],
                                              intentIdentifiers: [], options: [])
        // Standing calls stay in the menu bar. Taking one must not steal focus
        // from the call that is still running.
        let stand = UNNotificationAction(identifier: "STAND", title: "Take it standing", options: [])
        let dismiss = UNNotificationAction(identifier: "DISMISS", title: "Not this time", options: [])
        let standing = UNNotificationCategory(identifier: Self.standingCategory,
                                              actions: [stand, dismiss], intentIdentifiers: [], options: [])
        let count = UNNotificationAction(identifier: "COUNT", title: "Count it", options: [.foreground])
        let discard = UNNotificationAction(identifier: "DISCARD", title: "Don't count", options: [])
        let session = UNNotificationCategory(identifier: Self.sessionCategory,
                                             actions: [count, discard], intentIdentifiers: [], options: [])
        // A lunch reminder is not a due break; its actions must not start or
        // snooze whichever break happens to be next.
        let lunch = UNNotificationCategory(identifier: Self.lunchCategory,
                                           actions: [], intentIdentifiers: [], options: [])
        center.setNotificationCategories([breakCategory, lunch, windDown, standing, session])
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

    func postBreak(title: String, body: String, dueAt: Date) {
        guard canNotify else { return }
        requestAuthorizationIfNeeded()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = Self.breakCategory
        content.threadIdentifier = "dayline-break"
        let request = UNNotificationRequest(identifier: "break-\(Int(dueAt.timeIntervalSince1970))",
                                            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func postWindDown(body: String) {
        guard canNotify else { return }
        requestAuthorizationIfNeeded()
        let content = UNMutableNotificationContent()
        content.title = "Time to wind down"
        content.body = body
        content.sound = .default
        content.categoryIdentifier = Self.windDownCategory
        let request = UNNotificationRequest(identifier: "winddown-\(DayKey.make(Date()))",
                                            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func postLunchReminder(body: String) {
        guard canNotify else { return }
        requestAuthorizationIfNeeded()
        let content = UNMutableNotificationContent()
        content.title = "Lunch window opens soon"
        content.body = body
        content.sound = nil
        content.categoryIdentifier = Self.lunchCategory
        let request = UNNotificationRequest(identifier: "lunch-\(DayKey.make(Date()))",
                                            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func postStandingCall(title: String, body: String, eventID: String? = nil) {
        guard canNotify else { return }
        requestAuthorizationIfNeeded()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = nil
        content.categoryIdentifier = Self.standingCategory
        content.threadIdentifier = "dayline-standing"
        let identifier = "standing-\(eventID ?? title)"
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func postMeetingLoadWarning(body: String) {
        guard canNotify else { return }
        requestAuthorizationIfNeeded()
        let content = UNMutableNotificationContent()
        content.title = "Next week is meeting-heavy"
        content.body = body
        content.sound = .default
        content.threadIdentifier = "dayline-meetings"
        let request = UNNotificationRequest(identifier: "meeting-load-\(DayKey.make(Date()))",
                                            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func postSessionConfirmation(title: String, body: String, eventID: String? = nil) {
        guard canNotify else { return }
        requestAuthorizationIfNeeded()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = nil
        content.categoryIdentifier = Self.sessionCategory
        content.threadIdentifier = "dayline-session"
        let identifier = "session-\(eventID ?? "\(Int(Date().timeIntervalSince1970))")"
        sessionIdentifiers.insert(identifier)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func clearSessionNotifications() {
        guard canNotify else { return }
        let center = UNUserNotificationCenter.current()
        let ids = Array(sessionIdentifiers)
        sessionIdentifiers.removeAll()
        center.removeDeliveredNotifications(withIdentifiers: ids)
        center.removePendingNotificationRequests(withIdentifiers: ids)
        // Identifiers from a previous launch are not in the in-memory set.
        center.getDeliveredNotifications { notifications in
            let stale = notifications.map(\.request.identifier).filter { $0.hasPrefix("session-") }
            center.removeDeliveredNotifications(withIdentifiers: stale)
        }
        center.getPendingNotificationRequests { requests in
            let stale = requests.map(\.identifier).filter { $0.hasPrefix("session-") }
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
            case "START": self.onStartBreak?()
            case "SNOOZE": self.onSnooze?()
            case "SKIP": self.onSkip?()
            case "REFLECT": self.onOpenReflection?()
            case "ENDDAY": self.onWindDownEndDay?()
            case "KEEPWORKING": self.onWindDownLater?()
            case "STAND": self.onTakeStandingCall?(standingID)
            case "DISMISS": self.onDismissStanding?(standingID)
            case "COUNT": self.onConfirmSession?(sessionID)
            case "DISCARD": self.onDiscardSession?(sessionID)
            default:
                if action == UNNotificationDefaultActionIdentifier {
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
            completionHandler()
        }
    }
}

// MARK: - Global hotkey

final class HotKeyManager {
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
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let userData, let event else { return noErr }
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            var pressed = EventHotKeyID()
            let status = GetEventParameter(event,
                                           EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID),
                                           nil,
                                           MemoryLayout<EventHotKeyID>.size,
                                           nil,
                                           &pressed)
            guard status == noErr, pressed.id == manager.identifier else { return noErr }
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

    static func describe(_ setting: HotkeySetting) -> String {
        var out = ""
        if setting.control { out += "⌃" }
        if setting.option { out += "⌥" }
        if setting.shift { out += "⇧" }
        if setting.command { out += "⌘" }
        let names: [UInt32: String] = [0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
                                       8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
                                       16: "Y", 17: "T", 32: "U", 34: "I", 31: "O", 35: "P",
                                       37: "L", 38: "J", 40: "K", 45: "N", 46: "M",
                                       18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5",
                                       25: "9", 26: "7", 28: "8", 29: "0",
                                       27: "-", 24: "=", 33: "[", 30: "]", 41: ";", 39: "'",
                                       43: ",", 47: ".", 44: "/", 42: "\\", 50: "`",
                                       36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "Esc",
                                       123: "←", 124: "→", 125: "↓", 126: "↑"]
        out += names[setting.keyCode] ?? "Key \(setting.keyCode)"
        return out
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
    static func breakAlarm(enabled: Bool) { play("Submarine", enabled: enabled) }
    static func tick(enabled: Bool) { play("Tink", enabled: enabled) }
}
