import Foundation

// MARK: - Health

public struct HealthSample: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var at: Date
    public var stress: Int?
    public var bodyBattery: Int?
    public var steps: Int?
    public var heartRate: Int?

    public init(id: String = IDGen.make("hs"), at: Date, stress: Int? = nil,
                bodyBattery: Int? = nil, steps: Int? = nil, heartRate: Int? = nil) {
        self.id = id
        self.at = at
        self.stress = stress
        self.bodyBattery = bodyBattery
        self.steps = steps
        self.heartRate = heartRate
    }
}

public struct DailyHealth: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var dayKey: String
    public var sleepScore: Int?
    public var sleepMinutes: Int?
    public var hrvStatus: String?
    public var bodyBatteryWake: Int?
    public var restingHeartRate: Int?
    public var stressAverage: Int?
    public var bodyBatteryEnd: Int?
    /// The day's total, not one interval's count.
    public var steps: Int?

    public init(id: String = IDGen.make("dh"), dayKey: String, sleepScore: Int? = nil,
                sleepMinutes: Int? = nil, hrvStatus: String? = nil,
                bodyBatteryWake: Int? = nil, restingHeartRate: Int? = nil,
                stressAverage: Int? = nil, bodyBatteryEnd: Int? = nil,
                steps: Int? = nil) {
        self.id = id
        self.dayKey = dayKey
        self.sleepScore = sleepScore
        self.sleepMinutes = sleepMinutes
        self.hrvStatus = hrvStatus
        self.bodyBatteryWake = bodyBatteryWake
        self.restingHeartRate = restingHeartRate
        self.stressAverage = stressAverage
        self.bodyBatteryEnd = bodyBatteryEnd
        self.steps = steps
    }
}

public struct HealthSnapshot: Codable, Equatable, Sendable {
    public var stress: Int?
    public var bodyBattery: Int?
    public var steps: Int?
    public var heartRate: Int?
    public var sleepScore: Int?
    public var sleepMinutes: Int?
    public var hrvStatus: String?
    public var bodyBatteryWake: Int?
    public var lastSyncedAt: Date?
    public var lastDeviceSync: String?
    public var warnings: [String]
    public var isOffline: Bool

    public init(stress: Int? = nil, bodyBattery: Int? = nil, steps: Int? = nil,
                heartRate: Int? = nil, sleepScore: Int? = nil, sleepMinutes: Int? = nil,
                hrvStatus: String? = nil, bodyBatteryWake: Int? = nil,
                lastSyncedAt: Date? = nil, lastDeviceSync: String? = nil,
                warnings: [String] = [], isOffline: Bool = true) {
        self.stress = stress
        self.bodyBattery = bodyBattery
        self.steps = steps
        self.heartRate = heartRate
        self.sleepScore = sleepScore
        self.sleepMinutes = sleepMinutes
        self.hrvStatus = hrvStatus
        self.bodyBatteryWake = bodyBatteryWake
        self.lastSyncedAt = lastSyncedAt
        self.lastDeviceSync = lastDeviceSync
        self.warnings = warnings
        self.isOffline = isOffline
    }
}

// MARK: - Mood

public enum MoodQuadrant: String, Codable, CaseIterable, Identifiable, Sendable {
    case tenseWired = "tense"
    case energizedFocused = "energized"
    case drainedFlat = "drained"
    case calmContent = "calm"

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .tenseWired: return "Tense · wired"
        case .energizedFocused: return "Energized · focused"
        case .drainedFlat: return "Drained · flat"
        case .calmContent: return "Calm · content"
        }
    }

    public var shortName: String {
        switch self {
        case .tenseWired: return "Tense"
        case .energizedFocused: return "Energized"
        case .drainedFlat: return "Drained"
        case .calmContent: return "Calm"
        }
    }

    public var words: [String] {
        switch self {
        case .tenseWired: return ["Tense", "Wired", "Anxious", "Irritated", "Frustrated", "Overwhelmed"]
        case .energizedFocused: return ["Focused", "Upbeat", "Sharp", "Motivated", "Driven", "Engaged"]
        case .drainedFlat: return ["Drained", "Flat", "Foggy", "Weary", "Sluggish", "Detached"]
        case .calmContent: return ["Calm", "Content", "Steady", "Settled", "Relaxed", "At ease"]
        }
    }

    public static func quadrant(energy: Int, mood: Int) -> MoodQuadrant {
        switch (energy >= 3, mood >= 3) {
        case (true, true): return .energizedFocused
        case (true, false): return .tenseWired
        case (false, true): return .calmContent
        case (false, false): return .drainedFlat
        }
    }

    /// Closeness to a corner of the grid, 1...3. Used to fade heat-map cells.
    public static func intensity(energy: Int, mood: Int) -> Double {
        abs(Double(energy) - 2.5) + abs(Double(mood) - 2.5)
    }
}

public enum CheckInSource: String, Codable, Sendable {
    case morning, afterLunch, reflection, manual
}

public struct CheckIn: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var at: Date
    public var energy: Int
    public var mood: Int
    public var quadrant: MoodQuadrant
    public var word: String
    public var note: String
    public var source: CheckInSource
    /// The local day this was recorded on, fixed when it is written. Deriving
    /// it from `at` would move an evening check-in to the next day as soon as
    /// the Mac travels east.
    public var dayKey: String

    public init(id: String = IDGen.make("checkin"), at: Date, energy: Int, mood: Int,
                word: String, note: String = "", source: CheckInSource,
                dayKey: String? = nil) {
        self.dayKey = dayKey ?? DayKey.make(at)
        self.id = id
        self.at = at
        self.energy = max(1, min(4, energy))
        self.mood = max(1, min(4, mood))
        self.quadrant = MoodQuadrant.quadrant(energy: self.energy, mood: self.mood)
        self.word = word
        self.note = note
        self.source = source
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        at = try c.decode(Date.self, forKey: .at)
        // A hand-edited or future value must not drop the note and word too.
        energy = max(1, min(4, (try? c.decode(Int.self, forKey: .energy)) ?? 2))
        mood = max(1, min(4, (try? c.decode(Int.self, forKey: .mood)) ?? 2))
        quadrant = MoodQuadrant.quadrant(energy: energy, mood: mood)
        word = (try? c.decode(String.self, forKey: .word)) ?? ""
        note = (try? c.decode(String.self, forKey: .note)) ?? ""
        source = (try? c.decode(CheckInSource.self, forKey: .source)) ?? .morning
        // Records from before the key was stored take the zone they are first
        // loaded in, and keep it from then on.
        dayKey = (try? c.decode(String.self, forKey: .dayKey)) ?? DayKey.make(at)
    }
}

// MARK: - Journal

public enum JournalKind: String, Codable, Sendable {
    case free, reflection
}

public struct PromptAnswer: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var prompt: String
    public var answer: String

    public init(id: String = IDGen.make("answer"), prompt: String, answer: String) {
        self.id = id
        self.prompt = prompt
        self.answer = answer
    }
}

/// A snapshot of the day around a journal entry, captured at write time.
public struct EntryContext: Codable, Hashable, Sendable {
    public var stress: Int?
    public var bodyBattery: Int?
    public var breaksToday: Int
    public var standingMinutes: Int
    public var meetingHours: Double
    public var lastMeetingTitle: String?
    public var lastMeetingMinutes: Int?
    public var nextMeetingTitle: String?
    public var nextMeetingMinutes: Int?
    public var note: String?

    public init(stress: Int? = nil, bodyBattery: Int? = nil, breaksToday: Int = 0,
                standingMinutes: Int = 0, meetingHours: Double = 0,
                lastMeetingTitle: String? = nil, lastMeetingMinutes: Int? = nil,
                nextMeetingTitle: String? = nil, nextMeetingMinutes: Int? = nil,
                note: String? = nil) {
        self.stress = stress
        self.bodyBattery = bodyBattery
        self.breaksToday = breaksToday
        self.standingMinutes = standingMinutes
        self.meetingHours = meetingHours
        self.lastMeetingTitle = lastMeetingTitle
        self.lastMeetingMinutes = lastMeetingMinutes
        self.nextMeetingTitle = nextMeetingTitle
        self.nextMeetingMinutes = nextMeetingMinutes
        self.note = note
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stress = try? c.decode(Int.self, forKey: .stress)
        bodyBattery = try? c.decode(Int.self, forKey: .bodyBattery)
        breaksToday = (try? c.decode(Int.self, forKey: .breaksToday)) ?? 0
        standingMinutes = (try? c.decode(Int.self, forKey: .standingMinutes)) ?? 0
        meetingHours = (try? c.decode(Double.self, forKey: .meetingHours)) ?? 0
        lastMeetingTitle = try? c.decode(String.self, forKey: .lastMeetingTitle)
        lastMeetingMinutes = try? c.decode(Int.self, forKey: .lastMeetingMinutes)
        nextMeetingTitle = try? c.decode(String.self, forKey: .nextMeetingTitle)
        nextMeetingMinutes = try? c.decode(Int.self, forKey: .nextMeetingMinutes)
        note = try? c.decode(String.self, forKey: .note)
    }
}

public struct JournalEntry: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var at: Date
    public var kind: JournalKind
    public var text: String
    public var promptAnswers: [PromptAnswer]
    public var checkInID: String?
    public var context: EntryContext
    public var tags: [String]
    /// The model's paragraph about the day, for a reflection, when the user
    /// switched that on. Written by the model, never sent back to it.
    public var aiParagraph: String?
    /// The local day this was written on, fixed at write time. See `CheckIn`.
    public var dayKey: String

    public init(id: String = IDGen.make("entry"), at: Date, kind: JournalKind, text: String,
                promptAnswers: [PromptAnswer] = [], checkInID: String? = nil,
                context: EntryContext = EntryContext(), tags: [String] = [],
                aiParagraph: String? = nil, dayKey: String? = nil) {
        self.aiParagraph = aiParagraph
        self.dayKey = dayKey ?? DayKey.make(at)
        self.id = id
        self.at = at
        self.kind = kind
        self.text = text
        self.promptAnswers = promptAnswers
        self.checkInID = checkInID
        self.context = context
        self.tags = tags
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        at = (try? c.decode(Date.self, forKey: .at)) ?? Date()
        kind = (try? c.decode(JournalKind.self, forKey: .kind)) ?? .free
        text = (try? c.decode(String.self, forKey: .text)) ?? ""
        promptAnswers = (try? c.decode([PromptAnswer].self, forKey: .promptAnswers)) ?? []
        checkInID = try? c.decode(String.self, forKey: .checkInID)
        context = (try? c.decode(EntryContext.self, forKey: .context)) ?? EntryContext()
        tags = (try? c.decode([String].self, forKey: .tags)) ?? []
        aiParagraph = try? c.decode(String.self, forKey: .aiParagraph)
        dayKey = (try? c.decode(String.self, forKey: .dayKey)) ?? DayKey.make(at)
    }
}
