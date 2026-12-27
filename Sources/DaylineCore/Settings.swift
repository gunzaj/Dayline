import Foundation

// MARK: - Work hours

public struct DayHoursSetting: Codable, Identifiable, Hashable, Sendable {
    public var weekday: Int      // 1 = Sunday ... 7 = Saturday
    public var enabled: Bool
    public var start: TimeOfDay
    public var end: TimeOfDay

    public var id: Int { weekday }

    public init(weekday: Int, enabled: Bool, start: TimeOfDay, end: TimeOfDay) {
        self.weekday = weekday
        self.enabled = enabled
        self.start = start
        self.end = end
    }

    public var name: String {
        let names = ["", "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        return names[max(0, min(7, weekday))]
    }

    public var shortName: String {
        let names = ["", "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return names[max(0, min(7, weekday))]
    }

    public static var defaults: [DayHoursSetting] {
        (1...7).map { weekday in
            let works = (2...6).contains(weekday)
            return DayHoursSetting(weekday: weekday, enabled: works,
                                   start: TimeOfDay(hour: 9), end: TimeOfDay(hour: 17, minute: 30))
        }
    }
}

// MARK: - AI

public enum AIProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case anthropic, openai, custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .anthropic: return "Anthropic (Claude)"
        case .openai: return "OpenAI"
        case .custom: return "Custom (OpenAI-compatible)"
        }
    }

    public var shortTitle: String {
        switch self {
        case .anthropic: return "Anthropic"
        case .openai: return "OpenAI"
        case .custom: return "Custom"
        }
    }

    public var defaultModel: String {
        switch self {
        case .anthropic: return "claude-opus-5-5"
        case .openai: return "gpt-5-mini"
        case .custom: return ""
        }
    }

    /// Defaults shipped by earlier builds. A stored model equal to one of
    /// these was never chosen by the user, so it follows the default forward.
    public var retiredDefaultModels: [String] {
        switch self {
        case .anthropic: return ["claude-sonnet-4-5"]
        case .openai: return ["gpt-4o-mini"]
        case .custom: return []
        }
    }

    /// Anthropic models from before adaptive thinking and `effort`. They get
    /// the plain request; everything newer thinks before it answers.
    public static func isLegacyAnthropicModel(_ model: String) -> Bool {
        let id = model.lowercased()
        let prefixes = ["claude-2", "claude-instant", "claude-3", "claude-sonnet-4-0", "claude-opus-4-0",
                        "claude-sonnet-4-2025", "claude-opus-4-2025", "claude-opus-4-1",
                        "claude-sonnet-4-5", "claude-haiku-4-5"]
        return prefixes.contains { id.hasPrefix($0) }
    }

    public var keychainAccount: String { "ai." + rawValue + ".key" }
}

public struct AISettings: Codable, Equatable, Sendable {
    public var provider: AIProvider = .anthropic
    public var model: String = AIProvider.anthropic.defaultModel
    public var baseURL: String = ""
    public var shareJournalText: Bool = false
    public var shareCalendarTitles: Bool = false
    public var weeklyInsights: Bool = true
    public var reflectionParagraph: Bool = false
    public var customModel: String = ""
    /// The morning break plan. Off by default; the rules stay the fallback.
    public var breakPlanning: Bool = false
    /// The popover's on-demand button. Gated by `breakPlanning`.
    public var onDemandBreakAdvice: Bool = true
    /// Off is shadow mode: plans are requested and shown, but the engine keeps
    /// choosing its own exercise. Settings → AI switches it on.
    public var applyBreakPlan: Bool = false
    /// Empty means "same as `model`". A short ranking task can use a smaller
    /// model than the weekly insight.
    public var planningModel: String = ""

    public init() {}

    public var effectiveModel: String {
        if provider == .custom { return customModel.isEmpty ? model : customModel }
        return model.isEmpty ? provider.defaultModel : model
    }

    /// The model a break-planning request uses.
    public var effectivePlanningModel: String {
        let candidate = planningModel.trimmingCharacters(in: .whitespacesAndNewlines)
        return candidate.isEmpty ? effectiveModel : candidate
    }
}

// MARK: - Garmin

public struct GarminSettings: Codable, Equatable, Sendable {
    public var email: String = ""
    public var stressHigh: Int = 55
    public var batteryLow: Int = 30
    public var useSleepAndHRV: Bool = true
    public var connected: Bool = false
    public var lastLoginAt: Date?
    public var lastError: String?
    public var syncMinutes: Int = 15
    public var walkStepsThreshold: Int = 150

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case email, stressHigh, batteryLow, useSleepAndHRV, connected, lastLoginAt,
             lastError, syncMinutes, walkStepsThreshold
    }

    /// Decode field by field. With synthesized decoding a single missing key
    /// (an older file, or a field added in a later version) throws away the
    /// whole block, including `connected` and the stored email.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = GarminSettings()
        email = (try? c.decode(String.self, forKey: .email)) ?? d.email
        stressHigh = (try? c.decode(Int.self, forKey: .stressHigh)) ?? d.stressHigh
        batteryLow = (try? c.decode(Int.self, forKey: .batteryLow)) ?? d.batteryLow
        useSleepAndHRV = (try? c.decode(Bool.self, forKey: .useSleepAndHRV)) ?? d.useSleepAndHRV
        connected = (try? c.decode(Bool.self, forKey: .connected)) ?? d.connected
        lastLoginAt = try? c.decode(Date.self, forKey: .lastLoginAt)
        lastError = try? c.decode(String.self, forKey: .lastError)
        syncMinutes = (try? c.decode(Int.self, forKey: .syncMinutes)) ?? d.syncMinutes
        walkStepsThreshold = (try? c.decode(Int.self, forKey: .walkStepsThreshold)) ?? d.walkStepsThreshold
    }
}

// MARK: - Desk display

/// The optional round display on the desk, reached over Bluetooth LE.
public struct DeviceSettings: Codable, Equatable, Sendable {
    /// Off by default. Bluetooth is not touched, and macOS does not ask for
    /// it, until this is switched on.
    public var enabled: Bool = false
    /// Meeting titles are sent unencrypted over a short-range radio. Off
    /// sends "Meeting" in their place.
    public var showMeetingTitles: Bool = true
    /// The one display this Mac talks to, set the first time one is found.
    public var peripheralID: String?
    public var peripheralName: String?

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case enabled, showMeetingTitles, peripheralID, peripheralName
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DeviceSettings()
        enabled = (try? c.decode(Bool.self, forKey: .enabled)) ?? d.enabled
        showMeetingTitles = (try? c.decode(Bool.self, forKey: .showMeetingTitles)) ?? d.showMeetingTitles
        peripheralID = try? c.decode(String.self, forKey: .peripheralID)
        peripheralName = try? c.decode(String.self, forKey: .peripheralName)
    }
}

// MARK: - Hotkey

public struct HotkeySetting: Codable, Equatable, Sendable {
    /// Virtual key code (Carbon), default J = 38.
    public var keyCode: UInt32 = 38
    public var command: Bool = true
    public var option: Bool = true
    public var control: Bool = false
    public var shift: Bool = false
    public var display: String = "⌥⌘J"

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case keyCode, command, option, control, shift, display
    }

    /// Field-by-field so a missing modifier key cannot reset the whole hotkey.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = HotkeySetting()
        keyCode = (try? c.decode(UInt32.self, forKey: .keyCode)) ?? d.keyCode
        command = (try? c.decode(Bool.self, forKey: .command)) ?? d.command
        option = (try? c.decode(Bool.self, forKey: .option)) ?? d.option
        control = (try? c.decode(Bool.self, forKey: .control)) ?? d.control
        shift = (try? c.decode(Bool.self, forKey: .shift)) ?? d.shift
        display = (try? c.decode(String.self, forKey: .display)) ?? d.display
    }

    public init(keyCode: UInt32, command: Bool, option: Bool, control: Bool, shift: Bool,
                display: String) {
        self.keyCode = keyCode
        self.command = command
        self.option = option
        self.control = control
        self.shift = shift
        self.display = display
    }

    public static var breakDefault: HotkeySetting {
        HotkeySetting(keyCode: 11, command: true, option: true, control: false, shift: false,
                      display: "⌥⌘B")
    }
}

/// Which look the windows take. The menu bar item always follows the menu bar.
public enum AppearanceMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case system, light, dark

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

// MARK: - Settings

public struct AppSettings: Codable, Equatable, Sendable {
    // Schedule
    public var dayHours: [DayHoursSetting] = DayHoursSetting.defaults
    public var windDown: TimeOfDay = TimeOfDay(hour: 17, minute: 15)
    public var offerWrapUpYesterday: Bool = true
    public var offDays: [String] = []          // explicit ISO day keys
    /// Legacy weekend-off list, folded into `dayHours` on decode and never
    /// consulted again. Kept so older settings files still encode cleanly.
    public var offWeekdays: [Int] = []

    // Breaks
    public var moveIntervalMin: Int = 45
    public var moveIntervalMax: Int = 60
    public var standingTargetMinutes: Int = 120
    public var breaksTarget: Int = 6
    public var breathingTarget: Int = 2
    public var lunchTargetMinutes: Int = 30
    public var lunchWindowStart: TimeOfDay = TimeOfDay(hour: 11, minute: 30)
    public var lunchWindowEnd: TimeOfDay = TimeOfDay(hour: 14)
    public var escalationNotificationAfter: Int = 5
    public var escalationOverlayAfter: Int = 10
    public var snoozeLimit: Int = 2
    public var snoozeMinutes: Int = 10
    /// Minutes before a break comes due that the heads-up pill drops from the
    /// top of the screen. 0 is Off. One of `BreakHeadsUp.leadChoices`.
    public var headsUpMinutes: Int = BreakHeadsUp.defaultLead
    public var micIgnoreBundleIDs: [String] = [
        "com.apple.VoiceInput",
        "com.gunther.dictation",
    ]
    public var openMicCapMinutes: Int = 90
    public var pauseOnMedia: Bool = true
    public var focusLengths: [Int] = [60, 120]
    /// Standing and walking calls stay in the menu bar instead of opening a
    /// full window in the middle of the call.
    public var compactSessions: Bool = true
    /// How far ahead a standing call is surfaced in the popover.
    public var standingLeadMinutes: Int = 10
    /// How long "Keep working" extends the day past the configured end.
    public var extendWorkMinutes: Int = 30
    /// How long before the lunch window the reminder appears.
    public var lunchReminderMinutes: Int = 10
    /// Let the last four weeks of taken and skipped breaks reorder exercises
    /// and space out breaks in hours that are usually skipped as busy.
    public var adaptToHabits: Bool = true
    /// Let the break count move the interval: sooner when behind for the time
    /// of day, later when ahead. Always inside the range set above.
    public var paceBreaks: Bool = true
    /// Suggest the standing desk or the walking pad for every call that no
    /// rule excludes. What you did in earlier meetings decides which one.
    public var moveDuringCalls: Bool = true

    // Equipment and exercises
    public var equipment: [Equipment] = Equipment.defaults
    public var customEquipment: [CustomEquipment] = []
    public var disabledExerciseIDs: [String] = []
    /// Per-exercise length and rhythm overrides, keyed by exercise ID.
    public var exerciseCustomizations: [String: ExerciseCustomization] = [:]
    /// Before activities: targets per activity. Read once by the migration
    /// and kept in the file for one release, so a downgrade still opens.
    public var activityTargets: [ActivityTarget] = []
    /// What I want of each activity: one session, how often, and when it can
    /// happen. The one list behind the menu, the forecast and the sessions.
    public var activities: [Activity] = []

    // Calendar
    /// Empty means "all calendars". Turning the last one off needs a stored
    /// marker, because an empty list would silently turn everything back on.
    public var selectedCalendarIDs: [String] = []
    public var calendarAccessRequested: Bool = false
    /// Keep a busy "Lunch" event in the calendar so others see the time as
    /// taken. Off by default: it is the only thing Dayline writes anywhere.
    public var lunchHoldEnabled: Bool = false
    /// The calendar the holds are written to. Empty means none chosen yet,
    /// and nothing is written.
    public var lunchHoldCalendarID: String = ""

    /// A calendar identifier that cannot exist, used for an explicit "none".
    public static let noCalendarsID = "\u{0000}none"

    public var hasNoCalendars: Bool {
        selectedCalendarIDs.contains(Self.noCalendarsID)
    }
    public var longMeetingMinutes: Int = 60
    public var backToBackMinutes: Int = 90
    public var standingRules: [StandingRule] = StandingRule.defaults
    public var ignoreAllDay: Bool = true
    /// The next-week load warning. The user picks both limits; either one
    /// crossing is enough to warn.
    public var meetingWarningHours: Int = 15
    public var meetingWarningLoadPercent: Int = 35
    /// Count camera/mic calls from known conferencing apps and browsers.
    public var meetingCountDetectedCalls: Bool = true
    public var meetingMinimumCallMinutes: Int = 2

    // Journal
    public var checkInMorning: Bool = true
    public var checkInAfterLunch: Bool = true
    public var checkInEndOfDay: Bool = true
    public var prompts: [String] = AppSettings.defaultPrompts
    public var hotkey: HotkeySetting = HotkeySetting()
    public var lastExportFolder: String = ""

    // AI
    public var ai: AISettings = AISettings()

    // Garmin
    public var garmin: GarminSettings = GarminSettings()

    // Desk display
    public var device: DeviceSettings = DeviceSettings()

    // General
    public var launchAtLogin: Bool = false
    public var sounds: Bool = true
    public var showDemoData: Bool = false
    public var breathingSound: Bool = true
    /// Speaks the steps, reps and rests of a session. Never during a call.
    public var voiceCues: Bool = true
    /// Opens guided sessions across the screen, readable from the mat.
    public var fullScreenSessions: Bool = true
    public var appearance: AppearanceMode = .system
    public var hasCompletedOnboarding: Bool = false
    public var breakHotkey: HotkeySetting = .breakDefault

    public init() {
        activities = ActivityMigration.activities(from: self)
    }

    /// Repair values that a free-form number field (or a hand-edited file) can
    /// push outside a usable range. Called after every settings mutation, so a
    /// negative snooze can never schedule a break in the past and an inverted
    /// interval can never be displayed.
    public func clamped() -> AppSettings {
        var s = self
        s.moveIntervalMin = max(20, min(240, s.moveIntervalMin))
        s.moveIntervalMax = max(s.moveIntervalMin, min(480, s.moveIntervalMax))
        s.escalationNotificationAfter = max(0, min(120, s.escalationNotificationAfter))
        s.escalationOverlayAfter = max(s.escalationNotificationAfter, min(240, s.escalationOverlayAfter))
        s.snoozeLimit = max(0, min(10, s.snoozeLimit))
        s.snoozeMinutes = max(1, min(180, s.snoozeMinutes))
        if !BreakHeadsUp.leadChoices.contains(s.headsUpMinutes) { s.headsUpMinutes = BreakHeadsUp.defaultLead }
        s.standingTargetMinutes = max(0, min(720, s.standingTargetMinutes))
        s.breaksTarget = max(0, min(40, s.breaksTarget))
        s.breathingTarget = max(0, min(20, s.breathingTarget))
        // Zero would book a lunch in the plan that the engine treats as done.
        s.lunchTargetMinutes = max(1, min(240, s.lunchTargetMinutes))
        s.openMicCapMinutes = max(5, min(480, s.openMicCapMinutes))
        s.standingLeadMinutes = max(0, min(120, s.standingLeadMinutes))
        s.extendWorkMinutes = max(5, min(480, s.extendWorkMinutes))
        s.lunchReminderMinutes = max(0, min(180, s.lunchReminderMinutes))
        s.longMeetingMinutes = max(1, min(600, s.longMeetingMinutes))
        s.backToBackMinutes = max(1, min(600, s.backToBackMinutes))
        s.meetingWarningHours = max(1, min(80, s.meetingWarningHours))
        s.meetingWarningLoadPercent = max(1, min(100, s.meetingWarningLoadPercent))
        s.meetingMinimumCallMinutes = max(0, min(240, s.meetingMinimumCallMinutes))
        s.garmin.syncMinutes = max(5, min(240, s.garmin.syncMinutes))
        s.garmin.stressHigh = max(0, min(100, s.garmin.stressHigh))
        s.garmin.batteryLow = max(0, min(100, s.garmin.batteryLow))
        s.garmin.walkStepsThreshold = max(0, min(10_000, s.garmin.walkStepsThreshold))
        // The sentinel means "none", so it cannot sit beside real IDs.
        var seenCalendars = Set<String>()
        s.selectedCalendarIDs = s.selectedCalendarIDs
            .filter { !$0.isEmpty && seenCalendars.insert($0).inserted }
        if s.selectedCalendarIDs.contains(Self.noCalendarsID) {
            s.selectedCalendarIDs = [Self.noCalendarsID]
        }
        // `first`-based lookups assume one row per id. A duplicated row would
        // be uneditable and its state silently ignored.
        var seenEquipment = Set<EquipmentKind>()
        s.equipment = s.equipment.filter { seenEquipment.insert($0.id).inserted }
        var seenCustom = Set<String>()
        s.customEquipment = s.customEquipment.filter {
            !$0.id.isEmpty && seenCustom.insert($0.id).inserted
        }
        // One row per activity, every built-in present, every amount usable.
        s.activities = ActivityMigration.completed(s.activities)
        s.mergeDuplicateEquipment()
        var seen = Set<Int>()
        s.focusLengths = s.focusLengths
            .map { max(1, min(480, $0)) }
            .filter { seen.insert($0).inserted }
            .sorted()
        if s.focusLengths.isEmpty { s.focusLengths = [60, 120] }
        return s
    }

    public static let defaultPrompts = [
        "What drained you today?",
        "What frustrated you, and was it in your control?",
        "What are you struggling with right now?",
        "What went well, even if small?",
        "What would make tomorrow 10% better?",
        "Where did you spend energy that did not matter?",
        "What did you avoid today, and why?",
        "When did you feel most like yourself?",
    ]

    // MARK: Derived helpers

    public func schedule(for date: Date, calendar: Calendar = .current) -> DayHoursSetting? {
        let weekday = DayKey.weekday(date, calendar: calendar)
        let setting = dayHours.first { $0.weekday == weekday }
        guard let setting, setting.enabled else { return nil }
        return setting
    }

    public func isConfiguredOffDay(_ date: Date, calendar: Calendar = .current) -> Bool {
        if offDays.contains(DayKey.make(date, calendar: calendar)) { return true }
        return schedule(for: date, calendar: calendar) == nil
    }

    public func workRange(for date: Date, calendar: Calendar = .current) -> TimeRange? {
        guard let s = schedule(for: date, calendar: calendar) else { return nil }
        // A night shift ends on the next calendar day.
        return s.start.window(to: s.end, on: date, calendar: calendar)
    }

    public var enabledEquipment: Set<EquipmentKind> {
        Set(equipment.filter(\.enabled).map(\.id))
    }

    public func isEquipmentEnabled(_ kind: EquipmentKind) -> Bool {
        equipment.first { $0.id == kind }?.enabled ?? false
    }

    public mutating func setEquipment(_ kind: EquipmentKind, enabled: Bool) {
        if let idx = equipment.firstIndex(where: { $0.id == kind }) {
            equipment[idx].enabled = enabled
        } else {
            equipment.append(Equipment(kind, enabled: enabled))
        }
    }

    /// Built-in equipment the user has removed and could add back.
    public var missingBuiltInEquipment: [EquipmentKind] {
        EquipmentKind.allCases.filter { kind in !equipment.contains { $0.id == kind } }
    }

    /// What the user calls a piece of built-in equipment.
    public func equipmentName(_ kind: EquipmentKind) -> String {
        equipment.first { $0.id == kind }?.displayName ?? kind.title
    }

    /// A blank name goes back to the built-in title.
    public mutating func renameEquipment(_ kind: EquipmentKind, to name: String) {
        guard let idx = equipment.firstIndex(where: { $0.id == kind }) else { return }
        equipment[idx].name = name.isEmpty ? nil : name
    }

    public mutating func removeEquipment(_ kind: EquipmentKind) {
        equipment.removeAll { $0.id == kind }
    }

    public mutating func addEquipment(_ kind: EquipmentKind) {
        guard !equipment.contains(where: { $0.id == kind }) else { return }
        equipment.append(Equipment(kind, enabled: true))
    }

    public var targets: DayTargets {
        // The breathing goal is box breathing's own count now.
        let breathing = activities
            .filter { $0.kind == .boxBreathing && $0.isOn && $0.period == .day && isAvailable($0) }
            .reduce(0) { $0 + $1.count }
        return DayTargets(standingMinutes: standingTargetMinutes, breaks: breaksTarget,
                          breathing: breathing, lunchMinutes: lunchTargetMinutes, reflection: 1,
                          activities: {
                              // One target per activity, however many options it has.
                              var seen = Set<String>()
                              return activities.filter(isAvailable).compactMap(\.target)
                                  .filter { seen.insert($0.activity).inserted }
                          }())
    }

    // MARK: Exercises

    /// The exercise as the engine and the session should see it: the one its
    /// activity describes. Lunch has no activity and stays as the library has it.
    public func resolved(_ exercise: ExerciseDef) -> ExerciseDef {
        activity(exercise.id)?.exercise ?? exercise
    }

    // MARK: Tolerant decoding

    private enum CodingKeys: String, CodingKey {
        case dayHours, windDown, offerWrapUpYesterday, offDays, offWeekdays
        case moveIntervalMin, moveIntervalMax, standingTargetMinutes, breaksTarget, breathingTarget
        case lunchTargetMinutes, lunchWindowStart, lunchWindowEnd
        case escalationNotificationAfter, escalationOverlayAfter, snoozeLimit, snoozeMinutes, headsUpMinutes
        case micIgnoreBundleIDs, openMicCapMinutes, pauseOnMedia, focusLengths
        case compactSessions, standingLeadMinutes, extendWorkMinutes, lunchReminderMinutes
        case adaptToHabits, paceBreaks, moveDuringCalls
        case equipment, customEquipment, disabledExerciseIDs, exerciseCustomizations
        case activityTargets, activities
        case selectedCalendarIDs, calendarAccessRequested, lunchHoldEnabled, lunchHoldCalendarID
        case longMeetingMinutes, backToBackMinutes, standingRules, ignoreAllDay
        case meetingWarningHours, meetingWarningLoadPercent
        case meetingCountDetectedCalls, meetingMinimumCallMinutes
        case checkInMorning, checkInAfterLunch, checkInEndOfDay, prompts, hotkey, lastExportFolder
        case ai, garmin, device, launchAtLogin, sounds, showDemoData, breathingSound, voiceCues, fullScreenSessions, appearance
        case hasCompletedOnboarding, breakHotkey
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        // One unknown enum or malformed row must cost that row, not the whole
        // list. These blocks drive the schedule, equipment and standing rules.
        func lossy<T: Decodable>(_ type: T.Type, _ key: CodingKeys, fallback: [T]) -> [T] {
            guard let raw = try? c.decode([LossyDecoded<T>].self, forKey: key) else { return fallback }
            return raw.compactMap(\.value)
        }
        func lossyMap<T: Decodable>(_ type: T.Type, _ key: CodingKeys,
                                    fallback: [String: T]) -> [String: T] {
            guard let raw = try? c.decode([String: LossyDecoded<T>].self, forKey: key) else {
                return fallback
            }
            return raw.compactMapValues(\.value)
        }
        let storedHours = lossy(DayHoursSetting.self, .dayHours, fallback: d.dayHours)
        // Always show seven rows: an older or hand-edited file may be missing a
        // weekday, which would otherwise make that day impossible to edit.
        let defaults = d.dayHours
        dayHours = (1...7).map { weekday in
            storedHours.first { $0.weekday == weekday } ?? defaults[weekday - 1]
        }
        windDown = (try? c.decode(TimeOfDay.self, forKey: .windDown)) ?? d.windDown
        offerWrapUpYesterday = (try? c.decode(Bool.self, forKey: .offerWrapUpYesterday)) ?? d.offerWrapUpYesterday
        offDays = (try? c.decode([String].self, forKey: .offDays)) ?? d.offDays
        // `offWeekdays` predates the per-day schedule and is no longer edited.
        // Fold a stored weekend-off list into the day rows once, so an upgrade
        // keeps those days off while toggling one on in Settings now works.
        let legacyOffWeekdays = (try? c.decode([Int].self, forKey: .offWeekdays)) ?? []
        offWeekdays = []
        for weekday in legacyOffWeekdays {
            if let index = dayHours.firstIndex(where: { $0.weekday == weekday }) {
                dayHours[index].enabled = false
            }
        }
        moveIntervalMin = (try? c.decode(Int.self, forKey: .moveIntervalMin)) ?? d.moveIntervalMin
        moveIntervalMax = (try? c.decode(Int.self, forKey: .moveIntervalMax)) ?? d.moveIntervalMax
        standingTargetMinutes = (try? c.decode(Int.self, forKey: .standingTargetMinutes)) ?? d.standingTargetMinutes
        breaksTarget = (try? c.decode(Int.self, forKey: .breaksTarget)) ?? d.breaksTarget
        breathingTarget = (try? c.decode(Int.self, forKey: .breathingTarget)) ?? d.breathingTarget
        lunchTargetMinutes = (try? c.decode(Int.self, forKey: .lunchTargetMinutes)) ?? d.lunchTargetMinutes
        lunchWindowStart = (try? c.decode(TimeOfDay.self, forKey: .lunchWindowStart)) ?? d.lunchWindowStart
        lunchWindowEnd = (try? c.decode(TimeOfDay.self, forKey: .lunchWindowEnd)) ?? d.lunchWindowEnd
        escalationNotificationAfter = (try? c.decode(Int.self, forKey: .escalationNotificationAfter)) ?? d.escalationNotificationAfter
        escalationOverlayAfter = (try? c.decode(Int.self, forKey: .escalationOverlayAfter)) ?? d.escalationOverlayAfter
        snoozeLimit = (try? c.decode(Int.self, forKey: .snoozeLimit)) ?? d.snoozeLimit
        snoozeMinutes = (try? c.decode(Int.self, forKey: .snoozeMinutes)) ?? d.snoozeMinutes
        headsUpMinutes = (try? c.decode(Int.self, forKey: .headsUpMinutes)) ?? d.headsUpMinutes
        micIgnoreBundleIDs = lossy(String.self, .micIgnoreBundleIDs, fallback: d.micIgnoreBundleIDs)
        openMicCapMinutes = (try? c.decode(Int.self, forKey: .openMicCapMinutes)) ?? d.openMicCapMinutes
        pauseOnMedia = (try? c.decode(Bool.self, forKey: .pauseOnMedia)) ?? d.pauseOnMedia
        focusLengths = lossy(Int.self, .focusLengths, fallback: d.focusLengths)
        compactSessions = (try? c.decode(Bool.self, forKey: .compactSessions)) ?? d.compactSessions
        standingLeadMinutes = (try? c.decode(Int.self, forKey: .standingLeadMinutes)) ?? d.standingLeadMinutes
        extendWorkMinutes = (try? c.decode(Int.self, forKey: .extendWorkMinutes)) ?? d.extendWorkMinutes
        lunchReminderMinutes = (try? c.decode(Int.self, forKey: .lunchReminderMinutes)) ?? d.lunchReminderMinutes
        adaptToHabits = (try? c.decode(Bool.self, forKey: .adaptToHabits)) ?? d.adaptToHabits
        paceBreaks = (try? c.decode(Bool.self, forKey: .paceBreaks)) ?? d.paceBreaks
        moveDuringCalls = (try? c.decode(Bool.self, forKey: .moveDuringCalls)) ?? d.moveDuringCalls
        equipment = lossy(Equipment.self, .equipment, fallback: d.equipment)
        customEquipment = lossy(CustomEquipment.self, .customEquipment, fallback: d.customEquipment)
        disabledExerciseIDs = lossy(String.self, .disabledExerciseIDs, fallback: d.disabledExerciseIDs)
        exerciseCustomizations = lossyMap(ExerciseCustomization.self, .exerciseCustomizations,
                                          fallback: d.exerciseCustomizations)
        activityTargets = lossy(ActivityTarget.self, .activityTargets, fallback: d.activityTargets)
        if c.contains(.activities) {
            activities = ActivityMigration.completed(lossy(Activity.self, .activities, fallback: []))
        } else {
            // A file from before activities: build the list from what it had.
            var legacy = self
            legacy.activities = []
            activities = ActivityMigration.activities(from: legacy)
        }
        let storedCalendars = (try? c.decode([String].self, forKey: .selectedCalendarIDs)) ?? d.selectedCalendarIDs
        // Older builds stored an empty string for "none selected", and could
        // leave it beside real IDs after re-enabling one.
        let cleanCalendars = storedCalendars.filter { !$0.isEmpty }
        if cleanCalendars.contains(Self.noCalendarsID) {
            selectedCalendarIDs = [Self.noCalendarsID]
        } else if cleanCalendars.isEmpty && !storedCalendars.isEmpty {
            selectedCalendarIDs = [Self.noCalendarsID]
        } else {
            selectedCalendarIDs = cleanCalendars
        }
        calendarAccessRequested = (try? c.decode(Bool.self, forKey: .calendarAccessRequested)) ?? d.calendarAccessRequested
        lunchHoldEnabled = (try? c.decode(Bool.self, forKey: .lunchHoldEnabled)) ?? d.lunchHoldEnabled
        lunchHoldCalendarID = (try? c.decode(String.self, forKey: .lunchHoldCalendarID)) ?? d.lunchHoldCalendarID
        longMeetingMinutes = (try? c.decode(Int.self, forKey: .longMeetingMinutes)) ?? d.longMeetingMinutes
        backToBackMinutes = (try? c.decode(Int.self, forKey: .backToBackMinutes)) ?? d.backToBackMinutes
        standingRules = lossy(StandingRule.self, .standingRules, fallback: d.standingRules)
        ignoreAllDay = (try? c.decode(Bool.self, forKey: .ignoreAllDay)) ?? d.ignoreAllDay
        meetingWarningHours = (try? c.decode(Int.self, forKey: .meetingWarningHours)) ?? d.meetingWarningHours
        meetingWarningLoadPercent = (try? c.decode(Int.self, forKey: .meetingWarningLoadPercent)) ?? d.meetingWarningLoadPercent
        meetingCountDetectedCalls = (try? c.decode(Bool.self, forKey: .meetingCountDetectedCalls)) ?? d.meetingCountDetectedCalls
        meetingMinimumCallMinutes = (try? c.decode(Int.self, forKey: .meetingMinimumCallMinutes)) ?? d.meetingMinimumCallMinutes
        checkInMorning = (try? c.decode(Bool.self, forKey: .checkInMorning)) ?? d.checkInMorning
        checkInAfterLunch = (try? c.decode(Bool.self, forKey: .checkInAfterLunch)) ?? d.checkInAfterLunch
        checkInEndOfDay = (try? c.decode(Bool.self, forKey: .checkInEndOfDay)) ?? d.checkInEndOfDay
        prompts = (try? c.decode([String].self, forKey: .prompts)) ?? d.prompts
        hotkey = (try? c.decode(HotkeySetting.self, forKey: .hotkey)) ?? d.hotkey
        lastExportFolder = (try? c.decode(String.self, forKey: .lastExportFolder)) ?? d.lastExportFolder
        ai = (try? c.decode(AISettings.self, forKey: .ai)) ?? d.ai
        garmin = (try? c.decode(GarminSettings.self, forKey: .garmin)) ?? d.garmin
        device = (try? c.decode(DeviceSettings.self, forKey: .device)) ?? d.device
        launchAtLogin = (try? c.decode(Bool.self, forKey: .launchAtLogin)) ?? d.launchAtLogin
        sounds = (try? c.decode(Bool.self, forKey: .sounds)) ?? d.sounds
        showDemoData = (try? c.decode(Bool.self, forKey: .showDemoData)) ?? d.showDemoData
        breathingSound = (try? c.decode(Bool.self, forKey: .breathingSound)) ?? d.breathingSound
        voiceCues = (try? c.decode(Bool.self, forKey: .voiceCues)) ?? d.voiceCues
        fullScreenSessions = (try? c.decode(Bool.self, forKey: .fullScreenSessions)) ?? d.fullScreenSessions
        appearance = (try? c.decode(AppearanceMode.self, forKey: .appearance)) ?? d.appearance
        hasCompletedOnboarding = (try? c.decode(Bool.self, forKey: .hasCompletedOnboarding)) ?? d.hasCompletedOnboarding
        breakHotkey = (try? c.decode(HotkeySetting.self, forKey: .breakHotkey)) ?? d.breakHotkey
    }

    // Tolerant decoding for nested settings too.

    public static func decodeAISettings(from decoder: Decoder) -> AISettings {
        let d = AISettings()
        guard let c = try? decoder.container(keyedBy: DynamicKey.self) else { return d }
        var s = d
        s.provider = (try? c.decode(AIProvider.self, forKey: DynamicKey("provider"))) ?? d.provider
        s.model = (try? c.decode(String.self, forKey: DynamicKey("model"))) ?? d.model
        if s.provider.retiredDefaultModels.contains(s.model) {
            s.model = s.provider.defaultModel
        }
        s.baseURL = (try? c.decode(String.self, forKey: DynamicKey("baseURL"))) ?? d.baseURL
        s.shareJournalText = (try? c.decode(Bool.self, forKey: DynamicKey("shareJournalText"))) ?? d.shareJournalText
        s.shareCalendarTitles = (try? c.decode(Bool.self, forKey: DynamicKey("shareCalendarTitles"))) ?? d.shareCalendarTitles
        s.weeklyInsights = (try? c.decode(Bool.self, forKey: DynamicKey("weeklyInsights"))) ?? d.weeklyInsights
        s.reflectionParagraph = (try? c.decode(Bool.self, forKey: DynamicKey("reflectionParagraph"))) ?? d.reflectionParagraph
        s.customModel = (try? c.decode(String.self, forKey: DynamicKey("customModel"))) ?? d.customModel
        s.breakPlanning = (try? c.decode(Bool.self, forKey: DynamicKey("breakPlanning"))) ?? d.breakPlanning
        s.onDemandBreakAdvice = (try? c.decode(Bool.self, forKey: DynamicKey("onDemandBreakAdvice"))) ?? d.onDemandBreakAdvice
        s.applyBreakPlan = (try? c.decode(Bool.self, forKey: DynamicKey("applyBreakPlan"))) ?? d.applyBreakPlan
        s.planningModel = (try? c.decode(String.self, forKey: DynamicKey("planningModel"))) ?? d.planningModel
        return s
    }
}

public struct DynamicKey: CodingKey {
    public var stringValue: String
    public var intValue: Int?
    public init(_ s: String) { stringValue = s }
    public init?(stringValue: String) { self.stringValue = stringValue }
    public init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
}

// Tolerant decoding helpers for nested settings.
extension AISettings {
    public init(from decoder: Decoder) throws {
        self = AppSettings.decodeAISettings(from: decoder)
    }
}
