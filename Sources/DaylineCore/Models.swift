import Foundation

// MARK: - Break catalog

public enum BreakKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case boxBreathing
    case squats
    case standUpStretch
    case standingBlock
    case walkingPad
    case matMobility
    case balanceBoard
    case gripSets
    case lunch
    /// An activity on equipment the user added. Its name lives on the exercise.
    case custom
    /// Away from the desk and the screen. Added after the first release: an
    /// older build reads them as `.custom` and still credits the minutes.
    case outdoorWalk
    case eyeRest
    case water

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .boxBreathing: return "Box breathing"
        case .squats: return "Squats"
        case .standUpStretch: return "Stand-up stretch"
        case .standingBlock: return "Standing block"
        case .walkingPad: return "Walking-pad session"
        case .matMobility: return "Mat mobility"
        case .balanceBoard: return "Balance board"
        case .gripSets: return "Grip sets"
        case .lunch: return "Lunch away from desk"
        case .custom: return "Activity"
        case .outdoorWalk: return "Walk outside"
        case .eyeRest: return "Eye rest"
        case .water: return "Water refill"
        }
    }

    public var shortTitle: String {
        switch self {
        case .boxBreathing: return "Breathe"
        case .squats: return "Squats"
        case .standUpStretch: return "Stretch"
        case .standingBlock: return "Stand"
        case .walkingPad: return "Walk"
        case .matMobility: return "Mat"
        case .balanceBoard: return "Balance"
        case .gripSets: return "Grips"
        case .lunch: return "Lunch"
        case .custom: return "Activity"
        case .outdoorWalk: return "Outside"
        case .eyeRest: return "Eyes"
        case .water: return "Water"
        }
    }

    public var equipment: EquipmentKind? {
        switch self {
        case .boxBreathing, .squats, .standUpStretch, .lunch, .custom, .outdoorWalk, .eyeRest,
             .water:
            return nil
        case .standingBlock: return .standingDesk
        case .walkingPad: return .walkingPad
        case .matMobility: return .pranaMat
        case .balanceBoard: return .balanceBoard
        case .gripSets: return .handGrips
        }
    }

    public var defaultMinutes: Int {
        switch self {
        case .boxBreathing: return 3
        case .squats: return 2
        case .standUpStretch: return 2
        case .standingBlock: return 30
        case .walkingPad: return 15
        case .matMobility: return 7
        case .balanceBoard: return 5
        case .gripSets: return 2
        case .lunch: return 30
        case .custom: return 10
        case .outdoorWalk: return 10
        case .eyeRest: return 2
        case .water: return 3
        }
    }

    public var symbol: String {
        switch self {
        case .boxBreathing: return "square.dashed"
        case .squats: return "figure.strengthtraining.functional"
        case .standUpStretch: return "figure.flexibility"
        case .standingBlock: return "figure.stand"
        case .walkingPad: return "figure.walk"
        case .matMobility: return "figure.yoga"
        case .balanceBoard: return "figure.surfing"
        case .gripSets: return "hand.raised.fill"
        case .lunch: return "fork.knife"
        case .custom: return "figure.mixed.cardio"
        case .outdoorWalk: return "sun.max"
        case .eyeRest: return "eye"
        case .water: return "drop"
        }
    }

    public var countsAsBreak: Bool {
        switch self {
        case .lunch, .standingBlock: return false
        default: return true
        }
    }

    /// A session of this kind is a work mode — standing, walking, lunch or a
    /// custom desk activity — rather than a break from work. The UI uses this
    /// so a standing block never reads as "in a break". Metrics still use
    /// `countsAsBreak`, which is a separate question.
    public var isBreakSession: Bool {
        switch self {
        case .standingBlock, .walkingPad, .lunch, .custom, .outdoorWalk, .balanceBoard: return false
        default: return true
        }
    }

    /// Lunch and a walk outside happen away from the Mac, so the session
    /// stays in the menu bar and the end is "I'm back".
    public var isAwayFromMac: Bool { self == .lunch || self == .outdoorWalk }

    /// The state label while a session of this kind runs.
    public var sessionLabel: String {
        switch self {
        case .standingBlock, .balanceBoard: return "Standing"
        case .walkingPad: return "Walking"
        case .lunch: return "At lunch"
        case .custom: return "In an activity"
        case .outdoorWalk: return "Out for a walk"
        default: return "In a break"
        }
    }

    /// One line under the state label, so a work mode says it is still work.
    public var sessionNote: String {
        switch self {
        case .standingBlock, .balanceBoard: return "Still working. Sit down when you're done."
        case .walkingPad: return "Still working at an easy pace."
        case .lunch, .outdoorWalk: return "Away from the Mac. Come back when you're done."
        case .custom: return "Still working if you are. End it when you're done."
        default: return "Guided session in progress."
        }
    }
}

public enum EquipmentKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case standingDesk
    case walkingPad
    case pranaMat
    case balanceBoard
    case handGrips

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .standingDesk: return "Standing desk"
        case .walkingPad: return "Walking pad"
        case .pranaMat: return "Prana mat"
        case .balanceBoard: return "Balance board"
        case .handGrips: return "Hand grips"
        }
    }

    public var defaultNote: String {
        switch self {
        case .standingDesk: return "Standing blocks, 30 min with a sit-down cue"
        case .walkingPad: return "Walking sessions, 15–30 min"
        case .pranaMat: return "Mobility sequences, 5–10 min"
        case .balanceBoard: return "Standing on the board while you work"
        case .handGrips: return "Sets with rest timer, 2–3 min"
        }
    }

    public var breakKind: BreakKind {
        switch self {
        case .standingDesk: return .standingBlock
        case .walkingPad: return .walkingPad
        case .pranaMat: return .matMobility
        case .balanceBoard: return .balanceBoard
        case .handGrips: return .gripSets
        }
    }
}

public struct Equipment: Codable, Identifiable, Hashable, Sendable {
    public var id: EquipmentKind
    public var enabled: Bool
    public var note: String
    /// The user's own name for it. nil, or blank, shows the built-in title.
    /// Optional, so a settings file from before renaming still decodes.
    public var name: String?

    public init(_ id: EquipmentKind, enabled: Bool = true, note: String? = nil, name: String? = nil) {
        self.id = id
        self.enabled = enabled
        self.note = note ?? id.defaultNote
        self.name = name
    }

    public var displayName: String {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? id.title : trimmed
    }

    public static var defaults: [Equipment] {
        EquipmentKind.allCases.map { Equipment($0, enabled: true) }
    }
}

/// Equipment the user added themselves. Each item brings one timed activity.
public struct CustomEquipment: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var enabled: Bool
    /// Length of a session on it.
    public var minutes: Int
    /// Whether a session counts in full toward the moved-minutes goal.
    public var countsAsStanding: Bool
    /// What to do, one step per card. Empty means a plain countdown.
    public var steps: [String]
    /// 1 light, 2 moderate, 3 strong. Strong is held back on a low-energy day.
    public var intensity: Int

    public init(id: String = IDGen.make("equipment"), name: String, enabled: Bool = true,
                minutes: Int = 10, countsAsStanding: Bool = false, steps: [String] = [],
                intensity: Int = 2) {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.minutes = max(1, minutes)
        self.countsAsStanding = countsAsStanding
        self.steps = Self.cleaned(steps)
        self.intensity = max(1, min(3, intensity))
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, enabled, minutes, countsAsStanding, steps, intensity
    }

    /// How many steps a session shows, and how long one may be.
    public static let maxSteps = 12
    public static let maxStepLength = 80

    /// Blank lines dropped, long lines cut, and no more cards than fit a session.
    public static func cleaned(_ steps: [String]) -> [String] {
        steps.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(maxSteps)
            .map { String($0.prefix(maxStepLength)) }
    }

    /// The steps as the text a person edits: one per line.
    public var stepsText: String { steps.joined(separator: "\n") }

    public static func steps(fromText text: String) -> [String] {
        cleaned(text.components(separatedBy: .newlines))
    }

    /// Property defaults do not apply to missing keys, and a zero from a
    /// hand-edited file would otherwise produce a zero-length activity.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = CustomEquipment(name: "Activity")
        self.init(id: (try? c.decode(String.self, forKey: .id)) ?? fallback.id,
                  name: (try? c.decode(String.self, forKey: .name)) ?? fallback.name,
                  enabled: (try? c.decode(Bool.self, forKey: .enabled)) ?? fallback.enabled,
                  minutes: (try? c.decode(Int.self, forKey: .minutes)) ?? fallback.minutes,
                  countsAsStanding: (try? c.decode(Bool.self, forKey: .countsAsStanding)) ?? fallback.countsAsStanding,
                  steps: (try? c.decode([String].self, forKey: .steps)) ?? fallback.steps,
                  intensity: (try? c.decode(Int.self, forKey: .intensity)) ?? fallback.intensity)
    }

    /// From this length on, an activity is a block of time.
    public static let blockMinutes = 15

    /// The id of the activity this equipment contributes to the exercise list.
    public var exerciseID: String { "custom-" + id }

    /// The exercise of the activity this equipment brings with it.
    public var exercise: ExerciseDef { ActivityMigration.activity(for: self).exercise }
}

// MARK: - Guidance

public enum GuidanceType: String, Codable, Sendable {
    case breathingSquare
    case repCounter
    case stepCards
    case countdown
    case poseSequence
    case intervalTimer
    case setsReps
    case lunchTimer
}

/// The four-count rhythm of a breathing exercise. Seconds per phase.
public struct BreathPattern: Codable, Hashable, Sendable {
    public var inhale: Int
    public var hold: Int
    public var exhale: Int
    public var holdAfterExhale: Int

    public init(inhale: Int = 4, hold: Int = 4, exhale: Int = 4,
                holdAfterExhale: Int = 4) {
        self.inhale = max(1, inhale)
        self.hold = max(1, hold)
        self.exhale = max(1, exhale)
        self.holdAfterExhale = max(1, holdAfterExhale)
    }

    private enum CodingKeys: String, CodingKey {
        case inhale, hold, exhale, holdAfterExhale
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = BreathPattern.box
        self.init(inhale: (try? c.decode(Int.self, forKey: .inhale)) ?? fallback.inhale,
                  hold: (try? c.decode(Int.self, forKey: .hold)) ?? fallback.hold,
                  exhale: (try? c.decode(Int.self, forKey: .exhale)) ?? fallback.exhale,
                  holdAfterExhale: (try? c.decode(Int.self, forKey: .holdAfterExhale)) ?? fallback.holdAfterExhale)
    }

    public static let box = BreathPattern()

    public var cycle: Int { inhale + hold + exhale + holdAfterExhale }

    public var phases: [(name: String, seconds: Int)] {
        [("Breathe in", inhale), ("Hold", hold), ("Breathe out", exhale), ("Hold", holdAfterExhale)]
    }
}

/// Where one instant of a breathing cycle sits: which phase, how much of it is
/// left, and how far around the square the dot has travelled. Every phase owns
/// exactly one quarter of the path, so uneven rhythms still turn the corner
/// when the phase changes instead of switching halfway along a side.
public struct BreathMoment: Equatable, Sendable {
    public var phaseIndex: Int
    public var phaseName: String
    public var secondsLeft: Int
    /// 0 at the top-left corner, 1 back at the top-left after one full cycle.
    public var progress: Double

    public init(elapsed: TimeInterval, pattern: BreathPattern) {
        let phases = pattern.phases
        let cycleLength = Double(max(1, pattern.cycle))
        let position = max(0, elapsed).truncatingRemainder(dividingBy: cycleLength)

        var index = phases.count - 1
        var phaseStart = 0.0
        for (candidate, phase) in phases.enumerated() {
            let phaseEnd = phaseStart + Double(max(1, phase.seconds))
            if position < phaseEnd {
                index = candidate
                break
            }
            phaseStart = phaseEnd
        }
        let duration = Double(max(1, phases[index].seconds))
        let within = max(0, min(duration, position - phaseStart))

        self.phaseIndex = index
        self.phaseName = phases[index].name
        self.secondsLeft = max(1, Int(ceil(duration - within)))
        self.progress = (Double(index) + within / duration) / Double(phases.count)
    }
}

/// Work/rest rounds for an interval exercise.
public struct IntervalPattern: Codable, Hashable, Sendable {
    public var work: Int
    public var rest: Int
    public var rounds: Int

    public init(work: Int = 40, rest: Int = 20, rounds: Int = 5) {
        self.work = max(1, work)
        self.rest = max(1, rest)
        self.rounds = max(1, rounds)
    }

    private enum CodingKeys: String, CodingKey { case work, rest, rounds }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = IntervalPattern.balance
        self.init(work: (try? c.decode(Int.self, forKey: .work)) ?? fallback.work,
                  rest: (try? c.decode(Int.self, forKey: .rest)) ?? fallback.rest,
                  rounds: (try? c.decode(Int.self, forKey: .rounds)) ?? fallback.rounds)
    }

    public static let balance = IntervalPattern()

    public var cycle: Int { work + rest }
}

/// Where one instant sits inside a work/rest interval. Work and the cycle are
/// at least one second, so a zero or negative pattern cannot divide by zero
/// or trap on `Int(NaN)`.
public struct IntervalPhase: Equatable, Sendable {
    public var isWork: Bool
    public var round: Int
    public var remaining: TimeInterval
    public var progress: Double

    public init(elapsed: TimeInterval, work: Int, rest: Int, rounds: Int) {
        let workSeconds = max(1, Double(work))
        let restSeconds = max(0, Double(rest))
        let cycle = max(1, workSeconds + restSeconds)
        let safeElapsed = max(0, elapsed)
        let inCycle = safeElapsed.truncatingRemainder(dividingBy: cycle)
        let working = inCycle < workSeconds
        let roundCount = max(1, rounds)
        self.isWork = working
        self.round = min(roundCount, Int(safeElapsed / cycle) + 1)
        if working {
            self.remaining = workSeconds - inCycle
            self.progress = inCycle / workSeconds
        } else if restSeconds > 0 {
            self.remaining = cycle - inCycle
            self.progress = (inCycle - workSeconds) / restSeconds
        } else {
            self.remaining = 0
            self.progress = 1
        }
    }
}

/// Rest between grip sets, measured in session elapsed time so a pause
/// freezes the countdown with the session timer.
public enum RestCountdown {
    public static func remaining(elapsed: TimeInterval, endsAtElapsed: TimeInterval?) -> TimeInterval {
        guard let endsAtElapsed else { return 0 }
        return max(0, endsAtElapsed - max(0, elapsed))
    }

    public static func finished(elapsed: TimeInterval, endsAtElapsed: TimeInterval?) -> Bool {
        guard let endsAtElapsed else { return false }
        return max(0, elapsed) >= endsAtElapsed
    }
}

/// The soft square behind the breathing cue. Each phase owns one scale:
/// inhale opens it, the first hold keeps it open, exhale closes it, the
/// second hold keeps it closed. Reduce Motion holds a single size.
public enum BreathHalo {
    public static func scale(phaseIndex: Int, within: Double, reduceMotion: Bool) -> Double {
        if reduceMotion { return 0.72 }
        let t = min(1, max(0, within))
        switch phaseIndex {
        case 0: return 0.55 + 0.31 * t
        case 1: return 0.86
        case 2: return 0.86 - 0.31 * t
        default: return 0.55
        }
    }
}

/// One exercise, with optional user adjustments still to be applied. A `nil`
/// field in a customization means "keep the library default".
public struct ExerciseCustomization: Codable, Equatable, Sendable {
    public var minutesLow: Int?
    public var minutesHigh: Int?
    public var targetReps: Int?
    public var inhaleSeconds: Int?
    public var holdSeconds: Int?
    public var exhaleSeconds: Int?
    public var holdAfterExhaleSeconds: Int?
    public var intervalWorkSeconds: Int?
    public var intervalRestSeconds: Int?
    public var intervalRounds: Int?
    public var sets: Int?
    public var restSeconds: Int?
    /// 1 to 3, as on `ExerciseDef`.
    public var intensity: Int?
    /// Replaces the library's steps. nil keeps them.
    public var steps: [String]?

    public init() {}

    public var isEmpty: Bool {
        [minutesLow, minutesHigh, targetReps, inhaleSeconds, holdSeconds, exhaleSeconds,
         holdAfterExhaleSeconds, intervalWorkSeconds, intervalRestSeconds, intervalRounds,
         sets, restSeconds, intensity].allSatisfy { $0 == nil } && steps == nil
    }
}

public struct ExerciseDef: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var kind: BreakKind
    public var name: String
    public var equipment: EquipmentKind?
    public var minutesLow: Int
    public var minutesHigh: Int
    public var intensity: Int          // 1 = light, 2 = moderate, 3 = stronger
    public var steps: [String]
    public var guidance: GuidanceType
    /// Used by the rep counter and grip sessions.
    public var targetReps: Int?
    /// Used by the breathing square.
    public var breath: BreathPattern?
    /// Used by the interval timer.
    public var interval: IntervalPattern?
    /// Used by grip sets.
    public var sets: Int?
    public var restSeconds: Int?

    public init(id: String, kind: BreakKind, name: String, equipment: EquipmentKind? = nil,
                minutesLow: Int, minutesHigh: Int, intensity: Int, steps: [String],
                guidance: GuidanceType, targetReps: Int? = nil,
                breath: BreathPattern? = nil, interval: IntervalPattern? = nil,
                sets: Int? = nil, restSeconds: Int? = nil) {
        self.id = id
        self.kind = kind
        self.name = name
        self.equipment = equipment
        self.minutesLow = minutesLow
        self.minutesHigh = minutesHigh
        self.intensity = intensity
        self.steps = steps
        self.guidance = guidance
        self.targetReps = targetReps
        self.breath = breath
        self.interval = interval
        self.sets = sets
        self.restSeconds = restSeconds
    }

    public func minutes(for gapMinutes: Int) -> Int {
        min(minutesHigh, max(minutesLow, min(gapMinutes, minutesHigh)))
    }

    /// Standing, walking and lunch are blocks of time; everything else is a
    /// short break. The picker separates them so the meeting case comes first.
    public var isBlock: Bool {
        guidance == .countdown || guidance == .lunchTimer
    }

    /// Lengths offered when this activity is started by hand. Blocks step in
    /// quarter hours so a meeting-length block is one click away; shorter
    /// breaks offer their own range plus a little extra.
    public var durationPresets: [Int] {
        let low = max(1, minutesLow)
        let high = max(low, minutesHigh)
        if isBlock {
            return Array(Set([15, 30, 45, 60, 90, low, high])).sorted()
        }
        // Keep the menu short even if an override set a huge range; the
        // custom-minutes sheet covers anything unusual.
        let ceiling = max(low, min(max(high, low + 3), 10))
        return Array(Set([high] + Array(low...ceiling))).sorted()
    }

    /// The break's kind for built-in exercises, the user's own name for custom ones.
    public var displayTitle: String { kind == .custom ? name : kind.title }

    /// Returns a copy with the user's adjustments applied. Values are clamped
    /// so the session can never be zero-length or run backwards.
    public func customized(by customization: ExerciseCustomization?) -> ExerciseDef {
        guard let customization, !customization.isEmpty else { return self }
        var exercise = self
        if let low = customization.minutesLow { exercise.minutesLow = max(1, low) }
        if let high = customization.minutesHigh { exercise.minutesHigh = max(1, high) }
        if exercise.minutesHigh < exercise.minutesLow {
            swap(&exercise.minutesLow, &exercise.minutesHigh)
        }
        if let reps = customization.targetReps { exercise.targetReps = max(1, reps) }
        if let breath = exercise.breath {
            var tuned = breath
            if let seconds = customization.inhaleSeconds { tuned.inhale = max(1, seconds) }
            if let seconds = customization.holdSeconds { tuned.hold = max(1, seconds) }
            if let seconds = customization.exhaleSeconds { tuned.exhale = max(1, seconds) }
            if let seconds = customization.holdAfterExhaleSeconds {
                tuned.holdAfterExhale = max(1, seconds)
            }
            exercise.breath = tuned
        }
        if let interval = exercise.interval {
            var tuned = interval
            if let seconds = customization.intervalWorkSeconds { tuned.work = max(1, seconds) }
            if let seconds = customization.intervalRestSeconds { tuned.rest = max(1, seconds) }
            if let rounds = customization.intervalRounds { tuned.rounds = max(1, rounds) }
            exercise.interval = tuned
        }
        if let sets = customization.sets { exercise.sets = max(1, sets) }
        if let seconds = customization.restSeconds { exercise.restSeconds = max(0, seconds) }
        if let intensity = customization.intensity { exercise.intensity = max(1, min(3, intensity)) }
        // A session with no steps would have nothing to show, so an emptied
        // list falls back to the library's.
        if let steps = customization.steps.map(CustomEquipment.cleaned), !steps.isEmpty {
            exercise.steps = steps
        }
        return exercise
    }
}

/// The exercise library is data, not code: edit this list to add exercises.
public enum ExerciseLibrary {
    public static let all: [ExerciseDef] = [
        ExerciseDef(id: "breathing-box", kind: .boxBreathing, name: "Box breathing",
                    minutesLow: 2, minutesHigh: 4, intensity: 1,
                    steps: ["Inhale 4", "Hold 4", "Exhale 4", "Hold 4"],
                    guidance: .breathingSquare, breath: .box),
        ExerciseDef(id: "squats-10", kind: .squats, name: "Squats",
                    minutesLow: 2, minutesHigh: 2, intensity: 3,
                    steps: ["Feet shoulder-width", "Sit back, chest up", "Two seconds up", "Ten slow reps"],
                    guidance: .repCounter, targetReps: 10),
        ExerciseDef(id: "stretch-neck-shoulders", kind: .standUpStretch, name: "Neck and shoulder release",
                    minutesLow: 2, minutesHigh: 2, intensity: 1,
                    steps: ["Stand tall, shoulders down", "Ear to shoulder, 20 s each side", "Roll shoulders back, 10 times", "Open the chest, 20 s"],
                    guidance: .stepCards),
        ExerciseDef(id: "stretch-hip-flexor", kind: .standUpStretch, name: "Hip flexor stretch",
                    minutesLow: 2, minutesHigh: 3, intensity: 1,
                    steps: ["Step one foot forward", "Tuck the back hip", "Reach the arm up, 30 s", "Switch sides"],
                    guidance: .stepCards),
        ExerciseDef(id: "standing-block", kind: .standingBlock, name: "Standing block",
                    equipment: .standingDesk, minutesLow: 30, minutesHigh: 30, intensity: 1,
                    steps: ["Desk to standing height", "Sit down cue at the end", "Keep moving your weight"],
                    guidance: .countdown),
        ExerciseDef(id: "walking-pad", kind: .walkingPad, name: "Walking pad",
                    equipment: .walkingPad, minutesLow: 15, minutesHigh: 30, intensity: 2,
                    steps: ["Start slow, 2 km/h", "Build to an easy pace", "Confirm at the end"],
                    guidance: .countdown),
        ExerciseDef(id: "mat-mobility", kind: .matMobility, name: "Mat mobility",
                    equipment: .pranaMat, minutesLow: 5, minutesHigh: 10, intensity: 2,
                    steps: ["Cat–cow, 8 breaths", "Child's pose, 45 s", "Thread the needle, 30 s each side", "Figure four, 40 s each side", "Hamstring reach, 30 s each side"],
                    guidance: .poseSequence),
        ExerciseDef(id: "mat-hips", kind: .matMobility, name: "Hips and low back",
                    equipment: .pranaMat, minutesLow: 5, minutesHigh: 8, intensity: 2,
                    steps: ["90/90 hip switch, 8 each side", "Glute bridge, 10 reps", "Supine twist, 45 s each side", "Knees to chest, 45 s"],
                    guidance: .poseSequence),
        // A board to stand on while working: one more way of standing, not
        // a set of intervals. The id is the old one, so history carries over.
        ExerciseDef(id: "balance-intervals", kind: .balanceBoard, name: "Balance board",
                    equipment: .balanceBoard, minutesLow: 10, minutesHigh: 30, intensity: 1,
                    steps: ["Step on the board", "Keep your knees soft", "Shift your weight as you work"],
                    guidance: .countdown),
        ExerciseDef(id: "grips-sets", kind: .gripSets, name: "Grip sets",
                    equipment: .handGrips, minutesLow: 2, minutesHigh: 3, intensity: 3,
                    steps: ["10 reps per hand", "Rest 30 s", "Three sets"],
                    guidance: .setsReps, targetReps: 10, sets: 3, restSeconds: 30),
        ExerciseDef(id: "walk-outside", kind: .outdoorWalk, name: "Walk outside",
                    minutesLow: 10, minutesHigh: 20, intensity: 2,
                    steps: ["Leave the phone in your pocket", "Out the door and around the block", "Look at things that are far away"],
                    guidance: .countdown),
        ExerciseDef(id: "eye-rest", kind: .eyeRest, name: "Eye rest",
                    minutesLow: 2, minutesHigh: 2, intensity: 1,
                    steps: ["Stand up and step back from the screen", "Look at something far away, 20 s", "Blink slowly, 10 times", "Palms over closed eyes, 30 s", "Look far left, right, up and down"],
                    guidance: .stepCards),
        ExerciseDef(id: "water-refill", kind: .water, name: "Water refill",
                    minutesLow: 2, minutesHigh: 3, intensity: 1,
                    steps: ["Take your glass or bottle", "Walk to the kitchen", "Drink a glass there", "Bring a full one back"],
                    guidance: .stepCards),
        ExerciseDef(id: "lunch-away", kind: .lunch, name: "Lunch away from desk",
                    minutesLow: 30, minutesHigh: 45, intensity: 1,
                    steps: ["Leave the Mac", "Eat away from the screen", "Come back after 30 min"],
                    guidance: .lunchTimer),
    ]

    public static func forKind(_ kind: BreakKind) -> [ExerciseDef] {
        all.filter { $0.kind == kind }
    }

    /// The exercises of a kind as my activities describe them.
    public static func forKind(_ kind: BreakKind, settings: AppSettings) -> [ExerciseDef] {
        everything(settings: settings).filter { $0.kind == kind }
    }

    public static func find(_ id: String) -> ExerciseDef? {
        all.first { $0.id == id }
    }

    static var lunch: [ExerciseDef] { all.filter { $0.kind == .lunch } }

    /// One exercise per activity, plus lunch, which keeps its own rule.
    public static func everything(settings: AppSettings) -> [ExerciseDef] {
        settings.activities.map(\.exercise) + lunch
    }

    public static func find(_ id: String, settings: AppSettings) -> ExerciseDef? {
        everything(settings: settings).first { $0.id == id }
    }

    /// What can be started by hand: every activity whose equipment I have
    /// and have switched on. Off activities are in; they are never suggested.
    public static func available(settings: AppSettings) -> [ExerciseDef] {
        settings.availableActivities.map(\.exercise) + lunch
    }

    /// What the menu and the forecast may suggest.
    public static func suggestable(settings: AppSettings) -> [ExerciseDef] {
        settings.suggestableActivities.map(\.exercise)
    }

    /// What a break plan may hold: everything suggestable, and lunch.
    public static func plannable(settings: AppSettings) -> [ExerciseDef] {
        suggestable(settings: settings) + lunch
    }
}

// MARK: - Calendar

public struct CalendarEvent: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var isBusy: Bool
    public var isDeclined: Bool
    public var attendeeCount: Int?
    /// Attendees other than you. Optional so snapshots written before the
    /// meeting analysis still decode.
    public var otherAttendeeCount: Int?
    /// Your EventKit participant status, when the calendar exposes it.
    public var myResponse: MeetingResponse?
    public var isCancelled: Bool?
    public var isRecurring: Bool
    public var calendarID: String
    public var calendarTitle: String

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false,
                isBusy: Bool = true, isDeclined: Bool = false, attendeeCount: Int? = nil,
                otherAttendeeCount: Int? = nil, myResponse: MeetingResponse? = nil,
                isCancelled: Bool? = nil,
                isRecurring: Bool = false, calendarID: String = "", calendarTitle: String = "") {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.isBusy = isBusy
        self.isDeclined = isDeclined
        self.attendeeCount = attendeeCount
        self.otherAttendeeCount = otherAttendeeCount
        self.myResponse = myResponse
        self.isCancelled = isCancelled
        self.isRecurring = isRecurring
        self.calendarID = calendarID
        self.calendarTitle = calendarTitle
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = (try? c.decode(String.self, forKey: .title)) ?? ""
        start = try c.decode(Date.self, forKey: .start)
        end = try c.decode(Date.self, forKey: .end)
        isAllDay = (try? c.decode(Bool.self, forKey: .isAllDay)) ?? false
            || Self.coversWholeDays(start: start, end: end)
        isBusy = (try? c.decode(Bool.self, forKey: .isBusy)) ?? true
        isDeclined = (try? c.decode(Bool.self, forKey: .isDeclined)) ?? false
        attendeeCount = try? c.decode(Int.self, forKey: .attendeeCount)
        otherAttendeeCount = try? c.decode(Int.self, forKey: .otherAttendeeCount)
        myResponse = try? c.decode(MeetingResponse.self, forKey: .myResponse)
        isCancelled = try? c.decode(Bool.self, forKey: .isCancelled)
        isRecurring = (try? c.decode(Bool.self, forKey: .isRecurring)) ?? false
        calendarID = (try? c.decode(String.self, forKey: .calendarID)) ?? ""
        calendarTitle = (try? c.decode(String.self, forKey: .calendarTitle)) ?? ""
    }

    /// Whether a timed event really stands for whole days. Some calendars
    /// cannot mark an event all-day: Google's out-of-office blocks, for one,
    /// reach EventKit as midnight to midnight. Such an event, and anything a
    /// day or longer, is treated as all-day: shown in the strip, never a
    /// meeting and never busy time.
    public static func coversWholeDays(start: Date, end: Date,
                                       calendar: Calendar = .current) -> Bool {
        guard end > start else { return false }
        if end.timeIntervalSince(start) >= 24 * 60 * 60 { return true }
        // A midnight-to-midnight day can be 23 hours across a clock change.
        return calendar.startOfDay(for: start) == start && calendar.startOfDay(for: end) == end
    }

    /// Events that actually block a break. A cancelled event is not busy, even
    /// if the calendar still reports it as such; `Meetings` already excludes it
    /// and the two views must agree.
    public var blocksTime: Bool { !isAllDay && isBusy && !isDeclined && !(isCancelled ?? false) }

    public var minutes: Int { TimeRange.minutesBetween(start, end) }
    public var range: TimeRange { TimeRange(start: start, end: end) }

    public func isActive(at date: Date) -> Bool { blocksTime && date >= start && date < end }
}

// MARK: - Work day and break records

public enum DayEdgeSource: String, Codable, Sendable {
    case auto, manual
}

public struct DayTargets: Codable, Hashable, Sendable {
    public var standingMinutes: Int
    public var breaks: Int
    public var breathing: Int
    public var lunchMinutes: Int
    public var reflection: Int
    /// What the user wants of each activity. Kept on the day so a past week
    /// is judged by the targets it was lived with.
    public var activities: [ActivityTarget]

    public init(standingMinutes: Int = 120, breaks: Int = 6, breathing: Int = 2,
                lunchMinutes: Int = 30, reflection: Int = 1,
                activities: [ActivityTarget] = []) {
        self.standingMinutes = standingMinutes
        self.breaks = breaks
        self.breathing = breathing
        self.lunchMinutes = lunchMinutes
        self.reflection = reflection
        self.activities = activities
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DayTargets()
        standingMinutes = (try? c.decode(Int.self, forKey: .standingMinutes)) ?? d.standingMinutes
        breaks = (try? c.decode(Int.self, forKey: .breaks)) ?? d.breaks
        breathing = (try? c.decode(Int.self, forKey: .breathing)) ?? d.breathing
        lunchMinutes = (try? c.decode(Int.self, forKey: .lunchMinutes)) ?? d.lunchMinutes
        reflection = (try? c.decode(Int.self, forKey: .reflection)) ?? d.reflection
        let stored = try? c.decode([LossyDecoded<ActivityTarget>].self, forKey: .activities)
        // Targets from before activities were keyed by kind for the built-ins.
        activities = (stored?.compactMap(\.value) ?? []).map {
            var target = $0
            target.activity = ActivityTargets.currentKey($0.activity)
            return target
        }
    }
}

public struct WorkDay: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var dayKey: String
    public var start: Date?
    public var end: Date?
    public var startSource: DayEdgeSource?
    public var endSource: DayEdgeSource?
    public var isOff: Bool
    public var targets: DayTargets

    // Live counters, updated by the app while the day runs.
    public var seatedMinutes: Int
    public var seatedSince: Date?
    public var longestSeatedMinutes: Int
    public var standingMinutes: Int
    public var walkingMinutes: Int
    /// Standing credit earned by being away from the Mac, kept separate so
    /// `BreakAccount.rebuild` does not discard it.
    public var idleStandingMinutes: Int?
    public var lunchMinutes: Int
    public var meetingMinutes: Int
    public var longestBackToBackMinutes: Int
    public var lunchSkipped: Bool
    /// When I left for a break long enough to be lunch. It stops the lunch
    /// prompt and credits nothing: minutes still come from a logged lunch.
    public var lunchAwayAt: Date?

    // Break engine runtime, persisted so a restart does not reset the day.
    public var nextBreakDue: Date?
    public var escalationStep: Int
    public var snoozeCount: Int
    public var snoozedUntil: Date?
    public var suggestedExerciseID: String?
    public var lastBreakKind: BreakKind?
    public var lastBreakEnd: Date?
    public var longBlockHandledAt: Date?
    public var windDownPromptedAt: Date?
    public var wrapUpPromptedAt: Date?
    public var focusUntil: Date?
    /// The length chosen for the current focus block, so the picker can show
    /// which option is active instead of guessing from the clock.
    public var focusMinutes: Int?
    /// Set when the user chooses to keep working past the configured end.
    public var extendedUntil: Date?
    /// The exercise of the last finished break, so the next pick can differ.
    public var lastExerciseID: String?
    /// The time zone the day was started in, so a day lived elsewhere can
    /// say so when its times are shown in the current zone.
    public var timeZoneID: String?

    public init(dayKey: String, date: Date, targets: DayTargets = DayTargets()) {
        self.id = "day-" + dayKey
        self.dayKey = dayKey
        self.start = nil
        self.end = nil
        self.startSource = nil
        self.endSource = nil
        self.isOff = false
        self.targets = targets
        self.seatedMinutes = 0
        self.seatedSince = nil
        self.longestSeatedMinutes = 0
        self.standingMinutes = 0
        self.walkingMinutes = 0
        self.idleStandingMinutes = nil
        self.lunchMinutes = 0
        self.meetingMinutes = 0
        self.longestBackToBackMinutes = 0
        self.lunchSkipped = false
        self.lunchAwayAt = nil
        self.nextBreakDue = nil
        self.escalationStep = 0
        self.snoozeCount = 0
        self.snoozedUntil = nil
        self.suggestedExerciseID = nil
        self.lastBreakKind = nil
        self.lastBreakEnd = nil
        self.longBlockHandledAt = nil
        self.windDownPromptedAt = nil
        self.wrapUpPromptedAt = nil
        self.focusUntil = nil
        self.focusMinutes = nil
        self.extendedUntil = nil
        self.lastExerciseID = nil
        self.timeZoneID = nil
        _ = date
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dayKey = try c.decode(String.self, forKey: .dayKey)
        id = (try? c.decode(String.self, forKey: .id)) ?? "day-" + dayKey
        start = try? c.decode(Date.self, forKey: .start)
        end = try? c.decode(Date.self, forKey: .end)
        startSource = try? c.decode(DayEdgeSource.self, forKey: .startSource)
        endSource = try? c.decode(DayEdgeSource.self, forKey: .endSource)
        isOff = (try? c.decode(Bool.self, forKey: .isOff)) ?? false
        targets = (try? c.decode(DayTargets.self, forKey: .targets)) ?? DayTargets()
        seatedMinutes = (try? c.decode(Int.self, forKey: .seatedMinutes)) ?? 0
        seatedSince = try? c.decode(Date.self, forKey: .seatedSince)
        longestSeatedMinutes = (try? c.decode(Int.self, forKey: .longestSeatedMinutes)) ?? 0
        standingMinutes = (try? c.decode(Int.self, forKey: .standingMinutes)) ?? 0
        walkingMinutes = (try? c.decode(Int.self, forKey: .walkingMinutes)) ?? 0
        idleStandingMinutes = try? c.decode(Int.self, forKey: .idleStandingMinutes)
        lunchMinutes = (try? c.decode(Int.self, forKey: .lunchMinutes)) ?? 0
        meetingMinutes = (try? c.decode(Int.self, forKey: .meetingMinutes)) ?? 0
        longestBackToBackMinutes = (try? c.decode(Int.self, forKey: .longestBackToBackMinutes)) ?? 0
        lunchSkipped = (try? c.decode(Bool.self, forKey: .lunchSkipped)) ?? false
        lunchAwayAt = try? c.decode(Date.self, forKey: .lunchAwayAt)
        nextBreakDue = try? c.decode(Date.self, forKey: .nextBreakDue)
        escalationStep = (try? c.decode(Int.self, forKey: .escalationStep)) ?? 0
        snoozeCount = (try? c.decode(Int.self, forKey: .snoozeCount)) ?? 0
        snoozedUntil = try? c.decode(Date.self, forKey: .snoozedUntil)
        suggestedExerciseID = try? c.decode(String.self, forKey: .suggestedExerciseID)
        lastBreakKind = try? c.decode(BreakKind.self, forKey: .lastBreakKind)
        lastBreakEnd = try? c.decode(Date.self, forKey: .lastBreakEnd)
        longBlockHandledAt = try? c.decode(Date.self, forKey: .longBlockHandledAt)
        windDownPromptedAt = try? c.decode(Date.self, forKey: .windDownPromptedAt)
        wrapUpPromptedAt = try? c.decode(Date.self, forKey: .wrapUpPromptedAt)
        focusUntil = try? c.decode(Date.self, forKey: .focusUntil)
        focusMinutes = try? c.decode(Int.self, forKey: .focusMinutes)
        extendedUntil = try? c.decode(Date.self, forKey: .extendedUntil)
        lastExerciseID = try? c.decode(String.self, forKey: .lastExerciseID)
        timeZoneID = try? c.decode(String.self, forKey: .timeZoneID)
    }

    public var isRunning: Bool { start != nil && end == nil }
    public var isFinished: Bool { end != nil }

    /// Forget snoozes after a break is handled, a day restarts, or a skip is
    /// recorded. One place, so "I still have a snooze" cannot survive a reset
    /// through a path that forgot to clear the second field.
    public mutating func clearSnooze() {
        snoozeCount = 0
        snoozedUntil = nil
    }

    /// True when the day carries anything beyond an untouched record with its
    /// targets. Deleting the last activity can leave such a record behind, and
    /// it must not make the day look worked.
    public var hasRecordedContent: Bool {
        var blank = WorkDay(dayKey: dayKey, date: Date(timeIntervalSince1970: 0))
        blank.targets = targets
        return self != blank
    }
}

public enum BreakOutcome: String, Codable, Sendable {
    case planned, done, skipped, snoozed
}

public enum SkipReason: String, Codable, CaseIterable, Identifiable, Sendable {
    // Stable storage keys. The old raw values were the menu labels, so editing
    // the copy broke decoding of every stored skip. The label moved to
    // `label`, and `init(from:)` still reads the old label for existing files.
    case busy
    case notFeelingIt
    case alreadyMoved
    case ateAtDesk
    case unconfirmed

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .busy: return "Busy"
        case .notFeelingIt: return "Not feeling it"
        case .alreadyMoved: return "Already moved"
        case .ateAtDesk: return "Ate at desk"
        case .unconfirmed: return "Not confirmed"
        }
    }

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        if let reason = Self(rawValue: value) {
            self = reason
            return
        }
        // 1.2 and earlier stored the display label.
        if let legacy = Self.allCases.first(where: { $0.label == value }) {
            self = legacy
            return
        }
        throw DecodingError.dataCorruptedError(in: try decoder.singleValueContainer(),
                                               debugDescription: "Unknown skip reason \(value)")
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    /// Reasons offered in the skip menu. Lunch has its own menu, and an
    /// expired confirmation must never be offered as a manual choice.
    public static var offered: [SkipReason] {
        [.busy, .notFeelingIt, .alreadyMoved]
    }
}

public enum VerifiedBy: String, Codable, Sendable {
    case auto, confirm, honor
}

public struct BreakEvent: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var dayKey: String
    public var exerciseID: String
    public var kind: BreakKind
    public var plannedAt: Date
    public var escalationStep: Int
    public var startedAt: Date?
    public var endedAt: Date?
    public var outcome: BreakOutcome
    public var skipReason: SkipReason?
    public var verifiedBy: VerifiedBy?
    public var minutes: Int
    public var needsConfirmation: Bool
    /// The calendar event a standing or walking suggestion came from, if any.
    public var sourceEventID: String?
    /// Time spent paused inside the session. Never part of the credited window.
    public var pausedSeconds: TimeInterval?
    /// True when the user added this session by hand after the fact.
    public var isManual: Bool
    /// The activity's name when the kind alone does not say it (custom equipment).
    public var title: String?
    /// Set for custom activities: whether the minutes count in full as moved time.
    public var countsAsStanding: Bool?
    /// The break plan item this session started from, when it came from one.
    /// Recorded only so applied and rule-picked breaks can be compared.
    public var planItemID: String?
    /// What was logged: reps in all, or minutes. Missing on records from
    /// before amounts were logged.
    public var amount: Int?
    /// What the session counts for toward its activity's target: 1 for a
    /// full session, less for a short one, at most 1.5. Missing means a full
    /// session, so old records keep counting.
    public var credit: Double?
    /// Made when a call picked for walking or standing ended with nothing
    /// logged, to ask whether it happened. A "no" removes it instead of
    /// recording a skip, because no session was ever started.
    public var askedAfterCall: Bool

    /// What this session counts for toward its activity's target.
    public var sessionCredit: Double {
        guard outcome == .done, minutes > 0 else { return 0 }
        return max(0, min(Activity.maxCredit, credit ?? 1))
    }

    public init(id: String = IDGen.make("break"), dayKey: String, exerciseID: String,
                kind: BreakKind, plannedAt: Date, escalationStep: Int = 0,
                startedAt: Date? = nil, endedAt: Date? = nil, outcome: BreakOutcome = .planned,
                skipReason: SkipReason? = nil, verifiedBy: VerifiedBy? = nil,
                minutes: Int = 0, needsConfirmation: Bool = false,
                sourceEventID: String? = nil, pausedSeconds: TimeInterval? = nil,
                isManual: Bool = false, title: String? = nil,
                countsAsStanding: Bool? = nil, planItemID: String? = nil,
                amount: Int? = nil, credit: Double? = nil, askedAfterCall: Bool = false) {
        self.amount = amount
        self.credit = credit
        self.askedAfterCall = askedAfterCall
        self.title = title
        self.countsAsStanding = countsAsStanding
        self.id = id
        self.dayKey = dayKey
        self.exerciseID = exerciseID
        self.kind = kind
        self.plannedAt = plannedAt
        self.escalationStep = escalationStep
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.outcome = outcome
        self.skipReason = skipReason
        self.verifiedBy = verifiedBy
        self.minutes = minutes
        self.needsConfirmation = needsConfirmation
        self.sourceEventID = sourceEventID
        self.pausedSeconds = pausedSeconds
        self.isManual = isManual
        self.planItemID = planItemID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        dayKey = try c.decode(String.self, forKey: .dayKey)
        exerciseID = try c.decode(String.self, forKey: .exerciseID)
        plannedAt = try c.decode(Date.self, forKey: .plannedAt)
        // Fields added after the first release must not make an older activity
        // undecodable: losing the whole record would also lose its minutes.
        let storedKind = try? c.decode(BreakKind.self, forKey: .kind)
        // A kind this version does not know must still credit its full window.
        // `.custom` is the neutral label and can be told to count in full.
        kind = storedKind ?? .custom
        escalationStep = (try? c.decode(Int.self, forKey: .escalationStep)) ?? 0
        startedAt = try? c.decode(Date.self, forKey: .startedAt)
        endedAt = try? c.decode(Date.self, forKey: .endedAt)
        minutes = (try? c.decode(Int.self, forKey: .minutes)) ?? 0
        needsConfirmation = (try? c.decode(Bool.self, forKey: .needsConfirmation)) ?? false
        // An unknown outcome must not make confirmed minutes disappear. If the
        // record carries an end and minutes, treat it as done — unless it was
        // still waiting for the user's confirmation, which is never credited.
        outcome = (try? c.decode(BreakOutcome.self, forKey: .outcome))
            ?? ((endedAt != nil && minutes > 0 && !needsConfirmation) ? .done : .planned)
        skipReason = try? c.decode(SkipReason.self, forKey: .skipReason)
        verifiedBy = try? c.decode(VerifiedBy.self, forKey: .verifiedBy)
        sourceEventID = try? c.decode(String.self, forKey: .sourceEventID)
        pausedSeconds = try? c.decode(TimeInterval.self, forKey: .pausedSeconds)
        isManual = (try? c.decode(Bool.self, forKey: .isManual)) ?? false
        title = try? c.decode(String.self, forKey: .title)
        countsAsStanding = (try? c.decode(Bool.self, forKey: .countsAsStanding))
            ?? (storedKind == nil ? true : nil)
        planItemID = try? c.decode(String.self, forKey: .planItemID)
        amount = try? c.decode(Int.self, forKey: .amount)
        credit = try? c.decode(Double.self, forKey: .credit)
        askedAfterCall = (try? c.decode(Bool.self, forKey: .askedAfterCall)) ?? false
    }

    public var isDone: Bool { outcome == .done }

    /// What to call this activity in lists.
    public var displayTitle: String {
        if let title, !title.isEmpty { return title }
        return kind.title
    }

    /// A session whose timer ran out still needs the user's end confirmation.
    public var awaitsConfirmation: Bool {
        outcome == .planned && needsConfirmation && startedAt != nil && endedAt != nil
    }

    public var confirmationMinutes: Int {
        guard let startedAt, let endedAt else { return max(0, minutes) }
        // The stored window wins: a record whose timestamps and minutes
        // disagree must not show more time than it will credit.
        let computed = SessionTiming.confirmedMinutes(startedAt: startedAt, endedAt: endedAt,
                                                      pausedSeconds: pausedSeconds ?? 0)
        return max(0, min(minutes, computed))
    }

    public func confirmationPrompt() -> String {
        guard let endedAt else { return "Did you finish this?" }
        return kind.confirmationPrompt(at: endedAt)
    }
}

extension BreakKind {
    /// Copy used by the end-confirmation card, notification and menu bar.
    public func confirmationPrompt(at date: Date) -> String {
        let time = Fmt.time.string(from: date)
        switch self {
        case .standingBlock: return "Were you standing until \(time)?"
        case .walkingPad: return "Were you walking until \(time)?"
        case .lunch, .outdoorWalk: return "Were you away until \(time)?"
        default: return "Did you finish the \(shortTitle.lowercased())?"
        }
    }
}

/// Single place where confirmed minutes reach a day's counters.
public enum BreakAccount {
    /// Re-derive a day's totals from its finished activities. Used after an
    /// activity is added, edited or removed so the counters always agree with
    /// the list, and so nothing can be credited twice.
    public static func rebuild(day: inout WorkDay, breaks: [BreakEvent]) {
        var standing = day.idleStandingMinutes ?? 0
        var lunch = 0
        for item in breaks where item.outcome == .done && item.minutes > 0 {
            let minutes = max(0, item.minutes)
            // A session says for itself what it counts for. Records from
            // before that fall back to what their kind used to mean.
            if let full = item.countsAsStanding, item.kind != .lunch {
                standing += full ? minutes : max(1, minutes / 2)
                continue
            }
            switch item.kind {
            case .standingBlock, .walkingPad, .balanceBoard, .outdoorWalk:
                standing += minutes
            case .lunch:
                lunch += minutes
            case .custom:
                standing += item.countsAsStanding == true ? minutes : max(1, minutes / 2)
            case .boxBreathing, .squats, .standUpStretch, .matMobility, .gripSets, .eyeRest, .water:
                standing += max(1, minutes / 2)
            }
        }
        day.standingMinutes = standing
        // Walking is part of the same bucket; the legacy field stays at zero.
        day.walkingMinutes = 0
        day.lunchMinutes = lunch
        // "Ate at desk" is a skip, so it is derived from the list too.
        // Deleting or undoing that activity must bring the lunch prompt back.
        day.lunchSkipped = breaks.contains {
            $0.kind == .lunch && $0.outcome == .skipped && $0.skipReason == .ateAtDesk
        }
    }
}

// MARK: - Insights

public struct Insight: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var periodStart: Date
    public var periodEnd: Date
    public var periodLabel: String
    public var provider: String
    public var model: String
    public var observations: [String]
    public var suggestions: [String]
    public var basedOnDays: [String]
    public var question: String?
    public var createdAt: Date

    public init(id: String = IDGen.make("insight"), periodStart: Date, periodEnd: Date,
                periodLabel: String, provider: String, model: String,
                observations: [String], suggestions: [String],
                basedOnDays: [String], question: String? = nil, createdAt: Date = Date()) {
        self.id = id
        self.periodStart = periodStart
        self.periodEnd = periodEnd
        self.periodLabel = periodLabel
        self.provider = provider
        self.model = model
        self.observations = observations
        self.suggestions = suggestions
        self.basedOnDays = basedOnDays
        self.question = question
        self.createdAt = createdAt
    }
}

// MARK: - Break planning

/// One exercise the model picked for one of today's free gaps. The id and
/// order are assigned by the app after validation; the model only supplies the
/// exercise, a short reason and an informational confidence.
public struct BreakPlanItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    /// The free gap this item belongs to, as it was when the plan was made.
    public var gapStart: Date
    public var gapEnd: Date
    /// 0 = the first break in this gap.
    public var order: Int
    public var exerciseID: String
    /// Shown verbatim in the card, the overlay and the plan view.
    public var why: String
    /// 0...1, informational only.
    public var confidence: Double

    public init(id: String, gapStart: Date, gapEnd: Date, order: Int,
                exerciseID: String, why: String, confidence: Double = 0) {
        self.id = id
        self.gapStart = gapStart
        self.gapEnd = gapEnd
        self.order = order
        self.exerciseID = exerciseID
        self.why = why
        self.confidence = max(0, min(1, confidence))
    }

    private enum CodingKeys: String, CodingKey {
        case id, gapStart, gapEnd, order, exerciseID, why, confidence
    }

    /// Field by field: a hand-edited or future file must not lose the rest of
    /// the plan because one item lost a key.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        gapStart = try c.decode(Date.self, forKey: .gapStart)
        gapEnd = try c.decode(Date.self, forKey: .gapEnd)
        order = (try? c.decode(Int.self, forKey: .order)) ?? 0
        exerciseID = try c.decode(String.self, forKey: .exerciseID)
        why = (try? c.decode(String.self, forKey: .why)) ?? ""
        confidence = max(0, min(1, (try? c.decode(Double.self, forKey: .confidence)) ?? 0))
    }

    public var gap: TimeRange { TimeRange(start: gapStart, end: gapEnd) }
}

/// One workday's model-chosen breaks, keyed by day key on `AppState`.
public struct BreakPlan: Codable, Equatable, Sendable {
    public var dayKey: String
    public var createdAt: Date
    public var provider: String
    public var model: String
    /// Hash of the settings that change the catalog or the gaps: enabled
    /// equipment, disabled and customized exercises, work hours, lunch window.
    /// Not health data and not the calendar.
    public var settingsFingerprint: String
    public var items: [BreakPlanItem]
    /// Items a started break has consumed.
    public var usedItemIDs: [String]
    /// One sentence about the day, optional.
    public var note: String?
    /// Items dropped by validation.
    public var rejectedCount: Int
    /// Shadow week: breaks the rules chose while this plan also had an item
    /// for the moment, and how many of those were the same exercise.
    public var shadowPicks: Int = 0
    public var shadowMatches: Int = 0

    public init(dayKey: String, createdAt: Date, provider: String, model: String,
                settingsFingerprint: String, items: [BreakPlanItem] = [],
                usedItemIDs: [String] = [], note: String? = nil,
                rejectedCount: Int = 0) {
        self.dayKey = dayKey
        self.createdAt = createdAt
        self.provider = provider
        self.model = model
        self.settingsFingerprint = settingsFingerprint
        self.items = items
        self.usedItemIDs = usedItemIDs
        self.note = note
        self.rejectedCount = rejectedCount
    }

    private enum CodingKeys: String, CodingKey {
        case dayKey, createdAt, provider, model, settingsFingerprint
        case items, usedItemIDs, note, rejectedCount, shadowPicks, shadowMatches
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dayKey = try c.decode(String.self, forKey: .dayKey)
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date()
        provider = (try? c.decode(String.self, forKey: .provider)) ?? ""
        model = (try? c.decode(String.self, forKey: .model)) ?? ""
        settingsFingerprint = (try? c.decode(String.self, forKey: .settingsFingerprint)) ?? ""
        let storedItems = (try? c.decode([LossyDecoded<BreakPlanItem>].self, forKey: .items)) ?? []
        items = storedItems.compactMap(\.value).sorted { $0.order < $1.order }
        usedItemIDs = (try? c.decode([String].self, forKey: .usedItemIDs)) ?? []
        note = try? c.decode(String.self, forKey: .note)
        rejectedCount = (try? c.decode(Int.self, forKey: .rejectedCount)) ?? 0
        shadowPicks = (try? c.decode(Int.self, forKey: .shadowPicks)) ?? 0
        shadowMatches = (try? c.decode(Int.self, forKey: .shadowMatches)) ?? 0
    }

    public func isUsed(_ itemID: String) -> Bool { usedItemIDs.contains(itemID) }

    /// Items still available in a gap, in the order the model chose.
    public func unusedItems(in gap: TimeRange) -> [BreakPlanItem] {
        items.filter { !usedItemIDs.contains($0.id) && $0.gap.overlaps(gap) }
            .sorted { $0.order < $1.order }
    }
}

/// How often the rules and the stored plans picked the same exercise while the
/// plan was only shadowing. This is the evidence for switching it on.
public struct ShadowAgreement: Equatable, Sendable {
    public var picks: Int
    public var matches: Int
    public var days: Int

    public init(plans: [BreakPlan]) {
        let compared = plans.filter { $0.shadowPicks > 0 }
        picks = compared.reduce(0) { $0 + $1.shadowPicks }
        matches = compared.reduce(0) { $0 + min($1.shadowPicks, $1.shadowMatches) }
        days = compared.count
    }

    public var percent: Int? {
        picks > 0 ? Int((100.0 * Double(matches) / Double(picks)).rounded()) : nil
    }

    public var summary: String {
        guard let percent else {
            return "No comparison yet. Leave the plan in shadow mode for a few days to see how often it differs from the rules."
        }
        return "In shadow mode the rules picked the plan's exercise for \(matches) of \(Fmt.count(picks, "break")) over \(Fmt.count(days, "day")) (\(percent)%). The rest is where the plan would have changed your day."
    }
}

/// On-demand requests made on one day, persisted so the five-minute and
/// ten-a-day limits survive a relaunch.
public struct BreakAdviceUsage: Codable, Equatable, Sendable {
    public static let dailyLimit = 10
    public static let minimumSpacing: TimeInterval = 5 * 60

    public var dayKey: String
    public var count: Int
    public var lastAt: Date

    public init(dayKey: String, count: Int, lastAt: Date) {
        self.dayKey = dayKey
        self.count = max(0, count)
        self.lastAt = lastAt
    }

    /// Whether one more request may go out now.
    public static func allows(_ usage: BreakAdviceUsage?, now: Date) -> Bool {
        guard let usage, usage.dayKey == DayKey.make(now) else { return true }
        return usage.count < dailyLimit
            && now.timeIntervalSince(usage.lastAt) >= minimumSpacing
    }

    public static func recording(_ usage: BreakAdviceUsage?, at now: Date) -> BreakAdviceUsage {
        let key = DayKey.make(now)
        let previous = usage?.dayKey == key ? (usage?.count ?? 0) : 0
        return BreakAdviceUsage(dayKey: key, count: previous + 1, lastAt: now)
    }
}

/// One persisted automatic attempt per day, so the retry rule survives a
/// relaunch. Not the on-demand path.
public struct BreakPlanAttempt: Codable, Equatable, Sendable {
    public enum Outcome: Codable, Equatable, Sendable {
        case stored
        case empty
        case failed(String)

        public var isFailure: Bool {
            if case .failed = self { return true }
            return false
        }

        public var failureMessage: String? {
            if case .failed(let message) = self { return message }
            return nil
        }

        private enum CodingKeys: String, CodingKey { case kind, message }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            switch (try? c.decode(String.self, forKey: .kind)) {
            case "stored": self = .stored
            case "empty": self = .empty
            case "failed": self = .failed((try? c.decode(String.self, forKey: .message)) ?? "")
            default:
                // An unknown outcome must not read as ".empty", which would
                // suppress the day's retry. Treat it as a failure so the
                // retry rule can still apply.
                self = .failed("")
            }
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .stored:
                try c.encode("stored", forKey: .kind)
            case .empty:
                try c.encode("empty", forKey: .kind)
            case .failed(let message):
                try c.encode("failed", forKey: .kind)
                try c.encode(message, forKey: .message)
            }
        }
    }

    public var dayKey: String
    public var attemptedAt: Date
    /// Automatic attempts today.
    public var count: Int
    public var outcome: Outcome

    public init(dayKey: String, attemptedAt: Date, count: Int, outcome: Outcome) {
        self.dayKey = dayKey
        self.attemptedAt = attemptedAt
        self.count = max(0, count)
        self.outcome = outcome
    }

    private enum CodingKeys: String, CodingKey { case dayKey, attemptedAt, count, outcome }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dayKey = try c.decode(String.self, forKey: .dayKey)
        attemptedAt = (try? c.decode(Date.self, forKey: .attemptedAt)) ?? Date()
        count = (try? c.decode(Int.self, forKey: .count)) ?? 1
        outcome = (try? c.decode(Outcome.self, forKey: .outcome)) ?? .failed("")
    }
}

// MARK: - Standing-call rules

public enum StandingRuleKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case minimumLength
    case titleContains
    case attendeeCount
    case recurring

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .minimumLength: return "Minimum length"
        case .titleContains: return "Title contains"
        case .attendeeCount: return "Attendee count"
        case .recurring: return "Recurring events"
        }
    }
}

public enum StandingTarget: String, Codable, CaseIterable, Sendable {
    case desk, pad, either

    public var title: String {
        switch self {
        case .desk: return "Standing desk"
        case .pad: return "Walking pad"
        case .either: return "Either"
        }
    }
}

/// Where one meeting is taken, picked by hand in today's plan. It wins over
/// the standing rules for that occurrence only.
public enum StandingChoice: String, Codable, CaseIterable, Identifiable, Sendable {
    case desk, pad, sitting

    public var id: String { rawValue }

    /// `nil` means the call is taken sitting, so nothing is suggested.
    public var target: StandingTarget? {
        switch self {
        case .desk: return .desk
        case .pad: return .pad
        case .sitting: return nil
        }
    }

    public var title: String {
        switch self {
        case .desk: return "Standing desk"
        case .pad: return "Walking pad"
        case .sitting: return "Sitting"
        }
    }
}

public struct StandingOverride: Codable, Hashable, Sendable {
    public var choice: StandingChoice
    public var setAt: Date

    public init(choice: StandingChoice, setAt: Date) {
        self.choice = choice
        self.setAt = setAt
    }
}

/// A planned break the user dropped before it came due. No break comes due
/// inside the slot; the ones before and after keep their times.
public struct BreakSkip: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var dayKey: String
    public var start: Date
    /// When the next slot takes over, or the free time runs out.
    public var until: Date
    public var reason: SkipReason
    /// The skipped break in the day's record, so Restore can take it back.
    public var eventID: String

    /// What the skipped event carries where a taken break names its exercise.
    public static let exerciseID = "skip"

    /// How long before a slot a break may come due and still belong to it.
    /// Breaks drift with the interval, so one a little early is the same break.
    public static let leadMinutes = 20

    public init(dayKey: String, start: Date, until: Date, reason: SkipReason, eventID: String) {
        self.id = "skip-\(Int(start.timeIntervalSince1970))"
        self.dayKey = dayKey
        self.start = start
        self.until = max(until, start.adding(minutes: 1))
        self.reason = reason
        self.eventID = eventID
    }

    /// A break belongs to a slot from a little before its start, so a break
    /// that drifts early is still the one that was skipped.
    public func covers(_ date: Date) -> Bool {
        date >= start.adding(minutes: -BreakSkip.leadMinutes) && date < until
    }

    /// When a break that would come due at `due` comes due instead: at the
    /// end of the skipped slot it falls in, and of any skipped slot after it.
    public static func deferred(_ due: Date, skips: [BreakSkip]) -> Date {
        var date = due
        for skip in skips.sorted(by: { $0.start < $1.start }) where skip.covers(date) {
            date = skip.until
        }
        return date
    }

    /// The skips that still match a slot in the plan. A slot that moved when
    /// the calendar changed takes its skip with it only if it starts at the
    /// same time; the slot's current end is used.
    public static func active(_ skips: [BreakSkip], slots: [PlanItem]) -> [BreakSkip] {
        skips.compactMap { skip in
            guard let slot = slots.first(where: { $0.start == skip.start }) else { return nil }
            var current = skip
            current.until = max(slot.until ?? slot.gapEnd ?? slot.end, slot.start.adding(minutes: 1))
            return current
        }
    }
}

public struct StandingRule: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var kind: StandingRuleKind
    public var isExclude: Bool
    public var enabled: Bool
    public var textValue: String
    public var numberValue: Int
    public var target: StandingTarget

    public init(id: String = IDGen.make("rule"), kind: StandingRuleKind, isExclude: Bool = false,
                enabled: Bool = true, textValue: String = "", numberValue: Int = 0,
                target: StandingTarget = .either) {
        self.id = id
        self.kind = kind
        self.isExclude = isExclude
        self.enabled = enabled
        self.textValue = textValue
        self.numberValue = numberValue
        self.target = target
    }

    public var summary: String {
        switch kind {
        case .minimumLength: return "\(numberValue) min or longer"
        case .titleContains: return textValue
        case .attendeeCount: return "\(numberValue) or more people"
        case .recurring: return "Only recurring meetings"
        }
    }

    public func matches(_ event: CalendarEvent) -> Bool {
        guard enabled else { return false }
        switch kind {
        case .minimumLength:
            return event.minutes >= numberValue
        case .titleContains:
            let needles = textValue.split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespaces).lowercased()
            }.filter { !$0.isEmpty }
            let hay = event.title.lowercased()
            return needles.contains { hay.contains($0) }
        case .attendeeCount:
            return (event.attendeeCount ?? 0) >= numberValue
        case .recurring:
            return event.isRecurring
        }
    }

    public static var defaults: [StandingRule] {
        [
            StandingRule(kind: .titleContains, textValue: "standup, 1:1, sync", target: .pad),
            StandingRule(kind: .attendeeCount, numberValue: 6, target: .desk),
            StandingRule(kind: .minimumLength, enabled: false, numberValue: 30, target: .either),
            StandingRule(kind: .recurring, enabled: false, target: .either),
            StandingRule(kind: .titleContains, isExclude: true, textValue: "workshop, design review", target: .either),
        ]
    }
}

// MARK: - Plans

public enum PlanItemKind: String, Codable, Sendable {
    case meeting, breakOpportunity, lunch, standingSuggestion, windDown
}

public struct PlanItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var kind: PlanItemKind
    public var start: Date
    public var end: Date
    public var title: String
    public var detail: String
    public var chip: String
    public var chipStyle: String  // "plain", "warn", "calm", "accent"
    /// The calendar event behind a meeting row, so the plan can edit it.
    public var eventID: String?
    /// For a break slot: when the free time it sits in runs out.
    public var gapEnd: Date?
    /// For a break slot: when the next slot takes over, or the gap ends.
    public var until: Date?

    public init(id: String = IDGen.make("plan"), kind: PlanItemKind, start: Date, end: Date,
                title: String, detail: String = "", chip: String = "", chipStyle: String = "plain",
                eventID: String? = nil, gapEnd: Date? = nil, until: Date? = nil) {
        self.gapEnd = gapEnd
        self.until = until
        self.id = id
        self.kind = kind
        self.start = start
        self.end = end
        self.title = title
        self.detail = detail
        self.chip = chip
        self.chipStyle = chipStyle
        self.eventID = eventID
    }
}

public struct StandingSuggestion: Identifiable, Hashable, Sendable {
    public var id: String
    public var event: CalendarEvent
    public var target: StandingTarget
    /// The rule that matched. `nil` when no rule did and the call was picked
    /// by hand in the plan.
    public var rule: StandingRule?
    /// True when the target comes from a choice made in the plan, not a rule.
    public var isManual: Bool
    /// How early the call is surfaced before it starts.
    public var leadMinutes: Int
    /// Why the call carries this suggestion. `nil` for one built by hand.
    public var source: MeetingActivitySource?

    public init(id: String = IDGen.make("suggest"), event: CalendarEvent, target: StandingTarget,
                rule: StandingRule?, isManual: Bool = false, leadMinutes: Int = 10,
                source: MeetingActivitySource? = nil) {
        self.id = id
        self.event = event
        self.target = target
        self.rule = rule
        self.isManual = isManual
        self.leadMinutes = leadMinutes
        self.source = source
    }

    /// One line on why this call is suggested.
    public var note: String {
        if let source { return source.note }
        return isManual ? "Your choice for today" : (rule?.summary ?? "")
    }

    public var minutesBefore: Int { max(0, leadMinutes) }
    public var suggestAt: Date { event.start.adding(minutes: -minutesBefore) }

    public func isActive(at date: Date) -> Bool {
        date >= event.start && date < event.end
    }

    /// Minutes left in the event, rounded up, so "30 min left" at 08:15:30.
    public func minutesRemaining(at date: Date) -> Int {
        guard date < event.end else { return 0 }
        let from = max(date, event.start)
        let rounded = Int((event.end.timeIntervalSince(from) / 60).rounded(.up))
        return max(0, min(event.minutes, rounded))
    }
}

public struct DayPlan: Sendable {
    public var events: [CalendarEvent]
    public var workStart: Date
    public var workEnd: Date
    public var meetingMinutes: Int
    public var longestMeetingMinutes: Int
    public var longestBackToBackMinutes: Int
    public var freeGaps: [TimeRange]
    public var lunchWindow: TimeRange?
    public var lunchGap: TimeRange?
    public var standingSuggestions: [StandingSuggestion]
    public var timeline: [PlanItem]

    public init(events: [CalendarEvent], workStart: Date, workEnd: Date, meetingMinutes: Int,
                longestMeetingMinutes: Int, longestBackToBackMinutes: Int, freeGaps: [TimeRange],
                lunchWindow: TimeRange?, lunchGap: TimeRange?,
                standingSuggestions: [StandingSuggestion], timeline: [PlanItem]) {
        self.events = events
        self.workStart = workStart
        self.workEnd = workEnd
        self.meetingMinutes = meetingMinutes
        self.longestMeetingMinutes = longestMeetingMinutes
        self.longestBackToBackMinutes = longestBackToBackMinutes
        self.freeGaps = freeGaps
        self.lunchWindow = lunchWindow
        self.lunchGap = lunchGap
        self.standingSuggestions = standingSuggestions
        self.timeline = timeline
    }

    public var meetingHours: Double { Double(meetingMinutes) / 60.0 }

    public func gap(at date: Date) -> TimeRange? {
        freeGaps.first { $0.contains(date) }
    }

    public func nextGap(after date: Date) -> TimeRange? {
        freeGaps.filter { $0.start > date }.min { $0.start < $1.start }
    }

    public func currentMeeting(at date: Date) -> CalendarEvent? {
        events.first { $0.isActive(at: date) }
    }

    public func nextMeeting(after date: Date) -> CalendarEvent? {
        events.filter { $0.start > date }.min { $0.start < $1.start }
    }
}

// MARK: - App state

/// The session that was running when the process last saved. Persisted so a
/// quit or crash mid-break is recoverable instead of leaving an invisible
/// `.planned` activity behind.
public struct LiveSession: Codable, Equatable, Sendable {
    public var eventID: String
    public var exerciseID: String
    public var kind: BreakKind
    public var startedAt: Date
    public var endsAt: Date
    public var plannedAt: Date
    public var meetingTitle: String?
    public var isLunch: Bool
    public var pausedAt: Date?
    public var pausedSeconds: TimeInterval

    public init(eventID: String, exerciseID: String, kind: BreakKind,
                startedAt: Date, endsAt: Date, plannedAt: Date,
                meetingTitle: String? = nil, isLunch: Bool = false,
                pausedAt: Date? = nil, pausedSeconds: TimeInterval = 0) {
        self.eventID = eventID
        self.exerciseID = exerciseID
        self.kind = kind
        self.startedAt = startedAt
        self.endsAt = endsAt
        self.plannedAt = plannedAt
        self.meetingTitle = meetingTitle
        self.isLunch = isLunch
        self.pausedAt = pausedAt
        self.pausedSeconds = pausedSeconds
    }
}

/// Decodes one element, returning `nil` instead of failing the whole array.
/// Used so a single unknown enum value or malformed date cannot erase a year
/// of records.
struct LossyDecoded<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

/// Keeps the last record for each identity. A partially restored or
/// hand-edited file can hold two records with the same key; `first`-based
/// lookups then edit one while summaries count both.
private func deduplicated<T>(_ items: [T], by key: (T) -> String) -> [T] {
    var seen = Set<String>()
    var kept: [T] = []
    kept.reserveCapacity(items.count)
    for item in items.reversed() where seen.insert(key(item)).inserted {
        kept.append(item)
    }
    return kept.reversed()
}

public struct AppState: Codable, Sendable {
    public var version: Int
    public var settings: AppSettings
    public var days: [WorkDay]
    public var breaks: [BreakEvent]
    public var checkIns: [CheckIn]
    public var journal: [JournalEntry]
    public var insights: [Insight]
    public var healthDaily: [DailyHealth]
    public var healthSamples: [HealthSample]
    public var calendarSnapshots: [String: [CalendarEvent]]
    public var offDays: [String]
    /// Standing calls the user explicitly dismissed with "Not this one".
    public var dismissedStandingEventIDs: [String]
    /// Where the user chose to take one meeting, by event ID. Wins over the
    /// standing rules for that occurrence.
    public var standingOverrides: [String: StandingOverride]
    /// "Always" choices for meetings, by title key. Unlike a choice for one
    /// occurrence, these are kept until changed.
    public var meetingChoices: [String: StandingChoice]
    /// What each break moment showed and what was started from it. The
    /// last four weeks, for "You take it".
    public var breakOffers: [BreakOffer]
    /// Title keys of meetings marked "Camera off in This Meeting".
    public var cameraOffMeetings: [String]
    /// Planned breaks dropped ahead of time, for today.
    public var breakSkips: [BreakSkip]
    /// Planned breaks moved to another time, for today.
    public var breakMoves: [BreakMove]
    /// Breaks the user added to today's plan. Only today's are kept.
    public var breakAdditions: [BreakAddition]
    /// Meetings the user said were over before the calendar did, by event ID.
    /// The calendar keeps its own end; planning uses this one.
    public var endedMeetings: [String: Date]
    /// Detected camera/mic calls, plus the one currently running.
    public var talkSessions: [TalkSession]
    public var activeTalkSession: TalkSession?
    /// A break that was still running when the app last saved.
    public var liveSession: LiveSession?
    /// Completed meeting weeks are frozen so later calendar edits cannot
    /// rewrite history.
    public var meetingWeeks: [String: MeetingWeekStats]
    public var meetingWarningNotifiedWeek: String?
    public var meetingHistoryBackfilledAt: Date?
    public var lastGarminSync: Date?
    public var lastDeviceSync: String?
    public var lastGarminWarnings: [String]
    public var lastWeeklyInsightAt: Date?
    public var lastWeeklyInsightWeek: String?
    /// One model-chosen break plan per workday, pruned after 30 days.
    public var breakPlans: [String: BreakPlan]
    /// The last automatic break-planning attempt, so the retry rule survives a
    /// relaunch and Settings can show what happened.
    public var lastBreakPlanAttempt: BreakPlanAttempt?
    /// Today's on-demand requests, for the rate limit.
    public var breakAdviceUsage: BreakAdviceUsage?
    /// The coach conversation and what matters, by day. Two weeks are kept.
    public var dayChats: [String: DayChat]
    public var lastBackupAt: Date?
    /// The system time zone when the app last looked, to notice travel.
    public var lastTimeZoneID: String?
    /// Records that could not be decoded from the file this state came from.
    /// Not persisted. Store uses it to keep a copy before the next save.
    public private(set) var loadDropCount: Int

    public init(settings: AppSettings = AppSettings()) {
        // 4: meeting analysis, detected calls and frozen weekly history.
        self.version = 4
        self.settings = settings
        self.days = []
        self.breaks = []
        self.checkIns = []
        self.journal = []
        self.insights = []
        self.healthDaily = []
        self.healthSamples = []
        self.calendarSnapshots = [:]
        self.offDays = []
        self.dismissedStandingEventIDs = []
        self.standingOverrides = [:]
        self.meetingChoices = [:]
        self.breakOffers = []
        self.cameraOffMeetings = []
        self.breakSkips = []
        self.breakMoves = []
        self.breakAdditions = []
        self.endedMeetings = [:]
        self.talkSessions = []
        self.activeTalkSession = nil
        self.liveSession = nil
        self.meetingWeeks = [:]
        self.meetingWarningNotifiedWeek = nil
        self.meetingHistoryBackfilledAt = nil
        self.lastGarminSync = nil
        self.lastDeviceSync = nil
        self.lastGarminWarnings = []
        self.lastWeeklyInsightAt = nil
        self.lastWeeklyInsightWeek = nil
        self.breakPlans = [:]
        self.lastBreakPlanAttempt = nil
        self.breakAdviceUsage = nil
        self.dayChats = [:]
        self.lastBackupAt = nil
        self.lastTimeZoneID = nil
        self.loadDropCount = 0
    }

    private enum CodingKeys: String, CodingKey {
        case version, settings, days, breaks, checkIns, journal, insights
        case healthDaily, healthSamples, calendarSnapshots, offDays, dismissedStandingEventIDs
        case talkSessions, activeTalkSession, liveSession, meetingWeeks, meetingWarningNotifiedWeek
        case meetingHistoryBackfilledAt
        case lastGarminSync, lastDeviceSync, lastGarminWarnings
        case lastWeeklyInsightAt, lastWeeklyInsightWeek, lastBreakPlanAttempt
        case breakPlans, breakAdviceUsage, lastBackupAt, lastTimeZoneID
        case endedMeetings, standingOverrides, breakSkips, breakMoves, breakAdditions
        case meetingChoices, breakOffers, cameraOffMeetings, dayChats
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppState()
        version = (try? c.decode(Int.self, forKey: .version)) ?? d.version
        // Numeric settings are free-form in the UI and hand-editable on disk.
        // Repair them once on load so no code path sees an impossible range.
        settings = ((try? c.decode(AppSettings.self, forKey: .settings)) ?? d.settings).clamped()

        // A wrong-shaped collection costs that collection, not the file. One
        // bad top-level array must never send the whole state to the backup.
        var drops = 0
        func lossyArray<T: Decodable>(_ type: T.Type, _ key: CodingKeys) -> [T] {
            guard c.contains(key),
                  let decoded = try? c.decode([LossyDecoded<T>].self, forKey: key) else { return [] }
            let values = decoded.compactMap(\.value)
            drops += decoded.count - values.count
            return values
        }

        days = lossyArray(WorkDay.self, .days)
        breaks = lossyArray(BreakEvent.self, .breaks)
        checkIns = lossyArray(CheckIn.self, .checkIns)
        journal = lossyArray(JournalEntry.self, .journal)
        insights = lossyArray(Insight.self, .insights)
        healthDaily = lossyArray(DailyHealth.self, .healthDaily)
        healthSamples = lossyArray(HealthSample.self, .healthSamples)
        offDays = lossyArray(String.self, .offDays)
        dismissedStandingEventIDs = lossyArray(String.self, .dismissedStandingEventIDs)
        talkSessions = lossyArray(TalkSession.self, .talkSessions)
        lastGarminWarnings = lossyArray(String.self, .lastGarminWarnings)

        let snapshotMap = try? c.decode([String: [LossyDecoded<CalendarEvent>]].self,
                                        forKey: .calendarSnapshots)
        calendarSnapshots = snapshotMap?.mapValues { $0.compactMap(\.value) } ?? [:]
        if let snapshotMap {
            drops += snapshotMap.values.reduce(0) { $0 + ($1.count - $1.compactMap(\.value).count) }
        }
        let weekMap = try? c.decode([String: LossyDecoded<MeetingWeekStats>].self,
                                    forKey: .meetingWeeks)
        meetingWeeks = weekMap?.compactMapValues(\.value) ?? [:]
        if let weekMap {
            drops += weekMap.values.filter { $0.value == nil }.count
        }
        let planMap = try? c.decode([String: LossyDecoded<BreakPlan>].self, forKey: .breakPlans)
        breakPlans = planMap?.compactMapValues(\.value) ?? [:]
        if let planMap {
            drops += planMap.values.filter { $0.value == nil }.count
        }
        endedMeetings = (try? c.decode([String: Date].self, forKey: .endedMeetings)) ?? [:]
        let overrideMap = try? c.decode([String: LossyDecoded<StandingOverride>].self,
                                        forKey: .standingOverrides)
        standingOverrides = overrideMap?.compactMapValues(\.value) ?? [:]
        let choiceMap = try? c.decode([String: LossyDecoded<StandingChoice>].self,
                                      forKey: .meetingChoices)
        meetingChoices = choiceMap?.compactMapValues(\.value) ?? [:]
        breakOffers = lossyArray(BreakOffer.self, .breakOffers)
        cameraOffMeetings = Array(Set(lossyArray(String.self, .cameraOffMeetings)))
        breakSkips = lossyArray(BreakSkip.self, .breakSkips)
        breakMoves = lossyArray(BreakMove.self, .breakMoves)
        breakAdditions = lossyArray(BreakAddition.self, .breakAdditions)
        lastBreakPlanAttempt = try? c.decode(BreakPlanAttempt.self, forKey: .lastBreakPlanAttempt)
        breakAdviceUsage = try? c.decode(BreakAdviceUsage.self, forKey: .breakAdviceUsage)
        let chatMap = try? c.decode([String: LossyDecoded<DayChat>].self, forKey: .dayChats)
        dayChats = chatMap?.compactMapValues(\.value) ?? [:]
        if let chatMap {
            drops += chatMap.values.filter { $0.value == nil }.count
        }
        loadDropCount = drops

        activeTalkSession = try? c.decode(TalkSession.self, forKey: .activeTalkSession)
        liveSession = try? c.decode(LiveSession.self, forKey: .liveSession)
        meetingWarningNotifiedWeek = try? c.decode(String.self, forKey: .meetingWarningNotifiedWeek)
        meetingHistoryBackfilledAt = try? c.decode(Date.self, forKey: .meetingHistoryBackfilledAt)
        lastGarminSync = try? c.decode(Date.self, forKey: .lastGarminSync)
        lastDeviceSync = try? c.decode(String.self, forKey: .lastDeviceSync)
        lastWeeklyInsightAt = try? c.decode(Date.self, forKey: .lastWeeklyInsightAt)
        lastWeeklyInsightWeek = try? c.decode(String.self, forKey: .lastWeeklyInsightWeek)
        lastBackupAt = try? c.decode(Date.self, forKey: .lastBackupAt)
        lastTimeZoneID = try? c.decode(String.self, forKey: .lastTimeZoneID)
        // Schema 4 introduced onboarding. Any older state file was written by
        // a release that had no onboarding, so its owner is already set up —
        // even if they only changed settings and never started a day.
        if version < 4 {
            settings.hasCompletedOnboarding = true
        }
        if version < 2 { version = 2 }
        if version < 3 { version = 3 }
        if version < 4 { version = 4 }

        // One record per identity. Without this a duplicated day key makes
        // `day(_:)` edit one copy while `rebuild` credits both.
        days = deduplicated(days, by: \.dayKey)
        breaks = deduplicated(breaks.filter { !$0.id.isEmpty }, by: \.id)
        checkIns = deduplicated(checkIns, by: \.id)
        journal = deduplicated(journal, by: \.id)
        insights = deduplicated(insights, by: \.id)
        healthDaily = deduplicated(healthDaily, by: \.dayKey)
        healthSamples = deduplicated(healthSamples, by: \.id)
        talkSessions = deduplicated(talkSessions, by: \.id)
        offDays = Array(Set(offDays))
        dismissedStandingEventIDs = Array(Set(dismissedStandingEventIDs))
    }

    // MARK: Lookups

    public func day(_ dayKey: String) -> WorkDay? {
        days.first { $0.dayKey == dayKey }
    }

    /// A day's calendar with early endings applied. Planning, the engine and
    /// the day's meeting minutes read this, never the raw snapshot.
    public func events(on dayKey: String) -> [CalendarEvent] {
        MeetingEndings.apply(calendarSnapshots[dayKey] ?? [], endings: endedMeetings)
    }

    /// Records that a meeting ended at `date`. Old endings are dropped so the
    /// map stays small; a recurring ID only matches the occurrence it cut.
    public mutating func endMeeting(_ eventID: String, at date: Date) {
        endedMeetings = endedMeetings.filter { date.timeIntervalSince($0.value) < 3 * 86_400 }
        endedMeetings[eventID] = date
    }

    public func isStandingEventDismissed(_ eventID: String) -> Bool {
        dismissedStandingEventIDs.contains(eventID)
    }

    /// The hand-picked place for each meeting, in the shape the planner takes.
    public var standingChoices: [String: StandingChoice] {
        standingOverrides.mapValues(\.choice)
    }

    /// Records where one meeting is taken, or with `nil` hands it back to the
    /// rules. Old choices are dropped so the map stays small; event IDs carry
    /// the occurrence, so a choice never leaks into next week's meeting.
    public mutating func setStandingChoice(_ choice: StandingChoice?, for eventID: String,
                                           at date: Date) {
        standingOverrides = standingOverrides.filter { date.timeIntervalSince($0.value.setAt) < 3 * 86_400 }
        if let choice {
            standingOverrides[eventID] = StandingOverride(choice: choice, setAt: date)
        } else {
            standingOverrides[eventID] = nil
        }
    }

    /// Records what a break moment showed and what was started from it.
    public mutating func recordOffer(shown: [String], started: String?, at date: Date,
                                     calendar: Calendar = .current) {
        guard !shown.isEmpty || started != nil else { return }
        breakOffers = BreakOffer.pruned(breakOffers, now: date, calendar: calendar)
        breakOffers.append(BreakOffer(at: date, dayKey: DayKey.make(date, calendar: calendar),
                                      shown: shown, started: started))
    }

    /// "Camera off in This Meeting": kept for every meeting with this title.
    public mutating func setCameraOff(_ off: Bool, title: String) {
        let key = MeetingHabits.titleKey(title)
        cameraOffMeetings.removeAll { $0 == key }
        if off, !key.isEmpty { cameraOffMeetings.append(key) }
    }

    public func isCameraOff(title: String) -> Bool {
        cameraOffMeetings.contains(MeetingHabits.titleKey(title))
    }

    public func breakSkips(on dayKey: String) -> [BreakSkip] {
        breakSkips.filter { $0.dayKey == dayKey }
    }

    /// Drops one planned break: records it as skipped and marks its slot.
    /// One skip per slot, and only today's are kept.
    public mutating func skipPlannedBreak(dayKey: String, start: Date, until: Date,
                                          reason: SkipReason, at now: Date) {
        breakSkips.removeAll { $0.dayKey != dayKey }
        guard !breakSkips.contains(where: { $0.start == start }) else { return }
        let event = BreakEvent(dayKey: dayKey, exerciseID: BreakSkip.exerciseID, kind: .standUpStretch,
                               plannedAt: start, endedAt: now, outcome: .skipped,
                               skipReason: reason, minutes: 0, title: "Planned break")
        breaks.append(event)
        breakSkips.append(BreakSkip(dayKey: dayKey, start: start, until: until, reason: reason,
                                    eventID: event.id))
        breakSkips.sort { $0.start < $1.start }
    }

    public func breakMoves(on dayKey: String) -> [BreakMove] {
        breakMoves.filter { $0.dayKey == dayKey }
    }

    /// Moves one planned break. `from` is the slot's planned start, which
    /// keeps the move tied to the slot; `current` is where the break is now.
    /// Moving it back to `from` removes the move. Only today's moves are
    /// kept, and nothing goes in the record: nothing is learned from a move.
    public mutating func moveBreak(dayKey: String, from: Date, to: Date, fromUntil: Date) {
        breakMoves.removeAll { $0.dayKey != dayKey || $0.from == from }
        if to != from {
            breakMoves.append(BreakMove(dayKey: dayKey, from: from, to: to, fromUntil: fromUntil))
            breakMoves.sort { $0.from < $1.from }
        }
    }

    public func breakAdditions(on dayKey: String) -> [BreakAddition] {
        breakAdditions.filter { $0.dayKey == dayKey }
    }

    /// Adds a break to today's plan at `start`. What it is gets picked when
    /// it comes due. Only today's additions are kept; one per start.
    public mutating func addBreak(dayKey: String, start: Date) {
        breakAdditions.removeAll { $0.dayKey != dayKey || $0.start == start }
        breakAdditions.append(BreakAddition(dayKey: dayKey, start: start))
        breakAdditions.sort { $0.start < $1.start }
    }

    /// Takes an added break out of the plan. Nothing goes in the record:
    /// the planner never suggested it.
    public mutating func removeAddedBreak(dayKey: String, start: Date) {
        breakAdditions.removeAll { $0.dayKey == dayKey && $0.start == start }
    }

    /// Moves an added break to another time.
    public mutating func moveAddedBreak(dayKey: String, from: Date, to: Date) {
        guard from != to, breakAdditions.contains(where: { $0.dayKey == dayKey && $0.start == from })
        else { return }
        breakAdditions.removeAll { $0.dayKey == dayKey && ($0.start == from || $0.start == to) }
        breakAdditions.append(BreakAddition(dayKey: dayKey, start: to))
        breakAdditions.sort { $0.start < $1.start }
    }

    /// Puts a skipped break back: the slot and the day's record are as they
    /// were before the skip.
    public mutating func restorePlannedBreak(start: Date) {
        let gone = breakSkips.filter { $0.start == start }
        guard !gone.isEmpty else { return }
        let events = Set(gone.map(\.eventID))
        breakSkips.removeAll { $0.start == start }
        breaks.removeAll { events.contains($0.id) }
    }

    /// Unresolved time-up confirmations, oldest first. These survive relaunches
    /// and midnight rollover; they are never counted until the user answers.
    public func unresolvedConfirmations(dayKeys: [String]? = nil, before: Date? = nil) -> [BreakEvent] {
        breaks.filter { event in
            guard event.awaitsConfirmation else { return false }
            if let dayKeys, !dayKeys.contains(event.dayKey) { return false }
            if let before, let endedAt = event.endedAt, endedAt >= before { return false }
            return true
        }
        .sorted { ($0.endedAt ?? .distantPast) < ($1.endedAt ?? .distantPast) }
    }

    public func breaks(on dayKey: String) -> [BreakEvent] {
        breaks.filter { $0.dayKey == dayKey }
    }

    public func checkIns(on dayKey: String) -> [CheckIn] {
        checkIns.filter { $0.dayKey == dayKey }.sorted { $0.at < $1.at }
    }

    public func journal(on dayKey: String) -> [JournalEntry] {
        journal.filter { $0.dayKey == dayKey }.sorted { $0.at < $1.at }
    }

    public func healthSample(at date: Date) -> HealthSample? {
        let candidates = healthSamples.filter { abs($0.at.timeIntervalSince(date)) < 20 * 60 }
        return candidates.min { abs($0.at.timeIntervalSince(date)) < abs($1.at.timeIntervalSince(date)) }
    }

    public func latestHealthSample() -> HealthSample? {
        healthSamples.max { $0.at < $1.at }
    }

    public func dailyHealth(_ dayKey: String) -> DailyHealth? {
        healthDaily.first { $0.dayKey == dayKey }
    }

    public func breakPlan(on dayKey: String) -> BreakPlan? { breakPlans[dayKey] }

    public func planEvents(for dayKey: String) -> [CalendarEvent]? {
        calendarSnapshots[dayKey]
    }

    public mutating func setPlanEvents(_ events: [CalendarEvent], for dayKey: String) {
        if calendarSnapshots[dayKey] == events { return }
        calendarSnapshots[dayKey] = events
        // Keep roughly 15 months of calendar snapshots, bounded by the stored
        // keys rather than today: a backfill or a clock jump must not leave a
        // map that can only grow.
        if calendarSnapshots.count > 460 {
            let keep = Set(calendarSnapshots.keys.sorted(by: >).prefix(460))
            calendarSnapshots = calendarSnapshots.filter { keep.contains($0.key) }
        }
    }

    public func isOffDay(_ dayKey: String) -> Bool {
        offDays.contains(dayKey) || (day(dayKey)?.isOff ?? false)
    }

    /// Whether a day was actually worked, when the record can say so. `nil`
    /// means there is no record and the configured weekly schedule is the only
    /// guide. Historical days must not flip when the workweek is edited.
    public func recordedWorkday(_ dayKey: String) -> Bool? {
        guard let day = day(dayKey) else { return nil }
        if day.isOff { return false }
        if day.start != nil { return true }
        return nil
    }
}
