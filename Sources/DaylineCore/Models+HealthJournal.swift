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

    /// Every built-in word for this quadrant, across its four tiles.
    public var words: [String] { MoodVocabulary.quadrantWords(self) }

    /// "Focused, Weary · Energized · focused", or just the quadrant name when
    /// the check-in carries no word of its own.
    public func title(words: [String]) -> String {
        words.isEmpty ? name : "\(words.joined(separator: ", ")) · \(name)"
    }

    /// The same for a single label that may already be the quadrant's short
    /// name, which is what a check-in without a word falls back to.
    public func title(word: String?) -> String {
        guard let word, !word.isEmpty, word != shortName else { return name }
        return "\(word) · \(name)"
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

// MARK: - Mood words and drivers

/// What the person says is shaping the mood. A short fixed list, so that days
/// can be compared; the free note carries everything else.
public enum MoodDriver: String, Codable, CaseIterable, Identifiable, Sendable {
    case sleep, workload, people, health, exercise, food, home, weather

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .sleep: return "Sleep"
        case .workload: return "Workload"
        case .people: return "People"
        case .health: return "Health"
        case .exercise: return "Exercise"
        case .food: return "Food"
        case .home: return "Home"
        case .weather: return "Weather"
        }
    }

    /// No repeats, in the fixed order of the list, so two check-ins with the
    /// same drivers compare equal whatever order they were tapped in.
    public static func normalized(_ drivers: [MoodDriver]) -> [MoodDriver] {
        allCases.filter(drivers.contains)
    }
}

public enum MoodVocabulary {
    public static let maxWords = 3
    public static let maxWordLength = 24
    /// How many of the person's own words a quadrant offers as chips.
    public static let maxCustomSuggestions = 6

    /// Rows are energy 4 (top) to 1, columns pleasantness 1 to 4, the same
    /// way the grid is drawn. Each tile has its own words: energy 4 with
    /// pleasantness 1 is not the same feeling as energy 3 with pleasantness 2,
    /// though both sit in "Tense · wired".
    private static let tiles: [[[String]]] = [
        [["Overwhelmed", "Stressed", "Panicked", "Furious"],
         ["Wired", "Frustrated", "Agitated", "Pressured"],
         ["Motivated", "Sharp", "Energetic", "Determined"],
         ["Driven", "Excited", "Inspired", "Elated"]],
        [["Anxious", "Irritated", "Worried", "Angry"],
         ["Tense", "Restless", "Uneasy", "On edge"],
         ["Focused", "Engaged", "Curious", "Productive"],
         ["Upbeat", "Happy", "Confident", "Proud"]],
        [["Sad", "Discouraged", "Disappointed", "Lonely"],
         ["Flat", "Foggy", "Detached", "Bored"],
         ["Calm", "Steady", "Settled", "At ease"],
         ["Content", "Grateful", "Peaceful", "Fulfilled"]],
        [["Exhausted", "Burned out", "Hopeless", "Miserable"],
         ["Drained", "Tired", "Sluggish", "Weary"],
         ["Mellow", "Quiet", "Unhurried", "Sleepy"],
         ["Relaxed", "Rested", "Serene", "Cozy"]],
    ]

    public static func tileWords(energy: Int, mood: Int) -> [String] {
        tiles[4 - max(1, min(4, energy))][max(1, min(4, mood)) - 1]
    }

    private static func tilePoints(_ quadrant: MoodQuadrant) -> [(energy: Int, mood: Int)] {
        var points: [(energy: Int, mood: Int)] = []
        for energy in stride(from: 4, through: 1, by: -1) {
            for mood in 1...4 where MoodQuadrant.quadrant(energy: energy, mood: mood) == quadrant {
                points.append((energy, mood))
            }
        }
        return points
    }

    public static func quadrantWords(_ quadrant: MoodQuadrant) -> [String] {
        tilePoints(quadrant).flatMap { tileWords(energy: $0.energy, mood: $0.mood) }
    }

    public static let allWords: [String] = MoodQuadrant.allCases.flatMap(quadrantWords)

    /// The words that may leave the Mac. A word the person typed is free text,
    /// like the check-in note, and stays local.
    public static func shareable(_ words: [String]) -> [String] {
        let builtIn = Set(allWords.map(key))
        return words.filter { builtIn.contains(key($0)) }
    }

    private static func key(_ word: String) -> String {
        word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// A typed word made fit to store: trimmed, single-spaced, capped, first
    /// letter upper-cased, and spelled like the built-in or earlier word it
    /// matches so "focused" and "Focused" stay one word in the summaries.
    public static func clean(_ raw: String, known: [String] = []) -> String? {
        let collapsed = raw.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
        let capped = String(collapsed.prefix(maxWordLength)).trimmingCharacters(in: .whitespaces)
        guard !capped.isEmpty else { return nil }
        if let match = (allWords + known).first(where: { key($0) == key(capped) }) { return match }
        return capped.prefix(1).uppercased() + capped.dropFirst()
    }

    /// No blanks, no repeats, at most `maxWords`.
    public static func normalized(_ words: [String]) -> [String] {
        var out: [String] = []
        for raw in words {
            guard let word = clean(raw, known: out), !out.contains(where: { key($0) == key(word) }) else { continue }
            out.append(word)
            if out.count == maxWords { break }
        }
        return out
    }

    public struct Suggestions: Equatable, Sendable {
        /// Shown at once: the tile's own words, the person's own words for
        /// this quadrant, and anything already picked.
        public var primary: [String]
        /// The rest of the quadrant, nearest tiles first, behind "More".
        public var more: [String]
    }

    /// The words to offer for a tile. `history` puts the person's most-used
    /// words first and brings back the ones they typed themselves.
    public static func suggestions(energy: Int, mood: Int, history: [CheckIn] = [],
                                   selected: [String] = []) -> Suggestions {
        let quadrant = MoodQuadrant.quadrant(energy: energy, mood: mood)
        var uses: [String: Int] = [:]
        var customUses: [String: Int] = [:]
        var customSpelling: [String: String] = [:]
        let builtIn = Set(quadrantWords(quadrant).map(key))
        for checkIn in history {
            for word in checkIn.words {
                let k = key(word)
                uses[k, default: 0] += 1
                if checkIn.quadrant == quadrant, !builtIn.contains(k) {
                    customUses[k, default: 0] += 1
                    customSpelling[k] = customSpelling[k] ?? word
                }
            }
        }
        func byUse(_ words: [String]) -> [String] {
            // Stable: words never used keep the order they are written in.
            words.enumerated().sorted {
                let a = uses[key($0.element)] ?? 0, b = uses[key($1.element)] ?? 0
                return a != b ? a > b : $0.offset < $1.offset
            }.map(\.element)
        }
        let own = customUses.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(maxCustomSuggestions).compactMap { customSpelling[$0.key] }

        var primary = byUse(tileWords(energy: energy, mood: mood)) + own
        var seen = Set(primary.map(key))
        var more: [String] = []
        let others = tilePoints(quadrant)
            .filter { $0.energy != energy || $0.mood != mood }
            .sorted { abs($0.energy - energy) + abs($0.mood - mood) < abs($1.energy - energy) + abs($1.mood - mood) }
        for point in others {
            for word in byUse(tileWords(energy: point.energy, mood: point.mood)) where seen.insert(key(word)).inserted {
                more.append(word)
            }
        }
        // A picked word never disappears when the list changes under it.
        for word in selected where !primary.contains(where: { key($0) == key(word) }) {
            more.removeAll { key($0) == key(word) }
            primary.append(word)
            seen.insert(key(word))
        }
        return Suggestions(primary: primary, more: more)
    }

    /// "focused", "focused and weary", "focused, weary and calm".
    public static func phrase(_ words: [String]) -> String {
        let lower = words.map { $0.lowercased() }
        guard lower.count > 1 else { return lower.first ?? "" }
        return lower.dropLast().joined(separator: ", ") + " and " + (lower.last ?? "")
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
    /// The first of `words`, or empty. Kept in the file so a build from before
    /// several words were allowed still reads a check-in written by this one.
    public var word: String
    /// Up to `MoodVocabulary.maxWords` words, in the order they were picked.
    /// Empty is a complete check-in: the square alone says enough.
    public var words: [String]
    /// What the person named as shaping the mood. Optional.
    public var drivers: [MoodDriver]
    public var note: String
    public var source: CheckInSource
    /// The local day this was recorded on, fixed when it is written. Deriving
    /// it from `at` would move an evening check-in to the next day as soon as
    /// the Mac travels east.
    public var dayKey: String

    public init(id: String = IDGen.make("checkin"), at: Date, energy: Int, mood: Int,
                word: String = "", words: [String]? = nil, note: String = "",
                drivers: [MoodDriver] = [], source: CheckInSource,
                dayKey: String? = nil) {
        self.dayKey = dayKey ?? DayKey.make(at)
        self.id = id
        self.at = at
        self.energy = max(1, min(4, energy))
        self.mood = max(1, min(4, mood))
        self.quadrant = MoodQuadrant.quadrant(energy: self.energy, mood: self.mood)
        self.words = MoodVocabulary.normalized(words ?? [word])
        self.word = self.words.first ?? ""
        self.drivers = MoodDriver.normalized(drivers)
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
        // Records from before several words were allowed have only `word`.
        let single = (try? c.decode(String.self, forKey: .word)) ?? ""
        words = MoodVocabulary.normalized((try? c.decode([String].self, forKey: .words)) ?? [single])
        word = words.first ?? ""
        // A driver this build does not know is dropped, not the check-in.
        drivers = MoodDriver.normalized(((try? c.decode([String].self, forKey: .drivers)) ?? [])
            .compactMap(MoodDriver.init(rawValue:)))
        note = (try? c.decode(String.self, forKey: .note)) ?? ""
        source = (try? c.decode(CheckInSource.self, forKey: .source)) ?? .morning
        // Records from before the key was stored take the zone they are first
        // loaded in, and keep it from then on.
        dayKey = (try? c.decode(String.self, forKey: .dayKey)) ?? DayKey.make(at)
    }

    /// What to show for this check-in in one or two words: its own words, or
    /// the quadrant's short name when none was picked.
    public var label: String {
        words.isEmpty ? quadrant.shortName : words.joined(separator: ", ")
    }

    /// The words with the quadrant name, without repeating the quadrant when
    /// there is no word.
    public var title: String { quadrant.title(words: words) }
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
