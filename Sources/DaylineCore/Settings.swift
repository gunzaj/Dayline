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
        case .anthropic: return "claude-sonnet-4-5"
        case .openai: return "gpt-4o-mini"
        case .custom: return ""
        }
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

    public init() {}

    public var effectiveModel: String {
        if provider == .custom { return customModel.isEmpty ? model : customModel }
        return model.isEmpty ? provider.defaultModel : model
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

// MARK: - Settings

public struct AppSettings: Codable, Equatable, Sendable {
    // Schedule
    public var dayHours: [DayHoursSetting] = DayHoursSetting.defaults
    public var autoStartDay: Bool = true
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

    // Equipment and exercises
    public var equipment: [Equipment] = Equipment.defaults
    public var customEquipment: [CustomEquipment] = []
    public var disabledExerciseIDs: [String] = []
    /// Per-exercise length and rhythm overrides, keyed by exercise ID.
    public var exerciseCustomizations: [String: ExerciseCustomization] = [:]

    // Calendar
    public var selectedCalendarIDs: [String] = []
    public var calendarAccessRequested: Bool = false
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

    // General
    public var launchAtLogin: Bool = false
    public var sounds: Bool = true
    public var showDemoData: Bool = false
    public var breathingSound: Bool = true
    public var hasCompletedOnboarding: Bool = false
    public var breakHotkey: HotkeySetting = .breakDefault

    public init() {}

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
        let start = s.start.date(on: date, calendar: calendar)
        let end = s.end.date(on: date, calendar: calendar)
        return TimeRange(start: start, end: end)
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

    public mutating func removeEquipment(_ kind: EquipmentKind) {
        equipment.removeAll { $0.id == kind }
    }

    public mutating func addEquipment(_ kind: EquipmentKind) {
        guard !equipment.contains(where: { $0.id == kind }) else { return }
        equipment.append(Equipment(kind, enabled: true))
    }

    public var targets: DayTargets {
        DayTargets(standingMinutes: standingTargetMinutes, breaks: breaksTarget,
                   breathing: breathingTarget, lunchMinutes: lunchTargetMinutes, reflection: 1)
    }

    // MARK: Exercise tuning

    public func customization(for exerciseID: String) -> ExerciseCustomization {
        exerciseCustomizations[exerciseID] ?? ExerciseCustomization()
    }

    public func isCustomized(_ exerciseID: String) -> Bool {
        guard let customization = exerciseCustomizations[exerciseID] else { return false }
        return !customization.isEmpty
    }

    /// The exercise as the engine and the session should see it.
    public func resolved(_ exercise: ExerciseDef) -> ExerciseDef {
        exercise.customized(by: exerciseCustomizations[exercise.id])
    }

    /// Applies an edit and drops the entry again once every override is cleared.
    public mutating func customize(_ exerciseID: String,
                                   _ mutate: (inout ExerciseCustomization) -> Void) {
        var customization = exerciseCustomizations[exerciseID] ?? ExerciseCustomization()
        mutate(&customization)
        if customization.isEmpty {
            exerciseCustomizations.removeValue(forKey: exerciseID)
        } else {
            exerciseCustomizations[exerciseID] = customization
        }
    }

    // MARK: Tolerant decoding

    private enum CodingKeys: String, CodingKey {
        case dayHours, autoStartDay, windDown, offerWrapUpYesterday, offDays, offWeekdays
        case moveIntervalMin, moveIntervalMax, standingTargetMinutes, breaksTarget, breathingTarget
        case lunchTargetMinutes, lunchWindowStart, lunchWindowEnd
        case escalationNotificationAfter, escalationOverlayAfter, snoozeLimit, snoozeMinutes
        case micIgnoreBundleIDs, openMicCapMinutes, pauseOnMedia, focusLengths
        case compactSessions, standingLeadMinutes, extendWorkMinutes, lunchReminderMinutes
        case equipment, customEquipment, disabledExerciseIDs, exerciseCustomizations
        case selectedCalendarIDs, calendarAccessRequested
        case longMeetingMinutes, backToBackMinutes, standingRules, ignoreAllDay
        case meetingWarningHours, meetingWarningLoadPercent
        case meetingCountDetectedCalls, meetingMinimumCallMinutes
        case checkInMorning, checkInAfterLunch, checkInEndOfDay, prompts, hotkey, lastExportFolder
        case ai, garmin, launchAtLogin, sounds, showDemoData, breathingSound
        case hasCompletedOnboarding, breakHotkey
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        let storedHours = (try? c.decode([DayHoursSetting].self, forKey: .dayHours)) ?? d.dayHours
        // Always show seven rows: an older or hand-edited file may be missing a
        // weekday, which would otherwise make that day impossible to edit.
        let defaults = d.dayHours
        dayHours = (1...7).map { weekday in
            storedHours.first { $0.weekday == weekday } ?? defaults[weekday - 1]
        }
        autoStartDay = (try? c.decode(Bool.self, forKey: .autoStartDay)) ?? d.autoStartDay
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
        micIgnoreBundleIDs = (try? c.decode([String].self, forKey: .micIgnoreBundleIDs)) ?? d.micIgnoreBundleIDs
        openMicCapMinutes = (try? c.decode(Int.self, forKey: .openMicCapMinutes)) ?? d.openMicCapMinutes
        pauseOnMedia = (try? c.decode(Bool.self, forKey: .pauseOnMedia)) ?? d.pauseOnMedia
        focusLengths = (try? c.decode([Int].self, forKey: .focusLengths)) ?? d.focusLengths
        compactSessions = (try? c.decode(Bool.self, forKey: .compactSessions)) ?? d.compactSessions
        standingLeadMinutes = (try? c.decode(Int.self, forKey: .standingLeadMinutes)) ?? d.standingLeadMinutes
        extendWorkMinutes = (try? c.decode(Int.self, forKey: .extendWorkMinutes)) ?? d.extendWorkMinutes
        lunchReminderMinutes = (try? c.decode(Int.self, forKey: .lunchReminderMinutes)) ?? d.lunchReminderMinutes
        equipment = (try? c.decode([Equipment].self, forKey: .equipment)) ?? d.equipment
        customEquipment = (try? c.decode([CustomEquipment].self, forKey: .customEquipment)) ?? d.customEquipment
        disabledExerciseIDs = (try? c.decode([String].self, forKey: .disabledExerciseIDs)) ?? d.disabledExerciseIDs
        exerciseCustomizations = (try? c.decode([String: ExerciseCustomization].self,
                                                forKey: .exerciseCustomizations)) ?? d.exerciseCustomizations
        selectedCalendarIDs = (try? c.decode([String].self, forKey: .selectedCalendarIDs)) ?? d.selectedCalendarIDs
        calendarAccessRequested = (try? c.decode(Bool.self, forKey: .calendarAccessRequested)) ?? d.calendarAccessRequested
        longMeetingMinutes = (try? c.decode(Int.self, forKey: .longMeetingMinutes)) ?? d.longMeetingMinutes
        backToBackMinutes = (try? c.decode(Int.self, forKey: .backToBackMinutes)) ?? d.backToBackMinutes
        standingRules = (try? c.decode([StandingRule].self, forKey: .standingRules)) ?? d.standingRules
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
        launchAtLogin = (try? c.decode(Bool.self, forKey: .launchAtLogin)) ?? d.launchAtLogin
        sounds = (try? c.decode(Bool.self, forKey: .sounds)) ?? d.sounds
        showDemoData = (try? c.decode(Bool.self, forKey: .showDemoData)) ?? d.showDemoData
        breathingSound = (try? c.decode(Bool.self, forKey: .breathingSound)) ?? d.breathingSound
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
        s.baseURL = (try? c.decode(String.self, forKey: DynamicKey("baseURL"))) ?? d.baseURL
        s.shareJournalText = (try? c.decode(Bool.self, forKey: DynamicKey("shareJournalText"))) ?? d.shareJournalText
        s.shareCalendarTitles = (try? c.decode(Bool.self, forKey: DynamicKey("shareCalendarTitles"))) ?? d.shareCalendarTitles
        s.weeklyInsights = (try? c.decode(Bool.self, forKey: DynamicKey("weeklyInsights"))) ?? d.weeklyInsights
        s.reflectionParagraph = (try? c.decode(Bool.self, forKey: DynamicKey("reflectionParagraph"))) ?? d.reflectionParagraph
        s.customModel = (try? c.decode(String.self, forKey: DynamicKey("customModel"))) ?? d.customModel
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
